-- Atlas-owned Los Domos operational pilot candidate.
-- Reproducible composite of accepted source candidates listed in source-pins.json.
-- Source bodies are preserved; their transaction wrappers are omitted so one
-- canonical transaction boundary owns the generated migration.
-- No Person, Organization, Ledger, responsibility, membership, fixture, or evidence is seeded.
BEGIN;

-- SOURCE pilot admission; commit 9cf2b92ab80e4c0603bca453dcd747e67dd57eda; candidates/atlas_noncommercial_institutional_pilot_admission_v1/candidate.sql; blob 6fb24a501bc837236dba68a44c73bbbd7c78a3aa
-- HELD SOURCE ONLY: no live admission or migration authority.
-- Reuse atlas.implementation_cases; this is not Ledger activation or identity birth.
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

-- SOURCE native Person connection; commit e1992073e79dc36f686bcb4a90a23c2ecf9760a9; candidates/atlas_native_ledger_person_connection_consent_v1/candidate.sql; blob cbdde1fbd3eaf2dc0cecd1d6037cfc046e54a49a
-- HELD source candidate, not a production migration.
-- A private invitation is evidence of prospective participation, not a Seat,
-- employment, a Work offer, or authority to manage another Person.
CREATE TABLE atlas.native_ledger_person_connection_invites (
 id uuid PRIMARY KEY,
 organization_id uuid NOT NULL REFERENCES atlas.organizations(id) ON DELETE RESTRICT,
 ledger_id uuid NOT NULL REFERENCES ledger.ledgers(id) ON DELETE RESTRICT,
 proposer_person_id uuid NOT NULL REFERENCES reality.entities(id) ON DELETE RESTRICT,
 proposer_principal_id uuid NOT NULL REFERENCES atlas.principals(id) ON DELETE RESTRICT,
 proposer_auth_user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT,
 recipient_person_id uuid NOT NULL REFERENCES reality.entities(id) ON DELETE RESTRICT,
 terms text NOT NULL CHECK(length(btrim(terms)) BETWEEN 12 AND 2000),
 expires_at timestamptz NOT NULL,
 state text NOT NULL DEFAULT 'pending' CHECK(state IN ('pending','accepted','declined','withdrawn')),
 seat_id uuid REFERENCES ledger.seats(id) ON DELETE RESTRICT,
 decided_by_person_id uuid REFERENCES reality.entities(id) ON DELETE RESTRICT,
 decided_by_auth_user_id uuid REFERENCES auth.users(id) ON DELETE RESTRICT,
 decided_at timestamptz,
 created_at timestamptz NOT NULL DEFAULT now(),
 CHECK(proposer_person_id<>recipient_person_id),
 CHECK(expires_at>created_at),
 CHECK((state='pending' AND decided_at IS NULL AND decided_by_person_id IS NULL
      AND decided_by_auth_user_id IS NULL AND seat_id IS NULL)
    OR (state='accepted' AND decided_at IS NOT NULL AND decided_by_person_id=recipient_person_id
      AND decided_by_auth_user_id IS NOT NULL AND seat_id IS NOT NULL)
    OR (state IN ('declined','withdrawn') AND decided_at IS NOT NULL
      AND decided_by_person_id IS NOT NULL AND decided_by_auth_user_id IS NOT NULL AND seat_id IS NULL))
);
ALTER TABLE atlas.native_ledger_person_connection_invites ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON atlas.native_ledger_person_connection_invites FROM PUBLIC,anon,authenticated,service_role;
CREATE INDEX native_ledger_connection_invite_recipient_v1
 ON atlas.native_ledger_person_connection_invites(recipient_person_id,state,expires_at,id);

-- Signed, confirmed Auth session resolves an existing Person and active
-- Principal container. No identity creation, inferred email match or billing.
CREATE FUNCTION atlas.native_ledger_connection_actor_internal_v1()
RETURNS uuid LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=''
AS $fn$
DECLARE v_uid uuid:=auth.uid(); v_person uuid; v_principal uuid;
BEGIN
 PERFORM atlas.existing_person_claim_signed_actor_v1();
 IF v_uid IS NULL OR NOT EXISTS(SELECT 1 FROM auth.users u WHERE u.id=v_uid
   AND u.deleted_at IS NULL AND u.email_confirmed_at IS NOT NULL
   AND NOT coalesce(u.is_anonymous,false)
   AND (u.banned_until IS NULL OR u.banned_until<=now())) THEN
   RAISE EXCEPTION 'Verified human session required' USING ERRCODE='42501';
 END IF;
 v_person:=atlas.current_person_id_v1(); v_principal:=atlas.current_principal_id_v1();
 IF v_person IS NULL OR v_principal IS NULL OR
   (SELECT count(*) FROM reality.auth_person_bindings b
    WHERE b.auth_user_id=v_uid AND b.binding_state='active' AND b.retired_at IS NULL)<>1 OR
   NOT EXISTS(SELECT 1 FROM atlas.principals p WHERE p.id=v_principal
     AND p.person_id=v_person AND p.status='active') THEN
   RAISE EXCEPTION 'Canonical signed Person and active Principal required' USING ERRCODE='42501';
 END IF;
 RETURN v_person;
END;
$fn$;

-- Revalidate the actual proposer, not the accepting worker's identity, without
-- setting claims or invoking an owner API as the worker. Lock source authority
-- rows so a concurrent change cannot silently authorize this acceptance.
CREATE FUNCTION atlas.native_ledger_connection_proposer_current_internal_v1(
 p_org uuid,p_ledger uuid,p_person uuid,p_principal uuid,p_auth uuid
) RETURNS boolean LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=''
AS $fn$
DECLARE v_primary uuid;
BEGIN
 PERFORM 1 FROM auth.users u JOIN reality.auth_person_bindings b ON b.auth_user_id=u.id
 JOIN reality.entities e ON e.id=b.person_entity_id
 JOIN atlas.principals p ON p.person_id=e.id
 WHERE u.id=p_auth AND u.deleted_at IS NULL AND u.email_confirmed_at IS NOT NULL
 AND NOT coalesce(u.is_anonymous,false) AND (u.banned_until IS NULL OR u.banned_until<=now())
 AND b.binding_state='active' AND b.retired_at IS NULL
 AND e.id=p_person AND e.entity_kind='person' AND e.identity_state='canonical'
 AND p.id=p_principal AND p.status='active'
 FOR SHARE OF u,b,e,p;
 IF NOT FOUND THEN RETURN false; END IF;
 PERFORM 1 FROM atlas.ledger_organization_participations lop
 JOIN atlas.ledgers al ON al.id=lop.ledger_id
 JOIN ledger.ledgers nl ON nl.id=al.id
 JOIN atlas.organizations o ON o.id=lop.organization_id
 WHERE lop.organization_id=p_org AND lop.ledger_id=p_ledger
 AND lop.status='active' AND lop.ended_at IS NULL
 AND lop.participation_kind IN ('governing','operating')
 AND al.status='active' AND nl.ledger_state='active' AND nl.retired_at IS NULL AND o.status='active'
 FOR SHARE OF lop,al,nl,o;
 IF NOT FOUND THEN RETURN false; END IF;
 BEGIN
 SELECT lop.ledger_id INTO STRICT v_primary
 FROM atlas.ledger_organization_participations lop JOIN atlas.ledgers al ON al.id=lop.ledger_id
 WHERE lop.organization_id=p_org AND lop.status='active' AND lop.ended_at IS NULL
 AND lop.participation_kind='governing' AND lop.is_compatibility_primary AND al.status='active'
 FOR SHARE OF lop,al;
 EXCEPTION WHEN no_data_found OR too_many_rows THEN RETURN false;
 END;
 PERFORM 1 FROM ledger.seats s WHERE s.ledger_id=p_ledger AND s.person_entity_id=p_person
 AND s.seat_state='active' AND s.ended_at IS NULL FOR SHARE OF s;
 IF NOT FOUND THEN RETURN false; END IF;
 PERFORM 1 FROM atlas.principal_ledger_authorities a
 WHERE a.principal_id=p_principal AND a.ledger_id=p_ledger
 AND a.authority_kind='root_governing' AND a.status='active' FOR SHARE OF a;
 IF NOT FOUND THEN RETURN false; END IF;
 PERFORM 1 FROM atlas.principal_ledger_authorities a
 WHERE a.principal_id=p_principal AND a.ledger_id=v_primary
 AND a.authority_kind='root_governing' AND a.status='active' FOR SHARE OF a;
 RETURN FOUND;
END;
$fn$;

CREATE FUNCTION public.propose_native_ledger_person_connection_self_api_v1(
 p_organization_id uuid,p_ledger_id uuid,p_recipient_person_id uuid,
 p_invite_id uuid,p_terms text,p_expires_at timestamptz
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $fn$
DECLARE v_actor uuid; v_principal uuid; v_row atlas.native_ledger_person_connection_invites%ROWTYPE;
BEGIN
 v_actor:=atlas.native_ledger_connection_actor_internal_v1();
 IF atlas.company_work_native_ledger_owner_self_v1(p_organization_id,p_ledger_id) IS DISTINCT FROM v_actor THEN
   RAISE EXCEPTION 'Connection unavailable' USING ERRCODE='42501';
 END IF;
 v_principal:=atlas.current_principal_id_v1();
 IF p_invite_id IS NULL OR p_recipient_person_id IS NULL OR p_recipient_person_id=v_actor
 OR p_terms IS NULL OR length(btrim(p_terms)) NOT BETWEEN 12 AND 2000
 OR p_expires_at IS NULL OR p_expires_at<=now() OR p_expires_at>now()+interval '30 days' THEN
   RAISE EXCEPTION 'Exact Person, explicit terms and bounded expiry required' USING ERRCODE='22023';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('native_ledger_person_connection:'||p_ledger_id::text||':'||p_recipient_person_id::text,0));
 IF NOT atlas.native_ledger_connection_proposer_current_internal_v1(
    p_organization_id,p_ledger_id,v_actor,v_principal,auth.uid()) THEN
   RAISE EXCEPTION 'Connection unavailable' USING ERRCODE='42501';
 END IF;
 SELECT * INTO v_row FROM atlas.native_ledger_person_connection_invites i WHERE i.id=p_invite_id FOR UPDATE;
 IF FOUND THEN
   IF v_row.organization_id IS DISTINCT FROM p_organization_id OR v_row.ledger_id IS DISTINCT FROM p_ledger_id
   OR v_row.proposer_person_id IS DISTINCT FROM v_actor OR v_row.proposer_auth_user_id IS DISTINCT FROM auth.uid()
   OR v_row.recipient_person_id IS DISTINCT FROM p_recipient_person_id OR v_row.terms IS DISTINCT FROM btrim(p_terms)
   OR v_row.expires_at IS DISTINCT FROM p_expires_at THEN
     RAISE EXCEPTION 'Connection unavailable' USING ERRCODE='42501';
   END IF;
   RETURN jsonb_build_object('ok',true,'contractVersion','native_ledger_person_connection_v1',
     'inviteId',v_row.id,'state',v_row.state,'idempotent',true,'seatCreated',false);
 END IF;
 -- Already established, exact canonical Person only. No directory search,
 -- Auth provisioning, email matching, employment or subscription.
 IF NOT EXISTS(SELECT 1 FROM reality.entities e JOIN atlas.principals p ON p.person_id=e.id
    JOIN reality.auth_person_bindings b ON b.person_entity_id=e.id
    JOIN auth.users u ON u.id=b.auth_user_id
    WHERE e.id=p_recipient_person_id AND e.entity_kind='person' AND e.identity_state='canonical'
    AND p.status='active' AND b.binding_state='active' AND b.retired_at IS NULL
    AND u.deleted_at IS NULL AND u.email_confirmed_at IS NOT NULL AND NOT coalesce(u.is_anonymous,false)
    AND (u.banned_until IS NULL OR u.banned_until<=now()))
 OR EXISTS(SELECT 1 FROM ledger.seats s WHERE s.ledger_id=p_ledger_id AND s.person_entity_id=p_recipient_person_id
   AND s.seat_state IN ('active','paused'))
 OR EXISTS(SELECT 1 FROM atlas.native_ledger_person_connection_invites i
    WHERE i.ledger_id=p_ledger_id AND i.recipient_person_id=p_recipient_person_id AND i.state='pending' AND i.expires_at>now()) THEN
    RAISE EXCEPTION 'Connection unavailable' USING ERRCODE='42501';
 END IF;
 INSERT INTO atlas.native_ledger_person_connection_invites
 (id,organization_id,ledger_id,proposer_person_id,proposer_principal_id,proposer_auth_user_id,recipient_person_id,terms,expires_at)
 VALUES(p_invite_id,p_organization_id,p_ledger_id,v_actor,v_principal,auth.uid(),p_recipient_person_id,btrim(p_terms),p_expires_at);
 RETURN jsonb_build_object('ok',true,'contractVersion','native_ledger_person_connection_v1',
   'inviteId',p_invite_id,'state','pending','idempotent',false,'seatCreated',false);
END;
$fn$;

-- Direct invitation encounter only, no broad roster or institution read.
CREATE FUNCTION public.read_native_ledger_person_connection_self_api_v1(p_invite_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $fn$
DECLARE v_actor uuid; v_row atlas.native_ledger_person_connection_invites%ROWTYPE; v_name text;
BEGIN
 v_actor:=atlas.native_ledger_connection_actor_internal_v1();
 SELECT * INTO v_row FROM atlas.native_ledger_person_connection_invites i
 WHERE i.id=p_invite_id AND i.recipient_person_id=v_actor AND i.state='pending' AND i.expires_at>now();
 IF NOT FOUND OR NOT atlas.native_ledger_connection_proposer_current_internal_v1(
 v_row.organization_id,v_row.ledger_id,v_row.proposer_person_id,v_row.proposer_principal_id,v_row.proposer_auth_user_id) THEN
   RAISE EXCEPTION 'Connection unavailable' USING ERRCODE='42501';
 END IF;
 SELECT l.name INTO v_name FROM ledger.ledgers l WHERE l.id=v_row.ledger_id;
 RETURN jsonb_build_object('ok',true,'contractVersion','native_ledger_person_connection_v1',
 'inviteId',v_row.id,'ledgerId',v_row.ledger_id,'ledgerName',v_name,'terms',v_row.terms,
 'expiresAt',v_row.expires_at,'state','pending','employmentInferred',false,
 'assignmentAuthorityInferred',false,'managementAuthorityInferred',false);
END;
$fn$;

CREATE FUNCTION public.respond_native_ledger_person_connection_self_api_v1(
 p_invite_id uuid,p_decision text
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $fn$
DECLARE v_actor uuid; v_row atlas.native_ledger_person_connection_invites%ROWTYPE; v_seat uuid; v_state text;
BEGIN
 v_actor:=atlas.native_ledger_connection_actor_internal_v1();
 IF p_decision IS NULL OR p_decision NOT IN ('accept','decline') THEN
   RAISE EXCEPTION 'Explicit decision required' USING ERRCODE='22023';
 END IF;
 v_state:=CASE WHEN p_decision='accept' THEN 'accepted' ELSE 'declined' END;
 SELECT * INTO v_row FROM atlas.native_ledger_person_connection_invites i
 WHERE i.id=p_invite_id AND i.recipient_person_id=v_actor;
 IF NOT FOUND THEN RAISE EXCEPTION 'Connection unavailable' USING ERRCODE='42501'; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('native_ledger_person_connection:'||v_row.ledger_id::text||':'||v_actor::text,0));
 SELECT * INTO STRICT v_row FROM atlas.native_ledger_person_connection_invites i
 WHERE i.id=p_invite_id AND i.recipient_person_id=v_actor FOR UPDATE;
 IF v_row.state=v_state AND v_row.decided_by_person_id=v_actor AND v_row.decided_by_auth_user_id=auth.uid() THEN
   IF v_state='accepted' AND NOT EXISTS(SELECT 1 FROM ledger.seats s WHERE s.id=v_row.seat_id
      AND s.ledger_id=v_row.ledger_id AND s.person_entity_id=v_actor AND s.seat_state='active' AND s.ended_at IS NULL) THEN
     RAISE EXCEPTION 'Connection unavailable' USING ERRCODE='42501';
   END IF;
   RETURN jsonb_build_object('ok',true,'contractVersion','native_ledger_person_connection_v1',
     'inviteId',p_invite_id,'state',v_state,'seatId',v_row.seat_id,'idempotent',true,
     'seatCreated',false,'workAssigned',false,'managementAuthorityGranted',false,'employmentCreated',false);
 END IF;
 IF v_row.state<>'pending' OR v_row.expires_at<=now() OR
    NOT atlas.native_ledger_connection_proposer_current_internal_v1(
    v_row.organization_id,v_row.ledger_id,v_row.proposer_person_id,v_row.proposer_principal_id,v_row.proposer_auth_user_id) THEN
   RAISE EXCEPTION 'Connection unavailable' USING ERRCODE='42501';
 END IF;
 IF v_state='accepted' THEN
   IF EXISTS(SELECT 1 FROM ledger.seats s WHERE s.ledger_id=v_row.ledger_id
      AND s.person_entity_id=v_actor AND s.seat_state IN ('active','paused')) THEN
     RAISE EXCEPTION 'Connection unavailable' USING ERRCODE='42501';
   END IF;
   INSERT INTO ledger.seats(ledger_id,person_entity_id,seat_basis)
   VALUES(v_row.ledger_id,v_actor,jsonb_build_object(
      'basisKind','explicit_native_person_connection_consent_v1','invitationId',v_row.id,
      'organizationId',v_row.organization_id,'proposedByPersonId',v_row.proposer_person_id,
      'acceptedByPersonId',v_actor,'acceptedByAuthUserId',auth.uid()))
   RETURNING id INTO v_seat;
 END IF;
 UPDATE atlas.native_ledger_person_connection_invites SET state=v_state,seat_id=v_seat,
   decided_by_person_id=v_actor,decided_by_auth_user_id=auth.uid(),decided_at=now() WHERE id=v_row.id;
 RETURN jsonb_build_object('ok',true,'contractVersion','native_ledger_person_connection_v1',
 'inviteId',p_invite_id,'state',v_state,'seatId',v_seat,'idempotent',false,
 'seatCreated',v_seat IS NOT NULL,'workAssigned',false,'managementAuthorityGranted',false,'employmentCreated',false);
END;
$fn$;

CREATE FUNCTION public.withdraw_native_ledger_person_connection_self_api_v1(
 p_invite_id uuid,p_organization_id uuid,p_ledger_id uuid
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $fn$
DECLARE v_actor uuid; v_row atlas.native_ledger_person_connection_invites%ROWTYPE;
BEGIN
 v_actor:=atlas.native_ledger_connection_actor_internal_v1();
 IF atlas.company_work_native_ledger_owner_self_v1(p_organization_id,p_ledger_id) IS DISTINCT FROM v_actor THEN
   RAISE EXCEPTION 'Connection unavailable' USING ERRCODE='42501';
 END IF;
 SELECT * INTO v_row FROM atlas.native_ledger_person_connection_invites i
 WHERE i.id=p_invite_id AND i.organization_id=p_organization_id AND i.ledger_id=p_ledger_id
 AND i.proposer_person_id=v_actor FOR UPDATE;
 IF NOT FOUND OR v_row.state NOT IN ('pending','withdrawn') THEN
   RAISE EXCEPTION 'Connection unavailable' USING ERRCODE='42501';
 END IF;
 IF v_row.state='pending' THEN
   UPDATE atlas.native_ledger_person_connection_invites SET state='withdrawn',decided_by_person_id=v_actor,
      decided_by_auth_user_id=auth.uid(),decided_at=now() WHERE id=v_row.id;
 END IF;
 RETURN jsonb_build_object('ok',true,'contractVersion','native_ledger_person_connection_v1',
 'inviteId',p_invite_id,'state','withdrawn','seatCreated',false);
END;
$fn$;
REVOKE ALL ON FUNCTION atlas.native_ledger_connection_actor_internal_v1() FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION atlas.native_ledger_connection_proposer_current_internal_v1(uuid,uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.propose_native_ledger_person_connection_self_api_v1(uuid,uuid,uuid,uuid,text,timestamptz) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.read_native_ledger_person_connection_self_api_v1(uuid) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.respond_native_ledger_person_connection_self_api_v1(uuid,text) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.withdraw_native_ledger_person_connection_self_api_v1(uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.propose_native_ledger_person_connection_self_api_v1(uuid,uuid,uuid,uuid,text,timestamptz) TO authenticated;
GRANT EXECUTE ON FUNCTION public.read_native_ledger_person_connection_self_api_v1(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.respond_native_ledger_person_connection_self_api_v1(uuid,text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.withdraw_native_ledger_person_connection_self_api_v1(uuid,uuid,uuid) TO authenticated;
-- Recipient-only discovery from the actual signed Person, not a directory.
-- Return at most one current actionable invitation so the notebook can
-- serialize encounters. No terms are disclosed until exact-case review.
CREATE FUNCTION public.next_native_ledger_person_connection_self_api_v1()
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $fn$
DECLARE v_actor uuid; v_row atlas.native_ledger_person_connection_invites%ROWTYPE;
 v_inviter text; v_organization text; v_ledger text;
BEGIN
 v_actor:=atlas.native_ledger_connection_actor_internal_v1();
 FOR v_row IN SELECT i.* FROM atlas.native_ledger_person_connection_invites i
 WHERE i.recipient_person_id=v_actor AND i.state='pending' AND i.expires_at>clock_timestamp()
 ORDER BY i.created_at,i.id
 LOOP
   -- Re-read exact pending evidence under lock before projecting.
   PERFORM 1 FROM atlas.native_ledger_person_connection_invites i
   WHERE i.id=v_row.id AND i.recipient_person_id=v_actor AND i.state='pending'
   AND i.expires_at>clock_timestamp() FOR SHARE;
   IF NOT FOUND THEN CONTINUE; END IF;
   IF NOT atlas.native_ledger_connection_proposer_current_internal_v1(
      v_row.organization_id,v_row.ledger_id,v_row.proposer_person_id,
      v_row.proposer_principal_id,v_row.proposer_auth_user_id) THEN CONTINUE; END IF;
   IF EXISTS(SELECT 1 FROM ledger.seats s WHERE s.ledger_id=v_row.ledger_id
      AND s.person_entity_id=v_actor AND s.seat_state IN ('active','paused')) THEN CONTINUE; END IF;
   SELECT e.display_name,o.name,l.name INTO STRICT v_inviter,v_organization,v_ledger
   FROM reality.entities e CROSS JOIN atlas.organizations o CROSS JOIN ledger.ledgers l
   WHERE e.id=v_row.proposer_person_id AND o.id=v_row.organization_id AND l.id=v_row.ledger_id;
   IF v_row.expires_at<=clock_timestamp() THEN CONTINUE; END IF;
   RETURN jsonb_build_object('ok',true,'contractVersion','native_ledger_connection_discovery_v1',
     'state','pending','invitation',jsonb_build_object('inviteId',v_row.id,
       'inviterName',v_inviter,'organizationName',v_organization,'ledgerName',v_ledger,
       'expiresAt',v_row.expires_at));
 END LOOP;
 RETURN jsonb_build_object('ok',true,'contractVersion','native_ledger_connection_discovery_v1',
   'state','none','invitation',null);
END;
$fn$;
REVOKE ALL ON FUNCTION public.next_native_ledger_person_connection_self_api_v1() FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.next_native_ledger_person_connection_self_api_v1() TO authenticated;

-- SOURCE native Ledger activation; commit 8cec9c4389b2063eb1b8f3b4ae5c28178a34f15c; candidates/shared_atlas_pilot_native_ledger_activation_v1/candidate.sql; blob 362623546d813b81d8fba98bd24efb8b20cb2114
-- HELD SOURCE ONLY: depends on exact accepted institutional pilot candidate.
-- This increment is not release authority. No real approval/authority is seeded.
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

-- SOURCE pilot operation authority; commit 8cec9c4389b2063eb1b8f3b4ae5c28178a34f15c; candidates/shared_atlas_pilot_operational_authority_v1/authority.sql; blob 3c168aaa9c400c4109b6b58082a6c9543b03e201
-- HELD SOURCE ONLY. Operate on the already activated pilot, not a new root.
CREATE FUNCTION atlas.is_institutional_pilot_routing_internal_v1(p_org uuid,p_ledger uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=''
AS $fn$
 SELECT EXISTS(SELECT 1 FROM atlas.institutional_pilot_activation_reviews r
 WHERE r.activated_ledger_id=p_ledger OR r.routing_organization_id=p_org);
$fn$;

-- Canonical independently adjudicated responsibility, scoped to exact case,
-- subject, boundary, Ledger and routing organization. No automatic grant.
CREATE FUNCTION atlas.pilot_operation_relation_internal_v1(p_org uuid,p_ledger uuid,p_person uuid,p_operation text)
RETURNS uuid LANGUAGE sql STABLE SECURITY DEFINER SET search_path=''
AS $fn$
 SELECT reality.resolve_responsibility_relation_v1(p_person,'institutional_pilot_operations',p_operation,
 'entity',c.pilot_subject_entity_id,NULL,jsonb_build_object('implementationCaseId',c.id,'boundaryKey',c.pilot_boundary_key,
 'ledgerId',p_ledger,'organizationId',p_org))
 FROM atlas.institutional_pilot_activation_reviews r
 JOIN atlas.implementation_cases c ON c.id=r.implementation_case_id
 JOIN ledger.ledgers nl ON nl.id=r.activated_ledger_id AND nl.subject_entity_id=c.pilot_subject_entity_id
 JOIN atlas.ledgers al ON al.id=nl.id AND al.organization_id=p_org AND al.status='active'
 JOIN atlas.organizations o ON o.id=r.routing_organization_id AND o.status='active'
 JOIN atlas.ledger_organization_participations lop ON lop.ledger_id=nl.id AND lop.organization_id=o.id
 AND lop.participation_kind='governing' AND lop.is_compatibility_primary AND lop.status='active' AND lop.ended_at IS NULL
 WHERE r.activated_ledger_id=p_ledger AND r.routing_organization_id=p_org
 AND r.sponsor_decision='accepted' AND r.withdrawn_at IS NULL AND c.state='partially_active'
 AND c.pilot_sponsor_person_id=p_person AND nl.ledger_state='active' AND nl.retired_at IS NULL
 AND EXISTS(SELECT 1 FROM reality.auth_person_bindings b JOIN auth.users u ON u.id=b.auth_user_id
  WHERE b.person_entity_id=p_person AND b.binding_state='active' AND b.retired_at IS NULL
  AND u.deleted_at IS NULL AND u.email_confirmed_at IS NOT NULL AND NOT coalesce(u.is_anonymous,false)
  AND (u.banned_until IS NULL OR u.banned_until<=now()))
 AND atlas.person_has_native_ledger_connection_v1(p_org,p_ledger,p_person)
 AND p_operation IN ('ledger.connection.propose','ledger.connection.withdraw','work.standing.propose','work.standing.revoke',
 'work.create','work.assign','work.read','work.comment.read','work.comment.write','work.result.read')
 LIMIT 1;
$fn$;

-- Existing nonpilot paths retain their original resolver; neither the legacy
-- owner helper nor root-authority rows are changed by this pilot.
CREATE FUNCTION atlas.pilot_or_legacy_work_operation_actor_internal_v1(p_org uuid,p_ledger uuid,p_operation text,p_lock boolean DEFAULT false)
RETURNS uuid LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=''
AS $fn$
DECLARE v_actor uuid; v_relation uuid; v_auth uuid;
BEGIN
 IF NOT atlas.is_institutional_pilot_routing_internal_v1(p_org,p_ledger) THEN
  RETURN atlas.company_work_native_ledger_owner_self_v1(p_org,p_ledger);
 END IF;
 v_auth:=atlas.existing_person_claim_signed_actor_v1();
 v_actor:=atlas.current_person_id_v1();
 IF v_actor IS NULL THEN RAISE EXCEPTION 'Pilot operation unavailable' USING ERRCODE='42501'; END IF;
 IF p_lock THEN
  IF NOT atlas.institutional_pilot_actor_current_internal_v1(v_auth,v_actor) THEN
   RAISE EXCEPTION 'Pilot operation unavailable' USING ERRCODE='42501'; END IF;
 ELSE
  IF (SELECT count(*) FROM reality.auth_person_bindings b WHERE b.auth_user_id=v_auth
   AND b.binding_state='active' AND b.retired_at IS NULL)<>1 THEN
   RAISE EXCEPTION 'Pilot operation unavailable' USING ERRCODE='42501'; END IF;
 END IF;
 v_relation:=atlas.pilot_operation_relation_internal_v1(p_org,p_ledger,v_actor,p_operation);
 IF v_relation IS NULL THEN RAISE EXCEPTION 'Pilot operation unavailable' USING ERRCODE='42501'; END IF;
 IF p_lock THEN
  PERFORM 1 FROM reality.responsibility_relations rr WHERE rr.id=v_relation FOR SHARE;
  PERFORM 1 FROM atlas.institutional_pilot_activation_reviews r JOIN atlas.implementation_cases c ON c.id=r.implementation_case_id
  JOIN ledger.ledgers l ON l.id=r.activated_ledger_id
  JOIN ledger.seats s ON s.ledger_id=l.id AND s.person_entity_id=v_actor AND s.seat_state='active' AND s.ended_at IS NULL
  JOIN atlas.ledger_organization_participations lop ON lop.ledger_id=l.id AND lop.organization_id=r.routing_organization_id
  JOIN atlas.ledgers al ON al.id=l.id JOIN atlas.organizations o ON o.id=r.routing_organization_id
  WHERE r.activated_ledger_id=p_ledger AND r.routing_organization_id=p_org
  FOR SHARE OF r,c,l,s,lop,al,o;
  IF NOT FOUND OR atlas.pilot_operation_relation_internal_v1(p_org,p_ledger,v_actor,p_operation) IS DISTINCT FROM v_relation
  THEN RAISE EXCEPTION 'Pilot operation unavailable' USING ERRCODE='42501'; END IF;
 END IF;
 RETURN v_actor;
END;
$fn$;
REVOKE ALL ON FUNCTION atlas.is_institutional_pilot_routing_internal_v1(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION atlas.pilot_operation_relation_internal_v1(uuid,uuid,uuid,text) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION atlas.pilot_or_legacy_work_operation_actor_internal_v1(uuid,uuid,text,boolean) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION atlas.pilot_standing_issuer_current_internal_v1(p_org uuid,p_ledger uuid,p_person uuid,p_lock boolean DEFAULT false)
RETURNS boolean LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=''
AS $fn$
DECLARE v_relation uuid;
BEGIN
 IF NOT atlas.is_institutional_pilot_routing_internal_v1(p_org,p_ledger) THEN RETURN true; END IF;
 v_relation:=atlas.pilot_operation_relation_internal_v1(p_org,p_ledger,p_person,'work.standing.propose');
 IF v_relation IS NULL THEN RETURN false; END IF;
 IF p_lock THEN
  PERFORM 1 FROM reality.responsibility_relations rr WHERE rr.id=v_relation FOR SHARE;
  IF NOT FOUND THEN RETURN false; END IF;
 END IF;
 RETURN atlas.pilot_operation_relation_internal_v1(p_org,p_ledger,p_person,'work.standing.propose') IS NOT DISTINCT FROM v_relation;
END;
$fn$;
REVOKE ALL ON FUNCTION atlas.pilot_standing_issuer_current_internal_v1(uuid,uuid,uuid,boolean) FROM PUBLIC,anon,authenticated,service_role;
-- Read-only exact live-session predicate for existing recipient projections.
CREATE FUNCTION atlas.pilot_signed_session_current_internal_v1()
RETURNS boolean LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=''
AS $fn$
BEGIN
 PERFORM atlas.existing_person_claim_signed_actor_v1();
 RETURN true;
EXCEPTION WHEN SQLSTATE '42501' THEN RETURN false;
END;
$fn$;
REVOKE ALL ON FUNCTION atlas.pilot_signed_session_current_internal_v1() FROM PUBLIC,anon,authenticated,service_role;

-- SOURCE original Work operations; commit 8cec9c4389b2063eb1b8f3b4ae5c28178a34f15c; candidates/shared_atlas_pilot_operational_authority_v1/existing_work_operations.sql; blob 253b3e2be400a6e1c035396a7fce3eb431fe1a0e
-- Pin original installed function bodies; fail closed on drift.
DO $original_bodies$
BEGIN
 IF (SELECT md5(p.prosrc) FROM pg_proc p WHERE p.oid=to_regprocedure('atlas.assign_native_ledger_company_work_under_scope_owner_self_api_v1(uuid,uuid,text)')) IS DISTINCT FROM '034267f7e7a35b8ea48abe8347d3c18f' THEN RAISE EXCEPTION 'Operational original drift: assign_native_ledger_company_work_under_scope_owner_self_api_v1' USING ERRCODE='23514'; END IF;
 IF (SELECT md5(p.prosrc) FROM pg_proc p WHERE p.oid=to_regprocedure('atlas.company_work_native_ledger_scope_self_api_v1(uuid,uuid,integer,uuid)')) IS DISTINCT FROM '4ecf83ede4cc8b93336ea7aa1d6d2119' THEN RAISE EXCEPTION 'Operational original drift: company_work_native_ledger_scope_self_api_v1' USING ERRCODE='23514'; END IF;
 IF (SELECT md5(p.prosrc) FROM pg_proc p WHERE p.oid=to_regprocedure('atlas.native_ledger_standing_scopes_self_api_v1()')) IS DISTINCT FROM '949099e12fa072be395751fcf0f80910' THEN RAISE EXCEPTION 'Operational original drift: native_ledger_standing_scopes_self_api_v1' USING ERRCODE='23514'; END IF;
 IF (SELECT md5(p.prosrc) FROM pg_proc p WHERE p.oid=to_regprocedure('atlas.native_original_work_comment_actor_v1(uuid,uuid,uuid,boolean)')) IS DISTINCT FROM '4e0b9ef0c78fcd9683980247798046f5' THEN RAISE EXCEPTION 'Operational original drift: native_original_work_comment_actor_v1' USING ERRCODE='23514'; END IF;
 IF (SELECT md5(p.prosrc) FROM pg_proc p WHERE p.oid=to_regprocedure('atlas.owner_create_native_ledger_today_work_self_api_v1(uuid,uuid,uuid,text,date,date,text,boolean)')) IS DISTINCT FROM '2d90f6fa8c00a0f58c4f7f9cce5cc262' THEN RAISE EXCEPTION 'Operational original drift: owner_create_native_ledger_today_work_self_api_v1' USING ERRCODE='23514'; END IF;
 IF (SELECT md5(p.prosrc) FROM pg_proc p WHERE p.oid=to_regprocedure('atlas.propose_native_ledger_standing_scope_owner_self_api_v1(uuid,uuid,uuid,uuid,text,text,text,timestamp with time zone)')) IS DISTINCT FROM 'df9703771c7b3189197c40c741ec8210' THEN RAISE EXCEPTION 'Operational original drift: propose_native_ledger_standing_scope_owner_self_api_v1' USING ERRCODE='23514'; END IF;
 IF (SELECT md5(p.prosrc) FROM pg_proc p WHERE p.oid=to_regprocedure('atlas.report_connected_person_company_work_internal_v1(uuid,text,text,jsonb,text,uuid,text)')) IS DISTINCT FROM '5bc082c8404a17dd8251244203c5b97c' THEN RAISE EXCEPTION 'Operational original drift: report_connected_person_company_work_internal_v1' USING ERRCODE='23514'; END IF;
 IF (SELECT md5(p.prosrc) FROM pg_proc p WHERE p.oid=to_regprocedure('atlas.respond_native_ledger_standing_scope_self_api_v1(uuid,text)')) IS DISTINCT FROM '101b86bfb74b01b4d37a8221e1854040' THEN RAISE EXCEPTION 'Operational original drift: respond_native_ledger_standing_scope_self_api_v1' USING ERRCODE='23514'; END IF;
END;
$original_bodies$;

CREATE OR REPLACE FUNCTION atlas.assign_native_ledger_company_work_under_scope_owner_self_api_v1(p_work_item_id uuid, p_scope_id uuid, p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
 v_work atlas.work_items%ROWTYPE;
 v_scope atlas.company_work_standing_assignment_scopes%ROWTYPE;
 v_owner uuid;
 v_owner_membership uuid;
 v_new atlas.work_allocations%ROWTYPE;
 v_reason text:=nullif(btrim(coalesce(p_reason,'')),'');
BEGIN
 IF auth.uid() IS NULL OR p_work_item_id IS NULL OR p_scope_id IS NULL OR
    v_reason IS NULL OR length(v_reason)>1200 THEN
    RAISE EXCEPTION 'Exact Work, established scope, actor and reason required'
      USING ERRCODE='22023';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended(
   'atlas.company_work.responsibility:'||p_work_item_id::text,0));
 SELECT * INTO v_work FROM atlas.work_items WHERE id=p_work_item_id FOR UPDATE;
 SELECT * INTO v_scope FROM atlas.company_work_standing_assignment_scopes
   WHERE id=p_scope_id FOR UPDATE;
 IF v_work.id IS NULL OR v_work.work_state<>'open' OR v_scope.id IS NULL OR
   v_scope.scope_state<>'active' OR v_scope.accepted_at IS NULL OR
   v_scope.accepted_by_person_id IS DISTINCT FROM v_scope.worker_person_id OR
   v_scope.worker_membership_id IS NOT NULL OR
   (v_scope.valid_until IS NOT NULL AND v_scope.valid_until<=now()) OR
   v_work.organization_id<>v_scope.organization_id OR
   (v_scope.coverage_mode='operation_class' AND
      (v_work.organization_unit_id IS DISTINCT FROM v_scope.organization_unit_id OR
       v_work.operation_class IS DISTINCT FROM v_scope.covered_operation_class)) OR
   (v_scope.coverage_mode='exact_work' AND
      (v_scope.covered_work_item_id IS NULL OR
       v_scope.covered_work_item_id IS DISTINCT FROM v_work.id)) OR
   v_scope.coverage_mode NOT IN ('operation_class','ledger_all_work','exact_work') THEN
   RAISE EXCEPTION 'Open Work and currently accepted Person/Ledger standing scope required'
     USING ERRCODE='23514';
 END IF;
 v_owner:=atlas.pilot_or_legacy_work_operation_actor_internal_v1(
   v_work.organization_id,v_scope.ledger_id,'work.assign',true);
 -- Signed root Ledger governance was checked by the exact native owner
 -- function. An outdated organization member role is not additional proof.
 v_owner_membership:=NULL;
 IF atlas.is_institutional_pilot_routing_internal_v1(v_work.organization_id,v_scope.ledger_id) AND
 (v_work.metadata->>'sourceContract' IS DISTINCT FROM 'today_native_ledger_work_v1'
 OR v_work.metadata->>'taskClassification' IS DISTINCT FROM 'ordinary'
 OR EXISTS(SELECT 1 FROM atlas.work_item_context_links l WHERE l.work_item_id=v_work.id))
 THEN RAISE EXCEPTION 'Only ordinary pilot original Work is admitted' USING ERRCODE='42501'; END IF;
 IF v_scope.proposed_by_person_id IS DISTINCT FROM v_owner OR
   NOT atlas.person_has_native_ledger_connection_v1(
     v_work.organization_id,v_scope.ledger_id,v_scope.worker_person_id) THEN
   RAISE EXCEPTION 'Issuing authority or receiver Ledger connection changed'
     USING ERRCODE='23514';
 END IF;
 IF v_scope.coverage_mode='exact_work' AND EXISTS (
   SELECT 1 FROM atlas.work_item_context_links l
   WHERE l.organization_id=v_work.organization_id AND l.work_item_id=v_work.id
     AND l.subject_domain='spatial' AND l.subject_kind='growing_object'
 ) THEN RAISE EXCEPTION 'Protected spatial Work requires original Subject disclosure'
   USING ERRCODE='42501'; END IF;
 IF EXISTS(SELECT 1 FROM atlas.company_work_initial_responsibility_offers o
   WHERE o.work_item_id=v_work.id AND o.offer_state='offered') THEN
   RAISE EXCEPTION 'Resolve or withdraw pending individual offers first' USING ERRCODE='23514';
 END IF;
 IF NOT EXISTS(SELECT 1 FROM atlas.company_work_native_ledger_relevance rel
   WHERE rel.organization_id=v_work.organization_id AND rel.work_item_id=v_work.id
     AND rel.ledger_id=v_scope.ledger_id AND rel.attribution_state='active'
     AND (rel.evidence_kind='owner_attested' OR
       (rel.evidence_kind='source_verified' AND EXISTS(
         SELECT 1 FROM atlas.company_work_native_ledger_exact_source_v1(
           v_work.id,v_scope.ledger_id) proof
         WHERE proof.source_schema=rel.source_schema AND
           proof.source_table=rel.source_table AND proof.source_id=rel.source_id)))) THEN
   RAISE EXCEPTION 'Work does not have proven exact native Ledger relevance'
     USING ERRCODE='23514';
 END IF;
 IF EXISTS(SELECT 1 FROM atlas.work_allocations a WHERE a.work_item_id=v_work.id
     AND a.state='active' AND a.allocation_role='responsible') THEN
   RAISE EXCEPTION 'An active responsible Person already owns this Work' USING ERRCODE='23514';
 END IF;
 -- Same ordinary worker-attestation reporting contract as accepted Person
 -- offers. Never override an existing source-specific result contract.
 IF v_work.result_contract_key IS NULL AND
   v_work.source_object_type IN ('personal_dated_task','legacy_task') THEN
   IF NOT EXISTS(SELECT 1 FROM atlas.work_result_contract_policies policy
     WHERE policy.contract_key='ordinary_company_work_worker_attestation_v1'
       AND policy.active AND policy.source_domain='organization'
       AND policy.acceptance_mode='worker_attestation') THEN
     RAISE EXCEPTION 'Ordinary worker-attestation result policy is unavailable'
       USING ERRCODE='23514';
   END IF;
   INSERT INTO atlas.company_work_result_contract_bindings_v1(
     organization_id,ledger_id,work_item_id,actor_person_id,
     actor_membership_id,contract_key,reason
   ) VALUES (
     v_work.organization_id,v_scope.ledger_id,v_work.id,v_owner,
     v_owner_membership,'ordinary_company_work_worker_attestation_v1',
     'Direct Person assignment under accepted standing responsibility'
   );
   UPDATE atlas.work_items SET
     result_contract_key='ordinary_company_work_worker_attestation_v1',
     updated_at=now()
   WHERE id=v_work.id AND result_contract_key IS NULL;
 END IF;
 INSERT INTO atlas.work_allocations (
   organization_id,work_item_id,assignee_membership_id,
   assignee_canonical_person_id,assigned_by_membership_id,
   allocation_role,state,allocated_at,establishment_basis_kind,
   establishment_basis,metadata
 ) VALUES (
   v_work.organization_id,v_work.id,NULL,v_scope.worker_person_id,
   v_owner_membership,'responsible','active',now(),
   'delegated_under_standing_scope',
   jsonb_build_object(
      'contractVersion','exact_work_responsibility_establishment_v2',
      'basisKind','delegated_under_standing_scope',
      'organizationId',v_work.organization_id,'workItemId',v_work.id,
      'nativeLedgerId',v_scope.ledger_id,'scopeId',v_scope.id,
      'assigneePersonId',v_scope.worker_person_id,
      'scopeAcceptedAt',v_scope.accepted_at,
      'establishedAt',now()),
   jsonb_build_object(
     'source','assign_native_ledger_company_work_under_scope_owner_self_api_v1',
     'managerPersonId',v_owner,'reason',v_reason,'employeeSeatRequired',false,
     'workerDayReceiptProven',false,'workerReadProven',false)
 ) RETURNING * INTO v_new;
 RETURN jsonb_build_object(
   'ok',true,'contractVersion','native_ledger_direct_assignment_v1',
   'state','assigned','workItemId',v_work.id,'allocationId',v_new.id,
   'ledgerId',v_scope.ledger_id,'scopeId',v_scope.id,
   'operationClass',v_scope.covered_operation_class,
   'coverageMode',v_scope.coverage_mode,
   'coveredWorkItemId',v_scope.covered_work_item_id,
   'responsiblePersonId',v_scope.worker_person_id,
   'workerAcceptancePerTaskRequired',false,'workerDayPlacementProven',false,
   'workerReadProven',false,'newWorkCreated',false);
END
$function$;

CREATE OR REPLACE FUNCTION atlas.company_work_native_ledger_scope_self_api_v1(p_organization_id uuid, p_ledger_id uuid, p_limit integer DEFAULT 200, p_after_work_item_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_person uuid;v_items jsonb;v_unknown bigint;
begin
  v_person:=atlas.pilot_or_legacy_work_operation_actor_internal_v1(
    p_organization_id,p_ledger_id,'work.read',false);
  if p_limit is null or p_limit<1 or p_limit>500 then
    raise exception 'Limit must be 1..500.' using errcode='22023';
  end if;
  select coalesce(jsonb_agg(to_jsonb(x) order by x.work_item_id),'[]'::jsonb)
  into v_items from (
    select w.id as work_item_id,w.organization_id,w.organization_unit_id,
      w.work_state,w.source_object_type,w.source_object_id,
      e.evidence_records as evidence,
      e.has_current_scope as has_current_scope
    from atlas.work_items w
    join lateral (
      select
        coalesce(jsonb_agg(jsonb_build_object(
          'attributionId',r.id,'evidenceKind',r.evidence_kind,
          'attestationSourceRef',r.attestation_source_ref,
          'attestationReason',r.attestation_reason,
          'sourceSchema',r.source_schema,'sourceTable',r.source_table,
          'sourceId',r.source_id,'verifiedAt',r.verified_at,
          'currentSourceProof',case when r.evidence_kind='source_verified'
              then s.is_current else null end,
          'establishedByPersonId',r.established_by_person_id,
          'establishedAt',r.established_at)
        order by r.established_at,r.id),'[]'::jsonb) as evidence_records,
        bool_or(r.evidence_kind in ('owner_attested','participant_attested')
          or (r.evidence_kind='source_verified' and s.is_current))
          as has_current_scope
      from atlas.company_work_native_ledger_relevance r
      cross join lateral (
        select exists (
          select 1 from atlas.company_work_native_ledger_exact_source_v1(
            r.work_item_id,r.ledger_id) p
          where p.source_schema=r.source_schema and p.source_table=r.source_table
            and p.source_id=r.source_id
        ) as is_current
      ) s
      where r.work_item_id=w.id and r.organization_id=w.organization_id
        and r.ledger_id=p_ledger_id and r.attribution_state='active'
    ) e on jsonb_array_length(e.evidence_records)>0
    where w.organization_id=p_organization_id
      and (p_after_work_item_id is null or w.id>p_after_work_item_id)
    order by w.id limit p_limit
  ) x;
  select count(*) into v_unknown
  from atlas.work_items w
  where w.organization_id=p_organization_id
    and not exists (
      select 1 from atlas.company_work_native_ledger_relevance r
      where r.work_item_id=w.id and r.attribution_state='active'
        and (r.evidence_kind in ('owner_attested','participant_attested')
          or (r.evidence_kind='source_verified' and exists (
            select 1 from atlas.company_work_native_ledger_exact_source_v1(
              r.work_item_id,r.ledger_id) p
            where p.source_schema=r.source_schema and p.source_table=r.source_table
              and p.source_id=r.source_id
          )))
    );
  return jsonb_build_object(
    'contractVersion','company_work_native_ledger_scope_v1',
    'organizationId',p_organization_id,'ledgerId',p_ledger_id,
    'scopeRule','explicit_attested_or_currently_source_verified',
    'items',v_items,'organizationWithoutCurrentLedgerEvidenceCount',v_unknown,
    'sourceProofRechecked',true,'unlinkedWorkIsUnknown',true,
    'otherLedgerEvidenceDoesNotProveExclusion',true);
end;
$function$;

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
$function$;

CREATE OR REPLACE FUNCTION atlas.native_original_work_comment_actor_v1(p_organization_id uuid, p_ledger_id uuid, p_work_item_id uuid, p_write boolean)
 RETURNS uuid
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_person uuid;
  v_access jsonb;
  v_work atlas.work_items%rowtype;
  v_root boolean := false;
  v_person_work boolean := false;
BEGIN
  IF auth.uid() IS NULL OR p_organization_id IS NULL
     OR p_ledger_id IS NULL OR p_work_item_id IS NULL THEN
    RAISE EXCEPTION 'Signed exact original Work required' USING ERRCODE='42501';
  END IF;
  v_access := atlas.reality_access_self_api_v1();
  IF v_access->>'state' IS DISTINCT FROM 'ready'
     OR v_access->>'authenticated' IS DISTINCT FROM 'true' THEN
    RAISE EXCEPTION 'Current signed Personal Atlas required' USING ERRCODE='42501';
  END IF;
  v_person := atlas.current_person_id_v1();
  IF v_person IS NULL THEN
    RAISE EXCEPTION 'Current canonical Person required' USING ERRCODE='42501';
  END IF;
  SELECT * INTO v_work FROM atlas.work_items w
  WHERE w.id=p_work_item_id AND w.organization_id=p_organization_id;
  IF v_work.id IS NULL OR v_work.household_id IS NOT NULL
     OR v_work.work_state NOT IN ('open','completed')
     OR (p_write AND v_work.work_state<>'open') THEN
    RAISE EXCEPTION 'Active source Work unavailable' USING ERRCODE='42501';
  END IF;
  -- Work may be displayed in several notebooks, but only one exact native
  -- Ledger source may admit THIS request; avoid a title/date-derived guess.
  IF NOT EXISTS (
    SELECT 1 FROM atlas.company_work_native_ledger_relevance r
    WHERE r.organization_id=p_organization_id
      AND r.ledger_id=p_ledger_id AND r.work_item_id=p_work_item_id
      AND r.attribution_state='active'
      AND (
        r.evidence_kind IN ('owner_attested','participant_attested')
        OR (r.evidence_kind='source_verified' AND EXISTS (
          SELECT 1 FROM atlas.company_work_native_ledger_exact_source_v1(
            r.work_item_id,r.ledger_id
          ) e
          WHERE e.source_schema=r.source_schema
            AND e.source_table=r.source_table AND e.source_id=r.source_id
        ))
      )
  ) THEN
    RAISE EXCEPTION 'Source-bound Ledger Work required' USING ERRCODE='42501';
  END IF;

  IF atlas.is_institutional_pilot_routing_internal_v1(p_organization_id,p_ledger_id) THEN
    PERFORM atlas.existing_person_claim_signed_actor_v1();
  END IF;
  BEGIN
    v_root := coalesce(atlas.pilot_or_legacy_work_operation_actor_internal_v1(
      p_organization_id,p_ledger_id,CASE WHEN p_write THEN 'work.comment.write' ELSE 'work.comment.read' END,p_write
    ) = v_person,false);
  EXCEPTION WHEN SQLSTATE '42501' THEN
    v_root := false;
  END;
  IF v_root IS TRUE AND atlas.is_institutional_pilot_routing_internal_v1(p_organization_id,p_ledger_id)
  AND (v_work.metadata->>'sourceContract' IS DISTINCT FROM 'today_native_ledger_work_v1'
  OR v_work.metadata->>'taskClassification' IS DISTINCT FROM 'ordinary'
  OR EXISTS(SELECT 1 FROM atlas.work_item_context_links l WHERE l.work_item_id=v_work.id))
  THEN RAISE EXCEPTION 'Only ordinary pilot original Work is admitted' USING ERRCODE='42501'; END IF;
  IF v_root IS NOT TRUE THEN
    IF atlas.person_has_native_ledger_connection_v1(
      p_organization_id,p_ledger_id,v_person
    ) IS NOT TRUE OR atlas.person_original_work_identity_disclosed_self_v1(
      p_organization_id,p_ledger_id,p_work_item_id,v_person
    ) IS NOT TRUE THEN
      RAISE EXCEPTION 'Work identity not disclosed to current Person'
        USING ERRCODE='42501';
    END IF;
    -- A Work-linked Event's identity must independently be disclosed.
    -- A Work assignment alone does not disclose an unrelated Event.
    IF EXISTS (
      SELECT 1 FROM atlas.work_item_context_links c
      WHERE c.organization_id=p_organization_id
        AND c.work_item_id=p_work_item_id
        AND c.subject_domain='temporal' AND c.subject_kind='occurrence'
        AND atlas.has_current_subject_disclosure_v1(
          p_ledger_id,v_person,'event','occurrence',c.subject_id,'identity'
        ) IS DISTINCT FROM TRUE
    ) THEN
      RAISE EXCEPTION 'Event identity not disclosed to current Person'
        USING ERRCODE='42501';
    END IF;
    -- Other subject-context families are not classified for comment-body
    -- disclosure in this v1. Deny instead of extrapolating from a Work title.
    IF EXISTS (
      SELECT 1 FROM atlas.work_item_context_links c
      WHERE c.organization_id=p_organization_id
        AND c.work_item_id=p_work_item_id
        AND NOT (
          (c.subject_domain='spatial' AND c.subject_kind='growing_object')
          OR (c.subject_domain='temporal' AND c.subject_kind='occurrence')
        )
    ) THEN
      RAISE EXCEPTION 'Additional subject disclosure still held'
        USING ERRCODE='42501';
    END IF;
    SELECT EXISTS (
      SELECT 1 FROM atlas.work_allocations a
      WHERE a.organization_id=p_organization_id
        AND a.work_item_id=p_work_item_id
        AND a.allocation_role='responsible'
        AND a.assignee_canonical_person_id=v_person
        AND a.assignee_membership_id IS NULL
        AND a.establishment_basis->>'nativeLedgerId'=p_ledger_id::text
        AND a.establishment_basis_kind IN (
          'person_connection_receiver_uptake',
          'delegated_under_standing_scope',
          'ledger_connection_direct_assignment',
          'original_subject_direct_assignment_v1'
        )
        AND (a.state='active'
          OR (NOT p_write AND a.state='completed'
              AND v_work.work_state='completed'))
    ) INTO v_person_work;
    -- Current canonical allocated participation, never an employee requirement.
    IF NOT v_person_work THEN
      SELECT EXISTS(
        SELECT 1 FROM atlas.work_allocations a
        JOIN atlas.work_allocations primary_carrier ON primary_carrier.id::text=a.establishment_basis->>'primaryAllocationId'
          AND primary_carrier.organization_id=a.organization_id AND primary_carrier.work_item_id=a.work_item_id
          AND primary_carrier.state='active' AND primary_carrier.allocation_role='responsible'
          AND primary_carrier.assignee_membership_id IS NULL
          AND primary_carrier.establishment_basis->>'nativeLedgerId'=p_ledger_id::text
        WHERE a.organization_id=p_organization_id AND a.work_item_id=p_work_item_id
          AND a.state='active' AND a.allocation_role='participant'
          AND a.assignee_canonical_person_id=v_person AND a.assignee_membership_id IS NULL
          AND a.establishment_basis_kind IN ('native_person_self_participation_v1','native_person_direct_participation_v1')
          AND a.establishment_basis->>'nativeLedgerId'=p_ledger_id::text
          AND primary_carrier.assignee_canonical_person_id<>v_person
          AND atlas.person_has_native_ledger_connection_v1(p_organization_id,p_ledger_id,primary_carrier.assignee_canonical_person_id)
      ) INTO v_person_work;
    END IF;
    -- Historical membership or receiver-acceptance rows confer no new comment access.
    IF NOT v_person_work THEN
      RAISE EXCEPTION 'Exact Work responsibility or accepted participation required'
        USING ERRCODE='42501';
    END IF;
  END IF;
  RETURN v_person;
END
$function$;

CREATE OR REPLACE FUNCTION atlas.owner_create_native_ledger_today_work_self_api_v1(p_organization_id uuid, p_ledger_id uuid, p_scope_id uuid, p_sentence text, p_execution_date date, p_due_date date, p_source_action_id text, p_atlas_verification boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_owner uuid;
  v_owner_membership uuid;
  v_scope atlas.company_work_standing_assignment_scopes%rowtype;
  v_work atlas.work_items%rowtype;
  v_plan atlas.work_execution_plans%rowtype;
  v_allocation jsonb;
  v_key text;
  v_title text:=nullif(btrim(coalesce(p_sentence,'')),'');
  v_action text:=nullif(btrim(coalesce(p_source_action_id,'')),'');
  v_class text:=case when p_atlas_verification then 'atlas_verification'
                     else 'ordinary' end;
  v_new boolean:=false;
begin
  if auth.uid() is null or p_organization_id is null or p_ledger_id is null
    or p_scope_id is null or v_title is null or length(v_title)>500
    or p_execution_date is null or v_action is null
    or length(v_action)>128 or p_atlas_verification is null
    or (p_due_date is not null and p_execution_date>p_due_date) then
    raise exception 'Exact task sentence, Ledger, accepted recipient scope and valid dates required.'
      using errcode='22023';
  end if;
  v_owner:=atlas.pilot_or_legacy_work_operation_actor_internal_v1(
    p_organization_id,p_ledger_id,'work.create',true);
  IF atlas.is_institutional_pilot_routing_internal_v1(p_organization_id,p_ledger_id) THEN
    PERFORM atlas.pilot_or_legacy_work_operation_actor_internal_v1(p_organization_id,p_ledger_id,'work.assign',true);
    v_owner_membership:=NULL;
    IF p_atlas_verification THEN RAISE EXCEPTION 'Pilot verification Work not admitted' USING ERRCODE='42501'; END IF;
  ELSE
  v_owner_membership:=atlas.current_effective_organization_membership_v1(
    p_organization_id);
  if not exists (
    select 1 from atlas.organization_memberships m
    where m.id=v_owner_membership and m.organization_id=p_organization_id
      and m.person_id=v_owner and m.role='owner' and m.active
  ) then
    raise exception 'Current authenticated owner authority required.' using errcode='42501';
  end if;
  END IF;
  select * into v_scope from atlas.company_work_standing_assignment_scopes
    where id=p_scope_id for share;
  if v_scope.id is null or v_scope.organization_id<>p_organization_id
    or v_scope.ledger_id<>p_ledger_id
    or v_scope.proposed_by_person_id is distinct from v_owner
    or v_scope.worker_membership_id is not null
    or v_scope.scope_state<>'active' or v_scope.accepted_at is null
    or v_scope.accepted_by_person_id is distinct from v_scope.worker_person_id
    or (v_scope.valid_until is not null and v_scope.valid_until<=now())
    or v_scope.coverage_mode not in ('ledger_all_work','operation_class')
    or not atlas.person_has_native_ledger_connection_v1(
      p_organization_id,p_ledger_id,v_scope.worker_person_id) then
    raise exception 'Existing accepted exact Person/Ledger standing responsibility required.'
      using errcode='23514';
  end if;
  if not exists (
    select 1 from atlas.work_result_contract_policies policy
      where policy.contract_key='ordinary_company_work_worker_attestation_v1'
        and policy.active and policy.source_domain='organization'
        and policy.acceptance_mode='worker_attestation'
  ) then
    raise exception 'Ordinary Person result contract unavailable.' using errcode='23514';
  end if;
  v_key:='today-person-work:'||auth.uid()::text||':'||md5(v_action);
  perform pg_advisory_xact_lock(hashtextextended(
      'atlas.today.person.work:'||p_organization_id::text||':'||v_key,0));
  select * into v_work from atlas.work_items
    where organization_id=p_organization_id and stable_key=v_key for update;
  if v_work.id is not null then
    if v_work.title is distinct from v_title
      or v_work.work_state<>'open'
      or v_work.metadata->>'sourceActionId' is distinct from v_action
      or v_work.metadata->>'sourceScopeId' is distinct from p_scope_id::text
      or v_work.metadata->>'taskClassification' is distinct from v_class
      or not exists (
        select 1 from atlas.work_execution_plans p
          where p.work_item_id=v_work.id and p.plan_state='active'
          and p.planned_service_date=p_execution_date)
      or coalesce((select t.due_on_date from atlas.work_time_contracts t
          where t.work_item_id=v_work.id and t.contract_state='active'
          order by t.created_at desc limit 1),'0001-01-01'::date)
          is distinct from coalesce(p_due_date,'0001-01-01'::date) then
      raise exception 'Source action already belongs to a different Work request.'
        using errcode='23505';
    end if;
  else
    insert into atlas.work_items(
      organization_id,organization_unit_id,operation_class,
      title,work_state,source_object_type,source_object_id,
      created_by_user_id,stable_key,metadata)
    values (
      p_organization_id,
      case when v_scope.coverage_mode='operation_class'
        then v_scope.organization_unit_id else null end,
      case when v_scope.coverage_mode='operation_class'
        then v_scope.covered_operation_class else null end,
      v_title,'open',null,null,auth.uid(),v_key,
      jsonb_build_object(
        'sourceContract','today_native_ledger_work_v1',
        'sourceSurface','personal_notebook_daily_log',
        'sourceActionId',v_action,
        'sourceScopeId',p_scope_id,'taskClassification',v_class,
        'createdByPersonId',v_owner,'custody','institutional'))
    returning * into v_work;
    v_new:=true;

    insert into atlas.company_work_native_ledger_relevance(
      organization_id,work_item_id,ledger_id,evidence_kind,
      attestation_source_ref,attestation_reason,established_by_person_id)
    values (p_organization_id,v_work.id,p_ledger_id,'owner_attested',
      'atlas.work_items:'||v_work.id::text,
      'Owner-authored task on Today in the specified native Ledger.',v_owner);

    insert into atlas.company_work_result_contract_bindings_v1(
      organization_id,ledger_id,work_item_id,actor_person_id,
      actor_membership_id,contract_key,reason)
    values (p_organization_id,p_ledger_id,v_work.id,v_owner,v_owner_membership,
      'ordinary_company_work_worker_attestation_v1',
      'Owner issued ordinary notebook Work under an accepted Person responsibility.');
    update atlas.work_items set
      result_contract_key='ordinary_company_work_worker_attestation_v1'
    where id=v_work.id;

    v_allocation:=atlas.assign_native_ledger_company_work_under_scope_owner_self_api_v1(
      v_work.id,p_scope_id,
      'Owner gave exact Ledger Work through Today under a previously accepted standing responsibility.');
    if v_allocation->>'state'<>'assigned'
      or v_allocation->>'workItemId' is distinct from v_work.id::text then
      raise exception 'Canonical direct assignment was not confirmed.' using errcode='23514';
    end if;

    if p_due_date is not null then
      insert into atlas.work_time_contracts(
        organization_id,work_item_id,due_on_date,source_kind,metadata)
      values (p_organization_id,v_work.id,p_due_date,
        'owner_authored_date_only_deadline',
        jsonb_build_object('source','today_native_ledger_work_v1',
          'separateFromExecutionDate',true));
    end if;

    v_plan:=atlas.native_company_work_plan_transition_internal_v1(v_work.id,(v_allocation->>'allocationId')::uuid,NULL,p_execution_date,v_owner,v_owner_membership,
      'Owner explicitly placed assigned connected Person Work on this date.',
      'Explicit Person Day placement from Today.',
      jsonb_build_object('source','today_native_ledger_work_v1','personDayNotEmployeeWorkerDay',true),
      '{}'::jsonb,jsonb_build_object('source','today_native_ledger_work_v1'));

  end if;
  if v_plan.id is null then
    select * into v_plan from atlas.work_execution_plans
      where work_item_id=v_work.id and plan_state='active';
  end if;
  return jsonb_build_object(
    'ok',true,'contractVersion','today_native_ledger_work_v1',
    'workItemId',v_work.id,'ledgerId',p_ledger_id,
    'organizationId',p_organization_id,'responsiblePersonId',v_scope.worker_person_id,
    'scopeId',p_scope_id,'planId',v_plan.id,
    'executionDate',v_plan.planned_service_date,'dueDate',p_due_date,
    'taskClassification',v_class,'createdNow',v_new,
    'individualAcceptanceRequired',false,
    'personDayPlacementEstablished',true,'employeeWorkerDayCredentialCreated',false,
    'workerReadProven',false,'completionProven',false);
end
$function$;

CREATE OR REPLACE FUNCTION atlas.propose_native_ledger_standing_scope_owner_self_api_v1(p_organization_id uuid, p_ledger_id uuid, p_worker_person_id uuid, p_organization_unit_id uuid, p_coverage_mode text, p_operation_class text, p_terms text, p_valid_until timestamp with time zone DEFAULT NULL::timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
 v_owner uuid;
 v_owner_membership uuid;
 v_scope atlas.company_work_standing_assignment_scopes%ROWTYPE;
 v_terms text:=nullif(btrim(coalesce(p_terms,'')),'');
 v_class text:=nullif(btrim(coalesce(p_operation_class,'')),'');
 v_mode text:=lower(btrim(coalesce(p_coverage_mode,'')));
BEGIN
 IF auth.uid() IS NULL OR p_worker_person_id IS NULL OR
    (v_mode IS NULL OR v_mode NOT IN ('operation_class','ledger_all_work')) OR
    (v_mode='operation_class' AND (p_organization_unit_id IS NULL OR
       v_class IS NULL OR length(v_class) NOT BETWEEN 2 AND 120)) OR
    (v_mode='ledger_all_work' AND (p_organization_unit_id IS NOT NULL OR v_class IS NOT NULL)) OR
    v_terms IS NULL OR
    length(v_terms) NOT BETWEEN 30 AND 3000 OR
    (p_valid_until IS NOT NULL AND p_valid_until<=now()) THEN
   RAISE EXCEPTION 'A canonical Person, operating unit, bounded terms and valid expiry are required'
      USING ERRCODE='22023';
 END IF;
 v_owner:=atlas.pilot_or_legacy_work_operation_actor_internal_v1(p_organization_id,p_ledger_id,'work.standing.propose',true);
 IF v_owner=p_worker_person_id THEN
   RAISE EXCEPTION 'Owner self-work uses a separate authorized path' USING ERRCODE='23514';
 END IF;
 -- company_work_native_ledger_owner_self_v1 already enforces actual
 -- signed Principal and root-governing authority over the exact Ledger.
 -- No Organization Membership or employment category can add authority.
 v_owner_membership:=NULL;
 IF NOT atlas.person_has_native_ledger_connection_v1(
     p_organization_id,p_ledger_id,p_worker_person_id) THEN
   RAISE EXCEPTION 'Active exact native Ledger Person connection required' USING ERRCODE='23514';
 END IF;
 IF v_mode='operation_class' AND NOT EXISTS(SELECT 1 FROM atlas.organization_units u
     WHERE u.id=p_organization_unit_id AND u.organization_id=p_organization_id
       AND u.status='active') THEN
   RAISE EXCEPTION 'Active exact organization unit required' USING ERRCODE='23514';
 END IF;
 -- One recorded operation class, not unrelated Work in the same unit.
 IF v_mode='operation_class' AND NOT EXISTS(SELECT 1 FROM atlas.work_items work
   WHERE work.organization_id=p_organization_id
     AND work.organization_unit_id=p_organization_unit_id
     AND work.operation_class=v_class) THEN
   RAISE EXCEPTION 'Standing responsibility class must exist in this operating unit'
     USING ERRCODE='23514';
 END IF;
 IF EXISTS(SELECT 1 FROM atlas.company_work_standing_assignment_scopes s
     WHERE s.organization_id=p_organization_id AND s.ledger_id=p_ledger_id
       AND s.worker_person_id=p_worker_person_id
       AND s.organization_unit_id IS NOT DISTINCT FROM p_organization_unit_id
       AND s.covered_operation_class IS NOT DISTINCT FROM v_class
       AND s.coverage_mode=v_mode
       AND s.scope_state IN ('proposed','active')
       AND (s.valid_until IS NULL OR s.valid_until>now())) THEN
   RAISE EXCEPTION 'A standing scope already exists for this exact Person and unit'
       USING ERRCODE='23505';
 END IF;
 INSERT INTO atlas.company_work_standing_assignment_scopes(
   organization_id,ledger_id,worker_membership_id,worker_person_id,
   position_id,position_appointment_id,organization_unit_id,
   covered_operation_class,coverage_mode,proposed_by_person_id,proposed_by_membership_id,proposal_terms,valid_until
 ) VALUES (
   p_organization_id,p_ledger_id,NULL,p_worker_person_id,
   NULL,NULL,p_organization_unit_id,
   v_class,v_mode,v_owner,v_owner_membership,v_terms,p_valid_until
 ) RETURNING * INTO v_scope;
 RETURN jsonb_build_object(
   'ok',true,'contractVersion','native_ledger_standing_scope_v1',
   'scopeId',v_scope.id,'state','proposed','organizationId',p_organization_id,
   'ledgerId',p_ledger_id,'workerPersonId',p_worker_person_id,
   'organizationUnitId',p_organization_unit_id,'operationClass',v_class,
   'coverageMode',v_mode,
   'workerConsentRecorded',false,'workAssigned',false,'employeeSeatRequired',false);
END
$function$;

CREATE OR REPLACE FUNCTION atlas.report_connected_person_company_work_internal_v1(p_work_item_id uuid, p_result_kind text, p_idempotency_key text, p_payload jsonb, p_mode text, p_owner_ledger_id uuid, p_witness_evidence text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_uid uuid:=auth.uid();
  v_actor uuid:=atlas.current_person_id_v1();
  v_kind text:=lower(btrim(coalesce(p_result_kind,'')));
  v_mode text:=lower(btrim(coalesce(p_mode,'')));
  v_key text:=nullif(btrim(coalesce(p_idempotency_key,'')),'');
  v_evidence text:=nullif(btrim(coalesce(p_witness_evidence,'')),'');
  v_work atlas.work_items%rowtype;
  v_allocation atlas.work_allocations%rowtype;
  v_existing atlas.work_execution_results%rowtype;
  v_result atlas.work_execution_results%rowtype;
  v_acceptance atlas.work_result_acceptances%rowtype;
  v_reporter_ipr uuid;
  v_performed date; v_timezone text;
begin
  if v_uid is null or v_actor is null then
    raise exception 'Signed-in canonical reporting Person required' using errcode='42501';
  end if;
  if p_work_item_id is null or v_kind not in ('completed','partial','blocked','unable')
    or v_mode not in ('own_work','owner_witness')
    or v_key is null or length(v_key)>160
    or p_payload is null or jsonb_typeof(p_payload)<>'object' then
    raise exception 'Exact Work, result, mode, idempotency and object payload required'
      using errcode='22023';
  end if;
  -- Only a completed own-work Result can explicitly attest its performed day.
  if p_payload ? 'performedOnCivilDate' or p_payload ? 'performedOnTimezone' then
    v_timezone:=p_payload->>'performedOnTimezone';
    if v_mode<>'own_work' or v_kind<>'completed'
       or coalesce(p_payload->>'performedOnCivilDate','') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
       or v_timezone is null
       or not exists(select 1 from pg_catalog.pg_timezone_names tz where tz.name=v_timezone)
    then raise exception 'Explicit own completion day and timezone required' using errcode='22023';end if;
    begin
      v_performed:=(p_payload->>'performedOnCivilDate')::date;
    exception when datetime_field_overflow or invalid_datetime_format then
      raise exception 'Invalid performed-on day' using errcode='22023';
    end;
    if v_performed>(now() at time zone v_timezone)::date
    then raise exception 'Actual completion cannot be a future day' using errcode='22023';end if;
  end if;
  perform pg_advisory_xact_lock(hashtextextended(
    'atlas.company_work.responsibility:'||p_work_item_id,0));
  select * into v_work from atlas.work_items
    where id=p_work_item_id for update;
  if v_work.id is null then raise exception 'Company Work not found' using errcode='P0002'; end if;
  select * into v_allocation from atlas.work_allocations a
    where a.work_item_id=v_work.id and a.organization_id=v_work.organization_id
      and a.allocation_role='responsible'
      and a.establishment_basis_kind in ('person_connection_receiver_uptake','delegated_under_standing_scope','ledger_connection_direct_assignment','original_subject_direct_assignment_v1')
      and a.state in ('active','completed')
    order by a.allocated_at desc limit 1;
  if v_allocation.id is null then
    raise exception 'Exact Person-native responsible allocation not found' using errcode='23514';
  end if;
  if atlas.is_institutional_pilot_routing_internal_v1(v_work.organization_id,(v_allocation.establishment_basis->>'nativeLedgerId')::uuid) then
    perform atlas.existing_person_claim_signed_actor_v1();
    if v_mode<>'own_work' then raise exception 'Pilot owner witness not admitted' using errcode='42501'; end if;
  end if;
  if v_mode='own_work' then
    if v_allocation.assignee_canonical_person_id<>v_actor then
      raise exception 'Only actual responsible Person can make own-work report' using errcode='42501';
    end if;

    if not atlas.person_original_work_identity_disclosed_self_v1(v_work.organization_id,(v_allocation.establishment_basis->>'nativeLedgerId')::uuid,v_work.id,v_actor)
    then raise exception 'Undisclosed original Work Subject unavailable' using errcode='42501';end if;
  else
    if v_evidence is null or length(v_evidence) not between 16 and 2000
      or (v_allocation.establishment_basis->>'nativeLedgerId') is distinct from
        p_owner_ledger_id::text
      or atlas.company_work_native_ledger_owner_self_v1(
        v_work.organization_id,p_owner_ledger_id)<>v_actor then
      raise exception 'Owner report requires exact Ledger and detailed external evidence'
        using errcode='42501';
    end if;
  end if;
  select * into v_existing from atlas.work_execution_results r
    where r.organization_id=v_work.organization_id and r.idempotency_key=v_key;
  if v_existing.id is not null then
    if v_existing.work_item_id<>v_work.id or v_existing.result_kind<>v_kind
      or v_existing.responsible_allocation_id<>v_allocation.id
      or v_existing.metadata->>'reportMode' is distinct from v_mode
      or v_existing.metadata->>'authenticatedReporterPersonId'
           is distinct from v_actor::text
      or (v_mode='owner_witness' and
          v_existing.payload->>'ownerWitnessEvidence' is distinct from v_evidence)
      or (v_mode='own_work' and
          (v_existing.payload-'claimedPerformerPersonId'-'ownerWitnessEvidence')
            is distinct from p_payload) then
      raise exception 'Result idempotency collision' using errcode='23505';
    end if;
    return jsonb_build_object('ok',true,'idempotent',true,
      'resultId',v_existing.id,'workItemId',v_work.id,
      'workState',v_work.work_state);
  end if;
  if v_work.work_state<>'open' or v_allocation.state<>'active' then
    raise exception 'Terminal Work cannot receive another result' using errcode='23514';
  end if;
  if v_work.result_contract_key<>'ordinary_company_work_worker_attestation_v1'
    or not exists(select 1 from atlas.work_result_contract_policies p
      where p.contract_key=v_work.result_contract_key and p.active
        and p.acceptance_mode='worker_attestation'
        and p.source_domain='organization') then
    raise exception 'Source-specific Work requires its authorized result channel'
      using errcode='23514';
  end if;
  select ipr.id into v_reporter_ipr
    from atlas.institutional_person_records ipr
    where ipr.organization_id=v_work.organization_id
      and ipr.person_id=v_actor and ipr.status='active'
    order by ipr.created_at limit 1;
  insert into atlas.work_execution_results(
    organization_id,work_item_id,responsible_allocation_id,
    reported_by_user_id,reported_by_organization_membership_id,
    reported_by_institutional_person_record_id,
    result_kind,result_contract_key,idempotency_key,payload,metadata
  ) values(
    v_work.organization_id,v_work.id,v_allocation.id,
    v_uid,null,v_reporter_ipr,
    v_kind,v_work.result_contract_key,v_key,
    p_payload||jsonb_strip_nulls(jsonb_build_object(
      'claimedPerformerPersonId',v_allocation.assignee_canonical_person_id,
      'ownerWitnessEvidence',case when v_mode='owner_witness'
        then v_evidence else null end)),
    jsonb_build_object('source','report_connected_person_company_work_internal_v1',
      'reportMode',v_mode,'authenticatedReporterPersonId',v_actor,
      'canonicalResponsiblePersonId',v_allocation.assignee_canonical_person_id,
      'performanceIsWitnessedClaim',v_mode='owner_witness',
      'employeeSeatRequired',false)
    ||case when v_performed is not null then jsonb_build_object(
       'performedOnCivilDate',v_performed,'performedOnTimezone',v_timezone,
       'performedOnBasis','signed_responsible_person_attestation') else '{}'::jsonb end
  ) returning * into v_result;
  if v_kind='completed' then
    insert into atlas.work_result_acceptances(
      organization_id,work_item_id,execution_result_id,
      decision,acceptance_kind,accepted_by_domain,evidence,metadata
    ) values (
      v_work.organization_id,v_work.id,v_result.id,'accepted',
      case when v_mode='own_work' then 'self_responsible_person_attestation'
        else 'owner_witnessed_person_result' end,
      'organization',
      jsonb_strip_nulls(jsonb_build_object(
        'responsibleAllocationId',v_allocation.id,
        'canonicalResponsiblePersonId',v_allocation.assignee_canonical_person_id,
        'authenticatedReporterPersonId',v_actor,
        'ownerWitnessEvidence',case when v_mode='owner_witness'
          then v_evidence else null end)),
      jsonb_build_object('source','report_connected_person_company_work_internal_v1',
        'reportMode',v_mode,'notAnEmployeeWorkerDayReport',true)
    ) returning * into v_acceptance;
    update atlas.work_items
      set work_state='completed',completed_at=coalesce(completed_at,now()),
        updated_at=now()
      where id=v_work.id and work_state='open';
    update atlas.work_allocations
      set state='completed',completed_at=coalesce(completed_at,now()),
        updated_at=now()
      where id=v_allocation.id and state='active';
  end if;
  return jsonb_build_object('ok',true,'idempotent',false,
    'contractVersion','connected_person_company_work_result_v1',
    'workItemId',v_work.id,'resultId',v_result.id,
    'resultKind',v_kind,'workState',
      case when v_kind='completed' then 'completed' else 'open' end,
    'acceptanceDecision',v_acceptance.decision,
    'reportMode',v_mode,'responsiblePersonId',
      v_allocation.assignee_canonical_person_id,
    'reporterPersonId',v_actor,'sourceHistoryPreserved',true);
end
$function$;

CREATE OR REPLACE FUNCTION atlas.respond_native_ledger_standing_scope_self_api_v1(p_scope_id uuid, p_decision text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
 v_self uuid:=atlas.current_person_id_v1();
 v_scope atlas.company_work_standing_assignment_scopes%ROWTYPE;
 v_decision text:=lower(btrim(coalesce(p_decision,'')));
BEGIN
 IF auth.uid() IS NULL OR v_self IS NULL OR p_scope_id IS NULL OR
    v_decision NOT IN ('accept','decline') THEN
   RAISE EXCEPTION 'Signed-in Person and exact decision required' USING ERRCODE='42501';
 END IF;
 SELECT * INTO v_scope FROM atlas.company_work_standing_assignment_scopes
    WHERE id=p_scope_id FOR UPDATE;
 IF v_scope.id IS NOT NULL AND atlas.is_institutional_pilot_routing_internal_v1(v_scope.organization_id,v_scope.ledger_id) THEN
  PERFORM atlas.existing_person_claim_signed_actor_v1();
  IF v_scope.worker_person_id IS DISTINCT FROM v_self OR v_scope.worker_membership_id IS NOT NULL
  OR NOT atlas.person_has_native_ledger_connection_v1(v_scope.organization_id,v_scope.ledger_id,v_self)
  OR (v_scope.valid_until IS NOT NULL AND v_scope.valid_until<=now())
  OR NOT atlas.pilot_standing_issuer_current_internal_v1(v_scope.organization_id,v_scope.ledger_id,v_scope.proposed_by_person_id,true)
  THEN RAISE EXCEPTION 'Pilot standing proposal unavailable' USING ERRCODE='42501'; END IF;
  IF (v_scope.scope_state='active' AND v_decision='accept' AND v_scope.accepted_by_person_id=v_self)
  OR (v_scope.scope_state='declined' AND v_decision='decline') THEN
   RETURN jsonb_build_object('ok',true,'contractVersion','native_ledger_standing_scope_v1','scopeId',v_scope.id,'state',v_scope.scope_state,'idempotent',true,'assignmentCreated',false);
  END IF;
 END IF;
 IF v_scope.id IS NULL OR v_scope.worker_person_id IS DISTINCT FROM v_self OR
    v_scope.scope_state<>'proposed' OR v_scope.worker_membership_id IS NOT NULL THEN
   RAISE EXCEPTION 'No available native Person standing proposal' USING ERRCODE='42501';
 END IF;
 IF v_decision='decline' THEN
   UPDATE atlas.company_work_standing_assignment_scopes
     SET scope_state='declined',declined_at=now()
     WHERE id=v_scope.id;
   RETURN jsonb_build_object('ok',true,'contractVersion','native_ledger_standing_scope_v1',
     'scopeId',v_scope.id,'state','declined','assignmentCreated',false);
 END IF;
 IF (v_scope.valid_until IS NOT NULL AND v_scope.valid_until<=now()) OR
    NOT atlas.person_has_native_ledger_connection_v1(
      v_scope.organization_id,v_scope.ledger_id,v_self) THEN
   RAISE EXCEPTION 'Original Ledger connection or proposal is no longer effective'
     USING ERRCODE='23514';
 END IF;
 UPDATE atlas.company_work_standing_assignment_scopes SET
   scope_state='active',accepted_at=now(),accepted_by_person_id=v_self
   WHERE id=v_scope.id;
 RETURN jsonb_build_object('ok',true,'contractVersion','native_ledger_standing_scope_v1',
   'scopeId',v_scope.id,'state','active','personConsentRecorded',true,
   'assignmentCreated',false,'employeeSeatRequired',false);
END
$function$;

DO $original_disclosure$
BEGIN
 IF (SELECT md5(p.prosrc) FROM pg_proc p WHERE p.oid=to_regprocedure('atlas.person_original_work_identity_disclosed_self_v1(uuid,uuid,uuid,uuid)')) IS DISTINCT FROM 'b53a4c39d5af2c2c55661588bb7af682'
 THEN RAISE EXCEPTION 'Original Work disclosure source drift' USING ERRCODE='23514'; END IF;
END;
$original_disclosure$;
CREATE OR REPLACE FUNCTION atlas.person_original_work_identity_disclosed_self_v1(p_organization_id uuid, p_ledger_id uuid, p_work_item_id uuid, p_person_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 SELECT coalesce(auth.uid() IS NOT NULL
  AND atlas.current_person_id_v1()=p_person_id
  AND (NOT atlas.is_institutional_pilot_routing_internal_v1(p_organization_id,p_ledger_id) OR atlas.pilot_signed_session_current_internal_v1())
  AND atlas.person_has_native_ledger_connection_v1(p_organization_id,p_ledger_id,p_person_id)
  AND NOT EXISTS(
    SELECT 1 FROM atlas.work_item_context_links l
    WHERE l.organization_id=p_organization_id AND l.work_item_id=p_work_item_id
      AND l.subject_domain='spatial' AND l.subject_kind='growing_object'
      AND (
       NOT atlas.has_current_subject_disclosure_v1(
         p_ledger_id,p_person_id,l.subject_domain,l.subject_kind,l.subject_id,'identity')
       OR NOT atlas.has_current_subject_disclosure_v1(
         p_ledger_id,p_person_id,l.subject_domain,l.subject_kind,l.subject_id,'condition')
      )
  ),false);
$function$;

-- SOURCE connection operations; commit 8cec9c4389b2063eb1b8f3b4ae5c28178a34f15c; candidates/shared_atlas_pilot_operational_authority_v1/existing_connection_operations.sql; blob 5e956546ff657ff486dfe33fbe38c3a3aada4afb
-- Exact held connection source with narrow pilot branches.
CREATE OR REPLACE FUNCTION atlas.native_ledger_connection_proposer_current_internal_v1(
 p_org uuid,p_ledger uuid,p_person uuid,p_principal uuid,p_auth uuid
) RETURNS boolean LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=''
AS $fn$
DECLARE v_primary uuid;
BEGIN
 PERFORM 1 FROM auth.users u JOIN reality.auth_person_bindings b ON b.auth_user_id=u.id
 JOIN reality.entities e ON e.id=b.person_entity_id
 JOIN atlas.principals p ON p.person_id=e.id
 WHERE u.id=p_auth AND u.deleted_at IS NULL AND u.email_confirmed_at IS NOT NULL
 AND NOT coalesce(u.is_anonymous,false) AND (u.banned_until IS NULL OR u.banned_until<=now())
 AND b.binding_state='active' AND b.retired_at IS NULL
 AND e.id=p_person AND e.entity_kind='person' AND e.identity_state='canonical'
 AND p.id=p_principal AND p.status='active'
 FOR SHARE OF u,b,e,p;
 IF NOT FOUND THEN RETURN false; END IF;
 PERFORM 1 FROM atlas.ledger_organization_participations lop
 JOIN atlas.ledgers al ON al.id=lop.ledger_id
 JOIN ledger.ledgers nl ON nl.id=al.id
 JOIN atlas.organizations o ON o.id=lop.organization_id
 WHERE lop.organization_id=p_org AND lop.ledger_id=p_ledger
 AND lop.status='active' AND lop.ended_at IS NULL
 AND lop.participation_kind IN ('governing','operating')
 AND al.status='active' AND nl.ledger_state='active' AND nl.retired_at IS NULL AND o.status='active'
 FOR SHARE OF lop,al,nl,o;
 IF NOT FOUND THEN RETURN false; END IF;
 BEGIN
 SELECT lop.ledger_id INTO STRICT v_primary
 FROM atlas.ledger_organization_participations lop JOIN atlas.ledgers al ON al.id=lop.ledger_id
 WHERE lop.organization_id=p_org AND lop.status='active' AND lop.ended_at IS NULL
 AND lop.participation_kind='governing' AND lop.is_compatibility_primary AND al.status='active'
 FOR SHARE OF lop,al;
 EXCEPTION WHEN no_data_found OR too_many_rows THEN RETURN false;
 END;
 PERFORM 1 FROM ledger.seats s WHERE s.ledger_id=p_ledger AND s.person_entity_id=p_person
 AND s.seat_state='active' AND s.ended_at IS NULL FOR SHARE OF s;
 IF NOT FOUND THEN RETURN false; END IF;
 IF atlas.is_institutional_pilot_routing_internal_v1(p_org,p_ledger) THEN
  PERFORM 1 FROM reality.responsibility_relations rr WHERE rr.id=atlas.pilot_operation_relation_internal_v1(p_org,p_ledger,p_person,'ledger.connection.propose') FOR SHARE;
  RETURN FOUND AND atlas.pilot_operation_relation_internal_v1(p_org,p_ledger,p_person,'ledger.connection.propose') IS NOT NULL;
 END IF;
 PERFORM 1 FROM atlas.principal_ledger_authorities a
 WHERE a.principal_id=p_principal AND a.ledger_id=p_ledger
 AND a.authority_kind='root_governing' AND a.status='active' FOR SHARE OF a;
 IF NOT FOUND THEN RETURN false; END IF;
 PERFORM 1 FROM atlas.principal_ledger_authorities a
 WHERE a.principal_id=p_principal AND a.ledger_id=v_primary
 AND a.authority_kind='root_governing' AND a.status='active' FOR SHARE OF a;
 RETURN FOUND;
END;
$fn$;

CREATE OR REPLACE FUNCTION public.propose_native_ledger_person_connection_self_api_v1(
 p_organization_id uuid,p_ledger_id uuid,p_recipient_person_id uuid,
 p_invite_id uuid,p_terms text,p_expires_at timestamptz
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $fn$
DECLARE v_actor uuid; v_principal uuid; v_row atlas.native_ledger_person_connection_invites%ROWTYPE;
BEGIN
 v_actor:=atlas.native_ledger_connection_actor_internal_v1();
 IF atlas.pilot_or_legacy_work_operation_actor_internal_v1(p_organization_id,p_ledger_id,'ledger.connection.propose',true) IS DISTINCT FROM v_actor THEN
   RAISE EXCEPTION 'Connection unavailable' USING ERRCODE='42501';
 END IF;
 v_principal:=atlas.current_principal_id_v1();
 IF p_invite_id IS NULL OR p_recipient_person_id IS NULL OR p_recipient_person_id=v_actor
 OR p_terms IS NULL OR length(btrim(p_terms)) NOT BETWEEN 12 AND 2000
 OR p_expires_at IS NULL OR p_expires_at<=now() OR p_expires_at>now()+interval '30 days' THEN
   RAISE EXCEPTION 'Exact Person, explicit terms and bounded expiry required' USING ERRCODE='22023';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('native_ledger_person_connection:'||p_ledger_id::text||':'||p_recipient_person_id::text,0));
 IF NOT atlas.native_ledger_connection_proposer_current_internal_v1(
    p_organization_id,p_ledger_id,v_actor,v_principal,auth.uid()) THEN
   RAISE EXCEPTION 'Connection unavailable' USING ERRCODE='42501';
 END IF;
 SELECT * INTO v_row FROM atlas.native_ledger_person_connection_invites i WHERE i.id=p_invite_id FOR UPDATE;
 IF FOUND THEN
   IF v_row.organization_id IS DISTINCT FROM p_organization_id OR v_row.ledger_id IS DISTINCT FROM p_ledger_id
   OR v_row.proposer_person_id IS DISTINCT FROM v_actor OR v_row.proposer_auth_user_id IS DISTINCT FROM auth.uid()
   OR v_row.recipient_person_id IS DISTINCT FROM p_recipient_person_id OR v_row.terms IS DISTINCT FROM btrim(p_terms)
   OR v_row.expires_at IS DISTINCT FROM p_expires_at THEN
     RAISE EXCEPTION 'Connection unavailable' USING ERRCODE='42501';
   END IF;
   RETURN jsonb_build_object('ok',true,'contractVersion','native_ledger_person_connection_v1',
     'inviteId',v_row.id,'state',v_row.state,'idempotent',true,'seatCreated',false);
 END IF;
 -- Already established, exact canonical Person only. No directory search,
 -- Auth provisioning, email matching, employment or subscription.
 IF NOT EXISTS(SELECT 1 FROM reality.entities e JOIN atlas.principals p ON p.person_id=e.id
    JOIN reality.auth_person_bindings b ON b.person_entity_id=e.id
    JOIN auth.users u ON u.id=b.auth_user_id
    WHERE e.id=p_recipient_person_id AND e.entity_kind='person' AND e.identity_state='canonical'
    AND p.status='active' AND b.binding_state='active' AND b.retired_at IS NULL
    AND u.deleted_at IS NULL AND u.email_confirmed_at IS NOT NULL AND NOT coalesce(u.is_anonymous,false)
    AND (u.banned_until IS NULL OR u.banned_until<=now()))
 OR EXISTS(SELECT 1 FROM ledger.seats s WHERE s.ledger_id=p_ledger_id AND s.person_entity_id=p_recipient_person_id
   AND s.seat_state IN ('active','paused'))
 OR EXISTS(SELECT 1 FROM atlas.native_ledger_person_connection_invites i
    WHERE i.ledger_id=p_ledger_id AND i.recipient_person_id=p_recipient_person_id AND i.state='pending' AND i.expires_at>now()) THEN
    RAISE EXCEPTION 'Connection unavailable' USING ERRCODE='42501';
 END IF;
 INSERT INTO atlas.native_ledger_person_connection_invites
 (id,organization_id,ledger_id,proposer_person_id,proposer_principal_id,proposer_auth_user_id,recipient_person_id,terms,expires_at)
 VALUES(p_invite_id,p_organization_id,p_ledger_id,v_actor,v_principal,auth.uid(),p_recipient_person_id,btrim(p_terms),p_expires_at);
 RETURN jsonb_build_object('ok',true,'contractVersion','native_ledger_person_connection_v1',
   'inviteId',p_invite_id,'state','pending','idempotent',false,'seatCreated',false);
END;
$fn$;

CREATE OR REPLACE FUNCTION public.withdraw_native_ledger_person_connection_self_api_v1(
 p_invite_id uuid,p_organization_id uuid,p_ledger_id uuid
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $fn$
DECLARE v_actor uuid; v_row atlas.native_ledger_person_connection_invites%ROWTYPE;
BEGIN
 v_actor:=atlas.native_ledger_connection_actor_internal_v1();
 IF atlas.pilot_or_legacy_work_operation_actor_internal_v1(p_organization_id,p_ledger_id,'ledger.connection.withdraw',true) IS DISTINCT FROM v_actor THEN
   RAISE EXCEPTION 'Connection unavailable' USING ERRCODE='42501';
 END IF;
 SELECT * INTO v_row FROM atlas.native_ledger_person_connection_invites i
 WHERE i.id=p_invite_id AND i.organization_id=p_organization_id AND i.ledger_id=p_ledger_id
 AND i.proposer_person_id=v_actor FOR UPDATE;
 IF NOT FOUND OR v_row.state NOT IN ('pending','withdrawn') THEN
   RAISE EXCEPTION 'Connection unavailable' USING ERRCODE='42501';
 END IF;
 IF v_row.state='pending' THEN
   UPDATE atlas.native_ledger_person_connection_invites SET state='withdrawn',decided_by_person_id=v_actor,
      decided_by_auth_user_id=auth.uid(),decided_at=now() WHERE id=v_row.id;
 END IF;
 RETURN jsonb_build_object('ok',true,'contractVersion','native_ledger_person_connection_v1',
 'inviteId',p_invite_id,'state','withdrawn','seatCreated',false);
END;
$fn$;

-- SOURCE pilot operations; commit 8cec9c4389b2063eb1b8f3b4ae5c28178a34f15c; candidates/shared_atlas_pilot_operational_authority_v1/pilot_operations.sql; blob 7a023c2b409d6bdfe06e5c01729cad036ea00de4
-- HELD: only exact pilot operations, no root membership or employee grant.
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

-- SOURCE allocation guard; commit 40dd5eb4d0779d4dd735354cd669841291fb56e5; candidates/shared_atlas_pilot_operational_authority_v1/allocation_guard_current_schema.sql; blob 6301c03b9358d1a1149851266fd7ce61536e6349
-- Held current-schema reconciliation only. Historical pilot guard is unchanged.
-- Exact installed source: 20261215041741 (delegated Ledger Work).
-- Preserve its three actor-bound replacements and the original pilot standing-scope delta.
DO $reconcile_guard$
DECLARE
 guard_oid regprocedure:='atlas.guard_work_allocation_responsibility_establishment_v2()'::regprocedure;
 before_meta jsonb;
 after_meta jsonb;
BEGIN
 SELECT to_jsonb(p)-'prosrc' INTO STRICT before_meta FROM pg_proc p WHERE p.oid=guard_oid;
 IF (SELECT md5(prosrc) FROM pg_proc WHERE oid=guard_oid) IS DISTINCT FROM '7f0621ede81e6f9cf43475d661a91bad'
 THEN RAISE EXCEPTION 'Allocation guard current-schema source drift' USING ERRCODE='23514'; END IF;
 EXECUTE $replacement$
CREATE OR REPLACE FUNCTION atlas.guard_work_allocation_responsibility_establishment_v2()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'atlas'
AS $function$
declare
  v_source text:=coalesce(new.metadata->>'source','');
  v_requires_basis boolean:=false;
  v_kind text:=lower(btrim(coalesce(new.establishment_basis_kind,'')));
  v_basis jsonb:=new.establishment_basis;
  v_pilot boolean:=false;
  v_pilot_actor uuid;
  v_pilot_relation uuid;
begin
  if tg_op='UPDATE' then
    if new.establishment_basis_kind is distinct from old.establishment_basis_kind
       or new.establishment_basis is distinct from old.establishment_basis then
      raise exception 'Exact Work responsibility establishment provenance is immutable once the allocation exists.'
        using errcode='23514';
    end if;
  end if;

  if new.allocation_role<>'responsible' or new.state<>'active' then
    return new;
  end if;

  if tg_op='INSERT' then
    v_requires_basis:=true;
  elsif old.allocation_role is distinct from new.allocation_role
        or old.state is distinct from new.state
        or old.assignee_membership_id is distinct from new.assignee_membership_id then
    v_requires_basis:=true;
  end if;

  -- Existing historical active responsibility can be updated/released without
  -- fabricating a retrospective establishment basis.
  if not v_requires_basis
     and new.establishment_basis_kind is null
     and new.establishment_basis is null then
    return new;
  end if;

  -- Two transitional farm adapters remain live. New rows created by exactly
  -- those named carriers are normalized as governed legacy reconstruction
  -- without changing the adapters or backfilling historical rows.
  if new.establishment_basis_kind is null
     and v_source in (
       'legacy_weekly_harvest_occurrence_assignment',
       'explicit_worker_task_company_work_adoption_v2'
     ) then
    if v_source='legacy_weekly_harvest_occurrence_assignment'
       and (
         nullif(btrim(coalesce(new.metadata->>'plannedOccurrenceId','')),'') is null
         or not exists(
           select 1
           from atlas.work_items work
           where work.id=new.work_item_id
             and work.organization_id=new.organization_id
             and work.source_object_type='planned_work_occurrence'
             and work.source_object_id::text=(new.metadata->>'plannedOccurrenceId')
         )
       ) then
      raise exception 'Weekly-harvest reconstruction requires the exact planned-occurrence Work source.'
        using errcode='23514';
    end if;
    if v_source='explicit_worker_task_company_work_adoption_v2'
       and (
         nullif(btrim(coalesce(new.metadata->>'legacyTaskId','')),'') is null
         or not exists(
           select 1
           from atlas.work_items work
           where work.id=new.work_item_id
             and work.organization_id=new.organization_id
             and work.source_object_type='legacy_task'
             and work.source_object_id::text=(new.metadata->>'legacyTaskId')
         )
       ) then
      raise exception 'Legacy-task reconstruction requires the exact legacy-task Work source.'
        using errcode='23514';
    end if;

    new.establishment_basis_kind:='legacy_governed_reconstruction';
    new.establishment_basis:=jsonb_strip_nulls(jsonb_build_object(
      'contractVersion','exact_work_responsibility_establishment_v2',
      'basisKind','legacy_governed_reconstruction',
      'organizationId',new.organization_id,
      'workItemId',new.work_item_id,
      'assigneeMembershipId',new.assignee_membership_id,
      'legacySource',v_source,
      'legacyTaskId',new.metadata->>'legacyTaskId',
      'plannedOccurrenceId',new.metadata->>'plannedOccurrenceId',
      'normalizedAt',now()
    ));
    v_kind:=new.establishment_basis_kind;
    v_basis:=new.establishment_basis;
  end if;

  if new.establishment_basis_kind is null
     or new.establishment_basis is null
     or jsonb_typeof(new.establishment_basis)<>'object' then
    raise exception 'Active exact Work responsibility requires a governed establishment basis.'
      using errcode='23514';
  end if;

  v_kind:=lower(btrim(new.establishment_basis_kind));
  v_basis:=new.establishment_basis;

  if v_kind not in (
    'self_claim',
    'self_adoption',
    'self_initiated_outbound',
    'delegated_under_standing_scope',
    'legacy_governed_reconstruction',
    'person_connection_receiver_uptake',
    'ledger_connection_direct_assignment',
    'original_subject_direct_assignment_v1'
  ) then
    raise exception 'Unsupported exact Work responsibility establishment basis: %.',v_kind
      using errcode='23514';
  end if;

  -- A Person-native receipt uses the same one-responsible-allocation table.
  -- Its source is an offered exact Work item, with receiver or witnessed
  -- uptake; no Organization Membership or employee classification is invented.

  -- A rooted native Ledger owner may issue an existing, source-bound Event
  -- obligation to another actual Person connected to the same Ledger.
  -- Unlike the legacy Event checklist, this uses the ORIGINAL Company Work ID.
  -- No employee membership, impersonation or synthetic worker assent.
  -- This is direct responsibility for an EXISTING original Work ID, not
  -- ledger_direct_create_work and not a new Company/farm task.
  if v_kind='original_subject_direct_assignment_v1' then
    if v_source<>'original_subject_direct_assignment_v1'
       or new.assignee_membership_id is not null
       or new.assigned_by_membership_id is not null
       or new.assignee_canonical_person_id is null
       or coalesce(v_basis->>'contractVersion','')<>'exact_work_responsibility_establishment_v2'
       or coalesce(v_basis->>'basisKind','')<>v_kind
       or coalesce(v_basis->>'organizationId','')<>new.organization_id::text
       or coalesce(v_basis->>'workItemId','')<>new.work_item_id::text
       or coalesce(v_basis->>'assigneePersonId','')<>new.assignee_canonical_person_id::text
       or nullif(v_basis->>'nativeLedgerId','') is null
       or nullif(v_basis->>'decompositionId','') is null
       or nullif(v_basis->>'senderPersonId','') is null
       or nullif(v_basis->>'sourceActionId','') is null
       or coalesce(v_basis->>'authorizationBasis','')<>'governor_exact_existing_original_work'
    then
      raise exception 'Exact original Work direct responsibility source fields missing'
        using errcode='23514';
    end if;
    if atlas.current_person_id_v1() is distinct from (v_basis->>'senderPersonId')::uuid
       or atlas.company_work_native_ledger_owner_self_v1(
         new.organization_id,(v_basis->>'nativeLedgerId')::uuid)
          is distinct from (v_basis->>'senderPersonId')::uuid
       or not atlas.person_has_native_ledger_connection_v1(
         new.organization_id,(v_basis->>'nativeLedgerId')::uuid,
         new.assignee_canonical_person_id)
       or not exists(
         select 1 from atlas.work_decomposition_members m
         join atlas.work_decomposition_groups g on g.id=m.group_id
         join atlas.work_items w on w.id=m.child_work_item_id
         join atlas.company_work_native_ledger_relevance r
           on r.work_item_id=w.id and r.organization_id=w.organization_id
          and r.ledger_id=g.authorized_ledger_id and r.attribution_state='active'
         where m.child_work_item_id=new.work_item_id
           and g.id=(v_basis->>'decompositionId')::uuid
           and g.authorized_ledger_id=(v_basis->>'nativeLedgerId')::uuid
           and w.organization_id=new.organization_id
           and w.work_state='open' and w.source_object_type='work_decomposition'
           and w.metadata->>'originalParentWorkItemId'=g.parent_work_item_id::text
       ) then
       raise exception 'Exact original Work, connection or governing authority unavailable'
         using errcode='23514';
    end if;
    return new;
  end if;

  if v_kind='ledger_connection_direct_assignment'
     and v_source='existing_event_work_connected_direct_assignment_v1' then
    if new.assignee_membership_id is not null
       or new.assigned_by_membership_id is not null
       or new.assignee_canonical_person_id is null
       or coalesce(v_basis->>'contractVersion','')<>'exact_work_responsibility_establishment_v2'
       or coalesce(v_basis->>'basisKind','')<>v_kind
       or coalesce(v_basis->>'organizationId','')<>new.organization_id::text
       or coalesce(v_basis->>'workItemId','')<>new.work_item_id::text
       or coalesce(v_basis->>'assigneePersonId','')<>new.assignee_canonical_person_id::text
       or nullif(v_basis->>'nativeLedgerId','') is null
       or nullif(v_basis->>'occurrenceId','') is null
       or nullif(v_basis->>'senderPersonId','') is null
       or coalesce(v_basis->>'authorizationBasis','')<>
          'governing_principal_and_active_mutual_ledger_connections'
    then raise exception 'Existing Event obligation lacks exact governing Person, Work, Ledger and Event basis'
      using errcode='23514';end if;
    if atlas.current_person_id_v1() is distinct from (v_basis->>'senderPersonId')::uuid
       or atlas.company_work_native_ledger_owner_self_v1(
           new.organization_id,(v_basis->>'nativeLedgerId')::uuid)
           is distinct from (v_basis->>'senderPersonId')::uuid
       or not atlas.person_has_native_ledger_connection_v1(
           new.organization_id,(v_basis->>'nativeLedgerId')::uuid,
           new.assignee_canonical_person_id)
       or not exists(select 1 from atlas.work_items w
          join atlas.work_item_context_links ctx on ctx.work_item_id=w.id
           and ctx.organization_id=w.organization_id
           and ctx.subject_domain='temporal' and ctx.subject_kind='occurrence'
           and ctx.subject_id=(v_basis->>'occurrenceId')::uuid
          join atlas.company_work_native_ledger_relevance rel
           on rel.work_item_id=w.id and rel.organization_id=w.organization_id
           and rel.ledger_id=(v_basis->>'nativeLedgerId')::uuid
           and rel.attribution_state='active'
          where w.id=new.work_item_id and w.organization_id=new.organization_id
           and w.work_state='open'
           and w.result_contract_key='ordinary_company_work_worker_attestation_v1'
           and not exists(select 1 from atlas.ledger_occurrence_work_actions_v1 a
            where a.ledger_id=rel.ledger_id
             and a.occurrence_id=ctx.subject_id
             and a.work_item_id=w.id and a.action_kind='removed'))
    then raise exception 'Original Event Work or lawful owner/Person Ledger relationship is unavailable'
      using errcode='23514';end if;
    return new;
  end if;

  -- A reviewed native intake is an existing original, not a direct-create task
  -- or a decomposed Subject. The same canonical Person-native basis is reused.
  if v_kind='ledger_connection_direct_assignment'
     and v_source='native_ledger_intake_responsibility_v1' then
    if new.assignee_membership_id is not null
       or new.assigned_by_membership_id is not null
       or new.assignee_canonical_person_id is null
       or coalesce(v_basis->>'contractVersion','')<>'exact_work_responsibility_establishment_v2'
       or coalesce(v_basis->>'basisKind','')<>v_kind
       or coalesce(v_basis->>'organizationId','')<>new.organization_id::text
       or coalesce(v_basis->>'workItemId','')<>new.work_item_id::text
       or coalesce(v_basis->>'assigneePersonId','')<>new.assignee_canonical_person_id::text
       or nullif(v_basis->>'nativeLedgerId','') is null
       or nullif(v_basis->>'senderPersonId','') is null
       or nullif(v_basis->>'sourceActionId','') is null
       or coalesce(v_basis->>'authorizationBasis','')<>'governor_accepted_native_intake'
    then raise exception 'Exact accepted-native-intake responsibility provenance required'
      using errcode='23514';end if;
    if NOT ((auth.uid() IS NOT NULL
       AND atlas.current_person_id_v1() is not distinct from (v_basis->>'senderPersonId')::uuid
       AND atlas.native_intake_responsibility_owner_context_v1(
          new.organization_id,(v_basis->>'nativeLedgerId')::uuid,new.work_item_id)
          is not distinct from (v_basis->>'senderPersonId')::uuid)
      OR (auth.uid() IS NULL AND atlas.operational_ledger_work_trigger_authority_v1(
          new.organization_id,(v_basis->>'nativeLedgerId')::uuid,new.work_item_id,
          (v_basis->>'senderPersonId')::uuid,new.assignee_canonical_person_id,
          v_basis->>'sourceActionId')))
       or not atlas.person_has_native_ledger_connection_v1(
          new.organization_id,(v_basis->>'nativeLedgerId')::uuid,new.assignee_canonical_person_id)
    then raise exception 'Current exact intake authority and connected recipient required'
      using errcode='42501';end if;
    return new;
  end if;

  if v_kind='ledger_connection_direct_assignment' then
    if new.assignee_membership_id is not null or new.assigned_by_membership_id is not null
      or new.assignee_canonical_person_id is null
      or coalesce(new.metadata->>'source','')<>'ledger_connected_direct_assignment_v1'
      or coalesce(v_basis->>'contractVersion','')<>'exact_work_responsibility_establishment_v2'
      or coalesce(v_basis->>'basisKind','')<>v_kind
      or coalesce(v_basis->>'organizationId','')<>new.organization_id::text
      or coalesce(v_basis->>'workItemId','')<>new.work_item_id::text
      or coalesce(v_basis->>'assigneePersonId','')<>new.assignee_canonical_person_id::text
      or nullif(v_basis->>'nativeLedgerId','') is null
      or nullif(v_basis->>'senderPersonId','') is null
      or coalesce(v_basis->>'authorizationBasis','')<>'active_mutual_native_ledger_connections'
    then raise exception 'Connected direct assignment requires exact original Person and Ledger source' using errcode='23514';end if;
    IF auth.uid() IS NOT NULL AND NOT EXISTS (SELECT 1 FROM atlas.capability_root_authority_context_self_v1((v_basis->>'nativeLedgerId')::uuid))
    THEN RAISE EXCEPTION 'Exact Ledger root required for connection-direct responsibility' USING errcode='42501';END IF;
    if ((auth.uid() IS NOT NULL AND atlas.current_person_id_v1() is distinct from (v_basis->>'senderPersonId')::uuid)
      OR (auth.uid() IS NULL AND NOT atlas.operational_ledger_work_trigger_authority_v1(
        new.organization_id,(v_basis->>'nativeLedgerId')::uuid,new.work_item_id,
        (v_basis->>'senderPersonId')::uuid,new.assignee_canonical_person_id,
        (SELECT w.metadata->>'sourceActionId' FROM atlas.work_items w WHERE w.id=new.work_item_id))))
      or not atlas.person_has_native_ledger_connection_v1(
         new.organization_id,(v_basis->>'nativeLedgerId')::uuid,
         (v_basis->>'senderPersonId')::uuid)
      or not atlas.person_has_native_ledger_connection_v1(
         new.organization_id,(v_basis->>'nativeLedgerId')::uuid,
         new.assignee_canonical_person_id)
      or not exists(select 1 from atlas.work_items w
         join atlas.company_work_native_ledger_relevance rel
          on rel.work_item_id=w.id and rel.organization_id=w.organization_id
          and rel.ledger_id=(v_basis->>'nativeLedgerId')::uuid
          and rel.attribution_state='active' and rel.evidence_kind='participant_attested'
         where w.id=new.work_item_id and w.organization_id=new.organization_id
           and w.work_state='open'
           and w.metadata->>'sourceContract'='ledger_connected_direct_assignment_v1'
           and w.metadata->>'createdByPersonId'=v_basis->>'senderPersonId'
           and w.metadata->>'recipientPersonId'=new.assignee_canonical_person_id::text)
    then raise exception 'Connection-direct responsibility has no verified original Person and Ledger' using errcode='23514';end if;
    return new;
  end if;

  if v_kind='person_connection_receiver_uptake' then
    if new.assignee_membership_id is not null
       or new.assignee_canonical_person_id is null
       or coalesce(v_basis->>'contractVersion','')<>'exact_work_responsibility_establishment_v2'
       or coalesce(v_basis->>'basisKind','')<>v_kind
       or coalesce(v_basis->>'organizationId','')<>new.organization_id::text
       or coalesce(v_basis->>'workItemId','')<>new.work_item_id::text
       or coalesce(v_basis->>'targetPersonId','')<>new.assignee_canonical_person_id::text
       or coalesce(v_basis->>'nativeLedgerId','')=''
       or coalesce(v_basis->>'offerId','')=''
       or coalesce(v_basis->>'uptakeKind','') not in ('recipient_self_accepted','owner_witnessed_acceptance')
    then raise exception 'Exact Person-native receiver uptake provenance required' using errcode='23514';
    end if;
    if not exists(
      select 1 from atlas.company_work_initial_responsibility_offers o
      where o.id::text=v_basis->>'offerId'
        and o.work_item_id=new.work_item_id
        and o.organization_id=new.organization_id
        and o.target_person_id=new.assignee_canonical_person_id
        and o.ledger_id::text=v_basis->>'nativeLedgerId'
        and o.target_membership_id is null
        and o.offer_state in ('offered','accepted')
        and o.offered_by_membership_id is not distinct from new.assigned_by_membership_id
    ) then raise exception 'Person-native responsibility must trace to the exact accepted offer' using errcode='23514';
    end if;
    if not atlas.person_has_native_ledger_connection_v1(
       new.organization_id,(v_basis->>'nativeLedgerId')::uuid,
       new.assignee_canonical_person_id) then
      raise exception 'Responsible Person native Ledger connection no longer present' using errcode='23514';
    end if;
    if coalesce(v_basis->>'uptakeKind','')='owner_witnessed_acceptance'
      and (length(btrim(coalesce(v_basis->>'receiverConsentEvidence','')))<16
         or coalesce(v_basis->>'witnessPersonId','')='') then
      raise exception 'Owner-witnessed uptake must preserve specific external consent evidence' using errcode='23514';
    end if;
    return new;
  end if;

  -- Native Ledger standing agreement: canonical Person is the assignee,
  -- without invented Organization/employee membership. The original
  -- membership-based delegated branch below remains unchanged.
  if v_kind='delegated_under_standing_scope'
     and new.assignee_canonical_person_id is not null then
    if new.assignee_membership_id is not null
      or (tg_op='INSERT' and new.assigned_by_membership_id is not null)
      or coalesce(v_basis->>'contractVersion','')<>'exact_work_responsibility_establishment_v2'
      or coalesce(v_basis->>'basisKind','')<>v_kind
      or coalesce(v_basis->>'organizationId','')<>new.organization_id::text
      or coalesce(v_basis->>'workItemId','')<>new.work_item_id::text
      or coalesce(v_basis->>'assigneePersonId','')<>new.assignee_canonical_person_id::text
      or nullif(v_basis->>'scopeId','') is null
      or nullif(v_basis->>'nativeLedgerId','') is null then
       raise exception 'Exact canonical Person standing-scope provenance required'
         using errcode='23514';
    end if;
    -- For this exact pilot only, use the same canonical operation authority
    -- as the writer. Never fall back to a legacy root for a pilot routing ID.
    v_pilot:=atlas.is_institutional_pilot_routing_internal_v1(
      new.organization_id,(v_basis->>'nativeLedgerId')::uuid);
    if v_pilot then
      v_pilot_actor:=atlas.pilot_or_legacy_work_operation_actor_internal_v1(
        new.organization_id,(v_basis->>'nativeLedgerId')::uuid,'work.assign',true);
      v_pilot_relation:=atlas.pilot_operation_relation_internal_v1(
        new.organization_id,(v_basis->>'nativeLedgerId')::uuid,v_pilot_actor,'work.assign');
      if v_pilot_relation is null or new.assigned_by_membership_id is not null
         or v_source<>'assign_native_ledger_company_work_under_scope_owner_self_api_v1'
         or new.metadata->>'managerPersonId' is distinct from v_pilot_actor::text
         or not exists(select 1 from atlas.work_items w where w.id=new.work_item_id
           and w.organization_id=new.organization_id and w.household_id is null
           and w.metadata->>'sourceContract'='today_native_ledger_work_v1'
           and w.metadata->>'taskClassification'='ordinary'
           and not exists(select 1 from atlas.work_item_context_links l where l.work_item_id=w.id))
      then raise exception 'Exact ordinary pilot assignment authority required' using errcode='42501'; end if;
      if tg_op='INSERT' then
        if v_basis ? 'governingResponsibilityId' or v_basis ? 'governingPersonId'
           or v_basis ? 'governingOperation' then
          raise exception 'Pilot governing provenance is database-established' using errcode='23514';
        end if;
        new.establishment_basis:=v_basis||jsonb_build_object(
          'governingResponsibilityId',v_pilot_relation,
          'governingPersonId',v_pilot_actor,'governingOperation','work.assign');
      elsif v_basis->>'governingResponsibilityId' is distinct from v_pilot_relation::text
         or v_basis->>'governingPersonId' is distinct from v_pilot_actor::text
         or v_basis->>'governingOperation' is distinct from 'work.assign' then
        raise exception 'Pilot allocation governing provenance changed' using errcode='23514';
      end if;
    end if;
    if not exists(
      select 1 from atlas.company_work_standing_assignment_scopes s
      join atlas.work_items work
        on work.id=new.work_item_id and work.organization_id=s.organization_id
      join atlas.company_work_native_ledger_relevance relevance
        on relevance.work_item_id=work.id
        and relevance.organization_id=s.organization_id
        and relevance.ledger_id=s.ledger_id
      where s.id::text=v_basis->>'scopeId'
        and s.proposed_by_person_id=atlas.current_person_id_v1()
        and (case when v_pilot then s.proposed_by_person_id=v_pilot_actor
          else exists(select 1 from atlas.principals issuer
            join atlas.principal_ledger_authorities grantor
              on grantor.principal_id=issuer.id and grantor.ledger_id=s.ledger_id
              and grantor.authority_kind='root_governing' and grantor.status='active'
            where issuer.person_id=s.proposed_by_person_id and issuer.status='active') end)
        and s.organization_id=new.organization_id
        and s.ledger_id::text=v_basis->>'nativeLedgerId'
        and s.worker_person_id=new.assignee_canonical_person_id
        and s.worker_membership_id is null
        and s.scope_state='active' and s.accepted_at is not null
        and s.accepted_by_person_id=new.assignee_canonical_person_id
        and (s.valid_until is null or s.valid_until>now())
        and (s.coverage_mode='ledger_all_work' OR
          (s.coverage_mode='operation_class' AND
           work.organization_unit_id=s.organization_unit_id AND
           work.operation_class=s.covered_operation_class) OR
          -- Exact-Work is a third source-bound match, never a class/text grant.
          (s.coverage_mode='exact_work' AND
           s.covered_work_item_id IS NOT NULL AND
           s.covered_work_item_id=work.id))
        and work.work_state='open'
        and relevance.attribution_state='active'
        and (relevance.evidence_kind='owner_attested' or
          (relevance.evidence_kind='source_verified' and exists(
            select 1 from atlas.company_work_native_ledger_exact_source_v1(
              work.id,s.ledger_id) proof
            where proof.source_schema=relevance.source_schema
              and proof.source_table=relevance.source_table
              and proof.source_id=relevance.source_id)))
    ) then
      raise exception 'Accepted canonical Person standing scope is not current for exact Work'
         using errcode='23514';
    end if;
    if not atlas.person_has_native_ledger_connection_v1(
      new.organization_id,(v_basis->>'nativeLedgerId')::uuid,
      new.assignee_canonical_person_id) then
      raise exception 'Canonical responsible Person no longer connected to this Ledger'
        using errcode='23514';
    end if;
    return new;
  end if;

  if coalesce(v_basis->>'contractVersion','')<>'exact_work_responsibility_establishment_v2'
     or coalesce(v_basis->>'basisKind','')<>v_kind
     or coalesce(v_basis->>'organizationId','')<>new.organization_id::text
     or coalesce(v_basis->>'workItemId','')<>new.work_item_id::text
     or coalesce(v_basis->>'assigneeMembershipId','')<>new.assignee_membership_id::text then
    raise exception 'Responsibility establishment basis does not match the exact allocation.'
      using errcode='23514';
  end if;

  if v_kind in ('self_claim','self_adoption','self_initiated_outbound') then
    if new.assigned_by_membership_id is null
       or new.assigned_by_membership_id is distinct from new.assignee_membership_id then
      raise exception 'Self-established Work responsibility requires actor and assignee to be the same membership.'
        using errcode='23514';
    end if;
    if coalesce(v_basis->>'actorMembershipId','')<>new.assignee_membership_id::text
       or coalesce(v_basis->>'assigneeMembershipId','')<>new.assignee_membership_id::text then
      raise exception 'Self-establishment basis membership provenance does not match the allocation.'
        using errcode='23514';
    end if;
  end if;

  if v_kind='self_claim'
     and (
       nullif(btrim(coalesce(v_basis->>'institutionalConversationId','')),'') is null
       or nullif(btrim(coalesce(v_basis->>'responseCaseId','')),'') is null
     ) then
    raise exception 'Self-claim responsibility requires conversation and response-case provenance.'
      using errcode='23514';
  end if;

  if v_kind='self_adoption'
     and (
       nullif(btrim(coalesce(v_basis->>'sourceKind','')),'') is null
       or nullif(btrim(coalesce(v_basis->>'sourceId','')),'') is null
     ) then
    raise exception 'Self-adopted responsibility requires an exact source kind and source id.'
      using errcode='23514';
  end if;

  if v_kind='self_initiated_outbound'
     and nullif(btrim(coalesce(v_basis->>'outboundOperationId','')),'') is null then
    raise exception 'Self-initiated outbound responsibility requires outbound-operation provenance.'
      using errcode='23514';
  end if;


  if v_kind='delegated_under_standing_scope' then
    if new.assigned_by_membership_id is null
      or new.assigned_by_membership_id=new.assignee_membership_id
      or coalesce(v_basis->>'scopeId','')=''
      or coalesce(v_basis->>'nativeLedgerId','')=''
      or coalesce(v_basis->>'positionId','')=''
      or coalesce(v_basis->>'actorMembershipId','')<>new.assigned_by_membership_id::text
    then
      raise exception 'Delegated assignment requires exact accepted scope and distinct owner authority'
        using errcode='23514';
    end if;
    -- Never retroactively claim a worker consented. Validate the
    -- captured source and current authority when creating responsibility.
    if v_requires_basis and not exists(
      select 1 from atlas.company_work_standing_assignment_scopes scope
      join atlas.organization_memberships worker
        on worker.id=scope.worker_membership_id and worker.organization_id=scope.organization_id
      join atlas.organization_position_appointments appointment
        on appointment.id=scope.position_appointment_id and appointment.organization_membership_id=worker.id
      join atlas.organization_positions pos
        on pos.id=scope.position_id and pos.organization_id=scope.organization_id
      join atlas.work_items work
        on work.id=new.work_item_id and work.organization_id=scope.organization_id
      join atlas.company_work_native_ledger_relevance relevance
        on relevance.work_item_id=work.id and relevance.organization_id=scope.organization_id
      where scope.id::text=v_basis->>'scopeId'
        and scope.scope_state='active' and scope.accepted_at is not null
        and scope.revoked_at is null
        and (scope.valid_until is null or scope.valid_until>now())
        and scope.organization_id=new.organization_id
        and scope.worker_membership_id=new.assignee_membership_id
        and scope.ledger_id::text=v_basis->>'nativeLedgerId'
        and scope.position_id::text=v_basis->>'positionId'
        and scope.position_appointment_id=appointment.id
        and scope.accepted_by_person_id=worker.person_id
        and worker.active
        and atlas.organization_membership_present_effective_at_v1(worker.id,worker.organization_id,now())
        and appointment.status='active' and appointment.ends_at is null
        and pos.status='active' and pos.organization_unit_id=work.organization_unit_id
        and pos.organization_unit_id=scope.organization_unit_id
        and relevance.ledger_id=scope.ledger_id and relevance.attribution_state='active'
        and (relevance.evidence_kind='owner_attested' or
          (relevance.evidence_kind='source_verified' and exists(
            select 1 from atlas.company_work_native_ledger_exact_source_v1(work.id,scope.ledger_id) proof
             where proof.source_schema=relevance.source_schema
               and proof.source_table=relevance.source_table and proof.source_id=relevance.source_id
          )))
        and exists(select 1 from atlas.organization_memberships manager
          where manager.id=new.assigned_by_membership_id
            and manager.organization_id=new.organization_id and manager.active and manager.role='owner')
    ) then
      raise exception 'Accepted exact-Ledger connection agreement cannot be proved for this Work'
        using errcode='23514';
    end if;
  end if;

  if v_kind='legacy_governed_reconstruction' then
    if v_source not in (
         'legacy_weekly_harvest_occurrence_assignment',
         'explicit_worker_task_company_work_adoption_v2'
       )
       or coalesce(v_basis->>'legacySource','')<>v_source then
      raise exception 'Legacy reconstruction basis is limited to the two named transitional carriers.'
        using errcode='23514';
    end if;

    if v_source='legacy_weekly_harvest_occurrence_assignment'
       and (
         coalesce(v_basis->>'plannedOccurrenceId','')<>coalesce(new.metadata->>'plannedOccurrenceId','')
         or not exists(
           select 1
           from atlas.work_items work
           where work.id=new.work_item_id
             and work.organization_id=new.organization_id
             and work.source_object_type='planned_work_occurrence'
             and work.source_object_id::text=(v_basis->>'plannedOccurrenceId')
         )
       ) then
      raise exception 'Legacy weekly-harvest responsibility basis does not match the exact Work source.'
        using errcode='23514';
    end if;

    if v_source='explicit_worker_task_company_work_adoption_v2'
       and (
         coalesce(v_basis->>'legacyTaskId','')<>coalesce(new.metadata->>'legacyTaskId','')
         or not exists(
           select 1
           from atlas.work_items work
           where work.id=new.work_item_id
             and work.organization_id=new.organization_id
             and work.source_object_type='legacy_task'
             and work.source_object_id::text=(v_basis->>'legacyTaskId')
         )
       ) then
      raise exception 'Legacy task responsibility basis does not match the exact Work source.'
        using errcode='23514';
    end if;
  end if;

  new.establishment_basis_kind:=v_kind;
  return new;
end;
$function$;
$replacement$;
 SELECT to_jsonb(p)-'prosrc' INTO STRICT after_meta FROM pg_proc p WHERE p.oid=guard_oid;
 IF after_meta IS DISTINCT FROM before_meta OR
    (SELECT md5(prosrc) FROM pg_proc WHERE oid=guard_oid) IS DISTINCT FROM '0040a1a9d743af044546fa56bf73cc7c'
 THEN RAISE EXCEPTION 'Reconciled allocation guard body or metadata changed' USING ERRCODE='23514'; END IF;
END;
$reconcile_guard$;

-- SOURCE operation resolver boundary; commit 8cec9c4389b2063eb1b8f3b4ae5c28178a34f15c; candidates/shared_atlas_pilot_governor_encounter_v1/operational_authority_boundary.sql; blob f7a10ba727144f17e6d743059fca3f217e1a7bc7
-- Held source only. Separate the permanent relation resolution from
-- pilot admission; do not change the admission policy or public contracts.
DO $preimage$
BEGIN
 IF (SELECT prosrc FROM pg_proc WHERE oid=to_regprocedure('atlas.pilot_operation_relation_internal_v1(uuid,uuid,uuid,text)'))
 IS DISTINCT FROM $prior_body$
 SELECT reality.resolve_responsibility_relation_v1(p_person,'institutional_pilot_operations',p_operation,
 'entity',c.pilot_subject_entity_id,NULL,jsonb_build_object('implementationCaseId',c.id,'boundaryKey',c.pilot_boundary_key,
 'ledgerId',p_ledger,'organizationId',p_org))
 FROM atlas.institutional_pilot_activation_reviews r
 JOIN atlas.implementation_cases c ON c.id=r.implementation_case_id
 JOIN ledger.ledgers nl ON nl.id=r.activated_ledger_id AND nl.subject_entity_id=c.pilot_subject_entity_id
 JOIN atlas.ledgers al ON al.id=nl.id AND al.organization_id=p_org AND al.status='active'
 JOIN atlas.organizations o ON o.id=r.routing_organization_id AND o.status='active'
 JOIN atlas.ledger_organization_participations lop ON lop.ledger_id=nl.id AND lop.organization_id=o.id
 AND lop.participation_kind='governing' AND lop.is_compatibility_primary AND lop.status='active' AND lop.ended_at IS NULL
 WHERE r.activated_ledger_id=p_ledger AND r.routing_organization_id=p_org
 AND r.sponsor_decision='accepted' AND r.withdrawn_at IS NULL AND c.state='partially_active'
 AND c.pilot_sponsor_person_id=p_person AND nl.ledger_state='active' AND nl.retired_at IS NULL
 AND EXISTS(SELECT 1 FROM reality.auth_person_bindings b JOIN auth.users u ON u.id=b.auth_user_id
  WHERE b.person_entity_id=p_person AND b.binding_state='active' AND b.retired_at IS NULL
  AND u.deleted_at IS NULL AND u.email_confirmed_at IS NOT NULL AND NOT coalesce(u.is_anonymous,false)
  AND (u.banned_until IS NULL OR u.banned_until<=now()))
 AND atlas.person_has_native_ledger_connection_v1(p_org,p_ledger,p_person)
 AND p_operation IN ('ledger.connection.propose','ledger.connection.withdraw','work.standing.propose','work.standing.revoke',
 'work.create','work.assign','work.read','work.comment.read','work.comment.write','work.result.read')
 LIMIT 1;
$prior_body$ THEN
  RAISE EXCEPTION 'Accepted pilot resolver source drift' USING ERRCODE='23514';
 END IF;
END;
$preimage$;

-- Universal native Ledger operation resolution. The enclosing trusted
-- admission adapter supplies the required responsibility key and scope.
-- This private function does NOT authorize a request by itself: the entry
-- point must verify the signed actor and its applicable admission policy.
-- Neither sponsor, implementation case, product entitlement nor root
-- ownership is a source of operational authority here.
CREATE FUNCTION atlas.native_ledger_operation_relation_internal_v1(
 p_org uuid,p_ledger uuid,p_person uuid,p_operation text,p_responsibility_key text,p_required_scope jsonb
) RETURNS uuid LANGUAGE sql STABLE SECURITY DEFINER SET search_path=''
AS $fn$
 SELECT reality.resolve_responsibility_relation_v1(p_person,p_responsibility_key,p_operation,
  'entity',nl.subject_entity_id,NULL,p_required_scope)
 FROM ledger.ledgers nl
 JOIN atlas.ledgers al ON al.id=nl.id AND al.organization_id=p_org AND al.status='active'
 JOIN atlas.organizations o ON o.id=p_org AND o.status='active'
 WHERE nl.id=p_ledger AND nl.ledger_state='active' AND nl.retired_at IS NULL
 AND nullif(btrim(p_responsibility_key),'') IS NOT NULL
 AND nullif(btrim(p_operation),'') IS NOT NULL
 AND jsonb_typeof(p_required_scope)='object'
 AND p_required_scope @> jsonb_build_object('ledgerId',p_ledger,'organizationId',p_org)
 AND EXISTS(SELECT 1 FROM atlas.ledger_organization_participations lop
  WHERE lop.ledger_id=nl.id AND lop.organization_id=o.id
  AND lop.participation_kind IN ('governing','operating') AND lop.status='active' AND lop.ended_at IS NULL)
 AND EXISTS(SELECT 1 FROM reality.auth_person_bindings b JOIN auth.users u ON u.id=b.auth_user_id
  WHERE b.person_entity_id=p_person AND b.binding_state='active' AND b.retired_at IS NULL
  AND u.deleted_at IS NULL AND u.email_confirmed_at IS NOT NULL AND NOT coalesce(u.is_anonymous,false)
  AND (u.banned_until IS NULL OR u.banned_until<=now()))
 AND atlas.person_has_native_ledger_connection_v1(p_org,p_ledger,p_person);
$fn$;
REVOKE ALL ON FUNCTION atlas.native_ledger_operation_relation_internal_v1(uuid,uuid,uuid,text,text,jsonb)
 FROM PUBLIC,anon,authenticated,service_role;

-- Temporary pilot admission adapter. Keep the exact original sponsor,
-- accepted review, active case, subject, primary routing and operation
-- allowlist restrictions. Only after these facts does the shared resolver
-- resolve the actual canonical relation. There is NO alternate entrance.
CREATE OR REPLACE FUNCTION atlas.pilot_operation_relation_internal_v1(p_org uuid,p_ledger uuid,p_person uuid,p_operation text)
RETURNS uuid LANGUAGE sql STABLE SECURITY DEFINER SET search_path=''
AS $fn$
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
$fn$;
REVOKE ALL ON FUNCTION atlas.pilot_operation_relation_internal_v1(uuid,uuid,uuid,text) FROM PUBLIC,anon,authenticated,service_role;

DO $boundary$
DECLARE fn regprocedure:='atlas.native_ledger_operation_relation_internal_v1(uuid,uuid,uuid,text,text,jsonb)'::regprocedure;
BEGIN
 IF EXISTS(SELECT 1 FROM unnest(ARRAY['anon','authenticated','service_role']) AS x(role_name)
 WHERE has_function_privilege(x.role_name,fn,'EXECUTE')) OR EXISTS(
 SELECT 1 FROM pg_proc p CROSS JOIN LATERAL aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) a
 WHERE p.oid=fn AND a.grantee=0 AND a.privilege_type='EXECUTE')
 THEN RAISE EXCEPTION 'Internal relation resolver must remain private'; END IF;
END;
$boundary$;

-- SOURCE governor readers; commit 8cec9c4389b2063eb1b8f3b4ae5c28178a34f15c; candidates/shared_atlas_pilot_governor_encounter_v1/governor_readers.sql; blob 5d0408b4c7a21c43ff1c20b3769d44d5d4484102
-- HELD, after exact #3816 acceptance package. Preserve all original nonpilot paths.
DO $preimage$
BEGIN
 IF (SELECT md5(prosrc) FROM pg_proc WHERE oid=to_regprocedure('atlas.company_work_accountability_native_ledger_self_api_v1(uuid,uuid,text,integer,uuid)')) IS DISTINCT FROM 'b5b1167703b6168af0c9b5126e494de1' THEN RAISE EXCEPTION 'Governor original drift: company_work_accountability_native_ledger_self_api_v1' USING ERRCODE='23514'; END IF;
 IF (SELECT md5(prosrc) FROM pg_proc WHERE oid=to_regprocedure('atlas.company_work_connected_person_choices_owner_self_api_v1(uuid,uuid,integer,uuid)')) IS DISTINCT FROM '6ab058b6c46f897b36e3ad5f181c4fee' THEN RAISE EXCEPTION 'Governor original drift: company_work_connected_person_choices_owner_self_api_v1' USING ERRCODE='23514'; END IF;
END;
$preimage$;
CREATE OR REPLACE FUNCTION atlas.company_work_accountability_native_ledger_self_api_v1(p_organization_id uuid, p_ledger_id uuid, p_scope text DEFAULT 'native_ledger'::text, p_limit integer DEFAULT 200, p_after_work_item_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_actor_person_id uuid;
  v_items jsonb := '[]'::jsonb;
  v_last_id uuid;
  v_without_proof bigint;
  v_pilot boolean:=false;
BEGIN
  -- Build-1 root gate proves current auth session, canonical Person/Principal,
  -- current native seat, exact Organization participation and BOTH roots.
  -- No position title, employee seat or generic membership extends this grant.
  v_pilot:=p_scope IS NOT DISTINCT FROM 'pilot_native_ledger';
  IF v_pilot THEN
    IF NOT atlas.is_institutional_pilot_routing_internal_v1(p_organization_id,p_ledger_id) THEN
      RAISE EXCEPTION 'Exact pilot Ledger accountability required' USING ERRCODE='42501';
    END IF;
    p_scope:='native_ledger';
    v_actor_person_id:=atlas.pilot_or_legacy_work_operation_actor_internal_v1(p_organization_id,p_ledger_id,'work.read',false);
    -- This existing accountability view carries Result summaries. Do not
    -- expose them merely because the actor can read Work identity.
    PERFORM atlas.pilot_or_legacy_work_operation_actor_internal_v1(p_organization_id,p_ledger_id,'work.result.read',false);
  ELSE
    IF atlas.is_institutional_pilot_routing_internal_v1(p_organization_id,p_ledger_id) THEN RAISE EXCEPTION 'Pilot requires exact operational read' USING ERRCODE='42501'; END IF;
    v_actor_person_id := atlas.company_work_native_ledger_owner_self_v1(
      p_organization_id, p_ledger_id
    );
  END IF;

  IF p_scope IS NULL OR p_scope NOT IN ('native_ledger','organization') THEN
    RAISE EXCEPTION 'Scope must be native_ledger or organization.' USING ERRCODE='22023';
  END IF;
  IF p_limit IS NULL OR p_limit < 1 OR p_limit > 500 THEN
    RAISE EXCEPTION 'Limit must be between 1 and 500.' USING ERRCODE='22023';
  END IF;

  SELECT COALESCE(jsonb_agg(x.item ORDER BY x.work_item_id),'[]'::jsonb),
         max(x.work_item_id::text)::uuid
    INTO v_items,v_last_id
  FROM (
    SELECT w.id AS work_item_id,
      jsonb_build_object(
        'workItemId',w.id,
        'organizationId',w.organization_id,
        'organizationUnitId',w.organization_unit_id,
        'title',w.title,
        'operationClass',w.operation_class,
        'workState',w.work_state,
        'sourceObjectType',w.source_object_type,
        'resultContractKey',w.result_contract_key,
        'selectedNativeLedgerId',p_ledger_id,
        'nativeLedgerRelevance',CASE WHEN w.has_exact_ledger_evidence
           THEN 'established_for_selected_ledger'
           ELSE 'not_established_for_selected_ledger' END,
        'otherLedgerEvidenceDoesNotProveExclusion',true,
        'responsibility',jsonb_build_object(
           'allocationId',wa.id,
           'state',CASE WHEN wa.id IS NULL THEN 'no_active_responsible_allocation'
                        ELSE 'active_responsible_allocation_observed' END,
           'establishmentBasisKind',wa.establishment_basis_kind,
           'assigneeMembershipId',wa.assignee_membership_id,
           'assigneeInstitutionalPersonRecordId',
              coalesce(wa.assignee_institutional_person_record_id,
                       om_assignee.institutional_person_record_id),
           'assigneePersonId',coalesce(wa.assignee_canonical_person_id,ipr.person_id,om_assignee.person_id),
           'personProvenance',CASE
             WHEN wa.assignee_canonical_person_id IS NOT NULL
               THEN 'person_native_ledger_connection_receiver_uptake'
             WHEN wa.assignee_institutional_person_record_id IS NOT NULL
               THEN 'exact_allocation_institutional_person'
             WHEN om_assignee.institutional_person_record_id IS NOT NULL
               THEN 'active_allocation_to_membership_institutional_person'
             WHEN om_assignee.person_id IS NOT NULL
               THEN 'active_allocation_to_membership_person'
             ELSE 'no_source_person_resolution'
           END,
           'offeredResponsibilityCount',offers.offered_count
        ),
        'lastResponsibleAllocation',CASE WHEN wa_hist.id IS NULL THEN NULL ELSE
          jsonb_build_object(
            'allocationId',wa_hist.id,
            'allocationState',wa_hist.state,
            'establishmentBasisKind',wa_hist.establishment_basis_kind,
            'assigneeMembershipId',wa_hist.assignee_membership_id,
            'assigneeInstitutionalPersonRecordId',
               coalesce(wa_hist.assignee_institutional_person_record_id,
                        om_hist.institutional_person_record_id),
            'assigneePersonId',coalesce(wa_hist.assignee_canonical_person_id,ipr_hist.person_id,om_hist.person_id),
            'allocatedAt',wa_hist.allocated_at,
            'completedAt',wa_hist.completed_at,
            'releasedAt',wa_hist.released_at,
            'historicalNotCurrent',true
          ) END,
        'lastExecutionPlan',CASE WHEN ep_hist.id IS NULL THEN NULL ELSE
          jsonb_build_object(
            'planId',ep_hist.id,
            'planState',ep_hist.plan_state,
            'firstPlannedServiceDate',ep_hist.first_planned_service_date,
            'plannedServiceDate',ep_hist.planned_service_date,
            'exposureServiceDate',ep_hist.exposure_service_date,
            'rolloverCount',ep_hist.rollover_count,
            'historicalNotCurrent',true
          ) END,
        'planning',jsonb_build_object(
           'planId',ep.id,
           'planState',coalesce(ep.plan_state,'no_current_plan'),
           'plannedServiceDate',ep.planned_service_date,
           'firstPlannedServiceDate',ep.first_planned_service_date,
           'exposureServiceDate',ep.exposure_service_date,
           'rolloverCount',coalesce(ep.rollover_count,0),
           'sourceWindowEarliestAt',tc.earliest_lawful_at,
           'sourceWindowHardFinishAt',tc.hard_finish_at,
           'sourceWindowLatestLawfulAt',tc.latest_lawful_at,
           'planHistoryEventCount',coalesce(events.event_count,0),
           'openConflictCount',coalesce(conflicts.open_count,0)
        ),
        'workerProjection',jsonb_build_object(
           'state',CASE
             WHEN coalesce(wp.canonical_count,0)>0
               THEN 'governed_plan_projection_observed'
             WHEN coalesce(wp.related_count,0)>0
               THEN 'legacy_or_unverified_projection_observed'
             ELSE 'no_matching_worker_projection_observed' END,
           'canonicalProjectionCount',coalesce(wp.canonical_count,0),
           'otherRelatedProjectionCount',
             coalesce(wp.related_count,0)-coalesce(wp.canonical_count,0),
           'workerViewedReceipt','not_proven',
           'currentExecutionWarrant','not_proven_by_projection',
           'employeePrivateContextRead',false
        ),
        'latestWorkerReport',CASE WHEN lr.id IS NULL THEN NULL ELSE
          jsonb_build_object(
            'resultId',lr.id,'resultKind',lr.result_kind,
            'reportedAt',lr.reported_at,
            'reportedByInstitutionalPersonRecordId',lr.reported_by_institutional_person_record_id,
            'decision',coalesce(ra.decision,'no_acceptance_for_this_result'),
            'decisionAt',ra.accepted_at,
            'reportsSharingLatestTimestamp',lr.timestamp_tie_count,
            'exactOrderWithinTimestampProven',lr.timestamp_tie_count=1
          ) END,
        'latestAcceptedResult',CASE WHEN ar.id IS NULL THEN NULL ELSE
          jsonb_build_object(
            'resultId',ar.id,'resultKind',ar.result_kind,
            'reportedAt',ar.reported_at,
            'decision',ar.decision,'acceptedAt',ar.accepted_at,
            'acceptanceKind',ar.acceptance_kind
          ) END,
        'reportedResultCount',reports.total_count,
        'acceptedResultIsDistinctFromReport',true
      ) || CASE WHEN v_pilot THEN jsonb_build_object('authoredInstructions',w.instructions,
        'authorityKind','institutional_pilot_operational_read')
      WHEN p_scope='native_ledger'
        AND w.has_exact_ledger_evidence
        AND w.created_by_user_id=auth.uid()
        AND w.household_id IS NULL
        AND w.work_state='open'
        AND w.result_contract_key='ordinary_company_work_worker_attestation_v1'
        AND atlas.person_has_native_ledger_connection_v1(w.organization_id,p_ledger_id,v_actor_person_id)
        AND NOT EXISTS(SELECT 1 FROM atlas.work_item_context_links c
          WHERE c.organization_id=w.organization_id AND c.work_item_id=w.id
          AND NOT (c.subject_domain='temporal' AND c.subject_kind='occurrence'))
        AND (
          (w.source_object_type='ledger_connected_direct_task'
           AND w.metadata->>'sourceContract'='ledger_connected_direct_assignment_v1'
           AND w.metadata->>'createdByPersonId'=v_actor_person_id::text
           AND w.metadata->>'nativeLedgerId'=p_ledger_id::text
           AND w.metadata->>'sourceActionId' LIKE 'composer:%'
           AND w.stable_key='ledger-direct:'||auth.uid()::text||':'||md5(w.metadata->>'sourceActionId'))
          OR (w.source_object_type='ledger_work_intake' AND EXISTS(
            SELECT 1 FROM atlas.ledger_work_intakes i
            WHERE i.id=w.source_object_id AND i.work_item_id=w.id
              AND i.organization_id=w.organization_id AND i.ledger_id=p_ledger_id
              AND i.submitted_by_person_id=v_actor_person_id
              AND i.source_action_id LIKE 'composer:%'
              AND i.review_state='accepted_for_ledger'))
        )
        THEN jsonb_build_object('authoredInstructions',w.instructions)
        ELSE '{}'::jsonb END AS item
    FROM (
      SELECT wi.*,
        EXISTS (
          SELECT 1 FROM atlas.company_work_native_ledger_relevance rel
          WHERE rel.organization_id=wi.organization_id
            AND rel.work_item_id=wi.id
            AND rel.ledger_id=p_ledger_id
            AND rel.attribution_state='active'
            AND (
              rel.evidence_kind in ('owner_attested','participant_attested')
              OR (rel.evidence_kind='source_verified' AND EXISTS (
                SELECT 1
                FROM atlas.company_work_native_ledger_exact_source_v1(
                  rel.work_item_id,rel.ledger_id
                ) proof
                WHERE proof.source_schema=rel.source_schema
                  AND proof.source_table=rel.source_table
                  AND proof.source_id=rel.source_id
              ))
            )
        ) AS has_exact_ledger_evidence
      FROM atlas.work_items wi
      WHERE wi.organization_id=p_organization_id
        AND (NOT v_pilot OR (
          wi.household_id IS NULL
          AND wi.metadata->>'sourceContract'='today_native_ledger_work_v1'
          AND wi.metadata->>'taskClassification'='ordinary'
          AND wi.result_contract_key='ordinary_company_work_worker_attestation_v1'
          AND EXISTS(SELECT 1 FROM atlas.company_work_native_ledger_relevance pr
            WHERE pr.work_item_id=wi.id AND pr.organization_id=wi.organization_id
            AND pr.ledger_id=p_ledger_id AND pr.attribution_state='active' AND pr.evidence_kind='owner_attested')
          AND NOT EXISTS(SELECT 1 FROM atlas.work_item_context_links c WHERE c.work_item_id=wi.id)
        ))
        AND (p_after_work_item_id IS NULL OR wi.id>p_after_work_item_id)
      ORDER BY wi.id
    ) w
    LEFT JOIN LATERAL (
      SELECT a.id,a.establishment_basis_kind,a.assignee_membership_id,
             a.assignee_canonical_person_id,a.assignee_institutional_person_record_id
      FROM atlas.work_allocations a
      WHERE a.organization_id=w.organization_id
        AND a.work_item_id=w.id
        AND a.allocation_role='responsible' AND a.state='active'
      ORDER BY a.allocated_at DESC,a.id DESC LIMIT 1
    ) wa ON true
    LEFT JOIN atlas.organization_memberships om_assignee
      ON om_assignee.id=wa.assignee_membership_id
     AND om_assignee.organization_id=w.organization_id
    LEFT JOIN atlas.institutional_person_records ipr
      ON ipr.id=coalesce(wa.assignee_institutional_person_record_id,
                         om_assignee.institutional_person_record_id)
     AND ipr.organization_id=w.organization_id
    -- Preserve the latest non-active responsible allocation as provenance:
    -- never advertise completed or released responsibility as current.
    LEFT JOIN LATERAL (
      SELECT a.id,a.state,a.establishment_basis_kind,a.assignee_membership_id,
             a.assignee_canonical_person_id,a.assignee_institutional_person_record_id,
             a.allocated_at,a.completed_at,a.released_at
      FROM atlas.work_allocations a
      WHERE a.organization_id=w.organization_id
        AND a.work_item_id=w.id
        AND a.allocation_role='responsible' AND a.state IN ('completed','released')
      ORDER BY a.allocated_at DESC,a.id DESC LIMIT 1
    ) wa_hist ON true
    LEFT JOIN atlas.organization_memberships om_hist
      ON om_hist.id=wa_hist.assignee_membership_id
     AND om_hist.organization_id=w.organization_id
    LEFT JOIN atlas.institutional_person_records ipr_hist
      ON ipr_hist.id=coalesce(wa_hist.assignee_institutional_person_record_id,
                            om_hist.institutional_person_record_id)
     AND ipr_hist.organization_id=w.organization_id
    LEFT JOIN LATERAL (
      SELECT count(*)::integer AS offered_count
      FROM atlas.company_work_responsibility_transfer_offers o
      WHERE o.organization_id=w.organization_id
        AND o.work_item_id=w.id AND o.offer_state='offered'
    ) offers ON true
    LEFT JOIN LATERAL (
      SELECT p.id,p.plan_state,p.responsible_allocation_id,
             p.assignee_membership_id,p.planned_service_date,
             p.first_planned_service_date,p.exposure_service_date,p.rollover_count
      FROM atlas.work_execution_plans p
      WHERE p.organization_id=w.organization_id
        AND p.work_item_id=w.id AND p.plan_state IN ('active','needs_replan')
      ORDER BY p.updated_at DESC,p.id DESC LIMIT 1
    ) ep ON true
    LEFT JOIN LATERAL (
      SELECT p.id,p.plan_state,p.planned_service_date,
             p.first_planned_service_date,p.exposure_service_date,p.rollover_count
      FROM atlas.work_execution_plans p
      WHERE p.organization_id=w.organization_id AND p.work_item_id=w.id
        AND p.plan_state IN ('completed','withdrawn')
      ORDER BY p.updated_at DESC,p.id DESC LIMIT 1
    ) ep_hist ON true
    LEFT JOIN LATERAL (
      SELECT t.earliest_lawful_at,t.hard_finish_at,t.latest_lawful_at
      FROM atlas.work_time_contracts t
      WHERE t.organization_id=w.organization_id AND t.work_item_id=w.id
        AND t.contract_state='active'
      ORDER BY t.created_at DESC,t.id DESC LIMIT 1
    ) tc ON true
    LEFT JOIN LATERAL (
      SELECT count(*)::integer AS event_count
      FROM atlas.work_execution_plan_events e
      WHERE e.organization_id=w.organization_id AND e.work_item_id=w.id
    ) events ON true
    LEFT JOIN LATERAL (
      SELECT count(*)::integer AS open_count
      FROM atlas.work_planning_conflicts c
      WHERE c.organization_id=w.organization_id AND c.work_item_id=w.id
        AND c.state='open'
    ) conflicts ON true
    LEFT JOIN LATERAL (
      SELECT count(*)::integer AS related_count,
        count(*) FILTER (
          WHERE ep.id IS NOT NULL
            AND ep.plan_state='active'
            AND ep.responsible_allocation_id=wa.id
            AND ep.assignee_membership_id=wa.assignee_membership_id
            AND p.source_kind='work_item'
            AND p.source_id=w.id
            AND p.planned_date=ep.exposure_service_date
            AND p.delivery_payload->>'projectionAuthority'='work_execution_plans'
            AND p.delivery_payload->>'managerPlanId'=ep.id::text
            AND p.delivery_payload->>'source'='company_work_employee_plan_projection_v1'
            AND p.delivery_payload->>'canonicalCompanyWorkProjection'='true'
        )::integer AS canonical_count
      FROM atlas.worker_week_projection_sources s
      JOIN atlas.worker_week_projection p ON p.id=s.projection_id
      WHERE s.work_item_id=w.id AND s.source_role='required'
        AND p.organization_id=w.organization_id
        AND wa.id IS NOT NULL
        AND p.organization_membership_id=wa.assignee_membership_id
    ) wp ON true
    LEFT JOIN LATERAL (
      SELECT r.id,r.result_kind,r.reported_at,
             r.reported_by_institutional_person_record_id,
             (SELECT count(*)::integer FROM atlas.work_execution_results tied
              WHERE tied.organization_id=r.organization_id
                AND tied.work_item_id=r.work_item_id
                AND tied.reported_at=r.reported_at) AS timestamp_tie_count
      FROM atlas.work_execution_results r
      WHERE r.organization_id=w.organization_id AND r.work_item_id=w.id
      -- A transaction timestamp may tie across multiple worker reports;
      -- UUID sorting is deterministic, never proof of report chronology.
      ORDER BY r.reported_at DESC,r.id DESC LIMIT 1
    ) lr ON true
    LEFT JOIN atlas.work_result_acceptances ra
      ON ra.execution_result_id=lr.id
     AND ra.organization_id=w.organization_id
     AND ra.work_item_id=w.id
    LEFT JOIN LATERAL (
      SELECT count(*)::integer AS total_count
      FROM atlas.work_execution_results r
      WHERE r.organization_id=w.organization_id AND r.work_item_id=w.id
    ) reports ON true
    LEFT JOIN LATERAL (
      SELECT r.id,r.result_kind,r.reported_at,a.decision,
             a.accepted_at,a.acceptance_kind
      FROM atlas.work_result_acceptances a
      JOIN atlas.work_execution_results r ON r.id=a.execution_result_id
       AND r.organization_id=a.organization_id
       AND r.work_item_id=a.work_item_id
      WHERE a.organization_id=w.organization_id
        AND a.work_item_id=w.id AND a.decision='accepted'
      ORDER BY a.accepted_at DESC,a.id DESC LIMIT 1
    ) ar ON true
    WHERE p_scope='organization' OR w.has_exact_ledger_evidence
    ORDER BY w.id
    LIMIT p_limit
  ) x;

  -- This count is diagnostic for institution-owned work with no CURRENT
  -- native Ledger evidence at all. It does not authorize showing those
  -- Work rows in the selected native Ledger.
  IF NOT v_pilot THEN
  SELECT count(*) INTO v_without_proof
  FROM atlas.work_items wi
  WHERE wi.organization_id=p_organization_id
    AND NOT EXISTS (
      SELECT 1 FROM atlas.company_work_native_ledger_relevance rel
      WHERE rel.organization_id=wi.organization_id
        AND rel.work_item_id=wi.id
        AND rel.attribution_state='active'
        AND (rel.evidence_kind in ('owner_attested','participant_attested')
          OR (rel.evidence_kind='source_verified' AND EXISTS (
            SELECT 1 FROM atlas.company_work_native_ledger_exact_source_v1(
              rel.work_item_id,rel.ledger_id
            ) proof
            WHERE proof.source_schema=rel.source_schema
              AND proof.source_table=rel.source_table
              AND proof.source_id=rel.source_id
          )))
    );

  END IF;

  RETURN jsonb_build_object(
    'contractVersion','company_work_accountability_native_ledger_v1',
    'organizationId',p_organization_id,
    'selectedNativeLedgerId',p_ledger_id,
    'scopeMode',p_scope,
    'scopeRule',CASE WHEN p_scope='native_ledger'
      THEN 'only_currently_proven_exact_native_ledger_relevance'
      ELSE 'explicit_organization_accountability_not_ledger_attribution' END,
    'items',v_items,
    'pageLimit',p_limit,
    'nextAfterWorkItemId',v_last_id,
    'organizationWorkWithoutAnyCurrentNativeLedgerEvidenceCount',v_without_proof,
    'facts',jsonb_build_object(
      'workOwnedByOrganization',true,
      'reportIsNotAcceptance',true,
      'managerDoesNotImpersonateWorker',true,
      'projectionIsNotProofWorkerViewed',true,
      'projectionIsNotExecutionLease',true,
      'principalClockEscalationNotRequired',true,
      'privatePersonalAtlasNotRead',true,
      'noNewResponsibilityOrPlanCreated',true,
      'sortPriorityNotInvented',true
    )
  ) || CASE WHEN v_pilot THEN jsonb_build_object(
    'authorityKind','institutional_pilot_operational_read','organizationWideReadPermitted',false)
    ELSE '{}'::jsonb END;
END
$function$;
CREATE FUNCTION atlas.company_work_connected_person_choices_core_internal_v1(p_organization_id uuid, p_ledger_id uuid, p_limit integer, p_after_person_id uuid, p_pilot boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_owner uuid;
  v_items jsonb:='[]'::jsonb;
  v_next uuid;
  v_has_more boolean:=false;
  v_pilot boolean:=false;
begin
  v_pilot:=p_pilot IS TRUE;
  IF v_pilot THEN
    IF NOT atlas.is_institutional_pilot_routing_internal_v1(p_organization_id,p_ledger_id) THEN
      RAISE EXCEPTION 'Exact pilot Ledger required' USING ERRCODE='42501';
    END IF;
    v_owner:=atlas.pilot_or_legacy_work_operation_actor_internal_v1(p_organization_id,p_ledger_id,'work.read',false);
  ELSE
    IF atlas.is_institutional_pilot_routing_internal_v1(p_organization_id,p_ledger_id) THEN RAISE EXCEPTION 'Pilot requires exact operational read' USING ERRCODE='42501'; END IF;
    v_owner:=atlas.company_work_native_ledger_owner_self_v1(
      p_organization_id,p_ledger_id);
  END IF;
  if p_limit is null or p_limit not between 1 and 100 then
    raise exception 'Connection page size must be between 1 and 100'
      using errcode='22023';
  end if;
  select coalesce(jsonb_agg(jsonb_build_object(
    'canonicalRealityPersonId',page.id,
    'displayName',page.display_name,
    'nativeLedgerSeatState','active_participation_only'
  ) order by page.id),'[]'::jsonb) into v_items
  from (
    select distinct e.id,e.display_name
    from ledger.seats seat
    join reality.entities e on e.id=seat.person_entity_id
    where seat.ledger_id=p_ledger_id
      and seat.seat_state='active' and seat.ended_at is null
      and e.entity_kind='person' and e.identity_state='canonical'
      and (p_after_person_id is null or e.id>p_after_person_id)
    order by e.id
    limit p_limit
  ) page;
  if jsonb_array_length(v_items)>0 then
    v_next:=(v_items->(jsonb_array_length(v_items)-1)
      ->>'canonicalRealityPersonId')::uuid;
    select exists(
      select 1 from ledger.seats seat
      join reality.entities e on e.id=seat.person_entity_id
      where seat.ledger_id=p_ledger_id
        and seat.seat_state='active' and seat.ended_at is null
        and e.entity_kind='person' and e.identity_state='canonical'
        and e.id>v_next
    ) into v_has_more;
  end if;
  return jsonb_build_object(
    'ok',true,'contractVersion','company_work_connected_person_choices_v1',
    'organizationId',p_organization_id,'ledgerId',p_ledger_id,
    'viewerPersonId',v_owner,'items',v_items,
    'hasMore',v_has_more,
    'nextPersonId',case when v_has_more then v_next else null end,
    'seatIsNotEmployeeOrFinanceAuthority',true) ||
    CASE WHEN v_pilot THEN jsonb_build_object(
      'authorityKind','institutional_pilot_operational_read',
      'standingAssignmentPermitted',
        atlas.pilot_operation_relation_internal_v1(p_organization_id,p_ledger_id,v_owner,'work.create') IS NOT NULL
        AND atlas.pilot_operation_relation_internal_v1(p_organization_id,p_ledger_id,v_owner,'work.assign') IS NOT NULL)
    ELSE '{}'::jsonb END;
end
$function$;
REVOKE ALL ON FUNCTION atlas.company_work_connected_person_choices_core_internal_v1(uuid,uuid,integer,uuid,boolean) FROM PUBLIC,anon,authenticated,service_role;
CREATE OR REPLACE FUNCTION atlas.company_work_connected_person_choices_owner_self_api_v1(p_organization_id uuid,p_ledger_id uuid,p_limit integer DEFAULT 100,p_after_person_id uuid DEFAULT NULL)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=''
AS $fn$
 SELECT atlas.company_work_connected_person_choices_core_internal_v1(p_organization_id,p_ledger_id,p_limit,p_after_person_id,false);
$fn$;
CREATE FUNCTION public.company_work_connected_person_choices_operational_self_api_v1(p_organization_id uuid,p_ledger_id uuid,p_limit integer DEFAULT 100,p_after_person_id uuid DEFAULT NULL)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path=''
AS $fn$
 SELECT atlas.company_work_connected_person_choices_core_internal_v1(p_organization_id,p_ledger_id,p_limit,p_after_person_id,true);
$fn$;
REVOKE ALL ON FUNCTION public.company_work_connected_person_choices_operational_self_api_v1(uuid,uuid,integer,uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.company_work_connected_person_choices_operational_self_api_v1(uuid,uuid,integer,uuid) TO authenticated;

-- SOURCE standing scope choices; commit 8cec9c4389b2063eb1b8f3b4ae5c28178a34f15c; candidates/shared_atlas_pilot_governor_encounter_v1/standing_choices.sql; blob 718e3ffb10a5944d9b8ac7d797ec76a8d06fa001
-- Exact preimage from the already accepted held operational source, not live root.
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

-- SOURCE connection management; commit 8cec9c4389b2063eb1b8f3b4ae5c28178a34f15c; candidates/shared_atlas_pilot_governor_encounter_v1/connection_management.sql; blob c50bb2741d6525803fcb27e921fbbc25abe80693
-- Held sender-side encounter, exact pilot only. No directory or account lookup.
CREATE FUNCTION public.read_institutional_pilot_connection_management_self_api_v1(p_organization_id uuid,p_ledger_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=''
AS $fn$
DECLARE v_actor uuid; v_propose boolean; v_withdraw boolean; v_standing boolean; v_revoke boolean; v_items jsonb;
BEGIN
 IF NOT atlas.is_institutional_pilot_routing_internal_v1(p_organization_id,p_ledger_id) THEN
  RAISE EXCEPTION 'Pilot management unavailable' USING ERRCODE='42501'; END IF;
 PERFORM atlas.existing_person_claim_signed_actor_v1();
 v_actor:=atlas.current_person_id_v1();
 v_propose:=atlas.pilot_operation_relation_internal_v1(p_organization_id,p_ledger_id,v_actor,'ledger.connection.propose') IS NOT NULL;
 v_withdraw:=atlas.pilot_operation_relation_internal_v1(p_organization_id,p_ledger_id,v_actor,'ledger.connection.withdraw') IS NOT NULL;
 v_standing:=atlas.pilot_operation_relation_internal_v1(p_organization_id,p_ledger_id,v_actor,'work.standing.propose') IS NOT NULL;
 v_revoke:=atlas.pilot_operation_relation_internal_v1(p_organization_id,p_ledger_id,v_actor,'work.standing.revoke') IS NOT NULL;
 IF NOT(v_propose OR v_withdraw OR v_standing OR v_revoke) THEN
  RAISE EXCEPTION 'Pilot management unavailable' USING ERRCODE='42501'; END IF;
 -- Only this actor's existing pending, unexpired proposals. No arbitrary
 -- recipient identity discovery and no private contact or Auth data.
 SELECT coalesce(jsonb_agg(jsonb_build_object('inviteId',i.id,'recipientPersonId',i.recipient_person_id,
  'recipientName',e.display_name,'terms',i.terms,'expiresAt',i.expires_at,'state',i.state)
  ORDER BY i.created_at,i.id),'[]'::jsonb) INTO v_items
 FROM atlas.native_ledger_person_connection_invites i JOIN reality.entities e ON e.id=i.recipient_person_id
 WHERE (v_propose OR v_withdraw) AND i.organization_id=p_organization_id AND i.ledger_id=p_ledger_id
 AND i.proposer_person_id=v_actor AND i.state='pending' AND i.expires_at>now()
 AND e.entity_kind='person' AND e.identity_state='canonical';
 RETURN jsonb_build_object('ok',true,'contractVersion','institutional_pilot_connection_management_v1',
 'organizationId',p_organization_id,'ledgerId',p_ledger_id,'actorPersonId',v_actor,
 'canProposeConnection',v_propose,'canWithdrawConnection',v_withdraw,'canProposeStanding',v_standing,
 'canRevokeStanding',v_revoke,'pendingInvitations',v_items);
END;
$fn$;
REVOKE ALL ON FUNCTION public.read_institutional_pilot_connection_management_self_api_v1(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.read_institutional_pilot_connection_management_self_api_v1(uuid,uuid) TO authenticated;

COMMIT;
