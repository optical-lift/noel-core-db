-- HELD: signed evidence submission and independent custody decision.
-- No real case, custodian, evidence or authority is seeded. Existing private
-- reviewed-admission operations remain the sole responsibility writers.
BEGIN;
CREATE TABLE atlas.pilot_evidence_review_packets_v1(
 id uuid PRIMARY KEY,
 implementation_case_id uuid NOT NULL REFERENCES atlas.implementation_cases(id) ON DELETE RESTRICT,
 phase text NOT NULL CHECK(phase IN ('activation','operations')),
 submitted_by_auth_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT,
 submitted_by_person_id uuid NOT NULL REFERENCES reality.entities(id) ON DELETE RESTRICT,
 payload jsonb NOT NULL CHECK(jsonb_typeof(payload)='object'),
 submitted_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 decision text CHECK(decision IN ('admit','decline')),
 decision_basis text CHECK(length(btrim(decision_basis)) BETWEEN 1 AND 1000),
 decided_by_person_id uuid REFERENCES reality.entities(id) ON DELETE RESTRICT,
 custody_relation_id uuid REFERENCES reality.responsibility_relations(id) ON DELETE RESTRICT,
 decided_at timestamptz,
 receipt jsonb CHECK(receipt IS NULL OR jsonb_typeof(receipt)='object'),
 CHECK((decision IS NULL AND decision_basis IS NULL AND decided_by_person_id IS NULL
 AND custody_relation_id IS NULL AND decided_at IS NULL AND receipt IS NULL)
 OR (decision IS NOT NULL AND decision_basis IS NOT NULL AND decided_by_person_id IS NOT NULL
 AND decided_by_person_id<>submitted_by_person_id AND custody_relation_id IS NOT NULL
 AND decided_at IS NOT NULL AND receipt IS NOT NULL))
);
ALTER TABLE atlas.pilot_evidence_review_packets_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE atlas.pilot_evidence_review_packets_v1 FROM PUBLIC,anon,authenticated,service_role;
CREATE UNIQUE INDEX pilot_one_pending_review_v1 ON atlas.pilot_evidence_review_packets_v1(implementation_case_id,phase) WHERE decision IS NULL;

-- The custodian must already carry a separately established exact Reality
-- relation. Assignment to a case, technical access and source hashes do not
-- establish it. This candidate deliberately has no bootstrap writer.
CREATE FUNCTION atlas.pilot_evidence_review_context_internal_v1(p_case uuid,p_phase text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=''
AS $fn$
DECLARE c atlas.implementation_cases%ROWTYPE; actor uuid; person uuid; rel uuid; role_name text;
 op text; required_scope jsonb;
BEGIN
 IF p_phase IS NULL OR p_phase NOT IN ('activation','operations') THEN
  RAISE EXCEPTION 'Invalid review phase' USING ERRCODE='22023'; END IF;
 actor:=atlas.existing_person_claim_signed_actor_v1();
 person:=atlas.current_person_id_v1();
 IF NOT atlas.institutional_pilot_actor_current_internal_v1(actor,person) THEN
  RAISE EXCEPTION 'Review unavailable' USING ERRCODE='42501'; END IF;
 SELECT * INTO c FROM atlas.implementation_cases x WHERE x.id=p_case AND x.case_origin='institutional_pilot'
 AND x.state IN ('in_implementation','partially_active') AND x.pilot_sponsor_decision='accepted' FOR UPDATE;
 IF NOT FOUND OR c.pilot_native_onboarding_id IS NULL
 OR NOT atlas.institutional_pilot_actor_current_internal_v1(c.pilot_sponsor_auth_id,c.pilot_sponsor_person_id)
 OR NOT atlas.institutional_pilot_practitioner_current_internal_v1(c.pilot_practitioner_auth_id,c.pilot_practitioner_person_id)
 THEN RAISE EXCEPTION 'Review unavailable' USING ERRCODE='42501'; END IF;
 IF NOT EXISTS(SELECT 1 FROM atlas.implementation_case_participants p WHERE p.implementation_case_id=c.id
 AND p.relationship_kind='practitioner' AND p.human_user_id=c.pilot_practitioner_auth_id AND p.active AND p.ended_at IS NULL)
 OR NOT EXISTS(SELECT 1 FROM atlas.implementation_case_participants p WHERE p.implementation_case_id=c.id
 AND p.relationship_kind='setup_sponsor' AND p.human_user_id=c.pilot_sponsor_auth_id AND p.active AND p.ended_at IS NULL AND p.verified_at IS NOT NULL)
 THEN RAISE EXCEPTION 'Review unavailable' USING ERRCODE='42501'; END IF;
 IF actor=c.pilot_practitioner_auth_id AND person=c.pilot_practitioner_person_id THEN role_name:='practitioner';
 ELSIF person<>c.pilot_sponsor_person_id AND person<>c.pilot_practitioner_person_id THEN
  op:=CASE p_phase WHEN 'activation' THEN 'pilot.activation.review.admit' ELSE 'pilot.operations.review.admit' END;
  required_scope:=jsonb_build_object('implementationCaseId',c.id,'boundaryKey',c.pilot_boundary_key);
  rel:=reality.resolve_responsibility_relation_v1(person,'institutional_pilot_evidence_custody',op,
    'entity',c.pilot_subject_entity_id,NULL,required_scope);
  IF rel IS NULL THEN RAISE EXCEPTION 'Review unavailable' USING ERRCODE='42501'; END IF;
  PERFORM 1 FROM reality.responsibility_relations x WHERE x.id=rel FOR SHARE;
  IF NOT FOUND OR reality.resolve_responsibility_relation_v1(person,'institutional_pilot_evidence_custody',op,
    'entity',c.pilot_subject_entity_id,NULL,required_scope) IS DISTINCT FROM rel
  THEN RAISE EXCEPTION 'Review unavailable' USING ERRCODE='42501'; END IF;
  role_name:='custodian';
 ELSE RAISE EXCEPTION 'Review unavailable' USING ERRCODE='42501'; END IF;
 RETURN jsonb_build_object('role',role_name,'authId',actor,'personId',person,'custodyRelationId',rel,
   'caseState',c.state,'boundary',c.pilot_boundary_description);
END;
$fn$;

-- Normalize the exact versioned source envelope; no free-form actor or target
-- identity fields are accepted. References/digests do not prove their contents.
CREATE FUNCTION atlas.normalize_pilot_evidence_packet_internal_v1(p_phase text,p_payload jsonb)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path=''
AS $fn$
DECLARE expires timestamptz; source_text text; model_text text; ids uuid[]; digests text[]; ops text[];
BEGIN
 IF jsonb_typeof(p_payload) IS DISTINCT FROM 'object' THEN
  RAISE EXCEPTION 'Exact evidence packet required' USING ERRCODE='22023'; END IF;
 source_text:=btrim(p_payload->>'reviewSource');
 expires:=(p_payload->>'validUntil')::timestamptz;
 IF coalesce(length(source_text),0) NOT BETWEEN 1 AND 1000 OR expires IS NULL
 THEN RAISE EXCEPTION 'Review source and explicit expiration required' USING ERRCODE='22023'; END IF;
 IF p_phase='activation' THEN
  IF (SELECT count(*) FROM jsonb_object_keys(p_payload))<>9
  OR NOT (p_payload ?& ARRAY['reviewSource','validUntil','governanceId','governanceSha256','modelId','modelSha256','runtimeId','runtimeSha256','operatingModel'])
  THEN RAISE EXCEPTION 'Exact activation packet required' USING ERRCODE='22023'; END IF;
  ids:=ARRAY[(p_payload->>'governanceId')::uuid,(p_payload->>'modelId')::uuid,(p_payload->>'runtimeId')::uuid];
  digests:=ARRAY[p_payload->>'governanceSha256',p_payload->>'modelSha256',p_payload->>'runtimeSha256'];
  model_text:=btrim(p_payload->>'operatingModel');
  IF EXISTS(SELECT 1 FROM unnest(ids) x WHERE x IS NULL)
  OR (SELECT count(DISTINCT x) FROM unnest(ids) x)<>3
  OR EXISTS(SELECT 1 FROM unnest(digests) x WHERE x IS NULL OR x !~ '^[0-9a-f]{64}$')
  OR (SELECT count(DISTINCT x) FROM unnest(digests) x)<>3
  OR coalesce(length(model_text),0) NOT BETWEEN 1 AND 6000
  THEN RAISE EXCEPTION 'Three distinct reviewed evidence receipts required' USING ERRCODE='22023'; END IF;
  RETURN jsonb_build_object('reviewSource',source_text,'validUntil',expires,'governanceId',ids[1],
  'governanceSha256',digests[1],'modelId',ids[2],'modelSha256',digests[2],'runtimeId',ids[3],
  'runtimeSha256',digests[3],'operatingModel',model_text);
 ELSIF p_phase='operations' THEN
  IF (SELECT count(*) FROM jsonb_object_keys(p_payload))<>3
  OR NOT(p_payload ?& ARRAY['reviewSource','validUntil','operations'])
  OR jsonb_typeof(p_payload->'operations') IS DISTINCT FROM 'array'
  THEN RAISE EXCEPTION 'Exact operations packet required' USING ERRCODE='22023'; END IF;
  SELECT array_agg(DISTINCT x ORDER BY x) INTO ops FROM jsonb_array_elements_text(p_payload->'operations') x;
  IF coalesce(cardinality(ops),0) NOT BETWEEN 1 AND 10
  OR cardinality(ops)<>jsonb_array_length(p_payload->'operations')
  OR EXISTS(SELECT 1 FROM unnest(ops) x WHERE x IS NULL OR x NOT IN
   ('ledger.connection.propose','ledger.connection.withdraw','work.standing.propose','work.standing.revoke',
    'work.create','work.assign','work.read','work.comment.read','work.comment.write','work.result.read'))
  THEN RAISE EXCEPTION 'Invalid operational scope' USING ERRCODE='22023'; END IF;
  RETURN jsonb_build_object('reviewSource',source_text,'validUntil',expires,'operations',ops);
 END IF;
 RAISE EXCEPTION 'Invalid review phase' USING ERRCODE='22023';
END;
$fn$;

CREATE FUNCTION public.read_pilot_evidence_review_self_api_v1(p_case uuid,p_phase text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=''
AS $fn$
DECLARE ctx jsonb; packets jsonb;
BEGIN
 ctx:=atlas.pilot_evidence_review_context_internal_v1(p_case,p_phase);
 SELECT coalesce(jsonb_agg(jsonb_build_object('id',p.id,'payload',p.payload,'decision',p.decision,
 'decisionBasis',p.decision_basis,'receipt',p.receipt,'submittedAt',p.submitted_at) ORDER BY p.submitted_at DESC),'[]'::jsonb)
 INTO packets FROM (SELECT * FROM atlas.pilot_evidence_review_packets_v1 x
 WHERE x.implementation_case_id=p_case AND x.phase=p_phase ORDER BY x.submitted_at DESC LIMIT 20) p;
 RETURN jsonb_build_object('ok',true,'role',ctx->>'role','caseState',ctx->>'caseState',
 'boundary',ctx->>'boundary','packets',packets);
END;
$fn$;

CREATE FUNCTION public.submit_pilot_evidence_review_self_api_v1(p_case uuid,p_phase text,p_request uuid,p_payload jsonb)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=''
AS $fn$
DECLARE ctx jsonb; normalized jsonb; packet atlas.pilot_evidence_review_packets_v1%ROWTYPE; expiry timestamptz;
BEGIN
 ctx:=atlas.pilot_evidence_review_context_internal_v1(p_case,p_phase);
 IF ctx->>'role'<>'practitioner' OR p_request IS NULL THEN RAISE EXCEPTION 'Review unavailable' USING ERRCODE='42501'; END IF;
 normalized:=atlas.normalize_pilot_evidence_packet_internal_v1(p_phase,p_payload);
 SELECT * INTO packet FROM atlas.pilot_evidence_review_packets_v1 p WHERE p.id=p_request FOR UPDATE;
 IF FOUND THEN
  IF packet.implementation_case_id<>p_case OR packet.phase<>p_phase OR packet.submitted_by_auth_id<>(ctx->>'authId')::uuid
   OR packet.payload IS DISTINCT FROM normalized THEN RAISE EXCEPTION 'Review request conflict' USING ERRCODE='23505'; END IF;
  RETURN jsonb_build_object('ok',true,'packetId',packet.id,'state',coalesce(packet.decision,'pending'),'idempotent',true);
 END IF;
 expiry:=(normalized->>'validUntil')::timestamptz;
 IF expiry<=clock_timestamp() OR expiry>clock_timestamp()+interval '30 days'
 OR (p_phase='activation' AND ctx->>'caseState'<>'in_implementation')
 OR (p_phase='operations' AND ctx->>'caseState'<>'partially_active')
 THEN RAISE EXCEPTION 'Review unavailable' USING ERRCODE='42501'; END IF;
 INSERT INTO atlas.pilot_evidence_review_packets_v1(id,implementation_case_id,phase,submitted_by_auth_id,submitted_by_person_id,payload)
 VALUES(p_request,p_case,p_phase,(ctx->>'authId')::uuid,(ctx->>'personId')::uuid,normalized);
 RETURN jsonb_build_object('ok',true,'packetId',p_request,'state','pending','idempotent',false);
END;
$fn$;

CREATE FUNCTION public.decide_pilot_evidence_review_self_api_v1(p_case uuid,p_phase text,p_packet uuid,p_decision text,p_basis text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=''
AS $fn$
DECLARE ctx jsonb; packet atlas.pilot_evidence_review_packets_v1%ROWTYPE; payload jsonb; result jsonb;
 source_ref text; expiry timestamptz;
BEGIN
 ctx:=atlas.pilot_evidence_review_context_internal_v1(p_case,p_phase);
 IF ctx->>'role'<>'custodian' THEN RAISE EXCEPTION 'Review unavailable' USING ERRCODE='42501'; END IF;
 IF p_decision IS NULL OR p_decision NOT IN ('admit','decline')
 OR coalesce(length(btrim(p_basis)),0) NOT BETWEEN 1 AND 1000
 THEN RAISE EXCEPTION 'Explicit reviewed decision required' USING ERRCODE='22023'; END IF;
 SELECT * INTO packet FROM atlas.pilot_evidence_review_packets_v1 p WHERE p.id=p_packet
 AND p.implementation_case_id=p_case AND p.phase=p_phase FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Review unavailable' USING ERRCODE='42501'; END IF;
 IF packet.decision IS NOT NULL THEN
  IF packet.decision IS DISTINCT FROM p_decision OR packet.decision_basis IS DISTINCT FROM btrim(p_basis)
  OR packet.decided_by_person_id IS DISTINCT FROM (ctx->>'personId')::uuid
  OR packet.custody_relation_id IS DISTINCT FROM (ctx->>'custodyRelationId')::uuid
  THEN RAISE EXCEPTION 'Review decision conflict' USING ERRCODE='23505'; END IF;
  RETURN jsonb_build_object('ok',true,'packetId',packet.id,'state',packet.decision,'receipt',packet.receipt,'idempotent',true);
 END IF;
 payload:=packet.payload; expiry:=(payload->>'validUntil')::timestamptz;
 -- Admission only follows the distinct custodian's signed review of the exact
 -- saved evidence. External material must actually be verified by that human.
 IF p_decision='admit' THEN
  IF expiry<=clock_timestamp() OR packet.submitted_by_person_id=(ctx->>'personId')::uuid
  THEN RAISE EXCEPTION 'Review unavailable' USING ERRCODE='42501'; END IF;
  source_ref:='signed-pilot-evidence-review:'||packet.id::text;
  IF p_phase='activation' THEN
   result:=atlas.prepare_reviewed_pilot_activation_internal_v1(p_case,packet.id,packet.submitted_by_person_id,source_ref,
    (payload->>'governanceId')::uuid,payload->>'governanceSha256',(payload->>'modelId')::uuid,payload->>'modelSha256',
    (payload->>'runtimeId')::uuid,payload->>'runtimeSha256',payload->>'operatingModel',expiry);
  ELSE
   result:=atlas.admit_reviewed_pilot_operations_internal_v1(p_case,packet.id,packet.submitted_by_person_id,source_ref,
    ARRAY(SELECT jsonb_array_elements_text(payload->'operations')),expiry);
  END IF;
  IF result->>'ok' IS DISTINCT FROM 'true' THEN RAISE EXCEPTION 'Admission failed' USING ERRCODE='23514'; END IF;
 ELSE result:=jsonb_build_object('ok',true,'declined',true); END IF;
 UPDATE atlas.pilot_evidence_review_packets_v1 SET decision=p_decision,decision_basis=btrim(p_basis),
 decided_by_person_id=(ctx->>'personId')::uuid,custody_relation_id=(ctx->>'custodyRelationId')::uuid,
 decided_at=clock_timestamp(),receipt=result WHERE id=packet.id;
 RETURN jsonb_build_object('ok',true,'packetId',packet.id,'state',p_decision,'receipt',result,'idempotent',false);
END;
$fn$;
REVOKE ALL ON FUNCTION atlas.pilot_evidence_review_context_internal_v1(uuid,text),
 atlas.normalize_pilot_evidence_packet_internal_v1(text,jsonb) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.read_pilot_evidence_review_self_api_v1(uuid,text),
 public.submit_pilot_evidence_review_self_api_v1(uuid,text,uuid,jsonb),
 public.decide_pilot_evidence_review_self_api_v1(uuid,text,uuid,text,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.read_pilot_evidence_review_self_api_v1(uuid,text),
 public.submit_pilot_evidence_review_self_api_v1(uuid,text,uuid,jsonb),
 public.decide_pilot_evidence_review_self_api_v1(uuid,text,uuid,text,text) TO authenticated;
COMMIT;
