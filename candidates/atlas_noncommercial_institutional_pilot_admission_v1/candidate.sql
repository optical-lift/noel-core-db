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
BEGIN
 SELECT * INTO v_case FROM atlas.implementation_cases c WHERE c.id=p_case_id
 AND c.case_origin='institutional_pilot' AND c.pilot_sponsor_auth_id=auth.uid()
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
BEGIN
 IF p_decision IS NULL OR p_decision NOT IN ('accept','decline') THEN
  RAISE EXCEPTION 'Explicit pilot decision required' USING ERRCODE='22023';
 END IF;
 v_decision:=CASE WHEN p_decision='accept' THEN 'accepted' ELSE 'declined' END;
 SELECT * INTO v_case FROM atlas.implementation_cases c WHERE c.id=p_case_id
 AND c.case_origin='institutional_pilot' AND c.pilot_sponsor_auth_id=auth.uid() FOR UPDATE;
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
-- No client wrapper yet. Source-custody/privacy review and independent signed
-- execution must precede application admission. The installed read-only
-- activation preflight and native activation guard remain unchanged.
COMMIT;
