-- HELD B3c-2a: internal source validation for first audiobook job submission.
-- Not a runtime entry point. No new grant, job insert, or producer delegation.
-- Future facade must verify its transport independently and retain these locks
-- through canonical submission. The existing profile API rechecks Auth/session.
BEGIN;
CREATE FUNCTION transcript_core.check_outbound_audiobook_source_v1(
 p_workspace uuid,p_production uuid,p_revision uuid,p_asset uuid,p_profile uuid
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER
 SET search_path=pg_catalog AS $source$
DECLARE
 v_profile jsonb;
 v_uid uuid;
 v_claims jsonb;
 v_session uuid;
 v_source record;
BEGIN
 IF p_workspace IS NULL OR p_production IS NULL OR p_revision IS NULL
    OR p_asset IS NULL OR p_profile IS NULL THEN
   RAISE EXCEPTION USING ERRCODE='22023',MESSAGE='EXACT_OUTBOUND_SOURCE_REQUIRED';
 END IF;
 -- Reuse the released fixed profile reader; false never establishes a profile.
 -- It authenticates the producer from the verified request context, checks
 -- persisted user/session + membership, and locks those rows and the profile.
 v_profile:=public.transcript_core_private_mp3_profile_self_api_v1(p_workspace,false);
 v_uid:=auth.uid();
 v_claims:=auth.jwt();
 v_session:=(v_claims->>'session_id')::uuid;
 IF v_profile->>'profileId' IS DISTINCT FROM p_profile::text
    OR v_profile->>'ruleVersion' IS DISTINCT FROM 'native_private_mp3_v1'
    OR v_profile->'publication_approved' IS DISTINCT FROM 'false'::jsonb THEN
   RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='OUTBOUND_PROFILE_MISMATCH';
 END IF;
 -- Same production row serialized by existing native completion. The eventual
 -- submission must insert while this lock is held, not call then release.
 PERFORM 1 FROM transcript_core.productions p
 WHERE p.id=p_production AND p.workspace_id=p_workspace
 AND p.production_kind='audiobook' AND p.status<>'archived'
 FOR UPDATE;
 IF NOT FOUND THEN
   RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='OUTBOUND_PRODUCTION_UNAVAILABLE';
 END IF;
 SELECT md.id AS document_id,mr.content_hash AS extracted_hash,
        a.content_hash AS original_hash,a.byte_size AS original_size,
        a.storage_path AS original_path,a.mime_type AS original_mime
 INTO v_source
 FROM transcript_core.production_sources ps
 JOIN transcript_core.manuscript_revisions mr ON mr.id=ps.manuscript_revision_id
 JOIN transcript_core.manuscript_documents md ON md.id=mr.manuscript_document_id
 JOIN transcript_core.assets a ON a.id=mr.source_asset_id
 WHERE ps.production_id=p_production AND ps.script_revision_id IS NULL
 AND mr.id=p_revision AND a.id=p_asset AND md.workspace_id=p_workspace
 AND a.workspace_id=p_workspace AND a.provenance_class='manuscript_source'
 AND a.storage_bucket='transcript-core-script-sources'
 AND a.content_hash ~ '^[0-9a-f]{64}$' AND mr.content_hash ~ '^[0-9a-f]{64}$'
 AND a.byte_size BETWEEN 1 AND 8388608
 AND ((a.mime_type='text/plain' AND a.storage_path=p_workspace::text||'/manuscript/'||a.content_hash||'.txt')
   OR (a.mime_type='application/vnd.openxmlformats-officedocument.wordprocessingml.document'
       AND a.storage_path=p_workspace::text||'/manuscript/'||a.content_hash||'.docx'))
 FOR SHARE OF ps,mr,md,a;
 IF NOT FOUND THEN
   RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='OUTBOUND_SOURCE_MISMATCH';
 END IF;
 IF EXISTS(SELECT 1 FROM transcript_core.production_masters m WHERE m.production_id=p_production) THEN
   RAISE EXCEPTION USING ERRCODE='23505',MESSAGE='OUTBOUND_FIRST_ADMISSION_ONLY';
 END IF;
 -- The profile check held current session rows. Recheck time after source
 -- locks; a wait may have consumed the original authorization deadline.
 IF (v_claims->>'exp')::bigint<=extract(epoch from clock_timestamp())
 OR NOT EXISTS(SELECT 1 FROM auth.sessions s WHERE s.id=v_session AND s.user_id=v_uid
               AND (s.not_after IS NULL OR s.not_after>clock_timestamp())) THEN
   RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='OUTBOUND_PRODUCER_EXPIRED';
 END IF;
 RETURN jsonb_build_object(
  'contractVersion','transcript_core_outbound_audiobook_source_v1',
  'workspaceId',p_workspace,'productionId',p_production,'manuscriptRevisionId',p_revision,
  'documentId',v_source.document_id,'sourceAssetId',p_asset,'profileId',p_profile,
  'profileRuleVersion',v_profile->>'ruleVersion','profileConfiguration',v_profile->'configuration',
  'producerId',v_uid,'producerSessionId',v_session,'originalSha256',v_source.original_hash,
  'originalByteSize',v_source.original_size,'extractedSha256',v_source.extracted_hash,
  'publication_approved',false);
END $source$;
REVOKE ALL ON FUNCTION transcript_core.check_outbound_audiobook_source_v1(uuid,uuid,uuid,uuid,uuid)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1,
 transcript_core_private_callback_executor_v1,transcript_core_outbound_job_writer_v1;
COMMIT;
