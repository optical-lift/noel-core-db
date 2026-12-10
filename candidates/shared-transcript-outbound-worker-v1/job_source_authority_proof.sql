-- Synthetic only, within the existing PG17 listening test fixture.
-- Claims supplied by existing fixture auth.uid/jwt, NOT real signatures.
BEGIN;
ALTER TABLE transcript_core.productions ADD COLUMN production_kind text NOT NULL DEFAULT 'audiobook';
UPDATE transcript_core.assets
 SET storage_path=workspace_id::text||'/manuscript/'||content_hash||'.txt'
 WHERE id='31000000-0000-4000-8000-000000000002';
INSERT INTO transcript_core.workspace_memberships(workspace_id,user_id,role) VALUES
 ('31000000-0000-4000-8000-000000000001','00000000-0000-0000-0000-000000001101','owner'),
 ('31000000-0000-4000-8000-000000000001','00000000-0000-0000-0000-000000001102','editor'),
 ('31000000-0000-4000-8000-000000000001','00000000-0000-0000-0000-000000001103','viewer');
CREATE FUNCTION pg_temp.outbound_source_identity(p_user uuid,p_session uuid,p_expired boolean DEFAULT false)
 RETURNS void LANGUAGE plpgsql AS $$
BEGIN
 PERFORM set_config('test.listening_uid',p_user::text,true);
 PERFORM set_config('test.listening_claims',jsonb_build_object(
 'sub',p_user::text,'role','authenticated','session_id',p_session::text,'is_anonymous',false,
 'exp',floor(extract(epoch FROM clock_timestamp()+CASE WHEN p_expired THEN interval '-1 minute' ELSE interval '1 hour' END))::bigint
 )::text,true);
END $$;
CREATE FUNCTION pg_temp.outbound_source_deny(p_workspace uuid,p_production uuid,p_revision uuid,p_asset uuid,p_profile uuid,p_expected text)
 RETURNS void LANGUAGE plpgsql AS $$
BEGIN
 BEGIN
  PERFORM transcript_core.check_outbound_audiobook_source_v1(p_workspace,p_production,p_revision,p_asset,p_profile);
  RAISE EXCEPTION 'UNEXPECTED_SOURCE_SUCCESS';
 EXCEPTION WHEN OTHERS THEN IF SQLSTATE<>p_expected THEN RAISE; END IF;
 END;
END $$;
DO $$
DECLARE
 w uuid:='31000000-0000-4000-8000-000000000001';
 a uuid:='31000000-0000-4000-8000-000000000002';
 rev uuid:='31000000-0000-4000-8000-000000000004';
 p uuid:='31000000-0000-4000-8000-000000000005';
 owner_id uuid:='00000000-0000-0000-0000-000000001101';
 owner_session uuid:='00000000-0000-0000-0000-000000002101';
 editor_id uuid:='00000000-0000-0000-0000-000000001102';
 editor_session uuid:='00000000-0000-0000-0000-000000002102';
 viewer_id uuid:='00000000-0000-0000-0000-000000001103';
 viewer_session uuid:='00000000-0000-0000-0000-000000002103';
 outsider_id uuid:='00000000-0000-0000-0000-000000001104';
 outsider_session uuid:='00000000-0000-0000-0000-000000002104';
 profile uuid; r jsonb; actor text;
 initial_jobs bigint;
BEGIN
 SELECT count(*) INTO initial_jobs FROM transcript_core.processing_jobs;
 PERFORM pg_temp.outbound_source_identity(owner_id,owner_session);
 profile:=(public.transcript_core_private_mp3_profile_self_api_v1(w,true)->>'profileId')::uuid;
 r:=transcript_core.check_outbound_audiobook_source_v1(w,p,rev,a,profile);
 IF r->>'producerId' IS DISTINCT FROM owner_id::text
 OR r->>'producerSessionId' IS DISTINCT FROM owner_session::text
 OR r->>'productionId' IS DISTINCT FROM p::text
 OR r->>'sourceAssetId' IS DISTINCT FROM a::text
 OR r->>'manuscriptRevisionId' IS DISTINCT FROM rev::text
 OR r->>'profileId' IS DISTINCT FROM profile::text
 OR r->>'originalSha256' IS DISTINCT FROM repeat('a',64)
 OR r->'publication_approved' IS DISTINCT FROM 'false'::jsonb
 THEN RAISE EXCEPTION 'OWNER_SOURCE_RECEIPT_MISMATCH'; END IF;

 PERFORM pg_temp.outbound_source_identity(editor_id,editor_session);
 r:=transcript_core.check_outbound_audiobook_source_v1(w,p,rev,a,profile);
 IF r->>'producerId' IS DISTINCT FROM editor_id::text
 OR r->>'producerSessionId' IS DISTINCT FROM editor_session::text
 THEN RAISE EXCEPTION 'EDITOR_SOURCE_RECEIPT_MISMATCH'; END IF;

 PERFORM pg_temp.outbound_source_identity(viewer_id,viewer_session);
 PERFORM pg_temp.outbound_source_deny(w,p,rev,a,profile,'42501');
 PERFORM pg_temp.outbound_source_identity(outsider_id,outsider_session);
 PERFORM pg_temp.outbound_source_deny(w,p,rev,a,profile,'42501');
 PERFORM pg_temp.outbound_source_identity(editor_id,owner_session);
 PERFORM pg_temp.outbound_source_deny(w,p,rev,a,profile,'42501');
 PERFORM pg_temp.outbound_source_identity(owner_id,owner_session,true);
 PERFORM pg_temp.outbound_source_deny(w,p,rev,a,profile,'42501');
 PERFORM pg_temp.outbound_source_identity(owner_id,owner_session);

 PERFORM pg_temp.outbound_source_deny(w,NULL,rev,a,profile,'22023');
 PERFORM pg_temp.outbound_source_deny(w,gen_random_uuid(),rev,a,profile,'42501');
 PERFORM pg_temp.outbound_source_deny(w,p,gen_random_uuid(),a,profile,'42501');
 PERFORM pg_temp.outbound_source_deny(w,p,rev,gen_random_uuid(),profile,'42501');
 PERFORM pg_temp.outbound_source_deny(w,p,rev,a,gen_random_uuid(),'42501');
 UPDATE transcript_core.productions SET status='archived' WHERE id=p;
 PERFORM pg_temp.outbound_source_deny(w,p,rev,a,profile,'42501');
 UPDATE transcript_core.productions SET status='planning',production_kind='other' WHERE id=p;
 PERFORM pg_temp.outbound_source_deny(w,p,rev,a,profile,'42501');
 UPDATE transcript_core.productions SET production_kind='audiobook' WHERE id=p;
 UPDATE transcript_core.assets SET storage_path='not-the-bound-path' WHERE id=a;
 PERFORM pg_temp.outbound_source_deny(w,p,rev,a,profile,'42501');
 UPDATE transcript_core.assets SET storage_path=w::text||'/manuscript/'||content_hash||'.txt' WHERE id=a;

 UPDATE transcript_core.workspace_memberships SET role='viewer' WHERE workspace_id=w AND user_id=editor_id;
 PERFORM pg_temp.outbound_source_identity(editor_id,editor_session);
 PERFORM pg_temp.outbound_source_deny(w,p,rev,a,profile,'42501');
 PERFORM pg_temp.outbound_source_identity(owner_id,owner_session);
 INSERT INTO transcript_core.production_masters(production_id,audio_asset_id) VALUES(p,a);
 PERFORM pg_temp.outbound_source_deny(w,p,rev,a,profile,'23505');

 FOREACH actor IN ARRAY ARRAY['anon','authenticated','service_role',
 'transcript_core_private_callback_runtime_v1','transcript_core_private_callback_executor_v1',
 'transcript_core_outbound_job_writer_v1'] LOOP
  IF has_function_privilege(actor,'transcript_core.check_outbound_audiobook_source_v1(uuid,uuid,uuid,uuid,uuid)','EXECUTE')
  THEN RAISE EXCEPTION 'UNEXPECTED_SOURCE_ACCESS: %',actor; END IF;
 END LOOP;
 IF (SELECT count(*) FROM transcript_core.processing_jobs)<>initial_jobs THEN
  RAISE EXCEPTION 'SOURCE_CHECK_WROTE_JOB';
 END IF;
END $$;
ROLLBACK;
SELECT 'OUTBOUND_SOURCE_AUTHORITY_PASS: owner/editor; 14 denials; 6 role denials; no job writes' AS result;
