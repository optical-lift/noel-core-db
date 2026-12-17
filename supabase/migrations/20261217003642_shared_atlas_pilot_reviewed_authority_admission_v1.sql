-- HELD companion, not part of the previously accepted operational migration.
-- Private source-custodian commands: a separately authenticated evidence decision
-- is required BEFORE invocation. No caller string, reviewer status, or hash
-- constitutes independent review or permission to execute these commands.
BEGIN;

CREATE FUNCTION atlas.prepare_reviewed_pilot_activation_internal_v1(
 p_case uuid,p_decision uuid,p_reviewer uuid,p_review_source text,
 p_governance uuid,p_governance_sha text,p_model uuid,p_model_sha text,
 p_runtime uuid,p_runtime_sha text,p_model_text text,p_expires_at timestamptz
) RETURNS jsonb LANGUAGE plpgsql SECURITY INVOKER SET search_path=''
AS $fn$
DECLARE c atlas.implementation_cases%ROWTYPE;
 rr reality.responsibility_relations%ROWTYPE;
 v_scope jsonb; v_basis jsonb; v_result jsonb;
BEGIN
 IF p_case IS NULL OR p_decision IS NULL OR p_reviewer IS NULL
 OR coalesce(length(btrim(p_review_source)),0) NOT BETWEEN 1 AND 1000
 OR p_governance IS NULL OR p_model IS NULL OR p_runtime IS NULL
 OR p_governance=p_model OR p_governance=p_runtime OR p_model=p_runtime
 OR p_governance_sha IS NULL OR p_governance_sha !~ '^[0-9a-f]{64}$'
 OR p_model_sha IS NULL OR p_model_sha !~ '^[0-9a-f]{64}$'
 OR p_runtime_sha IS NULL OR p_runtime_sha !~ '^[0-9a-f]{64}$'
 OR p_governance_sha=p_model_sha OR p_governance_sha=p_runtime_sha OR p_model_sha=p_runtime_sha
 OR coalesce(length(btrim(p_model_text)),0) NOT BETWEEN 1 AND 6000
 OR p_expires_at IS NULL OR p_expires_at<=clock_timestamp()
 OR p_expires_at>clock_timestamp()+interval '30 days'
 THEN RAISE EXCEPTION 'Exact reviewed activation evidence required' USING ERRCODE='22023'; END IF;
 SELECT * INTO c FROM atlas.implementation_cases i WHERE i.id=p_case AND i.case_origin='institutional_pilot' FOR UPDATE;
 IF NOT FOUND OR c.state<>'in_implementation' OR c.pilot_sponsor_decision IS DISTINCT FROM 'accepted'
 OR c.pilot_native_onboarding_id IS NULL OR p_decision=c.pilot_approval_id
 OR p_reviewer IS DISTINCT FROM c.pilot_practitioner_person_id OR p_reviewer=c.pilot_sponsor_person_id
 OR NOT atlas.institutional_pilot_practitioner_current_internal_v1(c.pilot_practitioner_auth_id,p_reviewer)
 THEN RAISE EXCEPTION 'Reviewed pilot activation unavailable' USING ERRCODE='42501'; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('reviewed-institutional-pilot-decision:'||p_decision::text,0));
 v_scope:=jsonb_build_object('implementationCaseId',c.id,'boundaryKey',c.pilot_boundary_key);
 v_basis:=jsonb_build_object('decisionId',p_decision,'implementationCaseId',c.id,'pilotApprovalId',c.pilot_approval_id,
  'reviewerPersonId',p_reviewer,'reviewSource',btrim(p_review_source),
  'governanceEvidenceId',p_governance,'governanceSha256',p_governance_sha,
  'operatingModelEvidenceId',p_model,'operatingModelSha256',p_model_sha,
  'runtimeEvidenceId',p_runtime,'runtimeSha256',p_runtime_sha,
  'operatingModel',btrim(p_model_text),'activationExpiresAtEpoch',extract(epoch from p_expires_at));
 IF EXISTS(SELECT 1 FROM reality.responsibility_relations x
  WHERE x.establishment_basis->>'decisionId'=p_decision::text
  AND (x.carrier_person_entity_id IS DISTINCT FROM c.pilot_sponsor_person_id
   OR x.responsibility_key<>'institutional_ledger_establishment' OR x.scope IS DISTINCT FROM v_scope
   OR x.establishment_basis IS DISTINCT FROM v_basis))
 THEN RAISE EXCEPTION 'Decision already used for different authority' USING ERRCODE='23505'; END IF;
 IF (SELECT count(*) FROM reality.responsibility_relations x
 WHERE x.carrier_person_entity_id=c.pilot_sponsor_person_id AND x.responsibility_key='institutional_ledger_establishment'
 AND x.jurisdiction_kind='entity' AND x.jurisdiction_entity_id=c.pilot_subject_entity_id
 AND x.relation_state IN ('active','paused'))>1
 THEN RAISE EXCEPTION 'Multiple existing authority relations require reconciliation' USING ERRCODE='23505'; END IF;
 SELECT * INTO rr FROM reality.responsibility_relations x
 WHERE x.carrier_person_entity_id=c.pilot_sponsor_person_id AND x.responsibility_key='institutional_ledger_establishment'
 AND x.jurisdiction_kind='entity' AND x.jurisdiction_entity_id=c.pilot_subject_entity_id
 AND x.relation_state IN ('active','paused') FOR UPDATE;
 IF FOUND THEN
  IF rr.relation_state<>'active' OR rr.establishment_kind<>'reviewed_institutional_pilot_activation_v1'
  OR rr.source_person_entity_id IS DISTINCT FROM p_reviewer OR rr.scope IS DISTINCT FROM v_scope
  OR rr.establishment_basis IS DISTINCT FROM v_basis
  OR rr.permitted_operations IS DISTINCT FROM ARRAY['ledger.initial_activation.consent']::text[]
  THEN RAISE EXCEPTION 'Existing governing relation requires reconciliation' USING ERRCODE='23505'; END IF;
 ELSE
  IF EXISTS(SELECT 1 FROM reality.responsibility_relations x WHERE x.establishment_basis->>'decisionId'=p_decision::text)
  THEN RAISE EXCEPTION 'Ended decision cannot be replayed' USING ERRCODE='23505'; END IF;
  INSERT INTO reality.responsibility_relations(carrier_person_entity_id,responsibility_key,title,jurisdiction_kind,
   jurisdiction_entity_id,permitted_operations,scope,establishment_kind,source_person_entity_id,establishment_basis)
  VALUES(c.pilot_sponsor_person_id,'institutional_ledger_establishment','Reviewed bounded Ledger establishment',
   'entity',c.pilot_subject_entity_id,ARRAY['ledger.initial_activation.consent'],v_scope,
   'reviewed_institutional_pilot_activation_v1',p_reviewer,v_basis) RETURNING * INTO rr;
 END IF;
 -- Existing canonical case/claim/participant and activation-review checks are
 -- mandatory; a failure rolls back the relation in the same transaction.
 v_result:=atlas.prepare_institutional_pilot_activation_review_internal_v1(c.id,rr.id,
  p_governance,p_governance_sha,p_model,p_model_sha,p_runtime,p_runtime_sha,
  p_review_source,p_model_text,p_expires_at);
 IF v_result->>'ok' IS DISTINCT FROM 'true' THEN RAISE EXCEPTION 'Activation review failed' USING ERRCODE='23514'; END IF;
 RETURN v_result||jsonb_build_object('governingRelationId',rr.id,'operationalAuthorityGranted',false);
END;
$fn$;

CREATE FUNCTION atlas.admit_reviewed_pilot_operations_internal_v1(
 p_case uuid,p_decision uuid,p_reviewer uuid,p_review_source text,
 p_operations text[],p_valid_until timestamptz
) RETURNS jsonb LANGUAGE plpgsql SECURITY INVOKER SET search_path=''
AS $fn$
DECLARE c atlas.implementation_cases%ROWTYPE; a atlas.institutional_pilot_activation_reviews%ROWTYPE;
 governing reality.responsibility_relations%ROWTYPE; rr reality.responsibility_relations%ROWTYPE;
 v_ops text[]; v_scope jsonb; v_basis jsonb; op text; v_replay boolean:=false;
BEGIN
 IF p_case IS NULL OR p_decision IS NULL OR p_reviewer IS NULL
 OR coalesce(length(btrim(p_review_source)),0) NOT BETWEEN 1 AND 1000
 OR p_operations IS NULL OR cardinality(p_operations) NOT BETWEEN 1 AND 10
 OR EXISTS(SELECT 1 FROM unnest(p_operations) x WHERE x IS NULL OR x NOT IN
 ('ledger.connection.propose','ledger.connection.withdraw','work.standing.propose','work.standing.revoke',
 'work.create','work.assign','work.read','work.comment.read','work.comment.write','work.result.read'))
 OR p_valid_until IS NULL OR p_valid_until<=clock_timestamp()
 OR p_valid_until>clock_timestamp()+interval '30 days'
 THEN RAISE EXCEPTION 'Exact bounded operational decision required' USING ERRCODE='22023'; END IF;
 SELECT array_agg(DISTINCT x ORDER BY x) INTO v_ops FROM unnest(p_operations) x;
 IF cardinality(v_ops)<>cardinality(p_operations) THEN RAISE EXCEPTION 'Duplicate permitted operation' USING ERRCODE='22023'; END IF;
 SELECT * INTO c FROM atlas.implementation_cases i WHERE i.id=p_case AND i.case_origin='institutional_pilot' FOR UPDATE;
 IF NOT FOUND OR c.state<>'partially_active' OR p_decision=c.pilot_approval_id
 OR p_reviewer IS DISTINCT FROM c.pilot_practitioner_person_id OR p_reviewer=c.pilot_sponsor_person_id
 THEN RAISE EXCEPTION 'Reviewed pilot operations unavailable' USING ERRCODE='42501'; END IF;
 SELECT * INTO a FROM atlas.institutional_pilot_activation_reviews r WHERE r.implementation_case_id=c.id
 AND r.activated_ledger_id IS NOT NULL AND r.routing_organization_id IS NOT NULL
 AND r.sponsor_decision='accepted' AND r.withdrawn_at IS NULL FOR UPDATE;
 IF NOT FOUND OR a.expires_at<=clock_timestamp() THEN RAISE EXCEPTION 'Current activation review required' USING ERRCODE='42501'; END IF;
 c:=atlas.pilot_activation_source_current_internal_v1(c.id,a.governing_relation_id);
 SELECT * INTO STRICT governing FROM reality.responsibility_relations x WHERE x.id=a.governing_relation_id FOR SHARE;
 IF governing.establishment_kind<>'reviewed_institutional_pilot_activation_v1'
 OR governing.establishment_basis->>'decisionId'=p_decision::text
 OR governing.establishment_basis->>'governanceEvidenceId' IS DISTINCT FROM a.governance_evidence_id::text
 OR governing.establishment_basis->>'governanceSha256' IS DISTINCT FROM a.governance_sha256
 OR governing.establishment_basis->>'operatingModelEvidenceId' IS DISTINCT FROM a.operating_model_evidence_id::text
 OR governing.establishment_basis->>'operatingModelSha256' IS DISTINCT FROM a.operating_model_sha256
 OR governing.establishment_basis->>'runtimeEvidenceId' IS DISTINCT FROM a.runtime_evidence_id::text
 OR governing.establishment_basis->>'runtimeSha256' IS DISTINCT FROM a.runtime_sha256
 THEN RAISE EXCEPTION 'Reviewed activation evidence correspondence required' USING ERRCODE='42501'; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('reviewed-institutional-pilot-decision:'||p_decision::text,0));
 v_scope:=jsonb_build_object('implementationCaseId',c.id,'boundaryKey',c.pilot_boundary_key,
  'ledgerId',a.activated_ledger_id,'organizationId',a.routing_organization_id);
 v_basis:=jsonb_build_object('decisionId',p_decision,'implementationCaseId',c.id,'activationReviewId',a.id,
  'governingRelationId',governing.id,'reviewerPersonId',p_reviewer,'reviewSource',btrim(p_review_source),
  'permittedOperations',v_ops,'validUntilEpoch',extract(epoch from p_valid_until));
 IF EXISTS(SELECT 1 FROM reality.responsibility_relations x WHERE x.establishment_basis->>'decisionId'=p_decision::text
  AND (x.carrier_person_entity_id IS DISTINCT FROM c.pilot_sponsor_person_id OR x.responsibility_key<>'institutional_pilot_operations'
   OR x.scope IS DISTINCT FROM v_scope OR x.establishment_basis IS DISTINCT FROM v_basis))
 THEN RAISE EXCEPTION 'Decision already used for different authority' USING ERRCODE='23505'; END IF;
 IF (SELECT count(*) FROM reality.responsibility_relations x
 WHERE x.carrier_person_entity_id=c.pilot_sponsor_person_id AND x.responsibility_key='institutional_pilot_operations'
 AND x.jurisdiction_kind='entity' AND x.jurisdiction_entity_id=c.pilot_subject_entity_id
 AND x.relation_state IN ('active','paused'))>1
 THEN RAISE EXCEPTION 'Multiple existing authority relations require reconciliation' USING ERRCODE='23505'; END IF;
 SELECT * INTO rr FROM reality.responsibility_relations x WHERE x.carrier_person_entity_id=c.pilot_sponsor_person_id
 AND x.responsibility_key='institutional_pilot_operations' AND x.jurisdiction_kind='entity'
 AND x.jurisdiction_entity_id=c.pilot_subject_entity_id AND x.relation_state IN ('active','paused') FOR UPDATE;
 IF FOUND THEN
  IF rr.relation_state<>'active' OR rr.establishment_kind<>'reviewed_institutional_pilot_operations_v1'
  OR rr.source_person_entity_id IS DISTINCT FROM p_reviewer OR rr.scope IS DISTINCT FROM v_scope
  OR rr.establishment_basis IS DISTINCT FROM v_basis OR rr.permitted_operations IS DISTINCT FROM v_ops
  THEN RAISE EXCEPTION 'Existing operational authority requires reconciliation' USING ERRCODE='23505'; END IF;
  v_replay:=true;
 ELSE
  IF EXISTS(SELECT 1 FROM reality.responsibility_relations x WHERE x.establishment_basis->>'decisionId'=p_decision::text)
  THEN RAISE EXCEPTION 'Ended decision cannot be replayed' USING ERRCODE='23505'; END IF;
  INSERT INTO reality.responsibility_relations(carrier_person_entity_id,responsibility_key,title,jurisdiction_kind,
   jurisdiction_entity_id,permitted_operations,scope,establishment_kind,source_person_entity_id,establishment_basis)
  VALUES(c.pilot_sponsor_person_id,'institutional_pilot_operations','Reviewed bounded institutional operations',
   'entity',c.pilot_subject_entity_id,v_ops,v_scope,'reviewed_institutional_pilot_operations_v1',p_reviewer,v_basis)
   RETURNING * INTO rr;
 END IF;
 FOREACH op IN ARRAY v_ops LOOP
  IF atlas.pilot_operation_relation_internal_v1(a.routing_organization_id,a.activated_ledger_id,c.pilot_sponsor_person_id,op) IS DISTINCT FROM rr.id
  THEN RAISE EXCEPTION 'Exact operational relation did not resolve' USING ERRCODE='23514'; END IF;
 END LOOP;
 RETURN jsonb_build_object('ok',true,'relationId',rr.id,'ledgerId',a.activated_ledger_id,
  'organizationId',a.routing_organization_id,'permittedOperations',v_ops,'validUntil',p_valid_until,'idempotent',v_replay);
END;
$fn$;
REVOKE ALL ON FUNCTION atlas.prepare_reviewed_pilot_activation_internal_v1(uuid,uuid,uuid,text,uuid,text,uuid,text,uuid,text,text,timestamptz)
 FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION atlas.admit_reviewed_pilot_operations_internal_v1(uuid,uuid,uuid,text,text[],timestamptz)
 FROM PUBLIC,anon,authenticated,service_role;

-- Preserve all existing resolver admission conditions. Only a reviewed,
-- currently unexpired operational relation is admitted by the pilot adapter.
DO $preimage$
BEGIN
 IF (SELECT prosrc FROM pg_proc WHERE oid=to_regprocedure('atlas.pilot_operation_relation_internal_v1(uuid,uuid,uuid,text)'))
 IS DISTINCT FROM $prior$
 SELECT atlas.native_ledger_operation_relation_internal_v1(p_org,p_ledger,p_person,p_operation,
 'institutional_pilot_operations',jsonb_build_object('implementationCaseId',c.id,'boundaryKey',c.pilot_boundary_key,
 'ledgerId',p_ledger,'organizationId',p_org))
 FROM atlas.institutional_pilot_activation_reviews r
 JOIN atlas.implementation_cases c ON c.id=r.implementation_case_id
 JOIN ledger.ledgers nl ON nl.id=r.activated_ledger_id AND nl.subject_entity_id=c.pilot_subject_entity_id
 JOIN atlas.ledger_organization_participations lop ON lop.ledger_id=nl.id AND lop.organization_id=r.routing_organization_id
 AND lop.participation_kind='governing' AND lop.is_compatibility_primary AND lop.status='active' AND lop.ended_at IS NULL
 WHERE r.activated_ledger_id=p_ledger AND r.routing_organization_id=p_org
 AND r.sponsor_decision='accepted' AND r.withdrawn_at IS NULL AND c.state='partially_active'
 AND c.pilot_sponsor_person_id=p_person
 AND p_operation IN ('ledger.connection.propose','ledger.connection.withdraw','work.standing.propose','work.standing.revoke',
 'work.create','work.assign','work.read','work.comment.read','work.comment.write','work.result.read')
 LIMIT 1;
$prior$
 THEN RAISE EXCEPTION 'Accepted pilot resolver source drift' USING ERRCODE='23514'; END IF;
END;
$preimage$;
CREATE OR REPLACE FUNCTION atlas.pilot_operation_relation_internal_v1(p_org uuid,p_ledger uuid,p_person uuid,p_operation text)
RETURNS uuid LANGUAGE sql STABLE SECURITY DEFINER SET search_path=''
AS $fn$
 SELECT rr.id
 FROM atlas.institutional_pilot_activation_reviews r
 JOIN atlas.implementation_cases c ON c.id=r.implementation_case_id
 JOIN ledger.ledgers nl ON nl.id=r.activated_ledger_id AND nl.subject_entity_id=c.pilot_subject_entity_id
 JOIN atlas.ledger_organization_participations lop ON lop.ledger_id=nl.id AND lop.organization_id=r.routing_organization_id
 AND lop.participation_kind='governing' AND lop.is_compatibility_primary AND lop.status='active' AND lop.ended_at IS NULL
 JOIN reality.responsibility_relations rr ON rr.id=atlas.native_ledger_operation_relation_internal_v1(p_org,p_ledger,p_person,p_operation,
 'institutional_pilot_operations',jsonb_build_object('implementationCaseId',c.id,'boundaryKey',c.pilot_boundary_key,
 'ledgerId',p_ledger,'organizationId',p_org))
 WHERE rr.establishment_kind='reviewed_institutional_pilot_operations_v1'
 AND rr.establishment_basis->>'activationReviewId'=r.id::text
 AND rr.establishment_basis->>'implementationCaseId'=c.id::text
 AND rr.establishment_basis->>'governingRelationId'=r.governing_relation_id::text
 AND rr.source_person_entity_id=c.pilot_practitioner_person_id
 AND jsonb_typeof(rr.establishment_basis->'permittedOperations')='array'
 AND (rr.establishment_basis->'permittedOperations') ? p_operation
 AND CASE WHEN jsonb_typeof(rr.establishment_basis->'validUntilEpoch')='number'
     THEN (rr.establishment_basis->>'validUntilEpoch')::numeric>extract(epoch from now())
     ELSE false END
 AND r.activated_ledger_id=p_ledger AND r.routing_organization_id=p_org
 AND r.sponsor_decision='accepted' AND r.withdrawn_at IS NULL AND c.state='partially_active'
 AND c.pilot_sponsor_person_id=p_person
 AND p_operation IN ('ledger.connection.propose','ledger.connection.withdraw','work.standing.propose','work.standing.revoke',
 'work.create','work.assign','work.read','work.comment.read','work.comment.write','work.result.read')
 LIMIT 1;
$fn$;
REVOKE ALL ON FUNCTION atlas.pilot_operation_relation_internal_v1(uuid,uuid,uuid,text)
 FROM PUBLIC,anon,authenticated,service_role;
COMMIT;
