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
SELECT set_config('test.completion_job',transcript_core.submit_outbound_audiobook_job_v1(
 pg_temp.completion_id(1),pg_temp.completion_id(5),pg_temp.completion_id(4),pg_temp.completion_id(2),
 (current_setting('test.completion_profile')::jsonb->>'profileId')::uuid,repeat('1',64))->>'jobId',true);

CREATE FUNCTION pg_temp.completion_evidence() RETURNS jsonb LANGUAGE sql AS $ev$
 SELECT jsonb_build_object(
 'original_object_id',pg_temp.completion_id(11),'original_object_version','original-v1',
 'original_sha256',repeat('a',64),'original_byte_size',20,'extracted_sha256',repeat('b',64),
 'intake_receipt_sha256',repeat('c',64),'master_object_id',pg_temp.completion_id(12),
 'master_object_version','master-v1','master_sha256',repeat('d',64),'master_byte_size',100,
 'mp3_object_id',pg_temp.completion_id(13),'mp3_object_version','mp3-v1','mp3_sha256',repeat('e',64),
 'mp3_byte_size',50,'export_receipt_sha256',repeat('f',64),'export_id',repeat('1',64),'publication_approved',false)
$ev$;
CREATE FUNCTION pg_temp.completion_old(p uuid) RETURNS jsonb LANGUAGE sql AS $old$
 SELECT transcript_core_callback_v1.private_complete_verified_listening_production_v1(
 p,pg_temp.completion_id(4),1,(current_setting('test.completion_profile')::jsonb->>'profileId')::uuid,
 'native_private_mp3_v1',current_setting('test.completion_profile')::jsonb->'configuration',
 '{"fixture":"timeline"}'::jsonb,pg_temp.completion_evidence())
$old$;
CREATE FUNCTION pg_temp.completion_managed(p_lease uuid,p_patch jsonb DEFAULT '{}',p_attempt integer DEFAULT 1)
 RETURNS jsonb LANGUAGE sql AS $managed$
 SELECT transcript_core.complete_verified_listening_with_job_internal_v1(
 pg_temp.completion_id(5),pg_temp.completion_id(4),1,
 (current_setting('test.completion_profile')::jsonb->>'profileId')::uuid,
 'native_private_mp3_v1',current_setting('test.completion_profile')::jsonb->'configuration',
 '{"fixture":"timeline"}'::jsonb,pg_temp.completion_evidence()||p_patch,
 current_setting('test.completion_job')::uuid,p_attempt,p_lease)
$managed$;
CREATE FUNCTION pg_temp.completion_deny(stmt text,expected text,msg text DEFAULT NULL)
 RETURNS void LANGUAGE plpgsql AS $deny$
BEGIN
 BEGIN
  EXECUTE stmt;
  RAISE EXCEPTION 'UNEXPECTED_COMPLETION';
 EXCEPTION WHEN OTHERS THEN
  IF SQLSTATE<>expected OR (msg IS NOT NULL AND SQLERRM<>msg) THEN RAISE; END IF;
 END;
END $deny$;
SET LOCAL ROLE transcript_core_private_callback_executor_v1;
SELECT pg_temp.completion_deny('SELECT pg_temp.completion_old(pg_temp.completion_id(5))',
 '42501','OUTBOUND_COMPLETION_LEASE_REQUIRED');
RESET ROLE;

SET LOCAL SESSION AUTHORIZATION transcript_core_moonwell_job_runtime_v1;
SELECT set_config('test.completion_lease',transcript_core_worker_v1.claim_next_v1(pg_temp.completion_id(1))->>'leaseId',true);
DO $pending$
DECLARE r jsonb;
BEGIN
 r:=transcript_core_worker_v1.recover_completion_v1(pg_temp.completion_id(1),
  current_setting('test.completion_job')::uuid,1,current_setting('test.completion_lease')::uuid,repeat('1',64));
 IF r->>'state' IS DISTINCT FROM 'not_committed' OR r->'completionReceipt' IS DISTINCT FROM 'null'::jsonb
 THEN RAISE EXCEPTION 'PENDING_RECOVERY_MISMATCH'; END IF;
END $pending$;
RESET SESSION AUTHORIZATION;
SELECT pg_temp.completion_deny('SELECT pg_temp.completion_managed(gen_random_uuid())','22023','OUTBOUND_LEASE_DENIED');
SELECT pg_temp.completion_deny('SELECT pg_temp.completion_managed(current_setting(''test.completion_lease'')::uuid,p_attempt=>0)','22023','OUTBOUND_LEASE_DENIED');
SELECT pg_temp.completion_deny('SELECT pg_temp.completion_managed(current_setting(''test.completion_lease'')::uuid,jsonb_build_object(''export_id'',repeat(''2'',64)))',
 '42501','OUTBOUND_COMPLETION_INTENT_MISMATCH');
SELECT pg_temp.completion_deny('SELECT pg_temp.completion_managed(current_setting(''test.completion_lease'')::uuid,''{"mp3_object_version":"stale"}'')','23514');
SET LOCAL ROLE transcript_core_private_callback_executor_v1;
SELECT pg_temp.completion_deny('SELECT pg_temp.completion_old(pg_temp.completion_id(5))',
 '42501','OUTBOUND_COMPLETION_LEASE_REQUIRED');
RESET ROLE;
-- Deliberate failure at final job update AFTER native inserts. Its exception
-- must unwind native asset/master/package/binding writes in the same call.
CREATE FUNCTION pg_temp.reject_ready() RETURNS trigger LANGUAGE plpgsql AS $fail$
BEGIN
 IF NEW.job_type='admit_private_audiobook' AND NEW.status='ready' THEN
  RAISE EXCEPTION 'FIXTURE_FINAL_JOB_WRITE_REJECTED';
 END IF;
 RETURN NEW;
END $fail$;
CREATE TRIGGER zz_fixture_reject_ready BEFORE UPDATE ON transcript_core.processing_jobs
 FOR EACH ROW EXECUTE FUNCTION pg_temp.reject_ready();
SELECT pg_temp.completion_deny('SELECT pg_temp.completion_managed(current_setting(''test.completion_lease'')::uuid)',
 'P0001','FIXTURE_FINAL_JOB_WRITE_REJECTED');
DO $rollback$
BEGIN
 IF EXISTS(SELECT 1 FROM transcript_core.production_masters WHERE production_id=pg_temp.completion_id(5))
 OR (SELECT count(*) FROM transcript_core.assets WHERE workspace_id=pg_temp.completion_id(1))<>1
 OR NOT EXISTS(SELECT 1 FROM transcript_core.processing_jobs WHERE id=current_setting('test.completion_job')::uuid
  AND status='processing' AND outbound_completion_receipt IS NULL AND outbound_completed_lease_sha256 IS NULL
  AND outbound_lease_id=current_setting('test.completion_lease')::uuid)
 THEN RAISE EXCEPTION 'NATIVE_WRITES_SURVIVED_FAILED_JOB_UPDATE'; END IF;
END $rollback$;
DROP TRIGGER zz_fixture_reject_ready ON transcript_core.processing_jobs;
DO $success$
DECLARE r jsonb; j transcript_core.processing_jobs%ROWTYPE;
BEGIN
 r:=pg_temp.completion_managed(current_setting('test.completion_lease')::uuid);
 SELECT * INTO STRICT j FROM transcript_core.processing_jobs WHERE id=current_setting('test.completion_job')::uuid;
 IF j.status<>'ready' OR j.outbound_completion_receipt IS DISTINCT FROM r OR j.outbound_lease_id IS NOT NULL
 OR j.outbound_completed_lease_sha256 IS DISTINCT FROM encode(sha256(convert_to(current_setting('test.completion_lease'),'UTF8')),'hex')
 OR j.finished_at IS NULL OR r->'publication_approved' IS DISTINCT FROM 'false'::jsonb
 OR (SELECT count(*) FROM transcript_core.production_masters WHERE production_id=pg_temp.completion_id(5))<>1
 OR (SELECT count(*) FROM transcript_core.delivery_packages dp JOIN transcript_core.production_masters pm
 ON pm.id=dp.production_master_id WHERE pm.production_id=pg_temp.completion_id(5))<>1
 THEN RAISE EXCEPTION 'ATOMIC_COMPLETION_RECEIPT_MISMATCH'; END IF;
 PERFORM set_config('test.completion_receipt',r::text,true);
END $success$;
-- A lost response is reconciled from the committed row, without rendering or
-- writing again. A completed attempt's raw lease is absent from job storage.
SELECT set_config('test.ready_row',(SELECT to_jsonb(j)::text FROM transcript_core.processing_jobs j
 WHERE id=current_setting('test.completion_job')::uuid),true);
CREATE FUNCTION pg_temp.recover_receipt(p_lease uuid,p_attempt integer DEFAULT 1,p_export text DEFAULT repeat('1',64))
RETURNS jsonb LANGUAGE sql AS $recover_fixture$
 SELECT transcript_core_worker_v1.recover_completion_v1(pg_temp.completion_id(1),
 current_setting('test.completion_job')::uuid,p_attempt,p_lease,p_export)
$recover_fixture$;
SET LOCAL SESSION AUTHORIZATION transcript_core_moonwell_job_runtime_v1;
DO $recovered$
DECLARE r jsonb;
BEGIN
 r:=pg_temp.recover_receipt(current_setting('test.completion_lease')::uuid);
 IF r->>'state' IS DISTINCT FROM 'committed'
 OR r->'completionReceipt' IS DISTINCT FROM current_setting('test.completion_receipt')::jsonb
 OR r IS DISTINCT FROM pg_temp.recover_receipt(current_setting('test.completion_lease')::uuid)
 OR r ? 'leaseId' THEN RAISE EXCEPTION 'RECOVERY_RECEIPT_MISMATCH'; END IF;
END $recovered$;
SELECT pg_temp.completion_deny('SELECT pg_temp.recover_receipt(gen_random_uuid())',
 '42501','OUTBOUND_RECOVERY_UNAVAILABLE');
SELECT pg_temp.completion_deny('SELECT pg_temp.recover_receipt(current_setting(''test.completion_lease'')::uuid,2)',
 '42501','OUTBOUND_RECOVERY_UNAVAILABLE');
SELECT pg_temp.completion_deny('SELECT pg_temp.recover_receipt(current_setting(''test.completion_lease'')::uuid,1,repeat(''2'',64))',
 '42501','OUTBOUND_RECOVERY_UNAVAILABLE');
SELECT pg_temp.completion_deny('SELECT transcript_core_worker_v1.recover_completion_v1(pg_temp.completion_id(1),gen_random_uuid(),1,current_setting(''test.completion_lease'')::uuid,repeat(''1'',64))',
 '42501','OUTBOUND_RECOVERY_UNAVAILABLE');
SELECT pg_temp.completion_deny('SELECT transcript_core_worker_v1.recover_completion_v1(pg_temp.completion_id(99),current_setting(''test.completion_job'')::uuid,1,current_setting(''test.completion_lease'')::uuid,repeat(''1'',64))',
 '42501','OUTBOUND_PRINCIPAL_NOT_ASSIGNED');
RESET SESSION AUTHORIZATION;
DO $unchanged$
BEGIN
 IF (SELECT to_jsonb(j) FROM transcript_core.processing_jobs j WHERE id=current_setting('test.completion_job')::uuid)
 IS DISTINCT FROM current_setting('test.ready_row')::jsonb
 THEN RAISE EXCEPTION 'RECOVERY_MUTATED_READY_ROW'; END IF;
END $unchanged$;
-- Revocation is a denial of receipt recovery too. Roll back only the synthetic
-- mutation so the subsequent legacy-path regression retains its authority.
SAVEPOINT revoke_producer;
UPDATE transcript_core.workspace_memberships SET role='viewer'
 WHERE workspace_id=pg_temp.completion_id(1) AND user_id='00000000-0000-0000-0000-000000001101';
SET LOCAL SESSION AUTHORIZATION transcript_core_moonwell_job_runtime_v1;
SELECT pg_temp.completion_deny('SELECT pg_temp.recover_receipt(current_setting(''test.completion_lease'')::uuid)',
 '42501','OUTBOUND_PRODUCER_NOT_CURRENT');
RESET SESSION AUTHORIZATION;
ROLLBACK TO SAVEPOINT revoke_producer;
SAVEPOINT revoke_assignment;
UPDATE transcript_core.outbound_worker_assignments_v1 SET enabled=false WHERE workspace_id=pg_temp.completion_id(1);
SET LOCAL SESSION AUTHORIZATION transcript_core_moonwell_job_runtime_v1;
SELECT pg_temp.completion_deny('SELECT pg_temp.recover_receipt(current_setting(''test.completion_lease'')::uuid)',
 '42501','OUTBOUND_PRINCIPAL_NOT_ASSIGNED');
RESET SESSION AUTHORIZATION;
ROLLBACK TO SAVEPOINT revoke_assignment;
DO $recovery_acl$
DECLARE r text;
BEGIN
 FOREACH r IN ARRAY ARRAY['anon','authenticated','service_role','transcript_core_private_callback_runtime_v1',
 'transcript_core_private_callback_executor_v1'] LOOP
 IF has_function_privilege(r,'transcript_core_worker_v1.recover_completion_v1(uuid,uuid,integer,uuid,text)','EXECUTE')
 THEN RAISE EXCEPTION 'UNEXPECTED_RECEIPT_RECOVERY_GRANT: %',r; END IF;
 END LOOP;
END $recovery_acl$;
SELECT 'OUTBOUND_COMPLETION_RECOVERY_PASS: pending, committed exact replay, wrong intent denial, revoked access denial, unchanged row, ACLs' AS result;
SELECT pg_temp.completion_deny('SELECT pg_temp.completion_managed(current_setting(''test.completion_lease'')::uuid)',
 '23505','OUTBOUND_FIRST_COMPLETION_ONLY');
-- Legacy non-managed completion still behaves normally, including replay.
SET LOCAL ROLE transcript_core_private_callback_executor_v1;
DO $legacy$
DECLARE r jsonb;
BEGIN
 r:=pg_temp.completion_old(pg_temp.completion_id(6));
 IF r IS DISTINCT FROM pg_temp.completion_old(pg_temp.completion_id(6))
 OR r->>'productionId' IS DISTINCT FROM pg_temp.completion_id(6)::text
 THEN RAISE EXCEPTION 'LEGACY_COMPLETION_CHANGED'; END IF;
END $legacy$;
RESET ROLE;
DO $acl$
DECLARE r text;
BEGIN
 FOREACH r IN ARRAY ARRAY['anon','authenticated','service_role','transcript_core_private_callback_runtime_v1',
 'transcript_core_private_callback_executor_v1','transcript_core_moonwell_job_runtime_v1'] LOOP
 IF has_function_privilege(r,'transcript_core.complete_verified_listening_with_job_internal_v1(uuid,uuid,integer,uuid,text,jsonb,jsonb,jsonb,uuid,integer,uuid)','EXECUTE')
 OR has_function_privilege(r,'transcript_core.fence_outbound_completion_v1(uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,integer,uuid,jsonb)','EXECUTE')
 THEN RAISE EXCEPTION 'UNEXPECTED_MANAGED_COMPLETION_ACCESS: %',r; END IF;
 END LOOP;
END $acl$;
ROLLBACK;
SELECT 'OUTBOUND_ATOMIC_NATIVE_COMPLETION_PASS: legacy bypass denied, stale/mismatch denied, rollback after native writes, exact receipt, legacy replay, ACLs' AS result;
