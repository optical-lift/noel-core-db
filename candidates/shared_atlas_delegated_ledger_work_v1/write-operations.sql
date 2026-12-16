-- HELD development source. Requires authority, native actor cores and guard.
BEGIN;
CREATE FUNCTION public.shared_atlas_ledger_work_create_service_v1(
 p_token_hash text,p_organization_id uuid,p_ledger_id uuid,
 p_sentence text,p_recipient_person_id uuid,p_execution_date date,
 p_source_action_id uuid,p_details text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='pg_catalog'
AS $body$
DECLARE actor record;action text;v_title text;details text;existing_intake uuid;
 existing_direct uuid;prior boolean;receipt jsonb;allocation jsonb;work_id uuid;
 allocation_id uuid;plan_id uuid;intake_id uuid;work atlas.work_items%ROWTYPE;
BEGIN
 SELECT * INTO STRICT actor FROM atlas.operational_ledger_work_actor_service_v1(
  p_token_hash,'ledger.work.create',p_organization_id,p_ledger_id);
 v_title:=nullif(btrim(coalesce(p_sentence,'')),'');
 details:=nullif(btrim(coalesce(p_details,'')),'');
 IF p_source_action_id IS NULL OR p_recipient_person_id IS NULL
 OR v_title IS NULL OR length(v_title)>500 OR v_title IS DISTINCT FROM p_sentence
 OR (p_details IS NOT NULL AND (details IS NULL OR length(details)>10000
   OR details IS DISTINCT FROM p_details))
 THEN RAISE EXCEPTION 'Exact connected recipient, original text and request required'
  USING ERRCODE='22023'; END IF;
 IF NOT atlas.person_has_native_ledger_connection_v1(
  p_organization_id,p_ledger_id,p_recipient_person_id) THEN
  RAISE EXCEPTION 'Recipient is not connected to exact Ledger' USING ERRCODE='42501'; END IF;
 -- Native dated peer authoring requires another Person. The undated path
 -- supports either the author or another current connected Person.
 IF p_execution_date IS NOT NULL AND p_recipient_person_id=actor.person_id THEN
  RAISE EXCEPTION 'Dated self placement requires the signed native self path'
   USING ERRCODE='42501'; END IF;
 action:='composer:'||p_source_action_id::text;
 PERFORM pg_advisory_xact_lock(hashtextextended(
  'atlas.contextual-composer:'||actor.person_id::text||':'||action,0));
 SELECT i.work_item_id INTO existing_intake FROM atlas.ledger_work_intakes i
 WHERE i.submitted_by_person_id=actor.person_id AND i.source_action_id=action;
 SELECT w.id INTO existing_direct FROM atlas.work_items w
 WHERE w.stable_key='ledger-direct:'||actor.user_id::text||':'||md5(action);
 IF existing_intake IS NOT NULL AND existing_direct IS NOT NULL
 OR (existing_intake IS NOT NULL AND p_execution_date IS NOT NULL)
 OR (existing_direct IS NOT NULL AND p_execution_date IS NULL)
 THEN RAISE EXCEPTION 'Action belongs to another original Work operation'
  USING ERRCODE='23505'; END IF;
 prior:=existing_intake IS NOT NULL OR existing_direct IS NOT NULL;
 -- The trigger independently verifies this exact operational credential,
 -- grant, Work, request and recipient before allowing responsibility.
 PERFORM set_config('atlas.delegated_ledger_work_context',
  jsonb_build_object('tokenHash',p_token_hash,'authorizationId',actor.authorization_id,
   'command','ledger.work.create','requestId',p_source_action_id,
   'recipientPersonId',p_recipient_person_id,
   'workItemId',coalesce(existing_intake,existing_direct))::text,true);
 IF p_execution_date IS NULL THEN
  receipt:=atlas.record_ledger_work_operation_core_v1(
   actor.user_id,actor.principal_id,p_ledger_id,v_title,NULL,action);
  work_id:=(receipt->>'workItemId')::uuid;intake_id:=(receipt->>'intakeId')::uuid;
  IF receipt->>'ok' IS DISTINCT FROM 'true'
   OR receipt->>'reviewState' IS DISTINCT FROM 'accepted_for_ledger'
   OR work_id IS NULL OR intake_id IS NULL
  THEN RAISE EXCEPTION 'Accepted original Work required' USING ERRCODE='PT409'; END IF;
  -- New original ID is known only after intake creation. Update transaction
  -- context before the allocation trigger; it must match the new Work.
  PERFORM set_config('atlas.delegated_ledger_work_context',
   jsonb_build_object('tokenHash',p_token_hash,'authorizationId',actor.authorization_id,
    'command','ledger.work.create','requestId',p_source_action_id,
    'recipientPersonId',p_recipient_person_id,'workItemId',work_id)::text,true);
  allocation:=atlas.work_focus_owner_reassign_direct_operation_core_v1(
   actor.user_id,actor.principal_id,p_organization_id,p_ledger_id,
   work_id,NULL,p_recipient_person_id,
   'Author selected responsibility in the notebook.',p_source_action_id);
  allocation_id:=(allocation->>'newAllocationId')::uuid;
  IF allocation->>'ok' IS DISTINCT FROM 'true' OR allocation_id IS NULL
   OR allocation->>'workItemId' IS DISTINCT FROM work_id::text
   OR allocation->>'currentResponsiblePersonId' IS DISTINCT FROM p_recipient_person_id::text
  THEN RAISE EXCEPTION 'Original responsibility unconfirmed' USING ERRCODE='PT409'; END IF;
 ELSE
  -- The dated native path creates one Work, allocation and plan in one call.
  -- The allocation trigger needs the new Work ID; the direct core sets its
  -- Work-specific context immediately after inserting that original.
  receipt:=atlas.connected_ledger_direct_assign_operation_core_v1(
   actor.user_id,actor.principal_id,p_ledger_id,p_recipient_person_id,
   v_title,p_execution_date,action);
  work_id:=(receipt->>'workItemId')::uuid;
  allocation_id:=(receipt->>'allocationId')::uuid;
  plan_id:=(receipt->>'planId')::uuid;
  IF receipt->>'ok' IS DISTINCT FROM 'true' OR work_id IS NULL
   OR allocation_id IS NULL OR plan_id IS NULL
   OR receipt->>'responsiblePersonId' IS DISTINCT FROM p_recipient_person_id::text
   OR receipt->>'executionDate' IS DISTINCT FROM p_execution_date::text
  THEN RAISE EXCEPTION 'Dated original Work unconfirmed' USING ERRCODE='PT409'; END IF;
 END IF;
 SELECT * INTO work FROM atlas.work_items w WHERE w.id=work_id
 AND w.organization_id=p_organization_id AND w.created_by_user_id=actor.user_id
 AND w.work_state='open' AND w.title=v_title FOR UPDATE;
 IF work.id IS NULL THEN RAISE EXCEPTION 'Original Work unavailable' USING ERRCODE='42501'; END IF;
 IF prior THEN
  IF work.instructions IS DISTINCT FROM details THEN
   RAISE EXCEPTION 'Original details changed; inspect Work' USING ERRCODE='23505'; END IF;
 ELSE
  IF work.instructions IS NOT NULL THEN
   RAISE EXCEPTION 'Initial details already established' USING ERRCODE='PT409'; END IF;
  IF details IS NOT NULL THEN
   UPDATE atlas.work_items SET instructions=details WHERE id=work_id RETURNING * INTO work;
  END IF;
 END IF;
 IF work.instructions IS DISTINCT FROM details
 OR NOT EXISTS(SELECT 1 FROM atlas.work_allocations a WHERE a.id=allocation_id
  AND a.work_item_id=work_id AND a.organization_id=p_organization_id
  AND a.allocation_role='responsible' AND a.state='active'
  AND a.assignee_canonical_person_id=p_recipient_person_id)
 OR (p_execution_date IS NULL AND EXISTS(SELECT 1 FROM atlas.work_execution_plans p
  WHERE p.work_item_id=work_id AND p.plan_state IN ('active','needs_replan')))
 OR (p_execution_date IS NOT NULL AND NOT EXISTS(SELECT 1 FROM atlas.work_execution_plans p
  WHERE p.id=plan_id AND p.work_item_id=work_id AND p.responsible_allocation_id=allocation_id
  AND p.plan_state='active' AND p.planned_service_date=p_execution_date
  AND p.exposure_service_date=p_execution_date))
 THEN RAISE EXCEPTION 'Original Work changed; reopen it' USING ERRCODE='PT409'; END IF;
 RETURN jsonb_build_object('ok',true,'contractVersion','atlas_ledger_work_creation_v1',
  'organizationId',p_organization_id,'ledgerId',p_ledger_id,
  'workItemId',work_id,'intakeId',intake_id,'allocationId',allocation_id,
  'planId',plan_id,'responsiblePersonId',p_recipient_person_id,
  'executionDate',p_execution_date,'title',v_title,'instructions',details,
  'oneCanonicalWorkIdentity',true,'newPersonalTaskCreated',false);
END
$body$;
REVOKE ALL ON FUNCTION public.shared_atlas_ledger_work_create_service_v1(text,uuid,uuid,text,uuid,date,uuid,text)
 FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.shared_atlas_ledger_work_create_service_v1(text,uuid,uuid,text,uuid,date,uuid,text)
 TO service_role;

CREATE FUNCTION public.shared_atlas_ledger_work_reassign_service_v1(
 p_token_hash text,p_organization_id uuid,p_ledger_id uuid,p_work_item_id uuid,
 p_expected_allocation_id uuid,p_target_person_id uuid,p_reason text,p_source_action_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='pg_catalog'
AS $body$
DECLARE actor record;receipt jsonb;
BEGIN
 SELECT * INTO STRICT actor FROM atlas.operational_ledger_work_actor_service_v1(
  p_token_hash,'ledger.work.reassign',p_organization_id,p_ledger_id);
 IF p_work_item_id IS NULL OR p_expected_allocation_id IS NULL
 OR p_target_person_id IS NULL OR p_source_action_id IS NULL THEN
  RAISE EXCEPTION 'Original Work, current allocation, recipient and request required'
   USING ERRCODE='22023'; END IF;
 PERFORM set_config('atlas.delegated_ledger_work_context',
  jsonb_build_object('tokenHash',p_token_hash,'authorizationId',actor.authorization_id,
   'command','ledger.work.reassign','requestId',p_source_action_id,
   'recipientPersonId',p_target_person_id,'workItemId',p_work_item_id)::text,true);
 receipt:=atlas.work_focus_owner_reassign_direct_operation_core_v1(
  actor.user_id,actor.principal_id,p_organization_id,p_ledger_id,
  p_work_item_id,p_expected_allocation_id,p_target_person_id,
  p_reason,p_source_action_id);
 IF receipt->>'ok' IS DISTINCT FROM 'true'
 OR receipt->>'workItemId' IS DISTINCT FROM p_work_item_id::text
 OR receipt->>'previousAllocationId' IS DISTINCT FROM p_expected_allocation_id::text
 OR receipt->>'currentResponsiblePersonId' IS DISTINCT FROM p_target_person_id::text
 OR receipt->>'originalWorkPreserved' IS DISTINCT FROM 'true'
 THEN RAISE EXCEPTION 'Original Work reassignment unconfirmed' USING ERRCODE='PT409'; END IF;
 RETURN receipt;
END
$body$;
REVOKE ALL ON FUNCTION public.shared_atlas_ledger_work_reassign_service_v1(text,uuid,uuid,uuid,uuid,uuid,text,uuid)
 FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.shared_atlas_ledger_work_reassign_service_v1(text,uuid,uuid,uuid,uuid,uuid,text,uuid)
 TO service_role;
COMMIT;
