-- Fictional source-only input check; rollback every fixture mutation.
BEGIN;
ALTER TABLE transcript_core.productions ADD COLUMN IF NOT EXISTS title text;
ALTER TABLE transcript_core.manuscript_documents ADD COLUMN IF NOT EXISTS title text;
ALTER TABLE transcript_core.manuscript_revisions ADD COLUMN IF NOT EXISTS source_format text;
CREATE TABLE IF NOT EXISTS transcript_core.narration_units(
 id uuid PRIMARY KEY,manuscript_revision_id uuid NOT NULL REFERENCES transcript_core.manuscript_revisions(id),
 sequence integer NOT NULL,unit_kind text NOT NULL,text text NOT NULL,
 UNIQUE(manuscript_revision_id,sequence));
INSERT INTO transcript_core.assets(id,workspace_id,provenance_class,storage_bucket,storage_path,content_hash,mime_type,byte_size)
 VALUES('32000000-0000-4000-8000-000000000022','32000000-0000-4000-8000-000000000001','manuscript_source','transcript-core-script-sources',
 '32000000-0000-4000-8000-000000000001/manuscript/'||repeat('9',64)||'.txt',repeat('9',64),'text/plain',5);
INSERT INTO transcript_core.manuscript_documents(id,workspace_id,title) VALUES('32000000-0000-4000-8000-000000000023','32000000-0000-4000-8000-000000000001','Fictional Book');
INSERT INTO transcript_core.manuscript_revisions(id,manuscript_document_id,source_asset_id,content_hash,source_format)
 VALUES('32000000-0000-4000-8000-000000000024','32000000-0000-4000-8000-000000000023','32000000-0000-4000-8000-000000000022','2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824','txt');
INSERT INTO transcript_core.narration_units(id,manuscript_revision_id,sequence,unit_kind,text)
 VALUES('32000000-0000-4000-8000-000000000029','32000000-0000-4000-8000-000000000024',1,'paragraph_group','hello');
INSERT INTO transcript_core.productions(id,workspace_id,title,production_kind) VALUES('32000000-0000-4000-8000-000000000025','32000000-0000-4000-8000-000000000001','Fictional Book','audiobook');
INSERT INTO transcript_core.production_sources(production_id,manuscript_revision_id) VALUES('32000000-0000-4000-8000-000000000025','32000000-0000-4000-8000-000000000024');
SELECT set_config('test.listening_uid','00000000-0000-0000-0000-000000001101',true);
SELECT set_config('test.listening_claims',jsonb_build_object('role','authenticated','is_anonymous',false,
 'sub','00000000-0000-0000-0000-000000001101','session_id','00000000-0000-0000-0000-000000002101',
 'exp',floor(extract(epoch FROM clock_timestamp()+interval '1 hour'))::bigint)::text,true);

CREATE FUNCTION pg_temp.intent_deny(stmt text,expected text,msg text DEFAULT NULL) RETURNS void LANGUAGE plpgsql AS $deny$
BEGIN
 BEGIN
  EXECUTE stmt;
  RAISE EXCEPTION 'UNEXPECTED_INTENT_ACCEPTANCE';
 EXCEPTION WHEN OTHERS THEN
  IF SQLSTATE<>expected OR (msg IS NOT NULL AND SQLERRM<>msg) THEN RAISE; END IF;
 END;
END $deny$;

DO $setup$
DECLARE d jsonb:='{"schema":"transcript_core_outbound_render_input_v1","workspaceId":"32000000-0000-4000-8000-000000000001","productionId":"32000000-0000-4000-8000-000000000025","documentId":"32000000-0000-4000-8000-000000000023","manuscriptRevisionId":"32000000-0000-4000-8000-000000000024","sourceAssetId":"32000000-0000-4000-8000-000000000022","profileId":"32000000-0000-4000-8000-000000000026","profileRuleVersion":"native_private_mp3_v1","publication_approved":false,"input":{"schema":"local_outbound_render_input_v1","title":"Fictional Book","local":{"sourceId":"32000000-0000-4000-8000-000000000027","sourceRevision":"intake-v1","originalFormat":"txt","originalSha256":"9999999999999999999999999999999999999999999999999999999999999999","originalByteSize":5,"extractedSha256":"2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824","extractedByteSize":5,"intakeReceiptSha256":"cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc","planSha256":"dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd","groupingSha256":"eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee","preparationMode":"research-listening-v1","narratorId":"32000000-0000-4000-8000-000000000028","narratorRevision":1,"narratorProfileSha256":"ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff","modelSnapshot":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"},"delivery":{"schema":"transcript_core_private_mp3_delivery_profile_v1","artifactRole":"listening_mp3","mimeType":"audio/mpeg","codec":"libmp3lame","bitrate":"128k","channels":1,"sampleRate":48000,"publication_approved":false},"publication_approved":false}}'::jsonb;
 w uuid:='32000000-0000-4000-8000-000000000001';
 f uuid; r jsonb; actor text;
BEGIN
 f:=(public.transcript_core_private_mp3_profile_self_api_v1(w,false)->>'profileId')::uuid;
 d:=jsonb_set(d,'{profileId}',to_jsonb(f::text));
 r:=transcript_core.persist_outbound_render_intent_v1(w,(d->>'productionId')::uuid,
 (d->>'manuscriptRevisionId')::uuid,(d->>'sourceAssetId')::uuid,f,d);
 PERFORM set_config('test.render_intent_id',r->>'jobId',true);
 PERFORM set_config('test.render_intent_hash',r->>'inputSha256',true);
 PERFORM set_config('test.render_descriptor',d::text,true);
 FOREACH actor IN ARRAY ARRAY['anon','authenticated','service_role','transcript_core_private_callback_runtime_v1',
 'transcript_core_private_callback_executor_v1','transcript_core_moonwell_job_runtime_v1','transcript_core_outbound_job_writer_v1'] LOOP
  IF has_table_privilege(actor,'transcript_core.outbound_render_dispatch_admissions_v1','SELECT')
   OR has_table_privilege(actor,'transcript_core.outbound_render_dispatch_admissions_v1','INSERT')
   OR has_table_privilege(actor,'transcript_core.outbound_render_dispatch_admissions_v1','UPDATE')
   OR has_table_privilege(actor,'transcript_core.outbound_render_dispatch_admissions_v1','DELETE')
   OR (actor<>'transcript_core_outbound_job_writer_v1' AND (
    has_function_privilege(actor,'transcript_core_worker_v1.claim_render_next_v1(uuid)','EXECUTE')
    OR has_function_privilege(actor,'transcript_core_worker_v1.heartbeat_render_v1(uuid,uuid,integer,uuid,text)','EXECUTE')))
   THEN RAISE EXCEPTION 'UNEXPECTED_RENDER_DISPATCH_ACCESS: %',actor; END IF;
 END LOOP;
END $setup$;
-- Test-only grants roll back with all fictional evidence. No issuer exists.
GRANT EXECUTE ON FUNCTION transcript_core_worker_v1.claim_render_next_v1(uuid),
 transcript_core_worker_v1.heartbeat_render_v1(uuid,uuid,integer,uuid,text)
 TO transcript_core_moonwell_job_runtime_v1;
SET LOCAL SESSION AUTHORIZATION transcript_core_moonwell_job_runtime_v1;
DO $empty$
BEGIN
 IF transcript_core_worker_v1.claim_render_next_v1('32000000-0000-4000-8000-000000000001') IS NOT NULL
 THEN RAISE EXCEPTION 'UNADMITTED_RENDER_CLAIM'; END IF;
END $empty$;
RESET SESSION AUTHORIZATION;
SET LOCAL ROLE transcript_core_outbound_job_writer_v1;
SELECT pg_temp.intent_deny(format('SELECT transcript_core.apply_outbound_job_lease_v1(%L,%L,%L,0,NULL)',
 current_setting('test.render_intent_id'),'claim','31000000-0000-4000-8000-000000000009'),'42501','OUTBOUND_RENDER_DISPATCH_NOT_ADMITTED');
RESET ROLE;
SAVEPOINT wrong_admission;
INSERT INTO transcript_core.outbound_render_dispatch_admissions_v1 VALUES(
 current_setting('test.render_intent_id')::uuid,repeat('0',64),repeat('f',64),repeat('1',64),
 clock_timestamp()+interval '1 hour',NULL);
SET LOCAL SESSION AUTHORIZATION transcript_core_moonwell_job_runtime_v1;
DO $wrong$
BEGIN
 IF transcript_core_worker_v1.claim_render_next_v1('32000000-0000-4000-8000-000000000001') IS NOT NULL
 THEN RAISE EXCEPTION 'WRONG_INPUT_ADMISSION_ACCEPTED'; END IF;
END $wrong$;
RESET SESSION AUTHORIZATION;
ROLLBACK TO SAVEPOINT wrong_admission;
SAVEPOINT expired_admission;
INSERT INTO transcript_core.outbound_render_dispatch_admissions_v1 VALUES(
 current_setting('test.render_intent_id')::uuid,current_setting('test.render_intent_hash'),repeat('f',64),repeat('1',64),
 clock_timestamp()+interval '60 seconds',NULL);
SET LOCAL SESSION AUTHORIZATION transcript_core_moonwell_job_runtime_v1;
DO $expired$
BEGIN
 IF transcript_core_worker_v1.claim_render_next_v1('32000000-0000-4000-8000-000000000001') IS NOT NULL
 THEN RAISE EXCEPTION 'SHORT_ADMISSION_ACCEPTED'; END IF;
END $expired$;
RESET SESSION AUTHORIZATION;
ROLLBACK TO SAVEPOINT expired_admission;
-- Fictional positive admission; no real voice or source authorization implied.
INSERT INTO transcript_core.outbound_render_dispatch_admissions_v1 VALUES(
 current_setting('test.render_intent_id')::uuid,current_setting('test.render_intent_hash'),repeat('f',64),repeat('1',64),
 clock_timestamp()+interval '1 hour',NULL);
SET LOCAL SESSION AUTHORIZATION transcript_core_moonwell_job_runtime_v1;
DO $claim$
DECLARE c jsonb; h jsonb; w uuid:='32000000-0000-4000-8000-000000000001';
BEGIN
 IF transcript_core_worker_v1.claim_next_v1(w) IS NOT NULL THEN RAISE EXCEPTION 'LEGACY_CLAIM_CROSSOVER'; END IF;
 c:=transcript_core_worker_v1.claim_render_next_v1(w);
 IF c IS NULL OR c->>'jobId' IS DISTINCT FROM current_setting('test.render_intent_id')
 OR c->>'inputSha256' IS DISTINCT FROM current_setting('test.render_intent_hash')
 OR c->'inputDescriptor' IS DISTINCT FROM current_setting('test.render_descriptor')::jsonb
 OR c->>'contractVersion' IS DISTINCT FROM 'transcript_core_outbound_render_claim_v1'
 OR c->'dispatch_approved' IS DISTINCT FROM 'true'::jsonb OR c->'publication_approved' IS DISTINCT FROM 'false'::jsonb
 OR c->>'status' IS DISTINCT FROM 'processing' OR c->'attempt' IS DISTINCT FROM '1'::jsonb
 OR c->'retryAt' IS DISTINCT FROM 'null'::jsonb OR c->'reason' IS DISTINCT FROM 'null'::jsonb
 OR c->>'leaseId' IS NULL OR c->>'leaseExpiresAt' IS NULL OR c ? 'exportId'
 OR (SELECT count(*) FROM jsonb_object_keys(c))<>17
 THEN RAISE EXCEPTION 'RENDER_CLAIM_CONTRACT_MISMATCH'; END IF;
 IF transcript_core_worker_v1.claim_render_next_v1(w) IS NOT NULL THEN RAISE EXCEPTION 'DUPLICATE_RENDER_CLAIM'; END IF;
 h:=transcript_core_worker_v1.heartbeat_render_v1(w,(c->>'jobId')::uuid,1,(c->>'leaseId')::uuid,c->>'inputSha256');
 IF h - 'leaseExpiresAt' - 'contractVersion' IS DISTINCT FROM c - 'leaseExpiresAt' - 'contractVersion' - 'inputDescriptor'
 OR h->>'contractVersion' IS DISTINCT FROM 'transcript_core_outbound_render_lease_v1'
 THEN RAISE EXCEPTION 'RENDER_HEARTBEAT_CONTRACT_MISMATCH'; END IF;
 PERFORM set_config('test.render_lease',c->>'leaseId',true);
END $claim$;
SELECT pg_temp.intent_deny(format('SELECT transcript_core_worker_v1.heartbeat_v1(%L,%L,1,%L)',
 '32000000-0000-4000-8000-000000000001',current_setting('test.render_intent_id'),current_setting('test.render_lease')),
 '42501','OUTBOUND_JOB_UNAVAILABLE');
SELECT pg_temp.intent_deny(format('SELECT transcript_core_worker_v1.report_failure_v1(%L,%L,1,%L,true)',
 '32000000-0000-4000-8000-000000000001',current_setting('test.render_intent_id'),current_setting('test.render_lease')),
 '42501','OUTBOUND_JOB_UNAVAILABLE');
SELECT pg_temp.intent_deny(format('SELECT transcript_core_worker_v1.heartbeat_render_v1(%L,%L,1,%L,%L)',
 '32000000-0000-4000-8000-000000000001',current_setting('test.render_intent_id'),current_setting('test.render_lease'),repeat('0',64)),
 '42501','OUTBOUND_JOB_UNAVAILABLE');
RESET SESSION AUTHORIZATION;
SAVEPOINT changed_source;
UPDATE transcript_core.narration_units SET text='changed' WHERE id='32000000-0000-4000-8000-000000000029';
SET LOCAL SESSION AUTHORIZATION transcript_core_moonwell_job_runtime_v1;
SELECT pg_temp.intent_deny(format('SELECT transcript_core_worker_v1.heartbeat_render_v1(%L,%L,1,%L,%L)',
 '32000000-0000-4000-8000-000000000001',current_setting('test.render_intent_id'),current_setting('test.render_lease'),current_setting('test.render_intent_hash')),
 '42501','OUTBOUND_RENDER_SOURCE_CHANGED');
RESET SESSION AUTHORIZATION;
ROLLBACK TO SAVEPOINT changed_source;
UPDATE transcript_core.outbound_render_dispatch_admissions_v1 SET revoked_at=clock_timestamp()
 WHERE job_id=current_setting('test.render_intent_id')::uuid;
SET LOCAL SESSION AUTHORIZATION transcript_core_moonwell_job_runtime_v1;
SELECT pg_temp.intent_deny(format('SELECT transcript_core_worker_v1.heartbeat_render_v1(%L,%L,1,%L,%L)',
 '32000000-0000-4000-8000-000000000001',current_setting('test.render_intent_id'),current_setting('test.render_lease'),current_setting('test.render_intent_hash')),
 '42501','OUTBOUND_RENDER_DISPATCH_NOT_ADMITTED');
RESET SESSION AUTHORIZATION;
SELECT pg_temp.intent_deny(format('UPDATE transcript_core.outbound_render_dispatch_admissions_v1 SET revoked_at=NULL WHERE job_id=%L',
 current_setting('test.render_intent_id')),'42501','RENDER_ADMISSION_IMMUTABLE');
SELECT pg_temp.intent_deny(format('DELETE FROM transcript_core.outbound_render_dispatch_admissions_v1 WHERE job_id=%L',
 current_setting('test.render_intent_id')),'42501','RENDER_ADMISSION_RETENTION_REQUIRED');
SET LOCAL ROLE transcript_core_outbound_job_writer_v1;
SELECT transcript_core.apply_outbound_job_lease_v1(current_setting('test.render_intent_id')::uuid,'cancel',NULL,1,NULL);
RESET ROLE;
DO $end$
BEGIN
 IF NOT EXISTS(SELECT 1 FROM transcript_core.processing_jobs WHERE id=current_setting('test.render_intent_id')::uuid
 AND status='failed_terminal' AND error_code='OWNER_CANCELLED' AND outbound_input_sha256 IS NULL
 AND outbound_render_input_sha256=current_setting('test.render_intent_hash') AND outbound_lease_id IS NULL)
 THEN RAISE EXCEPTION 'REVOKED_RENDER_CANCEL_MISMATCH'; END IF;
END $end$;
ROLLBACK;
SELECT 'OUTBOUND_RENDER_ACQUISITION_PASS: no admission/no runtime grant, exact versioned claim/heartbeat, source mutation/revocation denial, legacy isolation, cancellation' AS result;
