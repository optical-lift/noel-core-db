-- Exact preimage from the already accepted held operational source, not live root.
BEGIN;
DO $standing_preimage$
BEGIN
 IF (SELECT prosrc FROM pg_proc WHERE oid=to_regprocedure('atlas.native_ledger_standing_scopes_self_api_v1()')) IS DISTINCT FROM $prior_body$
DECLARE
 v_self uuid:=atlas.current_person_id_v1();
 v_incoming jsonb;
 v_outgoing jsonb;
BEGIN
 IF auth.uid() IS NULL OR v_self IS NULL THEN
   RAISE EXCEPTION 'Signed-in canonical Person required' USING ERRCODE='42501';
 END IF;
 SELECT coalesce(jsonb_agg(jsonb_build_object(
   'scopeId',s.id,'organizationId',s.organization_id,
   'ledgerId',s.ledger_id,'workerPersonId',s.worker_person_id,
   'organizationUnitId',s.organization_unit_id,'operationClass',s.covered_operation_class,
   'coveredWorkItemId',s.covered_work_item_id,'coverageMode',s.coverage_mode,
   'proposalTerms',s.proposal_terms,
   'state',s.scope_state,'acceptedAt',s.accepted_at,'validUntil',s.valid_until)
   ORDER BY s.proposed_at,s.id),'[]'::jsonb) INTO v_incoming
 FROM atlas.company_work_standing_assignment_scopes s
 WHERE s.worker_person_id=v_self AND s.worker_membership_id IS NULL
   AND s.scope_state IN ('proposed','active')
   AND atlas.person_has_native_ledger_connection_v1(
     s.organization_id,s.ledger_id,v_self)
   AND (NOT atlas.is_institutional_pilot_routing_internal_v1(s.organization_id,s.ledger_id)
    OR (atlas.pilot_signed_session_current_internal_v1() AND (s.valid_until IS NULL OR s.valid_until>now()) AND atlas.pilot_operation_relation_internal_v1(s.organization_id,s.ledger_id,s.proposed_by_person_id,'work.standing.propose') IS NOT NULL));
 SELECT coalesce(jsonb_agg(jsonb_build_object(
   'scopeId',s.id,'organizationId',s.organization_id,
   'ledgerId',s.ledger_id,'workerPersonId',s.worker_person_id,
   'organizationUnitId',s.organization_unit_id,'operationClass',s.covered_operation_class,
   'coveredWorkItemId',s.covered_work_item_id,'coverageMode',s.coverage_mode,
   'proposalTerms',s.proposal_terms,
   'state',s.scope_state,'acceptedAt',s.accepted_at,'validUntil',s.valid_until)
   ORDER BY s.proposed_at,s.id),'[]'::jsonb) INTO v_outgoing
 FROM atlas.company_work_standing_assignment_scopes s
 WHERE s.proposed_by_person_id=v_self AND s.worker_membership_id IS NULL
   AND s.scope_state IN ('proposed','active')
   AND (NOT atlas.is_institutional_pilot_routing_internal_v1(s.organization_id,s.ledger_id)
     OR (atlas.pilot_signed_session_current_internal_v1() AND atlas.pilot_operation_relation_internal_v1(s.organization_id,s.ledger_id,v_self,'work.standing.propose') IS NOT NULL));
 RETURN jsonb_build_object(
  'ok',true,'contractVersion','native_ledger_standing_scope_v1',
  'incoming',v_incoming,'outgoing',v_outgoing,
  'standingAcceptanceIsNotWorkAcceptance',true);
END
$prior_body$ THEN
  RAISE EXCEPTION 'Accepted standing reader source drift' USING ERRCODE='23514';
 END IF;
END;
$standing_preimage$;
CREATE OR REPLACE FUNCTION atlas.native_ledger_standing_scopes_self_api_v1()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
 v_self uuid:=atlas.current_person_id_v1();
 v_incoming jsonb;
 v_outgoing jsonb;
BEGIN
 IF auth.uid() IS NULL OR v_self IS NULL THEN
   RAISE EXCEPTION 'Signed-in canonical Person required' USING ERRCODE='42501';
 END IF;
 SELECT coalesce(jsonb_agg(jsonb_build_object(
   'scopeId',s.id,'organizationId',s.organization_id,
   'ledgerId',s.ledger_id,'workerPersonId',s.worker_person_id,
   'organizationUnitId',s.organization_unit_id,'operationClass',s.covered_operation_class,
   'coveredWorkItemId',s.covered_work_item_id,'coverageMode',s.coverage_mode,
   'proposalTerms',s.proposal_terms,
   'state',s.scope_state,'acceptedAt',s.accepted_at,'validUntil',s.valid_until)
   ORDER BY s.proposed_at,s.id),'[]'::jsonb) INTO v_incoming
 FROM atlas.company_work_standing_assignment_scopes s
 WHERE s.worker_person_id=v_self AND s.worker_membership_id IS NULL
   AND s.scope_state IN ('proposed','active')
   AND atlas.person_has_native_ledger_connection_v1(
     s.organization_id,s.ledger_id,v_self)
   AND (NOT atlas.is_institutional_pilot_routing_internal_v1(s.organization_id,s.ledger_id)
    OR (atlas.pilot_signed_session_current_internal_v1() AND (s.valid_until IS NULL OR s.valid_until>now()) AND atlas.pilot_operation_relation_internal_v1(s.organization_id,s.ledger_id,s.proposed_by_person_id,'work.standing.propose') IS NOT NULL));
 SELECT coalesce(jsonb_agg(jsonb_build_object(
   'scopeId',s.id,'organizationId',s.organization_id,
   'ledgerId',s.ledger_id,'workerPersonId',s.worker_person_id,
   'organizationUnitId',s.organization_unit_id,'operationClass',s.covered_operation_class,
   'coveredWorkItemId',s.covered_work_item_id,'coverageMode',s.coverage_mode,
   'proposalTerms',s.proposal_terms,
   'state',s.scope_state,'acceptedAt',s.accepted_at,'validUntil',s.valid_until) ||
   CASE WHEN atlas.is_institutional_pilot_routing_internal_v1(s.organization_id,s.ledger_id)
    THEN jsonb_build_object('authorityKind','institutional_pilot_operational_read',
      'standingAssignmentPermitted',s.scope_state='active' AND s.accepted_at IS NOT NULL
        AND s.coverage_mode='ledger_all_work' AND (s.valid_until IS NULL OR s.valid_until>now())
        AND atlas.person_has_native_ledger_connection_v1(s.organization_id,s.ledger_id,s.worker_person_id)
        AND atlas.pilot_operation_relation_internal_v1(s.organization_id,s.ledger_id,v_self,'work.create') IS NOT NULL
        AND atlas.pilot_operation_relation_internal_v1(s.organization_id,s.ledger_id,v_self,'work.assign') IS NOT NULL,
      'workerName',CASE WHEN atlas.pilot_operation_relation_internal_v1(s.organization_id,s.ledger_id,v_self,'work.read') IS NOT NULL
        THEN (SELECT e.display_name FROM reality.entities e WHERE e.id=s.worker_person_id AND e.entity_kind='person' AND e.identity_state='canonical')
        ELSE NULL END)
    ELSE '{}'::jsonb END
   ORDER BY s.proposed_at,s.id),'[]'::jsonb) INTO v_outgoing
 FROM atlas.company_work_standing_assignment_scopes s
 WHERE s.proposed_by_person_id=v_self AND s.worker_membership_id IS NULL
   AND s.scope_state IN ('proposed','active')
   AND (NOT atlas.is_institutional_pilot_routing_internal_v1(s.organization_id,s.ledger_id)
     OR (atlas.pilot_signed_session_current_internal_v1() AND atlas.pilot_operation_relation_internal_v1(s.organization_id,s.ledger_id,v_self,'work.standing.propose') IS NOT NULL));
 RETURN jsonb_build_object(
  'ok',true,'contractVersion','native_ledger_standing_scope_v1',
  'incoming',v_incoming,'outgoing',v_outgoing,
  'standingAcceptanceIsNotWorkAcceptance',true);
END
$function$;
COMMIT;
