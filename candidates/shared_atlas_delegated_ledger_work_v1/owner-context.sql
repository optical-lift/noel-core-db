-- HELD actor-bound counterpart of native_intake_responsibility_owner_context_v1.
-- The signed native function and its ACL remain untouched.
CREATE FUNCTION atlas.native_intake_responsibility_owner_operation_core_v1(
 p_actor_user_id uuid,p_actor_principal_id uuid,
 p_organization_id uuid,p_ledger_id uuid,p_work_item_id uuid)
RETURNS uuid LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path=''
AS $body$
DECLARE v_owner uuid;
BEGIN
 SELECT c.person_id INTO STRICT v_owner
 FROM atlas.operational_ledger_work_context_v1(
  p_actor_user_id,p_actor_principal_id,p_ledger_id) c
 WHERE c.organization_id=p_organization_id;
 IF NOT atlas.person_has_native_ledger_connection_v1(p_organization_id,p_ledger_id,v_owner)
 OR NOT EXISTS(
  SELECT 1 FROM atlas.work_items w
  JOIN atlas.ledger_work_intakes i ON i.id=w.source_object_id
   AND i.work_item_id=w.id AND i.organization_id=w.organization_id
   AND i.ledger_id=p_ledger_id AND i.review_state='accepted_for_ledger'
  JOIN atlas.company_work_native_ledger_relevance rel
   ON rel.work_item_id=w.id AND rel.organization_id=w.organization_id
   AND rel.ledger_id=i.ledger_id AND rel.attribution_state='active'
   AND rel.evidence_kind='participant_attested'
   AND rel.established_by_person_id=i.submitted_by_person_id
  WHERE w.id=p_work_item_id AND w.organization_id=p_organization_id
   AND w.work_state='open' AND w.source_object_type='ledger_work_intake'
   AND w.metadata->>'sourceContract'='ledger_work_intake_v1'
   AND w.result_contract_key='ordinary_company_work_worker_attestation_v1'
   AND EXISTS(SELECT 1 FROM atlas.work_result_contract_policies policy
    WHERE policy.contract_key=w.result_contract_key AND policy.active
    AND policy.source_domain='organization' AND policy.acceptance_mode='worker_attestation')
 ) THEN RAISE EXCEPTION 'Exact accepted ordinary native Ledger intake required'
   USING ERRCODE='42501'; END IF;
 RETURN v_owner;
END
$body$;
REVOKE ALL ON FUNCTION atlas.native_intake_responsibility_owner_operation_core_v1(uuid,uuid,uuid,uuid,uuid)
 FROM PUBLIC,anon,authenticated,service_role;
