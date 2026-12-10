-- HELD B4c-3b-1: persist pre-render intent in canonical jobs, dispatch barred.
-- Old outbound_input_sha256 retains selected export semantics, never a render digest.
-- No voice permission, actual worker activation, output admission or runtime grant.
BEGIN;
ALTER TABLE transcript_core.processing_jobs
 ADD COLUMN outbound_render_input_sha256 text,
 ADD COLUMN outbound_render_input_descriptor jsonb,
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
          AND (status='queued' OR (status='failed_terminal' AND error_code='OWNER_CANCELLED' AND attempt=0))))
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
GRANT INSERT(outbound_render_input_sha256,outbound_render_input_descriptor)
 ON transcript_core.processing_jobs TO transcript_core_outbound_job_writer_v1;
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

-- Same owner-internal writer boundary and first-production uniqueness.
-- Only validated owner-side function supplies exact descriptor and digest.
CREATE FUNCTION transcript_core.insert_outbound_render_intent_v1(
 p_workspace uuid,p_production uuid,p_revision uuid,p_asset uuid,p_profile uuid,
 p_worker uuid,p_assignment_revision uuid,p_producer uuid,p_membership_revision uuid,p_session uuid,p_input_sha text,p_descriptor jsonb
) RETURNS uuid LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog AS $insert$
DECLARE j transcript_core.processing_jobs%ROWTYPE;
BEGIN
 IF p_workspace IS NULL OR p_production IS NULL OR p_revision IS NULL OR p_asset IS NULL
 OR p_profile IS NULL OR p_worker IS NULL OR p_assignment_revision IS NULL OR p_producer IS NULL OR p_membership_revision IS NULL OR p_session IS NULL
 OR p_input_sha IS NULL OR p_input_sha !~ '^[0-9a-f]{64}$'
 OR p_descriptor IS NULL OR jsonb_typeof(p_descriptor)<>'object' THEN
  RAISE EXCEPTION USING ERRCODE='22023',MESSAGE='EXACT_OUTBOUND_INTENT_REQUIRED';
 END IF;
 -- The caller holds the canonical production lock and assignment lock.
 PERFORM transcript_core.require_outbound_assignment_revision_v1(p_workspace,p_worker,p_assignment_revision);
 SELECT * INTO j FROM transcript_core.processing_jobs
 WHERE job_type='admit_private_audiobook' AND outbound_production_id=p_production FOR UPDATE;
 IF FOUND THEN
  IF (j.workspace_id,j.source_asset_id,j.outbound_revision_id,j.outbound_profile_id,
      j.outbound_worker_id,j.outbound_assignment_revision,j.outbound_producer_id,j.outbound_producer_membership_revision,j.outbound_session_id,j.outbound_render_input_sha256,j.outbound_render_input_descriptor)
    IS DISTINCT FROM (p_workspace,p_asset,p_revision,p_profile,p_worker,p_assignment_revision,p_producer,p_membership_revision,p_session,p_input_sha,p_descriptor)
  OR j.outbound_input_sha256 IS NOT NULL
  THEN RAISE EXCEPTION USING ERRCODE='23505',MESSAGE='OUTBOUND_INTENT_CONFLICT'; END IF;
  RETURN j.id;
 END IF;
 INSERT INTO transcript_core.processing_jobs(id,workspace_id,job_type,source_asset_id,
  outbound_production_id,outbound_revision_id,outbound_profile_id,outbound_worker_id,
  outbound_assignment_revision,outbound_producer_id,outbound_producer_membership_revision,outbound_session_id,outbound_render_input_sha256,outbound_render_input_descriptor)
 VALUES(gen_random_uuid(),p_workspace,'admit_private_audiobook',p_asset,
  p_production,p_revision,p_profile,p_worker,p_assignment_revision,p_producer,p_membership_revision,p_session,p_input_sha,p_descriptor)
 RETURNING id INTO j.id;
 RETURN j.id;
END $insert$;
ALTER FUNCTION transcript_core.insert_outbound_render_intent_v1(uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,jsonb)
 OWNER TO transcript_core_outbound_job_writer_v1;
REVOKE ALL ON FUNCTION transcript_core.insert_outbound_render_intent_v1(uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,jsonb)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1,transcript_core_private_callback_executor_v1,transcript_core_moonwell_job_runtime_v1;
GRANT EXECUTE ON FUNCTION transcript_core.insert_outbound_render_intent_v1(uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,jsonb)
 TO postgres;

-- Deliberately NOT a dispatch operation: old claim excludes these rows and
-- the constraint forbids processing or ready until a separate reviewed contract.
CREATE FUNCTION transcript_core.persist_outbound_render_intent_v1(
 p_workspace uuid,p_production uuid,p_revision uuid,p_asset uuid,p_profile uuid,p_descriptor jsonb
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $submit$
DECLARE
 src jsonb;
 v_worker uuid;
 v_assignment_revision uuid;
 v_job uuid;
 v_producer uuid;
 v_membership_revision uuid;
 v_session uuid;
BEGIN
 src:=transcript_core.check_outbound_render_input_v1(
  p_workspace,p_production,p_revision,p_asset,p_profile,p_descriptor);
 v_producer:=auth.uid();
 v_session:=(auth.jwt()->>'session_id')::uuid;
 SELECT m.outbound_authorization_revision INTO v_membership_revision
 FROM transcript_core.workspace_memberships m
 WHERE m.workspace_id=p_workspace AND m.user_id=v_producer AND m.role IN ('owner','editor')
 FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='OUTBOUND_PRODUCER_NOT_CURRENT'; END IF;
 SELECT a.worker_id,a.assignment_revision INTO v_worker,v_assignment_revision FROM transcript_core.outbound_worker_assignments_v1 a
 WHERE a.workspace_id=p_workspace AND a.enabled IS TRUE FOR SHARE;
 IF NOT FOUND THEN
  RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='OUTBOUND_WORKER_NOT_ASSIGNED';
 END IF;
 -- Recheck elapsed deadline after potentially waiting on the assignment.
 IF (auth.jwt()->>'exp')::bigint<=extract(epoch FROM clock_timestamp())
 OR NOT EXISTS(SELECT 1 FROM auth.sessions s WHERE s.id=v_session AND s.user_id=v_producer
  AND (s.not_after IS NULL OR s.not_after>clock_timestamp())) THEN
  RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='OUTBOUND_PRODUCER_EXPIRED';
 END IF;
 v_job:=transcript_core.insert_outbound_render_intent_v1(p_workspace,p_production,
  p_revision,p_asset,p_profile,v_worker,v_assignment_revision,v_producer,v_membership_revision,v_session,src->>'inputSha256',p_descriptor);
 -- A blocked writer call must not consume the authorization deadline.
 IF (auth.jwt()->>'exp')::bigint<=extract(epoch FROM clock_timestamp())
 OR NOT EXISTS(SELECT 1 FROM auth.sessions s WHERE s.id=v_session AND s.user_id=v_producer
  AND (s.not_after IS NULL OR s.not_after>clock_timestamp())) THEN
  RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='OUTBOUND_PRODUCER_EXPIRED';
 END IF;
 -- No lease token, producer bearer, source body or publication authority.
 RETURN jsonb_build_object('contractVersion','transcript_core_outbound_render_intent_v1',
  'jobId',v_job,'workspaceId',p_workspace,'productionId',p_production,
  'manuscriptRevisionId',p_revision,'sourceAssetId',p_asset,'profileId',p_profile,
  'inputSha256',src->>'inputSha256','dispatch_approved',false,'publication_approved',false);
END $submit$;
REVOKE ALL ON FUNCTION transcript_core.persist_outbound_render_intent_v1(uuid,uuid,uuid,uuid,uuid,jsonb)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1,
 transcript_core_private_callback_executor_v1,transcript_core_outbound_job_writer_v1,transcript_core_moonwell_job_runtime_v1;


CREATE OR REPLACE FUNCTION transcript_core_worker_v1.claim_next_v1(p_workspace uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog AS $claim$
DECLARE ctx record; j transcript_core.processing_jobs%ROWTYPE; receipt jsonb;
BEGIN
 SELECT * INTO STRICT ctx FROM transcript_core.require_moonwell_worker_context_v1(p_workspace);
 -- Do not let a stale producer obstruct later eligible work. The
 -- inner subtransaction releases the candidate row lock on the exact
 -- producer denial. Other errors propagate; no job is silently rewritten.
 FOR j IN SELECT * FROM transcript_core.processing_jobs
 WHERE workspace_id=p_workspace AND job_type='admit_private_audiobook'
 AND outbound_render_input_descriptor IS NULL
 AND outbound_worker_id=ctx.worker_id AND outbound_assignment_revision=ctx.assignment_revision
 AND attempt<3 AND (status='queued' OR
 (status='failed_retryable' AND outbound_retry_at<=clock_timestamp()) OR
 (status='processing' AND outbound_lease_expires_at<=clock_timestamp()))
 ORDER BY created_at,id LOOP
  BEGIN
   SELECT * INTO j FROM transcript_core.processing_jobs q
   WHERE q.id=j.id AND q.workspace_id=p_workspace AND q.job_type='admit_private_audiobook'
   AND q.outbound_render_input_descriptor IS NULL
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


COMMIT;
