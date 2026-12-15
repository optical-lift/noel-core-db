BEGIN;
-- Refuse drift in the previously installed original declaration before modifying it.
DO $declaration_preimage$
BEGIN
 IF (SELECT p.prosrc FROM pg_proc p WHERE p.oid='public.titus_radio_declare_personal_original_self_api_v1(uuid,uuid,boolean)'::regprocedure) IS DISTINCT FROM $expected_declaration_body$
DECLARE i titus.radio_completed_production_intakes_v1%ROWTYPE;
 d titus.radio_personal_original_declarations_v1%ROWTYPE; digest text;
 w uuid; e uuid; m uuid; binding jsonb;
BEGIN
 IF p_intake_id IS NULL OR p_request_id IS NULL OR p_confirm_original IS DISTINCT FROM true
 THEN RAISE EXCEPTION 'explicit original-work declaration required' USING ERRCODE='22023'; END IF;
 PERFORM titus.require_completed_intake_session_v1();
 i:=titus.radio_completed_intake_current_self_v1(p_intake_id);
 IF i.ledger_id IS NOT NULL OR i.institution_id IS NOT NULL OR i.responsibility_id IS NOT NULL
 THEN RAISE EXCEPTION 'personal original intake required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM titus.radio_completed_production_intakes_v1 WHERE intake_id=p_intake_id FOR UPDATE;
 digest:=titus.radio_completed_package_digest_v1(p_intake_id);
 IF digest IS NULL THEN RAISE EXCEPTION 'verified originals required' USING ERRCODE='23514'; END IF;
 SELECT * INTO d FROM titus.radio_personal_original_declarations_v1 WHERE intake_id=p_intake_id;
 IF d.intake_id IS NOT NULL THEN
  IF d.person_id IS DISTINCT FROM i.actor_id OR d.request_id IS DISTINCT FROM p_request_id OR d.package_sha256 IS DISTINCT FROM digest
  THEN RAISE EXCEPTION 'conflicting original declaration' USING ERRCODE='23505'; END IF;
  w:=d.work_id; e:=d.expression_id; m:=d.manifestation_id;
 ELSE
  w:=gen_random_uuid(); e:=gen_random_uuid(); m:=gen_random_uuid();
  INSERT INTO wnph.historical_works(id,canonical_key,canonical_label,work_type,status)
   VALUES(w,'titus-original:'||w::text,i.title,'original_production','established');
  INSERT INTO wnph.expressions(id,canonical_key,work_id,expression_type,status)
   VALUES(e,'titus-expression:'||e::text,w,'completed_production','established');
  INSERT INTO wnph.manifestations(id,canonical_key,format_statement,status)
   VALUES(m,'titus-edition:'||m::text,'Completed digital production','established');
  INSERT INTO wnph.expression_manifestations(expression_id,manifestation_id,relationship_type,status)
   VALUES(e,m,'embodied_in','established');
  INSERT INTO titus.radio_personal_original_declarations_v1(intake_id,person_id,work_id,expression_id,manifestation_id,package_sha256,request_id,declaration_text)
   VALUES(p_intake_id,i.actor_id,w,e,m,digest,p_request_id,'I created this original work and have authority to share this edition privately, including its included material.');
 END IF;
 binding:=public.titus_radio_bind_completed_production_self_api_v1(p_intake_id,w,e,m,p_request_id);
 RETURN jsonb_build_object('contractVersion','titus_personal_original_declaration_v1','intakeId',p_intake_id,
 'personId',i.actor_id,'workId',w,'expressionId',e,'editionId',m,'bindingId',binding->>'bindingId',
 'packageSha256',digest,'alreadyExists',d.intake_id IS NOT NULL,'publicationApproved',false);
END $expected_declaration_body$
 THEN RAISE EXCEPTION 'installed original declaration source differs from accepted Person-first baseline'; END IF;
END $declaration_preimage$;
-- Extend released personal-only exact manifest with independent optional cover and PDF.
-- Existing signed custody, receipt, rights and institution rules unchanged.
CREATE OR REPLACE FUNCTION titus.validate_radio_ordinary_personal_manifest_v1(p_manifest jsonb)
RETURNS void LANGUAGE plpgsql IMMUTABLE SET search_path TO pg_catalog AS $ordinary$
DECLARE f jsonb; role text; kind text; filename text; n bigint; seen text[]:=ARRAY[]::text[];
BEGIN
 IF jsonb_typeof(p_manifest) IS DISTINCT FROM 'array' THEN
  RAISE EXCEPTION 'ordinary audio manifest array required' USING ERRCODE='22023'; END IF;
 IF jsonb_array_length(p_manifest) NOT BETWEEN 2 AND 4 OR octet_length(p_manifest::text)>131072 THEN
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
     OR (role='publication_metadata' AND kind='application/json' AND n<=5242880)
     OR (role='cover_art' AND kind IN ('image/png','image/jpeg','image/webp') AND n<=26214400)
     OR (role='companion_pdf' AND kind='application/pdf' AND n<=104857600)) THEN
   RAISE EXCEPTION 'unsupported ordinary audio member' USING ERRCODE='22023'; END IF;
  seen:=array_append(seen,role);
 END LOOP;
 IF NOT seen @> ARRAY['continuous_audio','publication_metadata']::text[] THEN
  RAISE EXCEPTION 'exact ordinary audio and metadata required' USING ERRCODE='22023'; END IF;
END $ordinary$;
CREATE FUNCTION titus.radio_ordinary_personal_manifest_supported_v1(p_manifest jsonb)
RETURNS boolean LANGUAGE plpgsql IMMUTABLE SET search_path TO pg_catalog AS $supported$
BEGIN
 PERFORM titus.validate_radio_ordinary_personal_manifest_v1(p_manifest);
 RETURN true;
EXCEPTION WHEN invalid_parameter_value THEN RETURN false;
END $supported$;
REVOKE ALL ON FUNCTION titus.radio_ordinary_personal_manifest_supported_v1(jsonb) FROM PUBLIC,anon,authenticated,service_role;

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
 IF p_ledger_id IS NULL AND titus.radio_ordinary_personal_manifest_supported_v1(p_manifest) THEN
  -- Validated exact personal composition; no external release receipt required.
  NULL;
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
  AND (a.mime_type='audio/mp4' OR (a.mime_type='audio/mpeg' AND i.ledger_id IS NULL AND titus.radio_ordinary_personal_manifest_supported_v1(i.original_manifest)))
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
         AND i.ledger_id IS NULL AND titus.radio_ordinary_personal_manifest_supported_v1(i.original_manifest)
         AND NOT EXISTS (SELECT 1 FROM jsonb_array_elements(i.original_manifest) AS f(v) WHERE v->>'role'='companion_pdf')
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



-- Append-only editorial presentation settings; not WEM, custody or entitlement.
CREATE TABLE titus.radio_personal_presentation_revisions_v1 (
 revision_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 program_id uuid NOT NULL REFERENCES titus.radio_programs_v1(program_id),
 publication_id uuid REFERENCES titus.radio_publication_receipts_v1(publication_id),
 person_id uuid NOT NULL REFERENCES titus.personal_accounts_v1(person_id),
 revision integer NOT NULL CHECK(revision>0),
 request_id uuid NOT NULL,
 display_title text,
 description text NOT NULL CHECK(length(description)<=2000),
 recording_order text,
 recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 UNIQUE(person_id,request_id),
 CHECK((publication_id IS NULL AND display_title IS NULL AND recording_order IN ('newest','oldest') AND recording_order IS NOT NULL)
 OR (publication_id IS NOT NULL AND display_title IS NOT NULL AND length(display_title) BETWEEN 1 AND 240 AND recording_order IS NULL))
);
CREATE UNIQUE INDEX radio_program_presentation_revision_v1 ON titus.radio_personal_presentation_revisions_v1(program_id,revision) WHERE publication_id IS NULL;
CREATE UNIQUE INDEX radio_publication_presentation_revision_v1 ON titus.radio_personal_presentation_revisions_v1(publication_id,revision) WHERE publication_id IS NOT NULL;
ALTER TABLE titus.radio_personal_presentation_revisions_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON titus.radio_personal_presentation_revisions_v1 FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER radio_personal_presentation_immutable_v1 BEFORE UPDATE OR DELETE ON titus.radio_personal_presentation_revisions_v1
 FOR EACH ROW EXECUTE FUNCTION titus.reject_radio_publication_mutation_v1();

CREATE FUNCTION titus.radio_personal_presentation_v1(p_program_id uuid,p_publication_id uuid)
RETURNS jsonb LANGUAGE sql STABLE SET search_path TO pg_catalog AS $presentation$
 SELECT coalesce((SELECT jsonb_build_object('revision',r.revision,'displayTitle',r.display_title,'description',r.description,'recordingOrder',r.recording_order)
 FROM titus.radio_personal_presentation_revisions_v1 r WHERE r.program_id=p_program_id AND r.publication_id IS NOT DISTINCT FROM p_publication_id
 ORDER BY r.revision DESC LIMIT 1),jsonb_build_object('revision',0,'displayTitle',NULL,'description','','recordingOrder',CASE WHEN p_publication_id IS NULL THEN 'newest' ELSE NULL END))
$presentation$;
REVOKE ALL ON FUNCTION titus.radio_personal_presentation_v1(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION public.titus_radio_change_personal_presentation_self_api_v1(p_program_id uuid,p_publication_id uuid,p_expected_revision integer,p_request_id uuid,p_display_title text,p_description text,p_recording_order text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $change$
DECLARE actor uuid; station uuid; current_revision integer; prior titus.radio_personal_presentation_revisions_v1%ROWTYPE;
BEGIN
 IF p_program_id IS NULL OR p_request_id IS NULL OR p_expected_revision IS NULL OR p_expected_revision<0
 OR p_description IS NULL OR length(p_description)>2000 OR p_description~'[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]'
 OR (p_publication_id IS NULL AND (p_display_title IS NOT NULL OR p_recording_order IS NULL OR p_recording_order NOT IN ('newest','oldest')))
 OR (p_publication_id IS NOT NULL AND (p_display_title IS NULL OR length(p_display_title) NOT BETWEEN 1 AND 240 OR p_display_title<>btrim(p_display_title)
 OR p_display_title~'[[:cntrl:]]' OR p_recording_order IS NOT NULL))
 THEN RAISE EXCEPTION 'exact presentation change required' USING ERRCODE='22023'; END IF;
 actor:=(titus.require_radio_completed_intake_self_v1(NULL)->>'personId')::uuid;
 SELECT st.station_id INTO station FROM titus.radio_programs_v1 p JOIN titus.radio_stations_v1 st ON st.station_id=p.station_id
 WHERE p.program_id=p_program_id AND st.ledger_id IS NULL AND st.owner_person_id=actor AND p.retired_at IS NULL AND st.retired_at IS NULL
 AND p.established_at<=clock_timestamp() AND st.established_at<=clock_timestamp() FOR UPDATE OF p;
 IF station IS NULL THEN RAISE EXCEPTION 'owned program required' USING ERRCODE='42501'; END IF;
 IF p_publication_id IS NOT NULL AND NOT EXISTS(SELECT 1 FROM titus.radio_publication_receipts_v1 pr
  WHERE pr.publication_id=p_publication_id AND pr.program_id=p_program_id AND pr.ledger_id IS NULL AND pr.publisher_person_id=actor)
 THEN RAISE EXCEPTION 'owned publication required' USING ERRCODE='42501'; END IF;
 SELECT * INTO prior FROM titus.radio_personal_presentation_revisions_v1 WHERE person_id=actor AND request_id=p_request_id;
 IF prior.revision_id IS NOT NULL THEN
  IF (prior.program_id,prior.publication_id,prior.revision,prior.display_title,prior.description,prior.recording_order)
   IS DISTINCT FROM (p_program_id,p_publication_id,p_expected_revision+1,p_display_title,p_description,p_recording_order)
  THEN RAISE EXCEPTION 'conflicting presentation retry' USING ERRCODE='23505'; END IF;
  RETURN jsonb_build_object('contractVersion','titus_radio_personal_presentation_change_v1','programId',p_program_id,'publicationId',p_publication_id,
    'presentation',jsonb_build_object('revision',prior.revision,'displayTitle',prior.display_title,'description',prior.description,'recordingOrder',prior.recording_order));
 END IF;
 current_revision:=(titus.radio_personal_presentation_v1(p_program_id,p_publication_id)->>'revision')::integer;
 IF current_revision<>p_expected_revision THEN RAISE EXCEPTION 'presentation changed; reload before editing' USING ERRCODE='23505'; END IF;
 INSERT INTO titus.radio_personal_presentation_revisions_v1(program_id,publication_id,person_id,revision,request_id,display_title,description,recording_order)
 VALUES(p_program_id,p_publication_id,actor,current_revision+1,p_request_id,p_display_title,p_description,p_recording_order);
 RETURN jsonb_build_object('contractVersion','titus_radio_personal_presentation_change_v1','programId',p_program_id,'publicationId',p_publication_id,
 'presentation',titus.radio_personal_presentation_v1(p_program_id,p_publication_id));
END $change$;
REVOKE ALL ON FUNCTION public.titus_radio_change_personal_presentation_self_api_v1(uuid,uuid,integer,uuid,text,text,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.titus_radio_change_personal_presentation_self_api_v1(uuid,uuid,integer,uuid,text,text,text) TO authenticated;


-- A media revision is a new immutable intake and Edition of the same Work.
-- Root original uniqueness is retained; only an owner-bound predecessor can
-- introduce a further declaration of that Work.
CREATE TABLE titus.radio_personal_media_revision_intents_v1 (
 intake_id uuid PRIMARY KEY REFERENCES titus.radio_completed_production_intakes_v1(intake_id),
 predecessor_intake_id uuid NOT NULL REFERENCES titus.radio_personal_original_declarations_v1(intake_id),
 person_id uuid NOT NULL REFERENCES titus.personal_accounts_v1(person_id),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 CHECK(intake_id<>predecessor_intake_id)
);
ALTER TABLE titus.radio_personal_media_revision_intents_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON titus.radio_personal_media_revision_intents_v1 FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER radio_personal_media_revision_immutable_v1 BEFORE UPDATE OR DELETE ON titus.radio_personal_media_revision_intents_v1
 FOR EACH ROW EXECUTE FUNCTION titus.reject_radio_publication_mutation_v1();
ALTER TABLE titus.radio_personal_original_declarations_v1
 ADD COLUMN predecessor_intake_id uuid REFERENCES titus.radio_personal_original_declarations_v1(intake_id),
 DROP CONSTRAINT radio_personal_original_declarations_v1_work_id_key;
CREATE UNIQUE INDEX radio_personal_root_work_v1 ON titus.radio_personal_original_declarations_v1(work_id) WHERE predecessor_intake_id IS NULL;

CREATE FUNCTION public.titus_radio_prepare_personal_media_revision_self_api_v1(p_predecessor_intake_id uuid,p_request_id uuid,p_manifest jsonb)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $revision_prepare$
DECLARE actor uuid; original titus.radio_completed_production_intakes_v1%ROWTYPE;
 prior titus.radio_personal_media_revision_intents_v1%ROWTYPE; existing uuid; result jsonb; next_id uuid;
 old_audio jsonb; new_audio jsonb; old_metadata jsonb; new_metadata jsonb;
BEGIN
 IF p_predecessor_intake_id IS NULL OR p_request_id IS NULL THEN RAISE EXCEPTION 'exact revision intent required' USING ERRCODE='22023'; END IF;
 actor:=(titus.require_radio_completed_intake_self_v1(NULL)->>'personId')::uuid;
 PERFORM 1 FROM reality.entities WHERE id=actor FOR UPDATE;
 original:=titus.radio_completed_intake_current_self_v1(p_predecessor_intake_id);
 IF original.ledger_id IS NOT NULL OR original.actor_id IS DISTINCT FROM actor OR NOT EXISTS(
 SELECT 1 FROM titus.radio_personal_original_declarations_v1 d WHERE d.intake_id=original.intake_id AND d.person_id=actor)
 THEN RAISE EXCEPTION 'owned declared personal original required' USING ERRCODE='42501'; END IF;
 PERFORM titus.validate_radio_ordinary_personal_manifest_v1(original.original_manifest);
 PERFORM titus.validate_radio_ordinary_personal_manifest_v1(p_manifest);
 SELECT f INTO old_audio FROM jsonb_array_elements(original.original_manifest) f WHERE f->>'role'='continuous_audio';
 SELECT f INTO new_audio FROM jsonb_array_elements(p_manifest) f WHERE f->>'role'='continuous_audio';
 SELECT f INTO old_metadata FROM jsonb_array_elements(original.original_manifest) f WHERE f->>'role'='publication_metadata';
 SELECT f INTO new_metadata FROM jsonb_array_elements(p_manifest) f WHERE f->>'role'='publication_metadata';
 IF old_audio IS DISTINCT FROM new_audio OR old_metadata IS DISTINCT FROM new_metadata OR
  (SELECT jsonb_agg(f ORDER BY f->>'role') FROM jsonb_array_elements(original.original_manifest) f) =
  (SELECT jsonb_agg(f ORDER BY f->>'role') FROM jsonb_array_elements(p_manifest) f)
 THEN RAISE EXCEPTION 'revision must preserve the exact audio and metadata and change attachments' USING ERRCODE='22023'; END IF;
 SELECT i.intake_id INTO existing FROM titus.radio_completed_production_intakes_v1 i WHERE i.actor_id=actor AND i.request_id=p_request_id;
 IF existing IS NOT NULL THEN
  SELECT * INTO prior FROM titus.radio_personal_media_revision_intents_v1 WHERE intake_id=existing;
  IF prior.predecessor_intake_id IS DISTINCT FROM p_predecessor_intake_id OR prior.person_id IS DISTINCT FROM actor
  THEN RAISE EXCEPTION 'conflicting revision request' USING ERRCODE='23505'; END IF;
 END IF;
 result:=public.titus_radio_prepare_completed_intake_self_api_v1(NULL,p_request_id,original.title,p_manifest);
 next_id:=(result->>'intakeId')::uuid;
 IF existing IS NULL THEN
  INSERT INTO titus.radio_personal_media_revision_intents_v1(intake_id,predecessor_intake_id,person_id)
   VALUES(next_id,p_predecessor_intake_id,actor);
 END IF;
 RETURN result;
END $revision_prepare$;
REVOKE ALL ON FUNCTION public.titus_radio_prepare_personal_media_revision_self_api_v1(uuid,uuid,jsonb) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.titus_radio_prepare_personal_media_revision_self_api_v1(uuid,uuid,jsonb) TO authenticated;

CREATE OR REPLACE FUNCTION public.titus_radio_declare_personal_original_self_api_v1(p_intake_id uuid,p_request_id uuid,p_confirm_original boolean)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $declare$
DECLARE i titus.radio_completed_production_intakes_v1%ROWTYPE;
 d titus.radio_personal_original_declarations_v1%ROWTYPE; digest text;
 w uuid; e uuid; m uuid; binding jsonb;
 predecessor uuid; prior_work uuid;
BEGIN
 IF p_intake_id IS NULL OR p_request_id IS NULL OR p_confirm_original IS DISTINCT FROM true
 THEN RAISE EXCEPTION 'explicit original-work declaration required' USING ERRCODE='22023'; END IF;
 PERFORM titus.require_completed_intake_session_v1();
 i:=titus.radio_completed_intake_current_self_v1(p_intake_id);
 IF i.ledger_id IS NOT NULL OR i.institution_id IS NOT NULL OR i.responsibility_id IS NOT NULL
 THEN RAISE EXCEPTION 'personal original intake required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM titus.radio_completed_production_intakes_v1 WHERE intake_id=p_intake_id FOR UPDATE;
 SELECT r.predecessor_intake_id,p.work_id INTO predecessor,prior_work
 FROM titus.radio_personal_media_revision_intents_v1 r JOIN titus.radio_personal_original_declarations_v1 p
 ON p.intake_id=r.predecessor_intake_id AND p.person_id=r.person_id
 WHERE r.intake_id=p_intake_id AND r.person_id=i.actor_id;
 IF EXISTS(SELECT 1 FROM titus.radio_personal_media_revision_intents_v1 r WHERE r.intake_id=p_intake_id) AND prior_work IS NULL
 THEN RAISE EXCEPTION 'exact owned predecessor required' USING ERRCODE='42501'; END IF;
 digest:=titus.radio_completed_package_digest_v1(p_intake_id);
 IF digest IS NULL THEN RAISE EXCEPTION 'verified originals required' USING ERRCODE='23514'; END IF;
 SELECT * INTO d FROM titus.radio_personal_original_declarations_v1 WHERE intake_id=p_intake_id;
 IF d.intake_id IS NOT NULL THEN
  IF d.person_id IS DISTINCT FROM i.actor_id OR d.request_id IS DISTINCT FROM p_request_id OR d.package_sha256 IS DISTINCT FROM digest
  THEN RAISE EXCEPTION 'conflicting original declaration' USING ERRCODE='23505'; END IF;
  w:=d.work_id; e:=d.expression_id; m:=d.manifestation_id;
 ELSE
  w:=coalesce(prior_work,gen_random_uuid()); e:=gen_random_uuid(); m:=gen_random_uuid();
  IF predecessor IS NULL THEN
   INSERT INTO wnph.historical_works(id,canonical_key,canonical_label,work_type,status)
   VALUES(w,'titus-original:'||w::text,i.title,'original_production','established');
  END IF;
  INSERT INTO wnph.expressions(id,canonical_key,work_id,expression_type,status)
   VALUES(e,'titus-expression:'||e::text,w,'completed_production','established');
  INSERT INTO wnph.manifestations(id,canonical_key,format_statement,status)
   VALUES(m,'titus-edition:'||m::text,'Completed digital production','established');
  INSERT INTO wnph.expression_manifestations(expression_id,manifestation_id,relationship_type,status)
   VALUES(e,m,'embodied_in','established');
  INSERT INTO titus.radio_personal_original_declarations_v1(intake_id,person_id,work_id,expression_id,manifestation_id,package_sha256,request_id,predecessor_intake_id,declaration_text)
   VALUES(p_intake_id,i.actor_id,w,e,m,digest,p_request_id,predecessor,'I created this original work and have authority to share this edition privately, including its included material.');
 END IF;
 binding:=public.titus_radio_bind_completed_production_self_api_v1(p_intake_id,w,e,m,p_request_id);
 RETURN jsonb_build_object('contractVersion','titus_personal_original_declaration_v1','intakeId',p_intake_id,
 'personId',i.actor_id,'workId',w,'expressionId',e,'editionId',m,'bindingId',binding->>'bindingId',
 'packageSha256',digest,'alreadyExists',d.intake_id IS NOT NULL,'publicationApproved',false);
END $declare$;
REVOKE ALL ON FUNCTION public.titus_radio_declare_personal_original_self_api_v1(uuid,uuid,boolean) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.titus_radio_declare_personal_original_self_api_v1(uuid,uuid,boolean) TO authenticated;
-- Owner-only register over existing originals, publications and invitation
-- receipts. A private production is account-wide until actually published.
-- No subscriber playback authority or new membership is conveyed.
CREATE FUNCTION public.titus_radio_personal_program_workspace_self_api_v1(p_program_id uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $program_workspace$
DECLARE actor uuid; station uuid; at_time timestamptz:=clock_timestamp();
 drafts jsonb; publications jsonb; subscribers jsonb; total bigint;
BEGIN
 actor:=(titus.require_radio_completed_intake_self_v1(NULL)->>'personId')::uuid;
 SELECT st.station_id INTO station FROM titus.radio_programs_v1 p
 JOIN titus.radio_stations_v1 st ON st.station_id=p.station_id
 WHERE p.program_id=p_program_id AND st.ledger_id IS NULL AND st.owner_person_id=actor
 AND p.established_at<=at_time AND p.retired_at IS NULL AND st.established_at<=at_time AND st.retired_at IS NULL;
 IF station IS NULL THEN RAISE EXCEPTION 'owned personal program required' USING ERRCODE='42501'; END IF;

 SELECT count(*),coalesce(jsonb_agg(jsonb_build_object('intakeId',d.intake_id,'title',d.title,
  'createdAt',d.created_at,'totalFiles',d.total_files,'verifiedFiles',d.verified_files,'predecessorIntakeId',d.predecessor_intake_id)
  ORDER BY d.created_at DESC,d.intake_id),'[]'::jsonb)
 INTO total,drafts FROM (
  SELECT i.intake_id,i.title,i.created_at,(SELECT predecessor_intake_id FROM titus.radio_personal_media_revision_intents_v1 ri WHERE ri.intake_id=i.intake_id) predecessor_intake_id,
   (SELECT count(*) FROM titus.radio_completed_production_intake_slots_v1 s WHERE s.intake_id=i.intake_id) total_files,
   (SELECT count(*) FROM titus.radio_completed_current_assets_v1 a WHERE a.intake_id=i.intake_id) verified_files
  FROM titus.radio_completed_production_intakes_v1 i
  WHERE i.ledger_id IS NULL AND i.institution_id IS NULL AND i.responsibility_id IS NULL
   AND i.actor_id=actor AND i.auth_user_id=auth.uid()
   AND EXISTS(SELECT 1 FROM transcript_core.workspace_memberships m WHERE m.workspace_id=i.workspace_id
    AND m.user_id=auth.uid() AND m.role IN ('owner','editor'))
   AND NOT EXISTS(SELECT 1 FROM titus.radio_completed_production_bindings_v1 b
    JOIN titus.radio_verified_artifact_admissions_v1 a ON a.completed_binding_id=b.binding_id
    JOIN titus.radio_publication_receipts_v1 pr ON pr.artifact_admission_id=a.admission_id WHERE b.intake_id=i.intake_id)
  ORDER BY i.created_at DESC,i.intake_id LIMIT 101
 ) d;
 IF total>100 THEN RAISE EXCEPTION 'private production register exceeds bound' USING ERRCODE='54000'; END IF;

 SELECT count(*),coalesce(jsonb_agg(jsonb_build_object('publicationId',d.publication_id,'intakeId',d.intake_id,
  'title',d.title,'publishedAt',d.published_at,'state',d.state,'artifactAdmissionId',d.artifact_admission_id,'predecessorIntakeId',d.predecessor_intake_id,'canReviseMedia',d.can_revise_media,'presentation',titus.radio_personal_presentation_v1(p_program_id,d.publication_id)) ORDER BY d.published_at DESC,d.publication_id),'[]'::jsonb)
 INTO total,publications FROM (
  SELECT pr.publication_id,i.intake_id,i.title,pr.published_at,pr.artifact_admission_id,
   (SELECT predecessor_intake_id FROM titus.radio_personal_media_revision_intents_v1 ri WHERE ri.intake_id=i.intake_id) predecessor_intake_id,
   titus.radio_ordinary_personal_manifest_supported_v1(i.original_manifest) can_revise_media,
   CASE WHEN EXISTS(SELECT 1 FROM titus.radio_distribution_rights_v1 n WHERE n.supersedes_right_id=pr.right_id)
    THEN 'withdrawn'
    WHEN titus.radio_right_evidence_current_v1(pr.right_id,NULL,actor)
     AND EXISTS(SELECT 1 FROM titus.radio_distribution_rights_v1 rr WHERE rr.right_id=pr.right_id
       AND rr.valid_from<=at_time AND (rr.valid_until IS NULL OR rr.valid_until>at_time)
       AND rr.permitted_operations @> ARRAY['private_catalog','private_stream','private_read']::text[])
     AND EXISTS(SELECT 1 FROM titus.radio_completed_publication_packages_v1 cp
       WHERE cp.binding_id=b.binding_id AND cp.ledger_id IS NULL AND cp.producer_id=actor
       AND cp.work_id=pr.work_id AND cp.expression_id=pr.expression_id AND cp.manifestation_id=pr.manifestation_id
       AND cp.asset_id=a.asset_id AND cp.artifact_sha256=a.artifact_sha256 AND cp.byte_size=a.byte_size
       AND cp.package_sha256=a.completed_package_sha256 AND cp.report_sha256=a.verification_receipt_sha256)
    THEN 'published' ELSE 'unavailable' END state
  FROM titus.radio_publication_receipts_v1 pr
  JOIN titus.radio_verified_artifact_admissions_v1 a ON a.admission_id=pr.artifact_admission_id AND a.artifact_role='completed_production'
  JOIN titus.radio_completed_production_bindings_v1 b ON b.binding_id=a.completed_binding_id
  JOIN titus.radio_completed_production_intakes_v1 i ON i.intake_id=b.intake_id AND i.actor_id=actor AND i.auth_user_id=auth.uid()
  WHERE pr.program_id=p_program_id AND pr.ledger_id IS NULL AND pr.publisher_person_id=actor AND pr.published_at<=at_time
  ORDER BY pr.published_at DESC,pr.publication_id LIMIT 101
 ) d;
 IF total>100 THEN RAISE EXCEPTION 'publication register exceeds bound' USING ERRCODE='54000'; END IF;

 SELECT count(*),coalesce(jsonb_agg(jsonb_build_object('offerId',d.offer_id,'name',d.name,
  'state',d.state,'offeredAt',d.offered_at) ORDER BY d.offered_at DESC,d.offer_id),'[]'::jsonb)
 INTO total,subscribers FROM (
  SELECT o.offer_id,coalesce(nullif(btrim(e.display_name),''),'Unnamed Person') name,o.offered_at,
   CASE WHEN c.offer_id IS NOT NULL THEN 'cancelled'
    WHEN ac.offer_id IS NULL THEN 'invited'
    WHEN sub.subscription_id IS NOT NULL AND sub.accepted_at<=at_time
     AND (sub.valid_until IS NULL OR sub.valid_until>at_time)
     AND NOT EXISTS(SELECT 1 FROM titus.radio_subscription_endings_v1 ending WHERE ending.subscription_id=sub.subscription_id AND ending.ended_at<=at_time)
    THEN 'subscribed' ELSE 'ended' END state
  FROM titus.radio_subscription_offers_v1 o
  JOIN reality.entities e ON e.id=o.recipient_id
  LEFT JOIN titus.radio_subscription_offer_cancellations_v1 c ON c.offer_id=o.offer_id
  LEFT JOIN titus.radio_subscription_acceptances_v1 ac ON ac.offer_id=o.offer_id AND ac.recipient_id=o.recipient_id
  LEFT JOIN titus.radio_subscriptions_v1 sub ON sub.subscription_id=ac.subscription_id AND sub.person_id=o.recipient_id
   AND sub.issuer_person_id=actor AND sub.station_id=station AND sub.program_id=p_program_id AND sub.ledger_id IS NULL
  WHERE o.ledger_id IS NULL AND o.issuer_id=actor AND o.station_id=station AND o.program_id=p_program_id AND o.offered_at<=at_time
  ORDER BY o.offered_at DESC,o.offer_id LIMIT 101
 ) d;
 IF total>100 THEN RAISE EXCEPTION 'invitation register exceeds bound' USING ERRCODE='54000'; END IF;

 RETURN jsonb_build_object('contractVersion','titus_radio_personal_program_workspace_v1','personId',actor,
  'programId',p_program_id,'settings',titus.radio_personal_presentation_v1(p_program_id,NULL),'privateProductions',drafts,'publications',publications,'invitations',subscribers);
END $program_workspace$;
REVOKE ALL ON FUNCTION public.titus_radio_personal_program_workspace_self_api_v1(uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.titus_radio_personal_program_workspace_self_api_v1(uuid) TO authenticated;


-- Project only the already-authorized catalog and this subscriber's own cursor.
-- Owner management never receives a subscriber's listening history.
CREATE FUNCTION public.titus_radio_program_listening_library_self_api_v1(p_program_id uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $listening_library$
DECLARE actor uuid; catalog jsonb; rows jsonb; settings jsonb; subs jsonb;
BEGIN
 IF p_program_id IS NULL THEN RAISE EXCEPTION 'program required' USING ERRCODE='22023'; END IF;
 actor:=atlas.current_person_for_private_course_v1();
 IF actor IS NULL THEN RAISE EXCEPTION 'current Person required' USING ERRCODE='42501'; END IF;
 catalog:=public.titus_radio_catalog_self_api_v1(p_program_id);
 IF (catalog->>'personId')::uuid IS DISTINCT FROM actor THEN RAISE EXCEPTION 'current Person required' USING ERRCODE='42501'; END IF;
 subs:=public.titus_radio_subscribed_stations_self_api_v1();
 settings:=CASE WHEN EXISTS(SELECT 1 FROM jsonb_array_elements(subs->'subscriptions') x WHERE x->>'programId'=p_program_id::text)
 THEN titus.radio_personal_presentation_v1(p_program_id,NULL)
 ELSE jsonb_build_object('revision',0,'displayTitle',NULL,'description','','recordingOrder','newest') END;
 SELECT coalesce(jsonb_agg(f.value||jsonb_build_object(
   'positionSeconds',coalesce(c.position_seconds,0),'lastPositionAt',c.updated_at,
   'coverSlotId',m.cover_slot,'companionSlotId',m.companion_slot,
   'presentation',titus.radio_personal_presentation_v1(p_program_id,(f.value->>'publicationId')::uuid))
   ORDER BY (f.value->>'publishedAt')::timestamptz DESC,f.value->>'publicationId'),'[]'::jsonb)
 INTO rows FROM jsonb_array_elements(catalog->'publications') f(value)
 LEFT JOIN titus.radio_listening_cursors_v1 c ON c.person_id=actor AND c.edition_id=(f.value->>'editionId')::uuid
 LEFT JOIN LATERAL (
  SELECT (array_agg(x.slot_id) FILTER(WHERE x.asset_role='cover_art' AND x.ordinal=1))[1] cover_slot,
         (array_agg(x.slot_id) FILTER(WHERE x.asset_role='companion_pdf' AND x.ordinal=1))[1] companion_slot
  FROM titus.radio_completed_publication_members_self_v1((f.value->>'publicationId')::uuid) x
  WHERE f.value->>'artifactRole'='completed_production'
 ) m ON true
 WHERE (f.value->>'programId')::uuid=p_program_id;
 RETURN jsonb_build_object('contractVersion','titus_radio_program_listening_library_v1',
  'personId',actor,'programId',p_program_id,'settings',settings,'recordings',rows);
END $listening_library$;
REVOKE ALL ON FUNCTION public.titus_radio_program_listening_library_self_api_v1(uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.titus_radio_program_listening_library_self_api_v1(uuid) TO authenticated;

COMMIT;
