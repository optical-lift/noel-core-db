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

-- HELD B4c-3b-4b: exact same-row review hold and historical recovery.
-- Existing partially_processed enum is scoped by the outbound constraint.
-- No human selection admission or resume path yet; never a completion.
BEGIN;
ALTER TABLE transcript_core.processing_jobs
 ADD COLUMN outbound_review_evidence_sha256 text,
 ADD COLUMN outbound_review_lease_sha256 text,
 ADD COLUMN outbound_review_attempt integer,
 ADD COLUMN outbound_review_requested_at timestamptz,
 DROP CONSTRAINT processing_jobs_outbound_scope_v1,
 ADD CONSTRAINT processing_jobs_outbound_scope_v1 CHECK (
  CASE WHEN job_type='admit_private_audiobook' THEN
    source_asset_id IS NOT NULL AND outbound_worker_id IS NOT NULL
    AND outbound_assignment_revision IS NOT NULL
    AND outbound_production_id IS NOT NULL AND outbound_revision_id IS NOT NULL
    AND outbound_profile_id IS NOT NULL AND outbound_producer_id IS NOT NULL
    AND outbound_producer_membership_revision IS NOT NULL
    AND outbound_session_id IS NOT NULL
    AND ((outbound_input_sha256 IS NOT NULL AND outbound_input_sha256 ~ '^[0-9a-f]{64}$'
          AND outbound_render_input_sha256 IS NULL AND outbound_render_input_descriptor IS NULL)
      OR (outbound_input_sha256 IS NULL AND outbound_render_input_sha256 IS NOT NULL
          AND outbound_render_input_sha256 ~ '^[0-9a-f]{64}$'
          AND outbound_render_input_descriptor IS NOT NULL
          AND jsonb_typeof(outbound_render_input_descriptor)='object'
          AND outbound_render_input_descriptor->>'schema' IS NOT DISTINCT FROM 'transcript_core_outbound_render_input_v1'
          AND outbound_render_input_descriptor->'publication_approved' IS NOT DISTINCT FROM 'false'::jsonb
          AND outbound_render_input_descriptor->>'workspaceId' IS NOT DISTINCT FROM workspace_id::text
          AND outbound_render_input_descriptor->>'productionId' IS NOT DISTINCT FROM outbound_production_id::text
          AND outbound_render_input_descriptor->>'manuscriptRevisionId' IS NOT DISTINCT FROM outbound_revision_id::text
          AND outbound_render_input_descriptor->>'sourceAssetId' IS NOT DISTINCT FROM source_asset_id::text
          AND outbound_render_input_descriptor->>'profileId' IS NOT DISTINCT FROM outbound_profile_id::text
          ))
    AND queue_name IS NULL AND queue_message_id IS NULL
    AND provider IS NULL AND provider_model IS NULL AND error_message IS NULL
    AND attempt BETWEEN 0 AND 3
    AND CASE status::text
      WHEN 'queued' THEN attempt=0 AND outbound_lease_id IS NULL
        AND outbound_lease_expires_at IS NULL AND outbound_retry_at IS NULL
        AND outbound_cancelled_at IS NULL AND error_code IS NULL
      WHEN 'processing' THEN attempt BETWEEN 1 AND 3
        AND outbound_lease_id IS NOT NULL AND outbound_lease_expires_at IS NOT NULL
        AND isfinite(outbound_lease_expires_at) AND outbound_retry_at IS NULL
        AND outbound_cancelled_at IS NULL AND error_code IS NULL
      WHEN 'partially_processed' THEN outbound_render_input_descriptor IS NOT NULL
        AND attempt BETWEEN 1 AND 3 AND outbound_lease_id IS NULL
        AND outbound_lease_expires_at IS NULL AND outbound_retry_at IS NULL
        AND outbound_cancelled_at IS NULL AND error_code IS NULL
        AND claimed_at IS NULL AND heartbeat_at IS NULL AND finished_at IS NULL
        AND outbound_review_evidence_sha256 IS NOT NULL
      WHEN 'failed_retryable' THEN attempt BETWEEN 1 AND 2
        AND outbound_lease_id IS NULL AND outbound_lease_expires_at IS NULL
        AND outbound_retry_at IS NOT NULL AND isfinite(outbound_retry_at)
        AND outbound_cancelled_at IS NULL AND error_code IS NOT DISTINCT FROM 'RETRY_PENDING'
      WHEN 'failed_terminal' THEN outbound_lease_id IS NULL
        AND outbound_lease_expires_at IS NULL AND outbound_retry_at IS NULL
        AND error_code IS NOT NULL AND
        ((error_code='OWNER_CANCELLED' AND outbound_cancelled_at IS NOT NULL AND isfinite(outbound_cancelled_at))
          OR (attempt BETWEEN 1 AND 3 AND outbound_cancelled_at IS NULL
              AND error_code IN ('TERMINAL_FAILURE','ATTEMPTS_EXHAUSTED')))
      WHEN 'ready' THEN attempt BETWEEN 1 AND 3 AND outbound_lease_id IS NULL
        AND outbound_lease_expires_at IS NULL AND outbound_retry_at IS NULL
        AND outbound_cancelled_at IS NULL AND error_code IS NULL AND finished_at IS NOT NULL
      ELSE false
    END
  ELSE
    outbound_worker_id IS NULL AND outbound_assignment_revision IS NULL AND outbound_production_id IS NULL
    AND outbound_revision_id IS NULL AND outbound_profile_id IS NULL
    AND outbound_producer_id IS NULL AND outbound_producer_membership_revision IS NULL AND outbound_session_id IS NULL
    AND outbound_input_sha256 IS NULL AND outbound_render_input_sha256 IS NULL
    AND outbound_render_input_descriptor IS NULL AND outbound_lease_id IS NULL
    AND outbound_lease_expires_at IS NULL AND outbound_retry_at IS NULL
    AND outbound_cancelled_at IS NULL
  END);

ALTER TABLE transcript_core.processing_jobs ADD CONSTRAINT processing_jobs_outbound_review_v1 CHECK (
 CASE WHEN outbound_review_evidence_sha256 IS NULL THEN
  outbound_review_lease_sha256 IS NULL AND outbound_review_attempt IS NULL AND outbound_review_requested_at IS NULL
  AND NOT (job_type='admit_private_audiobook' AND status='partially_processed')
 ELSE
  job_type='admit_private_audiobook' AND outbound_render_input_descriptor IS NOT NULL
  AND outbound_review_evidence_sha256 ~ '^[0-9a-f]{64}$'
  AND outbound_review_lease_sha256 IS NOT NULL AND outbound_review_lease_sha256 ~ '^[0-9a-f]{64}$'
  AND outbound_review_attempt IS NOT NULL AND outbound_review_attempt=attempt AND attempt BETWEEN 1 AND 3
  AND outbound_review_requested_at IS NOT NULL AND isfinite(outbound_review_requested_at)
  AND (status='partially_processed' OR (status='failed_terminal' AND outbound_cancelled_at IS NOT NULL))
 END);
-- Only the existing private writer can mutate the canonical outbound row.
-- Once written, the checkpoint cannot be replaced or removed.
CREATE FUNCTION transcript_core.guard_outbound_review_checkpoint_v1()
 RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $guard$
BEGIN
 IF TG_OP='INSERT' THEN
  IF NEW.outbound_review_evidence_sha256 IS NOT NULL THEN
   RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='OUTBOUND_REVIEW_INITIAL_STATE_REQUIRED';
  END IF;
 ELSIF OLD.outbound_review_evidence_sha256 IS NOT NULL THEN
  IF (NEW.outbound_review_evidence_sha256,NEW.outbound_review_lease_sha256,
      NEW.outbound_review_attempt,NEW.outbound_review_requested_at)
    IS DISTINCT FROM (OLD.outbound_review_evidence_sha256,OLD.outbound_review_lease_sha256,
      OLD.outbound_review_attempt,OLD.outbound_review_requested_at)
  THEN RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='OUTBOUND_REVIEW_CHECKPOINT_IMMUTABLE'; END IF;
 ELSIF NEW.outbound_review_evidence_sha256 IS NOT NULL THEN
  IF OLD.status<>'processing' OR NEW.status<>'partially_processed'
   OR OLD.outbound_render_input_descriptor IS NULL
   OR OLD.outbound_lease_id IS NULL OR OLD.outbound_lease_expires_at<=clock_timestamp()
   OR NEW.outbound_review_lease_sha256 IS DISTINCT FROM encode(sha256(convert_to(OLD.outbound_lease_id::text,'UTF8')),'hex')
   OR NEW.outbound_review_attempt IS DISTINCT FROM OLD.attempt
  THEN RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='OUTBOUND_REVIEW_TRANSITION_REQUIRED'; END IF;
 END IF;
 RETURN NEW;
END $guard$;
REVOKE ALL ON FUNCTION transcript_core.guard_outbound_review_checkpoint_v1()
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1,
 transcript_core_private_callback_executor_v1,transcript_core_moonwell_job_runtime_v1;
CREATE TRIGGER processing_jobs_review_checkpoint_guard_v1 BEFORE INSERT OR UPDATE ON transcript_core.processing_jobs
 FOR EACH ROW EXECUTE FUNCTION transcript_core.guard_outbound_review_checkpoint_v1();
GRANT UPDATE(outbound_review_evidence_sha256,outbound_review_lease_sha256,
 outbound_review_attempt,outbound_review_requested_at) ON transcript_core.processing_jobs
 TO transcript_core_outbound_job_writer_v1;

CREATE OR REPLACE FUNCTION transcript_core.apply_outbound_job_lease_v1(
 p_job uuid,p_operation text,p_worker uuid,p_expected_attempt integer,p_lease uuid
) RETURNS jsonb LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $apply$
DECLARE
 j transcript_core.processing_jobs%ROWTYPE;
 r record;
 t timestamptz;
 token uuid;
 logical_status text;
BEGIN
 IF current_user <> 'transcript_core_outbound_job_writer_v1' THEN
   RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='OUTBOUND_JOB_WRITER_REQUIRED';
 END IF;
 -- Review hold/resume must never be selected through the generic primitive.
 IF p_operation IN ('hold_review','resume_review') THEN
  RAISE EXCEPTION USING ERRCODE='22023',MESSAGE='OUTBOUND_OPERATION_UNSUPPORTED';
 END IF;
 SELECT * INTO j FROM transcript_core.processing_jobs
 WHERE id=p_job AND job_type='admit_private_audiobook' FOR UPDATE;
 IF NOT FOUND THEN
   RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='OUTBOUND_JOB_UNAVAILABLE';
 END IF;
 IF p_operation IN ('claim','heartbeat','assert_current','fail_retry','fail_terminal') THEN
   PERFORM transcript_core.require_outbound_assignment_revision_v1(
    j.workspace_id,j.outbound_worker_id,j.outbound_assignment_revision);
 END IF;
 IF j.outbound_render_input_descriptor IS NOT NULL AND p_operation IN ('claim','heartbeat','assert_current') THEN
   PERFORM transcript_core.require_render_dispatch_admission_v1(j.id);
 END IF;
 t:=clock_timestamp(); -- after row and assignment/admission locks
 logical_status:=CASE WHEN j.outbound_cancelled_at IS NOT NULL THEN 'cancelled' WHEN j.status='partially_processed' AND j.outbound_review_evidence_sha256 IS NOT NULL THEN 'awaiting_review' ELSE j.status::text END;
 IF p_operation='claim' THEN
   IF p_lease IS NOT NULL THEN
     RAISE EXCEPTION USING ERRCODE='22023',MESSAGE='CLAIM_TOKEN_MUST_BE_SERVER_GENERATED';
   END IF;
   token:=gen_random_uuid();
 ELSE
   token:=p_lease;
 END IF;
 SELECT * INTO STRICT r FROM transcript_core.outbound_lease_transition_v1(
 logical_status,j.attempt,j.outbound_worker_id,j.outbound_lease_id,
 j.outbound_lease_expires_at,j.outbound_retry_at,p_operation,p_worker,p_expected_attempt,token,t);

 IF p_operation<>'assert_current' THEN
   UPDATE transcript_core.processing_jobs SET
    status=(CASE WHEN r.next_status='cancelled' THEN 'failed_terminal' ELSE r.next_status END)::transcript_core.processing_job_status,
    attempt=r.next_attempt,
    outbound_lease_id=r.next_lease,
    outbound_lease_expires_at=r.next_expires,
    outbound_retry_at=r.next_retry_at,
    outbound_cancelled_at=CASE WHEN r.next_status='cancelled' THEN t ELSE NULL END,
    claimed_at=CASE WHEN p_operation='claim' THEN t WHEN r.next_status='processing' THEN j.claimed_at ELSE NULL END,
    heartbeat_at=CASE WHEN p_operation IN ('claim','heartbeat') THEN t ELSE NULL END,
    started_at=CASE WHEN p_operation='claim' THEN coalesce(j.started_at,t) ELSE j.started_at END,
    finished_at=CASE WHEN r.next_status IN ('cancelled','failed_terminal') THEN t ELSE NULL END,
    error_code=r.reason
   WHERE id=j.id;
 END IF;
 RETURN jsonb_build_object('jobId',j.id,'status',r.next_status,'attempt',r.next_attempt,
  'leaseId',r.next_lease,'leaseExpiresAt',r.next_expires,'retryAt',r.next_retry_at,'reason',r.reason);
END $apply$;

-- Private historical receipt contains no manuscript, performance bytes, or token.
CREATE FUNCTION transcript_core.outbound_review_receipt_v1(j transcript_core.processing_jobs)
 RETURNS jsonb LANGUAGE sql STABLE SECURITY INVOKER SET search_path=pg_catalog AS $receipt$
 SELECT jsonb_build_object('contractVersion','transcript_core_outbound_review_hold_v1',
  'workspaceId',j.workspace_id,'jobId',j.id,'productionId',j.outbound_production_id,
  'manuscriptRevisionId',j.outbound_revision_id,'sourceAssetId',j.source_asset_id,
  'profileId',j.outbound_profile_id,'inputSha256',j.outbound_render_input_sha256,
  'reviewEvidenceSha256',j.outbound_review_evidence_sha256,'attempt',j.outbound_review_attempt,
  'requestedAt',j.outbound_review_requested_at,'status','awaiting_review',
  'leaseId',NULL,'leaseExpiresAt',NULL,'retryAt',NULL,'reason',NULL,
  'dispatch_approved',false,'publication_approved',false)
$receipt$;
REVOKE ALL ON FUNCTION transcript_core.outbound_review_receipt_v1(transcript_core.processing_jobs)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1,
 transcript_core_private_callback_executor_v1,transcript_core_moonwell_job_runtime_v1;
GRANT EXECUTE ON FUNCTION transcript_core.outbound_review_receipt_v1(transcript_core.processing_jobs)
 TO transcript_core_outbound_job_writer_v1;

CREATE FUNCTION transcript_core_worker_v1.hold_render_review_v1(
 p_workspace uuid,p_job uuid,p_attempt integer,p_lease uuid,p_input_sha text,p_review_sha text
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog AS $hold$
DECLARE ctx record; j transcript_core.processing_jobs%ROWTYPE; r record; t timestamptz;
BEGIN
 IF p_workspace IS NULL OR p_job IS NULL OR p_attempt IS NULL OR p_attempt NOT BETWEEN 1 AND 3
 OR p_lease IS NULL OR p_input_sha IS NULL OR p_input_sha !~ '^[0-9a-f]{64}$'
 OR p_review_sha IS NULL OR p_review_sha !~ '^[0-9a-f]{64}$'
 THEN RAISE EXCEPTION USING ERRCODE='22023',MESSAGE='EXACT_RENDER_REVIEW_REQUIRED'; END IF;
 SELECT * INTO STRICT ctx FROM transcript_core.require_moonwell_worker_context_v1(p_workspace);
 SELECT * INTO j FROM transcript_core.processing_jobs WHERE id=p_job AND workspace_id=p_workspace
 AND job_type='admit_private_audiobook' AND outbound_render_input_descriptor IS NOT NULL
 AND outbound_render_input_sha256=p_input_sha AND outbound_worker_id=ctx.worker_id
 AND outbound_assignment_revision=ctx.assignment_revision AND attempt=p_attempt;
 IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='OUTBOUND_REVIEW_UNAVAILABLE'; END IF;
 PERFORM transcript_core.require_render_dispatch_admission_v1(j.id);
 PERFORM transcript_core.require_render_source_current_v1(j.id);
 SELECT * INTO j FROM transcript_core.processing_jobs WHERE id=p_job AND workspace_id=p_workspace
 AND job_type='admit_private_audiobook' AND outbound_render_input_descriptor IS NOT NULL
 AND outbound_render_input_sha256=p_input_sha AND outbound_worker_id=ctx.worker_id
 AND outbound_assignment_revision=ctx.assignment_revision AND attempt=p_attempt FOR UPDATE;
 IF NOT FOUND OR j.outbound_review_evidence_sha256 IS NOT NULL
 THEN RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='OUTBOUND_REVIEW_UNAVAILABLE'; END IF;
 PERFORM transcript_core.require_outbound_assignment_revision_v1(j.workspace_id,j.outbound_worker_id,j.outbound_assignment_revision);
 PERFORM transcript_core.require_outbound_producer_current_v1(j.workspace_id,j.outbound_producer_id,j.outbound_session_id,j.outbound_producer_membership_revision);
 t:=clock_timestamp();
 SELECT * INTO STRICT r FROM transcript_core.outbound_lease_transition_v1(
  j.status::text,j.attempt,j.outbound_worker_id,j.outbound_lease_id,j.outbound_lease_expires_at,
  j.outbound_retry_at,'hold_review',ctx.worker_id,p_attempt,p_lease,t);
 IF r.next_status<>'awaiting_review' OR r.next_attempt<>j.attempt
 THEN RAISE EXCEPTION 'OUTBOUND_REVIEW_KERNEL_MISMATCH'; END IF;
 -- A commitment to local evidence, not verified media or human approval.
 UPDATE transcript_core.processing_jobs SET status='partially_processed',outbound_lease_id=NULL,
  outbound_lease_expires_at=NULL,outbound_retry_at=NULL,claimed_at=NULL,heartbeat_at=NULL,
  error_code=NULL,finished_at=NULL,outbound_review_evidence_sha256=p_review_sha,
  outbound_review_lease_sha256=encode(sha256(convert_to(p_lease::text,'UTF8')),'hex'),
  outbound_review_attempt=p_attempt,outbound_review_requested_at=t
 WHERE id=j.id RETURNING * INTO j;
 RETURN transcript_core.outbound_review_receipt_v1(j);
END $hold$;
ALTER FUNCTION transcript_core_worker_v1.hold_render_review_v1(uuid,uuid,integer,uuid,text,text)
 OWNER TO transcript_core_outbound_job_writer_v1;
REVOKE ALL ON FUNCTION transcript_core_worker_v1.hold_render_review_v1(uuid,uuid,integer,uuid,text,text)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1,
 transcript_core_private_callback_executor_v1,transcript_core_moonwell_job_runtime_v1;

CREATE FUNCTION transcript_core_worker_v1.recover_render_review_v1(
 p_workspace uuid,p_job uuid,p_attempt integer,p_lease uuid,p_input_sha text,p_review_sha text
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog AS $recover$
DECLARE ctx record; j transcript_core.processing_jobs%ROWTYPE; h text; receipt jsonb;
BEGIN
 IF p_workspace IS NULL OR p_job IS NULL OR p_attempt IS NULL OR p_attempt NOT BETWEEN 1 AND 3
 OR p_lease IS NULL OR p_input_sha IS NULL OR p_input_sha !~ '^[0-9a-f]{64}$'
 OR p_review_sha IS NULL OR p_review_sha !~ '^[0-9a-f]{64}$'
 THEN RAISE EXCEPTION USING ERRCODE='22023',MESSAGE='EXACT_RENDER_REVIEW_REQUIRED'; END IF;
 SELECT * INTO STRICT ctx FROM transcript_core.require_moonwell_worker_context_v1(p_workspace);
 h:=encode(sha256(convert_to(p_lease::text,'UTF8')),'hex');
 SELECT * INTO j FROM transcript_core.processing_jobs WHERE id=p_job AND workspace_id=p_workspace
 AND job_type='admit_private_audiobook' AND outbound_render_input_descriptor IS NOT NULL
 AND outbound_render_input_sha256=p_input_sha AND outbound_worker_id=ctx.worker_id
 AND outbound_assignment_revision=ctx.assignment_revision AND attempt=p_attempt;
 IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='OUTBOUND_REVIEW_UNAVAILABLE'; END IF;
 PERFORM transcript_core.require_outbound_producer_current_v1(j.workspace_id,j.outbound_producer_id,j.outbound_session_id,j.outbound_producer_membership_revision);
 PERFORM transcript_core.require_outbound_assignment_revision_v1(j.workspace_id,j.outbound_worker_id,j.outbound_assignment_revision);
 SELECT * INTO j FROM transcript_core.processing_jobs WHERE id=p_job AND workspace_id=p_workspace
 AND job_type='admit_private_audiobook' AND outbound_render_input_descriptor IS NOT NULL
 AND outbound_render_input_sha256=p_input_sha AND outbound_worker_id=ctx.worker_id
 AND outbound_assignment_revision=ctx.assignment_revision AND attempt=p_attempt FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='OUTBOUND_REVIEW_UNAVAILABLE'; END IF;
 IF j.outbound_review_attempt=p_attempt AND j.outbound_review_evidence_sha256=p_review_sha
 AND j.outbound_review_lease_sha256=h AND j.status IN ('partially_processed','failed_terminal') THEN
  -- Historical committed receipt; may have since been owner-cancelled.
  -- No current dispatch or voice-use authority is inferred from recovery.
  RETURN jsonb_build_object('contractVersion','transcript_core_outbound_review_recovery_v1',
   'state','committed','receipt',transcript_core.outbound_review_receipt_v1(j),
   'currentStatus',CASE WHEN j.outbound_cancelled_at IS NOT NULL THEN 'cancelled' ELSE 'awaiting_review' END);
 ELSIF j.status='processing' AND j.outbound_lease_id=p_lease AND j.outbound_lease_expires_at>clock_timestamp()
 AND j.outbound_review_evidence_sha256 IS NULL THEN
  RETURN jsonb_build_object('contractVersion','transcript_core_outbound_review_recovery_v1',
   'state','not_committed','receipt',NULL,'currentStatus','processing');
 ELSE RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='OUTBOUND_REVIEW_UNAVAILABLE'; END IF;
END $recover$;
ALTER FUNCTION transcript_core_worker_v1.recover_render_review_v1(uuid,uuid,integer,uuid,text,text)
 OWNER TO transcript_core_outbound_job_writer_v1;
REVOKE ALL ON FUNCTION transcript_core_worker_v1.recover_render_review_v1(uuid,uuid,integer,uuid,text,text)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1,
 transcript_core_private_callback_executor_v1,transcript_core_moonwell_job_runtime_v1;
COMMIT;
