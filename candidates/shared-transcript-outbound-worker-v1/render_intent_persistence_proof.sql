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
DO $proof$
DECLARE d jsonb:='{"schema":"transcript_core_outbound_render_input_v1","workspaceId":"32000000-0000-4000-8000-000000000001","productionId":"32000000-0000-4000-8000-000000000025","documentId":"32000000-0000-4000-8000-000000000023","manuscriptRevisionId":"32000000-0000-4000-8000-000000000024","sourceAssetId":"32000000-0000-4000-8000-000000000022","profileId":"32000000-0000-4000-8000-000000000026","profileRuleVersion":"native_private_mp3_v1","publication_approved":false,"input":{"schema":"local_outbound_render_input_v1","title":"Fictional Book","local":{"sourceId":"32000000-0000-4000-8000-000000000027","sourceRevision":"intake-v1","originalFormat":"txt","originalSha256":"9999999999999999999999999999999999999999999999999999999999999999","originalByteSize":5,"extractedSha256":"2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824","extractedByteSize":5,"intakeReceiptSha256":"cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc","planSha256":"dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd","groupingSha256":"eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee","preparationMode":"research-listening-v1","narratorId":"32000000-0000-4000-8000-000000000028","narratorRevision":1,"narratorProfileSha256":"ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff","modelSnapshot":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"},"delivery":{"schema":"transcript_core_private_mp3_delivery_profile_v1","artifactRole":"listening_mp3","mimeType":"audio/mpeg","codec":"libmp3lame","bitrate":"128k","channels":1,"sampleRate":48000,"publication_approved":false},"publication_approved":false}}'::jsonb;
 w uuid:='32000000-0000-4000-8000-000000000001';
 p uuid:='32000000-0000-4000-8000-000000000025';
 rev uuid:='32000000-0000-4000-8000-000000000024';
 a uuid:='32000000-0000-4000-8000-000000000022';
 f uuid; r jsonb; j uuid; n bigint; actor text; h text; row_before jsonb;
BEGIN
 f:=(public.transcript_core_private_mp3_profile_self_api_v1(w,false)->>'profileId')::uuid;
 d:=jsonb_set(d,'{profileId}',to_jsonb(f::text));
 SELECT count(*) INTO n FROM transcript_core.processing_jobs;
 r:=transcript_core.persist_outbound_render_intent_v1(w,p,rev,a,f,d);
 j:=(r->>'jobId')::uuid; h:=r->>'inputSha256';
 IF r IS DISTINCT FROM transcript_core.persist_outbound_render_intent_v1(w,p,rev,a,f,d)
 OR r->>'contractVersion' IS DISTINCT FROM 'transcript_core_outbound_render_intent_v1'
 OR r->'dispatch_approved' IS DISTINCT FROM 'false'::jsonb
 OR r->'publication_approved' IS DISTINCT FROM 'false'::jsonb
 OR r ? 'exportId' OR r ? 'leaseId'
 OR h IS DISTINCT FROM encode(sha256(convert_to(transcript_core.canonical_outbound_input_ascii_v1(d),'UTF8')),'hex')
 OR NOT EXISTS(SELECT 1 FROM transcript_core.processing_jobs WHERE id=j
 AND status='queued' AND attempt=0 AND outbound_input_sha256 IS NULL
 AND outbound_render_input_sha256=h AND outbound_render_input_descriptor=d
 AND outbound_lease_id IS NULL AND outbound_completion_receipt IS NULL)
 THEN RAISE EXCEPTION 'PERSISTED_RENDER_INTENT_MISMATCH'; END IF;
 SELECT to_jsonb(q) INTO row_before FROM transcript_core.processing_jobs q WHERE id=j;
 PERFORM pg_temp.intent_deny(format('SELECT transcript_core.persist_outbound_render_intent_v1(%L,%L,%L,%L,%L,%L::jsonb)',
 w,p,rev,a,f,jsonb_set(d,'{input,local,planSha256}',to_jsonb(repeat('2',64)))),'23505','OUTBOUND_INTENT_CONFLICT');
 PERFORM pg_temp.intent_deny(format('SELECT transcript_core.submit_outbound_audiobook_job_v1(%L,%L,%L,%L,%L,%L)',
 w,p,rev,a,f,h),'23505','OUTBOUND_INTENT_CONFLICT');
 PERFORM pg_temp.intent_deny(format('SELECT transcript_core.fence_outbound_completion_v1(%L,%L,%L,%L,%L,%L,%L,%L,%L,1,%L,NULL)',
 j,p,w,rev,a,f,auth.uid(),auth.jwt()->>'session_id',h,gen_random_uuid()),'42501','OUTBOUND_COMPLETION_INTENT_MISMATCH');
 IF (SELECT count(*) FROM transcript_core.processing_jobs)<>n+1 THEN RAISE EXCEPTION 'RENDER_INTENT_DUPLICATED'; END IF;
 FOREACH actor IN ARRAY ARRAY['anon','authenticated','service_role','transcript_core_private_callback_runtime_v1',
 'transcript_core_private_callback_executor_v1','transcript_core_moonwell_job_runtime_v1','transcript_core_outbound_job_writer_v1'] LOOP
  IF has_function_privilege(actor,'transcript_core.persist_outbound_render_intent_v1(uuid,uuid,uuid,uuid,uuid,jsonb)','EXECUTE')
  OR (actor<>'transcript_core_outbound_job_writer_v1' AND
   has_function_privilege(actor,'transcript_core.insert_outbound_render_intent_v1(uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,jsonb)','EXECUTE'))
  THEN RAISE EXCEPTION 'UNEXPECTED_RENDER_INTENT_ACCESS: %',actor; END IF;
 END LOOP;
 PERFORM set_config('test.render_intent_id',j::text,true);
 PERFORM set_config('test.render_intent_hash',h,true);
 PERFORM set_config('test.render_intent_row',row_before::text,true);
END $proof$;
SET LOCAL SESSION AUTHORIZATION transcript_core_moonwell_job_runtime_v1;
DO $worker$
BEGIN
 IF transcript_core_worker_v1.claim_next_v1('32000000-0000-4000-8000-000000000001') IS NOT NULL THEN
  RAISE EXCEPTION 'LEGACY_CLAIM_PICKED_HELD_INTENT';
 END IF;
END $worker$;
SELECT pg_temp.intent_deny(format('SELECT transcript_core_worker_v1.recover_completion_v1(%L,%L,1,%L,%L)',
 '32000000-0000-4000-8000-000000000001',current_setting('test.render_intent_id'),gen_random_uuid(),
 current_setting('test.render_intent_hash')),'42501','OUTBOUND_RECOVERY_UNAVAILABLE');
RESET SESSION AUTHORIZATION;
SET LOCAL ROLE transcript_core_outbound_job_writer_v1;
SELECT pg_temp.intent_deny(format('SELECT transcript_core.apply_outbound_job_lease_v1(%L,%L,%L,0,NULL)',
 current_setting('test.render_intent_id'),'claim','31000000-0000-4000-8000-000000000009'),'23514');
SELECT pg_temp.intent_deny(format('UPDATE transcript_core.processing_jobs SET outbound_render_input_sha256=%L WHERE id=%L',
 repeat('3',64),current_setting('test.render_intent_id')),'42501');
RESET ROLE;
DO $unchanged$
BEGIN
 IF (SELECT to_jsonb(j) FROM transcript_core.processing_jobs j WHERE id=current_setting('test.render_intent_id')::uuid)
 IS DISTINCT FROM current_setting('test.render_intent_row')::jsonb
 THEN RAISE EXCEPTION 'HELD_INTENT_CHANGED'; END IF;
END $unchanged$;
SET LOCAL ROLE transcript_core_outbound_job_writer_v1;
SELECT transcript_core.apply_outbound_job_lease_v1(current_setting('test.render_intent_id')::uuid,'cancel',NULL,0,NULL);
RESET ROLE;
DO $cancel$
BEGIN
 IF NOT EXISTS(SELECT 1 FROM transcript_core.processing_jobs WHERE id=current_setting('test.render_intent_id')::uuid
 AND status='failed_terminal' AND error_code='OWNER_CANCELLED' AND attempt=0
 AND outbound_render_input_sha256=current_setting('test.render_intent_hash') AND outbound_input_sha256 IS NULL)
 THEN RAISE EXCEPTION 'HELD_INTENT_CANCEL_MISMATCH'; END IF;
END $cancel$;
ROLLBACK;
SELECT 'OUTBOUND_RENDER_INTENT_PERSISTENCE_PASS: distinct immutable input, exact replay, legacy claim/completion/recovery denied, internal dispatch barred, cancellation, ACLs' AS result;
