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

-- Fictional Storage metadata only, not actual stored media.
INSERT INTO storage.buckets(id,public) VALUES('transcript-core-script-sources',false),('transcript-core-generated-renders',false)
 ON CONFLICT(id) DO NOTHING;
INSERT INTO storage.objects(id,bucket_id,name,version,metadata) VALUES
 ('32000000-0000-4000-8000-000000000031','transcript-core-script-sources',
 '32000000-0000-4000-8000-000000000001/manuscript/'||repeat('9',64)||'.txt','original-v1','{"size":5,"mimetype":"text/plain"}'),
 ('32000000-0000-4000-8000-000000000032','transcript-core-generated-renders',
 '32000000-0000-4000-8000-000000000001/32000000-0000-4000-8000-000000000025/listening/'||repeat('a',64)||'.wav','master-v1','{"size":100,"mimetype":"audio/wav"}'),
 ('32000000-0000-4000-8000-000000000033','transcript-core-generated-renders',
 '32000000-0000-4000-8000-000000000001/32000000-0000-4000-8000-000000000025/listening/'||repeat('b',64)||'.mp3','mp3-v1','{"size":50,"mimetype":"audio/mpeg"}');
CREATE FUNCTION pg_temp.render_evidence() RETURNS jsonb LANGUAGE sql AS $ev$
 SELECT jsonb_build_object('original_object_id','32000000-0000-4000-8000-000000000031','original_object_version','original-v1',
 'original_sha256',repeat('9',64),'original_byte_size',5,
 'extracted_sha256',current_setting('test.render_descriptor')::jsonb#>>'{input,local,extractedSha256}',
 'intake_receipt_sha256',repeat('c',64),'master_object_id','32000000-0000-4000-8000-000000000032',
 'master_object_version','master-v1','master_sha256',repeat('a',64),'master_byte_size',100,
 'mp3_object_id','32000000-0000-4000-8000-000000000033','mp3_object_version','mp3-v1','mp3_sha256',repeat('b',64),
 'mp3_byte_size',50,'export_receipt_sha256',repeat('2',64),'export_id',repeat('3',64),'publication_approved',false)
$ev$;
CREATE FUNCTION pg_temp.render_proposal() RETURNS jsonb LANGUAGE sql AS $proposal$
 SELECT jsonb_build_object('contractVersion','transcript_core_outbound_output_proposal_v1',
 'jobId',current_setting('test.render_intent_id'),'inputSha256',current_setting('test.render_intent_hash'),
 'workspaceId',d->>'workspaceId','productionId',d->>'productionId','manuscriptRevisionId',d->>'manuscriptRevisionId',
 'sourceAssetId',d->>'sourceAssetId','profileId',d->>'profileId','exportId',repeat('3',64),
 'exportReceiptSha256',repeat('2',64),'masterSha256',repeat('a',64),'artifactSha256',repeat('b',64),
 'planSha256',d#>>'{input,local,planSha256}','groupingSha256',d#>>'{input,local,groupingSha256}',
 'timelineSha256',repeat('4',64),'artifactByteSize',50,'dispatch_approved',false,'publication_approved',false)
 FROM (SELECT current_setting('test.render_descriptor')::jsonb d) x
$proposal$;
CREATE FUNCTION pg_temp.render_complete(p_lease uuid,p_patch jsonb DEFAULT '{}',p_ev jsonb DEFAULT '{}',p_attempt integer DEFAULT 1,p_job uuid DEFAULT current_setting('test.render_intent_id')::uuid)
 RETURNS jsonb LANGUAGE sql AS $finish$
 SELECT transcript_core_callback_v1.private_complete_outbound_listening_v1(
 (d->>'productionId')::uuid,(d->>'manuscriptRevisionId')::uuid,1,(d->>'profileId')::uuid,
 'native_private_mp3_v1',d#>'{input,delivery}',
 jsonb_build_object('grouping_sha256',d#>>'{input,local,groupingSha256}','audio_sha256',repeat('a',64),'paused_revision',repeat('5',64),'release_approved',false),
 pg_temp.render_evidence()||p_ev,p_job,p_attempt,p_lease,
 pg_temp.render_proposal()||p_patch)
 FROM (SELECT current_setting('test.render_descriptor')::jsonb d) x
$finish$;

-- Test-only permissions; rolled back with all fictional rows.
DO $acl$
DECLARE a text;
BEGIN
 FOREACH a IN ARRAY ARRAY['anon','authenticated','service_role','transcript_core_private_callback_runtime_v1',
 'transcript_core_private_callback_executor_v1','transcript_core_moonwell_job_runtime_v1'] LOOP
 IF has_function_privilege(a,'transcript_core_worker_v1.report_render_failure_v1(uuid,uuid,integer,uuid,text,boolean)','EXECUTE')
 OR has_function_privilege(a,'transcript_core_worker_v1.recover_render_completion_v1(uuid,uuid,integer,uuid,text,text)','EXECUTE')
 THEN RAISE EXCEPTION 'UNEXPECTED_RENDER_RECOVERY_ACCESS: %',a; END IF;
 END LOOP;
END $acl$;
GRANT EXECUTE ON FUNCTION transcript_core_worker_v1.report_render_failure_v1(uuid,uuid,integer,uuid,text,boolean),
 transcript_core_worker_v1.recover_render_completion_v1(uuid,uuid,integer,uuid,text,text)
 TO transcript_core_moonwell_job_runtime_v1;
SELECT set_config('test.output_sha',encode(sha256(convert_to(transcript_core.canonical_outbound_input_ascii_v1(pg_temp.render_proposal()),'UTF8')),'hex'),true);
CREATE FUNCTION pg_temp.render_recover(p_lease uuid,p_output text DEFAULT NULL,p_attempt integer DEFAULT 1)
 RETURNS jsonb LANGUAGE sql AS $recover$
 SELECT transcript_core_worker_v1.recover_render_completion_v1('32000000-0000-4000-8000-000000000001',
 current_setting('test.render_intent_id')::uuid,p_attempt,p_lease,current_setting('test.render_intent_hash'),p_output)
$recover$;
CREATE FUNCTION pg_temp.render_fail(p_retry boolean,p_lease uuid DEFAULT current_setting('test.render_lease')::uuid)
 RETURNS jsonb LANGUAGE sql AS $fail$
 SELECT transcript_core_worker_v1.report_render_failure_v1('32000000-0000-4000-8000-000000000001',
 current_setting('test.render_intent_id')::uuid,1,p_lease,current_setting('test.render_intent_hash'),p_retry)
$fail$;
SELECT set_config('test.pending_row',(SELECT to_jsonb(j)::text FROM transcript_core.processing_jobs j
 WHERE id=current_setting('test.render_intent_id')::uuid),true);
SET LOCAL SESSION AUTHORIZATION transcript_core_moonwell_job_runtime_v1;
DO $pending$
DECLARE r jsonb;
BEGIN
 r:=pg_temp.render_recover(current_setting('test.render_lease')::uuid);
 IF r->>'state' IS DISTINCT FROM 'not_committed' OR r->'outputSha256' IS DISTINCT FROM 'null'::jsonb
 OR r->'outputProposal' IS DISTINCT FROM 'null'::jsonb OR r->'completionReceipt' IS DISTINCT FROM 'null'::jsonb
 OR r->'dispatch_approved' IS DISTINCT FROM 'false'::jsonb OR r->'publication_approved' IS DISTINCT FROM 'false'::jsonb
 OR r IS DISTINCT FROM pg_temp.render_recover(current_setting('test.render_lease')::uuid,current_setting('test.output_sha'))
 THEN RAISE EXCEPTION 'PENDING_RENDER_RECOVERY_MISMATCH'; END IF;
END $pending$;
SELECT pg_temp.intent_deny('SELECT pg_temp.render_recover(gen_random_uuid())','42501','OUTBOUND_RENDER_RECOVERY_UNAVAILABLE');
SELECT pg_temp.intent_deny('SELECT pg_temp.render_recover(current_setting(''test.render_lease'')::uuid,NULL,2)','42501','OUTBOUND_RENDER_RECOVERY_UNAVAILABLE');
SELECT pg_temp.intent_deny('SELECT pg_temp.render_fail(true,gen_random_uuid())','22023','OUTBOUND_LEASE_DENIED');
RESET SESSION AUTHORIZATION;
DO $pending_unchanged$
BEGIN
 IF (SELECT to_jsonb(j) FROM transcript_core.processing_jobs j WHERE id=current_setting('test.render_intent_id')::uuid)
 IS DISTINCT FROM current_setting('test.pending_row')::jsonb THEN RAISE EXCEPTION 'PENDING_RECOVERY_MUTATED_ROW'; END IF;
END $pending_unchanged$;
-- B4c-3b-4b: rollback-only hold, exact recovery and existing job exclusion.
DO $review_acl$
DECLARE a text;
BEGIN
 FOREACH a IN ARRAY ARRAY['anon','authenticated','service_role','transcript_core_private_callback_runtime_v1',
 'transcript_core_private_callback_executor_v1','transcript_core_moonwell_job_runtime_v1'] LOOP
 IF has_function_privilege(a,'transcript_core_worker_v1.hold_render_review_v1(uuid,uuid,integer,uuid,text,text)','EXECUTE')
 OR has_function_privilege(a,'transcript_core_worker_v1.recover_render_review_v1(uuid,uuid,integer,uuid,text,text)','EXECUTE')
 THEN RAISE EXCEPTION 'UNEXPECTED_RENDER_REVIEW_ACCESS: %',a; END IF;
 END LOOP;
END $review_acl$;
GRANT EXECUTE ON FUNCTION transcript_core_worker_v1.hold_render_review_v1(uuid,uuid,integer,uuid,text,text),
 transcript_core_worker_v1.recover_render_review_v1(uuid,uuid,integer,uuid,text,text)
 TO transcript_core_moonwell_job_runtime_v1;
CREATE FUNCTION pg_temp.review_hold(p_lease uuid DEFAULT current_setting('test.render_lease')::uuid,
 p_sha text DEFAULT repeat('7',64),p_attempt integer DEFAULT 1) RETURNS jsonb LANGUAGE sql AS $hold$
 SELECT transcript_core_worker_v1.hold_render_review_v1('32000000-0000-4000-8000-000000000001',
 current_setting('test.render_intent_id')::uuid,p_attempt,p_lease,current_setting('test.render_intent_hash'),p_sha)
$hold$;
CREATE FUNCTION pg_temp.review_recover(p_lease uuid DEFAULT current_setting('test.render_lease')::uuid,
 p_sha text DEFAULT repeat('7',64),p_attempt integer DEFAULT 1) RETURNS jsonb LANGUAGE sql AS $recover$
 SELECT transcript_core_worker_v1.recover_render_review_v1('32000000-0000-4000-8000-000000000001',
 current_setting('test.render_intent_id')::uuid,p_attempt,p_lease,current_setting('test.render_intent_hash'),p_sha)
$recover$;
DO $stage_acl$
DECLARE a text;
BEGIN
 FOREACH a IN ARRAY ARRAY['anon','authenticated','service_role','transcript_core_private_callback_runtime_v1',
 'transcript_core_private_callback_executor_v1','transcript_core_moonwell_job_runtime_v1'] LOOP
 IF has_function_privilege(a,'transcript_core_worker_v1.read_render_stage_v1(uuid,uuid,integer,uuid,text)','EXECUTE')
 THEN RAISE EXCEPTION 'UNEXPECTED_STAGE_ACCESS: %',a; END IF;
 END LOOP;
END $stage_acl$;
GRANT EXECUTE ON FUNCTION transcript_core_worker_v1.read_render_stage_v1(uuid,uuid,integer,uuid,text)
 TO transcript_core_moonwell_job_runtime_v1;
CREATE FUNCTION pg_temp.read_render_stage(p_lease uuid DEFAULT current_setting('test.render_lease')::uuid)
 RETURNS jsonb LANGUAGE sql AS $stage$
 SELECT transcript_core_worker_v1.read_render_stage_v1('32000000-0000-4000-8000-000000000001',
 current_setting('test.render_intent_id')::uuid,1,p_lease,current_setting('test.render_intent_hash'))
$stage$;
SET LOCAL SESSION AUTHORIZATION transcript_core_moonwell_job_runtime_v1;
DO $initial_stage$
DECLARE s jsonb;
BEGIN
 s:=pg_temp.read_render_stage();
 IF s->>'stage' IS DISTINCT FROM 'grouped_render' OR s->'selection' IS DISTINCT FROM 'null'::jsonb
 OR s->'reviewAttempt' IS DISTINCT FROM 'null'::jsonb OR s->'reviewEvidenceSha256' IS DISTINCT FROM 'null'::jsonb
 OR s->'attempt' IS DISTINCT FROM '1'::jsonb OR s->>'leaseId' IS DISTINCT FROM current_setting('test.render_lease')
 OR s->>'inputSha256' IS DISTINCT FROM current_setting('test.render_intent_hash')
 OR s->'dispatch_approved' IS DISTINCT FROM 'false'::jsonb OR s->'publication_approved' IS DISTINCT FROM 'false'::jsonb
 THEN RAISE EXCEPTION 'INITIAL_RENDER_STAGE_MISMATCH'; END IF;
END $initial_stage$;
SELECT pg_temp.intent_deny('SELECT pg_temp.read_render_stage(gen_random_uuid())','42501','OUTBOUND_RENDER_STAGE_UNAVAILABLE');
RESET SESSION AUTHORIZATION;
DO $stage_unchanged$
BEGIN
 IF (SELECT to_jsonb(j) FROM transcript_core.processing_jobs j WHERE id=current_setting('test.render_intent_id')::uuid)
 IS DISTINCT FROM current_setting('test.pending_row')::jsonb THEN RAISE EXCEPTION 'STAGE_READ_MUTATED_ROW'; END IF;
END $stage_unchanged$;
SAVEPOINT review_hold;
SET LOCAL SESSION AUTHORIZATION transcript_core_moonwell_job_runtime_v1;
DO $wait$
DECLARE r jsonb; h jsonb;
BEGIN
 r:=pg_temp.review_recover();
 IF r->>'state' IS DISTINCT FROM 'not_committed' OR r->'receipt' IS DISTINCT FROM 'null'::jsonb
 THEN RAISE EXCEPTION 'REVIEW_PENDING_RECOVERY_MISMATCH'; END IF;
END $wait$;
SELECT pg_temp.intent_deny('SELECT pg_temp.review_hold(gen_random_uuid())','22023','OUTBOUND_LEASE_DENIED');
SELECT pg_temp.intent_deny('SELECT pg_temp.review_hold(p_attempt=>2)','42501','OUTBOUND_REVIEW_UNAVAILABLE');
SELECT pg_temp.intent_deny('SELECT pg_temp.review_hold(p_sha=>''invalid'')','22023','EXACT_RENDER_REVIEW_REQUIRED');
DO $hold$
DECLARE h jsonb; r jsonb;
BEGIN
 h:=pg_temp.review_hold();
 IF h->>'status' IS DISTINCT FROM 'awaiting_review' OR h->'attempt' IS DISTINCT FROM '1'::jsonb
 OR h->>'reviewEvidenceSha256' IS DISTINCT FROM repeat('7',64)
 OR h->'leaseId' IS DISTINCT FROM 'null'::jsonb OR h->'leaseExpiresAt' IS DISTINCT FROM 'null'::jsonb
 OR h->'retryAt' IS DISTINCT FROM 'null'::jsonb OR h->'reason' IS DISTINCT FROM 'null'::jsonb
 OR h->'dispatch_approved' IS DISTINCT FROM 'false'::jsonb OR h->'publication_approved' IS DISTINCT FROM 'false'::jsonb
 THEN RAISE EXCEPTION 'REVIEW_HOLD_RECEIPT_MISMATCH'; END IF;
 r:=pg_temp.review_recover();
 IF r->>'state' IS DISTINCT FROM 'committed' OR r->'receipt' IS DISTINCT FROM h
 OR r->>'currentStatus' IS DISTINCT FROM 'awaiting_review' THEN RAISE EXCEPTION 'REVIEW_RECOVERY_MISMATCH'; END IF;
 IF transcript_core_worker_v1.claim_render_next_v1('32000000-0000-4000-8000-000000000001') IS NOT NULL
 OR transcript_core_worker_v1.claim_next_v1('32000000-0000-4000-8000-000000000001') IS NOT NULL
 OR transcript_core_worker_v1.reap_next_exhausted_v1('32000000-0000-4000-8000-000000000001') IS NOT NULL
 THEN RAISE EXCEPTION 'WAITING_JOB_ACQUIRED_OR_REAPED'; END IF;
END $hold$;
SELECT pg_temp.intent_deny('SELECT pg_temp.read_render_stage()','42501','OUTBOUND_RENDER_STAGE_UNAVAILABLE');
SELECT pg_temp.intent_deny('SELECT pg_temp.review_hold()','42501','OUTBOUND_REVIEW_UNAVAILABLE');
SELECT pg_temp.intent_deny('SELECT pg_temp.review_recover(gen_random_uuid())','42501','OUTBOUND_REVIEW_UNAVAILABLE');
SELECT pg_temp.intent_deny('SELECT pg_temp.review_recover(p_sha=>repeat(''8'',64))','42501','OUTBOUND_REVIEW_UNAVAILABLE');
SELECT pg_temp.intent_deny('SELECT pg_temp.render_fail(true)','22023','OUTBOUND_LEASE_DENIED');
SELECT pg_temp.intent_deny('SELECT pg_temp.render_recover(current_setting(''test.render_lease'')::uuid)','42501','OUTBOUND_RENDER_RECOVERY_UNAVAILABLE');
RESET SESSION AUTHORIZATION;
DO $held_row$
BEGIN
 IF NOT EXISTS(SELECT 1 FROM transcript_core.processing_jobs WHERE id=current_setting('test.render_intent_id')::uuid
 AND status='partially_processed' AND attempt=1 AND outbound_review_attempt=1
 AND outbound_lease_id IS NULL AND outbound_lease_expires_at IS NULL AND outbound_retry_at IS NULL AND error_code IS NULL
 AND outbound_review_evidence_sha256=repeat('7',64)
 AND outbound_review_lease_sha256=encode(sha256(convert_to(current_setting('test.render_lease'),'UTF8')),'hex')
 AND outbound_render_output_proposal IS NULL AND outbound_completion_receipt IS NULL)
 THEN RAISE EXCEPTION 'REVIEW_ROW_MISMATCH'; END IF;
END $held_row$;
SELECT pg_temp.intent_deny('SELECT pg_temp.render_complete(current_setting(''test.render_lease'')::uuid)','22023','OUTBOUND_LEASE_DENIED');
SET LOCAL ROLE transcript_core_outbound_job_writer_v1;
SELECT pg_temp.intent_deny(format('UPDATE transcript_core.processing_jobs SET outbound_review_evidence_sha256=repeat(''8'',64) WHERE id=%L',
 current_setting('test.render_intent_id')),'42501','OUTBOUND_REVIEW_CHECKPOINT_IMMUTABLE');
SELECT pg_temp.intent_deny(format('SELECT transcript_core.apply_outbound_job_lease_v1(%L,%L,%L,1,NULL)',
 current_setting('test.render_intent_id'),'resume_review','31000000-0000-4000-8000-000000000009'),'22023','OUTBOUND_OPERATION_UNSUPPORTED');
SELECT transcript_core.apply_outbound_job_lease_v1(current_setting('test.render_intent_id')::uuid,'cancel',NULL,1,NULL);
RESET ROLE;
SET LOCAL SESSION AUTHORIZATION transcript_core_moonwell_job_runtime_v1;
DO $cancelled$
DECLARE r jsonb;
BEGIN
 r:=pg_temp.review_recover();
 IF r->>'state' IS DISTINCT FROM 'committed' OR r->>'currentStatus' IS DISTINCT FROM 'cancelled'
 OR r#>>'{receipt,status}' IS DISTINCT FROM 'awaiting_review' THEN RAISE EXCEPTION 'REVIEW_CANCEL_RECOVERY_MISMATCH'; END IF;
END $cancelled$;
RESET SESSION AUTHORIZATION;
ROLLBACK TO SAVEPOINT review_hold;
SELECT 'OUTBOUND_RENDER_REVIEW_HOLD_PASS: same row, exact recovery, no claim/reap, immutable checkpoint, cancellation, ACLs' AS result;
SAVEPOINT retry_failure;
SET LOCAL SESSION AUTHORIZATION transcript_core_moonwell_job_runtime_v1;
DO $retry$
DECLARE r jsonb;
BEGIN
 r:=pg_temp.render_fail(true);
 IF r->>'status' IS DISTINCT FROM 'failed_retryable' OR r->>'reason' IS DISTINCT FROM 'RETRY_PENDING'
 OR r->'leaseId' IS DISTINCT FROM 'null'::jsonb OR r->>'retryAt' IS NULL
 OR r->>'inputSha256' IS DISTINCT FROM current_setting('test.render_intent_hash')
 OR r->'dispatch_approved' IS DISTINCT FROM 'false'::jsonb
 THEN RAISE EXCEPTION 'RENDER_RETRY_MISMATCH'; END IF;
END $retry$;
SELECT pg_temp.intent_deny('SELECT pg_temp.render_recover(current_setting(''test.render_lease'')::uuid)','42501','OUTBOUND_RENDER_RECOVERY_UNAVAILABLE');
RESET SESSION AUTHORIZATION;
ROLLBACK TO SAVEPOINT retry_failure;
SAVEPOINT terminal_failure;
UPDATE transcript_core.outbound_render_dispatch_admissions_v1 SET revoked_at=clock_timestamp()
 WHERE job_id=current_setting('test.render_intent_id')::uuid;
SET LOCAL SESSION AUTHORIZATION transcript_core_moonwell_job_runtime_v1;
SELECT pg_temp.intent_deny('SELECT pg_temp.render_recover(current_setting(''test.render_lease'')::uuid)','42501','OUTBOUND_RENDER_DISPATCH_NOT_ADMITTED');
DO $terminal$
DECLARE r jsonb;
BEGIN
 r:=pg_temp.render_fail(false);
 IF r->>'status' IS DISTINCT FROM 'failed_terminal' OR r->>'reason' IS DISTINCT FROM 'TERMINAL_FAILURE'
 OR r->'leaseId' IS DISTINCT FROM 'null'::jsonb OR r->'retryAt' IS DISTINCT FROM 'null'::jsonb
 THEN RAISE EXCEPTION 'RENDER_TERMINAL_FAILURE_MISMATCH'; END IF;
END $terminal$;
RESET SESSION AUTHORIZATION;
ROLLBACK TO SAVEPOINT terminal_failure;
-- Closing the prior render-only bypass; legacy selected-export unchanged.
SELECT pg_temp.intent_deny('SELECT pg_temp.render_complete(current_setting(''test.render_lease'')::uuid)',
 '42501','OUTBOUND_REVIEW_SELECTION_REQUIRED');
DO $review_selection_acl$
DECLARE a text;
BEGIN
 FOREACH a IN ARRAY ARRAY['anon','authenticated','service_role','transcript_core_private_callback_runtime_v1',
 'transcript_core_private_callback_executor_v1','transcript_core_moonwell_job_runtime_v1','transcript_core_outbound_job_writer_v1'] LOOP
 IF has_table_privilege(a,'transcript_core.outbound_render_review_selections_v1','SELECT')
 OR has_table_privilege(a,'transcript_core.outbound_render_review_selections_v1','INSERT')
 OR has_table_privilege(a,'transcript_core.outbound_render_review_selections_v1','UPDATE')
 OR has_table_privilege(a,'transcript_core.outbound_render_review_selections_v1','DELETE')
 THEN RAISE EXCEPTION 'UNEXPECTED_REVIEW_SELECTION_ACCESS: %',a; END IF;
 END LOOP;
END $review_selection_acl$;
SELECT set_config('test.surrendered_review_lease',current_setting('test.render_lease'),true);
SET LOCAL SESSION AUTHORIZATION transcript_core_moonwell_job_runtime_v1;
SELECT pg_temp.review_hold();
RESET SESSION AUTHORIZATION;
-- Only this rollback-only fictional fixture supplies the admission. It
-- represents an independently submitted human selection, not a real signer.
CREATE FUNCTION pg_temp.fixture_review_selection(p_review text,p_expires timestamptz)
 RETURNS void LANGUAGE sql AS $fixture$
 INSERT INTO transcript_core.outbound_render_review_selections_v1
 (job_id,input_sha256,review_evidence_sha256,review_attempt,reviewer_id,reviewer_session_id,reviewer_membership_revision,
 authority_evidence_sha256,table_revision_sha256,paused_revision_sha256,master_sha256,expires_at)
 SELECT j.id,j.outbound_render_input_sha256,p_review,j.outbound_review_attempt,j.outbound_producer_id,
 j.outbound_session_id,j.outbound_producer_membership_revision,repeat('6',64),repeat('4',64),repeat('5',64),repeat('a',64),p_expires
 FROM transcript_core.processing_jobs j WHERE j.id=current_setting('test.render_intent_id')::uuid
$fixture$;
SAVEPOINT wrong_review_selection;
SELECT pg_temp.fixture_review_selection(repeat('0',64),clock_timestamp()+interval '1 hour');
SET LOCAL SESSION AUTHORIZATION transcript_core_moonwell_job_runtime_v1;
DO $wrong$
BEGIN
 IF transcript_core_worker_v1.claim_render_next_v1('32000000-0000-4000-8000-000000000001') IS NOT NULL
 THEN RAISE EXCEPTION 'WRONG_REVIEW_SELECTION_RESUMED'; END IF;
END $wrong$;
RESET SESSION AUTHORIZATION;
ROLLBACK TO SAVEPOINT wrong_review_selection;
SAVEPOINT short_review_selection;
SELECT pg_temp.fixture_review_selection(repeat('7',64),clock_timestamp()+interval '30 seconds');
SET LOCAL SESSION AUTHORIZATION transcript_core_moonwell_job_runtime_v1;
DO $short$
BEGIN
 IF transcript_core_worker_v1.claim_render_next_v1('32000000-0000-4000-8000-000000000001') IS NOT NULL
 THEN RAISE EXCEPTION 'SHORT_REVIEW_SELECTION_RESUMED'; END IF;
END $short$;
RESET SESSION AUTHORIZATION;
ROLLBACK TO SAVEPOINT short_review_selection;
SELECT pg_temp.fixture_review_selection(repeat('7',64),clock_timestamp()+interval '1 hour');
SAVEPOINT revoked_review_selection;
UPDATE transcript_core.outbound_render_review_selections_v1 SET revoked_at=clock_timestamp()
 WHERE job_id=current_setting('test.render_intent_id')::uuid;
SET LOCAL SESSION AUTHORIZATION transcript_core_moonwell_job_runtime_v1;
DO $revoked$
BEGIN
 IF transcript_core_worker_v1.claim_render_next_v1('32000000-0000-4000-8000-000000000001') IS NOT NULL
 THEN RAISE EXCEPTION 'REVOKED_REVIEW_SELECTION_RESUMED'; END IF;
END $revoked$;
RESET SESSION AUTHORIZATION;
ROLLBACK TO SAVEPOINT revoked_review_selection;
SET LOCAL SESSION AUTHORIZATION transcript_core_moonwell_job_runtime_v1;
DO $resume$
DECLARE c jsonb; h jsonb; r jsonb; w uuid:='32000000-0000-4000-8000-000000000001';
BEGIN
 c:=transcript_core_worker_v1.claim_render_next_v1(w);
 IF c IS NULL OR c->>'jobId' IS DISTINCT FROM current_setting('test.render_intent_id')
 OR c->'attempt' IS DISTINCT FROM '1'::jsonb OR c->>'leaseId' IS NULL
 OR c->>'leaseId'=current_setting('test.surrendered_review_lease')
 OR c->'inputDescriptor' IS DISTINCT FROM current_setting('test.render_descriptor')::jsonb
 OR c->>'status' IS DISTINCT FROM 'processing' OR c->'publication_approved' IS DISTINCT FROM 'false'::jsonb
 THEN RAISE EXCEPTION 'REVIEW_RESUMPTION_MISMATCH'; END IF;
 PERFORM set_config('test.render_lease',c->>'leaseId',true);
 h:=transcript_core_worker_v1.heartbeat_render_v1(w,(c->>'jobId')::uuid,1,(c->>'leaseId')::uuid,c->>'inputSha256');
 IF h->>'leaseId' IS DISTINCT FROM c->>'leaseId' THEN RAISE EXCEPTION 'REVIEW_HEARTBEAT_MISMATCH'; END IF;
 r:=pg_temp.review_recover(current_setting('test.surrendered_review_lease')::uuid);
 IF r->>'state' IS DISTINCT FROM 'committed' OR r->>'currentStatus' IS DISTINCT FROM 'processing'
 THEN RAISE EXCEPTION 'HISTORICAL_REVIEW_RECOVERY_MISMATCH'; END IF;
 IF transcript_core_worker_v1.claim_render_next_v1(w) IS NOT NULL THEN RAISE EXCEPTION 'DUPLICATE_REVIEW_RESUME'; END IF;
END $resume$;
SELECT pg_temp.intent_deny('SELECT pg_temp.review_hold()','42501','OUTBOUND_REVIEW_UNAVAILABLE');
SELECT pg_temp.intent_deny('SELECT pg_temp.render_fail(true,current_setting(''test.surrendered_review_lease'')::uuid)','22023','OUTBOUND_LEASE_DENIED');
RESET SESSION AUTHORIZATION;
SELECT pg_temp.intent_deny('SELECT pg_temp.render_complete(current_setting(''test.surrendered_review_lease'')::uuid)','22023','OUTBOUND_LEASE_DENIED');
SELECT pg_temp.intent_deny('SELECT pg_temp.render_complete(current_setting(''test.render_lease'')::uuid,jsonb_build_object(''timelineSha256'',repeat(''0'',64)))',
 '42501','OUTBOUND_REVIEW_SELECTED_OUTPUT_MISMATCH');
SET LOCAL SESSION AUTHORIZATION transcript_core_moonwell_job_runtime_v1;
DO $selected_stage$
DECLARE s jsonb;
BEGIN
 s:=pg_temp.read_render_stage();
 IF s->>'stage' IS DISTINCT FROM 'selected_export'
 OR s->'reviewAttempt' IS DISTINCT FROM '1'::jsonb OR s->>'reviewEvidenceSha256' IS DISTINCT FROM repeat('7',64)
 OR s#>>'{selection,contractVersion}' IS DISTINCT FROM 'transcript_core_selected_master_v1'
 OR s#>>'{selection,tableRevision}' IS DISTINCT FROM repeat('4',64)
 OR s#>>'{selection,pausedRevision}' IS DISTINCT FROM repeat('5',64)
 OR s#>>'{selection,masterSha256}' IS DISTINCT FROM repeat('a',64)
 OR s#>>'{selection,inputSha256}' IS DISTINCT FROM current_setting('test.render_intent_hash')
 OR s#>'{selection,publication_approved}' IS DISTINCT FROM 'false'::jsonb
 OR (SELECT count(*) FROM jsonb_object_keys(s->'selection'))<>12
 THEN RAISE EXCEPTION 'SELECTED_RENDER_STAGE_MISMATCH'; END IF;
END $selected_stage$;
SELECT pg_temp.intent_deny('SELECT pg_temp.read_render_stage(current_setting(''test.surrendered_review_lease'')::uuid)',
 '42501','OUTBOUND_RENDER_STAGE_UNAVAILABLE');
RESET SESSION AUTHORIZATION;
SAVEPOINT selection_revoked_after_resume;
UPDATE transcript_core.outbound_render_review_selections_v1 SET revoked_at=clock_timestamp()
 WHERE job_id=current_setting('test.render_intent_id')::uuid;
SET LOCAL SESSION AUTHORIZATION transcript_core_moonwell_job_runtime_v1;
SELECT pg_temp.intent_deny(format('SELECT transcript_core_worker_v1.heartbeat_render_v1(%L,%L,1,%L,%L)',
 '32000000-0000-4000-8000-000000000001',current_setting('test.render_intent_id'),current_setting('test.render_lease'),
 current_setting('test.render_intent_hash')),'42501','OUTBOUND_REVIEW_SELECTION_NOT_CURRENT');
SELECT pg_temp.intent_deny('SELECT pg_temp.read_render_stage()','42501','OUTBOUND_REVIEW_SELECTION_NOT_CURRENT');
RESET SESSION AUTHORIZATION;
SELECT pg_temp.intent_deny('SELECT pg_temp.render_complete(current_setting(''test.render_lease'')::uuid)',
 '42501','OUTBOUND_REVIEW_SELECTION_NOT_CURRENT');
ROLLBACK TO SAVEPOINT selection_revoked_after_resume;
SELECT 'OUTBOUND_RENDER_REVIEW_RESUME_PASS: exact admitted selection, same attempt, fresh lease, historical hold, no direct completion bypass, revocation, ACLs' AS result;

SELECT pg_temp.intent_deny('SELECT pg_temp.render_complete(gen_random_uuid())','22023','OUTBOUND_LEASE_DENIED');
SELECT pg_temp.intent_deny('SELECT pg_temp.render_complete(current_setting(''test.render_lease'')::uuid,p_attempt=>2)','22023','OUTBOUND_LEASE_DENIED');
SELECT pg_temp.intent_deny('SELECT pg_temp.render_complete(current_setting(''test.render_lease'')::uuid,''{"publication_approved":true}'')','22023','EXACT_RENDER_OUTPUT_REQUIRED');
SELECT pg_temp.intent_deny('SELECT pg_temp.render_complete(current_setting(''test.render_lease'')::uuid,jsonb_build_object(''inputSha256'',repeat(''0'',64)))','42501','OUTBOUND_RENDER_OUTPUT_MISMATCH');
SELECT pg_temp.intent_deny('SELECT pg_temp.render_complete(current_setting(''test.render_lease'')::uuid,jsonb_build_object(''planSha256'',repeat(''0'',64)))','42501','OUTBOUND_RENDER_OUTPUT_MISMATCH');
SELECT pg_temp.intent_deny('SELECT pg_temp.render_complete(current_setting(''test.render_lease'')::uuid,jsonb_build_object(''exportId'',repeat(''0'',64)))','42501','OUTBOUND_RENDER_OUTPUT_MISMATCH');
SELECT pg_temp.intent_deny('SELECT pg_temp.render_complete(current_setting(''test.render_lease'')::uuid,p_ev=>''{"mp3_object_version":"stale"}'')','23514');
SAVEPOINT revoked;
UPDATE transcript_core.outbound_render_dispatch_admissions_v1 SET revoked_at=clock_timestamp()
 WHERE job_id=current_setting('test.render_intent_id')::uuid;
SELECT pg_temp.intent_deny('SELECT pg_temp.render_complete(current_setting(''test.render_lease'')::uuid)','42501','OUTBOUND_RENDER_DISPATCH_NOT_ADMITTED');
ROLLBACK TO SAVEPOINT revoked;
SELECT set_config('test.before_render_assets',(SELECT count(*)::text FROM transcript_core.assets WHERE workspace_id='32000000-0000-4000-8000-000000000001'),true);
CREATE FUNCTION pg_temp.reject_render_ready() RETURNS trigger LANGUAGE plpgsql AS $fail$
BEGIN
 IF NEW.status='ready' AND NEW.outbound_render_input_descriptor IS NOT NULL
 THEN RAISE EXCEPTION 'FIXTURE_RENDER_READY_REJECTED'; END IF;
 RETURN NEW;
END $fail$;
CREATE TRIGGER zz_fixture_render_ready BEFORE UPDATE ON transcript_core.processing_jobs
 FOR EACH ROW EXECUTE FUNCTION pg_temp.reject_render_ready();
SELECT pg_temp.intent_deny('SELECT pg_temp.render_complete(current_setting(''test.render_lease'')::uuid)','P0001','FIXTURE_RENDER_READY_REJECTED');
DO $rollback$
BEGIN
 IF EXISTS(SELECT 1 FROM transcript_core.production_masters WHERE production_id='32000000-0000-4000-8000-000000000025')
 OR (SELECT count(*) FROM transcript_core.assets WHERE workspace_id='32000000-0000-4000-8000-000000000001')<>current_setting('test.before_render_assets')::bigint
 OR NOT EXISTS(SELECT 1 FROM transcript_core.processing_jobs WHERE id=current_setting('test.render_intent_id')::uuid
 AND status='processing' AND outbound_render_output_proposal IS NULL AND outbound_render_output_sha256 IS NULL
 AND outbound_completion_receipt IS NULL AND outbound_lease_id=current_setting('test.render_lease')::uuid)
 THEN RAISE EXCEPTION 'RENDER_NATIVE_WRITES_SURVIVED_FAILED_JOB_UPDATE'; END IF;
END $rollback$;
DROP TRIGGER zz_fixture_render_ready ON transcript_core.processing_jobs;
-- The new fixed wrapper is inaccessible to every existing runtime.
DO $callback_acl$
DECLARE actor text;
BEGIN
 FOREACH actor IN ARRAY ARRAY['anon','authenticated','service_role','transcript_core_private_callback_runtime_v1',
 'transcript_core_private_callback_executor_v1','transcript_core_moonwell_job_runtime_v1','transcript_core_outbound_job_writer_v1'] LOOP
  IF has_function_privilege(actor,'transcript_core_callback_v1.private_complete_outbound_listening_v1(uuid,uuid,integer,uuid,text,jsonb,jsonb,jsonb,uuid,integer,uuid,jsonb)','EXECUTE')
  THEN RAISE EXCEPTION 'UNEXPECTED_MANAGED_CALLBACK_ACCESS: %',actor; END IF;
 END LOOP;
END $callback_acl$;
SELECT pg_temp.intent_deny('SELECT pg_temp.render_complete(current_setting(''test.render_lease'')::uuid,p_job=>NULL)',
 '22023','EXACT_OUTBOUND_COMPLETION_JOB_REQUIRED');
SAVEPOINT fictional_callback_grant;
-- Proof-only privilege, discarded together with all fictional writes.
GRANT EXECUTE ON FUNCTION transcript_core_callback_v1.private_complete_outbound_listening_v1(uuid,uuid,integer,uuid,text,jsonb,jsonb,jsonb,uuid,integer,uuid,jsonb) TO transcript_core_private_callback_executor_v1;
SET LOCAL ROLE transcript_core_private_callback_executor_v1;
SELECT pg_temp.intent_deny('SELECT pg_temp.render_complete(gen_random_uuid())','22023','OUTBOUND_LEASE_DENIED');
SELECT set_config('test.callback_receipt',pg_temp.render_complete(current_setting('test.render_lease')::uuid)::text,true);
RESET ROLE;
DO $callback_result$
BEGIN
 IF NOT EXISTS(SELECT 1 FROM transcript_core.processing_jobs WHERE id=current_setting('test.render_intent_id')::uuid
 AND status='ready' AND outbound_completion_receipt=current_setting('test.callback_receipt')::jsonb
 AND outbound_completion_receipt->'publication_approved'='false'::jsonb)
 THEN RAISE EXCEPTION 'MANAGED_CALLBACK_NOT_ATOMIC'; END IF;
END $callback_result$;
ROLLBACK TO SAVEPOINT fictional_callback_grant;
SELECT 'OUTBOUND_MANAGED_CALLBACK_PASS: existing fixed namespace, exact lease, no default runtime grant, rollback-only executor proof' AS result;
DO $success$
DECLARE r jsonb; j transcript_core.processing_jobs%ROWTYPE; actor text;
BEGIN
 r:=pg_temp.render_complete(current_setting('test.render_lease')::uuid);
 SELECT * INTO STRICT j FROM transcript_core.processing_jobs WHERE id=current_setting('test.render_intent_id')::uuid;
 IF j.status<>'ready' OR j.outbound_input_sha256 IS NOT NULL
 OR j.outbound_render_input_sha256 IS DISTINCT FROM current_setting('test.render_intent_hash')
 OR j.outbound_render_input_descriptor IS DISTINCT FROM current_setting('test.render_descriptor')::jsonb
 OR j.outbound_render_output_proposal IS DISTINCT FROM pg_temp.render_proposal()
 OR j.outbound_render_output_sha256 IS DISTINCT FROM encode(sha256(convert_to(transcript_core.canonical_outbound_input_ascii_v1(pg_temp.render_proposal()),'UTF8')),'hex')
 OR j.outbound_completion_receipt IS DISTINCT FROM r OR j.outbound_lease_id IS NOT NULL
 OR j.outbound_completed_lease_sha256 IS DISTINCT FROM encode(sha256(convert_to(current_setting('test.render_lease'),'UTF8')),'hex')
 OR r->'publication_approved' IS DISTINCT FROM 'false'::jsonb
 OR (SELECT count(*) FROM transcript_core.production_masters WHERE production_id=j.outbound_production_id)<>1
 OR (SELECT count(*) FROM transcript_core.delivery_packages dp JOIN transcript_core.production_masters pm
 ON pm.id=dp.production_master_id WHERE pm.production_id=j.outbound_production_id)<>1
 THEN RAISE EXCEPTION 'RENDER_ATOMIC_COMPLETION_MISMATCH'; END IF;
 FOREACH actor IN ARRAY ARRAY['anon','authenticated','service_role','transcript_core_private_callback_runtime_v1',
 'transcript_core_private_callback_executor_v1','transcript_core_moonwell_job_runtime_v1','transcript_core_outbound_job_writer_v1'] LOOP
  IF has_function_privilege(actor,'transcript_core.complete_verified_listening_with_output_internal_v1(uuid,uuid,integer,uuid,text,jsonb,jsonb,jsonb,uuid,integer,uuid,jsonb)','EXECUTE')
  OR (actor<>'transcript_core_outbound_job_writer_v1' AND has_function_privilege(actor,
 'transcript_core.fence_render_output_v1(uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,integer,uuid,jsonb,jsonb,jsonb,jsonb)','EXECUTE'))
 THEN RAISE EXCEPTION 'UNEXPECTED_RENDER_COMPLETION_ACCESS: %',actor; END IF;
 END LOOP;
END $success$;

SELECT set_config('test.ready_row',(SELECT to_jsonb(j)::text FROM transcript_core.processing_jobs j
 WHERE id=current_setting('test.render_intent_id')::uuid),true);
-- Completed historical receipt remains recoverable after voice admission
-- revocation, but only with exact attempt, lease, input, output and current producer.
UPDATE transcript_core.outbound_render_dispatch_admissions_v1 SET revoked_at=clock_timestamp()
 WHERE job_id=current_setting('test.render_intent_id')::uuid;
SET LOCAL SESSION AUTHORIZATION transcript_core_moonwell_job_runtime_v1;
DO $committed$
DECLARE r jsonb; ready jsonb:=current_setting('test.ready_row')::jsonb;
BEGIN
 r:=pg_temp.render_recover(current_setting('test.render_lease')::uuid,current_setting('test.output_sha'));
 IF r->>'state' IS DISTINCT FROM 'committed' OR r->>'outputSha256' IS DISTINCT FROM current_setting('test.output_sha')
 OR r->'outputProposal' IS DISTINCT FROM ready->'outbound_render_output_proposal'
 OR r->'completionReceipt' IS DISTINCT FROM ready->'outbound_completion_receipt'
 OR r->'dispatch_approved' IS DISTINCT FROM 'false'::jsonb OR r ? 'leaseId'
 OR r IS DISTINCT FROM pg_temp.render_recover(current_setting('test.render_lease')::uuid,current_setting('test.output_sha'))
 THEN RAISE EXCEPTION 'COMMITTED_RENDER_RECOVERY_MISMATCH'; END IF;
END $committed$;
SELECT pg_temp.intent_deny('SELECT pg_temp.render_recover(current_setting(''test.render_lease'')::uuid)','42501','OUTBOUND_RENDER_RECOVERY_UNAVAILABLE');
SELECT pg_temp.intent_deny('SELECT pg_temp.render_recover(current_setting(''test.render_lease'')::uuid,repeat(''0'',64))','42501','OUTBOUND_RENDER_RECOVERY_UNAVAILABLE');
SELECT pg_temp.intent_deny('SELECT pg_temp.render_recover(gen_random_uuid(),current_setting(''test.output_sha''))','42501','OUTBOUND_RENDER_RECOVERY_UNAVAILABLE');
SELECT pg_temp.intent_deny('SELECT pg_temp.render_fail(true)','22023','OUTBOUND_LEASE_DENIED');
RESET SESSION AUTHORIZATION;
SAVEPOINT revoke_producer;
UPDATE transcript_core.workspace_memberships SET role='viewer' WHERE workspace_id='32000000-0000-4000-8000-000000000001'
 AND user_id='00000000-0000-0000-0000-000000001101';
SET LOCAL SESSION AUTHORIZATION transcript_core_moonwell_job_runtime_v1;
SELECT pg_temp.intent_deny('SELECT pg_temp.render_recover(current_setting(''test.render_lease'')::uuid,current_setting(''test.output_sha''))','42501','OUTBOUND_PRODUCER_NOT_CURRENT');
RESET SESSION AUTHORIZATION;
ROLLBACK TO SAVEPOINT revoke_producer;
DO $unchanged$
BEGIN
 IF (SELECT to_jsonb(j) FROM transcript_core.processing_jobs j WHERE id=current_setting('test.render_intent_id')::uuid)
 IS DISTINCT FROM current_setting('test.ready_row')::jsonb THEN RAISE EXCEPTION 'RECOVERY_MUTATED_READY_ROW'; END IF;
END $unchanged$;
ROLLBACK;
SELECT 'OUTBOUND_RENDER_RECOVERY_PASS: pending/committed exact recovery, retry/terminal failure, revoked admission/source authority boundaries, immutable row, ACLs' AS result;

-- Disposable PostgreSQL 17 migration-administrator fidelity test.
-- The ordinary isolated installer is a superuser. Reproduce the real
-- non-superuser creator edge separately, with NOLOGIN fixture roles only.
BEGIN;
CREATE ROLE fixture_outbound_migration_admin NOLOGIN CREATEROLE NOSUPERUSER NOBYPASSRLS;
GRANT CREATE ON DATABASE postgres TO fixture_outbound_migration_admin;
SET LOCAL SESSION AUTHORIZATION fixture_outbound_migration_admin;
CREATE ROLE fixture_outbound_migration_writer NOLOGIN NOINHERIT NOSUPERUSER NOCREATEROLE NOBYPASSRLS;
CREATE SCHEMA fixture_outbound_migration_schema;
CREATE FUNCTION fixture_outbound_migration_schema.fixed() RETURNS integer LANGUAGE sql AS 'SELECT 1';
DO $owner_preflight$
BEGIN
 IF pg_has_role(current_user,'fixture_outbound_migration_writer','SET')
 OR pg_has_role(current_user,'fixture_outbound_migration_writer','USAGE')
 OR NOT EXISTS (SELECT 1 FROM pg_auth_members m JOIN pg_roles r ON r.oid=m.roleid
 JOIN pg_roles u ON u.oid=m.member WHERE r.rolname='fixture_outbound_migration_writer'
 AND u.rolname=current_user AND m.admin_option AND NOT m.inherit_option AND NOT m.set_option)
 THEN RAISE EXCEPTION 'FIXTURE_CREATOR_EDGE_NOT_REPRESENTATIVE'; END IF;
 BEGIN
  EXECUTE 'ALTER FUNCTION fixture_outbound_migration_schema.fixed() OWNER TO fixture_outbound_migration_writer';
  RAISE EXCEPTION 'FIXTURE_UNEXPECTED_OWNER_TRANSFER';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $owner_preflight$;
-- This is a proof of a candidate migration-only correction, not an
-- authorization to add SET/INHERIT/CREATE to a live role or runtime.
GRANT fixture_outbound_migration_writer TO fixture_outbound_migration_admin
 WITH SET TRUE, INHERIT TRUE GRANTED BY fixture_outbound_migration_admin;
DO $create_preflight$
BEGIN
 IF NOT pg_has_role(current_user,'fixture_outbound_migration_writer','SET')
 OR NOT pg_has_role(current_user,'fixture_outbound_migration_writer','USAGE')
 OR has_schema_privilege('fixture_outbound_migration_writer','fixture_outbound_migration_schema','CREATE')
 THEN RAISE EXCEPTION 'FIXTURE_MIGRATION_EDGE_MISMATCH'; END IF;
 BEGIN
  EXECUTE 'ALTER FUNCTION fixture_outbound_migration_schema.fixed() OWNER TO fixture_outbound_migration_writer';
  RAISE EXCEPTION 'FIXTURE_UNEXPECTED_TRANSFER_WITHOUT_SCHEMA_CREATE';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $create_preflight$;
GRANT CREATE ON SCHEMA fixture_outbound_migration_schema TO fixture_outbound_migration_writer;
ALTER FUNCTION fixture_outbound_migration_schema.fixed() OWNER TO fixture_outbound_migration_writer;
CREATE OR REPLACE FUNCTION fixture_outbound_migration_schema.fixed() RETURNS integer LANGUAGE sql AS 'SELECT 2';
REVOKE CREATE ON SCHEMA fixture_outbound_migration_schema FROM fixture_outbound_migration_writer;
REVOKE fixture_outbound_migration_writer FROM fixture_outbound_migration_admin
 GRANTED BY fixture_outbound_migration_admin;
DO $owner_postflight$
BEGIN
 IF pg_has_role(current_user,'fixture_outbound_migration_writer','SET')
 OR pg_has_role(current_user,'fixture_outbound_migration_writer','USAGE')
 OR has_schema_privilege('fixture_outbound_migration_writer','fixture_outbound_migration_schema','CREATE')
 OR (SELECT count(*) FROM pg_auth_members m JOIN pg_roles r ON r.oid=m.roleid WHERE r.rolname='fixture_outbound_migration_writer')<>1
 OR NOT EXISTS(SELECT 1 FROM pg_auth_members m JOIN pg_roles r ON r.oid=m.roleid JOIN pg_roles u ON u.oid=m.member JOIN pg_roles g ON g.oid=m.grantor WHERE r.rolname='fixture_outbound_migration_writer' AND u.rolname=current_user AND g.rolname<>current_user AND m.admin_option AND NOT m.set_option AND NOT m.inherit_option)
 OR (SELECT pg_get_userbyid(proowner) FROM pg_proc
 WHERE oid='fixture_outbound_migration_schema.fixed()'::regprocedure)
 IS DISTINCT FROM 'fixture_outbound_migration_writer'
 OR fixture_outbound_migration_schema.fixed()<>2
 THEN RAISE EXCEPTION 'FIXTURE_MIGRATION_AUTHORITY_NOT_RESTORED'; END IF;
END $owner_postflight$;
RESET SESSION AUTHORIZATION;
ROLLBACK;
SELECT 'OUTBOUND_NONSUPERUSER_INSTALL_PROOF_PASS: default creator SET and target schema CREATE denials; bounded transfer and replacement; privileges restored' AS result;
