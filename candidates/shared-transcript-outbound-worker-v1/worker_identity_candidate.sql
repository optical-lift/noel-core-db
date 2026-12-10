-- HELD: fixed outbound worker principal, identity and acquisition boundary.
-- NOLOGIN throughout this tranche. No credential, host enrollment or live grant.
-- Physical custody and actual password-authenticated clone proof are separate.
BEGIN;
CREATE ROLE transcript_core_moonwell_job_runtime_v1
 NOLOGIN NOINHERIT NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS;
CREATE SCHEMA transcript_core_worker_v1;
REVOKE ALL ON SCHEMA transcript_core_worker_v1 FROM PUBLIC,anon,authenticated,service_role,
 transcript_core_private_callback_runtime_v1,transcript_core_private_callback_executor_v1;
GRANT USAGE ON SCHEMA transcript_core_worker_v1 TO transcript_core_moonwell_job_runtime_v1;
-- Enrollment is a private owner operation; no rows installed by candidate.
-- OID binds the actual principal, not merely a role name that may be recreated.
CREATE TABLE transcript_core.outbound_worker_principals_v1 (
 principal_oid oid PRIMARY KEY,
 worker_id uuid NOT NULL UNIQUE
);
ALTER TABLE transcript_core.outbound_worker_principals_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON transcript_core.outbound_worker_principals_v1 FROM PUBLIC,anon,authenticated,service_role,
 transcript_core_private_callback_runtime_v1,transcript_core_private_callback_executor_v1,
 transcript_core_moonwell_job_runtime_v1,transcript_core_outbound_job_writer_v1;
CREATE FUNCTION transcript_core.require_moonwell_worker_context_v1(p_workspace uuid)
RETURNS TABLE(worker_id uuid,assignment_revision uuid)
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog AS $context$
BEGIN
 IF session_user <> 'transcript_core_moonwell_job_runtime_v1' THEN
  RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='OUTBOUND_PRINCIPAL_REQUIRED';
 END IF;
 RETURN QUERY SELECT a.worker_id,a.assignment_revision
 FROM transcript_core.outbound_worker_principals_v1 e
 JOIN pg_roles r ON r.oid=e.principal_oid
 JOIN transcript_core.outbound_worker_assignments_v1 a ON a.worker_id=e.worker_id
 WHERE r.rolname=session_user AND a.workspace_id=p_workspace AND a.enabled IS TRUE
 FOR SHARE OF e,a;
 IF NOT FOUND THEN
  RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='OUTBOUND_PRINCIPAL_NOT_ASSIGNED';
 END IF;
END $context$;
REVOKE ALL ON FUNCTION transcript_core.require_moonwell_worker_context_v1(uuid)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1,
 transcript_core_private_callback_executor_v1,transcript_core_moonwell_job_runtime_v1;
GRANT EXECUTE ON FUNCTION transcript_core.require_moonwell_worker_context_v1(uuid)
 TO transcript_core_outbound_job_writer_v1;

-- Current persisted producer eligibility, not JWT issuance or signed delegation.
-- A separate genuine signed producer session is required for native completion.
CREATE FUNCTION transcript_core.require_outbound_producer_current_v1(p_workspace uuid,p_user uuid,p_session uuid,p_membership_revision uuid)
RETURNS void LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog AS $producer$
BEGIN
 PERFORM 1 FROM auth.users u JOIN auth.sessions s ON s.user_id=u.id
 JOIN transcript_core.workspace_memberships m ON m.user_id=u.id
 WHERE u.id=p_user AND s.id=p_session AND m.workspace_id=p_workspace
 AND m.role IN ('owner','editor') AND m.outbound_authorization_revision=p_membership_revision
 AND u.is_anonymous IS FALSE
 AND u.deleted_at IS NULL AND u.email_confirmed_at IS NOT NULL
 AND (u.banned_until IS NULL OR u.banned_until<=clock_timestamp())
 AND (s.not_after IS NULL OR s.not_after>clock_timestamp()) FOR SHARE OF u,s,m;
 IF NOT FOUND THEN
  RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='OUTBOUND_PRODUCER_NOT_CURRENT';
 END IF;
END $producer$;
REVOKE ALL ON FUNCTION transcript_core.require_outbound_producer_current_v1(uuid,uuid,uuid,uuid)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1,
 transcript_core_private_callback_executor_v1,transcript_core_moonwell_job_runtime_v1;
GRANT EXECUTE ON FUNCTION transcript_core.require_outbound_producer_current_v1(uuid,uuid,uuid,uuid)
 TO transcript_core_outbound_job_writer_v1;

CREATE FUNCTION transcript_core_worker_v1.claim_next_v1(p_workspace uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog AS $claim$
DECLARE ctx record; j transcript_core.processing_jobs%ROWTYPE; receipt jsonb;
BEGIN
 SELECT * INTO STRICT ctx FROM transcript_core.require_moonwell_worker_context_v1(p_workspace);
 -- Do not let a stale producer obstruct later eligible work. The
 -- inner subtransaction releases the candidate row lock on the exact
 -- producer denial. Other errors propagate; no job is silently rewritten.
 FOR j IN SELECT * FROM transcript_core.processing_jobs
 WHERE workspace_id=p_workspace AND job_type='admit_private_audiobook'
 AND outbound_worker_id=ctx.worker_id AND outbound_assignment_revision=ctx.assignment_revision
 AND attempt<3 AND (status='queued' OR
 (status='failed_retryable' AND outbound_retry_at<=clock_timestamp()) OR
 (status='processing' AND outbound_lease_expires_at<=clock_timestamp()))
 ORDER BY created_at,id LOOP
  BEGIN
   SELECT * INTO j FROM transcript_core.processing_jobs q
   WHERE q.id=j.id AND q.workspace_id=p_workspace AND q.job_type='admit_private_audiobook'
   AND q.outbound_worker_id=ctx.worker_id AND q.outbound_assignment_revision=ctx.assignment_revision
   AND q.attempt<3 AND (q.status='queued' OR
   (q.status='failed_retryable' AND q.outbound_retry_at<=clock_timestamp()) OR
   (q.status='processing' AND q.outbound_lease_expires_at<=clock_timestamp()))
   FOR UPDATE SKIP LOCKED;
   IF NOT FOUND THEN CONTINUE; END IF;
   PERFORM transcript_core.require_outbound_producer_current_v1(j.workspace_id,j.outbound_producer_id,j.outbound_session_id,j.outbound_producer_membership_revision);
   receipt:=transcript_core.apply_outbound_job_lease_v1(j.id,'claim',ctx.worker_id,j.attempt,NULL);
   RETURN receipt||jsonb_build_object('workspaceId',j.workspace_id,'productionId',j.outbound_production_id,
   'manuscriptRevisionId',j.outbound_revision_id,'sourceAssetId',j.source_asset_id,
   'profileId',j.outbound_profile_id,'exportId',j.outbound_input_sha256,'publication_approved',false);
  EXCEPTION WHEN insufficient_privilege THEN
   IF SQLERRM<>'OUTBOUND_PRODUCER_NOT_CURRENT' THEN RAISE; END IF;
  END;
 END LOOP;
 RETURN NULL;
END $claim$;
ALTER FUNCTION transcript_core_worker_v1.claim_next_v1(uuid) OWNER TO transcript_core_outbound_job_writer_v1;
REVOKE ALL ON FUNCTION transcript_core_worker_v1.claim_next_v1(uuid)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1,
 transcript_core_private_callback_executor_v1;
GRANT EXECUTE ON FUNCTION transcript_core_worker_v1.claim_next_v1(uuid) TO transcript_core_moonwell_job_runtime_v1;

CREATE FUNCTION transcript_core_worker_v1.heartbeat_v1(p_workspace uuid,p_job uuid,p_attempt integer,p_lease uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog AS $heartbeat$
DECLARE ctx record; j transcript_core.processing_jobs%ROWTYPE;
BEGIN
 SELECT * INTO STRICT ctx FROM transcript_core.require_moonwell_worker_context_v1(p_workspace);
 SELECT * INTO j FROM transcript_core.processing_jobs WHERE id=p_job AND workspace_id=p_workspace
 AND job_type='admit_private_audiobook' AND outbound_worker_id=ctx.worker_id
 AND outbound_assignment_revision=ctx.assignment_revision FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='OUTBOUND_JOB_UNAVAILABLE'; END IF;
 PERFORM transcript_core.require_outbound_producer_current_v1(j.workspace_id,j.outbound_producer_id,j.outbound_session_id,j.outbound_producer_membership_revision);
 RETURN transcript_core.apply_outbound_job_lease_v1(j.id,'heartbeat',ctx.worker_id,p_attempt,p_lease);
END $heartbeat$;
ALTER FUNCTION transcript_core_worker_v1.heartbeat_v1(uuid,uuid,integer,uuid) OWNER TO transcript_core_outbound_job_writer_v1;
REVOKE ALL ON FUNCTION transcript_core_worker_v1.heartbeat_v1(uuid,uuid,integer,uuid)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1,
 transcript_core_private_callback_executor_v1;
GRANT EXECUTE ON FUNCTION transcript_core_worker_v1.heartbeat_v1(uuid,uuid,integer,uuid) TO transcript_core_moonwell_job_runtime_v1;
COMMIT;
