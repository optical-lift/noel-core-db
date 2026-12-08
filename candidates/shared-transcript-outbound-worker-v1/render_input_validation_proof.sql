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
SELECT set_config('test.listening_uid','00000000-0000-4000-8000-000000001101',true);
SELECT set_config('test.listening_claims',jsonb_build_object('role','authenticated','is_anonymous',false,
 'sub','00000000-0000-4000-8000-000000001101','session_id','00000000-0000-4000-8000-000000002101',
 'exp',floor(extract(epoch FROM clock_timestamp()+interval '1 hour'))::bigint)::text,true);
CREATE FUNCTION pg_temp.input_deny(d jsonb,f uuid,expected text) RETURNS void LANGUAGE plpgsql AS $deny$
BEGIN
 BEGIN
  PERFORM transcript_core.check_outbound_render_input_v1('32000000-0000-4000-8000-000000000001','32000000-0000-4000-8000-000000000025','32000000-0000-4000-8000-000000000024','32000000-0000-4000-8000-000000000022',f,d);
  RAISE EXCEPTION 'UNEXPECTED_INPUT_ACCEPTANCE';
 EXCEPTION WHEN OTHERS THEN IF SQLSTATE<>expected THEN RAISE; END IF;
 END;
END $deny$;
DO $proof$
DECLARE d jsonb:='{"schema":"transcript_core_outbound_render_input_v1","workspaceId":"32000000-0000-4000-8000-000000000001","productionId":"32000000-0000-4000-8000-000000000025","documentId":"32000000-0000-4000-8000-000000000023","manuscriptRevisionId":"32000000-0000-4000-8000-000000000024","sourceAssetId":"32000000-0000-4000-8000-000000000022","profileId":"32000000-0000-4000-8000-000000000026","profileRuleVersion":"native_private_mp3_v1","publication_approved":false,"input":{"schema":"local_outbound_render_input_v1","title":"Fictional Book","local":{"sourceId":"32000000-0000-4000-8000-000000000027","sourceRevision":"intake-v1","originalFormat":"txt","originalSha256":"9999999999999999999999999999999999999999999999999999999999999999","originalByteSize":5,"extractedSha256":"2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824","extractedByteSize":5,"intakeReceiptSha256":"cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc","planSha256":"dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd","groupingSha256":"eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee","preparationMode":"research-listening-v1","narratorId":"32000000-0000-4000-8000-000000000028","narratorRevision":1,"narratorProfileSha256":"ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff","modelSnapshot":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"},"delivery":{"schema":"transcript_core_private_mp3_delivery_profile_v1","artifactRole":"listening_mp3","mimeType":"audio/mpeg","codec":"libmp3lame","bitrate":"128k","channels":1,"sampleRate":48000,"publication_approved":false},"publication_approved":false}}'::jsonb;
 f uuid; r jsonb; actor text; n bigint;
BEGIN
 -- Fixed vector calculated using Python json.dumps(sort_keys=True,
 -- separators=(",",":"),ensure_ascii=True,allow_nan=False).
 IF encode(sha256(convert_to(transcript_core.canonical_outbound_input_ascii_v1(d),'UTF8')),'hex')
 IS DISTINCT FROM '52d56cba27046bb63e466f90e6d2a20883fd37297cc35483a61e9adbd79a8224'
 THEN RAISE EXCEPTION 'PYTHON_INPUT_DIGEST_PARITY_FAILED'; END IF;
 f:=(public.transcript_core_private_mp3_profile_self_api_v1('32000000-0000-4000-8000-000000000001',false)->>'profileId')::uuid;
 d:=jsonb_set(d,'{profileId}',to_jsonb(f::text));
 SELECT count(*) INTO n FROM transcript_core.processing_jobs;
 r:=transcript_core.check_outbound_render_input_v1('32000000-0000-4000-8000-000000000001','32000000-0000-4000-8000-000000000025','32000000-0000-4000-8000-000000000024','32000000-0000-4000-8000-000000000022',f,d);
 IF r->'descriptor' IS DISTINCT FROM d OR r->'publication_approved' IS DISTINCT FROM 'false'::jsonb
 OR r->>'inputSha256' IS DISTINCT FROM encode(sha256(convert_to(transcript_core.canonical_outbound_input_ascii_v1(d),'UTF8')),'hex')
 OR r ? 'exportId' OR r ? 'jobId' THEN RAISE EXCEPTION 'INPUT_CHECK_RECEIPT_MISMATCH'; END IF;
 PERFORM pg_temp.input_deny(d||'{"exportId":"unexpected"}',f,'22023');
 PERFORM pg_temp.input_deny(d-'documentId',f,'22023');
 PERFORM pg_temp.input_deny(jsonb_set(d,'{input,publication_approved}','true'),f,'22023');
 PERFORM pg_temp.input_deny(jsonb_set(d,'{input,local,planSha256}','"bad"'),f,'22023');
 PERFORM pg_temp.input_deny(jsonb_set(d,'{input,local,extractedByteSize}','49153'),f,'22023');
 PERFORM pg_temp.input_deny(jsonb_set(d,'{input,local,narratorRevision}','"1"'),f,'22023');
 PERFORM pg_temp.input_deny(jsonb_set(d,'{documentId}',to_jsonb(gen_random_uuid()::text)),f,'42501');
 PERFORM pg_temp.input_deny(jsonb_set(d,'{input,local,originalSha256}',to_jsonb(repeat('a',64))),f,'42501');
 PERFORM pg_temp.input_deny(jsonb_set(d,'{input,local,extractedByteSize}','4'),f,'42501');
 PERFORM pg_temp.input_deny(jsonb_set(d,'{input,title}','"Different Book"'),f,'42501');
 PERFORM pg_temp.input_deny(jsonb_set(d,'{input,local,originalFormat}','"docx"'),f,'42501');
 PERFORM pg_temp.input_deny(jsonb_set(d,'{input,delivery,bitrate}','"256k"'),f,'42501');
 UPDATE transcript_core.narration_units SET text='other' WHERE id='32000000-0000-4000-8000-000000000029';
 PERFORM pg_temp.input_deny(d,f,'42501');
 UPDATE transcript_core.narration_units SET text='hello' WHERE id='32000000-0000-4000-8000-000000000029';
 UPDATE transcript_core.workspace_memberships SET role='viewer' WHERE workspace_id='32000000-0000-4000-8000-000000000001' AND user_id='00000000-0000-4000-8000-000000001101';
 PERFORM pg_temp.input_deny(d,f,'42501');
 IF (SELECT count(*) FROM transcript_core.processing_jobs)<>n THEN RAISE EXCEPTION 'VALIDATOR_WROTE_JOB'; END IF;
 FOREACH actor IN ARRAY ARRAY['anon','authenticated','service_role','transcript_core_private_callback_runtime_v1',
 'transcript_core_private_callback_executor_v1','transcript_core_moonwell_job_runtime_v1','transcript_core_outbound_job_writer_v1'] LOOP
  IF has_function_privilege(actor,'transcript_core.check_outbound_render_input_v1(uuid,uuid,uuid,uuid,uuid,jsonb)','EXECUTE')
  OR has_function_privilege(actor,'transcript_core.canonical_outbound_input_ascii_v1(jsonb)','EXECUTE')
  THEN RAISE EXCEPTION 'UNEXPECTED_INPUT_VALIDATOR_ACCESS: %',actor; END IF;
 END LOOP;
END $proof$;
ROLLBACK;
SELECT 'OUTBOUND_RENDER_INPUT_VALIDATION_PASS: Python digest vector, locked canonical source/title/units, 14 denials, ACLs, no job writes' AS result;
