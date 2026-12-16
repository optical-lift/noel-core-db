-- HELD companion. No production grant, principal or case is created.
-- Distinct sponsor and human decision survive; carrier preparation is NOT independent human adjudication.
BEGIN;
DO $pin$
BEGIN
 IF (SELECT prosrc FROM pg_proc WHERE oid=to_regprocedure('atlas.pilot_evidence_review_context_internal_v1(uuid,text)')) IS DISTINCT FROM $oldctx$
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
$oldctx$
 OR (SELECT prosrc FROM pg_proc WHERE oid=to_regprocedure('public.read_pilot_evidence_review_self_api_v1(uuid,text)')) IS DISTINCT FROM $oldread$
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
$oldread$
 OR (SELECT prosrc FROM pg_proc WHERE oid=to_regprocedure('public.decide_pilot_evidence_review_self_api_v1(uuid,text,uuid,text,text)')) IS DISTINCT FROM $olddec$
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
$olddec$
 THEN RAISE EXCEPTION 'Accepted review source drift' USING ERRCODE='23514'; END IF;
END;
$pin$;
ALTER TABLE atlas.pilot_evidence_review_packets_v1
 ADD COLUMN delegated_invocation_id uuid UNIQUE REFERENCES atlas.agent_command_invocations(id) ON DELETE RESTRICT;
-- The old compound constraint is located by its exact defining columns and
-- distinct-person predicate. Require precisely one match before replacement.
DO $constraint$
DECLARE names text[];
BEGIN
 SELECT array_agg(conname) INTO names FROM pg_constraint WHERE conrelid='atlas.pilot_evidence_review_packets_v1'::regclass
 AND contype='c' AND pg_get_constraintdef(oid) LIKE '%decided_by_person_id <> submitted_by_person_id%'
 AND pg_get_constraintdef(oid) LIKE '%custody_relation_id IS NOT NULL%'
 AND pg_get_constraintdef(oid) LIKE '%receipt IS NOT NULL%';
 IF coalesce(cardinality(names),0)<>1 THEN RAISE EXCEPTION 'Review constraint preimage drift'; END IF;
 EXECUTE format('ALTER TABLE atlas.pilot_evidence_review_packets_v1 DROP CONSTRAINT %I',names[1]);
END;
$constraint$;
ALTER TABLE atlas.pilot_evidence_review_packets_v1 ADD CONSTRAINT pilot_review_decision_actor_v2 CHECK(
 (decision IS NULL AND decision_basis IS NULL AND decided_by_person_id IS NULL AND custody_relation_id IS NULL AND decided_at IS NULL AND receipt IS NULL)
 OR (decision IS NOT NULL AND decision_basis IS NOT NULL AND decided_by_person_id IS NOT NULL
 AND (decided_by_person_id<>submitted_by_person_id OR delegated_invocation_id IS NOT NULL)
 AND custody_relation_id IS NOT NULL AND decided_at IS NOT NULL AND receipt IS NOT NULL));
COMMENT ON COLUMN atlas.pilot_evidence_review_packets_v1.submitted_by_auth_id IS
 'Signed submitter when delegated_invocation_id is null; bound principal Auth identity, NOT an Auth session or signed submission, for a carrier proposal.';
CREATE FUNCTION atlas.pilot_evidence_review_actor_context_internal_v1(p_case uuid,p_phase text,p_actor uuid,p_person uuid,p_delegated boolean)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=''
AS $fn$
DECLARE c atlas.implementation_cases%ROWTYPE; actor uuid; person uuid; rel uuid; role_name text;
 op text; required_scope jsonb;
BEGIN
 IF p_phase IS NULL OR p_phase NOT IN ('activation','operations') THEN
  RAISE EXCEPTION 'Invalid review phase' USING ERRCODE='22023'; END IF;
 actor:=p_actor;
 person:=p_person;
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
 -- The delegated path never derives authority from a synthesized Auth session.
 IF person=c.pilot_sponsor_person_id OR p_delegated IS NULL THEN
  RAISE EXCEPTION 'Review unavailable' USING ERRCODE='42501'; END IF;
 op:=CASE p_phase WHEN 'activation' THEN 'pilot.activation.review.admit' ELSE 'pilot.operations.review.admit' END;
 required_scope:=jsonb_build_object('implementationCaseId',c.id,'boundaryKey',c.pilot_boundary_key);
 rel:=reality.resolve_responsibility_relation_v1(person,'institutional_pilot_evidence_custody',op,
   'entity',c.pilot_subject_entity_id,NULL,required_scope);
 IF rel IS NOT NULL THEN
  PERFORM 1 FROM reality.responsibility_relations x WHERE x.id=rel FOR SHARE;
  IF NOT FOUND OR reality.resolve_responsibility_relation_v1(person,'institutional_pilot_evidence_custody',op,
    'entity',c.pilot_subject_entity_id,NULL,required_scope) IS DISTINCT FROM rel
  THEN RAISE EXCEPTION 'Review unavailable' USING ERRCODE='42501'; END IF;
 END IF;
 IF p_delegated THEN
  IF actor IS DISTINCT FROM c.pilot_practitioner_auth_id OR person IS DISTINCT FROM c.pilot_practitioner_person_id OR rel IS NULL
  THEN RAISE EXCEPTION 'Delegated review preparation unavailable' USING ERRCODE='42501'; END IF;
  role_name:='practitioner';
 ELSIF rel IS NOT NULL THEN role_name:='custodian';
 ELSIF actor=c.pilot_practitioner_auth_id AND person=c.pilot_practitioner_person_id THEN role_name:='practitioner';
 ELSE RAISE EXCEPTION 'Review unavailable' USING ERRCODE='42501'; END IF;
 RETURN jsonb_build_object('role',role_name,'authId',actor,'personId',person,'custodyRelationId',rel,
   'caseState',c.state,'boundary',c.pilot_boundary_description);
END;
$fn$;
CREATE OR REPLACE FUNCTION atlas.pilot_evidence_review_context_internal_v1(p_case uuid,p_phase text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=''
AS $fn$
BEGIN
 RETURN atlas.pilot_evidence_review_actor_context_internal_v1(p_case,p_phase,
  atlas.existing_person_claim_signed_actor_v1(),atlas.current_person_id_v1(),false);
END;
$fn$;

INSERT INTO atlas.agent_command_definitions(command_key,command_version,label,scope_kind,execution_class,confirmation_requirement,handler_key,status,input_contract,target_contract,metadata)
VALUES('institutional.pilot.evidence.prepare',1,'Prepare exact institutional review packet','personal','prepare','none',
 'institutional.pilot.evidence.prepare.v1','active',
 '{"action":"prepare","contractVersion":"atlas_delegated_command_transport_v1","additionalProperties":false}',
 '{"kind":"implementation_case","required":[]}',
 '{"authority":"case_scoped_practitioner_carrier_v1","receipt":"atlas_pilot_delegated_preparation_v1"}');

CREATE FUNCTION atlas.pilot_preparation_scope_internal_v1(p_case uuid,p_phase text,p_anchor uuid)
RETURNS jsonb LANGUAGE sql IMMUTABLE SECURITY INVOKER SET search_path=''
AS $fn$ SELECT jsonb_build_object('targetKinds',jsonb_build_array('implementation_case'),'targetIds',jsonb_build_array(p_case::text),
 'phase',p_phase,'operationalAnchorId',p_anchor::text) $fn$;

-- Disjoint structural shape for NEGATIVE peer filters only.
CREATE FUNCTION atlas.pilot_preparation_peer_shape_v1(g atlas.delegated_agent_authorizations)
RETURNS boolean LANGUAGE sql STABLE SECURITY INVOKER SET search_path=''
AS $fn$
 SELECT coalesce((g).ledger_id IS NULL AND (g).delegating_seat_id IS NULL
 AND (g).max_execution_class='prepare'
 AND (g).allowed_command_keys=ARRAY['institutional.pilot.evidence.prepare']::text[]
 AND (g).denied_command_keys=ARRAY[]::text[]
 AND (g).confirmation_policy='{"forceAllCommits":true}'::jsonb
 AND (g).purpose='Owner-approved bounded institutional evidence preparation'
 AND (g).basis->>'establishedBy'='principal_self_api'
 AND (g).basis->>'userId'=(g).created_by_user_id::text
 AND (g).scope->>'phase' IN ('activation','operations')
 AND (g).scope->'targetKinds'=jsonb_build_array('implementation_case')
 AND CASE WHEN jsonb_typeof((g).scope->'targetIds')='array' THEN jsonb_array_length((g).scope->'targetIds')=1 ELSE false END
 AND ((g).scope->'targetIds'->>0) ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
 AND (g).scope=jsonb_build_object('targetKinds',jsonb_build_array('implementation_case'),
  'targetIds',(g).scope->'targetIds','phase',(g).scope->>'phase','operationalAnchorId',(g).scope->>'operationalAnchorId')
 AND (g).ends_at IS NOT NULL
 AND EXISTS(SELECT 1 FROM atlas.delegated_agent_authorizations a
  WHERE a.id::text=(g).scope->>'operationalAnchorId' AND a.principal_id=(g).principal_id
  AND a.carrier_id=(g).carrier_id AND a.created_by_user_id=(g).created_by_user_id
  AND atlas.operational_connection_anchor_shape_v1(a)),false)
$fn$;
REVOKE ALL ON FUNCTION atlas.pilot_preparation_peer_shape_v1(atlas.delegated_agent_authorizations) FROM PUBLIC,anon,authenticated,service_role;
DO $peer_pin$
DECLARE sig regprocedure:=to_regprocedure('atlas.operational_discovery_peer_v1(uuid)');
 old_body text;old_def text;old_meta jsonb;new_meta jsonb;
 needle text:='OR atlas.operational_ledger_work_peer_shape_v1(a))';
 replacement text:='OR atlas.operational_ledger_work_peer_shape_v1(a) OR atlas.pilot_preparation_peer_shape_v1(a))';
BEGIN
 SELECT prosrc,pg_get_functiondef(oid),to_jsonb(p)-'prosrc' INTO old_body,old_def,old_meta FROM pg_proc p WHERE oid=sig;
 IF old_body IS DISTINCT FROM $expected$
 SELECT EXISTS(
   SELECT 1 FROM atlas.delegated_agent_authorizations a
   JOIN atlas.principals pr ON pr.id=a.principal_id
   JOIN atlas.delegated_agent_carriers c ON c.id=a.carrier_id
   WHERE a.id=p_authorization
     AND a.created_by_user_id=pr.user_id
     AND c.stable_key='chatgpt_atlas_private'
     AND c.provider_key='openai' AND c.carrier_kind='ai_agent'
     AND c.metadata->>'ownerPrincipalId'=pr.id::text
     AND c.metadata->>'pluginId'='plugin_asdk_app_sites_4c5c75d7fb808191a0f80e42ba2ce6e1'
     AND (atlas.operational_discovery_peer_shape_v1(a) OR atlas.operational_connection_anchor_shape_v1(a) OR atlas.operational_extension_peer_v1(a.id) OR atlas.operational_ledger_work_peer_shape_v1(a))
 );
$expected$
 OR (length(old_body)-length(replace(old_body,needle,'')))/length(needle) IS DISTINCT FROM 1
 THEN RAISE EXCEPTION 'Existing operational peer source drift'; END IF;
 EXECUTE replace(old_def,needle,replacement);
 SELECT to_jsonb(p)-'prosrc' INTO new_meta FROM pg_proc p WHERE oid=sig;
 IF new_meta IS DISTINCT FROM old_meta OR (SELECT prosrc FROM pg_proc WHERE oid=sig) IS DISTINCT FROM replace(old_body,needle,replacement)
 THEN RAISE EXCEPTION 'Operational peer ACL or source drift'; END IF;
END;
$peer_pin$;

-- Signed enrollment only, derives principal and exact current carrier.
CREATE FUNCTION public.enroll_pilot_preparation_self_api_v1(p_case uuid,p_phase text,p_expires timestamptz)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $fn$
DECLARE u uuid:=atlas.require_private_carrier_signed_user_v1(); pr atlas.principals%ROWTYPE;
 a atlas.delegated_agent_authorizations%ROWTYPE; g atlas.delegated_agent_authorizations%ROWTYPE; ctx jsonb; gid uuid; scope_doc jsonb; ids uuid[];
BEGIN
 IF p_case IS NULL OR p_expires IS NULL OR p_expires<=clock_timestamp() OR p_expires>clock_timestamp()+interval '30 days'
 THEN RAISE EXCEPTION 'Bounded preparation enrollment required' USING ERRCODE='22023'; END IF;
 SELECT * INTO STRICT pr FROM atlas.principals WHERE user_id=u AND status='active';
 ctx:=atlas.pilot_evidence_review_actor_context_internal_v1(p_case,p_phase,u,pr.person_id,true);
 SELECT * INTO STRICT a FROM atlas.delegated_agent_authorizations x WHERE x.principal_id=pr.id
 AND x.created_by_user_id=u AND atlas.operational_connection_anchor_current_v1(x.id) FOR SHARE;
 scope_doc:=atlas.pilot_preparation_scope_internal_v1(p_case,p_phase,a.id);
 PERFORM pg_advisory_xact_lock(hashtextextended('pilot-preparation:'||pr.id::text||':'||p_case::text||':'||p_phase,0));
 SELECT array_agg(x.id ORDER BY x.id) INTO ids FROM atlas.delegated_agent_authorizations x
 WHERE x.principal_id=pr.id AND x.carrier_id=a.carrier_id AND x.scope=scope_doc
 AND 'institutional.pilot.evidence.prepare'=ANY(x.allowed_command_keys)
 AND x.authorization_state='active' AND (x.ends_at IS NULL OR x.ends_at>now());
 IF coalesce(cardinality(ids),0)>1 THEN RAISE EXCEPTION 'Ambiguous preparation grant' USING ERRCODE='42501'; END IF;
 IF coalesce(cardinality(ids),0)=1 THEN
  SELECT * INTO STRICT g FROM atlas.delegated_agent_authorizations WHERE id=ids[1] FOR SHARE;
  IF NOT atlas.pilot_preparation_peer_shape_v1(g) OR g.authorization_state<>'active' OR g.ends_at IS DISTINCT FROM p_expires
  THEN RAISE EXCEPTION 'Revoke existing preparation grant before changing it' USING ERRCODE='23505'; END IF;
  gid:=g.id;
 ELSE
  gid:=atlas.establish_delegated_agent_authorization_self_api_v1(a.carrier_id,NULL,NULL,'prepare',
   ARRAY['institutional.pilot.evidence.prepare'],ARRAY[]::text[],scope_doc,'{"forceAllCommits":true}'::jsonb,
   'Owner-approved bounded institutional evidence preparation',p_expires);
 END IF;
 RETURN jsonb_build_object('ok',true,'contractVersion','atlas_pilot_preparation_enrollment_v1','grantId',gid,
  'caseId',p_case,'phase',p_phase,'expiresAt',p_expires,'approvalDelegated',false);
EXCEPTION WHEN no_data_found OR too_many_rows THEN RAISE EXCEPTION 'Current exact owner carrier unavailable' USING ERRCODE='42501';
END;
$fn$;

-- Signed owner status and revocation. This reader lists only one's own grant history.
CREATE FUNCTION public.read_pilot_preparation_self_api_v1(p_case uuid,p_phase text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $fn$
DECLARE u uuid:=atlas.require_private_carrier_signed_user_v1(); pr atlas.principals%ROWTYPE; items jsonb; eligible boolean:=false;
BEGIN
 IF p_case IS NULL OR p_phase NOT IN ('activation','operations') OR p_phase IS NULL
 THEN RAISE EXCEPTION 'Exact case and phase required' USING ERRCODE='22023'; END IF;
 SELECT * INTO STRICT pr FROM atlas.principals WHERE user_id=u AND status='active';
 SELECT coalesce(jsonb_agg(jsonb_build_object('grantId',g.id,'state',g.authorization_state,'expiresAt',g.ends_at)
 ORDER BY g.created_at DESC,g.id),'[]'::jsonb) INTO items FROM atlas.delegated_agent_authorizations g
 WHERE g.principal_id=pr.id AND g.created_by_user_id=u AND g.scope->'targetIds'=jsonb_build_array(p_case::text)
 AND g.scope->>'phase'=p_phase AND atlas.pilot_preparation_peer_shape_v1(g);
 BEGIN
  PERFORM atlas.pilot_evidence_review_actor_context_internal_v1(p_case,p_phase,u,pr.person_id,true);
  SELECT count(*)=1 INTO eligible FROM atlas.delegated_agent_authorizations a
   WHERE a.principal_id=pr.id AND a.created_by_user_id=u AND atlas.operational_connection_anchor_current_v1(a.id);
 EXCEPTION WHEN SQLSTATE '42501' THEN eligible:=false; END;
 RETURN jsonb_build_object('ok',true,'contractVersion','atlas_pilot_preparation_status_v1',
  'caseId',p_case,'phase',p_phase,'eligible',eligible,'grants',items,'approvalDelegated',false);
END;
$fn$;
CREATE FUNCTION public.revoke_pilot_preparation_self_api_v1(p_grant uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $fn$
DECLARE u uuid:=atlas.require_private_carrier_signed_user_v1(); g atlas.delegated_agent_authorizations%ROWTYPE; r jsonb;
BEGIN
 SELECT a.* INTO STRICT g FROM atlas.delegated_agent_authorizations a JOIN atlas.principals pr
  ON pr.id=a.principal_id AND pr.user_id=u AND pr.status='active'
 WHERE a.id=p_grant AND a.created_by_user_id=u FOR UPDATE OF a;
 IF NOT atlas.pilot_preparation_peer_shape_v1(g)
 THEN RAISE EXCEPTION 'Preparation grant unavailable' USING ERRCODE='42501'; END IF;
 r:=atlas.revoke_delegated_agent_authorization_self_api_v1(p_grant,'Owner revoked institutional evidence preparation');
 IF r->>'authorizationId' IS DISTINCT FROM p_grant::text OR r->>'state' IS DISTINCT FROM 'revoked'
 THEN RAISE EXCEPTION 'Revocation receipt unavailable' USING ERRCODE='23514'; END IF;
 RETURN jsonb_build_object('ok',true,'contractVersion','atlas_pilot_preparation_revocation_v1','grantId',p_grant,'state','revoked','approvalDelegated',false);
EXCEPTION WHEN no_data_found OR too_many_rows THEN RAISE EXCEPTION 'Preparation grant unavailable' USING ERRCODE='42501';
END;
$fn$;
REVOKE ALL ON FUNCTION public.read_pilot_preparation_self_api_v1(uuid,text),public.revoke_pilot_preparation_self_api_v1(uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.read_pilot_preparation_self_api_v1(uuid,text),public.revoke_pilot_preparation_self_api_v1(uuid) TO authenticated;

-- Only the canonical invocation+event can support same-Person human decision.
-- A grant may subsequently be revoked; already delivered proposals remain
-- reviewable, subject to current human case/custody authority and validity.
CREATE FUNCTION atlas.pilot_delegated_packet_provenance_internal_v1(p_packet uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY INVOKER SET search_path=''
AS $fn$
 SELECT EXISTS(SELECT 1 FROM atlas.pilot_evidence_review_packets_v1 p
 JOIN atlas.agent_command_invocations i ON i.id=p.delegated_invocation_id AND i.id=p.id
 JOIN atlas.delegated_agent_authorizations g ON g.id=i.authorization_id AND g.principal_id=i.principal_id
 JOIN atlas.principals pr ON pr.id=i.principal_id AND pr.user_id=p.submitted_by_auth_id AND pr.person_id=p.submitted_by_person_id
 JOIN atlas.agent_command_invocation_events e ON e.invocation_id=i.id AND e.event_kind='command_requested' AND e.actor_kind='agent'
 WHERE p.id=p_packet AND i.command_key='institutional.pilot.evidence.prepare' AND i.command_version=1
 AND i.invocation_state='succeeded' AND i.target=jsonb_build_object('kind','implementation_case','id',p.implementation_case_id::text)
 AND i.input=jsonb_build_object('phase',p.phase,'payload',p.payload)
 AND i.result->>'packetId'=p.id::text AND i.result->>'authorityGranted'='false'
 AND g.carrier_id=i.carrier_id AND g.created_by_user_id=p.submitted_by_auth_id
 AND g.allowed_command_keys=ARRAY['institutional.pilot.evidence.prepare']::text[]
 AND g.scope->>'phase'=p.phase AND g.scope->'targetIds'=jsonb_build_array(p.implementation_case_id::text)
 AND e.evidence->'pilotPreparation'->>'actorKind'='delegated_carrier'
 AND e.evidence->'pilotPreparation'->>'principalPersonId'=p.submitted_by_person_id::text
 AND e.evidence->'pilotPreparation'->>'carrierId'=i.carrier_id::text
 AND e.evidence->'pilotPreparation'->>'grantId'=g.id::text)
$fn$;
CREATE OR REPLACE FUNCTION public.read_pilot_evidence_review_self_api_v1(p_case uuid,p_phase text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=''
AS $fn$
DECLARE ctx jsonb; packets jsonb;
BEGIN
 ctx:=atlas.pilot_evidence_review_context_internal_v1(p_case,p_phase);
 SELECT coalesce(jsonb_agg(jsonb_build_object('id',p.id,'payload',p.payload,'decision',p.decision,
 'decisionBasis',p.decision_basis,'receipt',p.receipt,'submittedAt',p.submitted_at,
 'submissionKind',CASE WHEN p.delegated_invocation_id IS NULL THEN 'signed_human' ELSE 'delegated_carrier' END,
 'delegatedInvocationId',p.delegated_invocation_id) ORDER BY p.submitted_at DESC),'[]'::jsonb)
 INTO packets FROM (SELECT * FROM atlas.pilot_evidence_review_packets_v1 x
 WHERE x.implementation_case_id=p_case AND x.phase=p_phase ORDER BY x.submitted_at DESC LIMIT 20) p;
 RETURN jsonb_build_object('ok',true,'role',ctx->>'role','caseState',ctx->>'caseState',
 'boundary',ctx->>'boundary','packets',packets);
END;
$fn$;

CREATE OR REPLACE FUNCTION public.decide_pilot_evidence_review_self_api_v1(p_case uuid,p_phase text,p_packet uuid,p_decision text,p_basis text)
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
 -- A same-Person decision is lawful only for an exact proposal actually
 -- prepared by the separately authorized carrier. The signed human is the
 -- decision actor; a direct human submission cannot self-approve.
 IF packet.submitted_by_person_id=(ctx->>'personId')::uuid
 AND NOT atlas.pilot_delegated_packet_provenance_internal_v1(packet.id)
 THEN RAISE EXCEPTION 'Separate signed judgment required' USING ERRCODE='42501'; END IF;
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
  IF expiry<=clock_timestamp()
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

CREATE FUNCTION public.prepare_pilot_evidence_service_v1(p_token_hash text,p_grant uuid,p_case uuid,p_phase text,p_request uuid,p_payload jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $fn$
DECLARE actor record; a atlas.delegated_agent_authorizations%ROWTYPE; g atlas.delegated_agent_authorizations%ROWTYPE;
 pr atlas.principals%ROWTYPE; ctx jsonb; payload jsonb; target jsonb; authority jsonb; provenance jsonb; response jsonb;
 inv atlas.agent_command_invocations%ROWTYPE; cred uuid; k text; expiry timestamptz; completion jsonb;
BEGIN
 IF p_request IS NULL OR p_case IS NULL OR p_grant IS NULL THEN RAISE EXCEPTION 'Exact preparation request required' USING ERRCODE='22023'; END IF;
 SELECT * INTO STRICT actor FROM atlas.operational_connection_actor_service_v1(p_token_hash,'operational.context.discover');
 SELECT * INTO STRICT a FROM atlas.delegated_agent_authorizations WHERE id=actor.authorization_id FOR SHARE;
 SELECT * INTO STRICT pr FROM atlas.principals WHERE id=actor.principal_id AND user_id=actor.user_id AND status='active';
 SELECT * INTO STRICT g FROM atlas.delegated_agent_authorizations WHERE id=p_grant FOR SHARE;
 IF g.principal_id IS DISTINCT FROM pr.id OR g.carrier_id IS DISTINCT FROM a.carrier_id OR g.created_by_user_id IS DISTINCT FROM actor.user_id
 OR g.ledger_id IS NOT NULL OR g.delegating_seat_id IS NOT NULL OR g.max_execution_class<>'prepare'
 OR g.allowed_command_keys IS DISTINCT FROM ARRAY['institutional.pilot.evidence.prepare']::text[]
 OR g.denied_command_keys IS DISTINCT FROM ARRAY[]::text[]
 OR g.scope IS DISTINCT FROM atlas.pilot_preparation_scope_internal_v1(p_case,p_phase,a.id)
 OR g.confirmation_policy IS DISTINCT FROM '{"forceAllCommits":true}'::jsonb
 OR g.purpose IS DISTINCT FROM 'Owner-approved bounded institutional evidence preparation'
 OR g.basis->>'establishedBy' IS DISTINCT FROM 'principal_self_api' OR g.basis->>'userId' IS DISTINCT FROM actor.user_id::text
 OR g.authorization_state<>'active' OR g.begins_at>now() OR g.ends_at IS NULL OR g.ends_at<=now()
 THEN RAISE EXCEPTION 'Exact live preparation grant required' USING ERRCODE='42501'; END IF;
 ctx:=atlas.pilot_evidence_review_actor_context_internal_v1(p_case,p_phase,actor.user_id,pr.person_id,true);
 target:=jsonb_build_object('kind','implementation_case','id',p_case::text);
 authority:=atlas.evaluate_delegated_agent_command_target_authority_v1(g.id,'institutional.pilot.evidence.prepare',1,target);
 IF authority->>'allowed' IS DISTINCT FROM 'true' OR authority->>'confirmationRequired' IS DISTINCT FROM 'false'
 THEN RAISE EXCEPTION 'Preparation unavailable' USING ERRCODE='42501'; END IF;
 payload:=atlas.normalize_pilot_evidence_packet_internal_v1(p_phase,p_payload);
 provenance:=jsonb_build_object('actorKind','delegated_carrier','principalPersonId',pr.person_id,'carrierId',a.carrier_id,'grantId',g.id,'requestId',p_request);
 SELECT id INTO STRICT cred FROM atlas.delegated_agent_credentials WHERE token_hash=p_token_hash AND authorization_id=a.id AND credential_state='active';
 k:='institutional-pilot-preparation:'||p_request::text;
 PERFORM pg_advisory_xact_lock(hashtextextended(g.id::text||':'||k,0));
 SELECT * INTO inv FROM atlas.agent_command_invocations WHERE authorization_id=g.id AND idempotency_key=k FOR UPDATE;
 IF FOUND THEN
  IF inv.command_key<>'institutional.pilot.evidence.prepare' OR inv.command_version<>1
  OR inv.target IS DISTINCT FROM target OR inv.input IS DISTINCT FROM jsonb_build_object('phase',p_phase,'payload',payload)
  OR NOT atlas.pilot_delegated_packet_provenance_internal_v1(inv.id)
  THEN RAISE EXCEPTION 'Exact preparation replay conflict' USING ERRCODE='23505'; END IF;
  RETURN inv.result||jsonb_build_object('replayed',true);
 END IF;
 expiry:=(payload->>'validUntil')::timestamptz;
 IF expiry<=clock_timestamp() OR expiry>clock_timestamp()+interval '30 days'
 OR (p_phase='activation' AND ctx->>'caseState'<>'in_implementation')
 OR (p_phase='operations' AND ctx->>'caseState'<>'partially_active')
 THEN RAISE EXCEPTION 'Review unavailable' USING ERRCODE='42501'; END IF;
 INSERT INTO atlas.agent_command_invocations(authorization_id,credential_id,carrier_id,principal_id,command_key,command_version,
 idempotency_key,target,input,authority_snapshot,invocation_state,confirmation_required,authorized_at)
 VALUES(g.id,cred,a.carrier_id,pr.id,'institutional.pilot.evidence.prepare',1,k,target,
 jsonb_build_object('phase',p_phase,'payload',payload),authority,'authorized',false,now()) RETURNING * INTO inv;
 INSERT INTO atlas.agent_command_invocation_events(invocation_id,event_kind,to_state,actor_kind,evidence)
 VALUES(inv.id,'command_requested','authorized','agent',authority||jsonb_build_object('pilotPreparation',provenance));
 IF atlas.mark_delegated_agent_command_executing_service_v1(inv.id)->>'state' IS DISTINCT FROM 'executing'
 THEN RAISE EXCEPTION 'Preparation invocation not admitted' USING ERRCODE='42501'; END IF;
 INSERT INTO atlas.pilot_evidence_review_packets_v1(id,implementation_case_id,phase,submitted_by_auth_id,submitted_by_person_id,payload,delegated_invocation_id)
 VALUES(inv.id,p_case,p_phase,actor.user_id,pr.person_id,payload,inv.id);
 response:=jsonb_build_object('ok',true,'contractVersion','atlas_pilot_delegated_preparation_v1','caseId',p_case,'phase',p_phase,
 'requestId',p_request,'grantId',g.id,'packetId',inv.id,'state','pending_human_review','authorityGranted',false,'replayed',false);
 completion:=atlas.complete_delegated_agent_command_service_v1(inv.id,true,response,'{}'::jsonb);
 IF completion->>'state' IS DISTINCT FROM 'succeeded' OR completion->'result' IS DISTINCT FROM response
 THEN RAISE EXCEPTION 'Canonical preparation execution receipt unavailable' USING ERRCODE='23514'; END IF;
 IF NOT atlas.pilot_delegated_packet_provenance_internal_v1(inv.id)
 THEN RAISE EXCEPTION 'Exact preparation receipt unavailable' USING ERRCODE='23514'; END IF;
 RETURN response;
EXCEPTION WHEN no_data_found OR too_many_rows THEN RAISE EXCEPTION 'Exact preparation unavailable' USING ERRCODE='42501';
END;
$fn$;
REVOKE ALL ON FUNCTION atlas.pilot_evidence_review_actor_context_internal_v1(uuid,text,uuid,uuid,boolean),
 atlas.pilot_preparation_scope_internal_v1(uuid,text,uuid),atlas.pilot_delegated_packet_provenance_internal_v1(uuid),
 atlas.pilot_evidence_review_context_internal_v1(uuid,text) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.enroll_pilot_preparation_self_api_v1(uuid,text,timestamptz),
 public.prepare_pilot_evidence_service_v1(text,uuid,uuid,text,uuid,jsonb),
 public.decide_pilot_evidence_review_self_api_v1(uuid,text,uuid,text,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.enroll_pilot_preparation_self_api_v1(uuid,text,timestamptz),
 public.decide_pilot_evidence_review_self_api_v1(uuid,text,uuid,text,text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.prepare_pilot_evidence_service_v1(text,uuid,uuid,text,uuid,jsonb) TO service_role;
-- Current-schema role reconciliation. The legacy vendor credential and the
-- Personal Atlas Principal credential remain mutually exclusive. The private
-- source custodian may explicitly assign either existing canonical human to
-- this exact pilot case; the assignment is not global vendor authority.
CREATE FUNCTION atlas.institutional_pilot_practitioner_credential_mode_internal_v1(p_auth uuid,p_person uuid)
RETURNS text LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=''
AS $fn$
DECLARE principal_id uuid; legacy_current boolean;
BEGIN
 IF NOT atlas.institutional_pilot_actor_current_internal_v1(p_auth,p_person) THEN RETURN NULL; END IF;
 legacy_current:=atlas.institutional_pilot_practitioner_current_internal_v1(p_auth,p_person);
 SELECT p.id INTO principal_id FROM atlas.principals p
 WHERE p.user_id=p_auth AND p.person_id=p_person AND p.status='active' FOR SHARE;
 IF FOUND THEN
  IF legacy_current OR EXISTS(SELECT 1 FROM atlas.implementation_practitioners p
    WHERE p.human_user_id=p_auth AND p.status='active') OR
    (SELECT count(*) FROM atlas.principals p WHERE p.user_id=p_auth AND p.status='active')<>1
  THEN RETURN NULL; END IF;
  RETURN 'principal';
 END IF;
 IF legacy_current AND NOT EXISTS(SELECT 1 FROM atlas.principals p
     WHERE p.user_id=p_auth AND p.status='active') THEN RETURN 'vendor'; END IF;
 RETURN NULL;
END;
$fn$;
CREATE FUNCTION atlas.institutional_pilot_case_practitioner_current_internal_v1(p_case uuid,p_auth uuid,p_person uuid)
RETURNS boolean LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=''
AS $fn$
DECLARE c atlas.implementation_cases%ROWTYPE; credential_mode text;
BEGIN
 SELECT * INTO c FROM atlas.implementation_cases x
 WHERE x.id=p_case AND x.case_origin='institutional_pilot'
 AND x.pilot_practitioner_auth_id=p_auth AND x.pilot_practitioner_person_id=p_person FOR SHARE;
 IF NOT FOUND THEN RETURN false; END IF;
 credential_mode:=atlas.institutional_pilot_practitioner_credential_mode_internal_v1(p_auth,p_person);
 IF credential_mode IS NULL THEN RETURN false; END IF;
 PERFORM 1 FROM atlas.implementation_case_participants p
 WHERE p.implementation_case_id=c.id AND p.relationship_kind='practitioner'
 AND p.human_user_id=p_auth AND p.active AND p.ended_at IS NULL
 AND p.basis->>'source'='institutional_pilot_admission_v1'
 AND p.basis->>'approvalId'=c.pilot_approval_id::text
 AND p.basis->>'personId'=p_person::text AND p.basis->>'credentialMode'=credential_mode FOR SHARE;
 IF NOT FOUND THEN RETURN false; END IF;
 RETURN (SELECT count(*) FROM atlas.implementation_case_participants p
 WHERE p.implementation_case_id=c.id AND p.relationship_kind='practitioner'
 AND p.active AND p.ended_at IS NULL)=1;
END;
$fn$;
REVOKE ALL ON FUNCTION atlas.institutional_pilot_practitioner_credential_mode_internal_v1(uuid,uuid),atlas.institutional_pilot_case_practitioner_current_internal_v1(uuid,uuid,uuid)
 FROM PUBLIC,anon,authenticated,service_role;
-- Replace only the pinned held call sites. Preserve every existing function's
-- identity, ownership, privileges and metadata; refuse any further source drift.
DO $case_practitioner_patch$
DECLARE x record; oid_value regprocedure; src text; body text; before_meta jsonb; after_meta jsonb; n integer;
BEGIN
 FOR x IN SELECT * FROM (VALUES
  ('atlas.admit_institutional_pilot_case_internal_v1(uuid,text,uuid,text,text,uuid,uuid,uuid,uuid,timestamptz)','a457a5829323b3bd1d1fe6d588c52e7c','aa2a3948def872df21b6df3780f20e41',ARRAY['NOT atlas.institutional_pilot_practitioner_current_internal_v1(p_practitioner_auth,p_practitioner_person)','''personId'',p_practitioner_person));'],ARRAY['atlas.institutional_pilot_practitioner_credential_mode_internal_v1(p_practitioner_auth,p_practitioner_person) IS NULL','''personId'',p_practitioner_person,''credentialMode'',atlas.institutional_pilot_practitioner_credential_mode_internal_v1(p_practitioner_auth,p_practitioner_person)));']),
  ('atlas.read_institutional_pilot_sponsor_internal_v1(uuid)','9d27dcc24ae4add65ced2be8eeb45861','96aef115396b0b222502cb0373c2d623',ARRAY['atlas.institutional_pilot_practitioner_current_internal_v1(v_case.pilot_practitioner_auth_id,v_case.pilot_practitioner_person_id)'],ARRAY['atlas.institutional_pilot_case_practitioner_current_internal_v1(v_case.id,v_case.pilot_practitioner_auth_id,v_case.pilot_practitioner_person_id)']),
  ('atlas.respond_institutional_pilot_sponsor_internal_v1(uuid,text)','14e3ea892f41f9434caf9125531de9c9','7fb65bfe47696edf2a8f18e5d2e7e7fa',ARRAY['atlas.institutional_pilot_practitioner_current_internal_v1(v_case.pilot_practitioner_auth_id,v_case.pilot_practitioner_person_id)'],ARRAY['atlas.institutional_pilot_case_practitioner_current_internal_v1(v_case.id,v_case.pilot_practitioner_auth_id,v_case.pilot_practitioner_person_id)']),
  ('atlas.institutional_pilot_native_case_actor_internal_v1(uuid)','187512a7f9df1e90f496db7da9453707','f16f5b65a98e5526c7940fe00f36c265',ARRAY['atlas.institutional_pilot_practitioner_current_internal_v1(v_actor,c.pilot_practitioner_person_id)'],ARRAY['atlas.institutional_pilot_case_practitioner_current_internal_v1(c.id,v_actor,c.pilot_practitioner_person_id)']),
  ('atlas.pilot_activation_source_current_internal_v1(uuid,uuid)','42187553bf22fb011df00e8ea0e69691','c95e5eba8f9dd7e98e03340c327ee2a2',ARRAY['atlas.institutional_pilot_practitioner_current_internal_v1(c.pilot_practitioner_auth_id,c.pilot_practitioner_person_id)'],ARRAY['atlas.institutional_pilot_case_practitioner_current_internal_v1(c.id,c.pilot_practitioner_auth_id,c.pilot_practitioner_person_id)']),
  ('atlas.prepare_reviewed_pilot_activation_internal_v1(uuid,uuid,uuid,text,uuid,text,uuid,text,uuid,text,text,timestamptz)','c5a11d5ef6f7861e743211450f414288','415a5e62b8173ba851035ce2e6242afc',ARRAY['atlas.institutional_pilot_practitioner_current_internal_v1(c.pilot_practitioner_auth_id,p_reviewer)'],ARRAY['atlas.institutional_pilot_case_practitioner_current_internal_v1(c.id,c.pilot_practitioner_auth_id,p_reviewer)']),
  ('atlas.pilot_evidence_review_actor_context_internal_v1(uuid,text,uuid,uuid,boolean)','98cdcef17fdb3213df87c46356a7aee8','bc5ccece5104b9371fad63e20f470456',ARRAY['atlas.institutional_pilot_practitioner_current_internal_v1(c.pilot_practitioner_auth_id,c.pilot_practitioner_person_id)'],ARRAY['atlas.institutional_pilot_case_practitioner_current_internal_v1(c.id,c.pilot_practitioner_auth_id,c.pilot_practitioner_person_id)']),
  ('public.read_pilot_preparation_self_api_v1(uuid,text)','12f68dbcab9cb1bec1d96d4d92430016','7f66b4810a59c8940ab42808db7fd126',ARRAY['''caseId'',p_case,''phase'',p_phase,''eligible'',eligible,''grants'',items,''approvalDelegated'',false);
END;'],ARRAY['''caseId'',p_case,''phase'',p_phase,''eligible'',eligible,''grants'',items,''approvalDelegated'',false);
EXCEPTION WHEN no_data_found OR too_many_rows THEN RAISE EXCEPTION ''Current exact owner carrier unavailable'' USING ERRCODE=''42501'';
END;'])
 ) AS p(signature,before_hash,after_hash,old_fragments,new_fragments)
 LOOP
  oid_value:=to_regprocedure(x.signature);
  SELECT pg_get_functiondef(p.oid),p.prosrc,to_jsonb(p)-'prosrc'
   INTO STRICT src,body,before_meta FROM pg_proc p WHERE p.oid=oid_value;
  IF md5(body) IS DISTINCT FROM x.before_hash THEN RAISE EXCEPTION 'Pilot case role source drift: %',x.signature; END IF;
  FOR n IN 1..cardinality(x.old_fragments) LOOP
   IF (length(body)-length(replace(body,x.old_fragments[n],'')))/length(x.old_fragments[n])<>1
   THEN RAISE EXCEPTION 'Pilot case role insertion point drift: %',x.signature; END IF;
   body:=replace(body,x.old_fragments[n],x.new_fragments[n]);
   src:=replace(src,x.old_fragments[n],x.new_fragments[n]);
  END LOOP;
  IF md5(body) IS DISTINCT FROM x.after_hash THEN RAISE EXCEPTION 'Pilot case role reconciliation drift: %',x.signature; END IF;
  EXECUTE src;
  SELECT to_jsonb(p)-'prosrc' INTO STRICT after_meta FROM pg_proc p WHERE p.oid=oid_value;
  IF after_meta IS DISTINCT FROM before_meta OR (SELECT prosrc FROM pg_proc WHERE oid=oid_value) IS DISTINCT FROM body
  THEN RAISE EXCEPTION 'Pilot case role wrapper changed: %',x.signature; END IF;
 END LOOP;
END;
$case_practitioner_patch$;

COMMIT;
