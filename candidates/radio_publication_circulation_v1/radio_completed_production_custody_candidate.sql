-- HELD completed external-production custody increment. Install after the
-- private completed intake component, only in a disposable canonical runtime
-- until signed behavioral verification and release admission are complete.
-- The trusted callback attests independently streamed bytes; SQL confirms
-- current signed authority, exact object version and immutable asset binding.
-- Neither this source nor a verified file grants publication or circulation.

DO $preflight$
BEGIN
 IF to_regclass('titus.radio_completed_production_intakes_v1') IS NULL
 OR to_regclass('titus.radio_completed_production_intake_slots_v1') IS NULL
 OR to_regclass('transcript_core.assets') IS NULL
 OR to_regnamespace('transcript_core_callback_v1') IS NULL
 OR to_regrole('transcript_core_private_callback_runtime_v1') IS NULL
 OR to_regrole('transcript_core_private_callback_executor_v1') IS NULL
 THEN RAISE EXCEPTION 'completed production custody prerequisites missing' USING ERRCODE='42501'; END IF;
END $preflight$;

CREATE TABLE titus.radio_completed_intake_asset_receipts_v1 (
 slot_id uuid PRIMARY KEY REFERENCES titus.radio_completed_production_intake_slots_v1(slot_id) ON DELETE RESTRICT,
 asset_id uuid NOT NULL UNIQUE REFERENCES transcript_core.assets(id) ON DELETE RESTRICT,
 object_id uuid NOT NULL,
 object_version text NOT NULL CHECK(length(object_version) BETWEEN 1 AND 200),
 sha256 text NOT NULL CHECK(sha256~'^[a-f0-9]{64}$'),
 byte_size bigint NOT NULL CHECK(byte_size BETWEEN 1 AND 536870912),
 verified_by_person_id uuid NOT NULL REFERENCES reality.entities(id) ON DELETE RESTRICT,
 verified_session_id uuid NOT NULL,
 authority_relation_id uuid NOT NULL REFERENCES reality.responsibility_relations(id) ON DELETE RESTRICT,
 verified_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
ALTER TABLE titus.radio_completed_intake_asset_receipts_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON titus.radio_completed_intake_asset_receipts_v1 FROM PUBLIC,anon,authenticated,service_role,
 transcript_core_private_callback_runtime_v1,transcript_core_private_callback_executor_v1;
CREATE TRIGGER completed_intake_asset_receipt_immutable_v1 BEFORE UPDATE OR DELETE
 ON titus.radio_completed_intake_asset_receipts_v1 FOR EACH ROW
 EXECUTE FUNCTION titus.reject_radio_publication_mutation_v1();

-- Canonical signed session check, also used for the held intake RPCs. A
-- trusted host verifies the actual bearer with GoTrue before setting claims.
CREATE FUNCTION titus.require_completed_intake_session_v1()
RETURNS uuid LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path TO pg_catalog AS $session$
DECLARE v_uid uuid; v_sid uuid; v_claims jsonb;
BEGIN
 v_uid:=auth.uid(); v_claims:=auth.jwt();
 IF v_uid IS NULL OR v_claims->>'role' IS DISTINCT FROM 'authenticated'
 OR coalesce(v_claims->>'is_anonymous','true')<>'false'
 OR coalesce(v_claims->>'session_id','')!~'^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$'
 OR coalesce(v_claims->>'exp','')!~'^[0-9]{1,12}$'
 THEN RAISE EXCEPTION 'current completed-production session required' USING ERRCODE='42501'; END IF;
 v_sid:=(v_claims->>'session_id')::uuid;
 IF (v_claims->>'exp')::bigint<=extract(epoch FROM clock_timestamp())
 THEN RAISE EXCEPTION 'current completed-production session required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM auth.users u JOIN auth.sessions s ON s.user_id=u.id
 WHERE u.id=v_uid AND s.id=v_sid AND u.deleted_at IS NULL
  AND u.email_confirmed_at IS NOT NULL
  AND (u.banned_until IS NULL OR u.banned_until<=clock_timestamp())
  AND (s.not_after IS NULL OR s.not_after>clock_timestamp()) FOR SHARE OF u,s;
 IF NOT FOUND THEN RAISE EXCEPTION 'current completed-production session required' USING ERRCODE='42501'; END IF;
 RETURN v_sid;
END $session$;

CREATE FUNCTION titus.require_completed_intake_object_v1(p_intake_id uuid,p_slot_id uuid)
RETURNS storage.objects LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path TO pg_catalog AS $object$
DECLARE v_slot titus.radio_completed_production_intake_slots_v1%ROWTYPE;
 v_obj storage.objects%ROWTYPE;
BEGIN
 SELECT * INTO v_slot FROM titus.radio_completed_production_intake_slots_v1 s
 WHERE s.intake_id=p_intake_id AND s.slot_id=p_slot_id FOR SHARE;
 IF v_slot.slot_id IS NULL THEN RAISE EXCEPTION 'exact private intake slot unavailable' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM storage.buckets b WHERE b.id='transcript-core-completed-productions' AND b.public IS FALSE FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'private intake bucket unavailable' USING ERRCODE='42501'; END IF;
 SELECT * INTO v_obj FROM storage.objects o WHERE o.bucket_id='transcript-core-completed-productions'
  AND o.name=v_slot.storage_path AND o.archived_at IS NULL AND coalesce(o.is_delete_marker,false)=false
  AND o.metadata->>'size'=v_slot.byte_size::text AND o.metadata->>'mimetype'=v_slot.mime_type
  AND length(o.version) BETWEEN 1 AND 200 AND o.version!~'[[:cntrl:]]' FOR SHARE;
 IF NOT FOUND OR (SELECT count(*) FROM storage.objects o
   WHERE o.bucket_id='transcript-core-completed-productions' AND o.name=v_slot.storage_path
    AND o.archived_at IS NULL AND coalesce(o.is_delete_marker,false)=false)<>1
 THEN RAISE EXCEPTION 'current completed intake object is missing, ambiguous or does not match the manifest' USING ERRCODE='23514'; END IF;
 RETURN v_obj;
END $object$;

CREATE FUNCTION public.titus_radio_completed_intake_verification_snapshot_self_api_v1(
 p_intake_id uuid,p_slot_id uuid
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $snapshot$
DECLARE v_intake titus.radio_completed_production_intakes_v1%ROWTYPE;
 v_slot titus.radio_completed_production_intake_slots_v1%ROWTYPE; v_obj storage.objects%ROWTYPE;
BEGIN
 PERFORM titus.require_completed_intake_session_v1();
 v_intake:=titus.radio_completed_intake_current_self_v1(p_intake_id);
 SELECT * INTO v_slot FROM titus.radio_completed_production_intake_slots_v1 s
 WHERE s.intake_id=p_intake_id AND s.slot_id=p_slot_id FOR SHARE;
 IF v_slot.slot_id IS NULL THEN RAISE EXCEPTION 'private intake slot unavailable' USING ERRCODE='42501'; END IF;
 v_obj:=titus.require_completed_intake_object_v1(p_intake_id,p_slot_id);
 RETURN jsonb_build_object('contractVersion','titus_completed_intake_verification_snapshot_v1',
  'intakeId',p_intake_id,'slotId',p_slot_id,'personId',v_intake.actor_id,
  'workspaceId',v_intake.workspace_id,'bucket',v_obj.bucket_id,'path',v_obj.name,
  'objectId',v_obj.id,'objectVersion',v_obj.version,'sha256',v_slot.expected_sha256,
  'byteSize',v_slot.byte_size,'mimeType',v_slot.mime_type,'publicationApproved',false);
END $snapshot$;

CREATE FUNCTION transcript_core_callback_v1.private_verify_completed_intake_asset_v1(
 p_intake_id uuid,p_slot_id uuid,p_object_id uuid,p_object_version text,p_readback_sha256 text,p_byte_size bigint
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $verify$
DECLARE v_sid uuid; v_intake titus.radio_completed_production_intakes_v1%ROWTYPE;
 v_slot titus.radio_completed_production_intake_slots_v1%ROWTYPE; v_obj storage.objects%ROWTYPE;
 v_standing jsonb; v_asset transcript_core.assets%ROWTYPE;
 v_receipt titus.radio_completed_intake_asset_receipts_v1%ROWTYPE;
BEGIN
 IF session_user<>'transcript_core_private_callback_runtime_v1'
 THEN RAISE EXCEPTION 'dedicated private callback runtime required' USING ERRCODE='42501'; END IF;
 IF p_intake_id IS NULL OR p_slot_id IS NULL OR p_object_id IS NULL OR p_object_version IS NULL
 OR length(p_object_version) NOT BETWEEN 1 AND 200 OR p_object_version~'[[:cntrl:]]'
 OR p_readback_sha256 IS NULL OR p_readback_sha256!~'^[0-9a-f]{64}$'
 OR p_byte_size IS NULL OR p_byte_size NOT BETWEEN 1 AND 536870912
 THEN RAISE EXCEPTION 'exact independent completed asset readback required' USING ERRCODE='22023'; END IF;
 v_sid:=titus.require_completed_intake_session_v1();
 v_intake:=titus.radio_completed_intake_current_self_v1(p_intake_id);
 v_standing:=titus.require_radio_completed_intake_self_v1(v_intake.ledger_id);
 IF (v_standing->>'responsibilityId')::uuid IS DISTINCT FROM v_intake.responsibility_id
 THEN RAISE EXCEPTION 'current intake authority changed' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM transcript_core.workspace_memberships m WHERE m.workspace_id=v_intake.workspace_id
  AND m.user_id=auth.uid() AND m.role IN ('owner','editor') FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'current source workspace editor required' USING ERRCODE='42501'; END IF;
 SELECT * INTO v_slot FROM titus.radio_completed_production_intake_slots_v1 s
 WHERE s.intake_id=p_intake_id AND s.slot_id=p_slot_id FOR UPDATE;
 IF v_slot.slot_id IS NULL THEN RAISE EXCEPTION 'private intake slot unavailable' USING ERRCODE='42501'; END IF;
 IF v_slot.expected_sha256 IS DISTINCT FROM p_readback_sha256 OR v_slot.byte_size IS DISTINCT FROM p_byte_size
 THEN RAISE EXCEPTION 'independent readback does not match original manifest' USING ERRCODE='23514'; END IF;
 v_obj:=titus.require_completed_intake_object_v1(p_intake_id,p_slot_id);
 IF v_obj.id IS DISTINCT FROM p_object_id OR v_obj.version IS DISTINCT FROM p_object_version
 THEN RAISE EXCEPTION 'private object version changed during verification' USING ERRCODE='23514'; END IF;

 -- Existing native asset registry. observed_original records the exact file
 -- received from the external producer, not truth of the creative work.
 INSERT INTO transcript_core.assets(workspace_id,provenance_class,storage_bucket,storage_path,content_hash,mime_type,byte_size)
 VALUES(v_intake.workspace_id,'observed_original',v_obj.bucket_id,v_obj.name,p_readback_sha256,v_slot.mime_type,p_byte_size)
 ON CONFLICT(workspace_id,storage_bucket,storage_path) DO NOTHING;
 SELECT * INTO STRICT v_asset FROM transcript_core.assets a WHERE a.workspace_id=v_intake.workspace_id
 AND a.storage_bucket=v_obj.bucket_id AND a.storage_path=v_obj.name FOR SHARE;
 IF v_asset.provenance_class::text IS DISTINCT FROM 'observed_original' OR v_asset.content_hash IS DISTINCT FROM p_readback_sha256
 OR v_asset.mime_type IS DISTINCT FROM v_slot.mime_type OR v_asset.byte_size IS DISTINCT FROM p_byte_size
 THEN RAISE EXCEPTION 'existing native asset conflicts with independently received original' USING ERRCODE='23505'; END IF;
 SELECT * INTO v_receipt FROM titus.radio_completed_intake_asset_receipts_v1 r WHERE r.slot_id=p_slot_id;
 IF v_receipt.slot_id IS NULL THEN
  INSERT INTO titus.radio_completed_intake_asset_receipts_v1(slot_id,asset_id,object_id,object_version,
   sha256,byte_size,verified_by_person_id,verified_session_id,authority_relation_id)
  VALUES(p_slot_id,v_asset.id,p_object_id,p_object_version,p_readback_sha256,p_byte_size,
   v_intake.actor_id,v_sid,v_intake.responsibility_id) RETURNING * INTO v_receipt;
 ELSIF (v_receipt.asset_id,v_receipt.object_id,v_receipt.object_version,v_receipt.sha256,v_receipt.byte_size,
        v_receipt.verified_by_person_id,v_receipt.authority_relation_id)
   IS DISTINCT FROM (v_asset.id,p_object_id,p_object_version,p_readback_sha256,p_byte_size,
        v_intake.actor_id,v_intake.responsibility_id)
 THEN RAISE EXCEPTION 'conflicting completed original verification replay' USING ERRCODE='23505'; END IF;
 RETURN jsonb_build_object('contractVersion','titus_completed_intake_asset_receipt_v1',
  'intakeId',p_intake_id,'slotId',p_slot_id,'assetId',v_receipt.asset_id,
  'sha256',v_receipt.sha256,'byteSize',v_receipt.byte_size,'publicationApproved',false);
END $verify$;

-- Only return current verified asset bindings. An earlier receipt cannot
-- conceal a missing/replaced carrier or conflicting native asset identity.
CREATE FUNCTION public.titus_radio_completed_intake_verified_self_api_v1(p_intake_id uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $status$
DECLARE v_intake titus.radio_completed_production_intakes_v1%ROWTYPE; v_slots jsonb; v_count integer; v_total integer;
BEGIN
 PERFORM titus.require_completed_intake_session_v1();
 v_intake:=titus.radio_completed_intake_current_self_v1(p_intake_id);
 SELECT count(*) INTO v_total FROM titus.radio_completed_production_intake_slots_v1 s WHERE s.intake_id=p_intake_id;
 SELECT count(*),coalesce(jsonb_agg(jsonb_build_object('slotId',s.slot_id,'assetId',a.id,
  'sha256',r.sha256,'byteSize',r.byte_size) ORDER BY s.asset_role,s.ordinal),'[]'::jsonb)
 INTO v_count,v_slots
 FROM titus.radio_completed_production_intake_slots_v1 s
 JOIN titus.radio_completed_intake_asset_receipts_v1 r ON r.slot_id=s.slot_id
 JOIN transcript_core.assets a ON a.id=r.asset_id AND a.workspace_id=v_intake.workspace_id
  AND a.provenance_class='observed_original' AND a.storage_bucket='transcript-core-completed-productions'
  AND a.storage_path=s.storage_path AND a.content_hash=s.expected_sha256
  AND a.byte_size=s.byte_size AND a.mime_type=s.mime_type
 JOIN storage.objects o ON o.id=r.object_id AND o.version=r.object_version
  AND o.bucket_id=a.storage_bucket AND o.name=a.storage_path AND o.archived_at IS NULL
  AND coalesce(o.is_delete_marker,false)=false AND o.metadata->>'size'=s.byte_size::text
  AND o.metadata->>'mimetype'=s.mime_type
 JOIN storage.buckets b ON b.id=o.bucket_id AND b.public IS FALSE
 WHERE s.intake_id=p_intake_id AND r.sha256=s.expected_sha256 AND r.byte_size=s.byte_size
 AND (SELECT count(*) FROM storage.objects x WHERE x.bucket_id=o.bucket_id AND x.name=o.name
   AND x.archived_at IS NULL AND coalesce(x.is_delete_marker,false)=false)=1;
 RETURN jsonb_build_object('contractVersion','titus_completed_intake_verification_status_v1',
  'intakeId',p_intake_id,'personId',v_intake.actor_id,'verifiedSlots',v_slots,
  'allFilesVerified',v_total>0 AND v_count=v_total,'publicationApproved',false);
END $status$;

REVOKE ALL ON FUNCTION titus.require_completed_intake_session_v1(),
 titus.require_completed_intake_object_v1(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role,
 transcript_core_private_callback_runtime_v1,transcript_core_private_callback_executor_v1;
REVOKE ALL ON FUNCTION public.titus_radio_completed_intake_verification_snapshot_self_api_v1(uuid,uuid),
 public.titus_radio_completed_intake_verified_self_api_v1(uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.titus_radio_completed_intake_verification_snapshot_self_api_v1(uuid,uuid),
 public.titus_radio_completed_intake_verified_self_api_v1(uuid) TO authenticated;
REVOKE ALL ON FUNCTION transcript_core_callback_v1.private_verify_completed_intake_asset_v1(uuid,uuid,uuid,text,text,bigint)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1,transcript_core_moonwell_job_runtime_v1,
 transcript_core_private_callback_executor_v1;
GRANT EXECUTE ON FUNCTION transcript_core_callback_v1.private_verify_completed_intake_asset_v1(uuid,uuid,uuid,text,text,bigint)
 TO transcript_core_private_callback_executor_v1;
