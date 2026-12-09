-- Held source candidate only. Compose after Titus institutional, schedule,
-- and capacity candidates. No storage bucket, object, or external provider is created.
BEGIN;

CREATE TABLE atlas.teaching_class_recording_bindings_v1 (
  recording_binding_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  schedule_binding_id uuid NOT NULL UNIQUE
    REFERENCES atlas.teaching_offering_class_occurrence_bindings(binding_id) ON DELETE RESTRICT,
  asset_id uuid NOT NULL REFERENCES transcript_core.assets(id) ON DELETE RESTRICT,
  storage_object_id uuid NOT NULL,
  storage_object_version text NOT NULL CHECK (length(storage_object_version) BETWEEN 1 AND 200),
  artifact_sha256 text NOT NULL CHECK (artifact_sha256 ~ '^[0-9a-f]{64}$'),
  byte_size bigint NOT NULL CHECK (byte_size BETWEEN 1 AND 524288000),
  mime_type text NOT NULL CHECK (mime_type IN ('video/mp4','video/webm','audio/mpeg','audio/mp4')),
  bound_by_person_id uuid NOT NULL REFERENCES reality.entities(id) ON DELETE RESTRICT,
  request_id uuid NOT NULL UNIQUE,
  bound_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
ALTER TABLE atlas.teaching_class_recording_bindings_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON atlas.teaching_class_recording_bindings_v1
  FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION atlas.guard_teaching_recording_binding_v1()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $recording_guard$
DECLARE
  schedule atlas.teaching_offering_class_occurrence_bindings%ROWTYPE;
BEGIN
  IF TG_OP<>'INSERT' THEN
    RAISE EXCEPTION 'Teaching recording bindings are append-only' USING ERRCODE='55000';
  END IF;
  SELECT * INTO STRICT schedule
    FROM atlas.teaching_offering_class_occurrence_bindings
    WHERE binding_id=NEW.schedule_binding_id
    FOR SHARE;
  IF NOT EXISTS (
    SELECT 1
    FROM transcript_core.assets a
    JOIN storage.objects o ON o.id=NEW.storage_object_id
      AND o.version=NEW.storage_object_version
      AND o.bucket_id=a.storage_bucket AND o.name=a.storage_path
    JOIN storage.buckets b ON b.id=o.bucket_id AND b.public IS FALSE
    WHERE a.id=NEW.asset_id
      AND a.content_hash=NEW.artifact_sha256
      AND a.byte_size=NEW.byte_size
      AND a.mime_type=NEW.mime_type
      AND o.archived_at IS NULL
      AND coalesce(o.is_delete_marker,false)=false
      AND o.metadata->>'size'=NEW.byte_size::text
      AND o.metadata->>'mimetype'=NEW.mime_type
      AND public.transcript_core_path_workspace(o.name)=a.workspace_id
  ) THEN
    RAISE EXCEPTION 'Exact private recording object version and Transcript Core asset required'
      USING ERRCODE='23514';
  END IF;
  RETURN NEW;
END
$recording_guard$;
REVOKE ALL ON FUNCTION atlas.guard_teaching_recording_binding_v1()
  FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER teaching_recording_binding_immutable
  BEFORE INSERT OR UPDATE OR DELETE ON atlas.teaching_class_recording_bindings_v1
  FOR EACH ROW EXECUTE FUNCTION atlas.guard_teaching_recording_binding_v1();

CREATE TABLE atlas.teaching_class_recording_stream_receipts_v1 (
  stream_receipt_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  stream_token uuid NOT NULL UNIQUE DEFAULT gen_random_uuid(),
  recording_binding_id uuid NOT NULL
    REFERENCES atlas.teaching_class_recording_bindings_v1(recording_binding_id) ON DELETE RESTRICT,
  learner_person_id uuid NOT NULL REFERENCES reality.entities(id) ON DELETE RESTRICT,
  teacher_offer_id uuid NOT NULL,
  learner_offer_id uuid NOT NULL,
  request_id uuid NOT NULL UNIQUE,
  issued_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  expires_at timestamptz NOT NULL,
  CHECK (expires_at>issued_at AND expires_at<=issued_at+interval '5 minutes')
);
ALTER TABLE atlas.teaching_class_recording_stream_receipts_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON atlas.teaching_class_recording_stream_receipts_v1
  FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION atlas.reject_teaching_recording_receipt_mutation_v1()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $receipt_guard$
BEGIN
  RAISE EXCEPTION 'Teaching stream receipts are append-only' USING ERRCODE='55000';
END
$receipt_guard$;
REVOKE ALL ON FUNCTION atlas.reject_teaching_recording_receipt_mutation_v1()
  FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER teaching_recording_stream_receipts_immutable
  BEFORE UPDATE OR DELETE ON atlas.teaching_class_recording_stream_receipts_v1
  FOR EACH ROW EXECUTE FUNCTION atlas.reject_teaching_recording_receipt_mutation_v1();

CREATE FUNCTION public.shared_teaching_class_recording_bind_self_api_v1(
 p_schedule_binding uuid,p_teacher_offer uuid,p_asset uuid,
 p_storage_object uuid,p_storage_version text,p_artifact_sha256 text,
 p_byte_size bigint,p_mime_type text,p_request uuid
) RETURNS jsonb
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog AS $bind_recording$
DECLARE
  schedule atlas.teaching_offering_class_occurrence_bindings%ROWTYPE;
  offering atlas.teaching_course_offerings%ROWTYPE;
  actor uuid;
  teacher uuid;
  prior atlas.teaching_class_recording_bindings_v1%ROWTYPE;
  binding atlas.teaching_class_recording_bindings_v1%ROWTYPE;
BEGIN
  IF p_schedule_binding IS NULL OR p_teacher_offer IS NULL OR p_asset IS NULL
     OR p_storage_object IS NULL OR p_storage_version IS NULL
     OR p_artifact_sha256 IS NULL OR p_artifact_sha256 !~ '^[0-9a-f]{64}
 p_schedule_binding uuid,p_teacher_offer uuid,p_learner_offer uuid,p_request uuid
) RETURNS jsonb
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog AS $issue_stream$
DECLARE
  binding atlas.teaching_class_recording_bindings_v1%ROWTYPE;
  schedule atlas.teaching_offering_class_occurrence_bindings%ROWTYPE;
  scope record;
  actor uuid;
  prior atlas.teaching_class_recording_stream_receipts_v1%ROWTYPE;
  receipt atlas.teaching_class_recording_stream_receipts_v1%ROWTYPE;
BEGIN
  IF p_schedule_binding IS NULL OR p_teacher_offer IS NULL OR
     p_learner_offer IS NULL OR p_request IS NULL THEN
    RAISE EXCEPTION 'Exact scheduled Class and current learner request required' USING ERRCODE='22023';
  END IF;
  SELECT * INTO STRICT schedule FROM atlas.teaching_offering_class_occurrence_bindings
    WHERE binding_id=p_schedule_binding;
  SELECT * INTO STRICT scope FROM atlas.require_titus_offering_admitted_participation_v1(
    schedule.offering_id,p_teacher_offer,p_learner_offer);
  actor:=atlas.current_person_for_private_course_v1();
  IF actor IS DISTINCT FROM scope.learner_person_id THEN
    RAISE EXCEPTION 'Exact admitted Offering learner required' USING ERRCODE='42501';
  END IF;
  SELECT * INTO STRICT binding FROM atlas.teaching_class_recording_bindings_v1
    WHERE schedule_binding_id=schedule.binding_id;
  IF NOT EXISTS (SELECT 1 FROM ledger.occurrence_calendar_bindings cb
    WHERE cb.ledger_id=schedule.ledger_id AND cb.occurrence_id=schedule.occurrence_id
      AND cb.binding_state='active') THEN
    RAISE EXCEPTION 'Current active scheduled occurrence required' USING ERRCODE='42501';
  END IF;
  IF (schedule.course_id,schedule.course_version_id)
     IS DISTINCT FROM (scope.course_id,scope.course_version_id) THEN
    RAISE EXCEPTION 'Recording is outside the exact sealed Course edition' USING ERRCODE='42501';
  END IF;
  IF NOT EXISTS (
    SELECT 1
    FROM atlas.teaching_course_private_study_invitations i
    JOIN atlas.teaching_course_private_study_unit_decisions d
      ON d.invitation_id=i.invitation_id AND d.unit_id=schedule.unit_id
     AND d.course_version_id=schedule.course_version_id
     AND d.snapshot_id=schedule.snapshot_id AND d.decision='allow'
    CROSS JOIN LATERAL jsonb_array_elements(
      (SELECT s.curriculum_payload->'units'
       FROM atlas.teaching_course_version_curriculum_snapshots s
       WHERE s.snapshot_id=schedule.snapshot_id)
    ) u
    WHERE i.institution_learner_offer_id=p_learner_offer
      AND i.course_id=scope.course_id AND i.learner_person_entity_id=actor
      AND u->>'unitId'=schedule.unit_id::text
      AND u->>'revisionId'=schedule.unit_revision_id::text
  ) THEN
    RAISE EXCEPTION 'Exact current issued sealed Class revision required' USING ERRCODE='42501';
  END IF;

  SELECT * INTO prior FROM atlas.teaching_class_recording_stream_receipts_v1
    WHERE learner_person_id=actor AND request_id=p_request;
  IF FOUND THEN
    IF (prior.recording_binding_id,prior.teacher_offer_id,prior.learner_offer_id)
       IS DISTINCT FROM (binding.recording_binding_id,p_teacher_offer,p_learner_offer) THEN
      RAISE EXCEPTION 'Stream request changed on replay' USING ERRCODE='23505';
    END IF;
    IF prior.expires_at<=clock_timestamp() THEN
      RAISE EXCEPTION 'Stream receipt expired; use a new request' USING ERRCODE='42501';
    END IF;
    RETURN jsonb_build_object('streamToken',prior.stream_token,'expiresAt',prior.expires_at,
      'maxChunkBytes',8388608,'permanentUrl',NULL);
  END IF;

  INSERT INTO atlas.teaching_class_recording_stream_receipts_v1(
    recording_binding_id,learner_person_id,teacher_offer_id,learner_offer_id,request_id,expires_at
  ) VALUES(binding.recording_binding_id,actor,p_teacher_offer,p_learner_offer,p_request,
    clock_timestamp()+interval '5 minutes')
  RETURNING * INTO receipt;
  RETURN jsonb_build_object('streamToken',receipt.stream_token,'expiresAt',receipt.expires_at,
    'maxChunkBytes',8388608,'permanentUrl',NULL);
END
$issue_stream$;
REVOKE ALL ON FUNCTION public.shared_teaching_class_recording_stream_issue_self_api_v1(uuid,uuid,uuid,uuid)
  FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.shared_teaching_class_recording_stream_issue_self_api_v1(uuid,uuid,uuid,uuid)
  TO authenticated;

-- Server-only metadata lookup. Titus must first validate the Supabase session
-- and resolve its canonical Person, then call this function with that Person.
-- The route re-runs current entitlement for every bounded byte range.
CREATE FUNCTION public.shared_teaching_class_recording_stream_source_server_v1(
 p_stream_token uuid,p_learner_person uuid
) RETURNS jsonb
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog AS $stream_source$
DECLARE
  receipt atlas.teaching_class_recording_stream_receipts_v1%ROWTYPE;
  binding atlas.teaching_class_recording_bindings_v1%ROWTYPE;
  schedule atlas.teaching_offering_class_occurrence_bindings%ROWTYPE;
  scope record;
  source jsonb;
BEGIN
  SELECT * INTO STRICT receipt FROM atlas.teaching_class_recording_stream_receipts_v1
    WHERE stream_token=p_stream_token AND learner_person_id=p_learner_person
      AND expires_at>clock_timestamp();
  SELECT * INTO STRICT binding FROM atlas.teaching_class_recording_bindings_v1
    WHERE recording_binding_id=receipt.recording_binding_id;
  SELECT * INTO STRICT schedule FROM atlas.teaching_offering_class_occurrence_bindings
    WHERE binding_id=binding.schedule_binding_id;
  IF NOT EXISTS (SELECT 1 FROM ledger.occurrence_calendar_bindings cb
    WHERE cb.ledger_id=schedule.ledger_id AND cb.occurrence_id=schedule.occurrence_id
      AND cb.binding_state='active') THEN
    RAISE EXCEPTION 'Current active scheduled occurrence required' USING ERRCODE='42501';
  END IF;
  SELECT * INTO STRICT scope FROM atlas.require_titus_offering_admitted_participation_v1(
    schedule.offering_id,receipt.teacher_offer_id,receipt.learner_offer_id);
  IF scope.learner_person_id IS DISTINCT FROM receipt.learner_person_id OR NOT EXISTS (
    SELECT 1
    FROM atlas.teaching_course_private_study_invitations i
    JOIN atlas.teaching_course_private_study_unit_decisions d
      ON d.invitation_id=i.invitation_id AND d.unit_id=schedule.unit_id
     AND d.course_version_id=schedule.course_version_id
     AND d.snapshot_id=schedule.snapshot_id AND d.decision='allow'
    WHERE i.institution_learner_offer_id=receipt.learner_offer_id
      AND i.learner_person_entity_id=receipt.learner_person_id
  ) THEN
    RAISE EXCEPTION 'Current issued Class entitlement required' USING ERRCODE='42501';
  END IF;
  SELECT jsonb_build_object(
    'storageObjectId',binding.storage_object_id,
    'storageObjectVersion',binding.storage_object_version,
    'storageBucket',a.storage_bucket,
    'storagePath',a.storage_path,
    'mimeType',binding.mime_type,
    'byteSize',binding.byte_size,
    'maxChunkBytes',8388608,
    'expiresAt',receipt.expires_at
  ) INTO source
  FROM transcript_core.assets a
  JOIN storage.objects o ON o.id=binding.storage_object_id
    AND o.version=binding.storage_object_version
    AND o.bucket_id=a.storage_bucket AND o.name=a.storage_path
  JOIN storage.buckets b ON b.id=o.bucket_id AND b.public IS FALSE
  WHERE a.id=binding.asset_id
    AND a.content_hash=binding.artifact_sha256
    AND a.byte_size=binding.byte_size
    AND a.mime_type=binding.mime_type
    AND o.archived_at IS NULL AND coalesce(o.is_delete_marker,false)=false
    AND o.metadata->>'size'=binding.byte_size::text
    AND o.metadata->>'mimetype'=binding.mime_type;
  IF source IS NULL THEN
    RAISE EXCEPTION 'Private recording object is unavailable or changed' USING ERRCODE='42501';
  END IF;
  RETURN source;
END
$stream_source$;
REVOKE ALL ON FUNCTION public.shared_teaching_class_recording_stream_source_server_v1(uuid,uuid)
  FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.shared_teaching_class_recording_stream_source_server_v1(uuid,uuid)
  TO service_role;

COMMIT;

     OR p_byte_size IS NULL OR p_mime_type IS NULL OR p_request IS NULL THEN
    RAISE EXCEPTION 'Exact recording and schedule source evidence required' USING ERRCODE='22023';
  END IF;
  SELECT * INTO STRICT schedule FROM atlas.teaching_offering_class_occurrence_bindings
    WHERE binding_id=p_schedule_binding;
  SELECT * INTO STRICT offering FROM atlas.teaching_course_offerings
    WHERE id=schedule.offering_id AND state='open'
      AND institution_delivery_right_id IS NOT NULL FOR SHARE;
  PERFORM atlas.require_titus_delivery_ledger_self_v1(offering.ledger_id);
  PERFORM atlas.require_current_titus_delivery_right_v1(offering.institution_delivery_right_id);
  actor:=atlas.current_person_for_private_course_v1();
  teacher:=atlas.current_titus_offering_teacher_v1(schedule.offering_id,p_teacher_offer);
  IF actor IS DISTINCT FROM teacher THEN
    RAISE EXCEPTION 'Current appointed Offering teacher required' USING ERRCODE='42501';
  END IF;
  PERFORM 1 FROM transcript_core.assets a
    JOIN storage.objects o ON o.id=p_storage_object
      AND o.version=p_storage_version
      AND o.bucket_id=a.storage_bucket AND o.name=a.storage_path
    JOIN storage.buckets b ON b.id=o.bucket_id AND b.public IS FALSE
    WHERE a.id=p_asset AND a.content_hash=p_artifact_sha256
      AND a.byte_size=p_byte_size AND a.mime_type=p_mime_type
      AND p_mime_type IN ('video/mp4','video/webm','audio/mpeg','audio/mp4')
      AND p_byte_size BETWEEN 1 AND 524288000
      AND o.archived_at IS NULL AND coalesce(o.is_delete_marker,false)=false
      AND o.metadata->>'size'=p_byte_size::text AND o.metadata->>'mimetype'=p_mime_type
      AND public.transcript_core_path_workspace(o.name)=a.workspace_id
    FOR SHARE OF a,o,b;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Exact existing private Transcript Core recording required' USING ERRCODE='23514';
  END IF;

  SELECT * INTO prior FROM atlas.teaching_class_recording_bindings_v1
    WHERE schedule_binding_id=p_schedule_binding OR request_id=p_request;
  IF FOUND THEN
    IF (prior.schedule_binding_id,prior.asset_id,prior.storage_object_id,
        prior.storage_object_version,prior.artifact_sha256,prior.byte_size,
        prior.mime_type,prior.bound_by_person_id,prior.request_id)
       IS DISTINCT FROM (p_schedule_binding,p_asset,p_storage_object,
        p_storage_version,p_artifact_sha256,p_byte_size,p_mime_type,actor,p_request) THEN
      RAISE EXCEPTION 'Recording bind request conflicts with prior custody' USING ERRCODE='23505';
    END IF;
    RETURN jsonb_build_object('recordingBindingId',prior.recording_binding_id,
      'scheduleBindingId',prior.schedule_binding_id,'alreadyExists',true);
  END IF;
  INSERT INTO atlas.teaching_class_recording_bindings_v1(
    schedule_binding_id,asset_id,storage_object_id,storage_object_version,
    artifact_sha256,byte_size,mime_type,bound_by_person_id,request_id
  ) VALUES (p_schedule_binding,p_asset,p_storage_object,p_storage_version,
    p_artifact_sha256,p_byte_size,p_mime_type,actor,p_request)
  RETURNING * INTO binding;
  RETURN jsonb_build_object('recordingBindingId',binding.recording_binding_id,
    'scheduleBindingId',binding.schedule_binding_id,'alreadyExists',false);
END
$bind_recording$;
REVOKE ALL ON FUNCTION public.shared_teaching_class_recording_bind_self_api_v1(uuid,uuid,uuid,uuid,text,text,bigint,text,uuid)
  FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.shared_teaching_class_recording_bind_self_api_v1(uuid,uuid,uuid,uuid,text,text,bigint,text,uuid)
  TO authenticated;

CREATE FUNCTION public.shared_teaching_class_recording_stream_issue_self_api_v1(
 p_schedule_binding uuid,p_teacher_offer uuid,p_learner_offer uuid,p_request uuid
) RETURNS jsonb
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog AS $issue_stream$
DECLARE
  binding atlas.teaching_class_recording_bindings_v1%ROWTYPE;
  schedule atlas.teaching_offering_class_occurrence_bindings%ROWTYPE;
  scope record;
  actor uuid;
  prior atlas.teaching_class_recording_stream_receipts_v1%ROWTYPE;
  receipt atlas.teaching_class_recording_stream_receipts_v1%ROWTYPE;
BEGIN
  IF p_schedule_binding IS NULL OR p_teacher_offer IS NULL OR
     p_learner_offer IS NULL OR p_request IS NULL THEN
    RAISE EXCEPTION 'Exact scheduled Class and current learner request required' USING ERRCODE='22023';
  END IF;
  SELECT * INTO STRICT schedule FROM atlas.teaching_offering_class_occurrence_bindings
    WHERE binding_id=p_schedule_binding;
  SELECT * INTO STRICT scope FROM atlas.require_titus_offering_admitted_participation_v1(
    schedule.offering_id,p_teacher_offer,p_learner_offer);
  actor:=atlas.current_person_for_private_course_v1();
  IF actor IS DISTINCT FROM scope.learner_person_id THEN
    RAISE EXCEPTION 'Exact admitted Offering learner required' USING ERRCODE='42501';
  END IF;
  SELECT * INTO STRICT binding FROM atlas.teaching_class_recording_bindings_v1
    WHERE schedule_binding_id=schedule.binding_id;
  IF (schedule.course_id,schedule.course_version_id)
     IS DISTINCT FROM (scope.course_id,scope.course_version_id) THEN
    RAISE EXCEPTION 'Recording is outside the exact sealed Course edition' USING ERRCODE='42501';
  END IF;
  IF NOT EXISTS (
    SELECT 1
    FROM atlas.teaching_course_private_study_invitations i
    JOIN atlas.teaching_course_private_study_unit_decisions d
      ON d.invitation_id=i.invitation_id AND d.unit_id=schedule.unit_id
     AND d.course_version_id=schedule.course_version_id
     AND d.snapshot_id=schedule.snapshot_id AND d.decision='allow'
    CROSS JOIN LATERAL jsonb_array_elements(
      (SELECT s.curriculum_payload->'units'
       FROM atlas.teaching_course_version_curriculum_snapshots s
       WHERE s.snapshot_id=schedule.snapshot_id)
    ) u
    WHERE i.institution_learner_offer_id=p_learner_offer
      AND i.course_id=scope.course_id AND i.learner_person_entity_id=actor
      AND u->>'unitId'=schedule.unit_id::text
      AND u->>'revisionId'=schedule.unit_revision_id::text
  ) THEN
    RAISE EXCEPTION 'Exact current issued sealed Class revision required' USING ERRCODE='42501';
  END IF;

  SELECT * INTO prior FROM atlas.teaching_class_recording_stream_receipts_v1
    WHERE learner_person_id=actor AND request_id=p_request;
  IF FOUND THEN
    IF (prior.recording_binding_id,prior.teacher_offer_id,prior.learner_offer_id)
       IS DISTINCT FROM (binding.recording_binding_id,p_teacher_offer,p_learner_offer) THEN
      RAISE EXCEPTION 'Stream request changed on replay' USING ERRCODE='23505';
    END IF;
    IF prior.expires_at<=clock_timestamp() THEN
      RAISE EXCEPTION 'Stream receipt expired; use a new request' USING ERRCODE='42501';
    END IF;
    RETURN jsonb_build_object('streamToken',prior.stream_token,'expiresAt',prior.expires_at,
      'maxChunkBytes',8388608,'permanentUrl',NULL);
  END IF;

  INSERT INTO atlas.teaching_class_recording_stream_receipts_v1(
    recording_binding_id,learner_person_id,teacher_offer_id,learner_offer_id,request_id,expires_at
  ) VALUES(binding.recording_binding_id,actor,p_teacher_offer,p_learner_offer,p_request,
    clock_timestamp()+interval '5 minutes')
  RETURNING * INTO receipt;
  RETURN jsonb_build_object('streamToken',receipt.stream_token,'expiresAt',receipt.expires_at,
    'maxChunkBytes',8388608,'permanentUrl',NULL);
END
$issue_stream$;
REVOKE ALL ON FUNCTION public.shared_teaching_class_recording_stream_issue_self_api_v1(uuid,uuid,uuid,uuid)
  FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.shared_teaching_class_recording_stream_issue_self_api_v1(uuid,uuid,uuid,uuid)
  TO authenticated;

-- Server-only metadata lookup. Titus must first validate the Supabase session
-- and resolve its canonical Person, then call this function with that Person.
-- The route re-runs current entitlement for every bounded byte range.
CREATE FUNCTION public.shared_teaching_class_recording_stream_source_server_v1(
 p_stream_token uuid,p_learner_person uuid
) RETURNS jsonb
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog AS $stream_source$
DECLARE
  receipt atlas.teaching_class_recording_stream_receipts_v1%ROWTYPE;
  binding atlas.teaching_class_recording_bindings_v1%ROWTYPE;
  schedule atlas.teaching_offering_class_occurrence_bindings%ROWTYPE;
  scope record;
BEGIN
  SELECT * INTO STRICT receipt FROM atlas.teaching_class_recording_stream_receipts_v1
    WHERE stream_token=p_stream_token AND learner_person_id=p_learner_person
      AND expires_at>clock_timestamp();
  SELECT * INTO STRICT binding FROM atlas.teaching_class_recording_bindings_v1
    WHERE recording_binding_id=receipt.recording_binding_id;
  SELECT * INTO STRICT schedule FROM atlas.teaching_offering_class_occurrence_bindings
    WHERE binding_id=binding.schedule_binding_id;
  SELECT * INTO STRICT scope FROM atlas.require_titus_offering_admitted_participation_v1(
    schedule.offering_id,receipt.teacher_offer_id,receipt.learner_offer_id);
  IF scope.learner_person_id IS DISTINCT FROM receipt.learner_person_id OR NOT EXISTS (
    SELECT 1
    FROM atlas.teaching_course_private_study_invitations i
    JOIN atlas.teaching_course_private_study_unit_decisions d
      ON d.invitation_id=i.invitation_id AND d.unit_id=schedule.unit_id
     AND d.course_version_id=schedule.course_version_id
     AND d.snapshot_id=schedule.snapshot_id AND d.decision='allow'
    WHERE i.institution_learner_offer_id=receipt.learner_offer_id
      AND i.learner_person_entity_id=receipt.learner_person_id
  ) THEN
    RAISE EXCEPTION 'Current issued Class entitlement required' USING ERRCODE='42501';
  END IF;
  RETURN jsonb_build_object(
    'storageObjectId',binding.storage_object_id,
    'storageObjectVersion',binding.storage_object_version,
    'storageBucket',a.storage_bucket,
    'storagePath',a.storage_path,
    'mimeType',binding.mime_type,
    'byteSize',binding.byte_size,
    'maxChunkBytes',8388608,
    'expiresAt',receipt.expires_at
  )
  FROM transcript_core.assets a
  JOIN storage.objects o ON o.id=binding.storage_object_id
    AND o.version=binding.storage_object_version
    AND o.bucket_id=a.storage_bucket AND o.name=a.storage_path
  JOIN storage.buckets b ON b.id=o.bucket_id AND b.public IS FALSE
  WHERE a.id=binding.asset_id
    AND a.content_hash=binding.artifact_sha256
    AND a.byte_size=binding.byte_size
    AND a.mime_type=binding.mime_type
    AND o.archived_at IS NULL AND coalesce(o.is_delete_marker,false)=false
    AND o.metadata->>'size'=binding.byte_size::text
    AND o.metadata->>'mimetype'=binding.mime_type;
END
$stream_source$;
REVOKE ALL ON FUNCTION public.shared_teaching_class_recording_stream_source_server_v1(uuid,uuid)
  FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.shared_teaching_class_recording_stream_source_server_v1(uuid,uuid)
  TO service_role;

COMMIT;
