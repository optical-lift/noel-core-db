-- HELD synthetic persistence proof. The fixture postgres session can SET ROLE;
-- that is NOT proof an application principal can or may acquire the writer role.
BEGIN;
CREATE FUNCTION pg_temp.outbound_deny(p_sql text,p_state text)
 RETURNS void LANGUAGE plpgsql AS $$
BEGIN
 BEGIN
  EXECUTE p_sql;
  RAISE EXCEPTION 'UNEXPECTED_SUCCESS';
 EXCEPTION WHEN OTHERS THEN
  IF SQLSTATE<>p_state THEN RAISE; END IF;
 END;
END $$;

-- Existing ready transcription row must be intact; legacy mutation remains possible.
DO $$ BEGIN
 IF (SELECT count(*) FROM transcript_core.processing_jobs WHERE id='31000000-0000-4000-8000-000000000007'
   AND job_type='transcribe_recording' AND status='ready' AND attempt=1
   AND outbound_worker_id IS NULL)<>1 THEN RAISE EXCEPTION 'LEGACY_ROW_CHANGED'; END IF;
END $$;
UPDATE transcript_core.processing_jobs SET heartbeat_at=clock_timestamp() WHERE id='31000000-0000-4000-8000-000000000007';

-- Fictional assignment and internal job, rolled back after proof.
INSERT INTO transcript_core.outbound_worker_assignments_v1(workspace_id,worker_id,enabled)
 VALUES('31000000-0000-4000-8000-000000000001','31000000-0000-4000-8000-000000000009',true);
SELECT set_config('test.outbound_assignment_revision',assignment_revision::text,true)
 FROM transcript_core.outbound_worker_assignments_v1;
SET ROLE transcript_core_outbound_job_writer_v1;
INSERT INTO transcript_core.processing_jobs(id,workspace_id,job_type,source_asset_id,
 outbound_worker_id,outbound_assignment_revision,outbound_production_id,outbound_revision_id,outbound_profile_id,
 outbound_producer_id,outbound_producer_membership_revision,outbound_session_id,outbound_input_sha256)
VALUES ('31000000-0000-4000-8000-000000000008','31000000-0000-4000-8000-000000000001',
 'admit_private_audiobook','31000000-0000-4000-8000-000000000002',
 '31000000-0000-4000-8000-000000000009',current_setting('test.outbound_assignment_revision')::uuid,
 '31000000-0000-4000-8000-000000000005',
 '31000000-0000-4000-8000-000000000004','31000000-0000-4000-8000-000000000006',
 '31000000-0000-4000-8000-000000000010',gen_random_uuid(),'31000000-0000-4000-8000-000000000011',repeat('b',64));
DO $$ BEGIN
 IF (SELECT count(*) FROM transcript_core.processing_jobs)<>1 THEN RAISE EXCEPTION 'WRITER_READS_LEGACY'; END IF;
END $$;
SELECT pg_temp.outbound_deny(
 'UPDATE transcript_core.processing_jobs SET outbound_input_sha256=repeat(''c'',64)', '42501');
SELECT pg_temp.outbound_deny(
 'DELETE FROM transcript_core.processing_jobs', '42501');
RESET ROLE;

-- Definer-owned legacy APIs use postgres effective identity. Even the fixture
-- owner cannot mutate a managed row via ordinary job-ID-only DML.
SELECT pg_temp.outbound_deny(
 'UPDATE transcript_core.processing_jobs SET heartbeat_at=clock_timestamp() WHERE id=''31000000-0000-4000-8000-000000000008''', '42501');
SELECT pg_temp.outbound_deny(
 'UPDATE transcript_core.processing_jobs SET status=''processing'',attempt=attempt+1 WHERE id=''31000000-0000-4000-8000-000000000008''', '42501');
SELECT pg_temp.outbound_deny(
 'UPDATE transcript_core.processing_jobs SET job_type=''transcribe_recording'' WHERE id=''31000000-0000-4000-8000-000000000008''', '42501');
SELECT pg_temp.outbound_deny(
 'DELETE FROM transcript_core.processing_jobs WHERE id=''31000000-0000-4000-8000-000000000008''', '42501');

SET ROLE transcript_core_outbound_job_writer_v1;
DO $$
DECLARE j uuid:='31000000-0000-4000-8000-000000000008';
 w uuid:='31000000-0000-4000-8000-000000000009';
 l uuid; r jsonb;
BEGIN
 r:=transcript_core.apply_outbound_job_lease_v1(j,'claim',w,0,NULL);
 l:=(r->>'leaseId')::uuid;
 IF l IS NULL OR r->>'status'<>'processing' OR (r->>'attempt')::integer<>1
 THEN RAISE EXCEPTION 'PERSIST_CLAIM_MISMATCH'; END IF;
 IF NOT EXISTS(SELECT 1 FROM transcript_core.processing_jobs
   WHERE id=j AND attempt=1 AND status='processing' AND outbound_lease_id=l
   AND outbound_lease_expires_at>clock_timestamp()) THEN RAISE EXCEPTION 'LEASE_NOT_PERSISTED'; END IF;
 r:=transcript_core.apply_outbound_job_lease_v1(j,'heartbeat',w,1,l);
 IF (r->>'leaseId')::uuid<>l THEN RAISE EXCEPTION 'PERSIST_HEARTBEAT_MISMATCH'; END IF;
 BEGIN
  PERFORM transcript_core.apply_outbound_job_lease_v1(j,'claim',w,1,NULL);
  RAISE EXCEPTION 'DOUBLE_CLAIM_SUCCEEDED';
 EXCEPTION WHEN sqlstate '22023' THEN NULL; END;
 BEGIN
  PERFORM transcript_core.apply_outbound_job_lease_v1(j,'heartbeat',w,0,l);
  RAISE EXCEPTION 'STALE_ATTEMPT_SUCCEEDED';
 EXCEPTION WHEN sqlstate '22023' THEN NULL; END;
 BEGIN
  PERFORM transcript_core.apply_outbound_job_lease_v1(j,'assert_current',w,1,gen_random_uuid());
  RAISE EXCEPTION 'WRONG_LEASE_SUCCEEDED';
 EXCEPTION WHEN sqlstate '22023' THEN NULL; END;
 r:=transcript_core.apply_outbound_job_lease_v1(j,'cancel',NULL,1,NULL);
 IF r->>'status'<>'cancelled' OR NOT EXISTS(SELECT 1 FROM transcript_core.processing_jobs
   WHERE id=j AND status='failed_terminal' AND outbound_cancelled_at IS NOT NULL
   AND outbound_lease_id IS NULL AND error_code='OWNER_CANCELLED')
 THEN RAISE EXCEPTION 'PERSIST_CANCEL_MISMATCH'; END IF;
 BEGIN
  PERFORM transcript_core.apply_outbound_job_lease_v1(j,'assert_current',w,1,l);
  RAISE EXCEPTION 'CANCELLED_LEASE_SUCCEEDED';
 EXCEPTION WHEN sqlstate '22023' THEN NULL; END;
END $$;
RESET ROLE;

DO $$
DECLARE r text;
BEGIN
 FOREACH r IN ARRAY ARRAY['anon','authenticated','service_role',
 'transcript_core_private_callback_runtime_v1','transcript_core_private_callback_executor_v1']
 LOOP
  IF pg_has_role(r,'transcript_core_outbound_job_writer_v1','SET')
     OR pg_has_role(r,'transcript_core_outbound_job_writer_v1','USAGE')
     OR has_function_privilege(r,'transcript_core.apply_outbound_job_lease_v1(uuid,text,uuid,integer,uuid)','EXECUTE')
  THEN RAISE EXCEPTION 'UNEXPECTED_OUTBOUND_ACCESS: %',r; END IF;
 END LOOP;
 IF (SELECT count(*) FROM transcript_core.processing_jobs)<>2 THEN RAISE EXCEPTION 'JOB_COUNT_CHANGED'; END IF;
 IF (SELECT count(*) FROM transcript_core.processing_jobs WHERE job_type='transcribe_recording' AND status='ready' AND attempt=1)<>1
 THEN RAISE EXCEPTION 'LEGACY_STATUS_CHANGED'; END IF;
END $$;
ROLLBACK;
SELECT 'OUTBOUND_JOB_PERSISTENCE_PASS: canonical row, legacy guard, role denial, claim/heartbeat/cancel' AS result;
