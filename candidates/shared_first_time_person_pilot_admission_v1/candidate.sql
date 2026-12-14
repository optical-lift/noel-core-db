-- HELD SOURCE ONLY. First-time verified human admission, not enrollment,
-- employment, Personal Atlas entitlement, or a replacement for existing claims.
BEGIN;
CREATE TABLE atlas.first_time_person_admission_cases (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 approval_id uuid NOT NULL UNIQUE,
 approval_source text NOT NULL CHECK(length(btrim(approval_source)) BETWEEN 1 AND 1000),
 identity_resolution_source text NOT NULL CHECK(length(btrim(identity_resolution_source)) BETWEEN 1 AND 1000),
 applicant_auth_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT,
 verified_email_snapshot text NOT NULL CHECK(verified_email_snapshot=lower(btrim(verified_email_snapshot))
   AND length(verified_email_snapshot) BETWEEN 3 AND 320
   AND verified_email_snapshot ~ '^[^[:space:]@]+@[^[:space:]@]+[.][^[:space:]@]+$'),
 reviewed_name text NOT NULL CHECK(length(btrim(reviewed_name)) BETWEEN 1 AND 240),
 reviewer_auth_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT,
 reviewer_person_id uuid NOT NULL REFERENCES reality.entities(id) ON DELETE RESTRICT,
 review_method text NOT NULL CHECK(review_method IN ('verified_in_person','verified_video_call')),
 case_state text NOT NULL DEFAULT 'approved' CHECK(case_state IN ('approved','accepted','declined','withdrawn')),
 created_at timestamptz NOT NULL DEFAULT now(),
 expires_at timestamptz NOT NULL,
 decided_at timestamptz,
 admitted_person_id uuid REFERENCES reality.entities(id) ON DELETE RESTRICT,
 binding_id uuid REFERENCES reality.auth_person_bindings(id) ON DELETE RESTRICT,
 compatibility_principal_id uuid REFERENCES atlas.principals(id) ON DELETE RESTRICT,
 home_timezone text,
 CHECK(applicant_auth_id<>reviewer_auth_id),
 CHECK(expires_at>created_at),
 CHECK((case_state='approved' AND decided_at IS NULL AND admitted_person_id IS NULL
        AND binding_id IS NULL AND compatibility_principal_id IS NULL AND home_timezone IS NULL)
    OR (case_state='accepted' AND decided_at IS NOT NULL AND decided_at<expires_at AND admitted_person_id IS NOT NULL
        AND binding_id IS NOT NULL AND compatibility_principal_id IS NOT NULL AND home_timezone IS NOT NULL)
    OR (case_state IN ('declined','withdrawn') AND decided_at IS NOT NULL AND admitted_person_id IS NULL
        AND binding_id IS NULL AND compatibility_principal_id IS NULL AND home_timezone IS NULL))
);
CREATE UNIQUE INDEX first_time_person_admission_one_open_or_accepted_v1
 ON atlas.first_time_person_admission_cases(applicant_auth_id)
 WHERE case_state IN ('approved','accepted');
ALTER TABLE atlas.first_time_person_admission_cases ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE atlas.first_time_person_admission_cases FROM PUBLIC,anon,authenticated,service_role;

-- An independent already established practitioner may review; the separate
-- source custodian decides whether the evidence actually warrants NEW identity.
-- No ordinary user can invoke the approval writer or supply their own reviewer.
CREATE FUNCTION atlas.first_time_person_reviewer_current_internal_v1(p_auth uuid,p_person uuid)
RETURNS boolean LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=''
AS $fn$
BEGIN
 IF p_auth IS NULL OR p_person IS NULL OR
   (SELECT count(*) FROM reality.auth_person_bindings b WHERE b.auth_user_id=p_auth
      AND b.binding_state='active' AND b.retired_at IS NULL)<>1 THEN RETURN false; END IF;
 PERFORM 1 FROM auth.users u JOIN reality.auth_person_bindings b ON b.auth_user_id=u.id
 JOIN reality.entities e ON e.id=b.person_entity_id
 JOIN atlas.implementation_practitioners p ON p.human_user_id=u.id
 WHERE u.id=p_auth AND u.deleted_at IS NULL AND u.email_confirmed_at IS NOT NULL
 AND NOT coalesce(u.is_anonymous,false) AND (u.banned_until IS NULL OR u.banned_until<=clock_timestamp())
 AND b.binding_state='active' AND b.retired_at IS NULL
 AND e.id=p_person AND e.entity_kind='person' AND e.identity_state='canonical'
 AND p.status='active' AND p.ended_at IS NULL FOR SHARE OF u,b,e,p;
 RETURN FOUND;
END;
$fn$;

-- Conservative conflict guard, NOT a name/email matching identity resolver.
-- A possible existing route must return to existing identity/claim review.
CREATE FUNCTION atlas.first_time_person_conflict_internal_v1(p_auth uuid,p_email text)
RETURNS boolean LANGUAGE sql STABLE SECURITY INVOKER SET search_path=''
AS $fn$
 SELECT EXISTS(SELECT 1 FROM reality.auth_person_bindings b WHERE b.auth_user_id=p_auth)
 OR EXISTS(SELECT 1 FROM atlas.person_auth_credentials c WHERE c.auth_user_id=p_auth)
 OR EXISTS(SELECT 1 FROM atlas.principals p WHERE p.user_id=p_auth)
 OR EXISTS(SELECT 1 FROM atlas.organization_memberships m WHERE m.user_id=p_auth)
 OR EXISTS(SELECT 1 FROM atlas.person_sign_in_emails e WHERE e.auth_user_id=p_auth OR e.normalized_email=p_email)
 OR EXISTS(SELECT 1 FROM atlas.existing_person_auth_claim_cases c
   WHERE c.claimant_auth_user_id=p_auth OR (c.proposed_email=p_email AND c.case_state IN ('prepared','accepted','approved','completed')))
 OR EXISTS(SELECT 1 FROM reality.contact_routes r JOIN reality.entities e ON e.id=r.entity_id
   WHERE e.entity_kind='person' AND e.identity_state IN ('canonical','disputed')
   AND r.route_kind='email' AND r.route_state IN ('observed','verified','suppressed')
   AND (lower(btrim(r.route_value))=p_email OR lower(btrim(r.normalized_value))=p_email));
$fn$;

-- Only a separately authorized source custodian can record an independently
-- adjudicated first-time identity. References must resolve in approval custody
-- outside this candidate; an arbitrary string is never end-user authority.
CREATE FUNCTION atlas.prepare_first_time_person_admission_internal_v1(
 p_approval_id uuid,p_approval_source text,p_identity_resolution_source text,p_applicant_auth uuid,
 p_reviewed_name text,p_reviewer_auth uuid,p_reviewer_person uuid,p_review_method text,p_expires_at timestamptz
) RETURNS jsonb LANGUAGE plpgsql SECURITY INVOKER SET search_path=''
AS $fn$
DECLARE v_case atlas.first_time_person_admission_cases%ROWTYPE; v_email text;
BEGIN
 IF p_approval_id IS NULL OR p_approval_source IS NULL OR length(btrim(p_approval_source)) NOT BETWEEN 1 AND 1000
 OR p_identity_resolution_source IS NULL OR length(btrim(p_identity_resolution_source)) NOT BETWEEN 1 AND 1000
 OR p_applicant_auth IS NULL OR p_reviewed_name IS NULL OR length(btrim(p_reviewed_name)) NOT BETWEEN 1 AND 240
 OR p_reviewer_auth IS NULL OR p_reviewer_person IS NULL OR p_applicant_auth=p_reviewer_auth
 OR p_review_method IS NULL OR p_review_method NOT IN ('verified_in_person','verified_video_call')
 OR p_expires_at IS NULL THEN RAISE EXCEPTION 'Exact independent identity admission evidence required' USING ERRCODE='22023'; END IF;
 SELECT lower(btrim(u.email)) INTO v_email FROM auth.users u
 WHERE u.id=p_applicant_auth AND u.deleted_at IS NULL AND u.email_confirmed_at IS NOT NULL
 AND NOT coalesce(u.is_anonymous,false) AND (u.banned_until IS NULL OR u.banned_until<=clock_timestamp())
 FOR UPDATE;
 IF NOT FOUND OR v_email IS NULL OR NOT atlas.first_time_person_reviewer_current_internal_v1(p_reviewer_auth,p_reviewer_person)
 THEN RAISE EXCEPTION 'Admission unavailable' USING ERRCODE='42501'; END IF;
 SELECT * INTO v_case FROM atlas.first_time_person_admission_cases c WHERE c.approval_id=p_approval_id FOR UPDATE;
 IF FOUND THEN
  IF v_case.applicant_auth_id IS DISTINCT FROM p_applicant_auth OR v_case.verified_email_snapshot IS DISTINCT FROM v_email
  OR v_case.approval_source IS DISTINCT FROM btrim(p_approval_source)
  OR v_case.identity_resolution_source IS DISTINCT FROM btrim(p_identity_resolution_source)
  OR v_case.reviewed_name IS DISTINCT FROM btrim(p_reviewed_name)
  OR v_case.reviewer_auth_id IS DISTINCT FROM p_reviewer_auth OR v_case.reviewer_person_id IS DISTINCT FROM p_reviewer_person
  OR v_case.review_method IS DISTINCT FROM p_review_method OR v_case.expires_at IS DISTINCT FROM p_expires_at
  THEN RAISE EXCEPTION 'Approval already used for different evidence' USING ERRCODE='23505'; END IF;
  RETURN jsonb_build_object('ok',true,'caseId',v_case.id,'state',v_case.case_state,'idempotent',true);
 END IF;
 IF p_expires_at<=clock_timestamp() OR p_expires_at>clock_timestamp()+interval '30 days'
 OR atlas.first_time_person_conflict_internal_v1(p_applicant_auth,v_email)
 THEN RAISE EXCEPTION 'Admission requires identity review' USING ERRCODE='42501'; END IF;
 INSERT INTO atlas.first_time_person_admission_cases(approval_id,approval_source,identity_resolution_source,
 applicant_auth_id,verified_email_snapshot,reviewed_name,reviewer_auth_id,reviewer_person_id,review_method,expires_at)
 VALUES(p_approval_id,btrim(p_approval_source),btrim(p_identity_resolution_source),p_applicant_auth,v_email,
 btrim(p_reviewed_name),p_reviewer_auth,p_reviewer_person,p_review_method,p_expires_at)
 RETURNING * INTO v_case;
 RETURN jsonb_build_object('ok',true,'caseId',v_case.id,'state',v_case.case_state,'idempotent',false);
END;
$fn$;

CREATE FUNCTION atlas.withdraw_first_time_person_admission_internal_v1(p_case uuid)
RETURNS boolean LANGUAGE plpgsql SECURITY INVOKER SET search_path=''
AS $fn$
BEGIN
 UPDATE atlas.first_time_person_admission_cases SET case_state='withdrawn',decided_at=clock_timestamp()
 WHERE id=p_case AND case_state='approved';
 RETURN FOUND;
END;
$fn$;

-- Reuse the existing fresh, verified provider session gate; lock exact Auth
-- and session rows so concurrent revocation cannot be ignored during binding.
CREATE FUNCTION atlas.first_time_person_signed_actor_internal_v1()
RETURNS uuid LANGUAGE plpgsql SECURITY INVOKER SET search_path=''
AS $fn$
DECLARE v_actor uuid:=atlas.existing_person_claim_signed_actor_v1();
BEGIN
 PERFORM 1 FROM auth.users u JOIN auth.sessions s ON s.user_id=u.id
 WHERE u.id=v_actor AND u.deleted_at IS NULL AND u.email_confirmed_at IS NOT NULL
 AND NOT coalesce(u.is_anonymous,false) AND (u.banned_until IS NULL OR u.banned_until<=clock_timestamp())
 AND s.id::text=auth.jwt()->>'session_id'
 AND (s.not_after IS NULL OR s.not_after>clock_timestamp()) FOR UPDATE OF u FOR SHARE OF s;
 IF NOT FOUND THEN RAISE EXCEPTION 'Admission unavailable' USING ERRCODE='42501'; END IF;
 RETURN v_actor;
END;
$fn$;

CREATE FUNCTION public.read_first_time_person_admission_self_api_v1(p_case uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $fn$
DECLARE v_actor uuid:=atlas.first_time_person_signed_actor_internal_v1();
 v_case atlas.first_time_person_admission_cases%ROWTYPE;
BEGIN
 SELECT c.* INTO v_case FROM atlas.first_time_person_admission_cases c
 JOIN auth.users u ON u.id=c.applicant_auth_id
 WHERE c.id=p_case AND c.applicant_auth_id=v_actor AND c.case_state='approved'
 AND c.verified_email_snapshot=lower(btrim(u.email)) AND c.expires_at>clock_timestamp() FOR SHARE OF c;
 IF NOT FOUND OR NOT atlas.first_time_person_reviewer_current_internal_v1(v_case.reviewer_auth_id,v_case.reviewer_person_id)
 OR atlas.first_time_person_conflict_internal_v1(v_actor,v_case.verified_email_snapshot)
 THEN RAISE EXCEPTION 'Admission unavailable' USING ERRCODE='42501'; END IF;
 RETURN jsonb_build_object('ok',true,'caseId',v_case.id,'reviewedName',v_case.reviewed_name,
 'expiresAt',v_case.expires_at,'purchaseRequired',false,'ledgerParticipationGranted',false);
END;
$fn$;

CREATE FUNCTION public.respond_first_time_person_admission_self_api_v1(p_case uuid,p_decision text,p_timezone text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $fn$
DECLARE v_actor uuid:=atlas.first_time_person_signed_actor_internal_v1();
 v_case atlas.first_time_person_admission_cases%ROWTYPE; v_email text; v_person uuid; v_binding uuid;
 v_principal uuid; v_personal uuid; v_time timestamptz; v_basis jsonb;
BEGIN
 IF p_decision IS NULL OR p_decision NOT IN ('accept','decline') THEN
  RAISE EXCEPTION 'Explicit decision required' USING ERRCODE='22023'; END IF;
 SELECT lower(btrim(u.email)) INTO v_email FROM auth.users u WHERE u.id=v_actor;
 SELECT * INTO v_case FROM atlas.first_time_person_admission_cases c
 WHERE c.id=p_case AND c.applicant_auth_id=v_actor AND c.verified_email_snapshot=v_email FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Admission unavailable' USING ERRCODE='42501'; END IF;
 IF v_case.case_state='declined' AND p_decision='decline' THEN
  RETURN jsonb_build_object('ok',true,'caseId',p_case,'state','declined','idempotent',true);
 END IF;
 IF v_case.case_state='accepted' AND p_decision='accept' THEN
  IF p_timezone IS DISTINCT FROM v_case.home_timezone OR NOT EXISTS(
    SELECT 1 FROM reality.auth_person_bindings b JOIN reality.entities e ON e.id=b.person_entity_id
    JOIN personal.atlases a ON a.person_entity_id=e.id AND a.native AND a.atlas_state='active'
    JOIN atlas.principals p ON p.person_id=e.id AND p.id=v_case.compatibility_principal_id AND p.status='active'
    WHERE b.id=v_case.binding_id AND b.auth_user_id=v_actor AND b.person_entity_id=v_case.admitted_person_id
    AND b.binding_state='active' AND b.retired_at IS NULL AND e.entity_kind='person' AND e.identity_state='canonical')
  THEN RAISE EXCEPTION 'Admission unavailable' USING ERRCODE='42501'; END IF;
  RETURN jsonb_build_object('ok',true,'caseId',p_case,'state','accepted','personId',v_case.admitted_person_id,'idempotent',true,
   'ledgerParticipationGranted',false,'paidEntitlementGranted',false);
 END IF;
 v_time:=clock_timestamp();
 IF v_case.case_state<>'approved' OR v_case.expires_at<=v_time THEN
  RAISE EXCEPTION 'Admission unavailable' USING ERRCODE='42501'; END IF;
 IF p_decision='decline' THEN
  UPDATE atlas.first_time_person_admission_cases SET case_state='declined',decided_at=v_time WHERE id=p_case;
  RETURN jsonb_build_object('ok',true,'caseId',p_case,'state','declined','idempotent',false);
 END IF;
 IF p_timezone IS NULL OR NOT EXISTS(SELECT 1 FROM pg_catalog.pg_timezone_names WHERE name=p_timezone)
 THEN RAISE EXCEPTION 'Select a valid time zone' USING ERRCODE='22023'; END IF;
 IF NOT atlas.first_time_person_reviewer_current_internal_v1(v_case.reviewer_auth_id,v_case.reviewer_person_id)
 OR atlas.first_time_person_conflict_internal_v1(v_actor,v_email)
 THEN RAISE EXCEPTION 'Admission requires identity review' USING ERRCODE='42501'; END IF;
 v_time:=clock_timestamp();
 IF v_case.expires_at<=v_time THEN RAISE EXCEPTION 'Admission unavailable' USING ERRCODE='42501'; END IF;
 v_person:=gen_random_uuid(); v_binding:=gen_random_uuid();
 v_basis:=jsonb_build_object('source','first_time_person_admission_v1','caseId',p_case,
  'approvalId',v_case.approval_id,'reviewerPersonId',v_case.reviewer_person_id,
  'recipientAcceptedAt',v_time,'reviewMethod',v_case.review_method);
 -- Native identity is born only after independent adjudication and signed consent.
 INSERT INTO reality.entities(id,stable_key,entity_kind,display_name,identity_state,metadata)
 VALUES(v_person,'person:'||v_person::text,'person',v_case.reviewed_name,'canonical',v_basis);
 -- Same UUID / binding UUID in existing compatibility carriers: no second
 -- independently identified human. Existing operational reader requires Principal.
 INSERT INTO atlas.people(id,display_name,metadata) VALUES(v_person,v_case.reviewed_name,v_basis);
 INSERT INTO atlas.person_auth_credentials(id,person_id,auth_user_id,bound_at,provenance)
 VALUES(v_binding,v_person,v_actor,v_time,v_basis);
 INSERT INTO reality.auth_person_bindings(id,auth_user_id,person_entity_id,bound_at,binding_basis)
 VALUES(v_binding,v_actor,v_person,v_time,v_basis);
 INSERT INTO atlas.person_sign_in_emails(person_id,auth_user_id,normalized_email,verification_state,
  sign_in_transport,preferred,verified_at,verified_proof_receipt)
 VALUES(v_person,v_actor,v_email,'verified','primary_auth',true,v_time,'verified-auth-session:first-time-person:'||p_case::text);
 INSERT INTO atlas.principals(user_id,person_id,stable_key,name,home_timezone,status,metadata)
 VALUES(v_actor,v_person,'person:'||v_actor::text,v_case.reviewed_name,p_timezone,'active',
  v_basis||jsonb_build_object('compatibilityCarrierOnly',true))
 RETURNING id INTO v_principal;
 -- Existing binding trigger owns Personal Atlas identity creation; no extra writer.
 SELECT a.id INTO STRICT v_personal FROM personal.atlases a WHERE a.person_entity_id=v_person AND a.native AND a.atlas_state='active';
 IF atlas.current_person_id_v1() IS DISTINCT FROM v_person OR atlas.current_principal_id_v1() IS DISTINCT FROM v_principal
 OR EXISTS(SELECT 1 FROM ledger.seats s WHERE s.person_entity_id=v_person)
 OR EXISTS(SELECT 1 FROM atlas.principal_ledger_authorities a WHERE a.principal_id=v_principal)
 OR EXISTS(SELECT 1 FROM atlas.personal_atlas_access_grants g WHERE g.principal_id=v_principal)
 OR EXISTS(SELECT 1 FROM atlas.organization_memberships m WHERE m.person_id=v_person OR m.user_id=v_actor)
 OR EXISTS(SELECT 1 FROM atlas.households h WHERE h.principal_id=v_principal)
 THEN RAISE EXCEPTION 'Admission postcondition failed' USING ERRCODE='23514'; END IF;
 UPDATE atlas.first_time_person_admission_cases SET case_state='accepted',decided_at=v_time,
 admitted_person_id=v_person,binding_id=v_binding,compatibility_principal_id=v_principal,home_timezone=p_timezone
 WHERE id=p_case;
 RETURN jsonb_build_object('ok',true,'caseId',p_case,'state','accepted','personId',v_person,
  'personalAtlasId',v_personal,'idempotent',false,'ledgerParticipationGranted',false,'paidEntitlementGranted',false);
END;
$fn$;

REVOKE ALL ON FUNCTION atlas.first_time_person_reviewer_current_internal_v1(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION atlas.first_time_person_conflict_internal_v1(uuid,text) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION atlas.prepare_first_time_person_admission_internal_v1(uuid,text,text,uuid,text,uuid,uuid,text,timestamptz) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION atlas.withdraw_first_time_person_admission_internal_v1(uuid) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION atlas.first_time_person_signed_actor_internal_v1() FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.read_first_time_person_admission_self_api_v1(uuid) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.respond_first_time_person_admission_self_api_v1(uuid,text,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.read_first_time_person_admission_self_api_v1(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.respond_first_time_person_admission_self_api_v1(uuid,text,text) TO authenticated;
-- Ordinary verified entry before a Person exists. Exact Auth and verified
-- email snapshot are the scope; a caller cannot name a different Person.
CREATE FUNCTION public.next_first_time_person_admission_self_api_v1()
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $fn$
DECLARE v_actor uuid:=atlas.first_time_person_signed_actor_internal_v1();
 v_case atlas.first_time_person_admission_cases%ROWTYPE; v_email text;
BEGIN
 SELECT lower(btrim(u.email)) INTO v_email FROM auth.users u WHERE u.id=v_actor;
 SELECT c.* INTO v_case FROM atlas.first_time_person_admission_cases c
 WHERE c.applicant_auth_id=v_actor AND c.verified_email_snapshot=v_email
 AND c.case_state='approved' AND c.expires_at>clock_timestamp() FOR SHARE;
 IF NOT FOUND THEN
  RETURN jsonb_build_object('ok',true,'contractVersion','first_time_person_discovery_v1','state','none','admission',null);
 END IF;
 -- A conflict is not the same as having no pending case. Do not disclose
 -- any competing identity or other case evidence.
 IF NOT atlas.first_time_person_reviewer_current_internal_v1(v_case.reviewer_auth_id,v_case.reviewer_person_id)
 OR atlas.first_time_person_conflict_internal_v1(v_actor,v_email)
 THEN RETURN jsonb_build_object('ok',true,'contractVersion','first_time_person_discovery_v1',
  'state','review_required','admission',null); END IF;
 IF v_case.expires_at<=clock_timestamp() THEN
  RETURN jsonb_build_object('ok',true,'contractVersion','first_time_person_discovery_v1','state','none','admission',null);
 END IF;
 RETURN jsonb_build_object('ok',true,'contractVersion','first_time_person_discovery_v1','state','pending',
  'admission',jsonb_build_object('caseId',v_case.id,'reviewedName',v_case.reviewed_name,'expiresAt',v_case.expires_at));
END;
$fn$;
REVOKE ALL ON FUNCTION public.next_first_time_person_admission_self_api_v1() FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.next_first_time_person_admission_self_api_v1() TO authenticated;
COMMIT;
