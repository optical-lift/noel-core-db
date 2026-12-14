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
