-- Disposable PG17 only. Committed fictional rows for independent connections.
BEGIN;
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
INSERT INTO transcript_core.outbound_worker_principals_v1(principal_oid,worker_id)
 SELECT oid,'31000000-0000-4000-8000-000000000009' FROM pg_roles
 WHERE rolname='transcript_core_moonwell_job_runtime_v1';
COMMIT;
