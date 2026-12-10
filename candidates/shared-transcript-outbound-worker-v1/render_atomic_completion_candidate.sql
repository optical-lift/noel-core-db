-- HELD B4c-3b-2c-1: atomic native completion and immutable render output.
-- Existing native implementation is shared by both job contracts. No runtime
-- grants, real dispatch admission, credential, voice or publication.
BEGIN;
ALTER TABLE transcript_core.processing_jobs
 ADD COLUMN outbound_render_output_proposal jsonb,
 ADD COLUMN outbound_render_output_sha256 text,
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
ALTER TABLE transcript_core.processing_jobs ADD CONSTRAINT processing_jobs_render_output_v1 CHECK (
 CASE WHEN job_type='admit_private_audiobook' AND outbound_render_input_descriptor IS NOT NULL AND status='ready' THEN
 outbound_render_output_proposal IS NOT NULL AND jsonb_typeof(outbound_render_output_proposal)='object'
 AND outbound_render_output_sha256 IS NOT NULL AND outbound_render_output_sha256 ~ '^[0-9a-f]{64}$'
 AND outbound_render_output_proposal->>'inputSha256' IS NOT DISTINCT FROM outbound_render_input_sha256
 AND outbound_render_output_proposal->>'jobId' IS NOT DISTINCT FROM id::text
 AND outbound_render_output_proposal->>'artifactSha256' IS NOT DISTINCT FROM outbound_completion_receipt#>>'{binding,artifact_sha256}'
 AND outbound_render_output_proposal->>'exportReceiptSha256' IS NOT DISTINCT FROM outbound_completion_receipt#>>'{binding,export_receipt_sha256}'
 AND outbound_render_output_proposal->'publication_approved' IS NOT DISTINCT FROM 'false'::jsonb
 ELSE outbound_render_output_proposal IS NULL AND outbound_render_output_sha256 IS NULL END);
GRANT UPDATE(outbound_render_output_proposal,outbound_render_output_sha256) ON transcript_core.processing_jobs TO transcript_core_outbound_job_writer_v1;

CREATE FUNCTION transcript_core.fence_render_output_v1(
 p_job uuid,p_production uuid,p_workspace uuid,p_revision uuid,p_asset uuid,p_profile uuid,
 p_producer uuid,p_session uuid,p_attempt integer,p_lease uuid,p_output jsonb,p_evidence jsonb,
 p_timeline jsonb,p_receipt jsonb
) RETURNS void LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog AS $fence$
DECLARE j transcript_core.processing_jobs%ROWTYPE; l jsonb; k text; h text;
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
GRANT EXECUTE ON FUNCTION transcript_core.canonical_outbound_input_ascii_v1(jsonb) TO transcript_core_outbound_job_writer_v1;
ALTER FUNCTION transcript_core.fence_render_output_v1(uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,integer,uuid,jsonb,jsonb,jsonb,jsonb)
 OWNER TO transcript_core_outbound_job_writer_v1;
REVOKE ALL ON FUNCTION transcript_core.fence_render_output_v1(uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,integer,uuid,jsonb,jsonb,jsonb,jsonb)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1,
 transcript_core_private_callback_executor_v1,transcript_core_moonwell_job_runtime_v1;
GRANT EXECUTE ON FUNCTION transcript_core.fence_render_output_v1(uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,integer,uuid,jsonb,jsonb,jsonb,jsonb) TO postgres;

CREATE FUNCTION transcript_core.complete_verified_listening_with_output_internal_v1(
 p_production_id uuid,p_manuscript_revision_id uuid,p_master_ordinal integer,
 p_delivery_profile_id uuid,p_profile_rule_version text,p_profile_configuration jsonb,
 p_timeline_manifest jsonb,p_evidence jsonb,
 p_job uuid,p_attempt integer,p_lease uuid,p_output jsonb
) RETURNS jsonb LANGUAGE plpgsql SECURITY INVOKER SET search_path TO pg_catalog AS $complete$
DECLARE
 v_uid uuid; v_claims jsonb; v_session uuid; v_expiry bigint; v_workspace uuid;
 v_original transcript_core.assets%ROWTYPE;
 v_original_object storage.objects%ROWTYPE; v_master_object storage.objects%ROWTYPE; v_mp3_object storage.objects%ROWTYPE;
 v_master_asset uuid; v_mp3_asset uuid; v_master transcript_core.production_masters%ROWTYPE;
 v_package transcript_core.delivery_packages%ROWTYPE; v_package_ids uuid[];
 v_report jsonb; v_binding jsonb; v_k text; v_receipt jsonb; v_fixed_profile jsonb;
BEGIN
 IF p_output IS NOT NULL AND p_job IS NULL THEN
  RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='OUTBOUND_COMPLETION_INTENT_MISMATCH';
 END IF;
 IF p_production_id IS NULL OR p_manuscript_revision_id IS NULL OR p_master_ordinal IS NULL OR p_master_ordinal<1 OR
 p_delivery_profile_id IS NULL OR p_profile_rule_version IS NULL OR length(p_profile_rule_version) NOT BETWEEN 1 AND 200 OR
 jsonb_typeof(p_profile_configuration) IS DISTINCT FROM 'object' OR
 jsonb_typeof(p_timeline_manifest) IS DISTINCT FROM 'object' OR p_timeline_manifest='{}'::jsonb OR
 octet_length(p_timeline_manifest::text)>1048576 OR
 jsonb_typeof(p_evidence) IS DISTINCT FROM 'object'
 THEN RAISE EXCEPTION 'exact completion intent required' USING ERRCODE='22023'; END IF;
 IF NOT (p_evidence ?& ARRAY['original_object_id','original_object_version','original_sha256','original_byte_size',
 'extracted_sha256','intake_receipt_sha256','master_object_id','master_object_version','master_sha256','master_byte_size',
 'mp3_object_id','mp3_object_version','mp3_sha256','mp3_byte_size','export_receipt_sha256','export_id','publication_approved'])
 OR (SELECT count(*) FROM jsonb_object_keys(p_evidence))<>17 OR
 p_evidence->'publication_approved' IS DISTINCT FROM 'false'::jsonb
 THEN RAISE EXCEPTION 'exact verified production evidence required' USING ERRCODE='22023'; END IF;
 FOREACH v_k IN ARRAY ARRAY['original_object_id','master_object_id','mp3_object_id'] LOOP
  IF jsonb_typeof(p_evidence->v_k) IS DISTINCT FROM 'string' OR
  p_evidence->>v_k !~ '^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$'
  THEN RAISE EXCEPTION 'invalid object identity' USING ERRCODE='22023'; END IF;
 END LOOP;
 FOREACH v_k IN ARRAY ARRAY['original_object_version','master_object_version','mp3_object_version'] LOOP
  IF jsonb_typeof(p_evidence->v_k) IS DISTINCT FROM 'string' OR
  length(p_evidence->>v_k) NOT BETWEEN 1 AND 200 OR p_evidence->>v_k ~ '[[:cntrl:]]'
  THEN RAISE EXCEPTION 'invalid object version' USING ERRCODE='22023'; END IF;
 END LOOP;
 FOREACH v_k IN ARRAY ARRAY['original_sha256','extracted_sha256','intake_receipt_sha256','master_sha256','mp3_sha256','export_receipt_sha256','export_id'] LOOP
  IF jsonb_typeof(p_evidence->v_k) IS DISTINCT FROM 'string' OR p_evidence->>v_k !~ '^[0-9a-f]{64}$'
  THEN RAISE EXCEPTION 'invalid source digest' USING ERRCODE='22023'; END IF;
 END LOOP;
 FOREACH v_k IN ARRAY ARRAY['original_byte_size','master_byte_size','mp3_byte_size'] LOOP
  IF jsonb_typeof(p_evidence->v_k) IS DISTINCT FROM 'number' OR
  p_evidence->>v_k !~ '^[1-9][0-9]{0,9}$'
  THEN RAISE EXCEPTION 'invalid verified byte size' USING ERRCODE='22023'; END IF;
 END LOOP;
 IF (p_evidence->>'original_byte_size')::bigint>8388608 OR
 (p_evidence->>'master_byte_size')::bigint>2147483648 OR
 (p_evidence->>'mp3_byte_size')::bigint>536870912 OR
 p_evidence->>'master_object_id'=p_evidence->>'mp3_object_id' OR
 p_evidence->>'master_sha256'=p_evidence->>'mp3_sha256'
 THEN RAISE EXCEPTION 'distinct bounded render evidence required' USING ERRCODE='22023'; END IF;

 -- Native Transcript Core authority, not a Titus license or a browser actor.
 -- The carrier must validate the real JWT before establishing these claims.
 v_uid:=auth.uid(); v_claims:=auth.jwt();
 IF v_uid IS NULL OR v_claims->>'role' IS DISTINCT FROM 'authenticated' OR
 coalesce(v_claims->>'is_anonymous','true')<>'false' OR
 coalesce(v_claims->>'session_id','')!~'^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$' OR
 coalesce(v_claims->>'exp','')!~'^[0-9]{1,12}$'
 THEN RAISE EXCEPTION 'current signed production session required' USING ERRCODE='42501'; END IF;
 v_session:=(v_claims->>'session_id')::uuid; v_expiry:=(v_claims->>'exp')::bigint;
 IF v_expiry<=extract(epoch from clock_timestamp())
 THEN RAISE EXCEPTION 'current signed production session required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM auth.users u WHERE u.id=v_uid AND u.deleted_at IS NULL
 AND u.email_confirmed_at IS NOT NULL AND (u.banned_until IS NULL OR u.banned_until<=clock_timestamp()) FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'current signed production session required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM auth.sessions s WHERE s.id=v_session AND s.user_id=v_uid
 AND (s.not_after IS NULL OR s.not_after>clock_timestamp()) FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'current signed production session required' USING ERRCODE='42501'; END IF;

 SELECT p.workspace_id INTO v_workspace FROM transcript_core.productions p WHERE p.id=p_production_id;
 IF v_workspace IS NULL THEN RAISE EXCEPTION 'production unavailable' USING ERRCODE='42501'; END IF;
 IF p_job IS NOT NULL THEN
  v_fixed_profile:=public.transcript_core_private_mp3_profile_self_api_v1(v_workspace,false);
  IF v_fixed_profile->>'profileId' IS DISTINCT FROM p_delivery_profile_id::text
   OR v_fixed_profile->>'ruleVersion' IS DISTINCT FROM p_profile_rule_version
   OR v_fixed_profile->'configuration' IS DISTINCT FROM p_profile_configuration THEN
   RAISE EXCEPTION USING ERRCODE='23514',MESSAGE='OUTBOUND_FIXED_PROFILE_MISMATCH';
  END IF;
 END IF;
 PERFORM 1 FROM transcript_core.workspace_memberships m WHERE m.workspace_id=v_workspace AND m.user_id=v_uid
 AND m.role IN ('owner','editor') FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'production unavailable' USING ERRCODE='42501'; END IF;
 -- Serialize this native production completion; retain original identities.
 PERFORM 1 FROM transcript_core.productions p WHERE p.id=p_production_id AND p.workspace_id=v_workspace
 AND p.status<>'archived' FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'production unavailable' USING ERRCODE='42501'; END IF;
 -- Same production lock as submission, including when no job exists yet.
 IF EXISTS(SELECT 1 FROM transcript_core.processing_jobs j
 WHERE j.job_type='admit_private_audiobook' AND j.outbound_production_id=p_production_id) THEN
  IF p_job IS NULL OR p_attempt IS NULL OR p_lease IS NULL THEN
   RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='OUTBOUND_COMPLETION_LEASE_REQUIRED';
  END IF;
  IF NOT EXISTS(SELECT 1 FROM transcript_core.productions WHERE id=p_production_id AND production_kind='audiobook') THEN
   RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='OUTBOUND_PRODUCTION_UNAVAILABLE';
  END IF;
  IF p_master_ordinal<>1 OR EXISTS(SELECT 1 FROM transcript_core.production_masters m WHERE m.production_id=p_production_id) THEN
   RAISE EXCEPTION USING ERRCODE='23505',MESSAGE='OUTBOUND_FIRST_COMPLETION_ONLY';
  END IF;
 ELSIF p_job IS NOT NULL OR p_attempt IS NOT NULL OR p_lease IS NOT NULL THEN
  RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='OUTBOUND_COMPLETION_INTENT_MISMATCH';
 END IF;
 SELECT a.* INTO v_original
 FROM transcript_core.production_sources ps
 JOIN transcript_core.manuscript_revisions mr ON mr.id=ps.manuscript_revision_id
 JOIN transcript_core.manuscript_documents md ON md.id=mr.manuscript_document_id
 JOIN transcript_core.assets a ON a.id=mr.source_asset_id
 WHERE ps.production_id=p_production_id AND ps.script_revision_id IS NULL
 AND mr.id=p_manuscript_revision_id AND md.workspace_id=v_workspace
 AND a.workspace_id=v_workspace AND mr.content_hash=p_evidence->>'extracted_sha256'
 AND a.content_hash=p_evidence->>'original_sha256'
 AND a.byte_size=(p_evidence->>'original_byte_size')::bigint
 AND a.provenance_class='manuscript_source' AND a.storage_bucket='transcript-core-script-sources'
 FOR SHARE OF ps,mr,md,a;
 IF NOT FOUND THEN RAISE EXCEPTION 'exact native manuscript revision required' USING ERRCODE='23514'; END IF;
 PERFORM 1 FROM transcript_core.delivery_profiles p WHERE p.id=p_delivery_profile_id AND p.workspace_id=v_workspace
 AND p.rule_version=p_profile_rule_version AND p.configuration=p_profile_configuration FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'current delivery profile mismatch' USING ERRCODE='23514'; END IF;

 IF p_job IS NOT NULL THEN
  IF p_output IS NULL THEN
  PERFORM transcript_core.fence_outbound_completion_v1(p_job,p_production_id,v_workspace,
   p_manuscript_revision_id,v_original.id,p_delivery_profile_id,v_uid,v_session,
   p_evidence->>'export_id',p_attempt,p_lease,NULL);
  ELSE
   PERFORM transcript_core.fence_render_output_v1(p_job,p_production_id,v_workspace,
    p_manuscript_revision_id,v_original.id,p_delivery_profile_id,v_uid,v_session,
    p_attempt,p_lease,p_output,p_evidence,p_timeline_manifest,NULL);
  END IF;
 END IF;
 v_original_object:=transcript_core.require_verified_listening_object_v1(v_workspace,
 (p_evidence->>'original_object_id')::uuid,p_evidence->>'original_object_version',
 v_original.storage_bucket,v_original.mime_type,v_original.byte_size);
 IF v_original_object.name IS DISTINCT FROM v_original.storage_path
 THEN RAISE EXCEPTION 'native original carrier mismatch' USING ERRCODE='23514'; END IF;
 v_master_object:=transcript_core.require_verified_listening_object_v1(v_workspace,
 (p_evidence->>'master_object_id')::uuid,p_evidence->>'master_object_version',
 'transcript-core-generated-renders','audio/wav',(p_evidence->>'master_byte_size')::bigint);
 v_mp3_object:=transcript_core.require_verified_listening_object_v1(v_workspace,
 (p_evidence->>'mp3_object_id')::uuid,p_evidence->>'mp3_object_version',
 'transcript-core-generated-renders','audio/mpeg',(p_evidence->>'mp3_byte_size')::bigint);
 IF p_job IS NOT NULL AND (
   v_original_object.name IS DISTINCT FROM v_workspace::text||'/manuscript/'||(p_evidence->>'original_sha256')||
      CASE WHEN v_original.mime_type='text/plain' THEN '.txt' ELSE '.docx' END
   OR v_master_object.name IS DISTINCT FROM v_workspace::text||'/'||p_production_id::text||'/listening/'||(p_evidence->>'master_sha256')||'.wav'
   OR v_mp3_object.name IS DISTINCT FROM v_workspace::text||'/'||p_production_id::text||'/listening/'||(p_evidence->>'mp3_sha256')||'.mp3'
 ) THEN RAISE EXCEPTION USING ERRCODE='23514',MESSAGE='OUTBOUND_RENDER_PATH_MISMATCH'; END IF;
 IF v_master_object.name=v_mp3_object.name
 THEN RAISE EXCEPTION 'distinct generated renders required' USING ERRCODE='23514'; END IF;

 v_master_asset:=transcript_core.register_verified_listening_render_v1(v_workspace,v_master_object,
 p_evidence->>'master_sha256','audio/wav',(p_evidence->>'master_byte_size')::bigint);
 v_mp3_asset:=transcript_core.register_verified_listening_render_v1(v_workspace,v_mp3_object,
 p_evidence->>'mp3_sha256','audio/mpeg',(p_evidence->>'mp3_byte_size')::bigint);
 INSERT INTO transcript_core.production_masters(production_id,ordinal,audio_asset_id,timeline_manifest)
 VALUES(p_production_id,p_master_ordinal,v_master_asset,p_timeline_manifest)
 ON CONFLICT(production_id,ordinal) DO NOTHING;
 SELECT * INTO STRICT v_master FROM transcript_core.production_masters
 WHERE production_id=p_production_id AND ordinal=p_master_ordinal FOR SHARE;
 IF v_master.audio_asset_id IS DISTINCT FROM v_master_asset OR v_master.timeline_manifest IS DISTINCT FROM p_timeline_manifest
 THEN RAISE EXCEPTION 'existing production master conflicts' USING ERRCODE='23505'; END IF;

 v_report:=jsonb_build_object('contractVersion','transcript_core_verified_listening_completion_v1',
 'manuscriptRevisionId',p_manuscript_revision_id,'deliveryProfileVersion',p_profile_rule_version,
 'deliveryProfileConfiguration',p_profile_configuration,'verifiedCarrierEvidence',p_evidence,
 'publication_approved',false);
 SELECT array_agg(dp.id) INTO v_package_ids FROM (
 SELECT p.id FROM transcript_core.delivery_packages p WHERE p.production_master_id=v_master.id
 AND p.delivery_profile_id=p_delivery_profile_id FOR UPDATE
 ) dp;
 IF coalesce(cardinality(v_package_ids),0)>1
 THEN RAISE EXCEPTION 'ambiguous existing delivery package' USING ERRCODE='23505'; END IF;
 IF coalesce(cardinality(v_package_ids),0)=0 THEN
  INSERT INTO transcript_core.delivery_packages(production_master_id,delivery_profile_id,status,validation_report)
  VALUES(v_master.id,p_delivery_profile_id,'exported',v_report) RETURNING * INTO v_package;
 ELSE
  SELECT * INTO STRICT v_package FROM transcript_core.delivery_packages WHERE id=v_package_ids[1];
  IF v_package.status<>'exported' OR v_package.validation_report IS DISTINCT FROM v_report
  THEN RAISE EXCEPTION 'existing delivery package conflicts' USING ERRCODE='23505'; END IF;
 END IF;
 v_binding:=transcript_core.bind_verified_listening_delivery_artifact_v1(v_package.id,v_mp3_asset,
 p_evidence->>'mp3_sha256',(p_evidence->>'mp3_byte_size')::bigint,
 p_evidence->>'master_sha256',p_evidence->>'export_receipt_sha256');
 -- Recheck elapsed session deadline; locks above fence source revocations.
 IF v_expiry<=extract(epoch from clock_timestamp()) OR NOT EXISTS(
 SELECT 1 FROM auth.sessions s WHERE s.id=v_session AND s.user_id=v_uid
 AND (s.not_after IS NULL OR s.not_after>clock_timestamp()))
 THEN RAISE EXCEPTION 'current signed production session required' USING ERRCODE='42501'; END IF;
 v_receipt:=jsonb_build_object('contractVersion','transcript_core_verified_listening_completion_v1',
 'productionId',p_production_id,'manuscriptRevisionId',p_manuscript_revision_id,
 'productionMasterId',v_master.id,'binding',v_binding,'publication_approved',false);
 IF p_job IS NOT NULL THEN
  IF p_output IS NULL THEN
  PERFORM transcript_core.fence_outbound_completion_v1(p_job,p_production_id,v_workspace,
   p_manuscript_revision_id,v_original.id,p_delivery_profile_id,v_uid,v_session,
   p_evidence->>'export_id',p_attempt,p_lease,v_receipt);
  ELSE
   PERFORM transcript_core.fence_render_output_v1(p_job,p_production_id,v_workspace,
    p_manuscript_revision_id,v_original.id,p_delivery_profile_id,v_uid,v_session,
    p_attempt,p_lease,p_output,p_evidence,p_timeline_manifest,v_receipt);
  END IF;
 END IF;
 RETURN v_receipt;
END $complete$;
REVOKE ALL ON FUNCTION transcript_core.complete_verified_listening_with_output_internal_v1(uuid,uuid,integer,uuid,text,jsonb,jsonb,jsonb,uuid,integer,uuid,jsonb)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1,
 transcript_core_private_callback_executor_v1,transcript_core_moonwell_job_runtime_v1,transcript_core_outbound_job_writer_v1;

CREATE OR REPLACE FUNCTION transcript_core.complete_verified_listening_with_job_internal_v1(
 p_production_id uuid,p_manuscript_revision_id uuid,p_master_ordinal integer,
 p_delivery_profile_id uuid,p_profile_rule_version text,p_profile_configuration jsonb,
 p_timeline_manifest jsonb,p_evidence jsonb,p_job uuid,p_attempt integer,p_lease uuid
) RETURNS jsonb LANGUAGE sql SECURITY INVOKER SET search_path=pg_catalog AS $legacy$
 SELECT transcript_core.complete_verified_listening_with_output_internal_v1(
 p_production_id,p_manuscript_revision_id,p_master_ordinal,p_delivery_profile_id,p_profile_rule_version,
 p_profile_configuration,p_timeline_manifest,p_evidence,p_job,p_attempt,p_lease,NULL)
$legacy$;
COMMIT;
