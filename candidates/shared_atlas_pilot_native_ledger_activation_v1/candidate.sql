-- HELD SOURCE ONLY: depends on exact accepted institutional pilot candidate.
-- This increment is not release authority. No real approval/authority is seeded.
BEGIN;

-- The custody record attests review of THREE separate evidence objects.
-- A sponsor's claim or prior setup consent is never a governing authorization.
-- Only an independently adjudicated, current canonical responsibility may
-- authorize the proposed bounded Ledger activation. This table does not grant it.
CREATE TABLE atlas.institutional_pilot_activation_reviews (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 implementation_case_id uuid NOT NULL UNIQUE REFERENCES atlas.implementation_cases(id) ON DELETE RESTRICT,
 native_onboarding_id uuid NOT NULL UNIQUE REFERENCES ledger.onboarding_cases(id) ON DELETE RESTRICT,
 governing_relation_id uuid NOT NULL REFERENCES reality.responsibility_relations(id) ON DELETE RESTRICT,
 governance_evidence_id uuid NOT NULL UNIQUE,
 governance_sha256 text NOT NULL CHECK(governance_sha256 ~ '^[0-9a-f]{64}$'),
 operating_model_evidence_id uuid NOT NULL UNIQUE,
 operating_model_sha256 text NOT NULL CHECK(operating_model_sha256 ~ '^[0-9a-f]{64}$'),
 runtime_evidence_id uuid NOT NULL UNIQUE,
 runtime_sha256 text NOT NULL CHECK(runtime_sha256 ~ '^[0-9a-f]{64}$'),
 review_source text NOT NULL CHECK(length(btrim(review_source)) BETWEEN 1 AND 1000),
 operating_boundary text NOT NULL CHECK(length(btrim(operating_boundary)) BETWEEN 1 AND 2000),
 operating_model text NOT NULL CHECK(length(btrim(operating_model)) BETWEEN 1 AND 6000),
 reviewed_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 expires_at timestamptz NOT NULL,
 sponsor_decision text CHECK(sponsor_decision IN ('accepted','declined')),
 sponsor_decided_at timestamptz,
 withdrawn_at timestamptz,
 activated_ledger_id uuid UNIQUE REFERENCES ledger.ledgers(id) ON DELETE RESTRICT,
 routing_organization_id uuid UNIQUE REFERENCES atlas.organizations(id) ON DELETE RESTRICT,
 CHECK(expires_at>reviewed_at),
 CHECK(governance_evidence_id<>operating_model_evidence_id AND governance_evidence_id<>runtime_evidence_id AND operating_model_evidence_id<>runtime_evidence_id),
 CHECK(governance_sha256<>operating_model_sha256 AND governance_sha256<>runtime_sha256 AND operating_model_sha256<>runtime_sha256),
 CHECK((sponsor_decision IS NULL AND sponsor_decided_at IS NULL) OR
       (sponsor_decision IS NOT NULL AND sponsor_decided_at IS NOT NULL AND sponsor_decided_at<expires_at)),
 CHECK((activated_ledger_id IS NULL AND routing_organization_id IS NULL) OR
       (activated_ledger_id IS NOT NULL AND routing_organization_id IS NOT NULL AND sponsor_decision='accepted' AND withdrawn_at IS NULL))
);
ALTER TABLE atlas.institutional_pilot_activation_reviews ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE atlas.institutional_pilot_activation_reviews FROM PUBLIC,anon,authenticated,service_role;

-- Exact current source, claim and canonical jurisdiction. Lock these rows
-- for every consequential command. No legacy identity or root is evidence.
CREATE FUNCTION atlas.pilot_activation_source_current_internal_v1(p_case uuid,p_relation uuid)
RETURNS atlas.implementation_cases LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=''
AS $fn$
DECLARE c atlas.implementation_cases%ROWTYPE; n ledger.onboarding_cases%ROWTYPE;
BEGIN
 SELECT * INTO c FROM atlas.implementation_cases i WHERE i.id=p_case AND i.case_origin='institutional_pilot' FOR UPDATE;
 IF NOT FOUND OR c.state NOT IN ('in_implementation','partially_active') OR c.pilot_sponsor_decision IS DISTINCT FROM 'accepted'
 OR NOT atlas.institutional_pilot_actor_current_internal_v1(c.pilot_sponsor_auth_id,c.pilot_sponsor_person_id)
 OR NOT atlas.institutional_pilot_practitioner_current_internal_v1(c.pilot_practitioner_auth_id,c.pilot_practitioner_person_id)
 THEN RAISE EXCEPTION 'Pilot activation unavailable' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM atlas.implementation_case_participants p WHERE p.implementation_case_id=c.id
 AND p.relationship_kind='setup_sponsor' AND p.human_user_id=c.pilot_sponsor_auth_id AND p.active AND p.ended_at IS NULL AND p.verified_at IS NOT NULL FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Pilot activation unavailable' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM atlas.implementation_case_participants p WHERE p.implementation_case_id=c.id
 AND p.relationship_kind='practitioner' AND p.human_user_id=c.pilot_practitioner_auth_id AND p.active AND p.ended_at IS NULL FOR SHARE;
 IF NOT FOUND OR EXISTS(SELECT 1 FROM atlas.implementation_case_participants p WHERE p.implementation_case_id=c.id AND p.active
 AND ((p.relationship_kind='setup_sponsor' AND p.human_user_id<>c.pilot_sponsor_auth_id)
 OR (p.relationship_kind='practitioner' AND p.human_user_id<>c.pilot_practitioner_auth_id)))
 THEN RAISE EXCEPTION 'Pilot activation unavailable' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM reality.entities e WHERE e.id=c.pilot_subject_entity_id AND e.entity_kind IN ('business','institution') AND e.identity_state='canonical' FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Pilot activation unavailable' USING ERRCODE='42501'; END IF;
 SELECT * INTO n FROM ledger.onboarding_cases x WHERE x.id=c.pilot_native_onboarding_id FOR UPDATE;
 IF NOT FOUND OR n.case_kind<>'practitioner_onboarding' OR n.subject_entity_id IS DISTINCT FROM c.pilot_subject_entity_id
 OR n.requested_by_person_entity_id IS DISTINCT FROM c.pilot_sponsor_person_id
 OR n.practitioner_person_entity_id IS DISTINCT FROM c.pilot_practitioner_person_id
 OR n.onboarding_basis->>'source' IS DISTINCT FROM 'institutional_pilot_native_admission_v1'
 OR n.onboarding_basis->>'implementationCaseId' IS DISTINCT FROM c.id::text
 OR n.onboarding_basis->>'pilotApprovalId' IS DISTINCT FROM c.pilot_approval_id::text
 OR n.onboarding_basis->>'boundaryKey' IS DISTINCT FROM c.pilot_boundary_key
 OR n.onboarding_basis->>'boundaryDescription' IS DISTINCT FROM c.pilot_boundary_description
 OR n.onboarding_state NOT IN ('in_progress','ready_to_activate','completed')
 THEN RAISE EXCEPTION 'Pilot activation unavailable' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM reality.entity_claims q WHERE q.id=n.verified_claim_id AND q.claimant_person_entity_id=c.pilot_sponsor_person_id
 AND q.claimed_entity_id=c.pilot_subject_entity_id AND q.claim_state='verified' AND q.verified_at IS NOT NULL AND q.closed_at IS NULL FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Pilot activation unavailable' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM reality.responsibility_relations rr WHERE rr.id=p_relation
 AND rr.carrier_person_entity_id=c.pilot_sponsor_person_id
 AND rr.responsibility_key='institutional_ledger_establishment'
 AND rr.relation_state='active' AND rr.began_at<=now() AND rr.ended_at IS NULL
 AND rr.jurisdiction_kind='entity' AND rr.jurisdiction_entity_id=c.pilot_subject_entity_id
 AND 'ledger.initial_activation.consent'=ANY(rr.permitted_operations)
 AND rr.scope @> jsonb_build_object('implementationCaseId',c.id,'boundaryKey',c.pilot_boundary_key)
 FOR SHARE;
 IF NOT FOUND OR reality.resolve_responsibility_relation_v1(c.pilot_sponsor_person_id,
 'institutional_ledger_establishment','ledger.initial_activation.consent','entity',c.pilot_subject_entity_id,NULL,
 jsonb_build_object('implementationCaseId',c.id,'boundaryKey',c.pilot_boundary_key)) IS DISTINCT FROM p_relation
 THEN RAISE EXCEPTION 'Exact governing responsibility required' USING ERRCODE='42501'; END IF;
 RETURN c;
END;
$fn$;

-- Custodian attestation ONLY. This stores the reviewed evidence correspondence,
-- not verification of external artifact contents by SQL. Prior to a live
-- carrier, independent custody must authenticate all three artifacts and the
-- responsibility establishment; no end-user or service-role input can attest.
CREATE FUNCTION atlas.prepare_institutional_pilot_activation_review_internal_v1(
 p_case uuid,p_relation uuid,p_governance uuid,p_governance_sha text,
 p_model uuid,p_model_sha text,p_runtime uuid,p_runtime_sha text,
 p_source text,p_model_text text,p_expiry timestamptz
) RETURNS jsonb LANGUAGE plpgsql SECURITY INVOKER SET search_path=''
AS $fn$
DECLARE c atlas.implementation_cases%ROWTYPE; a atlas.institutional_pilot_activation_reviews%ROWTYPE;
BEGIN
 c:=atlas.pilot_activation_source_current_internal_v1(p_case,p_relation);
 IF NOT EXISTS(SELECT 1 FROM ledger.onboarding_cases n WHERE n.id=c.pilot_native_onboarding_id AND n.onboarding_state='in_progress')
 OR p_expiry IS NULL OR p_expiry<=clock_timestamp() OR p_expiry>clock_timestamp()+interval '30 days'
 THEN RAISE EXCEPTION 'Activation review unavailable' USING ERRCODE='42501'; END IF;
 SELECT * INTO a FROM atlas.institutional_pilot_activation_reviews r WHERE r.implementation_case_id=c.id FOR UPDATE;
 IF FOUND THEN
  IF a.governing_relation_id IS DISTINCT FROM p_relation OR a.governance_evidence_id IS DISTINCT FROM p_governance
  OR a.governance_sha256 IS DISTINCT FROM p_governance_sha OR a.operating_model_evidence_id IS DISTINCT FROM p_model
  OR a.operating_model_sha256 IS DISTINCT FROM p_model_sha OR a.runtime_evidence_id IS DISTINCT FROM p_runtime
  OR a.runtime_sha256 IS DISTINCT FROM p_runtime_sha OR a.review_source IS DISTINCT FROM btrim(p_source)
  OR a.operating_model IS DISTINCT FROM btrim(p_model_text) OR a.expires_at IS DISTINCT FROM p_expiry
  OR a.withdrawn_at IS NOT NULL THEN RAISE EXCEPTION 'Activation review requires reconciliation' USING ERRCODE='23505'; END IF;
  RETURN jsonb_build_object('ok',true,'reviewId',a.id,'idempotent',true,'ledgerCreated',false);
 END IF;
 INSERT INTO atlas.institutional_pilot_activation_reviews(implementation_case_id,native_onboarding_id,governing_relation_id,
 governance_evidence_id,governance_sha256,operating_model_evidence_id,operating_model_sha256,runtime_evidence_id,runtime_sha256,
 review_source,operating_boundary,operating_model,expires_at)
 VALUES(c.id,c.pilot_native_onboarding_id,p_relation,p_governance,p_governance_sha,p_model,p_model_sha,p_runtime,p_runtime_sha,
 btrim(p_source),c.pilot_boundary_description,btrim(p_model_text),p_expiry) RETURNING * INTO a;
 RETURN jsonb_build_object('ok',true,'reviewId',a.id,'idempotent',false,'ledgerCreated',false);
END;
$fn$;

CREATE FUNCTION atlas.withdraw_institutional_pilot_activation_review_internal_v1(p_case uuid)
RETURNS void LANGUAGE plpgsql SECURITY INVOKER SET search_path=''
AS $fn$
BEGIN
 PERFORM 1 FROM atlas.implementation_cases c WHERE c.id=p_case FOR UPDATE;
 UPDATE atlas.institutional_pilot_activation_reviews SET withdrawn_at=clock_timestamp()
 WHERE implementation_case_id=p_case AND activated_ledger_id IS NULL AND withdrawn_at IS NULL;
 IF NOT FOUND THEN RAISE EXCEPTION 'Review unavailable' USING ERRCODE='42501'; END IF;
END;
$fn$;

-- Review the exact separate activation proposal as its sponsor. No inferred
-- consent from earlier institutional intake. No unreviewed model mutation.
CREATE FUNCTION atlas.institutional_pilot_activation_sponsor_internal_v1(p_review uuid,p_decision text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $fn$
DECLARE a atlas.institutional_pilot_activation_reviews%ROWTYPE; c atlas.implementation_cases%ROWTYPE;
 v_actor uuid:=atlas.existing_person_claim_signed_actor_v1(); v_decision text;
BEGIN
 SELECT r.* INTO a FROM atlas.institutional_pilot_activation_reviews r JOIN atlas.implementation_cases i ON i.id=r.implementation_case_id
 WHERE r.id=p_review AND i.pilot_sponsor_auth_id=v_actor;
 IF NOT FOUND THEN RAISE EXCEPTION 'Activation review unavailable' USING ERRCODE='42501'; END IF;
 c:=atlas.pilot_activation_source_current_internal_v1(a.implementation_case_id,a.governing_relation_id);
 SELECT * INTO STRICT a FROM atlas.institutional_pilot_activation_reviews WHERE id=p_review FOR UPDATE;
 IF a.withdrawn_at IS NOT NULL OR a.activated_ledger_id IS NOT NULL OR a.expires_at<=clock_timestamp()
 THEN RAISE EXCEPTION 'Activation review unavailable' USING ERRCODE='42501'; END IF;
 IF p_decision IS NULL THEN
  RETURN jsonb_build_object('ok',true,'reviewId',a.id,'implementationCaseId',c.id,
  'boundary',a.operating_boundary,'operatingModel',a.operating_model,'decision',a.sponsor_decision,
  'expiresAt',a.expires_at,'participationOnActivation',true,'ledgerCreated',false);
 END IF;
 IF p_decision NOT IN ('accept','decline') THEN RAISE EXCEPTION 'Explicit activation decision required' USING ERRCODE='22023'; END IF;
 v_decision:=CASE WHEN p_decision='accept' THEN 'accepted' ELSE 'declined' END;
 IF a.sponsor_decision IS NOT NULL AND a.sponsor_decision<>v_decision THEN RAISE EXCEPTION 'Activation decision already recorded' USING ERRCODE='42501'; END IF;
 IF a.sponsor_decision=v_decision THEN RETURN jsonb_build_object('ok',true,'reviewId',a.id,'decision',v_decision,'idempotent',true,'ledgerCreated',false); END IF;
 UPDATE atlas.institutional_pilot_activation_reviews SET sponsor_decision=v_decision,sponsor_decided_at=clock_timestamp() WHERE id=a.id;
 RETURN jsonb_build_object('ok',true,'reviewId',a.id,'decision',v_decision,'idempotent',false,'ledgerCreated',false);
END;
$fn$;

-- Replace only the pilot hold, preserving immutable admission source and the
-- canonical Ledger activation guard/context-birth/completion triggers.
CREATE OR REPLACE FUNCTION ledger.guard_held_institutional_pilot_onboarding_v1()
RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path=''
AS $fn$
DECLARE a atlas.institutional_pilot_activation_reviews%ROWTYPE; c atlas.implementation_cases%ROWTYPE;
BEGIN
 IF TG_OP='UPDATE' AND OLD.onboarding_basis->>'source'='institutional_pilot_native_admission_v1' THEN
  IF NEW.subject_entity_id IS DISTINCT FROM OLD.subject_entity_id
  OR NEW.requested_by_person_entity_id IS DISTINCT FROM OLD.requested_by_person_entity_id
  OR NEW.practitioner_person_entity_id IS DISTINCT FROM OLD.practitioner_person_entity_id
  OR NEW.verified_claim_id IS DISTINCT FROM OLD.verified_claim_id
  OR NEW.case_kind IS DISTINCT FROM OLD.case_kind OR NEW.onboarding_basis IS DISTINCT FROM OLD.onboarding_basis
  OR NEW.desired_ledger_name IS DISTINCT FROM OLD.desired_ledger_name
  THEN RAISE EXCEPTION 'Pilot onboarding source identity immutable' USING ERRCODE='23514'; END IF;
 END IF;
 IF NEW.onboarding_basis->>'source' IS DISTINCT FROM 'institutional_pilot_native_admission_v1' THEN RETURN NEW; END IF;
 IF NEW.onboarding_state IN ('in_progress','practitioner_assigned','cancelled') AND NEW.ready_at IS NULL AND NEW.completed_at IS NULL
 THEN
  IF TG_OP='UPDATE' AND OLD.onboarding_state IN ('ready_to_activate','completed','cancelled') AND NEW.onboarding_state IS DISTINCT FROM OLD.onboarding_state
  THEN RAISE EXCEPTION 'Pilot onboarding lifecycle cannot rewind' USING ERRCODE='23514'; END IF;
  RETURN NEW;
 END IF;
 IF TG_OP<>'UPDATE' THEN RAISE EXCEPTION 'Pilot activation held for governed operating model and runtime proof' USING ERRCODE='23514'; END IF;
 SELECT * INTO a FROM atlas.institutional_pilot_activation_reviews r WHERE r.native_onboarding_id=NEW.id
 AND r.sponsor_decision='accepted' AND r.withdrawn_at IS NULL AND r.expires_at>clock_timestamp();
 IF NOT FOUND THEN RAISE EXCEPTION 'Pilot activation held for governed operating model and runtime proof' USING ERRCODE='23514'; END IF;
 c:=atlas.pilot_activation_source_current_internal_v1(a.implementation_case_id,a.governing_relation_id);
 IF atlas.existing_person_claim_signed_actor_v1() IS DISTINCT FROM c.pilot_practitioner_auth_id
 THEN RAISE EXCEPTION 'Assigned signed practitioner required' USING ERRCODE='42501'; END IF;
 IF OLD.onboarding_state='in_progress' AND NEW.onboarding_state='ready_to_activate' AND NEW.completed_at IS NULL THEN RETURN NEW; END IF;
 IF OLD.onboarding_state='ready_to_activate' AND NEW.onboarding_state='completed'
 AND EXISTS(SELECT 1 FROM ledger.ledgers l WHERE l.onboarding_case_id=NEW.id AND l.subject_entity_id=NEW.subject_entity_id)
 THEN RETURN NEW; END IF;
 RAISE EXCEPTION 'Invalid pilot activation transition' USING ERRCODE='23514';
END;
$fn$;

-- Atomic activation. Native Ledger is the original; same-ID Atlas Ledger and
-- Organization participation are routing projections, not authority.
-- No legacy owner membership, Principal root grant or billing is created.
CREATE FUNCTION atlas.activate_institutional_pilot_native_ledger_internal_v1(p_review uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $fn$
DECLARE a atlas.institutional_pilot_activation_reviews%ROWTYPE; c atlas.implementation_cases%ROWTYPE;
 n ledger.onboarding_cases%ROWTYPE; l ledger.ledgers%ROWTYPE;
 v_actor uuid:=atlas.existing_person_claim_signed_actor_v1(); v_org uuid; v_key text; v_seat uuid;
BEGIN
 SELECT r.* INTO a FROM atlas.institutional_pilot_activation_reviews r JOIN atlas.implementation_cases i ON i.id=r.implementation_case_id
 WHERE r.id=p_review AND i.pilot_practitioner_auth_id=v_actor;
 IF NOT FOUND THEN RAISE EXCEPTION 'Pilot activation unavailable' USING ERRCODE='42501'; END IF;
 c:=atlas.pilot_activation_source_current_internal_v1(a.implementation_case_id,a.governing_relation_id);
 SELECT * INTO STRICT a FROM atlas.institutional_pilot_activation_reviews WHERE id=p_review FOR UPDATE;
 IF a.sponsor_decision IS DISTINCT FROM 'accepted' OR a.withdrawn_at IS NOT NULL
 THEN RAISE EXCEPTION 'Pilot activation unavailable' USING ERRCODE='42501'; END IF;
 SELECT * INTO STRICT n FROM ledger.onboarding_cases WHERE id=a.native_onboarding_id;
 IF a.activated_ledger_id IS NOT NULL THEN
  SELECT * INTO l FROM ledger.ledgers x WHERE x.id=a.activated_ledger_id AND x.onboarding_case_id=n.id
  AND x.subject_entity_id=c.pilot_subject_entity_id AND x.ledger_state='active' AND x.retired_at IS NULL;
  IF NOT FOUND OR n.onboarding_state<>'completed' OR NOT atlas.person_has_native_ledger_connection_v1(a.routing_organization_id,l.id,c.pilot_sponsor_person_id)
  THEN RAISE EXCEPTION 'Activation correspondence requires reconciliation' USING ERRCODE='23514'; END IF;
  RETURN jsonb_build_object('ok',true,'ledgerId',l.id,'contextEntityId',l.canonical_context_entity_id,'organizationId',a.routing_organization_id,'idempotent',true,'legacyRootGranted',false);
 END IF;
 IF a.expires_at<=clock_timestamp() OR n.onboarding_state<>'in_progress' THEN RAISE EXCEPTION 'Pilot activation unavailable' USING ERRCODE='42501'; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('native_initial_institutional_onboarding:'||c.pilot_subject_entity_id::text,0));
 IF EXISTS(SELECT 1 FROM ledger.ledgers x WHERE x.subject_entity_id=c.pilot_subject_entity_id)
 OR EXISTS(SELECT 1 FROM ledger.onboarding_cases x WHERE x.subject_entity_id=c.pilot_subject_entity_id AND x.id<>n.id AND x.onboarding_state<>'cancelled')
 OR EXISTS(SELECT 1 FROM compatibility.legacy_bindings x WHERE x.legacy_schema='atlas' AND x.legacy_table='organizations'
 AND x.new_schema='reality' AND x.new_table='entities' AND x.new_id=c.pilot_subject_entity_id AND x.disposition='maps_to')
 THEN RAISE EXCEPTION 'Existing institutional correspondence requires reconciliation' USING ERRCODE='23514'; END IF;
 v_key:='native-pilot:'||c.id::text;
 UPDATE ledger.onboarding_cases SET onboarding_state='ready_to_activate',ready_at=clock_timestamp(),updated_at=clock_timestamp() WHERE id=n.id;
 INSERT INTO ledger.ledgers(subject_entity_id,onboarding_case_id,stable_key,name,metadata)
 VALUES(c.pilot_subject_entity_id,n.id,v_key,n.desired_ledger_name,jsonb_build_object('activationReviewId',a.id))
 RETURNING * INTO l;
 IF l.canonical_context_entity_id IS NULL OR NOT EXISTS(SELECT 1 FROM ledger.onboarding_cases x WHERE x.id=n.id AND x.onboarding_state='completed')
 THEN RAISE EXCEPTION 'Native atomic activation incomplete' USING ERRCODE='23514'; END IF;
 INSERT INTO ledger.seats(ledger_id,person_entity_id,seat_basis)
 VALUES(l.id,c.pilot_sponsor_person_id,jsonb_build_object('source','signed_pilot_activation_consent_v1','reviewId',a.id))
 RETURNING id INTO v_seat;
 INSERT INTO atlas.organizations(stable_key,name,status,onboarding_state,metadata)
 VALUES(v_key,n.desired_ledger_name,'active','ready',jsonb_build_object('routingOnly',true,'canonicalSubjectId',c.pilot_subject_entity_id,'activationReviewId',a.id))
 RETURNING id INTO v_org;
 INSERT INTO atlas.ledgers(id,stable_key,organization_id,name,metadata)
 VALUES(l.id,v_key,v_org,l.name,jsonb_build_object('routingOnly',true,'nativeLedgerId',l.id));
 INSERT INTO atlas.ledger_organization_participations(ledger_id,organization_id,participation_kind,is_compatibility_primary,basis)
 VALUES(l.id,v_org,'governing',true,jsonb_build_object('source','native_pilot_activation_routing_v1','reviewId',a.id));
 INSERT INTO compatibility.legacy_bindings(legacy_schema,legacy_table,legacy_key,disposition,new_schema,new_table,new_id,basis)
 VALUES('atlas','organizations',v_org::text,'maps_to','reality','entities',c.pilot_subject_entity_id,jsonb_build_object('activationReviewId',a.id)),
 ('atlas','ledgers',l.id::text,'maps_to','ledger','ledgers',l.id,jsonb_build_object('activationReviewId',a.id));
 IF NOT atlas.person_has_native_ledger_connection_v1(v_org,l.id,c.pilot_sponsor_person_id)
 THEN RAISE EXCEPTION 'Native routing correspondence incomplete' USING ERRCODE='23514'; END IF;
 UPDATE atlas.institutional_pilot_activation_reviews SET activated_ledger_id=l.id,routing_organization_id=v_org WHERE id=a.id;
 UPDATE atlas.implementation_cases SET state='partially_active',updated_at=clock_timestamp() WHERE id=c.id;
 RETURN jsonb_build_object('ok',true,'ledgerId',l.id,'contextEntityId',l.canonical_context_entity_id,'organizationId',v_org,
 'seatId',v_seat,'idempotent',false,'legacyRootGranted',false);
END;
$fn$;

REVOKE ALL ON FUNCTION atlas.pilot_activation_source_current_internal_v1(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION atlas.prepare_institutional_pilot_activation_review_internal_v1(uuid,uuid,uuid,text,uuid,text,uuid,text,text,text,timestamptz) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION atlas.withdraw_institutional_pilot_activation_review_internal_v1(uuid) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION atlas.institutional_pilot_activation_sponsor_internal_v1(uuid,text) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION atlas.activate_institutional_pilot_native_ledger_internal_v1(uuid) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION ledger.guard_held_institutional_pilot_onboarding_v1() FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.read_institutional_pilot_activation_self_api_v1(p_review uuid)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path=''
AS $fn$ SELECT atlas.institutional_pilot_activation_sponsor_internal_v1(p_review,NULL); $fn$;
CREATE FUNCTION public.respond_institutional_pilot_activation_self_api_v1(p_review uuid,p_decision text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $fn$
BEGIN
 IF p_decision IS NULL THEN RAISE EXCEPTION 'Explicit activation decision required' USING ERRCODE='22023'; END IF;
 RETURN atlas.institutional_pilot_activation_sponsor_internal_v1(p_review,p_decision);
END;
$fn$;
CREATE FUNCTION public.activate_institutional_pilot_native_ledger_self_api_v1(p_review uuid)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path=''
AS $fn$ SELECT atlas.activate_institutional_pilot_native_ledger_internal_v1(p_review); $fn$;
REVOKE ALL ON FUNCTION public.read_institutional_pilot_activation_self_api_v1(uuid) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.respond_institutional_pilot_activation_self_api_v1(uuid,text) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.activate_institutional_pilot_native_ledger_self_api_v1(uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.read_institutional_pilot_activation_self_api_v1(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.respond_institutional_pilot_activation_self_api_v1(uuid,text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.activate_institutional_pilot_native_ledger_self_api_v1(uuid) TO authenticated;
COMMIT;
