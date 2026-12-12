-- Canonical production-source prerequisites, independently checked.
-- Production promotion preflight. This contains canonical object requirements,
-- not a historical clone-execution approval or a migration release grant.
DO $radio_canonical_prerequisites$
BEGIN
 IF to_regprocedure('atlas.current_person_for_private_course_v1()') IS NULL THEN
  RAISE EXCEPTION 'Radio prerequisite missing: signed current-Person resolver';
 END IF;
 IF to_regprocedure('atlas.reality_access_self_api_v1()') IS NULL THEN
  RAISE EXCEPTION 'Radio prerequisite missing: current Reality session resolver';
 END IF;
 IF to_regclass('reality.entities') IS NULL THEN
  RAISE EXCEPTION 'Radio prerequisite missing: canonical Reality entities';
 END IF;
 IF to_regclass('reality.auth_person_bindings') IS NULL THEN
  RAISE EXCEPTION 'Radio prerequisite missing: canonical Auth-to-Person bindings';
 END IF;
 IF to_regclass('reality.responsibility_relations') IS NULL THEN
  RAISE EXCEPTION 'Radio prerequisite missing: canonical responsibility relations';
 END IF;
 IF to_regprocedure('reality.resolve_responsibility_relation_v1(uuid,text,text,text,uuid,text,jsonb)') IS NULL THEN
  RAISE EXCEPTION 'Radio prerequisite missing: canonical responsibility resolver';
 END IF;
 IF to_regclass('ledger.ledgers') IS NULL THEN
  RAISE EXCEPTION 'Radio prerequisite missing: canonical institutional Ledgers';
 END IF;
 IF to_regclass('wnph.historical_works') IS NULL THEN
  RAISE EXCEPTION 'Radio prerequisite missing: WNPH Works';
 END IF;
 IF to_regclass('wnph.expressions') IS NULL THEN
  RAISE EXCEPTION 'Radio prerequisite missing: WNPH Expressions';
 END IF;
 IF to_regclass('wnph.manifestations') IS NULL THEN
  RAISE EXCEPTION 'Radio prerequisite missing: WNPH Manifestations';
 END IF;
 IF to_regclass('wnph.expression_manifestations') IS NULL THEN
  RAISE EXCEPTION 'Radio prerequisite missing: WNPH Expression-to-Manifestation correspondence';
 END IF;
 IF to_regclass('wnph.rights_components') IS NULL THEN
  RAISE EXCEPTION 'Radio prerequisite missing: WNPH rights components';
 END IF;
 IF to_regclass('wnph.rights_determinations') IS NULL THEN
  RAISE EXCEPTION 'Radio prerequisite missing: WNPH rights determinations';
 END IF;
 IF to_regclass('transcript_core.assets') IS NULL THEN
  RAISE EXCEPTION 'Radio prerequisite missing: Transcript Core assets';
 END IF;
 IF to_regclass('transcript_core.productions') IS NULL THEN
  RAISE EXCEPTION 'Radio prerequisite missing: Transcript Core productions';
 END IF;
 IF to_regclass('transcript_core.production_masters') IS NULL THEN
  RAISE EXCEPTION 'Radio prerequisite missing: Transcript Core production masters';
 END IF;
 IF to_regclass('transcript_core.delivery_profiles') IS NULL THEN
  RAISE EXCEPTION 'Radio prerequisite missing: Transcript Core delivery profiles';
 END IF;
 IF to_regclass('transcript_core.delivery_packages') IS NULL THEN
  RAISE EXCEPTION 'Radio prerequisite missing: Transcript Core delivery packages';
 END IF;
 IF to_regclass('transcript_core.delivery_package_artifacts') IS NULL THEN
  RAISE EXCEPTION 'Radio prerequisite missing: Transcript Core verified delivery-artifact binding';
 END IF;
 IF to_regprocedure('transcript_core.complete_verified_listening_with_job_internal_v1(uuid,uuid,integer,uuid,text,jsonb,jsonb,jsonb,uuid,integer,uuid)') IS NULL THEN
  RAISE EXCEPTION 'Radio prerequisite missing: assignment-fenced Transcript Core completion';
 END IF;
 IF to_regprocedure('transcript_core.require_outbound_assignment_revision_v1(uuid,uuid,uuid)') IS NULL THEN
  RAISE EXCEPTION 'Radio prerequisite missing: current outbound assignment fence';
 END IF;
 IF to_regclass('transcript_core.processing_jobs') IS NULL THEN
  RAISE EXCEPTION 'Radio prerequisite missing: assigned outbound jobs';
 END IF;
 IF to_regclass('transcript_core.outbound_worker_assignments_v1') IS NULL THEN
  RAISE EXCEPTION 'Radio prerequisite missing: outbound worker assignments';
 END IF;
 IF to_regclass('transcript_core.outbound_worker_principals_v1') IS NULL THEN
  RAISE EXCEPTION 'Radio prerequisite missing: outbound worker principals';
 END IF;
 IF to_regclass('transcript_core.manuscript_revisions') IS NULL THEN
  RAISE EXCEPTION 'Radio prerequisite missing: native manuscript revisions';
 END IF;
 IF to_regclass('transcript_core.narration_units') IS NULL THEN
  RAISE EXCEPTION 'Radio prerequisite missing: native ordered manuscript units';
 END IF;
 IF to_regclass('transcript_core.production_sources') IS NULL THEN
  RAISE EXCEPTION 'Radio prerequisite missing: selected native production source';
 END IF;
 IF to_regprocedure('transcript_core.require_verified_listening_object_v1(uuid,uuid,text,text,text,bigint)') IS NULL THEN
  RAISE EXCEPTION 'Radio prerequisite missing: private Storage object verifier';
 END IF;
 IF to_regnamespace('transcript_core_callback_v1') IS NULL THEN
  RAISE EXCEPTION 'Radio prerequisite missing: private Transcript Core callback namespace';
 END IF;
 IF to_regrole('transcript_core_private_callback_runtime_v1') IS NULL THEN
  RAISE EXCEPTION 'Radio prerequisite missing: private callback runtime identity';
 END IF;
 IF to_regclass('auth.users') IS NULL THEN
  RAISE EXCEPTION 'Radio prerequisite missing: Auth users';
 END IF;
 IF to_regclass('auth.sessions') IS NULL THEN
  RAISE EXCEPTION 'Radio prerequisite missing: signed Auth sessions';
 END IF;
 IF to_regclass('storage.objects') IS NULL THEN
  RAISE EXCEPTION 'Radio prerequisite missing: Storage objects';
 END IF;
 IF to_regclass('storage.buckets') IS NULL THEN
  RAISE EXCEPTION 'Radio prerequisite missing: Storage buckets';
 END IF;
 IF to_regprocedure('public.transcript_core_path_workspace(text)') IS NULL THEN
  RAISE EXCEPTION 'Radio prerequisite missing: Transcript Core workspace path binding';
 END IF;
 IF to_regprocedure('transcript_core.bind_verified_listening_delivery_artifact_v1(uuid,uuid,text,bigint,text,text)') IS NULL THEN
  RAISE EXCEPTION 'Radio prerequisite missing: native Transcript Core delivery binder';
 END IF;
 IF to_regprocedure('transcript_core.complete_verified_listening_production_v1(uuid,uuid,integer,uuid,text,jsonb,jsonb,jsonb)') IS NULL THEN
  RAISE EXCEPTION 'Radio prerequisite missing: native signed production completion';
 END IF;
END
$radio_canonical_prerequisites$;


-- Promoted source component 1: titus_account_context_candidate.sql
-- HELD TITUS U1: one signed Person, one Auth credential, independently admitted
-- personal / institution account CONTEXTS; production promotion source.
-- No customer license, account, institution or Course is created by this source.
-- Instit. admission issuer/acceptance writer and signed protected proof are HELD.
DO $u1_preflight$
BEGIN
  IF to_regprocedure('atlas.current_person_for_private_course_v1()') IS NULL THEN
  RAISE EXCEPTION 'Radio source prerequisite missing: atlas.current_person_for_private_course_v1()' USING ERRCODE='42501';
 END IF;
 IF to_regclass('ledger.ledgers') IS NULL THEN
  RAISE EXCEPTION 'Radio source prerequisite missing: ledger.ledgers' USING ERRCODE='42501';
 END IF;
 IF to_regclass('reality.entities') IS NULL THEN
  RAISE EXCEPTION 'Radio source prerequisite missing: reality.entities' USING ERRCODE='42501';
 END IF;
END
$u1_preflight$;

-- A Titus-specific accepted participation record. It REFERENCES canonical
-- institutional identity; it is not another Person or organization registry.
-- There is deliberately NO public/authenticated issuance writer in U1.
-- Existing Atlas Ledger seats/memberships do NOT insert these records.
CREATE TABLE titus.institution_account_admissions_v1 (
 admission_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 person_entity_id uuid NOT NULL REFERENCES reality.entities(id) ON DELETE RESTRICT,
 institution_entity_id uuid NOT NULL REFERENCES reality.entities(id) ON DELETE RESTRICT,
 ledger_id uuid NOT NULL REFERENCES ledger.ledgers(id) ON DELETE RESTRICT,
 issued_by_person_entity_id uuid NOT NULL
  REFERENCES reality.entities(id) ON DELETE RESTRICT,
 issue_receipt text NOT NULL UNIQUE CHECK(length(btrim(issue_receipt)) BETWEEN 8 AND 256),
 acceptance_receipt text NOT NULL UNIQUE CHECK(length(btrim(acceptance_receipt)) BETWEEN 8 AND 256),
 issued_at timestamptz NOT NULL,
 accepted_at timestamptz NOT NULL,
 CHECK(accepted_at >= issued_at),
 CHECK(person_entity_id <> institution_entity_id)
);
CREATE INDEX titus_institution_account_admission_person_scope_v1
 ON titus.institution_account_admissions_v1(person_entity_id,ledger_id);
CREATE TABLE titus.institution_account_admission_withdrawals_v1 (
 withdrawal_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 admission_id uuid NOT NULL UNIQUE REFERENCES
  titus.institution_account_admissions_v1(admission_id) ON DELETE RESTRICT,
 ended_by_person_entity_id uuid NOT NULL
  REFERENCES reality.entities(id) ON DELETE RESTRICT,
 withdrawal_receipt text NOT NULL UNIQUE
  CHECK(length(btrim(withdrawal_receipt)) BETWEEN 8 AND 256),
 ended_at timestamptz NOT NULL
);
ALTER TABLE titus.institution_account_admissions_v1 ENABLE ROW LEVEL SECURITY;
ALTER TABLE titus.institution_account_admission_withdrawals_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON titus.institution_account_admissions_v1,
 titus.institution_account_admission_withdrawals_v1 FROM PUBLIC,anon,authenticated;

-- Immutable admission and withdrawal originals; withdrawal is a separate fact.
CREATE FUNCTION titus.reject_account_context_original_mutation_v1()
RETURNS trigger LANGUAGE plpgsql VOLATILE SET search_path TO pg_catalog
AS $original$
BEGIN
 RAISE EXCEPTION 'Titus context source original is immutable'
  USING ERRCODE='55000';
END
$original$;
CREATE TRIGGER titus_institution_account_admissions_immutable_v1
 BEFORE UPDATE OR DELETE ON titus.institution_account_admissions_v1
 FOR EACH ROW EXECUTE FUNCTION titus.reject_account_context_original_mutation_v1();
CREATE TRIGGER titus_institution_account_withdrawals_immutable_v1
 BEFORE UPDATE OR DELETE ON titus.institution_account_admission_withdrawals_v1
 FOR EACH ROW EXECUTE FUNCTION titus.reject_account_context_original_mutation_v1();
REVOKE ALL ON FUNCTION titus.reject_account_context_original_mutation_v1()
 FROM PUBLIC,anon,authenticated;

-- This private helper proves context admission only. It does NOT prove a
-- license/seat/teacher appointment/Course agreement, and must never be used
-- as a shortcut for an operation-specific authorization decision.
CREATE FUNCTION titus.require_current_account_context_self_v1(
 p_kind text,p_ledger_id uuid
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path TO pg_catalog AS $context$
DECLARE v_person uuid; v_institution uuid; v_count bigint;
BEGIN
 v_person:=atlas.current_person_for_private_course_v1();
 IF p_kind='personal' AND p_ledger_id IS NULL THEN
  RETURN jsonb_build_object('kind','personal','personId',v_person);
 ELSIF p_kind='institution' AND p_ledger_id IS NOT NULL THEN
  SELECT count(*),min(a.institution_entity_id::text)::uuid
    INTO v_count,v_institution
  FROM titus.institution_account_admissions_v1 a
  JOIN ledger.ledgers l ON l.id=a.ledger_id
  JOIN reality.entities e ON e.id=a.institution_entity_id
  WHERE a.person_entity_id=v_person AND a.ledger_id=p_ledger_id
   AND l.subject_entity_id=a.institution_entity_id
   AND l.ledger_state='active' AND l.retired_at IS NULL
   AND e.entity_kind IN ('business','organization')
   AND e.identity_state='canonical'
   AND a.accepted_at<=clock_timestamp()
   AND NOT EXISTS(
    SELECT 1 FROM titus.institution_account_admission_withdrawals_v1 w
    WHERE w.admission_id=a.admission_id AND w.ended_at<=clock_timestamp()
   );
  IF v_count=1 THEN
   RETURN jsonb_build_object('kind','institution','personId',v_person,
    'ledgerId',p_ledger_id,'institutionId',v_institution);
  END IF;
 END IF;
 RAISE EXCEPTION 'current Titus account context admission required'
  USING ERRCODE='42501';
END
$context$;
REVOKE ALL ON FUNCTION titus.require_current_account_context_self_v1(text,uuid)
 FROM PUBLIC,anon,authenticated;

-- Account selector read only. Personal scope is NOT a Titus license.
-- Institution scope is exposed only after exact, unique current admission.
-- Never return Course, bill, contact, roster, plan or private-source contents.
CREATE FUNCTION public.titus_account_contexts_self_api_v1()
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path TO pg_catalog AS $list$
DECLARE v_person uuid; v_institutions jsonb;
BEGIN
 v_person:=atlas.current_person_for_private_course_v1();
 SELECT COALESCE(jsonb_agg(jsonb_build_object('kind','institution',
  'ledgerId',s.ledger_id,'institutionId',s.institution_entity_id)
  ORDER BY s.ledger_id),'[]'::jsonb) INTO v_institutions
 FROM (
  SELECT a.ledger_id,min(a.institution_entity_id::text)::uuid AS institution_entity_id
  FROM titus.institution_account_admissions_v1 a
  JOIN ledger.ledgers l ON l.id=a.ledger_id
  JOIN reality.entities e ON e.id=a.institution_entity_id
  WHERE a.person_entity_id=v_person
   AND l.subject_entity_id=a.institution_entity_id
   AND l.ledger_state='active' AND l.retired_at IS NULL
   AND e.entity_kind IN ('business','organization')
   AND e.identity_state='canonical'
   AND a.accepted_at<=clock_timestamp()
   AND NOT EXISTS (
    SELECT 1 FROM titus.institution_account_admission_withdrawals_v1 w
    WHERE w.admission_id=a.admission_id AND w.ended_at<=clock_timestamp()
   )
  GROUP BY a.ledger_id
  HAVING count(*)=1 AND count(DISTINCT a.institution_entity_id)=1
 ) s;
 RETURN jsonb_build_object('contractVersion','titus_account_contexts_v1',
  'personal',jsonb_build_object('kind','personal','personId',v_person),
  'institutions',v_institutions);
END
$list$;
REVOKE ALL ON FUNCTION public.titus_account_contexts_self_api_v1()
 FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.titus_account_contexts_self_api_v1()
 TO authenticated;

-- Exact scope verification, still NOT a license or Course permission.
CREATE FUNCTION public.titus_account_context_check_self_api_v1(
 p_kind text,p_ledger_id uuid
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path TO pg_catalog AS $check$
BEGIN
 RETURN jsonb_build_object('contractVersion','titus_account_context_check_v1',
  'context',titus.require_current_account_context_self_v1(
   p_kind,p_ledger_id));
END
$check$;
REVOKE ALL ON FUNCTION public.titus_account_context_check_self_api_v1(text,uuid)
 FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.titus_account_context_check_self_api_v1(text,uuid)
 TO authenticated;


-- Promoted source component 2: titus_institution_account_admission_issuer_candidate.sql
-- HELD U1.1: explicit institution account manager -> invitee self-accept
-- -> durable scope admission -> exact self/manager withdrawal.
-- This file NEVER establishes organization governance, paid seats or licenses.
-- Historical clone-only execution authorization is removed at promotion; security checks remain.
DO $gate$
BEGIN
  IF to_regclass('reality.responsibility_relations') IS NULL THEN
  RAISE EXCEPTION 'Radio source prerequisite missing: reality.responsibility_relations' USING ERRCODE='42501';
 END IF;
 IF to_regclass('titus.institution_account_admissions_v1') IS NULL THEN
  RAISE EXCEPTION 'Radio source prerequisite missing: titus.institution_account_admissions_v1' USING ERRCODE='42501';
 END IF;
 IF to_regprocedure('atlas.current_person_for_private_course_v1()') IS NULL THEN
  RAISE EXCEPTION 'Radio source prerequisite missing: atlas.current_person_for_private_course_v1()' USING ERRCODE='42501';
 END IF;
 IF to_regprocedure('reality.resolve_responsibility_relation_v1(uuid,text,text,text,uuid,text,jsonb)') IS NULL THEN
  RAISE EXCEPTION 'Radio source prerequisite missing: reality.resolve_responsibility_relation_v1(uuid,text,text,text,uuid,text,jsonb)' USING ERRCODE='42501';
 END IF;
 IF EXISTS(SELECT 1 FROM titus.institution_account_admissions_v1) THEN
  RAISE EXCEPTION 'admissions exist; protected historical disposition required'
  USING ERRCODE='42501'; END IF;
END $gate$;

-- Issuance is separate from personal admission. The invitation explicitly
-- addresses an already-verified canonical Person. Organization seat CODES
-- under purchased license (L2D) are NOT these institutional invitations.
CREATE TABLE titus.institution_account_invitations_v1(
 invitation_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 recipient_person_entity_id uuid NOT NULL REFERENCES reality.entities(id) ON DELETE RESTRICT,
 institution_entity_id uuid NOT NULL REFERENCES reality.entities(id) ON DELETE RESTRICT,
 ledger_id uuid NOT NULL REFERENCES ledger.ledgers(id) ON DELETE RESTRICT,
 issuer_person_entity_id uuid NOT NULL REFERENCES reality.entities(id) ON DELETE RESTRICT,
 issuer_responsibility_id uuid NOT NULL REFERENCES reality.responsibility_relations(id) ON DELETE RESTRICT,
 issue_request_id uuid NOT NULL,
 issued_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 UNIQUE(issuer_person_entity_id,issue_request_id)
);
CREATE TABLE titus.institution_account_invitation_cancellations_v1(
 cancellation_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 invitation_id uuid NOT NULL UNIQUE REFERENCES titus.institution_account_invitations_v1(invitation_id) ON DELETE RESTRICT,
 cancelled_by_person_entity_id uuid NOT NULL REFERENCES reality.entities(id) ON DELETE RESTRICT,
 manager_responsibility_id uuid NOT NULL REFERENCES reality.responsibility_relations(id) ON DELETE RESTRICT,
 cancellation_request_id uuid NOT NULL,
 cancelled_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 UNIQUE(cancelled_by_person_entity_id,cancellation_request_id)
);
ALTER TABLE titus.institution_account_admissions_v1
 ADD COLUMN source_invitation_id uuid NOT NULL UNIQUE
 REFERENCES titus.institution_account_invitations_v1(invitation_id) ON DELETE RESTRICT;
ALTER TABLE titus.institution_account_invitations_v1 ENABLE ROW LEVEL SECURITY;
ALTER TABLE titus.institution_account_invitation_cancellations_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON titus.institution_account_invitations_v1,
 titus.institution_account_invitation_cancellations_v1
 FROM PUBLIC,anon,authenticated;
CREATE TRIGGER titus_institution_account_invitations_immutable_v1
 BEFORE UPDATE OR DELETE ON titus.institution_account_invitations_v1
 FOR EACH ROW EXECUTE FUNCTION titus.reject_account_context_original_mutation_v1();
CREATE TRIGGER titus_institution_account_invitation_cancellations_immutable_v1
 BEFORE UPDATE OR DELETE ON titus.institution_account_invitation_cancellations_v1
 FOR EACH ROW EXECUTE FUNCTION titus.reject_account_context_original_mutation_v1();

-- An exact institution-targeted, current canonical Reality responsibility.
-- Distinct from any shared Atlas Ledger Seat, employee membership,
-- platform-wide pilot issuer, or Course coauthor/appointed teacher.
CREATE FUNCTION titus.require_current_institution_account_manager_self_v1(
 p_institution_entity_id uuid,p_ledger_id uuid,p_operation text
) RETURNS uuid LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path TO pg_catalog AS $manager$
DECLARE v_person uuid;v_authorities uuid[];v_shared_authority uuid;
BEGIN
 IF p_operation NOT IN ('invite','withdraw','cancel') OR
 p_ledger_id IS NULL OR p_institution_entity_id IS NULL
 THEN RAISE EXCEPTION 'exact Titus institution account manager scope required'
 USING ERRCODE='42501'; END IF;
 v_person:=atlas.current_person_for_private_course_v1();
 IF NOT EXISTS(
  SELECT 1 FROM ledger.ledgers l JOIN reality.entities e ON e.id=l.subject_entity_id
  WHERE l.id=p_ledger_id AND l.subject_entity_id=p_institution_entity_id
   AND l.ledger_state='active' AND l.retired_at IS NULL
   AND e.identity_state='canonical' AND e.entity_kind IN ('business','organization')
 ) THEN RAISE EXCEPTION 'canonical institution scope required'
 USING ERRCODE='42501'; END IF;
 -- SHARE lock synchronizes permission check against authorized source ending.
 SELECT array_agg(r.id) INTO v_authorities
 FROM reality.responsibility_relations r
 WHERE r.carrier_person_entity_id=v_person
  AND r.responsibility_key='titus_institution_account_management'
  AND r.jurisdiction_kind='entity'
  AND r.jurisdiction_entity_id=p_institution_entity_id
  AND r.jurisdiction_domain IS NULL
  AND r.scope->>'ledgerId'=p_ledger_id::text
  AND r.relation_state='active'
  AND r.began_at<=clock_timestamp()
  AND r.ended_at IS NULL
  AND p_operation=ANY(r.permitted_operations);
 IF cardinality(v_authorities) IS DISTINCT FROM 1 THEN
  RAISE EXCEPTION 'exact current institution account management authority required'
  USING ERRCODE='42501'; END IF;
 -- Never create a Titus-only authorization interpretation: the existing
 -- canonical Reality resolver must independently resolve THE SAME single
 -- current Entity-scoped responsibility for this exact Ledger scope.
 v_shared_authority:=reality.resolve_responsibility_relation_v1(
  v_person,'titus_institution_account_management',p_operation,
  'entity',p_institution_entity_id,NULL,
  jsonb_build_object('ledgerId',p_ledger_id::text));
 IF v_shared_authority IS DISTINCT FROM v_authorities[1] THEN
  RAISE EXCEPTION 'canonical Reality responsibility resolution did not match'
  USING ERRCODE='42501'; END IF;
 -- Recheck selected authority under row lock; no stale positive decision.
 PERFORM 1 FROM reality.responsibility_relations r
 WHERE r.id=v_authorities[1] AND r.carrier_person_entity_id=v_person
  AND r.responsibility_key='titus_institution_account_management'
  AND r.jurisdiction_kind='entity'
  AND r.jurisdiction_entity_id=p_institution_entity_id
  AND r.jurisdiction_domain IS NULL
  AND r.scope->>'ledgerId'=p_ledger_id::text
  AND r.ended_at IS NULL AND r.relation_state='active'
  AND r.began_at<=clock_timestamp()
  AND (r.ended_at IS NULL OR r.ended_at>clock_timestamp())
  AND p_operation=ANY(r.permitted_operations)
 FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'institution manager standing changed'
 USING ERRCODE='42501'; END IF;
 RETURN v_authorities[1];
END $manager$;
REVOKE ALL ON FUNCTION titus.require_current_institution_account_manager_self_v1(uuid,uuid,text)
 FROM PUBLIC,anon,authenticated;

-- Manager issues an addressed invitation. This cannot create the admission,
-- confer a license, enroll a student or make a person a platform issuer.
CREATE FUNCTION public.titus_institution_account_invite_self_api_v1(
 p_ledger_id uuid,p_recipient_person_id uuid,p_request_id uuid
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path TO pg_catalog AS $invite$
DECLARE v_manager uuid;v_person uuid;v_institution uuid;
 v_old titus.institution_account_invitations_v1%ROWTYPE;v_id uuid;
BEGIN
 IF p_ledger_id IS NULL OR p_recipient_person_id IS NULL OR p_request_id IS NULL
 THEN RAISE EXCEPTION 'specific account invitation required' USING ERRCODE='22023'; END IF;
 v_person:=atlas.current_person_for_private_course_v1();
 SELECT l.subject_entity_id INTO v_institution
 FROM ledger.ledgers l JOIN reality.entities e ON e.id=l.subject_entity_id
 WHERE l.id=p_ledger_id AND l.ledger_state='active' AND l.retired_at IS NULL
 AND e.entity_kind IN ('business','organization') AND e.identity_state='canonical';
 IF v_institution IS NULL THEN
 RAISE EXCEPTION 'recognized institution required' USING ERRCODE='42501'; END IF;
 v_manager:=titus.require_current_institution_account_manager_self_v1(
 v_institution,p_ledger_id,'invite');
 IF NOT EXISTS(SELECT 1 FROM reality.entities e
  WHERE e.id=p_recipient_person_id AND e.entity_kind='person'
    AND e.identity_state='canonical')
 THEN RAISE EXCEPTION 'canonical recipient Person required' USING ERRCODE='42501'; END IF;
 SELECT * INTO v_old FROM titus.institution_account_invitations_v1 i
 WHERE i.issuer_person_entity_id=v_person AND i.issue_request_id=p_request_id;
 IF v_old.invitation_id IS NOT NULL THEN
  IF v_old.recipient_person_entity_id IS DISTINCT FROM p_recipient_person_id
   OR v_old.ledger_id IS DISTINCT FROM p_ledger_id
   OR v_old.issuer_responsibility_id IS DISTINCT FROM v_manager THEN
   RAISE EXCEPTION 'conflicting invitation request' USING ERRCODE='23505'; END IF;
  RETURN jsonb_build_object('contractVersion','titus_institution_invite_v1',
   'invitationId',v_old.invitation_id,'alreadyExists',true);
 END IF;
 INSERT INTO titus.institution_account_invitations_v1(
 recipient_person_entity_id,institution_entity_id,ledger_id,
 issuer_person_entity_id,issuer_responsibility_id,issue_request_id)
 VALUES(p_recipient_person_id,v_institution,p_ledger_id,v_person,v_manager,p_request_id)
 RETURNING invitation_id INTO v_id;
 RETURN jsonb_build_object('contractVersion','titus_institution_invite_v1',
 'invitationId',v_id,'alreadyExists',false);
END $invite$;
REVOKE ALL ON FUNCTION public.titus_institution_account_invite_self_api_v1(uuid,uuid,uuid)
 FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.titus_institution_account_invite_self_api_v1(uuid,uuid,uuid)
 TO authenticated;

-- Only the independently signed named recipient can accept. An issuer or
-- third party cannot generate consent. A stale manager cannot admit anyone.
CREATE FUNCTION public.titus_institution_account_accept_self_api_v1(
 p_invitation_id uuid,p_request_id uuid
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path TO pg_catalog AS $accept$
DECLARE v_person uuid;v_inv titus.institution_account_invitations_v1%ROWTYPE;
 v_old titus.institution_account_admissions_v1%ROWTYPE;
 v_admission_id uuid;v_count bigint;
BEGIN
 IF p_invitation_id IS NULL OR p_request_id IS NULL
 THEN RAISE EXCEPTION 'exact invitation and acceptance receipt required'
 USING ERRCODE='22023'; END IF;
 v_person:=atlas.current_person_for_private_course_v1();
 SELECT * INTO v_inv FROM titus.institution_account_invitations_v1 i
 WHERE i.invitation_id=p_invitation_id AND i.recipient_person_entity_id=v_person
 FOR UPDATE;
 IF v_inv.invitation_id IS NULL OR EXISTS(
  SELECT 1 FROM titus.institution_account_invitation_cancellations_v1 c
  WHERE c.invitation_id=p_invitation_id)
 THEN RAISE EXCEPTION 'available invitation for this Person required'
 USING ERRCODE='42501'; END IF;
 -- The original issuer must still possess precisely the same live authority.
 PERFORM 1 FROM reality.responsibility_relations r
 WHERE r.id=v_inv.issuer_responsibility_id
 AND r.carrier_person_entity_id=v_inv.issuer_person_entity_id
 AND r.responsibility_key='titus_institution_account_management'
 AND r.jurisdiction_kind='entity'
 AND r.jurisdiction_entity_id=v_inv.institution_entity_id
 AND r.jurisdiction_domain IS NULL AND r.scope->>'ledgerId'=v_inv.ledger_id::text
 AND r.relation_state='active'
 AND r.began_at<=clock_timestamp()
 AND r.ended_at IS NULL
 AND 'invite'=ANY(r.permitted_operations)
 FOR SHARE;
 IF NOT FOUND OR NOT EXISTS(
 SELECT 1 FROM ledger.ledgers l JOIN reality.entities e ON e.id=l.subject_entity_id
 WHERE l.id=v_inv.ledger_id AND l.subject_entity_id=v_inv.institution_entity_id
 AND l.ledger_state='active' AND l.retired_at IS NULL
 AND e.entity_kind IN ('business','organization') AND e.identity_state='canonical')
 THEN RAISE EXCEPTION 'institution invitation no longer authorized'
 USING ERRCODE='42501'; END IF;
 -- Serialize competing invitations for one recipient on canonical Person row.
 PERFORM 1 FROM reality.entities e WHERE e.id=v_person
 AND e.entity_kind='person' AND e.identity_state='canonical' FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'current canonical recipient required'
 USING ERRCODE='42501'; END IF;
 SELECT * INTO v_old FROM titus.institution_account_admissions_v1 a
 WHERE a.source_invitation_id=p_invitation_id;
 IF v_old.admission_id IS NOT NULL THEN
  IF v_old.person_entity_id IS DISTINCT FROM v_person
  OR v_old.acceptance_receipt IS DISTINCT FROM ('u1-accept:'||p_request_id::text)
  OR EXISTS(SELECT 1 FROM titus.institution_account_admission_withdrawals_v1 w
   WHERE w.admission_id=v_old.admission_id)
  THEN RAISE EXCEPTION 'prior invitation admission cannot be reassigned or revived'
   USING ERRCODE='42501'; END IF;
  RETURN jsonb_build_object('contractVersion','titus_institution_accept_v1',
   'admissionId',v_old.admission_id,'alreadyExists',true);
 END IF;
 SELECT count(*) INTO v_count FROM titus.institution_account_admissions_v1 a
 WHERE a.person_entity_id=v_person AND a.ledger_id=v_inv.ledger_id
 AND NOT EXISTS(SELECT 1 FROM titus.institution_account_admission_withdrawals_v1 w
  WHERE w.admission_id=a.admission_id);
 IF v_count<>0 THEN RAISE EXCEPTION 'already admitted to this institution'
 USING ERRCODE='42501'; END IF;
 INSERT INTO titus.institution_account_admissions_v1(
 person_entity_id,institution_entity_id,ledger_id,issued_by_person_entity_id,
 issue_receipt,acceptance_receipt,issued_at,accepted_at,source_invitation_id)
 VALUES(v_person,v_inv.institution_entity_id,v_inv.ledger_id,
 v_inv.issuer_person_entity_id,'u1-invite:'||v_inv.invitation_id::text,
 'u1-accept:'||p_request_id::text,v_inv.issued_at,clock_timestamp(),
 v_inv.invitation_id) RETURNING admission_id INTO v_admission_id;
 RETURN jsonb_build_object('contractVersion','titus_institution_accept_v1',
  'admissionId',v_admission_id,'alreadyExists',false);
END $accept$;
REVOKE ALL ON FUNCTION public.titus_institution_account_accept_self_api_v1(uuid,uuid)
 FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.titus_institution_account_accept_self_api_v1(uuid,uuid)
 TO authenticated;

-- Withdrawal is distinct from license cancellation. Recipient may self-
-- withdraw; another Person needs separate CURRENT exact institution manage
-- authority. Never let a manager edit another Person's historical originals.
CREATE FUNCTION public.titus_institution_account_withdraw_self_api_v1(
 p_admission_id uuid,p_request_id uuid
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path TO pg_catalog AS $withdraw$
DECLARE v_person uuid;v_adm titus.institution_account_admissions_v1%ROWTYPE;
 v_old titus.institution_account_admission_withdrawals_v1%ROWTYPE;
 v_manager uuid;
BEGIN
 IF p_admission_id IS NULL OR p_request_id IS NULL
 THEN RAISE EXCEPTION 'exact withdrawal request required' USING ERRCODE='22023'; END IF;
 v_person:=atlas.current_person_for_private_course_v1();
 SELECT * INTO v_adm FROM titus.institution_account_admissions_v1 a
 WHERE a.admission_id=p_admission_id FOR UPDATE;
 IF v_adm.admission_id IS NULL THEN
 RAISE EXCEPTION 'active admission required' USING ERRCODE='42501'; END IF;
 IF v_adm.person_entity_id<>v_person THEN
 v_manager:=titus.require_current_institution_account_manager_self_v1(
 v_adm.institution_entity_id,v_adm.ledger_id,'withdraw'); END IF;
 SELECT * INTO v_old FROM titus.institution_account_admission_withdrawals_v1
 WHERE admission_id=p_admission_id;
 IF v_old.withdrawal_id IS NOT NULL THEN
 IF v_old.ended_by_person_entity_id IS DISTINCT FROM v_person
 OR v_old.withdrawal_receipt IS DISTINCT FROM ('u1-withdraw:'||p_request_id::text)
 THEN RAISE EXCEPTION 'withdrawal already issued by another actor'
 USING ERRCODE='42501'; END IF;
 RETURN jsonb_build_object('contractVersion','titus_institution_withdraw_v1',
 'alreadyExists',true,'ended',true);
 END IF;
 INSERT INTO titus.institution_account_admission_withdrawals_v1(
 admission_id,ended_by_person_entity_id,withdrawal_receipt,ended_at)
 VALUES(p_admission_id,v_person,'u1-withdraw:'||p_request_id::text,clock_timestamp());
 RETURN jsonb_build_object('contractVersion','titus_institution_withdraw_v1',
 'alreadyExists',false,'ended',true);
END $withdraw$;
REVOKE ALL ON FUNCTION public.titus_institution_account_withdraw_self_api_v1(uuid,uuid)
 FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.titus_institution_account_withdraw_self_api_v1(uuid,uuid)
 TO authenticated;

-- Only an exact currently authorized manager can cancel unaccepted invites.
CREATE FUNCTION public.titus_institution_account_cancel_invite_self_api_v1(
 p_invitation_id uuid,p_request_id uuid
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path TO pg_catalog AS $cancel$
DECLARE v_person uuid;v_inv titus.institution_account_invitations_v1%ROWTYPE;
 v_manager uuid;v_old titus.institution_account_invitation_cancellations_v1%ROWTYPE;
BEGIN
 IF p_invitation_id IS NULL OR p_request_id IS NULL
 THEN RAISE EXCEPTION 'exact cancellation request required' USING ERRCODE='22023'; END IF;
 v_person:=atlas.current_person_for_private_course_v1();
 SELECT * INTO v_inv FROM titus.institution_account_invitations_v1
 WHERE invitation_id=p_invitation_id FOR UPDATE;
 IF v_inv.invitation_id IS NULL THEN
 RAISE EXCEPTION 'available institution invite required' USING ERRCODE='42501'; END IF;
 v_manager:=titus.require_current_institution_account_manager_self_v1(
 v_inv.institution_entity_id,v_inv.ledger_id,'cancel');
 SELECT * INTO v_old FROM titus.institution_account_invitation_cancellations_v1
 WHERE invitation_id=p_invitation_id;
 IF v_old.cancellation_id IS NOT NULL THEN
 IF v_old.cancelled_by_person_entity_id IS DISTINCT FROM v_person
 OR v_old.cancellation_request_id IS DISTINCT FROM p_request_id
 THEN RAISE EXCEPTION 'conflicting cancellation' USING ERRCODE='42501'; END IF;
 RETURN jsonb_build_object('contractVersion','titus_institution_invite_cancel_v1',
 'alreadyExists',true);
 END IF;
 IF EXISTS(SELECT 1 FROM titus.institution_account_admissions_v1
 WHERE source_invitation_id=p_invitation_id) THEN
 RAISE EXCEPTION 'accepted admission requires withdrawal, not invite cancellation'
 USING ERRCODE='42501'; END IF;
 INSERT INTO titus.institution_account_invitation_cancellations_v1(
 invitation_id,cancelled_by_person_entity_id,manager_responsibility_id,
 cancellation_request_id) VALUES(p_invitation_id,v_person,v_manager,p_request_id);
 RETURN jsonb_build_object('contractVersion','titus_institution_invite_cancel_v1',
 'alreadyExists',false);
END $cancel$;
REVOKE ALL ON FUNCTION public.titus_institution_account_cancel_invite_self_api_v1(uuid,uuid)
 FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.titus_institution_account_cancel_invite_self_api_v1(uuid,uuid)
 TO authenticated;


-- Promoted source component 3: radio_subscribed_station_collection_candidate.sql
-- HELD Radio subscription originals + current-Person collection read.
-- Scratch candidate only. No station, membership, subscription, publication
-- or issuer is seeded. No writer, no billing, no independent identity system.
DO $preflight$
BEGIN
  IF to_regprocedure('atlas.current_person_for_private_course_v1()') IS NULL THEN
  RAISE EXCEPTION 'Radio source prerequisite missing: atlas.current_person_for_private_course_v1()' USING ERRCODE='42501';
 END IF;
 IF to_regprocedure('titus.reject_account_context_original_mutation_v1()') IS NULL THEN
  RAISE EXCEPTION 'Radio source prerequisite missing: titus.reject_account_context_original_mutation_v1()' USING ERRCODE='42501';
 END IF;
 IF to_regclass('ledger.ledgers') IS NULL THEN
  RAISE EXCEPTION 'Radio source prerequisite missing: ledger.ledgers' USING ERRCODE='42501';
 END IF;
END $preflight$;
-- Station is a programming place operated through a native Ledger, not
-- another institutional identity. Its UUID is the collection grouping key.
CREATE TABLE titus.radio_stations_v1 (
 station_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 ledger_id uuid NOT NULL REFERENCES ledger.ledgers(id) ON DELETE RESTRICT,
 title text NOT NULL CHECK(length(title) BETWEEN 1 AND 200 AND title=btrim(title) AND title !~ '[[:cntrl:]]'),
 established_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 retired_at timestamptz,
 UNIQUE(station_id,ledger_id),
 CHECK(retired_at IS NULL OR retired_at>=established_at)
);
CREATE TABLE titus.radio_programs_v1 (
 program_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 station_id uuid NOT NULL REFERENCES titus.radio_stations_v1(station_id) ON DELETE RESTRICT,
 title text NOT NULL CHECK(length(title) BETWEEN 1 AND 200 AND title=btrim(title)),
 established_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 retired_at timestamptz,
 UNIQUE(program_id,station_id),
 CHECK(retired_at IS NULL OR retired_at>=established_at)
);
-- Library membership is distinct from institution account administration.
-- This initial candidate handles a Ledger's library only, not product seats.
CREATE TABLE titus.library_memberships_v1 (
 membership_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 ledger_id uuid NOT NULL REFERENCES ledger.ledgers(id) ON DELETE RESTRICT,
 person_id uuid NOT NULL REFERENCES reality.entities(id) ON DELETE RESTRICT,
 issuer_person_id uuid NOT NULL REFERENCES reality.entities(id) ON DELETE RESTRICT,
 source_receipt text NOT NULL UNIQUE CHECK(length(btrim(source_receipt)) BETWEEN 8 AND 256),
 accepted_at timestamptz NOT NULL,
 valid_until timestamptz,
 UNIQUE(membership_id,ledger_id,person_id),
 CHECK(valid_until IS NULL OR valid_until>accepted_at)
);
CREATE TABLE titus.library_membership_endings_v1 (
 membership_id uuid PRIMARY KEY REFERENCES titus.library_memberships_v1(membership_id) ON DELETE RESTRICT,
 ended_by_person_id uuid NOT NULL REFERENCES reality.entities(id) ON DELETE RESTRICT,
 source_receipt text NOT NULL UNIQUE CHECK(length(btrim(source_receipt)) BETWEEN 8 AND 256),
 ended_at timestamptz NOT NULL
);
-- Exact program inclusion or station subscription. A nullable program ID
-- signifies station-level subscription only; it confers no blanket media access.
-- Membership inclusion requires matching Person and governing Ledger by FK.
CREATE TABLE titus.radio_subscriptions_v1 (
 subscription_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 station_id uuid NOT NULL,
 ledger_id uuid NOT NULL,
 program_id uuid,
 person_id uuid NOT NULL REFERENCES reality.entities(id) ON DELETE RESTRICT,
 membership_id uuid,
 issuer_person_id uuid NOT NULL REFERENCES reality.entities(id) ON DELETE RESTRICT,
 source_receipt text NOT NULL UNIQUE CHECK(length(btrim(source_receipt)) BETWEEN 8 AND 256),
 accepted_at timestamptz NOT NULL,
 valid_until timestamptz,
 FOREIGN KEY(station_id,ledger_id) REFERENCES titus.radio_stations_v1(station_id,ledger_id) ON DELETE RESTRICT,
 FOREIGN KEY(program_id,station_id) REFERENCES titus.radio_programs_v1(program_id,station_id) ON DELETE RESTRICT,
 FOREIGN KEY(membership_id,ledger_id,person_id) REFERENCES titus.library_memberships_v1(membership_id,ledger_id,person_id) ON DELETE RESTRICT,
 CHECK(valid_until IS NULL OR valid_until>accepted_at)
);
CREATE INDEX radio_subscriptions_person_scope_v1 ON titus.radio_subscriptions_v1(person_id,station_id);
CREATE TABLE titus.radio_subscription_endings_v1 (
 subscription_id uuid PRIMARY KEY REFERENCES titus.radio_subscriptions_v1(subscription_id) ON DELETE RESTRICT,
 ended_by_person_id uuid NOT NULL REFERENCES reality.entities(id) ON DELETE RESTRICT,
 source_receipt text NOT NULL UNIQUE CHECK(length(btrim(source_receipt)) BETWEEN 8 AND 256),
 ended_at timestamptz NOT NULL
);
DO $privacy$
DECLARE n text;
BEGIN
 FOREACH n IN ARRAY ARRAY['radio_stations_v1','radio_programs_v1','library_memberships_v1',
 'library_membership_endings_v1','radio_subscriptions_v1','radio_subscription_endings_v1'] LOOP
  EXECUTE format('ALTER TABLE titus.%I ENABLE ROW LEVEL SECURITY',n);
  EXECUTE format('REVOKE ALL ON TABLE titus.%I FROM PUBLIC,anon,authenticated',n);
  IF EXISTS(SELECT FROM pg_roles WHERE rolname='service_role') THEN
   EXECUTE format('REVOKE ALL ON TABLE titus.%I FROM service_role',n);
  END IF;
 END LOOP;
 FOREACH n IN ARRAY ARRAY['library_memberships_v1','library_membership_endings_v1',
 'radio_subscriptions_v1','radio_subscription_endings_v1'] LOOP
  EXECUTE format('CREATE TRIGGER immutable_original BEFORE UPDATE OR DELETE ON titus.%I FOR EACH ROW EXECUTE FUNCTION titus.reject_account_context_original_mutation_v1()',n);
 END LOOP;
END $privacy$;
-- This is a fresh current-Person read, not a Course or account-context check.
-- No caller Person argument, roster, membership detail, media location or
-- publishing authority. Ledger retirement or ended membership removes its cover
-- if no independent subscription remains. Exact media rights are evaluated
-- separately on each request, never from the collection response.
CREATE FUNCTION public.titus_radio_subscribed_stations_self_api_v1()
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path TO pg_catalog AS $read$
DECLARE v_person uuid; v_now timestamptz; v_rows jsonb; v_count bigint;
BEGIN
 v_person:=atlas.current_person_for_private_course_v1();
 IF v_person IS NULL THEN RAISE EXCEPTION 'current Person required' USING ERRCODE='42501'; END IF;
 v_now:=clock_timestamp();
 SELECT count(*),coalesce(jsonb_agg(jsonb_build_object(
  'subscriptionId',x.subscription_id,'stationId',x.station_id,
  'stationName',x.title,'programId',x.program_id,'programName',x.program_name) ORDER BY x.station_id,x.subscription_id),'[]'::jsonb)
 INTO v_count,v_rows
 FROM (
  SELECT s.subscription_id,s.station_id,st.title,s.program_id,p.title AS program_name
  FROM titus.radio_subscriptions_v1 s
  JOIN titus.radio_stations_v1 st ON st.station_id=s.station_id AND st.ledger_id=s.ledger_id
  JOIN ledger.ledgers l ON l.id=s.ledger_id AND l.ledger_state='active' AND l.retired_at IS NULL
  JOIN reality.entities e ON e.id=l.subject_entity_id AND e.identity_state='canonical'
  LEFT JOIN titus.radio_programs_v1 p ON p.program_id=s.program_id AND p.station_id=s.station_id
  LEFT JOIN titus.library_memberships_v1 m ON m.membership_id=s.membership_id
    AND m.ledger_id=s.ledger_id AND m.person_id=s.person_id
  WHERE s.person_id=v_person AND s.accepted_at<=v_now
  AND (s.valid_until IS NULL OR s.valid_until>v_now)
  AND st.established_at<=v_now AND st.retired_at IS NULL
  AND (s.program_id IS NULL OR (p.program_id IS NOT NULL AND p.established_at<=v_now AND p.retired_at IS NULL))
  AND NOT EXISTS(SELECT 1 FROM titus.radio_subscription_endings_v1 x
    WHERE x.subscription_id=s.subscription_id AND x.ended_at<=v_now)
  AND (s.membership_id IS NULL OR (m.membership_id IS NOT NULL AND m.accepted_at<=v_now
    AND (m.valid_until IS NULL OR m.valid_until>v_now)
    AND NOT EXISTS(SELECT 1 FROM titus.library_membership_endings_v1 x
      WHERE x.membership_id=m.membership_id AND x.ended_at<=v_now)))
  ORDER BY s.station_id,s.subscription_id LIMIT 1001
 ) x;
 IF v_count>1000 THEN RAISE EXCEPTION 'Radio collection exceeds bounded response' USING ERRCODE='54000'; END IF;
 RETURN jsonb_build_object('contractVersion','titus_radio_subscribed_stations_v1',
   'personId',v_person,'subscriptions',v_rows);
END $read$;
REVOKE ALL ON FUNCTION public.titus_radio_subscribed_stations_self_api_v1() FROM PUBLIC,anon,authenticated;
DO $acl$
BEGIN
 IF EXISTS(SELECT FROM pg_roles WHERE rolname='service_role') THEN
  EXECUTE 'REVOKE ALL ON FUNCTION public.titus_radio_subscribed_stations_self_api_v1() FROM service_role';
 END IF;
END $acl$;
GRANT EXECUTE ON FUNCTION public.titus_radio_subscribed_stations_self_api_v1() TO authenticated;


-- Promoted source component 4: radio_station_establishment_offer_candidate.sql
-- HELD station and addressed subscription command candidate, scratch only.
-- Reuses U1 native Ledger, current Person and exact Reality responsibility.
-- No issuer grant, billing, source promotion or seeded station/subscriber.
DO $preflight$
BEGIN
  IF to_regclass('titus.radio_stations_v1') IS NULL THEN
  RAISE EXCEPTION 'Radio source prerequisite missing: titus.radio_stations_v1' USING ERRCODE='42501';
 END IF;
 IF to_regprocedure('titus.require_current_account_context_self_v1(text,uuid)') IS NULL THEN
  RAISE EXCEPTION 'Radio source prerequisite missing: titus.require_current_account_context_self_v1(text,uuid)' USING ERRCODE='42501';
 END IF;
END $preflight$;
CREATE FUNCTION titus.require_radio_operator_self_v1(p_ledger_id uuid,p_operation text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER
SET search_path TO pg_catalog AS $publisher$
DECLARE v_context jsonb; v_person uuid; v_institution uuid;
 v_admissions uuid[]; v_responsibilities uuid[]; v_resolved uuid;
BEGIN
 IF p_ledger_id IS NULL OR p_operation IS NULL OR p_operation NOT IN ('establish_station','establish_program','offer_subscription','stage_edition','publish_edition') THEN
  RAISE EXCEPTION 'exact institutional publishing scope required' USING ERRCODE='42501';
 END IF;
 -- Same native Ledger and current Person context as U1. No supplied actor.
 v_context:=titus.require_current_account_context_self_v1('institution',p_ledger_id);
 v_person:=(v_context->>'personId')::uuid;
 v_institution:=(v_context->>'institutionId')::uuid;
 -- Lock Ledger first, then admission (withdrawal locks admission), then
 -- operation-specific responsibility. Final integrated concurrency proof
 -- must include all grant/rights/withdrawal writers, not just this probe.
 PERFORM 1 FROM ledger.ledgers l
 WHERE l.id=p_ledger_id AND l.subject_entity_id=v_institution
 AND l.ledger_state='active' AND l.retired_at IS NULL FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'active publication Ledger required' USING ERRCODE='42501'; END IF;
 SELECT array_agg(x.admission_id) INTO v_admissions FROM (
  SELECT a.admission_id FROM titus.institution_account_admissions_v1 a
  WHERE a.person_entity_id=v_person AND a.ledger_id=p_ledger_id
  AND a.institution_entity_id=v_institution AND a.accepted_at<=clock_timestamp()
  AND NOT EXISTS (SELECT 1 FROM titus.institution_account_admission_withdrawals_v1 w
    WHERE w.admission_id=a.admission_id AND w.ended_at<=clock_timestamp())
  FOR UPDATE
 ) x;
 IF cardinality(v_admissions) IS DISTINCT FROM 1
 OR titus.require_current_account_context_self_v1('institution',p_ledger_id) IS DISTINCT FROM v_context
 THEN RAISE EXCEPTION 'institutional admission changed' USING ERRCODE='42501'; END IF;
 -- Proposed neutral responsibility key; source issuance is not implemented.
 SELECT array_agg(x.id) INTO v_responsibilities FROM (
  SELECT r.id FROM reality.responsibility_relations r
  WHERE r.carrier_person_entity_id=v_person
   AND r.responsibility_key='institution_publication_management'
   AND r.jurisdiction_kind='entity' AND r.jurisdiction_entity_id=v_institution
   AND r.jurisdiction_domain IS NULL
   AND r.scope=jsonb_build_object('ledgerId',p_ledger_id::text)
   AND r.relation_state='active' AND r.ended_at IS NULL
   AND r.began_at<=clock_timestamp() AND p_operation=ANY(r.permitted_operations)
  FOR SHARE
 ) x;
 IF cardinality(v_responsibilities) IS DISTINCT FROM 1 THEN
  RAISE EXCEPTION 'exact current publishing responsibility required' USING ERRCODE='42501';
 END IF;
 v_resolved:=reality.resolve_responsibility_relation_v1(
  v_person,'institution_publication_management',p_operation,'entity',v_institution,
  NULL,jsonb_build_object('ledgerId',p_ledger_id::text));
 IF v_resolved IS DISTINCT FROM v_responsibilities[1] THEN
  RAISE EXCEPTION 'canonical publishing responsibility mismatch' USING ERRCODE='42501';
 END IF;
 RETURN jsonb_build_object('contractVersion','radio_operator_standing_v1',
  'personId',v_person,'institutionId',v_institution,'ledgerId',p_ledger_id,
  'admissionId',v_admissions[1],'responsibilityId',v_resolved,
  'publicationApproved',false);
END $publisher$;

REVOKE ALL ON FUNCTION titus.require_radio_operator_self_v1(uuid,text) FROM PUBLIC,anon,authenticated;
CREATE TABLE titus.radio_establishment_receipts_v1 (
 actor_id uuid NOT NULL REFERENCES reality.entities(id),
 request_id uuid NOT NULL,
 responsibility_id uuid NOT NULL REFERENCES reality.responsibility_relations(id),
 ledger_id uuid NOT NULL REFERENCES ledger.ledgers(id),
 station_id uuid NOT NULL REFERENCES titus.radio_stations_v1(station_id),
 program_id uuid REFERENCES titus.radio_programs_v1(program_id),
 title text NOT NULL,
 PRIMARY KEY(actor_id,request_id)
);
CREATE TABLE titus.radio_subscription_offers_v1 (
 offer_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 issuer_id uuid NOT NULL REFERENCES reality.entities(id),
 issuer_responsibility_id uuid NOT NULL REFERENCES reality.responsibility_relations(id),
 recipient_id uuid NOT NULL REFERENCES reality.entities(id),
 ledger_id uuid NOT NULL,
 station_id uuid NOT NULL,
 program_id uuid,
 membership_id uuid,
 request_id uuid NOT NULL,
 offered_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 UNIQUE(issuer_id,request_id),
 FOREIGN KEY(station_id,ledger_id) REFERENCES titus.radio_stations_v1(station_id,ledger_id),
 FOREIGN KEY(program_id,station_id) REFERENCES titus.radio_programs_v1(program_id,station_id),
 FOREIGN KEY(membership_id,ledger_id,recipient_id) REFERENCES titus.library_memberships_v1(membership_id,ledger_id,person_id)
);
CREATE TABLE titus.radio_subscription_acceptances_v1 (
 offer_id uuid PRIMARY KEY REFERENCES titus.radio_subscription_offers_v1(offer_id),
 recipient_id uuid NOT NULL REFERENCES reality.entities(id),
 request_id uuid NOT NULL,
 subscription_id uuid NOT NULL UNIQUE REFERENCES titus.radio_subscriptions_v1(subscription_id),
 UNIQUE(recipient_id,request_id)
);
DO $private$
DECLARE n text;
BEGIN
 FOREACH n IN ARRAY ARRAY['radio_establishment_receipts_v1','radio_subscription_offers_v1','radio_subscription_acceptances_v1'] LOOP
 EXECUTE format('ALTER TABLE titus.%I ENABLE ROW LEVEL SECURITY',n);
 EXECUTE format('REVOKE ALL ON TABLE titus.%I FROM PUBLIC,anon,authenticated',n);
 EXECUTE format('CREATE TRIGGER immutable_original BEFORE UPDATE OR DELETE ON titus.%I FOR EACH ROW EXECUTE FUNCTION titus.reject_account_context_original_mutation_v1()',n);
 IF EXISTS(SELECT FROM pg_roles WHERE rolname='service_role') THEN
 EXECUTE format('REVOKE ALL ON TABLE titus.%I FROM service_role',n);
 END IF;
 END LOOP;
END $private$;

CREATE FUNCTION public.titus_radio_establish_self_api_v1(p_ledger_id uuid,p_station_id uuid,p_title text,p_request_id uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $establish$
DECLARE a jsonb; actor uuid; authority uuid; prior titus.radio_establishment_receipts_v1%ROWTYPE;
 station uuid; program uuid;
BEGIN
 IF p_request_id IS NULL OR p_title IS NULL OR p_title<>btrim(p_title)
 OR length(p_title) NOT BETWEEN 1 AND 200 OR p_title~'[[:cntrl:]]'
 THEN RAISE EXCEPTION 'exact establishment intent required' USING ERRCODE='22023'; END IF;
 a:=titus.require_radio_operator_self_v1(p_ledger_id,CASE WHEN p_station_id IS NULL THEN 'establish_station' ELSE 'establish_program' END);
 actor:=(a->>'personId')::uuid; authority:=(a->>'responsibilityId')::uuid;
 IF p_station_id IS NOT NULL THEN
  PERFORM 1 FROM titus.radio_stations_v1 WHERE station_id=p_station_id AND ledger_id=p_ledger_id AND retired_at IS NULL FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'station unavailable' USING ERRCODE='42501'; END IF;
 END IF;
 SELECT * INTO prior FROM titus.radio_establishment_receipts_v1 WHERE actor_id=actor AND request_id=p_request_id;
 IF prior.request_id IS NOT NULL THEN
  IF prior.ledger_id IS DISTINCT FROM p_ledger_id OR prior.responsibility_id IS DISTINCT FROM authority
  OR prior.title IS DISTINCT FROM p_title OR (p_station_id IS NULL AND prior.program_id IS NOT NULL)
  OR (p_station_id IS NOT NULL AND (prior.program_id IS NULL OR prior.station_id IS DISTINCT FROM p_station_id))
  THEN RAISE EXCEPTION 'conflicting establishment request' USING ERRCODE='23505'; END IF;
  station:=prior.station_id; program:=prior.program_id;
  PERFORM 1 FROM titus.radio_stations_v1 WHERE station_id=station AND ledger_id=p_ledger_id AND retired_at IS NULL FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'station unavailable' USING ERRCODE='42501'; END IF;
  IF program IS NOT NULL THEN
   PERFORM 1 FROM titus.radio_programs_v1 WHERE program_id=program AND station_id=station AND retired_at IS NULL FOR SHARE;
   IF NOT FOUND THEN RAISE EXCEPTION 'program unavailable' USING ERRCODE='42501'; END IF;
  END IF;
 ELSE
  IF p_station_id IS NULL THEN
   INSERT INTO titus.radio_stations_v1(ledger_id,title) VALUES(p_ledger_id,p_title) RETURNING station_id INTO station;
  ELSE
   station:=p_station_id;
   INSERT INTO titus.radio_programs_v1(station_id,title) VALUES(station,p_title) RETURNING program_id INTO program;
  END IF;
  INSERT INTO titus.radio_establishment_receipts_v1 VALUES(actor,p_request_id,authority,p_ledger_id,station,program,p_title);
 END IF;
 RETURN jsonb_build_object('contractVersion','titus_radio_establishment_v1','stationId',station,'programId',program,
  'alreadyExists',prior.request_id IS NOT NULL);
END $establish$;

CREATE FUNCTION public.titus_radio_offer_subscription_self_api_v1(p_ledger_id uuid,p_station_id uuid,p_program_id uuid,p_recipient_id uuid,p_membership_id uuid,p_request_id uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $offer$
DECLARE a jsonb; actor uuid; authority uuid; prior titus.radio_subscription_offers_v1%ROWTYPE; result uuid;
BEGIN
 IF p_request_id IS NULL OR p_station_id IS NULL OR p_recipient_id IS NULL THEN
 RAISE EXCEPTION 'exact subscription offer required' USING ERRCODE='22023'; END IF;
 a:=titus.require_radio_operator_self_v1(p_ledger_id,'offer_subscription');
 actor:=(a->>'personId')::uuid; authority:=(a->>'responsibilityId')::uuid;
 PERFORM 1 FROM titus.radio_stations_v1 WHERE station_id=p_station_id AND ledger_id=p_ledger_id AND retired_at IS NULL FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'station unavailable' USING ERRCODE='42501'; END IF;
 IF p_program_id IS NOT NULL THEN
 PERFORM 1 FROM titus.radio_programs_v1 WHERE program_id=p_program_id AND station_id=p_station_id AND retired_at IS NULL FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'program unavailable' USING ERRCODE='42501'; END IF; END IF;
 IF NOT EXISTS(SELECT 1 FROM reality.entities WHERE id=p_recipient_id AND entity_kind='person' AND identity_state='canonical')
 THEN RAISE EXCEPTION 'canonical recipient required' USING ERRCODE='42501'; END IF;
 IF p_membership_id IS NOT NULL THEN
 PERFORM 1 FROM titus.library_memberships_v1 m WHERE m.membership_id=p_membership_id
 AND m.ledger_id=p_ledger_id AND m.person_id=p_recipient_id AND m.accepted_at<=clock_timestamp()
 AND (m.valid_until IS NULL OR m.valid_until>clock_timestamp())
 AND NOT EXISTS(SELECT 1 FROM titus.library_membership_endings_v1 e WHERE e.membership_id=m.membership_id AND e.ended_at<=clock_timestamp()) FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'membership unavailable' USING ERRCODE='42501'; END IF; END IF;
 SELECT * INTO prior FROM titus.radio_subscription_offers_v1 WHERE issuer_id=actor AND request_id=p_request_id;
 IF prior.offer_id IS NOT NULL THEN
 IF prior.issuer_responsibility_id IS DISTINCT FROM authority OR prior.ledger_id IS DISTINCT FROM p_ledger_id
 OR prior.station_id IS DISTINCT FROM p_station_id OR prior.program_id IS DISTINCT FROM p_program_id
 OR prior.recipient_id IS DISTINCT FROM p_recipient_id OR prior.membership_id IS DISTINCT FROM p_membership_id
 THEN RAISE EXCEPTION 'conflicting subscription offer' USING ERRCODE='23505'; END IF;
 result:=prior.offer_id;
 ELSE
 INSERT INTO titus.radio_subscription_offers_v1(issuer_id,issuer_responsibility_id,recipient_id,ledger_id,station_id,program_id,membership_id,request_id)
 VALUES(actor,authority,p_recipient_id,p_ledger_id,p_station_id,p_program_id,p_membership_id,p_request_id) RETURNING offer_id INTO result;
 END IF;
 RETURN jsonb_build_object('contractVersion','titus_radio_subscription_offer_v1','offerId',result,'alreadyExists',prior.offer_id IS NOT NULL);
END $offer$;

-- Acceptance is deliberately not implemented in this increment. It needs
-- current named-recipient consent, current original issuer admission and exact
-- operation authority, fresh membership/source validation and cancellation.
-- Offer alone NEVER enters the subscription collection.
REVOKE ALL ON FUNCTION public.titus_radio_establish_self_api_v1(uuid,uuid,text,uuid),
 public.titus_radio_offer_subscription_self_api_v1(uuid,uuid,uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated;
DO $acl$
BEGIN
 IF EXISTS(SELECT FROM pg_roles WHERE rolname='service_role') THEN
 EXECUTE 'REVOKE ALL ON FUNCTION titus.require_radio_operator_self_v1(uuid,text), public.titus_radio_establish_self_api_v1(uuid,uuid,text,uuid), public.titus_radio_offer_subscription_self_api_v1(uuid,uuid,uuid,uuid,uuid,uuid) FROM service_role';
 END IF;
END $acl$;
GRANT EXECUTE ON FUNCTION public.titus_radio_establish_self_api_v1(uuid,uuid,text,uuid),
 public.titus_radio_offer_subscription_self_api_v1(uuid,uuid,uuid,uuid,uuid,uuid) TO authenticated;


-- Promoted source component 5: radio_subscription_disposition_candidate.sql
-- HELD addressed subscription disposition. No billing, real issuer or seed.
-- Same native Ledger and canonical signed Person as the other Radio commands.
DO $preflight$
BEGIN
  IF to_regclass('titus.radio_subscription_offers_v1') IS NULL THEN
  RAISE EXCEPTION 'Radio source prerequisite missing: titus.radio_subscription_offers_v1' USING ERRCODE='42501';
 END IF;
END $preflight$;
CREATE TABLE titus.radio_subscription_offer_cancellations_v1 (
 offer_id uuid PRIMARY KEY REFERENCES titus.radio_subscription_offers_v1(offer_id),
 issuer_id uuid NOT NULL REFERENCES reality.entities(id),
 request_id uuid NOT NULL,
 cancelled_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 UNIQUE(issuer_id,request_id)
);
ALTER TABLE titus.radio_subscription_offer_cancellations_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON titus.radio_subscription_offer_cancellations_v1 FROM PUBLIC,anon,authenticated;
CREATE TRIGGER immutable_original BEFORE UPDATE OR DELETE ON titus.radio_subscription_offer_cancellations_v1
 FOR EACH ROW EXECUTE FUNCTION titus.reject_account_context_original_mutation_v1();

CREATE FUNCTION public.titus_radio_accept_subscription_self_api_v1(p_offer_id uuid,p_request_id uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $accept$
DECLARE actor uuid; o titus.radio_subscription_offers_v1%ROWTYPE;
 prior titus.radio_subscription_acceptances_v1%ROWTYPE;
 institution uuid; admissions uuid[]; authorities uuid[]; result uuid; at_time timestamptz;
BEGIN
 IF p_offer_id IS NULL OR p_request_id IS NULL THEN
 RAISE EXCEPTION 'exact acceptance required' USING ERRCODE='22023'; END IF;
 actor:=atlas.current_person_for_private_course_v1();
 SELECT * INTO o FROM titus.radio_subscription_offers_v1 WHERE offer_id=p_offer_id AND recipient_id=actor;
 IF o.offer_id IS NULL THEN RAISE EXCEPTION 'offer unavailable' USING ERRCODE='42501'; END IF;
 -- All disposition commands lock Ledger first. Never impersonate issuer.
 SELECT l.subject_entity_id INTO institution FROM ledger.ledgers l JOIN reality.entities e ON e.id=l.subject_entity_id
 WHERE l.id=o.ledger_id AND l.ledger_state='active' AND l.retired_at IS NULL
 AND e.identity_state='canonical' AND e.entity_kind IN ('business','organization') FOR UPDATE OF l;
 IF institution IS NULL THEN RAISE EXCEPTION 'offer unavailable' USING ERRCODE='42501'; END IF;
 SELECT array_agg(x.admission_id) INTO admissions FROM (
  SELECT a.admission_id FROM titus.institution_account_admissions_v1 a
  WHERE a.ledger_id=o.ledger_id AND a.institution_entity_id=institution AND a.person_entity_id=o.issuer_id
  AND a.accepted_at<=clock_timestamp() AND NOT EXISTS (
   SELECT 1 FROM titus.institution_account_admission_withdrawals_v1 w WHERE w.admission_id=a.admission_id AND w.ended_at<=clock_timestamp())
  FOR UPDATE
 ) x;
 IF cardinality(admissions) IS DISTINCT FROM 1 OR EXISTS(
 SELECT 1 FROM titus.institution_account_admission_withdrawals_v1 w WHERE w.admission_id=admissions[1] AND w.ended_at<=clock_timestamp())
 THEN RAISE EXCEPTION 'offer unavailable' USING ERRCODE='42501'; END IF;
 SELECT array_agg(x.id) INTO authorities FROM (
 SELECT r.id FROM reality.responsibility_relations r
 WHERE r.carrier_person_entity_id=o.issuer_id AND r.responsibility_key='institution_publication_management'
 AND r.jurisdiction_kind='entity' AND r.jurisdiction_entity_id=institution AND r.jurisdiction_domain IS NULL
 AND r.scope=jsonb_build_object('ledgerId',o.ledger_id::text)
 AND r.relation_state='active' AND r.ended_at IS NULL AND r.began_at<=clock_timestamp()
 AND 'offer_subscription'=ANY(r.permitted_operations) FOR SHARE
 ) x;
 IF cardinality(authorities) IS DISTINCT FROM 1 OR authorities[1] IS DISTINCT FROM o.issuer_responsibility_id
 OR reality.resolve_responsibility_relation_v1(o.issuer_id,'institution_publication_management','offer_subscription','entity',
 institution,NULL,jsonb_build_object('ledgerId',o.ledger_id::text)) IS DISTINCT FROM o.issuer_responsibility_id
 THEN RAISE EXCEPTION 'offer unavailable' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM titus.radio_subscription_offers_v1 WHERE offer_id=p_offer_id FOR UPDATE;
 IF EXISTS(SELECT 1 FROM titus.radio_subscription_offer_cancellations_v1 WHERE offer_id=p_offer_id)
 THEN RAISE EXCEPTION 'offer unavailable' USING ERRCODE='42501'; END IF;
 at_time:=clock_timestamp();
 PERFORM 1 FROM titus.radio_stations_v1 WHERE station_id=o.station_id AND ledger_id=o.ledger_id AND retired_at IS NULL AND established_at<=at_time FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'offer unavailable' USING ERRCODE='42501'; END IF;
 IF o.program_id IS NOT NULL THEN
 PERFORM 1 FROM titus.radio_programs_v1 WHERE program_id=o.program_id AND station_id=o.station_id AND retired_at IS NULL AND established_at<=at_time FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'offer unavailable' USING ERRCODE='42501'; END IF; END IF;
 IF o.membership_id IS NOT NULL THEN
 PERFORM 1 FROM titus.library_memberships_v1 m WHERE m.membership_id=o.membership_id AND m.person_id=actor AND m.ledger_id=o.ledger_id
 AND m.accepted_at<=at_time AND (m.valid_until IS NULL OR m.valid_until>at_time) FOR UPDATE;
 IF NOT FOUND OR EXISTS(SELECT 1 FROM titus.library_membership_endings_v1 e WHERE e.membership_id=o.membership_id AND e.ended_at<=clock_timestamp())
 THEN RAISE EXCEPTION 'offer unavailable' USING ERRCODE='42501'; END IF; END IF;
 SELECT * INTO prior FROM titus.radio_subscription_acceptances_v1 WHERE offer_id=p_offer_id;
 IF prior.offer_id IS NOT NULL THEN
 IF prior.recipient_id IS DISTINCT FROM actor OR prior.request_id IS DISTINCT FROM p_request_id
 THEN RAISE EXCEPTION 'conflicting acceptance' USING ERRCODE='23505'; END IF;
 IF EXISTS(SELECT 1 FROM titus.radio_subscription_endings_v1 WHERE subscription_id=prior.subscription_id AND ended_at<=clock_timestamp())
 THEN RAISE EXCEPTION 'subscription ended' USING ERRCODE='42501'; END IF;
 result:=prior.subscription_id;
 ELSE
 -- Recheck signed recipient before creating the original.
 IF atlas.current_person_for_private_course_v1() IS DISTINCT FROM actor THEN
 RAISE EXCEPTION 'recipient changed' USING ERRCODE='42501'; END IF;
 INSERT INTO titus.radio_subscriptions_v1(station_id,ledger_id,program_id,person_id,membership_id,issuer_person_id,source_receipt,accepted_at)
 VALUES(o.station_id,o.ledger_id,o.program_id,actor,o.membership_id,o.issuer_id,'radio-offer:'||o.offer_id::text,clock_timestamp())
 RETURNING subscription_id INTO result;
 INSERT INTO titus.radio_subscription_acceptances_v1 VALUES(o.offer_id,actor,p_request_id,result);
 END IF;
 RETURN jsonb_build_object('contractVersion','titus_radio_subscription_accept_v1','subscriptionId',result,'alreadyExists',prior.offer_id IS NOT NULL);
END $accept$;

CREATE FUNCTION public.titus_radio_cancel_subscription_offer_self_api_v1(p_offer_id uuid,p_request_id uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $cancel$
DECLARE actor uuid; o titus.radio_subscription_offers_v1%ROWTYPE; standing jsonb;
 prior titus.radio_subscription_offer_cancellations_v1%ROWTYPE;
BEGIN
 IF p_offer_id IS NULL OR p_request_id IS NULL THEN RAISE EXCEPTION 'exact cancellation required' USING ERRCODE='22023'; END IF;
 actor:=atlas.current_person_for_private_course_v1();
 SELECT * INTO o FROM titus.radio_subscription_offers_v1 WHERE offer_id=p_offer_id AND issuer_id=actor;
 IF o.offer_id IS NULL THEN RAISE EXCEPTION 'offer unavailable' USING ERRCODE='42501'; END IF;
 standing:=titus.require_radio_operator_self_v1(o.ledger_id,'offer_subscription');
 IF (standing->>'responsibilityId')::uuid IS DISTINCT FROM o.issuer_responsibility_id THEN
 RAISE EXCEPTION 'offer unavailable' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM titus.radio_subscription_offers_v1 WHERE offer_id=p_offer_id FOR UPDATE;
 IF EXISTS(SELECT 1 FROM titus.radio_subscription_acceptances_v1 WHERE offer_id=p_offer_id)
 THEN RAISE EXCEPTION 'accepted offer requires subscription termination' USING ERRCODE='42501'; END IF;
 SELECT * INTO prior FROM titus.radio_subscription_offer_cancellations_v1 WHERE offer_id=p_offer_id;
 IF prior.offer_id IS NOT NULL THEN
 IF prior.issuer_id IS DISTINCT FROM actor OR prior.request_id IS DISTINCT FROM p_request_id
 THEN RAISE EXCEPTION 'conflicting cancellation' USING ERRCODE='23505'; END IF;
 ELSE INSERT INTO titus.radio_subscription_offer_cancellations_v1(offer_id,issuer_id,request_id) VALUES(p_offer_id,actor,p_request_id);
 END IF;
 RETURN jsonb_build_object('contractVersion','titus_radio_subscription_cancel_v1','offerId',p_offer_id,'alreadyExists',prior.offer_id IS NOT NULL);
END $cancel$;
REVOKE ALL ON FUNCTION public.titus_radio_accept_subscription_self_api_v1(uuid,uuid),
 public.titus_radio_cancel_subscription_offer_self_api_v1(uuid,uuid) FROM PUBLIC,anon,authenticated;
DO $acl$
BEGIN
 IF EXISTS(SELECT FROM pg_roles WHERE rolname='service_role') THEN
 EXECUTE 'REVOKE ALL ON titus.radio_subscription_offer_cancellations_v1 FROM service_role';
 EXECUTE 'REVOKE ALL ON FUNCTION public.titus_radio_accept_subscription_self_api_v1(uuid,uuid), public.titus_radio_cancel_subscription_offer_self_api_v1(uuid,uuid) FROM service_role';
 END IF;
END $acl$;
GRANT EXECUTE ON FUNCTION public.titus_radio_accept_subscription_self_api_v1(uuid,uuid),
 public.titus_radio_cancel_subscription_offer_self_api_v1(uuid,uuid) TO authenticated;


-- Promoted source component 6: radio_subscription_recipient_candidate.sql
-- HELD Radio recipient inbox and subscription termination. Scratch only.
DO $preflight$
BEGIN
  IF to_regclass('titus.radio_subscription_offer_cancellations_v1') IS NULL THEN
  RAISE EXCEPTION 'Radio source prerequisite missing: titus.radio_subscription_offer_cancellations_v1' USING ERRCODE='42501';
 END IF;
END $preflight$;

-- Offers visible only to named recipient; no roster or issuer identity details.
-- An inbox row is not authority: acceptance rechecks and locks actual sources.
CREATE FUNCTION public.titus_radio_subscription_inbox_self_api_v1()
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $inbox$
DECLARE actor uuid; at_time timestamptz; rows jsonb; total bigint;
BEGIN
 actor:=atlas.current_person_for_private_course_v1();
 IF actor IS NULL THEN RAISE EXCEPTION 'current Person required' USING ERRCODE='42501'; END IF;
 at_time:=clock_timestamp();
 SELECT count(*),coalesce(jsonb_agg(jsonb_build_object('offerId',x.offer_id,
 'stationId',x.station_id,'stationName',x.station_name,'programId',x.program_id,
 'programName',x.program_name,'includedInMembership',x.included) ORDER BY x.offered_at,x.offer_id),'[]'::jsonb)
 INTO total,rows FROM (
 SELECT o.offer_id,o.station_id,s.title AS station_name,o.program_id,p.title AS program_name,
 o.membership_id IS NOT NULL AS included,o.offered_at
 FROM titus.radio_subscription_offers_v1 o
 JOIN ledger.ledgers l ON l.id=o.ledger_id AND l.ledger_state='active' AND l.retired_at IS NULL
 JOIN reality.entities e ON e.id=l.subject_entity_id AND e.identity_state='canonical' AND e.entity_kind IN ('business','organization')
 JOIN titus.radio_stations_v1 s ON s.station_id=o.station_id AND s.ledger_id=o.ledger_id AND s.retired_at IS NULL AND s.established_at<=at_time
 LEFT JOIN titus.radio_programs_v1 p ON p.program_id=o.program_id AND p.station_id=o.station_id
 LEFT JOIN titus.library_memberships_v1 m ON m.membership_id=o.membership_id AND m.ledger_id=o.ledger_id AND m.person_id=actor
 WHERE o.recipient_id=actor AND o.offered_at<=at_time
 AND NOT EXISTS(SELECT 1 FROM titus.radio_subscription_acceptances_v1 a WHERE a.offer_id=o.offer_id)
 AND NOT EXISTS(SELECT 1 FROM titus.radio_subscription_offer_cancellations_v1 c WHERE c.offer_id=o.offer_id)
 AND (o.program_id IS NULL OR (p.program_id IS NOT NULL AND p.retired_at IS NULL AND p.established_at<=at_time))
 AND (o.membership_id IS NULL OR (m.membership_id IS NOT NULL AND m.accepted_at<=at_time AND (m.valid_until IS NULL OR m.valid_until>at_time)
 AND NOT EXISTS(SELECT 1 FROM titus.library_membership_endings_v1 me WHERE me.membership_id=m.membership_id AND me.ended_at<=at_time)))
 AND (SELECT count(*) FROM titus.institution_account_admissions_v1 a WHERE a.ledger_id=o.ledger_id AND a.institution_entity_id=l.subject_entity_id
 AND a.person_entity_id=o.issuer_id AND a.accepted_at<=at_time
 AND NOT EXISTS(SELECT 1 FROM titus.institution_account_admission_withdrawals_v1 w WHERE w.admission_id=a.admission_id AND w.ended_at<=at_time))=1
 AND (SELECT count(*) FROM reality.responsibility_relations r WHERE r.carrier_person_entity_id=o.issuer_id
 AND r.responsibility_key='institution_publication_management' AND r.jurisdiction_kind='entity'
 AND r.jurisdiction_entity_id=l.subject_entity_id AND r.jurisdiction_domain IS NULL
 AND r.scope=jsonb_build_object('ledgerId',o.ledger_id::text) AND r.relation_state='active'
 AND r.ended_at IS NULL AND r.began_at<=at_time AND 'offer_subscription'=ANY(r.permitted_operations))=1
 AND EXISTS(SELECT 1 FROM reality.responsibility_relations r WHERE r.id=o.issuer_responsibility_id
 AND r.carrier_person_entity_id=o.issuer_id AND r.responsibility_key='institution_publication_management'
 AND r.jurisdiction_kind='entity' AND r.jurisdiction_entity_id=l.subject_entity_id AND r.jurisdiction_domain IS NULL
 AND r.scope=jsonb_build_object('ledgerId',o.ledger_id::text) AND r.relation_state='active'
 AND r.ended_at IS NULL AND r.began_at<=at_time AND 'offer_subscription'=ANY(r.permitted_operations))
 AND reality.resolve_responsibility_relation_v1(o.issuer_id,'institution_publication_management','offer_subscription','entity',
 l.subject_entity_id,NULL,jsonb_build_object('ledgerId',o.ledger_id::text))=o.issuer_responsibility_id
 ORDER BY o.offered_at,o.offer_id LIMIT 101
 ) x;
 IF total>100 THEN RAISE EXCEPTION 'Radio inbox exceeds response bound' USING ERRCODE='54000'; END IF;
 RETURN jsonb_build_object('contractVersion','titus_radio_subscription_inbox_v1','personId',actor,'offers',rows);
END $inbox$;

-- Subscriber can always leave their own subscription, even after publisher
-- standing is lost. No deletion of original or unrelated memberships.
-- Lock order: Ledger, subscription. Publisher termination is separate scope.
CREATE FUNCTION public.titus_radio_end_subscription_self_api_v1(p_subscription_id uuid,p_request_id uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $end$
DECLARE actor uuid; s titus.radio_subscriptions_v1%ROWTYPE; prior titus.radio_subscription_endings_v1%ROWTYPE;
 receipt text;
BEGIN
 IF p_subscription_id IS NULL OR p_request_id IS NULL THEN RAISE EXCEPTION 'exact termination required' USING ERRCODE='22023'; END IF;
 actor:=atlas.current_person_for_private_course_v1();
 SELECT * INTO s FROM titus.radio_subscriptions_v1 WHERE subscription_id=p_subscription_id AND person_id=actor;
 IF s.subscription_id IS NULL THEN RAISE EXCEPTION 'subscription unavailable' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM ledger.ledgers WHERE id=s.ledger_id FOR UPDATE;
 SELECT * INTO s FROM titus.radio_subscriptions_v1 WHERE subscription_id=p_subscription_id AND person_id=actor FOR UPDATE;
 IF s.subscription_id IS NULL OR atlas.current_person_for_private_course_v1() IS DISTINCT FROM actor
 THEN RAISE EXCEPTION 'subscription unavailable' USING ERRCODE='42501'; END IF;
 receipt:='radio-end:'||actor::text||':'||p_request_id::text;
 SELECT * INTO prior FROM titus.radio_subscription_endings_v1 WHERE subscription_id=p_subscription_id;
 IF prior.subscription_id IS NOT NULL THEN
 IF prior.ended_by_person_id IS DISTINCT FROM actor OR prior.source_receipt IS DISTINCT FROM receipt
 THEN RAISE EXCEPTION 'conflicting termination' USING ERRCODE='23505'; END IF;
 ELSE
 INSERT INTO titus.radio_subscription_endings_v1(subscription_id,ended_by_person_id,source_receipt,ended_at)
 VALUES(p_subscription_id,actor,receipt,clock_timestamp());
 END IF;
 RETURN jsonb_build_object('contractVersion','titus_radio_subscription_end_v1','subscriptionId',p_subscription_id,'alreadyExists',prior.subscription_id IS NOT NULL);
END $end$;
REVOKE ALL ON FUNCTION public.titus_radio_subscription_inbox_self_api_v1(),public.titus_radio_end_subscription_self_api_v1(uuid,uuid) FROM PUBLIC,anon,authenticated;
DO $acl$
BEGIN
 IF EXISTS(SELECT FROM pg_roles WHERE rolname='service_role') THEN
 EXECUTE 'REVOKE ALL ON FUNCTION public.titus_radio_subscription_inbox_self_api_v1(),public.titus_radio_end_subscription_self_api_v1(uuid,uuid) FROM service_role';
 END IF;
END $acl$;
GRANT EXECUTE ON FUNCTION public.titus_radio_subscription_inbox_self_api_v1(),public.titus_radio_end_subscription_self_api_v1(uuid,uuid) TO authenticated;


-- Promoted source component 7: radio_operator_workspace_candidate.sql
-- HELD publisher working projection. No roster, listener metrics, rights,
-- media URLs, public station directory or new permission issuer.
DO $preflight$
BEGIN
  IF to_regprocedure('titus.require_radio_operator_self_v1(uuid,text)') IS NULL THEN
  RAISE EXCEPTION 'Radio source prerequisite missing: titus.require_radio_operator_self_v1(uuid,text)' USING ERRCODE='42501';
 END IF;
END $preflight$;
CREATE FUNCTION public.titus_radio_operator_workspace_self_api_v1(p_ledger_id uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $workspace$
DECLARE actor uuid; op text; standing jsonb; operations text[]:=ARRAY[]::text[];
 stations jsonb; programs jsonb; station_count bigint; program_count bigint;
 at_time timestamptz;
BEGIN
 actor:=atlas.current_person_for_private_course_v1();
 IF actor IS NULL OR p_ledger_id IS NULL THEN
 RAISE EXCEPTION 'operator workspace unavailable' USING ERRCODE='42501'; END IF;
 -- Reuse operation-specific checks, never expand one permission into another.
 -- Held narrow working read: an allowed establishment/offer operation allows
 -- basic same-Ledger station/program names, not subscriber data or publications.
 FOREACH op IN ARRAY ARRAY['establish_station','establish_program','offer_subscription','stage_edition','publish_edition'] LOOP
  BEGIN
   standing:=titus.require_radio_operator_self_v1(p_ledger_id,op);
   IF (standing->>'personId')::uuid IS DISTINCT FROM actor THEN RAISE EXCEPTION 'actor changed' USING ERRCODE='42501'; END IF;
   operations:=array_append(operations,op);
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
 END LOOP;
 IF cardinality(operations)=0 THEN RAISE EXCEPTION 'operator workspace unavailable' USING ERRCODE='42501'; END IF;
 at_time:=clock_timestamp();
 SELECT count(*),coalesce(jsonb_agg(jsonb_build_object('stationId',x.station_id,'title',x.title) ORDER BY x.title,x.station_id),'[]'::jsonb)
 INTO station_count,stations FROM (
 SELECT station_id,title FROM titus.radio_stations_v1
 WHERE ledger_id=p_ledger_id AND retired_at IS NULL AND established_at<=at_time
 ORDER BY title,station_id LIMIT 101) x;
 SELECT count(*),coalesce(jsonb_agg(jsonb_build_object('programId',x.program_id,'stationId',x.station_id,'title',x.title) ORDER BY x.title,x.program_id),'[]'::jsonb)
 INTO program_count,programs FROM (
 SELECT p.program_id,p.station_id,p.title FROM titus.radio_programs_v1 p
 JOIN titus.radio_stations_v1 s ON s.station_id=p.station_id
 WHERE s.ledger_id=p_ledger_id AND s.retired_at IS NULL AND s.established_at<=at_time
 AND p.retired_at IS NULL AND p.established_at<=at_time
 ORDER BY p.title,p.program_id LIMIT 1001) x;
 IF station_count>100 OR program_count>1000 THEN RAISE EXCEPTION 'operator workspace exceeds bound' USING ERRCODE='54000'; END IF;
 RETURN jsonb_build_object('contractVersion','titus_radio_operator_workspace_v1','personId',actor,
 'ledgerId',p_ledger_id,'operations',to_jsonb(operations),'stations',stations,'programs',programs);
END $workspace$;
REVOKE ALL ON FUNCTION public.titus_radio_operator_workspace_self_api_v1(uuid) FROM PUBLIC,anon,authenticated;
DO $acl$
BEGIN
 IF EXISTS(SELECT FROM pg_roles WHERE rolname='service_role') THEN
 EXECUTE 'REVOKE ALL ON FUNCTION public.titus_radio_operator_workspace_self_api_v1(uuid) FROM service_role';
 END IF;
END $acl$;
GRANT EXECUTE ON FUNCTION public.titus_radio_operator_workspace_self_api_v1(uuid) TO authenticated;


-- Promoted source component 8: radio_publication_circulation_component.sql
-- HELD Radio realization/circulation adapter. Applies only after the held
-- canonical U1 + Radio source. Reuses WNPH Work / Expression / Manifestation
-- identity. This adds no Titus Work or Edition registry and publishes nothing
-- during candidate application.
DO $preflight$
BEGIN
  IF to_regclass('titus.radio_programs_v1') IS NULL THEN
  RAISE EXCEPTION 'Radio source prerequisite missing: titus.radio_programs_v1' USING ERRCODE='42501';
 END IF;
 IF to_regclass('titus.radio_stations_v1') IS NULL THEN
  RAISE EXCEPTION 'Radio source prerequisite missing: titus.radio_stations_v1' USING ERRCODE='42501';
 END IF;
 IF to_regclass('wnph.historical_works') IS NULL THEN
  RAISE EXCEPTION 'Radio source prerequisite missing: wnph.historical_works' USING ERRCODE='42501';
 END IF;
 IF to_regclass('wnph.expressions') IS NULL THEN
  RAISE EXCEPTION 'Radio source prerequisite missing: wnph.expressions' USING ERRCODE='42501';
 END IF;
 IF to_regclass('wnph.manifestations') IS NULL THEN
  RAISE EXCEPTION 'Radio source prerequisite missing: wnph.manifestations' USING ERRCODE='42501';
 END IF;
 IF to_regclass('wnph.rights_components') IS NULL THEN
  RAISE EXCEPTION 'Radio source prerequisite missing: wnph.rights_components' USING ERRCODE='42501';
 END IF;
 IF to_regprocedure('titus.require_radio_operator_self_v1(uuid,text)') IS NULL THEN
  RAISE EXCEPTION 'Radio source prerequisite missing: titus.require_radio_operator_self_v1(uuid,text)' USING ERRCODE='42501';
 END IF;
END $preflight$;

-- The WNPH rights component is the evidence source. This row records the
-- explicit operation grant and its evidence locator/digest; rights status,
-- authorship, custody, and institutional authority do not imply this grant.
CREATE TABLE titus.radio_distribution_rights_v1 (
 right_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 right_key text NOT NULL UNIQUE CHECK (btrim(right_key)<>''),
 rights_component_id uuid NOT NULL REFERENCES wnph.rights_components(id) ON DELETE RESTRICT,
 work_id uuid NOT NULL REFERENCES wnph.historical_works(id) ON DELETE RESTRICT,
 expression_id uuid NOT NULL REFERENCES wnph.expressions(id) ON DELETE RESTRICT,
 manifestation_id uuid NOT NULL REFERENCES wnph.manifestations(id) ON DELETE RESTRICT,
 grantor_label text NOT NULL CHECK (btrim(grantor_label)<>''),
 evidence_locator text NOT NULL CHECK (btrim(evidence_locator)<>''),
 evidence_sha256 text NOT NULL CHECK (evidence_sha256 ~ '^[0-9a-f]{64}$'),
 permitted_operations text[] NOT NULL CHECK (
   cardinality(permitted_operations)>0 AND
   permitted_operations <@ ARRAY['private_catalog','private_stream','private_read']::text[]),
 valid_from timestamptz NOT NULL,
 valid_until timestamptz,
 supersedes_right_id uuid UNIQUE REFERENCES titus.radio_distribution_rights_v1(right_id) ON DELETE RESTRICT,
 recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 CHECK (valid_until IS NULL OR valid_until>valid_from),
 CHECK (supersedes_right_id IS NULL OR supersedes_right_id<>right_id),
 UNIQUE(right_id,work_id,expression_id,manifestation_id)
);
CREATE UNIQUE INDEX radio_distribution_rights_active_key_v1
 ON titus.radio_distribution_rights_v1(right_key) WHERE supersedes_right_id IS NULL;
ALTER TABLE titus.radio_distribution_rights_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON titus.radio_distribution_rights_v1 FROM PUBLIC,anon,authenticated;
DO $service_role_acl$
BEGIN
 IF to_regrole('service_role') IS NOT NULL THEN
  EXECUTE 'REVOKE ALL ON titus.radio_distribution_rights_v1 FROM service_role';
 END IF;
END $service_role_acl$;

-- This receipt is inserted only by the approved signed producer/verification
-- carrier after private Storage readback. No client INSERT/UPDATE/DELETE path.
CREATE TABLE titus.radio_verified_artifact_admissions_v1 (
 admission_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 admission_key text NOT NULL UNIQUE CHECK (btrim(admission_key)<>''),
 work_id uuid NOT NULL REFERENCES wnph.historical_works(id) ON DELETE RESTRICT,
 expression_id uuid NOT NULL REFERENCES wnph.expressions(id) ON DELETE RESTRICT,
 manifestation_id uuid NOT NULL REFERENCES wnph.manifestations(id) ON DELETE RESTRICT,
 delivery_package_id uuid NOT NULL REFERENCES transcript_core.delivery_packages(id) ON DELETE RESTRICT,
 asset_id uuid NOT NULL REFERENCES transcript_core.assets(id) ON DELETE RESTRICT,
 artifact_role text NOT NULL CHECK (artifact_role IN ('listening_mp3','written_pdf')),
 artifact_sha256 text NOT NULL CHECK (artifact_sha256 ~ '^[0-9a-f]{64}$'),
 byte_size bigint NOT NULL CHECK (byte_size>0),
 source_master_sha256 text NOT NULL CHECK (source_master_sha256 ~ '^[0-9a-f]{64}$'),
 export_receipt_sha256 text NOT NULL CHECK (export_receipt_sha256 ~ '^[0-9a-f]{64}$'),
 readback_sha256 text NOT NULL CHECK (readback_sha256 ~ '^[0-9a-f]{64}$'),
 verification_receipt_sha256 text NOT NULL CHECK (verification_receipt_sha256 ~ '^[0-9a-f]{64}$'),
 verified_at timestamptz NOT NULL,
 CHECK (artifact_sha256=readback_sha256),
 UNIQUE(admission_id,work_id,expression_id,manifestation_id)
);
ALTER TABLE titus.radio_verified_artifact_admissions_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON titus.radio_verified_artifact_admissions_v1 FROM PUBLIC,anon,authenticated;
DO $service_role_acl$
BEGIN
 IF to_regrole('service_role') IS NOT NULL THEN
  EXECUTE 'REVOKE ALL ON titus.radio_verified_artifact_admissions_v1 FROM service_role';
 END IF;
END $service_role_acl$;

-- A staging record is private and has no catalog or delivery effect.
CREATE TABLE titus.radio_publication_staging_v1 (
 staging_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 actor_id uuid NOT NULL REFERENCES reality.entities(id) ON DELETE RESTRICT,
 request_id uuid NOT NULL,
 ledger_id uuid NOT NULL REFERENCES ledger.ledgers(id) ON DELETE RESTRICT,
 program_id uuid NOT NULL REFERENCES titus.radio_programs_v1(program_id) ON DELETE RESTRICT,
 work_id uuid NOT NULL REFERENCES wnph.historical_works(id) ON DELETE RESTRICT,
 expression_id uuid NOT NULL REFERENCES wnph.expressions(id) ON DELETE RESTRICT,
 manifestation_id uuid NOT NULL REFERENCES wnph.manifestations(id) ON DELETE RESTRICT,
 right_id uuid NOT NULL,
 artifact_admission_id uuid NOT NULL REFERENCES titus.radio_verified_artifact_admissions_v1(admission_id) ON DELETE RESTRICT,
 staged_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 UNIQUE(actor_id,request_id),
 UNIQUE(staging_id,work_id,expression_id,manifestation_id,artifact_admission_id,right_id),
 FOREIGN KEY(right_id,work_id,expression_id,manifestation_id)
  REFERENCES titus.radio_distribution_rights_v1(right_id,work_id,expression_id,manifestation_id) ON DELETE RESTRICT
);
ALTER TABLE titus.radio_publication_staging_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON titus.radio_publication_staging_v1 FROM PUBLIC,anon,authenticated;
DO $service_role_acl$
BEGIN
 IF to_regrole('service_role') IS NOT NULL THEN
  EXECUTE 'REVOKE ALL ON titus.radio_publication_staging_v1 FROM service_role';
 END IF;
END $service_role_acl$;

-- The publication receipt is the atomic Publish transition. Immutable receipt
-- makes one completed command immediately catalog-eligible; staging alone is
-- never eligible. No review queue or implicit publication.
CREATE TABLE titus.radio_publication_receipts_v1 (
 publication_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 staging_id uuid NOT NULL UNIQUE,
 work_id uuid NOT NULL,
 expression_id uuid NOT NULL,
 manifestation_id uuid NOT NULL,
 artifact_admission_id uuid NOT NULL,
 right_id uuid NOT NULL,
 publisher_person_id uuid NOT NULL REFERENCES reality.entities(id) ON DELETE RESTRICT,
 publisher_responsibility_id uuid NOT NULL REFERENCES reality.responsibility_relations(id) ON DELETE RESTRICT,
 ledger_id uuid NOT NULL REFERENCES ledger.ledgers(id) ON DELETE RESTRICT,
 program_id uuid NOT NULL REFERENCES titus.radio_programs_v1(program_id) ON DELETE RESTRICT,
 request_id uuid NOT NULL,
 published_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 FOREIGN KEY(staging_id,work_id,expression_id,manifestation_id,artifact_admission_id,right_id)
   REFERENCES titus.radio_publication_staging_v1(staging_id,work_id,expression_id,manifestation_id,artifact_admission_id,right_id) ON DELETE RESTRICT,
 FOREIGN KEY(right_id,work_id,expression_id,manifestation_id)
   REFERENCES titus.radio_distribution_rights_v1(right_id,work_id,expression_id,manifestation_id) ON DELETE RESTRICT,
 FOREIGN KEY(artifact_admission_id,work_id,expression_id,manifestation_id)
   REFERENCES titus.radio_verified_artifact_admissions_v1(admission_id,work_id,expression_id,manifestation_id) ON DELETE RESTRICT,
 UNIQUE(publisher_person_id,request_id)
);
ALTER TABLE titus.radio_publication_receipts_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON titus.radio_publication_receipts_v1 FROM PUBLIC,anon,authenticated;
DO $service_role_acl$
BEGIN
 IF to_regrole('service_role') IS NOT NULL THEN
  EXECUTE 'REVOKE ALL ON titus.radio_publication_receipts_v1 FROM service_role';
 END IF;
END $service_role_acl$;

CREATE FUNCTION titus.reject_radio_publication_mutation_v1()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $immutable$
BEGIN
 RAISE EXCEPTION 'Radio publication source receipts are append-only' USING ERRCODE='55000';
END $immutable$;
REVOKE ALL ON FUNCTION titus.reject_radio_publication_mutation_v1() FROM PUBLIC,anon,authenticated;
DO $service_role_acl$
BEGIN
 IF to_regrole('service_role') IS NOT NULL THEN
  EXECUTE $revoke$REVOKE ALL ON FUNCTION titus.reject_radio_publication_mutation_v1() FROM service_role$revoke$;
 END IF;
END $service_role_acl$;
CREATE TRIGGER radio_distribution_rights_immutable_v1 BEFORE UPDATE OR DELETE ON titus.radio_distribution_rights_v1
 FOR EACH ROW EXECUTE FUNCTION titus.reject_radio_publication_mutation_v1();
CREATE TRIGGER radio_artifact_admissions_immutable_v1 BEFORE UPDATE OR DELETE ON titus.radio_verified_artifact_admissions_v1
 FOR EACH ROW EXECUTE FUNCTION titus.reject_radio_publication_mutation_v1();
CREATE TRIGGER radio_publication_staging_immutable_v1 BEFORE UPDATE OR DELETE ON titus.radio_publication_staging_v1
 FOR EACH ROW EXECUTE FUNCTION titus.reject_radio_publication_mutation_v1();
CREATE TRIGGER radio_publication_receipts_immutable_v1 BEFORE UPDATE OR DELETE ON titus.radio_publication_receipts_v1
 FOR EACH ROW EXECUTE FUNCTION titus.reject_radio_publication_mutation_v1();

CREATE FUNCTION public.titus_radio_publish_edition_self_api_v1(
 p_ledger_id uuid,p_program_id uuid,p_work_id uuid,p_expression_id uuid,
 p_manifestation_id uuid,p_artifact_admission_id uuid,p_right_id uuid,p_request_id uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $publish$
DECLARE authority jsonb; actor uuid; responsibility uuid; stage titus.radio_publication_staging_v1%ROWTYPE;
 right_row titus.radio_distribution_rights_v1%ROWTYPE; prior titus.radio_publication_receipts_v1%ROWTYPE;
 v_publication uuid; at_time timestamptz:=clock_timestamp();
BEGIN
 IF p_ledger_id IS NULL OR p_program_id IS NULL OR p_work_id IS NULL OR p_expression_id IS NULL
 OR p_manifestation_id IS NULL OR p_artifact_admission_id IS NULL OR p_right_id IS NULL OR p_request_id IS NULL
 THEN RAISE EXCEPTION 'exact Edition publication required' USING ERRCODE='22023'; END IF;
 authority:=titus.require_radio_operator_self_v1(p_ledger_id,'publish_edition');
 actor:=(authority->>'personId')::uuid;
 responsibility:=(authority->>'responsibilityId')::uuid;
 PERFORM 1 FROM titus.radio_programs_v1 p JOIN titus.radio_stations_v1 s ON s.station_id=p.station_id
 WHERE p.program_id=p_program_id AND p.retired_at IS NULL AND s.ledger_id=p_ledger_id AND s.retired_at IS NULL
 FOR UPDATE OF p,s;
 IF NOT FOUND THEN RAISE EXCEPTION 'publication program unavailable' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM ledger.ledgers WHERE id=p_ledger_id AND ledger_state='active' AND retired_at IS NULL FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'publication Ledger unavailable' USING ERRCODE='42501'; END IF;
 SELECT * INTO stage FROM titus.radio_publication_staging_v1
 WHERE actor_id=actor AND ledger_id=p_ledger_id AND program_id=p_program_id AND work_id=p_work_id
 AND expression_id=p_expression_id AND manifestation_id=p_manifestation_id
 AND artifact_admission_id=p_artifact_admission_id AND right_id=p_right_id FOR UPDATE;
 IF stage.staging_id IS NULL THEN RAISE EXCEPTION 'exact staged Edition unavailable' USING ERRCODE='42501'; END IF;
 SELECT * INTO right_row FROM titus.radio_distribution_rights_v1 r
 WHERE r.right_id=p_right_id AND r.work_id=p_work_id AND r.expression_id=p_expression_id
 AND r.manifestation_id=p_manifestation_id AND r.valid_from<=at_time
 AND (r.valid_until IS NULL OR r.valid_until>at_time)
 AND 'private_catalog'=ANY(r.permitted_operations)
 AND EXISTS(SELECT 1 FROM titus.radio_verified_artifact_admissions_v1 ax
   WHERE ax.admission_id=p_artifact_admission_id AND
   ((ax.artifact_role='listening_mp3' AND 'private_stream'=ANY(r.permitted_operations))
    OR (ax.artifact_role='written_pdf' AND 'private_read'=ANY(r.permitted_operations))))
 AND NOT EXISTS(SELECT 1 FROM titus.radio_distribution_rights_v1 successor
   WHERE successor.supersedes_right_id=r.right_id)
 FOR SHARE;
 IF right_row.right_id IS NULL THEN RAISE EXCEPTION 'current exact Edition distribution right unavailable' USING ERRCODE='42501'; END IF;
 IF NOT EXISTS(
   SELECT 1 FROM wnph.rights_components c JOIN wnph.rights_determinations d ON d.id=c.determination_id
   WHERE c.id=right_row.rights_component_id AND d.overall_status='cleared'
   AND c.component_status IN ('public_domain','reuse_permitted','licensed')
   AND c.supersedes_component_id IS NULL AND d.supersedes_determination_id IS NULL
   AND c.rationale IS NOT NULL AND btrim(c.rationale)<>''
   AND ((c.work_id=p_work_id AND c.expression_id IS NULL AND c.manifestation_id IS NULL)
     OR (c.expression_id=p_expression_id AND c.work_id IS NULL AND c.manifestation_id IS NULL)
     OR (c.manifestation_id=p_manifestation_id AND c.work_id IS NULL AND c.expression_id IS NULL))
 ) THEN RAISE EXCEPTION 'source-backed exact rights evidence is not cleared' USING ERRCODE='42501'; END IF;
 IF NOT EXISTS(SELECT 1 FROM wnph.expressions e WHERE e.id=p_expression_id AND e.work_id=p_work_id)
 OR NOT EXISTS(SELECT 1 FROM wnph.expression_manifestations em
   WHERE em.expression_id=p_expression_id AND em.manifestation_id=p_manifestation_id)
 THEN RAISE EXCEPTION 'canonical Work / Expression / Edition correspondence unavailable' USING ERRCODE='42501'; END IF;
 IF NOT EXISTS(SELECT 1 FROM titus.radio_verified_artifact_admissions_v1 a
   JOIN titus.radio_verified_artifact_packages_v1 b ON b.package_id=coalesce(a.delivery_package_id,a.written_delivery_package_id)
    AND b.asset_id=a.asset_id AND b.artifact_sha256=a.artifact_sha256 AND b.byte_size=a.byte_size
    AND b.source_master_sha256 IS NOT DISTINCT FROM a.source_master_sha256 AND b.export_receipt_sha256=a.export_receipt_sha256
   WHERE a.admission_id=p_artifact_admission_id AND a.work_id=p_work_id
    AND a.expression_id=p_expression_id AND a.manifestation_id=p_manifestation_id
    AND a.artifact_sha256=a.readback_sha256)
 THEN RAISE EXCEPTION 'verified artifact admission unavailable' USING ERRCODE='42501'; END IF;
 SELECT * INTO prior FROM titus.radio_publication_receipts_v1
 WHERE publisher_person_id=actor AND request_id=p_request_id;
 IF prior.publication_id IS NOT NULL THEN
  IF prior.staging_id<>stage.staging_id OR prior.right_id<>p_right_id OR prior.program_id<>p_program_id
  THEN RAISE EXCEPTION 'conflicting Publish retry' USING ERRCODE='23505'; END IF;
  v_publication:=prior.publication_id;
 ELSE
  INSERT INTO titus.radio_publication_receipts_v1(staging_id,work_id,expression_id,manifestation_id,
   artifact_admission_id,right_id,publisher_person_id,publisher_responsibility_id,ledger_id,program_id,request_id)
  VALUES(stage.staging_id,p_work_id,p_expression_id,p_manifestation_id,p_artifact_admission_id,p_right_id,
   actor,responsibility,p_ledger_id,p_program_id,p_request_id) RETURNING publication_id INTO v_publication;
 END IF;
 RETURN jsonb_build_object('contractVersion','titus_radio_publish_edition_v1',
  'publicationId',v_publication,'programId',p_program_id,'workId',p_work_id,
  'expressionId',p_expression_id,'editionId',p_manifestation_id,'artifactAdmissionId',p_artifact_admission_id,
  'published',true,'alreadyPublished',prior.publication_id IS NOT NULL);
END $publish$;

REVOKE ALL ON FUNCTION public.titus_radio_publish_edition_self_api_v1(uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid)
 FROM PUBLIC,anon,authenticated;
DO $acl$
BEGIN
 IF EXISTS(SELECT FROM pg_roles WHERE rolname='service_role') THEN
  EXECUTE 'REVOKE ALL ON FUNCTION public.titus_radio_publish_edition_self_api_v1(uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid) FROM service_role';
 END IF;
END $acl$;
GRANT EXECUTE ON FUNCTION public.titus_radio_publish_edition_self_api_v1(uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid) TO authenticated;
-- Incomplete staging is writable only through this current self/authority API.
CREATE FUNCTION public.titus_radio_stage_edition_self_api_v1(
 p_ledger_id uuid,p_program_id uuid,p_work_id uuid,p_expression_id uuid,
 p_manifestation_id uuid,p_artifact_admission_id uuid,p_right_id uuid,p_request_id uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $stage$
DECLARE a jsonb; actor uuid; s titus.radio_publication_staging_v1%ROWTYPE; admission titus.radio_verified_artifact_admissions_v1%ROWTYPE; right_row titus.radio_distribution_rights_v1%ROWTYPE;
BEGIN
 IF p_ledger_id IS NULL OR p_program_id IS NULL OR p_work_id IS NULL OR p_expression_id IS NULL
 OR p_manifestation_id IS NULL OR p_artifact_admission_id IS NULL OR p_right_id IS NULL OR p_request_id IS NULL
 THEN RAISE EXCEPTION 'exact Edition staging required' USING ERRCODE='22023'; END IF;
 a:=titus.require_radio_operator_self_v1(p_ledger_id,'stage_edition');
 actor:=(a->>'personId')::uuid;
 PERFORM 1 FROM titus.radio_programs_v1 p JOIN titus.radio_stations_v1 st ON st.station_id=p.station_id
 WHERE p.program_id=p_program_id AND p.retired_at IS NULL AND st.ledger_id=p_ledger_id AND st.retired_at IS NULL
 FOR SHARE OF p,st;
 IF NOT FOUND THEN RAISE EXCEPTION 'staging program unavailable' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM ledger.ledgers WHERE id=p_ledger_id AND ledger_state='active' AND retired_at IS NULL FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'staging Ledger unavailable' USING ERRCODE='42501'; END IF;
 SELECT * INTO admission FROM titus.radio_verified_artifact_admissions_v1
 WHERE admission_id=p_artifact_admission_id AND work_id=p_work_id
 AND expression_id=p_expression_id AND manifestation_id=p_manifestation_id FOR SHARE;
 IF admission.admission_id IS NULL THEN RAISE EXCEPTION 'verified artifact unavailable' USING ERRCODE='42501'; END IF;
 IF NOT EXISTS(SELECT 1 FROM titus.radio_verified_artifact_packages_v1 b
  JOIN transcript_core.assets asset ON asset.id=b.asset_id AND asset.storage_bucket='transcript-core-generated-renders'
   AND asset.content_hash=b.artifact_sha256 AND asset.byte_size=b.byte_size
  WHERE b.package_id=coalesce(admission.delivery_package_id,admission.written_delivery_package_id) AND b.asset_id=admission.asset_id
   AND b.artifact_sha256=admission.artifact_sha256 AND b.byte_size=admission.byte_size
   AND b.source_master_sha256 IS NOT DISTINCT FROM admission.source_master_sha256
   AND b.export_receipt_sha256=admission.export_receipt_sha256
   AND ((admission.artifact_role='listening_mp3' AND asset.mime_type='audio/mpeg')
     OR (admission.artifact_role='written_pdf' AND asset.mime_type='application/pdf')))
 THEN RAISE EXCEPTION 'verified artifact role or export correspondence unavailable' USING ERRCODE='42501'; END IF;
 SELECT * INTO right_row FROM titus.radio_distribution_rights_v1 r
 WHERE r.right_id=p_right_id AND r.work_id=p_work_id AND r.expression_id=p_expression_id
 AND r.manifestation_id=p_manifestation_id AND r.valid_from<=clock_timestamp()
 AND (r.valid_until IS NULL OR r.valid_until>clock_timestamp())
 AND 'private_catalog'=ANY(r.permitted_operations)
 AND ((admission.artifact_role='listening_mp3' AND 'private_stream'=ANY(r.permitted_operations))
  OR (admission.artifact_role='written_pdf' AND 'private_read'=ANY(r.permitted_operations)))
 AND NOT EXISTS(SELECT 1 FROM titus.radio_distribution_rights_v1 n WHERE n.supersedes_right_id=r.right_id)
 FOR SHARE;
 IF right_row.right_id IS NULL THEN RAISE EXCEPTION 'current exact distribution right unavailable' USING ERRCODE='42501'; END IF;
 IF NOT EXISTS(SELECT 1 FROM wnph.rights_components c JOIN wnph.rights_determinations d ON d.id=c.determination_id
  WHERE c.id=right_row.rights_component_id AND d.overall_status='cleared'
   AND c.component_status IN ('public_domain','reuse_permitted','licensed')
   AND c.supersedes_component_id IS NULL AND d.supersedes_determination_id IS NULL
   AND c.rationale IS NOT NULL AND btrim(c.rationale)<>''
   AND ((c.work_id=p_work_id AND c.expression_id IS NULL AND c.manifestation_id IS NULL)
    OR (c.expression_id=p_expression_id AND c.work_id IS NULL AND c.manifestation_id IS NULL)
    OR (c.manifestation_id=p_manifestation_id AND c.work_id IS NULL AND c.expression_id IS NULL)))
 THEN RAISE EXCEPTION 'source-backed exact rights evidence is not cleared' USING ERRCODE='42501'; END IF;
 IF NOT EXISTS(SELECT 1 FROM wnph.expressions e WHERE e.id=p_expression_id AND e.work_id=p_work_id)
 OR NOT EXISTS(SELECT 1 FROM wnph.expression_manifestations em
   WHERE em.expression_id=p_expression_id AND em.manifestation_id=p_manifestation_id)
 THEN RAISE EXCEPTION 'canonical Work / Expression / Edition correspondence unavailable' USING ERRCODE='42501'; END IF;
 SELECT * INTO s FROM titus.radio_publication_staging_v1
 WHERE actor_id=actor AND request_id=p_request_id;
 IF s.staging_id IS NOT NULL THEN
  IF s.ledger_id<>p_ledger_id OR s.program_id<>p_program_id OR s.work_id<>p_work_id
   OR s.expression_id<>p_expression_id OR s.manifestation_id<>p_manifestation_id
   OR s.artifact_admission_id<>p_artifact_admission_id OR s.right_id<>p_right_id
  THEN RAISE EXCEPTION 'conflicting staging retry' USING ERRCODE='23505'; END IF;
 ELSE
  INSERT INTO titus.radio_publication_staging_v1(actor_id,request_id,ledger_id,program_id,work_id,
   expression_id,manifestation_id,right_id,artifact_admission_id)
  VALUES(actor,p_request_id,p_ledger_id,p_program_id,p_work_id,p_expression_id,p_manifestation_id,p_right_id,p_artifact_admission_id)
  RETURNING * INTO s;
 END IF;
 RETURN jsonb_build_object('contractVersion','titus_radio_stage_edition_v1',
  'stagingId',s.staging_id,'programId',p_program_id,'editionId',p_manifestation_id,'published',false);
END $stage$;

-- This read is deliberately title/status metadata only. It is filtered by
-- independently accepted, current station/program subscription and does not
-- reveal artifact/storage identifiers.
CREATE FUNCTION public.titus_radio_catalog_self_api_v1(p_program_id uuid DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $catalog$
DECLARE actor uuid; rows jsonb; total bigint; at_time timestamptz:=clock_timestamp();
BEGIN
 actor:=atlas.current_person_for_private_course_v1();
 IF actor IS NULL THEN RAISE EXCEPTION 'current Person required' USING ERRCODE='42501'; END IF;
 SELECT count(*),coalesce(jsonb_agg(jsonb_build_object(
  'publicationId',x.publication_id,'programId',x.program_id,'title',x.title,
  'editionId',x.manifestation_id,'artifactRole',x.artifact_role,'publishedAt',x.published_at) ORDER BY x.published_at DESC,x.publication_id),'[]'::jsonb)
 INTO total,rows FROM (
  SELECT pr.publication_id,pr.program_id,w.canonical_label AS title,pr.manifestation_id,pr.published_at,a.artifact_role
  FROM titus.radio_publication_receipts_v1 pr
  JOIN wnph.historical_works w ON w.id=pr.work_id
  JOIN titus.radio_programs_v1 p ON p.program_id=pr.program_id AND p.retired_at IS NULL AND p.established_at<=at_time
  JOIN titus.radio_stations_v1 st ON st.station_id=p.station_id AND st.ledger_id=pr.ledger_id
    AND st.retired_at IS NULL AND st.established_at<=at_time
  JOIN ledger.ledgers l ON l.id=pr.ledger_id AND l.ledger_state='active' AND l.retired_at IS NULL
  JOIN wnph.manifestations m ON m.id=pr.manifestation_id AND m.status='established'
  JOIN titus.radio_verified_artifact_admissions_v1 a ON a.admission_id=pr.artifact_admission_id
   AND a.work_id=pr.work_id AND a.expression_id=pr.expression_id AND a.manifestation_id=pr.manifestation_id
   AND a.artifact_sha256=a.readback_sha256
  JOIN transcript_core.assets asset ON asset.id=a.asset_id AND asset.storage_bucket='transcript-core-generated-renders'
   AND asset.content_hash=a.artifact_sha256 AND asset.byte_size=a.byte_size
  JOIN titus.radio_distribution_rights_v1 r ON r.right_id=pr.right_id
   AND r.valid_from<=at_time AND (r.valid_until IS NULL OR r.valid_until>at_time)
   AND 'private_catalog'=ANY(r.permitted_operations)
  WHERE ((a.artifact_role='listening_mp3' AND asset.mime_type='audio/mpeg' AND 'private_stream'=ANY(r.permitted_operations))
   OR (a.artifact_role='written_pdf' AND asset.mime_type='application/pdf' AND 'private_read'=ANY(r.permitted_operations)))
   AND (p_program_id IS NULL OR pr.program_id=p_program_id)
   AND NOT EXISTS(SELECT 1 FROM titus.radio_distribution_rights_v1 n WHERE n.supersedes_right_id=r.right_id)
   AND EXISTS(SELECT 1 FROM titus.radio_subscriptions_v1 s
    LEFT JOIN titus.library_memberships_v1 mb ON mb.membership_id=s.membership_id
      AND mb.ledger_id=s.ledger_id AND mb.person_id=actor
    WHERE s.person_id=actor AND s.ledger_id=pr.ledger_id AND s.station_id=st.station_id
      AND (s.program_id IS NULL OR s.program_id=pr.program_id)
      AND s.accepted_at<=at_time AND (s.valid_until IS NULL OR s.valid_until>at_time)
      AND NOT EXISTS(SELECT 1 FROM titus.radio_subscription_endings_v1 se
        WHERE se.subscription_id=s.subscription_id AND se.ended_at<=at_time)
      AND (s.membership_id IS NULL OR (mb.membership_id IS NOT NULL AND mb.accepted_at<=at_time
       AND (mb.valid_until IS NULL OR mb.valid_until>at_time)
       AND NOT EXISTS(SELECT 1 FROM titus.library_membership_endings_v1 me
        WHERE me.membership_id=mb.membership_id AND me.ended_at<=at_time)))
   )
  ORDER BY pr.published_at DESC,pr.publication_id LIMIT 101
 ) x;
 IF total>100 THEN RAISE EXCEPTION 'Radio catalog exceeds response bound' USING ERRCODE='54000'; END IF;
 RETURN jsonb_build_object('contractVersion','titus_radio_catalog_v1','personId',actor,'publications',rows);
END $catalog$;

CREATE FUNCTION public.titus_radio_publication_workspace_self_api_v1(p_ledger_id uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $workspace$
DECLARE authority jsonb; actor uuid; rows jsonb; programs jsonb; at_time timestamptz:=clock_timestamp();
BEGIN
 IF p_ledger_id IS NULL THEN
  RAISE EXCEPTION 'publisher context required' USING ERRCODE='22023';
 END IF;
 authority:=titus.require_radio_operator_self_v1(p_ledger_id,'stage_edition');
 actor:=(authority->>'personId')::uuid;
 PERFORM titus.require_radio_operator_self_v1(p_ledger_id,'publish_edition');
 IF actor IS NULL THEN RAISE EXCEPTION 'current publisher required' USING ERRCODE='42501'; END IF;
 IF NOT EXISTS(SELECT 1 FROM ledger.ledgers WHERE id=p_ledger_id AND ledger_state='active' AND retired_at IS NULL)
 THEN RAISE EXCEPTION 'current publisher Ledger unavailable' USING ERRCODE='42501'; END IF;
 SELECT coalesce(jsonb_agg(jsonb_build_object('programId',p.program_id,'stationId',st.station_id,
  'title',p.title) ORDER BY p.title,p.program_id),'[]'::jsonb) INTO programs
 FROM titus.radio_programs_v1 p JOIN titus.radio_stations_v1 st
  ON st.station_id=p.station_id AND st.ledger_id=p_ledger_id
 WHERE p.retired_at IS NULL AND st.retired_at IS NULL
  AND p.established_at<=at_time AND st.established_at<=at_time;
 IF jsonb_array_length(programs)=0 THEN
  RAISE EXCEPTION 'current publisher programs unavailable' USING ERRCODE='42501';
 END IF;
 SELECT coalesce(jsonb_agg(jsonb_build_object('workId',x.work_id,'expressionId',x.expression_id,
  'editionId',x.manifestation_id,'artifactAdmissionId',x.admission_id,'artifactRole',x.artifact_role,
  'rightId',x.right_id,'title',x.title) ORDER BY x.title,x.manifestation_id),'[]'::jsonb)
 INTO rows FROM (
  SELECT DISTINCT w.id work_id,e.id expression_id,m.id manifestation_id,a.admission_id,
   a.artifact_role,r.right_id,w.canonical_label title
  FROM wnph.historical_works w
  JOIN wnph.expressions e ON e.work_id=w.id
  JOIN wnph.expression_manifestations em ON em.expression_id=e.id
  JOIN wnph.manifestations m ON m.id=em.manifestation_id AND m.status='established'
  JOIN titus.radio_distribution_rights_v1 r ON r.work_id=w.id AND r.expression_id=e.id
   AND r.manifestation_id=m.id AND r.valid_from<=at_time AND (r.valid_until IS NULL OR r.valid_until>at_time)
   AND 'private_catalog'=ANY(r.permitted_operations)
   AND NOT EXISTS(SELECT 1 FROM titus.radio_distribution_rights_v1 n WHERE n.supersedes_right_id=r.right_id)
  JOIN wnph.rights_components c ON c.id=r.rights_component_id
  JOIN wnph.rights_determinations d ON d.id=c.determination_id AND d.overall_status='cleared'
  JOIN titus.radio_verified_artifact_admissions_v1 a ON a.work_id=w.id AND a.expression_id=e.id AND a.manifestation_id=m.id
   AND a.artifact_sha256=a.readback_sha256
  JOIN titus.radio_verified_artifact_packages_v1 b ON b.package_id=coalesce(a.delivery_package_id,a.written_delivery_package_id)
   AND b.asset_id=a.asset_id AND b.artifact_sha256=a.artifact_sha256 AND b.byte_size=a.byte_size
   AND b.source_master_sha256 IS NOT DISTINCT FROM a.source_master_sha256 AND b.export_receipt_sha256=a.export_receipt_sha256
  JOIN transcript_core.assets asset ON asset.id=a.asset_id AND asset.storage_bucket='transcript-core-generated-renders'
   AND asset.content_hash=a.artifact_sha256 AND asset.byte_size=a.byte_size
  WHERE c.component_status IN ('public_domain','reuse_permitted','licensed')
   AND c.supersedes_component_id IS NULL AND d.supersedes_determination_id IS NULL
   AND c.rationale IS NOT NULL AND btrim(c.rationale)<>''
   AND ((c.work_id=w.id AND c.expression_id IS NULL AND c.manifestation_id IS NULL)
    OR (c.expression_id=e.id AND c.work_id IS NULL AND c.manifestation_id IS NULL)
    OR (c.manifestation_id=m.id AND c.work_id IS NULL AND c.expression_id IS NULL))
   AND ((a.artifact_role='listening_mp3' AND asset.mime_type='audio/mpeg'
      AND 'private_stream'=ANY(r.permitted_operations))
    OR (a.artifact_role='written_pdf' AND asset.mime_type='application/pdf'
      AND 'private_read'=ANY(r.permitted_operations)))
  ORDER BY w.canonical_label,m.id LIMIT 101
 ) x;
 IF jsonb_array_length(rows)>100 THEN RAISE EXCEPTION 'publisher workspace exceeds response bound' USING ERRCODE='54000'; END IF;
 RETURN jsonb_build_object('contractVersion','titus_radio_publication_workspace_v1',
  'personId',actor,'ledgerId',p_ledger_id,'programs',programs,'eligibleEditions',rows);
END $workspace$;
REVOKE ALL ON FUNCTION public.titus_radio_publication_workspace_self_api_v1(uuid) FROM PUBLIC,anon,authenticated;
DO $workspace_acl$
BEGIN
 IF to_regrole('service_role') IS NOT NULL THEN
  EXECUTE 'REVOKE ALL ON FUNCTION public.titus_radio_publication_workspace_self_api_v1(uuid) FROM service_role';
 END IF;
END $workspace_acl$;
GRANT EXECUTE ON FUNCTION public.titus_radio_publication_workspace_self_api_v1(uuid) TO authenticated;

REVOKE ALL ON FUNCTION public.titus_radio_stage_edition_self_api_v1(uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid),
 public.titus_radio_catalog_self_api_v1(uuid) FROM PUBLIC,anon,authenticated;
DO $api_acl$
BEGIN
 IF EXISTS(SELECT FROM pg_roles WHERE rolname='service_role') THEN
  EXECUTE 'REVOKE ALL ON FUNCTION public.titus_radio_stage_edition_self_api_v1(uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid),public.titus_radio_catalog_self_api_v1(uuid) FROM service_role';
 END IF;
END $api_acl$;
GRANT EXECUTE ON FUNCTION public.titus_radio_stage_edition_self_api_v1(uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid),
 public.titus_radio_catalog_self_api_v1(uuid) TO authenticated;


-- Listener authorization is evaluated from current canonical Person, current
-- accepted station/program subscription, active Ledger, current exact-edition
-- rights and verified artifact on every resolution. It returns a private
-- Storage locator only after those checks. The Storage policy repeats the
-- same predicate for every object/range request.
CREATE FUNCTION titus.radio_publication_entitled_self_v1(p_publication_id uuid,p_operation text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $entitled$
DECLARE actor uuid; result jsonb; at_time timestamptz:=clock_timestamp();
BEGIN
 IF p_publication_id IS NULL OR p_operation NOT IN ('private_stream','private_read') THEN RETURN NULL; END IF;
 actor:=atlas.current_person_for_private_course_v1();
 IF actor IS NULL THEN RETURN NULL; END IF;
 SELECT jsonb_build_object('publicationId',pr.publication_id,
   'editionId',pr.manifestation_id,'artifactAdmissionId',a.admission_id,
   'assetId',a.asset_id,'storageBucket',asset.storage_bucket,'storagePath',asset.storage_path,
   'artifactSha256',a.artifact_sha256,'byteSize',a.byte_size,'mimeType',asset.mime_type)
 INTO result
 FROM titus.radio_publication_receipts_v1 pr
 JOIN titus.radio_distribution_rights_v1 r ON r.right_id=pr.right_id
 JOIN wnph.rights_components c ON c.id=r.rights_component_id
 JOIN wnph.rights_determinations d ON d.id=c.determination_id AND d.overall_status='cleared'
 JOIN wnph.expressions e ON e.id=pr.expression_id AND e.work_id=pr.work_id
 JOIN wnph.expression_manifestations em ON em.expression_id=pr.expression_id AND em.manifestation_id=pr.manifestation_id
 JOIN wnph.manifestations m ON m.id=pr.manifestation_id AND m.status='established'
 JOIN titus.radio_verified_artifact_admissions_v1 a ON a.admission_id=pr.artifact_admission_id
  AND a.work_id=pr.work_id AND a.expression_id=pr.expression_id AND a.manifestation_id=pr.manifestation_id
 JOIN titus.radio_verified_artifact_packages_v1 b ON b.package_id=coalesce(a.delivery_package_id,a.written_delivery_package_id)
  AND b.asset_id=a.asset_id AND b.artifact_sha256=a.artifact_sha256 AND b.byte_size=a.byte_size
  AND b.source_master_sha256 IS NOT DISTINCT FROM a.source_master_sha256 AND b.export_receipt_sha256=a.export_receipt_sha256
 JOIN transcript_core.assets asset ON asset.id=a.asset_id
  AND asset.storage_bucket='transcript-core-generated-renders'
  AND asset.storage_path IS NOT NULL AND btrim(asset.storage_path)<>''
  AND asset.content_hash=a.artifact_sha256 AND asset.byte_size=a.byte_size
 JOIN titus.radio_programs_v1 p ON p.program_id=pr.program_id AND p.retired_at IS NULL AND p.established_at<=at_time
 JOIN titus.radio_stations_v1 st ON st.station_id=p.station_id AND st.ledger_id=pr.ledger_id
  AND st.retired_at IS NULL AND st.established_at<=at_time
 JOIN ledger.ledgers l ON l.id=pr.ledger_id AND l.ledger_state='active' AND l.retired_at IS NULL
 WHERE pr.publication_id=p_publication_id
  AND r.valid_from<=at_time AND (r.valid_until IS NULL OR r.valid_until>at_time)
  AND p_operation=ANY(r.permitted_operations)
  AND ((p_operation='private_stream' AND a.artifact_role='listening_mp3'
        AND asset.mime_type='audio/mpeg' AND a.artifact_sha256=a.readback_sha256)
    OR (p_operation='private_read' AND a.artifact_role='written_pdf'
        AND asset.mime_type='application/pdf' AND a.artifact_sha256=a.readback_sha256))
  AND ((c.work_id=pr.work_id AND c.expression_id IS NULL AND c.manifestation_id IS NULL)
    OR (c.expression_id=pr.expression_id AND c.work_id IS NULL AND c.manifestation_id IS NULL)
    OR (c.manifestation_id=pr.manifestation_id AND c.work_id IS NULL AND c.expression_id IS NULL))
  AND c.component_status IN ('public_domain','reuse_permitted','licensed')
  AND c.supersedes_component_id IS NULL AND d.supersedes_determination_id IS NULL
  AND c.rationale IS NOT NULL AND btrim(c.rationale)<>''
  AND NOT EXISTS(SELECT 1 FROM titus.radio_distribution_rights_v1 rn WHERE rn.supersedes_right_id=r.right_id)
  AND EXISTS(SELECT 1 FROM titus.radio_subscriptions_v1 s
    LEFT JOIN titus.library_memberships_v1 mb ON mb.membership_id=s.membership_id
      AND mb.ledger_id=s.ledger_id AND mb.person_id=actor
    WHERE s.person_id=actor AND s.ledger_id=pr.ledger_id AND s.station_id=st.station_id
      AND (s.program_id IS NULL OR s.program_id=pr.program_id)
      AND s.accepted_at<=at_time AND (s.valid_until IS NULL OR s.valid_until>at_time)
      AND NOT EXISTS(SELECT 1 FROM titus.radio_subscription_endings_v1 se
        WHERE se.subscription_id=s.subscription_id AND se.ended_at<=at_time)
      AND (s.membership_id IS NULL OR (mb.membership_id IS NOT NULL AND mb.accepted_at<=at_time
       AND (mb.valid_until IS NULL OR mb.valid_until>at_time)
       AND NOT EXISTS(SELECT 1 FROM titus.library_membership_endings_v1 me
        WHERE me.membership_id=mb.membership_id AND me.ended_at<=at_time)))
  );
 RETURN result;
END $entitled$;
REVOKE ALL ON FUNCTION titus.radio_publication_entitled_self_v1(uuid,text) FROM PUBLIC,anon,authenticated;
DO $service_role_acl$
BEGIN
 IF to_regrole('service_role') IS NOT NULL THEN
  EXECUTE $revoke$REVOKE ALL ON FUNCTION titus.radio_publication_entitled_self_v1(uuid,text) FROM service_role$revoke$;
 END IF;
END $service_role_acl$;

CREATE FUNCTION public.titus_radio_authorize_playback_self_api_v1(p_publication_id uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $playback$
DECLARE e jsonb;
BEGIN
 e:=titus.radio_publication_entitled_self_v1(p_publication_id,'private_stream');
 IF e IS NULL THEN RAISE EXCEPTION 'published private audio unavailable' USING ERRCODE='42501'; END IF;
 RETURN jsonb_build_object('contractVersion','titus_radio_private_playback_v1',
  'publicationId',e->'publicationId','editionId',e->'editionId',
  'storageBucket',e->'storageBucket','storagePath',e->'storagePath',
  'artifactId',e->'assetId','artifactSha256',e->'artifactSha256',
  'byteSize',e->'byteSize','mimeType',e->'mimeType');
END $playback$;
CREATE FUNCTION public.titus_radio_authorize_written_read_self_api_v1(p_publication_id uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $written$
DECLARE e jsonb;
BEGIN
 e:=titus.radio_publication_entitled_self_v1(p_publication_id,'private_read');
 IF e IS NULL THEN RAISE EXCEPTION 'published private written edition unavailable' USING ERRCODE='42501'; END IF;
 RETURN jsonb_build_object('contractVersion','titus_radio_private_read_v1',
  'publicationId',e->'publicationId','editionId',e->'editionId',
  'storageBucket',e->'storageBucket','storagePath',e->'storagePath',
  'artifactId',e->'assetId','artifactSha256',e->'artifactSha256',
  'byteSize',e->'byteSize','mimeType',e->'mimeType');
END $written$;
REVOKE ALL ON FUNCTION public.titus_radio_authorize_playback_self_api_v1(uuid),
 public.titus_radio_authorize_written_read_self_api_v1(uuid) FROM PUBLIC,anon,authenticated;
DO $service_role_acl$
BEGIN
 IF to_regrole('service_role') IS NOT NULL THEN
  EXECUTE $revoke$REVOKE ALL ON FUNCTION public.titus_radio_authorize_playback_self_api_v1(uuid),
 public.titus_radio_authorize_written_read_self_api_v1(uuid) FROM service_role$revoke$;
 END IF;
END $service_role_acl$;
GRANT EXECUTE ON FUNCTION public.titus_radio_authorize_playback_self_api_v1(uuid),
 public.titus_radio_authorize_written_read_self_api_v1(uuid) TO authenticated;

-- RLS joins the Storage object back to the canonical admitted asset and repeats
-- current subscriber, rights, and exact Edition checks on every GET/Range.
CREATE FUNCTION titus.radio_private_artifact_storage_access_self_v1(p_bucket text,p_path text)
RETURNS boolean LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $storage_access$
BEGIN
 IF p_bucket IS DISTINCT FROM 'transcript-core-generated-renders' OR p_path IS NULL OR p_path='' THEN RETURN false; END IF;
 RETURN EXISTS(
  SELECT 1 FROM storage.objects o
  JOIN transcript_core.assets asset ON asset.storage_bucket=o.bucket_id AND asset.storage_path=o.name
  JOIN titus.radio_verified_artifact_admissions_v1 a ON a.asset_id=asset.id
   AND a.artifact_sha256=asset.content_hash AND a.byte_size=asset.byte_size
  JOIN titus.radio_publication_receipts_v1 pr ON pr.artifact_admission_id=a.admission_id
  WHERE o.bucket_id=p_bucket AND o.name=p_path
   AND titus.radio_publication_entitled_self_v1(pr.publication_id,
    CASE WHEN a.artifact_role='listening_mp3' THEN 'private_stream' ELSE 'private_read' END) IS NOT NULL
 );
END $storage_access$;
REVOKE ALL ON FUNCTION titus.radio_private_artifact_storage_access_self_v1(text,text) FROM PUBLIC,anon,authenticated;
DO $service_role_acl$
BEGIN
 IF to_regrole('service_role') IS NOT NULL THEN
  EXECUTE $revoke$REVOKE ALL ON FUNCTION titus.radio_private_artifact_storage_access_self_v1(text,text) FROM service_role$revoke$;
 END IF;
END $service_role_acl$;
CREATE FUNCTION public.titus_radio_private_artifact_storage_access_self_v1(p_bucket text,p_path text)
RETURNS boolean LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $storage_policy_access$
 SELECT titus.radio_private_artifact_storage_access_self_v1($1,$2)
$storage_policy_access$;
REVOKE ALL ON FUNCTION public.titus_radio_private_artifact_storage_access_self_v1(text,text) FROM PUBLIC,anon,authenticated;
DO $service_role_acl$
BEGIN
 IF to_regrole('service_role') IS NOT NULL THEN
  EXECUTE $revoke$REVOKE ALL ON FUNCTION public.titus_radio_private_artifact_storage_access_self_v1(text,text) FROM service_role$revoke$;
 END IF;
END $service_role_acl$;
-- Storage RLS invokes the narrow public wrapper, while the internal predicate
-- remains inaccessible outside its security-definer call path.
GRANT EXECUTE ON FUNCTION public.titus_radio_private_artifact_storage_access_self_v1(text,text) TO authenticated;
DO $storage_policy$
BEGIN
 IF to_regclass('storage.objects') IS NULL THEN
  RAISE EXCEPTION 'Supabase Storage objects are required for private Radio delivery' USING ERRCODE='55000';
 END IF;
 IF NOT EXISTS(SELECT 1 FROM pg_policies WHERE schemaname='storage' AND tablename='objects'
   AND policyname='radio_published_private_artifact_read_v1') THEN
  CREATE POLICY radio_published_private_artifact_read_v1 ON storage.objects
   FOR SELECT TO authenticated
   USING (public.titus_radio_private_artifact_storage_access_self_v1(bucket_id,name));
 END IF;
END $storage_policy$;

-- Cursor position is listener convenience state. It is deliberately not an
-- attestation or proof of playback; clients can seek and report their cursor.
CREATE TABLE titus.radio_listening_cursors_v1 (
 person_id uuid NOT NULL REFERENCES reality.entities(id) ON DELETE RESTRICT,
 edition_id uuid NOT NULL REFERENCES wnph.manifestations(id) ON DELETE RESTRICT,
 position_seconds numeric(12,3) NOT NULL CHECK(position_seconds>=0 AND position_seconds<=86400),
 updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 PRIMARY KEY(person_id,edition_id)
);
ALTER TABLE titus.radio_listening_cursors_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON titus.radio_listening_cursors_v1 FROM PUBLIC,anon,authenticated;
DO $service_role_acl$
BEGIN
 IF to_regrole('service_role') IS NOT NULL THEN
  EXECUTE 'REVOKE ALL ON titus.radio_listening_cursors_v1 FROM service_role';
 END IF;
END $service_role_acl$;

CREATE FUNCTION public.titus_radio_listening_cursor_self_api_v1(
 p_publication_id uuid,p_position_seconds numeric DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $cursor$
DECLARE actor uuid; e jsonb; pos numeric; edition_key uuid;
BEGIN
 actor:=atlas.current_person_for_private_course_v1();
 IF actor IS NULL THEN RAISE EXCEPTION 'current Person required' USING ERRCODE='42501'; END IF;
 e:=titus.radio_publication_entitled_self_v1(p_publication_id,'private_stream');
 IF e IS NULL THEN RAISE EXCEPTION 'published private audio unavailable' USING ERRCODE='42501'; END IF;
 edition_key:=(e->>'editionId')::uuid;
 IF edition_key IS NULL THEN RAISE EXCEPTION 'canonical Edition unavailable' USING ERRCODE='42501'; END IF;
 IF p_position_seconds IS NOT NULL THEN
  IF p_position_seconds<0 OR p_position_seconds>86400 THEN RAISE EXCEPTION 'cursor position out of range' USING ERRCODE='22023'; END IF;
  INSERT INTO titus.radio_listening_cursors_v1(person_id,edition_id,position_seconds,updated_at)
  VALUES(actor,edition_key,p_position_seconds,clock_timestamp())
  ON CONFLICT(person_id,edition_id) DO UPDATE SET
   position_seconds=EXCLUDED.position_seconds,updated_at=EXCLUDED.updated_at;
 END IF;
 SELECT position_seconds INTO pos FROM titus.radio_listening_cursors_v1
 WHERE person_id=actor AND edition_id=edition_key;
 RETURN jsonb_build_object('contractVersion','titus_radio_listening_cursor_v1',
  'publicationId',p_publication_id,'editionId',edition_key,
  'positionSeconds',coalesce(pos,0),'isPlaybackEvidence',false);
END $cursor$;
REVOKE ALL ON FUNCTION public.titus_radio_listening_cursor_self_api_v1(uuid,numeric) FROM PUBLIC,anon,authenticated;
DO $service_role_acl$
BEGIN
 IF to_regrole('service_role') IS NOT NULL THEN
  EXECUTE $revoke$REVOKE ALL ON FUNCTION public.titus_radio_listening_cursor_self_api_v1(uuid,numeric) FROM service_role$revoke$;
 END IF;
END $service_role_acl$;
GRANT EXECUTE ON FUNCTION public.titus_radio_listening_cursor_self_api_v1(uuid,numeric) TO authenticated;


-- Governed Radio distribution-rights admission and lifecycle writer.
-- Rights are admitted only by an independently assigned institutional rights
-- authority and only against a current cleared WNPH evidence component.
DO $radio_rights_writer_preflight$
BEGIN
 IF to_regprocedure('titus.require_current_account_context_self_v1(text,uuid)') IS NULL THEN
  RAISE EXCEPTION 'Radio rights writer requires the current institutional account-context resolver';
 END IF;
 IF to_regprocedure('reality.resolve_responsibility_relation_v1(uuid,text,text,text,uuid,text,jsonb)') IS NULL THEN
  RAISE EXCEPTION 'Radio rights writer requires the canonical Reality responsibility resolver';
 END IF;
END
$radio_rights_writer_preflight$;

ALTER TABLE titus.radio_distribution_rights_v1
 DROP CONSTRAINT radio_distribution_rights_v1_permitted_operations_check,
 ADD CONSTRAINT radio_distribution_rights_operations_v1 CHECK (
  ((cardinality(permitted_operations)>0) AND permitted_operations <@ ARRAY['private_catalog','private_stream','private_read']::text[])
  OR (cardinality(permitted_operations)=0 AND supersedes_right_id IS NOT NULL)),
 ADD COLUMN institution_ledger_id uuid NOT NULL REFERENCES ledger.ledgers(id) ON DELETE RESTRICT,
 ADD COLUMN authorized_by_person_id uuid NOT NULL REFERENCES reality.entities(id) ON DELETE RESTRICT,
 ADD COLUMN authority_relation_id uuid NOT NULL REFERENCES reality.responsibility_relations(id) ON DELETE RESTRICT,
 ADD COLUMN admission_operation text NOT NULL CHECK (admission_operation IN ('admit','supersede','revoke')),
 ADD COLUMN operation_request_id uuid NOT NULL,
 ADD COLUMN revocation_reason text,
 ADD CONSTRAINT radio_distribution_rights_operation_receipt_v1
  UNIQUE(authorized_by_person_id,operation_request_id),
 ADD CONSTRAINT radio_distribution_rights_lifecycle_shape_v1 CHECK (
   (admission_operation='admit' AND supersedes_right_id IS NULL
      AND cardinality(permitted_operations)>0 AND revocation_reason IS NULL)
   OR
   (admission_operation='supersede' AND supersedes_right_id IS NOT NULL
      AND cardinality(permitted_operations)>0 AND revocation_reason IS NULL)
   OR
   (admission_operation='revoke' AND supersedes_right_id IS NOT NULL
      AND cardinality(permitted_operations)=0 AND btrim(coalesce(revocation_reason,''))<>'')
 );

CREATE FUNCTION titus.require_current_radio_rights_authority_self_v1(
 p_ledger_id uuid,p_operation text
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path TO pg_catalog AS $radio_rights_authority$
DECLARE ctx jsonb; actor uuid; institution uuid; relation_id uuid; resolved uuid;
BEGIN
 IF p_ledger_id IS NULL OR p_operation NOT IN
  ('admit_distribution_rights','supersede_distribution_rights','revoke_distribution_rights')
 THEN RAISE EXCEPTION 'exact institutional rights operation required' USING ERRCODE='42501'; END IF;
 ctx:=titus.require_current_account_context_self_v1('institution',p_ledger_id);
 actor:=(ctx->>'personId')::uuid;
 institution:=(ctx->>'institutionId')::uuid;
 PERFORM 1 FROM ledger.ledgers l
 WHERE l.id=p_ledger_id AND l.subject_entity_id=institution
  AND l.ledger_state='active' AND l.retired_at IS NULL FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'active institutional Ledger required' USING ERRCODE='42501'; END IF;
 SELECT r.id INTO relation_id
 FROM reality.responsibility_relations r
 WHERE r.carrier_person_entity_id=actor
  AND r.responsibility_key='institution_distribution_rights_management'
  AND r.jurisdiction_kind='entity' AND r.jurisdiction_entity_id=institution
  AND r.jurisdiction_domain IS NULL AND r.scope=jsonb_build_object('ledgerId',p_ledger_id::text)
  AND r.relation_state='active' AND r.ended_at IS NULL
  AND r.began_at<=clock_timestamp() AND p_operation=ANY(r.permitted_operations)
 FOR SHARE;
 IF relation_id IS NULL THEN
  RAISE EXCEPTION 'current exact institutional distribution-rights authority required' USING ERRCODE='42501';
 END IF;
 resolved:=reality.resolve_responsibility_relation_v1(
  actor,'institution_distribution_rights_management',p_operation,'entity',institution,
  NULL,jsonb_build_object('ledgerId',p_ledger_id::text));
 IF resolved IS DISTINCT FROM relation_id THEN
  RAISE EXCEPTION 'canonical Reality rights authority mismatch' USING ERRCODE='42501';
 END IF;
 RETURN jsonb_build_object('personId',actor,'institutionId',institution,
  'ledgerId',p_ledger_id,'responsibilityId',relation_id);
END
$radio_rights_authority$;
REVOKE ALL ON FUNCTION titus.require_current_radio_rights_authority_self_v1(uuid,text)
 FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION public.titus_radio_distribution_rights_self_api_v1(
 p_operation text,p_ledger_id uuid,p_work_id uuid,p_expression_id uuid,
 p_manifestation_id uuid,p_rights_component_id uuid,p_evidence_locator text,
 p_evidence_sha256 text,p_permitted_operations text[],p_valid_from timestamptz,
 p_valid_until timestamptz,p_supersedes_right_id uuid,p_revocation_reason text,
 p_request_id uuid
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path TO pg_catalog AS $radio_rights_writer$
DECLARE authz jsonb; actor uuid; relation_id uuid; op_name text;
 prior titus.radio_distribution_rights_v1%ROWTYPE;
 parent titus.radio_distribution_rights_v1%ROWTYPE; new_id uuid; label text;
BEGIN
 IF p_operation IS NULL OR p_evidence_sha256 IS NULL OR p_operation NOT IN ('admit','supersede','revoke') OR p_request_id IS NULL
  OR (p_operation<>'revoke' AND p_valid_from IS NULL)
  OR (p_operation='revoke' AND (p_valid_from IS NOT NULL OR p_valid_until IS NOT NULL))
  OR (p_valid_until IS NOT NULL AND p_valid_until<=p_valid_from)
  OR p_ledger_id IS NULL OR p_work_id IS NULL OR p_expression_id IS NULL
  OR p_manifestation_id IS NULL OR p_rights_component_id IS NULL
  OR p_evidence_locator IS NULL OR btrim(p_evidence_locator)=''
  OR p_evidence_locator<>btrim(p_evidence_locator)
  OR p_evidence_locator~'[[:cntrl:]]'
  OR p_evidence_sha256 !~ '^[0-9a-f]{64}$'
  OR p_permitted_operations IS NULL
  OR p_permitted_operations <@ ARRAY['private_catalog','private_stream','private_read']::text[]
  OR cardinality(p_permitted_operations)<>cardinality(ARRAY(
    SELECT DISTINCT x FROM unnest(p_permitted_operations) x))
  OR (p_operation<>'revoke' AND (p_valid_from IS NULL OR (p_valid_until IS NOT NULL AND p_valid_until<=p_valid_from)))
  OR (p_operation='revoke' AND (p_valid_from IS NOT NULL OR p_valid_until IS NOT NULL))
  OR ((p_operation='admit')<>(p_supersedes_right_id IS NULL))
  OR (p_operation='revoke' AND
      (cardinality(p_permitted_operations)<>0 OR p_supersedes_right_id IS NULL
       OR btrim(coalesce(p_revocation_reason,''))=''))
  OR (p_operation<>'revoke' AND
      (cardinality(p_permitted_operations)=0 OR p_revocation_reason IS NOT NULL))
 THEN RAISE EXCEPTION 'exact rights evidence and operation intent required' USING ERRCODE='22023'; END IF;
 op_name:=CASE p_operation
  WHEN 'admit' THEN 'admit_distribution_rights'
  WHEN 'supersede' THEN 'supersede_distribution_rights'
  ELSE 'revoke_distribution_rights' END;
 authz:=titus.require_current_radio_rights_authority_self_v1(p_ledger_id,op_name);
 actor:=(authz->>'personId')::uuid;
 relation_id:=(authz->>'responsibilityId')::uuid;
 SELECT * INTO prior FROM titus.radio_distribution_rights_v1
 WHERE authorized_by_person_id=actor AND operation_request_id=p_request_id;
 IF prior.right_id IS NOT NULL THEN
  IF prior.institution_ledger_id IS DISTINCT FROM p_ledger_id
   OR prior.work_id IS DISTINCT FROM p_work_id
   OR prior.expression_id IS DISTINCT FROM p_expression_id
   OR prior.manifestation_id IS DISTINCT FROM p_manifestation_id
   OR prior.rights_component_id IS DISTINCT FROM p_rights_component_id
   OR prior.evidence_locator IS DISTINCT FROM p_evidence_locator
   OR prior.evidence_sha256 IS DISTINCT FROM p_evidence_sha256
   OR prior.permitted_operations IS DISTINCT FROM p_permitted_operations
   OR prior.admission_operation IS DISTINCT FROM p_operation
   OR prior.authority_relation_id IS DISTINCT FROM relation_id
   OR prior.supersedes_right_id IS DISTINCT FROM p_supersedes_right_id
   OR (p_operation<>'revoke' AND prior.valid_from IS DISTINCT FROM p_valid_from)
   OR (p_operation='revoke' AND prior.valid_until IS NOT NULL)
   OR (p_operation<>'revoke' AND prior.valid_until IS DISTINCT FROM p_valid_until)
   OR prior.revocation_reason IS DISTINCT FROM p_revocation_reason
  THEN RAISE EXCEPTION 'conflicting rights operation replay' USING ERRCODE='23505'; END IF;
  RETURN jsonb_build_object('contractVersion','titus_radio_rights_admission_v1',
   'rightId',prior.right_id,'operation',prior.admission_operation,'alreadyExists',true);
 END IF;

 -- The source evidence must independently clear the exact canonical Work,
 -- Expression and Manifestation correspondence. Rights never follow from
 -- authorship, possession, institutional account admission or publication.
 PERFORM 1
 FROM wnph.historical_works w
 JOIN wnph.expressions e ON e.id=p_expression_id AND e.work_id=w.id
 JOIN wnph.expression_manifestations em
  ON em.expression_id=e.id AND em.manifestation_id=p_manifestation_id
 JOIN wnph.manifestations m ON m.id=p_manifestation_id AND m.status='established'
 JOIN wnph.rights_components c ON c.id=p_rights_component_id
 JOIN wnph.rights_determinations d ON d.id=c.determination_id
 WHERE w.id=p_work_id AND c.component_status IN ('public_domain','reuse_permitted','licensed')
  AND d.overall_status='cleared'
  AND ((c.work_id=w.id AND c.expression_id IS NULL AND c.manifestation_id IS NULL)
    OR (c.expression_id=e.id AND c.work_id IS NULL AND c.manifestation_id IS NULL)
    OR (c.manifestation_id=m.id AND c.work_id IS NULL AND c.expression_id IS NULL))
  AND NOT EXISTS(SELECT 1 FROM wnph.rights_components cn WHERE cn.supersedes_component_id=c.id)
  AND NOT EXISTS(SELECT 1 FROM wnph.rights_determinations dn WHERE dn.supersedes_determination_id=d.id)
 FOR SHARE OF w,e,em,m,c,d;
 IF NOT FOUND THEN RAISE EXCEPTION 'current cleared exact WNPH rights evidence required' USING ERRCODE='42501'; END IF;

 IF p_operation IN ('supersede','revoke') THEN
  SELECT * INTO parent FROM titus.radio_distribution_rights_v1
  WHERE right_id=p_supersedes_right_id FOR UPDATE;
  IF parent.right_id IS NULL
   OR parent.institution_ledger_id IS DISTINCT FROM p_ledger_id
   OR parent.work_id IS DISTINCT FROM p_work_id
   OR parent.expression_id IS DISTINCT FROM p_expression_id
   OR parent.manifestation_id IS DISTINCT FROM p_manifestation_id
   OR EXISTS(SELECT 1 FROM titus.radio_distribution_rights_v1 n
      WHERE n.supersedes_right_id=parent.right_id)
  THEN RAISE EXCEPTION 'current same-institution exact rights predecessor required' USING ERRCODE='42501'; END IF;
 END IF;

 label:=CASE WHEN p_operation='revoke'
  THEN 'revocation by institutional rights authority '||actor::text
  ELSE 'admission by institutional rights authority '||actor::text END;
 INSERT INTO titus.radio_distribution_rights_v1(
  right_key,rights_component_id,work_id,expression_id,manifestation_id,
  grantor_label,evidence_locator,evidence_sha256,permitted_operations,
  valid_from,valid_until,supersedes_right_id,institution_ledger_id,
  authorized_by_person_id,authority_relation_id,admission_operation,
  operation_request_id,revocation_reason)
 VALUES(
  'radio-rights:'||actor::text||':'||p_request_id::text,
  p_rights_component_id,p_work_id,p_expression_id,p_manifestation_id,
  label,p_evidence_locator,p_evidence_sha256,p_permitted_operations,
  CASE WHEN p_operation='revoke' THEN clock_timestamp() ELSE p_valid_from END,
  CASE WHEN p_operation='revoke' THEN NULL ELSE p_valid_until END,
  p_supersedes_right_id,p_ledger_id,actor,relation_id,p_operation,p_request_id,
  CASE WHEN p_operation='revoke' THEN btrim(p_revocation_reason) ELSE NULL END)
 RETURNING right_id INTO new_id;
 RETURN jsonb_build_object('contractVersion','titus_radio_rights_admission_v1',
  'rightId',new_id,'operation',p_operation,'alreadyExists',false);
END
$radio_rights_writer$;
REVOKE ALL ON FUNCTION public.titus_radio_distribution_rights_self_api_v1(
 text,uuid,uuid,uuid,uuid,uuid,text,text,text[],timestamptz,timestamptz,uuid,text,uuid)
 FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.titus_radio_distribution_rights_self_api_v1(
 text,uuid,uuid,uuid,uuid,uuid,text,text,text[],timestamptz,timestamptz,uuid,text,uuid)
 TO authenticated;


-- Exact institution-authored correspondence from native Transcript Core
-- manuscript revision to canonical WNPH Work / Expression / Manifestation.
-- This is a separate attestation from rights and artifact custody.
CREATE TABLE titus.radio_transcript_source_bindings_v1 (
 binding_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 ledger_id uuid NOT NULL REFERENCES ledger.ledgers(id) ON DELETE RESTRICT,
 workspace_id uuid NOT NULL REFERENCES transcript_core.workspaces(id) ON DELETE RESTRICT,
 production_id uuid NOT NULL REFERENCES transcript_core.productions(id) ON DELETE RESTRICT,
 manuscript_revision_id uuid NOT NULL REFERENCES transcript_core.manuscript_revisions(id) ON DELETE RESTRICT,
 work_id uuid NOT NULL REFERENCES wnph.historical_works(id) ON DELETE RESTRICT,
 expression_id uuid NOT NULL REFERENCES wnph.expressions(id) ON DELETE RESTRICT,
 manifestation_id uuid NOT NULL REFERENCES wnph.manifestations(id) ON DELETE RESTRICT,
 source_asset_id uuid NOT NULL REFERENCES transcript_core.assets(id) ON DELETE RESTRICT,
 source_sha256 text NOT NULL CHECK(source_sha256~'^[0-9a-f]{64}$'),
 source_locator text NOT NULL CHECK(btrim(source_locator)<>''),
 bound_by_person_id uuid NOT NULL REFERENCES reality.entities(id) ON DELETE RESTRICT,
 authority_relation_id uuid NOT NULL REFERENCES reality.responsibility_relations(id) ON DELETE RESTRICT,
 request_id uuid NOT NULL,
 bound_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 UNIQUE(production_id,manuscript_revision_id),
 UNIQUE(bound_by_person_id,request_id)
);
ALTER TABLE titus.radio_transcript_source_bindings_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON titus.radio_transcript_source_bindings_v1 FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER radio_transcript_source_bindings_immutable_v1
 BEFORE UPDATE OR DELETE ON titus.radio_transcript_source_bindings_v1
 FOR EACH ROW EXECUTE FUNCTION titus.reject_radio_publication_mutation_v1();

CREATE FUNCTION public.titus_radio_bind_transcript_source_self_api_v1(
 p_ledger_id uuid,p_workspace_id uuid,p_production_id uuid,p_revision_id uuid,
 p_work_id uuid,p_expression_id uuid,p_manifestation_id uuid,p_request_id uuid
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path TO pg_catalog AS $radio_bind_source$
DECLARE ctx jsonb; actor uuid; institution uuid; relation_id uuid; resolved uuid;
 source_row record; prior titus.radio_transcript_source_bindings_v1%ROWTYPE;
 new_id uuid;
BEGIN
 IF p_ledger_id IS NULL OR p_workspace_id IS NULL OR p_production_id IS NULL
  OR p_revision_id IS NULL OR p_work_id IS NULL OR p_expression_id IS NULL
  OR p_manifestation_id IS NULL OR p_request_id IS NULL
 THEN RAISE EXCEPTION 'exact Transcript Core source correspondence required' USING ERRCODE='22023'; END IF;
 ctx:=titus.require_current_account_context_self_v1('institution',p_ledger_id);
 actor:=(ctx->>'personId')::uuid; institution:=(ctx->>'institutionId')::uuid;
 SELECT r.id INTO relation_id FROM reality.responsibility_relations r
 WHERE r.carrier_person_entity_id=actor
  AND r.responsibility_key='institution_publication_management'
  AND r.jurisdiction_kind='entity' AND r.jurisdiction_entity_id=institution
  AND r.jurisdiction_domain IS NULL AND r.scope=jsonb_build_object('ledgerId',p_ledger_id::text)
  AND r.relation_state='active' AND r.ended_at IS NULL AND r.began_at<=clock_timestamp()
  AND 'bind_production_source'=ANY(r.permitted_operations) FOR SHARE;
 IF relation_id IS NULL THEN RAISE EXCEPTION 'current institutional source-binding authority required' USING ERRCODE='42501'; END IF;
 resolved:=reality.resolve_responsibility_relation_v1(actor,'institution_publication_management',
  'bind_production_source','entity',institution,NULL,jsonb_build_object('ledgerId',p_ledger_id::text));
 IF resolved IS DISTINCT FROM relation_id THEN RAISE EXCEPTION 'canonical source-binding authority mismatch' USING ERRCODE='42501'; END IF;

 SELECT p.workspace_id,p.id production_id,mr.id revision_id,a.id asset_id,a.content_hash,
  a.storage_bucket,a.storage_path
 INTO source_row
 FROM transcript_core.productions p
 JOIN transcript_core.production_sources ps ON ps.production_id=p.id
 JOIN transcript_core.manuscript_revisions mr ON mr.id=ps.manuscript_revision_id
 JOIN transcript_core.manuscript_documents md ON md.id=mr.manuscript_document_id
 JOIN transcript_core.assets a ON a.id=mr.source_asset_id
 JOIN transcript_core.workspace_memberships wm ON wm.workspace_id=p.workspace_id
 WHERE p.id=p_production_id AND p.workspace_id=p_workspace_id
  AND ps.manuscript_revision_id=p_revision_id AND ps.script_revision_id IS NULL
  AND md.workspace_id=p.workspace_id AND mr.content_hash ~ '^[0-9a-f]{64}$'
  AND a.workspace_id=p.workspace_id AND a.provenance_class='manuscript_source'
  AND a.storage_bucket='transcript-core-script-sources'
  AND a.content_hash ~ '^[0-9a-f]{64}$'
  AND wm.user_id=auth.uid() AND wm.role IN ('owner','editor')
 FOR SHARE OF p,ps,mr,md,a,wm;
 IF NOT FOUND THEN RAISE EXCEPTION 'current native manuscript source and workspace authority required' USING ERRCODE='42501'; END IF;

 PERFORM 1 FROM wnph.historical_works w
 JOIN wnph.expressions e ON e.id=p_expression_id AND e.work_id=w.id
 JOIN wnph.expression_manifestations em ON em.expression_id=e.id AND em.manifestation_id=p_manifestation_id
 JOIN wnph.manifestations m ON m.id=p_manifestation_id AND m.status='established'
 WHERE w.id=p_work_id FOR SHARE OF w,e,em,m;
 IF NOT FOUND THEN RAISE EXCEPTION 'exact canonical WNPH correspondence required' USING ERRCODE='42501'; END IF;
 SELECT * INTO prior FROM titus.radio_transcript_source_bindings_v1
 WHERE bound_by_person_id=actor AND request_id=p_request_id;
 IF prior.binding_id IS NOT NULL THEN
  IF (prior.ledger_id,prior.workspace_id,prior.production_id,prior.manuscript_revision_id,
      prior.work_id,prior.expression_id,prior.manifestation_id,prior.source_asset_id,
      prior.authority_relation_id)
     IS DISTINCT FROM
     (p_ledger_id,p_workspace_id,p_production_id,p_revision_id,p_work_id,p_expression_id,
      p_manifestation_id,source_row.asset_id,relation_id)
  THEN RAISE EXCEPTION 'conflicting source binding replay' USING ERRCODE='23505'; END IF;
  RETURN jsonb_build_object('contractVersion','titus_radio_source_binding_v1',
    'bindingId',prior.binding_id,'alreadyExists',true);
 END IF;
 INSERT INTO titus.radio_transcript_source_bindings_v1(
  ledger_id,workspace_id,production_id,manuscript_revision_id,work_id,expression_id,
  manifestation_id,source_asset_id,source_sha256,source_locator,bound_by_person_id,
  authority_relation_id,request_id)
 VALUES(p_ledger_id,p_workspace_id,p_production_id,p_revision_id,p_work_id,p_expression_id,
  p_manifestation_id,source_row.asset_id,source_row.content_hash,
  source_row.storage_bucket||'/'||source_row.storage_path,actor,relation_id,p_request_id)
 RETURNING binding_id INTO new_id;
 RETURN jsonb_build_object('contractVersion','titus_radio_source_binding_v1',
  'bindingId',new_id,'sourceSha256',source_row.content_hash,'alreadyExists',false);
END
$radio_bind_source$;
REVOKE ALL ON FUNCTION public.titus_radio_bind_transcript_source_self_api_v1(uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid)
 FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.titus_radio_bind_transcript_source_self_api_v1(uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid)
 TO authenticated;

-- Callback principal identity is installed as an explicit owner-controlled
-- mapping. The callback credential cannot choose a worker by request input.
CREATE TABLE transcript_core.outbound_callback_principals_v1 (
 principal_oid oid PRIMARY KEY,
 worker_id uuid NOT NULL UNIQUE,
 enabled boolean NOT NULL DEFAULT true,
 registered_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 revoked_at timestamptz,
 CHECK ((enabled AND revoked_at IS NULL) OR (NOT enabled AND revoked_at IS NOT NULL))
);
ALTER TABLE transcript_core.outbound_callback_principals_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON transcript_core.outbound_callback_principals_v1
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1,
 transcript_core_private_callback_executor_v1,transcript_core_moonwell_job_runtime_v1;

ALTER TABLE titus.radio_verified_artifact_admissions_v1
 ALTER COLUMN delivery_package_id DROP NOT NULL,
 ADD COLUMN written_delivery_package_id uuid,
 ADD COLUMN source_job_id uuid REFERENCES transcript_core.processing_jobs(id) ON DELETE RESTRICT,
 ADD COLUMN source_job_attempt integer,
 ADD COLUMN source_worker_id uuid,
 ADD COLUMN source_assignment_revision uuid,
 ADD COLUMN completion_receipt_sha256 text,
 ADD CONSTRAINT radio_verified_artifact_source_shape_v1 CHECK (
  (artifact_role='listening_mp3' AND delivery_package_id IS NOT NULL AND written_delivery_package_id IS NULL
    AND source_job_id IS NOT NULL AND source_job_attempt BETWEEN 1 AND 3
    AND source_worker_id IS NOT NULL AND source_assignment_revision IS NOT NULL
    AND completion_receipt_sha256 ~ '^[0-9a-f]{64}$')
  OR
  (artifact_role='written_pdf' AND delivery_package_id IS NULL AND written_delivery_package_id IS NOT NULL
    AND source_job_id IS NULL AND source_job_attempt IS NULL
    AND source_worker_id IS NULL AND source_assignment_revision IS NULL
    AND completion_receipt_sha256 IS NULL)
 ),
 ADD CONSTRAINT radio_verified_artifact_job_once_v1 UNIQUE(source_job_id,source_job_attempt);


DO $radio_signed_callback_preflight$
BEGIN
 IF to_regnamespace('transcript_core_callback_v1') IS NULL THEN
  RAISE EXCEPTION 'Radio artifact callback requires the released private callback namespace';
 END IF;
 IF to_regrole('transcript_core_private_callback_executor_v1') IS NULL
  OR to_regrole('transcript_core_private_callback_runtime_v1') IS NULL THEN
  RAISE EXCEPTION 'Radio artifact callback requires the released callback identities';
 END IF;
 IF to_regprocedure('transcript_core.complete_verified_listening_with_job_internal_v1(uuid,uuid,integer,uuid,text,jsonb,jsonb,jsonb,uuid,integer,uuid)') IS NULL THEN
  RAISE EXCEPTION 'Radio artifact callback requires the assignment-fenced native completion';
 END IF;
 IF to_regprocedure('transcript_core.require_outbound_assignment_revision_v1(uuid,uuid,uuid)') IS NULL THEN
  RAISE EXCEPTION 'Radio artifact callback requires the current worker assignment fence';
 END IF;
 IF to_regclass('transcript_core.processing_jobs') IS NULL
  OR to_regclass('transcript_core.outbound_worker_assignments_v1') IS NULL
  OR to_regclass('transcript_core.outbound_worker_principals_v1') IS NULL THEN
  RAISE EXCEPTION 'Radio artifact callback requires canonical outbound job and worker records';
 END IF;
END
$radio_signed_callback_preflight$;

CREATE FUNCTION transcript_core_callback_v1.private_complete_and_admit_radio_audio_v1(
 p_job_id uuid,p_attempt integer,p_lease_id uuid,p_ledger_id uuid,
 p_work_id uuid,p_expression_id uuid,p_manifestation_id uuid,
 p_master_ordinal integer,p_delivery_profile_id uuid,p_profile_rule_version text,
 p_profile_configuration jsonb,p_timeline_manifest jsonb,p_evidence jsonb,p_output jsonb
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path TO pg_catalog AS $radio_audio_admission$
DECLARE worker_id uuid; job transcript_core.processing_jobs%ROWTYPE;
 bind_row titus.radio_transcript_source_bindings_v1%ROWTYPE;
 native_receipt jsonb; receipt_sha text; package_id uuid; asset_id uuid;
 package_artifact transcript_core.delivery_package_artifacts%ROWTYPE;
 asset transcript_core.assets%ROWTYPE; admission titus.radio_verified_artifact_admissions_v1%ROWTYPE;
 new_id uuid; expected_lease_sha text;
BEGIN
 IF session_user<>'transcript_core_private_callback_runtime_v1' THEN
  RAISE EXCEPTION 'dedicated private callback runtime required' USING ERRCODE='42501';
 END IF;
 IF p_job_id IS NULL OR p_attempt IS NULL OR p_attempt NOT BETWEEN 1 AND 3
  OR p_lease_id IS NULL OR p_ledger_id IS NULL OR p_work_id IS NULL
  OR p_expression_id IS NULL OR p_manifestation_id IS NULL OR
  p_master_ordinal IS DISTINCT FROM 1 OR p_delivery_profile_id IS NULL
  OR jsonb_typeof(p_output) IS DISTINCT FROM 'object'
 THEN RAISE EXCEPTION 'exact leased Radio audio completion required' USING ERRCODE='22023'; END IF;

 SELECT c.worker_id INTO worker_id FROM transcript_core.outbound_callback_principals_v1 c
 JOIN pg_roles r ON r.oid=c.principal_oid
 WHERE r.rolname=session_user AND c.enabled IS TRUE FOR SHARE OF c;
 IF worker_id IS NULL THEN RAISE EXCEPTION 'active callback principal mapping required' USING ERRCODE='42501'; END IF;

 SELECT * INTO job FROM transcript_core.processing_jobs j
 WHERE j.id=p_job_id AND j.job_type='admit_private_audiobook'
 FOR UPDATE;
 IF job.id IS NULL OR job.outbound_worker_id IS DISTINCT FROM worker_id
  OR job.outbound_production_id IS NULL OR job.outbound_revision_id IS NULL
  OR job.workspace_id IS NULL OR job.outbound_assignment_revision IS NULL
 THEN RAISE EXCEPTION 'assigned outbound job unavailable' USING ERRCODE='42501'; END IF;
 PERFORM transcript_core.require_outbound_assignment_revision_v1(
  job.workspace_id,job.outbound_worker_id,job.outbound_assignment_revision);

 SELECT * INTO bind_row FROM titus.radio_transcript_source_bindings_v1 b
 WHERE b.ledger_id=p_ledger_id AND b.workspace_id=job.workspace_id
  AND b.production_id=job.outbound_production_id
  AND b.manuscript_revision_id=job.outbound_revision_id
  AND b.work_id=p_work_id AND b.expression_id=p_expression_id
  AND b.manifestation_id=p_manifestation_id
  AND b.source_asset_id=job.source_asset_id
 FOR SHARE;
 IF bind_row.binding_id IS NULL THEN
  RAISE EXCEPTION 'exact institution-bound source correspondence required' USING ERRCODE='42501';
 END IF;

 expected_lease_sha:=encode(sha256(convert_to(p_lease_id::text,'UTF8')),'hex');
 SELECT * INTO admission FROM titus.radio_verified_artifact_admissions_v1 a
 WHERE a.source_job_id=p_job_id AND a.source_job_attempt=p_attempt;
 IF admission.admission_id IS NOT NULL THEN
  IF job.status::text<>'ready' OR job.outbound_completed_lease_sha256 IS DISTINCT FROM expected_lease_sha
   OR job.outbound_completion_receipt IS NULL
   OR admission.work_id IS DISTINCT FROM p_work_id
   OR admission.expression_id IS DISTINCT FROM p_expression_id
   OR admission.manifestation_id IS DISTINCT FROM p_manifestation_id
   OR admission.completion_receipt_sha256 IS DISTINCT FROM
      encode(sha256(convert_to(job.outbound_completion_receipt::text,'UTF8')),'hex')
   OR (job.outbound_completion_receipt->>'productionId') IS DISTINCT FROM job.outbound_production_id::text
   OR (job.outbound_completion_receipt->>'manuscriptRevisionId') IS DISTINCT FROM job.outbound_revision_id::text
  THEN RAISE EXCEPTION 'conflicting or revoked completed-artifact replay' USING ERRCODE='23505'; END IF;
  RETURN jsonb_build_object('contractVersion','titus_radio_verified_artifact_admission_v1',
   'admissionId',admission.admission_id,'alreadyExists',true,
   'publication_approved',false);
 END IF;
 IF job.status::text<>'processing' OR job.attempt IS DISTINCT FROM p_attempt
  OR job.outbound_lease_id IS DISTINCT FROM p_lease_id
  OR job.outbound_lease_expires_at IS NULL OR job.outbound_lease_expires_at<=clock_timestamp()
 THEN RAISE EXCEPTION 'current outbound job lease required' USING ERRCODE='42501'; END IF;
 IF job.outbound_revision_id IS DISTINCT FROM (p_evidence->>'manuscriptRevisionId')::uuid
  OR job.outbound_profile_id IS DISTINCT FROM p_delivery_profile_id
  OR job.outbound_input_sha256 IS DISTINCT FROM p_output->>'inputSha256'
  OR p_output->>'exportId' IS DISTINCT FROM p_evidence->>'export_id'
 THEN RAISE EXCEPTION 'completion evidence does not match assigned source job' USING ERRCODE='23514'; END IF;

 native_receipt:=transcript_core_callback_v1.private_complete_outbound_listening_v1(
  job.outbound_production_id,job.outbound_revision_id,p_master_ordinal,
  p_delivery_profile_id,p_profile_rule_version,p_profile_configuration,
  p_timeline_manifest,p_evidence,p_job_id,p_attempt,p_lease_id,p_output);
 receipt_sha:=encode(sha256(convert_to(native_receipt::text,'UTF8')),'hex');
 package_id:=(native_receipt#>>'{binding,delivery_package_id}')::uuid;
 asset_id:=(native_receipt#>>'{binding,asset_id}')::uuid;
 IF package_id IS NULL OR asset_id IS NULL THEN
  RAISE EXCEPTION 'native Transcript Core completion omitted exact package binding' USING ERRCODE='23514'; END IF;

 SELECT * INTO package_artifact FROM transcript_core.delivery_package_artifacts b
 WHERE b.delivery_package_id=package_id AND b.asset_id=asset_id
  AND b.artifact_role='listening_mp3'
  AND b.artifact_sha256=p_evidence->>'mp3_sha256'
  AND b.byte_size=(p_evidence->>'mp3_byte_size')::bigint
  AND b.source_master_sha256=p_evidence->>'master_sha256'
  AND b.export_receipt_sha256=p_evidence->>'export_receipt_sha256'
 FOR SHARE;
 IF package_artifact.delivery_package_id IS NULL THEN
  RAISE EXCEPTION 'native verified delivery artifact binding unavailable' USING ERRCODE='23514'; END IF;
 SELECT * INTO asset FROM transcript_core.assets x
 WHERE x.id=asset_id AND x.workspace_id=job.workspace_id
  AND x.provenance_class='generated_render'
  AND x.storage_bucket='transcript-core-generated-renders'
  AND x.content_hash=package_artifact.artifact_sha256
  AND x.mime_type='audio/mpeg' AND x.byte_size=package_artifact.byte_size
 FOR SHARE;
 IF asset.id IS NULL THEN RAISE EXCEPTION 'verified private audio asset mismatch' USING ERRCODE='23514'; END IF;

 INSERT INTO titus.radio_verified_artifact_admissions_v1(
  admission_key,work_id,expression_id,manifestation_id,delivery_package_id,
  asset_id,artifact_role,artifact_sha256,byte_size,source_master_sha256,
  export_receipt_sha256,readback_sha256,verification_receipt_sha256,verified_at,
  source_job_id,source_job_attempt,source_worker_id,source_assignment_revision,
  completion_receipt_sha256)
 VALUES('radio-outbound-job:'||p_job_id::text||':'||p_attempt::text,
  p_work_id,p_expression_id,p_manifestation_id,package_id,asset_id,'listening_mp3',
  package_artifact.artifact_sha256,package_artifact.byte_size,
  package_artifact.source_master_sha256,package_artifact.export_receipt_sha256,
  package_artifact.artifact_sha256,receipt_sha,clock_timestamp(),
  p_job_id,p_attempt,job.outbound_worker_id,job.outbound_assignment_revision,receipt_sha)
 RETURNING admission_id INTO new_id;
 RETURN jsonb_build_object('contractVersion','titus_radio_verified_artifact_admission_v1',
  'admissionId',new_id,'alreadyExists',false,'publication_approved',false);
END
$radio_audio_admission$;

REVOKE ALL ON FUNCTION transcript_core_callback_v1.private_complete_and_admit_radio_audio_v1(
 uuid,integer,uuid,uuid,uuid,uuid,uuid,integer,uuid,text,jsonb,jsonb,jsonb,jsonb)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1,
 transcript_core_moonwell_job_runtime_v1;
GRANT EXECUTE ON FUNCTION transcript_core_callback_v1.private_complete_and_admit_radio_audio_v1(
 uuid,integer,uuid,uuid,uuid,uuid,uuid,integer,uuid,text,jsonb,jsonb,jsonb)
 TO transcript_core_private_callback_executor_v1;


-- Native written manuscript export custody. This is a separate PDF path; it
-- reads Transcript Core manuscript revisions and does not create an audio job,
-- master, delivery profile, or listening artifact.
DO $written_pdf_preflight$
BEGIN
 IF to_regclass('transcript_core.manuscript_revisions') IS NULL
  OR to_regclass('transcript_core.narration_units') IS NULL
  OR to_regclass('transcript_core.production_sources') IS NULL THEN
  RAISE EXCEPTION 'native manuscript revision and ordered units are required';
 END IF;
 IF to_regprocedure('transcript_core.require_verified_listening_object_v1(uuid,uuid,text,text,text,bigint)') IS NULL
  OR to_regprocedure('public.transcript_core_path_workspace(text)') IS NULL THEN
  RAISE EXCEPTION 'private Storage object verification prerequisites are required';
 END IF;
END
$written_pdf_preflight$;

ALTER TYPE transcript_core.asset_provenance_class ADD VALUE IF NOT EXISTS 'written_export';

CREATE FUNCTION transcript_core.require_verified_written_object_v1(
 p_workspace uuid,p_object uuid,p_version text,p_size bigint
) RETURNS storage.objects LANGUAGE plpgsql SECURITY INVOKER
SET search_path TO pg_catalog AS $written_object$
DECLARE o storage.objects%ROWTYPE;
BEGIN
 IF p_workspace IS NULL OR p_object IS NULL OR p_version IS NULL
  OR length(p_version) NOT BETWEEN 1 AND 200 OR p_size IS NULL OR p_size<1 THEN
  RAISE EXCEPTION 'exact private written object evidence required' USING ERRCODE='22023';
 END IF;
 PERFORM 1 FROM storage.buckets b
 WHERE b.id='transcript-core-generated-renders' AND b.public IS FALSE FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'private export bucket required' USING ERRCODE='42501'; END IF;
 SELECT * INTO o FROM storage.objects x
 WHERE x.id=p_object AND x.version=p_version
  AND x.bucket_id='transcript-core-generated-renders'
  AND x.archived_at IS NULL AND coalesce(x.is_delete_marker,false)=false
  AND public.transcript_core_path_workspace(x.name)=p_workspace
  AND x.metadata->>'size'=p_size::text
  AND x.metadata->>'mimetype'='application/pdf'
 FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'verified private PDF object changed' USING ERRCODE='23514'; END IF;
 IF (SELECT count(*) FROM storage.objects x
   WHERE x.bucket_id=o.bucket_id AND x.name=o.name AND x.archived_at IS NULL
    AND coalesce(x.is_delete_marker,false)=false)<>1 THEN
  RAISE EXCEPTION 'ambiguous current private PDF object' USING ERRCODE='23514';
 END IF;
 RETURN o;
END
$written_object$;
REVOKE ALL ON FUNCTION transcript_core.require_verified_written_object_v1(uuid,uuid,text,bigint)
 FROM PUBLIC,anon,authenticated,service_role;



-- Signed editor read for the native exporter. It selects the exact revision
-- already attached to the production; it does not bind WNPH identity or rights.
CREATE FUNCTION public.transcript_core_written_export_snapshot_self_api_v1(
 p_production uuid,p_revision uuid
) RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path TO pg_catalog AS $written_snapshot$
DECLARE uid uuid; claims jsonb; sid uuid; workspace uuid; revision_hash text;
 title text; units jsonb; units_sha text;
BEGIN
 uid:=auth.uid(); claims:=auth.jwt();
 IF uid IS NULL OR claims->>'role' IS DISTINCT FROM 'authenticated'
  OR coalesce(claims->>'is_anonymous','true')<>'false'
  OR coalesce(claims->>'session_id','') !~ '^[a-f0-9-]{36} in the
-- exact selected production's private written namespace. Staging is not custody.
CREATE FUNCTION transcript_core.written_render_storage_authorized_self_v1(
 p_bucket text,p_name text
) RETURNS boolean LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path TO pg_catalog AS $written_upload$
DECLARE uid uuid; claims jsonb; sid uuid; w uuid; p uuid;
BEGIN
 IF p_bucket IS DISTINCT FROM 'transcript-core-generated-renders' OR p_name IS NULL OR
  p_name !~ '^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}/[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}/written/[0-9a-f]{64}\.pdf (
 package_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 operation_request_id uuid NOT NULL,
 workspace_id uuid NOT NULL REFERENCES transcript_core.workspaces(id) ON DELETE RESTRICT,
 production_id uuid NOT NULL REFERENCES transcript_core.productions(id) ON DELETE RESTRICT,
 manuscript_revision_id uuid NOT NULL REFERENCES transcript_core.manuscript_revisions(id) ON DELETE RESTRICT,
 source_revision_sha256 text NOT NULL CHECK(source_revision_sha256~'^[0-9a-f]{64}$'),
 unit_snapshot_sha256 text NOT NULL CHECK(unit_snapshot_sha256~'^[0-9a-f]{64}$'),
 asset_id uuid NOT NULL REFERENCES transcript_core.assets(id) ON DELETE RESTRICT,
 artifact_sha256 text NOT NULL CHECK(artifact_sha256~'^[0-9a-f]{64}$'),
 byte_size bigint NOT NULL CHECK(byte_size BETWEEN 1 AND 536870912),
 object_id uuid NOT NULL,
 object_version text NOT NULL CHECK(length(object_version) BETWEEN 1 AND 200),
 export_receipt jsonb NOT NULL CHECK(jsonb_typeof(export_receipt)='object'),
 export_receipt_sha256 text NOT NULL CHECK(export_receipt_sha256~'^[0-9a-f]{64}$'),
 readback_sha256 text NOT NULL CHECK(readback_sha256~'^[0-9a-f]{64}$'),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 CHECK(artifact_sha256=readback_sha256),
 UNIQUE(production_id,manuscript_revision_id,artifact_sha256),
 UNIQUE(production_id,manuscript_revision_id,operation_request_id)
);
CREATE TABLE transcript_core.written_delivery_package_artifacts_v1 (
 package_id uuid NOT NULL REFERENCES transcript_core.written_delivery_packages_v1(package_id) ON DELETE RESTRICT,
 asset_id uuid NOT NULL REFERENCES transcript_core.assets(id) ON DELETE RESTRICT,
 artifact_role text NOT NULL CHECK(artifact_role='written_pdf'),
 artifact_sha256 text NOT NULL CHECK(artifact_sha256~'^[0-9a-f]{64}$'),
 byte_size bigint NOT NULL CHECK(byte_size BETWEEN 1 AND 536870912),
 export_receipt_sha256 text NOT NULL CHECK(export_receipt_sha256~'^[0-9a-f]{64}$'),
 readback_sha256 text NOT NULL CHECK(readback_sha256~'^[0-9a-f]{64}$'),
 PRIMARY KEY(package_id,artifact_role),
 UNIQUE(asset_id),
 CHECK(artifact_sha256=readback_sha256)
);
ALTER TABLE transcript_core.written_delivery_packages_v1 ENABLE ROW LEVEL SECURITY;
ALTER TABLE transcript_core.written_delivery_package_artifacts_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON transcript_core.written_delivery_packages_v1,
 transcript_core.written_delivery_package_artifacts_v1 FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION transcript_core.reject_written_delivery_mutation_v1()
RETURNS trigger LANGUAGE plpgsql SET search_path TO pg_catalog AS $written_immutable$
BEGIN
 RAISE EXCEPTION 'native written export receipts are immutable' USING ERRCODE='55000';
END
$written_immutable$;
CREATE TRIGGER written_delivery_package_immutable_v1
 BEFORE UPDATE OR DELETE ON transcript_core.written_delivery_packages_v1
 FOR EACH ROW EXECUTE FUNCTION transcript_core.reject_written_delivery_mutation_v1();
CREATE TRIGGER written_delivery_artifact_immutable_v1
 BEFORE UPDATE OR DELETE ON transcript_core.written_delivery_package_artifacts_v1
 FOR EACH ROW EXECUTE FUNCTION transcript_core.reject_written_delivery_mutation_v1();
REVOKE ALL ON FUNCTION transcript_core.reject_written_delivery_mutation_v1()
 FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION transcript_core.complete_verified_written_export_v1(
 p_production uuid,p_revision uuid,p_object uuid,p_object_version text,
 p_source_revision_sha256 text,p_unit_snapshot_sha256 text,
 p_pdf_sha256 text,p_pdf_byte_size bigint,p_readback_sha256 text,
 p_export_receipt jsonb,p_request_id uuid
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER
SET search_path TO pg_catalog AS $written_complete$
DECLARE uid uuid; claims jsonb; sid uuid; exp_epoch bigint; workspace uuid;
 source_asset transcript_core.assets%ROWTYPE; revision transcript_core.manuscript_revisions%ROWTYPE;
 obj storage.objects%ROWTYPE; asset_id uuid; units_sha text; receipt_sha text; v_package_id uuid;
 prior transcript_core.written_delivery_packages_v1%ROWTYPE; package_id uuid;
BEGIN
 IF p_production IS NULL OR p_revision IS NULL OR p_object IS NULL
  OR p_request_id IS NULL OR p_source_revision_sha256 !~ '^[0-9a-f]{64}$'
  OR p_unit_snapshot_sha256 !~ '^[0-9a-f]{64}$'
  OR p_pdf_sha256 !~ '^[0-9a-f]{64}$' OR p_readback_sha256 IS DISTINCT FROM p_pdf_sha256
  OR p_pdf_byte_size IS NULL OR p_pdf_byte_size NOT BETWEEN 1 AND 536870912
  OR jsonb_typeof(p_export_receipt) IS DISTINCT FROM 'object'
  OR p_export_receipt->'publication_approved' IS DISTINCT FROM 'false'::jsonb
 THEN RAISE EXCEPTION 'exact private written export evidence required' USING ERRCODE='22023'; END IF;

 uid:=auth.uid(); claims:=auth.jwt();
 IF uid IS NULL OR claims->>'role' IS DISTINCT FROM 'authenticated'
  OR coalesce(claims->>'is_anonymous','true')<>'false'
  OR coalesce(claims->>'session_id','') !~ '^[a-f0-9-]{36}$'
  OR coalesce(claims->>'exp','') !~ '^[0-9]{1,12}$'
 THEN RAISE EXCEPTION 'current signed manuscript session required' USING ERRCODE='42501'; END IF;
 sid:=(claims->>'session_id')::uuid; exp_epoch:=(claims->>'exp')::bigint;
 IF exp_epoch<=extract(epoch FROM clock_timestamp()) THEN
  RAISE EXCEPTION 'current signed manuscript session required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM auth.users u JOIN auth.sessions s ON s.user_id=u.id
 WHERE u.id=uid AND s.id=sid AND u.deleted_at IS NULL
  AND u.email_confirmed_at IS NOT NULL
  AND (u.banned_until IS NULL OR u.banned_until<=clock_timestamp())
  AND (s.not_after IS NULL OR s.not_after>clock_timestamp()) FOR SHARE OF u,s;
 IF NOT FOUND THEN RAISE EXCEPTION 'current signed manuscript session required' USING ERRCODE='42501'; END IF;

 SELECT p.workspace_id INTO workspace FROM transcript_core.productions p
 WHERE p.id=p_production AND p.status<>'archived' FOR UPDATE;
 IF workspace IS NULL THEN RAISE EXCEPTION 'current manuscript production required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM transcript_core.workspace_memberships m
 WHERE m.workspace_id=workspace AND m.user_id=uid AND m.role IN ('owner','editor') FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'current manuscript editor required' USING ERRCODE='42501'; END IF;
 SELECT mr.* INTO revision FROM transcript_core.manuscript_revisions mr
 JOIN transcript_core.production_sources ps ON ps.production_id=p_production
  AND ps.manuscript_revision_id=mr.id AND ps.script_revision_id IS NULL
 JOIN transcript_core.manuscript_documents md ON md.id=mr.manuscript_document_id
 WHERE mr.id=p_revision AND md.workspace_id=workspace
  AND mr.content_hash=p_source_revision_sha256 FOR SHARE OF mr,ps,md;
 IF revision.id IS NULL THEN RAISE EXCEPTION 'selected native manuscript revision changed' USING ERRCODE='23514'; END IF;
 SELECT a.* INTO source_asset FROM transcript_core.assets a
 WHERE a.id=revision.source_asset_id AND a.workspace_id=workspace
  AND a.provenance_class='manuscript_source'
  AND a.storage_bucket='transcript-core-script-sources' FOR SHARE;
 IF source_asset.id IS NULL THEN RAISE EXCEPTION 'native manuscript source asset unavailable' USING ERRCODE='23514'; END IF;

 SELECT encode(sha256(convert_to(coalesce(jsonb_agg(jsonb_build_object(
   'sequence',n.sequence,'kind',n.unit_kind,'chapterKey',n.chapter_key,
   'chapterTitle',n.chapter_title,'povKey',n.pov_key,'povDisplayName',n.pov_display_name,
   'text',n.text,'sourceAnchor',n.source_anchor) ORDER BY n.sequence)::text,'[]'),'UTF8')),'hex')
 INTO units_sha FROM transcript_core.narration_units n
 WHERE n.manuscript_revision_id=p_revision;
 IF units_sha IS DISTINCT FROM p_unit_snapshot_sha256 THEN
  RAISE EXCEPTION 'native written export does not match ordered manuscript units' USING ERRCODE='23514'; END IF;
 obj:=transcript_core.require_verified_written_object_v1(workspace,p_object,p_object_version,p_pdf_byte_size);
 receipt_sha:=encode(sha256(convert_to(p_export_receipt::text,'UTF8')),'hex');
 IF p_export_receipt->>'productionId' IS DISTINCT FROM p_production::text
  OR p_export_receipt->>'manuscriptRevisionId' IS DISTINCT FROM p_revision::text
  OR p_export_receipt->>'sourceRevisionSha256' IS DISTINCT FROM p_source_revision_sha256
  OR p_export_receipt->>'unitSnapshotSha256' IS DISTINCT FROM units_sha
  OR p_export_receipt->>'pdfSha256' IS DISTINCT FROM p_pdf_sha256
  OR p_export_receipt->>'byteSize' IS DISTINCT FROM p_pdf_byte_size::text
  OR p_export_receipt->>'objectId' IS DISTINCT FROM p_object::text
  OR p_export_receipt->>'objectVersion' IS DISTINCT FROM p_object_version
 THEN RAISE EXCEPTION 'written export receipt identity mismatch' USING ERRCODE='23514'; END IF;
 SELECT * INTO prior FROM transcript_core.written_delivery_packages_v1
 WHERE production_id=p_production AND manuscript_revision_id=p_revision
  AND operation_request_id=p_request_id;
 IF prior.package_id IS NOT NULL THEN
  IF prior.artifact_sha256 IS DISTINCT FROM p_pdf_sha256
   OR prior.source_revision_sha256 IS DISTINCT FROM p_source_revision_sha256
   OR prior.unit_snapshot_sha256 IS DISTINCT FROM units_sha
   OR prior.asset_id IS DISTINCT FROM (
    SELECT a.id FROM transcript_core.assets a
    WHERE a.workspace_id=workspace AND a.storage_bucket=obj.bucket_id AND a.storage_path=obj.name)
   OR prior.export_receipt_sha256 IS DISTINCT FROM receipt_sha
   OR prior.object_id IS DISTINCT FROM p_object OR prior.object_version IS DISTINCT FROM p_object_version
  THEN RAISE EXCEPTION 'conflicting written export replay' USING ERRCODE='23505'; END IF;
  RETURN jsonb_build_object('contractVersion','transcript_core_written_delivery_v1',
   'packageId',prior.package_id,'assetId',prior.asset_id,'alreadyExists',true);
 END IF;

 INSERT INTO transcript_core.assets(workspace_id,provenance_class,storage_bucket,storage_path,
  content_hash,mime_type,byte_size)
 VALUES(workspace,'written_export',obj.bucket_id,obj.name,p_pdf_sha256,'application/pdf',p_pdf_byte_size)
 ON CONFLICT(workspace_id,storage_bucket,storage_path) DO NOTHING;
 SELECT a.id INTO asset_id FROM transcript_core.assets a
 WHERE a.workspace_id=workspace AND a.storage_bucket=obj.bucket_id AND a.storage_path=obj.name
  AND a.provenance_class='written_export' AND a.content_hash=p_pdf_sha256
  AND a.mime_type='application/pdf' AND a.byte_size=p_pdf_byte_size FOR SHARE;
 IF asset_id IS NULL THEN RAISE EXCEPTION 'existing Storage asset conflicts with written PDF' USING ERRCODE='23505'; END IF;
 INSERT INTO transcript_core.written_delivery_packages_v1(
  operation_request_id,workspace_id,production_id,manuscript_revision_id,source_revision_sha256,
  unit_snapshot_sha256,asset_id,artifact_sha256,byte_size,object_id,object_version,
  export_receipt,export_receipt_sha256,readback_sha256)
 VALUES(p_request_id,workspace,p_production,p_revision,p_source_revision_sha256,units_sha,
  asset_id,p_pdf_sha256,p_pdf_byte_size,p_object,p_object_version,p_export_receipt,
  receipt_sha,p_readback_sha256)
 RETURNING package_id INTO v_package_id;
 INSERT INTO transcript_core.written_delivery_package_artifacts_v1(
  package_id,asset_id,artifact_role,artifact_sha256,byte_size,export_receipt_sha256,readback_sha256)
 VALUES(v_package_id,asset_id,'written_pdf',p_pdf_sha256,p_pdf_byte_size,receipt_sha,p_readback_sha256);
 RETURN jsonb_build_object('contractVersion','transcript_core_written_delivery_v1',
  'packageId',v_package_id,'assetId',asset_id,'exportReceiptSha256',receipt_sha,'alreadyExists',false);
END
$written_complete$;

CREATE FUNCTION transcript_core_callback_v1.private_complete_verified_written_export_v1(
 p_production uuid,p_revision uuid,p_object uuid,p_object_version text,
 p_source_revision_sha256 text,p_unit_snapshot_sha256 text,
 p_pdf_sha256 text,p_pdf_byte_size bigint,p_readback_sha256 text,
 p_export_receipt jsonb,p_request_id uuid
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path TO pg_catalog AS $private_written$
BEGIN
 IF session_user<>'transcript_core_private_callback_runtime_v1' THEN
  RAISE EXCEPTION 'dedicated private callback runtime required' USING ERRCODE='42501'; END IF;
 RETURN transcript_core.complete_verified_written_export_v1(
  p_production,p_revision,p_object,p_object_version,p_source_revision_sha256,
  p_unit_snapshot_sha256,p_pdf_sha256,p_pdf_byte_size,p_readback_sha256,
  p_export_receipt,p_request_id);
END
$private_written$;
REVOKE ALL ON FUNCTION transcript_core_callback_v1.private_complete_verified_written_export_v1(
 uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb,uuid)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1;
GRANT EXECUTE ON FUNCTION transcript_core_callback_v1.private_complete_verified_written_export_v1(
 uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb,uuid)
 TO transcript_core_private_callback_executor_v1;

-- One shared package-source view keeps downstream Radio consumers independent
-- of the audio package table for written PDF realizations.
CREATE VIEW titus.radio_verified_artifact_packages_v1 AS
 SELECT b.delivery_package_id AS package_id,b.asset_id,b.artifact_role,
  b.artifact_sha256,b.byte_size,b.source_master_sha256,b.export_receipt_sha256
 FROM transcript_core.delivery_package_artifacts b
 UNION ALL
 SELECT b.package_id,b.asset_id,b.artifact_role,b.artifact_sha256,b.byte_size,
  NULL::text AS source_master_sha256,b.export_receipt_sha256
 FROM transcript_core.written_delivery_package_artifacts_v1 b;
REVOKE ALL ON titus.radio_verified_artifact_packages_v1 FROM PUBLIC,anon,authenticated,service_role;

ALTER TABLE titus.radio_verified_artifact_admissions_v1
 ALTER COLUMN source_master_sha256 DROP NOT NULL,
 ADD COLUMN source_revision_sha256 text,
 ADD CONSTRAINT radio_written_revision_hash_shape_v1 CHECK (
  (artifact_role='listening_mp3' AND source_master_sha256 IS NOT NULL AND source_revision_sha256 IS NULL)
  OR (artifact_role='written_pdf' AND source_master_sha256 IS NULL
      AND source_revision_sha256~'^[0-9a-f]{64}$')
 ),
 ADD CONSTRAINT radio_written_package_fk_v1 FOREIGN KEY(written_delivery_package_id)
  REFERENCES transcript_core.written_delivery_packages_v1(package_id) ON DELETE RESTRICT;


-- Radio consumes the native PDF package only after the trusted callback
-- confirms its independent institutional Work/Expression/Manifestation map.
CREATE FUNCTION transcript_core_callback_v1.private_admit_radio_written_pdf_v1(
 p_ledger uuid,p_production uuid,p_revision uuid,
 p_work uuid,p_expression uuid,p_manifestation uuid,p_request_id uuid,
 p_object uuid,p_object_version text,p_source_revision_sha256 text,
 p_unit_snapshot_sha256 text,p_pdf_sha256 text,p_pdf_byte_size bigint,
 p_readback_sha256 text,p_export_receipt jsonb
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path TO pg_catalog AS $radio_written_callback$
DECLARE binding titus.radio_transcript_source_bindings_v1%ROWTYPE;
 native_receipt jsonb; package_id uuid; asset_id uuid; receipt_sha text;
 package transcript_core.written_delivery_packages_v1%ROWTYPE;
 admission titus.radio_verified_artifact_admissions_v1%ROWTYPE; verify_receipt jsonb;
BEGIN
 IF session_user<>'transcript_core_private_callback_runtime_v1' THEN
  RAISE EXCEPTION 'dedicated private callback runtime required' USING ERRCODE='42501'; END IF;
 IF p_ledger IS NULL OR p_production IS NULL OR p_revision IS NULL
  OR p_work IS NULL OR p_expression IS NULL OR p_manifestation IS NULL
  OR p_request_id IS NULL OR p_object IS NULL
  OR p_source_revision_sha256 !~ '^[0-9a-f]{64}$'
  OR p_unit_snapshot_sha256 !~ '^[0-9a-f]{64}$'
  OR p_pdf_sha256 !~ '^[0-9a-f]{64}$'
  OR p_readback_sha256 IS DISTINCT FROM p_pdf_sha256
 THEN RAISE EXCEPTION 'exact written Edition export admission required' USING ERRCODE='22023'; END IF;

 SELECT * INTO binding FROM titus.radio_transcript_source_bindings_v1 b
 WHERE b.ledger_id=p_ledger AND b.production_id=p_production
  AND b.manuscript_revision_id=p_revision AND b.work_id=p_work
  AND b.expression_id=p_expression AND b.manifestation_id=p_manifestation
 FOR SHARE;
 IF binding.binding_id IS NULL THEN
  RAISE EXCEPTION 'current institutional WEM source binding required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM wnph.historical_works w
 JOIN wnph.expressions e ON e.id=p_expression AND e.work_id=w.id
 JOIN wnph.expression_manifestations em ON em.expression_id=e.id AND em.manifestation_id=p_manifestation
 JOIN wnph.manifestations m ON m.id=p_manifestation AND m.status='established'
 WHERE w.id=p_work FOR SHARE OF w,e,em,m;
 IF NOT FOUND THEN RAISE EXCEPTION 'exact canonical WEM correspondence required' USING ERRCODE='42501'; END IF;

 native_receipt:=transcript_core_callback_v1.private_complete_verified_written_export_v1(
  p_production,p_revision,p_object,p_object_version,p_source_revision_sha256,
  p_unit_snapshot_sha256,p_pdf_sha256,p_pdf_byte_size,p_readback_sha256,
  p_export_receipt,p_request_id);
 package_id:=(native_receipt->>'packageId')::uuid;
 asset_id:=(native_receipt->>'assetId')::uuid;
 IF package_id IS NULL OR asset_id IS NULL THEN
  RAISE EXCEPTION 'native Transcript Core written package missing' USING ERRCODE='23514'; END IF;
 SELECT * INTO STRICT package FROM transcript_core.written_delivery_packages_v1 p
 WHERE p.package_id=package_id AND p.production_id=p_production
  AND p.manuscript_revision_id=p_revision AND p.asset_id=asset_id
  AND p.source_revision_sha256=p_source_revision_sha256
  AND p.unit_snapshot_sha256=p_unit_snapshot_sha256
  AND p.artifact_sha256=p_pdf_sha256 AND p.readback_sha256=p_pdf_sha256
  AND p.export_receipt_sha256=native_receipt->>'exportReceiptSha256'
 FOR SHARE;
 PERFORM 1 FROM transcript_core.written_delivery_package_artifacts_v1 a
 JOIN transcript_core.assets x ON x.id=a.asset_id
 WHERE a.package_id=package_id AND a.asset_id=asset_id
  AND a.artifact_role='written_pdf' AND a.artifact_sha256=p_pdf_sha256
  AND a.readback_sha256=p_pdf_sha256 AND a.byte_size=p_pdf_byte_size
  AND x.workspace_id=package.workspace_id AND x.provenance_class='written_export'
  AND x.storage_bucket='transcript-core-generated-renders'
  AND x.content_hash=p_pdf_sha256 AND x.mime_type='application/pdf'
  AND x.byte_size=p_pdf_byte_size
 FOR SHARE OF a,x;
 IF NOT FOUND THEN RAISE EXCEPTION 'native written PDF asset correspondence required' USING ERRCODE='23514'; END IF;

 receipt_sha:=encode(sha256(convert_to(native_receipt::text,'UTF8')),'hex');
 verify_receipt:=jsonb_build_object('contractVersion','titus_radio_written_artifact_verified_v1',
  'sourceBindingId',binding.binding_id,'writtenPackageId',package_id,'assetId',asset_id,
  'workId',p_work,'expressionId',p_expression,'manifestationId',p_manifestation,
  'sourceRevisionSha256',p_source_revision_sha256,'unitSnapshotSha256',p_unit_snapshot_sha256,
  'artifactSha256',p_pdf_sha256,'byteSize',p_pdf_byte_size,'readbackSha256',p_readback_sha256,
  'exportReceiptSha256',package.export_receipt_sha256,'nativeReceiptSha256',receipt_sha,
  'publication_approved',false);
 SELECT * INTO admission FROM titus.radio_verified_artifact_admissions_v1 a
 WHERE a.admission_key='radio-written-request:'||p_request_id::text;
 IF admission.admission_id IS NOT NULL THEN
  IF admission.work_id IS DISTINCT FROM p_work
   OR admission.expression_id IS DISTINCT FROM p_expression
   OR admission.manifestation_id IS DISTINCT FROM p_manifestation
   OR admission.written_delivery_package_id IS DISTINCT FROM package_id
   OR admission.asset_id IS DISTINCT FROM asset_id
   OR admission.artifact_sha256 IS DISTINCT FROM p_pdf_sha256
   OR admission.source_revision_sha256 IS DISTINCT FROM p_source_revision_sha256
   OR admission.export_receipt_sha256 IS DISTINCT FROM package.export_receipt_sha256
   OR admission.readback_sha256 IS DISTINCT FROM p_readback_sha256
   OR admission.verification_receipt_sha256 IS DISTINCT FROM encode(sha256(convert_to(verify_receipt::text,'UTF8')),'hex')
  THEN RAISE EXCEPTION 'conflicting written artifact replay' USING ERRCODE='23505'; END IF;
  RETURN jsonb_build_object('contractVersion','titus_radio_verified_artifact_admission_v1',
   'admissionId',admission.admission_id,'alreadyExists',true,'publication_approved',false);
 END IF;
 INSERT INTO titus.radio_verified_artifact_admissions_v1(
  admission_key,work_id,expression_id,manifestation_id,delivery_package_id,
  written_delivery_package_id,asset_id,artifact_role,artifact_sha256,byte_size,
  source_master_sha256,source_revision_sha256,export_receipt_sha256,readback_sha256,
  verification_receipt_sha256,verified_at,source_job_id,source_job_attempt,
  source_worker_id,source_assignment_revision,completion_receipt_sha256)
 VALUES('radio-written-request:'||p_request_id::text,p_work,p_expression,p_manifestation,
  NULL,package_id,asset_id,'written_pdf',p_pdf_sha256,p_pdf_byte_size,NULL,
  p_source_revision_sha256,package.export_receipt_sha256,p_readback_sha256,
  encode(sha256(convert_to(verify_receipt::text,'UTF8')),'hex'),clock_timestamp(),
  NULL,NULL,NULL,NULL,NULL)
 RETURNING * INTO admission;
 RETURN jsonb_build_object('contractVersion','titus_radio_verified_artifact_admission_v1',
  'admissionId',admission.admission_id,'alreadyExists',false,'publication_approved',false);
END
$radio_written_callback$;
REVOKE ALL ON FUNCTION transcript_core_callback_v1.private_admit_radio_written_pdf_v1(
 uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1;
GRANT EXECUTE ON FUNCTION transcript_core_callback_v1.private_admit_radio_written_pdf_v1(
 uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb)
 TO transcript_core_private_callback_executor_v1;

 THEN RETURN false; END IF;
 uid:=auth.uid(); claims:=auth.jwt();
 IF uid IS NULL OR claims->>'role' IS DISTINCT FROM 'authenticated'
  OR coalesce(claims->>'is_anonymous','true')<>'false'
  OR coalesce(claims->>'session_id','') !~ '^[a-f0-9-]{36} (
 package_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 operation_request_id uuid NOT NULL,
 workspace_id uuid NOT NULL REFERENCES transcript_core.workspaces(id) ON DELETE RESTRICT,
 production_id uuid NOT NULL REFERENCES transcript_core.productions(id) ON DELETE RESTRICT,
 manuscript_revision_id uuid NOT NULL REFERENCES transcript_core.manuscript_revisions(id) ON DELETE RESTRICT,
 source_revision_sha256 text NOT NULL CHECK(source_revision_sha256~'^[0-9a-f]{64}$'),
 unit_snapshot_sha256 text NOT NULL CHECK(unit_snapshot_sha256~'^[0-9a-f]{64}$'),
 asset_id uuid NOT NULL REFERENCES transcript_core.assets(id) ON DELETE RESTRICT,
 artifact_sha256 text NOT NULL CHECK(artifact_sha256~'^[0-9a-f]{64}$'),
 byte_size bigint NOT NULL CHECK(byte_size BETWEEN 1 AND 536870912),
 object_id uuid NOT NULL,
 object_version text NOT NULL CHECK(length(object_version) BETWEEN 1 AND 200),
 export_receipt jsonb NOT NULL CHECK(jsonb_typeof(export_receipt)='object'),
 export_receipt_sha256 text NOT NULL CHECK(export_receipt_sha256~'^[0-9a-f]{64}$'),
 readback_sha256 text NOT NULL CHECK(readback_sha256~'^[0-9a-f]{64}$'),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 CHECK(artifact_sha256=readback_sha256),
 UNIQUE(production_id,manuscript_revision_id,artifact_sha256),
 UNIQUE(production_id,manuscript_revision_id,operation_request_id)
);
CREATE TABLE transcript_core.written_delivery_package_artifacts_v1 (
 package_id uuid NOT NULL REFERENCES transcript_core.written_delivery_packages_v1(package_id) ON DELETE RESTRICT,
 asset_id uuid NOT NULL REFERENCES transcript_core.assets(id) ON DELETE RESTRICT,
 artifact_role text NOT NULL CHECK(artifact_role='written_pdf'),
 artifact_sha256 text NOT NULL CHECK(artifact_sha256~'^[0-9a-f]{64}$'),
 byte_size bigint NOT NULL CHECK(byte_size BETWEEN 1 AND 536870912),
 export_receipt_sha256 text NOT NULL CHECK(export_receipt_sha256~'^[0-9a-f]{64}$'),
 readback_sha256 text NOT NULL CHECK(readback_sha256~'^[0-9a-f]{64}$'),
 PRIMARY KEY(package_id,artifact_role),
 UNIQUE(asset_id),
 CHECK(artifact_sha256=readback_sha256)
);
ALTER TABLE transcript_core.written_delivery_packages_v1 ENABLE ROW LEVEL SECURITY;
ALTER TABLE transcript_core.written_delivery_package_artifacts_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON transcript_core.written_delivery_packages_v1,
 transcript_core.written_delivery_package_artifacts_v1 FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION transcript_core.reject_written_delivery_mutation_v1()
RETURNS trigger LANGUAGE plpgsql SET search_path TO pg_catalog AS $written_immutable$
BEGIN
 RAISE EXCEPTION 'native written export receipts are immutable' USING ERRCODE='55000';
END
$written_immutable$;
CREATE TRIGGER written_delivery_package_immutable_v1
 BEFORE UPDATE OR DELETE ON transcript_core.written_delivery_packages_v1
 FOR EACH ROW EXECUTE FUNCTION transcript_core.reject_written_delivery_mutation_v1();
CREATE TRIGGER written_delivery_artifact_immutable_v1
 BEFORE UPDATE OR DELETE ON transcript_core.written_delivery_package_artifacts_v1
 FOR EACH ROW EXECUTE FUNCTION transcript_core.reject_written_delivery_mutation_v1();
REVOKE ALL ON FUNCTION transcript_core.reject_written_delivery_mutation_v1()
 FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION transcript_core.complete_verified_written_export_v1(
 p_production uuid,p_revision uuid,p_object uuid,p_object_version text,
 p_source_revision_sha256 text,p_unit_snapshot_sha256 text,
 p_pdf_sha256 text,p_pdf_byte_size bigint,p_readback_sha256 text,
 p_export_receipt jsonb,p_request_id uuid
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER
SET search_path TO pg_catalog AS $written_complete$
DECLARE uid uuid; claims jsonb; sid uuid; exp_epoch bigint; workspace uuid;
 source_asset transcript_core.assets%ROWTYPE; revision transcript_core.manuscript_revisions%ROWTYPE;
 obj storage.objects%ROWTYPE; asset_id uuid; units_sha text; receipt_sha text; v_package_id uuid;
 prior transcript_core.written_delivery_packages_v1%ROWTYPE; package_id uuid;
BEGIN
 IF p_production IS NULL OR p_revision IS NULL OR p_object IS NULL
  OR p_request_id IS NULL OR p_source_revision_sha256 !~ '^[0-9a-f]{64}$'
  OR p_unit_snapshot_sha256 !~ '^[0-9a-f]{64}$'
  OR p_pdf_sha256 !~ '^[0-9a-f]{64}$' OR p_readback_sha256 IS DISTINCT FROM p_pdf_sha256
  OR p_pdf_byte_size IS NULL OR p_pdf_byte_size NOT BETWEEN 1 AND 536870912
  OR jsonb_typeof(p_export_receipt) IS DISTINCT FROM 'object'
  OR p_export_receipt->'publication_approved' IS DISTINCT FROM 'false'::jsonb
 THEN RAISE EXCEPTION 'exact private written export evidence required' USING ERRCODE='22023'; END IF;

 uid:=auth.uid(); claims:=auth.jwt();
 IF uid IS NULL OR claims->>'role' IS DISTINCT FROM 'authenticated'
  OR coalesce(claims->>'is_anonymous','true')<>'false'
  OR coalesce(claims->>'session_id','') !~ '^[a-f0-9-]{36}$'
  OR coalesce(claims->>'exp','') !~ '^[0-9]{1,12}$'
 THEN RAISE EXCEPTION 'current signed manuscript session required' USING ERRCODE='42501'; END IF;
 sid:=(claims->>'session_id')::uuid; exp_epoch:=(claims->>'exp')::bigint;
 IF exp_epoch<=extract(epoch FROM clock_timestamp()) THEN
  RAISE EXCEPTION 'current signed manuscript session required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM auth.users u JOIN auth.sessions s ON s.user_id=u.id
 WHERE u.id=uid AND s.id=sid AND u.deleted_at IS NULL
  AND u.email_confirmed_at IS NOT NULL
  AND (u.banned_until IS NULL OR u.banned_until<=clock_timestamp())
  AND (s.not_after IS NULL OR s.not_after>clock_timestamp()) FOR SHARE OF u,s;
 IF NOT FOUND THEN RAISE EXCEPTION 'current signed manuscript session required' USING ERRCODE='42501'; END IF;

 SELECT p.workspace_id INTO workspace FROM transcript_core.productions p
 WHERE p.id=p_production AND p.status<>'archived' FOR UPDATE;
 IF workspace IS NULL THEN RAISE EXCEPTION 'current manuscript production required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM transcript_core.workspace_memberships m
 WHERE m.workspace_id=workspace AND m.user_id=uid AND m.role IN ('owner','editor') FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'current manuscript editor required' USING ERRCODE='42501'; END IF;
 SELECT mr.* INTO revision FROM transcript_core.manuscript_revisions mr
 JOIN transcript_core.production_sources ps ON ps.production_id=p_production
  AND ps.manuscript_revision_id=mr.id AND ps.script_revision_id IS NULL
 JOIN transcript_core.manuscript_documents md ON md.id=mr.manuscript_document_id
 WHERE mr.id=p_revision AND md.workspace_id=workspace
  AND mr.content_hash=p_source_revision_sha256 FOR SHARE OF mr,ps,md;
 IF revision.id IS NULL THEN RAISE EXCEPTION 'selected native manuscript revision changed' USING ERRCODE='23514'; END IF;
 SELECT a.* INTO source_asset FROM transcript_core.assets a
 WHERE a.id=revision.source_asset_id AND a.workspace_id=workspace
  AND a.provenance_class='manuscript_source'
  AND a.storage_bucket='transcript-core-script-sources' FOR SHARE;
 IF source_asset.id IS NULL THEN RAISE EXCEPTION 'native manuscript source asset unavailable' USING ERRCODE='23514'; END IF;

 SELECT encode(sha256(convert_to(coalesce(jsonb_agg(jsonb_build_object(
   'sequence',n.sequence,'kind',n.unit_kind,'chapterKey',n.chapter_key,
   'chapterTitle',n.chapter_title,'povKey',n.pov_key,'povDisplayName',n.pov_display_name,
   'text',n.text,'sourceAnchor',n.source_anchor) ORDER BY n.sequence)::text,'[]'),'UTF8')),'hex')
 INTO units_sha FROM transcript_core.narration_units n
 WHERE n.manuscript_revision_id=p_revision;
 IF units_sha IS DISTINCT FROM p_unit_snapshot_sha256 THEN
  RAISE EXCEPTION 'native written export does not match ordered manuscript units' USING ERRCODE='23514'; END IF;
 obj:=transcript_core.require_verified_written_object_v1(workspace,p_object,p_object_version,p_pdf_byte_size);
 receipt_sha:=encode(sha256(convert_to(p_export_receipt::text,'UTF8')),'hex');
 IF p_export_receipt->>'productionId' IS DISTINCT FROM p_production::text
  OR p_export_receipt->>'manuscriptRevisionId' IS DISTINCT FROM p_revision::text
  OR p_export_receipt->>'sourceRevisionSha256' IS DISTINCT FROM p_source_revision_sha256
  OR p_export_receipt->>'unitSnapshotSha256' IS DISTINCT FROM units_sha
  OR p_export_receipt->>'pdfSha256' IS DISTINCT FROM p_pdf_sha256
  OR p_export_receipt->>'byteSize' IS DISTINCT FROM p_pdf_byte_size::text
  OR p_export_receipt->>'objectId' IS DISTINCT FROM p_object::text
  OR p_export_receipt->>'objectVersion' IS DISTINCT FROM p_object_version
 THEN RAISE EXCEPTION 'written export receipt identity mismatch' USING ERRCODE='23514'; END IF;
 SELECT * INTO prior FROM transcript_core.written_delivery_packages_v1
 WHERE production_id=p_production AND manuscript_revision_id=p_revision
  AND operation_request_id=p_request_id;
 IF prior.package_id IS NOT NULL THEN
  IF prior.artifact_sha256 IS DISTINCT FROM p_pdf_sha256
   OR prior.source_revision_sha256 IS DISTINCT FROM p_source_revision_sha256
   OR prior.unit_snapshot_sha256 IS DISTINCT FROM units_sha
   OR prior.asset_id IS DISTINCT FROM (
    SELECT a.id FROM transcript_core.assets a
    WHERE a.workspace_id=workspace AND a.storage_bucket=obj.bucket_id AND a.storage_path=obj.name)
   OR prior.export_receipt_sha256 IS DISTINCT FROM receipt_sha
   OR prior.object_id IS DISTINCT FROM p_object OR prior.object_version IS DISTINCT FROM p_object_version
  THEN RAISE EXCEPTION 'conflicting written export replay' USING ERRCODE='23505'; END IF;
  RETURN jsonb_build_object('contractVersion','transcript_core_written_delivery_v1',
   'packageId',prior.package_id,'assetId',prior.asset_id,'alreadyExists',true);
 END IF;

 INSERT INTO transcript_core.assets(workspace_id,provenance_class,storage_bucket,storage_path,
  content_hash,mime_type,byte_size)
 VALUES(workspace,'written_export',obj.bucket_id,obj.name,p_pdf_sha256,'application/pdf',p_pdf_byte_size)
 ON CONFLICT(workspace_id,storage_bucket,storage_path) DO NOTHING;
 SELECT a.id INTO asset_id FROM transcript_core.assets a
 WHERE a.workspace_id=workspace AND a.storage_bucket=obj.bucket_id AND a.storage_path=obj.name
  AND a.provenance_class='written_export' AND a.content_hash=p_pdf_sha256
  AND a.mime_type='application/pdf' AND a.byte_size=p_pdf_byte_size FOR SHARE;
 IF asset_id IS NULL THEN RAISE EXCEPTION 'existing Storage asset conflicts with written PDF' USING ERRCODE='23505'; END IF;
 INSERT INTO transcript_core.written_delivery_packages_v1(
  operation_request_id,workspace_id,production_id,manuscript_revision_id,source_revision_sha256,
  unit_snapshot_sha256,asset_id,artifact_sha256,byte_size,object_id,object_version,
  export_receipt,export_receipt_sha256,readback_sha256)
 VALUES(p_request_id,workspace,p_production,p_revision,p_source_revision_sha256,units_sha,
  asset_id,p_pdf_sha256,p_pdf_byte_size,p_object,p_object_version,p_export_receipt,
  receipt_sha,p_readback_sha256)
 RETURNING package_id INTO v_package_id;
 INSERT INTO transcript_core.written_delivery_package_artifacts_v1(
  package_id,asset_id,artifact_role,artifact_sha256,byte_size,export_receipt_sha256,readback_sha256)
 VALUES(v_package_id,asset_id,'written_pdf',p_pdf_sha256,p_pdf_byte_size,receipt_sha,p_readback_sha256);
 RETURN jsonb_build_object('contractVersion','transcript_core_written_delivery_v1',
  'packageId',v_package_id,'assetId',asset_id,'exportReceiptSha256',receipt_sha,'alreadyExists',false);
END
$written_complete$;

CREATE FUNCTION transcript_core_callback_v1.private_complete_verified_written_export_v1(
 p_production uuid,p_revision uuid,p_object uuid,p_object_version text,
 p_source_revision_sha256 text,p_unit_snapshot_sha256 text,
 p_pdf_sha256 text,p_pdf_byte_size bigint,p_readback_sha256 text,
 p_export_receipt jsonb,p_request_id uuid
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path TO pg_catalog AS $private_written$
BEGIN
 IF session_user<>'transcript_core_private_callback_runtime_v1' THEN
  RAISE EXCEPTION 'dedicated private callback runtime required' USING ERRCODE='42501'; END IF;
 RETURN transcript_core.complete_verified_written_export_v1(
  p_production,p_revision,p_object,p_object_version,p_source_revision_sha256,
  p_unit_snapshot_sha256,p_pdf_sha256,p_pdf_byte_size,p_readback_sha256,
  p_export_receipt,p_request_id);
END
$private_written$;
REVOKE ALL ON FUNCTION transcript_core_callback_v1.private_complete_verified_written_export_v1(
 uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb,uuid)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1;
GRANT EXECUTE ON FUNCTION transcript_core_callback_v1.private_complete_verified_written_export_v1(
 uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb,uuid)
 TO transcript_core_private_callback_executor_v1;

-- One shared package-source view keeps downstream Radio consumers independent
-- of the audio package table for written PDF realizations.
CREATE VIEW titus.radio_verified_artifact_packages_v1 AS
 SELECT b.delivery_package_id AS package_id,b.asset_id,b.artifact_role,
  b.artifact_sha256,b.byte_size,b.source_master_sha256,b.export_receipt_sha256
 FROM transcript_core.delivery_package_artifacts b
 UNION ALL
 SELECT b.package_id,b.asset_id,b.artifact_role,b.artifact_sha256,b.byte_size,
  NULL::text AS source_master_sha256,b.export_receipt_sha256
 FROM transcript_core.written_delivery_package_artifacts_v1 b;
REVOKE ALL ON titus.radio_verified_artifact_packages_v1 FROM PUBLIC,anon,authenticated,service_role;

ALTER TABLE titus.radio_verified_artifact_admissions_v1
 ALTER COLUMN source_master_sha256 DROP NOT NULL,
 ADD COLUMN source_revision_sha256 text,
 ADD CONSTRAINT radio_written_revision_hash_shape_v1 CHECK (
  (artifact_role='listening_mp3' AND source_master_sha256 IS NOT NULL AND source_revision_sha256 IS NULL)
  OR (artifact_role='written_pdf' AND source_master_sha256 IS NULL
      AND source_revision_sha256~'^[0-9a-f]{64}$')
 ),
 ADD CONSTRAINT radio_written_package_fk_v1 FOREIGN KEY(written_delivery_package_id)
  REFERENCES transcript_core.written_delivery_packages_v1(package_id) ON DELETE RESTRICT;


-- Radio consumes the native PDF package only after the trusted callback
-- confirms its independent institutional Work/Expression/Manifestation map.
CREATE FUNCTION transcript_core_callback_v1.private_admit_radio_written_pdf_v1(
 p_ledger uuid,p_production uuid,p_revision uuid,
 p_work uuid,p_expression uuid,p_manifestation uuid,p_request_id uuid,
 p_object uuid,p_object_version text,p_source_revision_sha256 text,
 p_unit_snapshot_sha256 text,p_pdf_sha256 text,p_pdf_byte_size bigint,
 p_readback_sha256 text,p_export_receipt jsonb
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path TO pg_catalog AS $radio_written_callback$
DECLARE binding titus.radio_transcript_source_bindings_v1%ROWTYPE;
 native_receipt jsonb; package_id uuid; asset_id uuid; receipt_sha text;
 package transcript_core.written_delivery_packages_v1%ROWTYPE;
 admission titus.radio_verified_artifact_admissions_v1%ROWTYPE; verify_receipt jsonb;
BEGIN
 IF session_user<>'transcript_core_private_callback_runtime_v1' THEN
  RAISE EXCEPTION 'dedicated private callback runtime required' USING ERRCODE='42501'; END IF;
 IF p_ledger IS NULL OR p_production IS NULL OR p_revision IS NULL
  OR p_work IS NULL OR p_expression IS NULL OR p_manifestation IS NULL
  OR p_request_id IS NULL OR p_object IS NULL
  OR p_source_revision_sha256 !~ '^[0-9a-f]{64}$'
  OR p_unit_snapshot_sha256 !~ '^[0-9a-f]{64}$'
  OR p_pdf_sha256 !~ '^[0-9a-f]{64}$'
  OR p_readback_sha256 IS DISTINCT FROM p_pdf_sha256
 THEN RAISE EXCEPTION 'exact written Edition export admission required' USING ERRCODE='22023'; END IF;

 SELECT * INTO binding FROM titus.radio_transcript_source_bindings_v1 b
 WHERE b.ledger_id=p_ledger AND b.production_id=p_production
  AND b.manuscript_revision_id=p_revision AND b.work_id=p_work
  AND b.expression_id=p_expression AND b.manifestation_id=p_manifestation
 FOR SHARE;
 IF binding.binding_id IS NULL THEN
  RAISE EXCEPTION 'current institutional WEM source binding required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM wnph.historical_works w
 JOIN wnph.expressions e ON e.id=p_expression AND e.work_id=w.id
 JOIN wnph.expression_manifestations em ON em.expression_id=e.id AND em.manifestation_id=p_manifestation
 JOIN wnph.manifestations m ON m.id=p_manifestation AND m.status='established'
 WHERE w.id=p_work FOR SHARE OF w,e,em,m;
 IF NOT FOUND THEN RAISE EXCEPTION 'exact canonical WEM correspondence required' USING ERRCODE='42501'; END IF;

 native_receipt:=transcript_core_callback_v1.private_complete_verified_written_export_v1(
  p_production,p_revision,p_object,p_object_version,p_source_revision_sha256,
  p_unit_snapshot_sha256,p_pdf_sha256,p_pdf_byte_size,p_readback_sha256,
  p_export_receipt,p_request_id);
 package_id:=(native_receipt->>'packageId')::uuid;
 asset_id:=(native_receipt->>'assetId')::uuid;
 IF package_id IS NULL OR asset_id IS NULL THEN
  RAISE EXCEPTION 'native Transcript Core written package missing' USING ERRCODE='23514'; END IF;
 SELECT * INTO STRICT package FROM transcript_core.written_delivery_packages_v1 p
 WHERE p.package_id=package_id AND p.production_id=p_production
  AND p.manuscript_revision_id=p_revision AND p.asset_id=asset_id
  AND p.source_revision_sha256=p_source_revision_sha256
  AND p.unit_snapshot_sha256=p_unit_snapshot_sha256
  AND p.artifact_sha256=p_pdf_sha256 AND p.readback_sha256=p_pdf_sha256
  AND p.export_receipt_sha256=native_receipt->>'exportReceiptSha256'
 FOR SHARE;
 PERFORM 1 FROM transcript_core.written_delivery_package_artifacts_v1 a
 JOIN transcript_core.assets x ON x.id=a.asset_id
 WHERE a.package_id=package_id AND a.asset_id=asset_id
  AND a.artifact_role='written_pdf' AND a.artifact_sha256=p_pdf_sha256
  AND a.readback_sha256=p_pdf_sha256 AND a.byte_size=p_pdf_byte_size
  AND x.workspace_id=package.workspace_id AND x.provenance_class='written_export'
  AND x.storage_bucket='transcript-core-generated-renders'
  AND x.content_hash=p_pdf_sha256 AND x.mime_type='application/pdf'
  AND x.byte_size=p_pdf_byte_size
 FOR SHARE OF a,x;
 IF NOT FOUND THEN RAISE EXCEPTION 'native written PDF asset correspondence required' USING ERRCODE='23514'; END IF;

 receipt_sha:=encode(sha256(convert_to(native_receipt::text,'UTF8')),'hex');
 verify_receipt:=jsonb_build_object('contractVersion','titus_radio_written_artifact_verified_v1',
  'sourceBindingId',binding.binding_id,'writtenPackageId',package_id,'assetId',asset_id,
  'workId',p_work,'expressionId',p_expression,'manifestationId',p_manifestation,
  'sourceRevisionSha256',p_source_revision_sha256,'unitSnapshotSha256',p_unit_snapshot_sha256,
  'artifactSha256',p_pdf_sha256,'byteSize',p_pdf_byte_size,'readbackSha256',p_readback_sha256,
  'exportReceiptSha256',package.export_receipt_sha256,'nativeReceiptSha256',receipt_sha,
  'publication_approved',false);
 SELECT * INTO admission FROM titus.radio_verified_artifact_admissions_v1 a
 WHERE a.admission_key='radio-written-request:'||p_request_id::text;
 IF admission.admission_id IS NOT NULL THEN
  IF admission.work_id IS DISTINCT FROM p_work
   OR admission.expression_id IS DISTINCT FROM p_expression
   OR admission.manifestation_id IS DISTINCT FROM p_manifestation
   OR admission.written_delivery_package_id IS DISTINCT FROM package_id
   OR admission.asset_id IS DISTINCT FROM asset_id
   OR admission.artifact_sha256 IS DISTINCT FROM p_pdf_sha256
   OR admission.source_revision_sha256 IS DISTINCT FROM p_source_revision_sha256
   OR admission.export_receipt_sha256 IS DISTINCT FROM package.export_receipt_sha256
   OR admission.readback_sha256 IS DISTINCT FROM p_readback_sha256
   OR admission.verification_receipt_sha256 IS DISTINCT FROM encode(sha256(convert_to(verify_receipt::text,'UTF8')),'hex')
  THEN RAISE EXCEPTION 'conflicting written artifact replay' USING ERRCODE='23505'; END IF;
  RETURN jsonb_build_object('contractVersion','titus_radio_verified_artifact_admission_v1',
   'admissionId',admission.admission_id,'alreadyExists',true,'publication_approved',false);
 END IF;
 INSERT INTO titus.radio_verified_artifact_admissions_v1(
  admission_key,work_id,expression_id,manifestation_id,delivery_package_id,
  written_delivery_package_id,asset_id,artifact_role,artifact_sha256,byte_size,
  source_master_sha256,source_revision_sha256,export_receipt_sha256,readback_sha256,
  verification_receipt_sha256,verified_at,source_job_id,source_job_attempt,
  source_worker_id,source_assignment_revision,completion_receipt_sha256)
 VALUES('radio-written-request:'||p_request_id::text,p_work,p_expression,p_manifestation,
  NULL,package_id,asset_id,'written_pdf',p_pdf_sha256,p_pdf_byte_size,NULL,
  p_source_revision_sha256,package.export_receipt_sha256,p_readback_sha256,
  encode(sha256(convert_to(verify_receipt::text,'UTF8')),'hex'),clock_timestamp(),
  NULL,NULL,NULL,NULL,NULL)
 RETURNING * INTO admission;
 RETURN jsonb_build_object('contractVersion','titus_radio_verified_artifact_admission_v1',
  'admissionId',admission.admission_id,'alreadyExists',false,'publication_approved',false);
END
$radio_written_callback$;
REVOKE ALL ON FUNCTION transcript_core_callback_v1.private_admit_radio_written_pdf_v1(
 uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1;
GRANT EXECUTE ON FUNCTION transcript_core_callback_v1.private_admit_radio_written_pdf_v1(
 uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb)
 TO transcript_core_private_callback_executor_v1;

  OR coalesce(claims->>'exp','') !~ '^[0-9]{1,12} (
 package_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 operation_request_id uuid NOT NULL,
 workspace_id uuid NOT NULL REFERENCES transcript_core.workspaces(id) ON DELETE RESTRICT,
 production_id uuid NOT NULL REFERENCES transcript_core.productions(id) ON DELETE RESTRICT,
 manuscript_revision_id uuid NOT NULL REFERENCES transcript_core.manuscript_revisions(id) ON DELETE RESTRICT,
 source_revision_sha256 text NOT NULL CHECK(source_revision_sha256~'^[0-9a-f]{64}$'),
 unit_snapshot_sha256 text NOT NULL CHECK(unit_snapshot_sha256~'^[0-9a-f]{64}$'),
 asset_id uuid NOT NULL REFERENCES transcript_core.assets(id) ON DELETE RESTRICT,
 artifact_sha256 text NOT NULL CHECK(artifact_sha256~'^[0-9a-f]{64}$'),
 byte_size bigint NOT NULL CHECK(byte_size BETWEEN 1 AND 536870912),
 object_id uuid NOT NULL,
 object_version text NOT NULL CHECK(length(object_version) BETWEEN 1 AND 200),
 export_receipt jsonb NOT NULL CHECK(jsonb_typeof(export_receipt)='object'),
 export_receipt_sha256 text NOT NULL CHECK(export_receipt_sha256~'^[0-9a-f]{64}$'),
 readback_sha256 text NOT NULL CHECK(readback_sha256~'^[0-9a-f]{64}$'),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 CHECK(artifact_sha256=readback_sha256),
 UNIQUE(production_id,manuscript_revision_id,artifact_sha256),
 UNIQUE(production_id,manuscript_revision_id,operation_request_id)
);
CREATE TABLE transcript_core.written_delivery_package_artifacts_v1 (
 package_id uuid NOT NULL REFERENCES transcript_core.written_delivery_packages_v1(package_id) ON DELETE RESTRICT,
 asset_id uuid NOT NULL REFERENCES transcript_core.assets(id) ON DELETE RESTRICT,
 artifact_role text NOT NULL CHECK(artifact_role='written_pdf'),
 artifact_sha256 text NOT NULL CHECK(artifact_sha256~'^[0-9a-f]{64}$'),
 byte_size bigint NOT NULL CHECK(byte_size BETWEEN 1 AND 536870912),
 export_receipt_sha256 text NOT NULL CHECK(export_receipt_sha256~'^[0-9a-f]{64}$'),
 readback_sha256 text NOT NULL CHECK(readback_sha256~'^[0-9a-f]{64}$'),
 PRIMARY KEY(package_id,artifact_role),
 UNIQUE(asset_id),
 CHECK(artifact_sha256=readback_sha256)
);
ALTER TABLE transcript_core.written_delivery_packages_v1 ENABLE ROW LEVEL SECURITY;
ALTER TABLE transcript_core.written_delivery_package_artifacts_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON transcript_core.written_delivery_packages_v1,
 transcript_core.written_delivery_package_artifacts_v1 FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION transcript_core.reject_written_delivery_mutation_v1()
RETURNS trigger LANGUAGE plpgsql SET search_path TO pg_catalog AS $written_immutable$
BEGIN
 RAISE EXCEPTION 'native written export receipts are immutable' USING ERRCODE='55000';
END
$written_immutable$;
CREATE TRIGGER written_delivery_package_immutable_v1
 BEFORE UPDATE OR DELETE ON transcript_core.written_delivery_packages_v1
 FOR EACH ROW EXECUTE FUNCTION transcript_core.reject_written_delivery_mutation_v1();
CREATE TRIGGER written_delivery_artifact_immutable_v1
 BEFORE UPDATE OR DELETE ON transcript_core.written_delivery_package_artifacts_v1
 FOR EACH ROW EXECUTE FUNCTION transcript_core.reject_written_delivery_mutation_v1();
REVOKE ALL ON FUNCTION transcript_core.reject_written_delivery_mutation_v1()
 FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION transcript_core.complete_verified_written_export_v1(
 p_production uuid,p_revision uuid,p_object uuid,p_object_version text,
 p_source_revision_sha256 text,p_unit_snapshot_sha256 text,
 p_pdf_sha256 text,p_pdf_byte_size bigint,p_readback_sha256 text,
 p_export_receipt jsonb,p_request_id uuid
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER
SET search_path TO pg_catalog AS $written_complete$
DECLARE uid uuid; claims jsonb; sid uuid; exp_epoch bigint; workspace uuid;
 source_asset transcript_core.assets%ROWTYPE; revision transcript_core.manuscript_revisions%ROWTYPE;
 obj storage.objects%ROWTYPE; asset_id uuid; units_sha text; receipt_sha text; v_package_id uuid;
 prior transcript_core.written_delivery_packages_v1%ROWTYPE; package_id uuid;
BEGIN
 IF p_production IS NULL OR p_revision IS NULL OR p_object IS NULL
  OR p_request_id IS NULL OR p_source_revision_sha256 !~ '^[0-9a-f]{64}$'
  OR p_unit_snapshot_sha256 !~ '^[0-9a-f]{64}$'
  OR p_pdf_sha256 !~ '^[0-9a-f]{64}$' OR p_readback_sha256 IS DISTINCT FROM p_pdf_sha256
  OR p_pdf_byte_size IS NULL OR p_pdf_byte_size NOT BETWEEN 1 AND 536870912
  OR jsonb_typeof(p_export_receipt) IS DISTINCT FROM 'object'
  OR p_export_receipt->'publication_approved' IS DISTINCT FROM 'false'::jsonb
 THEN RAISE EXCEPTION 'exact private written export evidence required' USING ERRCODE='22023'; END IF;

 uid:=auth.uid(); claims:=auth.jwt();
 IF uid IS NULL OR claims->>'role' IS DISTINCT FROM 'authenticated'
  OR coalesce(claims->>'is_anonymous','true')<>'false'
  OR coalesce(claims->>'session_id','') !~ '^[a-f0-9-]{36}$'
  OR coalesce(claims->>'exp','') !~ '^[0-9]{1,12}$'
 THEN RAISE EXCEPTION 'current signed manuscript session required' USING ERRCODE='42501'; END IF;
 sid:=(claims->>'session_id')::uuid; exp_epoch:=(claims->>'exp')::bigint;
 IF exp_epoch<=extract(epoch FROM clock_timestamp()) THEN
  RAISE EXCEPTION 'current signed manuscript session required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM auth.users u JOIN auth.sessions s ON s.user_id=u.id
 WHERE u.id=uid AND s.id=sid AND u.deleted_at IS NULL
  AND u.email_confirmed_at IS NOT NULL
  AND (u.banned_until IS NULL OR u.banned_until<=clock_timestamp())
  AND (s.not_after IS NULL OR s.not_after>clock_timestamp()) FOR SHARE OF u,s;
 IF NOT FOUND THEN RAISE EXCEPTION 'current signed manuscript session required' USING ERRCODE='42501'; END IF;

 SELECT p.workspace_id INTO workspace FROM transcript_core.productions p
 WHERE p.id=p_production AND p.status<>'archived' FOR UPDATE;
 IF workspace IS NULL THEN RAISE EXCEPTION 'current manuscript production required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM transcript_core.workspace_memberships m
 WHERE m.workspace_id=workspace AND m.user_id=uid AND m.role IN ('owner','editor') FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'current manuscript editor required' USING ERRCODE='42501'; END IF;
 SELECT mr.* INTO revision FROM transcript_core.manuscript_revisions mr
 JOIN transcript_core.production_sources ps ON ps.production_id=p_production
  AND ps.manuscript_revision_id=mr.id AND ps.script_revision_id IS NULL
 JOIN transcript_core.manuscript_documents md ON md.id=mr.manuscript_document_id
 WHERE mr.id=p_revision AND md.workspace_id=workspace
  AND mr.content_hash=p_source_revision_sha256 FOR SHARE OF mr,ps,md;
 IF revision.id IS NULL THEN RAISE EXCEPTION 'selected native manuscript revision changed' USING ERRCODE='23514'; END IF;
 SELECT a.* INTO source_asset FROM transcript_core.assets a
 WHERE a.id=revision.source_asset_id AND a.workspace_id=workspace
  AND a.provenance_class='manuscript_source'
  AND a.storage_bucket='transcript-core-script-sources' FOR SHARE;
 IF source_asset.id IS NULL THEN RAISE EXCEPTION 'native manuscript source asset unavailable' USING ERRCODE='23514'; END IF;

 SELECT encode(sha256(convert_to(coalesce(jsonb_agg(jsonb_build_object(
   'sequence',n.sequence,'kind',n.unit_kind,'chapterKey',n.chapter_key,
   'chapterTitle',n.chapter_title,'povKey',n.pov_key,'povDisplayName',n.pov_display_name,
   'text',n.text,'sourceAnchor',n.source_anchor) ORDER BY n.sequence)::text,'[]'),'UTF8')),'hex')
 INTO units_sha FROM transcript_core.narration_units n
 WHERE n.manuscript_revision_id=p_revision;
 IF units_sha IS DISTINCT FROM p_unit_snapshot_sha256 THEN
  RAISE EXCEPTION 'native written export does not match ordered manuscript units' USING ERRCODE='23514'; END IF;
 obj:=transcript_core.require_verified_written_object_v1(workspace,p_object,p_object_version,p_pdf_byte_size);
 receipt_sha:=encode(sha256(convert_to(p_export_receipt::text,'UTF8')),'hex');
 IF p_export_receipt->>'productionId' IS DISTINCT FROM p_production::text
  OR p_export_receipt->>'manuscriptRevisionId' IS DISTINCT FROM p_revision::text
  OR p_export_receipt->>'sourceRevisionSha256' IS DISTINCT FROM p_source_revision_sha256
  OR p_export_receipt->>'unitSnapshotSha256' IS DISTINCT FROM units_sha
  OR p_export_receipt->>'pdfSha256' IS DISTINCT FROM p_pdf_sha256
  OR p_export_receipt->>'byteSize' IS DISTINCT FROM p_pdf_byte_size::text
  OR p_export_receipt->>'objectId' IS DISTINCT FROM p_object::text
  OR p_export_receipt->>'objectVersion' IS DISTINCT FROM p_object_version
 THEN RAISE EXCEPTION 'written export receipt identity mismatch' USING ERRCODE='23514'; END IF;
 SELECT * INTO prior FROM transcript_core.written_delivery_packages_v1
 WHERE production_id=p_production AND manuscript_revision_id=p_revision
  AND operation_request_id=p_request_id;
 IF prior.package_id IS NOT NULL THEN
  IF prior.artifact_sha256 IS DISTINCT FROM p_pdf_sha256
   OR prior.source_revision_sha256 IS DISTINCT FROM p_source_revision_sha256
   OR prior.unit_snapshot_sha256 IS DISTINCT FROM units_sha
   OR prior.asset_id IS DISTINCT FROM (
    SELECT a.id FROM transcript_core.assets a
    WHERE a.workspace_id=workspace AND a.storage_bucket=obj.bucket_id AND a.storage_path=obj.name)
   OR prior.export_receipt_sha256 IS DISTINCT FROM receipt_sha
   OR prior.object_id IS DISTINCT FROM p_object OR prior.object_version IS DISTINCT FROM p_object_version
  THEN RAISE EXCEPTION 'conflicting written export replay' USING ERRCODE='23505'; END IF;
  RETURN jsonb_build_object('contractVersion','transcript_core_written_delivery_v1',
   'packageId',prior.package_id,'assetId',prior.asset_id,'alreadyExists',true);
 END IF;

 INSERT INTO transcript_core.assets(workspace_id,provenance_class,storage_bucket,storage_path,
  content_hash,mime_type,byte_size)
 VALUES(workspace,'written_export',obj.bucket_id,obj.name,p_pdf_sha256,'application/pdf',p_pdf_byte_size)
 ON CONFLICT(workspace_id,storage_bucket,storage_path) DO NOTHING;
 SELECT a.id INTO asset_id FROM transcript_core.assets a
 WHERE a.workspace_id=workspace AND a.storage_bucket=obj.bucket_id AND a.storage_path=obj.name
  AND a.provenance_class='written_export' AND a.content_hash=p_pdf_sha256
  AND a.mime_type='application/pdf' AND a.byte_size=p_pdf_byte_size FOR SHARE;
 IF asset_id IS NULL THEN RAISE EXCEPTION 'existing Storage asset conflicts with written PDF' USING ERRCODE='23505'; END IF;
 INSERT INTO transcript_core.written_delivery_packages_v1(
  operation_request_id,workspace_id,production_id,manuscript_revision_id,source_revision_sha256,
  unit_snapshot_sha256,asset_id,artifact_sha256,byte_size,object_id,object_version,
  export_receipt,export_receipt_sha256,readback_sha256)
 VALUES(p_request_id,workspace,p_production,p_revision,p_source_revision_sha256,units_sha,
  asset_id,p_pdf_sha256,p_pdf_byte_size,p_object,p_object_version,p_export_receipt,
  receipt_sha,p_readback_sha256)
 RETURNING package_id INTO v_package_id;
 INSERT INTO transcript_core.written_delivery_package_artifacts_v1(
  package_id,asset_id,artifact_role,artifact_sha256,byte_size,export_receipt_sha256,readback_sha256)
 VALUES(v_package_id,asset_id,'written_pdf',p_pdf_sha256,p_pdf_byte_size,receipt_sha,p_readback_sha256);
 RETURN jsonb_build_object('contractVersion','transcript_core_written_delivery_v1',
  'packageId',v_package_id,'assetId',asset_id,'exportReceiptSha256',receipt_sha,'alreadyExists',false);
END
$written_complete$;

CREATE FUNCTION transcript_core_callback_v1.private_complete_verified_written_export_v1(
 p_production uuid,p_revision uuid,p_object uuid,p_object_version text,
 p_source_revision_sha256 text,p_unit_snapshot_sha256 text,
 p_pdf_sha256 text,p_pdf_byte_size bigint,p_readback_sha256 text,
 p_export_receipt jsonb,p_request_id uuid
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path TO pg_catalog AS $private_written$
BEGIN
 IF session_user<>'transcript_core_private_callback_runtime_v1' THEN
  RAISE EXCEPTION 'dedicated private callback runtime required' USING ERRCODE='42501'; END IF;
 RETURN transcript_core.complete_verified_written_export_v1(
  p_production,p_revision,p_object,p_object_version,p_source_revision_sha256,
  p_unit_snapshot_sha256,p_pdf_sha256,p_pdf_byte_size,p_readback_sha256,
  p_export_receipt,p_request_id);
END
$private_written$;
REVOKE ALL ON FUNCTION transcript_core_callback_v1.private_complete_verified_written_export_v1(
 uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb,uuid)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1;
GRANT EXECUTE ON FUNCTION transcript_core_callback_v1.private_complete_verified_written_export_v1(
 uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb,uuid)
 TO transcript_core_private_callback_executor_v1;

-- One shared package-source view keeps downstream Radio consumers independent
-- of the audio package table for written PDF realizations.
CREATE VIEW titus.radio_verified_artifact_packages_v1 AS
 SELECT b.delivery_package_id AS package_id,b.asset_id,b.artifact_role,
  b.artifact_sha256,b.byte_size,b.source_master_sha256,b.export_receipt_sha256
 FROM transcript_core.delivery_package_artifacts b
 UNION ALL
 SELECT b.package_id,b.asset_id,b.artifact_role,b.artifact_sha256,b.byte_size,
  NULL::text AS source_master_sha256,b.export_receipt_sha256
 FROM transcript_core.written_delivery_package_artifacts_v1 b;
REVOKE ALL ON titus.radio_verified_artifact_packages_v1 FROM PUBLIC,anon,authenticated,service_role;

ALTER TABLE titus.radio_verified_artifact_admissions_v1
 ALTER COLUMN source_master_sha256 DROP NOT NULL,
 ADD COLUMN source_revision_sha256 text,
 ADD CONSTRAINT radio_written_revision_hash_shape_v1 CHECK (
  (artifact_role='listening_mp3' AND source_master_sha256 IS NOT NULL AND source_revision_sha256 IS NULL)
  OR (artifact_role='written_pdf' AND source_master_sha256 IS NULL
      AND source_revision_sha256~'^[0-9a-f]{64}$')
 ),
 ADD CONSTRAINT radio_written_package_fk_v1 FOREIGN KEY(written_delivery_package_id)
  REFERENCES transcript_core.written_delivery_packages_v1(package_id) ON DELETE RESTRICT;


-- Radio consumes the native PDF package only after the trusted callback
-- confirms its independent institutional Work/Expression/Manifestation map.
CREATE FUNCTION transcript_core_callback_v1.private_admit_radio_written_pdf_v1(
 p_ledger uuid,p_production uuid,p_revision uuid,
 p_work uuid,p_expression uuid,p_manifestation uuid,p_request_id uuid,
 p_object uuid,p_object_version text,p_source_revision_sha256 text,
 p_unit_snapshot_sha256 text,p_pdf_sha256 text,p_pdf_byte_size bigint,
 p_readback_sha256 text,p_export_receipt jsonb
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path TO pg_catalog AS $radio_written_callback$
DECLARE binding titus.radio_transcript_source_bindings_v1%ROWTYPE;
 native_receipt jsonb; package_id uuid; asset_id uuid; receipt_sha text;
 package transcript_core.written_delivery_packages_v1%ROWTYPE;
 admission titus.radio_verified_artifact_admissions_v1%ROWTYPE; verify_receipt jsonb;
BEGIN
 IF session_user<>'transcript_core_private_callback_runtime_v1' THEN
  RAISE EXCEPTION 'dedicated private callback runtime required' USING ERRCODE='42501'; END IF;
 IF p_ledger IS NULL OR p_production IS NULL OR p_revision IS NULL
  OR p_work IS NULL OR p_expression IS NULL OR p_manifestation IS NULL
  OR p_request_id IS NULL OR p_object IS NULL
  OR p_source_revision_sha256 !~ '^[0-9a-f]{64}$'
  OR p_unit_snapshot_sha256 !~ '^[0-9a-f]{64}$'
  OR p_pdf_sha256 !~ '^[0-9a-f]{64}$'
  OR p_readback_sha256 IS DISTINCT FROM p_pdf_sha256
 THEN RAISE EXCEPTION 'exact written Edition export admission required' USING ERRCODE='22023'; END IF;

 SELECT * INTO binding FROM titus.radio_transcript_source_bindings_v1 b
 WHERE b.ledger_id=p_ledger AND b.production_id=p_production
  AND b.manuscript_revision_id=p_revision AND b.work_id=p_work
  AND b.expression_id=p_expression AND b.manifestation_id=p_manifestation
 FOR SHARE;
 IF binding.binding_id IS NULL THEN
  RAISE EXCEPTION 'current institutional WEM source binding required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM wnph.historical_works w
 JOIN wnph.expressions e ON e.id=p_expression AND e.work_id=w.id
 JOIN wnph.expression_manifestations em ON em.expression_id=e.id AND em.manifestation_id=p_manifestation
 JOIN wnph.manifestations m ON m.id=p_manifestation AND m.status='established'
 WHERE w.id=p_work FOR SHARE OF w,e,em,m;
 IF NOT FOUND THEN RAISE EXCEPTION 'exact canonical WEM correspondence required' USING ERRCODE='42501'; END IF;

 native_receipt:=transcript_core_callback_v1.private_complete_verified_written_export_v1(
  p_production,p_revision,p_object,p_object_version,p_source_revision_sha256,
  p_unit_snapshot_sha256,p_pdf_sha256,p_pdf_byte_size,p_readback_sha256,
  p_export_receipt,p_request_id);
 package_id:=(native_receipt->>'packageId')::uuid;
 asset_id:=(native_receipt->>'assetId')::uuid;
 IF package_id IS NULL OR asset_id IS NULL THEN
  RAISE EXCEPTION 'native Transcript Core written package missing' USING ERRCODE='23514'; END IF;
 SELECT * INTO STRICT package FROM transcript_core.written_delivery_packages_v1 p
 WHERE p.package_id=package_id AND p.production_id=p_production
  AND p.manuscript_revision_id=p_revision AND p.asset_id=asset_id
  AND p.source_revision_sha256=p_source_revision_sha256
  AND p.unit_snapshot_sha256=p_unit_snapshot_sha256
  AND p.artifact_sha256=p_pdf_sha256 AND p.readback_sha256=p_pdf_sha256
  AND p.export_receipt_sha256=native_receipt->>'exportReceiptSha256'
 FOR SHARE;
 PERFORM 1 FROM transcript_core.written_delivery_package_artifacts_v1 a
 JOIN transcript_core.assets x ON x.id=a.asset_id
 WHERE a.package_id=package_id AND a.asset_id=asset_id
  AND a.artifact_role='written_pdf' AND a.artifact_sha256=p_pdf_sha256
  AND a.readback_sha256=p_pdf_sha256 AND a.byte_size=p_pdf_byte_size
  AND x.workspace_id=package.workspace_id AND x.provenance_class='written_export'
  AND x.storage_bucket='transcript-core-generated-renders'
  AND x.content_hash=p_pdf_sha256 AND x.mime_type='application/pdf'
  AND x.byte_size=p_pdf_byte_size
 FOR SHARE OF a,x;
 IF NOT FOUND THEN RAISE EXCEPTION 'native written PDF asset correspondence required' USING ERRCODE='23514'; END IF;

 receipt_sha:=encode(sha256(convert_to(native_receipt::text,'UTF8')),'hex');
 verify_receipt:=jsonb_build_object('contractVersion','titus_radio_written_artifact_verified_v1',
  'sourceBindingId',binding.binding_id,'writtenPackageId',package_id,'assetId',asset_id,
  'workId',p_work,'expressionId',p_expression,'manifestationId',p_manifestation,
  'sourceRevisionSha256',p_source_revision_sha256,'unitSnapshotSha256',p_unit_snapshot_sha256,
  'artifactSha256',p_pdf_sha256,'byteSize',p_pdf_byte_size,'readbackSha256',p_readback_sha256,
  'exportReceiptSha256',package.export_receipt_sha256,'nativeReceiptSha256',receipt_sha,
  'publication_approved',false);
 SELECT * INTO admission FROM titus.radio_verified_artifact_admissions_v1 a
 WHERE a.admission_key='radio-written-request:'||p_request_id::text;
 IF admission.admission_id IS NOT NULL THEN
  IF admission.work_id IS DISTINCT FROM p_work
   OR admission.expression_id IS DISTINCT FROM p_expression
   OR admission.manifestation_id IS DISTINCT FROM p_manifestation
   OR admission.written_delivery_package_id IS DISTINCT FROM package_id
   OR admission.asset_id IS DISTINCT FROM asset_id
   OR admission.artifact_sha256 IS DISTINCT FROM p_pdf_sha256
   OR admission.source_revision_sha256 IS DISTINCT FROM p_source_revision_sha256
   OR admission.export_receipt_sha256 IS DISTINCT FROM package.export_receipt_sha256
   OR admission.readback_sha256 IS DISTINCT FROM p_readback_sha256
   OR admission.verification_receipt_sha256 IS DISTINCT FROM encode(sha256(convert_to(verify_receipt::text,'UTF8')),'hex')
  THEN RAISE EXCEPTION 'conflicting written artifact replay' USING ERRCODE='23505'; END IF;
  RETURN jsonb_build_object('contractVersion','titus_radio_verified_artifact_admission_v1',
   'admissionId',admission.admission_id,'alreadyExists',true,'publication_approved',false);
 END IF;
 INSERT INTO titus.radio_verified_artifact_admissions_v1(
  admission_key,work_id,expression_id,manifestation_id,delivery_package_id,
  written_delivery_package_id,asset_id,artifact_role,artifact_sha256,byte_size,
  source_master_sha256,source_revision_sha256,export_receipt_sha256,readback_sha256,
  verification_receipt_sha256,verified_at,source_job_id,source_job_attempt,
  source_worker_id,source_assignment_revision,completion_receipt_sha256)
 VALUES('radio-written-request:'||p_request_id::text,p_work,p_expression,p_manifestation,
  NULL,package_id,asset_id,'written_pdf',p_pdf_sha256,p_pdf_byte_size,NULL,
  p_source_revision_sha256,package.export_receipt_sha256,p_readback_sha256,
  encode(sha256(convert_to(verify_receipt::text,'UTF8')),'hex'),clock_timestamp(),
  NULL,NULL,NULL,NULL,NULL)
 RETURNING * INTO admission;
 RETURN jsonb_build_object('contractVersion','titus_radio_verified_artifact_admission_v1',
  'admissionId',admission.admission_id,'alreadyExists',false,'publication_approved',false);
END
$radio_written_callback$;
REVOKE ALL ON FUNCTION transcript_core_callback_v1.private_admit_radio_written_pdf_v1(
 uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1;
GRANT EXECUTE ON FUNCTION transcript_core_callback_v1.private_admit_radio_written_pdf_v1(
 uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb)
 TO transcript_core_private_callback_executor_v1;

  OR (claims->>'exp')::bigint<=extract(epoch FROM statement_timestamp()) THEN RETURN false; END IF;
 sid:=(claims->>'session_id')::uuid;
 w:=split_part(p_name,'/',1)::uuid; p:=split_part(p_name,'/',2)::uuid;
 RETURN EXISTS(
  SELECT 1 FROM auth.users u JOIN auth.sessions s ON s.user_id=u.id
  JOIN transcript_core.workspace_memberships wm ON wm.user_id=u.id
  JOIN transcript_core.productions pr ON pr.id=p AND pr.workspace_id=wm.workspace_id
  JOIN transcript_core.production_sources ps ON ps.production_id=pr.id
  JOIN transcript_core.manuscript_revisions mr ON mr.id=ps.manuscript_revision_id
  JOIN transcript_core.manuscript_documents md ON md.id=mr.manuscript_document_id
  JOIN transcript_core.assets source ON source.id=mr.source_asset_id
  JOIN storage.buckets b ON b.id=p_bucket AND b.public IS FALSE
  WHERE u.id=uid AND u.deleted_at IS NULL AND u.email_confirmed_at IS NOT NULL
   AND (u.banned_until IS NULL OR u.banned_until<=statement_timestamp())
   AND s.id=sid AND (s.not_after IS NULL OR s.not_after>statement_timestamp())
   AND wm.workspace_id=w AND wm.role IN ('owner','editor') AND pr.status<>'archived'
   AND ps.script_revision_id IS NULL AND md.workspace_id=w
   AND source.workspace_id=w AND source.provenance_class='manuscript_source'
   AND source.storage_bucket='transcript-core-script-sources'
 );
END
$written_upload$;
REVOKE ALL ON FUNCTION transcript_core.written_render_storage_authorized_self_v1(text,text)
 FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION transcript_core.written_render_storage_authorized_self_v1(text,text)
 TO authenticated;

CREATE POLICY transcript_core_written_render_insert_v1 ON storage.objects
 FOR INSERT TO authenticated WITH CHECK (
  transcript_core.written_render_storage_authorized_self_v1(bucket_id,name));
CREATE POLICY transcript_core_written_render_read_guard_v1 ON storage.objects
 AS RESTRICTIVE FOR SELECT TO authenticated USING (
  bucket_id IS DISTINCT FROM 'transcript-core-generated-renders'
  OR split_part(name,'/',3) IS DISTINCT FROM 'written'
  OR transcript_core.written_render_storage_authorized_self_v1(bucket_id,name));
CREATE POLICY transcript_core_written_render_update_guard_v1 ON storage.objects
 AS RESTRICTIVE FOR UPDATE TO authenticated USING (
  bucket_id IS DISTINCT FROM 'transcript-core-generated-renders'
  OR split_part(name,'/',3) IS DISTINCT FROM 'written')
 WITH CHECK (
  bucket_id IS DISTINCT FROM 'transcript-core-generated-renders'
  OR split_part(name,'/',3) IS DISTINCT FROM 'written');
CREATE POLICY transcript_core_written_render_delete_guard_v1 ON storage.objects
 AS RESTRICTIVE FOR DELETE TO authenticated USING (
  bucket_id IS DISTINCT FROM 'transcript-core-generated-renders'
  OR split_part(name,'/',3) IS DISTINCT FROM 'written');

CREATE TABLE transcript_core.written_delivery_packages_v1 (
 package_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 operation_request_id uuid NOT NULL,
 workspace_id uuid NOT NULL REFERENCES transcript_core.workspaces(id) ON DELETE RESTRICT,
 production_id uuid NOT NULL REFERENCES transcript_core.productions(id) ON DELETE RESTRICT,
 manuscript_revision_id uuid NOT NULL REFERENCES transcript_core.manuscript_revisions(id) ON DELETE RESTRICT,
 source_revision_sha256 text NOT NULL CHECK(source_revision_sha256~'^[0-9a-f]{64}$'),
 unit_snapshot_sha256 text NOT NULL CHECK(unit_snapshot_sha256~'^[0-9a-f]{64}$'),
 asset_id uuid NOT NULL REFERENCES transcript_core.assets(id) ON DELETE RESTRICT,
 artifact_sha256 text NOT NULL CHECK(artifact_sha256~'^[0-9a-f]{64}$'),
 byte_size bigint NOT NULL CHECK(byte_size BETWEEN 1 AND 536870912),
 object_id uuid NOT NULL,
 object_version text NOT NULL CHECK(length(object_version) BETWEEN 1 AND 200),
 export_receipt jsonb NOT NULL CHECK(jsonb_typeof(export_receipt)='object'),
 export_receipt_sha256 text NOT NULL CHECK(export_receipt_sha256~'^[0-9a-f]{64}$'),
 readback_sha256 text NOT NULL CHECK(readback_sha256~'^[0-9a-f]{64}$'),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 CHECK(artifact_sha256=readback_sha256),
 UNIQUE(production_id,manuscript_revision_id,artifact_sha256),
 UNIQUE(production_id,manuscript_revision_id,operation_request_id)
);
CREATE TABLE transcript_core.written_delivery_package_artifacts_v1 (
 package_id uuid NOT NULL REFERENCES transcript_core.written_delivery_packages_v1(package_id) ON DELETE RESTRICT,
 asset_id uuid NOT NULL REFERENCES transcript_core.assets(id) ON DELETE RESTRICT,
 artifact_role text NOT NULL CHECK(artifact_role='written_pdf'),
 artifact_sha256 text NOT NULL CHECK(artifact_sha256~'^[0-9a-f]{64}$'),
 byte_size bigint NOT NULL CHECK(byte_size BETWEEN 1 AND 536870912),
 export_receipt_sha256 text NOT NULL CHECK(export_receipt_sha256~'^[0-9a-f]{64}$'),
 readback_sha256 text NOT NULL CHECK(readback_sha256~'^[0-9a-f]{64}$'),
 PRIMARY KEY(package_id,artifact_role),
 UNIQUE(asset_id),
 CHECK(artifact_sha256=readback_sha256)
);
ALTER TABLE transcript_core.written_delivery_packages_v1 ENABLE ROW LEVEL SECURITY;
ALTER TABLE transcript_core.written_delivery_package_artifacts_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON transcript_core.written_delivery_packages_v1,
 transcript_core.written_delivery_package_artifacts_v1 FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION transcript_core.reject_written_delivery_mutation_v1()
RETURNS trigger LANGUAGE plpgsql SET search_path TO pg_catalog AS $written_immutable$
BEGIN
 RAISE EXCEPTION 'native written export receipts are immutable' USING ERRCODE='55000';
END
$written_immutable$;
CREATE TRIGGER written_delivery_package_immutable_v1
 BEFORE UPDATE OR DELETE ON transcript_core.written_delivery_packages_v1
 FOR EACH ROW EXECUTE FUNCTION transcript_core.reject_written_delivery_mutation_v1();
CREATE TRIGGER written_delivery_artifact_immutable_v1
 BEFORE UPDATE OR DELETE ON transcript_core.written_delivery_package_artifacts_v1
 FOR EACH ROW EXECUTE FUNCTION transcript_core.reject_written_delivery_mutation_v1();
REVOKE ALL ON FUNCTION transcript_core.reject_written_delivery_mutation_v1()
 FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION transcript_core.complete_verified_written_export_v1(
 p_production uuid,p_revision uuid,p_object uuid,p_object_version text,
 p_source_revision_sha256 text,p_unit_snapshot_sha256 text,
 p_pdf_sha256 text,p_pdf_byte_size bigint,p_readback_sha256 text,
 p_export_receipt jsonb,p_request_id uuid
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER
SET search_path TO pg_catalog AS $written_complete$
DECLARE uid uuid; claims jsonb; sid uuid; exp_epoch bigint; workspace uuid;
 source_asset transcript_core.assets%ROWTYPE; revision transcript_core.manuscript_revisions%ROWTYPE;
 obj storage.objects%ROWTYPE; asset_id uuid; units_sha text; receipt_sha text; v_package_id uuid;
 prior transcript_core.written_delivery_packages_v1%ROWTYPE; package_id uuid;
BEGIN
 IF p_production IS NULL OR p_revision IS NULL OR p_object IS NULL
  OR p_request_id IS NULL OR p_source_revision_sha256 !~ '^[0-9a-f]{64}$'
  OR p_unit_snapshot_sha256 !~ '^[0-9a-f]{64}$'
  OR p_pdf_sha256 !~ '^[0-9a-f]{64}$' OR p_readback_sha256 IS DISTINCT FROM p_pdf_sha256
  OR p_pdf_byte_size IS NULL OR p_pdf_byte_size NOT BETWEEN 1 AND 536870912
  OR jsonb_typeof(p_export_receipt) IS DISTINCT FROM 'object'
  OR p_export_receipt->'publication_approved' IS DISTINCT FROM 'false'::jsonb
 THEN RAISE EXCEPTION 'exact private written export evidence required' USING ERRCODE='22023'; END IF;

 uid:=auth.uid(); claims:=auth.jwt();
 IF uid IS NULL OR claims->>'role' IS DISTINCT FROM 'authenticated'
  OR coalesce(claims->>'is_anonymous','true')<>'false'
  OR coalesce(claims->>'session_id','') !~ '^[a-f0-9-]{36}$'
  OR coalesce(claims->>'exp','') !~ '^[0-9]{1,12}$'
 THEN RAISE EXCEPTION 'current signed manuscript session required' USING ERRCODE='42501'; END IF;
 sid:=(claims->>'session_id')::uuid; exp_epoch:=(claims->>'exp')::bigint;
 IF exp_epoch<=extract(epoch FROM clock_timestamp()) THEN
  RAISE EXCEPTION 'current signed manuscript session required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM auth.users u JOIN auth.sessions s ON s.user_id=u.id
 WHERE u.id=uid AND s.id=sid AND u.deleted_at IS NULL
  AND u.email_confirmed_at IS NOT NULL
  AND (u.banned_until IS NULL OR u.banned_until<=clock_timestamp())
  AND (s.not_after IS NULL OR s.not_after>clock_timestamp()) FOR SHARE OF u,s;
 IF NOT FOUND THEN RAISE EXCEPTION 'current signed manuscript session required' USING ERRCODE='42501'; END IF;

 SELECT p.workspace_id INTO workspace FROM transcript_core.productions p
 WHERE p.id=p_production AND p.status<>'archived' FOR UPDATE;
 IF workspace IS NULL THEN RAISE EXCEPTION 'current manuscript production required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM transcript_core.workspace_memberships m
 WHERE m.workspace_id=workspace AND m.user_id=uid AND m.role IN ('owner','editor') FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'current manuscript editor required' USING ERRCODE='42501'; END IF;
 SELECT mr.* INTO revision FROM transcript_core.manuscript_revisions mr
 JOIN transcript_core.production_sources ps ON ps.production_id=p_production
  AND ps.manuscript_revision_id=mr.id AND ps.script_revision_id IS NULL
 JOIN transcript_core.manuscript_documents md ON md.id=mr.manuscript_document_id
 WHERE mr.id=p_revision AND md.workspace_id=workspace
  AND mr.content_hash=p_source_revision_sha256 FOR SHARE OF mr,ps,md;
 IF revision.id IS NULL THEN RAISE EXCEPTION 'selected native manuscript revision changed' USING ERRCODE='23514'; END IF;
 SELECT a.* INTO source_asset FROM transcript_core.assets a
 WHERE a.id=revision.source_asset_id AND a.workspace_id=workspace
  AND a.provenance_class='manuscript_source'
  AND a.storage_bucket='transcript-core-script-sources' FOR SHARE;
 IF source_asset.id IS NULL THEN RAISE EXCEPTION 'native manuscript source asset unavailable' USING ERRCODE='23514'; END IF;

 SELECT encode(sha256(convert_to(coalesce(jsonb_agg(jsonb_build_object(
   'sequence',n.sequence,'kind',n.unit_kind,'chapterKey',n.chapter_key,
   'chapterTitle',n.chapter_title,'povKey',n.pov_key,'povDisplayName',n.pov_display_name,
   'text',n.text,'sourceAnchor',n.source_anchor) ORDER BY n.sequence)::text,'[]'),'UTF8')),'hex')
 INTO units_sha FROM transcript_core.narration_units n
 WHERE n.manuscript_revision_id=p_revision;
 IF units_sha IS DISTINCT FROM p_unit_snapshot_sha256 THEN
  RAISE EXCEPTION 'native written export does not match ordered manuscript units' USING ERRCODE='23514'; END IF;
 obj:=transcript_core.require_verified_written_object_v1(workspace,p_object,p_object_version,p_pdf_byte_size);
 receipt_sha:=encode(sha256(convert_to(p_export_receipt::text,'UTF8')),'hex');
 IF p_export_receipt->>'productionId' IS DISTINCT FROM p_production::text
  OR p_export_receipt->>'manuscriptRevisionId' IS DISTINCT FROM p_revision::text
  OR p_export_receipt->>'sourceRevisionSha256' IS DISTINCT FROM p_source_revision_sha256
  OR p_export_receipt->>'unitSnapshotSha256' IS DISTINCT FROM units_sha
  OR p_export_receipt->>'pdfSha256' IS DISTINCT FROM p_pdf_sha256
  OR p_export_receipt->>'byteSize' IS DISTINCT FROM p_pdf_byte_size::text
  OR p_export_receipt->>'objectId' IS DISTINCT FROM p_object::text
  OR p_export_receipt->>'objectVersion' IS DISTINCT FROM p_object_version
 THEN RAISE EXCEPTION 'written export receipt identity mismatch' USING ERRCODE='23514'; END IF;
 SELECT * INTO prior FROM transcript_core.written_delivery_packages_v1
 WHERE production_id=p_production AND manuscript_revision_id=p_revision
  AND operation_request_id=p_request_id;
 IF prior.package_id IS NOT NULL THEN
  IF prior.artifact_sha256 IS DISTINCT FROM p_pdf_sha256
   OR prior.source_revision_sha256 IS DISTINCT FROM p_source_revision_sha256
   OR prior.unit_snapshot_sha256 IS DISTINCT FROM units_sha
   OR prior.asset_id IS DISTINCT FROM (
    SELECT a.id FROM transcript_core.assets a
    WHERE a.workspace_id=workspace AND a.storage_bucket=obj.bucket_id AND a.storage_path=obj.name)
   OR prior.export_receipt_sha256 IS DISTINCT FROM receipt_sha
   OR prior.object_id IS DISTINCT FROM p_object OR prior.object_version IS DISTINCT FROM p_object_version
  THEN RAISE EXCEPTION 'conflicting written export replay' USING ERRCODE='23505'; END IF;
  RETURN jsonb_build_object('contractVersion','transcript_core_written_delivery_v1',
   'packageId',prior.package_id,'assetId',prior.asset_id,'alreadyExists',true);
 END IF;

 INSERT INTO transcript_core.assets(workspace_id,provenance_class,storage_bucket,storage_path,
  content_hash,mime_type,byte_size)
 VALUES(workspace,'written_export',obj.bucket_id,obj.name,p_pdf_sha256,'application/pdf',p_pdf_byte_size)
 ON CONFLICT(workspace_id,storage_bucket,storage_path) DO NOTHING;
 SELECT a.id INTO asset_id FROM transcript_core.assets a
 WHERE a.workspace_id=workspace AND a.storage_bucket=obj.bucket_id AND a.storage_path=obj.name
  AND a.provenance_class='written_export' AND a.content_hash=p_pdf_sha256
  AND a.mime_type='application/pdf' AND a.byte_size=p_pdf_byte_size FOR SHARE;
 IF asset_id IS NULL THEN RAISE EXCEPTION 'existing Storage asset conflicts with written PDF' USING ERRCODE='23505'; END IF;
 INSERT INTO transcript_core.written_delivery_packages_v1(
  operation_request_id,workspace_id,production_id,manuscript_revision_id,source_revision_sha256,
  unit_snapshot_sha256,asset_id,artifact_sha256,byte_size,object_id,object_version,
  export_receipt,export_receipt_sha256,readback_sha256)
 VALUES(p_request_id,workspace,p_production,p_revision,p_source_revision_sha256,units_sha,
  asset_id,p_pdf_sha256,p_pdf_byte_size,p_object,p_object_version,p_export_receipt,
  receipt_sha,p_readback_sha256)
 RETURNING package_id INTO v_package_id;
 INSERT INTO transcript_core.written_delivery_package_artifacts_v1(
  package_id,asset_id,artifact_role,artifact_sha256,byte_size,export_receipt_sha256,readback_sha256)
 VALUES(v_package_id,asset_id,'written_pdf',p_pdf_sha256,p_pdf_byte_size,receipt_sha,p_readback_sha256);
 RETURN jsonb_build_object('contractVersion','transcript_core_written_delivery_v1',
  'packageId',v_package_id,'assetId',asset_id,'exportReceiptSha256',receipt_sha,'alreadyExists',false);
END
$written_complete$;

CREATE FUNCTION transcript_core_callback_v1.private_complete_verified_written_export_v1(
 p_production uuid,p_revision uuid,p_object uuid,p_object_version text,
 p_source_revision_sha256 text,p_unit_snapshot_sha256 text,
 p_pdf_sha256 text,p_pdf_byte_size bigint,p_readback_sha256 text,
 p_export_receipt jsonb,p_request_id uuid
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path TO pg_catalog AS $private_written$
BEGIN
 IF session_user<>'transcript_core_private_callback_runtime_v1' THEN
  RAISE EXCEPTION 'dedicated private callback runtime required' USING ERRCODE='42501'; END IF;
 RETURN transcript_core.complete_verified_written_export_v1(
  p_production,p_revision,p_object,p_object_version,p_source_revision_sha256,
  p_unit_snapshot_sha256,p_pdf_sha256,p_pdf_byte_size,p_readback_sha256,
  p_export_receipt,p_request_id);
END
$private_written$;
REVOKE ALL ON FUNCTION transcript_core_callback_v1.private_complete_verified_written_export_v1(
 uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb,uuid)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1;
GRANT EXECUTE ON FUNCTION transcript_core_callback_v1.private_complete_verified_written_export_v1(
 uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb,uuid)
 TO transcript_core_private_callback_executor_v1;

-- One shared package-source view keeps downstream Radio consumers independent
-- of the audio package table for written PDF realizations.
CREATE VIEW titus.radio_verified_artifact_packages_v1 AS
 SELECT b.delivery_package_id AS package_id,b.asset_id,b.artifact_role,
  b.artifact_sha256,b.byte_size,b.source_master_sha256,b.export_receipt_sha256
 FROM transcript_core.delivery_package_artifacts b
 UNION ALL
 SELECT b.package_id,b.asset_id,b.artifact_role,b.artifact_sha256,b.byte_size,
  NULL::text AS source_master_sha256,b.export_receipt_sha256
 FROM transcript_core.written_delivery_package_artifacts_v1 b;
REVOKE ALL ON titus.radio_verified_artifact_packages_v1 FROM PUBLIC,anon,authenticated,service_role;

ALTER TABLE titus.radio_verified_artifact_admissions_v1
 ALTER COLUMN source_master_sha256 DROP NOT NULL,
 ADD COLUMN source_revision_sha256 text,
 ADD CONSTRAINT radio_written_revision_hash_shape_v1 CHECK (
  (artifact_role='listening_mp3' AND source_master_sha256 IS NOT NULL AND source_revision_sha256 IS NULL)
  OR (artifact_role='written_pdf' AND source_master_sha256 IS NULL
      AND source_revision_sha256~'^[0-9a-f]{64}$')
 ),
 ADD CONSTRAINT radio_written_package_fk_v1 FOREIGN KEY(written_delivery_package_id)
  REFERENCES transcript_core.written_delivery_packages_v1(package_id) ON DELETE RESTRICT;


-- Radio consumes the native PDF package only after the trusted callback
-- confirms its independent institutional Work/Expression/Manifestation map.
CREATE FUNCTION transcript_core_callback_v1.private_admit_radio_written_pdf_v1(
 p_ledger uuid,p_production uuid,p_revision uuid,
 p_work uuid,p_expression uuid,p_manifestation uuid,p_request_id uuid,
 p_object uuid,p_object_version text,p_source_revision_sha256 text,
 p_unit_snapshot_sha256 text,p_pdf_sha256 text,p_pdf_byte_size bigint,
 p_readback_sha256 text,p_export_receipt jsonb
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path TO pg_catalog AS $radio_written_callback$
DECLARE binding titus.radio_transcript_source_bindings_v1%ROWTYPE;
 native_receipt jsonb; package_id uuid; asset_id uuid; receipt_sha text;
 package transcript_core.written_delivery_packages_v1%ROWTYPE;
 admission titus.radio_verified_artifact_admissions_v1%ROWTYPE; verify_receipt jsonb;
BEGIN
 IF session_user<>'transcript_core_private_callback_runtime_v1' THEN
  RAISE EXCEPTION 'dedicated private callback runtime required' USING ERRCODE='42501'; END IF;
 IF p_ledger IS NULL OR p_production IS NULL OR p_revision IS NULL
  OR p_work IS NULL OR p_expression IS NULL OR p_manifestation IS NULL
  OR p_request_id IS NULL OR p_object IS NULL
  OR p_source_revision_sha256 !~ '^[0-9a-f]{64}$'
  OR p_unit_snapshot_sha256 !~ '^[0-9a-f]{64}$'
  OR p_pdf_sha256 !~ '^[0-9a-f]{64}$'
  OR p_readback_sha256 IS DISTINCT FROM p_pdf_sha256
 THEN RAISE EXCEPTION 'exact written Edition export admission required' USING ERRCODE='22023'; END IF;

 SELECT * INTO binding FROM titus.radio_transcript_source_bindings_v1 b
 WHERE b.ledger_id=p_ledger AND b.production_id=p_production
  AND b.manuscript_revision_id=p_revision AND b.work_id=p_work
  AND b.expression_id=p_expression AND b.manifestation_id=p_manifestation
 FOR SHARE;
 IF binding.binding_id IS NULL THEN
  RAISE EXCEPTION 'current institutional WEM source binding required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM wnph.historical_works w
 JOIN wnph.expressions e ON e.id=p_expression AND e.work_id=w.id
 JOIN wnph.expression_manifestations em ON em.expression_id=e.id AND em.manifestation_id=p_manifestation
 JOIN wnph.manifestations m ON m.id=p_manifestation AND m.status='established'
 WHERE w.id=p_work FOR SHARE OF w,e,em,m;
 IF NOT FOUND THEN RAISE EXCEPTION 'exact canonical WEM correspondence required' USING ERRCODE='42501'; END IF;

 native_receipt:=transcript_core_callback_v1.private_complete_verified_written_export_v1(
  p_production,p_revision,p_object,p_object_version,p_source_revision_sha256,
  p_unit_snapshot_sha256,p_pdf_sha256,p_pdf_byte_size,p_readback_sha256,
  p_export_receipt,p_request_id);
 package_id:=(native_receipt->>'packageId')::uuid;
 asset_id:=(native_receipt->>'assetId')::uuid;
 IF package_id IS NULL OR asset_id IS NULL THEN
  RAISE EXCEPTION 'native Transcript Core written package missing' USING ERRCODE='23514'; END IF;
 SELECT * INTO STRICT package FROM transcript_core.written_delivery_packages_v1 p
 WHERE p.package_id=package_id AND p.production_id=p_production
  AND p.manuscript_revision_id=p_revision AND p.asset_id=asset_id
  AND p.source_revision_sha256=p_source_revision_sha256
  AND p.unit_snapshot_sha256=p_unit_snapshot_sha256
  AND p.artifact_sha256=p_pdf_sha256 AND p.readback_sha256=p_pdf_sha256
  AND p.export_receipt_sha256=native_receipt->>'exportReceiptSha256'
 FOR SHARE;
 PERFORM 1 FROM transcript_core.written_delivery_package_artifacts_v1 a
 JOIN transcript_core.assets x ON x.id=a.asset_id
 WHERE a.package_id=package_id AND a.asset_id=asset_id
  AND a.artifact_role='written_pdf' AND a.artifact_sha256=p_pdf_sha256
  AND a.readback_sha256=p_pdf_sha256 AND a.byte_size=p_pdf_byte_size
  AND x.workspace_id=package.workspace_id AND x.provenance_class='written_export'
  AND x.storage_bucket='transcript-core-generated-renders'
  AND x.content_hash=p_pdf_sha256 AND x.mime_type='application/pdf'
  AND x.byte_size=p_pdf_byte_size
 FOR SHARE OF a,x;
 IF NOT FOUND THEN RAISE EXCEPTION 'native written PDF asset correspondence required' USING ERRCODE='23514'; END IF;

 receipt_sha:=encode(sha256(convert_to(native_receipt::text,'UTF8')),'hex');
 verify_receipt:=jsonb_build_object('contractVersion','titus_radio_written_artifact_verified_v1',
  'sourceBindingId',binding.binding_id,'writtenPackageId',package_id,'assetId',asset_id,
  'workId',p_work,'expressionId',p_expression,'manifestationId',p_manifestation,
  'sourceRevisionSha256',p_source_revision_sha256,'unitSnapshotSha256',p_unit_snapshot_sha256,
  'artifactSha256',p_pdf_sha256,'byteSize',p_pdf_byte_size,'readbackSha256',p_readback_sha256,
  'exportReceiptSha256',package.export_receipt_sha256,'nativeReceiptSha256',receipt_sha,
  'publication_approved',false);
 SELECT * INTO admission FROM titus.radio_verified_artifact_admissions_v1 a
 WHERE a.admission_key='radio-written-request:'||p_request_id::text;
 IF admission.admission_id IS NOT NULL THEN
  IF admission.work_id IS DISTINCT FROM p_work
   OR admission.expression_id IS DISTINCT FROM p_expression
   OR admission.manifestation_id IS DISTINCT FROM p_manifestation
   OR admission.written_delivery_package_id IS DISTINCT FROM package_id
   OR admission.asset_id IS DISTINCT FROM asset_id
   OR admission.artifact_sha256 IS DISTINCT FROM p_pdf_sha256
   OR admission.source_revision_sha256 IS DISTINCT FROM p_source_revision_sha256
   OR admission.export_receipt_sha256 IS DISTINCT FROM package.export_receipt_sha256
   OR admission.readback_sha256 IS DISTINCT FROM p_readback_sha256
   OR admission.verification_receipt_sha256 IS DISTINCT FROM encode(sha256(convert_to(verify_receipt::text,'UTF8')),'hex')
  THEN RAISE EXCEPTION 'conflicting written artifact replay' USING ERRCODE='23505'; END IF;
  RETURN jsonb_build_object('contractVersion','titus_radio_verified_artifact_admission_v1',
   'admissionId',admission.admission_id,'alreadyExists',true,'publication_approved',false);
 END IF;
 INSERT INTO titus.radio_verified_artifact_admissions_v1(
  admission_key,work_id,expression_id,manifestation_id,delivery_package_id,
  written_delivery_package_id,asset_id,artifact_role,artifact_sha256,byte_size,
  source_master_sha256,source_revision_sha256,export_receipt_sha256,readback_sha256,
  verification_receipt_sha256,verified_at,source_job_id,source_job_attempt,
  source_worker_id,source_assignment_revision,completion_receipt_sha256)
 VALUES('radio-written-request:'||p_request_id::text,p_work,p_expression,p_manifestation,
  NULL,package_id,asset_id,'written_pdf',p_pdf_sha256,p_pdf_byte_size,NULL,
  p_source_revision_sha256,package.export_receipt_sha256,p_readback_sha256,
  encode(sha256(convert_to(verify_receipt::text,'UTF8')),'hex'),clock_timestamp(),
  NULL,NULL,NULL,NULL,NULL)
 RETURNING * INTO admission;
 RETURN jsonb_build_object('contractVersion','titus_radio_verified_artifact_admission_v1',
  'admissionId',admission.admission_id,'alreadyExists',false,'publication_approved',false);
END
$radio_written_callback$;
REVOKE ALL ON FUNCTION transcript_core_callback_v1.private_admit_radio_written_pdf_v1(
 uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1;
GRANT EXECUTE ON FUNCTION transcript_core_callback_v1.private_admit_radio_written_pdf_v1(
 uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb)
 TO transcript_core_private_callback_executor_v1;

  OR coalesce(claims->>'exp','') !~ '^[0-9]{1,12} in the
-- exact selected production's private written namespace. Staging is not custody.
CREATE FUNCTION transcript_core.written_render_storage_authorized_self_v1(
 p_bucket text,p_name text
) RETURNS boolean LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path TO pg_catalog AS $written_upload$
DECLARE uid uuid; claims jsonb; sid uuid; w uuid; p uuid;
BEGIN
 IF p_bucket IS DISTINCT FROM 'transcript-core-generated-renders' OR p_name IS NULL OR
  p_name !~ '^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}/[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}/written/[0-9a-f]{64}\.pdf (
 package_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 operation_request_id uuid NOT NULL,
 workspace_id uuid NOT NULL REFERENCES transcript_core.workspaces(id) ON DELETE RESTRICT,
 production_id uuid NOT NULL REFERENCES transcript_core.productions(id) ON DELETE RESTRICT,
 manuscript_revision_id uuid NOT NULL REFERENCES transcript_core.manuscript_revisions(id) ON DELETE RESTRICT,
 source_revision_sha256 text NOT NULL CHECK(source_revision_sha256~'^[0-9a-f]{64}$'),
 unit_snapshot_sha256 text NOT NULL CHECK(unit_snapshot_sha256~'^[0-9a-f]{64}$'),
 asset_id uuid NOT NULL REFERENCES transcript_core.assets(id) ON DELETE RESTRICT,
 artifact_sha256 text NOT NULL CHECK(artifact_sha256~'^[0-9a-f]{64}$'),
 byte_size bigint NOT NULL CHECK(byte_size BETWEEN 1 AND 536870912),
 object_id uuid NOT NULL,
 object_version text NOT NULL CHECK(length(object_version) BETWEEN 1 AND 200),
 export_receipt jsonb NOT NULL CHECK(jsonb_typeof(export_receipt)='object'),
 export_receipt_sha256 text NOT NULL CHECK(export_receipt_sha256~'^[0-9a-f]{64}$'),
 readback_sha256 text NOT NULL CHECK(readback_sha256~'^[0-9a-f]{64}$'),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 CHECK(artifact_sha256=readback_sha256),
 UNIQUE(production_id,manuscript_revision_id,artifact_sha256),
 UNIQUE(production_id,manuscript_revision_id,operation_request_id)
);
CREATE TABLE transcript_core.written_delivery_package_artifacts_v1 (
 package_id uuid NOT NULL REFERENCES transcript_core.written_delivery_packages_v1(package_id) ON DELETE RESTRICT,
 asset_id uuid NOT NULL REFERENCES transcript_core.assets(id) ON DELETE RESTRICT,
 artifact_role text NOT NULL CHECK(artifact_role='written_pdf'),
 artifact_sha256 text NOT NULL CHECK(artifact_sha256~'^[0-9a-f]{64}$'),
 byte_size bigint NOT NULL CHECK(byte_size BETWEEN 1 AND 536870912),
 export_receipt_sha256 text NOT NULL CHECK(export_receipt_sha256~'^[0-9a-f]{64}$'),
 readback_sha256 text NOT NULL CHECK(readback_sha256~'^[0-9a-f]{64}$'),
 PRIMARY KEY(package_id,artifact_role),
 UNIQUE(asset_id),
 CHECK(artifact_sha256=readback_sha256)
);
ALTER TABLE transcript_core.written_delivery_packages_v1 ENABLE ROW LEVEL SECURITY;
ALTER TABLE transcript_core.written_delivery_package_artifacts_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON transcript_core.written_delivery_packages_v1,
 transcript_core.written_delivery_package_artifacts_v1 FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION transcript_core.reject_written_delivery_mutation_v1()
RETURNS trigger LANGUAGE plpgsql SET search_path TO pg_catalog AS $written_immutable$
BEGIN
 RAISE EXCEPTION 'native written export receipts are immutable' USING ERRCODE='55000';
END
$written_immutable$;
CREATE TRIGGER written_delivery_package_immutable_v1
 BEFORE UPDATE OR DELETE ON transcript_core.written_delivery_packages_v1
 FOR EACH ROW EXECUTE FUNCTION transcript_core.reject_written_delivery_mutation_v1();
CREATE TRIGGER written_delivery_artifact_immutable_v1
 BEFORE UPDATE OR DELETE ON transcript_core.written_delivery_package_artifacts_v1
 FOR EACH ROW EXECUTE FUNCTION transcript_core.reject_written_delivery_mutation_v1();
REVOKE ALL ON FUNCTION transcript_core.reject_written_delivery_mutation_v1()
 FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION transcript_core.complete_verified_written_export_v1(
 p_production uuid,p_revision uuid,p_object uuid,p_object_version text,
 p_source_revision_sha256 text,p_unit_snapshot_sha256 text,
 p_pdf_sha256 text,p_pdf_byte_size bigint,p_readback_sha256 text,
 p_export_receipt jsonb,p_request_id uuid
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER
SET search_path TO pg_catalog AS $written_complete$
DECLARE uid uuid; claims jsonb; sid uuid; exp_epoch bigint; workspace uuid;
 source_asset transcript_core.assets%ROWTYPE; revision transcript_core.manuscript_revisions%ROWTYPE;
 obj storage.objects%ROWTYPE; asset_id uuid; units_sha text; receipt_sha text; v_package_id uuid;
 prior transcript_core.written_delivery_packages_v1%ROWTYPE; package_id uuid;
BEGIN
 IF p_production IS NULL OR p_revision IS NULL OR p_object IS NULL
  OR p_request_id IS NULL OR p_source_revision_sha256 !~ '^[0-9a-f]{64}$'
  OR p_unit_snapshot_sha256 !~ '^[0-9a-f]{64}$'
  OR p_pdf_sha256 !~ '^[0-9a-f]{64}$' OR p_readback_sha256 IS DISTINCT FROM p_pdf_sha256
  OR p_pdf_byte_size IS NULL OR p_pdf_byte_size NOT BETWEEN 1 AND 536870912
  OR jsonb_typeof(p_export_receipt) IS DISTINCT FROM 'object'
  OR p_export_receipt->'publication_approved' IS DISTINCT FROM 'false'::jsonb
 THEN RAISE EXCEPTION 'exact private written export evidence required' USING ERRCODE='22023'; END IF;

 uid:=auth.uid(); claims:=auth.jwt();
 IF uid IS NULL OR claims->>'role' IS DISTINCT FROM 'authenticated'
  OR coalesce(claims->>'is_anonymous','true')<>'false'
  OR coalesce(claims->>'session_id','') !~ '^[a-f0-9-]{36}$'
  OR coalesce(claims->>'exp','') !~ '^[0-9]{1,12}$'
 THEN RAISE EXCEPTION 'current signed manuscript session required' USING ERRCODE='42501'; END IF;
 sid:=(claims->>'session_id')::uuid; exp_epoch:=(claims->>'exp')::bigint;
 IF exp_epoch<=extract(epoch FROM clock_timestamp()) THEN
  RAISE EXCEPTION 'current signed manuscript session required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM auth.users u JOIN auth.sessions s ON s.user_id=u.id
 WHERE u.id=uid AND s.id=sid AND u.deleted_at IS NULL
  AND u.email_confirmed_at IS NOT NULL
  AND (u.banned_until IS NULL OR u.banned_until<=clock_timestamp())
  AND (s.not_after IS NULL OR s.not_after>clock_timestamp()) FOR SHARE OF u,s;
 IF NOT FOUND THEN RAISE EXCEPTION 'current signed manuscript session required' USING ERRCODE='42501'; END IF;

 SELECT p.workspace_id INTO workspace FROM transcript_core.productions p
 WHERE p.id=p_production AND p.status<>'archived' FOR UPDATE;
 IF workspace IS NULL THEN RAISE EXCEPTION 'current manuscript production required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM transcript_core.workspace_memberships m
 WHERE m.workspace_id=workspace AND m.user_id=uid AND m.role IN ('owner','editor') FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'current manuscript editor required' USING ERRCODE='42501'; END IF;
 SELECT mr.* INTO revision FROM transcript_core.manuscript_revisions mr
 JOIN transcript_core.production_sources ps ON ps.production_id=p_production
  AND ps.manuscript_revision_id=mr.id AND ps.script_revision_id IS NULL
 JOIN transcript_core.manuscript_documents md ON md.id=mr.manuscript_document_id
 WHERE mr.id=p_revision AND md.workspace_id=workspace
  AND mr.content_hash=p_source_revision_sha256 FOR SHARE OF mr,ps,md;
 IF revision.id IS NULL THEN RAISE EXCEPTION 'selected native manuscript revision changed' USING ERRCODE='23514'; END IF;
 SELECT a.* INTO source_asset FROM transcript_core.assets a
 WHERE a.id=revision.source_asset_id AND a.workspace_id=workspace
  AND a.provenance_class='manuscript_source'
  AND a.storage_bucket='transcript-core-script-sources' FOR SHARE;
 IF source_asset.id IS NULL THEN RAISE EXCEPTION 'native manuscript source asset unavailable' USING ERRCODE='23514'; END IF;

 SELECT encode(sha256(convert_to(coalesce(jsonb_agg(jsonb_build_object(
   'sequence',n.sequence,'kind',n.unit_kind,'chapterKey',n.chapter_key,
   'chapterTitle',n.chapter_title,'povKey',n.pov_key,'povDisplayName',n.pov_display_name,
   'text',n.text,'sourceAnchor',n.source_anchor) ORDER BY n.sequence)::text,'[]'),'UTF8')),'hex')
 INTO units_sha FROM transcript_core.narration_units n
 WHERE n.manuscript_revision_id=p_revision;
 IF units_sha IS DISTINCT FROM p_unit_snapshot_sha256 THEN
  RAISE EXCEPTION 'native written export does not match ordered manuscript units' USING ERRCODE='23514'; END IF;
 obj:=transcript_core.require_verified_written_object_v1(workspace,p_object,p_object_version,p_pdf_byte_size);
 receipt_sha:=encode(sha256(convert_to(p_export_receipt::text,'UTF8')),'hex');
 IF p_export_receipt->>'productionId' IS DISTINCT FROM p_production::text
  OR p_export_receipt->>'manuscriptRevisionId' IS DISTINCT FROM p_revision::text
  OR p_export_receipt->>'sourceRevisionSha256' IS DISTINCT FROM p_source_revision_sha256
  OR p_export_receipt->>'unitSnapshotSha256' IS DISTINCT FROM units_sha
  OR p_export_receipt->>'pdfSha256' IS DISTINCT FROM p_pdf_sha256
  OR p_export_receipt->>'byteSize' IS DISTINCT FROM p_pdf_byte_size::text
  OR p_export_receipt->>'objectId' IS DISTINCT FROM p_object::text
  OR p_export_receipt->>'objectVersion' IS DISTINCT FROM p_object_version
 THEN RAISE EXCEPTION 'written export receipt identity mismatch' USING ERRCODE='23514'; END IF;
 SELECT * INTO prior FROM transcript_core.written_delivery_packages_v1
 WHERE production_id=p_production AND manuscript_revision_id=p_revision
  AND operation_request_id=p_request_id;
 IF prior.package_id IS NOT NULL THEN
  IF prior.artifact_sha256 IS DISTINCT FROM p_pdf_sha256
   OR prior.source_revision_sha256 IS DISTINCT FROM p_source_revision_sha256
   OR prior.unit_snapshot_sha256 IS DISTINCT FROM units_sha
   OR prior.asset_id IS DISTINCT FROM (
    SELECT a.id FROM transcript_core.assets a
    WHERE a.workspace_id=workspace AND a.storage_bucket=obj.bucket_id AND a.storage_path=obj.name)
   OR prior.export_receipt_sha256 IS DISTINCT FROM receipt_sha
   OR prior.object_id IS DISTINCT FROM p_object OR prior.object_version IS DISTINCT FROM p_object_version
  THEN RAISE EXCEPTION 'conflicting written export replay' USING ERRCODE='23505'; END IF;
  RETURN jsonb_build_object('contractVersion','transcript_core_written_delivery_v1',
   'packageId',prior.package_id,'assetId',prior.asset_id,'alreadyExists',true);
 END IF;

 INSERT INTO transcript_core.assets(workspace_id,provenance_class,storage_bucket,storage_path,
  content_hash,mime_type,byte_size)
 VALUES(workspace,'written_export',obj.bucket_id,obj.name,p_pdf_sha256,'application/pdf',p_pdf_byte_size)
 ON CONFLICT(workspace_id,storage_bucket,storage_path) DO NOTHING;
 SELECT a.id INTO asset_id FROM transcript_core.assets a
 WHERE a.workspace_id=workspace AND a.storage_bucket=obj.bucket_id AND a.storage_path=obj.name
  AND a.provenance_class='written_export' AND a.content_hash=p_pdf_sha256
  AND a.mime_type='application/pdf' AND a.byte_size=p_pdf_byte_size FOR SHARE;
 IF asset_id IS NULL THEN RAISE EXCEPTION 'existing Storage asset conflicts with written PDF' USING ERRCODE='23505'; END IF;
 INSERT INTO transcript_core.written_delivery_packages_v1(
  operation_request_id,workspace_id,production_id,manuscript_revision_id,source_revision_sha256,
  unit_snapshot_sha256,asset_id,artifact_sha256,byte_size,object_id,object_version,
  export_receipt,export_receipt_sha256,readback_sha256)
 VALUES(p_request_id,workspace,p_production,p_revision,p_source_revision_sha256,units_sha,
  asset_id,p_pdf_sha256,p_pdf_byte_size,p_object,p_object_version,p_export_receipt,
  receipt_sha,p_readback_sha256)
 RETURNING package_id INTO v_package_id;
 INSERT INTO transcript_core.written_delivery_package_artifacts_v1(
  package_id,asset_id,artifact_role,artifact_sha256,byte_size,export_receipt_sha256,readback_sha256)
 VALUES(v_package_id,asset_id,'written_pdf',p_pdf_sha256,p_pdf_byte_size,receipt_sha,p_readback_sha256);
 RETURN jsonb_build_object('contractVersion','transcript_core_written_delivery_v1',
  'packageId',v_package_id,'assetId',asset_id,'exportReceiptSha256',receipt_sha,'alreadyExists',false);
END
$written_complete$;

CREATE FUNCTION transcript_core_callback_v1.private_complete_verified_written_export_v1(
 p_production uuid,p_revision uuid,p_object uuid,p_object_version text,
 p_source_revision_sha256 text,p_unit_snapshot_sha256 text,
 p_pdf_sha256 text,p_pdf_byte_size bigint,p_readback_sha256 text,
 p_export_receipt jsonb,p_request_id uuid
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path TO pg_catalog AS $private_written$
BEGIN
 IF session_user<>'transcript_core_private_callback_runtime_v1' THEN
  RAISE EXCEPTION 'dedicated private callback runtime required' USING ERRCODE='42501'; END IF;
 RETURN transcript_core.complete_verified_written_export_v1(
  p_production,p_revision,p_object,p_object_version,p_source_revision_sha256,
  p_unit_snapshot_sha256,p_pdf_sha256,p_pdf_byte_size,p_readback_sha256,
  p_export_receipt,p_request_id);
END
$private_written$;
REVOKE ALL ON FUNCTION transcript_core_callback_v1.private_complete_verified_written_export_v1(
 uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb,uuid)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1;
GRANT EXECUTE ON FUNCTION transcript_core_callback_v1.private_complete_verified_written_export_v1(
 uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb,uuid)
 TO transcript_core_private_callback_executor_v1;

-- One shared package-source view keeps downstream Radio consumers independent
-- of the audio package table for written PDF realizations.
CREATE VIEW titus.radio_verified_artifact_packages_v1 AS
 SELECT b.delivery_package_id AS package_id,b.asset_id,b.artifact_role,
  b.artifact_sha256,b.byte_size,b.source_master_sha256,b.export_receipt_sha256
 FROM transcript_core.delivery_package_artifacts b
 UNION ALL
 SELECT b.package_id,b.asset_id,b.artifact_role,b.artifact_sha256,b.byte_size,
  NULL::text AS source_master_sha256,b.export_receipt_sha256
 FROM transcript_core.written_delivery_package_artifacts_v1 b;
REVOKE ALL ON titus.radio_verified_artifact_packages_v1 FROM PUBLIC,anon,authenticated,service_role;

ALTER TABLE titus.radio_verified_artifact_admissions_v1
 ALTER COLUMN source_master_sha256 DROP NOT NULL,
 ADD COLUMN source_revision_sha256 text,
 ADD CONSTRAINT radio_written_revision_hash_shape_v1 CHECK (
  (artifact_role='listening_mp3' AND source_master_sha256 IS NOT NULL AND source_revision_sha256 IS NULL)
  OR (artifact_role='written_pdf' AND source_master_sha256 IS NULL
      AND source_revision_sha256~'^[0-9a-f]{64}$')
 ),
 ADD CONSTRAINT radio_written_package_fk_v1 FOREIGN KEY(written_delivery_package_id)
  REFERENCES transcript_core.written_delivery_packages_v1(package_id) ON DELETE RESTRICT;


-- Radio consumes the native PDF package only after the trusted callback
-- confirms its independent institutional Work/Expression/Manifestation map.
CREATE FUNCTION transcript_core_callback_v1.private_admit_radio_written_pdf_v1(
 p_ledger uuid,p_production uuid,p_revision uuid,
 p_work uuid,p_expression uuid,p_manifestation uuid,p_request_id uuid,
 p_object uuid,p_object_version text,p_source_revision_sha256 text,
 p_unit_snapshot_sha256 text,p_pdf_sha256 text,p_pdf_byte_size bigint,
 p_readback_sha256 text,p_export_receipt jsonb
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path TO pg_catalog AS $radio_written_callback$
DECLARE binding titus.radio_transcript_source_bindings_v1%ROWTYPE;
 native_receipt jsonb; package_id uuid; asset_id uuid; receipt_sha text;
 package transcript_core.written_delivery_packages_v1%ROWTYPE;
 admission titus.radio_verified_artifact_admissions_v1%ROWTYPE; verify_receipt jsonb;
BEGIN
 IF session_user<>'transcript_core_private_callback_runtime_v1' THEN
  RAISE EXCEPTION 'dedicated private callback runtime required' USING ERRCODE='42501'; END IF;
 IF p_ledger IS NULL OR p_production IS NULL OR p_revision IS NULL
  OR p_work IS NULL OR p_expression IS NULL OR p_manifestation IS NULL
  OR p_request_id IS NULL OR p_object IS NULL
  OR p_source_revision_sha256 !~ '^[0-9a-f]{64}$'
  OR p_unit_snapshot_sha256 !~ '^[0-9a-f]{64}$'
  OR p_pdf_sha256 !~ '^[0-9a-f]{64}$'
  OR p_readback_sha256 IS DISTINCT FROM p_pdf_sha256
 THEN RAISE EXCEPTION 'exact written Edition export admission required' USING ERRCODE='22023'; END IF;

 SELECT * INTO binding FROM titus.radio_transcript_source_bindings_v1 b
 WHERE b.ledger_id=p_ledger AND b.production_id=p_production
  AND b.manuscript_revision_id=p_revision AND b.work_id=p_work
  AND b.expression_id=p_expression AND b.manifestation_id=p_manifestation
 FOR SHARE;
 IF binding.binding_id IS NULL THEN
  RAISE EXCEPTION 'current institutional WEM source binding required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM wnph.historical_works w
 JOIN wnph.expressions e ON e.id=p_expression AND e.work_id=w.id
 JOIN wnph.expression_manifestations em ON em.expression_id=e.id AND em.manifestation_id=p_manifestation
 JOIN wnph.manifestations m ON m.id=p_manifestation AND m.status='established'
 WHERE w.id=p_work FOR SHARE OF w,e,em,m;
 IF NOT FOUND THEN RAISE EXCEPTION 'exact canonical WEM correspondence required' USING ERRCODE='42501'; END IF;

 native_receipt:=transcript_core_callback_v1.private_complete_verified_written_export_v1(
  p_production,p_revision,p_object,p_object_version,p_source_revision_sha256,
  p_unit_snapshot_sha256,p_pdf_sha256,p_pdf_byte_size,p_readback_sha256,
  p_export_receipt,p_request_id);
 package_id:=(native_receipt->>'packageId')::uuid;
 asset_id:=(native_receipt->>'assetId')::uuid;
 IF package_id IS NULL OR asset_id IS NULL THEN
  RAISE EXCEPTION 'native Transcript Core written package missing' USING ERRCODE='23514'; END IF;
 SELECT * INTO STRICT package FROM transcript_core.written_delivery_packages_v1 p
 WHERE p.package_id=package_id AND p.production_id=p_production
  AND p.manuscript_revision_id=p_revision AND p.asset_id=asset_id
  AND p.source_revision_sha256=p_source_revision_sha256
  AND p.unit_snapshot_sha256=p_unit_snapshot_sha256
  AND p.artifact_sha256=p_pdf_sha256 AND p.readback_sha256=p_pdf_sha256
  AND p.export_receipt_sha256=native_receipt->>'exportReceiptSha256'
 FOR SHARE;
 PERFORM 1 FROM transcript_core.written_delivery_package_artifacts_v1 a
 JOIN transcript_core.assets x ON x.id=a.asset_id
 WHERE a.package_id=package_id AND a.asset_id=asset_id
  AND a.artifact_role='written_pdf' AND a.artifact_sha256=p_pdf_sha256
  AND a.readback_sha256=p_pdf_sha256 AND a.byte_size=p_pdf_byte_size
  AND x.workspace_id=package.workspace_id AND x.provenance_class='written_export'
  AND x.storage_bucket='transcript-core-generated-renders'
  AND x.content_hash=p_pdf_sha256 AND x.mime_type='application/pdf'
  AND x.byte_size=p_pdf_byte_size
 FOR SHARE OF a,x;
 IF NOT FOUND THEN RAISE EXCEPTION 'native written PDF asset correspondence required' USING ERRCODE='23514'; END IF;

 receipt_sha:=encode(sha256(convert_to(native_receipt::text,'UTF8')),'hex');
 verify_receipt:=jsonb_build_object('contractVersion','titus_radio_written_artifact_verified_v1',
  'sourceBindingId',binding.binding_id,'writtenPackageId',package_id,'assetId',asset_id,
  'workId',p_work,'expressionId',p_expression,'manifestationId',p_manifestation,
  'sourceRevisionSha256',p_source_revision_sha256,'unitSnapshotSha256',p_unit_snapshot_sha256,
  'artifactSha256',p_pdf_sha256,'byteSize',p_pdf_byte_size,'readbackSha256',p_readback_sha256,
  'exportReceiptSha256',package.export_receipt_sha256,'nativeReceiptSha256',receipt_sha,
  'publication_approved',false);
 SELECT * INTO admission FROM titus.radio_verified_artifact_admissions_v1 a
 WHERE a.admission_key='radio-written-request:'||p_request_id::text;
 IF admission.admission_id IS NOT NULL THEN
  IF admission.work_id IS DISTINCT FROM p_work
   OR admission.expression_id IS DISTINCT FROM p_expression
   OR admission.manifestation_id IS DISTINCT FROM p_manifestation
   OR admission.written_delivery_package_id IS DISTINCT FROM package_id
   OR admission.asset_id IS DISTINCT FROM asset_id
   OR admission.artifact_sha256 IS DISTINCT FROM p_pdf_sha256
   OR admission.source_revision_sha256 IS DISTINCT FROM p_source_revision_sha256
   OR admission.export_receipt_sha256 IS DISTINCT FROM package.export_receipt_sha256
   OR admission.readback_sha256 IS DISTINCT FROM p_readback_sha256
   OR admission.verification_receipt_sha256 IS DISTINCT FROM encode(sha256(convert_to(verify_receipt::text,'UTF8')),'hex')
  THEN RAISE EXCEPTION 'conflicting written artifact replay' USING ERRCODE='23505'; END IF;
  RETURN jsonb_build_object('contractVersion','titus_radio_verified_artifact_admission_v1',
   'admissionId',admission.admission_id,'alreadyExists',true,'publication_approved',false);
 END IF;
 INSERT INTO titus.radio_verified_artifact_admissions_v1(
  admission_key,work_id,expression_id,manifestation_id,delivery_package_id,
  written_delivery_package_id,asset_id,artifact_role,artifact_sha256,byte_size,
  source_master_sha256,source_revision_sha256,export_receipt_sha256,readback_sha256,
  verification_receipt_sha256,verified_at,source_job_id,source_job_attempt,
  source_worker_id,source_assignment_revision,completion_receipt_sha256)
 VALUES('radio-written-request:'||p_request_id::text,p_work,p_expression,p_manifestation,
  NULL,package_id,asset_id,'written_pdf',p_pdf_sha256,p_pdf_byte_size,NULL,
  p_source_revision_sha256,package.export_receipt_sha256,p_readback_sha256,
  encode(sha256(convert_to(verify_receipt::text,'UTF8')),'hex'),clock_timestamp(),
  NULL,NULL,NULL,NULL,NULL)
 RETURNING * INTO admission;
 RETURN jsonb_build_object('contractVersion','titus_radio_verified_artifact_admission_v1',
  'admissionId',admission.admission_id,'alreadyExists',false,'publication_approved',false);
END
$radio_written_callback$;
REVOKE ALL ON FUNCTION transcript_core_callback_v1.private_admit_radio_written_pdf_v1(
 uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1;
GRANT EXECUTE ON FUNCTION transcript_core_callback_v1.private_admit_radio_written_pdf_v1(
 uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb)
 TO transcript_core_private_callback_executor_v1;

 THEN RETURN false; END IF;
 uid:=auth.uid(); claims:=auth.jwt();
 IF uid IS NULL OR claims->>'role' IS DISTINCT FROM 'authenticated'
  OR coalesce(claims->>'is_anonymous','true')<>'false'
  OR coalesce(claims->>'session_id','') !~ '^[a-f0-9-]{36} (
 package_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 operation_request_id uuid NOT NULL,
 workspace_id uuid NOT NULL REFERENCES transcript_core.workspaces(id) ON DELETE RESTRICT,
 production_id uuid NOT NULL REFERENCES transcript_core.productions(id) ON DELETE RESTRICT,
 manuscript_revision_id uuid NOT NULL REFERENCES transcript_core.manuscript_revisions(id) ON DELETE RESTRICT,
 source_revision_sha256 text NOT NULL CHECK(source_revision_sha256~'^[0-9a-f]{64}$'),
 unit_snapshot_sha256 text NOT NULL CHECK(unit_snapshot_sha256~'^[0-9a-f]{64}$'),
 asset_id uuid NOT NULL REFERENCES transcript_core.assets(id) ON DELETE RESTRICT,
 artifact_sha256 text NOT NULL CHECK(artifact_sha256~'^[0-9a-f]{64}$'),
 byte_size bigint NOT NULL CHECK(byte_size BETWEEN 1 AND 536870912),
 object_id uuid NOT NULL,
 object_version text NOT NULL CHECK(length(object_version) BETWEEN 1 AND 200),
 export_receipt jsonb NOT NULL CHECK(jsonb_typeof(export_receipt)='object'),
 export_receipt_sha256 text NOT NULL CHECK(export_receipt_sha256~'^[0-9a-f]{64}$'),
 readback_sha256 text NOT NULL CHECK(readback_sha256~'^[0-9a-f]{64}$'),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 CHECK(artifact_sha256=readback_sha256),
 UNIQUE(production_id,manuscript_revision_id,artifact_sha256),
 UNIQUE(production_id,manuscript_revision_id,operation_request_id)
);
CREATE TABLE transcript_core.written_delivery_package_artifacts_v1 (
 package_id uuid NOT NULL REFERENCES transcript_core.written_delivery_packages_v1(package_id) ON DELETE RESTRICT,
 asset_id uuid NOT NULL REFERENCES transcript_core.assets(id) ON DELETE RESTRICT,
 artifact_role text NOT NULL CHECK(artifact_role='written_pdf'),
 artifact_sha256 text NOT NULL CHECK(artifact_sha256~'^[0-9a-f]{64}$'),
 byte_size bigint NOT NULL CHECK(byte_size BETWEEN 1 AND 536870912),
 export_receipt_sha256 text NOT NULL CHECK(export_receipt_sha256~'^[0-9a-f]{64}$'),
 readback_sha256 text NOT NULL CHECK(readback_sha256~'^[0-9a-f]{64}$'),
 PRIMARY KEY(package_id,artifact_role),
 UNIQUE(asset_id),
 CHECK(artifact_sha256=readback_sha256)
);
ALTER TABLE transcript_core.written_delivery_packages_v1 ENABLE ROW LEVEL SECURITY;
ALTER TABLE transcript_core.written_delivery_package_artifacts_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON transcript_core.written_delivery_packages_v1,
 transcript_core.written_delivery_package_artifacts_v1 FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION transcript_core.reject_written_delivery_mutation_v1()
RETURNS trigger LANGUAGE plpgsql SET search_path TO pg_catalog AS $written_immutable$
BEGIN
 RAISE EXCEPTION 'native written export receipts are immutable' USING ERRCODE='55000';
END
$written_immutable$;
CREATE TRIGGER written_delivery_package_immutable_v1
 BEFORE UPDATE OR DELETE ON transcript_core.written_delivery_packages_v1
 FOR EACH ROW EXECUTE FUNCTION transcript_core.reject_written_delivery_mutation_v1();
CREATE TRIGGER written_delivery_artifact_immutable_v1
 BEFORE UPDATE OR DELETE ON transcript_core.written_delivery_package_artifacts_v1
 FOR EACH ROW EXECUTE FUNCTION transcript_core.reject_written_delivery_mutation_v1();
REVOKE ALL ON FUNCTION transcript_core.reject_written_delivery_mutation_v1()
 FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION transcript_core.complete_verified_written_export_v1(
 p_production uuid,p_revision uuid,p_object uuid,p_object_version text,
 p_source_revision_sha256 text,p_unit_snapshot_sha256 text,
 p_pdf_sha256 text,p_pdf_byte_size bigint,p_readback_sha256 text,
 p_export_receipt jsonb,p_request_id uuid
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER
SET search_path TO pg_catalog AS $written_complete$
DECLARE uid uuid; claims jsonb; sid uuid; exp_epoch bigint; workspace uuid;
 source_asset transcript_core.assets%ROWTYPE; revision transcript_core.manuscript_revisions%ROWTYPE;
 obj storage.objects%ROWTYPE; asset_id uuid; units_sha text; receipt_sha text; v_package_id uuid;
 prior transcript_core.written_delivery_packages_v1%ROWTYPE; package_id uuid;
BEGIN
 IF p_production IS NULL OR p_revision IS NULL OR p_object IS NULL
  OR p_request_id IS NULL OR p_source_revision_sha256 !~ '^[0-9a-f]{64}$'
  OR p_unit_snapshot_sha256 !~ '^[0-9a-f]{64}$'
  OR p_pdf_sha256 !~ '^[0-9a-f]{64}$' OR p_readback_sha256 IS DISTINCT FROM p_pdf_sha256
  OR p_pdf_byte_size IS NULL OR p_pdf_byte_size NOT BETWEEN 1 AND 536870912
  OR jsonb_typeof(p_export_receipt) IS DISTINCT FROM 'object'
  OR p_export_receipt->'publication_approved' IS DISTINCT FROM 'false'::jsonb
 THEN RAISE EXCEPTION 'exact private written export evidence required' USING ERRCODE='22023'; END IF;

 uid:=auth.uid(); claims:=auth.jwt();
 IF uid IS NULL OR claims->>'role' IS DISTINCT FROM 'authenticated'
  OR coalesce(claims->>'is_anonymous','true')<>'false'
  OR coalesce(claims->>'session_id','') !~ '^[a-f0-9-]{36}$'
  OR coalesce(claims->>'exp','') !~ '^[0-9]{1,12}$'
 THEN RAISE EXCEPTION 'current signed manuscript session required' USING ERRCODE='42501'; END IF;
 sid:=(claims->>'session_id')::uuid; exp_epoch:=(claims->>'exp')::bigint;
 IF exp_epoch<=extract(epoch FROM clock_timestamp()) THEN
  RAISE EXCEPTION 'current signed manuscript session required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM auth.users u JOIN auth.sessions s ON s.user_id=u.id
 WHERE u.id=uid AND s.id=sid AND u.deleted_at IS NULL
  AND u.email_confirmed_at IS NOT NULL
  AND (u.banned_until IS NULL OR u.banned_until<=clock_timestamp())
  AND (s.not_after IS NULL OR s.not_after>clock_timestamp()) FOR SHARE OF u,s;
 IF NOT FOUND THEN RAISE EXCEPTION 'current signed manuscript session required' USING ERRCODE='42501'; END IF;

 SELECT p.workspace_id INTO workspace FROM transcript_core.productions p
 WHERE p.id=p_production AND p.status<>'archived' FOR UPDATE;
 IF workspace IS NULL THEN RAISE EXCEPTION 'current manuscript production required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM transcript_core.workspace_memberships m
 WHERE m.workspace_id=workspace AND m.user_id=uid AND m.role IN ('owner','editor') FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'current manuscript editor required' USING ERRCODE='42501'; END IF;
 SELECT mr.* INTO revision FROM transcript_core.manuscript_revisions mr
 JOIN transcript_core.production_sources ps ON ps.production_id=p_production
  AND ps.manuscript_revision_id=mr.id AND ps.script_revision_id IS NULL
 JOIN transcript_core.manuscript_documents md ON md.id=mr.manuscript_document_id
 WHERE mr.id=p_revision AND md.workspace_id=workspace
  AND mr.content_hash=p_source_revision_sha256 FOR SHARE OF mr,ps,md;
 IF revision.id IS NULL THEN RAISE EXCEPTION 'selected native manuscript revision changed' USING ERRCODE='23514'; END IF;
 SELECT a.* INTO source_asset FROM transcript_core.assets a
 WHERE a.id=revision.source_asset_id AND a.workspace_id=workspace
  AND a.provenance_class='manuscript_source'
  AND a.storage_bucket='transcript-core-script-sources' FOR SHARE;
 IF source_asset.id IS NULL THEN RAISE EXCEPTION 'native manuscript source asset unavailable' USING ERRCODE='23514'; END IF;

 SELECT encode(sha256(convert_to(coalesce(jsonb_agg(jsonb_build_object(
   'sequence',n.sequence,'kind',n.unit_kind,'chapterKey',n.chapter_key,
   'chapterTitle',n.chapter_title,'povKey',n.pov_key,'povDisplayName',n.pov_display_name,
   'text',n.text,'sourceAnchor',n.source_anchor) ORDER BY n.sequence)::text,'[]'),'UTF8')),'hex')
 INTO units_sha FROM transcript_core.narration_units n
 WHERE n.manuscript_revision_id=p_revision;
 IF units_sha IS DISTINCT FROM p_unit_snapshot_sha256 THEN
  RAISE EXCEPTION 'native written export does not match ordered manuscript units' USING ERRCODE='23514'; END IF;
 obj:=transcript_core.require_verified_written_object_v1(workspace,p_object,p_object_version,p_pdf_byte_size);
 receipt_sha:=encode(sha256(convert_to(p_export_receipt::text,'UTF8')),'hex');
 IF p_export_receipt->>'productionId' IS DISTINCT FROM p_production::text
  OR p_export_receipt->>'manuscriptRevisionId' IS DISTINCT FROM p_revision::text
  OR p_export_receipt->>'sourceRevisionSha256' IS DISTINCT FROM p_source_revision_sha256
  OR p_export_receipt->>'unitSnapshotSha256' IS DISTINCT FROM units_sha
  OR p_export_receipt->>'pdfSha256' IS DISTINCT FROM p_pdf_sha256
  OR p_export_receipt->>'byteSize' IS DISTINCT FROM p_pdf_byte_size::text
  OR p_export_receipt->>'objectId' IS DISTINCT FROM p_object::text
  OR p_export_receipt->>'objectVersion' IS DISTINCT FROM p_object_version
 THEN RAISE EXCEPTION 'written export receipt identity mismatch' USING ERRCODE='23514'; END IF;
 SELECT * INTO prior FROM transcript_core.written_delivery_packages_v1
 WHERE production_id=p_production AND manuscript_revision_id=p_revision
  AND operation_request_id=p_request_id;
 IF prior.package_id IS NOT NULL THEN
  IF prior.artifact_sha256 IS DISTINCT FROM p_pdf_sha256
   OR prior.source_revision_sha256 IS DISTINCT FROM p_source_revision_sha256
   OR prior.unit_snapshot_sha256 IS DISTINCT FROM units_sha
   OR prior.asset_id IS DISTINCT FROM (
    SELECT a.id FROM transcript_core.assets a
    WHERE a.workspace_id=workspace AND a.storage_bucket=obj.bucket_id AND a.storage_path=obj.name)
   OR prior.export_receipt_sha256 IS DISTINCT FROM receipt_sha
   OR prior.object_id IS DISTINCT FROM p_object OR prior.object_version IS DISTINCT FROM p_object_version
  THEN RAISE EXCEPTION 'conflicting written export replay' USING ERRCODE='23505'; END IF;
  RETURN jsonb_build_object('contractVersion','transcript_core_written_delivery_v1',
   'packageId',prior.package_id,'assetId',prior.asset_id,'alreadyExists',true);
 END IF;

 INSERT INTO transcript_core.assets(workspace_id,provenance_class,storage_bucket,storage_path,
  content_hash,mime_type,byte_size)
 VALUES(workspace,'written_export',obj.bucket_id,obj.name,p_pdf_sha256,'application/pdf',p_pdf_byte_size)
 ON CONFLICT(workspace_id,storage_bucket,storage_path) DO NOTHING;
 SELECT a.id INTO asset_id FROM transcript_core.assets a
 WHERE a.workspace_id=workspace AND a.storage_bucket=obj.bucket_id AND a.storage_path=obj.name
  AND a.provenance_class='written_export' AND a.content_hash=p_pdf_sha256
  AND a.mime_type='application/pdf' AND a.byte_size=p_pdf_byte_size FOR SHARE;
 IF asset_id IS NULL THEN RAISE EXCEPTION 'existing Storage asset conflicts with written PDF' USING ERRCODE='23505'; END IF;
 INSERT INTO transcript_core.written_delivery_packages_v1(
  operation_request_id,workspace_id,production_id,manuscript_revision_id,source_revision_sha256,
  unit_snapshot_sha256,asset_id,artifact_sha256,byte_size,object_id,object_version,
  export_receipt,export_receipt_sha256,readback_sha256)
 VALUES(p_request_id,workspace,p_production,p_revision,p_source_revision_sha256,units_sha,
  asset_id,p_pdf_sha256,p_pdf_byte_size,p_object,p_object_version,p_export_receipt,
  receipt_sha,p_readback_sha256)
 RETURNING package_id INTO v_package_id;
 INSERT INTO transcript_core.written_delivery_package_artifacts_v1(
  package_id,asset_id,artifact_role,artifact_sha256,byte_size,export_receipt_sha256,readback_sha256)
 VALUES(v_package_id,asset_id,'written_pdf',p_pdf_sha256,p_pdf_byte_size,receipt_sha,p_readback_sha256);
 RETURN jsonb_build_object('contractVersion','transcript_core_written_delivery_v1',
  'packageId',v_package_id,'assetId',asset_id,'exportReceiptSha256',receipt_sha,'alreadyExists',false);
END
$written_complete$;

CREATE FUNCTION transcript_core_callback_v1.private_complete_verified_written_export_v1(
 p_production uuid,p_revision uuid,p_object uuid,p_object_version text,
 p_source_revision_sha256 text,p_unit_snapshot_sha256 text,
 p_pdf_sha256 text,p_pdf_byte_size bigint,p_readback_sha256 text,
 p_export_receipt jsonb,p_request_id uuid
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path TO pg_catalog AS $private_written$
BEGIN
 IF session_user<>'transcript_core_private_callback_runtime_v1' THEN
  RAISE EXCEPTION 'dedicated private callback runtime required' USING ERRCODE='42501'; END IF;
 RETURN transcript_core.complete_verified_written_export_v1(
  p_production,p_revision,p_object,p_object_version,p_source_revision_sha256,
  p_unit_snapshot_sha256,p_pdf_sha256,p_pdf_byte_size,p_readback_sha256,
  p_export_receipt,p_request_id);
END
$private_written$;
REVOKE ALL ON FUNCTION transcript_core_callback_v1.private_complete_verified_written_export_v1(
 uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb,uuid)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1;
GRANT EXECUTE ON FUNCTION transcript_core_callback_v1.private_complete_verified_written_export_v1(
 uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb,uuid)
 TO transcript_core_private_callback_executor_v1;

-- One shared package-source view keeps downstream Radio consumers independent
-- of the audio package table for written PDF realizations.
CREATE VIEW titus.radio_verified_artifact_packages_v1 AS
 SELECT b.delivery_package_id AS package_id,b.asset_id,b.artifact_role,
  b.artifact_sha256,b.byte_size,b.source_master_sha256,b.export_receipt_sha256
 FROM transcript_core.delivery_package_artifacts b
 UNION ALL
 SELECT b.package_id,b.asset_id,b.artifact_role,b.artifact_sha256,b.byte_size,
  NULL::text AS source_master_sha256,b.export_receipt_sha256
 FROM transcript_core.written_delivery_package_artifacts_v1 b;
REVOKE ALL ON titus.radio_verified_artifact_packages_v1 FROM PUBLIC,anon,authenticated,service_role;

ALTER TABLE titus.radio_verified_artifact_admissions_v1
 ALTER COLUMN source_master_sha256 DROP NOT NULL,
 ADD COLUMN source_revision_sha256 text,
 ADD CONSTRAINT radio_written_revision_hash_shape_v1 CHECK (
  (artifact_role='listening_mp3' AND source_master_sha256 IS NOT NULL AND source_revision_sha256 IS NULL)
  OR (artifact_role='written_pdf' AND source_master_sha256 IS NULL
      AND source_revision_sha256~'^[0-9a-f]{64}$')
 ),
 ADD CONSTRAINT radio_written_package_fk_v1 FOREIGN KEY(written_delivery_package_id)
  REFERENCES transcript_core.written_delivery_packages_v1(package_id) ON DELETE RESTRICT;


-- Radio consumes the native PDF package only after the trusted callback
-- confirms its independent institutional Work/Expression/Manifestation map.
CREATE FUNCTION transcript_core_callback_v1.private_admit_radio_written_pdf_v1(
 p_ledger uuid,p_production uuid,p_revision uuid,
 p_work uuid,p_expression uuid,p_manifestation uuid,p_request_id uuid,
 p_object uuid,p_object_version text,p_source_revision_sha256 text,
 p_unit_snapshot_sha256 text,p_pdf_sha256 text,p_pdf_byte_size bigint,
 p_readback_sha256 text,p_export_receipt jsonb
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path TO pg_catalog AS $radio_written_callback$
DECLARE binding titus.radio_transcript_source_bindings_v1%ROWTYPE;
 native_receipt jsonb; package_id uuid; asset_id uuid; receipt_sha text;
 package transcript_core.written_delivery_packages_v1%ROWTYPE;
 admission titus.radio_verified_artifact_admissions_v1%ROWTYPE; verify_receipt jsonb;
BEGIN
 IF session_user<>'transcript_core_private_callback_runtime_v1' THEN
  RAISE EXCEPTION 'dedicated private callback runtime required' USING ERRCODE='42501'; END IF;
 IF p_ledger IS NULL OR p_production IS NULL OR p_revision IS NULL
  OR p_work IS NULL OR p_expression IS NULL OR p_manifestation IS NULL
  OR p_request_id IS NULL OR p_object IS NULL
  OR p_source_revision_sha256 !~ '^[0-9a-f]{64}$'
  OR p_unit_snapshot_sha256 !~ '^[0-9a-f]{64}$'
  OR p_pdf_sha256 !~ '^[0-9a-f]{64}$'
  OR p_readback_sha256 IS DISTINCT FROM p_pdf_sha256
 THEN RAISE EXCEPTION 'exact written Edition export admission required' USING ERRCODE='22023'; END IF;

 SELECT * INTO binding FROM titus.radio_transcript_source_bindings_v1 b
 WHERE b.ledger_id=p_ledger AND b.production_id=p_production
  AND b.manuscript_revision_id=p_revision AND b.work_id=p_work
  AND b.expression_id=p_expression AND b.manifestation_id=p_manifestation
 FOR SHARE;
 IF binding.binding_id IS NULL THEN
  RAISE EXCEPTION 'current institutional WEM source binding required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM wnph.historical_works w
 JOIN wnph.expressions e ON e.id=p_expression AND e.work_id=w.id
 JOIN wnph.expression_manifestations em ON em.expression_id=e.id AND em.manifestation_id=p_manifestation
 JOIN wnph.manifestations m ON m.id=p_manifestation AND m.status='established'
 WHERE w.id=p_work FOR SHARE OF w,e,em,m;
 IF NOT FOUND THEN RAISE EXCEPTION 'exact canonical WEM correspondence required' USING ERRCODE='42501'; END IF;

 native_receipt:=transcript_core_callback_v1.private_complete_verified_written_export_v1(
  p_production,p_revision,p_object,p_object_version,p_source_revision_sha256,
  p_unit_snapshot_sha256,p_pdf_sha256,p_pdf_byte_size,p_readback_sha256,
  p_export_receipt,p_request_id);
 package_id:=(native_receipt->>'packageId')::uuid;
 asset_id:=(native_receipt->>'assetId')::uuid;
 IF package_id IS NULL OR asset_id IS NULL THEN
  RAISE EXCEPTION 'native Transcript Core written package missing' USING ERRCODE='23514'; END IF;
 SELECT * INTO STRICT package FROM transcript_core.written_delivery_packages_v1 p
 WHERE p.package_id=package_id AND p.production_id=p_production
  AND p.manuscript_revision_id=p_revision AND p.asset_id=asset_id
  AND p.source_revision_sha256=p_source_revision_sha256
  AND p.unit_snapshot_sha256=p_unit_snapshot_sha256
  AND p.artifact_sha256=p_pdf_sha256 AND p.readback_sha256=p_pdf_sha256
  AND p.export_receipt_sha256=native_receipt->>'exportReceiptSha256'
 FOR SHARE;
 PERFORM 1 FROM transcript_core.written_delivery_package_artifacts_v1 a
 JOIN transcript_core.assets x ON x.id=a.asset_id
 WHERE a.package_id=package_id AND a.asset_id=asset_id
  AND a.artifact_role='written_pdf' AND a.artifact_sha256=p_pdf_sha256
  AND a.readback_sha256=p_pdf_sha256 AND a.byte_size=p_pdf_byte_size
  AND x.workspace_id=package.workspace_id AND x.provenance_class='written_export'
  AND x.storage_bucket='transcript-core-generated-renders'
  AND x.content_hash=p_pdf_sha256 AND x.mime_type='application/pdf'
  AND x.byte_size=p_pdf_byte_size
 FOR SHARE OF a,x;
 IF NOT FOUND THEN RAISE EXCEPTION 'native written PDF asset correspondence required' USING ERRCODE='23514'; END IF;

 receipt_sha:=encode(sha256(convert_to(native_receipt::text,'UTF8')),'hex');
 verify_receipt:=jsonb_build_object('contractVersion','titus_radio_written_artifact_verified_v1',
  'sourceBindingId',binding.binding_id,'writtenPackageId',package_id,'assetId',asset_id,
  'workId',p_work,'expressionId',p_expression,'manifestationId',p_manifestation,
  'sourceRevisionSha256',p_source_revision_sha256,'unitSnapshotSha256',p_unit_snapshot_sha256,
  'artifactSha256',p_pdf_sha256,'byteSize',p_pdf_byte_size,'readbackSha256',p_readback_sha256,
  'exportReceiptSha256',package.export_receipt_sha256,'nativeReceiptSha256',receipt_sha,
  'publication_approved',false);
 SELECT * INTO admission FROM titus.radio_verified_artifact_admissions_v1 a
 WHERE a.admission_key='radio-written-request:'||p_request_id::text;
 IF admission.admission_id IS NOT NULL THEN
  IF admission.work_id IS DISTINCT FROM p_work
   OR admission.expression_id IS DISTINCT FROM p_expression
   OR admission.manifestation_id IS DISTINCT FROM p_manifestation
   OR admission.written_delivery_package_id IS DISTINCT FROM package_id
   OR admission.asset_id IS DISTINCT FROM asset_id
   OR admission.artifact_sha256 IS DISTINCT FROM p_pdf_sha256
   OR admission.source_revision_sha256 IS DISTINCT FROM p_source_revision_sha256
   OR admission.export_receipt_sha256 IS DISTINCT FROM package.export_receipt_sha256
   OR admission.readback_sha256 IS DISTINCT FROM p_readback_sha256
   OR admission.verification_receipt_sha256 IS DISTINCT FROM encode(sha256(convert_to(verify_receipt::text,'UTF8')),'hex')
  THEN RAISE EXCEPTION 'conflicting written artifact replay' USING ERRCODE='23505'; END IF;
  RETURN jsonb_build_object('contractVersion','titus_radio_verified_artifact_admission_v1',
   'admissionId',admission.admission_id,'alreadyExists',true,'publication_approved',false);
 END IF;
 INSERT INTO titus.radio_verified_artifact_admissions_v1(
  admission_key,work_id,expression_id,manifestation_id,delivery_package_id,
  written_delivery_package_id,asset_id,artifact_role,artifact_sha256,byte_size,
  source_master_sha256,source_revision_sha256,export_receipt_sha256,readback_sha256,
  verification_receipt_sha256,verified_at,source_job_id,source_job_attempt,
  source_worker_id,source_assignment_revision,completion_receipt_sha256)
 VALUES('radio-written-request:'||p_request_id::text,p_work,p_expression,p_manifestation,
  NULL,package_id,asset_id,'written_pdf',p_pdf_sha256,p_pdf_byte_size,NULL,
  p_source_revision_sha256,package.export_receipt_sha256,p_readback_sha256,
  encode(sha256(convert_to(verify_receipt::text,'UTF8')),'hex'),clock_timestamp(),
  NULL,NULL,NULL,NULL,NULL)
 RETURNING * INTO admission;
 RETURN jsonb_build_object('contractVersion','titus_radio_verified_artifact_admission_v1',
  'admissionId',admission.admission_id,'alreadyExists',false,'publication_approved',false);
END
$radio_written_callback$;
REVOKE ALL ON FUNCTION transcript_core_callback_v1.private_admit_radio_written_pdf_v1(
 uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1;
GRANT EXECUTE ON FUNCTION transcript_core_callback_v1.private_admit_radio_written_pdf_v1(
 uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb)
 TO transcript_core_private_callback_executor_v1;

  OR coalesce(claims->>'exp','') !~ '^[0-9]{1,12} (
 package_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 operation_request_id uuid NOT NULL,
 workspace_id uuid NOT NULL REFERENCES transcript_core.workspaces(id) ON DELETE RESTRICT,
 production_id uuid NOT NULL REFERENCES transcript_core.productions(id) ON DELETE RESTRICT,
 manuscript_revision_id uuid NOT NULL REFERENCES transcript_core.manuscript_revisions(id) ON DELETE RESTRICT,
 source_revision_sha256 text NOT NULL CHECK(source_revision_sha256~'^[0-9a-f]{64}$'),
 unit_snapshot_sha256 text NOT NULL CHECK(unit_snapshot_sha256~'^[0-9a-f]{64}$'),
 asset_id uuid NOT NULL REFERENCES transcript_core.assets(id) ON DELETE RESTRICT,
 artifact_sha256 text NOT NULL CHECK(artifact_sha256~'^[0-9a-f]{64}$'),
 byte_size bigint NOT NULL CHECK(byte_size BETWEEN 1 AND 536870912),
 object_id uuid NOT NULL,
 object_version text NOT NULL CHECK(length(object_version) BETWEEN 1 AND 200),
 export_receipt jsonb NOT NULL CHECK(jsonb_typeof(export_receipt)='object'),
 export_receipt_sha256 text NOT NULL CHECK(export_receipt_sha256~'^[0-9a-f]{64}$'),
 readback_sha256 text NOT NULL CHECK(readback_sha256~'^[0-9a-f]{64}$'),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 CHECK(artifact_sha256=readback_sha256),
 UNIQUE(production_id,manuscript_revision_id,artifact_sha256),
 UNIQUE(production_id,manuscript_revision_id,operation_request_id)
);
CREATE TABLE transcript_core.written_delivery_package_artifacts_v1 (
 package_id uuid NOT NULL REFERENCES transcript_core.written_delivery_packages_v1(package_id) ON DELETE RESTRICT,
 asset_id uuid NOT NULL REFERENCES transcript_core.assets(id) ON DELETE RESTRICT,
 artifact_role text NOT NULL CHECK(artifact_role='written_pdf'),
 artifact_sha256 text NOT NULL CHECK(artifact_sha256~'^[0-9a-f]{64}$'),
 byte_size bigint NOT NULL CHECK(byte_size BETWEEN 1 AND 536870912),
 export_receipt_sha256 text NOT NULL CHECK(export_receipt_sha256~'^[0-9a-f]{64}$'),
 readback_sha256 text NOT NULL CHECK(readback_sha256~'^[0-9a-f]{64}$'),
 PRIMARY KEY(package_id,artifact_role),
 UNIQUE(asset_id),
 CHECK(artifact_sha256=readback_sha256)
);
ALTER TABLE transcript_core.written_delivery_packages_v1 ENABLE ROW LEVEL SECURITY;
ALTER TABLE transcript_core.written_delivery_package_artifacts_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON transcript_core.written_delivery_packages_v1,
 transcript_core.written_delivery_package_artifacts_v1 FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION transcript_core.reject_written_delivery_mutation_v1()
RETURNS trigger LANGUAGE plpgsql SET search_path TO pg_catalog AS $written_immutable$
BEGIN
 RAISE EXCEPTION 'native written export receipts are immutable' USING ERRCODE='55000';
END
$written_immutable$;
CREATE TRIGGER written_delivery_package_immutable_v1
 BEFORE UPDATE OR DELETE ON transcript_core.written_delivery_packages_v1
 FOR EACH ROW EXECUTE FUNCTION transcript_core.reject_written_delivery_mutation_v1();
CREATE TRIGGER written_delivery_artifact_immutable_v1
 BEFORE UPDATE OR DELETE ON transcript_core.written_delivery_package_artifacts_v1
 FOR EACH ROW EXECUTE FUNCTION transcript_core.reject_written_delivery_mutation_v1();
REVOKE ALL ON FUNCTION transcript_core.reject_written_delivery_mutation_v1()
 FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION transcript_core.complete_verified_written_export_v1(
 p_production uuid,p_revision uuid,p_object uuid,p_object_version text,
 p_source_revision_sha256 text,p_unit_snapshot_sha256 text,
 p_pdf_sha256 text,p_pdf_byte_size bigint,p_readback_sha256 text,
 p_export_receipt jsonb,p_request_id uuid
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER
SET search_path TO pg_catalog AS $written_complete$
DECLARE uid uuid; claims jsonb; sid uuid; exp_epoch bigint; workspace uuid;
 source_asset transcript_core.assets%ROWTYPE; revision transcript_core.manuscript_revisions%ROWTYPE;
 obj storage.objects%ROWTYPE; asset_id uuid; units_sha text; receipt_sha text; v_package_id uuid;
 prior transcript_core.written_delivery_packages_v1%ROWTYPE; package_id uuid;
BEGIN
 IF p_production IS NULL OR p_revision IS NULL OR p_object IS NULL
  OR p_request_id IS NULL OR p_source_revision_sha256 !~ '^[0-9a-f]{64}$'
  OR p_unit_snapshot_sha256 !~ '^[0-9a-f]{64}$'
  OR p_pdf_sha256 !~ '^[0-9a-f]{64}$' OR p_readback_sha256 IS DISTINCT FROM p_pdf_sha256
  OR p_pdf_byte_size IS NULL OR p_pdf_byte_size NOT BETWEEN 1 AND 536870912
  OR jsonb_typeof(p_export_receipt) IS DISTINCT FROM 'object'
  OR p_export_receipt->'publication_approved' IS DISTINCT FROM 'false'::jsonb
 THEN RAISE EXCEPTION 'exact private written export evidence required' USING ERRCODE='22023'; END IF;

 uid:=auth.uid(); claims:=auth.jwt();
 IF uid IS NULL OR claims->>'role' IS DISTINCT FROM 'authenticated'
  OR coalesce(claims->>'is_anonymous','true')<>'false'
  OR coalesce(claims->>'session_id','') !~ '^[a-f0-9-]{36}$'
  OR coalesce(claims->>'exp','') !~ '^[0-9]{1,12}$'
 THEN RAISE EXCEPTION 'current signed manuscript session required' USING ERRCODE='42501'; END IF;
 sid:=(claims->>'session_id')::uuid; exp_epoch:=(claims->>'exp')::bigint;
 IF exp_epoch<=extract(epoch FROM clock_timestamp()) THEN
  RAISE EXCEPTION 'current signed manuscript session required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM auth.users u JOIN auth.sessions s ON s.user_id=u.id
 WHERE u.id=uid AND s.id=sid AND u.deleted_at IS NULL
  AND u.email_confirmed_at IS NOT NULL
  AND (u.banned_until IS NULL OR u.banned_until<=clock_timestamp())
  AND (s.not_after IS NULL OR s.not_after>clock_timestamp()) FOR SHARE OF u,s;
 IF NOT FOUND THEN RAISE EXCEPTION 'current signed manuscript session required' USING ERRCODE='42501'; END IF;

 SELECT p.workspace_id INTO workspace FROM transcript_core.productions p
 WHERE p.id=p_production AND p.status<>'archived' FOR UPDATE;
 IF workspace IS NULL THEN RAISE EXCEPTION 'current manuscript production required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM transcript_core.workspace_memberships m
 WHERE m.workspace_id=workspace AND m.user_id=uid AND m.role IN ('owner','editor') FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'current manuscript editor required' USING ERRCODE='42501'; END IF;
 SELECT mr.* INTO revision FROM transcript_core.manuscript_revisions mr
 JOIN transcript_core.production_sources ps ON ps.production_id=p_production
  AND ps.manuscript_revision_id=mr.id AND ps.script_revision_id IS NULL
 JOIN transcript_core.manuscript_documents md ON md.id=mr.manuscript_document_id
 WHERE mr.id=p_revision AND md.workspace_id=workspace
  AND mr.content_hash=p_source_revision_sha256 FOR SHARE OF mr,ps,md;
 IF revision.id IS NULL THEN RAISE EXCEPTION 'selected native manuscript revision changed' USING ERRCODE='23514'; END IF;
 SELECT a.* INTO source_asset FROM transcript_core.assets a
 WHERE a.id=revision.source_asset_id AND a.workspace_id=workspace
  AND a.provenance_class='manuscript_source'
  AND a.storage_bucket='transcript-core-script-sources' FOR SHARE;
 IF source_asset.id IS NULL THEN RAISE EXCEPTION 'native manuscript source asset unavailable' USING ERRCODE='23514'; END IF;

 SELECT encode(sha256(convert_to(coalesce(jsonb_agg(jsonb_build_object(
   'sequence',n.sequence,'kind',n.unit_kind,'chapterKey',n.chapter_key,
   'chapterTitle',n.chapter_title,'povKey',n.pov_key,'povDisplayName',n.pov_display_name,
   'text',n.text,'sourceAnchor',n.source_anchor) ORDER BY n.sequence)::text,'[]'),'UTF8')),'hex')
 INTO units_sha FROM transcript_core.narration_units n
 WHERE n.manuscript_revision_id=p_revision;
 IF units_sha IS DISTINCT FROM p_unit_snapshot_sha256 THEN
  RAISE EXCEPTION 'native written export does not match ordered manuscript units' USING ERRCODE='23514'; END IF;
 obj:=transcript_core.require_verified_written_object_v1(workspace,p_object,p_object_version,p_pdf_byte_size);
 receipt_sha:=encode(sha256(convert_to(p_export_receipt::text,'UTF8')),'hex');
 IF p_export_receipt->>'productionId' IS DISTINCT FROM p_production::text
  OR p_export_receipt->>'manuscriptRevisionId' IS DISTINCT FROM p_revision::text
  OR p_export_receipt->>'sourceRevisionSha256' IS DISTINCT FROM p_source_revision_sha256
  OR p_export_receipt->>'unitSnapshotSha256' IS DISTINCT FROM units_sha
  OR p_export_receipt->>'pdfSha256' IS DISTINCT FROM p_pdf_sha256
  OR p_export_receipt->>'byteSize' IS DISTINCT FROM p_pdf_byte_size::text
  OR p_export_receipt->>'objectId' IS DISTINCT FROM p_object::text
  OR p_export_receipt->>'objectVersion' IS DISTINCT FROM p_object_version
 THEN RAISE EXCEPTION 'written export receipt identity mismatch' USING ERRCODE='23514'; END IF;
 SELECT * INTO prior FROM transcript_core.written_delivery_packages_v1
 WHERE production_id=p_production AND manuscript_revision_id=p_revision
  AND operation_request_id=p_request_id;
 IF prior.package_id IS NOT NULL THEN
  IF prior.artifact_sha256 IS DISTINCT FROM p_pdf_sha256
   OR prior.source_revision_sha256 IS DISTINCT FROM p_source_revision_sha256
   OR prior.unit_snapshot_sha256 IS DISTINCT FROM units_sha
   OR prior.asset_id IS DISTINCT FROM (
    SELECT a.id FROM transcript_core.assets a
    WHERE a.workspace_id=workspace AND a.storage_bucket=obj.bucket_id AND a.storage_path=obj.name)
   OR prior.export_receipt_sha256 IS DISTINCT FROM receipt_sha
   OR prior.object_id IS DISTINCT FROM p_object OR prior.object_version IS DISTINCT FROM p_object_version
  THEN RAISE EXCEPTION 'conflicting written export replay' USING ERRCODE='23505'; END IF;
  RETURN jsonb_build_object('contractVersion','transcript_core_written_delivery_v1',
   'packageId',prior.package_id,'assetId',prior.asset_id,'alreadyExists',true);
 END IF;

 INSERT INTO transcript_core.assets(workspace_id,provenance_class,storage_bucket,storage_path,
  content_hash,mime_type,byte_size)
 VALUES(workspace,'written_export',obj.bucket_id,obj.name,p_pdf_sha256,'application/pdf',p_pdf_byte_size)
 ON CONFLICT(workspace_id,storage_bucket,storage_path) DO NOTHING;
 SELECT a.id INTO asset_id FROM transcript_core.assets a
 WHERE a.workspace_id=workspace AND a.storage_bucket=obj.bucket_id AND a.storage_path=obj.name
  AND a.provenance_class='written_export' AND a.content_hash=p_pdf_sha256
  AND a.mime_type='application/pdf' AND a.byte_size=p_pdf_byte_size FOR SHARE;
 IF asset_id IS NULL THEN RAISE EXCEPTION 'existing Storage asset conflicts with written PDF' USING ERRCODE='23505'; END IF;
 INSERT INTO transcript_core.written_delivery_packages_v1(
  operation_request_id,workspace_id,production_id,manuscript_revision_id,source_revision_sha256,
  unit_snapshot_sha256,asset_id,artifact_sha256,byte_size,object_id,object_version,
  export_receipt,export_receipt_sha256,readback_sha256)
 VALUES(p_request_id,workspace,p_production,p_revision,p_source_revision_sha256,units_sha,
  asset_id,p_pdf_sha256,p_pdf_byte_size,p_object,p_object_version,p_export_receipt,
  receipt_sha,p_readback_sha256)
 RETURNING package_id INTO v_package_id;
 INSERT INTO transcript_core.written_delivery_package_artifacts_v1(
  package_id,asset_id,artifact_role,artifact_sha256,byte_size,export_receipt_sha256,readback_sha256)
 VALUES(v_package_id,asset_id,'written_pdf',p_pdf_sha256,p_pdf_byte_size,receipt_sha,p_readback_sha256);
 RETURN jsonb_build_object('contractVersion','transcript_core_written_delivery_v1',
  'packageId',v_package_id,'assetId',asset_id,'exportReceiptSha256',receipt_sha,'alreadyExists',false);
END
$written_complete$;

CREATE FUNCTION transcript_core_callback_v1.private_complete_verified_written_export_v1(
 p_production uuid,p_revision uuid,p_object uuid,p_object_version text,
 p_source_revision_sha256 text,p_unit_snapshot_sha256 text,
 p_pdf_sha256 text,p_pdf_byte_size bigint,p_readback_sha256 text,
 p_export_receipt jsonb,p_request_id uuid
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path TO pg_catalog AS $private_written$
BEGIN
 IF session_user<>'transcript_core_private_callback_runtime_v1' THEN
  RAISE EXCEPTION 'dedicated private callback runtime required' USING ERRCODE='42501'; END IF;
 RETURN transcript_core.complete_verified_written_export_v1(
  p_production,p_revision,p_object,p_object_version,p_source_revision_sha256,
  p_unit_snapshot_sha256,p_pdf_sha256,p_pdf_byte_size,p_readback_sha256,
  p_export_receipt,p_request_id);
END
$private_written$;
REVOKE ALL ON FUNCTION transcript_core_callback_v1.private_complete_verified_written_export_v1(
 uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb,uuid)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1;
GRANT EXECUTE ON FUNCTION transcript_core_callback_v1.private_complete_verified_written_export_v1(
 uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb,uuid)
 TO transcript_core_private_callback_executor_v1;

-- One shared package-source view keeps downstream Radio consumers independent
-- of the audio package table for written PDF realizations.
CREATE VIEW titus.radio_verified_artifact_packages_v1 AS
 SELECT b.delivery_package_id AS package_id,b.asset_id,b.artifact_role,
  b.artifact_sha256,b.byte_size,b.source_master_sha256,b.export_receipt_sha256
 FROM transcript_core.delivery_package_artifacts b
 UNION ALL
 SELECT b.package_id,b.asset_id,b.artifact_role,b.artifact_sha256,b.byte_size,
  NULL::text AS source_master_sha256,b.export_receipt_sha256
 FROM transcript_core.written_delivery_package_artifacts_v1 b;
REVOKE ALL ON titus.radio_verified_artifact_packages_v1 FROM PUBLIC,anon,authenticated,service_role;

ALTER TABLE titus.radio_verified_artifact_admissions_v1
 ALTER COLUMN source_master_sha256 DROP NOT NULL,
 ADD COLUMN source_revision_sha256 text,
 ADD CONSTRAINT radio_written_revision_hash_shape_v1 CHECK (
  (artifact_role='listening_mp3' AND source_master_sha256 IS NOT NULL AND source_revision_sha256 IS NULL)
  OR (artifact_role='written_pdf' AND source_master_sha256 IS NULL
      AND source_revision_sha256~'^[0-9a-f]{64}$')
 ),
 ADD CONSTRAINT radio_written_package_fk_v1 FOREIGN KEY(written_delivery_package_id)
  REFERENCES transcript_core.written_delivery_packages_v1(package_id) ON DELETE RESTRICT;


-- Radio consumes the native PDF package only after the trusted callback
-- confirms its independent institutional Work/Expression/Manifestation map.
CREATE FUNCTION transcript_core_callback_v1.private_admit_radio_written_pdf_v1(
 p_ledger uuid,p_production uuid,p_revision uuid,
 p_work uuid,p_expression uuid,p_manifestation uuid,p_request_id uuid,
 p_object uuid,p_object_version text,p_source_revision_sha256 text,
 p_unit_snapshot_sha256 text,p_pdf_sha256 text,p_pdf_byte_size bigint,
 p_readback_sha256 text,p_export_receipt jsonb
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path TO pg_catalog AS $radio_written_callback$
DECLARE binding titus.radio_transcript_source_bindings_v1%ROWTYPE;
 native_receipt jsonb; package_id uuid; asset_id uuid; receipt_sha text;
 package transcript_core.written_delivery_packages_v1%ROWTYPE;
 admission titus.radio_verified_artifact_admissions_v1%ROWTYPE; verify_receipt jsonb;
BEGIN
 IF session_user<>'transcript_core_private_callback_runtime_v1' THEN
  RAISE EXCEPTION 'dedicated private callback runtime required' USING ERRCODE='42501'; END IF;
 IF p_ledger IS NULL OR p_production IS NULL OR p_revision IS NULL
  OR p_work IS NULL OR p_expression IS NULL OR p_manifestation IS NULL
  OR p_request_id IS NULL OR p_object IS NULL
  OR p_source_revision_sha256 !~ '^[0-9a-f]{64}$'
  OR p_unit_snapshot_sha256 !~ '^[0-9a-f]{64}$'
  OR p_pdf_sha256 !~ '^[0-9a-f]{64}$'
  OR p_readback_sha256 IS DISTINCT FROM p_pdf_sha256
 THEN RAISE EXCEPTION 'exact written Edition export admission required' USING ERRCODE='22023'; END IF;

 SELECT * INTO binding FROM titus.radio_transcript_source_bindings_v1 b
 WHERE b.ledger_id=p_ledger AND b.production_id=p_production
  AND b.manuscript_revision_id=p_revision AND b.work_id=p_work
  AND b.expression_id=p_expression AND b.manifestation_id=p_manifestation
 FOR SHARE;
 IF binding.binding_id IS NULL THEN
  RAISE EXCEPTION 'current institutional WEM source binding required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM wnph.historical_works w
 JOIN wnph.expressions e ON e.id=p_expression AND e.work_id=w.id
 JOIN wnph.expression_manifestations em ON em.expression_id=e.id AND em.manifestation_id=p_manifestation
 JOIN wnph.manifestations m ON m.id=p_manifestation AND m.status='established'
 WHERE w.id=p_work FOR SHARE OF w,e,em,m;
 IF NOT FOUND THEN RAISE EXCEPTION 'exact canonical WEM correspondence required' USING ERRCODE='42501'; END IF;

 native_receipt:=transcript_core_callback_v1.private_complete_verified_written_export_v1(
  p_production,p_revision,p_object,p_object_version,p_source_revision_sha256,
  p_unit_snapshot_sha256,p_pdf_sha256,p_pdf_byte_size,p_readback_sha256,
  p_export_receipt,p_request_id);
 package_id:=(native_receipt->>'packageId')::uuid;
 asset_id:=(native_receipt->>'assetId')::uuid;
 IF package_id IS NULL OR asset_id IS NULL THEN
  RAISE EXCEPTION 'native Transcript Core written package missing' USING ERRCODE='23514'; END IF;
 SELECT * INTO STRICT package FROM transcript_core.written_delivery_packages_v1 p
 WHERE p.package_id=package_id AND p.production_id=p_production
  AND p.manuscript_revision_id=p_revision AND p.asset_id=asset_id
  AND p.source_revision_sha256=p_source_revision_sha256
  AND p.unit_snapshot_sha256=p_unit_snapshot_sha256
  AND p.artifact_sha256=p_pdf_sha256 AND p.readback_sha256=p_pdf_sha256
  AND p.export_receipt_sha256=native_receipt->>'exportReceiptSha256'
 FOR SHARE;
 PERFORM 1 FROM transcript_core.written_delivery_package_artifacts_v1 a
 JOIN transcript_core.assets x ON x.id=a.asset_id
 WHERE a.package_id=package_id AND a.asset_id=asset_id
  AND a.artifact_role='written_pdf' AND a.artifact_sha256=p_pdf_sha256
  AND a.readback_sha256=p_pdf_sha256 AND a.byte_size=p_pdf_byte_size
  AND x.workspace_id=package.workspace_id AND x.provenance_class='written_export'
  AND x.storage_bucket='transcript-core-generated-renders'
  AND x.content_hash=p_pdf_sha256 AND x.mime_type='application/pdf'
  AND x.byte_size=p_pdf_byte_size
 FOR SHARE OF a,x;
 IF NOT FOUND THEN RAISE EXCEPTION 'native written PDF asset correspondence required' USING ERRCODE='23514'; END IF;

 receipt_sha:=encode(sha256(convert_to(native_receipt::text,'UTF8')),'hex');
 verify_receipt:=jsonb_build_object('contractVersion','titus_radio_written_artifact_verified_v1',
  'sourceBindingId',binding.binding_id,'writtenPackageId',package_id,'assetId',asset_id,
  'workId',p_work,'expressionId',p_expression,'manifestationId',p_manifestation,
  'sourceRevisionSha256',p_source_revision_sha256,'unitSnapshotSha256',p_unit_snapshot_sha256,
  'artifactSha256',p_pdf_sha256,'byteSize',p_pdf_byte_size,'readbackSha256',p_readback_sha256,
  'exportReceiptSha256',package.export_receipt_sha256,'nativeReceiptSha256',receipt_sha,
  'publication_approved',false);
 SELECT * INTO admission FROM titus.radio_verified_artifact_admissions_v1 a
 WHERE a.admission_key='radio-written-request:'||p_request_id::text;
 IF admission.admission_id IS NOT NULL THEN
  IF admission.work_id IS DISTINCT FROM p_work
   OR admission.expression_id IS DISTINCT FROM p_expression
   OR admission.manifestation_id IS DISTINCT FROM p_manifestation
   OR admission.written_delivery_package_id IS DISTINCT FROM package_id
   OR admission.asset_id IS DISTINCT FROM asset_id
   OR admission.artifact_sha256 IS DISTINCT FROM p_pdf_sha256
   OR admission.source_revision_sha256 IS DISTINCT FROM p_source_revision_sha256
   OR admission.export_receipt_sha256 IS DISTINCT FROM package.export_receipt_sha256
   OR admission.readback_sha256 IS DISTINCT FROM p_readback_sha256
   OR admission.verification_receipt_sha256 IS DISTINCT FROM encode(sha256(convert_to(verify_receipt::text,'UTF8')),'hex')
  THEN RAISE EXCEPTION 'conflicting written artifact replay' USING ERRCODE='23505'; END IF;
  RETURN jsonb_build_object('contractVersion','titus_radio_verified_artifact_admission_v1',
   'admissionId',admission.admission_id,'alreadyExists',true,'publication_approved',false);
 END IF;
 INSERT INTO titus.radio_verified_artifact_admissions_v1(
  admission_key,work_id,expression_id,manifestation_id,delivery_package_id,
  written_delivery_package_id,asset_id,artifact_role,artifact_sha256,byte_size,
  source_master_sha256,source_revision_sha256,export_receipt_sha256,readback_sha256,
  verification_receipt_sha256,verified_at,source_job_id,source_job_attempt,
  source_worker_id,source_assignment_revision,completion_receipt_sha256)
 VALUES('radio-written-request:'||p_request_id::text,p_work,p_expression,p_manifestation,
  NULL,package_id,asset_id,'written_pdf',p_pdf_sha256,p_pdf_byte_size,NULL,
  p_source_revision_sha256,package.export_receipt_sha256,p_readback_sha256,
  encode(sha256(convert_to(verify_receipt::text,'UTF8')),'hex'),clock_timestamp(),
  NULL,NULL,NULL,NULL,NULL)
 RETURNING * INTO admission;
 RETURN jsonb_build_object('contractVersion','titus_radio_verified_artifact_admission_v1',
  'admissionId',admission.admission_id,'alreadyExists',false,'publication_approved',false);
END
$radio_written_callback$;
REVOKE ALL ON FUNCTION transcript_core_callback_v1.private_admit_radio_written_pdf_v1(
 uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1;
GRANT EXECUTE ON FUNCTION transcript_core_callback_v1.private_admit_radio_written_pdf_v1(
 uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb)
 TO transcript_core_private_callback_executor_v1;

  OR (claims->>'exp')::bigint<=extract(epoch FROM statement_timestamp()) THEN RETURN false; END IF;
 sid:=(claims->>'session_id')::uuid;
 w:=split_part(p_name,'/',1)::uuid; p:=split_part(p_name,'/',2)::uuid;
 RETURN EXISTS(
  SELECT 1 FROM auth.users u JOIN auth.sessions s ON s.user_id=u.id
  JOIN transcript_core.workspace_memberships wm ON wm.user_id=u.id
  JOIN transcript_core.productions pr ON pr.id=p AND pr.workspace_id=wm.workspace_id
  JOIN transcript_core.production_sources ps ON ps.production_id=pr.id
  JOIN transcript_core.manuscript_revisions mr ON mr.id=ps.manuscript_revision_id
  JOIN transcript_core.manuscript_documents md ON md.id=mr.manuscript_document_id
  JOIN transcript_core.assets source ON source.id=mr.source_asset_id
  JOIN storage.buckets b ON b.id=p_bucket AND b.public IS FALSE
  WHERE u.id=uid AND u.deleted_at IS NULL AND u.email_confirmed_at IS NOT NULL
   AND (u.banned_until IS NULL OR u.banned_until<=statement_timestamp())
   AND s.id=sid AND (s.not_after IS NULL OR s.not_after>statement_timestamp())
   AND wm.workspace_id=w AND wm.role IN ('owner','editor') AND pr.status<>'archived'
   AND ps.script_revision_id IS NULL AND md.workspace_id=w
   AND source.workspace_id=w AND source.provenance_class='manuscript_source'
   AND source.storage_bucket='transcript-core-script-sources'
 );
END
$written_upload$;
REVOKE ALL ON FUNCTION transcript_core.written_render_storage_authorized_self_v1(text,text)
 FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION transcript_core.written_render_storage_authorized_self_v1(text,text)
 TO authenticated;

CREATE POLICY transcript_core_written_render_insert_v1 ON storage.objects
 FOR INSERT TO authenticated WITH CHECK (
  transcript_core.written_render_storage_authorized_self_v1(bucket_id,name));
CREATE POLICY transcript_core_written_render_read_guard_v1 ON storage.objects
 AS RESTRICTIVE FOR SELECT TO authenticated USING (
  bucket_id IS DISTINCT FROM 'transcript-core-generated-renders'
  OR split_part(name,'/',3) IS DISTINCT FROM 'written'
  OR transcript_core.written_render_storage_authorized_self_v1(bucket_id,name));
CREATE POLICY transcript_core_written_render_update_guard_v1 ON storage.objects
 AS RESTRICTIVE FOR UPDATE TO authenticated USING (
  bucket_id IS DISTINCT FROM 'transcript-core-generated-renders'
  OR split_part(name,'/',3) IS DISTINCT FROM 'written')
 WITH CHECK (
  bucket_id IS DISTINCT FROM 'transcript-core-generated-renders'
  OR split_part(name,'/',3) IS DISTINCT FROM 'written');
CREATE POLICY transcript_core_written_render_delete_guard_v1 ON storage.objects
 AS RESTRICTIVE FOR DELETE TO authenticated USING (
  bucket_id IS DISTINCT FROM 'transcript-core-generated-renders'
  OR split_part(name,'/',3) IS DISTINCT FROM 'written');

CREATE TABLE transcript_core.written_delivery_packages_v1 (
 package_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 operation_request_id uuid NOT NULL,
 workspace_id uuid NOT NULL REFERENCES transcript_core.workspaces(id) ON DELETE RESTRICT,
 production_id uuid NOT NULL REFERENCES transcript_core.productions(id) ON DELETE RESTRICT,
 manuscript_revision_id uuid NOT NULL REFERENCES transcript_core.manuscript_revisions(id) ON DELETE RESTRICT,
 source_revision_sha256 text NOT NULL CHECK(source_revision_sha256~'^[0-9a-f]{64}$'),
 unit_snapshot_sha256 text NOT NULL CHECK(unit_snapshot_sha256~'^[0-9a-f]{64}$'),
 asset_id uuid NOT NULL REFERENCES transcript_core.assets(id) ON DELETE RESTRICT,
 artifact_sha256 text NOT NULL CHECK(artifact_sha256~'^[0-9a-f]{64}$'),
 byte_size bigint NOT NULL CHECK(byte_size BETWEEN 1 AND 536870912),
 object_id uuid NOT NULL,
 object_version text NOT NULL CHECK(length(object_version) BETWEEN 1 AND 200),
 export_receipt jsonb NOT NULL CHECK(jsonb_typeof(export_receipt)='object'),
 export_receipt_sha256 text NOT NULL CHECK(export_receipt_sha256~'^[0-9a-f]{64}$'),
 readback_sha256 text NOT NULL CHECK(readback_sha256~'^[0-9a-f]{64}$'),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 CHECK(artifact_sha256=readback_sha256),
 UNIQUE(production_id,manuscript_revision_id,artifact_sha256),
 UNIQUE(production_id,manuscript_revision_id,operation_request_id)
);
CREATE TABLE transcript_core.written_delivery_package_artifacts_v1 (
 package_id uuid NOT NULL REFERENCES transcript_core.written_delivery_packages_v1(package_id) ON DELETE RESTRICT,
 asset_id uuid NOT NULL REFERENCES transcript_core.assets(id) ON DELETE RESTRICT,
 artifact_role text NOT NULL CHECK(artifact_role='written_pdf'),
 artifact_sha256 text NOT NULL CHECK(artifact_sha256~'^[0-9a-f]{64}$'),
 byte_size bigint NOT NULL CHECK(byte_size BETWEEN 1 AND 536870912),
 export_receipt_sha256 text NOT NULL CHECK(export_receipt_sha256~'^[0-9a-f]{64}$'),
 readback_sha256 text NOT NULL CHECK(readback_sha256~'^[0-9a-f]{64}$'),
 PRIMARY KEY(package_id,artifact_role),
 UNIQUE(asset_id),
 CHECK(artifact_sha256=readback_sha256)
);
ALTER TABLE transcript_core.written_delivery_packages_v1 ENABLE ROW LEVEL SECURITY;
ALTER TABLE transcript_core.written_delivery_package_artifacts_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON transcript_core.written_delivery_packages_v1,
 transcript_core.written_delivery_package_artifacts_v1 FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION transcript_core.reject_written_delivery_mutation_v1()
RETURNS trigger LANGUAGE plpgsql SET search_path TO pg_catalog AS $written_immutable$
BEGIN
 RAISE EXCEPTION 'native written export receipts are immutable' USING ERRCODE='55000';
END
$written_immutable$;
CREATE TRIGGER written_delivery_package_immutable_v1
 BEFORE UPDATE OR DELETE ON transcript_core.written_delivery_packages_v1
 FOR EACH ROW EXECUTE FUNCTION transcript_core.reject_written_delivery_mutation_v1();
CREATE TRIGGER written_delivery_artifact_immutable_v1
 BEFORE UPDATE OR DELETE ON transcript_core.written_delivery_package_artifacts_v1
 FOR EACH ROW EXECUTE FUNCTION transcript_core.reject_written_delivery_mutation_v1();
REVOKE ALL ON FUNCTION transcript_core.reject_written_delivery_mutation_v1()
 FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION transcript_core.complete_verified_written_export_v1(
 p_production uuid,p_revision uuid,p_object uuid,p_object_version text,
 p_source_revision_sha256 text,p_unit_snapshot_sha256 text,
 p_pdf_sha256 text,p_pdf_byte_size bigint,p_readback_sha256 text,
 p_export_receipt jsonb,p_request_id uuid
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER
SET search_path TO pg_catalog AS $written_complete$
DECLARE uid uuid; claims jsonb; sid uuid; exp_epoch bigint; workspace uuid;
 source_asset transcript_core.assets%ROWTYPE; revision transcript_core.manuscript_revisions%ROWTYPE;
 obj storage.objects%ROWTYPE; asset_id uuid; units_sha text; receipt_sha text; v_package_id uuid;
 prior transcript_core.written_delivery_packages_v1%ROWTYPE; package_id uuid;
BEGIN
 IF p_production IS NULL OR p_revision IS NULL OR p_object IS NULL
  OR p_request_id IS NULL OR p_source_revision_sha256 !~ '^[0-9a-f]{64}$'
  OR p_unit_snapshot_sha256 !~ '^[0-9a-f]{64}$'
  OR p_pdf_sha256 !~ '^[0-9a-f]{64}$' OR p_readback_sha256 IS DISTINCT FROM p_pdf_sha256
  OR p_pdf_byte_size IS NULL OR p_pdf_byte_size NOT BETWEEN 1 AND 536870912
  OR jsonb_typeof(p_export_receipt) IS DISTINCT FROM 'object'
  OR p_export_receipt->'publication_approved' IS DISTINCT FROM 'false'::jsonb
 THEN RAISE EXCEPTION 'exact private written export evidence required' USING ERRCODE='22023'; END IF;

 uid:=auth.uid(); claims:=auth.jwt();
 IF uid IS NULL OR claims->>'role' IS DISTINCT FROM 'authenticated'
  OR coalesce(claims->>'is_anonymous','true')<>'false'
  OR coalesce(claims->>'session_id','') !~ '^[a-f0-9-]{36}$'
  OR coalesce(claims->>'exp','') !~ '^[0-9]{1,12}$'
 THEN RAISE EXCEPTION 'current signed manuscript session required' USING ERRCODE='42501'; END IF;
 sid:=(claims->>'session_id')::uuid; exp_epoch:=(claims->>'exp')::bigint;
 IF exp_epoch<=extract(epoch FROM clock_timestamp()) THEN
  RAISE EXCEPTION 'current signed manuscript session required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM auth.users u JOIN auth.sessions s ON s.user_id=u.id
 WHERE u.id=uid AND s.id=sid AND u.deleted_at IS NULL
  AND u.email_confirmed_at IS NOT NULL
  AND (u.banned_until IS NULL OR u.banned_until<=clock_timestamp())
  AND (s.not_after IS NULL OR s.not_after>clock_timestamp()) FOR SHARE OF u,s;
 IF NOT FOUND THEN RAISE EXCEPTION 'current signed manuscript session required' USING ERRCODE='42501'; END IF;

 SELECT p.workspace_id INTO workspace FROM transcript_core.productions p
 WHERE p.id=p_production AND p.status<>'archived' FOR UPDATE;
 IF workspace IS NULL THEN RAISE EXCEPTION 'current manuscript production required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM transcript_core.workspace_memberships m
 WHERE m.workspace_id=workspace AND m.user_id=uid AND m.role IN ('owner','editor') FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'current manuscript editor required' USING ERRCODE='42501'; END IF;
 SELECT mr.* INTO revision FROM transcript_core.manuscript_revisions mr
 JOIN transcript_core.production_sources ps ON ps.production_id=p_production
  AND ps.manuscript_revision_id=mr.id AND ps.script_revision_id IS NULL
 JOIN transcript_core.manuscript_documents md ON md.id=mr.manuscript_document_id
 WHERE mr.id=p_revision AND md.workspace_id=workspace
  AND mr.content_hash=p_source_revision_sha256 FOR SHARE OF mr,ps,md;
 IF revision.id IS NULL THEN RAISE EXCEPTION 'selected native manuscript revision changed' USING ERRCODE='23514'; END IF;
 SELECT a.* INTO source_asset FROM transcript_core.assets a
 WHERE a.id=revision.source_asset_id AND a.workspace_id=workspace
  AND a.provenance_class='manuscript_source'
  AND a.storage_bucket='transcript-core-script-sources' FOR SHARE;
 IF source_asset.id IS NULL THEN RAISE EXCEPTION 'native manuscript source asset unavailable' USING ERRCODE='23514'; END IF;

 SELECT encode(sha256(convert_to(coalesce(jsonb_agg(jsonb_build_object(
   'sequence',n.sequence,'kind',n.unit_kind,'chapterKey',n.chapter_key,
   'chapterTitle',n.chapter_title,'povKey',n.pov_key,'povDisplayName',n.pov_display_name,
   'text',n.text,'sourceAnchor',n.source_anchor) ORDER BY n.sequence)::text,'[]'),'UTF8')),'hex')
 INTO units_sha FROM transcript_core.narration_units n
 WHERE n.manuscript_revision_id=p_revision;
 IF units_sha IS DISTINCT FROM p_unit_snapshot_sha256 THEN
  RAISE EXCEPTION 'native written export does not match ordered manuscript units' USING ERRCODE='23514'; END IF;
 obj:=transcript_core.require_verified_written_object_v1(workspace,p_object,p_object_version,p_pdf_byte_size);
 receipt_sha:=encode(sha256(convert_to(p_export_receipt::text,'UTF8')),'hex');
 IF p_export_receipt->>'productionId' IS DISTINCT FROM p_production::text
  OR p_export_receipt->>'manuscriptRevisionId' IS DISTINCT FROM p_revision::text
  OR p_export_receipt->>'sourceRevisionSha256' IS DISTINCT FROM p_source_revision_sha256
  OR p_export_receipt->>'unitSnapshotSha256' IS DISTINCT FROM units_sha
  OR p_export_receipt->>'pdfSha256' IS DISTINCT FROM p_pdf_sha256
  OR p_export_receipt->>'byteSize' IS DISTINCT FROM p_pdf_byte_size::text
  OR p_export_receipt->>'objectId' IS DISTINCT FROM p_object::text
  OR p_export_receipt->>'objectVersion' IS DISTINCT FROM p_object_version
 THEN RAISE EXCEPTION 'written export receipt identity mismatch' USING ERRCODE='23514'; END IF;
 SELECT * INTO prior FROM transcript_core.written_delivery_packages_v1
 WHERE production_id=p_production AND manuscript_revision_id=p_revision
  AND operation_request_id=p_request_id;
 IF prior.package_id IS NOT NULL THEN
  IF prior.artifact_sha256 IS DISTINCT FROM p_pdf_sha256
   OR prior.source_revision_sha256 IS DISTINCT FROM p_source_revision_sha256
   OR prior.unit_snapshot_sha256 IS DISTINCT FROM units_sha
   OR prior.asset_id IS DISTINCT FROM (
    SELECT a.id FROM transcript_core.assets a
    WHERE a.workspace_id=workspace AND a.storage_bucket=obj.bucket_id AND a.storage_path=obj.name)
   OR prior.export_receipt_sha256 IS DISTINCT FROM receipt_sha
   OR prior.object_id IS DISTINCT FROM p_object OR prior.object_version IS DISTINCT FROM p_object_version
  THEN RAISE EXCEPTION 'conflicting written export replay' USING ERRCODE='23505'; END IF;
  RETURN jsonb_build_object('contractVersion','transcript_core_written_delivery_v1',
   'packageId',prior.package_id,'assetId',prior.asset_id,'alreadyExists',true);
 END IF;

 INSERT INTO transcript_core.assets(workspace_id,provenance_class,storage_bucket,storage_path,
  content_hash,mime_type,byte_size)
 VALUES(workspace,'written_export',obj.bucket_id,obj.name,p_pdf_sha256,'application/pdf',p_pdf_byte_size)
 ON CONFLICT(workspace_id,storage_bucket,storage_path) DO NOTHING;
 SELECT a.id INTO asset_id FROM transcript_core.assets a
 WHERE a.workspace_id=workspace AND a.storage_bucket=obj.bucket_id AND a.storage_path=obj.name
  AND a.provenance_class='written_export' AND a.content_hash=p_pdf_sha256
  AND a.mime_type='application/pdf' AND a.byte_size=p_pdf_byte_size FOR SHARE;
 IF asset_id IS NULL THEN RAISE EXCEPTION 'existing Storage asset conflicts with written PDF' USING ERRCODE='23505'; END IF;
 INSERT INTO transcript_core.written_delivery_packages_v1(
  operation_request_id,workspace_id,production_id,manuscript_revision_id,source_revision_sha256,
  unit_snapshot_sha256,asset_id,artifact_sha256,byte_size,object_id,object_version,
  export_receipt,export_receipt_sha256,readback_sha256)
 VALUES(p_request_id,workspace,p_production,p_revision,p_source_revision_sha256,units_sha,
  asset_id,p_pdf_sha256,p_pdf_byte_size,p_object,p_object_version,p_export_receipt,
  receipt_sha,p_readback_sha256)
 RETURNING package_id INTO v_package_id;
 INSERT INTO transcript_core.written_delivery_package_artifacts_v1(
  package_id,asset_id,artifact_role,artifact_sha256,byte_size,export_receipt_sha256,readback_sha256)
 VALUES(v_package_id,asset_id,'written_pdf',p_pdf_sha256,p_pdf_byte_size,receipt_sha,p_readback_sha256);
 RETURN jsonb_build_object('contractVersion','transcript_core_written_delivery_v1',
  'packageId',v_package_id,'assetId',asset_id,'exportReceiptSha256',receipt_sha,'alreadyExists',false);
END
$written_complete$;

CREATE FUNCTION transcript_core_callback_v1.private_complete_verified_written_export_v1(
 p_production uuid,p_revision uuid,p_object uuid,p_object_version text,
 p_source_revision_sha256 text,p_unit_snapshot_sha256 text,
 p_pdf_sha256 text,p_pdf_byte_size bigint,p_readback_sha256 text,
 p_export_receipt jsonb,p_request_id uuid
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path TO pg_catalog AS $private_written$
BEGIN
 IF session_user<>'transcript_core_private_callback_runtime_v1' THEN
  RAISE EXCEPTION 'dedicated private callback runtime required' USING ERRCODE='42501'; END IF;
 RETURN transcript_core.complete_verified_written_export_v1(
  p_production,p_revision,p_object,p_object_version,p_source_revision_sha256,
  p_unit_snapshot_sha256,p_pdf_sha256,p_pdf_byte_size,p_readback_sha256,
  p_export_receipt,p_request_id);
END
$private_written$;
REVOKE ALL ON FUNCTION transcript_core_callback_v1.private_complete_verified_written_export_v1(
 uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb,uuid)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1;
GRANT EXECUTE ON FUNCTION transcript_core_callback_v1.private_complete_verified_written_export_v1(
 uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb,uuid)
 TO transcript_core_private_callback_executor_v1;

-- One shared package-source view keeps downstream Radio consumers independent
-- of the audio package table for written PDF realizations.
CREATE VIEW titus.radio_verified_artifact_packages_v1 AS
 SELECT b.delivery_package_id AS package_id,b.asset_id,b.artifact_role,
  b.artifact_sha256,b.byte_size,b.source_master_sha256,b.export_receipt_sha256
 FROM transcript_core.delivery_package_artifacts b
 UNION ALL
 SELECT b.package_id,b.asset_id,b.artifact_role,b.artifact_sha256,b.byte_size,
  NULL::text AS source_master_sha256,b.export_receipt_sha256
 FROM transcript_core.written_delivery_package_artifacts_v1 b;
REVOKE ALL ON titus.radio_verified_artifact_packages_v1 FROM PUBLIC,anon,authenticated,service_role;

ALTER TABLE titus.radio_verified_artifact_admissions_v1
 ALTER COLUMN source_master_sha256 DROP NOT NULL,
 ADD COLUMN source_revision_sha256 text,
 ADD CONSTRAINT radio_written_revision_hash_shape_v1 CHECK (
  (artifact_role='listening_mp3' AND source_master_sha256 IS NOT NULL AND source_revision_sha256 IS NULL)
  OR (artifact_role='written_pdf' AND source_master_sha256 IS NULL
      AND source_revision_sha256~'^[0-9a-f]{64}$')
 ),
 ADD CONSTRAINT radio_written_package_fk_v1 FOREIGN KEY(written_delivery_package_id)
  REFERENCES transcript_core.written_delivery_packages_v1(package_id) ON DELETE RESTRICT;


-- Radio consumes the native PDF package only after the trusted callback
-- confirms its independent institutional Work/Expression/Manifestation map.
CREATE FUNCTION transcript_core_callback_v1.private_admit_radio_written_pdf_v1(
 p_ledger uuid,p_production uuid,p_revision uuid,
 p_work uuid,p_expression uuid,p_manifestation uuid,p_request_id uuid,
 p_object uuid,p_object_version text,p_source_revision_sha256 text,
 p_unit_snapshot_sha256 text,p_pdf_sha256 text,p_pdf_byte_size bigint,
 p_readback_sha256 text,p_export_receipt jsonb
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path TO pg_catalog AS $radio_written_callback$
DECLARE binding titus.radio_transcript_source_bindings_v1%ROWTYPE;
 native_receipt jsonb; package_id uuid; asset_id uuid; receipt_sha text;
 package transcript_core.written_delivery_packages_v1%ROWTYPE;
 admission titus.radio_verified_artifact_admissions_v1%ROWTYPE; verify_receipt jsonb;
BEGIN
 IF session_user<>'transcript_core_private_callback_runtime_v1' THEN
  RAISE EXCEPTION 'dedicated private callback runtime required' USING ERRCODE='42501'; END IF;
 IF p_ledger IS NULL OR p_production IS NULL OR p_revision IS NULL
  OR p_work IS NULL OR p_expression IS NULL OR p_manifestation IS NULL
  OR p_request_id IS NULL OR p_object IS NULL
  OR p_source_revision_sha256 !~ '^[0-9a-f]{64}$'
  OR p_unit_snapshot_sha256 !~ '^[0-9a-f]{64}$'
  OR p_pdf_sha256 !~ '^[0-9a-f]{64}$'
  OR p_readback_sha256 IS DISTINCT FROM p_pdf_sha256
 THEN RAISE EXCEPTION 'exact written Edition export admission required' USING ERRCODE='22023'; END IF;

 SELECT * INTO binding FROM titus.radio_transcript_source_bindings_v1 b
 WHERE b.ledger_id=p_ledger AND b.production_id=p_production
  AND b.manuscript_revision_id=p_revision AND b.work_id=p_work
  AND b.expression_id=p_expression AND b.manifestation_id=p_manifestation
 FOR SHARE;
 IF binding.binding_id IS NULL THEN
  RAISE EXCEPTION 'current institutional WEM source binding required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM wnph.historical_works w
 JOIN wnph.expressions e ON e.id=p_expression AND e.work_id=w.id
 JOIN wnph.expression_manifestations em ON em.expression_id=e.id AND em.manifestation_id=p_manifestation
 JOIN wnph.manifestations m ON m.id=p_manifestation AND m.status='established'
 WHERE w.id=p_work FOR SHARE OF w,e,em,m;
 IF NOT FOUND THEN RAISE EXCEPTION 'exact canonical WEM correspondence required' USING ERRCODE='42501'; END IF;

 native_receipt:=transcript_core_callback_v1.private_complete_verified_written_export_v1(
  p_production,p_revision,p_object,p_object_version,p_source_revision_sha256,
  p_unit_snapshot_sha256,p_pdf_sha256,p_pdf_byte_size,p_readback_sha256,
  p_export_receipt,p_request_id);
 package_id:=(native_receipt->>'packageId')::uuid;
 asset_id:=(native_receipt->>'assetId')::uuid;
 IF package_id IS NULL OR asset_id IS NULL THEN
  RAISE EXCEPTION 'native Transcript Core written package missing' USING ERRCODE='23514'; END IF;
 SELECT * INTO STRICT package FROM transcript_core.written_delivery_packages_v1 p
 WHERE p.package_id=package_id AND p.production_id=p_production
  AND p.manuscript_revision_id=p_revision AND p.asset_id=asset_id
  AND p.source_revision_sha256=p_source_revision_sha256
  AND p.unit_snapshot_sha256=p_unit_snapshot_sha256
  AND p.artifact_sha256=p_pdf_sha256 AND p.readback_sha256=p_pdf_sha256
  AND p.export_receipt_sha256=native_receipt->>'exportReceiptSha256'
 FOR SHARE;
 PERFORM 1 FROM transcript_core.written_delivery_package_artifacts_v1 a
 JOIN transcript_core.assets x ON x.id=a.asset_id
 WHERE a.package_id=package_id AND a.asset_id=asset_id
  AND a.artifact_role='written_pdf' AND a.artifact_sha256=p_pdf_sha256
  AND a.readback_sha256=p_pdf_sha256 AND a.byte_size=p_pdf_byte_size
  AND x.workspace_id=package.workspace_id AND x.provenance_class='written_export'
  AND x.storage_bucket='transcript-core-generated-renders'
  AND x.content_hash=p_pdf_sha256 AND x.mime_type='application/pdf'
  AND x.byte_size=p_pdf_byte_size
 FOR SHARE OF a,x;
 IF NOT FOUND THEN RAISE EXCEPTION 'native written PDF asset correspondence required' USING ERRCODE='23514'; END IF;

 receipt_sha:=encode(sha256(convert_to(native_receipt::text,'UTF8')),'hex');
 verify_receipt:=jsonb_build_object('contractVersion','titus_radio_written_artifact_verified_v1',
  'sourceBindingId',binding.binding_id,'writtenPackageId',package_id,'assetId',asset_id,
  'workId',p_work,'expressionId',p_expression,'manifestationId',p_manifestation,
  'sourceRevisionSha256',p_source_revision_sha256,'unitSnapshotSha256',p_unit_snapshot_sha256,
  'artifactSha256',p_pdf_sha256,'byteSize',p_pdf_byte_size,'readbackSha256',p_readback_sha256,
  'exportReceiptSha256',package.export_receipt_sha256,'nativeReceiptSha256',receipt_sha,
  'publication_approved',false);
 SELECT * INTO admission FROM titus.radio_verified_artifact_admissions_v1 a
 WHERE a.admission_key='radio-written-request:'||p_request_id::text;
 IF admission.admission_id IS NOT NULL THEN
  IF admission.work_id IS DISTINCT FROM p_work
   OR admission.expression_id IS DISTINCT FROM p_expression
   OR admission.manifestation_id IS DISTINCT FROM p_manifestation
   OR admission.written_delivery_package_id IS DISTINCT FROM package_id
   OR admission.asset_id IS DISTINCT FROM asset_id
   OR admission.artifact_sha256 IS DISTINCT FROM p_pdf_sha256
   OR admission.source_revision_sha256 IS DISTINCT FROM p_source_revision_sha256
   OR admission.export_receipt_sha256 IS DISTINCT FROM package.export_receipt_sha256
   OR admission.readback_sha256 IS DISTINCT FROM p_readback_sha256
   OR admission.verification_receipt_sha256 IS DISTINCT FROM encode(sha256(convert_to(verify_receipt::text,'UTF8')),'hex')
  THEN RAISE EXCEPTION 'conflicting written artifact replay' USING ERRCODE='23505'; END IF;
  RETURN jsonb_build_object('contractVersion','titus_radio_verified_artifact_admission_v1',
   'admissionId',admission.admission_id,'alreadyExists',true,'publication_approved',false);
 END IF;
 INSERT INTO titus.radio_verified_artifact_admissions_v1(
  admission_key,work_id,expression_id,manifestation_id,delivery_package_id,
  written_delivery_package_id,asset_id,artifact_role,artifact_sha256,byte_size,
  source_master_sha256,source_revision_sha256,export_receipt_sha256,readback_sha256,
  verification_receipt_sha256,verified_at,source_job_id,source_job_attempt,
  source_worker_id,source_assignment_revision,completion_receipt_sha256)
 VALUES('radio-written-request:'||p_request_id::text,p_work,p_expression,p_manifestation,
  NULL,package_id,asset_id,'written_pdf',p_pdf_sha256,p_pdf_byte_size,NULL,
  p_source_revision_sha256,package.export_receipt_sha256,p_readback_sha256,
  encode(sha256(convert_to(verify_receipt::text,'UTF8')),'hex'),clock_timestamp(),
  NULL,NULL,NULL,NULL,NULL)
 RETURNING * INTO admission;
 RETURN jsonb_build_object('contractVersion','titus_radio_verified_artifact_admission_v1',
  'admissionId',admission.admission_id,'alreadyExists',false,'publication_approved',false);
END
$radio_written_callback$;
REVOKE ALL ON FUNCTION transcript_core_callback_v1.private_admit_radio_written_pdf_v1(
 uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1;
GRANT EXECUTE ON FUNCTION transcript_core_callback_v1.private_admit_radio_written_pdf_v1(
 uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb)
 TO transcript_core_private_callback_executor_v1;

  OR (claims->>'exp')::bigint<=extract(epoch FROM statement_timestamp()) THEN
  RAISE EXCEPTION 'current signed manuscript session required' USING ERRCODE='42501'; END IF;
 sid:=(claims->>'session_id')::uuid;
 SELECT p.workspace_id,mr.content_hash,md.title INTO workspace,revision_hash,title
 FROM transcript_core.productions p
 JOIN transcript_core.production_sources ps ON ps.production_id=p.id
  AND ps.manuscript_revision_id=p_revision AND ps.script_revision_id IS NULL
 JOIN transcript_core.manuscript_revisions mr ON mr.id=ps.manuscript_revision_id
 JOIN transcript_core.manuscript_documents md ON md.id=mr.manuscript_document_id
 WHERE p.id=p_production AND p.status<>'archived' AND md.workspace_id=p.workspace_id;
 IF workspace IS NULL THEN RAISE EXCEPTION 'selected native written source unavailable' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM auth.users u JOIN auth.sessions s ON s.user_id=u.id
 JOIN transcript_core.workspace_memberships wm ON wm.user_id=u.id
 WHERE u.id=uid AND s.id=sid AND wm.workspace_id=workspace AND wm.role IN ('owner','editor')
  AND u.deleted_at IS NULL AND u.email_confirmed_at IS NOT NULL
  AND (u.banned_until IS NULL OR u.banned_until<=statement_timestamp())
  AND (s.not_after IS NULL OR s.not_after>statement_timestamp()) FOR SHARE OF u,s,wm;
 IF NOT FOUND THEN RAISE EXCEPTION 'current signed manuscript editor required' USING ERRCODE='42501'; END IF;
 SELECT jsonb_agg(jsonb_build_object(
   'id',n.id,'sequence',n.sequence,'kind',n.unit_kind,
   'chapterKey',n.chapter_key,'chapterTitle',n.chapter_title,
   'povKey',n.pov_key,'povDisplayName',n.pov_display_name,
   'text',n.text,'sourceAnchor',n.source_anchor) ORDER BY n.sequence)
 INTO units FROM transcript_core.narration_units n WHERE n.manuscript_revision_id=p_revision;
 IF units IS NULL OR jsonb_array_length(units)=0 THEN
  RAISE EXCEPTION 'nonempty native manuscript required' USING ERRCODE='23514'; END IF;
 SELECT encode(sha256(convert_to(jsonb_agg(jsonb_build_object(
   'sequence',n.sequence,'kind',n.unit_kind,'chapterKey',n.chapter_key,
   'chapterTitle',n.chapter_title,'povKey',n.pov_key,'povDisplayName',n.pov_display_name,
   'text',n.text,'sourceAnchor',n.source_anchor) ORDER BY n.sequence)::text,'UTF8')),'hex')
 INTO units_sha FROM transcript_core.narration_units n WHERE n.manuscript_revision_id=p_revision;
 RETURN jsonb_build_object('contractVersion','transcript_core_written_export_snapshot_v1',
  'productionId',p_production,'workspaceId',workspace,'manuscriptRevisionId',p_revision,
  'sourceRevisionSha256',revision_hash,'unitSnapshotSha256',units_sha,
  'title',title,'units',units,'publication_approved',false);
END
$written_snapshot$;
REVOKE ALL ON FUNCTION public.transcript_core_written_export_snapshot_self_api_v1(uuid,uuid)
 FROM PUBLIC,anon,service_role;
GRANT EXECUTE ON FUNCTION public.transcript_core_written_export_snapshot_self_api_v1(uuid,uuid)
 TO authenticated;

-- A written PDF may be staged only by a current signed owner/editor in the
-- exact selected production's private written namespace. Staging is not custody.
CREATE FUNCTION transcript_core.written_render_storage_authorized_self_v1(
 p_bucket text,p_name text
) RETURNS boolean LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path TO pg_catalog AS $written_upload$
DECLARE uid uuid; claims jsonb; sid uuid; w uuid; p uuid;
BEGIN
 IF p_bucket IS DISTINCT FROM 'transcript-core-generated-renders' OR p_name IS NULL OR
  p_name !~ '^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}/[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}/written/[0-9a-f]{64}\.pdf (
 package_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 operation_request_id uuid NOT NULL,
 workspace_id uuid NOT NULL REFERENCES transcript_core.workspaces(id) ON DELETE RESTRICT,
 production_id uuid NOT NULL REFERENCES transcript_core.productions(id) ON DELETE RESTRICT,
 manuscript_revision_id uuid NOT NULL REFERENCES transcript_core.manuscript_revisions(id) ON DELETE RESTRICT,
 source_revision_sha256 text NOT NULL CHECK(source_revision_sha256~'^[0-9a-f]{64}$'),
 unit_snapshot_sha256 text NOT NULL CHECK(unit_snapshot_sha256~'^[0-9a-f]{64}$'),
 asset_id uuid NOT NULL REFERENCES transcript_core.assets(id) ON DELETE RESTRICT,
 artifact_sha256 text NOT NULL CHECK(artifact_sha256~'^[0-9a-f]{64}$'),
 byte_size bigint NOT NULL CHECK(byte_size BETWEEN 1 AND 536870912),
 object_id uuid NOT NULL,
 object_version text NOT NULL CHECK(length(object_version) BETWEEN 1 AND 200),
 export_receipt jsonb NOT NULL CHECK(jsonb_typeof(export_receipt)='object'),
 export_receipt_sha256 text NOT NULL CHECK(export_receipt_sha256~'^[0-9a-f]{64}$'),
 readback_sha256 text NOT NULL CHECK(readback_sha256~'^[0-9a-f]{64}$'),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 CHECK(artifact_sha256=readback_sha256),
 UNIQUE(production_id,manuscript_revision_id,artifact_sha256),
 UNIQUE(production_id,manuscript_revision_id,operation_request_id)
);
CREATE TABLE transcript_core.written_delivery_package_artifacts_v1 (
 package_id uuid NOT NULL REFERENCES transcript_core.written_delivery_packages_v1(package_id) ON DELETE RESTRICT,
 asset_id uuid NOT NULL REFERENCES transcript_core.assets(id) ON DELETE RESTRICT,
 artifact_role text NOT NULL CHECK(artifact_role='written_pdf'),
 artifact_sha256 text NOT NULL CHECK(artifact_sha256~'^[0-9a-f]{64}$'),
 byte_size bigint NOT NULL CHECK(byte_size BETWEEN 1 AND 536870912),
 export_receipt_sha256 text NOT NULL CHECK(export_receipt_sha256~'^[0-9a-f]{64}$'),
 readback_sha256 text NOT NULL CHECK(readback_sha256~'^[0-9a-f]{64}$'),
 PRIMARY KEY(package_id,artifact_role),
 UNIQUE(asset_id),
 CHECK(artifact_sha256=readback_sha256)
);
ALTER TABLE transcript_core.written_delivery_packages_v1 ENABLE ROW LEVEL SECURITY;
ALTER TABLE transcript_core.written_delivery_package_artifacts_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON transcript_core.written_delivery_packages_v1,
 transcript_core.written_delivery_package_artifacts_v1 FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION transcript_core.reject_written_delivery_mutation_v1()
RETURNS trigger LANGUAGE plpgsql SET search_path TO pg_catalog AS $written_immutable$
BEGIN
 RAISE EXCEPTION 'native written export receipts are immutable' USING ERRCODE='55000';
END
$written_immutable$;
CREATE TRIGGER written_delivery_package_immutable_v1
 BEFORE UPDATE OR DELETE ON transcript_core.written_delivery_packages_v1
 FOR EACH ROW EXECUTE FUNCTION transcript_core.reject_written_delivery_mutation_v1();
CREATE TRIGGER written_delivery_artifact_immutable_v1
 BEFORE UPDATE OR DELETE ON transcript_core.written_delivery_package_artifacts_v1
 FOR EACH ROW EXECUTE FUNCTION transcript_core.reject_written_delivery_mutation_v1();
REVOKE ALL ON FUNCTION transcript_core.reject_written_delivery_mutation_v1()
 FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION transcript_core.complete_verified_written_export_v1(
 p_production uuid,p_revision uuid,p_object uuid,p_object_version text,
 p_source_revision_sha256 text,p_unit_snapshot_sha256 text,
 p_pdf_sha256 text,p_pdf_byte_size bigint,p_readback_sha256 text,
 p_export_receipt jsonb,p_request_id uuid
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER
SET search_path TO pg_catalog AS $written_complete$
DECLARE uid uuid; claims jsonb; sid uuid; exp_epoch bigint; workspace uuid;
 source_asset transcript_core.assets%ROWTYPE; revision transcript_core.manuscript_revisions%ROWTYPE;
 obj storage.objects%ROWTYPE; asset_id uuid; units_sha text; receipt_sha text; v_package_id uuid;
 prior transcript_core.written_delivery_packages_v1%ROWTYPE; package_id uuid;
BEGIN
 IF p_production IS NULL OR p_revision IS NULL OR p_object IS NULL
  OR p_request_id IS NULL OR p_source_revision_sha256 !~ '^[0-9a-f]{64}$'
  OR p_unit_snapshot_sha256 !~ '^[0-9a-f]{64}$'
  OR p_pdf_sha256 !~ '^[0-9a-f]{64}$' OR p_readback_sha256 IS DISTINCT FROM p_pdf_sha256
  OR p_pdf_byte_size IS NULL OR p_pdf_byte_size NOT BETWEEN 1 AND 536870912
  OR jsonb_typeof(p_export_receipt) IS DISTINCT FROM 'object'
  OR p_export_receipt->'publication_approved' IS DISTINCT FROM 'false'::jsonb
 THEN RAISE EXCEPTION 'exact private written export evidence required' USING ERRCODE='22023'; END IF;

 uid:=auth.uid(); claims:=auth.jwt();
 IF uid IS NULL OR claims->>'role' IS DISTINCT FROM 'authenticated'
  OR coalesce(claims->>'is_anonymous','true')<>'false'
  OR coalesce(claims->>'session_id','') !~ '^[a-f0-9-]{36}$'
  OR coalesce(claims->>'exp','') !~ '^[0-9]{1,12}$'
 THEN RAISE EXCEPTION 'current signed manuscript session required' USING ERRCODE='42501'; END IF;
 sid:=(claims->>'session_id')::uuid; exp_epoch:=(claims->>'exp')::bigint;
 IF exp_epoch<=extract(epoch FROM clock_timestamp()) THEN
  RAISE EXCEPTION 'current signed manuscript session required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM auth.users u JOIN auth.sessions s ON s.user_id=u.id
 WHERE u.id=uid AND s.id=sid AND u.deleted_at IS NULL
  AND u.email_confirmed_at IS NOT NULL
  AND (u.banned_until IS NULL OR u.banned_until<=clock_timestamp())
  AND (s.not_after IS NULL OR s.not_after>clock_timestamp()) FOR SHARE OF u,s;
 IF NOT FOUND THEN RAISE EXCEPTION 'current signed manuscript session required' USING ERRCODE='42501'; END IF;

 SELECT p.workspace_id INTO workspace FROM transcript_core.productions p
 WHERE p.id=p_production AND p.status<>'archived' FOR UPDATE;
 IF workspace IS NULL THEN RAISE EXCEPTION 'current manuscript production required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM transcript_core.workspace_memberships m
 WHERE m.workspace_id=workspace AND m.user_id=uid AND m.role IN ('owner','editor') FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'current manuscript editor required' USING ERRCODE='42501'; END IF;
 SELECT mr.* INTO revision FROM transcript_core.manuscript_revisions mr
 JOIN transcript_core.production_sources ps ON ps.production_id=p_production
  AND ps.manuscript_revision_id=mr.id AND ps.script_revision_id IS NULL
 JOIN transcript_core.manuscript_documents md ON md.id=mr.manuscript_document_id
 WHERE mr.id=p_revision AND md.workspace_id=workspace
  AND mr.content_hash=p_source_revision_sha256 FOR SHARE OF mr,ps,md;
 IF revision.id IS NULL THEN RAISE EXCEPTION 'selected native manuscript revision changed' USING ERRCODE='23514'; END IF;
 SELECT a.* INTO source_asset FROM transcript_core.assets a
 WHERE a.id=revision.source_asset_id AND a.workspace_id=workspace
  AND a.provenance_class='manuscript_source'
  AND a.storage_bucket='transcript-core-script-sources' FOR SHARE;
 IF source_asset.id IS NULL THEN RAISE EXCEPTION 'native manuscript source asset unavailable' USING ERRCODE='23514'; END IF;

 SELECT encode(sha256(convert_to(coalesce(jsonb_agg(jsonb_build_object(
   'sequence',n.sequence,'kind',n.unit_kind,'chapterKey',n.chapter_key,
   'chapterTitle',n.chapter_title,'povKey',n.pov_key,'povDisplayName',n.pov_display_name,
   'text',n.text,'sourceAnchor',n.source_anchor) ORDER BY n.sequence)::text,'[]'),'UTF8')),'hex')
 INTO units_sha FROM transcript_core.narration_units n
 WHERE n.manuscript_revision_id=p_revision;
 IF units_sha IS DISTINCT FROM p_unit_snapshot_sha256 THEN
  RAISE EXCEPTION 'native written export does not match ordered manuscript units' USING ERRCODE='23514'; END IF;
 obj:=transcript_core.require_verified_written_object_v1(workspace,p_object,p_object_version,p_pdf_byte_size);
 receipt_sha:=encode(sha256(convert_to(p_export_receipt::text,'UTF8')),'hex');
 IF p_export_receipt->>'productionId' IS DISTINCT FROM p_production::text
  OR p_export_receipt->>'manuscriptRevisionId' IS DISTINCT FROM p_revision::text
  OR p_export_receipt->>'sourceRevisionSha256' IS DISTINCT FROM p_source_revision_sha256
  OR p_export_receipt->>'unitSnapshotSha256' IS DISTINCT FROM units_sha
  OR p_export_receipt->>'pdfSha256' IS DISTINCT FROM p_pdf_sha256
  OR p_export_receipt->>'byteSize' IS DISTINCT FROM p_pdf_byte_size::text
  OR p_export_receipt->>'objectId' IS DISTINCT FROM p_object::text
  OR p_export_receipt->>'objectVersion' IS DISTINCT FROM p_object_version
 THEN RAISE EXCEPTION 'written export receipt identity mismatch' USING ERRCODE='23514'; END IF;
 SELECT * INTO prior FROM transcript_core.written_delivery_packages_v1
 WHERE production_id=p_production AND manuscript_revision_id=p_revision
  AND operation_request_id=p_request_id;
 IF prior.package_id IS NOT NULL THEN
  IF prior.artifact_sha256 IS DISTINCT FROM p_pdf_sha256
   OR prior.source_revision_sha256 IS DISTINCT FROM p_source_revision_sha256
   OR prior.unit_snapshot_sha256 IS DISTINCT FROM units_sha
   OR prior.asset_id IS DISTINCT FROM (
    SELECT a.id FROM transcript_core.assets a
    WHERE a.workspace_id=workspace AND a.storage_bucket=obj.bucket_id AND a.storage_path=obj.name)
   OR prior.export_receipt_sha256 IS DISTINCT FROM receipt_sha
   OR prior.object_id IS DISTINCT FROM p_object OR prior.object_version IS DISTINCT FROM p_object_version
  THEN RAISE EXCEPTION 'conflicting written export replay' USING ERRCODE='23505'; END IF;
  RETURN jsonb_build_object('contractVersion','transcript_core_written_delivery_v1',
   'packageId',prior.package_id,'assetId',prior.asset_id,'alreadyExists',true);
 END IF;

 INSERT INTO transcript_core.assets(workspace_id,provenance_class,storage_bucket,storage_path,
  content_hash,mime_type,byte_size)
 VALUES(workspace,'written_export',obj.bucket_id,obj.name,p_pdf_sha256,'application/pdf',p_pdf_byte_size)
 ON CONFLICT(workspace_id,storage_bucket,storage_path) DO NOTHING;
 SELECT a.id INTO asset_id FROM transcript_core.assets a
 WHERE a.workspace_id=workspace AND a.storage_bucket=obj.bucket_id AND a.storage_path=obj.name
  AND a.provenance_class='written_export' AND a.content_hash=p_pdf_sha256
  AND a.mime_type='application/pdf' AND a.byte_size=p_pdf_byte_size FOR SHARE;
 IF asset_id IS NULL THEN RAISE EXCEPTION 'existing Storage asset conflicts with written PDF' USING ERRCODE='23505'; END IF;
 INSERT INTO transcript_core.written_delivery_packages_v1(
  operation_request_id,workspace_id,production_id,manuscript_revision_id,source_revision_sha256,
  unit_snapshot_sha256,asset_id,artifact_sha256,byte_size,object_id,object_version,
  export_receipt,export_receipt_sha256,readback_sha256)
 VALUES(p_request_id,workspace,p_production,p_revision,p_source_revision_sha256,units_sha,
  asset_id,p_pdf_sha256,p_pdf_byte_size,p_object,p_object_version,p_export_receipt,
  receipt_sha,p_readback_sha256)
 RETURNING package_id INTO v_package_id;
 INSERT INTO transcript_core.written_delivery_package_artifacts_v1(
  package_id,asset_id,artifact_role,artifact_sha256,byte_size,export_receipt_sha256,readback_sha256)
 VALUES(v_package_id,asset_id,'written_pdf',p_pdf_sha256,p_pdf_byte_size,receipt_sha,p_readback_sha256);
 RETURN jsonb_build_object('contractVersion','transcript_core_written_delivery_v1',
  'packageId',v_package_id,'assetId',asset_id,'exportReceiptSha256',receipt_sha,'alreadyExists',false);
END
$written_complete$;

CREATE FUNCTION transcript_core_callback_v1.private_complete_verified_written_export_v1(
 p_production uuid,p_revision uuid,p_object uuid,p_object_version text,
 p_source_revision_sha256 text,p_unit_snapshot_sha256 text,
 p_pdf_sha256 text,p_pdf_byte_size bigint,p_readback_sha256 text,
 p_export_receipt jsonb,p_request_id uuid
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path TO pg_catalog AS $private_written$
BEGIN
 IF session_user<>'transcript_core_private_callback_runtime_v1' THEN
  RAISE EXCEPTION 'dedicated private callback runtime required' USING ERRCODE='42501'; END IF;
 RETURN transcript_core.complete_verified_written_export_v1(
  p_production,p_revision,p_object,p_object_version,p_source_revision_sha256,
  p_unit_snapshot_sha256,p_pdf_sha256,p_pdf_byte_size,p_readback_sha256,
  p_export_receipt,p_request_id);
END
$private_written$;
REVOKE ALL ON FUNCTION transcript_core_callback_v1.private_complete_verified_written_export_v1(
 uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb,uuid)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1;
GRANT EXECUTE ON FUNCTION transcript_core_callback_v1.private_complete_verified_written_export_v1(
 uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb,uuid)
 TO transcript_core_private_callback_executor_v1;

-- One shared package-source view keeps downstream Radio consumers independent
-- of the audio package table for written PDF realizations.
CREATE VIEW titus.radio_verified_artifact_packages_v1 AS
 SELECT b.delivery_package_id AS package_id,b.asset_id,b.artifact_role,
  b.artifact_sha256,b.byte_size,b.source_master_sha256,b.export_receipt_sha256
 FROM transcript_core.delivery_package_artifacts b
 UNION ALL
 SELECT b.package_id,b.asset_id,b.artifact_role,b.artifact_sha256,b.byte_size,
  NULL::text AS source_master_sha256,b.export_receipt_sha256
 FROM transcript_core.written_delivery_package_artifacts_v1 b;
REVOKE ALL ON titus.radio_verified_artifact_packages_v1 FROM PUBLIC,anon,authenticated,service_role;

ALTER TABLE titus.radio_verified_artifact_admissions_v1
 ALTER COLUMN source_master_sha256 DROP NOT NULL,
 ADD COLUMN source_revision_sha256 text,
 ADD CONSTRAINT radio_written_revision_hash_shape_v1 CHECK (
  (artifact_role='listening_mp3' AND source_master_sha256 IS NOT NULL AND source_revision_sha256 IS NULL)
  OR (artifact_role='written_pdf' AND source_master_sha256 IS NULL
      AND source_revision_sha256~'^[0-9a-f]{64}$')
 ),
 ADD CONSTRAINT radio_written_package_fk_v1 FOREIGN KEY(written_delivery_package_id)
  REFERENCES transcript_core.written_delivery_packages_v1(package_id) ON DELETE RESTRICT;


-- Radio consumes the native PDF package only after the trusted callback
-- confirms its independent institutional Work/Expression/Manifestation map.
CREATE FUNCTION transcript_core_callback_v1.private_admit_radio_written_pdf_v1(
 p_ledger uuid,p_production uuid,p_revision uuid,
 p_work uuid,p_expression uuid,p_manifestation uuid,p_request_id uuid,
 p_object uuid,p_object_version text,p_source_revision_sha256 text,
 p_unit_snapshot_sha256 text,p_pdf_sha256 text,p_pdf_byte_size bigint,
 p_readback_sha256 text,p_export_receipt jsonb
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path TO pg_catalog AS $radio_written_callback$
DECLARE binding titus.radio_transcript_source_bindings_v1%ROWTYPE;
 native_receipt jsonb; package_id uuid; asset_id uuid; receipt_sha text;
 package transcript_core.written_delivery_packages_v1%ROWTYPE;
 admission titus.radio_verified_artifact_admissions_v1%ROWTYPE; verify_receipt jsonb;
BEGIN
 IF session_user<>'transcript_core_private_callback_runtime_v1' THEN
  RAISE EXCEPTION 'dedicated private callback runtime required' USING ERRCODE='42501'; END IF;
 IF p_ledger IS NULL OR p_production IS NULL OR p_revision IS NULL
  OR p_work IS NULL OR p_expression IS NULL OR p_manifestation IS NULL
  OR p_request_id IS NULL OR p_object IS NULL
  OR p_source_revision_sha256 !~ '^[0-9a-f]{64}$'
  OR p_unit_snapshot_sha256 !~ '^[0-9a-f]{64}$'
  OR p_pdf_sha256 !~ '^[0-9a-f]{64}$'
  OR p_readback_sha256 IS DISTINCT FROM p_pdf_sha256
 THEN RAISE EXCEPTION 'exact written Edition export admission required' USING ERRCODE='22023'; END IF;

 SELECT * INTO binding FROM titus.radio_transcript_source_bindings_v1 b
 WHERE b.ledger_id=p_ledger AND b.production_id=p_production
  AND b.manuscript_revision_id=p_revision AND b.work_id=p_work
  AND b.expression_id=p_expression AND b.manifestation_id=p_manifestation
 FOR SHARE;
 IF binding.binding_id IS NULL THEN
  RAISE EXCEPTION 'current institutional WEM source binding required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM wnph.historical_works w
 JOIN wnph.expressions e ON e.id=p_expression AND e.work_id=w.id
 JOIN wnph.expression_manifestations em ON em.expression_id=e.id AND em.manifestation_id=p_manifestation
 JOIN wnph.manifestations m ON m.id=p_manifestation AND m.status='established'
 WHERE w.id=p_work FOR SHARE OF w,e,em,m;
 IF NOT FOUND THEN RAISE EXCEPTION 'exact canonical WEM correspondence required' USING ERRCODE='42501'; END IF;

 native_receipt:=transcript_core_callback_v1.private_complete_verified_written_export_v1(
  p_production,p_revision,p_object,p_object_version,p_source_revision_sha256,
  p_unit_snapshot_sha256,p_pdf_sha256,p_pdf_byte_size,p_readback_sha256,
  p_export_receipt,p_request_id);
 package_id:=(native_receipt->>'packageId')::uuid;
 asset_id:=(native_receipt->>'assetId')::uuid;
 IF package_id IS NULL OR asset_id IS NULL THEN
  RAISE EXCEPTION 'native Transcript Core written package missing' USING ERRCODE='23514'; END IF;
 SELECT * INTO STRICT package FROM transcript_core.written_delivery_packages_v1 p
 WHERE p.package_id=package_id AND p.production_id=p_production
  AND p.manuscript_revision_id=p_revision AND p.asset_id=asset_id
  AND p.source_revision_sha256=p_source_revision_sha256
  AND p.unit_snapshot_sha256=p_unit_snapshot_sha256
  AND p.artifact_sha256=p_pdf_sha256 AND p.readback_sha256=p_pdf_sha256
  AND p.export_receipt_sha256=native_receipt->>'exportReceiptSha256'
 FOR SHARE;
 PERFORM 1 FROM transcript_core.written_delivery_package_artifacts_v1 a
 JOIN transcript_core.assets x ON x.id=a.asset_id
 WHERE a.package_id=package_id AND a.asset_id=asset_id
  AND a.artifact_role='written_pdf' AND a.artifact_sha256=p_pdf_sha256
  AND a.readback_sha256=p_pdf_sha256 AND a.byte_size=p_pdf_byte_size
  AND x.workspace_id=package.workspace_id AND x.provenance_class='written_export'
  AND x.storage_bucket='transcript-core-generated-renders'
  AND x.content_hash=p_pdf_sha256 AND x.mime_type='application/pdf'
  AND x.byte_size=p_pdf_byte_size
 FOR SHARE OF a,x;
 IF NOT FOUND THEN RAISE EXCEPTION 'native written PDF asset correspondence required' USING ERRCODE='23514'; END IF;

 receipt_sha:=encode(sha256(convert_to(native_receipt::text,'UTF8')),'hex');
 verify_receipt:=jsonb_build_object('contractVersion','titus_radio_written_artifact_verified_v1',
  'sourceBindingId',binding.binding_id,'writtenPackageId',package_id,'assetId',asset_id,
  'workId',p_work,'expressionId',p_expression,'manifestationId',p_manifestation,
  'sourceRevisionSha256',p_source_revision_sha256,'unitSnapshotSha256',p_unit_snapshot_sha256,
  'artifactSha256',p_pdf_sha256,'byteSize',p_pdf_byte_size,'readbackSha256',p_readback_sha256,
  'exportReceiptSha256',package.export_receipt_sha256,'nativeReceiptSha256',receipt_sha,
  'publication_approved',false);
 SELECT * INTO admission FROM titus.radio_verified_artifact_admissions_v1 a
 WHERE a.admission_key='radio-written-request:'||p_request_id::text;
 IF admission.admission_id IS NOT NULL THEN
  IF admission.work_id IS DISTINCT FROM p_work
   OR admission.expression_id IS DISTINCT FROM p_expression
   OR admission.manifestation_id IS DISTINCT FROM p_manifestation
   OR admission.written_delivery_package_id IS DISTINCT FROM package_id
   OR admission.asset_id IS DISTINCT FROM asset_id
   OR admission.artifact_sha256 IS DISTINCT FROM p_pdf_sha256
   OR admission.source_revision_sha256 IS DISTINCT FROM p_source_revision_sha256
   OR admission.export_receipt_sha256 IS DISTINCT FROM package.export_receipt_sha256
   OR admission.readback_sha256 IS DISTINCT FROM p_readback_sha256
   OR admission.verification_receipt_sha256 IS DISTINCT FROM encode(sha256(convert_to(verify_receipt::text,'UTF8')),'hex')
  THEN RAISE EXCEPTION 'conflicting written artifact replay' USING ERRCODE='23505'; END IF;
  RETURN jsonb_build_object('contractVersion','titus_radio_verified_artifact_admission_v1',
   'admissionId',admission.admission_id,'alreadyExists',true,'publication_approved',false);
 END IF;
 INSERT INTO titus.radio_verified_artifact_admissions_v1(
  admission_key,work_id,expression_id,manifestation_id,delivery_package_id,
  written_delivery_package_id,asset_id,artifact_role,artifact_sha256,byte_size,
  source_master_sha256,source_revision_sha256,export_receipt_sha256,readback_sha256,
  verification_receipt_sha256,verified_at,source_job_id,source_job_attempt,
  source_worker_id,source_assignment_revision,completion_receipt_sha256)
 VALUES('radio-written-request:'||p_request_id::text,p_work,p_expression,p_manifestation,
  NULL,package_id,asset_id,'written_pdf',p_pdf_sha256,p_pdf_byte_size,NULL,
  p_source_revision_sha256,package.export_receipt_sha256,p_readback_sha256,
  encode(sha256(convert_to(verify_receipt::text,'UTF8')),'hex'),clock_timestamp(),
  NULL,NULL,NULL,NULL,NULL)
 RETURNING * INTO admission;
 RETURN jsonb_build_object('contractVersion','titus_radio_verified_artifact_admission_v1',
  'admissionId',admission.admission_id,'alreadyExists',false,'publication_approved',false);
END
$radio_written_callback$;
REVOKE ALL ON FUNCTION transcript_core_callback_v1.private_admit_radio_written_pdf_v1(
 uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1;
GRANT EXECUTE ON FUNCTION transcript_core_callback_v1.private_admit_radio_written_pdf_v1(
 uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb)
 TO transcript_core_private_callback_executor_v1;

 THEN RETURN false; END IF;
 uid:=auth.uid(); claims:=auth.jwt();
 IF uid IS NULL OR claims->>'role' IS DISTINCT FROM 'authenticated'
  OR coalesce(claims->>'is_anonymous','true')<>'false'
  OR coalesce(claims->>'session_id','') !~ '^[a-f0-9-]{36} (
 package_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 operation_request_id uuid NOT NULL,
 workspace_id uuid NOT NULL REFERENCES transcript_core.workspaces(id) ON DELETE RESTRICT,
 production_id uuid NOT NULL REFERENCES transcript_core.productions(id) ON DELETE RESTRICT,
 manuscript_revision_id uuid NOT NULL REFERENCES transcript_core.manuscript_revisions(id) ON DELETE RESTRICT,
 source_revision_sha256 text NOT NULL CHECK(source_revision_sha256~'^[0-9a-f]{64}$'),
 unit_snapshot_sha256 text NOT NULL CHECK(unit_snapshot_sha256~'^[0-9a-f]{64}$'),
 asset_id uuid NOT NULL REFERENCES transcript_core.assets(id) ON DELETE RESTRICT,
 artifact_sha256 text NOT NULL CHECK(artifact_sha256~'^[0-9a-f]{64}$'),
 byte_size bigint NOT NULL CHECK(byte_size BETWEEN 1 AND 536870912),
 object_id uuid NOT NULL,
 object_version text NOT NULL CHECK(length(object_version) BETWEEN 1 AND 200),
 export_receipt jsonb NOT NULL CHECK(jsonb_typeof(export_receipt)='object'),
 export_receipt_sha256 text NOT NULL CHECK(export_receipt_sha256~'^[0-9a-f]{64}$'),
 readback_sha256 text NOT NULL CHECK(readback_sha256~'^[0-9a-f]{64}$'),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 CHECK(artifact_sha256=readback_sha256),
 UNIQUE(production_id,manuscript_revision_id,artifact_sha256),
 UNIQUE(production_id,manuscript_revision_id,operation_request_id)
);
CREATE TABLE transcript_core.written_delivery_package_artifacts_v1 (
 package_id uuid NOT NULL REFERENCES transcript_core.written_delivery_packages_v1(package_id) ON DELETE RESTRICT,
 asset_id uuid NOT NULL REFERENCES transcript_core.assets(id) ON DELETE RESTRICT,
 artifact_role text NOT NULL CHECK(artifact_role='written_pdf'),
 artifact_sha256 text NOT NULL CHECK(artifact_sha256~'^[0-9a-f]{64}$'),
 byte_size bigint NOT NULL CHECK(byte_size BETWEEN 1 AND 536870912),
 export_receipt_sha256 text NOT NULL CHECK(export_receipt_sha256~'^[0-9a-f]{64}$'),
 readback_sha256 text NOT NULL CHECK(readback_sha256~'^[0-9a-f]{64}$'),
 PRIMARY KEY(package_id,artifact_role),
 UNIQUE(asset_id),
 CHECK(artifact_sha256=readback_sha256)
);
ALTER TABLE transcript_core.written_delivery_packages_v1 ENABLE ROW LEVEL SECURITY;
ALTER TABLE transcript_core.written_delivery_package_artifacts_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON transcript_core.written_delivery_packages_v1,
 transcript_core.written_delivery_package_artifacts_v1 FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION transcript_core.reject_written_delivery_mutation_v1()
RETURNS trigger LANGUAGE plpgsql SET search_path TO pg_catalog AS $written_immutable$
BEGIN
 RAISE EXCEPTION 'native written export receipts are immutable' USING ERRCODE='55000';
END
$written_immutable$;
CREATE TRIGGER written_delivery_package_immutable_v1
 BEFORE UPDATE OR DELETE ON transcript_core.written_delivery_packages_v1
 FOR EACH ROW EXECUTE FUNCTION transcript_core.reject_written_delivery_mutation_v1();
CREATE TRIGGER written_delivery_artifact_immutable_v1
 BEFORE UPDATE OR DELETE ON transcript_core.written_delivery_package_artifacts_v1
 FOR EACH ROW EXECUTE FUNCTION transcript_core.reject_written_delivery_mutation_v1();
REVOKE ALL ON FUNCTION transcript_core.reject_written_delivery_mutation_v1()
 FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION transcript_core.complete_verified_written_export_v1(
 p_production uuid,p_revision uuid,p_object uuid,p_object_version text,
 p_source_revision_sha256 text,p_unit_snapshot_sha256 text,
 p_pdf_sha256 text,p_pdf_byte_size bigint,p_readback_sha256 text,
 p_export_receipt jsonb,p_request_id uuid
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER
SET search_path TO pg_catalog AS $written_complete$
DECLARE uid uuid; claims jsonb; sid uuid; exp_epoch bigint; workspace uuid;
 source_asset transcript_core.assets%ROWTYPE; revision transcript_core.manuscript_revisions%ROWTYPE;
 obj storage.objects%ROWTYPE; asset_id uuid; units_sha text; receipt_sha text; v_package_id uuid;
 prior transcript_core.written_delivery_packages_v1%ROWTYPE; package_id uuid;
BEGIN
 IF p_production IS NULL OR p_revision IS NULL OR p_object IS NULL
  OR p_request_id IS NULL OR p_source_revision_sha256 !~ '^[0-9a-f]{64}$'
  OR p_unit_snapshot_sha256 !~ '^[0-9a-f]{64}$'
  OR p_pdf_sha256 !~ '^[0-9a-f]{64}$' OR p_readback_sha256 IS DISTINCT FROM p_pdf_sha256
  OR p_pdf_byte_size IS NULL OR p_pdf_byte_size NOT BETWEEN 1 AND 536870912
  OR jsonb_typeof(p_export_receipt) IS DISTINCT FROM 'object'
  OR p_export_receipt->'publication_approved' IS DISTINCT FROM 'false'::jsonb
 THEN RAISE EXCEPTION 'exact private written export evidence required' USING ERRCODE='22023'; END IF;

 uid:=auth.uid(); claims:=auth.jwt();
 IF uid IS NULL OR claims->>'role' IS DISTINCT FROM 'authenticated'
  OR coalesce(claims->>'is_anonymous','true')<>'false'
  OR coalesce(claims->>'session_id','') !~ '^[a-f0-9-]{36}$'
  OR coalesce(claims->>'exp','') !~ '^[0-9]{1,12}$'
 THEN RAISE EXCEPTION 'current signed manuscript session required' USING ERRCODE='42501'; END IF;
 sid:=(claims->>'session_id')::uuid; exp_epoch:=(claims->>'exp')::bigint;
 IF exp_epoch<=extract(epoch FROM clock_timestamp()) THEN
  RAISE EXCEPTION 'current signed manuscript session required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM auth.users u JOIN auth.sessions s ON s.user_id=u.id
 WHERE u.id=uid AND s.id=sid AND u.deleted_at IS NULL
  AND u.email_confirmed_at IS NOT NULL
  AND (u.banned_until IS NULL OR u.banned_until<=clock_timestamp())
  AND (s.not_after IS NULL OR s.not_after>clock_timestamp()) FOR SHARE OF u,s;
 IF NOT FOUND THEN RAISE EXCEPTION 'current signed manuscript session required' USING ERRCODE='42501'; END IF;

 SELECT p.workspace_id INTO workspace FROM transcript_core.productions p
 WHERE p.id=p_production AND p.status<>'archived' FOR UPDATE;
 IF workspace IS NULL THEN RAISE EXCEPTION 'current manuscript production required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM transcript_core.workspace_memberships m
 WHERE m.workspace_id=workspace AND m.user_id=uid AND m.role IN ('owner','editor') FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'current manuscript editor required' USING ERRCODE='42501'; END IF;
 SELECT mr.* INTO revision FROM transcript_core.manuscript_revisions mr
 JOIN transcript_core.production_sources ps ON ps.production_id=p_production
  AND ps.manuscript_revision_id=mr.id AND ps.script_revision_id IS NULL
 JOIN transcript_core.manuscript_documents md ON md.id=mr.manuscript_document_id
 WHERE mr.id=p_revision AND md.workspace_id=workspace
  AND mr.content_hash=p_source_revision_sha256 FOR SHARE OF mr,ps,md;
 IF revision.id IS NULL THEN RAISE EXCEPTION 'selected native manuscript revision changed' USING ERRCODE='23514'; END IF;
 SELECT a.* INTO source_asset FROM transcript_core.assets a
 WHERE a.id=revision.source_asset_id AND a.workspace_id=workspace
  AND a.provenance_class='manuscript_source'
  AND a.storage_bucket='transcript-core-script-sources' FOR SHARE;
 IF source_asset.id IS NULL THEN RAISE EXCEPTION 'native manuscript source asset unavailable' USING ERRCODE='23514'; END IF;

 SELECT encode(sha256(convert_to(coalesce(jsonb_agg(jsonb_build_object(
   'sequence',n.sequence,'kind',n.unit_kind,'chapterKey',n.chapter_key,
   'chapterTitle',n.chapter_title,'povKey',n.pov_key,'povDisplayName',n.pov_display_name,
   'text',n.text,'sourceAnchor',n.source_anchor) ORDER BY n.sequence)::text,'[]'),'UTF8')),'hex')
 INTO units_sha FROM transcript_core.narration_units n
 WHERE n.manuscript_revision_id=p_revision;
 IF units_sha IS DISTINCT FROM p_unit_snapshot_sha256 THEN
  RAISE EXCEPTION 'native written export does not match ordered manuscript units' USING ERRCODE='23514'; END IF;
 obj:=transcript_core.require_verified_written_object_v1(workspace,p_object,p_object_version,p_pdf_byte_size);
 receipt_sha:=encode(sha256(convert_to(p_export_receipt::text,'UTF8')),'hex');
 IF p_export_receipt->>'productionId' IS DISTINCT FROM p_production::text
  OR p_export_receipt->>'manuscriptRevisionId' IS DISTINCT FROM p_revision::text
  OR p_export_receipt->>'sourceRevisionSha256' IS DISTINCT FROM p_source_revision_sha256
  OR p_export_receipt->>'unitSnapshotSha256' IS DISTINCT FROM units_sha
  OR p_export_receipt->>'pdfSha256' IS DISTINCT FROM p_pdf_sha256
  OR p_export_receipt->>'byteSize' IS DISTINCT FROM p_pdf_byte_size::text
  OR p_export_receipt->>'objectId' IS DISTINCT FROM p_object::text
  OR p_export_receipt->>'objectVersion' IS DISTINCT FROM p_object_version
 THEN RAISE EXCEPTION 'written export receipt identity mismatch' USING ERRCODE='23514'; END IF;
 SELECT * INTO prior FROM transcript_core.written_delivery_packages_v1
 WHERE production_id=p_production AND manuscript_revision_id=p_revision
  AND operation_request_id=p_request_id;
 IF prior.package_id IS NOT NULL THEN
  IF prior.artifact_sha256 IS DISTINCT FROM p_pdf_sha256
   OR prior.source_revision_sha256 IS DISTINCT FROM p_source_revision_sha256
   OR prior.unit_snapshot_sha256 IS DISTINCT FROM units_sha
   OR prior.asset_id IS DISTINCT FROM (
    SELECT a.id FROM transcript_core.assets a
    WHERE a.workspace_id=workspace AND a.storage_bucket=obj.bucket_id AND a.storage_path=obj.name)
   OR prior.export_receipt_sha256 IS DISTINCT FROM receipt_sha
   OR prior.object_id IS DISTINCT FROM p_object OR prior.object_version IS DISTINCT FROM p_object_version
  THEN RAISE EXCEPTION 'conflicting written export replay' USING ERRCODE='23505'; END IF;
  RETURN jsonb_build_object('contractVersion','transcript_core_written_delivery_v1',
   'packageId',prior.package_id,'assetId',prior.asset_id,'alreadyExists',true);
 END IF;

 INSERT INTO transcript_core.assets(workspace_id,provenance_class,storage_bucket,storage_path,
  content_hash,mime_type,byte_size)
 VALUES(workspace,'written_export',obj.bucket_id,obj.name,p_pdf_sha256,'application/pdf',p_pdf_byte_size)
 ON CONFLICT(workspace_id,storage_bucket,storage_path) DO NOTHING;
 SELECT a.id INTO asset_id FROM transcript_core.assets a
 WHERE a.workspace_id=workspace AND a.storage_bucket=obj.bucket_id AND a.storage_path=obj.name
  AND a.provenance_class='written_export' AND a.content_hash=p_pdf_sha256
  AND a.mime_type='application/pdf' AND a.byte_size=p_pdf_byte_size FOR SHARE;
 IF asset_id IS NULL THEN RAISE EXCEPTION 'existing Storage asset conflicts with written PDF' USING ERRCODE='23505'; END IF;
 INSERT INTO transcript_core.written_delivery_packages_v1(
  operation_request_id,workspace_id,production_id,manuscript_revision_id,source_revision_sha256,
  unit_snapshot_sha256,asset_id,artifact_sha256,byte_size,object_id,object_version,
  export_receipt,export_receipt_sha256,readback_sha256)
 VALUES(p_request_id,workspace,p_production,p_revision,p_source_revision_sha256,units_sha,
  asset_id,p_pdf_sha256,p_pdf_byte_size,p_object,p_object_version,p_export_receipt,
  receipt_sha,p_readback_sha256)
 RETURNING package_id INTO v_package_id;
 INSERT INTO transcript_core.written_delivery_package_artifacts_v1(
  package_id,asset_id,artifact_role,artifact_sha256,byte_size,export_receipt_sha256,readback_sha256)
 VALUES(v_package_id,asset_id,'written_pdf',p_pdf_sha256,p_pdf_byte_size,receipt_sha,p_readback_sha256);
 RETURN jsonb_build_object('contractVersion','transcript_core_written_delivery_v1',
  'packageId',v_package_id,'assetId',asset_id,'exportReceiptSha256',receipt_sha,'alreadyExists',false);
END
$written_complete$;

CREATE FUNCTION transcript_core_callback_v1.private_complete_verified_written_export_v1(
 p_production uuid,p_revision uuid,p_object uuid,p_object_version text,
 p_source_revision_sha256 text,p_unit_snapshot_sha256 text,
 p_pdf_sha256 text,p_pdf_byte_size bigint,p_readback_sha256 text,
 p_export_receipt jsonb,p_request_id uuid
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path TO pg_catalog AS $private_written$
BEGIN
 IF session_user<>'transcript_core_private_callback_runtime_v1' THEN
  RAISE EXCEPTION 'dedicated private callback runtime required' USING ERRCODE='42501'; END IF;
 RETURN transcript_core.complete_verified_written_export_v1(
  p_production,p_revision,p_object,p_object_version,p_source_revision_sha256,
  p_unit_snapshot_sha256,p_pdf_sha256,p_pdf_byte_size,p_readback_sha256,
  p_export_receipt,p_request_id);
END
$private_written$;
REVOKE ALL ON FUNCTION transcript_core_callback_v1.private_complete_verified_written_export_v1(
 uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb,uuid)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1;
GRANT EXECUTE ON FUNCTION transcript_core_callback_v1.private_complete_verified_written_export_v1(
 uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb,uuid)
 TO transcript_core_private_callback_executor_v1;

-- One shared package-source view keeps downstream Radio consumers independent
-- of the audio package table for written PDF realizations.
CREATE VIEW titus.radio_verified_artifact_packages_v1 AS
 SELECT b.delivery_package_id AS package_id,b.asset_id,b.artifact_role,
  b.artifact_sha256,b.byte_size,b.source_master_sha256,b.export_receipt_sha256
 FROM transcript_core.delivery_package_artifacts b
 UNION ALL
 SELECT b.package_id,b.asset_id,b.artifact_role,b.artifact_sha256,b.byte_size,
  NULL::text AS source_master_sha256,b.export_receipt_sha256
 FROM transcript_core.written_delivery_package_artifacts_v1 b;
REVOKE ALL ON titus.radio_verified_artifact_packages_v1 FROM PUBLIC,anon,authenticated,service_role;

ALTER TABLE titus.radio_verified_artifact_admissions_v1
 ALTER COLUMN source_master_sha256 DROP NOT NULL,
 ADD COLUMN source_revision_sha256 text,
 ADD CONSTRAINT radio_written_revision_hash_shape_v1 CHECK (
  (artifact_role='listening_mp3' AND source_master_sha256 IS NOT NULL AND source_revision_sha256 IS NULL)
  OR (artifact_role='written_pdf' AND source_master_sha256 IS NULL
      AND source_revision_sha256~'^[0-9a-f]{64}$')
 ),
 ADD CONSTRAINT radio_written_package_fk_v1 FOREIGN KEY(written_delivery_package_id)
  REFERENCES transcript_core.written_delivery_packages_v1(package_id) ON DELETE RESTRICT;


-- Radio consumes the native PDF package only after the trusted callback
-- confirms its independent institutional Work/Expression/Manifestation map.
CREATE FUNCTION transcript_core_callback_v1.private_admit_radio_written_pdf_v1(
 p_ledger uuid,p_production uuid,p_revision uuid,
 p_work uuid,p_expression uuid,p_manifestation uuid,p_request_id uuid,
 p_object uuid,p_object_version text,p_source_revision_sha256 text,
 p_unit_snapshot_sha256 text,p_pdf_sha256 text,p_pdf_byte_size bigint,
 p_readback_sha256 text,p_export_receipt jsonb
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path TO pg_catalog AS $radio_written_callback$
DECLARE binding titus.radio_transcript_source_bindings_v1%ROWTYPE;
 native_receipt jsonb; package_id uuid; asset_id uuid; receipt_sha text;
 package transcript_core.written_delivery_packages_v1%ROWTYPE;
 admission titus.radio_verified_artifact_admissions_v1%ROWTYPE; verify_receipt jsonb;
BEGIN
 IF session_user<>'transcript_core_private_callback_runtime_v1' THEN
  RAISE EXCEPTION 'dedicated private callback runtime required' USING ERRCODE='42501'; END IF;
 IF p_ledger IS NULL OR p_production IS NULL OR p_revision IS NULL
  OR p_work IS NULL OR p_expression IS NULL OR p_manifestation IS NULL
  OR p_request_id IS NULL OR p_object IS NULL
  OR p_source_revision_sha256 !~ '^[0-9a-f]{64}$'
  OR p_unit_snapshot_sha256 !~ '^[0-9a-f]{64}$'
  OR p_pdf_sha256 !~ '^[0-9a-f]{64}$'
  OR p_readback_sha256 IS DISTINCT FROM p_pdf_sha256
 THEN RAISE EXCEPTION 'exact written Edition export admission required' USING ERRCODE='22023'; END IF;

 SELECT * INTO binding FROM titus.radio_transcript_source_bindings_v1 b
 WHERE b.ledger_id=p_ledger AND b.production_id=p_production
  AND b.manuscript_revision_id=p_revision AND b.work_id=p_work
  AND b.expression_id=p_expression AND b.manifestation_id=p_manifestation
 FOR SHARE;
 IF binding.binding_id IS NULL THEN
  RAISE EXCEPTION 'current institutional WEM source binding required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM wnph.historical_works w
 JOIN wnph.expressions e ON e.id=p_expression AND e.work_id=w.id
 JOIN wnph.expression_manifestations em ON em.expression_id=e.id AND em.manifestation_id=p_manifestation
 JOIN wnph.manifestations m ON m.id=p_manifestation AND m.status='established'
 WHERE w.id=p_work FOR SHARE OF w,e,em,m;
 IF NOT FOUND THEN RAISE EXCEPTION 'exact canonical WEM correspondence required' USING ERRCODE='42501'; END IF;

 native_receipt:=transcript_core_callback_v1.private_complete_verified_written_export_v1(
  p_production,p_revision,p_object,p_object_version,p_source_revision_sha256,
  p_unit_snapshot_sha256,p_pdf_sha256,p_pdf_byte_size,p_readback_sha256,
  p_export_receipt,p_request_id);
 package_id:=(native_receipt->>'packageId')::uuid;
 asset_id:=(native_receipt->>'assetId')::uuid;
 IF package_id IS NULL OR asset_id IS NULL THEN
  RAISE EXCEPTION 'native Transcript Core written package missing' USING ERRCODE='23514'; END IF;
 SELECT * INTO STRICT package FROM transcript_core.written_delivery_packages_v1 p
 WHERE p.package_id=package_id AND p.production_id=p_production
  AND p.manuscript_revision_id=p_revision AND p.asset_id=asset_id
  AND p.source_revision_sha256=p_source_revision_sha256
  AND p.unit_snapshot_sha256=p_unit_snapshot_sha256
  AND p.artifact_sha256=p_pdf_sha256 AND p.readback_sha256=p_pdf_sha256
  AND p.export_receipt_sha256=native_receipt->>'exportReceiptSha256'
 FOR SHARE;
 PERFORM 1 FROM transcript_core.written_delivery_package_artifacts_v1 a
 JOIN transcript_core.assets x ON x.id=a.asset_id
 WHERE a.package_id=package_id AND a.asset_id=asset_id
  AND a.artifact_role='written_pdf' AND a.artifact_sha256=p_pdf_sha256
  AND a.readback_sha256=p_pdf_sha256 AND a.byte_size=p_pdf_byte_size
  AND x.workspace_id=package.workspace_id AND x.provenance_class='written_export'
  AND x.storage_bucket='transcript-core-generated-renders'
  AND x.content_hash=p_pdf_sha256 AND x.mime_type='application/pdf'
  AND x.byte_size=p_pdf_byte_size
 FOR SHARE OF a,x;
 IF NOT FOUND THEN RAISE EXCEPTION 'native written PDF asset correspondence required' USING ERRCODE='23514'; END IF;

 receipt_sha:=encode(sha256(convert_to(native_receipt::text,'UTF8')),'hex');
 verify_receipt:=jsonb_build_object('contractVersion','titus_radio_written_artifact_verified_v1',
  'sourceBindingId',binding.binding_id,'writtenPackageId',package_id,'assetId',asset_id,
  'workId',p_work,'expressionId',p_expression,'manifestationId',p_manifestation,
  'sourceRevisionSha256',p_source_revision_sha256,'unitSnapshotSha256',p_unit_snapshot_sha256,
  'artifactSha256',p_pdf_sha256,'byteSize',p_pdf_byte_size,'readbackSha256',p_readback_sha256,
  'exportReceiptSha256',package.export_receipt_sha256,'nativeReceiptSha256',receipt_sha,
  'publication_approved',false);
 SELECT * INTO admission FROM titus.radio_verified_artifact_admissions_v1 a
 WHERE a.admission_key='radio-written-request:'||p_request_id::text;
 IF admission.admission_id IS NOT NULL THEN
  IF admission.work_id IS DISTINCT FROM p_work
   OR admission.expression_id IS DISTINCT FROM p_expression
   OR admission.manifestation_id IS DISTINCT FROM p_manifestation
   OR admission.written_delivery_package_id IS DISTINCT FROM package_id
   OR admission.asset_id IS DISTINCT FROM asset_id
   OR admission.artifact_sha256 IS DISTINCT FROM p_pdf_sha256
   OR admission.source_revision_sha256 IS DISTINCT FROM p_source_revision_sha256
   OR admission.export_receipt_sha256 IS DISTINCT FROM package.export_receipt_sha256
   OR admission.readback_sha256 IS DISTINCT FROM p_readback_sha256
   OR admission.verification_receipt_sha256 IS DISTINCT FROM encode(sha256(convert_to(verify_receipt::text,'UTF8')),'hex')
  THEN RAISE EXCEPTION 'conflicting written artifact replay' USING ERRCODE='23505'; END IF;
  RETURN jsonb_build_object('contractVersion','titus_radio_verified_artifact_admission_v1',
   'admissionId',admission.admission_id,'alreadyExists',true,'publication_approved',false);
 END IF;
 INSERT INTO titus.radio_verified_artifact_admissions_v1(
  admission_key,work_id,expression_id,manifestation_id,delivery_package_id,
  written_delivery_package_id,asset_id,artifact_role,artifact_sha256,byte_size,
  source_master_sha256,source_revision_sha256,export_receipt_sha256,readback_sha256,
  verification_receipt_sha256,verified_at,source_job_id,source_job_attempt,
  source_worker_id,source_assignment_revision,completion_receipt_sha256)
 VALUES('radio-written-request:'||p_request_id::text,p_work,p_expression,p_manifestation,
  NULL,package_id,asset_id,'written_pdf',p_pdf_sha256,p_pdf_byte_size,NULL,
  p_source_revision_sha256,package.export_receipt_sha256,p_readback_sha256,
  encode(sha256(convert_to(verify_receipt::text,'UTF8')),'hex'),clock_timestamp(),
  NULL,NULL,NULL,NULL,NULL)
 RETURNING * INTO admission;
 RETURN jsonb_build_object('contractVersion','titus_radio_verified_artifact_admission_v1',
  'admissionId',admission.admission_id,'alreadyExists',false,'publication_approved',false);
END
$radio_written_callback$;
REVOKE ALL ON FUNCTION transcript_core_callback_v1.private_admit_radio_written_pdf_v1(
 uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1;
GRANT EXECUTE ON FUNCTION transcript_core_callback_v1.private_admit_radio_written_pdf_v1(
 uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb)
 TO transcript_core_private_callback_executor_v1;

  OR coalesce(claims->>'exp','') !~ '^[0-9]{1,12} (
 package_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 operation_request_id uuid NOT NULL,
 workspace_id uuid NOT NULL REFERENCES transcript_core.workspaces(id) ON DELETE RESTRICT,
 production_id uuid NOT NULL REFERENCES transcript_core.productions(id) ON DELETE RESTRICT,
 manuscript_revision_id uuid NOT NULL REFERENCES transcript_core.manuscript_revisions(id) ON DELETE RESTRICT,
 source_revision_sha256 text NOT NULL CHECK(source_revision_sha256~'^[0-9a-f]{64}$'),
 unit_snapshot_sha256 text NOT NULL CHECK(unit_snapshot_sha256~'^[0-9a-f]{64}$'),
 asset_id uuid NOT NULL REFERENCES transcript_core.assets(id) ON DELETE RESTRICT,
 artifact_sha256 text NOT NULL CHECK(artifact_sha256~'^[0-9a-f]{64}$'),
 byte_size bigint NOT NULL CHECK(byte_size BETWEEN 1 AND 536870912),
 object_id uuid NOT NULL,
 object_version text NOT NULL CHECK(length(object_version) BETWEEN 1 AND 200),
 export_receipt jsonb NOT NULL CHECK(jsonb_typeof(export_receipt)='object'),
 export_receipt_sha256 text NOT NULL CHECK(export_receipt_sha256~'^[0-9a-f]{64}$'),
 readback_sha256 text NOT NULL CHECK(readback_sha256~'^[0-9a-f]{64}$'),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 CHECK(artifact_sha256=readback_sha256),
 UNIQUE(production_id,manuscript_revision_id,artifact_sha256),
 UNIQUE(production_id,manuscript_revision_id,operation_request_id)
);
CREATE TABLE transcript_core.written_delivery_package_artifacts_v1 (
 package_id uuid NOT NULL REFERENCES transcript_core.written_delivery_packages_v1(package_id) ON DELETE RESTRICT,
 asset_id uuid NOT NULL REFERENCES transcript_core.assets(id) ON DELETE RESTRICT,
 artifact_role text NOT NULL CHECK(artifact_role='written_pdf'),
 artifact_sha256 text NOT NULL CHECK(artifact_sha256~'^[0-9a-f]{64}$'),
 byte_size bigint NOT NULL CHECK(byte_size BETWEEN 1 AND 536870912),
 export_receipt_sha256 text NOT NULL CHECK(export_receipt_sha256~'^[0-9a-f]{64}$'),
 readback_sha256 text NOT NULL CHECK(readback_sha256~'^[0-9a-f]{64}$'),
 PRIMARY KEY(package_id,artifact_role),
 UNIQUE(asset_id),
 CHECK(artifact_sha256=readback_sha256)
);
ALTER TABLE transcript_core.written_delivery_packages_v1 ENABLE ROW LEVEL SECURITY;
ALTER TABLE transcript_core.written_delivery_package_artifacts_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON transcript_core.written_delivery_packages_v1,
 transcript_core.written_delivery_package_artifacts_v1 FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION transcript_core.reject_written_delivery_mutation_v1()
RETURNS trigger LANGUAGE plpgsql SET search_path TO pg_catalog AS $written_immutable$
BEGIN
 RAISE EXCEPTION 'native written export receipts are immutable' USING ERRCODE='55000';
END
$written_immutable$;
CREATE TRIGGER written_delivery_package_immutable_v1
 BEFORE UPDATE OR DELETE ON transcript_core.written_delivery_packages_v1
 FOR EACH ROW EXECUTE FUNCTION transcript_core.reject_written_delivery_mutation_v1();
CREATE TRIGGER written_delivery_artifact_immutable_v1
 BEFORE UPDATE OR DELETE ON transcript_core.written_delivery_package_artifacts_v1
 FOR EACH ROW EXECUTE FUNCTION transcript_core.reject_written_delivery_mutation_v1();
REVOKE ALL ON FUNCTION transcript_core.reject_written_delivery_mutation_v1()
 FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION transcript_core.complete_verified_written_export_v1(
 p_production uuid,p_revision uuid,p_object uuid,p_object_version text,
 p_source_revision_sha256 text,p_unit_snapshot_sha256 text,
 p_pdf_sha256 text,p_pdf_byte_size bigint,p_readback_sha256 text,
 p_export_receipt jsonb,p_request_id uuid
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER
SET search_path TO pg_catalog AS $written_complete$
DECLARE uid uuid; claims jsonb; sid uuid; exp_epoch bigint; workspace uuid;
 source_asset transcript_core.assets%ROWTYPE; revision transcript_core.manuscript_revisions%ROWTYPE;
 obj storage.objects%ROWTYPE; asset_id uuid; units_sha text; receipt_sha text; v_package_id uuid;
 prior transcript_core.written_delivery_packages_v1%ROWTYPE; package_id uuid;
BEGIN
 IF p_production IS NULL OR p_revision IS NULL OR p_object IS NULL
  OR p_request_id IS NULL OR p_source_revision_sha256 !~ '^[0-9a-f]{64}$'
  OR p_unit_snapshot_sha256 !~ '^[0-9a-f]{64}$'
  OR p_pdf_sha256 !~ '^[0-9a-f]{64}$' OR p_readback_sha256 IS DISTINCT FROM p_pdf_sha256
  OR p_pdf_byte_size IS NULL OR p_pdf_byte_size NOT BETWEEN 1 AND 536870912
  OR jsonb_typeof(p_export_receipt) IS DISTINCT FROM 'object'
  OR p_export_receipt->'publication_approved' IS DISTINCT FROM 'false'::jsonb
 THEN RAISE EXCEPTION 'exact private written export evidence required' USING ERRCODE='22023'; END IF;

 uid:=auth.uid(); claims:=auth.jwt();
 IF uid IS NULL OR claims->>'role' IS DISTINCT FROM 'authenticated'
  OR coalesce(claims->>'is_anonymous','true')<>'false'
  OR coalesce(claims->>'session_id','') !~ '^[a-f0-9-]{36}$'
  OR coalesce(claims->>'exp','') !~ '^[0-9]{1,12}$'
 THEN RAISE EXCEPTION 'current signed manuscript session required' USING ERRCODE='42501'; END IF;
 sid:=(claims->>'session_id')::uuid; exp_epoch:=(claims->>'exp')::bigint;
 IF exp_epoch<=extract(epoch FROM clock_timestamp()) THEN
  RAISE EXCEPTION 'current signed manuscript session required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM auth.users u JOIN auth.sessions s ON s.user_id=u.id
 WHERE u.id=uid AND s.id=sid AND u.deleted_at IS NULL
  AND u.email_confirmed_at IS NOT NULL
  AND (u.banned_until IS NULL OR u.banned_until<=clock_timestamp())
  AND (s.not_after IS NULL OR s.not_after>clock_timestamp()) FOR SHARE OF u,s;
 IF NOT FOUND THEN RAISE EXCEPTION 'current signed manuscript session required' USING ERRCODE='42501'; END IF;

 SELECT p.workspace_id INTO workspace FROM transcript_core.productions p
 WHERE p.id=p_production AND p.status<>'archived' FOR UPDATE;
 IF workspace IS NULL THEN RAISE EXCEPTION 'current manuscript production required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM transcript_core.workspace_memberships m
 WHERE m.workspace_id=workspace AND m.user_id=uid AND m.role IN ('owner','editor') FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'current manuscript editor required' USING ERRCODE='42501'; END IF;
 SELECT mr.* INTO revision FROM transcript_core.manuscript_revisions mr
 JOIN transcript_core.production_sources ps ON ps.production_id=p_production
  AND ps.manuscript_revision_id=mr.id AND ps.script_revision_id IS NULL
 JOIN transcript_core.manuscript_documents md ON md.id=mr.manuscript_document_id
 WHERE mr.id=p_revision AND md.workspace_id=workspace
  AND mr.content_hash=p_source_revision_sha256 FOR SHARE OF mr,ps,md;
 IF revision.id IS NULL THEN RAISE EXCEPTION 'selected native manuscript revision changed' USING ERRCODE='23514'; END IF;
 SELECT a.* INTO source_asset FROM transcript_core.assets a
 WHERE a.id=revision.source_asset_id AND a.workspace_id=workspace
  AND a.provenance_class='manuscript_source'
  AND a.storage_bucket='transcript-core-script-sources' FOR SHARE;
 IF source_asset.id IS NULL THEN RAISE EXCEPTION 'native manuscript source asset unavailable' USING ERRCODE='23514'; END IF;

 SELECT encode(sha256(convert_to(coalesce(jsonb_agg(jsonb_build_object(
   'sequence',n.sequence,'kind',n.unit_kind,'chapterKey',n.chapter_key,
   'chapterTitle',n.chapter_title,'povKey',n.pov_key,'povDisplayName',n.pov_display_name,
   'text',n.text,'sourceAnchor',n.source_anchor) ORDER BY n.sequence)::text,'[]'),'UTF8')),'hex')
 INTO units_sha FROM transcript_core.narration_units n
 WHERE n.manuscript_revision_id=p_revision;
 IF units_sha IS DISTINCT FROM p_unit_snapshot_sha256 THEN
  RAISE EXCEPTION 'native written export does not match ordered manuscript units' USING ERRCODE='23514'; END IF;
 obj:=transcript_core.require_verified_written_object_v1(workspace,p_object,p_object_version,p_pdf_byte_size);
 receipt_sha:=encode(sha256(convert_to(p_export_receipt::text,'UTF8')),'hex');
 IF p_export_receipt->>'productionId' IS DISTINCT FROM p_production::text
  OR p_export_receipt->>'manuscriptRevisionId' IS DISTINCT FROM p_revision::text
  OR p_export_receipt->>'sourceRevisionSha256' IS DISTINCT FROM p_source_revision_sha256
  OR p_export_receipt->>'unitSnapshotSha256' IS DISTINCT FROM units_sha
  OR p_export_receipt->>'pdfSha256' IS DISTINCT FROM p_pdf_sha256
  OR p_export_receipt->>'byteSize' IS DISTINCT FROM p_pdf_byte_size::text
  OR p_export_receipt->>'objectId' IS DISTINCT FROM p_object::text
  OR p_export_receipt->>'objectVersion' IS DISTINCT FROM p_object_version
 THEN RAISE EXCEPTION 'written export receipt identity mismatch' USING ERRCODE='23514'; END IF;
 SELECT * INTO prior FROM transcript_core.written_delivery_packages_v1
 WHERE production_id=p_production AND manuscript_revision_id=p_revision
  AND operation_request_id=p_request_id;
 IF prior.package_id IS NOT NULL THEN
  IF prior.artifact_sha256 IS DISTINCT FROM p_pdf_sha256
   OR prior.source_revision_sha256 IS DISTINCT FROM p_source_revision_sha256
   OR prior.unit_snapshot_sha256 IS DISTINCT FROM units_sha
   OR prior.asset_id IS DISTINCT FROM (
    SELECT a.id FROM transcript_core.assets a
    WHERE a.workspace_id=workspace AND a.storage_bucket=obj.bucket_id AND a.storage_path=obj.name)
   OR prior.export_receipt_sha256 IS DISTINCT FROM receipt_sha
   OR prior.object_id IS DISTINCT FROM p_object OR prior.object_version IS DISTINCT FROM p_object_version
  THEN RAISE EXCEPTION 'conflicting written export replay' USING ERRCODE='23505'; END IF;
  RETURN jsonb_build_object('contractVersion','transcript_core_written_delivery_v1',
   'packageId',prior.package_id,'assetId',prior.asset_id,'alreadyExists',true);
 END IF;

 INSERT INTO transcript_core.assets(workspace_id,provenance_class,storage_bucket,storage_path,
  content_hash,mime_type,byte_size)
 VALUES(workspace,'written_export',obj.bucket_id,obj.name,p_pdf_sha256,'application/pdf',p_pdf_byte_size)
 ON CONFLICT(workspace_id,storage_bucket,storage_path) DO NOTHING;
 SELECT a.id INTO asset_id FROM transcript_core.assets a
 WHERE a.workspace_id=workspace AND a.storage_bucket=obj.bucket_id AND a.storage_path=obj.name
  AND a.provenance_class='written_export' AND a.content_hash=p_pdf_sha256
  AND a.mime_type='application/pdf' AND a.byte_size=p_pdf_byte_size FOR SHARE;
 IF asset_id IS NULL THEN RAISE EXCEPTION 'existing Storage asset conflicts with written PDF' USING ERRCODE='23505'; END IF;
 INSERT INTO transcript_core.written_delivery_packages_v1(
  operation_request_id,workspace_id,production_id,manuscript_revision_id,source_revision_sha256,
  unit_snapshot_sha256,asset_id,artifact_sha256,byte_size,object_id,object_version,
  export_receipt,export_receipt_sha256,readback_sha256)
 VALUES(p_request_id,workspace,p_production,p_revision,p_source_revision_sha256,units_sha,
  asset_id,p_pdf_sha256,p_pdf_byte_size,p_object,p_object_version,p_export_receipt,
  receipt_sha,p_readback_sha256)
 RETURNING package_id INTO v_package_id;
 INSERT INTO transcript_core.written_delivery_package_artifacts_v1(
  package_id,asset_id,artifact_role,artifact_sha256,byte_size,export_receipt_sha256,readback_sha256)
 VALUES(v_package_id,asset_id,'written_pdf',p_pdf_sha256,p_pdf_byte_size,receipt_sha,p_readback_sha256);
 RETURN jsonb_build_object('contractVersion','transcript_core_written_delivery_v1',
  'packageId',v_package_id,'assetId',asset_id,'exportReceiptSha256',receipt_sha,'alreadyExists',false);
END
$written_complete$;

CREATE FUNCTION transcript_core_callback_v1.private_complete_verified_written_export_v1(
 p_production uuid,p_revision uuid,p_object uuid,p_object_version text,
 p_source_revision_sha256 text,p_unit_snapshot_sha256 text,
 p_pdf_sha256 text,p_pdf_byte_size bigint,p_readback_sha256 text,
 p_export_receipt jsonb,p_request_id uuid
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path TO pg_catalog AS $private_written$
BEGIN
 IF session_user<>'transcript_core_private_callback_runtime_v1' THEN
  RAISE EXCEPTION 'dedicated private callback runtime required' USING ERRCODE='42501'; END IF;
 RETURN transcript_core.complete_verified_written_export_v1(
  p_production,p_revision,p_object,p_object_version,p_source_revision_sha256,
  p_unit_snapshot_sha256,p_pdf_sha256,p_pdf_byte_size,p_readback_sha256,
  p_export_receipt,p_request_id);
END
$private_written$;
REVOKE ALL ON FUNCTION transcript_core_callback_v1.private_complete_verified_written_export_v1(
 uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb,uuid)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1;
GRANT EXECUTE ON FUNCTION transcript_core_callback_v1.private_complete_verified_written_export_v1(
 uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb,uuid)
 TO transcript_core_private_callback_executor_v1;

-- One shared package-source view keeps downstream Radio consumers independent
-- of the audio package table for written PDF realizations.
CREATE VIEW titus.radio_verified_artifact_packages_v1 AS
 SELECT b.delivery_package_id AS package_id,b.asset_id,b.artifact_role,
  b.artifact_sha256,b.byte_size,b.source_master_sha256,b.export_receipt_sha256
 FROM transcript_core.delivery_package_artifacts b
 UNION ALL
 SELECT b.package_id,b.asset_id,b.artifact_role,b.artifact_sha256,b.byte_size,
  NULL::text AS source_master_sha256,b.export_receipt_sha256
 FROM transcript_core.written_delivery_package_artifacts_v1 b;
REVOKE ALL ON titus.radio_verified_artifact_packages_v1 FROM PUBLIC,anon,authenticated,service_role;

ALTER TABLE titus.radio_verified_artifact_admissions_v1
 ALTER COLUMN source_master_sha256 DROP NOT NULL,
 ADD COLUMN source_revision_sha256 text,
 ADD CONSTRAINT radio_written_revision_hash_shape_v1 CHECK (
  (artifact_role='listening_mp3' AND source_master_sha256 IS NOT NULL AND source_revision_sha256 IS NULL)
  OR (artifact_role='written_pdf' AND source_master_sha256 IS NULL
      AND source_revision_sha256~'^[0-9a-f]{64}$')
 ),
 ADD CONSTRAINT radio_written_package_fk_v1 FOREIGN KEY(written_delivery_package_id)
  REFERENCES transcript_core.written_delivery_packages_v1(package_id) ON DELETE RESTRICT;


-- Radio consumes the native PDF package only after the trusted callback
-- confirms its independent institutional Work/Expression/Manifestation map.
CREATE FUNCTION transcript_core_callback_v1.private_admit_radio_written_pdf_v1(
 p_ledger uuid,p_production uuid,p_revision uuid,
 p_work uuid,p_expression uuid,p_manifestation uuid,p_request_id uuid,
 p_object uuid,p_object_version text,p_source_revision_sha256 text,
 p_unit_snapshot_sha256 text,p_pdf_sha256 text,p_pdf_byte_size bigint,
 p_readback_sha256 text,p_export_receipt jsonb
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path TO pg_catalog AS $radio_written_callback$
DECLARE binding titus.radio_transcript_source_bindings_v1%ROWTYPE;
 native_receipt jsonb; package_id uuid; asset_id uuid; receipt_sha text;
 package transcript_core.written_delivery_packages_v1%ROWTYPE;
 admission titus.radio_verified_artifact_admissions_v1%ROWTYPE; verify_receipt jsonb;
BEGIN
 IF session_user<>'transcript_core_private_callback_runtime_v1' THEN
  RAISE EXCEPTION 'dedicated private callback runtime required' USING ERRCODE='42501'; END IF;
 IF p_ledger IS NULL OR p_production IS NULL OR p_revision IS NULL
  OR p_work IS NULL OR p_expression IS NULL OR p_manifestation IS NULL
  OR p_request_id IS NULL OR p_object IS NULL
  OR p_source_revision_sha256 !~ '^[0-9a-f]{64}$'
  OR p_unit_snapshot_sha256 !~ '^[0-9a-f]{64}$'
  OR p_pdf_sha256 !~ '^[0-9a-f]{64}$'
  OR p_readback_sha256 IS DISTINCT FROM p_pdf_sha256
 THEN RAISE EXCEPTION 'exact written Edition export admission required' USING ERRCODE='22023'; END IF;

 SELECT * INTO binding FROM titus.radio_transcript_source_bindings_v1 b
 WHERE b.ledger_id=p_ledger AND b.production_id=p_production
  AND b.manuscript_revision_id=p_revision AND b.work_id=p_work
  AND b.expression_id=p_expression AND b.manifestation_id=p_manifestation
 FOR SHARE;
 IF binding.binding_id IS NULL THEN
  RAISE EXCEPTION 'current institutional WEM source binding required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM wnph.historical_works w
 JOIN wnph.expressions e ON e.id=p_expression AND e.work_id=w.id
 JOIN wnph.expression_manifestations em ON em.expression_id=e.id AND em.manifestation_id=p_manifestation
 JOIN wnph.manifestations m ON m.id=p_manifestation AND m.status='established'
 WHERE w.id=p_work FOR SHARE OF w,e,em,m;
 IF NOT FOUND THEN RAISE EXCEPTION 'exact canonical WEM correspondence required' USING ERRCODE='42501'; END IF;

 native_receipt:=transcript_core_callback_v1.private_complete_verified_written_export_v1(
  p_production,p_revision,p_object,p_object_version,p_source_revision_sha256,
  p_unit_snapshot_sha256,p_pdf_sha256,p_pdf_byte_size,p_readback_sha256,
  p_export_receipt,p_request_id);
 package_id:=(native_receipt->>'packageId')::uuid;
 asset_id:=(native_receipt->>'assetId')::uuid;
 IF package_id IS NULL OR asset_id IS NULL THEN
  RAISE EXCEPTION 'native Transcript Core written package missing' USING ERRCODE='23514'; END IF;
 SELECT * INTO STRICT package FROM transcript_core.written_delivery_packages_v1 p
 WHERE p.package_id=package_id AND p.production_id=p_production
  AND p.manuscript_revision_id=p_revision AND p.asset_id=asset_id
  AND p.source_revision_sha256=p_source_revision_sha256
  AND p.unit_snapshot_sha256=p_unit_snapshot_sha256
  AND p.artifact_sha256=p_pdf_sha256 AND p.readback_sha256=p_pdf_sha256
  AND p.export_receipt_sha256=native_receipt->>'exportReceiptSha256'
 FOR SHARE;
 PERFORM 1 FROM transcript_core.written_delivery_package_artifacts_v1 a
 JOIN transcript_core.assets x ON x.id=a.asset_id
 WHERE a.package_id=package_id AND a.asset_id=asset_id
  AND a.artifact_role='written_pdf' AND a.artifact_sha256=p_pdf_sha256
  AND a.readback_sha256=p_pdf_sha256 AND a.byte_size=p_pdf_byte_size
  AND x.workspace_id=package.workspace_id AND x.provenance_class='written_export'
  AND x.storage_bucket='transcript-core-generated-renders'
  AND x.content_hash=p_pdf_sha256 AND x.mime_type='application/pdf'
  AND x.byte_size=p_pdf_byte_size
 FOR SHARE OF a,x;
 IF NOT FOUND THEN RAISE EXCEPTION 'native written PDF asset correspondence required' USING ERRCODE='23514'; END IF;

 receipt_sha:=encode(sha256(convert_to(native_receipt::text,'UTF8')),'hex');
 verify_receipt:=jsonb_build_object('contractVersion','titus_radio_written_artifact_verified_v1',
  'sourceBindingId',binding.binding_id,'writtenPackageId',package_id,'assetId',asset_id,
  'workId',p_work,'expressionId',p_expression,'manifestationId',p_manifestation,
  'sourceRevisionSha256',p_source_revision_sha256,'unitSnapshotSha256',p_unit_snapshot_sha256,
  'artifactSha256',p_pdf_sha256,'byteSize',p_pdf_byte_size,'readbackSha256',p_readback_sha256,
  'exportReceiptSha256',package.export_receipt_sha256,'nativeReceiptSha256',receipt_sha,
  'publication_approved',false);
 SELECT * INTO admission FROM titus.radio_verified_artifact_admissions_v1 a
 WHERE a.admission_key='radio-written-request:'||p_request_id::text;
 IF admission.admission_id IS NOT NULL THEN
  IF admission.work_id IS DISTINCT FROM p_work
   OR admission.expression_id IS DISTINCT FROM p_expression
   OR admission.manifestation_id IS DISTINCT FROM p_manifestation
   OR admission.written_delivery_package_id IS DISTINCT FROM package_id
   OR admission.asset_id IS DISTINCT FROM asset_id
   OR admission.artifact_sha256 IS DISTINCT FROM p_pdf_sha256
   OR admission.source_revision_sha256 IS DISTINCT FROM p_source_revision_sha256
   OR admission.export_receipt_sha256 IS DISTINCT FROM package.export_receipt_sha256
   OR admission.readback_sha256 IS DISTINCT FROM p_readback_sha256
   OR admission.verification_receipt_sha256 IS DISTINCT FROM encode(sha256(convert_to(verify_receipt::text,'UTF8')),'hex')
  THEN RAISE EXCEPTION 'conflicting written artifact replay' USING ERRCODE='23505'; END IF;
  RETURN jsonb_build_object('contractVersion','titus_radio_verified_artifact_admission_v1',
   'admissionId',admission.admission_id,'alreadyExists',true,'publication_approved',false);
 END IF;
 INSERT INTO titus.radio_verified_artifact_admissions_v1(
  admission_key,work_id,expression_id,manifestation_id,delivery_package_id,
  written_delivery_package_id,asset_id,artifact_role,artifact_sha256,byte_size,
  source_master_sha256,source_revision_sha256,export_receipt_sha256,readback_sha256,
  verification_receipt_sha256,verified_at,source_job_id,source_job_attempt,
  source_worker_id,source_assignment_revision,completion_receipt_sha256)
 VALUES('radio-written-request:'||p_request_id::text,p_work,p_expression,p_manifestation,
  NULL,package_id,asset_id,'written_pdf',p_pdf_sha256,p_pdf_byte_size,NULL,
  p_source_revision_sha256,package.export_receipt_sha256,p_readback_sha256,
  encode(sha256(convert_to(verify_receipt::text,'UTF8')),'hex'),clock_timestamp(),
  NULL,NULL,NULL,NULL,NULL)
 RETURNING * INTO admission;
 RETURN jsonb_build_object('contractVersion','titus_radio_verified_artifact_admission_v1',
  'admissionId',admission.admission_id,'alreadyExists',false,'publication_approved',false);
END
$radio_written_callback$;
REVOKE ALL ON FUNCTION transcript_core_callback_v1.private_admit_radio_written_pdf_v1(
 uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1;
GRANT EXECUTE ON FUNCTION transcript_core_callback_v1.private_admit_radio_written_pdf_v1(
 uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb)
 TO transcript_core_private_callback_executor_v1;

  OR (claims->>'exp')::bigint<=extract(epoch FROM statement_timestamp()) THEN RETURN false; END IF;
 sid:=(claims->>'session_id')::uuid;
 w:=split_part(p_name,'/',1)::uuid; p:=split_part(p_name,'/',2)::uuid;
 RETURN EXISTS(
  SELECT 1 FROM auth.users u JOIN auth.sessions s ON s.user_id=u.id
  JOIN transcript_core.workspace_memberships wm ON wm.user_id=u.id
  JOIN transcript_core.productions pr ON pr.id=p AND pr.workspace_id=wm.workspace_id
  JOIN transcript_core.production_sources ps ON ps.production_id=pr.id
  JOIN transcript_core.manuscript_revisions mr ON mr.id=ps.manuscript_revision_id
  JOIN transcript_core.manuscript_documents md ON md.id=mr.manuscript_document_id
  JOIN transcript_core.assets source ON source.id=mr.source_asset_id
  JOIN storage.buckets b ON b.id=p_bucket AND b.public IS FALSE
  WHERE u.id=uid AND u.deleted_at IS NULL AND u.email_confirmed_at IS NOT NULL
   AND (u.banned_until IS NULL OR u.banned_until<=statement_timestamp())
   AND s.id=sid AND (s.not_after IS NULL OR s.not_after>statement_timestamp())
   AND wm.workspace_id=w AND wm.role IN ('owner','editor') AND pr.status<>'archived'
   AND ps.script_revision_id IS NULL AND md.workspace_id=w
   AND source.workspace_id=w AND source.provenance_class='manuscript_source'
   AND source.storage_bucket='transcript-core-script-sources'
 );
END
$written_upload$;
REVOKE ALL ON FUNCTION transcript_core.written_render_storage_authorized_self_v1(text,text)
 FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION transcript_core.written_render_storage_authorized_self_v1(text,text)
 TO authenticated;

CREATE POLICY transcript_core_written_render_insert_v1 ON storage.objects
 FOR INSERT TO authenticated WITH CHECK (
  transcript_core.written_render_storage_authorized_self_v1(bucket_id,name));
CREATE POLICY transcript_core_written_render_read_guard_v1 ON storage.objects
 AS RESTRICTIVE FOR SELECT TO authenticated USING (
  bucket_id IS DISTINCT FROM 'transcript-core-generated-renders'
  OR split_part(name,'/',3) IS DISTINCT FROM 'written'
  OR transcript_core.written_render_storage_authorized_self_v1(bucket_id,name));
CREATE POLICY transcript_core_written_render_update_guard_v1 ON storage.objects
 AS RESTRICTIVE FOR UPDATE TO authenticated USING (
  bucket_id IS DISTINCT FROM 'transcript-core-generated-renders'
  OR split_part(name,'/',3) IS DISTINCT FROM 'written')
 WITH CHECK (
  bucket_id IS DISTINCT FROM 'transcript-core-generated-renders'
  OR split_part(name,'/',3) IS DISTINCT FROM 'written');
CREATE POLICY transcript_core_written_render_delete_guard_v1 ON storage.objects
 AS RESTRICTIVE FOR DELETE TO authenticated USING (
  bucket_id IS DISTINCT FROM 'transcript-core-generated-renders'
  OR split_part(name,'/',3) IS DISTINCT FROM 'written');

CREATE TABLE transcript_core.written_delivery_packages_v1 (
 package_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 operation_request_id uuid NOT NULL,
 workspace_id uuid NOT NULL REFERENCES transcript_core.workspaces(id) ON DELETE RESTRICT,
 production_id uuid NOT NULL REFERENCES transcript_core.productions(id) ON DELETE RESTRICT,
 manuscript_revision_id uuid NOT NULL REFERENCES transcript_core.manuscript_revisions(id) ON DELETE RESTRICT,
 source_revision_sha256 text NOT NULL CHECK(source_revision_sha256~'^[0-9a-f]{64}$'),
 unit_snapshot_sha256 text NOT NULL CHECK(unit_snapshot_sha256~'^[0-9a-f]{64}$'),
 asset_id uuid NOT NULL REFERENCES transcript_core.assets(id) ON DELETE RESTRICT,
 artifact_sha256 text NOT NULL CHECK(artifact_sha256~'^[0-9a-f]{64}$'),
 byte_size bigint NOT NULL CHECK(byte_size BETWEEN 1 AND 536870912),
 object_id uuid NOT NULL,
 object_version text NOT NULL CHECK(length(object_version) BETWEEN 1 AND 200),
 export_receipt jsonb NOT NULL CHECK(jsonb_typeof(export_receipt)='object'),
 export_receipt_sha256 text NOT NULL CHECK(export_receipt_sha256~'^[0-9a-f]{64}$'),
 readback_sha256 text NOT NULL CHECK(readback_sha256~'^[0-9a-f]{64}$'),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 CHECK(artifact_sha256=readback_sha256),
 UNIQUE(production_id,manuscript_revision_id,artifact_sha256),
 UNIQUE(production_id,manuscript_revision_id,operation_request_id)
);
CREATE TABLE transcript_core.written_delivery_package_artifacts_v1 (
 package_id uuid NOT NULL REFERENCES transcript_core.written_delivery_packages_v1(package_id) ON DELETE RESTRICT,
 asset_id uuid NOT NULL REFERENCES transcript_core.assets(id) ON DELETE RESTRICT,
 artifact_role text NOT NULL CHECK(artifact_role='written_pdf'),
 artifact_sha256 text NOT NULL CHECK(artifact_sha256~'^[0-9a-f]{64}$'),
 byte_size bigint NOT NULL CHECK(byte_size BETWEEN 1 AND 536870912),
 export_receipt_sha256 text NOT NULL CHECK(export_receipt_sha256~'^[0-9a-f]{64}$'),
 readback_sha256 text NOT NULL CHECK(readback_sha256~'^[0-9a-f]{64}$'),
 PRIMARY KEY(package_id,artifact_role),
 UNIQUE(asset_id),
 CHECK(artifact_sha256=readback_sha256)
);
ALTER TABLE transcript_core.written_delivery_packages_v1 ENABLE ROW LEVEL SECURITY;
ALTER TABLE transcript_core.written_delivery_package_artifacts_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON transcript_core.written_delivery_packages_v1,
 transcript_core.written_delivery_package_artifacts_v1 FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION transcript_core.reject_written_delivery_mutation_v1()
RETURNS trigger LANGUAGE plpgsql SET search_path TO pg_catalog AS $written_immutable$
BEGIN
 RAISE EXCEPTION 'native written export receipts are immutable' USING ERRCODE='55000';
END
$written_immutable$;
CREATE TRIGGER written_delivery_package_immutable_v1
 BEFORE UPDATE OR DELETE ON transcript_core.written_delivery_packages_v1
 FOR EACH ROW EXECUTE FUNCTION transcript_core.reject_written_delivery_mutation_v1();
CREATE TRIGGER written_delivery_artifact_immutable_v1
 BEFORE UPDATE OR DELETE ON transcript_core.written_delivery_package_artifacts_v1
 FOR EACH ROW EXECUTE FUNCTION transcript_core.reject_written_delivery_mutation_v1();
REVOKE ALL ON FUNCTION transcript_core.reject_written_delivery_mutation_v1()
 FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION transcript_core.complete_verified_written_export_v1(
 p_production uuid,p_revision uuid,p_object uuid,p_object_version text,
 p_source_revision_sha256 text,p_unit_snapshot_sha256 text,
 p_pdf_sha256 text,p_pdf_byte_size bigint,p_readback_sha256 text,
 p_export_receipt jsonb,p_request_id uuid
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER
SET search_path TO pg_catalog AS $written_complete$
DECLARE uid uuid; claims jsonb; sid uuid; exp_epoch bigint; workspace uuid;
 source_asset transcript_core.assets%ROWTYPE; revision transcript_core.manuscript_revisions%ROWTYPE;
 obj storage.objects%ROWTYPE; asset_id uuid; units_sha text; receipt_sha text; v_package_id uuid;
 prior transcript_core.written_delivery_packages_v1%ROWTYPE; package_id uuid;
BEGIN
 IF p_production IS NULL OR p_revision IS NULL OR p_object IS NULL
  OR p_request_id IS NULL OR p_source_revision_sha256 !~ '^[0-9a-f]{64}$'
  OR p_unit_snapshot_sha256 !~ '^[0-9a-f]{64}$'
  OR p_pdf_sha256 !~ '^[0-9a-f]{64}$' OR p_readback_sha256 IS DISTINCT FROM p_pdf_sha256
  OR p_pdf_byte_size IS NULL OR p_pdf_byte_size NOT BETWEEN 1 AND 536870912
  OR jsonb_typeof(p_export_receipt) IS DISTINCT FROM 'object'
  OR p_export_receipt->'publication_approved' IS DISTINCT FROM 'false'::jsonb
 THEN RAISE EXCEPTION 'exact private written export evidence required' USING ERRCODE='22023'; END IF;

 uid:=auth.uid(); claims:=auth.jwt();
 IF uid IS NULL OR claims->>'role' IS DISTINCT FROM 'authenticated'
  OR coalesce(claims->>'is_anonymous','true')<>'false'
  OR coalesce(claims->>'session_id','') !~ '^[a-f0-9-]{36}$'
  OR coalesce(claims->>'exp','') !~ '^[0-9]{1,12}$'
 THEN RAISE EXCEPTION 'current signed manuscript session required' USING ERRCODE='42501'; END IF;
 sid:=(claims->>'session_id')::uuid; exp_epoch:=(claims->>'exp')::bigint;
 IF exp_epoch<=extract(epoch FROM clock_timestamp()) THEN
  RAISE EXCEPTION 'current signed manuscript session required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM auth.users u JOIN auth.sessions s ON s.user_id=u.id
 WHERE u.id=uid AND s.id=sid AND u.deleted_at IS NULL
  AND u.email_confirmed_at IS NOT NULL
  AND (u.banned_until IS NULL OR u.banned_until<=clock_timestamp())
  AND (s.not_after IS NULL OR s.not_after>clock_timestamp()) FOR SHARE OF u,s;
 IF NOT FOUND THEN RAISE EXCEPTION 'current signed manuscript session required' USING ERRCODE='42501'; END IF;

 SELECT p.workspace_id INTO workspace FROM transcript_core.productions p
 WHERE p.id=p_production AND p.status<>'archived' FOR UPDATE;
 IF workspace IS NULL THEN RAISE EXCEPTION 'current manuscript production required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM transcript_core.workspace_memberships m
 WHERE m.workspace_id=workspace AND m.user_id=uid AND m.role IN ('owner','editor') FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'current manuscript editor required' USING ERRCODE='42501'; END IF;
 SELECT mr.* INTO revision FROM transcript_core.manuscript_revisions mr
 JOIN transcript_core.production_sources ps ON ps.production_id=p_production
  AND ps.manuscript_revision_id=mr.id AND ps.script_revision_id IS NULL
 JOIN transcript_core.manuscript_documents md ON md.id=mr.manuscript_document_id
 WHERE mr.id=p_revision AND md.workspace_id=workspace
  AND mr.content_hash=p_source_revision_sha256 FOR SHARE OF mr,ps,md;
 IF revision.id IS NULL THEN RAISE EXCEPTION 'selected native manuscript revision changed' USING ERRCODE='23514'; END IF;
 SELECT a.* INTO source_asset FROM transcript_core.assets a
 WHERE a.id=revision.source_asset_id AND a.workspace_id=workspace
  AND a.provenance_class='manuscript_source'
  AND a.storage_bucket='transcript-core-script-sources' FOR SHARE;
 IF source_asset.id IS NULL THEN RAISE EXCEPTION 'native manuscript source asset unavailable' USING ERRCODE='23514'; END IF;

 SELECT encode(sha256(convert_to(coalesce(jsonb_agg(jsonb_build_object(
   'sequence',n.sequence,'kind',n.unit_kind,'chapterKey',n.chapter_key,
   'chapterTitle',n.chapter_title,'povKey',n.pov_key,'povDisplayName',n.pov_display_name,
   'text',n.text,'sourceAnchor',n.source_anchor) ORDER BY n.sequence)::text,'[]'),'UTF8')),'hex')
 INTO units_sha FROM transcript_core.narration_units n
 WHERE n.manuscript_revision_id=p_revision;
 IF units_sha IS DISTINCT FROM p_unit_snapshot_sha256 THEN
  RAISE EXCEPTION 'native written export does not match ordered manuscript units' USING ERRCODE='23514'; END IF;
 obj:=transcript_core.require_verified_written_object_v1(workspace,p_object,p_object_version,p_pdf_byte_size);
 receipt_sha:=encode(sha256(convert_to(p_export_receipt::text,'UTF8')),'hex');
 IF p_export_receipt->>'productionId' IS DISTINCT FROM p_production::text
  OR p_export_receipt->>'manuscriptRevisionId' IS DISTINCT FROM p_revision::text
  OR p_export_receipt->>'sourceRevisionSha256' IS DISTINCT FROM p_source_revision_sha256
  OR p_export_receipt->>'unitSnapshotSha256' IS DISTINCT FROM units_sha
  OR p_export_receipt->>'pdfSha256' IS DISTINCT FROM p_pdf_sha256
  OR p_export_receipt->>'byteSize' IS DISTINCT FROM p_pdf_byte_size::text
  OR p_export_receipt->>'objectId' IS DISTINCT FROM p_object::text
  OR p_export_receipt->>'objectVersion' IS DISTINCT FROM p_object_version
 THEN RAISE EXCEPTION 'written export receipt identity mismatch' USING ERRCODE='23514'; END IF;
 SELECT * INTO prior FROM transcript_core.written_delivery_packages_v1
 WHERE production_id=p_production AND manuscript_revision_id=p_revision
  AND operation_request_id=p_request_id;
 IF prior.package_id IS NOT NULL THEN
  IF prior.artifact_sha256 IS DISTINCT FROM p_pdf_sha256
   OR prior.source_revision_sha256 IS DISTINCT FROM p_source_revision_sha256
   OR prior.unit_snapshot_sha256 IS DISTINCT FROM units_sha
   OR prior.asset_id IS DISTINCT FROM (
    SELECT a.id FROM transcript_core.assets a
    WHERE a.workspace_id=workspace AND a.storage_bucket=obj.bucket_id AND a.storage_path=obj.name)
   OR prior.export_receipt_sha256 IS DISTINCT FROM receipt_sha
   OR prior.object_id IS DISTINCT FROM p_object OR prior.object_version IS DISTINCT FROM p_object_version
  THEN RAISE EXCEPTION 'conflicting written export replay' USING ERRCODE='23505'; END IF;
  RETURN jsonb_build_object('contractVersion','transcript_core_written_delivery_v1',
   'packageId',prior.package_id,'assetId',prior.asset_id,'alreadyExists',true);
 END IF;

 INSERT INTO transcript_core.assets(workspace_id,provenance_class,storage_bucket,storage_path,
  content_hash,mime_type,byte_size)
 VALUES(workspace,'written_export',obj.bucket_id,obj.name,p_pdf_sha256,'application/pdf',p_pdf_byte_size)
 ON CONFLICT(workspace_id,storage_bucket,storage_path) DO NOTHING;
 SELECT a.id INTO asset_id FROM transcript_core.assets a
 WHERE a.workspace_id=workspace AND a.storage_bucket=obj.bucket_id AND a.storage_path=obj.name
  AND a.provenance_class='written_export' AND a.content_hash=p_pdf_sha256
  AND a.mime_type='application/pdf' AND a.byte_size=p_pdf_byte_size FOR SHARE;
 IF asset_id IS NULL THEN RAISE EXCEPTION 'existing Storage asset conflicts with written PDF' USING ERRCODE='23505'; END IF;
 INSERT INTO transcript_core.written_delivery_packages_v1(
  operation_request_id,workspace_id,production_id,manuscript_revision_id,source_revision_sha256,
  unit_snapshot_sha256,asset_id,artifact_sha256,byte_size,object_id,object_version,
  export_receipt,export_receipt_sha256,readback_sha256)
 VALUES(p_request_id,workspace,p_production,p_revision,p_source_revision_sha256,units_sha,
  asset_id,p_pdf_sha256,p_pdf_byte_size,p_object,p_object_version,p_export_receipt,
  receipt_sha,p_readback_sha256)
 RETURNING package_id INTO v_package_id;
 INSERT INTO transcript_core.written_delivery_package_artifacts_v1(
  package_id,asset_id,artifact_role,artifact_sha256,byte_size,export_receipt_sha256,readback_sha256)
 VALUES(v_package_id,asset_id,'written_pdf',p_pdf_sha256,p_pdf_byte_size,receipt_sha,p_readback_sha256);
 RETURN jsonb_build_object('contractVersion','transcript_core_written_delivery_v1',
  'packageId',v_package_id,'assetId',asset_id,'exportReceiptSha256',receipt_sha,'alreadyExists',false);
END
$written_complete$;

CREATE FUNCTION transcript_core_callback_v1.private_complete_verified_written_export_v1(
 p_production uuid,p_revision uuid,p_object uuid,p_object_version text,
 p_source_revision_sha256 text,p_unit_snapshot_sha256 text,
 p_pdf_sha256 text,p_pdf_byte_size bigint,p_readback_sha256 text,
 p_export_receipt jsonb,p_request_id uuid
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path TO pg_catalog AS $private_written$
BEGIN
 IF session_user<>'transcript_core_private_callback_runtime_v1' THEN
  RAISE EXCEPTION 'dedicated private callback runtime required' USING ERRCODE='42501'; END IF;
 RETURN transcript_core.complete_verified_written_export_v1(
  p_production,p_revision,p_object,p_object_version,p_source_revision_sha256,
  p_unit_snapshot_sha256,p_pdf_sha256,p_pdf_byte_size,p_readback_sha256,
  p_export_receipt,p_request_id);
END
$private_written$;
REVOKE ALL ON FUNCTION transcript_core_callback_v1.private_complete_verified_written_export_v1(
 uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb,uuid)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1;
GRANT EXECUTE ON FUNCTION transcript_core_callback_v1.private_complete_verified_written_export_v1(
 uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb,uuid)
 TO transcript_core_private_callback_executor_v1;

-- One shared package-source view keeps downstream Radio consumers independent
-- of the audio package table for written PDF realizations.
CREATE VIEW titus.radio_verified_artifact_packages_v1 AS
 SELECT b.delivery_package_id AS package_id,b.asset_id,b.artifact_role,
  b.artifact_sha256,b.byte_size,b.source_master_sha256,b.export_receipt_sha256
 FROM transcript_core.delivery_package_artifacts b
 UNION ALL
 SELECT b.package_id,b.asset_id,b.artifact_role,b.artifact_sha256,b.byte_size,
  NULL::text AS source_master_sha256,b.export_receipt_sha256
 FROM transcript_core.written_delivery_package_artifacts_v1 b;
REVOKE ALL ON titus.radio_verified_artifact_packages_v1 FROM PUBLIC,anon,authenticated,service_role;

ALTER TABLE titus.radio_verified_artifact_admissions_v1
 ALTER COLUMN source_master_sha256 DROP NOT NULL,
 ADD COLUMN source_revision_sha256 text,
 ADD CONSTRAINT radio_written_revision_hash_shape_v1 CHECK (
  (artifact_role='listening_mp3' AND source_master_sha256 IS NOT NULL AND source_revision_sha256 IS NULL)
  OR (artifact_role='written_pdf' AND source_master_sha256 IS NULL
      AND source_revision_sha256~'^[0-9a-f]{64}$')
 ),
 ADD CONSTRAINT radio_written_package_fk_v1 FOREIGN KEY(written_delivery_package_id)
  REFERENCES transcript_core.written_delivery_packages_v1(package_id) ON DELETE RESTRICT;


-- Radio consumes the native PDF package only after the trusted callback
-- confirms its independent institutional Work/Expression/Manifestation map.
CREATE FUNCTION transcript_core_callback_v1.private_admit_radio_written_pdf_v1(
 p_ledger uuid,p_production uuid,p_revision uuid,
 p_work uuid,p_expression uuid,p_manifestation uuid,p_request_id uuid,
 p_object uuid,p_object_version text,p_source_revision_sha256 text,
 p_unit_snapshot_sha256 text,p_pdf_sha256 text,p_pdf_byte_size bigint,
 p_readback_sha256 text,p_export_receipt jsonb
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path TO pg_catalog AS $radio_written_callback$
DECLARE binding titus.radio_transcript_source_bindings_v1%ROWTYPE;
 native_receipt jsonb; package_id uuid; asset_id uuid; receipt_sha text;
 package transcript_core.written_delivery_packages_v1%ROWTYPE;
 admission titus.radio_verified_artifact_admissions_v1%ROWTYPE; verify_receipt jsonb;
BEGIN
 IF session_user<>'transcript_core_private_callback_runtime_v1' THEN
  RAISE EXCEPTION 'dedicated private callback runtime required' USING ERRCODE='42501'; END IF;
 IF p_ledger IS NULL OR p_production IS NULL OR p_revision IS NULL
  OR p_work IS NULL OR p_expression IS NULL OR p_manifestation IS NULL
  OR p_request_id IS NULL OR p_object IS NULL
  OR p_source_revision_sha256 !~ '^[0-9a-f]{64}$'
  OR p_unit_snapshot_sha256 !~ '^[0-9a-f]{64}$'
  OR p_pdf_sha256 !~ '^[0-9a-f]{64}$'
  OR p_readback_sha256 IS DISTINCT FROM p_pdf_sha256
 THEN RAISE EXCEPTION 'exact written Edition export admission required' USING ERRCODE='22023'; END IF;

 SELECT * INTO binding FROM titus.radio_transcript_source_bindings_v1 b
 WHERE b.ledger_id=p_ledger AND b.production_id=p_production
  AND b.manuscript_revision_id=p_revision AND b.work_id=p_work
  AND b.expression_id=p_expression AND b.manifestation_id=p_manifestation
 FOR SHARE;
 IF binding.binding_id IS NULL THEN
  RAISE EXCEPTION 'current institutional WEM source binding required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM wnph.historical_works w
 JOIN wnph.expressions e ON e.id=p_expression AND e.work_id=w.id
 JOIN wnph.expression_manifestations em ON em.expression_id=e.id AND em.manifestation_id=p_manifestation
 JOIN wnph.manifestations m ON m.id=p_manifestation AND m.status='established'
 WHERE w.id=p_work FOR SHARE OF w,e,em,m;
 IF NOT FOUND THEN RAISE EXCEPTION 'exact canonical WEM correspondence required' USING ERRCODE='42501'; END IF;

 native_receipt:=transcript_core_callback_v1.private_complete_verified_written_export_v1(
  p_production,p_revision,p_object,p_object_version,p_source_revision_sha256,
  p_unit_snapshot_sha256,p_pdf_sha256,p_pdf_byte_size,p_readback_sha256,
  p_export_receipt,p_request_id);
 package_id:=(native_receipt->>'packageId')::uuid;
 asset_id:=(native_receipt->>'assetId')::uuid;
 IF package_id IS NULL OR asset_id IS NULL THEN
  RAISE EXCEPTION 'native Transcript Core written package missing' USING ERRCODE='23514'; END IF;
 SELECT * INTO STRICT package FROM transcript_core.written_delivery_packages_v1 p
 WHERE p.package_id=package_id AND p.production_id=p_production
  AND p.manuscript_revision_id=p_revision AND p.asset_id=asset_id
  AND p.source_revision_sha256=p_source_revision_sha256
  AND p.unit_snapshot_sha256=p_unit_snapshot_sha256
  AND p.artifact_sha256=p_pdf_sha256 AND p.readback_sha256=p_pdf_sha256
  AND p.export_receipt_sha256=native_receipt->>'exportReceiptSha256'
 FOR SHARE;
 PERFORM 1 FROM transcript_core.written_delivery_package_artifacts_v1 a
 JOIN transcript_core.assets x ON x.id=a.asset_id
 WHERE a.package_id=package_id AND a.asset_id=asset_id
  AND a.artifact_role='written_pdf' AND a.artifact_sha256=p_pdf_sha256
  AND a.readback_sha256=p_pdf_sha256 AND a.byte_size=p_pdf_byte_size
  AND x.workspace_id=package.workspace_id AND x.provenance_class='written_export'
  AND x.storage_bucket='transcript-core-generated-renders'
  AND x.content_hash=p_pdf_sha256 AND x.mime_type='application/pdf'
  AND x.byte_size=p_pdf_byte_size
 FOR SHARE OF a,x;
 IF NOT FOUND THEN RAISE EXCEPTION 'native written PDF asset correspondence required' USING ERRCODE='23514'; END IF;

 receipt_sha:=encode(sha256(convert_to(native_receipt::text,'UTF8')),'hex');
 verify_receipt:=jsonb_build_object('contractVersion','titus_radio_written_artifact_verified_v1',
  'sourceBindingId',binding.binding_id,'writtenPackageId',package_id,'assetId',asset_id,
  'workId',p_work,'expressionId',p_expression,'manifestationId',p_manifestation,
  'sourceRevisionSha256',p_source_revision_sha256,'unitSnapshotSha256',p_unit_snapshot_sha256,
  'artifactSha256',p_pdf_sha256,'byteSize',p_pdf_byte_size,'readbackSha256',p_readback_sha256,
  'exportReceiptSha256',package.export_receipt_sha256,'nativeReceiptSha256',receipt_sha,
  'publication_approved',false);
 SELECT * INTO admission FROM titus.radio_verified_artifact_admissions_v1 a
 WHERE a.admission_key='radio-written-request:'||p_request_id::text;
 IF admission.admission_id IS NOT NULL THEN
  IF admission.work_id IS DISTINCT FROM p_work
   OR admission.expression_id IS DISTINCT FROM p_expression
   OR admission.manifestation_id IS DISTINCT FROM p_manifestation
   OR admission.written_delivery_package_id IS DISTINCT FROM package_id
   OR admission.asset_id IS DISTINCT FROM asset_id
   OR admission.artifact_sha256 IS DISTINCT FROM p_pdf_sha256
   OR admission.source_revision_sha256 IS DISTINCT FROM p_source_revision_sha256
   OR admission.export_receipt_sha256 IS DISTINCT FROM package.export_receipt_sha256
   OR admission.readback_sha256 IS DISTINCT FROM p_readback_sha256
   OR admission.verification_receipt_sha256 IS DISTINCT FROM encode(sha256(convert_to(verify_receipt::text,'UTF8')),'hex')
  THEN RAISE EXCEPTION 'conflicting written artifact replay' USING ERRCODE='23505'; END IF;
  RETURN jsonb_build_object('contractVersion','titus_radio_verified_artifact_admission_v1',
   'admissionId',admission.admission_id,'alreadyExists',true,'publication_approved',false);
 END IF;
 INSERT INTO titus.radio_verified_artifact_admissions_v1(
  admission_key,work_id,expression_id,manifestation_id,delivery_package_id,
  written_delivery_package_id,asset_id,artifact_role,artifact_sha256,byte_size,
  source_master_sha256,source_revision_sha256,export_receipt_sha256,readback_sha256,
  verification_receipt_sha256,verified_at,source_job_id,source_job_attempt,
  source_worker_id,source_assignment_revision,completion_receipt_sha256)
 VALUES('radio-written-request:'||p_request_id::text,p_work,p_expression,p_manifestation,
  NULL,package_id,asset_id,'written_pdf',p_pdf_sha256,p_pdf_byte_size,NULL,
  p_source_revision_sha256,package.export_receipt_sha256,p_readback_sha256,
  encode(sha256(convert_to(verify_receipt::text,'UTF8')),'hex'),clock_timestamp(),
  NULL,NULL,NULL,NULL,NULL)
 RETURNING * INTO admission;
 RETURN jsonb_build_object('contractVersion','titus_radio_verified_artifact_admission_v1',
  'admissionId',admission.admission_id,'alreadyExists',false,'publication_approved',false);
END
$radio_written_callback$;
REVOKE ALL ON FUNCTION transcript_core_callback_v1.private_admit_radio_written_pdf_v1(
 uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1;
GRANT EXECUTE ON FUNCTION transcript_core_callback_v1.private_admit_radio_written_pdf_v1(
 uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb)
 TO transcript_core_private_callback_executor_v1;

-- Fixed callback resolves the current Storage object identity internally. The
-- credentialed host cannot nominate an unrelated object or version.
CREATE FUNCTION transcript_core_callback_v1.private_admit_radio_written_pdf_by_path_v1(
 p_ledger uuid,p_production uuid,p_revision uuid,
 p_work uuid,p_expression uuid,p_manifestation uuid,p_request_id uuid,
 p_storage_path text,p_source_revision_sha256 text,p_unit_snapshot_sha256 text,
 p_pdf_sha256 text,p_pdf_byte_size bigint,p_readback_sha256 text,p_export_receipt jsonb
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path TO pg_catalog AS $radio_written_path$
DECLARE object_id uuid; object_version text; receipt jsonb; path_workspace uuid; path_production uuid;
BEGIN
 IF session_user<>'transcript_core_private_callback_runtime_v1' THEN
  RAISE EXCEPTION 'dedicated private callback runtime required' USING ERRCODE='42501'; END IF;
 IF p_storage_path IS NULL OR p_storage_path !~ (
  '^[a-f0-9-]{36}/[a-f0-9-]{36}/written/'||p_pdf_sha256||'\.pdf$') THEN
  RAISE EXCEPTION 'content-addressed written PDF path required' USING ERRCODE='22023'; END IF;
 path_workspace:=split_part(p_storage_path,'/',1)::uuid;
 path_production:=split_part(p_storage_path,'/',2)::uuid;
 IF path_production IS DISTINCT FROM p_production THEN
  RAISE EXCEPTION 'written PDF production path mismatch' USING ERRCODE='23514'; END IF;
 SELECT o.id,o.version INTO object_id,object_version
 FROM storage.objects o
 WHERE o.bucket_id='transcript-core-generated-renders' AND o.name=p_storage_path
  AND o.archived_at IS NULL AND coalesce(o.is_delete_marker,false)=false
  AND public.transcript_core_path_workspace(o.name)=path_workspace
  AND o.metadata->>'size'=p_pdf_byte_size::text
  AND o.metadata->>'mimetype'='application/pdf'
 FOR SHARE;
 IF object_id IS NULL OR (SELECT count(*) FROM storage.objects o
   WHERE o.bucket_id='transcript-core-generated-renders' AND o.name=p_storage_path
    AND o.archived_at IS NULL AND coalesce(o.is_delete_marker,false)=false)<>1 THEN
  RAISE EXCEPTION 'unique current private written PDF object required' USING ERRCODE='23514'; END IF;
 receipt:=p_export_receipt||jsonb_build_object('objectId',object_id,'objectVersion',object_version,
  'pdfSha256',p_pdf_sha256,'byteSize',p_pdf_byte_size::text,'publication_approved',false);
 RETURN transcript_core_callback_v1.private_admit_radio_written_pdf_v1(
  p_ledger,p_production,p_revision,p_work,p_expression,p_manifestation,p_request_id,
  object_id,object_version,p_source_revision_sha256,p_unit_snapshot_sha256,
  p_pdf_sha256,p_pdf_byte_size,p_readback_sha256,receipt);
END
$radio_written_path$;
REVOKE ALL ON FUNCTION transcript_core_callback_v1.private_admit_radio_written_pdf_by_path_v1(
 uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1;
GRANT EXECUTE ON FUNCTION transcript_core_callback_v1.private_admit_radio_written_pdf_by_path_v1(
 uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb)
 TO transcript_core_private_callback_executor_v1;

