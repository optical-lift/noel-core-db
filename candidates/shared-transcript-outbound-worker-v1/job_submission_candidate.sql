-- HELD B3c-2b: internal workspace assignment and exact source-owned submission.
-- No runtime enrollment, credential, public API, SET membership or release.
-- Install only in a disposable fixture until native completion is fenced.
BEGIN;
-- Assignment relation and revision guard are established by persistence candidate.

-- Internal writer bridge. Only the canonical database owner can invoke it.
-- Its arguments are produced by the private authorization function below;
-- never admit any client or runtime role to this bridge or its owner role.
CREATE FUNCTION transcript_core.insert_outbound_audiobook_job_v1(
 p_workspace uuid,p_production uuid,p_revision uuid,p_asset uuid,p_profile uuid,
 p_worker uuid,p_assignment_revision uuid,p_producer uuid,p_membership_revision uuid,p_session uuid,p_export_id text
) RETURNS uuid LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog AS $insert$
DECLARE j transcript_core.processing_jobs%ROWTYPE;
BEGIN
 IF p_workspace IS NULL OR p_production IS NULL OR p_revision IS NULL OR p_asset IS NULL
 OR p_profile IS NULL OR p_worker IS NULL OR p_assignment_revision IS NULL OR p_producer IS NULL OR p_membership_revision IS NULL OR p_session IS NULL
 OR p_export_id IS NULL OR p_export_id !~ '^[0-9a-f]{64}$' THEN
  RAISE EXCEPTION USING ERRCODE='22023',MESSAGE='EXACT_OUTBOUND_INTENT_REQUIRED';
 END IF;
 -- The caller holds the canonical production lock and assignment lock.
 PERFORM transcript_core.require_outbound_assignment_revision_v1(p_workspace,p_worker,p_assignment_revision);
 SELECT * INTO j FROM transcript_core.processing_jobs
 WHERE job_type='admit_private_audiobook' AND outbound_production_id=p_production FOR UPDATE;
 IF FOUND THEN
  IF (j.workspace_id,j.source_asset_id,j.outbound_revision_id,j.outbound_profile_id,
      j.outbound_worker_id,j.outbound_assignment_revision,j.outbound_producer_id,j.outbound_producer_membership_revision,j.outbound_session_id,j.outbound_input_sha256)
    IS DISTINCT FROM (p_workspace,p_asset,p_revision,p_profile,p_worker,p_assignment_revision,p_producer,p_membership_revision,p_session,p_export_id)
  THEN RAISE EXCEPTION USING ERRCODE='23505',MESSAGE='OUTBOUND_INTENT_CONFLICT'; END IF;
  RETURN j.id;
 END IF;
 INSERT INTO transcript_core.processing_jobs(id,workspace_id,job_type,source_asset_id,
  outbound_production_id,outbound_revision_id,outbound_profile_id,outbound_worker_id,
  outbound_assignment_revision,outbound_producer_id,outbound_producer_membership_revision,outbound_session_id,outbound_input_sha256)
 VALUES(gen_random_uuid(),p_workspace,'admit_private_audiobook',p_asset,
  p_production,p_revision,p_profile,p_worker,p_assignment_revision,p_producer,p_membership_revision,p_session,p_export_id)
 RETURNING id INTO j.id;
 RETURN j.id;
END $insert$;
ALTER FUNCTION transcript_core.insert_outbound_audiobook_job_v1(uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,text)
 OWNER TO transcript_core_outbound_job_writer_v1;
REVOKE ALL ON FUNCTION transcript_core.insert_outbound_audiobook_job_v1(uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,text)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1,transcript_core_private_callback_executor_v1;
GRANT EXECUTE ON FUNCTION transcript_core.insert_outbound_audiobook_job_v1(uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,text)
 TO postgres;

-- This private source operation is still owner-only, not a Data API RPC.
-- Verified signed transport must eventually supply auth.uid/jwt; no claims
-- are accepted as function arguments. No ability to choose a worker ID.
CREATE FUNCTION transcript_core.submit_outbound_audiobook_job_v1(
 p_workspace uuid,p_production uuid,p_revision uuid,p_asset uuid,p_profile uuid,p_export_id text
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
 IF p_export_id IS NULL OR p_export_id !~ '^[0-9a-f]{64}$' THEN
   RAISE EXCEPTION USING ERRCODE='22023',MESSAGE='EXACT_EXPORT_ID_REQUIRED';
 END IF;
 src:=transcript_core.check_outbound_audiobook_source_v1(
  p_workspace,p_production,p_revision,p_asset,p_profile);
 v_producer:=(src->>'producerId')::uuid;
 v_session:=(src->>'producerSessionId')::uuid;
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
 v_job:=transcript_core.insert_outbound_audiobook_job_v1(p_workspace,p_production,
  p_revision,p_asset,p_profile,v_worker,v_assignment_revision,v_producer,v_membership_revision,v_session,p_export_id);
 -- A blocked writer call must not consume the authorization deadline.
 IF (auth.jwt()->>'exp')::bigint<=extract(epoch FROM clock_timestamp())
 OR NOT EXISTS(SELECT 1 FROM auth.sessions s WHERE s.id=v_session AND s.user_id=v_producer
  AND (s.not_after IS NULL OR s.not_after>clock_timestamp())) THEN
  RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='OUTBOUND_PRODUCER_EXPIRED';
 END IF;
 -- No lease token, producer bearer, source body or publication authority.
 RETURN jsonb_build_object('contractVersion','transcript_core_outbound_submission_v1',
  'jobId',v_job,'workspaceId',p_workspace,'productionId',p_production,
  'manuscriptRevisionId',p_revision,'sourceAssetId',p_asset,'profileId',p_profile,
  'exportId',p_export_id,'publication_approved',false);
END $submit$;
REVOKE ALL ON FUNCTION transcript_core.submit_outbound_audiobook_job_v1(uuid,uuid,uuid,uuid,uuid,text)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1,
 transcript_core_private_callback_executor_v1,transcript_core_outbound_job_writer_v1;
COMMIT;
