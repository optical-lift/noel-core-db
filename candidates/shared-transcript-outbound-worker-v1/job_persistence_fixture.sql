-- Fictional canonical jobs subset: reuse existing PG17 listening proof schema.
-- Exact 17-column shape from 20260928200320; gen_random_uuid resolves in pg_catalog here.
CREATE TYPE transcript_core.processing_job_status AS ENUM
 ('queued','processing','partially_processed','ready','failed_retryable','failed_terminal');
CREATE TABLE transcript_core.processing_jobs (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 workspace_id uuid NOT NULL REFERENCES transcript_core.workspaces(id) ON DELETE CASCADE,
 job_type text NOT NULL CHECK (job_type IN ('transcribe_recording','parse_performance_script','render_voice_take','mix_performance','verify_performance')),
 status transcript_core.processing_job_status NOT NULL DEFAULT 'queued',
 source_asset_id uuid REFERENCES transcript_core.assets(id),
 attempt integer NOT NULL DEFAULT 0 CHECK (attempt>=0),
 provider text,provider_model text,queue_name text,queue_message_id bigint,
 claimed_at timestamptz,heartbeat_at timestamptz,error_code text,error_message text,
 created_at timestamptz NOT NULL DEFAULT now(),started_at timestamptz,finished_at timestamptz
);
REVOKE ALL ON transcript_core.processing_jobs FROM PUBLIC,anon,authenticated,service_role;
ALTER TABLE transcript_core.processing_jobs ENABLE ROW LEVEL SECURITY;
-- A distinct fictional source so all pre-existing listening fixtures are retained.
INSERT INTO transcript_core.workspaces(id) VALUES ('31000000-0000-4000-8000-000000000001');
INSERT INTO transcript_core.assets(id,workspace_id,provenance_class,storage_bucket,storage_path,content_hash,mime_type,byte_size)
 VALUES ('31000000-0000-4000-8000-000000000002','31000000-0000-4000-8000-000000000001',
 'manuscript_source','transcript-core-script-sources','fictional-original',repeat('a',64),'text/plain',1);
INSERT INTO transcript_core.manuscript_documents(id,workspace_id)
 VALUES ('31000000-0000-4000-8000-000000000003','31000000-0000-4000-8000-000000000001');
INSERT INTO transcript_core.manuscript_revisions(id,manuscript_document_id,source_asset_id,content_hash)
 VALUES ('31000000-0000-4000-8000-000000000004','31000000-0000-4000-8000-000000000003',
 '31000000-0000-4000-8000-000000000002',repeat('a',64));
INSERT INTO transcript_core.productions(id,workspace_id)
 VALUES ('31000000-0000-4000-8000-000000000005','31000000-0000-4000-8000-000000000001');
INSERT INTO transcript_core.production_sources(production_id,manuscript_revision_id)
 VALUES ('31000000-0000-4000-8000-000000000005','31000000-0000-4000-8000-000000000004');
INSERT INTO transcript_core.delivery_profiles(id,workspace_id,profile_key,rule_version)
 VALUES ('31000000-0000-4000-8000-000000000006','31000000-0000-4000-8000-000000000001','fictional','fixture-v1');
INSERT INTO transcript_core.processing_jobs(id,workspace_id,job_type,status,attempt)
 VALUES ('31000000-0000-4000-8000-000000000007','31000000-0000-4000-8000-000000000001','transcribe_recording','ready',1);
