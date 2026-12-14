-- HELD: only exact pilot operations, no root membership or employee grant.
BEGIN;
CREATE FUNCTION public.revoke_institutional_pilot_standing_scope_self_api_v1(p_scope_id uuid,p_reason text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $fn$
DECLARE s atlas.company_work_standing_assignment_scopes%ROWTYPE; v_actor uuid;
BEGIN
 IF p_reason IS NULL OR length(btrim(p_reason)) NOT BETWEEN 1 AND 1200 THEN
  RAISE EXCEPTION 'Explicit revocation reason required' USING ERRCODE='22023'; END IF;
 SELECT * INTO s FROM atlas.company_work_standing_assignment_scopes x WHERE x.id=p_scope_id FOR UPDATE;
 IF NOT FOUND OR NOT atlas.is_institutional_pilot_routing_internal_v1(s.organization_id,s.ledger_id)
 OR s.worker_membership_id IS NOT NULL THEN RAISE EXCEPTION 'Pilot scope unavailable' USING ERRCODE='42501'; END IF;
 v_actor:=atlas.pilot_or_legacy_work_operation_actor_internal_v1(s.organization_id,s.ledger_id,'work.standing.revoke',true);
 IF s.proposed_by_person_id IS DISTINCT FROM v_actor OR s.scope_state NOT IN ('proposed','active','revoked')
 THEN RAISE EXCEPTION 'Pilot scope unavailable' USING ERRCODE='42501'; END IF;
 IF s.scope_state='revoked' THEN
  IF s.revocation_reason IS DISTINCT FROM btrim(p_reason) THEN RAISE EXCEPTION 'Revocation already recorded' USING ERRCODE='23505'; END IF;
  RETURN jsonb_build_object('ok',true,'scopeId',s.id,'state','revoked','idempotent',true);
 END IF;
 UPDATE atlas.company_work_standing_assignment_scopes SET scope_state='revoked',revoked_at=clock_timestamp(),
 revoked_by_person_id=v_actor,revocation_reason=btrim(p_reason) WHERE id=s.id;
 RETURN jsonb_build_object('ok',true,'scopeId',s.id,'state','revoked','idempotent',false,'existingWorkUnchanged',true);
END;
$fn$;
-- Narrow manager projection of actual Results on an exact ordinary pilot
-- original. Source-specific and other Subject data are not exposed here.
CREATE FUNCTION public.read_institutional_pilot_original_work_results_self_api_v1(p_organization_id uuid,p_ledger_id uuid,p_work_item_id uuid,p_limit integer DEFAULT 50)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=''
AS $fn$
DECLARE v_actor uuid; v_items jsonb;
BEGIN
 IF NOT atlas.is_institutional_pilot_routing_internal_v1(p_organization_id,p_ledger_id)
 OR p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 100
 THEN RAISE EXCEPTION 'Pilot Work results unavailable' USING ERRCODE='42501'; END IF;
 v_actor:=atlas.pilot_or_legacy_work_operation_actor_internal_v1(p_organization_id,p_ledger_id,'work.result.read',false);
 IF NOT EXISTS(SELECT 1 FROM atlas.work_items w JOIN atlas.company_work_native_ledger_relevance r ON r.work_item_id=w.id
 AND r.organization_id=w.organization_id AND r.ledger_id=p_ledger_id AND r.attribution_state='active' AND r.evidence_kind='owner_attested'
 WHERE w.id=p_work_item_id AND w.organization_id=p_organization_id AND w.household_id IS NULL
 AND w.metadata->>'sourceContract'='today_native_ledger_work_v1' AND w.metadata->>'taskClassification'='ordinary'
 AND w.result_contract_key='ordinary_company_work_worker_attestation_v1')
 OR EXISTS(SELECT 1 FROM atlas.work_item_context_links l WHERE l.work_item_id=p_work_item_id)
 THEN RAISE EXCEPTION 'Pilot Work results unavailable' USING ERRCODE='42501'; END IF;
 SELECT coalesce(jsonb_agg(jsonb_build_object('resultId',x.id,'workItemId',x.work_item_id,'resultKind',x.result_kind,
 'reportedAt',x.reported_at,'note',x.payload->>'note','reporterPersonId',x.metadata->>'authenticatedReporterPersonId')
 ORDER BY x.reported_at DESC,x.id DESC),'[]'::jsonb) INTO v_items
 FROM (SELECT r.* FROM atlas.work_execution_results r WHERE r.organization_id=p_organization_id AND r.work_item_id=p_work_item_id
 AND r.metadata->>'reportMode'='own_work' ORDER BY r.reported_at DESC,r.id DESC LIMIT p_limit) x;
 RETURN jsonb_build_object('ok',true,'workItemId',p_work_item_id,'items',v_items,'originalWorkPreserved',true);
END;
$fn$;
REVOKE ALL ON FUNCTION public.revoke_institutional_pilot_standing_scope_self_api_v1(uuid,text) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.read_institutional_pilot_original_work_results_self_api_v1(uuid,uuid,uuid,integer) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.revoke_institutional_pilot_standing_scope_self_api_v1(uuid,text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.read_institutional_pilot_original_work_results_self_api_v1(uuid,uuid,uuid,integer) TO authenticated;
COMMIT;
