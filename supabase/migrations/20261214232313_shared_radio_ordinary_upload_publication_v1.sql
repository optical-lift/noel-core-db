BEGIN;

-- Ordinary publication requires actual independently read-back original bytes,
-- not a specialized full decode, chapter or duration certification. Retain the
-- stronger optional evidence and existing publication custody unchanged.
-- This view derives a separate, truthful integrity-only receipt; it never
-- creates a structural verification row or claims audio was decoded.
CREATE OR REPLACE VIEW titus.radio_completed_publication_packages_v1 AS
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
   AND x.asset_role IN ('continuous_audio','class_audio','publication_metadata'))
 AND NOT EXISTS (SELECT 1 FROM titus.radio_verified_artifact_admissions_v1 prior
   WHERE prior.completed_binding_id=b.binding_id AND prior.verification_receipt_sha256 IS DISTINCT FROM v.report_sha256)
 UNION ALL
 SELECT b.binding_id,b.intake_id,b.ledger_id,b.producer_id,b.work_id,b.expression_id,b.manifestation_id,
        b.package_sha256,proof.report_sha256,b.bound_at AS verified_at,proof.receipt AS structural_report,
        a.asset_id,a.expected_sha256 AS artifact_sha256,a.byte_size,a.storage_bucket,a.storage_path,a.mime_type
 FROM titus.radio_completed_production_bindings_v1 b
 JOIN titus.radio_completed_production_intakes_v1 i ON i.intake_id=b.intake_id
  AND i.ledger_id=b.ledger_id AND i.institution_id=b.producer_id
  AND i.actor_id=b.bound_by_person_id AND i.responsibility_id=b.responsibility_id
 JOIN titus.radio_completed_current_assets_v1 a ON a.intake_id=b.intake_id
  AND a.asset_id=b.primary_asset_id AND a.asset_role='continuous_audio' AND a.ordinal=1 AND a.mime_type='audio/mp4'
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
-- Do not change signed binder, original readback callback, publication API,
-- listener entitlement, private Storage policies or distribution rights.
COMMIT;
