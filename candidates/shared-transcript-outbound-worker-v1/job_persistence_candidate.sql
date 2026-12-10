-- HELD B3c-1: persist a first-private-audiobook lease on canonical processing_jobs.
-- Not a numbered migration. No login, external facade, worker membership or
-- authenticated submission. Never install in production as a standalone tranche.
-- Native completion remains held until a same-transaction fence is implemented.
BEGIN;

CREATE ROLE transcript_core_outbound_job_writer_v1
 NOLOGIN NOINHERIT NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS;

CREATE TABLE transcript_core.outbound_worker_assignments_v1 (
 workspace_id uuid PRIMARY KEY REFERENCES transcript_core.workspaces(id) ON DELETE RESTRICT,
 worker_id uuid NOT NULL,
 enabled boolean NOT NULL DEFAULT false,
 assignment_revision uuid NOT NULL DEFAULT gen_random_uuid(),
 assigned_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
ALTER TABLE transcript_core.outbound_worker_assignments_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON transcript_core.outbound_worker_assignments_v1
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1,
 transcript_core_private_callback_executor_v1,transcript_core_outbound_job_writer_v1;
CREATE FUNCTION transcript_core.rotate_outbound_assignment_revision_v1()
RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $revision$
BEGIN
 IF TG_OP='DELETE' THEN
  RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='OUTBOUND_ASSIGNMENT_RETENTION_REQUIRED';
 END IF;
 IF TG_OP='INSERT' THEN
  NEW.assignment_revision:=gen_random_uuid();
  NEW.assigned_at:=clock_timestamp();
 ELSE
  IF NEW.workspace_id IS DISTINCT FROM OLD.workspace_id THEN
   RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='OUTBOUND_ASSIGNMENT_SCOPE_IMMUTABLE';
  END IF;
  IF (NEW.worker_id,NEW.enabled) IS DISTINCT FROM (OLD.worker_id,OLD.enabled) THEN
   NEW.assignment_revision:=gen_random_uuid();
   NEW.assigned_at:=clock_timestamp();
  ELSE
   NEW.assignment_revision:=OLD.assignment_revision;
   NEW.assigned_at:=OLD.assigned_at;
  END IF;
 END IF;
 RETURN NEW;
END $revision$;
REVOKE ALL ON FUNCTION transcript_core.rotate_outbound_assignment_revision_v1()
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1,
 transcript_core_private_callback_executor_v1,transcript_core_outbound_job_writer_v1;
CREATE TRIGGER outbound_assignment_revision_v1
 BEFORE INSERT OR UPDATE OR DELETE ON transcript_core.outbound_worker_assignments_v1
 FOR EACH ROW EXECUTE FUNCTION transcript_core.rotate_outbound_assignment_revision_v1();

-- Fixed private predicate; the assignment share lock lasts through the caller transaction.
CREATE FUNCTION transcript_core.require_outbound_assignment_revision_v1(
 p_workspace uuid,p_worker uuid,p_revision uuid
) RETURNS void LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog AS $require$
BEGIN
 PERFORM 1 FROM transcript_core.outbound_worker_assignments_v1 a
 WHERE a.workspace_id=p_workspace AND a.worker_id=p_worker
 AND a.assignment_revision=p_revision AND a.enabled IS TRUE FOR SHARE;
 IF NOT FOUND THEN
  RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='OUTBOUND_ASSIGNMENT_REVOKED_OR_CHANGED';
 END IF;
END $require$;
REVOKE ALL ON FUNCTION transcript_core.require_outbound_assignment_revision_v1(uuid,uuid,uuid)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1,
 transcript_core_private_callback_executor_v1;
GRANT EXECUTE ON FUNCTION transcript_core.require_outbound_assignment_revision_v1(uuid,uuid,uuid)
 TO transcript_core_outbound_job_writer_v1;

-- Canonical membership revision: never accept a caller-supplied revision.
-- No new membership registry or Auth schema mutation.
ALTER TABLE transcript_core.workspace_memberships
 ADD COLUMN outbound_authorization_revision uuid NOT NULL DEFAULT gen_random_uuid();
CREATE FUNCTION transcript_core.rotate_outbound_producer_membership_v1()
RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $membership$
BEGIN
 IF TG_OP='INSERT' THEN
  NEW.outbound_authorization_revision:=gen_random_uuid();
 ELSIF (NEW.workspace_id,NEW.user_id,NEW.role) IS DISTINCT FROM
       (OLD.workspace_id,OLD.user_id,OLD.role) THEN
  NEW.outbound_authorization_revision:=gen_random_uuid();
 ELSE
  NEW.outbound_authorization_revision:=OLD.outbound_authorization_revision;
 END IF;
 RETURN NEW;
END $membership$;
REVOKE ALL ON FUNCTION transcript_core.rotate_outbound_producer_membership_v1()
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1,
 transcript_core_private_callback_executor_v1,transcript_core_outbound_job_writer_v1;
CREATE TRIGGER outbound_producer_membership_revision_v1
 BEFORE INSERT OR UPDATE ON transcript_core.workspace_memberships
 FOR EACH ROW EXECUTE FUNCTION transcript_core.rotate_outbound_producer_membership_v1();

ALTER TABLE transcript_core.processing_jobs
 DROP CONSTRAINT processing_jobs_job_type_check,
 ADD CONSTRAINT processing_jobs_job_type_check CHECK (job_type IN
 ('transcribe_recording','parse_performance_script','render_voice_take','mix_performance','verify_performance',
  'admit_private_audiobook')),
 ADD COLUMN outbound_worker_id uuid,
 ADD COLUMN outbound_assignment_revision uuid,
 ADD COLUMN outbound_production_id uuid REFERENCES transcript_core.productions(id) ON DELETE RESTRICT,
 ADD COLUMN outbound_revision_id uuid REFERENCES transcript_core.manuscript_revisions(id) ON DELETE RESTRICT,
 ADD COLUMN outbound_profile_id uuid REFERENCES transcript_core.delivery_profiles(id) ON DELETE RESTRICT,
 ADD COLUMN outbound_producer_id uuid,
 ADD COLUMN outbound_producer_membership_revision uuid,
 ADD COLUMN outbound_session_id uuid,
 ADD COLUMN outbound_input_sha256 text,
 ADD COLUMN outbound_lease_id uuid,
 ADD COLUMN outbound_lease_expires_at timestamptz,
 ADD COLUMN outbound_retry_at timestamptz,
 ADD COLUMN outbound_cancelled_at timestamptz,
 ADD CONSTRAINT processing_jobs_outbound_scope_v1 CHECK (
  CASE WHEN job_type='admit_private_audiobook' THEN
    source_asset_id IS NOT NULL AND outbound_worker_id IS NOT NULL
    AND outbound_assignment_revision IS NOT NULL
    AND outbound_production_id IS NOT NULL AND outbound_revision_id IS NOT NULL
    AND outbound_profile_id IS NOT NULL AND outbound_producer_id IS NOT NULL
    AND outbound_producer_membership_revision IS NOT NULL
    AND outbound_session_id IS NOT NULL AND outbound_input_sha256 IS NOT NULL
    AND outbound_input_sha256 ~ '^[0-9a-f]{64}$'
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
      ELSE false -- no ready transition in this source tranche
    END
  ELSE
    outbound_worker_id IS NULL AND outbound_assignment_revision IS NULL AND outbound_production_id IS NULL
    AND outbound_revision_id IS NULL AND outbound_profile_id IS NULL
    AND outbound_producer_id IS NULL AND outbound_producer_membership_revision IS NULL AND outbound_session_id IS NULL
    AND outbound_input_sha256 IS NULL AND outbound_lease_id IS NULL
    AND outbound_lease_expires_at IS NULL AND outbound_retry_at IS NULL
    AND outbound_cancelled_at IS NULL
  END);

-- One first-admission intent per production; changed intent is not a retry.
-- Do not introduce a second job ledger or queue; future polling uses these rows.
CREATE UNIQUE INDEX processing_jobs_outbound_first_production_v1
 ON transcript_core.processing_jobs(outbound_production_id)
 WHERE job_type='admit_private_audiobook';

CREATE FUNCTION transcript_core.guard_outbound_job_row_v1()
RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $guard$
BEGIN
 IF TG_OP='DELETE' THEN
   IF OLD.job_type='admit_private_audiobook' THEN
     RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='OUTBOUND_JOB_RETENTION_REQUIRED';
   END IF;
   RETURN OLD;
 END IF;
 IF TG_OP='UPDATE' AND OLD.job_type IS DISTINCT FROM NEW.job_type
    AND (OLD.job_type='admit_private_audiobook' OR NEW.job_type='admit_private_audiobook') THEN
   RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='OUTBOUND_JOB_KIND_IMMUTABLE';
 END IF;
 IF NEW.job_type='admit_private_audiobook' THEN
   IF current_user <> 'transcript_core_outbound_job_writer_v1' THEN
     RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='OUTBOUND_JOB_WRITER_REQUIRED';
   END IF;
   IF TG_OP='INSERT' AND (NEW.status::text <> 'queued' OR NEW.attempt <> 0) THEN
     RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='OUTBOUND_JOB_INITIAL_STATE_REQUIRED';
   END IF;
   IF TG_OP='UPDATE' AND
      (NEW.id,NEW.workspace_id,NEW.source_asset_id,NEW.created_at,
       NEW.outbound_worker_id,NEW.outbound_assignment_revision,NEW.outbound_production_id,NEW.outbound_revision_id,
       NEW.outbound_profile_id,NEW.outbound_producer_id,NEW.outbound_producer_membership_revision,NEW.outbound_session_id,
       NEW.outbound_input_sha256)
       IS DISTINCT FROM
      (OLD.id,OLD.workspace_id,OLD.source_asset_id,OLD.created_at,
       OLD.outbound_worker_id,OLD.outbound_assignment_revision,OLD.outbound_production_id,OLD.outbound_revision_id,
       OLD.outbound_profile_id,OLD.outbound_producer_id,OLD.outbound_producer_membership_revision,OLD.outbound_session_id,
       OLD.outbound_input_sha256) THEN
     RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='OUTBOUND_JOB_INTENT_IMMUTABLE';
   END IF;
 END IF;
 RETURN NEW;
END $guard$;
REVOKE ALL ON FUNCTION transcript_core.guard_outbound_job_row_v1()
 FROM PUBLIC,anon,authenticated,service_role,
 transcript_core_private_callback_runtime_v1,transcript_core_private_callback_executor_v1;
CREATE TRIGGER processing_jobs_outbound_guard_v1
 BEFORE INSERT OR UPDATE OR DELETE ON transcript_core.processing_jobs
 FOR EACH ROW EXECUTE FUNCTION transcript_core.guard_outbound_job_row_v1();

-- Internal nonlogin role only; never grant SET or INHERIT to any runtime here.
-- Its full-schema effective privilege census is a required future clone gate.
GRANT USAGE ON SCHEMA transcript_core TO transcript_core_outbound_job_writer_v1;
GRANT SELECT ON transcript_core.processing_jobs TO transcript_core_outbound_job_writer_v1;
GRANT INSERT (id,workspace_id,job_type,source_asset_id,outbound_worker_id,outbound_assignment_revision,
 outbound_production_id,outbound_revision_id,outbound_profile_id,outbound_producer_id,
 outbound_producer_membership_revision,outbound_session_id,outbound_input_sha256)
 ON transcript_core.processing_jobs TO transcript_core_outbound_job_writer_v1;
GRANT UPDATE (status,attempt,claimed_at,heartbeat_at,error_code,started_at,finished_at,
 outbound_lease_id,outbound_lease_expires_at,outbound_retry_at,outbound_cancelled_at)
 ON transcript_core.processing_jobs TO transcript_core_outbound_job_writer_v1;
CREATE POLICY outbound_job_writer_select_v1 ON transcript_core.processing_jobs
 FOR SELECT TO transcript_core_outbound_job_writer_v1 USING (job_type='admit_private_audiobook');
CREATE POLICY outbound_job_writer_insert_v1 ON transcript_core.processing_jobs
 FOR INSERT TO transcript_core_outbound_job_writer_v1 WITH CHECK (job_type='admit_private_audiobook');
CREATE POLICY outbound_job_writer_update_v1 ON transcript_core.processing_jobs
 FOR UPDATE TO transcript_core_outbound_job_writer_v1
 USING (job_type='admit_private_audiobook') WITH CHECK (job_type='admit_private_audiobook');

GRANT EXECUTE ON FUNCTION transcript_core.outbound_lease_transition_v1(
 text,integer,uuid,uuid,timestamptz,timestamptz,text,uuid,integer,uuid,timestamptz)
 TO transcript_core_outbound_job_writer_v1;

-- Internal only: the later authenticated facade supplies trusted principal and
-- expected attempt, never caller-selected identity/operation. No owner/session
-- authorization is claimed here. The row lock persists through caller tx.
CREATE FUNCTION transcript_core.apply_outbound_job_lease_v1(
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
 SELECT * INTO j FROM transcript_core.processing_jobs
 WHERE id=p_job AND job_type='admit_private_audiobook' FOR UPDATE;
 IF NOT FOUND THEN
   RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='OUTBOUND_JOB_UNAVAILABLE';
 END IF;
 IF p_operation IN ('claim','heartbeat','assert_current','fail_retry','fail_terminal') THEN
   PERFORM transcript_core.require_outbound_assignment_revision_v1(
    j.workspace_id,j.outbound_worker_id,j.outbound_assignment_revision);
 END IF;
 t:=clock_timestamp(); -- after row and assignment locks
 logical_status:=CASE WHEN j.outbound_cancelled_at IS NOT NULL THEN 'cancelled' ELSE j.status::text END;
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
REVOKE ALL ON FUNCTION transcript_core.apply_outbound_job_lease_v1(uuid,text,uuid,integer,uuid)
 FROM PUBLIC,anon,authenticated,service_role,
 transcript_core_private_callback_runtime_v1,transcript_core_private_callback_executor_v1;
GRANT EXECUTE ON FUNCTION transcript_core.apply_outbound_job_lease_v1(uuid,text,uuid,integer,uuid)
 TO transcript_core_outbound_job_writer_v1;

COMMIT;
