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


-- Exact existing publication operation extensions; no alternate stage or publish.
-- Completed productions require both audio and written circulation permission,
-- plus exact producer Ledger correspondence. Admission is still not publication.

CREATE OR REPLACE FUNCTION public.titus_radio_stage_edition_self_api_v1(
 p_ledger_id uuid,p_program_id uuid,p_work_id uuid,p_expression_id uuid,
 p_manifestation_id uuid,p_artifact_admission_id uuid,p_right_id uuid,p_request_id uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $stage$
DECLARE a jsonb; actor uuid; s titus.radio_publication_staging_v1%ROWTYPE; admission titus.radio_verified_artifact_admissions_v1%ROWTYPE; right_row titus.radio_distribution_rights_v1%ROWTYPE;
BEGIN
 IF p_ledger_id IS NULL OR p_program_id IS NULL OR p_work_id IS NULL OR p_expression_id IS NULL
 OR p_manifestation_id IS NULL OR p_artifact_admission_id IS NULL OR p_right_id IS NULL OR p_request_id IS NULL
 THEN RAISE EXCEPTION 'exact Edition staging required' USING ERRCODE='22023'; END IF;
 a:=titus.require_radio_operator_self_v1(p_ledger_id,'stage_edition');
 actor:=(a->>'personId')::uuid;
 PERFORM 1 FROM titus.radio_programs_v1 p JOIN titus.radio_stations_v1 st ON st.station_id=p.station_id
 WHERE p.program_id=p_program_id AND p.retired_at IS NULL AND st.ledger_id=p_ledger_id AND st.retired_at IS NULL
 FOR SHARE OF p,st;
 IF NOT FOUND THEN RAISE EXCEPTION 'staging program unavailable' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM ledger.ledgers WHERE id=p_ledger_id AND ledger_state='active' AND retired_at IS NULL FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'staging Ledger unavailable' USING ERRCODE='42501'; END IF;
 SELECT * INTO admission FROM titus.radio_verified_artifact_admissions_v1
 WHERE admission_id=p_artifact_admission_id AND work_id=p_work_id
 AND expression_id=p_expression_id AND manifestation_id=p_manifestation_id FOR SHARE;
 IF admission.admission_id IS NULL THEN RAISE EXCEPTION 'verified artifact unavailable' USING ERRCODE='42501'; END IF;
 IF admission.artifact_role='completed_production' THEN
  IF NOT EXISTS(SELECT 1 FROM titus.radio_completed_publication_packages_v1 cp
   WHERE cp.binding_id=admission.completed_binding_id AND cp.ledger_id=p_ledger_id
    AND cp.work_id=admission.work_id AND cp.expression_id=admission.expression_id
    AND cp.manifestation_id=admission.manifestation_id AND cp.asset_id=admission.asset_id
    AND cp.package_sha256=admission.completed_package_sha256 AND cp.report_sha256=admission.verification_receipt_sha256
    AND cp.artifact_sha256=admission.artifact_sha256 AND cp.byte_size=admission.byte_size)
   THEN RAISE EXCEPTION 'current completed package unavailable to this Ledger' USING ERRCODE='42501'; END IF;
 ELSIF NOT EXISTS(SELECT 1 FROM titus.radio_verified_artifact_packages_v1 b
  JOIN transcript_core.assets asset ON asset.id=b.asset_id AND asset.storage_bucket='transcript-core-generated-renders'
   AND asset.content_hash=b.artifact_sha256 AND asset.byte_size=b.byte_size
  WHERE b.package_id=coalesce(admission.delivery_package_id,admission.written_delivery_package_id) AND b.asset_id=admission.asset_id
   AND b.artifact_sha256=admission.artifact_sha256 AND b.byte_size=admission.byte_size
   AND b.source_master_sha256 IS NOT DISTINCT FROM admission.source_master_sha256
   AND b.export_receipt_sha256=admission.export_receipt_sha256
   AND ((admission.artifact_role='listening_mp3' AND asset.mime_type='audio/mpeg')
     OR (admission.artifact_role='written_pdf' AND asset.mime_type='application/pdf')))
 THEN RAISE EXCEPTION 'verified artifact role or export correspondence unavailable' USING ERRCODE='42501'; END IF;
 SELECT * INTO right_row FROM titus.radio_distribution_rights_v1 r
 WHERE r.right_id=p_right_id AND r.work_id=p_work_id AND r.expression_id=p_expression_id
 AND r.manifestation_id=p_manifestation_id AND r.valid_from<=clock_timestamp()
 AND (r.valid_until IS NULL OR r.valid_until>clock_timestamp())
 AND 'private_catalog'=ANY(r.permitted_operations)
 AND ((admission.artifact_role='listening_mp3' AND 'private_stream'=ANY(r.permitted_operations))
  OR (admission.artifact_role='written_pdf' AND 'private_read'=ANY(r.permitted_operations))
  OR (admission.artifact_role='completed_production' AND r.permitted_operations @> ARRAY['private_stream','private_read']::text[]))
 AND NOT EXISTS(SELECT 1 FROM titus.radio_distribution_rights_v1 n WHERE n.supersedes_right_id=r.right_id)
 FOR SHARE;
 IF right_row.right_id IS NULL THEN RAISE EXCEPTION 'current exact distribution right unavailable' USING ERRCODE='42501'; END IF;
 IF NOT EXISTS(SELECT 1 FROM wnph.rights_components c JOIN wnph.rights_determinations d ON d.id=c.determination_id
  WHERE c.id=right_row.rights_component_id AND d.overall_status='cleared'
   AND c.component_status IN ('public_domain','reuse_permitted','licensed')
   AND c.supersedes_component_id IS NULL AND d.supersedes_determination_id IS NULL
   AND c.rationale IS NOT NULL AND btrim(c.rationale)<>''
   AND ((c.work_id=p_work_id AND c.expression_id IS NULL AND c.manifestation_id IS NULL)
    OR (c.expression_id=p_expression_id AND c.work_id IS NULL AND c.manifestation_id IS NULL)
    OR (c.manifestation_id=p_manifestation_id AND c.work_id IS NULL AND c.expression_id IS NULL)))
 THEN RAISE EXCEPTION 'source-backed exact rights evidence is not cleared' USING ERRCODE='42501'; END IF;
 IF NOT EXISTS(SELECT 1 FROM wnph.expressions e WHERE e.id=p_expression_id AND e.work_id=p_work_id)
 OR NOT EXISTS(SELECT 1 FROM wnph.expression_manifestations em
   WHERE em.expression_id=p_expression_id AND em.manifestation_id=p_manifestation_id)
 THEN RAISE EXCEPTION 'canonical Work / Expression / Edition correspondence unavailable' USING ERRCODE='42501'; END IF;
 SELECT * INTO s FROM titus.radio_publication_staging_v1
 WHERE actor_id=actor AND request_id=p_request_id;
 IF s.staging_id IS NOT NULL THEN
  IF s.ledger_id<>p_ledger_id OR s.program_id<>p_program_id OR s.work_id<>p_work_id
   OR s.expression_id<>p_expression_id OR s.manifestation_id<>p_manifestation_id
   OR s.artifact_admission_id<>p_artifact_admission_id OR s.right_id<>p_right_id
  THEN RAISE EXCEPTION 'conflicting staging retry' USING ERRCODE='23505'; END IF;
 ELSE
  INSERT INTO titus.radio_publication_staging_v1(actor_id,request_id,ledger_id,program_id,work_id,
   expression_id,manifestation_id,right_id,artifact_admission_id)
  VALUES(actor,p_request_id,p_ledger_id,p_program_id,p_work_id,p_expression_id,p_manifestation_id,p_right_id,p_artifact_admission_id)
  RETURNING * INTO s;
 END IF;
 RETURN jsonb_build_object('contractVersion','titus_radio_stage_edition_v1',
  'stagingId',s.staging_id,'programId',p_program_id,'editionId',p_manifestation_id,'published',false);
END $stage$;

CREATE OR REPLACE FUNCTION public.titus_radio_publish_edition_self_api_v1(
 p_ledger_id uuid,p_program_id uuid,p_work_id uuid,p_expression_id uuid,
 p_manifestation_id uuid,p_artifact_admission_id uuid,p_right_id uuid,p_request_id uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $publish$
DECLARE authority jsonb; actor uuid; responsibility uuid; stage titus.radio_publication_staging_v1%ROWTYPE;
 right_row titus.radio_distribution_rights_v1%ROWTYPE; prior titus.radio_publication_receipts_v1%ROWTYPE;
 v_publication uuid; at_time timestamptz:=clock_timestamp();
BEGIN
 IF p_ledger_id IS NULL OR p_program_id IS NULL OR p_work_id IS NULL OR p_expression_id IS NULL
 OR p_manifestation_id IS NULL OR p_artifact_admission_id IS NULL OR p_right_id IS NULL OR p_request_id IS NULL
 THEN RAISE EXCEPTION 'exact Edition publication required' USING ERRCODE='22023'; END IF;
 authority:=titus.require_radio_operator_self_v1(p_ledger_id,'publish_edition');
 actor:=(authority->>'personId')::uuid;
 responsibility:=(authority->>'responsibilityId')::uuid;
 PERFORM 1 FROM titus.radio_programs_v1 p JOIN titus.radio_stations_v1 s ON s.station_id=p.station_id
 WHERE p.program_id=p_program_id AND p.retired_at IS NULL AND s.ledger_id=p_ledger_id AND s.retired_at IS NULL
 FOR UPDATE OF p,s;
 IF NOT FOUND THEN RAISE EXCEPTION 'publication program unavailable' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM ledger.ledgers WHERE id=p_ledger_id AND ledger_state='active' AND retired_at IS NULL FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'publication Ledger unavailable' USING ERRCODE='42501'; END IF;
 SELECT * INTO stage FROM titus.radio_publication_staging_v1
 WHERE actor_id=actor AND ledger_id=p_ledger_id AND program_id=p_program_id AND work_id=p_work_id
 AND expression_id=p_expression_id AND manifestation_id=p_manifestation_id
 AND artifact_admission_id=p_artifact_admission_id AND right_id=p_right_id FOR UPDATE;
 IF stage.staging_id IS NULL THEN RAISE EXCEPTION 'exact staged Edition unavailable' USING ERRCODE='42501'; END IF;
 SELECT * INTO right_row FROM titus.radio_distribution_rights_v1 r
 WHERE r.right_id=p_right_id AND r.work_id=p_work_id AND r.expression_id=p_expression_id
 AND r.manifestation_id=p_manifestation_id AND r.valid_from<=at_time
 AND (r.valid_until IS NULL OR r.valid_until>at_time)
 AND 'private_catalog'=ANY(r.permitted_operations)
 AND EXISTS(SELECT 1 FROM titus.radio_verified_artifact_admissions_v1 ax
   WHERE ax.admission_id=p_artifact_admission_id AND
   ((ax.artifact_role='listening_mp3' AND 'private_stream'=ANY(r.permitted_operations))
    OR (ax.artifact_role='written_pdf' AND 'private_read'=ANY(r.permitted_operations))
    OR (ax.artifact_role='completed_production' AND r.permitted_operations @> ARRAY['private_stream','private_read']::text[])))
 AND NOT EXISTS(SELECT 1 FROM titus.radio_distribution_rights_v1 successor
   WHERE successor.supersedes_right_id=r.right_id)
 FOR SHARE;
 IF right_row.right_id IS NULL THEN RAISE EXCEPTION 'current exact Edition distribution right unavailable' USING ERRCODE='42501'; END IF;
 IF NOT EXISTS(
   SELECT 1 FROM wnph.rights_components c JOIN wnph.rights_determinations d ON d.id=c.determination_id
   WHERE c.id=right_row.rights_component_id AND d.overall_status='cleared'
   AND c.component_status IN ('public_domain','reuse_permitted','licensed')
   AND c.supersedes_component_id IS NULL AND d.supersedes_determination_id IS NULL
   AND c.rationale IS NOT NULL AND btrim(c.rationale)<>''
   AND ((c.work_id=p_work_id AND c.expression_id IS NULL AND c.manifestation_id IS NULL)
     OR (c.expression_id=p_expression_id AND c.work_id IS NULL AND c.manifestation_id IS NULL)
     OR (c.manifestation_id=p_manifestation_id AND c.work_id IS NULL AND c.expression_id IS NULL))
 ) THEN RAISE EXCEPTION 'source-backed exact rights evidence is not cleared' USING ERRCODE='42501'; END IF;
 IF NOT EXISTS(SELECT 1 FROM wnph.expressions e WHERE e.id=p_expression_id AND e.work_id=p_work_id)
 OR NOT EXISTS(SELECT 1 FROM wnph.expression_manifestations em
   WHERE em.expression_id=p_expression_id AND em.manifestation_id=p_manifestation_id)
 THEN RAISE EXCEPTION 'canonical Work / Expression / Edition correspondence unavailable' USING ERRCODE='42501'; END IF;
 IF EXISTS(SELECT 1 FROM titus.radio_verified_artifact_admissions_v1 a WHERE a.admission_id=p_artifact_admission_id AND a.artifact_role='completed_production') THEN
  IF NOT EXISTS(SELECT 1 FROM titus.radio_verified_artifact_admissions_v1 a
   JOIN titus.radio_completed_publication_packages_v1 cp ON cp.binding_id=a.completed_binding_id AND cp.ledger_id=p_ledger_id
    AND cp.work_id=a.work_id AND cp.expression_id=a.expression_id AND cp.manifestation_id=a.manifestation_id
    AND cp.asset_id=a.asset_id AND cp.artifact_sha256=a.artifact_sha256 AND cp.byte_size=a.byte_size
    AND cp.package_sha256=a.completed_package_sha256 AND cp.report_sha256=a.verification_receipt_sha256
   WHERE a.admission_id=p_artifact_admission_id AND a.work_id=p_work_id AND a.expression_id=p_expression_id
    AND a.manifestation_id=p_manifestation_id AND a.artifact_sha256=a.readback_sha256)
   THEN RAISE EXCEPTION 'current completed package unavailable to this Ledger' USING ERRCODE='42501'; END IF;
 ELSIF NOT EXISTS(SELECT 1 FROM titus.radio_verified_artifact_admissions_v1 a
   JOIN titus.radio_verified_artifact_packages_v1 b ON b.package_id=coalesce(a.delivery_package_id,a.written_delivery_package_id)
    AND b.asset_id=a.asset_id AND b.artifact_sha256=a.artifact_sha256 AND b.byte_size=a.byte_size
    AND b.source_master_sha256 IS NOT DISTINCT FROM a.source_master_sha256 AND b.export_receipt_sha256=a.export_receipt_sha256
   WHERE a.admission_id=p_artifact_admission_id AND a.work_id=p_work_id
    AND a.expression_id=p_expression_id AND a.manifestation_id=p_manifestation_id
    AND a.artifact_sha256=a.readback_sha256)
 THEN RAISE EXCEPTION 'verified artifact admission unavailable' USING ERRCODE='42501'; END IF;
 SELECT * INTO prior FROM titus.radio_publication_receipts_v1
 WHERE publisher_person_id=actor AND request_id=p_request_id;
 IF prior.publication_id IS NOT NULL THEN
  IF prior.staging_id<>stage.staging_id OR prior.right_id<>p_right_id OR prior.program_id<>p_program_id
  THEN RAISE EXCEPTION 'conflicting Publish retry' USING ERRCODE='23505'; END IF;
  v_publication:=prior.publication_id;
 ELSE
  INSERT INTO titus.radio_publication_receipts_v1(staging_id,work_id,expression_id,manifestation_id,
   artifact_admission_id,right_id,publisher_person_id,publisher_responsibility_id,ledger_id,program_id,request_id)
  VALUES(stage.staging_id,p_work_id,p_expression_id,p_manifestation_id,p_artifact_admission_id,p_right_id,
   actor,responsibility,p_ledger_id,p_program_id,p_request_id) RETURNING publication_id INTO v_publication;
 END IF;
 RETURN jsonb_build_object('contractVersion','titus_radio_publish_edition_v1',
  'publicationId',v_publication,'programId',p_program_id,'workId',p_work_id,
  'expressionId',p_expression_id,'editionId',p_manifestation_id,'artifactAdmissionId',p_artifact_admission_id,
  'published',true,'alreadyPublished',prior.publication_id IS NOT NULL);
END $publish$;

CREATE OR REPLACE FUNCTION public.titus_radio_publication_workspace_self_api_v1(p_ledger_id uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $workspace$
DECLARE authority jsonb; actor uuid; rows jsonb; programs jsonb; at_time timestamptz:=clock_timestamp();
BEGIN
 IF p_ledger_id IS NULL THEN
  RAISE EXCEPTION 'publisher context required' USING ERRCODE='22023';
 END IF;
 authority:=titus.require_radio_operator_self_v1(p_ledger_id,'stage_edition');
 actor:=(authority->>'personId')::uuid;
 PERFORM titus.require_radio_operator_self_v1(p_ledger_id,'publish_edition');
 IF actor IS NULL THEN RAISE EXCEPTION 'current publisher required' USING ERRCODE='42501'; END IF;
 IF NOT EXISTS(SELECT 1 FROM ledger.ledgers WHERE id=p_ledger_id AND ledger_state='active' AND retired_at IS NULL)
 THEN RAISE EXCEPTION 'current publisher Ledger unavailable' USING ERRCODE='42501'; END IF;
 SELECT coalesce(jsonb_agg(jsonb_build_object('programId',p.program_id,'stationId',st.station_id,
  'title',p.title) ORDER BY p.title,p.program_id),'[]'::jsonb) INTO programs
 FROM titus.radio_programs_v1 p JOIN titus.radio_stations_v1 st
  ON st.station_id=p.station_id AND st.ledger_id=p_ledger_id
 WHERE p.retired_at IS NULL AND st.retired_at IS NULL
  AND p.established_at<=at_time AND st.established_at<=at_time;
 IF jsonb_array_length(programs)=0 THEN
  RAISE EXCEPTION 'current publisher programs unavailable' USING ERRCODE='42501';
 END IF;
 SELECT coalesce(jsonb_agg(jsonb_build_object('workId',x.work_id,'expressionId',x.expression_id,
  'editionId',x.manifestation_id,'artifactAdmissionId',x.admission_id,'artifactRole',x.artifact_role,
  'rightId',x.right_id,'title',x.title) ORDER BY x.title,x.manifestation_id),'[]'::jsonb)
 INTO rows FROM (
  SELECT DISTINCT w.id work_id,e.id expression_id,m.id manifestation_id,a.admission_id,
   a.artifact_role,r.right_id,w.canonical_label title
  FROM wnph.historical_works w
  JOIN wnph.expressions e ON e.work_id=w.id
  JOIN wnph.expression_manifestations em ON em.expression_id=e.id
  JOIN wnph.manifestations m ON m.id=em.manifestation_id AND m.status='established'
  JOIN titus.radio_distribution_rights_v1 r ON r.work_id=w.id AND r.expression_id=e.id
   AND r.manifestation_id=m.id AND r.valid_from<=at_time AND (r.valid_until IS NULL OR r.valid_until>at_time)
   AND 'private_catalog'=ANY(r.permitted_operations)
   AND NOT EXISTS(SELECT 1 FROM titus.radio_distribution_rights_v1 n WHERE n.supersedes_right_id=r.right_id)
  JOIN wnph.rights_components c ON c.id=r.rights_component_id
  JOIN wnph.rights_determinations d ON d.id=c.determination_id AND d.overall_status='cleared'
  JOIN titus.radio_verified_artifact_admissions_v1 a ON a.work_id=w.id AND a.expression_id=e.id AND a.manifestation_id=m.id
   AND a.artifact_sha256=a.readback_sha256
  LEFT JOIN titus.radio_verified_artifact_packages_v1 b ON b.package_id=coalesce(a.delivery_package_id,a.written_delivery_package_id)
   AND b.asset_id=a.asset_id AND b.artifact_sha256=a.artifact_sha256 AND b.byte_size=a.byte_size
   AND b.source_master_sha256 IS NOT DISTINCT FROM a.source_master_sha256 AND b.export_receipt_sha256=a.export_receipt_sha256
  JOIN transcript_core.assets asset ON asset.id=a.asset_id
   AND asset.content_hash=a.artifact_sha256 AND asset.byte_size=a.byte_size
  LEFT JOIN titus.radio_completed_publication_packages_v1 cp ON cp.binding_id=a.completed_binding_id AND cp.ledger_id=p_ledger_id
   AND cp.work_id=a.work_id AND cp.expression_id=a.expression_id AND cp.manifestation_id=a.manifestation_id
   AND cp.asset_id=a.asset_id AND cp.artifact_sha256=a.artifact_sha256 AND cp.byte_size=a.byte_size
   AND cp.package_sha256=a.completed_package_sha256 AND cp.report_sha256=a.verification_receipt_sha256
  WHERE c.component_status IN ('public_domain','reuse_permitted','licensed')
   AND c.supersedes_component_id IS NULL AND d.supersedes_determination_id IS NULL
   AND c.rationale IS NOT NULL AND btrim(c.rationale)<>''
   AND ((c.work_id=w.id AND c.expression_id IS NULL AND c.manifestation_id IS NULL)
    OR (c.expression_id=e.id AND c.work_id IS NULL AND c.manifestation_id IS NULL)
    OR (c.manifestation_id=m.id AND c.work_id IS NULL AND c.expression_id IS NULL))
   AND ((b.package_id IS NOT NULL AND asset.storage_bucket='transcript-core-generated-renders'
    AND ((a.artifact_role='listening_mp3' AND asset.mime_type='audio/mpeg' AND 'private_stream'=ANY(r.permitted_operations))
      OR (a.artifact_role='written_pdf' AND asset.mime_type='application/pdf' AND 'private_read'=ANY(r.permitted_operations))))
    OR (a.artifact_role='completed_production' AND cp.binding_id IS NOT NULL
      AND asset.storage_bucket='transcript-core-completed-productions' AND asset.mime_type='audio/mp4'
      AND r.permitted_operations @> ARRAY['private_stream','private_read']::text[]))
  ORDER BY w.canonical_label,m.id LIMIT 101
 ) x;
 IF jsonb_array_length(rows)>100 THEN RAISE EXCEPTION 'publisher workspace exceeds response bound' USING ERRCODE='54000'; END IF;
 RETURN jsonb_build_object('contractVersion','titus_radio_publication_workspace_v1',
  'personId',actor,'ledgerId',p_ledger_id,'programs',programs,'eligibleEditions',rows);
END $workspace$;

-- Existing listener entitlement and catalog; preserve generated delivery.
CREATE OR REPLACE FUNCTION titus.radio_publication_entitled_self_v1(p_publication_id uuid,p_operation text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $entitled$
DECLARE actor uuid; result jsonb; at_time timestamptz:=clock_timestamp();
BEGIN
 IF p_publication_id IS NULL OR p_operation NOT IN ('private_stream','private_read') THEN RETURN NULL; END IF;
 actor:=atlas.current_person_for_private_course_v1();
 IF actor IS NULL THEN RETURN NULL; END IF;
 SELECT jsonb_build_object('publicationId',pr.publication_id,
   'editionId',pr.manifestation_id,'artifactAdmissionId',a.admission_id,
   'assetId',CASE WHEN a.artifact_role='completed_production' THEN cm.asset_id ELSE a.asset_id END,
   'storageBucket',CASE WHEN a.artifact_role='completed_production' THEN cm.storage_bucket ELSE asset.storage_bucket END,
   'storagePath',CASE WHEN a.artifact_role='completed_production' THEN cm.storage_path ELSE asset.storage_path END,
   'artifactSha256',CASE WHEN a.artifact_role='completed_production' THEN cm.expected_sha256 ELSE a.artifact_sha256 END,
   'byteSize',CASE WHEN a.artifact_role='completed_production' THEN cm.byte_size ELSE a.byte_size END,
   'mimeType',CASE WHEN a.artifact_role='completed_production' THEN cm.mime_type ELSE asset.mime_type END)
 INTO result
 FROM titus.radio_publication_receipts_v1 pr
 JOIN titus.radio_distribution_rights_v1 r ON r.right_id=pr.right_id
 JOIN wnph.rights_components c ON c.id=r.rights_component_id
 JOIN wnph.rights_determinations d ON d.id=c.determination_id AND d.overall_status='cleared'
 JOIN wnph.expressions e ON e.id=pr.expression_id AND e.work_id=pr.work_id
 JOIN wnph.expression_manifestations em ON em.expression_id=pr.expression_id AND em.manifestation_id=pr.manifestation_id
 JOIN wnph.manifestations m ON m.id=pr.manifestation_id AND m.status='established'
 JOIN titus.radio_verified_artifact_admissions_v1 a ON a.admission_id=pr.artifact_admission_id
  AND a.work_id=pr.work_id AND a.expression_id=pr.expression_id AND a.manifestation_id=pr.manifestation_id
 LEFT JOIN titus.radio_verified_artifact_packages_v1 b ON b.package_id=coalesce(a.delivery_package_id,a.written_delivery_package_id)
  AND b.asset_id=a.asset_id AND b.artifact_sha256=a.artifact_sha256 AND b.byte_size=a.byte_size
  AND b.source_master_sha256 IS NOT DISTINCT FROM a.source_master_sha256 AND b.export_receipt_sha256=a.export_receipt_sha256
 JOIN transcript_core.assets asset ON asset.id=a.asset_id
  AND asset.storage_path IS NOT NULL AND btrim(asset.storage_path)<>''
  AND asset.content_hash=a.artifact_sha256 AND asset.byte_size=a.byte_size
 LEFT JOIN titus.radio_completed_publication_packages_v1 cp ON cp.binding_id=a.completed_binding_id AND cp.ledger_id=pr.ledger_id
  AND cp.work_id=a.work_id AND cp.expression_id=a.expression_id AND cp.manifestation_id=a.manifestation_id
  AND cp.asset_id=a.asset_id AND cp.artifact_sha256=a.artifact_sha256 AND cp.byte_size=a.byte_size
  AND cp.package_sha256=a.completed_package_sha256 AND cp.report_sha256=a.verification_receipt_sha256
 LEFT JOIN titus.radio_completed_current_assets_v1 cm ON cm.intake_id=cp.intake_id AND cm.ordinal=1
  AND ((p_operation='private_stream' AND cm.asset_role='continuous_audio' AND cm.asset_id=cp.asset_id AND cm.mime_type='audio/mp4')
    OR (p_operation='private_read' AND cm.asset_role='companion_pdf' AND cm.mime_type='application/pdf'))
 JOIN titus.radio_programs_v1 p ON p.program_id=pr.program_id AND p.retired_at IS NULL AND p.established_at<=at_time
 JOIN titus.radio_stations_v1 st ON st.station_id=p.station_id AND st.ledger_id=pr.ledger_id
  AND st.retired_at IS NULL AND st.established_at<=at_time
 JOIN ledger.ledgers l ON l.id=pr.ledger_id AND l.ledger_state='active' AND l.retired_at IS NULL
 WHERE pr.publication_id=p_publication_id
  AND r.valid_from<=at_time AND (r.valid_until IS NULL OR r.valid_until>at_time)
  AND p_operation=ANY(r.permitted_operations)
  AND a.artifact_sha256=a.readback_sha256
  AND ((b.package_id IS NOT NULL AND asset.storage_bucket='transcript-core-generated-renders'
    AND ((p_operation='private_stream' AND a.artifact_role='listening_mp3' AND asset.mime_type='audio/mpeg')
      OR (p_operation='private_read' AND a.artifact_role='written_pdf' AND asset.mime_type='application/pdf')))
    OR (a.artifact_role='completed_production' AND cp.binding_id IS NOT NULL AND cm.asset_id IS NOT NULL
      AND r.permitted_operations @> ARRAY['private_catalog','private_stream','private_read']::text[]))
  AND ((c.work_id=pr.work_id AND c.expression_id IS NULL AND c.manifestation_id IS NULL)
    OR (c.expression_id=pr.expression_id AND c.work_id IS NULL AND c.manifestation_id IS NULL)
    OR (c.manifestation_id=pr.manifestation_id AND c.work_id IS NULL AND c.expression_id IS NULL))
  AND c.component_status IN ('public_domain','reuse_permitted','licensed')
  AND c.supersedes_component_id IS NULL AND d.supersedes_determination_id IS NULL
  AND c.rationale IS NOT NULL AND btrim(c.rationale)<>''
  AND NOT EXISTS(SELECT 1 FROM titus.radio_distribution_rights_v1 rn WHERE rn.supersedes_right_id=r.right_id)
  AND EXISTS(SELECT 1 FROM titus.radio_subscriptions_v1 s
    LEFT JOIN titus.library_memberships_v1 mb ON mb.membership_id=s.membership_id
      AND mb.ledger_id=s.ledger_id AND mb.person_id=actor
    WHERE s.person_id=actor AND s.ledger_id=pr.ledger_id AND s.station_id=st.station_id
      AND (s.program_id IS NULL OR s.program_id=pr.program_id)
      AND s.accepted_at<=at_time AND (s.valid_until IS NULL OR s.valid_until>at_time)
      AND NOT EXISTS(SELECT 1 FROM titus.radio_subscription_endings_v1 se
        WHERE se.subscription_id=s.subscription_id AND se.ended_at<=at_time)
      AND (s.membership_id IS NULL OR (mb.membership_id IS NOT NULL AND mb.accepted_at<=at_time
       AND (mb.valid_until IS NULL OR mb.valid_until>at_time)
       AND NOT EXISTS(SELECT 1 FROM titus.library_membership_endings_v1 me
        WHERE me.membership_id=mb.membership_id AND me.ended_at<=at_time)))
  );
 RETURN result;
END $entitled$;

CREATE OR REPLACE FUNCTION public.titus_radio_catalog_self_api_v1(p_program_id uuid DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $catalog$
DECLARE actor uuid; rows jsonb; total bigint; at_time timestamptz:=clock_timestamp();
BEGIN
 actor:=atlas.current_person_for_private_course_v1();
 IF actor IS NULL THEN RAISE EXCEPTION 'current Person required' USING ERRCODE='42501'; END IF;
 SELECT count(*),coalesce(jsonb_agg(jsonb_build_object(
  'publicationId',x.publication_id,'programId',x.program_id,'title',x.title,
  'editionId',x.manifestation_id,'artifactRole',x.artifact_role,'publishedAt',x.published_at) ORDER BY x.published_at DESC,x.publication_id),'[]'::jsonb)
 INTO total,rows FROM (
  SELECT pr.publication_id,pr.program_id,w.canonical_label AS title,pr.manifestation_id,pr.published_at,a.artifact_role
  FROM titus.radio_publication_receipts_v1 pr
  JOIN wnph.historical_works w ON w.id=pr.work_id
  JOIN titus.radio_programs_v1 p ON p.program_id=pr.program_id AND p.retired_at IS NULL AND p.established_at<=at_time
  JOIN titus.radio_stations_v1 st ON st.station_id=p.station_id AND st.ledger_id=pr.ledger_id
    AND st.retired_at IS NULL AND st.established_at<=at_time
  JOIN ledger.ledgers l ON l.id=pr.ledger_id AND l.ledger_state='active' AND l.retired_at IS NULL
  JOIN wnph.manifestations m ON m.id=pr.manifestation_id AND m.status='established'
  JOIN titus.radio_verified_artifact_admissions_v1 a ON a.admission_id=pr.artifact_admission_id
   AND a.work_id=pr.work_id AND a.expression_id=pr.expression_id AND a.manifestation_id=pr.manifestation_id
   AND a.artifact_sha256=a.readback_sha256
  JOIN transcript_core.assets asset ON asset.id=a.asset_id
   AND asset.content_hash=a.artifact_sha256 AND asset.byte_size=a.byte_size
  JOIN titus.radio_distribution_rights_v1 r ON r.right_id=pr.right_id
   AND r.valid_from<=at_time AND (r.valid_until IS NULL OR r.valid_until>at_time)
   AND 'private_catalog'=ANY(r.permitted_operations)
  WHERE ((asset.storage_bucket='transcript-core-generated-renders' AND
     ((a.artifact_role='listening_mp3' AND asset.mime_type='audio/mpeg' AND 'private_stream'=ANY(r.permitted_operations))
       OR (a.artifact_role='written_pdf' AND asset.mime_type='application/pdf' AND 'private_read'=ANY(r.permitted_operations))))
   OR (a.artifact_role='completed_production' AND asset.storage_bucket='transcript-core-completed-productions'
      AND titus.radio_publication_entitled_self_v1(pr.publication_id,'private_stream') IS NOT NULL
      AND titus.radio_publication_entitled_self_v1(pr.publication_id,'private_read') IS NOT NULL))
   AND (p_program_id IS NULL OR pr.program_id=p_program_id)
   AND NOT EXISTS(SELECT 1 FROM titus.radio_distribution_rights_v1 n WHERE n.supersedes_right_id=r.right_id)
   AND EXISTS(SELECT 1 FROM titus.radio_subscriptions_v1 s
    LEFT JOIN titus.library_memberships_v1 mb ON mb.membership_id=s.membership_id
      AND mb.ledger_id=s.ledger_id AND mb.person_id=actor
    WHERE s.person_id=actor AND s.ledger_id=pr.ledger_id AND s.station_id=st.station_id
      AND (s.program_id IS NULL OR s.program_id=pr.program_id)
      AND s.accepted_at<=at_time AND (s.valid_until IS NULL OR s.valid_until>at_time)
      AND NOT EXISTS(SELECT 1 FROM titus.radio_subscription_endings_v1 se
        WHERE se.subscription_id=s.subscription_id AND se.ended_at<=at_time)
      AND (s.membership_id IS NULL OR (mb.membership_id IS NOT NULL AND mb.accepted_at<=at_time
       AND (mb.valid_until IS NULL OR mb.valid_until>at_time)
       AND NOT EXISTS(SELECT 1 FROM titus.library_membership_endings_v1 me
        WHERE me.membership_id=mb.membership_id AND me.ended_at<=at_time)))
   )
  ORDER BY pr.published_at DESC,pr.publication_id LIMIT 101
 ) x;
 IF total>100 THEN RAISE EXCEPTION 'Radio catalog exceeds response bound' USING ERRCODE='54000'; END IF;
 RETURN jsonb_build_object('contractVersion','titus_radio_catalog_v1','personId',actor,'publications',rows);
END $catalog$;

-- Only current, verified presentation assets are exposed to subscribers.
-- Internal evidence files (manifest, release receipt, approval status) never
-- enter listener delivery. No path supplied by a client grants entitlement.
CREATE FUNCTION titus.radio_completed_publication_members_self_v1(p_publication_id uuid)
RETURNS TABLE(slot_id uuid,asset_id uuid,asset_role text,ordinal integer,mime_type text,
 byte_size bigint,sha256 text,storage_bucket text,storage_path text)
LANGUAGE sql VOLATILE SET search_path TO pg_catalog AS $members$
 SELECT m.slot_id,m.asset_id,m.asset_role,m.ordinal,m.mime_type,m.byte_size,m.expected_sha256,m.storage_bucket,m.storage_path
 FROM titus.radio_publication_receipts_v1 pr
 JOIN titus.radio_verified_artifact_admissions_v1 a ON a.admission_id=pr.artifact_admission_id AND a.artifact_role='completed_production'
 JOIN titus.radio_completed_publication_packages_v1 cp ON cp.binding_id=a.completed_binding_id AND cp.ledger_id=pr.ledger_id
  AND cp.work_id=a.work_id AND cp.expression_id=a.expression_id AND cp.manifestation_id=a.manifestation_id
  AND cp.asset_id=a.asset_id AND cp.artifact_sha256=a.artifact_sha256 AND cp.byte_size=a.byte_size
  AND cp.package_sha256=a.completed_package_sha256 AND cp.report_sha256=a.verification_receipt_sha256
 JOIN titus.radio_completed_current_assets_v1 m ON m.intake_id=cp.intake_id
 WHERE pr.publication_id=p_publication_id
  AND m.asset_role IN ('continuous_audio','class_audio','cover_art','companion_pdf','publication_metadata')
  AND titus.radio_publication_entitled_self_v1(pr.publication_id,
    CASE WHEN m.asset_role='companion_pdf' THEN 'private_read' ELSE 'private_stream' END) IS NOT NULL
$members$;
REVOKE ALL ON FUNCTION titus.radio_completed_publication_members_self_v1(uuid) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION public.titus_radio_completed_publication_members_self_api_v1(p_publication_id uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $members_api$
DECLARE result jsonb;
BEGIN
 SELECT jsonb_agg(jsonb_build_object('slotId',m.slot_id,'assetId',m.asset_id,'role',m.asset_role,
  'ordinal',m.ordinal,'mimeType',m.mime_type,'byteSize',m.byte_size,'sha256',m.sha256)
  ORDER BY m.asset_role,m.ordinal) INTO result
 FROM titus.radio_completed_publication_members_self_v1(p_publication_id) m;
 IF result IS NULL THEN RAISE EXCEPTION 'published completed production unavailable' USING ERRCODE='42501'; END IF;
 RETURN jsonb_build_object('contractVersion','titus_radio_completed_publication_members_v1',
  'publicationId',p_publication_id,'members',result);
END $members_api$;
CREATE FUNCTION public.titus_radio_completed_publication_asset_self_api_v1(p_publication_id uuid,p_slot_id uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $asset_api$
DECLARE m record;
BEGIN
 SELECT * INTO m FROM titus.radio_completed_publication_members_self_v1(p_publication_id) x WHERE x.slot_id=p_slot_id;
 IF NOT FOUND THEN RAISE EXCEPTION 'published completed production asset unavailable' USING ERRCODE='42501'; END IF;
 RETURN jsonb_build_object('contractVersion','titus_radio_completed_publication_asset_v1',
  'publicationId',p_publication_id,'slotId',m.slot_id,'artifactId',m.asset_id,'role',m.asset_role,
  'ordinal',m.ordinal,'mimeType',m.mime_type,'byteSize',m.byte_size,'artifactSha256',m.sha256,
  'storageBucket',m.storage_bucket,'storagePath',m.storage_path);
END $asset_api$;
REVOKE ALL ON FUNCTION public.titus_radio_completed_publication_members_self_api_v1(uuid),
 public.titus_radio_completed_publication_asset_self_api_v1(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.titus_radio_completed_publication_members_self_api_v1(uuid),
 public.titus_radio_completed_publication_asset_self_api_v1(uuid,uuid) TO authenticated;

-- Read-only extension; no modification of producer insert, overwrite,
-- deletion, or anonymous restrictions.
CREATE FUNCTION public.titus_radio_completed_publication_storage_read_self_v1(p_bucket text,p_path text)
RETURNS boolean LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $read$
BEGIN
 IF p_bucket IS DISTINCT FROM 'transcript-core-completed-productions' OR p_path IS NULL OR p_path='' THEN RETURN false; END IF;
 RETURN EXISTS(SELECT 1 FROM titus.radio_completed_production_intake_slots_v1 s
  JOIN titus.radio_completed_production_bindings_v1 b ON b.intake_id=s.intake_id
  JOIN titus.radio_verified_artifact_admissions_v1 a ON a.completed_binding_id=b.binding_id
  JOIN titus.radio_publication_receipts_v1 pr ON pr.artifact_admission_id=a.admission_id
  JOIN LATERAL titus.radio_completed_publication_members_self_v1(pr.publication_id) m
    ON m.slot_id=s.slot_id AND m.storage_bucket=p_bucket AND m.storage_path=p_path
  WHERE s.storage_path=p_path);
END $read$;
REVOKE ALL ON FUNCTION public.titus_radio_completed_publication_storage_read_self_v1(text,text)
 FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.titus_radio_completed_publication_storage_read_self_v1(text,text) TO authenticated;
ALTER POLICY radio_completed_intake_read_v1 ON storage.objects USING (
 bucket_id='transcript-core-completed-productions' AND
 (public.titus_radio_completed_intake_storage_allowed_self_v1(bucket_id,name)
 OR public.titus_radio_completed_publication_storage_read_self_v1(bucket_id,name)));
ALTER POLICY radio_completed_intake_read_guard_v1 ON storage.objects USING (
 bucket_id IS DISTINCT FROM 'transcript-core-completed-productions'
 OR public.titus_radio_completed_intake_storage_allowed_self_v1(bucket_id,name)
 OR public.titus_radio_completed_publication_storage_read_self_v1(bucket_id,name));

COMMIT;
