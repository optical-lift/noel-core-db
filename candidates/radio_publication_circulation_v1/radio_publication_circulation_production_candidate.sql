Warning: truncated output (original token count: 29796)
Total output lines: 1899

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
 IF to_regclass('wnph.rights_components') IS NULL OR to_regclass('wnph.rights_determinations') IS NULL THEN
  RAISE EXCEPTION 'Radio prerequisite missing: canonical WNPH rights evidence';
 END IF;
 IF to_regclass('transcript_core.assets') IS NULL THEN
  RAISE EXCEPTION 'Radio prerequisite missing: Transcript Core assets';
 END IF;
 IF to_regclass('transcript_core.productions') IS NULL OR to_regclass('transcript_core.production_masters') IS NULL THEN
  RAISE EXCEPTION 'Radio prerequisite missing: Transcript Core production lineage';
 END IF;
 IF to_regclass('transcript_core.delivery_profiles') IS NULL OR to_regclass('transcript_core.delivery_packages') IS NULL THEN
  RAISE EXCEPTION 'Radio prerequisite missing: Transcript Core delivery profiles/packages';
 END IF;
 IF to_regclass('transcript_core.delivery_package_artifacts') IS NULL THEN
  RAISE EXCEPTION 'Radio prerequisite missing: Transcript Core verified delivery-artifact binding';
 END IF;
 IF to_regclass('auth.users') IS NULL OR to_regclass('auth.sessions') IS NULL THEN
  RAISE EXCEPTION 'Radio prerequisite missing: signed Auth sessions';
 END IF;
 IF to_regclass('storage.objects') IS NULL OR to_regclass('storage.buckets') IS NULL THEN
  RAISE EXCEPTION 'Radio prerequisite missing: private Supabase Storage';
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
 BEFORE UPDATE OR DEL…21796 tokens truncated…dback_sha256
  JOIN transcript_core.delivery_package_artifacts b ON b.delivery_package_id=a.delivery_package_id
   AND b.asset_id=a.asset_id AND b.artifact_sha256=a.artifact_sha256 AND b.byte_size=a.byte_size
   AND b.source_master_sha256=a.source_master_sha256 AND b.export_receipt_sha256=a.export_receipt_sha256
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
 JOIN transcript_core.delivery_package_artifacts b ON b.delivery_package_id=a.delivery_package_id
  AND b.asset_id=a.asset_id AND b.artifact_sha256=a.artifact_sha256 AND b.byte_size=a.byte_size
  AND b.source_master_sha256=a.source_master_sha256 AND b.export_receipt_sha256=a.export_receipt_sha256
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
