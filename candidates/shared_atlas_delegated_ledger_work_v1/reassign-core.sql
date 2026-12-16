CREATE OR REPLACE FUNCTION atlas.work_focus_owner_reassign_direct_operation_core_v1(p_actor_user_id uuid,p_actor_principal_id uuid,p_organization_id uuid, p_ledger_id uuid, p_work_item_id uuid, p_expected_allocation_id uuid, p_target_person_id uuid, p_reason text, p_source_action_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_owner uuid; v_old_id uuid; v_new atlas.work_allocations%rowtype;
 v_check jsonb; v_reason text:=nullif(btrim(coalesce(p_reason,'')),'');
BEGIN
 IF p_target_person_id IS NULL OR p_source_action_id IS NULL
 OR v_reason IS NULL OR length(v_reason)>1200
 THEN RAISE EXCEPTION 'Exact target, action and reason required' USING ERRCODE='22023';END IF;
 v_owner:=atlas.native_intake_responsibility_owner_operation_core_v1(p_actor_user_id,p_actor_principal_id,p_organization_id,p_ledger_id,p_work_item_id);
 IF NOT atlas.person_has_native_ledger_connection_v1(p_organization_id,p_ledger_id,p_target_person_id)
 THEN RAISE EXCEPTION 'Target Person not connected to the exact Ledger' USING ERRCODE='42501';END IF;
 -- Same lock order used by original assignment; retain original row and all historical allocations.
 PERFORM pg_advisory_xact_lock(hashtextextended('atlas.company_work.responsibility:'||p_work_item_id::text,0));
 PERFORM pg_advisory_xact_lock(hashtextextended('atlas.company_work.plan:'||p_work_item_id::text,0));
 PERFORM 1 FROM atlas.work_items WHERE id=p_work_item_id AND organization_id=p_organization_id FOR UPDATE;
 v_owner:=atlas.native_intake_responsibility_owner_operation_core_v1(p_actor_user_id,p_actor_principal_id,p_organization_id,p_ledger_id,p_work_item_id);
 SELECT * INTO v_new FROM atlas.work_allocations WHERE work_item_id=p_work_item_id
   AND establishment_basis_kind='ledger_connection_direct_assignment'
   AND metadata->>'source'='native_ledger_intake_responsibility_v1'
   AND establishment_basis->>'sourceActionId'=p_source_action_id::text;
 IF v_new.id IS NOT NULL THEN
   IF v_new.state<>'active' OR v_new.assignee_canonical_person_id IS DISTINCT FROM p_target_person_id
    OR v_new.establishment_basis->>'nativeLedgerId' IS DISTINCT FROM p_ledger_id::text
    OR v_new.establishment_basis->>'senderPersonId' IS DISTINCT FROM v_owner::text
    OR v_new.establishment_basis->>'previousAllocationId' IS DISTINCT FROM p_expected_allocation_id::text
    OR v_new.establishment_basis->>'decisionReason' IS DISTINCT FROM v_reason
   THEN RAISE EXCEPTION 'Action no longer matches current original responsibility' USING ERRCODE='23505';END IF;
 ELSE
   v_check:=atlas.work_focus_owner_reassignment_preflight_operation_core_v1(p_actor_user_id,p_actor_principal_id,p_organization_id,p_ledger_id,p_work_item_id);
   v_old_id:=(v_check->>'currentAllocationId')::uuid;
   IF v_old_id IS DISTINCT FROM p_expected_allocation_id
   THEN RAISE EXCEPTION 'Responsibility changed; reread the original' USING ERRCODE='40001';END IF;
   IF v_check->>'currentPersonId'=p_target_person_id::text
   THEN RAISE EXCEPTION 'Person already responsible' USING ERRCODE='22023';END IF;
   IF v_old_id IS NOT NULL THEN
     UPDATE atlas.work_allocations SET state='released',released_at=now(),updated_at=now(),release_reason=v_reason
       WHERE id=v_old_id AND state='active' AND work_item_id=p_work_item_id;
     IF NOT FOUND THEN RAISE EXCEPTION 'Stale responsibility' USING ERRCODE='40001';END IF;
   END IF;
   INSERT INTO atlas.work_allocations(organization_id,work_item_id,assignee_canonical_person_id,
       allocation_role,state,allocated_at,establishment_basis_kind,establishment_basis,metadata)
     VALUES(p_organization_id,p_work_item_id,p_target_person_id,'responsible','active',now(),
       'ledger_connection_direct_assignment',
       jsonb_build_object('contractVersion','exact_work_responsibility_establishment_v2',
         'basisKind','ledger_connection_direct_assignment','organizationId',p_organization_id,
         'nativeLedgerId',p_ledger_id,'workItemId',p_work_item_id,'assigneePersonId',p_target_person_id,
         'senderPersonId',v_owner,'sourceActionId',p_source_action_id,'decisionReason',v_reason,
         'previousAllocationId',p_expected_allocation_id,'authorizationBasis','governor_accepted_native_intake'),
       jsonb_build_object('source','native_ledger_intake_responsibility_v1','workerAttestedAsSelf',false))
       RETURNING * INTO v_new;
 END IF;
 RETURN jsonb_build_object('ok',true,'contractVersion','canonical_work_direct_reassignment_v1',
   'workItemId',p_work_item_id,'organizationId',p_organization_id,'ledgerId',p_ledger_id,
   'previousAllocationId',p_expected_allocation_id,'newAllocationId',v_new.id,
   'currentResponsiblePersonId',p_target_person_id,'newWorkCreated',false,'originalWorkPreserved',true,
   'newTaskCreated',false,'workerAttestedAsSelf',false,'planCreated',false);
END;
$function$;
REVOKE ALL ON FUNCTION atlas.work_focus_owner_reassign_direct_operation_core_v1(uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,uuid) FROM PUBLIC,anon,authenticated,service_role;
