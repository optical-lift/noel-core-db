\set ON_ERROR_STOP on
-- Disposable local PostgreSQL only. Minimal relational fixture exercising the
-- actual installed view shape and exact replacement, not a hosted schema.
CREATE ROLE anon; CREATE ROLE authenticated; CREATE ROLE service_role;
CREATE SCHEMA titus; CREATE SCHEMA wnph;
CREATE TABLE titus.radio_completed_production_bindings_v1(
 binding_id uuid, intake_id uuid, ledger_id uuid, producer_id uuid, work_id uuid, expression_id uuid, manifestation_id uuid,
 package_sha256 text, bound_at timestamptz, bound_by_person_id uuid, responsibility_id uuid, primary_asset_id uuid, metadata_asset_id uuid);
CREATE TABLE titus.radio_completed_production_intakes_v1(intake_id uuid,ledger_id uuid,institution_id uuid,actor_id uuid,responsibility_id uuid,title text);
CREATE TABLE titus.radio_completed_media_verifications_v1(binding_id uuid,package_sha256 text,verified_by_person_id uuid,authority_relation_id uuid,report_sha256 text,verified_at timestamptz,structural_report jsonb);
CREATE TABLE titus.radio_completed_current_assets_v1(intake_id uuid,asset_id uuid,asset_role text,ordinal integer,mime_type text,expected_sha256 text,byte_size bigint,storage_bucket text,storage_path text,slot_id uuid,object_id uuid,object_version text);
CREATE TABLE titus.radio_verified_artifact_admissions_v1(completed_binding_id uuid,verification_receipt_sha256 text);
CREATE TABLE wnph.historical_works(id uuid,status text,canonical_label text);
CREATE TABLE wnph.expressions(id uuid,work_id uuid,status text);
CREATE TABLE wnph.manifestations(id uuid,status text);
CREATE TABLE wnph.expression_manifestations(id uuid,expression_id uuid,manifestation_id uuid,status text,relationship_type text,supersedes_relationship_id uuid);
CREATE FUNCTION titus.radio_completed_package_digest_v1(p uuid) RETURNS text LANGUAGE sql AS $$
 SELECT CASE WHEN count(*)=2 THEN repeat('a',64) END FROM titus.radio_completed_current_assets_v1 WHERE intake_id=p
$$;
CREATE FUNCTION public.fixture_id(n integer) RETURNS uuid LANGUAGE sql IMMUTABLE AS $$ SELECT ('00000000-0000-4000-8000-'||lpad(n::text,12,'0'))::uuid $$;
INSERT INTO titus.radio_completed_production_bindings_v1 VALUES(fixture_id(1),fixture_id(2),fixture_id(3),fixture_id(4),fixture_id(5),fixture_id(6),fixture_id(7),repeat('a',64),'2026-12-14 12:00Z',fixture_id(8),fixture_id(9),fixture_id(10),fixture_id(11));
INSERT INTO titus.radio_completed_production_intakes_v1 VALUES(fixture_id(2),fixture_id(3),fixture_id(4),fixture_id(8),fixture_id(9),'Fictional production');
INSERT INTO wnph.historical_works VALUES(fixture_id(5),'established','Fictional production');
INSERT INTO wnph.expressions VALUES(fixture_id(6),fixture_id(5),'established');
INSERT INTO wnph.manifestations VALUES(fixture_id(7),'established');
INSERT INTO wnph.expression_manifestations VALUES(fixture_id(12),fixture_id(6),fixture_id(7),'established','embodied_in',NULL);
INSERT INTO titus.radio_completed_current_assets_v1 VALUES
 (fixture_id(2),fixture_id(10),'continuous_audio',1,'audio/mp4',repeat('b',64),100,'private','audio',fixture_id(13),fixture_id(14),'1'),
 (fixture_id(2),fixture_id(11),'publication_metadata',1,'application/json',repeat('c',64),50,'private','metadata',fixture_id(15),fixture_id(16),'1');
-- The CI step extracts the original view verbatim, then executes this candidate.
\i /tmp/radio-old-view.sql
\i candidates/radio_ordinary_upload_publication_v1/candidate.sql
\i candidates/radio_ordinary_upload_publication_v1/postconditions.sql
DO $$ BEGIN
 IF (SELECT count(*) FROM titus.radio_completed_publication_packages_v1)<>1 OR NOT EXISTS(
 SELECT 1 FROM titus.radio_completed_publication_packages_v1 WHERE structural_report->>'contractVersion'='titus_completed_original_integrity_v1' AND structural_report->'fullAudioDecode'='false'::jsonb)
 THEN RAISE EXCEPTION 'ordinary original-integrity package unavailable'; END IF;
END $$;
INSERT INTO titus.radio_verified_artifact_admissions_v1 SELECT binding_id,report_sha256 FROM titus.radio_completed_publication_packages_v1;
-- Later optional strong evidence must not invalidate an already admitted package.
INSERT INTO titus.radio_completed_media_verifications_v1 SELECT b.binding_id,b.package_sha256,b.bound_by_person_id,b.responsibility_id,encode(sha256(convert_to(j.report::text,'UTF8')),'hex'),b.bound_at,j.report
 FROM titus.radio_completed_production_bindings_v1 b CROSS JOIN LATERAL (SELECT jsonb_build_object(
 'contractVersion','titus_completed_media_structure_v1','intakeId',b.intake_id,'fullAudioDecode',true,'embeddedChaptersMatch',true,'classDurationsMatch',true,'classContentEquivalenceVerified',false,'publicationApproved',false,
 'members',(SELECT jsonb_agg(jsonb_build_object('slotId',x.slot_id,'assetId',x.asset_id,'objectId',x.object_id,'objectVersion',x.object_version,'role',x.asset_role,'ordinal',x.ordinal,'sha256',x.expected_sha256,'byteSize',x.byte_size) ORDER BY x.asset_role,x.ordinal) FROM titus.radio_completed_current_assets_v1 x WHERE x.intake_id=b.intake_id)) AS report) j;
DO $$ BEGIN
 IF (SELECT count(*) FROM titus.radio_completed_publication_packages_v1 p JOIN titus.radio_verified_artifact_admissions_v1 a ON a.completed_binding_id=p.binding_id AND a.verification_receipt_sha256=p.report_sha256)<>1
 THEN RAISE EXCEPTION 'existing ordinary receipt changed'; END IF;
END $$;
DELETE FROM titus.radio_verified_artifact_admissions_v1;
DO $$ BEGIN
 IF (SELECT count(*) FROM titus.radio_completed_publication_packages_v1 WHERE structural_report->>'contractVersion'='titus_completed_media_structure_v1')<>1
 THEN RAISE EXCEPTION 'strong evidence not preserved'; END IF;
END $$;
DELETE FROM titus.radio_completed_media_verifications_v1;
DELETE FROM titus.radio_completed_current_assets_v1 WHERE asset_role='publication_metadata';
DO $$ BEGIN
 IF EXISTS(SELECT 1 FROM titus.radio_completed_publication_packages_v1) THEN RAISE EXCEPTION 'incomplete original accepted'; END IF;
END $$;
