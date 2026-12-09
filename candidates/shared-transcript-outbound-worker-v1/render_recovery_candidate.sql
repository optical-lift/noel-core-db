-- HELD B4c-3b-2c-2: versioned pre-render failure and completion recovery.
-- No runtime grants, actual enrollment, voice authorization or new job ledger.
BEGIN;
CREATE FUNCTION transcript_core_worker_v1.report_render_failure_v1(
 p_workspace uuid,p_job uuid,p_attempt integer,p_lease uuid,p_input_sha text,p_retryable boolean
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog AS $failure$
DECLARE ctx record; j transcript_core.processing_jobs%ROWTYPE; r jsonb;
BEGIN
 IF p_retryable IS NULL OR p_input_sha IS NULL OR p_input_sha !~ '^[0-9a-f]{64}$'
 THEN RAISE EXCEPTION USING ERRCODE='22023',MESSAGE='EXACT_RENDER_FAILURE_REQUIRED'; END IF;
 SELECT * INTO STRICT ctx FROM transcript_core.require_moonwell_worker_context_v1(p_workspace);
 SELECT * INTO j FROM transcript_core.processing_jobs WHERE id=p_job AND workspace_id=p_workspace
 AND job_type='admit_private_audiobook' AND outbound_render_input_descriptor IS NOT NULL
 AND outbound_render_input_sha256=p_input_sha AND outbound_worker_id=ctx.worker_id
 AND outbound_assignment_revision=ctx.assignment_revision;
 IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='OUTBOUND_JOB_UNAVAILABLE'; END IF;
 -- Relinquishing an existing lease needs current producer/assignment but not
 -- continued voice use. A retry is not a new dispatch; claim rechecks admission.
 PERFORM transcript_core.require_outbound_producer_current_v1(j.workspace_id,j.outbound_producer_id,
 j.outbound_session_id,j.outbound_producer_membership_revision);
 r:=transcript_core.apply_outbound_job_lease_v1(j.id,
 CASE WHEN p_retryable THEN 'fail_retry' ELSE 'fail_terminal' END,ctx.worker_id,p_attempt,p_lease);
 RETURN r||jsonb_build_object('contractVersion','transcript_core_outbound_render_failure_v1',
 'workspaceId',j.workspace_id,'productionId',j.outbound_production_id,'manuscriptRevisionId',j.outbound_revision_id,
 'sourceAssetId',j.source_asset_id,'profileId',j.outbound_profile_id,'inputSha256',j.outbound_render_input_sha256,
 'dispatch_approved',false,'publication_approved',false);
END $failure$;
ALTER FUNCTION transcript_core_worker_v1.report_render_failure_v1(uuid,uuid,integer,uuid,text,boolean)
 OWNER TO transcript_core_outbound_job_writer_v1;
REVOKE ALL ON FUNCTION transcript_core_worker_v1.report_render_failure_v1(uuid,uuid,integer,uuid,text,boolean)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1,
 transcript_core_private_callback_executor_v1,transcript_core_moonwell_job_runtime_v1;

-- Recover a historical commit by exact input AND journaled output proposal
-- digest. An active uncommitted claim has no canonical output yet; NULL
-- expected output is allowed only for that state. No mutation or renewal.
CREATE FUNCTION transcript_core_worker_v1.recover_render_completion_v1(
 p_workspace uuid,p_job uuid,p_attempt integer,p_lease uuid,p_input_sha text,p_output_sha text
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog AS $recover$
DECLARE ctx record; j transcript_core.processing_jobs%ROWTYPE; base jsonb;
BEGIN
 IF p_workspace IS NULL OR p_job IS NULL OR p_attempt IS NULL OR p_attempt NOT BETWEEN 1 AND 3
 OR p_lease IS NULL OR p_input_sha IS NULL OR p_input_sha !~ '^[0-9a-f]{64}$'
 OR (p_output_sha IS NOT NULL AND p_output_sha !~ '^[0-9a-f]{64}$')
 THEN RAISE EXCEPTION USING ERRCODE='22023',MESSAGE='EXACT_RENDER_RECOVERY_REQUIRED'; END IF;
 SELECT * INTO STRICT ctx FROM transcript_core.require_moonwell_worker_context_v1(p_workspace);
 SELECT * INTO j FROM transcript_core.processing_jobs WHERE id=p_job AND workspace_id=p_workspace
 AND job_type='admit_private_audiobook' AND outbound_render_input_descriptor IS NOT NULL
 AND outbound_render_input_sha256=p_input_sha AND outbound_worker_id=ctx.worker_id
 AND outbound_assignment_revision=ctx.assignment_revision AND attempt=p_attempt;
 IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='OUTBOUND_RENDER_RECOVERY_UNAVAILABLE'; END IF;
 IF j.status='processing' THEN
  IF j.outbound_lease_id IS DISTINCT FROM p_lease OR j.outbound_lease_expires_at<=clock_timestamp()
  THEN RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='OUTBOUND_RENDER_RECOVERY_UNAVAILABLE'; END IF;
  -- Before locking job, use the same admission/source checks as heartbeat.
  -- A race with completion can conservatively deny; retry exact recovery,
  -- never regenerate on denial.
  PERFORM transcript_core.require_render_dispatch_admission_v1(j.id);
  PERFORM transcript_core.require_render_source_current_v1(j.id);
 END IF;
 PERFORM transcript_core.require_outbound_producer_current_v1(j.workspace_id,j.outbound_producer_id,
 j.outbound_session_id,j.outbound_producer_membership_revision);
 SELECT * INTO j FROM transcript_core.processing_jobs WHERE id=p_job AND workspace_id=p_workspace
 AND job_type='admit_private_audiobook' AND outbound_render_input_descriptor IS NOT NULL
 AND outbound_render_input_sha256=p_input_sha AND outbound_worker_id=ctx.worker_id
 AND outbound_assignment_revision=ctx.assignment_revision AND attempt=p_attempt FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='OUTBOUND_RENDER_RECOVERY_UNAVAILABLE'; END IF;
 base:=jsonb_build_object('contractVersion','transcript_core_outbound_render_completion_recovery_v1',
 'workspaceId',j.workspace_id,'jobId',j.id,'productionId',j.outbound_production_id,'manuscriptRevisionId',j.outbound_revision_id,
 'sourceAssetId',j.source_asset_id,'profileId',j.outbound_profile_id,'inputSha256',j.outbound_render_input_sha256,
 'attempt',j.attempt,'dispatch_approved',false,'publication_approved',false);
 IF j.status='ready' AND p_output_sha IS NOT NULL AND j.outbound_render_output_sha256=p_output_sha
 AND j.outbound_completed_lease_sha256=encode(sha256(convert_to(p_lease::text,'UTF8')),'hex') THEN
  -- Historical receipt only; does not authorize new generation, playback,
  -- publication or current Storage availability. Voice admission may expire
  -- after success; current producer and assignment still required.
  RETURN base||jsonb_build_object('state','committed','outputSha256',j.outbound_render_output_sha256,
   'outputProposal',j.outbound_render_output_proposal,'completionReceipt',j.outbound_completion_receipt);
 ELSIF j.status='processing' AND j.outbound_lease_id=p_lease AND j.outbound_lease_expires_at>clock_timestamp()
 AND j.outbound_render_output_proposal IS NULL AND j.outbound_render_output_sha256 IS NULL
 AND j.outbound_completion_receipt IS NULL THEN
  PERFORM transcript_core.require_render_dispatch_admission_v1(j.id);
  RETURN base||jsonb_build_object('state','not_committed','outputSha256',NULL,
   'outputProposal',NULL,'completionReceipt',NULL);
 ELSE RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='OUTBOUND_RENDER_RECOVERY_UNAVAILABLE'; END IF;
END $recover$;
ALTER FUNCTION transcript_core_worker_v1.recover_render_completion_v1(uuid,uuid,integer,uuid,text,text)
 OWNER TO transcript_core_outbound_job_writer_v1;
REVOKE ALL ON FUNCTION transcript_core_worker_v1.recover_render_completion_v1(uuid,uuid,integer,uuid,text,text)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1,
 transcript_core_private_callback_executor_v1,transcript_core_moonwell_job_runtime_v1;
COMMIT;
