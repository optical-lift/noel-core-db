-- Same disposable PG17 proof; all identity claims and worker IDs fictional.
BEGIN;
ALTER TABLE transcript_core.productions ADD COLUMN production_kind text NOT NULL DEFAULT 'audiobook';
UPDATE transcript_core.assets SET storage_path=workspace_id::text||'/manuscript/'||content_hash||'.txt'
 WHERE id='31000000-0000-4000-8000-000000000002';
INSERT INTO transcript_core.workspace_memberships(workspace_id,user_id,role) VALUES
 ('31000000-0000-4000-8000-000000000001','00000000-0000-0000-0000-000000001101','owner'),
 ('31000000-0000-4000-8000-000000000001','00000000-0000-0000-0000-000000001102','editor'),
 ('31000000-0000-4000-8000-000000000001','00000000-0000-0000-0000-000000001103','viewer');
INSERT INTO transcript_core.productions(id,workspace_id) VALUES
 ('31000000-0000-4000-8000-000000000020','31000000-0000-4000-8000-000000000001'),
 ('31000000-0000-4000-8000-000000000021','31000000-0000-4000-8000-000000000001');
INSERT INTO transcript_core.production_sources(production_id,manuscript_revision_id) VALUES
 ('31000000-0000-4000-8000-000000000020','31000000-0000-4000-8000-000000000004'),
 ('31000000-0000-4000-8000-000000000021','31000000-0000-4000-8000-000000000004');
CREATE FUNCTION pg_temp.submission_identity(p_uid uuid,p_session uuid) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
 PERFORM set_config('test.listening_uid',p_uid::text,true);
 PERFORM set_config('test.listening_claims',jsonb_build_object(
 'sub',p_uid::text,'role','authenticated','session_id',p_session::text,'is_anonymous',false,
 'exp',floor(extract(epoch FROM clock_timestamp()+interval '1 hour'))::bigint)::text,true);
END $$;
CREATE FUNCTION pg_temp.submission_deny(w uuid,p uuid,r uuid,a uuid,f uuid,e text,expected text)
 RETURNS void LANGUAGE plpgsql AS $$
BEGIN
 BEGIN
  PERFORM transcript_core.submit_outbound_audiobook_job_v1(w,p,r,a,f,e);
  RAISE EXCEPTION 'UNEXPECTED_SUBMISSION';
 EXCEPTION WHEN OTHERS THEN IF SQLSTATE<>expected THEN RAISE; END IF;
 END;
END $$;

DO $$
DECLARE
 w uuid:='31000000-0000-4000-8000-000000000001';
 a uuid:='31000000-0000-4000-8000-000000000002';
 rev uuid:='31000000-0000-4000-8000-000000000004';
 p uuid:='31000000-0000-4000-8000-000000000020';
 p2 uuid:='31000000-0000-4000-8000-000000000021';
 worker uuid:='31000000-0000-4000-8000-000000000009';
 owner_id uuid:='00000000-0000-0000-0000-000000001101';
 owner_session uuid:='00000000-0000-0000-0000-000000002101';
 editor_id uuid:='00000000-0000-0000-0000-000000001102';
 editor_session uuid:='00000000-0000-0000-0000-000000002102';
 viewer_id uuid:='00000000-0000-0000-0000-000000001103';
 viewer_session uuid:='00000000-0000-0000-0000-000000002103';
 f uuid; r jsonb; r2 jsonb; actor text; n bigint; j uuid; epoch uuid;
BEGIN
 SELECT count(*) INTO n FROM transcript_core.processing_jobs;
 PERFORM pg_temp.submission_identity(owner_id,owner_session);
 f:=(public.transcript_core_private_mp3_profile_self_api_v1(w,true)->>'profileId')::uuid;
 PERFORM pg_temp.submission_deny(w,p,rev,a,f,repeat('b',64),'42501'); -- no assignment
 INSERT INTO transcript_core.outbound_worker_assignments_v1(workspace_id,worker_id) VALUES(w,worker);
 PERFORM pg_temp.submission_deny(w,p,rev,a,f,repeat('b',64),'42501'); -- default disabled
 UPDATE transcript_core.outbound_worker_assignments_v1 SET enabled=true WHERE workspace_id=w RETURNING assignment_revision INTO epoch;
 PERFORM pg_temp.submission_deny(w,p,rev,a,f,'not-an-export','22023');
 PERFORM pg_temp.submission_deny(w,p,rev,gen_random_uuid(),f,repeat('b',64),'42501');
 r:=transcript_core.submit_outbound_audiobook_job_v1(w,p,rev,a,f,repeat('b',64));
 r2:=transcript_core.submit_outbound_audiobook_job_v1(w,p,rev,a,f,repeat('b',64));
 j:=(r->>'jobId')::uuid;
 IF r IS DISTINCT FROM r2 OR j IS NULL OR r->'publication_approved' IS DISTINCT FROM 'false'::jsonb
 OR r ? 'leaseId' OR NOT EXISTS(SELECT 1 FROM transcript_core.processing_jobs
 WHERE id=j AND status='queued' AND attempt=0 AND outbound_worker_id=worker
 AND outbound_assignment_revision=epoch
 AND outbound_producer_id=owner_id AND outbound_session_id=owner_session
 AND outbound_producer_membership_revision=(SELECT outbound_authorization_revision FROM transcript_core.workspace_memberships WHERE workspace_id=w AND user_id=owner_id)
 AND outbound_input_sha256=repeat('b',64) AND outbound_lease_id IS NULL)
 THEN RAISE EXCEPTION 'SUBMISSION_RECEIPT_MISMATCH'; END IF;
 PERFORM pg_temp.submission_deny(w,p,rev,a,f,repeat('c',64),'23505'); -- changed export
 PERFORM pg_temp.submission_identity(editor_id,editor_session);
 PERFORM pg_temp.submission_deny(w,p,rev,a,f,repeat('b',64),'23505'); -- different producer
 r2:=transcript_core.submit_outbound_audiobook_job_v1(w,p2,rev,a,f,repeat('d',64));
 IF r2->>'jobId' IS NOT DISTINCT FROM j::text OR NOT EXISTS(SELECT 1 FROM transcript_core.processing_jobs
 WHERE id=(r2->>'jobId')::uuid AND outbound_producer_id=editor_id AND outbound_worker_id=worker)
 THEN RAISE EXCEPTION 'EDITOR_SUBMISSION_MISMATCH'; END IF;
 PERFORM pg_temp.submission_identity(viewer_id,viewer_session);
 PERFORM pg_temp.submission_deny(w,p,rev,a,f,repeat('b',64),'42501');
 PERFORM pg_temp.submission_identity(owner_id,owner_session);
 UPDATE transcript_core.outbound_worker_assignments_v1 SET enabled=false WHERE workspace_id=w;
 PERFORM pg_temp.submission_deny(w,p,rev,a,f,repeat('b',64),'42501'); -- revoked assignment
 UPDATE transcript_core.outbound_worker_assignments_v1 SET enabled=true WHERE workspace_id=w;
 PERFORM pg_temp.submission_deny(w,p,rev,a,f,repeat('b',64),'23505'); -- same worker, new revision
 UPDATE transcript_core.outbound_worker_assignments_v1 SET worker_id=gen_random_uuid() WHERE workspace_id=w;
 PERFORM pg_temp.submission_deny(w,p,rev,a,f,repeat('b',64),'23505'); -- no silent reassignment
 IF (SELECT count(*) FROM transcript_core.processing_jobs)<>n+2 THEN RAISE EXCEPTION 'SUBMISSION_ROW_COUNT'; END IF;
 FOREACH actor IN ARRAY ARRAY['anon','authenticated','service_role',
 'transcript_core_private_callback_runtime_v1','transcript_core_private_callback_executor_v1','transcript_core_outbound_job_writer_v1']
 LOOP
  IF has_table_privilege(actor,'transcript_core.outbound_worker_assignments_v1','SELECT')
  OR has_table_privilege(actor,'transcript_core.outbound_worker_assignments_v1','INSERT')
  OR has_table_privilege(actor,'transcript_core.outbound_worker_assignments_v1','UPDATE')
  OR has_table_privilege(actor,'transcript_core.outbound_worker_assignments_v1','DELETE')
  OR has_function_privilege(actor,'transcript_core.submit_outbound_audiobook_job_v1(uuid,uuid,uuid,uuid,uuid,text)','EXECUTE')
  THEN RAISE EXCEPTION 'UNEXPECTED_SUBMISSION_ACCESS: %',actor; END IF;
  IF actor<>'transcript_core_outbound_job_writer_v1'
  AND has_function_privilege(actor,'transcript_core.insert_outbound_audiobook_job_v1(uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,text)','EXECUTE')
  THEN RAISE EXCEPTION 'UNEXPECTED_WRITER_BRIDGE_ACCESS: %',actor; END IF;
 END LOOP;
END $$;
ROLLBACK;
SELECT 'OUTBOUND_SUBMISSION_PASS: owner/editor, exact replay, 10 denials, 6 principal ACLs, two rows only' AS result;
