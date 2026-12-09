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

-- HELD B4c-3b-4c: exact human selection admission and same-attempt resume.
-- Selection admission is protected authority evidence, not another job table.
-- No issuer or runtime grant is supplied. Fixtures only.
BEGIN;
CREATE TABLE transcript_core.outbound_render_review_selections_v1 (
 job_id uuid PRIMARY KEY REFERENCES transcript_core.processing_jobs(id) ON DELETE RESTRICT,
 input_sha256 text NOT NULL CHECK(input_sha256 ~ '^[0-9a-f]{64}$'),
 review_evidence_sha256 text NOT NULL CHECK(review_evidence_sha256 ~ '^[0-9a-f]{64}$'),
 review_attempt integer NOT NULL CHECK(review_attempt BETWEEN 1 AND 3),
 reviewer_id uuid NOT NULL,
 reviewer_session_id uuid NOT NULL,
 reviewer_membership_revision uuid NOT NULL,
 authority_evidence_sha256 text NOT NULL CHECK(authority_evidence_sha256 ~ '^[0-9a-f]{64}$'),
 table_revision_sha256 text NOT NULL CHECK(table_revision_sha256 ~ '^[0-9a-f]{64}$'),
 paused_revision_sha256 text NOT NULL CHECK(paused_revision_sha256 ~ '^[0-9a-f]{64}$'),
 master_sha256 text NOT NULL CHECK(master_sha256 ~ '^[0-9a-f]{64}$'),
 expires_at timestamptz NOT NULL CHECK(isfinite(expires_at)),
 revoked_at timestamptz CHECK(revoked_at IS NULL OR isfinite(revoked_at))
);
ALTER TABLE transcript_core.outbound_render_review_selections_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON transcript_core.outbound_render_review_selections_v1 FROM PUBLIC,anon,authenticated,service_role,
 transcript_core_private_callback_runtime_v1,transcript_core_private_callback_executor_v1,
 transcript_core_moonwell_job_runtime_v1,transcript_core_outbound_job_writer_v1;
CREATE FUNCTION transcript_core.guard_render_review_selection_v1()
 RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $guard$
BEGIN
 IF TG_OP='DELETE' THEN RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='OUTBOUND_REVIEW_SELECTION_RETENTION_REQUIRED'; END IF;
 IF TG_OP='UPDATE' AND (OLD.revoked_at IS NOT NULL OR NEW.revoked_at IS NULL
  OR (to_jsonb(NEW)-'revoked_at') IS DISTINCT FROM (to_jsonb(OLD)-'revoked_at'))
 THEN RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='OUTBOUND_REVIEW_SELECTION_IMMUTABLE'; END IF;
 RETURN NEW;
END $guard$;
REVOKE ALL ON FUNCTION transcript_core.guard_render_review_selection_v1() FROM PUBLIC,anon,authenticated,service_role,
 transcript_core_private_callback_runtime_v1,transcript_core_private_callback_executor_v1,
 transcript_core_moonwell_job_runtime_v1,transcript_core_outbound_job_writer_v1;
CREATE TRIGGER outbound_render_review_selection_guard_v1 BEFORE UPDATE OR DELETE
 ON transcript_core.outbound_render_review_selections_v1 FOR EACH ROW EXECUTE FUNCTION transcript_core.guard_render_review_selection_v1();

ALTER TABLE transcript_core.processing_jobs
 ADD COLUMN outbound_review_resumed_at timestamptz,
 ADD COLUMN outbound_review_selection_sha256 text,
 DROP CONSTRAINT processing_jobs_outbound_review_v1,
 ADD CONSTRAINT processing_jobs_outbound_review_v1 CHECK (
 CASE WHEN outbound_review_evidence_sha256 IS NULL THEN
  outbound_review_lease_sha256 IS NULL AND outbound_review_attempt IS NULL AND outbound_review_requested_at IS NULL
  AND outbound_review_resumed_at IS NULL AND outbound_review_selection_sha256 IS NULL
  AND NOT (job_type='admit_private_audiobook' AND status='partially_processed')
 ELSE
  job_type='admit_private_audiobook' AND outbound_render_input_descriptor IS NOT NULL
  AND outbound_review_evidence_sha256 ~ '^[0-9a-f]{64}$'
  AND outbound_review_lease_sha256 IS NOT NULL AND outbound_review_lease_sha256 ~ '^[0-9a-f]{64}$'
  AND outbound_review_attempt IS NOT NULL AND outbound_review_attempt BETWEEN 1 AND attempt AND attempt BETWEEN 1 AND 3
  AND outbound_review_requested_at IS NOT NULL AND isfinite(outbound_review_requested_at)
  AND CASE WHEN outbound_review_resumed_at IS NULL THEN
    outbound_review_selection_sha256 IS NULL AND outbound_review_attempt=attempt
    AND (status='partially_processed' OR (status='failed_terminal' AND outbound_cancelled_at IS NOT NULL))
   ELSE isfinite(outbound_review_resumed_at) AND outbound_review_resumed_at>=outbound_review_requested_at
    AND outbound_review_selection_sha256 IS NOT NULL AND outbound_review_selection_sha256 ~ '^[0-9a-f]{64}$'
    AND status IN ('processing','failed_retryable','failed_terminal','ready')
   END
 END);
GRANT UPDATE(outbound_review_resumed_at,outbound_review_selection_sha256) ON transcript_core.processing_jobs
 TO transcript_core_outbound_job_writer_v1;

CREATE FUNCTION transcript_core.require_render_review_selection_v1(p_job uuid)
 RETURNS transcript_core.outbound_render_review_selections_v1 LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog AS $select$
DECLARE s transcript_core.outbound_render_review_selections_v1%ROWTYPE; w uuid;
BEGIN
 SELECT a.* INTO s FROM transcript_core.outbound_render_review_selections_v1 a
 JOIN transcript_core.processing_jobs j ON j.id=a.job_id
 WHERE j.id=p_job AND j.job_type='admit_private_audiobook' AND j.outbound_render_input_descriptor IS NOT NULL
 AND a.input_sha256=j.outbound_render_input_sha256
 AND a.review_evidence_sha256=j.outbound_review_evidence_sha256 AND a.review_attempt=j.outbound_review_attempt
 AND (j.outbound_review_selection_sha256 IS NULL OR j.outbound_review_selection_sha256=a.authority_evidence_sha256)
 AND a.revoked_at IS NULL AND a.expires_at>clock_timestamp()+interval '120 seconds'
 FOR SHARE OF a;
 IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='OUTBOUND_REVIEW_SELECTION_NOT_CURRENT'; END IF;
 SELECT workspace_id INTO STRICT w FROM transcript_core.processing_jobs WHERE id=p_job;
 PERFORM transcript_core.require_outbound_producer_current_v1(w,s.reviewer_id,s.reviewer_session_id,s.reviewer_membership_revision);
 -- Recheck time after human membership/session locks.
 IF s.expires_at<=clock_timestamp()+interval '120 seconds' THEN
  RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='OUTBOUND_REVIEW_SELECTION_NOT_CURRENT';
 END IF;
 RETURN s;
END $select$;
REVOKE ALL ON FUNCTION transcript_core.require_render_review_selection_v1(uuid) FROM PUBLIC,anon,authenticated,service_role,
 transcript_core_private_callback_runtime_v1,transcript_core_private_callback_executor_v1,transcript_core_moonwell_job_runtime_v1;
GRANT EXECUTE ON FUNCTION transcript_core.require_render_review_selection_v1(uuid) TO transcript_core_outbound_job_writer_v1;

CREATE FUNCTION transcript_core.guard_outbound_review_resume_v1()
 RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $guard$
DECLARE s transcript_core.outbound_render_review_selections_v1%ROWTYPE;
BEGIN
 IF TG_OP='INSERT' THEN
  IF NEW.outbound_review_resumed_at IS NOT NULL OR NEW.outbound_review_selection_sha256 IS NOT NULL
  THEN RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='OUTBOUND_REVIEW_RESUME_REQUIRED'; END IF;
  RETURN NEW;
 END IF;
 IF OLD.outbound_review_resumed_at IS NOT NULL THEN
  IF (NEW.outbound_review_resumed_at,NEW.outbound_review_selection_sha256)
   IS DISTINCT FROM (OLD.outbound_review_resumed_at,OLD.outbound_review_selection_sha256)
  THEN RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='OUTBOUND_REVIEW_RESUME_IMMUTABLE'; END IF;
 ELSIF NEW.outbound_review_resumed_at IS NOT NULL THEN
  IF OLD.status<>'partially_processed' OR NEW.status<>'processing'
   OR NEW.attempt<>OLD.attempt OR NEW.outbound_lease_id IS NULL
   OR encode(sha256(convert_to(NEW.outbound_lease_id::text,'UTF8')),'hex')=OLD.outbound_review_lease_sha256
  THEN RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='OUTBOUND_REVIEW_RESUME_REQUIRED'; END IF;
 END IF;
 -- After review, every active lease (including retry) needs current
 -- selection. Release/failure/cancellation can still relinquish authority.
 IF NEW.outbound_review_evidence_sha256 IS NOT NULL AND NEW.status='processing' THEN
  s:=transcript_core.require_render_review_selection_v1(NEW.id);
  IF NEW.outbound_review_resumed_at IS NULL OR NEW.outbound_review_selection_sha256 IS DISTINCT FROM s.authority_evidence_sha256
  THEN RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='OUTBOUND_REVIEW_RESUME_REQUIRED'; END IF;
 END IF;
 RETURN NEW;
END $guard$;
REVOKE ALL ON FUNCTION transcript_core.guard_outbound_review_resume_v1() FROM PUBLIC,anon,authenticated,service_role,
 transcript_core_private_callback_runtime_v1,transcript_core_private_callback_executor_v1,transcript_core_moonwell_job_runtime_v1;
CREATE TRIGGER processing_jobs_review_resume_guard_v1 BEFORE INSERT OR UPDATE ON transcript_core.processing_jobs
 FOR EACH ROW EXECUTE FUNCTION transcript_core.guard_outbound_review_resume_v1();

CREATE OR REPLACE FUNCTION transcript_core_worker_v1.claim_render_next_v1(p_workspace uuid)
 RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog AS $claim$
DECLARE ctx record; candidate uuid; j transcript_core.processing_jobs%ROWTYPE; receipt jsonb; sel transcript_core.outbound_render_review_selections_v1%ROWTYPE; r record; t timestamptz; token uuid;
BEGIN
 SELECT * INTO STRICT ctx FROM transcript_core.require_moonwell_worker_context_v1(p_workspace);
 FOR candidate IN SELECT id FROM transcript_core.processing_jobs
 WHERE workspace_id=p_workspace AND job_type='admit_private_audiobook'
 AND outbound_render_input_descriptor IS NOT NULL
 AND outbound_worker_id=ctx.worker_id AND outbound_assignment_revision=ctx.assignment_revision
 AND ((status='partially_processed' AND outbound_review_resumed_at IS NULL) OR (attempt<3 AND (status='queued' OR (status='failed_retryable' AND outbound_retry_at<=clock_timestamp())
 OR (status='processing' AND outbound_lease_expires_at<=clock_timestamp())))) ORDER BY created_at,id LOOP
  BEGIN
   PERFORM transcript_core.require_render_dispatch_admission_v1(candidate);
   PERFORM transcript_core.require_render_source_current_v1(candidate);
   SELECT * INTO j FROM transcript_core.processing_jobs WHERE id=candidate AND workspace_id=p_workspace
   AND job_type='admit_private_audiobook' AND outbound_render_input_descriptor IS NOT NULL
   AND outbound_worker_id=ctx.worker_id AND outbound_assignment_revision=ctx.assignment_revision
   AND ((status='partially_processed' AND outbound_review_resumed_at IS NULL) OR (attempt<3 AND (status='queued' OR (status='failed_retryable' AND outbound_retry_at<=clock_timestamp())
   OR (status='processing' AND outbound_lease_expires_at<=clock_timestamp())))) FOR UPDATE SKIP LOCKED;
   IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='OUTBOUND_RENDER_CANDIDATE_CHANGED'; END IF;
   PERFORM transcript_core.require_outbound_producer_current_v1(j.workspace_id,j.outbound_producer_id,j.outbound_session_id,j.outbound_producer_membership_revision);
   IF j.outbound_review_evidence_sha256 IS NOT NULL THEN
    sel:=transcript_core.require_render_review_selection_v1(j.id);
   END IF;
   IF j.status='partially_processed' THEN
    PERFORM transcript_core.require_outbound_assignment_revision_v1(j.workspace_id,j.outbound_worker_id,j.outbound_assignment_revision);
    t:=clock_timestamp();
    token:=gen_random_uuid();
    IF encode(sha256(convert_to(token::text,'UTF8')),'hex')=j.outbound_review_lease_sha256
    THEN RAISE EXCEPTION 'OUTBOUND_RESUME_TOKEN_COLLISION'; END IF;
    SELECT * INTO STRICT r FROM transcript_core.outbound_lease_transition_v1(
     'awaiting_review',j.attempt,j.outbound_worker_id,NULL,NULL,NULL,
     'resume_review',ctx.worker_id,j.attempt,token,t);
    UPDATE transcript_core.processing_jobs SET status='processing',outbound_lease_id=r.next_lease,
     outbound_lease_expires_at=r.next_expires,claimed_at=t,heartbeat_at=t,
     outbound_review_resumed_at=t,outbound_review_selection_sha256=sel.authority_evidence_sha256
    WHERE id=j.id RETURNING * INTO j;
    receipt:=jsonb_build_object('jobId',j.id,'status',r.next_status,'attempt',r.next_attempt,
     'leaseId',r.next_lease,'leaseExpiresAt',r.next_expires,'retryAt',NULL,'reason',NULL);
   ELSE
    receipt:=transcript_core.apply_outbound_job_lease_v1(j.id,'claim',ctx.worker_id,j.attempt,NULL);
   END IF;
   RETURN receipt||jsonb_build_object('contractVersion','transcript_core_outbound_render_claim_v1',
    'workspaceId',j.workspace_id,'productionId',j.outbound_production_id,'manuscriptRevisionId',j.outbound_revision_id,
    'sourceAssetId',j.source_asset_id,'profileId',j.outbound_profile_id,'inputSha256',j.outbound_render_input_sha256,
    'inputDescriptor',j.outbound_render_input_descriptor,'dispatch_approved',true,'publication_approved',false);
  EXCEPTION WHEN insufficient_privilege THEN
   IF SQLERRM NOT IN ('OUTBOUND_RENDER_DISPATCH_NOT_ADMITTED','OUTBOUND_RENDER_SOURCE_CHANGED',
    'OUTBOUND_RENDER_CANDIDATE_CHANGED','OUTBOUND_PRODUCER_NOT_CURRENT','OUTBOUND_REVIEW_SELECTION_NOT_CURRENT') THEN RAISE; END IF;
  END;
 END LOOP;
 RETURN NULL;
END $claim$;

CREATE OR REPLACE FUNCTION transcript_core_worker_v1.recover_render_review_v1(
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
 AND outbound_assignment_revision=ctx.assignment_revision AND (attempt=p_attempt OR outbound_review_attempt=p_attempt);
 IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='OUTBOUND_REVIEW_UNAVAILABLE'; END IF;
 PERFORM transcript_core.require_outbound_producer_current_v1(j.workspace_id,j.outbound_producer_id,j.outbound_session_id,j.outbound_producer_membership_revision);
 PERFORM transcript_core.require_outbound_assignment_revision_v1(j.workspace_id,j.outbound_worker_id,j.outbound_assignment_revision);
 SELECT * INTO j FROM transcript_core.processing_jobs WHERE id=p_job AND workspace_id=p_workspace
 AND job_type='admit_private_audiobook' AND outbound_render_input_descriptor IS NOT NULL
 AND outbound_render_input_sha256=p_input_sha AND outbound_worker_id=ctx.worker_id
 AND outbound_assignment_revision=ctx.assignment_revision AND (attempt=p_attempt OR outbound_review_attempt=p_attempt) FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='OUTBOUND_REVIEW_UNAVAILABLE'; END IF;
 IF j.outbound_review_attempt=p_attempt AND j.outbound_review_evidence_sha256=p_review_sha
 AND j.outbound_review_lease_sha256=h THEN
  -- Historical committed receipt; may have since been owner-cancelled.
  -- No current dispatch or voice-use authority is inferred from recovery.
  RETURN jsonb_build_object('contractVersion','transcript_core_outbound_review_recovery_v1',
   'state','committed','receipt',transcript_core.outbound_review_receipt_v1(j),
   'currentStatus',CASE WHEN j.outbound_cancelled_at IS NOT NULL THEN 'cancelled' WHEN j.status='partially_processed' THEN 'awaiting_review' ELSE j.status::text END);
 ELSIF j.status='processing' AND j.outbound_lease_id=p_lease AND j.outbound_lease_expires_at>clock_timestamp()
 AND j.outbound_review_evidence_sha256 IS NULL THEN
  RETURN jsonb_build_object('contractVersion','transcript_core_outbound_review_recovery_v1',
   'state','not_committed','receipt',NULL,'currentStatus','processing');
 ELSE RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='OUTBOUND_REVIEW_UNAVAILABLE'; END IF;
END $recover$;

CREATE OR REPLACE FUNCTION transcript_core.fence_render_output_v1(
 p_job uuid,p_production uuid,p_workspace uuid,p_revision uuid,p_asset uuid,p_profile uuid,
 p_producer uuid,p_session uuid,p_attempt integer,p_lease uuid,p_output jsonb,p_evidence jsonb,
 p_timeline jsonb,p_receipt jsonb
) RETURNS void LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog AS $fence$
DECLARE j transcript_core.processing_jobs%ROWTYPE; l jsonb; k text; h text; sel transcript_core.outbound_render_review_selections_v1%ROWTYPE;
BEGIN
 IF jsonb_typeof(p_output) IS DISTINCT FROM 'object' OR pg_column_size(p_output)>8192
 OR NOT(p_output ?& ARRAY['contractVersion','jobId','workspaceId','productionId','manuscriptRevisionId',
 'sourceAssetId','profileId','inputSha256','exportId','exportReceiptSha256','masterSha256','artifactSha256',
 'planSha256','groupingSha256','timelineSha256','artifactByteSize','dispatch_approved','publication_approved'])
 OR (SELECT count(*) FROM jsonb_object_keys(p_output))<>18
 OR p_output->>'contractVersion' IS DISTINCT FROM 'transcript_core_outbound_output_proposal_v1'
 OR p_output->'dispatch_approved' IS DISTINCT FROM 'false'::jsonb
 OR p_output->'publication_approved' IS DISTINCT FROM 'false'::jsonb
 THEN RAISE EXCEPTION USING ERRCODE='22023',MESSAGE='EXACT_RENDER_OUTPUT_REQUIRED'; END IF;
 FOREACH k IN ARRAY ARRAY['inputSha256','exportId','exportReceiptSha256','masterSha256','artifactSha256',
 'planSha256','groupingSha256','timelineSha256'] LOOP
  IF jsonb_typeof(p_output->k) IS DISTINCT FROM 'string' OR p_output->>k !~ '^[0-9a-f]{64}$'
  THEN RAISE EXCEPTION USING ERRCODE='22023',MESSAGE='EXACT_RENDER_OUTPUT_REQUIRED'; END IF;
 END LOOP;
 IF jsonb_typeof(p_output->'artifactByteSize') IS DISTINCT FROM 'number' OR
 p_output->>'artifactByteSize' !~ '^[1-9][0-9]{0,8}$'
 OR (p_output->>'artifactByteSize')::bigint>536870912
 THEN RAISE EXCEPTION USING ERRCODE='22023',MESSAGE='EXACT_RENDER_OUTPUT_REQUIRED'; END IF;
 -- Native caller holds production and source locks. The source-current
 -- helper must precede native writes (it requires no existing master).
 IF p_receipt IS NULL THEN PERFORM transcript_core.require_render_source_current_v1(p_job); END IF;
 SELECT * INTO j FROM transcript_core.processing_jobs WHERE id=p_job
 AND job_type='admit_private_audiobook' AND outbound_production_id=p_production
 AND workspace_id=p_workspace AND outbound_revision_id=p_revision AND source_asset_id=p_asset
 AND outbound_profile_id=p_profile AND outbound_producer_id=p_producer AND outbound_session_id=p_session
 AND outbound_input_sha256 IS NULL AND outbound_render_input_descriptor IS NOT NULL FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='OUTBOUND_RENDER_OUTPUT_MISMATCH'; END IF;
 l:=j.outbound_render_input_descriptor#>'{input,local}';
 IF p_output->>'jobId' IS DISTINCT FROM j.id::text
 OR p_output->>'workspaceId' IS DISTINCT FROM j.workspace_id::text
 OR p_output->>'productionId' IS DISTINCT FROM j.outbound_production_id::text
 OR p_output->>'manuscriptRevisionId' IS DISTINCT FROM j.outbound_revision_id::text
 OR p_output->>'sourceAssetId' IS DISTINCT FROM j.source_asset_id::text
 OR p_output->>'profileId' IS DISTINCT FROM j.outbound_profile_id::text
 OR p_output->>'inputSha256' IS DISTINCT FROM j.outbound_render_input_sha256
 OR p_output->'planSha256' IS DISTINCT FROM l->'planSha256'
 OR p_output->'groupingSha256' IS DISTINCT FROM l->'groupingSha256'
 OR p_evidence->'original_sha256' IS DISTINCT FROM l->'originalSha256'
 OR p_evidence->'original_byte_size' IS DISTINCT FROM l->'originalByteSize'
 OR p_evidence->'extracted_sha256' IS DISTINCT FROM l->'extractedSha256'
 OR p_evidence->'intake_receipt_sha256' IS DISTINCT FROM l->'intakeReceiptSha256'
 OR p_output->'exportId' IS DISTINCT FROM p_evidence->'export_id'
 OR p_output->'exportReceiptSha256' IS DISTINCT FROM p_evidence->'export_receipt_sha256'
 OR p_output->'masterSha256' IS DISTINCT FROM p_evidence->'master_sha256'
 OR p_output->'artifactSha256' IS DISTINCT FROM p_evidence->'mp3_sha256'
 OR p_output->'artifactByteSize' IS DISTINCT FROM p_evidence->'mp3_byte_size'
 OR p_timeline->'grouping_sha256' IS DISTINCT FROM l->'groupingSha256'
 OR p_timeline->'audio_sha256' IS DISTINCT FROM p_output->'masterSha256'
 OR p_timeline->'release_approved' IS DISTINCT FROM 'false'::jsonb
 THEN RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='OUTBOUND_RENDER_OUTPUT_MISMATCH'; END IF;
 -- The raw timeline file hash is attested by the trusted native receiver;
 -- jsonb does not retain its original serialization. Never claim SQL
 -- independently checked the raw audio or timeline bytes.
 PERFORM transcript_core.require_outbound_producer_current_v1(j.workspace_id,j.outbound_producer_id,
 j.outbound_session_id,j.outbound_producer_membership_revision);
 PERFORM transcript_core.apply_outbound_job_lease_v1(j.id,'assert_current',j.outbound_worker_id,p_attempt,p_lease);
 -- A render lease alone is not permission to select an audiobook.
 IF j.outbound_review_resumed_at IS NULL THEN
  RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='OUTBOUND_REVIEW_SELECTION_REQUIRED';
 END IF;
 sel:=transcript_core.require_render_review_selection_v1(j.id);
 IF p_output->>'masterSha256' IS DISTINCT FROM sel.master_sha256
 OR p_output->>'timelineSha256' IS DISTINCT FROM sel.table_revision_sha256
 OR p_timeline->>'paused_revision' IS DISTINCT FROM sel.paused_revision_sha256
 THEN RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='OUTBOUND_REVIEW_SELECTED_OUTPUT_MISMATCH'; END IF;
 IF p_receipt IS NOT NULL THEN
  -- Encoder is private; the narrowly scoped writer may compute this digest.
  h:=encode(sha256(convert_to(transcript_core.canonical_outbound_input_ascii_v1(p_output),'UTF8')),'hex');
  UPDATE transcript_core.processing_jobs SET status='ready',outbound_completion_receipt=p_receipt,
   outbound_render_output_proposal=p_output,outbound_render_output_sha256=h,
   outbound_completed_lease_sha256=encode(sha256(convert_to(p_lease::text,'UTF8')),'hex'),
   outbound_lease_id=NULL,outbound_lease_expires_at=NULL,outbound_retry_at=NULL,
   claimed_at=NULL,heartbeat_at=NULL,finished_at=clock_timestamp(),error_code=NULL
  WHERE id=j.id;
 END IF;
END $fence$;

COMMIT;

-- HELD B4c-3b-4e: exact current render stage read under same live lease.
-- No new dispatch, selection, renewal or completion authority.
BEGIN;
CREATE FUNCTION transcript_core_worker_v1.read_render_stage_v1(
 p_workspace uuid,p_job uuid,p_attempt integer,p_lease uuid,p_input_sha text
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog AS $stage$
DECLARE ctx record; j transcript_core.processing_jobs%ROWTYPE;
 sel transcript_core.outbound_render_review_selections_v1%ROWTYPE; scope jsonb; selection jsonb;
BEGIN
 IF p_workspace IS NULL OR p_job IS NULL OR p_attempt IS NULL OR p_attempt NOT BETWEEN 1 AND 3
 OR p_lease IS NULL OR p_input_sha IS NULL OR p_input_sha !~ '^[0-9a-f]{64}$'
 THEN RAISE EXCEPTION USING ERRCODE='22023',MESSAGE='EXACT_RENDER_STAGE_REQUIRED'; END IF;
 SELECT * INTO STRICT ctx FROM transcript_core.require_moonwell_worker_context_v1(p_workspace);
 SELECT * INTO j FROM transcript_core.processing_jobs WHERE id=p_job AND workspace_id=p_workspace
 AND job_type='admit_private_audiobook' AND outbound_render_input_descriptor IS NOT NULL
 AND outbound_render_input_sha256=p_input_sha AND outbound_worker_id=ctx.worker_id
 AND outbound_assignment_revision=ctx.assignment_revision AND attempt=p_attempt AND outbound_lease_id=p_lease
 AND status='processing';
 IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='OUTBOUND_RENDER_STAGE_UNAVAILABLE'; END IF;
 PERFORM transcript_core.require_render_dispatch_admission_v1(j.id);
 PERFORM transcript_core.require_render_source_current_v1(j.id);
 SELECT * INTO j FROM transcript_core.processing_jobs WHERE id=p_job AND workspace_id=p_workspace
 AND job_type='admit_private_audiobook' AND outbound_render_input_descriptor IS NOT NULL
 AND outbound_render_input_sha256=p_input_sha AND outbound_worker_id=ctx.worker_id
 AND outbound_assignment_revision=ctx.assignment_revision AND attempt=p_attempt AND outbound_lease_id=p_lease
 AND status='processing' FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='OUTBOUND_RENDER_STAGE_UNAVAILABLE'; END IF;
 PERFORM transcript_core.require_outbound_producer_current_v1(j.workspace_id,j.outbound_producer_id,j.outbound_session_id,j.outbound_producer_membership_revision);
 scope:=jsonb_build_object('workspaceId',j.workspace_id,'jobId',j.id,'productionId',j.outbound_production_id,
 'manuscriptRevisionId',j.outbound_revision_id,'sourceAssetId',j.source_asset_id,
 'profileId',j.outbound_profile_id,'inputSha256',j.outbound_render_input_sha256);
 IF j.outbound_review_evidence_sha256 IS NOT NULL THEN
  IF j.outbound_review_resumed_at IS NULL THEN
   RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='OUTBOUND_RENDER_STAGE_UNAVAILABLE'; END IF;
  sel:=transcript_core.require_render_review_selection_v1(j.id);
  selection:=scope||jsonb_build_object('contractVersion','transcript_core_selected_master_v1',
   'tableRevision',sel.table_revision_sha256,'pausedRevision',sel.paused_revision_sha256,
   'masterSha256',sel.master_sha256,'publication_approved',false);
 END IF;
 -- Assert uses existing locked kernel and does not extend the lease.
 PERFORM transcript_core.apply_outbound_job_lease_v1(j.id,'assert_current',ctx.worker_id,p_attempt,p_lease);
 RETURN scope||jsonb_build_object('contractVersion','transcript_core_outbound_render_stage_v1',
 'attempt',j.attempt,'leaseId',j.outbound_lease_id,'stage',CASE WHEN selection IS NULL THEN 'grouped_render' ELSE 'selected_export' END,
 'reviewAttempt',j.outbound_review_attempt,'reviewEvidenceSha256',j.outbound_review_evidence_sha256,
 'selection',selection,'dispatch_approved',false,'publication_approved',false);
END $stage$;
ALTER FUNCTION transcript_core_worker_v1.read_render_stage_v1(uuid,uuid,integer,uuid,text)
 OWNER TO transcript_core_outbound_job_writer_v1;
REVOKE ALL ON FUNCTION transcript_core_worker_v1.read_render_stage_v1(uuid,uuid,integer,uuid,text)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1,
 transcript_core_private_callback_executor_v1,transcript_core_moonwell_job_runtime_v1;
COMMIT;


-- HELD B4c-3b-4h: fixed managed completion in the existing private callback
-- namespace. NO EXECUTE grant: extending the released two-operation executor
-- requires a separate owner decision and protected authority proof.
BEGIN;
CREATE FUNCTION transcript_core_callback_v1.private_complete_outbound_listening_v1(
 p_production_id uuid,p_manuscript_revision_id uuid,p_master_ordinal integer,
 p_delivery_profile_id uuid,p_profile_rule_version text,p_profile_configuration jsonb,
 p_timeline_manifest jsonb,p_evidence jsonb,p_job uuid,p_attempt integer,p_lease uuid,p_output jsonb
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog AS $callback$
BEGIN
 IF p_job IS NULL OR p_attempt IS NULL OR p_attempt NOT BETWEEN 1 AND 3 OR p_lease IS NULL
 THEN RAISE EXCEPTION USING ERRCODE='22023',MESSAGE='EXACT_OUTBOUND_COMPLETION_JOB_REQUIRED'; END IF;
 RETURN transcript_core.complete_verified_listening_with_output_internal_v1(
 p_production_id,p_manuscript_revision_id,p_master_ordinal,p_delivery_profile_id,
 p_profile_rule_version,p_profile_configuration,p_timeline_manifest,p_evidence,
 p_job,p_attempt,p_lease,p_output);
END $callback$;
ALTER FUNCTION transcript_core_callback_v1.private_complete_outbound_listening_v1(uuid,uuid,integer,uuid,text,jsonb,jsonb,jsonb,uuid,integer,uuid,jsonb) OWNER TO postgres;
REVOKE ALL ON FUNCTION transcript_core_callback_v1.private_complete_outbound_listening_v1(uuid,uuid,integer,uuid,text,jsonb,jsonb,jsonb,uuid,integer,uuid,jsonb)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1,
 transcript_core_private_callback_executor_v1,transcript_core_moonwell_job_runtime_v1,transcript_core_outbound_job_writer_v1;
COMMIT;
