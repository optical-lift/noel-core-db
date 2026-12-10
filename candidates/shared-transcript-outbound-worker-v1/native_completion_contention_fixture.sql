-- Disposable native media metadata and real native completion body.
-- Fictional claims, no actual bytes, worker network login or production.
BEGIN;
CREATE FUNCTION pg_temp.completion_id(n int) RETURNS uuid LANGUAGE sql IMMUTABLE AS $id$
 SELECT ('32000000-0000-4000-8000-'||lpad(n::text,12,'0'))::uuid
$id$;
ALTER TABLE transcript_core.productions ADD COLUMN IF NOT EXISTS production_kind text NOT NULL DEFAULT 'audiobook';
INSERT INTO transcript_core.workspaces(id) VALUES(pg_temp.completion_id(1));
INSERT INTO transcript_core.workspace_memberships(workspace_id,user_id,role)
 VALUES(pg_temp.completion_id(1),'00000000-0000-0000-0000-000000001101','owner');
INSERT INTO transcript_core.outbound_worker_assignments_v1(workspace_id,worker_id,enabled)
 VALUES(pg_temp.completion_id(1),'31000000-0000-4000-8000-000000000009',true);
INSERT INTO storage.buckets(id,public) VALUES('transcript-core-script-sources',false),('transcript-core-generated-renders',false)
 ON CONFLICT(id) DO NOTHING;
INSERT INTO storage.objects(id,bucket_id,name,version,metadata) VALUES
 (pg_temp.completion_id(11),'transcript-core-script-sources',pg_temp.completion_id(1)::text||'/manuscript/'||repeat('a',64)||'.txt','original-v1','{"size":20,"mimetype":"text/plain"}'),
 (pg_temp.completion_id(12),'transcript-core-generated-renders',pg_temp.completion_id(1)::text||'/'||pg_temp.completion_id(5)::text||'/listening/'||repeat('d',64)||'.wav','master-v1','{"size":100,"mimetype":"audio/wav"}'),
 (pg_temp.completion_id(13),'transcript-core-generated-renders',pg_temp.completion_id(1)::text||'/'||pg_temp.completion_id(5)::text||'/listening/'||repeat('e',64)||'.mp3','mp3-v1','{"size":50,"mimetype":"audio/mpeg"}');
INSERT INTO transcript_core.assets(id,workspace_id,provenance_class,storage_bucket,storage_path,content_hash,mime_type,byte_size)
 VALUES(pg_temp.completion_id(2),pg_temp.completion_id(1),'manuscript_source','transcript-core-script-sources',
 pg_temp.completion_id(1)::text||'/manuscript/'||repeat('a',64)||'.txt',repeat('a',64),'text/plain',20);
INSERT INTO transcript_core.manuscript_documents(id,workspace_id) VALUES(pg_temp.completion_id(3),pg_temp.completion_id(1));
INSERT INTO transcript_core.manuscript_revisions(id,manuscript_document_id,source_asset_id,content_hash)
 VALUES(pg_temp.completion_id(4),pg_temp.completion_id(3),pg_temp.completion_id(2),repeat('b',64));
INSERT INTO transcript_core.productions(id,workspace_id) VALUES
 (pg_temp.completion_id(5),pg_temp.completion_id(1)),(pg_temp.completion_id(6),pg_temp.completion_id(1));
INSERT INTO transcript_core.production_sources(production_id,manuscript_revision_id)
 VALUES(pg_temp.completion_id(5),pg_temp.completion_id(4)),(pg_temp.completion_id(6),pg_temp.completion_id(4));
SELECT set_config('test.listening_uid','00000000-0000-0000-0000-000000001101',true);
SELECT set_config('test.listening_claims',jsonb_build_object('role','authenticated','is_anonymous',false,
 'sub','00000000-0000-0000-0000-000000001101','session_id','00000000-0000-0000-0000-000000002101',
 'exp',floor(extract(epoch FROM clock_timestamp()+interval '1 hour'))::bigint)::text,true);
SELECT set_config('test.completion_profile',
 public.transcript_core_private_mp3_profile_self_api_v1(pg_temp.completion_id(1),true)::text,true);

INSERT INTO transcript_core.productions(id,workspace_id) VALUES(pg_temp.completion_id(7),pg_temp.completion_id(1));
INSERT INTO transcript_core.production_sources(production_id,manuscript_revision_id)
 VALUES(pg_temp.completion_id(7),pg_temp.completion_id(4));
INSERT INTO storage.objects(id,bucket_id,name,version,metadata) VALUES
 (pg_temp.completion_id(14),'transcript-core-generated-renders',pg_temp.completion_id(1)::text||'/'||pg_temp.completion_id(7)::text||'/listening/'||repeat('d',64)||'.wav','master-v1','{"size":100,"mimetype":"audio/wav"}'),
 (pg_temp.completion_id(15),'transcript-core-generated-renders',pg_temp.completion_id(1)::text||'/'||pg_temp.completion_id(7)::text||'/listening/'||repeat('e',64)||'.mp3','mp3-v1','{"size":50,"mimetype":"audio/mpeg"}');
INSERT INTO storage.objects(id,bucket_id,name,version,metadata) VALUES
 (pg_temp.completion_id(16),'transcript-core-generated-renders',pg_temp.completion_id(1)::text||'/'||pg_temp.completion_id(6)::text||'/listening/'||repeat('d',64)||'.wav','master-v1','{"size":100,"mimetype":"audio/wav"}'),
 (pg_temp.completion_id(17),'transcript-core-generated-renders',pg_temp.completion_id(1)::text||'/'||pg_temp.completion_id(6)::text||'/listening/'||repeat('e',64)||'.mp3','mp3-v1','{"size":50,"mimetype":"audio/mpeg"}');
COMMIT;
