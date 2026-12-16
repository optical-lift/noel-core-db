-- Fictional constraint-only rehearsal; not a current-schema or signed proof.
BEGIN;
CREATE SCHEMA titus;
CREATE TABLE titus.radio_completed_production_bindings_v1(binding_id uuid PRIMARY KEY);
INSERT INTO titus.radio_completed_production_bindings_v1 VALUES ('00000000-0000-4000-8000-000000000001');
CREATE TABLE titus.radio_verified_artifact_admissions_v1(
 artifact_role text NOT NULL CONSTRAINT radio_verified_artifact_admissions_v1_artifact_role_check CHECK(artifact_role IN ('listening_mp3','written_pdf')),
 delivery_package_id uuid, written_delivery_package_id uuid, source_job_id uuid, source_job_attempt integer,
 source_worker_id uuid, source_assignment_revision uuid, completion_receipt_sha256 text,
 export_receipt_sha256 text NOT NULL CHECK(export_receipt_sha256~'^[0-9a-f]{64}$'),
 source_master_sha256 text, source_revision_sha256 text,
 CONSTRAINT radio_verified_artifact_source_shape_v1 CHECK (
  (artifact_role='listening_mp3' AND delivery_package_id IS NOT NULL AND written_delivery_package_id IS NULL
    AND source_job_id IS NOT NULL AND source_job_attempt BETWEEN 1 AND 3 AND source_worker_id IS NOT NULL
    AND source_assignment_revision IS NOT NULL AND completion_receipt_sha256 ~ '^[0-9a-f]{64}$')
  OR (artifact_role='written_pdf' AND delivery_package_id IS NULL AND written_delivery_package_id IS NOT NULL
    AND source_job_id IS NULL AND source_job_attempt IS NULL AND source_worker_id IS NULL
    AND source_assignment_revision IS NULL AND completion_receipt_sha256 IS NULL)),
 CONSTRAINT radio_written_revision_hash_shape_v1 CHECK (
  (artifact_role='listening_mp3' AND source_master_sha256 IS NOT NULL AND source_revision_sha256 IS NULL)
  OR (artifact_role='written_pdf' AND source_master_sha256 IS NULL AND source_revision_sha256~'^[0-9a-f]{64}$'))
);
INSERT INTO titus.radio_verified_artifact_admissions_v1 VALUES
 ('listening_mp3',gen_random_uuid(),NULL,gen_random_uuid(),1,gen_random_uuid(),gen_random_uuid(),repeat('a',64),repeat('b',64),repeat('c',64),NULL),
 ('written_pdf',NULL,gen_random_uuid(),NULL,NULL,NULL,NULL,NULL,repeat('b',64),NULL,repeat('d',64));
-- Exact candidate ALTER is appended by the test driver here.
