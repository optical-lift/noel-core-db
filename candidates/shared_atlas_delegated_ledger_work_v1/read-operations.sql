-- HELD development source. Requires authority.sql and accountability-core.sql.
BEGIN;

CREATE FUNCTION public.shared_atlas_ledger_work_ledgers_service_v1(p_token_hash text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='pg_catalog'
AS $body$
DECLARE actor record;anchor atlas.delegated_agent_authorizations%ROWTYPE;
 grant_row atlas.delegated_agent_authorizations%ROWTYPE;ctx record;
 items jsonb:='[]'::jsonb;n integer:=0;ledger_name text;organization_name text;
BEGIN
 SELECT * INTO STRICT actor FROM atlas.operational_connection_actor_service_v1(
  p_token_hash,'operational.context.discover');
 SELECT * INTO STRICT anchor FROM atlas.delegated_agent_authorizations x
 WHERE x.id=actor.authorization_id;
 FOR grant_row IN SELECT x.* FROM atlas.delegated_agent_authorizations x
 WHERE x.carrier_id=anchor.carrier_id AND x.principal_id=anchor.principal_id
 AND x.ledger_id IS NOT NULL AND x.authorization_state='active'
 AND x.begins_at<=now() AND (x.ends_at IS NULL OR x.ends_at>now())
 AND 'ledger.work.ledgers.read'=ANY(x.allowed_command_keys)
 ORDER BY x.ledger_id,x.id FOR SHARE LOOP
  IF NOT atlas.operational_ledger_work_grant_current_v1(grant_row.id,anchor.id) THEN
   CONTINUE; END IF;
  SELECT * INTO STRICT ctx FROM atlas.operational_ledger_work_context_v1(
   actor.user_id,actor.principal_id,grant_row.ledger_id);
  SELECT l.name INTO STRICT ledger_name FROM atlas.ledgers l
   WHERE l.id=grant_row.ledger_id AND l.status='active';
  SELECT o.name INTO STRICT organization_name FROM atlas.organizations o
   WHERE o.id=ctx.organization_id AND o.status='active';
  n:=n+1;
  IF n>100 THEN RAISE EXCEPTION 'Authorized Ledger set exceeds bounded discovery' USING ERRCODE='42501'; END IF;
  items:=items||jsonb_build_array(jsonb_build_object(
   'ledgerId',grant_row.ledger_id,'ledgerName',ledger_name,
   'organizationId',ctx.organization_id,'organizationName',organization_name));
 END LOOP;
 RETURN jsonb_build_object('ok',true,'contractVersion','atlas_ledger_work_ledgers_v1',
  'items',items);
EXCEPTION WHEN no_data_found OR too_many_rows THEN
 RAISE EXCEPTION 'Current operational Ledger discovery unavailable' USING ERRCODE='42501';
END
$body$;
REVOKE ALL ON FUNCTION public.shared_atlas_ledger_work_ledgers_service_v1(text)
 FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.shared_atlas_ledger_work_ledgers_service_v1(text) TO service_role;

CREATE FUNCTION public.shared_atlas_ledger_work_people_service_v1(
 p_token_hash text,p_organization_id uuid,p_ledger_id uuid,p_limit integer,p_after_person_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='pg_catalog'
AS $body$
DECLARE actor record;items jsonb;next_id uuid;more boolean;
BEGIN
 SELECT * INTO STRICT actor FROM atlas.operational_ledger_work_actor_service_v1(
  p_token_hash,'ledger.work.people.read',p_organization_id,p_ledger_id);
 IF p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 100 THEN
  RAISE EXCEPTION 'Page size out of range' USING ERRCODE='22023'; END IF;
 SELECT coalesce(jsonb_agg(jsonb_build_object('personId',q.id,'name',q.display_name)
  ORDER BY q.id),'[]'::jsonb) INTO items FROM (
  SELECT DISTINCT e.id,e.display_name FROM ledger.seats s
  JOIN reality.entities e ON e.id=s.person_entity_id
  WHERE s.ledger_id=p_ledger_id AND s.seat_state='active' AND s.ended_at IS NULL
  AND e.entity_kind='person' AND e.identity_state='canonical'
  AND atlas.person_has_native_ledger_connection_v1(p_organization_id,p_ledger_id,e.id)
  AND (p_after_person_id IS NULL OR e.id>p_after_person_id)
  ORDER BY e.id LIMIT p_limit) q;
 IF jsonb_array_length(items)>0 THEN
  next_id:=(items->(jsonb_array_length(items)-1)->>'personId')::uuid;
  SELECT EXISTS(SELECT 1 FROM ledger.seats s
   JOIN reality.entities e ON e.id=s.person_entity_id
   WHERE s.ledger_id=p_ledger_id AND s.seat_state='active' AND s.ended_at IS NULL
   AND e.entity_kind='person' AND e.identity_state='canonical'
   AND atlas.person_has_native_ledger_connection_v1(p_organization_id,p_ledger_id,e.id)
   AND e.id>next_id) INTO more;
 ELSE more:=false; END IF;
 RETURN jsonb_build_object('ok',true,'contractVersion','atlas_ledger_work_people_v1',
  'organizationId',p_organization_id,'ledgerId',p_ledger_id,'items',items,
  'hasMore',more,'nextPersonId',CASE WHEN more THEN next_id ELSE NULL END);
END
$body$;
REVOKE ALL ON FUNCTION public.shared_atlas_ledger_work_people_service_v1(text,uuid,uuid,integer,uuid)
 FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.shared_atlas_ledger_work_people_service_v1(text,uuid,uuid,integer,uuid)
 TO service_role;

CREATE FUNCTION public.shared_atlas_ledger_work_list_service_v1(
 p_token_hash text,p_organization_id uuid,p_ledger_id uuid,
 p_limit integer,p_after_work_item_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='pg_catalog'
AS $body$
DECLARE actor record;native jsonb;items jsonb;more boolean;next_id uuid;
BEGIN
 SELECT * INTO STRICT actor FROM atlas.operational_ledger_work_actor_service_v1(
  p_token_hash,'ledger.work.list',p_organization_id,p_ledger_id);
 IF p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 100 THEN
  RAISE EXCEPTION 'Page size out of range' USING ERRCODE='22023'; END IF;
 native:=atlas.company_work_accountability_native_ledger_operation_core_v1(
  actor.user_id,actor.principal_id,p_organization_id,p_ledger_id,
  'native_ledger',p_limit+1,p_after_work_item_id);
 more:=jsonb_array_length(native->'items')>p_limit;
 SELECT coalesce(jsonb_agg(jsonb_build_object(
  'workItemId',item->'workItemId','title',item->'title',
  'workState',item->'workState','sourceObjectType',item->'sourceObjectType',
  'resultContractKey',item->'resultContractKey',
  'responsibility',jsonb_build_object(
   'allocationId',item->'responsibility'->'allocationId',
   'personId',item->'responsibility'->'assigneePersonId'),
  'planning',jsonb_build_object(
   'planId',item->'planning'->'planId',
   'executionDate',item->'planning'->'plannedServiceDate'))
  ORDER BY ordinality),'[]'::jsonb),
  (array_agg((item->>'workItemId')::uuid ORDER BY ordinality DESC))[1]
 INTO items,next_id
 FROM jsonb_array_elements(native->'items') WITH ORDINALITY x(item,ordinality)
 WHERE ordinality<=p_limit;
 RETURN jsonb_build_object('ok',true,'contractVersion','atlas_ledger_work_list_v1',
  'organizationId',p_organization_id,'ledgerId',p_ledger_id,
  'items',items,'hasMore',more,
  'nextAfterWorkItemId',CASE WHEN more THEN next_id ELSE NULL END);
END
$body$;
REVOKE ALL ON FUNCTION public.shared_atlas_ledger_work_list_service_v1(text,uuid,uuid,integer,uuid)
 FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.shared_atlas_ledger_work_list_service_v1(text,uuid,uuid,integer,uuid)
 TO service_role;

CREATE FUNCTION public.shared_atlas_ledger_work_read_service_v1(
 p_token_hash text,p_organization_id uuid,p_ledger_id uuid,p_work_item_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='pg_catalog'
AS $body$
DECLARE actor record;w atlas.work_items%ROWTYPE;allocation atlas.work_allocations%ROWTYPE;
 plan atlas.work_execution_plans%ROWTYPE;intake atlas.ledger_work_intakes%ROWTYPE;
 authored_instructions text; resolved_person uuid;
BEGIN
 SELECT * INTO STRICT actor FROM atlas.operational_ledger_work_actor_service_v1(
  p_token_hash,'ledger.work.read',p_organization_id,p_ledger_id);
 SELECT * INTO w FROM atlas.work_items x WHERE x.id=p_work_item_id
 AND x.organization_id=p_organization_id
 AND EXISTS(SELECT 1 FROM atlas.company_work_native_ledger_relevance r
  WHERE r.work_item_id=x.id AND r.organization_id=x.organization_id
  AND r.ledger_id=p_ledger_id AND r.attribution_state='active'
  AND (r.evidence_kind IN ('owner_attested','participant_attested')
   OR (r.evidence_kind='source_verified' AND EXISTS(
    SELECT 1 FROM atlas.company_work_native_ledger_exact_source_v1(r.work_item_id,r.ledger_id) proof
    WHERE proof.source_schema=r.source_schema AND proof.source_table=r.source_table
    AND proof.source_id=r.source_id))));
 IF w.id IS NULL THEN RAISE EXCEPTION 'Exact original Work unavailable' USING ERRCODE='42501'; END IF;
 IF w.source_object_type='ledger_work_intake' THEN
  SELECT * INTO intake FROM atlas.ledger_work_intakes i
  WHERE i.id=w.source_object_id AND i.work_item_id=w.id AND i.organization_id=p_organization_id
  AND i.ledger_id=p_ledger_id AND i.review_state='accepted_for_ledger';
  IF intake.id IS NULL THEN RAISE EXCEPTION 'Accepted original intake required' USING ERRCODE='42501'; END IF;
 END IF;
 SELECT * INTO allocation FROM atlas.work_allocations a WHERE a.work_item_id=w.id
 AND a.organization_id=p_organization_id AND a.allocation_role='responsible'
 AND a.state='active' ORDER BY a.id LIMIT 1;
 IF (SELECT count(*) FROM atlas.work_allocations a WHERE a.work_item_id=w.id
  AND a.allocation_role='responsible' AND a.state='active')>1 THEN
  RAISE EXCEPTION 'Ambiguous original responsibility' USING ERRCODE='23514'; END IF;
 SELECT * INTO plan FROM atlas.work_execution_plans p WHERE p.work_item_id=w.id
 AND p.organization_id=p_organization_id AND p.plan_state='active' ORDER BY p.id LIMIT 1;
 IF (SELECT count(*) FROM atlas.work_execution_plans p WHERE p.work_item_id=w.id
  AND p.plan_state='active')>1 THEN RAISE EXCEPTION 'Ambiguous original plan' USING ERRCODE='23514'; END IF;
 -- Match the native accountability projection: the delegated reader does not
 -- disclose raw instructions outside its existing authored-instructions gate.
 IF w.created_by_user_id=actor.user_id AND w.household_id IS NULL
 AND w.work_state='open'
 AND w.result_contract_key='ordinary_company_work_worker_attestation_v1'
 AND atlas.person_has_native_ledger_connection_v1(p_organization_id,p_ledger_id,actor.person_id)
 AND NOT EXISTS(SELECT 1 FROM atlas.work_item_context_links c
  WHERE c.organization_id=w.organization_id AND c.work_item_id=w.id
  AND NOT (c.subject_domain='temporal' AND c.subject_kind='occurrence'))
 AND ((w.source_object_type='ledger_connected_direct_task'
   AND w.metadata->>'sourceContract'='ledger_connected_direct_assignment_v1'
   AND w.metadata->>'createdByPersonId'=actor.person_id::text
   AND w.metadata->>'nativeLedgerId'=p_ledger_id::text
   AND w.metadata->>'sourceActionId' LIKE 'composer:%'
   AND w.stable_key='ledger-direct:'||actor.user_id::text||':'||md5(w.metadata->>'sourceActionId'))
  OR (w.source_object_type='ledger_work_intake' AND intake.id IS NOT NULL
   AND intake.submitted_by_person_id=actor.person_id AND intake.source_action_id LIKE 'composer:%'))
 THEN authored_instructions:=w.instructions; END IF;
 IF allocation.id IS NOT NULL THEN
  SELECT coalesce(a.assignee_canonical_person_id,ipr.person_id,om.person_id)
   INTO resolved_person
  FROM atlas.work_allocations a
  LEFT JOIN atlas.organization_memberships om ON om.id=a.assignee_membership_id
   AND om.organization_id=a.organization_id
  LEFT JOIN atlas.institutional_person_records ipr
   ON ipr.id=coalesce(a.assignee_institutional_person_record_id,om.institutional_person_record_id)
   AND ipr.organization_id=a.organization_id
  WHERE a.id=allocation.id AND a.organization_id=p_organization_id;
 END IF;
 RETURN jsonb_build_object('ok',true,'contractVersion','atlas_ledger_work_read_v1',
  'organizationId',p_organization_id,'ledgerId',p_ledger_id,'workItemId',w.id,
  'title',w.title,'instructions',authored_instructions,'workState',w.work_state,
  'sourceObjectType',w.source_object_type,'resultContractKey',w.result_contract_key,
  'intakeId',intake.id,'reviewState',intake.review_state,
  'allocationId',allocation.id,'responsiblePersonId',resolved_person,
  'planId',plan.id,'executionDate',plan.planned_service_date,
  'oneCanonicalWorkIdentity',true);
END
$body$;
REVOKE ALL ON FUNCTION public.shared_atlas_ledger_work_read_service_v1(text,uuid,uuid,uuid)
 FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.shared_atlas_ledger_work_read_service_v1(text,uuid,uuid,uuid)
 TO service_role;
COMMIT;
