-- HELD internal native completion: no new live runtime grant or deployment.
BEGIN;
ALTER TABLE transcript_core.processing_jobs
 ADD COLUMN outbound_completion_receipt jsonb,
 ADD COLUMN outbound_completed_lease_sha256 text,
 DROP CONSTRAINT processing_jobs_outbound_scope_v1,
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
      WHEN 'ready' THEN attempt BETWEEN 1 AND 3 AND outbound_lease_id IS NULL
        AND outbound_lease_expires_at IS NULL AND outbound_retry_at IS NULL
        AND outbound_cancelled_at IS NULL AND error_code IS NULL AND finished_at IS NOT NULL
      ELSE false
    END
  ELSE
    outbound_worker_id IS NULL AND outbound_assignment_revision IS NULL AND outbound_production_id IS NULL
    AND outbound_revision_id IS NULL AND outbound_profile_id IS NULL
    AND outbound_producer_id IS NULL AND outbound_producer_membership_revision IS NULL AND outbound_session_id IS NULL
    AND outbound_input_sha256 IS NULL AND outbound_lease_id IS NULL
    AND outbound_lease_expires_at IS NULL AND outbound_retry_at IS NULL
    AND outbound_cancelled_at IS NULL
  END);
ALTER TABLE transcript_core.processing_jobs
 ADD CONSTRAINT processing_jobs_outbound_receipt_v1 CHECK (
 CASE WHEN job_type='admit_private_audiobook' AND status='ready' THEN
  outbound_completed_lease_sha256 IS NOT NULL
  AND outbound_completed_lease_sha256 ~ '^[0-9a-f]{64}$'
  AND outbound_completion_receipt IS NOT NULL
  AND jsonb_typeof(outbound_completion_receipt)='object'
  AND outbound_completion_receipt->>'contractVersion' IS NOT DISTINCT FROM 'transcript_core_verified_listening_completion_v1'
  AND outbound_completion_receipt->>'productionId' IS NOT DISTINCT FROM outbound_production_id::text
  AND outbound_completion_receipt->>'manuscriptRevisionId' IS NOT DISTINCT FROM outbound_revision_id::text
  AND outbound_completion_receipt->'publication_approved' IS NOT DISTINCT FROM 'false'::jsonb
 ELSE outbound_completion_receipt IS NULL AND outbound_completed_lease_sha256 IS NULL END);
GRANT UPDATE(outbound_completion_receipt,outbound_completed_lease_sha256) ON transcript_core.processing_jobs TO transcript_core_outbound_job_writer_v1;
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

-- Fixed writer-owned operation; only canonical owner may enter this helper.
-- Native routine already holds production, producer and source locks.
CREATE FUNCTION transcript_core.fence_outbound_completion_v1(
 p_job uuid,p_production uuid,p_workspace uuid,p_revision uuid,p_asset uuid,p_profile uuid,
 p_producer uuid,p_session uuid,p_export text,p_attempt integer,p_lease uuid,p_receipt jsonb
) RETURNS void LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog AS $fence$
DECLARE j transcript_core.processing_jobs%ROWTYPE;
BEGIN
 SELECT * INTO j FROM transcript_core.processing_jobs WHERE id=p_job
 AND job_type='admit_private_audiobook' AND outbound_production_id=p_production
 AND workspace_id=p_workspace AND outbound_revision_id=p_revision AND source_asset_id=p_asset
 AND outbound_profile_id=p_profile AND outbound_producer_id=p_producer
 AND outbound_session_id=p_session AND outbound_input_sha256=p_export FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='OUTBOUND_COMPLETION_INTENT_MISMATCH'; END IF;
 PERFORM transcript_core.require_outbound_producer_current_v1(j.workspace_id,j.outbound_producer_id,
 j.outbound_session_id,j.outbound_producer_membership_revision);
 PERFORM transcript_core.apply_outbound_job_lease_v1(j.id,'assert_current',j.outbound_worker_id,p_attempt,p_lease);
 IF p_receipt IS NOT NULL THEN
  UPDATE transcript_core.processing_jobs SET status='ready',outbound_completion_receipt=p_receipt,
   outbound_completed_lease_sha256=encode(sha256(convert_to(p_lease::text,'UTF8')),'hex'),
   outbound_lease_id=NULL,outbound_lease_expires_at=NULL,outbound_retry_at=NULL,
   claimed_at=NULL,heartbeat_at=NULL,finished_at=clock_timestamp(),error_code=NULL
  WHERE id=j.id;
 END IF;
END $fence$;
ALTER FUNCTION transcript_core.fence_outbound_completion_v1(uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,integer,uuid,jsonb)
 OWNER TO transcript_core_outbound_job_writer_v1;
REVOKE ALL ON FUNCTION transcript_core.fence_outbound_completion_v1(uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,integer,uuid,jsonb)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1,
 transcript_core_private_callback_executor_v1,transcript_core_moonwell_job_runtime_v1;
GRANT EXECUTE ON FUNCTION transcript_core.fence_outbound_completion_v1(uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,integer,uuid,jsonb) TO postgres;

-- Derived from exact released native source blob e7128fdcc3bba7e9eeee2015c23bea8f565e3bfa.
-- All native evidence and storage validations retained; old signature delegates
-- with no job context and cannot complete a worker-managed production.
CREATE FUNCTION transcript_core.complete_verified_listening_with_job_internal_v1(
 p_production_id uuid,p_manuscript_revision_id uuid,p_master_ordinal integer,
 p_delivery_profile_id uuid,p_profile_rule_version text,p_profile_configuration jsonb,
 p_timeline_manifest jsonb,p_evidence jsonb,
 p_job uuid,p_attempt integer,p_lease uuid
) RETURNS jsonb LANGUAGE plpgsql SECURITY INVOKER SET search_path TO pg_catalog AS $complete$
DECLARE
 v_uid uuid; v_claims jsonb; v_session uuid; v_expiry bigint; v_workspace uuid;
 v_original transcript_core.assets%ROWTYPE;
 v_original_object storage.objects%ROWTYPE; v_master_object storage.objects%ROWTYPE; v_mp3_object storage.objects%ROWTYPE;
 v_master_asset uuid; v_mp3_asset uuid; v_master transcript_core.production_masters%ROWTYPE;
 v_package transcript_core.delivery_packages%ROWTYPE; v_package_ids uuid[];
 v_report jsonb; v_binding jsonb; v_k text; v_receipt jsonb; v_fixed_profile jsonb;
BEGIN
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
  PERFORM transcript_core.fence_outbound_completion_v1(p_job,p_production_id,v_workspace,
   p_manuscript_revision_id,v_original.id,p_delivery_profile_id,v_uid,v_session,
   p_evidence->>'export_id',p_attempt,p_lease,NULL);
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
  PERFORM transcript_core.fence_outbound_completion_v1(p_job,p_production_id,v_workspace,
   p_manuscript_revision_id,v_original.id,p_delivery_profile_id,v_uid,v_session,
   p_evidence->>'export_id',p_attempt,p_lease,v_receipt);
 END IF;
 RETURN v_receipt;
END $complete$;
REVOKE ALL ON FUNCTION transcript_core.complete_verified_listening_with_job_internal_v1(uuid,uuid,integer,uuid,text,jsonb,jsonb,jsonb,uuid,integer,uuid)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1,
 transcript_core_private_callback_executor_v1,transcript_core_moonwell_job_runtime_v1,transcript_core_outbound_job_writer_v1;
CREATE OR REPLACE FUNCTION transcript_core.complete_verified_listening_production_v1(
 p_production_id uuid,p_manuscript_revision_id uuid,p_master_ordinal integer,
 p_delivery_profile_id uuid,p_profile_rule_version text,p_profile_configuration jsonb,
 p_timeline_manifest jsonb,p_evidence jsonb
) RETURNS jsonb LANGUAGE sql SECURITY INVOKER SET search_path TO pg_catalog AS $legacy$
 SELECT transcript_core.complete_verified_listening_with_job_internal_v1(
  p_production_id,p_manuscript_revision_id,p_master_ordinal,p_delivery_profile_id,
  p_profile_rule_version,p_profile_configuration,p_timeline_manifest,p_evidence,NULL,NULL,NULL)
$legacy$;
REVOKE ALL ON FUNCTION transcript_core.complete_verified_listening_production_v1(uuid,uuid,integer,uuid,text,jsonb,jsonb,jsonb)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1,
 transcript_core_private_callback_executor_v1,transcript_core_moonwell_job_runtime_v1,transcript_core_outbound_job_writer_v1;
-- Fixed historical receipt recovery: no completion, render, lease renewal
-- or publication authority. The completed lease token is never stored raw.
-- Authenticated worker context and current producer eligibility are required;
-- the receipt confirms a past commit, not current media availability.
CREATE FUNCTION transcript_core_worker_v1.recover_completion_v1(
 p_workspace uuid,p_job uuid,p_attempt integer,p_lease uuid,p_export_id text
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog AS $recover$
DECLARE ctx record; j transcript_core.processing_jobs%ROWTYPE;
BEGIN
 IF p_workspace IS NULL OR p_job IS NULL OR p_attempt IS NULL OR p_attempt NOT BETWEEN 1 AND 3
 OR p_lease IS NULL OR p_export_id IS NULL OR p_export_id !~ '^[0-9a-f]{64}$' THEN
  RAISE EXCEPTION USING ERRCODE='22023',MESSAGE='OUTBOUND_RECOVERY_INTENT_REQUIRED';
 END IF;
 SELECT * INTO STRICT ctx FROM transcript_core.require_moonwell_worker_context_v1(p_workspace);
 SELECT * INTO j FROM transcript_core.processing_jobs
 WHERE id=p_job AND workspace_id=p_workspace AND job_type='admit_private_audiobook'
 AND outbound_worker_id=ctx.worker_id AND outbound_assignment_revision=ctx.assignment_revision
 AND attempt=p_attempt AND outbound_input_sha256=p_export_id FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='OUTBOUND_RECOVERY_UNAVAILABLE'; END IF;
 PERFORM transcript_core.require_outbound_producer_current_v1(j.workspace_id,j.outbound_producer_id,
  j.outbound_session_id,j.outbound_producer_membership_revision);
 IF j.status='ready' AND j.outbound_completed_lease_sha256=encode(sha256(convert_to(p_lease::text,'UTF8')),'hex') THEN
  RETURN jsonb_build_object('contractVersion','transcript_core_outbound_completion_recovery_v1',
   'jobId',j.id,'attempt',j.attempt,'exportId',j.outbound_input_sha256,'state','committed',
   'completionReceipt',j.outbound_completion_receipt,'publication_approved',false);
 ELSIF j.status='processing' AND j.outbound_lease_id=p_lease AND j.outbound_lease_expires_at>clock_timestamp() THEN
  RETURN jsonb_build_object('contractVersion','transcript_core_outbound_completion_recovery_v1',
   'jobId',j.id,'attempt',j.attempt,'exportId',j.outbound_input_sha256,'state','not_committed',
   'completionReceipt',NULL,'publication_approved',false);
 ELSE
  RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='OUTBOUND_RECOVERY_UNAVAILABLE';
 END IF;
END $recover$;
ALTER FUNCTION transcript_core_worker_v1.recover_completion_v1(uuid,uuid,integer,uuid,text)
 OWNER TO transcript_core_outbound_job_writer_v1;
REVOKE ALL ON FUNCTION transcript_core_worker_v1.recover_completion_v1(uuid,uuid,integer,uuid,text)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1,
 transcript_core_private_callback_executor_v1;
GRANT EXECUTE ON FUNCTION transcript_core_worker_v1.recover_completion_v1(uuid,uuid,integer,uuid,text)
 TO transcript_core_moonwell_job_runtime_v1;

COMMIT;
