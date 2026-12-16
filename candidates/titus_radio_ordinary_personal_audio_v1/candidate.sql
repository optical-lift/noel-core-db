BEGIN;
-- Ordinary personal audio: exact two-member original; no external release receipt.
-- Reuse immutable custody and signed distribution decisions. Keep institutional validator unchanged.
CREATE FUNCTION titus.validate_radio_ordinary_personal_manifest_v1(p_manifest jsonb)
RETURNS void LANGUAGE plpgsql IMMUTABLE SET search_path TO pg_catalog AS $ordinary$
DECLARE f jsonb; role text; kind text; filename text; n bigint; seen text[]:=ARRAY[]::text[];
BEGIN
 IF jsonb_typeof(p_manifest) IS DISTINCT FROM 'array' THEN
  RAISE EXCEPTION 'ordinary audio manifest array required' USING ERRCODE='22023'; END IF;
 IF jsonb_array_length(p_manifest)<>2 OR octet_length(p_manifest::text)>131072 THEN
  RAISE EXCEPTION 'ordinary audio and descriptive metadata required' USING ERRCODE='22023'; END IF;
 FOR f IN SELECT value FROM jsonb_array_elements(p_manifest) LOOP
  IF jsonb_typeof(f) IS DISTINCT FROM 'object' THEN
   RAISE EXCEPTION 'exact ordinary audio descriptor required' USING ERRCODE='22023'; END IF;
  IF (SELECT count(*) FROM jsonb_object_keys(f))<>6
   OR NOT (f ?& ARRAY['role','ordinal','name','mimeType','byteSize','sha256'])
   OR jsonb_typeof(f->'role') IS DISTINCT FROM 'string'
   OR jsonb_typeof(f->'name') IS DISTINCT FROM 'string'
   OR jsonb_typeof(f->'mimeType') IS DISTINCT FROM 'string'
   OR jsonb_typeof(f->'sha256') IS DISTINCT FROM 'string'
   OR jsonb_typeof(f->'ordinal') IS DISTINCT FROM 'number'
   OR jsonb_typeof(f->'byteSize') IS DISTINCT FROM 'number'
   OR coalesce(f->>'ordinal','')<>'1'
   OR coalesce(f->>'byteSize','')!~'^[1-9][0-9]{0,9}$'
   OR coalesce(f->>'sha256','')!~'^[0-9a-f]{64}$' THEN
   RAISE EXCEPTION 'invalid ordinary audio descriptor' USING ERRCODE='22023'; END IF;
  role:=f->>'role'; kind:=f->>'mimeType'; filename:=f->>'name'; n:=(f->>'byteSize')::bigint;
  IF role=ANY(seen) OR length(filename) NOT BETWEEN 1 AND 255 OR filename IN ('.','..')
   OR filename~'[[:cntrl:]]' OR strpos(filename,'/')>0 OR strpos(filename,chr(92))>0
   OR NOT ((role='continuous_audio' AND kind IN ('audio/mpeg','audio/mp4') AND n<=536870912)
     OR (role='publication_metadata' AND kind='application/json' AND n<=5242880)) THEN
   RAISE EXCEPTION 'unsupported ordinary audio member' USING ERRCODE='22023'; END IF;
  seen:=array_append(seen,role);
 END LOOP;
 IF NOT seen @> ARRAY['continuous_audio','publication_metadata']::text[] THEN
  RAISE EXCEPTION 'exact ordinary audio and metadata required' USING ERRCODE='22023'; END IF;
END $ordinary$;
REVOKE ALL ON FUNCTION titus.validate_radio_ordinary_personal_manifest_v1(jsonb) FROM PUBLIC,anon,authenticated,service_role;


CREATE OR REPLACE FUNCTION public.titus_radio_prepare_completed_intake_self_api_v1(
 p_ledger_id uuid,p_request_id uuid,p_title text,p_manifest jsonb
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $prepare$
DECLARE v_standing jsonb; v_intake titus.radio_completed_production_intakes_v1%ROWTYPE;
 v_intake_id uuid; v_workspace_id uuid; v_slot uuid; v_file jsonb;
 v_actor uuid; v_relation uuid;
BEGIN
 IF p_request_id IS NULL OR p_title IS NULL OR p_title<>btrim(p_title)
 OR length(p_title) NOT BETWEEN 1 AND 240 OR p_title~'[[:cntrl:]]'
 THEN RAISE EXCEPTION 'exact completed production intake intent required' USING ERRCODE='22023'; END IF;
 IF p_ledger_id IS NULL AND jsonb_typeof(p_manifest)='array' THEN
  IF jsonb_array_length(p_manifest)=2 THEN
   PERFORM titus.validate_radio_ordinary_personal_manifest_v1(p_manifest);
  ELSE
   PERFORM titus.validate_radio_completed_intake_manifest_v1(p_manifest);
  END IF;
 ELSE
  PERFORM titus.validate_radio_completed_intake_manifest_v1(p_manifest);
 END IF;
 v_standing:=titus.require_radio_completed_intake_self_v1(p_ledger_id);
 v_actor:=(v_standing->>'personId')::uuid; v_relation:=(v_standing->>'responsibilityId')::uuid;
 -- Serialize retry creation by signed Person, without changing original identity.
 PERFORM 1 FROM reality.entities e WHERE e.id=v_actor FOR UPDATE;
 SELECT * INTO v_intake FROM titus.radio_completed_production_intakes_v1 i
 WHERE i.actor_id=v_actor AND i.request_id=p_request_id;
 IF v_intake.intake_id IS NOT NULL THEN
  IF (v_intake.ledger_id,v_intake.auth_user_id,v_intake.responsibility_id,v_intake.title,v_intake.original_manifest)
   IS DISTINCT FROM (p_ledger_id,auth.uid(),v_relation,p_title,p_manifest)
  THEN RAISE EXCEPTION 'conflicting completed intake request' USING ERRCODE='23505'; END IF;
  PERFORM titus.radio_completed_intake_current_self_v1(v_intake.intake_id);
  RETURN titus.radio_completed_intake_receipt_v1(v_intake.intake_id);
 END IF;
 v_workspace_id:=public.transcript_core_create_workspace(p_title);
 INSERT INTO titus.radio_completed_production_intakes_v1(
  ledger_id,institution_id,actor_id,auth_user_id,responsibility_id,workspace_id,request_id,title,original_manifest)
 VALUES(p_ledger_id,(v_standing->>'institutionId')::uuid,v_actor,auth.uid(),v_relation,
  v_workspace_id,p_request_id,p_title,p_manifest) RETURNING intake_id INTO v_intake_id;
 FOR v_file IN SELECT value FROM jsonb_array_elements(p_manifest) LOOP
  v_slot:=gen_random_uuid();
  INSERT INTO titus.radio_completed_production_intake_slots_v1(
   slot_id,intake_id,asset_role,ordinal,original_filename,mime_type,byte_size,expected_sha256,storage_path)
  VALUES(v_slot,v_intake_id,v_file->>'role',(v_file->>'ordinal')::integer,v_file->>'name',
   v_file->>'mimeType',(v_file->>'byteSize')::bigint,v_file->>'sha256',
   v_workspace_id::text||'/completed-intake/'||v_intake_id::text||'/'||v_slot::text);
 END LOOP;
 RETURN titus.radio_completed_intake_receipt_v1(v_intake_id);
END $prepare$;

CREATE OR REPLACE VIEW titus.radio_completed_publication_packages_v1 AS
 SELECT b.binding_id,b.intake_id,b.ledger_id,b.producer_id,b.work_id,b.expression_id,b.manifestation_id,
        b.package_sha256,v.report_sha256,v.verified_at,v.structural_report,
        a.asset_id,a.expected_sha256 AS artifact_sha256,a.byte_size,a.storage_bucket,a.storage_path,a.mime_type
 FROM titus.radio_completed_production_bindings_v1 b
 JOIN titus.radio_completed_production_intakes_v1 i ON i.intake_id=b.intake_id
  AND i.ledger_id IS NOT DISTINCT FROM b.ledger_id AND coalesce(i.institution_id,i.actor_id)=b.producer_id
  AND i.actor_id=b.bound_by_person_id AND i.responsibility_id IS NOT DISTINCT FROM b.responsibility_id
 JOIN titus.radio_completed_media_verifications_v1 v ON v.binding_id=b.binding_id
  AND v.package_sha256=b.package_sha256 AND v.verified_by_person_id=b.bound_by_person_id
  AND v.authority_relation_id IS NOT DISTINCT FROM b.responsibility_id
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
   AND x.asset_role IN ('continuous_audio','class_audio','publication_metadata'))
 AND NOT EXISTS (SELECT 1 FROM titus.radio_verified_artifact_admissions_v1 prior
   WHERE prior.completed_binding_id=b.binding_id AND prior.verification_receipt_sha256 IS DISTINCT FROM v.report_sha256)
 UNION ALL
 SELECT b.binding_id,b.intake_id,b.ledger_id,b.producer_id,b.work_id,b.expression_id,b.manifestation_id,
        b.package_sha256,proof.report_sha256,b.bound_at AS verified_at,proof.receipt AS structural_report,
        a.asset_id,a.expected_sha256 AS artifact_sha256,a.byte_size,a.storage_bucket,a.storage_path,a.mime_type
 FROM titus.radio_completed_production_bindings_v1 b
 JOIN titus.radio_completed_production_intakes_v1 i ON i.intake_id=b.intake_id
  AND i.ledger_id IS NOT DISTINCT FROM b.ledger_id AND coalesce(i.institution_id,i.actor_id)=b.producer_id
  AND i.actor_id=b.bound_by_person_id AND i.responsibility_id IS NOT DISTINCT FROM b.responsibility_id
 JOIN titus.radio_completed_current_assets_v1 a ON a.intake_id=b.intake_id
  AND a.asset_id=b.primary_asset_id AND a.asset_role='continuous_audio' AND a.ordinal=1
  AND (a.mime_type='audio/mp4' OR (a.mime_type='audio/mpeg' AND i.ledger_id IS NULL AND jsonb_array_length(i.original_manifest)=2))
 JOIN titus.radio_completed_current_assets_v1 meta ON meta.intake_id=b.intake_id
  AND meta.asset_id=b.metadata_asset_id AND meta.asset_role='publication_metadata' AND meta.mime_type='application/json'
 JOIN wnph.historical_works w ON w.id=b.work_id AND w.status='established' AND w.canonical_label=i.title
 JOIN wnph.expressions e ON e.id=b.expression_id AND e.work_id=w.id AND e.status='established'
 JOIN wnph.manifestations m ON m.id=b.manifestation_id AND m.status='established'
 JOIN wnph.expression_manifestations em ON em.expression_id=e.id AND em.manifestation_id=m.id
  AND em.status='established' AND em.relationship_type='embodied_in'
 CROSS JOIN LATERAL (
  SELECT jsonb_build_object('contractVersion','titus_completed_original_integrity_v1',
   'intakeId',b.intake_id,'bindingId',b.binding_id,'packageSha256',b.package_sha256,
   'verificationBasis','independent_original_byte_readback','fullAudioDecode',false,
   'embeddedChaptersMatch',false,'classDurationsMatch',false,
   'classContentEquivalenceVerified',false,'publicationApproved',false,
   'members',(SELECT jsonb_agg(jsonb_build_object(
    'slotId',x.slot_id,'assetId',x.asset_id,'objectId',x.object_id,'objectVersion',x.object_version,
    'role',x.asset_role,'ordinal',x.ordinal,'sha256',x.expected_sha256,'byteSize',x.byte_size)
    ORDER BY x.asset_role,x.ordinal)
    FROM titus.radio_completed_current_assets_v1 x WHERE x.intake_id=b.intake_id)) AS receipt
 ) evidence
 CROSS JOIN LATERAL (
  SELECT evidence.receipt,encode(sha256(convert_to(evidence.receipt::text,'UTF8')),'hex') AS report_sha256
 ) proof
 WHERE b.package_sha256=titus.radio_completed_package_digest_v1(b.intake_id)
 AND NOT EXISTS(SELECT 1 FROM wnph.expression_manifestations successor WHERE successor.supersedes_relationship_id=em.id)
 AND 1=(SELECT count(*) FROM wnph.expression_manifestations current_em
   WHERE current_em.expression_id=e.id AND current_em.manifestation_id=m.id
   AND NOT EXISTS(SELECT 1 FROM wnph.expression_manifestations successor
     WHERE successor.supersedes_relationship_id=current_em.id))

 AND (
  EXISTS (SELECT 1 FROM titus.radio_verified_artifact_admissions_v1 prior
   WHERE prior.completed_binding_id=b.binding_id AND prior.verification_receipt_sha256=proof.report_sha256)
  OR (
   NOT EXISTS (SELECT 1 FROM titus.radio_verified_artifact_admissions_v1 prior WHERE prior.completed_binding_id=b.binding_id)
   AND NOT EXISTS (SELECT 1 FROM titus.radio_completed_media_verifications_v1 stronger WHERE stronger.binding_id=b.binding_id)
  )
 );

REVOKE ALL ON titus.radio_completed_publication_packages_v1 FROM PUBLIC,anon,authenticated,service_role;

CREATE OR REPLACE FUNCTION public.titus_radio_publication_workspace_self_api_v1(p_ledger_id uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $workspace$
DECLARE authority jsonb; actor uuid; rows jsonb; programs jsonb; at_time timestamptz:=clock_timestamp();
BEGIN
 authority:=titus.require_radio_publisher_scope_self_v1(p_ledger_id,'stage_edition');
 actor:=(authority->>'personId')::uuid;
 PERFORM titus.require_radio_publisher_scope_self_v1(p_ledger_id,'publish_edition');
 IF actor IS NULL THEN RAISE EXCEPTION 'current publisher required' USING ERRCODE='42501'; END IF;
 IF p_ledger_id IS NOT NULL AND NOT EXISTS(SELECT 1 FROM ledger.ledgers WHERE id=p_ledger_id AND ledger_state='active' AND retired_at IS NULL)
 THEN RAISE EXCEPTION 'current publisher Ledger unavailable' USING ERRCODE='42501'; END IF;
 SELECT coalesce(jsonb_agg(jsonb_build_object('programId',p.program_id,'stationId',st.station_id,
  'title',p.title) ORDER BY p.title,p.program_id),'[]'::jsonb) INTO programs
 FROM titus.radio_programs_v1 p JOIN titus.radio_stations_v1 st
  ON st.station_id=p.station_id AND st.ledger_id IS NOT DISTINCT FROM p_ledger_id AND (p_ledger_id IS NOT NULL OR st.owner_person_id=actor)
 WHERE p.retired_at IS NULL AND st.retired_at IS NULL
  AND p.established_at<=at_time AND st.established_at<=at_time;
 IF p_ledger_id IS NOT NULL AND jsonb_array_length(programs)=0 THEN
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
  JOIN titus.radio_verified_artifact_admissions_v1 a ON a.work_id=w.id AND a.expression_id=e.id AND a.manifestation_id=m.id
   AND a.artifact_sha256=a.readback_sha256
  LEFT JOIN titus.radio_verified_artifact_packages_v1 b ON b.package_id=coalesce(a.delivery_package_id,a.written_delivery_package_id)
   AND b.asset_id=a.asset_id AND b.artifact_sha256=a.artifact_sha256 AND b.byte_size=a.byte_size
   AND b.source_master_sha256 IS NOT DISTINCT FROM a.source_master_sha256 AND b.export_receipt_sha256=a.export_receipt_sha256
  JOIN transcript_core.assets asset ON asset.id=a.asset_id
   AND asset.content_hash=a.artifact_sha256 AND asset.byte_size=a.byte_size
  LEFT JOIN titus.radio_completed_publication_packages_v1 cp ON cp.binding_id=a.completed_binding_id AND cp.ledger_id IS NOT DISTINCT FROM p_ledger_id AND (p_ledger_id IS NOT NULL OR cp.producer_id=actor)
   AND cp.work_id=a.work_id AND cp.expression_id=a.expression_id AND cp.manifestation_id=a.manifestation_id
   AND cp.asset_id=a.asset_id AND cp.artifact_sha256=a.artifact_sha256 AND cp.byte_size=a.byte_size
   AND cp.package_sha256=a.completed_package_sha256 AND cp.report_sha256=a.verification_receipt_sha256
  WHERE titus.radio_right_evidence_current_v1(r.right_id,p_ledger_id,actor)
   AND (p_ledger_id IS NOT NULL OR (a.artifact_role='completed_production' AND cp.binding_id IS NOT NULL))
   AND ((b.package_id IS NOT NULL AND asset.storage_bucket='transcript-core-generated-renders'
    AND ((a.artifact_role='listening_mp3' AND asset.mime_type='audio/mpeg' AND 'private_stream'=ANY(r.permitted_operations))
      OR (a.artifact_role='written_pdf' AND asset.mime_type='application/pdf' AND 'private_read'=ANY(r.permitted_operations))))
    OR (a.artifact_role='completed_production' AND cp.binding_id IS NOT NULL
      AND asset.storage_bucket='transcript-core-completed-productions'
      AND asset.mime_type=cp.mime_type
      AND (asset.mime_type='audio/mp4' OR (p_ledger_id IS NULL AND asset.mime_type='audio/mpeg'))
      AND r.permitted_operations @> ARRAY['private_stream','private_read']::text[]))
  ORDER BY w.canonical_label,m.id LIMIT 101
 ) x;
 IF jsonb_array_length(rows)>100 THEN RAISE EXCEPTION 'publisher workspace exceeds response bound' USING ERRCODE='54000'; END IF;
 RETURN jsonb_build_object('contractVersion','titus_radio_publication_workspace_v1',
  'personId',actor,'ledgerId',p_ledger_id,'programs',programs,'eligibleEditions',rows);
END $workspace$;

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
 LEFT JOIN titus.radio_completed_publication_packages_v1 cp ON cp.binding_id=a.completed_binding_id AND cp.ledger_id IS NOT DISTINCT FROM pr.ledger_id AND (pr.ledger_id IS NOT NULL OR cp.producer_id=pr.publisher_person_id)
  AND cp.work_id=a.work_id AND cp.expression_id=a.expression_id AND cp.manifestation_id=a.manifestation_id
  AND cp.asset_id=a.asset_id AND cp.artifact_sha256=a.artifact_sha256 AND cp.byte_size=a.byte_size
  AND cp.package_sha256=a.completed_package_sha256 AND cp.report_sha256=a.verification_receipt_sha256
 LEFT JOIN titus.radio_completed_current_assets_v1 cm ON cm.intake_id=cp.intake_id AND cm.ordinal=1
  AND ((p_operation='private_stream' AND cm.asset_role='continuous_audio' AND cm.asset_id=cp.asset_id AND cm.mime_type=cp.mime_type
    AND (cm.mime_type='audio/mp4' OR (pr.ledger_id IS NULL AND cm.mime_type='audio/mpeg')))
    OR (p_operation='private_read' AND cm.asset_role='companion_pdf' AND cm.mime_type='application/pdf'))
 JOIN titus.radio_programs_v1 p ON p.program_id=pr.program_id AND p.retired_at IS NULL AND p.established_at<=at_time
 JOIN titus.radio_stations_v1 st ON st.station_id=p.station_id AND st.ledger_id IS NOT DISTINCT FROM pr.ledger_id
  AND st.retired_at IS NULL AND st.established_at<=at_time
 LEFT JOIN ledger.ledgers l ON l.id=pr.ledger_id AND l.ledger_state='active' AND l.retired_at IS NULL
 WHERE pr.publication_id=p_publication_id
  AND r.valid_from<=at_time AND (r.valid_until IS NULL OR r.valid_until>at_time)
  AND p_operation=ANY(r.permitted_operations)
  AND a.artifact_sha256=a.readback_sha256
  AND ((b.package_id IS NOT NULL AND asset.storage_bucket='transcript-core-generated-renders'
    AND ((p_operation='private_stream' AND a.artifact_role='listening_mp3' AND asset.mime_type='audio/mpeg')
      OR (p_operation='private_read' AND a.artifact_role='written_pdf' AND asset.mime_type='application/pdf')))
    OR (a.artifact_role='completed_production' AND cp.binding_id IS NOT NULL AND cm.asset_id IS NOT NULL
      AND r.permitted_operations @> ARRAY['private_catalog','private_stream','private_read']::text[]))
  AND ((pr.ledger_id IS NOT NULL AND l.id IS NOT NULL) OR (pr.ledger_id IS NULL AND st.owner_person_id=pr.publisher_person_id AND pr.publisher_responsibility_id IS NULL))
  AND titus.radio_right_evidence_current_v1(pr.right_id,pr.ledger_id,pr.publisher_person_id)
  AND NOT EXISTS(SELECT 1 FROM titus.radio_distribution_rights_v1 rn WHERE rn.supersedes_right_id=r.right_id)
  AND EXISTS(SELECT 1 FROM titus.radio_subscriptions_v1 s
    LEFT JOIN titus.library_memberships_v1 mb ON mb.membership_id=s.membership_id
      AND mb.ledger_id=s.ledger_id AND mb.person_id=actor
    WHERE s.person_id=actor AND s.ledger_id IS NOT DISTINCT FROM pr.ledger_id AND s.station_id=st.station_id
      AND (pr.ledger_id IS NOT NULL OR (s.issuer_person_id=st.owner_person_id AND s.membership_id IS NULL AND s.program_id IS NOT NULL))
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
-- Audio-only personal intake has no written companion. Retain the existing
-- stream entitlement and all subscriber/right predicates, and preserve the
-- full package's read entitlement gate. Never grant an absent written asset.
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
  JOIN titus.radio_stations_v1 st ON st.station_id=p.station_id AND st.ledger_id IS NOT DISTINCT FROM pr.ledger_id
    AND st.retired_at IS NULL AND st.established_at<=at_time
  LEFT JOIN ledger.ledgers l ON l.id=pr.ledger_id AND l.ledger_state='active' AND l.retired_at IS NULL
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
      AND (titus.radio_publication_entitled_self_v1(pr.publication_id,'private_read') IS NOT NULL
       OR (pr.ledger_id IS NULL AND EXISTS(
        SELECT 1 FROM titus.radio_completed_publication_packages_v1 cp
        JOIN titus.radio_completed_production_intakes_v1 i ON i.intake_id=cp.intake_id
        WHERE cp.binding_id=a.completed_binding_id AND cp.ledger_id IS NULL
         AND cp.producer_id=pr.publisher_person_id AND cp.work_id=a.work_id
         AND cp.expression_id=a.expression_id AND cp.manifestation_id=a.manifestation_id
         AND cp.asset_id=a.asset_id AND cp.artifact_sha256=a.artifact_sha256
         AND cp.byte_size=a.byte_size AND cp.package_sha256=a.completed_package_sha256
         AND cp.report_sha256=a.verification_receipt_sha256
         AND i.ledger_id IS NULL AND jsonb_array_length(i.original_manifest)=2
       )))))
   AND ((pr.ledger_id IS NOT NULL AND l.id IS NOT NULL) OR (pr.ledger_id IS NULL AND st.owner_person_id=pr.publisher_person_id AND pr.publisher_responsibility_id IS NULL))
   AND titus.radio_right_evidence_current_v1(pr.right_id,pr.ledger_id,pr.publisher_person_id)
   AND (p_program_id IS NULL OR pr.program_id=p_program_id)
   AND NOT EXISTS(SELECT 1 FROM titus.radio_distribution_rights_v1 n WHERE n.supersedes_right_id=r.right_id)
   AND EXISTS(SELECT 1 FROM titus.radio_subscriptions_v1 s
    LEFT JOIN titus.library_memberships_v1 mb ON mb.membership_id=s.membership_id
      AND mb.ledger_id=s.ledger_id AND mb.person_id=actor
    WHERE s.person_id=actor AND s.ledger_id IS NOT DISTINCT FROM pr.ledger_id AND s.station_id=st.station_id
      AND (pr.ledger_id IS NOT NULL OR (s.issuer_person_id=st.owner_person_id AND s.membership_id IS NULL AND s.program_id IS NOT NULL))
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

COMMIT;
