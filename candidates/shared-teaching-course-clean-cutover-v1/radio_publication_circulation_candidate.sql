-- HELD Radio realization/circulation adapter. Applies only after the held
-- canonical U1 + Radio source. Reuses WNPH Work / Expression / Manifestation
-- identity. This adds no Titus Work or Edition registry and publishes nothing
-- during candidate application.
DO $preflight$
BEGIN
 IF current_setting('app.shared_course_clone',true) IS DISTINCT FROM 'approved'
 OR to_regclass('titus.radio_programs_v1') IS NULL
 OR to_regclass('titus.radio_stations_v1') IS NULL
 OR to_regclass('wnph.historical_works') IS NULL
 OR to_regclass('wnph.expressions') IS NULL
 OR to_regclass('wnph.manifestations') IS NULL
 OR to_regclass('wnph.rights_components') IS NULL
 OR to_regprocedure('titus.require_radio_operator_self_v1(uuid,text)') IS NULL
 THEN RAISE EXCEPTION 'held Radio publication prerequisites missing' USING ERRCODE='42501'; END IF;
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
 artifact_role text NOT NULL CHECK (btrim(artifact_role)<>''),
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
 artifact_admission_id uuid NOT NULL REFERENCES titus.radio_verified_artifact_admissions_v1(admission_id) ON DELETE RESTRICT,
 staged_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 UNIQUE(actor_id,request_id),
 UNIQUE(staging_id,work_id,expression_id,manifestation_id,artifact_admission_id)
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
 FOREIGN KEY(staging_id,work_id,expression_id,manifestation_id,artifact_admission_id)
   REFERENCES titus.radio_publication_staging_v1(staging_id,work_id,expression_id,manifestation_id,artifact_admission_id) ON DELETE RESTRICT,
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
  EXECUTE $revoke$REVOKE ALL ON titus.radio_distribution_rights_v1 FROM PUBLIC,anon,authenticated;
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
 artifact_role text NOT NULL CHECK (btrim(artifact_role)<>''),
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
 artifact_admission_id uuid NOT NULL REFERENCES titus.radio_verified_artifact_admissions_v1(admission_id) ON DELETE RESTRICT,
 staged_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 UNIQUE(actor_id,request_id),
 UNIQUE(staging_id,work_id,expression_id,manifestation_id,artifact_admission_id)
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
 FOREIGN KEY(staging_id,work_id,expression_id,manifestation_id,artifact_admission_id)
   REFERENCES titus.radio_publication_staging_v1(staging_id,work_id,expression_id,manifestation_id,artifact_admission_id) ON DELETE RESTRICT,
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
REVOKE ALL ON FUNCTION titus.reject_radio_publication_mutation_v1() FROM service_role$revoke$;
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
 AND artifact_admission_id=p_artifact_admission_id FOR UPDATE;
 IF stage.staging_id IS NULL THEN RAISE EXCEPTION 'exact staged Edition unavailable' USING ERRCODE='42501'; END IF;
 SELECT * INTO right_row FROM titus.radio_distribution_rights_v1 r
 WHERE r.right_id=p_right_id AND r.work_id=p_work_id AND r.expression_id=p_expression_id
 AND r.manifestation_id=p_manifestation_id AND r.valid_from<=at_time
 AND (r.valid_until IS NULL OR r.valid_until>at_time)
 AND 'private_catalog'=ANY(r.permitted_operations)
 AND 'private_stream'=ANY(r.permitted_operations)
 AND NOT EXISTS(SELECT 1 FROM titus.radio_distribution_rights_v1 successor
   WHERE successor.supersedes_right_id=r.right_id)
 FOR SHARE;
 IF right_row.right_id IS NULL THEN RAISE EXCEPTION 'current exact Edition distribution right unavailable' USING ERRCODE='42501'; END IF;
 IF NOT EXISTS(
   SELECT 1 FROM wnph.rights_components c JOIN wnph.rights_determinations d ON d.id=c.determination_id
   WHERE c.id=right_row.rights_component_id AND d.overall_status='cleared'
   AND c.component_status IN ('public_domain','reuse_permitted','licensed')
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
   JOIN transcript_core.delivery_package_artifacts b ON b.delivery_package_id=a.delivery_package_id
    AND b.asset_id=a.asset_id AND b.artifact_sha256=a.artifact_sha256 AND b.byte_size=a.byte_size
    AND b.source_master_sha256=a.source_master_sha256 AND b.export_receipt_sha256=a.export_receipt_sha256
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
 p_manifestation_id uuid,p_artifact_admission_id uuid,p_request_id uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $stage$
DECLARE a jsonb; actor uuid; s titus.radio_publication_staging_v1%ROWTYPE; admission titus.radio_verified_artifact_admissions_v1%ROWTYPE;
BEGIN
 IF p_ledger_id IS NULL OR p_program_id IS NULL OR p_work_id IS NULL OR p_expression_id IS NULL
 OR p_manifestation_id IS NULL OR p_artifact_admission_id IS NULL OR p_request_id IS NULL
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
 IF NOT EXISTS(SELECT 1 FROM wnph.expressions e WHERE e.id=p_expression_id AND e.work_id=p_work_id)
 OR NOT EXISTS(SELECT 1 FROM wnph.expression_manifestations em
   WHERE em.expression_id=p_expression_id AND em.manifestation_id=p_manifestation_id)
 THEN RAISE EXCEPTION 'canonical Work / Expression / Edition correspondence unavailable' USING ERRCODE='42501'; END IF;
 SELECT * INTO s FROM titus.radio_publication_staging_v1
 WHERE actor_id=actor AND request_id=p_request_id;
 IF s.staging_id IS NOT NULL THEN
  IF s.ledger_id<>p_ledger_id OR s.program_id<>p_program_id OR s.work_id<>p_work_id
   OR s.expression_id<>p_expression_id OR s.manifestation_id<>p_manifestation_id
   OR s.artifact_admission_id<>p_artifact_admission_id
  THEN RAISE EXCEPTION 'conflicting staging retry' USING ERRCODE='23505'; END IF;
 ELSE
  INSERT INTO titus.radio_publication_staging_v1(actor_id,request_id,ledger_id,program_id,work_id,
   expression_id,manifestation_id,artifact_admission_id)
  VALUES(actor,p_request_id,p_ledger_id,p_program_id,p_work_id,p_expression_id,p_manifestation_id,p_artifact_admission_id)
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
  'editionId',x.manifestation_id,'publishedAt',x.published_at) ORDER BY x.published_at DESC,x.publication_id),'[]'::jsonb)
 INTO total,rows FROM (
  SELECT pr.publication_id,pr.program_id,w.canonical_label AS title,pr.manifestation_id,pr.published_at
  FROM titus.radio_publication_receipts_v1 pr
  JOIN wnph.historical_works w ON w.id=pr.work_id
  JOIN titus.radio_programs_v1 p ON p.program_id=pr.program_id AND p.retired_at IS NULL AND p.established_at<=at_time
  JOIN titus.radio_stations_v1 st ON st.station_id=p.station_id AND st.ledger_id=pr.ledger_id
    AND st.retired_at IS NULL AND st.established_at<=at_time
  JOIN ledger.ledgers l ON l.id=pr.ledger_id AND l.ledger_state='active' AND l.retired_at IS NULL
  JOIN wnph.manifestations m ON m.id=pr.manifestation_id AND m.status='established'
  JOIN titus.radio_distribution_rights_v1 r ON r.right_id=pr.right_id
   AND r.valid_from<=at_time AND (r.valid_until IS NULL OR r.valid_until>at_time)
   AND 'private_catalog'=ANY(r.permitted_operations)
  WHERE (p_program_id IS NULL OR pr.program_id=p_program_id)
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

REVOKE ALL ON FUNCTION public.titus_radio_stage_edition_self_api_v1(uuid,uuid,uuid,uuid,uuid,uuid,uuid),
 public.titus_radio_catalog_self_api_v1(uuid) FROM PUBLIC,anon,authenticated;
DO $api_acl$
BEGIN
 IF EXISTS(SELECT FROM pg_roles WHERE rolname='service_role') THEN
  EXECUTE 'REVOKE ALL ON FUNCTION public.titus_radio_stage_edition_self_api_v1(uuid,uuid,uuid,uuid,uuid,uuid,uuid),public.titus_radio_catalog_self_api_v1(uuid) FROM service_role';
 END IF;
END $api_acl$;
GRANT EXECUTE ON FUNCTION public.titus_radio_stage_edition_self_api_v1(uuid,uuid,uuid,uuid,uuid,uuid,uuid),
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
  AND asset.storage_bucket='generated-renders'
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
    OR (p_operation='private_read' AND a.artifact_role<>'listening_mp3'))
  AND ((c.work_id=pr.work_id AND c.expression_id IS NULL AND c.manifestation_id IS NULL)
    OR (c.expression_id=pr.expression_id AND c.work_id IS NULL AND c.manifestation_id IS NULL)
    OR (c.manifestation_id=pr.manifestation_id AND c.work_id IS NULL AND c.expression_id IS NULL))
  AND c.component_status IN ('public_domain','reuse_permitted','licensed')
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
  EXECUTE $revoke$REVOKE ALL ON FUNCTION public.titus_radio_publish_edition_self_api_v1(uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid)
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
 p_manifestation_id uuid,p_artifact_admission_id uuid,p_request_id uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $stage$
DECLARE a jsonb; actor uuid; s titus.radio_publication_staging_v1%ROWTYPE; admission titus.radio_verified_artifact_admissions_v1%ROWTYPE;
BEGIN
 IF p_ledger_id IS NULL OR p_program_id IS NULL OR p_work_id IS NULL OR p_expression_id IS NULL
 OR p_manifestation_id IS NULL OR p_artifact_admission_id IS NULL OR p_request_id IS NULL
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
 IF NOT EXISTS(SELECT 1 FROM wnph.expressions e WHERE e.id=p_expression_id AND e.work_id=p_work_id)
 OR NOT EXISTS(SELECT 1 FROM wnph.expression_manifestations em
   WHERE em.expression_id=p_expression_id AND em.manifestation_id=p_manifestation_id)
 THEN RAISE EXCEPTION 'canonical Work / Expression / Edition correspondence unavailable' USING ERRCODE='42501'; END IF;
 SELECT * INTO s FROM titus.radio_publication_staging_v1
 WHERE actor_id=actor AND request_id=p_request_id;
 IF s.staging_id IS NOT NULL THEN
  IF s.ledger_id<>p_ledger_id OR s.program_id<>p_program_id OR s.work_id<>p_work_id
   OR s.expression_id<>p_expression_id OR s.manifestation_id<>p_manifestation_id
   OR s.artifact_admission_id<>p_artifact_admission_id
  THEN RAISE EXCEPTION 'conflicting staging retry' USING ERRCODE='23505'; END IF;
 ELSE
  INSERT INTO titus.radio_publication_staging_v1(actor_id,request_id,ledger_id,program_id,work_id,
   expression_id,manifestation_id,artifact_admission_id)
  VALUES(actor,p_request_id,p_ledger_id,p_program_id,p_work_id,p_expression_id,p_manifestation_id,p_artifact_admission_id)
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
  'editionId',x.manifestation_id,'publishedAt',x.published_at) ORDER BY x.published_at DESC,x.publication_id),'[]'::jsonb)
 INTO total,rows FROM (
  SELECT pr.publication_id,pr.program_id,w.canonical_label AS title,pr.manifestation_id,pr.published_at
  FROM titus.radio_publication_receipts_v1 pr
  JOIN wnph.historical_works w ON w.id=pr.work_id
  JOIN titus.radio_programs_v1 p ON p.program_id=pr.program_id AND p.retired_at IS NULL AND p.established_at<=at_time
  JOIN titus.radio_stations_v1 st ON st.station_id=p.station_id AND st.ledger_id=pr.ledger_id
    AND st.retired_at IS NULL AND st.established_at<=at_time
  JOIN ledger.ledgers l ON l.id=pr.ledger_id AND l.ledger_state='active' AND l.retired_at IS NULL
  JOIN wnph.manifestations m ON m.id=pr.manifestation_id AND m.status='established'
  JOIN titus.radio_distribution_rights_v1 r ON r.right_id=pr.right_id
   AND r.valid_from<=at_time AND (r.valid_until IS NULL OR r.valid_until>at_time)
   AND 'private_catalog'=ANY(r.permitted_operations)
  WHERE (p_program_id IS NULL OR pr.program_id=p_program_id)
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

REVOKE ALL ON FUNCTION public.titus_radio_stage_edition_self_api_v1(uuid,uuid,uuid,uuid,uuid,uuid,uuid),
 public.titus_radio_catalog_self_api_v1(uuid) FROM PUBLIC,anon,authenticated;
DO $api_acl$
BEGIN
 IF EXISTS(SELECT FROM pg_roles WHERE rolname='service_role') THEN
  EXECUTE 'REVOKE ALL ON FUNCTION public.titus_radio_stage_edition_self_api_v1(uuid,uuid,uuid,uuid,uuid,uuid,uuid),public.titus_radio_catalog_self_api_v1(uuid) FROM service_role';
 END IF;
END $api_acl$;
GRANT EXECUTE ON FUNCTION public.titus_radio_stage_edition_self_api_v1(uuid,uuid,uuid,uuid,uuid,uuid,uuid),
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
  AND asset.storage_bucket='generated-renders'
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
    OR (p_operation='private_read' AND a.artifact_role<>'listening_mp3'))
  AND ((c.work_id=pr.work_id AND c.expression_id IS NULL AND c.manifestation_id IS NULL)
    OR (c.expression_id=pr.expression_id AND c.work_id IS NULL AND c.manifestation_id IS NULL)
    OR (c.manifestation_id=pr.manifestation_id AND c.work_id IS NULL AND c.expression_id IS NULL))
  AND c.component_status IN ('public_domain','reuse_permitted','licensed')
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
REVOKE ALL ON FUNCTION titus.radio_publication_entitled_self_v1(uuid,text) FROM service_role$revoke$;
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
 IF p_bucket IS DISTINCT FROM 'generated-renders' OR p_path IS NULL OR p_path='' THEN RETURN false; END IF;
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
-- Storage RLS must invoke this narrow boolean predicate for each object read.
GRANT EXECUTE ON FUNCTION titus.radio_private_artifact_storage_access_self_v1(text,text) TO authenticated;
DO $storage_policy$
BEGIN
 IF to_regclass('storage.objects') IS NULL THEN
  RAISE EXCEPTION 'Supabase Storage objects are required for private Radio delivery' USING ERRCODE='55000';
 END IF;
 IF NOT EXISTS(SELECT 1 FROM pg_policies WHERE schemaname='storage' AND tablename='objects'
   AND policyname='radio_published_private_artifact_read_v1') THEN
  CREATE POLICY radio_published_private_artifact_read_v1 ON storage.objects
   FOR SELECT TO authenticated
   USING (titus.radio_private_artifact_storage_access_self_v1(bucket_id,name));
 END IF;
END $storage_policy$;

-- Cursor position is listener convenience state. It is deliberately not an
-- attestation or proof of playback; clients can seek and report their cursor.
CREATE TABLE titus.radio_listening_cursors_v1 (
 person_id uuid NOT NULL REFERENCES reality.entities(id) ON DELETE RESTRICT,
 publication_id uuid NOT NULL REFERENCES titus.radio_publication_receipts_v1(publication_id) ON DELETE RESTRICT,
 position_seconds numeric(12,3) NOT NULL CHECK(position_seconds>=0 AND position_seconds<=86400),
 updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 PRIMARY KEY(person_id,publication_id)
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
DECLARE actor uuid; e jsonb; pos numeric;
BEGIN
 actor:=atlas.current_person_for_private_course_v1();
 IF actor IS NULL THEN RAISE EXCEPTION 'current Person required' USING ERRCODE='42501'; END IF;
 e:=titus.radio_publication_entitled_self_v1(p_publication_id,'private_stream');
 IF e IS NULL THEN RAISE EXCEPTION 'published private audio unavailable' USING ERRCODE='42501'; END IF;
 IF p_position_seconds IS NOT NULL THEN
  IF p_position_seconds<0 OR p_position_seconds>86400 THEN RAISE EXCEPTION 'cursor position out of range' USING ERRCODE='22023'; END IF;
  INSERT INTO titus.radio_listening_cursors_v1(person_id,publication_id,position_seconds,updated_at)
  VALUES(actor,p_publication_id,p_position_seconds,clock_timestamp())
  ON CONFLICT(person_id,publication_id) DO UPDATE SET
   position_seconds=EXCLUDED.position_seconds,updated_at=EXCLUDED.updated_at;
 END IF;
 SELECT position_seconds INTO pos FROM titus.radio_listening_cursors_v1
 WHERE person_id=actor AND publication_id=p_publication_id;
 RETURN jsonb_build_object('contractVersion','titus_radio_listening_cursor_v1',
  'publicationId',p_publication_id,'positionSeconds',coalesce(pos,0),'isPlaybackEvidence',false);
END $cursor$;
REVOKE ALL ON FUNCTION public.titus_radio_listening_cursor_self_api_v1(uuid,numeric) FROM PUBLIC,anon,authenticated;
DO $service_role_acl$
BEGIN
 IF to_regrole('service_role') IS NOT NULL THEN
  EXECUTE $revoke$REVOKE ALL ON titus.radio_listening_cursors_v1 FROM PUBLIC,anon,authenticated;
DO $service_role_acl$
BEGIN
 IF to_regrole('service_role') IS NOT NULL THEN
  EXECUTE 'REVOKE ALL ON titus.radio_listening_cursors_v1 FROM service_role';
 END IF;
END $service_role_acl$;

CREATE FUNCTION public.titus_radio_listening_cursor_self_api_v1(
 p_publication_id uuid,p_position_seconds numeric DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $cursor$
DECLARE actor uuid; e jsonb; pos numeric;
BEGIN
 actor:=atlas.current_person_for_private_course_v1();
 IF actor IS NULL THEN RAISE EXCEPTION 'current Person required' USING ERRCODE='42501'; END IF;
 e:=titus.radio_publication_entitled_self_v1(p_publication_id,'private_stream');
 IF e IS NULL THEN RAISE EXCEPTION 'published private audio unavailable' USING ERRCODE='42501'; END IF;
 IF p_position_seconds IS NOT NULL THEN
  IF p_position_seconds<0 OR p_position_seconds>86400 THEN RAISE EXCEPTION 'cursor position out of range' USING ERRCODE='22023'; END IF;
  INSERT INTO titus.radio_listening_cursors_v1(person_id,publication_id,position_seconds,updated_at)
  VALUES(actor,p_publication_id,p_position_seconds,clock_timestamp())
  ON CONFLICT(person_id,publication_id) DO UPDATE SET
   position_seconds=EXCLUDED.position_seconds,updated_at=EXCLUDED.updated_at;
 END IF;
 SELECT position_seconds INTO pos FROM titus.radio_listening_cursors_v1
 WHERE person_id=actor AND publication_id=p_publication_id;
 RETURN jsonb_build_object('contractVersion','titus_radio_listening_cursor_v1',
  'publicationId',p_publication_id,'positionSeconds',coalesce(pos,0),'isPlaybackEvidence',false);
END $cursor$;
REVOKE ALL ON FUNCTION public.titus_radio_listening_cursor_self_api_v1(uuid,numeric) FROM service_role$revoke$;
 END IF;
END $service_role_acl$;
GRANT EXECUTE ON FUNCTION public.titus_radio_listening_cursor_self_api_v1(uuid,numeric) TO authenticated;
