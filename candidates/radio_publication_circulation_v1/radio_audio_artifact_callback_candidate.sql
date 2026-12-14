DO $radio_signed_callback_preflight$
BEGIN
 IF to_regnamespace('transcript_core_callback_v1') IS NULL THEN
  RAISE EXCEPTION 'Radio artifact callback requires the released private callback namespace';
 END IF;
 IF to_regrole('transcript_core_private_callback_executor_v1') IS NULL
  OR to_regrole('transcript_core_private_callback_runtime_v1') IS NULL THEN
  RAISE EXCEPTION 'Radio artifact callback requires the released callback identities';
 END IF;
 IF to_regprocedure('transcript_core.complete_verified_listening_with_job_internal_v1(uuid,uuid,integer,uuid,text,jsonb,jsonb,jsonb,uuid,integer,uuid)') IS NULL THEN
  RAISE EXCEPTION 'Radio artifact callback requires the assignment-fenced native completion';
 END IF;
 IF to_regprocedure('transcript_core.require_outbound_assignment_revision_v1(uuid,uuid,uuid)') IS NULL THEN
  RAISE EXCEPTION 'Radio artifact callback requires the current worker assignment fence';
 END IF;
 IF to_regclass('transcript_core.processing_jobs') IS NULL
  OR to_regclass('transcript_core.outbound_worker_assignments_v1') IS NULL
  OR to_regclass('transcript_core.outbound_worker_principals_v1') IS NULL THEN
  RAISE EXCEPTION 'Radio artifact callback requires canonical outbound job and worker records';
 END IF;
END
$radio_signed_callback_preflight$;

CREATE FUNCTION transcript_core_callback_v1.private_complete_and_admit_radio_audio_v1(
 p_job_id uuid,p_attempt integer,p_lease_id uuid,p_ledger_id uuid,
 p_work_id uuid,p_expression_id uuid,p_manifestation_id uuid,
 p_master_ordinal integer,p_delivery_profile_id uuid,p_profile_rule_version text,
 p_profile_configuration jsonb,p_timeline_manifest jsonb,p_evidence jsonb,p_output jsonb
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path TO pg_catalog AS $radio_audio_admission$
<<radio_audio_callback>>
DECLARE worker_id uuid; job transcript_core.processing_jobs%ROWTYPE;
 bind_row titus.radio_transcript_source_bindings_v1%ROWTYPE;
 native_receipt jsonb; receipt_sha text; package_id uuid; asset_id uuid;
 package_artifact transcript_core.delivery_package_artifacts%ROWTYPE;
 asset transcript_core.assets%ROWTYPE; admission titus.radio_verified_artifact_admissions_v1%ROWTYPE;
 new_id uuid; expected_lease_sha text;
BEGIN
 IF session_user<>'transcript_core_private_callback_runtime_v1' THEN
  RAISE EXCEPTION 'dedicated private callback runtime required' USING ERRCODE='42501';
 END IF;
 IF p_job_id IS NULL OR p_attempt IS NULL OR p_attempt NOT BETWEEN 1 AND 3
  OR p_lease_id IS NULL OR p_ledger_id IS NULL OR p_work_id IS NULL
  OR p_expression_id IS NULL OR p_manifestation_id IS NULL OR
  p_master_ordinal IS DISTINCT FROM 1 OR p_delivery_profile_id IS NULL
  OR (p_output IS NOT NULL AND jsonb_typeof(p_output) IS DISTINCT FROM 'object')
 THEN RAISE EXCEPTION 'exact leased Radio audio completion required' USING ERRCODE='22023'; END IF;

 SELECT c.worker_id INTO worker_id FROM transcript_core.outbound_callback_principals_v1 c
 JOIN pg_roles r ON r.oid=c.principal_oid
 WHERE r.rolname=session_user AND c.enabled IS TRUE FOR SHARE OF c;
 IF worker_id IS NULL THEN RAISE EXCEPTION 'active callback principal mapping required' USING ERRCODE='42501'; END IF;

 SELECT * INTO job FROM transcript_core.processing_jobs j
 WHERE j.id=p_job_id AND j.job_type='admit_private_audiobook'
 FOR UPDATE;
 IF job.id IS NULL OR job.outbound_worker_id IS DISTINCT FROM worker_id
  OR job.outbound_production_id IS NULL OR job.outbound_revision_id IS NULL
  OR job.workspace_id IS NULL OR job.outbound_assignment_revision IS NULL
 THEN RAISE EXCEPTION 'assigned outbound job unavailable' USING ERRCODE='42501'; END IF;
 PERFORM transcript_core.require_outbound_assignment_revision_v1(
  job.workspace_id,job.outbound_worker_id,job.outbound_assignment_revision);

 SELECT * INTO bind_row FROM titus.radio_transcript_source_bindings_v1 b
 WHERE b.ledger_id=p_ledger_id AND b.workspace_id=job.workspace_id
  AND b.production_id=job.outbound_production_id
  AND b.manuscript_revision_id=job.outbound_revision_id
  AND b.work_id=p_work_id AND b.expression_id=p_expression_id
  AND b.manifestation_id=p_manifestation_id
  AND b.source_asset_id=job.source_asset_id
 FOR SHARE;
 IF bind_row.binding_id IS NULL THEN
  RAISE EXCEPTION 'exact institution-bound source correspondence required' USING ERRCODE='42501';
 END IF;

 expected_lease_sha:=encode(sha256(convert_to(p_lease_id::text,'UTF8')),'hex');
 SELECT * INTO admission FROM titus.radio_verified_artifact_admissions_v1 a
 WHERE a.source_job_id=p_job_id AND a.source_job_attempt=p_attempt;
 IF admission.admission_id IS NOT NULL THEN
  IF job.status::text<>'ready' OR job.outbound_completed_lease_sha256 IS DISTINCT FROM expected_lease_sha
   OR job.outbound_completion_receipt IS NULL
   OR admission.work_id IS DISTINCT FROM p_work_id
   OR admission.expression_id IS DISTINCT FROM p_expression_id
   OR admission.manifestation_id IS DISTINCT FROM p_manifestation_id
   OR admission.completion_receipt_sha256 IS DISTINCT FROM
      encode(sha256(convert_to(job.outbound_completion_receipt::text,'UTF8')),'hex')
   OR (job.outbound_completion_receipt->>'productionId') IS DISTINCT FROM job.outbound_production_id::text
   OR (job.outbound_completion_receipt->>'manuscriptRevisionId') IS DISTINCT FROM job.outbound_revision_id::text
  THEN RAISE EXCEPTION 'conflicting or revoked completed-artifact replay' USING ERRCODE='23505'; END IF;
  RETURN jsonb_build_object('contractVersion','titus_radio_verified_artifact_admission_v1',
   'admissionId',admission.admission_id,'alreadyExists',true,
   'publication_approved',false);
 END IF;
 IF job.status::text<>'processing' OR job.attempt IS DISTINCT FROM p_attempt
  OR job.outbound_lease_id IS DISTINCT FROM p_lease_id
  OR job.outbound_lease_expires_at IS NULL OR job.outbound_lease_expires_at<=clock_timestamp()
 THEN RAISE EXCEPTION 'current outbound job lease required' USING ERRCODE='42501'; END IF;
 IF job.outbound_profile_id IS DISTINCT FROM p_delivery_profile_id
  OR (
   job.outbound_render_input_descriptor IS NULL AND (
    p_output IS NOT NULL
    OR job.outbound_input_sha256 IS DISTINCT FROM p_evidence->>'export_id'
   )
  )
  OR (
   job.outbound_render_input_descriptor IS NOT NULL AND (
    p_output IS NULL
    OR job.outbound_revision_id::text IS DISTINCT FROM p_output->>'manuscriptRevisionId'
    OR job.outbound_render_input_sha256 IS DISTINCT FROM p_output->>'inputSha256'
    OR p_output->>'exportId' IS DISTINCT FROM p_evidence->>'export_id'
   )
  )
 THEN RAISE EXCEPTION 'completion evidence does not match assigned source job' USING ERRCODE='23514'; END IF;

 native_receipt:=transcript_core_callback_v1.private_complete_outbound_listening_v1(
  job.outbound_production_id,job.outbound_revision_id,p_master_ordinal,
  p_delivery_profile_id,p_profile_rule_version,p_profile_configuration,
  p_timeline_manifest,p_evidence,p_job_id,p_attempt,p_lease_id,p_output);
 receipt_sha:=encode(sha256(convert_to(native_receipt::text,'UTF8')),'hex');
 package_id:=(native_receipt#>>'{binding,delivery_package_id}')::uuid;
 asset_id:=(native_receipt#>>'{binding,asset_id}')::uuid;
 IF package_id IS NULL OR asset_id IS NULL THEN
  RAISE EXCEPTION 'native Transcript Core completion omitted exact package binding' USING ERRCODE='23514'; END IF;

 SELECT * INTO package_artifact FROM transcript_core.delivery_package_artifacts b
 WHERE b.delivery_package_id=package_id AND b.asset_id=radio_audio_callback.asset_id
  AND b.artifact_role='listening_mp3'
  AND b.artifact_sha256=p_evidence->>'mp3_sha256'
  AND b.byte_size=(p_evidence->>'mp3_byte_size')::bigint
  AND b.source_master_sha256=p_evidence->>'master_sha256'
  AND b.export_receipt_sha256=p_evidence->>'export_receipt_sha256'
 FOR SHARE;
 IF package_artifact.delivery_package_id IS NULL THEN
  RAISE EXCEPTION 'native verified delivery artifact binding unavailable' USING ERRCODE='23514'; END IF;
 SELECT * INTO asset FROM transcript_core.assets x
 WHERE x.id=asset_id AND x.workspace_id=job.workspace_id
  AND x.provenance_class='generated_render'
  AND x.storage_bucket='transcript-core-generated-renders'
  AND x.content_hash=package_artifact.artifact_sha256
  AND x.mime_type='audio/mpeg' AND x.byte_size=package_artifact.byte_size
 FOR SHARE;
 IF asset.id IS NULL THEN RAISE EXCEPTION 'verified private audio asset mismatch' USING ERRCODE='23514'; END IF;

 INSERT INTO titus.radio_verified_artifact_admissions_v1(
  admission_key,work_id,expression_id,manifestation_id,delivery_package_id,
  asset_id,artifact_role,artifact_sha256,byte_size,source_master_sha256,
  export_receipt_sha256,readback_sha256,verification_receipt_sha256,verified_at,
  source_job_id,source_job_attempt,source_worker_id,source_assignment_revision,
  completion_receipt_sha256)
 VALUES('radio-outbound-job:'||p_job_id::text||':'||p_attempt::text,
  p_work_id,p_expression_id,p_manifestation_id,package_id,asset_id,'listening_mp3',
  package_artifact.artifact_sha256,package_artifact.byte_size,
  package_artifact.source_master_sha256,package_artifact.export_receipt_sha256,
  package_artifact.artifact_sha256,receipt_sha,clock_timestamp(),
  p_job_id,p_attempt,job.outbound_worker_id,job.outbound_assignment_revision,receipt_sha)
 RETURNING admission_id INTO new_id;
 RETURN jsonb_build_object('contractVersion','titus_radio_verified_artifact_admission_v1',
  'admissionId',new_id,'alreadyExists',false,'publication_approved',false);
END
$radio_audio_admission$;

REVOKE ALL ON FUNCTION transcript_core_callback_v1.private_complete_and_admit_radio_audio_v1(
 uuid,integer,uuid,uuid,uuid,uuid,uuid,integer,uuid,text,jsonb,jsonb,jsonb,jsonb)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1,
 transcript_core_moonwell_job_runtime_v1;
GRANT EXECUTE ON FUNCTION transcript_core_callback_v1.private_complete_and_admit_radio_audio_v1(
 uuid,integer,uuid,uuid,uuid,uuid,uuid,integer,uuid,text,jsonb,jsonb,jsonb,jsonb)
 TO transcript_core_private_callback_executor_v1;
