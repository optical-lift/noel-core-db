BEGIN;

-- External mastered originals are a distinct native source form of the
-- existing Radio admission. No generated rendition, manuscript, worker
-- assignment, export receipt, distribution right or publication is invented.
ALTER TABLE titus.radio_verified_artifact_admissions_v1
 ADD COLUMN completed_binding_id uuid UNIQUE REFERENCES titus.radio_completed_production_bindings_v1(binding_id) ON DELETE RESTRICT,
 ADD COLUMN completed_package_sha256 text,
 ALTER COLUMN export_receipt_sha256 DROP NOT NULL,
 DROP CONSTRAINT radio_verified_artifact_admissions_v1_artifact_role_check,
 DROP CONSTRAINT radio_verified_artifact_source_shape_v1,
 DROP CONSTRAINT radio_written_revision_hash_shape_v1,
 ADD CONSTRAINT radio_verified_artifact_source_shape_v2 CHECK ((
   (artifact_role='listening_mp3' AND completed_binding_id IS NULL AND completed_package_sha256 IS NULL
     AND delivery_package_id IS NOT NULL AND written_delivery_package_id IS NULL
     AND source_job_id IS NOT NULL AND source_job_attempt BETWEEN 1 AND 3
     AND source_worker_id IS NOT NULL AND source_assignment_revision IS NOT NULL
     AND completion_receipt_sha256 ~ '^[0-9a-f]{64}$'
     AND export_receipt_sha256 ~ '^[0-9a-f]{64}$'
     AND source_master_sha256 IS NOT NULL AND source_revision_sha256 IS NULL)
   OR
   (artifact_role='written_pdf' AND completed_binding_id IS NULL AND completed_package_sha256 IS NULL
     AND delivery_package_id IS NULL AND written_delivery_package_id IS NOT NULL
     AND source_job_id IS NULL AND source_job_attempt IS NULL
     AND source_worker_id IS NULL AND source_assignment_revision IS NULL AND completion_receipt_sha256 IS NULL
     AND export_receipt_sha256 ~ '^[0-9a-f]{64}$'
     AND source_master_sha256 IS NULL AND source_revision_sha256 ~ '^[0-9a-f]{64}$')
   OR
   (artifact_role='completed_production' AND completed_binding_id IS NOT NULL
     AND completed_package_sha256 ~ '^[0-9a-f]{64}$'
     AND delivery_package_id IS NULL AND written_delivery_package_id IS NULL
     AND source_job_id IS NULL AND source_job_attempt IS NULL
     AND source_worker_id IS NULL AND source_assignment_revision IS NULL AND completion_receipt_sha256 IS NULL
     AND export_receipt_sha256 IS NULL AND source_master_sha256 IS NULL AND source_revision_sha256 IS NULL)
 ) IS TRUE);

-- Current package correspondence, independent of who is requesting it.
-- Every original still has its exact verified native asset and object version;
-- the measured report must match the current audio and metadata members.
-- This private projection conveys evidence, never entitlement.
CREATE VIEW titus.radio_completed_publication_packages_v1 AS
 SELECT b.binding_id,b.intake_id,b.ledger_id,b.producer_id,b.work_id,b.expression_id,b.manifestation_id,
        b.package_sha256,v.report_sha256,v.verified_at,v.structural_report,
        a.asset_id,a.expected_sha256 AS artifact_sha256,a.byte_size,a.storage_bucket,a.storage_path,a.mime_type
 FROM titus.radio_completed_production_bindings_v1 b
 JOIN titus.radio_completed_production_intakes_v1 i ON i.intake_id=b.intake_id
  AND i.ledger_id=b.ledger_id AND i.institution_id=b.producer_id
  AND i.actor_id=b.bound_by_person_id AND i.responsibility_id=b.responsibility_id
 JOIN titus.radio_completed_media_verifications_v1 v ON v.binding_id=b.binding_id
  AND v.package_sha256=b.package_sha256 AND v.verified_by_person_id=b.bound_by_person_id
  AND v.authority_relation_id=b.responsibility_id
 JOIN titus.radio_completed_current_assets_v1 a ON a.intake_id=b.intake_id
  AND a.asset_id=b.primary_asset_id AND a.asset_role='continuous_audio' AND a.ordinal=1 AND a.mime_type='audio/mp4'
 JOIN titus.radio_completed_current_assets_v1 meta ON meta.intake_id=b.intake_id
  AND meta.asset_id=b.metadata_asset_id AND meta.asset_role='publication_metadata' AND meta.mime_type='application/json'
 JOIN wnph.historical_works w ON w.id=b.work_id AND w.status='established' AND w.canonical_label=i.title
 JOIN wnph.expressions e ON e.id=b.expression_id AND e.work_id=w.id AND e.status='established'
 JOIN wnph.manifestations m ON m.id=b.manifestation_id AND m.status='established'
 JOIN wnph.expression_manifestations em ON em.expression_id=e.id AND em.manifestation_id=m.id
  AND em.status='established' AND em.relationship_type='embodied_in'
 WHERE b.package_sha256=titus.radio_completed_package_digest_v1(b.intake_id)
 AND NOT EXISTS(SELECT 1 FROM wnph.expression_manifestations successor WHERE successor.supersedes_relationship_id=em.id)
 AND 1=(SELECT count(*) FROM wnph.expression_manifestations current_em
   WHERE current_em.expression_id=e.id AND current_em.manifestation_id=m.id
   AND NOT EXISTS(SELECT 1 FROM wnph.expression_manifestations successor
     WHERE successor.supersedes_relationship_id=current_em.id))
 AND v.report_sha256=encode(sha256(convert_to(v.structural_report::text,'UTF8')),'hex')
 AND v.structural_report->>'contractVersion'='titus_completed_media_structure_v1'
 AND v.structural_report->>'intakeId'=b.intake_id::text
 AND v.structural_report->'fullAudioDecode'='true'::jsonb
 AND v.structural_report->'embeddedChaptersMatch'='true'::jsonb
 AND v.structural_report->'classDurationsMatch'='true'::jsonb
 AND v.structural_report->'classContentEquivalenceVerified'='false'::jsonb
 AND v.structural_report->'publicationApproved'='false'::jsonb
 AND v.structural_report->'members'=(SELECT jsonb_agg(jsonb_build_object(
   'slotId',x.slot_id,'assetId',x.asset_id,'objectId',x.object_id,'objectVersion',x.object_version,
   'role',x.asset_role,'ordinal',x.ordinal,'sha256',x.expected_sha256,'byteSize',x.byte_size)
   ORDER BY x.asset_role,x.ordinal)
   FROM titus.radio_completed_current_assets_v1 x WHERE x.intake_id=b.intake_id
   AND x.asset_role IN ('continuous_audio','class_audio','publication_metadata'));
REVOKE ALL ON titus.radio_completed_publication_packages_v1 FROM PUBLIC,anon,authenticated,service_role;

-- A producer may explicitly admit the exact independently verified original
-- package. Admission remains private; existing rights, staging, publication
-- and accepted subscription are separately required to circulate it.
CREATE FUNCTION public.titus_radio_admit_completed_production_self_api_v1(p_intake_id uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $admit$
DECLARE i titus.radio_completed_production_intakes_v1%ROWTYPE;
 b titus.radio_completed_production_bindings_v1%ROWTYPE;
 p titus.radio_completed_publication_packages_v1%ROWTYPE;
 a titus.radio_verified_artifact_admissions_v1%ROWTYPE;
BEGIN
 IF p_intake_id IS NULL THEN RAISE EXCEPTION 'exact verified intake required' USING ERRCODE='22023'; END IF;
 PERFORM titus.require_completed_intake_session_v1();
 i:=titus.radio_completed_intake_current_self_v1(p_intake_id);
 IF (titus.require_radio_completed_intake_self_v1(i.ledger_id)->>'responsibilityId')::uuid IS DISTINCT FROM i.responsibility_id
 THEN RAISE EXCEPTION 'current production source authority required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM titus.radio_completed_production_intakes_v1 WHERE intake_id=p_intake_id FOR UPDATE;
 SELECT * INTO b FROM titus.radio_completed_production_bindings_v1 WHERE intake_id=p_intake_id FOR SHARE;
 IF b.binding_id IS NULL THEN RAISE EXCEPTION 'existing signed completed binding required' USING ERRCODE='42501'; END IF;
 -- Existing exact binding replay locks and rechecks custody, current WEM,
 -- producer responsibility and workspace membership.
 PERFORM public.titus_radio_bind_completed_production_self_api_v1(
   p_intake_id,b.work_id,b.expression_id,b.manifestation_id,b.request_id);
 SELECT * INTO p FROM titus.radio_completed_publication_packages_v1 WHERE binding_id=b.binding_id;
 IF p.binding_id IS NULL THEN RAISE EXCEPTION 'current independently verified completed package required' USING ERRCODE='42501'; END IF;
 SELECT * INTO a FROM titus.radio_verified_artifact_admissions_v1 WHERE completed_binding_id=b.binding_id FOR SHARE;
 IF a.admission_id IS NULL THEN
  INSERT INTO titus.radio_verified_artifact_admissions_v1(
    admission_key,work_id,expression_id,manifestation_id,asset_id,artifact_role,artifact_sha256,byte_size,
    readback_sha256,verification_receipt_sha256,verified_at,completed_binding_id,completed_package_sha256)
  VALUES('completed-production:'||b.binding_id::text,b.work_id,b.expression_id,b.manifestation_id,p.asset_id,
    'completed_production',p.artifact_sha256,p.byte_size,p.artifact_sha256,p.report_sha256,p.verified_at,b.binding_id,p.package_sha256)
  RETURNING * INTO a;
 ELSIF (a.work_id,a.expression_id,a.manifestation_id,a.asset_id,a.artifact_role,a.artifact_sha256,
        a.byte_size,a.readback_sha256,a.verification_receipt_sha256,a.verified_at,a.completed_package_sha256)
  IS DISTINCT FROM (b.work_id,b.expression_id,b.manifestation_id,p.asset_id,'completed_production'::text,p.artifact_sha256,
        p.byte_size,p.artifact_sha256,p.report_sha256,p.verified_at,p.package_sha256)
 THEN RAISE EXCEPTION 'conflicting completed package admission' USING ERRCODE='23505'; END IF;
 RETURN jsonb_build_object('contractVersion','titus_radio_completed_production_admission_v1',
  'admissionId',a.admission_id,'intakeId',p_intake_id,'bindingId',b.binding_id,'workId',b.work_id,
  'expressionId',b.expression_id,'editionId',b.manifestation_id,'packageSha256',p.package_sha256,
  'reportSha256',p.report_sha256,'publicationApproved',false);
END $admit$;
REVOKE ALL ON FUNCTION public.titus_radio_admit_completed_production_self_api_v1(uuid)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1,transcript_core_private_callback_executor_v1;
GRANT EXECUTE ON FUNCTION public.titus_radio_admit_completed_production_self_api_v1(uuid) TO authenticated;

COMMIT;
