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
