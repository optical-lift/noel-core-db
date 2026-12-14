-- HELD SOURCE ONLY: no live admission or migration authority.
-- Reuse atlas.implementation_cases; this is not Ledger activation or identity birth.
BEGIN;

ALTER TABLE atlas.implementation_cases
 ADD COLUMN pilot_approval_id uuid,
 ADD COLUMN pilot_approval_source text,
 ADD COLUMN pilot_subject_entity_id uuid REFERENCES reality.entities(id) ON DELETE RESTRICT,
 ADD COLUMN pilot_boundary_key text,
 ADD COLUMN pilot_boundary_description text,
 ADD COLUMN pilot_sponsor_person_id uuid REFERENCES reality.entities(id) ON DELETE RESTRICT,
 ADD COLUMN pilot_sponsor_auth_id uuid REFERENCES auth.users(id) ON DELETE RESTRICT,
 ADD COLUMN pilot_practitioner_person_id uuid REFERENCES reality.entities(id) ON DELETE RESTRICT,
 ADD COLUMN pilot_practitioner_auth_id uuid REFERENCES auth.users(id) ON DELETE RESTRICT,
 ADD COLUMN pilot_consent_expires_at timestamptz,
 ADD COLUMN pilot_sponsor_decision text,
 ADD COLUMN pilot_sponsor_decided_at timestamptz;

ALTER TABLE atlas.implementation_cases
 DROP CONSTRAINT implementation_cases_exact_origin_v1,
 ADD CONSTRAINT implementation_cases_exact_origin_v1 CHECK (
  (case_origin='paid_institutional' AND implementation_purchase_id IS NOT NULL
    AND personal_subject_person_entity_id IS NULL)
  OR (case_origin='personal_atlas' AND implementation_purchase_id IS NULL
    AND personal_subject_person_entity_id IS NOT NULL)
  OR (case_origin='institutional_pilot' AND implementation_purchase_id IS NULL
    AND personal_subject_person_entity_id IS NULL)
 ),
 ADD CONSTRAINT implementation_cases_pilot_shape_v1 CHECK (
 CASE WHEN case_origin='institutional_pilot' THEN
   pilot_approval_id IS NOT NULL AND pilot_approval_source IS NOT NULL
   AND length(btrim(pilot_approval_source)) BETWEEN 1 AND 1000
   AND pilot_subject_entity_id IS NOT NULL
   AND pilot_boundary_key IS NOT NULL AND length(btrim(pilot_boundary_key)) BETWEEN 1 AND 240
   AND pilot_boundary_description IS NOT NULL AND length(btrim(pilot_boundary_description)) BETWEEN 1 AND 2000
   AND pilot_sponsor_person_id IS NOT NULL AND pilot_sponsor_auth_id IS NOT NULL
   AND pilot_practitioner_person_id IS NOT NULL AND pilot_practitioner_auth_id IS NOT NULL
   AND pilot_sponsor_person_id<>pilot_practitioner_person_id
   AND pilot_sponsor_auth_id<>pilot_practitioner_auth_id
   AND pilot_consent_expires_at IS NOT NULL AND pilot_consent_expires_at>opened_at
   AND ((pilot_sponsor_decision IS NULL AND pilot_sponsor_decided_at IS NULL
         AND state IN ('awaiting_setup_human','cancelled'))
     OR (pilot_sponsor_decision IS NOT NULL AND pilot_sponsor_decision='accepted'
         AND pilot_sponsor_decided_at IS NOT NULL AND pilot_sponsor_decided_at<pilot_consent_expires_at
         AND state<>'awaiting_setup_human')
     OR (pilot_sponsor_decision IS NOT NULL AND pilot_sponsor_decision='declined'
         AND pilot_sponsor_decided_at IS NOT NULL AND pilot_sponsor_decided_at<pilot_consent_expires_at
         AND state='cancelled'))
 ELSE pilot_approval_id IS NULL AND pilot_approval_source IS NULL
   AND pilot_subject_entity_id IS NULL AND pilot_boundary_key IS NULL
   AND pilot_boundary_description IS NULL AND pilot_sponsor_person_id IS NULL
   AND pilot_sponsor_auth_id IS NULL AND pilot_practitioner_person_id IS NULL
   AND pilot_practitioner_auth_id IS NULL AND pilot_consent_expires_at IS NULL
   AND pilot_sponsor_decision IS NULL AND pilot_sponsor_decided_at IS NULL
 END
 );
CREATE UNIQUE INDEX implementation_pilot_approval_uq
 ON atlas.implementation_cases(pilot_approval_id) WHERE case_origin='institutional_pilot';
CREATE UNIQUE INDEX implementation_pilot_open_boundary_uq
 ON atlas.implementation_cases(pilot_subject_entity_id,pilot_boundary_key)
 WHERE case_origin='institutional_pilot' AND state NOT IN ('closed','cancelled');

-- Exact canonical existing Person, current verified credential. No identity by
-- email, no account creation, no inferred standing or employment.
CREATE FUNCTION atlas.institutional_pilot_actor_current_internal_v1(p_auth uuid,p_person uuid)
RETURNS boolean LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=''
AS $fn$
DECLARE v_bound uuid;
BEGIN
 IF p_auth IS NULL OR p_person IS NULL THEN RETURN false; END IF;
 IF (SELECT count(*) FROM reality.auth_person_bindings b WHERE b.auth_user_id=p_auth
     AND b.binding_state='active' AND b.retired_at IS NULL)<>1 THEN RETURN false; END IF;
 BEGIN
  SELECT b.person_entity_id INTO STRICT v_bound
  FROM reality.auth_person_bindings b
  JOIN reality.entities e ON e.id=b.person_entity_id
  JOIN auth.users u ON u.id=b.auth_user_id
  WHERE b.auth_user_id=p_auth AND b.binding_state='active' AND b.retired_at IS NULL
  AND e.entity_kind='person' AND e.identity_state='canonical'
  AND u.deleted_at IS NULL AND u.email_confirmed_at IS NOT NULL
  AND NOT coalesce(u.is_anonymous,false) AND (u.banned_until IS NULL OR u.banned_until<=now())
  FOR SHARE OF b,e,u;
 EXCEPTION WHEN no_data_found OR too_many_rows THEN RETURN false;
 END;
 RETURN v_bound=p_person;
END;
$fn$;

CREATE FUNCTION atlas.institutional_pilot_practitioner_current_internal_v1(p_auth uuid,p_person uuid)
RETURNS boolean LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=''
AS $fn$
BEGIN
 IF NOT atlas.institutional_pilot_actor_current_internal_v1(p_auth,p_person) THEN RETURN false; END IF;
 PERFORM 1 FROM atlas.implementation_practitioners p
 WHERE p.human_user_id=p_auth AND p.status='active' AND p.ended_at IS NULL FOR SHARE;
 RETURN FOUND;
END;
$fn$;

-- Custodian-only proposal. The approval ID and source are evidence supplied by
-- the separately authorized source custodian, NOT an end-user proof of authority.
-- No API grant, no production invocation, no service-role transport.
CREATE FUNCTION atlas.admit_institutional_pilot_case_internal_v1(
 p_approval_id uuid,p_approval_source text,p_subject uuid,p_boundary_key text,p_boundary_description text,
 p_sponsor_person uuid,p_sponsor_auth uuid,p_practitioner_person uuid,p_practitioner_auth uuid,
 p_consent_expires_at timestamptz
) RETURNS jsonb LANGUAGE plpgsql SECURITY INVOKER SET search_path=''
AS $fn$
DECLARE v_case atlas.implementation_cases%ROWTYPE;
BEGIN
 IF p_approval_id IS NULL OR p_approval_source IS NULL OR length(btrim(p_approval_source)) NOT BETWEEN 1 AND 1000
 OR p_subject IS NULL OR p_boundary_key IS NULL OR length(btrim(p_boundary_key)) NOT BETWEEN 1 AND 240
 OR p_boundary_description IS NULL OR length(btrim(p_boundary_description)) NOT BETWEEN 1 AND 2000
 OR p_sponsor_person IS NULL OR p_sponsor_auth IS NULL OR p_practitioner_person IS NULL OR p_practitioner_auth IS NULL
 OR p_sponsor_person=p_practitioner_person OR p_sponsor_auth=p_practitioner_auth
 OR p_consent_expires_at IS NULL THEN
  RAISE EXCEPTION 'Exact separately approved pilot source and distinct participants required' USING ERRCODE='22023';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('institutional_pilot_approval:'||p_approval_id::text,0));
 SELECT * INTO v_case FROM atlas.implementation_cases c WHERE c.pilot_approval_id=p_approval_id FOR UPDATE;
 IF FOUND THEN
  IF v_case.pilot_approval_source IS DISTINCT FROM btrim(p_approval_source)
  OR v_case.pilot_subject_entity_id IS DISTINCT FROM p_subject
  OR v_case.pilot_boundary_key IS DISTINCT FROM btrim(p_boundary_key)
  OR v_case.pilot_boundary_description IS DISTINCT FROM btrim(p_boundary_description)
  OR v_case.pilot_sponsor_person_id IS DISTINCT FROM p_sponsor_person
  OR v_case.pilot_sponsor_auth_id IS DISTINCT FROM p_sponsor_auth
  OR v_case.pilot_practitioner_person_id IS DISTINCT FROM p_practitioner_person
  OR v_case.pilot_practitioner_auth_id IS DISTINCT FROM p_practitioner_auth
  OR v_case.pilot_consent_expires_at IS DISTINCT FROM p_consent_expires_at THEN
   RAISE EXCEPTION 'Pilot approval already used for a different scope' USING ERRCODE='23505';
  END IF;
  RETURN jsonb_build_object('ok',true,'implementationCaseId',v_case.id,'state',v_case.state,
   'idempotent',true,'purchaseCreated',false,'ledgerCreated',false);
 END IF;
 IF p_consent_expires_at<=now() OR p_consent_expires_at>now()+interval '30 days'
 OR NOT atlas.institutional_pilot_actor_current_internal_v1(p_sponsor_auth,p_sponsor_person)
 OR NOT atlas.institutional_pilot_practitioner_current_internal_v1(p_practitioner_auth,p_practitioner_person) THEN
  RAISE EXCEPTION 'Pilot participants or consent period unavailable' USING ERRCODE='42501';
 END IF;
 PERFORM 1 FROM reality.entities e WHERE e.id=p_subject
 AND e.identity_state='canonical' AND e.entity_kind IN ('business','institution') FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Canonical institutional subject required' USING ERRCODE='42501'; END IF;
 INSERT INTO atlas.implementation_cases(case_origin,state,pilot_approval_id,pilot_approval_source,
  pilot_subject_entity_id,pilot_boundary_key,pilot_boundary_description,
  pilot_sponsor_person_id,pilot_sponsor_auth_id,pilot_practitioner_person_id,pilot_practitioner_auth_id,pilot_consent_expires_at)
 VALUES('institutional_pilot','awaiting_setup_human',p_approval_id,btrim(p_approval_source),
  p_subject,btrim(p_boundary_key),btrim(p_boundary_description),p_sponsor_person,p_sponsor_auth,
  p_practitioner_person,p_practitioner_auth,p_consent_expires_at)
 RETURNING * INTO v_case;
 INSERT INTO atlas.implementation_case_participants(implementation_case_id,human_user_id,relationship_kind,basis)
 VALUES(v_case.id,p_practitioner_auth,'practitioner',
  jsonb_build_object('source','institutional_pilot_admission_v1','approvalId',p_approval_id,
   'personId',p_practitioner_person));
 RETURN jsonb_build_object('ok',true,'implementationCaseId',v_case.id,'state',v_case.state,
  'idempotent',false,'purchaseCreated',false,'ledgerCreated',false);
END;
$fn$;

-- Sponsor must see the exact subject and proposed operational boundary, then
-- make an independent signed decision. Held internal functions only: no grant
-- or browser exposure until the generic case privacy and claim paths are sealed.
CREATE FUNCTION atlas.read_institutional_pilot_sponsor_internal_v1(p_case_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $fn$
DECLARE v_case atlas.implementation_cases%ROWTYPE; v_subject text;
 v_actor uuid:=atlas.existing_person_claim_signed_actor_v1();
BEGIN
 SELECT * INTO v_case FROM atlas.implementation_cases c WHERE c.id=p_case_id
 AND c.case_origin='institutional_pilot' AND c.pilot_sponsor_auth_id=v_actor
 AND c.state='awaiting_setup_human' AND c.pilot_consent_expires_at>clock_timestamp() FOR SHARE;
 IF NOT FOUND OR NOT atlas.institutional_pilot_actor_current_internal_v1(auth.uid(),v_case.pilot_sponsor_person_id)
 OR NOT atlas.institutional_pilot_practitioner_current_internal_v1(v_case.pilot_practitioner_auth_id,v_case.pilot_practitioner_person_id)
 THEN RAISE EXCEPTION 'Pilot unavailable' USING ERRCODE='42501'; END IF;
 IF NOT EXISTS(SELECT 1 FROM atlas.implementation_case_participants p WHERE p.implementation_case_id=v_case.id
 AND p.relationship_kind='practitioner' AND p.human_user_id=v_case.pilot_practitioner_auth_id
 AND p.active AND p.ended_at IS NULL) THEN RAISE EXCEPTION 'Pilot unavailable' USING ERRCODE='42501'; END IF;
 SELECT e.display_name INTO v_subject FROM reality.entities e WHERE e.id=v_case.pilot_subject_entity_id
 AND e.identity_state='canonical' AND e.entity_kind IN ('business','institution');
 IF NOT FOUND THEN RAISE EXCEPTION 'Pilot unavailable' USING ERRCODE='42501'; END IF;
 RETURN jsonb_build_object('ok',true,'implementationCaseId',v_case.id,'subjectName',v_subject,
 'boundary',v_case.pilot_boundary_description,'expiresAt',v_case.pilot_consent_expires_at,
 'purchaseRequired',false,'ledgerActivated',false);
END;
$fn$;

CREATE FUNCTION atlas.respond_institutional_pilot_sponsor_internal_v1(p_case_id uuid,p_decision text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $fn$
DECLARE v_case atlas.implementation_cases%ROWTYPE; v_decision text; v_now timestamptz;
 v_actor uuid:=atlas.existing_person_claim_signed_actor_v1();
BEGIN
 IF p_decision IS NULL OR p_decision NOT IN ('accept','decline') THEN
  RAISE EXCEPTION 'Explicit pilot decision required' USING ERRCODE='22023';
 END IF;
 v_decision:=CASE WHEN p_decision='accept' THEN 'accepted' ELSE 'declined' END;
 SELECT * INTO v_case FROM atlas.implementation_cases c WHERE c.id=p_case_id
 AND c.case_origin='institutional_pilot' AND c.pilot_sponsor_auth_id=v_actor FOR UPDATE;
 IF NOT FOUND OR NOT atlas.institutional_pilot_actor_current_internal_v1(auth.uid(),v_case.pilot_sponsor_person_id)
 OR NOT atlas.institutional_pilot_practitioner_current_internal_v1(v_case.pilot_practitioner_auth_id,v_case.pilot_practitioner_person_id)
 THEN RAISE EXCEPTION 'Pilot unavailable' USING ERRCODE='42501'; END IF;
 IF v_case.pilot_sponsor_decision=v_decision THEN
  -- Historical receipt only; never imply a cancelled case or withdrawn sponsor is current.
  IF v_decision='accepted' AND (v_case.state='cancelled' OR NOT EXISTS(
   SELECT 1 FROM atlas.implementation_case_participants p WHERE p.implementation_case_id=v_case.id
   AND p.relationship_kind='setup_sponsor' AND p.human_user_id=auth.uid() AND p.active AND p.ended_at IS NULL)) THEN
   RAISE EXCEPTION 'Pilot unavailable' USING ERRCODE='42501';
  END IF;
  RETURN jsonb_build_object('ok',true,'implementationCaseId',v_case.id,'decision',v_decision,'state',v_case.state,
   'idempotent',true,'ledgerCreated',false,'governingAuthorityGranted',false);
 END IF;
 v_now:=clock_timestamp();
 IF v_case.state<>'awaiting_setup_human' OR v_case.pilot_sponsor_decision IS NOT NULL
 OR v_case.pilot_consent_expires_at<=v_now THEN
  RAISE EXCEPTION 'Pilot unavailable' USING ERRCODE='42501';
 END IF;
 PERFORM 1 FROM reality.entities e WHERE e.id=v_case.pilot_subject_entity_id
 AND e.identity_state='canonical' AND e.entity_kind IN ('business','institution') FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Pilot unavailable' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM atlas.implementation_case_participants p WHERE p.implementation_case_id=v_case.id
 AND p.relationship_kind='practitioner' AND p.human_user_id=v_case.pilot_practitioner_auth_id
 AND p.active AND p.ended_at IS NULL FOR SHARE;
 IF NOT FOUND OR EXISTS(SELECT 1 FROM atlas.implementation_case_participants p
 WHERE p.implementation_case_id=v_case.id AND p.active
 AND (p.relationship_kind='setup_sponsor' OR (p.relationship_kind='practitioner'
 AND p.human_user_id<>v_case.pilot_practitioner_auth_id))) THEN
  RAISE EXCEPTION 'Pilot participant conflict' USING ERRCODE='42501';
 END IF;
 IF v_decision='accepted' THEN
  INSERT INTO atlas.implementation_case_participants(implementation_case_id,human_user_id,relationship_kind,verified_at,basis)
  VALUES(v_case.id,auth.uid(),'setup_sponsor',v_now,jsonb_build_object('source','signed_institutional_pilot_consent_v1',
   'approvalId',v_case.pilot_approval_id,'personId',v_case.pilot_sponsor_person_id));
 END IF;
 UPDATE atlas.implementation_cases SET pilot_sponsor_decision=v_decision,pilot_sponsor_decided_at=v_now,
 state=CASE WHEN v_decision='accepted' THEN 'in_implementation' ELSE 'cancelled' END,updated_at=v_now
 WHERE id=v_case.id RETURNING * INTO v_case;
 RETURN jsonb_build_object('ok',true,'implementationCaseId',v_case.id,'decision',v_decision,'state',v_case.state,
  'idempotent',false,'ledgerCreated',false,'governingAuthorityGranted',false);
END;
$fn$;

REVOKE ALL ON FUNCTION atlas.institutional_pilot_actor_current_internal_v1(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION atlas.institutional_pilot_practitioner_current_internal_v1(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION atlas.admit_institutional_pilot_case_internal_v1(uuid,text,uuid,text,text,uuid,uuid,uuid,uuid,timestamptz) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION atlas.read_institutional_pilot_sponsor_internal_v1(uuid) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION atlas.respond_institutional_pilot_sponsor_internal_v1(uuid,text) FROM PUBLIC,anon,authenticated,service_role;
-- No public wrapper or grants. No pilot rows seeded. No activation/identity/seat writes.

-- Native admission: one exact existing canonical subject, one separately
-- admitted initial institutional boundary, one practitioner onboarding case.
-- This DOES NOT mark the case ready, activate a Ledger, or grant root authority.
ALTER TABLE atlas.implementation_cases
 ADD COLUMN pilot_native_onboarding_id uuid REFERENCES ledger.onboarding_cases(id) ON DELETE RESTRICT,
 ADD CONSTRAINT implementation_pilot_native_link_shape_v1 CHECK(
  pilot_native_onboarding_id IS NULL OR
  (case_origin='institutional_pilot' AND pilot_sponsor_decision='accepted'
   AND pilot_sponsor_decided_at IS NOT NULL)),
 ADD CONSTRAINT implementation_pilot_native_link_uq UNIQUE(pilot_native_onboarding_id);

-- Revalidate the genuine signed practitioner and exact accepted sponsor.
-- Both recorded active case relationships must still be current. No
-- ownership or root authority is derived from this participant standing.
CREATE FUNCTION atlas.institutional_pilot_native_case_actor_internal_v1(p_case uuid)
RETURNS atlas.implementation_cases
LANGUAGE plpgsql SECURITY INVOKER SET search_path=''
AS $fn$
DECLARE c atlas.implementation_cases%ROWTYPE;
 v_actor uuid:=atlas.existing_person_claim_signed_actor_v1();
BEGIN
 SELECT * INTO c FROM atlas.implementation_cases i
 WHERE i.id=p_case AND i.case_origin='institutional_pilot'
 AND i.pilot_practitioner_auth_id=v_actor FOR UPDATE;
 IF NOT FOUND OR c.state NOT IN ('in_implementation','partially_active')
 OR c.pilot_sponsor_decision IS DISTINCT FROM 'accepted'
 OR NOT atlas.institutional_pilot_actor_current_internal_v1(c.pilot_sponsor_auth_id,c.pilot_sponsor_person_id)
 OR NOT atlas.institutional_pilot_practitioner_current_internal_v1(v_actor,c.pilot_practitioner_person_id)
 THEN RAISE EXCEPTION 'Pilot onboarding unavailable' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM atlas.implementation_case_participants p
 WHERE p.implementation_case_id=c.id AND p.human_user_id=v_actor
 AND p.relationship_kind='practitioner' AND p.active AND p.ended_at IS NULL FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Pilot onboarding unavailable' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM atlas.implementation_case_participants p
 WHERE p.implementation_case_id=c.id AND p.human_user_id=c.pilot_sponsor_auth_id
 AND p.relationship_kind='setup_sponsor' AND p.active AND p.ended_at IS NULL AND p.verified_at IS NOT NULL FOR SHARE;
 IF NOT FOUND OR EXISTS(SELECT 1 FROM atlas.implementation_case_participants p
 WHERE p.implementation_case_id=c.id AND p.active AND
 ((p.relationship_kind='practitioner' AND p.human_user_id<>v_actor) OR
 (p.relationship_kind='setup_sponsor' AND p.human_user_id<>c.pilot_sponsor_auth_id)))
 THEN RAISE EXCEPTION 'Pilot onboarding unavailable' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM reality.entities e WHERE e.id=c.pilot_subject_entity_id
 AND e.entity_kind IN ('business','institution') AND e.identity_state='canonical' FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Pilot onboarding unavailable' USING ERRCODE='42501'; END IF;
 RETURN c;
END;
$fn$;

CREATE FUNCTION atlas.admit_institutional_pilot_native_onboarding_internal_v1(p_case uuid,p_claim uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $fn$
DECLARE c atlas.implementation_cases%ROWTYPE; n ledger.onboarding_cases%ROWTYPE;
 v_name text; v_count integer;
BEGIN
 c:=atlas.institutional_pilot_native_case_actor_internal_v1(p_case);
 IF p_claim IS NULL THEN RAISE EXCEPTION 'Pilot onboarding unavailable' USING ERRCODE='42501'; END IF;
 -- Claim is standing evidence, not root authority. Require the exact current
 -- verified sponsor claim, not any claim for the same business or a label.
 PERFORM 1 FROM reality.entity_claims q WHERE q.id=p_claim
 AND q.claimant_person_entity_id=c.pilot_sponsor_person_id
 AND q.claimed_entity_id=c.pilot_subject_entity_id AND q.claim_state='verified'
 AND q.verified_at IS NOT NULL FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Pilot onboarding unavailable' USING ERRCODE='42501'; END IF;
 -- Serialize initial institutional admission on its canonical subject.
 -- Existing or historical competing boundaries require ordinary reconciliation,
 -- not another Ledger created by this limited pilot operation.
 PERFORM pg_advisory_xact_lock(hashtextextended('native_initial_institutional_onboarding:'||c.pilot_subject_entity_id::text,0));
 SELECT count(*) INTO v_count FROM ledger.onboarding_cases x
 WHERE x.case_kind='practitioner_onboarding' AND x.onboarding_basis->>'implementationCaseId'=c.id::text;
 IF c.pilot_native_onboarding_id IS NOT NULL THEN
  SELECT * INTO n FROM ledger.onboarding_cases x WHERE x.id=c.pilot_native_onboarding_id FOR SHARE;
  IF NOT FOUND OR v_count<>1 OR n.case_kind<>'practitioner_onboarding'
  OR n.subject_entity_id IS DISTINCT FROM c.pilot_subject_entity_id
  OR n.requested_by_person_entity_id IS DISTINCT FROM c.pilot_sponsor_person_id
  OR n.practitioner_person_entity_id IS DISTINCT FROM c.pilot_practitioner_person_id
  OR n.verified_claim_id IS DISTINCT FROM p_claim
  OR n.onboarding_basis->>'implementationCaseId' IS DISTINCT FROM c.id::text
  OR n.onboarding_basis->>'pilotApprovalId' IS DISTINCT FROM c.pilot_approval_id::text
  OR n.onboarding_basis->>'boundaryKey' IS DISTINCT FROM c.pilot_boundary_key
  OR n.onboarding_basis->>'boundaryDescription' IS DISTINCT FROM c.pilot_boundary_description
  OR n.onboarding_state NOT IN ('in_progress','practitioner_assigned')
  THEN RAISE EXCEPTION 'Pilot onboarding requires reconciliation' USING ERRCODE='23514'; END IF;
  RETURN jsonb_build_object('ok',true,'implementationCaseId',c.id,'nativeOnboardingId',n.id,
   'state',n.onboarding_state,'idempotent',true,'canActivate',false,'ledgerCreated',false);
 END IF;
 IF v_count<>0 OR EXISTS(SELECT 1 FROM ledger.ledgers l WHERE l.subject_entity_id=c.pilot_subject_entity_id)
 OR EXISTS(SELECT 1 FROM ledger.onboarding_cases x WHERE x.subject_entity_id=c.pilot_subject_entity_id
   AND x.onboarding_state<>'cancelled')
 THEN RAISE EXCEPTION 'Existing institutional boundary requires reconciliation' USING ERRCODE='23514'; END IF;
 SELECT e.display_name INTO STRICT v_name FROM reality.entities e WHERE e.id=c.pilot_subject_entity_id;
 INSERT INTO ledger.onboarding_cases(subject_entity_id,requested_by_person_entity_id,verified_claim_id,
 practitioner_person_entity_id,desired_ledger_name,onboarding_state,case_kind,practitioner_assigned_at,onboarding_basis)
 VALUES(c.pilot_subject_entity_id,c.pilot_sponsor_person_id,p_claim,c.pilot_practitioner_person_id,
 v_name,'in_progress','practitioner_onboarding',clock_timestamp(),
 jsonb_build_object('source','institutional_pilot_native_admission_v1','implementationCaseId',c.id,
 'pilotApprovalId',c.pilot_approval_id,'boundaryKey',c.pilot_boundary_key,'boundaryDescription',c.pilot_boundary_description))
 RETURNING * INTO n;
 UPDATE atlas.implementation_cases SET pilot_native_onboarding_id=n.id,updated_at=clock_timestamp() WHERE id=c.id;
 RETURN jsonb_build_object('ok',true,'implementationCaseId',c.id,'nativeOnboardingId',n.id,
 'state','in_progress','idempotent',false,'canActivate',false,'ledgerCreated',false);
END;
$fn$;

-- Protect the new pilot path from any shortcut to ready/completed, including
-- a privileged generic onboarding state update. Until the actual governed
-- operating-model/runtime evidence contract is installed, this is a hard hold.
-- Existing non-pilot and historical onboarding paths are unchanged.
CREATE FUNCTION ledger.guard_held_institutional_pilot_onboarding_v1()
RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path=''
AS $fn$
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
 IF NEW.onboarding_basis->>'source'='institutional_pilot_native_admission_v1'
 AND (NEW.onboarding_state NOT IN ('in_progress','practitioner_assigned','cancelled')
 OR NEW.ready_at IS NOT NULL OR NEW.completed_at IS NOT NULL) THEN
  RAISE EXCEPTION 'Pilot activation held for governed operating model and runtime proof' USING ERRCODE='23514';
 END IF;
 RETURN NEW;
END;
$fn$;
CREATE TRIGGER ledger_held_institutional_pilot_onboarding_v1
 BEFORE INSERT OR UPDATE ON ledger.onboarding_cases
 FOR EACH ROW EXECUTE FUNCTION ledger.guard_held_institutional_pilot_onboarding_v1();

REVOKE ALL ON FUNCTION atlas.institutional_pilot_native_case_actor_internal_v1(uuid) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION atlas.admit_institutional_pilot_native_onboarding_internal_v1(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION ledger.guard_held_institutional_pilot_onboarding_v1() FROM PUBLIC,anon,authenticated,service_role;
-- The installed read-only activation preflight and native activation guard
-- remain unchanged. Held public signed admission is defined below.

-- Held signed membrane: reject pilot cases in earlier generic entry paths.
-- Existing body fingerprints read back from the installed catalog; fail closed
-- on any source drift. CREATE OR REPLACE preserves the existing ACL and owner.
DO $pilot_legacy_source_gate$
BEGIN
 IF (SELECT md5(p.prosrc) FROM pg_proc p WHERE p.oid=to_regprocedure('atlas.atlas_operations_summary_self_api_v1()')) IS DISTINCT FROM '14949891e34e51402ed8993ac13dbb64' THEN RAISE EXCEPTION 'Legacy implementation source drift: atlas_operations_summary_self_api_v1' USING ERRCODE='23514'; END IF;
 IF (SELECT md5(p.prosrc) FROM pg_proc p WHERE p.oid=to_regprocedure('atlas.claim_implementation_case_self_api_v1(uuid)')) IS DISTINCT FROM '1680a9e4fdc166a2a0bc775c9b6b0f7e' THEN RAISE EXCEPTION 'Legacy implementation source drift: claim_implementation_case_self_api_v1' USING ERRCODE='23514'; END IF;
 IF (SELECT md5(p.prosrc) FROM pg_proc p WHERE p.oid=to_regprocedure('atlas.create_implementation_thread_self_api_v1(uuid,text,text)')) IS DISTINCT FROM '1ef0bae5ac96569618ce3f78ce211d2b' THEN RAISE EXCEPTION 'Legacy implementation source drift: create_implementation_thread_self_api_v1' USING ERRCODE='23514'; END IF;
 IF (SELECT md5(p.prosrc) FROM pg_proc p WHERE p.oid=to_regprocedure('atlas.identify_implementation_source_self_api_v1(uuid,text,text,jsonb)')) IS DISTINCT FROM 'ad6d81648cb4cc5f8ee9cc8665404963' THEN RAISE EXCEPTION 'Legacy implementation source drift: identify_implementation_source_self_api_v1' USING ERRCODE='23514'; END IF;
 IF (SELECT md5(p.prosrc) FROM pg_proc p WHERE p.oid=to_regprocedure('atlas.implementation_artifact_review_self_api_v1(uuid)')) IS DISTINCT FROM '5f9e8b8ef5cec2888993056452e65f65' THEN RAISE EXCEPTION 'Legacy implementation source drift: implementation_artifact_review_self_api_v1' USING ERRCODE='23514'; END IF;
 IF (SELECT md5(p.prosrc) FROM pg_proc p WHERE p.oid=to_regprocedure('atlas.implementation_case_conversation_authorized_self_v1(uuid)')) IS DISTINCT FROM '3b294eaf8d73fa4db838ead4166254f7' THEN RAISE EXCEPTION 'Legacy implementation source drift: implementation_case_conversation_authorized_self_v1' USING ERRCODE='23514'; END IF;
 IF (SELECT md5(p.prosrc) FROM pg_proc p WHERE p.oid=to_regprocedure('atlas.implementation_case_self_api_v2(uuid)')) IS DISTINCT FROM 'c415284af6b870b8afe001e2a1b2e65f' THEN RAISE EXCEPTION 'Legacy implementation source drift: implementation_case_self_api_v2' USING ERRCODE='23514'; END IF;
 IF (SELECT md5(p.prosrc) FROM pg_proc p WHERE p.oid=to_regprocedure('atlas.implementation_case_workspace_self_api_v1(uuid)')) IS DISTINCT FROM 'fb1021ce0c037553244e4d4368d8991a' THEN RAISE EXCEPTION 'Legacy implementation source drift: implementation_case_workspace_self_api_v1' USING ERRCODE='23514'; END IF;
 IF (SELECT md5(p.prosrc) FROM pg_proc p WHERE p.oid=to_regprocedure('atlas.implementation_compute_usage_self_api_v1(uuid,integer)')) IS DISTINCT FROM '1dc90961f19e96eeb8a6edb310372922' THEN RAISE EXCEPTION 'Legacy implementation source drift: implementation_compute_usage_self_api_v1' USING ERRCODE='23514'; END IF;
 IF (SELECT md5(p.prosrc) FROM pg_proc p WHERE p.oid=to_regprocedure('atlas.implementation_operating_knowledge_self_api_v1(uuid)')) IS DISTINCT FROM '47faf4f30a61dd3aff744c454cb29ca7' THEN RAISE EXCEPTION 'Legacy implementation source drift: implementation_operating_knowledge_self_api_v1' USING ERRCODE='23514'; END IF;
 IF (SELECT md5(p.prosrc) FROM pg_proc p WHERE p.oid=to_regprocedure('atlas.implementation_practitioner_assigned_to_case_self_v1(uuid)')) IS DISTINCT FROM '642b28f36c377ddb2c87bcc4d3ac7f12' THEN RAISE EXCEPTION 'Legacy implementation source drift: implementation_practitioner_assigned_to_case_self_v1' USING ERRCODE='23514'; END IF;
 IF (SELECT md5(p.prosrc) FROM pg_proc p WHERE p.oid=to_regprocedure('atlas.implementation_source_authorized_self_v1(uuid)')) IS DISTINCT FROM 'df9a5544cf512cb6f0312fc3e070a136' THEN RAISE EXCEPTION 'Legacy implementation source drift: implementation_source_authorized_self_v1' USING ERRCODE='23514'; END IF;
 IF (SELECT md5(p.prosrc) FROM pg_proc p WHERE p.oid=to_regprocedure('atlas.open_atlas_service_commercial_composition_service_v1(uuid,uuid,uuid,text,timestamp with time zone,jsonb)')) IS DISTINCT FROM '725ef4adaa468309a603bb12c1aa1a25' THEN RAISE EXCEPTION 'Legacy implementation source drift: open_atlas_service_commercial_composition_service_v1' USING ERRCODE='23514'; END IF;
 IF (SELECT md5(p.prosrc) FROM pg_proc p WHERE p.oid=to_regprocedure('atlas.record_external_compute_usage_service_v1(text,text,text,text,uuid,uuid,uuid,text,numeric,bigint,bigint,bigint,bigint,integer,bigint,bigint,bigint,bigint,text,text,numeric,jsonb)')) IS DISTINCT FROM 'e4a8d4599f48fa37fb9e10cef00ccf8b' THEN RAISE EXCEPTION 'Legacy implementation source drift: record_external_compute_usage_service_v1' USING ERRCODE='23514'; END IF;
 IF (SELECT md5(p.prosrc) FROM pg_proc p WHERE p.oid=to_regprocedure('atlas.save_implementation_establishment_item_self_api_v1(uuid,text,text,text,text)')) IS DISTINCT FROM 'b24384f68f47512c7eb494dd893a13ff' THEN RAISE EXCEPTION 'Legacy implementation source drift: save_implementation_establishment_item_self_api_v1' USING ERRCODE='23514'; END IF;
END;
$pilot_legacy_source_gate$;

CREATE OR REPLACE FUNCTION atlas.atlas_operations_summary_self_api_v1()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'atlas', 'auth'
AS $function$
  select case
    when not atlas.implementation_practitioner_authorized_self_v1() then
      jsonb_build_object(
        'ok', false,
        'code', 'practitioner_authority_required'
      )
    else
      jsonb_build_object(
        'ok', true,
        'contractVersion', 'atlas_operations_summary_self_api_v1',
        'atlasAccounts', (
          select count(*)
          from auth.users u
          where u.deleted_at is null
            and u.email_confirmed_at is not null
        ),
        'ledgers', (
          select count(*)
          from atlas.ledger_entitlement_bindings b
          where b.ended_at is null
            and b.state in ('bound','activated')
        ),
        'employeeSeats', (
          select 0::bigint
        ),
        'openImplementations', (
          select count(*)
          from atlas.implementation_cases c
          where c.state not in ('closed','cancelled') and c.case_origin<>'institutional_pilot'
        ),
        'ledgerAccountConnections', null,
        'ledgerAccountConnectionsState', 'not_yet_canonical'
      )
  end;
$function$;

CREATE OR REPLACE FUNCTION atlas.claim_implementation_case_self_api_v1(p_implementation_case_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'atlas', 'auth'
AS $function$
declare
  v_uid uuid:=auth.uid();
  v_participant_id uuid;
  v_other uuid;
begin
  if not atlas.implementation_practitioner_authorized_self_v1() then
    raise exception 'Practitioner authority required.' using errcode='42501';
  end if;
  if not exists (select 1 from atlas.implementation_cases c where c.id=p_implementation_case_id and c.case_origin<>'institutional_pilot' and c.state not in ('closed','cancelled')) then
    raise exception 'Open implementation case not found.' using errcode='23503';
  end if;

  select cp.human_user_id into v_other
  from atlas.implementation_case_participants cp
  where cp.implementation_case_id=p_implementation_case_id
    and cp.relationship_kind='practitioner' and cp.active
  limit 1;

  if v_other is not null and v_other<>v_uid then
    raise exception 'Implementation case already has an active practitioner.' using errcode='23505';
  end if;

  select cp.id into v_participant_id
  from atlas.implementation_case_participants cp
  where cp.implementation_case_id=p_implementation_case_id
    and cp.relationship_kind='practitioner' and cp.active and cp.human_user_id=v_uid
  limit 1;

  if v_participant_id is null then
    insert into atlas.implementation_case_participants(
      implementation_case_id,human_user_id,relationship_kind,active,started_at,basis,metadata
    ) values(
      p_implementation_case_id,v_uid,'practitioner',true,now(),
      jsonb_build_object('source','claim_implementation_case_self_api_v1'),
      jsonb_build_object('vendorSideAuthority',true)
    ) returning id into v_participant_id;
  end if;

  update atlas.implementation_cases
  set state=case when state='ready_for_practitioner' then 'in_implementation' else state end,
      updated_at=now()
  where id=p_implementation_case_id;

  return jsonb_build_object('ok',true,'implementationCaseId',p_implementation_case_id,'practitionerParticipantId',v_participant_id);
end;
$function$;

CREATE OR REPLACE FUNCTION atlas.create_implementation_thread_self_api_v1(p_implementation_case_id uuid, p_work_area text, p_title text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'atlas', 'auth'
AS $function$
declare v_id uuid;
begin
  if not atlas.implementation_practitioner_authorized_self_v1() then
    raise exception 'Practitioner authority required.' using errcode='42501';
  end if;
  if not exists (select 1 from atlas.implementation_cases c where c.id=p_implementation_case_id and c.case_origin<>'institutional_pilot' and c.state not in ('closed','cancelled')) then
    raise exception 'Open implementation case not found.' using errcode='23503';
  end if;
  if p_work_area not in ('people','work','time','money','things_places','systems_evidence','access_authority','handoffs_completion','structure_mismatch','other_unresolved') then
    raise exception 'Invalid implementation work area.' using errcode='22023';
  end if;
  insert into atlas.implementation_threads(implementation_case_id,work_area,title,author_user_id)
  values(p_implementation_case_id,p_work_area,btrim(p_title),auth.uid()) returning id into v_id;
  return jsonb_build_object('ok',true,'id',v_id);
end;
$function$;

CREATE OR REPLACE FUNCTION atlas.identify_implementation_source_self_api_v1(p_implementation_case_id uuid, p_provider_key text, p_display_label text, p_metadata jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'atlas', 'auth'
AS $function$
declare v_provider_key text:=lower(btrim(coalesce(p_provider_key,''))); v_display_label text:=btrim(coalesce(p_display_label,'')); v_id uuid;
begin
  if auth.uid() is null then raise exception 'Atlas authentication required.' using errcode='42501'; end if;
  if v_provider_key='' or v_provider_key !~ '^[a-z0-9][a-z0-9_:-]{0,79}$' then raise exception 'Valid provider key required.' using errcode='22023'; end if;
  if v_display_label='' or char_length(v_display_label)>160 then raise exception 'Source label required.' using errcode='22023'; end if;
  if p_metadata is null or jsonb_typeof(p_metadata)<>'object' then raise exception 'Metadata must be a JSON object.' using errcode='22023'; end if;
  if not exists (select 1 from atlas.implementation_case_participants sponsor join atlas.implementation_cases c on c.id=sponsor.implementation_case_id where sponsor.implementation_case_id=p_implementation_case_id and sponsor.relationship_kind='setup_sponsor' and sponsor.active and sponsor.human_user_id=auth.uid() and c.state not in ('closed','cancelled') and c.case_origin<>'institutional_pilot') then raise exception 'Active setup-sponsor relationship required.' using errcode='42501'; end if;
  select s.id into v_id from atlas.implementation_case_sources s where s.implementation_case_id=p_implementation_case_id and s.source_state<>'removed' and s.provider_key=v_provider_key and lower(s.display_label)=lower(v_display_label) order by s.created_at limit 1;
  if v_id is null then
    insert into atlas.implementation_case_sources(implementation_case_id,provider_key,display_label,source_state,requirement_state,identified_by_user_id,metadata)
    values(p_implementation_case_id,v_provider_key,v_display_label,'identified','unclassified',auth.uid(),jsonb_build_object('source','atlas_implementation_home')||p_metadata) returning id into v_id;
  end if;
  return jsonb_build_object('ok',true,'implementationCaseSourceId',v_id,'implementationCaseId',p_implementation_case_id,'providerKey',v_provider_key,'displayLabel',v_display_label,'canonicalOrganizationCreated',false,'ledgerBindingCreated',false,'membershipCreated',false);
end;
$function$;

CREATE OR REPLACE FUNCTION atlas.implementation_artifact_review_self_api_v1(p_implementation_case_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'atlas', 'auth'
AS $function$
declare v_result jsonb;
begin
  if not atlas.implementation_practitioner_authorized_self_v1() then return jsonb_build_object('ok',false,'code','practitioner_authority_required','artifacts','[]'::jsonb); end if;
  if not exists(select 1 from atlas.implementation_cases c where c.id=p_implementation_case_id and c.case_origin<>'institutional_pilot') then return jsonb_build_object('ok',false,'code','case_not_found','artifacts','[]'::jsonb); end if;
  select jsonb_build_object('ok',true,'contractVersion','implementation_artifact_review_self_api_v1','implementationCaseId',p_implementation_case_id,'assignedToMe',atlas.implementation_practitioner_assigned_to_case_self_v1(p_implementation_case_id),'artifacts',coalesce((
    select jsonb_agg(jsonb_build_object('id',a.id,'threadId',a.implementation_thread_id,'artifactKind',a.artifact_kind,'originalFilename',a.original_filename,'mimeType',a.mime_type,'byteSize',a.byte_size,'durationMs',a.duration_ms,'capturedAt',a.captured_at,'processingState',a.processing_state,'submittedByUserId',a.submitted_by_user_id,'createdAt',a.created_at,
      'transcript',(select jsonb_build_object('id',tr.id,'version',tr.version,'status',tr.status,'text',tr.transcript_text,'languageCode',tr.language_code,'providerKey',tr.provider_key,'modelKey',tr.model_key,'errorDetail',tr.error_detail,'generatedAt',tr.generated_at) from atlas.implementation_artifact_transcripts tr where tr.implementation_artifact_id=a.id and tr.status<>'superseded' order by tr.version desc limit 1),
      'interpretation',(select jsonb_build_object('id',i.id,'version',i.version,'status',i.status,'summary',i.summary,'providerKey',i.provider_key,'modelKey',i.model_key,'errorDetail',i.error_detail,'generatedAt',i.generated_at,'candidates',coalesce((select jsonb_agg(jsonb_build_object('id',cnd.id,'candidateKind',cnd.candidate_kind,'workArea',cnd.work_area,'statement',cnd.statement,'evidenceExcerpt',cnd.evidence_excerpt,'evidenceStartChar',cnd.evidence_start_char,'evidenceEndChar',cnd.evidence_end_char,'confidence',cnd.confidence,'status',cnd.status,'promotedRecordKind',cnd.promoted_record_kind,'promotedRecordId',cnd.promoted_record_id,'reviewedAt',cnd.reviewed_at,'reviewNote',cnd.review_note) order by cnd.created_at,cnd.id) from atlas.implementation_artifact_candidates cnd where cnd.interpretation_id=i.id),'[]'::jsonb)) from atlas.implementation_artifact_interpretations i where i.implementation_artifact_id=a.id and i.status<>'superseded' order by i.version desc limit 1)
    ) order by a.created_at desc,a.id) from atlas.implementation_artifacts a where a.implementation_case_id=p_implementation_case_id and a.removed_at is null),'[]'::jsonb)) into v_result;
  return v_result;
end;$function$;

CREATE OR REPLACE FUNCTION atlas.implementation_case_conversation_authorized_self_v1(p_implementation_case_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'atlas', 'auth'
AS $function$
  select auth.uid() is not null
    and exists (select 1 from atlas.implementation_cases c where c.id=p_implementation_case_id and c.case_origin<>'institutional_pilot' and c.state not in ('closed','cancelled'))
    and (
      exists (select 1 from atlas.implementation_case_participants cp where cp.implementation_case_id=p_implementation_case_id and cp.human_user_id=auth.uid() and cp.active and cp.ended_at is null)
      or atlas.implementation_practitioner_authorized_self_v1()
    );
$function$;

CREATE OR REPLACE FUNCTION atlas.implementation_case_self_api_v2(p_implementation_case_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'atlas', 'auth'
AS $function$
declare v_result jsonb;
begin
  if not atlas.implementation_practitioner_authorized_self_v1() then
    return jsonb_build_object('ok',false,'code','practitioner_authority_required');
  end if;

  select jsonb_build_object(
    'ok',true,
    'contractVersion','implementation_case_self_api_v1',
    'case',jsonb_build_object(
      'id',c.id,'state',c.state,'openedAt',c.opened_at,
      'caseOrigin',c.case_origin,
      'startingLabel',CASE WHEN c.case_origin='personal_atlas' THEN coalesce(e.display_name,'Personal Atlas') ELSE p.starting_label END,
      'personalCase',c.case_origin='personal_atlas',
      'purchase',case when c.case_origin='paid_institutional' then jsonb_build_object(
        'id',p.id,'startingLabel',p.starting_label,'paymentOption',p.payment_option,
        'setupContractAmountCents',p.setup_contract_amount_cents,
        'monthlyLedgerUnitPriceCents',p.monthly_ledger_unit_price_cents,
        'purchasedAt',p.purchased_at,'purchaseState',p.purchase_state
      ) else null end,
      'participants',coalesce((select jsonb_agg(jsonb_build_object(
        'id',cp.id,'relationshipKind',cp.relationship_kind,'active',cp.active,
        'verifiedAt',cp.verified_at,'startedAt',cp.started_at,
        'isMe',cp.human_user_id=auth.uid()
      ) order by cp.started_at,cp.id) from atlas.implementation_case_participants cp where cp.implementation_case_id=c.id),'[]'::jsonb),
      'ledgerEntitlements',coalesce((select jsonb_agg(jsonb_build_object(
        'id',le.id,'number',le.entitlement_number,'state',le.state,
        'priceClass',le.price_class,'setupPriceCents',le.setup_price_cents,
        'monthlyPriceCents',le.monthly_price_cents,'recurringStartsAt',le.recurring_starts_at,
        'binding',(
          select jsonb_build_object(
            'id',b.id,'state',b.state,'organizationId',b.organization_id,
            'organizationName',o.name,
            'organizationUnitId',b.organization_unit_id,'organizationUnitName',ou.name,
            'boundAt',b.bound_at,'activatedAt',b.activated_at
          )
          from atlas.ledger_entitlement_bindings b
          join atlas.organizations o on o.id=b.organization_id
          left join atlas.organization_units ou on ou.id=b.organization_unit_id and ou.organization_id=b.organization_id
          where b.ledger_entitlement_id=le.id and b.ended_at is null limit 1
        )
      ) order by le.entitlement_number) from atlas.ledger_entitlements le where le.implementation_case_id=c.id),'[]'::jsonb)
    )
  ) into v_result
  from atlas.implementation_cases c
  LEFT JOIN atlas.implementation_purchases p ON p.id=c.implementation_purchase_id
  LEFT JOIN reality.entities e ON e.id=c.personal_subject_person_entity_id
    AND e.entity_kind='person' AND e.identity_state='canonical'
  where c.id=p_implementation_case_id and c.case_origin<>'institutional_pilot';

  return coalesce(v_result,jsonb_build_object('ok',false,'code','case_not_found'));
end;
$function$;

CREATE OR REPLACE FUNCTION atlas.implementation_case_workspace_self_api_v1(p_implementation_case_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'atlas', 'auth'
AS $function$
declare v_result jsonb;
begin
  if not atlas.implementation_practitioner_authorized_self_v1() then return jsonb_build_object('ok',false,'code','practitioner_authority_required'); end if;
  if not exists (select 1 from atlas.implementation_cases c where c.id=p_implementation_case_id and c.case_origin<>'institutional_pilot') then return jsonb_build_object('ok',false,'code','case_not_found'); end if;
  select jsonb_build_object(
    'ok',true,'contractVersion','implementation_case_workspace_self_api_v1',
    'sources',coalesce((select jsonb_agg(jsonb_build_object('id',s.id,'providerKey',s.provider_key,'displayLabel',s.display_label,'sourceState',s.source_state,'requirementState',s.requirement_state,'connectedSourceId',s.connected_source_id,'blocker',s.blocker,'usableAt',s.usable_at,'identifiedByUserId',s.identified_by_user_id,'authorizedByUserId',s.authorized_by_user_id,'createdAt',s.created_at,'updatedAt',s.updated_at) order by s.created_at,s.id) from atlas.implementation_case_sources s where s.implementation_case_id=p_implementation_case_id and s.source_state<>'removed'),'[]'::jsonb),
    'establishmentItems',coalesce((select jsonb_agg(jsonb_build_object('id',e.id,'category',e.category,'title',e.title,'detail',e.detail,'status',e.status,'createdAt',e.created_at,'updatedAt',e.updated_at) order by e.created_at,e.id) from atlas.implementation_establishment_items e where e.implementation_case_id=p_implementation_case_id and e.status<>'superseded'),'[]'::jsonb),
    'threads',coalesce((select jsonb_agg(jsonb_build_object('id',t.id,'workArea',t.work_area,'title',t.title,'state',t.state,'createdAt',t.created_at,
      'notes',coalesce((select jsonb_agg(jsonb_build_object('id',n.id,'body',n.body,'createdAt',n.created_at) order by n.created_at,n.id) from atlas.implementation_notes n where n.implementation_thread_id=t.id),'[]'::jsonb),
      'evidence',coalesce((select jsonb_agg(jsonb_build_object('id',e.id,'kind',e.evidence_kind,'label',e.label,'detail',e.detail,'referenceUri',e.reference_uri,'createdAt',e.created_at) order by e.created_at,e.id) from atlas.implementation_evidence_refs e where e.implementation_thread_id=t.id),'[]'::jsonb),
      'findings',coalesce((select jsonb_agg(jsonb_build_object('id',f.id,'statement',f.statement,'status',f.status,'createdAt',f.created_at) order by f.created_at,f.id) from atlas.implementation_findings f where f.implementation_thread_id=t.id),'[]'::jsonb),
      'requests',coalesce((select jsonb_agg(jsonb_build_object('id',r.id,'requestText',r.request_text,'status',r.status,'createdAt',r.created_at) order by r.created_at,r.id) from atlas.implementation_requests r where r.implementation_thread_id=t.id),'[]'::jsonb)
    ) order by t.created_at,t.id) from atlas.implementation_threads t where t.implementation_case_id=p_implementation_case_id),'[]'::jsonb)
  ) into v_result;
  return v_result;
end;
$function$;

CREATE OR REPLACE FUNCTION atlas.implementation_compute_usage_self_api_v1(p_implementation_case_id uuid DEFAULT NULL::uuid, p_window_days integer DEFAULT 1)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'atlas', 'auth'
AS $function$
declare
  v_since timestamptz;
  v_voice_limit numeric := 28800;
  v_text_limit bigint := 200000;
  v_result jsonb;
begin
  if not atlas.implementation_practitioner_authorized_self_v1() then
    return jsonb_build_object('ok',false,'code','practitioner_authority_required');
  end if;
  if p_window_days is null or p_window_days < 1 or p_window_days > 90 then
    raise exception 'Usage window must be between 1 and 90 days.' using errcode='22023';
  end if;
  if p_implementation_case_id is not null and not exists(select 1 from atlas.implementation_cases c where c.id=p_implementation_case_id and c.case_origin<>'institutional_pilot') then
    raise exception 'Implementation case not found.' using errcode='23503';
  end if;

  v_since := now() - make_interval(days => p_window_days);
  select coalesce(daily_audio_seconds_limit,28800) into v_voice_limit
  from atlas.external_compute_limit_profiles
  where provider_key='groq' and model_key='whisper-large-v3-turbo' and plan_key='free_default';
  select coalesce(daily_token_limit,200000) into v_text_limit
  from atlas.external_compute_limit_profiles
  where provider_key='groq' and model_key='openai/gpt-oss-20b' and plan_key='free_default';

  select jsonb_build_object(
    'ok',true,
    'contractVersion','implementation_compute_usage_self_api_v1',
    'windowDays',p_window_days,
    'implementationCaseId',p_implementation_case_id,
    'pool',jsonb_build_object(
      'voice',jsonb_build_object(
        'usedAudioSeconds24h',coalesce((select sum(e.audio_seconds) from atlas.external_compute_usage_events e where e.provider_key='groq' and e.model_key='whisper-large-v3-turbo' and e.status='succeeded' and e.occurred_at>=now()-interval '24 hours'),0),
        'dailyAudioSecondsReference',v_voice_limit,
        'referenceKind','published_free_default'
      ),
      'interpretation',jsonb_build_object(
        'usedTokens24h',coalesce((select sum(e.total_tokens) from atlas.external_compute_usage_events e where e.provider_key='groq' and e.model_key='openai/gpt-oss-20b' and e.status='succeeded' and e.occurred_at>=now()-interval '24 hours'),0),
        'dailyTokenReference',v_text_limit,
        'referenceKind','published_free_default'
      ),
      'latestHeadroom',coalesce((
        select jsonb_agg(jsonb_build_object(
          'providerKey',x.provider_key,'modelKey',x.model_key,'capturedAt',x.occurred_at,
          'limitRequests',x.rate_limit_limit_requests,'remainingRequests',x.rate_limit_remaining_requests,
          'limitTokens',x.rate_limit_limit_tokens,'remainingTokens',x.rate_limit_remaining_tokens,
          'resetRequests',x.rate_limit_reset_requests,'resetTokens',x.rate_limit_reset_tokens
        ) order by x.model_key)
        from (
          select distinct on (e.provider_key,e.model_key) e.*
          from atlas.external_compute_usage_events e
          where e.provider_key='groq'
          order by e.provider_key,e.model_key,e.occurred_at desc,e.id desc
        ) x
      ),'[]'::jsonb)
    ),
    'scope',jsonb_build_object(
      'audioSeconds',coalesce((select sum(e.audio_seconds) from atlas.external_compute_usage_events e where e.occurred_at>=v_since and (p_implementation_case_id is null or e.implementation_case_id=p_implementation_case_id)),0),
      'inputTokens',coalesce((select sum(e.input_tokens) from atlas.external_compute_usage_events e where e.occurred_at>=v_since and (p_implementation_case_id is null or e.implementation_case_id=p_implementation_case_id)),0),
      'outputTokens',coalesce((select sum(e.output_tokens) from atlas.external_compute_usage_events e where e.occurred_at>=v_since and (p_implementation_case_id is null or e.implementation_case_id=p_implementation_case_id)),0),
      'totalTokens',coalesce((select sum(e.total_tokens) from atlas.external_compute_usage_events e where e.occurred_at>=v_since and (p_implementation_case_id is null or e.implementation_case_id=p_implementation_case_id)),0),
      'requestCount',(select count(*) from atlas.external_compute_usage_events e where e.occurred_at>=v_since and (p_implementation_case_id is null or e.implementation_case_id=p_implementation_case_id)),
      'failedRequestCount',(select count(*) from atlas.external_compute_usage_events e where e.occurred_at>=v_since and e.status<>'succeeded' and (p_implementation_case_id is null or e.implementation_case_id=p_implementation_case_id))
    ),
    'cases',coalesce((
      select jsonb_agg(jsonb_build_object(
        'implementationCaseId',q.implementation_case_id,
        'startingLabel',q.starting_label,
        'organizationName',q.organization_name,
        'audioSeconds',q.audio_seconds,
        'inputTokens',q.input_tokens,
        'outputTokens',q.output_tokens,
        'totalTokens',q.total_tokens,
        'requestCount',q.request_count,
        'lastUsedAt',q.last_used_at
      ) order by q.last_used_at desc nulls last)
      from (
        select e.implementation_case_id,
               p.starting_label,
               max(o.name) as organization_name,
               coalesce(sum(e.audio_seconds),0) as audio_seconds,
               coalesce(sum(e.input_tokens),0) as input_tokens,
               coalesce(sum(e.output_tokens),0) as output_tokens,
               coalesce(sum(e.total_tokens),0) as total_tokens,
               count(*) as request_count,
               max(e.occurred_at) as last_used_at
        from atlas.external_compute_usage_events e
        join atlas.implementation_cases c on c.id=e.implementation_case_id
        join atlas.implementation_purchases p on p.id=c.implementation_purchase_id
        left join atlas.ledger_entitlement_bindings b on b.implementation_case_id=c.id and b.state<>'ended'
        left join atlas.organizations o on o.id=b.organization_id
        where e.occurred_at>=v_since
          and (p_implementation_case_id is null or e.implementation_case_id=p_implementation_case_id)
        group by e.implementation_case_id,p.starting_label
      ) q
    ),'[]'::jsonb),
    'users',coalesce((
      select jsonb_agg(jsonb_build_object(
        'userId',q.attributed_user_id,
        'displayName',q.display_name,
        'implementationCaseId',q.implementation_case_id,
        'startingLabel',q.starting_label,
        'audioSeconds',q.audio_seconds,
        'totalTokens',q.total_tokens,
        'requestCount',q.request_count,
        'lastUsedAt',q.last_used_at
      ) order by q.last_used_at desc nulls last)
      from (
        select e.attributed_user_id,
               e.implementation_case_id,
               p.starting_label,
               coalesce(max(up.display_name),max(split_part(au.email,'@',1)),'Unattributed') as display_name,
               coalesce(sum(e.audio_seconds),0) as audio_seconds,
               coalesce(sum(e.total_tokens),0) as total_tokens,
               count(*) as request_count,
               max(e.occurred_at) as last_used_at
        from atlas.external_compute_usage_events e
        left join atlas.implementation_cases c on c.id=e.implementation_case_id
        left join atlas.implementation_purchases p on p.id=c.implementation_purchase_id
        left join atlas.user_profiles up on up.user_id=e.attributed_user_id
        left join auth.users au on au.id=e.attributed_user_id
        where e.occurred_at>=v_since
          and (p_implementation_case_id is null or e.implementation_case_id=p_implementation_case_id)
        group by e.attributed_user_id,e.implementation_case_id,p.starting_label
      ) q
    ),'[]'::jsonb),
    'recentEvents',coalesce((
      select jsonb_agg(jsonb_build_object(
        'id',r.id,'providerKey',r.provider_key,'modelKey',r.model_key,'operationKind',r.operation_kind,
        'status',r.status,'implementationCaseId',r.implementation_case_id,'userId',r.attributed_user_id,
        'audioSeconds',r.audio_seconds,'inputTokens',r.input_tokens,'outputTokens',r.output_tokens,
        'totalTokens',r.total_tokens,'occurredAt',r.occurred_at
      ) order by r.occurred_at desc)
      from (
        select e.* from atlas.external_compute_usage_events e
        where e.occurred_at>=v_since
          and (p_implementation_case_id is null or e.implementation_case_id=p_implementation_case_id)
        order by e.occurred_at desc,e.id desc limit 50
      ) r
    ),'[]'::jsonb)
  ) into v_result;

  return v_result;
end;
$function$;

CREATE OR REPLACE FUNCTION atlas.implementation_operating_knowledge_self_api_v1(p_implementation_case_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'atlas', 'auth'
AS $function$
declare v_result jsonb;
begin
  if not atlas.implementation_practitioner_authorized_self_v1() then
    return jsonb_build_object('ok',false,'code','practitioner_authority_required');
  end if;
  if not exists(select 1 from atlas.implementation_cases c where c.id=p_implementation_case_id and c.case_origin<>'institutional_pilot') then
    return jsonb_build_object('ok',false,'code','case_not_found');
  end if;

  select jsonb_build_object(
    'ok',true,
    'contractVersion','implementation_operating_knowledge_self_api_v1',
    'bindings',coalesce((
      select jsonb_agg(jsonb_build_object(
        'ledgerEntitlementId',le.id,'entitlementNumber',le.entitlement_number,
        'organizationId',b.organization_id,'organizationName',o.name,
        'organizationUnitId',b.organization_unit_id,'organizationUnitName',ou.name
      ) order by le.entitlement_number)
      from atlas.ledger_entitlements le
      join atlas.ledger_entitlement_bindings b on b.ledger_entitlement_id=le.id and b.ended_at is null
      join atlas.organizations o on o.id=b.organization_id
      left join atlas.organization_units ou on ou.id=b.organization_unit_id
      where le.implementation_case_id=p_implementation_case_id
    ),'[]'::jsonb),
    'items',coalesce((
      select jsonb_agg(jsonb_build_object(
        'id',k.id,'organizationId',k.organization_id,'organizationUnitId',k.organization_unit_id,
        'familyKey',k.family_key,'stableKey',k.stable_key,'version',k.version,
        'knowledgeKind',k.knowledge_kind,'title',k.title,'statement',k.statement,
        'scopeMatch',k.scope_match,'effect',k.effect,'precedence',k.precedence,
        'status',k.status,'confidence',k.confidence,'effectiveFrom',k.effective_from,
        'effectiveTo',k.effective_to,'supersedesId',k.supersedes_id,
        'establishedByLabel',k.established_by_label,'establishedAt',k.established_at,
        'reviewAfter',k.review_after,'provenance',k.provenance,'metadata',k.metadata,
        'createdAt',k.created_at,'updatedAt',k.updated_at,
        'evidence',coalesce((select jsonb_agg(jsonb_build_object(
          'id',e.id,'evidenceKind',e.evidence_kind,'interpretationKind',e.interpretation_kind,
          'sourceLocator',e.source_locator,'evidenceSnapshot',e.evidence_snapshot,'note',e.note,
          'observedAt',e.observed_at,'createdAt',e.created_at
        ) order by e.created_at,e.id) from atlas.company_operating_knowledge_evidence e where e.knowledge_id=k.id),'[]'::jsonb),
        'adjudications',coalesce((select jsonb_agg(jsonb_build_object(
          'id',a.id,'decisionKind',a.decision_kind,'basis',a.basis,
          'authorityLabel',a.adjudicated_by_label,'recordedByLabel',a.recorded_by_label,
          'createdAt',a.created_at
        ) order by a.created_at,a.id) from atlas.company_operating_knowledge_adjudications a where a.knowledge_id=k.id),'[]'::jsonb)
      ) order by k.family_key,k.stable_key,k.version desc)
      from atlas.company_operating_knowledge k
      where exists(
        select 1
        from atlas.ledger_entitlements le
        join atlas.ledger_entitlement_bindings b on b.ledger_entitlement_id=le.id and b.ended_at is null
        where le.implementation_case_id=p_implementation_case_id
          and b.organization_id=k.organization_id
          and (k.organization_unit_id is null or k.organization_unit_id=b.organization_unit_id)
      )
    ),'[]'::jsonb)
  ) into v_result;
  return v_result;
end;
$function$;

CREATE OR REPLACE FUNCTION atlas.implementation_practitioner_assigned_to_case_self_v1(p_implementation_case_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'atlas', 'auth'
AS $function$
  select atlas.implementation_practitioner_authorized_self_v1() and exists (
    select 1 from atlas.implementation_case_participants cp
    where cp.implementation_case_id=p_implementation_case_id
      and exists (select 1 from atlas.implementation_cases c where c.id=p_implementation_case_id and c.case_origin<>'institutional_pilot') and cp.relationship_kind='practitioner' and cp.active and cp.ended_at is null and cp.human_user_id=auth.uid()
  );
$function$;

CREATE OR REPLACE FUNCTION atlas.implementation_source_authorized_self_v1(p_implementation_case_source_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'atlas', 'auth'
AS $function$ select auth.uid() is not null and exists (select 1 from atlas.implementation_case_sources s join atlas.implementation_case_participants sponsor on sponsor.implementation_case_id=s.implementation_case_id and sponsor.relationship_kind='setup_sponsor' and sponsor.active and sponsor.human_user_id=auth.uid() join atlas.implementation_cases c on c.id=s.implementation_case_id where s.id=p_implementation_case_source_id and s.source_state<>'removed' and c.state not in ('closed','cancelled') and c.case_origin<>'institutional_pilot'); $function$;

CREATE OR REPLACE FUNCTION atlas.open_atlas_service_commercial_composition_service_v1(p_auth_user_id uuid, p_principal_id uuid, p_implementation_case_id uuid, p_currency text, p_quiet_period_ends_at timestamp with time zone, p_metadata jsonb DEFAULT '{}'::jsonb)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'atlas', 'auth'
AS $function$
declare
  v_id uuid;
  v_currency text:=upper(btrim(coalesce(p_currency,'USD')));
begin
  if p_implementation_case_id is not null and exists (select 1 from atlas.implementation_cases c where c.id=p_implementation_case_id and c.case_origin='institutional_pilot') then
    raise exception 'Implementation case unavailable to this operation.' using errcode='42501';
  end if;
  if p_auth_user_id is null
     and p_principal_id is null
     and p_implementation_case_id is null then
    raise exception 'Commercial Composition requires at least one durable journey anchor.'
      using errcode='22023';
  end if;

  if p_metadata is null or jsonb_typeof(p_metadata)<>'object' then
    raise exception 'Commercial Composition metadata must be a JSON object.'
      using errcode='22023';
  end if;

  insert into atlas.atlas_service_commercial_compositions(
    auth_user_id,principal_id,implementation_case_id,currency,
    quiet_period_ends_at,metadata
  ) values(
    p_auth_user_id,p_principal_id,p_implementation_case_id,v_currency,
    p_quiet_period_ends_at,p_metadata
  )
  returning id into v_id;

  return v_id;
end;
$function$;

CREATE OR REPLACE FUNCTION atlas.record_external_compute_usage_service_v1(p_provider_key text, p_model_key text, p_operation_kind text, p_status text, p_implementation_case_id uuid DEFAULT NULL::uuid, p_implementation_artifact_id uuid DEFAULT NULL::uuid, p_attributed_user_id uuid DEFAULT NULL::uuid, p_provider_request_id text DEFAULT NULL::text, p_audio_seconds numeric DEFAULT NULL::numeric, p_input_tokens bigint DEFAULT NULL::bigint, p_output_tokens bigint DEFAULT NULL::bigint, p_total_tokens bigint DEFAULT NULL::bigint, p_cached_input_tokens bigint DEFAULT NULL::bigint, p_http_status integer DEFAULT NULL::integer, p_rate_limit_limit_requests bigint DEFAULT NULL::bigint, p_rate_limit_remaining_requests bigint DEFAULT NULL::bigint, p_rate_limit_limit_tokens bigint DEFAULT NULL::bigint, p_rate_limit_remaining_tokens bigint DEFAULT NULL::bigint, p_rate_limit_reset_requests text DEFAULT NULL::text, p_rate_limit_reset_tokens text DEFAULT NULL::text, p_retry_after_seconds numeric DEFAULT NULL::numeric, p_metadata jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'atlas'
AS $function$
declare
  v_id uuid;
  v_participant_id uuid;
  v_provider text := btrim(coalesce(p_provider_key,''));
  v_model text := btrim(coalesce(p_model_key,''));
  v_operation text := btrim(coalesce(p_operation_kind,''));
  v_status text := btrim(coalesce(p_status,''));
begin
  if p_implementation_case_id is not null and exists (select 1 from atlas.implementation_cases c where c.id=p_implementation_case_id and c.case_origin='institutional_pilot') then
    raise exception 'Implementation case unavailable to this operation.' using errcode='42501';
  end if;
  if v_provider='' or v_model='' or v_operation='' then
    raise exception 'Provider, model, and operation are required.' using errcode='22023';
  end if;
  if v_status not in ('succeeded','failed','rate_limited') then
    raise exception 'Unsupported compute usage status.' using errcode='22023';
  end if;
  if p_metadata is null or jsonb_typeof(p_metadata)<>'object' then
    raise exception 'Metadata must be a JSON object.' using errcode='22023';
  end if;

  if p_implementation_case_id is not null and p_attributed_user_id is not null then
    select cp.id into v_participant_id
    from atlas.implementation_case_participants cp
    where cp.implementation_case_id=p_implementation_case_id
      and cp.human_user_id=p_attributed_user_id
      and cp.active and cp.ended_at is null
    order by cp.started_at desc, cp.id
    limit 1;
  end if;

  insert into atlas.external_compute_usage_events(
    provider_key,model_key,operation_kind,status,implementation_case_id,implementation_artifact_id,
    attributed_user_id,attributed_participant_id,provider_request_id,audio_seconds,input_tokens,
    output_tokens,total_tokens,cached_input_tokens,http_status,rate_limit_limit_requests,
    rate_limit_remaining_requests,rate_limit_limit_tokens,rate_limit_remaining_tokens,
    rate_limit_reset_requests,rate_limit_reset_tokens,retry_after_seconds,metadata
  ) values (
    v_provider,v_model,v_operation,v_status,p_implementation_case_id,p_implementation_artifact_id,
    p_attributed_user_id,v_participant_id,nullif(btrim(coalesce(p_provider_request_id,'')),''),p_audio_seconds,
    p_input_tokens,p_output_tokens,p_total_tokens,p_cached_input_tokens,p_http_status,
    p_rate_limit_limit_requests,p_rate_limit_remaining_requests,p_rate_limit_limit_tokens,
    p_rate_limit_remaining_tokens,nullif(btrim(coalesce(p_rate_limit_reset_requests,'')),''),
    nullif(btrim(coalesce(p_rate_limit_reset_tokens,'')),''),p_retry_after_seconds,p_metadata
  )
  on conflict (provider_key, provider_request_id, operation_kind) where provider_request_id is not null
  do update set
    status=excluded.status,
    audio_seconds=coalesce(excluded.audio_seconds,atlas.external_compute_usage_events.audio_seconds),
    input_tokens=coalesce(excluded.input_tokens,atlas.external_compute_usage_events.input_tokens),
    output_tokens=coalesce(excluded.output_tokens,atlas.external_compute_usage_events.output_tokens),
    total_tokens=coalesce(excluded.total_tokens,atlas.external_compute_usage_events.total_tokens),
    cached_input_tokens=coalesce(excluded.cached_input_tokens,atlas.external_compute_usage_events.cached_input_tokens),
    http_status=coalesce(excluded.http_status,atlas.external_compute_usage_events.http_status),
    rate_limit_limit_requests=coalesce(excluded.rate_limit_limit_requests,atlas.external_compute_usage_events.rate_limit_limit_requests),
    rate_limit_remaining_requests=coalesce(excluded.rate_limit_remaining_requests,atlas.external_compute_usage_events.rate_limit_remaining_requests),
    rate_limit_limit_tokens=coalesce(excluded.rate_limit_limit_tokens,atlas.external_compute_usage_events.rate_limit_limit_tokens),
    rate_limit_remaining_tokens=coalesce(excluded.rate_limit_remaining_tokens,atlas.external_compute_usage_events.rate_limit_remaining_tokens),
    rate_limit_reset_requests=coalesce(excluded.rate_limit_reset_requests,atlas.external_compute_usage_events.rate_limit_reset_requests),
    rate_limit_reset_tokens=coalesce(excluded.rate_limit_reset_tokens,atlas.external_compute_usage_events.rate_limit_reset_tokens),
    retry_after_seconds=coalesce(excluded.retry_after_seconds,atlas.external_compute_usage_events.retry_after_seconds),
    metadata=atlas.external_compute_usage_events.metadata || excluded.metadata
  returning id into v_id;

  return jsonb_build_object('ok',true,'usageEventId',v_id);
end;
$function$;

CREATE OR REPLACE FUNCTION atlas.save_implementation_establishment_item_self_api_v1(p_implementation_case_id uuid, p_category text, p_title text, p_detail text DEFAULT ''::text, p_status text DEFAULT 'proposed'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'atlas', 'auth'
AS $function$
declare v_id uuid;
begin
  if not atlas.implementation_practitioner_authorized_self_v1() then
    raise exception 'Practitioner authority required.' using errcode='42501';
  end if;
  if not exists (select 1 from atlas.implementation_cases c where c.id=p_implementation_case_id and c.case_origin<>'institutional_pilot' and c.state not in ('closed','cancelled')) then
    raise exception 'Open implementation case not found.' using errcode='23503';
  end if;
  if p_category not in ('institution','ledger_scope','people_authority','implementation_authority','boundary','unresolved') then
    raise exception 'Invalid establishment category.' using errcode='22023';
  end if;
  if p_status not in ('proposed','established','unresolved') then
    raise exception 'Invalid establishment status.' using errcode='22023';
  end if;
  insert into atlas.implementation_establishment_items(
    implementation_case_id,category,title,detail,status,author_user_id,basis
  ) values (
    p_implementation_case_id,p_category,btrim(p_title),coalesce(p_detail,''),p_status,auth.uid(),
    jsonb_build_object('source','practitioner_workbench')
  ) returning id into v_id;
  return jsonb_build_object('ok',true,'id',v_id);
end;
$function$;

-- Exact held public signed entrypoints. Only the intended sponsor or assigned
-- practitioner may act. No public proposal, custodian grant, or activation.
CREATE FUNCTION public.read_institutional_pilot_sponsor_self_api_v1(p_case_id uuid)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path=''
AS $fn$ SELECT atlas.read_institutional_pilot_sponsor_internal_v1(p_case_id); $fn$;
CREATE FUNCTION public.respond_institutional_pilot_sponsor_self_api_v1(p_case_id uuid,p_decision text)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path=''
AS $fn$ SELECT atlas.respond_institutional_pilot_sponsor_internal_v1(p_case_id,p_decision); $fn$;
CREATE FUNCTION public.admit_institutional_pilot_native_onboarding_self_api_v1(p_case uuid,p_claim uuid)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path=''
AS $fn$ SELECT atlas.admit_institutional_pilot_native_onboarding_internal_v1(p_case,p_claim); $fn$;
REVOKE ALL ON FUNCTION public.read_institutional_pilot_sponsor_self_api_v1(uuid) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.respond_institutional_pilot_sponsor_self_api_v1(uuid,text) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.admit_institutional_pilot_native_onboarding_self_api_v1(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.read_institutional_pilot_sponsor_self_api_v1(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.respond_institutional_pilot_sponsor_self_api_v1(uuid,text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admit_institutional_pilot_native_onboarding_self_api_v1(uuid,uuid) TO authenticated;
-- Still held: full indirect legacy route/child-object privacy audit, revocation,
-- owner-custody approval intake and new native Ledger activation. No release.

COMMIT;
