-- Fictional PG17 session-identity proof. SET SESSION AUTHORIZATION from the
-- fixture superuser models a session principal, not network authentication.
BEGIN;
CREATE FUNCTION pg_temp.worker_deny(stmt text,expected_state text,expected_message text DEFAULT NULL)
RETURNS void LANGUAGE plpgsql AS $$
BEGIN
 BEGIN
  EXECUTE stmt;
  RAISE EXCEPTION 'UNEXPECTED_WORKER_SUCCESS';
 EXCEPTION WHEN OTHERS THEN
  IF SQLSTATE<>expected_state OR (expected_message IS NOT NULL AND SQLERRM<>expected_message) THEN RAISE; END IF;
 END;
END $$;
INSERT INTO transcript_core.workspace_memberships(workspace_id,user_id,role) VALUES
 ('31000000-0000-4000-8000-000000000001','00000000-0000-0000-0000-000000001101','owner');
INSERT INTO transcript_core.outbound_worker_assignments_v1(workspace_id,worker_id,enabled)
 VALUES('31000000-0000-4000-8000-000000000001','31000000-0000-4000-8000-000000000009',true);
SELECT set_config('test.worker_revision',assignment_revision::text,true)
 FROM transcript_core.outbound_worker_assignments_v1;
SELECT set_config('test.producer_revision',outbound_authorization_revision::text,true)
 FROM transcript_core.workspace_memberships
 WHERE workspace_id='31000000-0000-4000-8000-000000000001'
 AND user_id='00000000-0000-0000-0000-000000001101';
SET LOCAL ROLE transcript_core_outbound_job_writer_v1;
INSERT INTO transcript_core.processing_jobs(id,workspace_id,job_type,source_asset_id,
 outbound_worker_id,outbound_assignment_revision,outbound_production_id,outbound_revision_id,outbound_profile_id,
 outbound_producer_id,outbound_producer_membership_revision,outbound_session_id,outbound_input_sha256)
VALUES ('31000000-0000-4000-8000-000000000008','31000000-0000-4000-8000-000000000001',
 'admit_private_audiobook','31000000-0000-4000-8000-000000000002',
 '31000000-0000-4000-8000-000000000009',current_setting('test.worker_revision')::uuid,
 '31000000-0000-4000-8000-000000000005','31000000-0000-4000-8000-000000000004',
 '31000000-0000-4000-8000-000000000006','00000000-0000-0000-0000-000000001101',
 current_setting('test.producer_revision')::uuid,'00000000-0000-0000-0000-000000002101',repeat('b',64));
RESET ROLE;
-- A superuser SET ROLE alone does not establish the expected session principal.
SET LOCAL ROLE transcript_core_moonwell_job_runtime_v1;
SELECT pg_temp.worker_deny('SELECT transcript_core_worker_v1.claim_next_v1(''31000000-0000-4000-8000-000000000001'')',
 '42501','OUTBOUND_PRINCIPAL_REQUIRED');
RESET ROLE;
SET LOCAL SESSION AUTHORIZATION transcript_core_moonwell_job_runtime_v1;
SELECT pg_temp.worker_deny('SELECT transcript_core_worker_v1.claim_next_v1(''31000000-0000-4000-8000-000000000001'')',
 '42501','OUTBOUND_PRINCIPAL_NOT_ASSIGNED');
RESET SESSION AUTHORIZATION;
INSERT INTO transcript_core.outbound_worker_principals_v1(principal_oid,worker_id)
 SELECT oid,'31000000-0000-4000-8000-000000000009' FROM pg_roles
 WHERE rolname='transcript_core_moonwell_job_runtime_v1';
SET LOCAL SESSION AUTHORIZATION transcript_core_moonwell_job_runtime_v1;
SELECT pg_temp.worker_deny('SELECT transcript_core_worker_v1.claim_next_v1(''00000000-0000-0000-0000-000000000002'')',
 '42501','OUTBOUND_PRINCIPAL_NOT_ASSIGNED');
DO $$
DECLARE r jsonb; w uuid:='31000000-0000-4000-8000-000000000001';
BEGIN
 r:=transcript_core_worker_v1.claim_next_v1(w);
 IF r IS NULL OR r->>'jobId' IS DISTINCT FROM '31000000-0000-4000-8000-000000000008'
 OR r->>'status' IS DISTINCT FROM 'processing' OR r->>'attempt' IS DISTINCT FROM '1'
 OR r->>'exportId' IS DISTINCT FROM repeat('b',64) OR r->'publication_approved' IS DISTINCT FROM 'false'::jsonb
 OR r->>'leaseId' IS NULL OR r ? 'producerSessionId'
 THEN RAISE EXCEPTION 'WORKER_CLAIM_RECEIPT_MISMATCH'; END IF;
 PERFORM set_config('test.worker_lease',r->>'leaseId',true);
 IF transcript_core_worker_v1.claim_next_v1(w) IS NOT NULL THEN RAISE EXCEPTION 'DOUBLE_CLAIM'; END IF;
 r:=transcript_core_worker_v1.heartbeat_v1(w,'31000000-0000-4000-8000-000000000008',1,
 current_setting('test.worker_lease')::uuid);
 IF r->>'leaseId' IS DISTINCT FROM current_setting('test.worker_lease') THEN
 RAISE EXCEPTION 'WORKER_HEARTBEAT_MISMATCH'; END IF;
 BEGIN
  PERFORM transcript_core_worker_v1.heartbeat_v1(w,'31000000-0000-4000-8000-000000000007',1,
   current_setting('test.worker_lease')::uuid);
  RAISE EXCEPTION 'LEGACY_JOB_ACCEPTED';
 EXCEPTION WHEN insufficient_privilege THEN IF SQLERRM<>'OUTBOUND_JOB_UNAVAILABLE' THEN RAISE; END IF; END;
 BEGIN
  PERFORM transcript_core_worker_v1.heartbeat_v1(w,'31000000-0000-4000-8000-000000000008',1,gen_random_uuid());
  RAISE EXCEPTION 'WRONG_LEASE_ACCEPTED';
 EXCEPTION WHEN sqlstate '22023' THEN IF SQLERRM<>'OUTBOUND_LEASE_DENIED' THEN RAISE; END IF; END;
END $$;
RESET SESSION AUTHORIZATION;
UPDATE transcript_core.workspace_memberships SET role='viewer'
 WHERE workspace_id='31000000-0000-4000-8000-000000000001' AND user_id='00000000-0000-0000-0000-000000001101';
SET LOCAL SESSION AUTHORIZATION transcript_core_moonwell_job_runtime_v1;
SELECT pg_temp.worker_deny('SELECT transcript_core_worker_v1.heartbeat_v1(''31000000-0000-4000-8000-000000000001'',''31000000-0000-4000-8000-000000000008'',1,current_setting(''test.worker_lease'')::uuid)',
 '42501','OUTBOUND_PRODUCER_NOT_CURRENT');
RESET SESSION AUTHORIZATION;
UPDATE transcript_core.workspace_memberships SET role='owner'
 WHERE workspace_id='31000000-0000-4000-8000-000000000001' AND user_id='00000000-0000-0000-0000-000000001101';
DO $$
DECLARE v uuid;
BEGIN
 SELECT outbound_authorization_revision INTO v FROM transcript_core.workspace_memberships
 WHERE workspace_id='31000000-0000-4000-8000-000000000001' AND user_id='00000000-0000-0000-0000-000000001101';
 IF v IS NOT DISTINCT FROM current_setting('test.producer_revision')::uuid THEN
  RAISE EXCEPTION 'PRODUCER_REVISION_RESURRECTED';
 END IF;
 UPDATE transcript_core.workspace_memberships SET outbound_authorization_revision=current_setting('test.producer_revision')::uuid
 WHERE workspace_id='31000000-0000-4000-8000-000000000001' AND user_id='00000000-0000-0000-0000-000000001101';
 IF NOT EXISTS(SELECT 1 FROM transcript_core.workspace_memberships
 WHERE workspace_id='31000000-0000-4000-8000-000000000001' AND user_id='00000000-0000-0000-0000-000000001101'
 AND outbound_authorization_revision=v) THEN RAISE EXCEPTION 'CALLER_REVISION_ACCEPTED'; END IF;
END $$;
SET LOCAL SESSION AUTHORIZATION transcript_core_moonwell_job_runtime_v1;
SELECT pg_temp.worker_deny('SELECT transcript_core_worker_v1.heartbeat_v1(''31000000-0000-4000-8000-000000000001'',''31000000-0000-4000-8000-000000000008'',1,current_setting(''test.worker_lease'')::uuid)',
 '42501','OUTBOUND_PRODUCER_NOT_CURRENT');
RESET SESSION AUTHORIZATION;
DELETE FROM transcript_core.workspace_memberships
 WHERE workspace_id='31000000-0000-4000-8000-000000000001' AND user_id='00000000-0000-0000-0000-000000001101';
INSERT INTO transcript_core.workspace_memberships(workspace_id,user_id,role,outbound_authorization_revision)
 VALUES('31000000-0000-4000-8000-000000000001','00000000-0000-0000-0000-000000001101','owner',current_setting('test.producer_revision')::uuid);
SET LOCAL SESSION AUTHORIZATION transcript_core_moonwell_job_runtime_v1;
SELECT pg_temp.worker_deny('SELECT transcript_core_worker_v1.heartbeat_v1(''31000000-0000-4000-8000-000000000001'',''31000000-0000-4000-8000-000000000008'',1,current_setting(''test.worker_lease'')::uuid)',
 '42501','OUTBOUND_PRODUCER_NOT_CURRENT');
RESET SESSION AUTHORIZATION;
UPDATE transcript_core.outbound_worker_assignments_v1 SET enabled=false;
SET LOCAL SESSION AUTHORIZATION transcript_core_moonwell_job_runtime_v1;
SELECT pg_temp.worker_deny('SELECT transcript_core_worker_v1.claim_next_v1(''31000000-0000-4000-8000-000000000001'')',
 '42501','OUTBOUND_PRINCIPAL_NOT_ASSIGNED');
RESET SESSION AUTHORIZATION;
UPDATE transcript_core.outbound_worker_assignments_v1 SET enabled=true;
SET LOCAL SESSION AUTHORIZATION transcript_core_moonwell_job_runtime_v1;
SELECT pg_temp.worker_deny('SELECT transcript_core_worker_v1.heartbeat_v1(''31000000-0000-4000-8000-000000000001'',''31000000-0000-4000-8000-000000000008'',1,current_setting(''test.worker_lease'')::uuid)',
 '42501','OUTBOUND_JOB_UNAVAILABLE');
RESET SESSION AUTHORIZATION;
DO $$
DECLARE r text; worker text:='transcript_core_moonwell_job_runtime_v1';
BEGIN
 IF EXISTS(SELECT 1 FROM pg_roles WHERE rolname=worker AND (rolcanlogin OR rolinherit OR rolbypassrls OR rolsuper))
 OR pg_has_role(worker,'transcript_core_outbound_job_writer_v1','SET')
 OR pg_has_role(worker,'transcript_core_private_callback_executor_v1','SET')
 OR has_table_privilege(worker,'transcript_core.processing_jobs','SELECT')
 OR has_table_privilege(worker,'transcript_core.outbound_worker_principals_v1','SELECT')
 OR has_function_privilege(worker,'transcript_core.apply_outbound_job_lease_v1(uuid,text,uuid,integer,uuid)','EXECUTE')
 THEN RAISE EXCEPTION 'WORKER_PRIVILEGE_TOO_BROAD'; END IF;
 FOREACH r IN ARRAY ARRAY['anon','authenticated','service_role','transcript_core_private_callback_runtime_v1','transcript_core_private_callback_executor_v1'] LOOP
  IF has_schema_privilege(r,'transcript_core_worker_v1','USAGE')
  OR has_function_privilege(r,'transcript_core_worker_v1.claim_next_v1(uuid)','EXECUTE')
  OR has_function_privilege(r,'transcript_core_worker_v1.heartbeat_v1(uuid,uuid,integer,uuid)','EXECUTE')
  THEN RAISE EXCEPTION 'UNEXPECTED_WORKER_ENTRY: %',r; END IF;
 END LOOP;
END $$;
ROLLBACK;
SELECT 'OUTBOUND_WORKER_PRINCIPAL_PASS: session identity, claim, heartbeat, producer downgrade/restore and delete/reinsert denial, revision tampering denial, assignment revision, ACLs; NOLOGIN' AS result;
