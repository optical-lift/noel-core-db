-- Disposable PG17 assignment revision proof. No actual worker identity.
BEGIN;
INSERT INTO transcript_core.outbound_worker_assignments_v1(workspace_id,worker_id,enabled)
 VALUES('31000000-0000-4000-8000-000000000001','31000000-0000-4000-8000-000000000009',true);
SELECT set_config('test.assignment_epoch',assignment_revision::text,true)
 FROM transcript_core.outbound_worker_assignments_v1;
SET LOCAL ROLE transcript_core_outbound_job_writer_v1;
INSERT INTO transcript_core.processing_jobs(id,workspace_id,job_type,source_asset_id,
 outbound_worker_id,outbound_assignment_revision,outbound_production_id,outbound_revision_id,outbound_profile_id,
 outbound_producer_id,outbound_producer_membership_revision,outbound_session_id,outbound_input_sha256)
VALUES ('31000000-0000-4000-8000-000000000008','31000000-0000-4000-8000-000000000001',
 'admit_private_audiobook','31000000-0000-4000-8000-000000000002',
 '31000000-0000-4000-8000-000000000009',current_setting('test.assignment_epoch')::uuid,
 '31000000-0000-4000-8000-000000000005','31000000-0000-4000-8000-000000000004',
 '31000000-0000-4000-8000-000000000006','31000000-0000-4000-8000-000000000010',
 gen_random_uuid(),'31000000-0000-4000-8000-000000000011',repeat('b',64));
SELECT set_config('test.assignment_lease',transcript_core.apply_outbound_job_lease_v1(
 '31000000-0000-4000-8000-000000000008','claim','31000000-0000-4000-8000-000000000009',0,NULL)->>'leaseId',true);
RESET ROLE;
UPDATE transcript_core.outbound_worker_assignments_v1 SET assignment_revision=gen_random_uuid();
DO $$ BEGIN
 IF NOT EXISTS(SELECT 1 FROM transcript_core.outbound_worker_assignments_v1
 WHERE assignment_revision=current_setting('test.assignment_epoch')::uuid)
 THEN RAISE EXCEPTION 'NOOP_CHANGED_REVISION'; END IF;
END $$;
UPDATE transcript_core.outbound_worker_assignments_v1 SET enabled=false;
SET LOCAL ROLE transcript_core_outbound_job_writer_v1;
DO $$ BEGIN
 BEGIN
  PERFORM transcript_core.apply_outbound_job_lease_v1('31000000-0000-4000-8000-000000000008',
   'heartbeat','31000000-0000-4000-8000-000000000009',1,current_setting('test.assignment_lease')::uuid);
  RAISE EXCEPTION 'DISABLED_HEARTBEAT_ACCEPTED';
 EXCEPTION WHEN insufficient_privilege THEN
  IF SQLERRM<>'OUTBOUND_ASSIGNMENT_REVOKED_OR_CHANGED' THEN RAISE; END IF;
 END;
END $$;
RESET ROLE;
UPDATE transcript_core.outbound_worker_assignments_v1 SET enabled=true;
DO $$ BEGIN
 IF EXISTS(SELECT 1 FROM transcript_core.outbound_worker_assignments_v1
 WHERE assignment_revision=current_setting('test.assignment_epoch')::uuid)
 THEN RAISE EXCEPTION 'REVISION_RESURRECTED'; END IF;
 BEGIN
  DELETE FROM transcript_core.outbound_worker_assignments_v1;
  RAISE EXCEPTION 'ASSIGNMENT_DELETED';
 EXCEPTION WHEN insufficient_privilege THEN
  IF SQLERRM<>'OUTBOUND_ASSIGNMENT_RETENTION_REQUIRED' THEN RAISE; END IF;
 END;
END $$;
SET LOCAL ROLE transcript_core_outbound_job_writer_v1;
DO $$
DECLARE op text; j uuid:='31000000-0000-4000-8000-000000000008';
 w uuid:='31000000-0000-4000-8000-000000000009'; l uuid:=current_setting('test.assignment_lease')::uuid;
BEGIN
 FOREACH op IN ARRAY ARRAY['claim','heartbeat','assert_current','fail_retry','fail_terminal'] LOOP
  BEGIN
   PERFORM transcript_core.apply_outbound_job_lease_v1(j,op,w,1,CASE WHEN op='claim' THEN NULL ELSE l END);
   RAISE EXCEPTION 'STALE_ASSIGNMENT_ACCEPTED: %',op;
  EXCEPTION WHEN insufficient_privilege THEN
   IF SQLERRM<>'OUTBOUND_ASSIGNMENT_REVOKED_OR_CHANGED' THEN RAISE; END IF;
  END;
 END LOOP;
 IF NOT EXISTS(SELECT 1 FROM transcript_core.processing_jobs WHERE id=j AND status='processing'
  AND attempt=1 AND outbound_lease_id=l AND outbound_assignment_revision=current_setting('test.assignment_epoch')::uuid)
 THEN RAISE EXCEPTION 'DENIED_OPERATION_MUTATED_JOB'; END IF;
 IF transcript_core.apply_outbound_job_lease_v1(j,'cancel',NULL,1,NULL)->>'status' IS DISTINCT FROM 'cancelled'
 THEN RAISE EXCEPTION 'CANCEL_AFTER_REVOCATION_FAILED'; END IF;
END $$;
RESET ROLE;
DO $$
DECLARE r text;
BEGIN
 FOREACH r IN ARRAY ARRAY['anon','authenticated','service_role',
 'transcript_core_private_callback_runtime_v1','transcript_core_private_callback_executor_v1'] LOOP
 IF has_function_privilege(r,'transcript_core.require_outbound_assignment_revision_v1(uuid,uuid,uuid)','EXECUTE')
 OR has_table_privilege(r,'transcript_core.outbound_worker_assignments_v1','SELECT')
 THEN RAISE EXCEPTION 'UNEXPECTED_ASSIGNMENT_ACCESS: %',r; END IF;
 END LOOP;
END $$;
ROLLBACK;
SELECT 'OUTBOUND_ASSIGNMENT_REVISION_PASS: active claim, disabled denial, five stale-operation denials, owner cancellation, five principal denials' AS result;
