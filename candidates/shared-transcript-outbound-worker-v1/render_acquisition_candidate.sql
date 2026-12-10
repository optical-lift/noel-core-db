-- HELD B4c-3b-2b-2: pre-render acquisition and heartbeat.
-- No admissions installed, no issuance API, no new runtime execute grants.
-- A future reviewed authority carrier must independently verify actual voice
-- owner consent, scope, evidence and expiry. A digest alone is NOT consent.
BEGIN;
CREATE TABLE transcript_core.outbound_render_dispatch_admissions_v1 (
 job_id uuid PRIMARY KEY REFERENCES transcript_core.processing_jobs(id) ON DELETE RESTRICT,
 input_sha256 text NOT NULL CHECK(input_sha256 ~ '^[0-9a-f]{64}$'),
 narrator_profile_sha256 text NOT NULL CHECK(narrator_profile_sha256 ~ '^[0-9a-f]{64}$'),
 authority_evidence_sha256 text NOT NULL CHECK(authority_evidence_sha256 ~ '^[0-9a-f]{64}$'),
 expires_at timestamptz NOT NULL CHECK(isfinite(expires_at)),
 revoked_at timestamptz CHECK(revoked_at IS NULL OR isfinite(revoked_at))
);
ALTER TABLE transcript_core.outbound_render_dispatch_admissions_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON transcript_core.outbound_render_dispatch_admissions_v1 FROM PUBLIC,anon,authenticated,service_role,
 transcript_core_private_callback_runtime_v1,transcript_core_private_callback_executor_v1,
 transcript_core_moonwell_job_runtime_v1,transcript_core_outbound_job_writer_v1;
CREATE FUNCTION transcript_core.guard_render_dispatch_admission_v1()
 RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog AS $guard$
BEGIN
 IF TG_OP='DELETE' THEN RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='RENDER_ADMISSION_RETENTION_REQUIRED'; END IF;
 IF TG_OP='UPDATE' AND (OLD.revoked_at IS NOT NULL OR NEW.revoked_at IS NULL OR
  (NEW.job_id,NEW.input_sha256,NEW.narrator_profile_sha256,NEW.authority_evidence_sha256,NEW.expires_at)
   IS DISTINCT FROM (OLD.job_id,OLD.input_sha256,OLD.narrator_profile_sha256,OLD.authority_evidence_sha256,OLD.expires_at))
 THEN RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='RENDER_ADMISSION_IMMUTABLE'; END IF;
 RETURN NEW;
END $guard$;
REVOKE ALL ON FUNCTION transcript_core.guard_render_dispatch_admission_v1() FROM PUBLIC,anon,authenticated,service_role,
 transcript_core_private_callback_runtime_v1,transcript_core_private_callback_executor_v1,
 transcript_core_moonwell_job_runtime_v1,transcript_core_outbound_job_writer_v1;
CREATE TRIGGER outbound_render_dispatch_admission_guard_v1
 BEFORE UPDATE OR DELETE ON transcript_core.outbound_render_dispatch_admissions_v1
 FOR EACH ROW EXECUTE FUNCTION transcript_core.guard_render_dispatch_admission_v1();

CREATE FUNCTION transcript_core.require_render_dispatch_admission_v1(p_job uuid)
 RETURNS void LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog AS $admission$
BEGIN
 -- Match exact immutable job and profile, not a caller's declaration.
 -- Admission must cover the full next 120-second lease. Revocation may
 -- still occur after commit: actual host cancellation is a later gate.
 PERFORM 1 FROM transcript_core.outbound_render_dispatch_admissions_v1 a
 JOIN transcript_core.processing_jobs j ON j.id=a.job_id
 WHERE a.job_id=p_job AND j.job_type='admit_private_audiobook'
 AND j.outbound_input_sha256 IS NULL AND j.outbound_render_input_descriptor IS NOT NULL
 AND a.input_sha256=j.outbound_render_input_sha256
 AND a.narrator_profile_sha256=j.outbound_render_input_descriptor#>>'{input,local,narratorProfileSha256}'
 AND a.revoked_at IS NULL AND a.expires_at>clock_timestamp()+interval '120 seconds'
 FOR SHARE OF a;
 IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='OUTBOUND_RENDER_DISPATCH_NOT_ADMITTED'; END IF;
END $admission$;
REVOKE ALL ON FUNCTION transcript_core.require_render_dispatch_admission_v1(uuid) FROM PUBLIC,anon,authenticated,service_role,
 transcript_core_private_callback_runtime_v1,transcript_core_private_callback_executor_v1,transcript_core_moonwell_job_runtime_v1;
GRANT EXECUTE ON FUNCTION transcript_core.require_render_dispatch_admission_v1(uuid) TO transcript_core_outbound_job_writer_v1;

-- No synthetic Auth claims. Recheck current canonical source/profile and
-- persisted producer with existing locks before acquiring the job row.
CREATE FUNCTION transcript_core.require_render_source_current_v1(p_job uuid)
 RETURNS void LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog AS $source$
DECLARE j transcript_core.processing_jobs%ROWTYPE; d jsonb; l jsonb; v_unit record; n integer:=0;
BEGIN
 SELECT * INTO j FROM transcript_core.processing_jobs WHERE id=p_job
 AND job_type='admit_private_audiobook' AND outbound_render_input_descriptor IS NOT NULL;
 IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='OUTBOUND_RENDER_SOURCE_CHANGED'; END IF;
 d:=j.outbound_render_input_descriptor; l:=d#>'{input,local}';
 PERFORM transcript_core.require_outbound_producer_current_v1(j.workspace_id,j.outbound_producer_id,
  j.outbound_session_id,j.outbound_producer_membership_revision);
 PERFORM 1 FROM transcript_core.delivery_profiles f WHERE f.id=j.outbound_profile_id
 AND f.workspace_id=j.workspace_id AND f.profile_key='private_audiobook_mp3'
 AND f.rule_version='native_private_mp3_v1' AND f.display_name='Private audiobook MP3'
 AND f.configuration=d#>'{input,delivery}' FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='OUTBOUND_RENDER_SOURCE_CHANGED'; END IF;
 PERFORM 1 FROM transcript_core.productions p WHERE p.id=j.outbound_production_id
 AND p.workspace_id=j.workspace_id AND p.production_kind='audiobook' AND p.status<>'archived'
 AND p.title=d#>>'{input,title}' FOR SHARE;
 IF NOT FOUND OR EXISTS(SELECT 1 FROM transcript_core.production_masters WHERE production_id=j.outbound_production_id)
 THEN RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='OUTBOUND_RENDER_SOURCE_CHANGED'; END IF;
 PERFORM 1 FROM transcript_core.production_sources ps
 JOIN transcript_core.manuscript_revisions mr ON mr.id=ps.manuscript_revision_id
 JOIN transcript_core.manuscript_documents md ON md.id=mr.manuscript_document_id
 JOIN transcript_core.assets a ON a.id=mr.source_asset_id
 WHERE ps.production_id=j.outbound_production_id AND ps.script_revision_id IS NULL
 AND mr.id=j.outbound_revision_id AND a.id=j.source_asset_id
 AND md.id::text=d->>'documentId' AND md.workspace_id=j.workspace_id
 AND md.title=d#>>'{input,title}' AND mr.source_format=l->>'originalFormat'
 AND mr.content_hash=l->>'extractedSha256' AND a.workspace_id=j.workspace_id
 AND a.provenance_class='manuscript_source' AND a.storage_bucket='transcript-core-script-sources'
 AND a.content_hash=l->>'originalSha256' AND a.byte_size=(l->>'originalByteSize')::bigint
 AND a.storage_path=j.workspace_id::text||'/manuscript/'||a.content_hash||'.'||(l->>'originalFormat')
 AND a.mime_type=(CASE WHEN l->>'originalFormat'='txt' THEN 'text/plain'
 ELSE 'application/vnd.openxmlformats-officedocument.wordprocessingml.document' END)
 FOR SHARE OF ps,mr,md,a;
 IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='OUTBOUND_RENDER_SOURCE_CHANGED'; END IF;
 FOR v_unit IN SELECT sequence,unit_kind,text FROM transcript_core.narration_units
  WHERE manuscript_revision_id=j.outbound_revision_id ORDER BY sequence FOR SHARE LOOP
  n:=n+1;
  IF n<>1 OR v_unit.sequence<>1 OR v_unit.unit_kind<>'paragraph_group'
   OR octet_length(convert_to(v_unit.text,'UTF8')) IS DISTINCT FROM (l->>'extractedByteSize')::integer
   OR encode(sha256(convert_to(v_unit.text,'UTF8')),'hex') IS DISTINCT FROM l->>'extractedSha256'
  THEN RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='OUTBOUND_RENDER_SOURCE_CHANGED'; END IF;
 END LOOP;
 IF n<>1 OR encode(sha256(convert_to(transcript_core.canonical_outbound_input_ascii_v1(d),'UTF8')),'hex')
 IS DISTINCT FROM j.outbound_render_input_sha256
 THEN RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='OUTBOUND_RENDER_SOURCE_CHANGED'; END IF;
END $source$;
REVOKE ALL ON FUNCTION transcript_core.require_render_source_current_v1(uuid) FROM PUBLIC,anon,authenticated,service_role,
 transcript_core_private_callback_runtime_v1,transcript_core_private_callback_executor_v1,transcript_core_moonwell_job_runtime_v1;
GRANT EXECUTE ON FUNCTION transcript_core.require_render_source_current_v1(uuid) TO transcript_core_outbound_job_writer_v1;

ALTER TABLE transcript_core.processing_jobs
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
          AND status<>'ready'))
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
CREATE OR REPLACE FUNCTION transcript_core.guard_outbound_job_row_v1()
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
   IF NEW.outbound_render_input_descriptor IS NOT NULL AND NEW.status='processing' THEN
     PERFORM transcript_core.require_render_dispatch_admission_v1(NEW.id);
   END IF;
   IF TG_OP='UPDATE' AND OLD.status='ready' AND NEW IS DISTINCT FROM OLD THEN
     RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='OUTBOUND_COMPLETION_IMMUTABLE';
   END IF;
   IF TG_OP='INSERT' AND (NEW.status::text <> 'queued' OR NEW.attempt <> 0) THEN
     RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='OUTBOUND_JOB_INITIAL_STATE_REQUIRED';
   END IF;
   IF TG_OP='UPDATE' AND
      (NEW.id,NEW.workspace_id,NEW.source_asset_id,NEW.created_at,
       NEW.outbound_worker_id,NEW.outbound_assignment_revision,NEW.outbound_production_id,NEW.outbound_revision_id,
       NEW.outbound_profile_id,NEW.outbound_producer_id,NEW.outbound_producer_membership_revision,NEW.outbound_session_id,
       NEW.outbound_input_sha256,NEW.outbound_render_input_sha256,NEW.outbound_render_input_descriptor)
       IS DISTINCT FROM
      (OLD.id,OLD.workspace_id,OLD.source_asset_id,OLD.created_at,
       OLD.outbound_worker_id,OLD.outbound_assignment_revision,OLD.outbound_production_id,OLD.outbound_revision_id,
       OLD.outbound_profile_id,OLD.outbound_producer_id,OLD.outbound_producer_membership_revision,OLD.outbound_session_id,
       OLD.outbound_input_sha256,OLD.outbound_render_input_sha256,OLD.outbound_render_input_descriptor) THEN
     RAISE EXCEPTION USING ERRCODE='42501', MESSAGE='OUTBOUND_JOB_INTENT_IMMUTABLE';
   END IF;
 END IF;
 RETURN NEW;
END $guard$;

-- Ready remains prohibited for render jobs until atomic output completion.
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


CREATE OR REPLACE FUNCTION transcript_core_worker_v1.heartbeat_v1(p_workspace uuid,p_job uuid,p_attempt integer,p_lease uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog AS $heartbeat$
DECLARE ctx record; j transcript_core.processing_jobs%ROWTYPE;
BEGIN
 SELECT * INTO STRICT ctx FROM transcript_core.require_moonwell_worker_context_v1(p_workspace);
 SELECT * INTO j FROM transcript_core.processing_jobs WHERE id=p_job AND workspace_id=p_workspace
 AND job_type='admit_private_audiobook' AND outbound_render_input_descriptor IS NULL AND outbound_worker_id=ctx.worker_id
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

CREATE OR REPLACE FUNCTION transcript_core_worker_v1.report_failure_v1(
 p_workspace uuid,p_job uuid,p_attempt integer,p_lease uuid,p_retryable boolean
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog AS $failure$
DECLARE ctx record; j transcript_core.processing_jobs%ROWTYPE;
BEGIN
 IF p_retryable IS NULL THEN RAISE EXCEPTION USING ERRCODE='22023',MESSAGE='OUTBOUND_FAILURE_KIND_REQUIRED'; END IF;
 SELECT * INTO STRICT ctx FROM transcript_core.require_moonwell_worker_context_v1(p_workspace);
 SELECT * INTO j FROM transcript_core.processing_jobs
 WHERE id=p_job AND workspace_id=p_workspace AND job_type='admit_private_audiobook'
 AND outbound_render_input_descriptor IS NULL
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


-- Versioned pre-render acquisition. Old claim still skips all render rows.
-- Both new functions remain ungranted to runtime until reviewed activation.
CREATE FUNCTION transcript_core_worker_v1.claim_render_next_v1(p_workspace uuid)
 RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog AS $claim$
DECLARE ctx record; candidate uuid; j transcript_core.processing_jobs%ROWTYPE; receipt jsonb;
BEGIN
 SELECT * INTO STRICT ctx FROM transcript_core.require_moonwell_worker_context_v1(p_workspace);
 FOR candidate IN SELECT id FROM transcript_core.processing_jobs
 WHERE workspace_id=p_workspace AND job_type='admit_private_audiobook'
 AND outbound_render_input_descriptor IS NOT NULL
 AND outbound_worker_id=ctx.worker_id AND outbound_assignment_revision=ctx.assignment_revision
 AND attempt<3 AND (status='queued' OR (status='failed_retryable' AND outbound_retry_at<=clock_timestamp())
 OR (status='processing' AND outbound_lease_expires_at<=clock_timestamp())) ORDER BY created_at,id LOOP
  BEGIN
   PERFORM transcript_core.require_render_dispatch_admission_v1(candidate);
   PERFORM transcript_core.require_render_source_current_v1(candidate);
   SELECT * INTO j FROM transcript_core.processing_jobs WHERE id=candidate AND workspace_id=p_workspace
   AND job_type='admit_private_audiobook' AND outbound_render_input_descriptor IS NOT NULL
   AND outbound_worker_id=ctx.worker_id AND outbound_assignment_revision=ctx.assignment_revision
   AND attempt<3 AND (status='queued' OR (status='failed_retryable' AND outbound_retry_at<=clock_timestamp())
   OR (status='processing' AND outbound_lease_expires_at<=clock_timestamp())) FOR UPDATE SKIP LOCKED;
   IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='OUTBOUND_RENDER_CANDIDATE_CHANGED'; END IF;
   PERFORM transcript_core.require_outbound_producer_current_v1(j.workspace_id,j.outbound_producer_id,j.outbound_session_id,j.outbound_producer_membership_revision);
   receipt:=transcript_core.apply_outbound_job_lease_v1(j.id,'claim',ctx.worker_id,j.attempt,NULL);
   RETURN receipt||jsonb_build_object('contractVersion','transcript_core_outbound_render_claim_v1',
    'workspaceId',j.workspace_id,'productionId',j.outbound_production_id,'manuscriptRevisionId',j.outbound_revision_id,
    'sourceAssetId',j.source_asset_id,'profileId',j.outbound_profile_id,'inputSha256',j.outbound_render_input_sha256,
    'inputDescriptor',j.outbound_render_input_descriptor,'dispatch_approved',true,'publication_approved',false);
  EXCEPTION WHEN insufficient_privilege THEN
   IF SQLERRM NOT IN ('OUTBOUND_RENDER_DISPATCH_NOT_ADMITTED','OUTBOUND_RENDER_SOURCE_CHANGED',
    'OUTBOUND_RENDER_CANDIDATE_CHANGED','OUTBOUND_PRODUCER_NOT_CURRENT') THEN RAISE; END IF;
  END;
 END LOOP;
 RETURN NULL;
END $claim$;
ALTER FUNCTION transcript_core_worker_v1.claim_render_next_v1(uuid) OWNER TO transcript_core_outbound_job_writer_v1;
REVOKE ALL ON FUNCTION transcript_core_worker_v1.claim_render_next_v1(uuid) FROM PUBLIC,anon,authenticated,service_role,
 transcript_core_private_callback_runtime_v1,transcript_core_private_callback_executor_v1,transcript_core_moonwell_job_runtime_v1;
CREATE FUNCTION transcript_core_worker_v1.heartbeat_render_v1(p_workspace uuid,p_job uuid,p_attempt integer,p_lease uuid,p_input_sha text)
 RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog AS $heartbeat$
DECLARE ctx record; j transcript_core.processing_jobs%ROWTYPE; receipt jsonb;
BEGIN
 SELECT * INTO STRICT ctx FROM transcript_core.require_moonwell_worker_context_v1(p_workspace);
 SELECT * INTO j FROM transcript_core.processing_jobs WHERE id=p_job AND workspace_id=p_workspace
 AND job_type='admit_private_audiobook' AND outbound_render_input_descriptor IS NOT NULL
 AND outbound_render_input_sha256=p_input_sha AND outbound_worker_id=ctx.worker_id
 AND outbound_assignment_revision=ctx.assignment_revision AND attempt=p_attempt AND outbound_lease_id=p_lease;
 IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='OUTBOUND_JOB_UNAVAILABLE'; END IF;
 PERFORM transcript_core.require_render_dispatch_admission_v1(j.id);
 PERFORM transcript_core.require_render_source_current_v1(j.id);
 PERFORM 1 FROM transcript_core.processing_jobs WHERE id=j.id FOR UPDATE;
 PERFORM transcript_core.require_outbound_producer_current_v1(j.workspace_id,j.outbound_producer_id,j.outbound_session_id,j.outbound_producer_membership_revision);
 receipt:=transcript_core.apply_outbound_job_lease_v1(j.id,'heartbeat',ctx.worker_id,p_attempt,p_lease);
 RETURN receipt||jsonb_build_object('contractVersion','transcript_core_outbound_render_lease_v1',
  'workspaceId',j.workspace_id,'productionId',j.outbound_production_id,'manuscriptRevisionId',j.outbound_revision_id,
  'sourceAssetId',j.source_asset_id,'profileId',j.outbound_profile_id,'inputSha256',j.outbound_render_input_sha256,
  'dispatch_approved',true,'publication_approved',false);
END $heartbeat$;
ALTER FUNCTION transcript_core_worker_v1.heartbeat_render_v1(uuid,uuid,integer,uuid,text) OWNER TO transcript_core_outbound_job_writer_v1;
REVOKE ALL ON FUNCTION transcript_core_worker_v1.heartbeat_render_v1(uuid,uuid,integer,uuid,text) FROM PUBLIC,anon,authenticated,service_role,
 transcript_core_private_callback_runtime_v1,transcript_core_private_callback_executor_v1,transcript_core_moonwell_job_runtime_v1;
COMMIT;
