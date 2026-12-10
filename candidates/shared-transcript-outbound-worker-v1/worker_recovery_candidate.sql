-- HELD recovery operations. No new runtime login, enrollment or credential.
BEGIN;
CREATE FUNCTION transcript_core_worker_v1.report_failure_v1(
 p_workspace uuid,p_job uuid,p_attempt integer,p_lease uuid,p_retryable boolean
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog AS $failure$
DECLARE ctx record; j transcript_core.processing_jobs%ROWTYPE;
BEGIN
 IF p_retryable IS NULL THEN RAISE EXCEPTION USING ERRCODE='22023',MESSAGE='OUTBOUND_FAILURE_KIND_REQUIRED'; END IF;
 SELECT * INTO STRICT ctx FROM transcript_core.require_moonwell_worker_context_v1(p_workspace);
 SELECT * INTO j FROM transcript_core.processing_jobs
 WHERE id=p_job AND workspace_id=p_workspace AND job_type='admit_private_audiobook'
 AND outbound_worker_id=ctx.worker_id AND outbound_assignment_revision=ctx.assignment_revision FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='OUTBOUND_JOB_UNAVAILABLE'; END IF;
 PERFORM transcript_core.require_outbound_producer_current_v1(j.workspace_id,j.outbound_producer_id,j.outbound_session_id,j.outbound_producer_membership_revision);
 RETURN transcript_core.apply_outbound_job_lease_v1(j.id,
  CASE WHEN p_retryable THEN 'fail_retry' ELSE 'fail_terminal' END,
  ctx.worker_id,p_attempt,p_lease);
END $failure$;
ALTER FUNCTION transcript_core_worker_v1.report_failure_v1(uuid,uuid,integer,uuid,boolean)
 OWNER TO transcript_core_outbound_job_writer_v1;
REVOKE ALL ON FUNCTION transcript_core_worker_v1.report_failure_v1(uuid,uuid,integer,uuid,boolean)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1,transcript_core_private_callback_executor_v1;
GRANT EXECUTE ON FUNCTION transcript_core_worker_v1.report_failure_v1(uuid,uuid,integer,uuid,boolean)
 TO transcript_core_moonwell_job_runtime_v1;

-- Scoped cleanup only; no caller-supplied target, worker, status or lease.
-- Producer eligibility is not required to clear an exhausted expired lease.
CREATE FUNCTION transcript_core_worker_v1.reap_next_exhausted_v1(p_workspace uuid)
 RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog AS $reap$
DECLARE ctx record; j transcript_core.processing_jobs%ROWTYPE;
BEGIN
 SELECT * INTO STRICT ctx FROM transcript_core.require_moonwell_worker_context_v1(p_workspace);
 SELECT * INTO j FROM transcript_core.processing_jobs
 WHERE workspace_id=p_workspace AND job_type='admit_private_audiobook'
 AND outbound_worker_id=ctx.worker_id AND outbound_assignment_revision=ctx.assignment_revision
 AND status='processing' AND attempt=3 AND outbound_lease_expires_at<=clock_timestamp()
 ORDER BY outbound_lease_expires_at,id LIMIT 1 FOR UPDATE SKIP LOCKED;
 IF NOT FOUND THEN RETURN NULL; END IF;
 RETURN transcript_core.apply_outbound_job_lease_v1(j.id,'reap_exhausted',NULL,3,NULL);
END $reap$;
ALTER FUNCTION transcript_core_worker_v1.reap_next_exhausted_v1(uuid)
 OWNER TO transcript_core_outbound_job_writer_v1;
REVOKE ALL ON FUNCTION transcript_core_worker_v1.reap_next_exhausted_v1(uuid)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1,transcript_core_private_callback_executor_v1;
GRANT EXECUTE ON FUNCTION transcript_core_worker_v1.reap_next_exhausted_v1(uuid)
 TO transcript_core_moonwell_job_runtime_v1;

-- Owner-maintenance seam for exhausted jobs whose assignment was revoked.
-- No runtime grant; distinct from producer-facing cancellation/reauthorization.
CREATE FUNCTION transcript_core.reap_outbound_exhausted_internal_v1(p_job uuid)
 RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog AS $owner$
BEGIN
 RETURN transcript_core.apply_outbound_job_lease_v1(p_job,'reap_exhausted',NULL,3,NULL);
END $owner$;
ALTER FUNCTION transcript_core.reap_outbound_exhausted_internal_v1(uuid)
 OWNER TO transcript_core_outbound_job_writer_v1;
REVOKE ALL ON FUNCTION transcript_core.reap_outbound_exhausted_internal_v1(uuid)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1,
 transcript_core_private_callback_executor_v1,transcript_core_moonwell_job_runtime_v1;
GRANT EXECUTE ON FUNCTION transcript_core.reap_outbound_exhausted_internal_v1(uuid) TO postgres;
COMMIT;
