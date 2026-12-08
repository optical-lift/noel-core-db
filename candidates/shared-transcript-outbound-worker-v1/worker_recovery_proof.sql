-- Fictional recovery proof; no network authentication or media.
BEGIN;
INSERT INTO transcript_core.workspace_memberships(workspace_id,user_id,role) VALUES
 ('31000000-0000-4000-8000-000000000001','00000000-0000-0000-0000-000000001101','owner'),
 ('31000000-0000-4000-8000-000000000001','00000000-0000-0000-0000-000000001102','viewer');
INSERT INTO transcript_core.outbound_worker_assignments_v1(workspace_id,worker_id,enabled)
 VALUES('31000000-0000-4000-8000-000000000001','31000000-0000-4000-8000-000000000009',true);
INSERT INTO transcript_core.outbound_worker_principals_v1(principal_oid,worker_id)
 SELECT oid,'31000000-0000-4000-8000-000000000009' FROM pg_roles WHERE rolname='transcript_core_moonwell_job_runtime_v1';
INSERT INTO transcript_core.productions(id,workspace_id) VALUES
 ('31000000-0000-4000-8000-000000000020','31000000-0000-4000-8000-000000000001');
SELECT set_config('test.recovery_revision',assignment_revision::text,true)
 FROM transcript_core.outbound_worker_assignments_v1;
SELECT set_config('test.owner_revision',outbound_authorization_revision::text,true)
 FROM transcript_core.workspace_memberships WHERE workspace_id='31000000-0000-4000-8000-000000000001'
 AND user_id='00000000-0000-0000-0000-000000001101';
SELECT set_config('test.viewer_revision',outbound_authorization_revision::text,true)
 FROM transcript_core.workspace_memberships WHERE workspace_id='31000000-0000-4000-8000-000000000001'
 AND user_id='00000000-0000-0000-0000-000000001102';
SET LOCAL ROLE transcript_core_outbound_job_writer_v1;
INSERT INTO transcript_core.processing_jobs(id,workspace_id,job_type,source_asset_id,
 outbound_worker_id,outbound_assignment_revision,outbound_production_id,outbound_revision_id,outbound_profile_id,
 outbound_producer_id,outbound_producer_membership_revision,outbound_session_id,outbound_input_sha256)
VALUES
 ('31000000-0000-4000-8000-000000000008','31000000-0000-4000-8000-000000000001',
 'admit_private_audiobook','31000000-0000-4000-8000-000000000002',
 '31000000-0000-4000-8000-000000000009',current_setting('test.recovery_revision')::uuid,
 '31000000-0000-4000-8000-000000000005','31000000-0000-4000-8000-000000000004',
 '31000000-0000-4000-8000-000000000006','00000000-0000-0000-0000-000000001102',
 current_setting('test.viewer_revision')::uuid,'00000000-0000-0000-0000-000000002102',repeat('a',64)),
 ('31000000-0000-4000-8000-000000000021','31000000-0000-4000-8000-000000000001',
 'admit_private_audiobook','31000000-0000-4000-8000-000000000002',
 '31000000-0000-4000-8000-000000000009',current_setting('test.recovery_revision')::uuid,
 '31000000-0000-4000-8000-000000000020','31000000-0000-4000-8000-000000000004',
 '31000000-0000-4000-8000-000000000006','00000000-0000-0000-0000-000000001101',
 current_setting('test.owner_revision')::uuid,'00000000-0000-0000-0000-000000002101',repeat('b',64));
RESET ROLE;
SET LOCAL SESSION AUTHORIZATION transcript_core_moonwell_job_runtime_v1;
DO $$
DECLARE w uuid:='31000000-0000-4000-8000-000000000001';
 j uuid:='31000000-0000-4000-8000-000000000021'; r jsonb; l uuid;
BEGIN
 r:=transcript_core_worker_v1.claim_next_v1(w);
 IF r->>'jobId' IS DISTINCT FROM j::text OR r->>'attempt' IS DISTINCT FROM '1'
 THEN RAISE EXCEPTION 'REVOKED_OLDEST_BLOCKED_CLAIM: %',r; END IF;
 l:=(r->>'leaseId')::uuid;
 BEGIN
  PERFORM transcript_core_worker_v1.report_failure_v1(w,j,1,gen_random_uuid(),true);
  RAISE EXCEPTION 'WRONG_FAILURE_LEASE_ACCEPTED';
 EXCEPTION WHEN sqlstate '22023' THEN IF SQLERRM<>'OUTBOUND_LEASE_DENIED' THEN RAISE; END IF; END;
 r:=transcript_core_worker_v1.report_failure_v1(w,j,1,l,true);
 IF r->>'status' IS DISTINCT FROM 'failed_retryable' OR r->>'reason' IS DISTINCT FROM 'RETRY_PENDING'
 OR r->>'leaseId' IS NOT NULL OR (r->>'retryAt')::timestamptz<=clock_timestamp()
 THEN RAISE EXCEPTION 'RETRY_RECEIPT_MISMATCH'; END IF;
 IF transcript_core_worker_v1.claim_next_v1(w) IS NOT NULL THEN RAISE EXCEPTION 'EARLY_RETRY'; END IF;
 IF transcript_core_worker_v1.reap_next_exhausted_v1(w) IS NOT NULL THEN RAISE EXCEPTION 'EARLY_REAP'; END IF;
 PERFORM set_config('test.recovery_old_lease',l::text,true);
END $$;
RESET SESSION AUTHORIZATION;
-- Advance only the disposable fixture deadline; no actual sleep or clock override.
SET LOCAL ROLE transcript_core_outbound_job_writer_v1;
UPDATE transcript_core.processing_jobs SET outbound_retry_at=clock_timestamp()-interval '1 second'
 WHERE id='31000000-0000-4000-8000-000000000021';
RESET ROLE;
SET LOCAL SESSION AUTHORIZATION transcript_core_moonwell_job_runtime_v1;
DO $$
DECLARE w uuid:='31000000-0000-4000-8000-000000000001';
 j uuid:='31000000-0000-4000-8000-000000000021'; r jsonb; l uuid;
BEGIN
 r:=transcript_core_worker_v1.claim_next_v1(w);
 IF r->>'jobId' IS DISTINCT FROM j::text OR r->>'attempt' IS DISTINCT FROM '2'
 OR r->>'leaseId' IS NOT DISTINCT FROM current_setting('test.recovery_old_lease')
 THEN RAISE EXCEPTION 'RETRY_CLAIM_MISMATCH'; END IF;
 l:=(r->>'leaseId')::uuid;
 BEGIN
  PERFORM transcript_core_worker_v1.report_failure_v1(w,j,1,current_setting('test.recovery_old_lease')::uuid,false);
  RAISE EXCEPTION 'STALE_FAILURE_ACCEPTED';
 EXCEPTION WHEN sqlstate '22023' THEN IF SQLERRM<>'OUTBOUND_LEASE_DENIED' THEN RAISE; END IF; END;
 r:=transcript_core_worker_v1.report_failure_v1(w,j,2,l,true);
 IF r->>'status' IS DISTINCT FROM 'failed_retryable' THEN RAISE EXCEPTION 'SECOND_RETRY_MISMATCH'; END IF;
END $$;
RESET SESSION AUTHORIZATION;
SET LOCAL ROLE transcript_core_outbound_job_writer_v1;
UPDATE transcript_core.processing_jobs SET outbound_retry_at=clock_timestamp()-interval '1 second'
 WHERE id='31000000-0000-4000-8000-000000000021';
RESET ROLE;
SET LOCAL SESSION AUTHORIZATION transcript_core_moonwell_job_runtime_v1;
DO $$
DECLARE r jsonb;
BEGIN
 r:=transcript_core_worker_v1.claim_next_v1('31000000-0000-4000-8000-000000000001');
 IF r->>'attempt' IS DISTINCT FROM '3' THEN RAISE EXCEPTION 'THIRD_CLAIM_MISMATCH'; END IF;
 IF transcript_core_worker_v1.reap_next_exhausted_v1('31000000-0000-4000-8000-000000000001') IS NOT NULL
 THEN RAISE EXCEPTION 'LIVE_THIRD_LEASE_REAPED'; END IF;
END $$;
RESET SESSION AUTHORIZATION;
SET LOCAL ROLE transcript_core_outbound_job_writer_v1;
UPDATE transcript_core.processing_jobs SET outbound_lease_expires_at=clock_timestamp()-interval '1 second'
 WHERE id='31000000-0000-4000-8000-000000000021';
RESET ROLE;
SET LOCAL SESSION AUTHORIZATION transcript_core_moonwell_job_runtime_v1;
DO $$
DECLARE w uuid:='31000000-0000-4000-8000-000000000001'; r jsonb;
BEGIN
 r:=transcript_core_worker_v1.reap_next_exhausted_v1(w);
 IF r->>'jobId' IS DISTINCT FROM '31000000-0000-4000-8000-000000000021'
 OR r->>'status' IS DISTINCT FROM 'failed_terminal' OR r->>'reason' IS DISTINCT FROM 'ATTEMPTS_EXHAUSTED'
 OR r->>'leaseId' IS NOT NULL THEN RAISE EXCEPTION 'EXHAUSTED_REAP_MISMATCH'; END IF;
 IF transcript_core_worker_v1.reap_next_exhausted_v1(w) IS NOT NULL OR transcript_core_worker_v1.claim_next_v1(w) IS NOT NULL
 THEN RAISE EXCEPTION 'TERMINAL_JOB_REACQUIRED'; END IF;
END $$;
RESET SESSION AUTHORIZATION;
DO $$
DECLARE r text;
BEGIN
 IF NOT EXISTS(SELECT 1 FROM transcript_core.processing_jobs
 WHERE id='31000000-0000-4000-8000-000000000008' AND status='queued' AND attempt=0 AND outbound_lease_id IS NULL)
 THEN RAISE EXCEPTION 'SKIPPED_PRODUCER_JOB_MUTATED'; END IF;
 FOREACH r IN ARRAY ARRAY['anon','authenticated','service_role','transcript_core_private_callback_runtime_v1','transcript_core_private_callback_executor_v1'] LOOP
  IF has_function_privilege(r,'transcript_core_worker_v1.report_failure_v1(uuid,uuid,integer,uuid,boolean)','EXECUTE')
  OR has_function_privilege(r,'transcript_core_worker_v1.reap_next_exhausted_v1(uuid)','EXECUTE')
  OR has_function_privilege(r,'transcript_core.reap_outbound_exhausted_internal_v1(uuid)','EXECUTE')
  THEN RAISE EXCEPTION 'UNEXPECTED_RECOVERY_GRANT: %',r; END IF;
 END LOOP;
 IF has_function_privilege('transcript_core_moonwell_job_runtime_v1','transcript_core.reap_outbound_exhausted_internal_v1(uuid)','EXECUTE')
 THEN RAISE EXCEPTION 'WORKER_HAS_OWNER_REAPER'; END IF;
END $$;
ROLLBACK;
SELECT 'OUTBOUND_WORKER_RECOVERY_PASS: skip revoked producer, bounded retry, stale denial, third-expiry reaping, ACLs' AS result;
