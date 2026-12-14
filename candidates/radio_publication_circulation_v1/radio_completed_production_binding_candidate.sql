-- Held verified external-production correspondence. Does not create a new
-- Work registry, fabricate a manuscript or admit distribution rights.
-- Install after completed intake and custody. Binding is an explicit
-- institution-authored assertion to an already established native WEM.
CREATE TABLE titus.radio_completed_production_bindings_v1 (
 binding_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 intake_id uuid NOT NULL UNIQUE REFERENCES titus.radio_completed_production_intakes_v1(intake_id) ON DELETE RESTRICT,
 ledger_id uuid NOT NULL REFERENCES ledger.ledgers(id) ON DELETE RESTRICT,
 producer_id uuid NOT NULL REFERENCES reality.entities(id) ON DELETE RESTRICT,
 work_id uuid NOT NULL REFERENCES wnph.historical_works(id) ON DELETE RESTRICT,
 expression_id uuid NOT NULL REFERENCES wnph.expressions(id) ON DELETE RESTRICT,
 manifestation_id uuid NOT NULL REFERENCES wnph.manifestations(id) ON DELETE RESTRICT,
 metadata_asset_id uuid NOT NULL REFERENCES transcript_core.assets(id) ON DELETE RESTRICT,
 primary_asset_id uuid NOT NULL REFERENCES transcript_core.assets(id) ON DELETE RESTRICT,
 package_sha256 text NOT NULL CHECK(package_sha256~'^[0-9a-f]{64}$'),
 bound_by_person_id uuid NOT NULL REFERENCES reality.entities(id) ON DELETE RESTRICT,
 responsibility_id uuid NOT NULL REFERENCES reality.responsibility_relations(id) ON DELETE RESTRICT,
 request_id uuid NOT NULL,
 bound_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 UNIQUE(bound_by_person_id,request_id),
 UNIQUE(ledger_id,package_sha256),
 UNIQUE(manifestation_id)
);
ALTER TABLE titus.radio_completed_production_bindings_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON titus.radio_completed_production_bindings_v1 FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER completed_production_binding_immutable_v1 BEFORE UPDATE OR DELETE
 ON titus.radio_completed_production_bindings_v1 FOR EACH ROW
 EXECUTE FUNCTION titus.reject_radio_publication_mutation_v1();

-- Private relational package projection, shared by future admission and
-- preview. Every member retains its original native asset and exact
-- object ID/version receipt. No access grant is derived from this view.
CREATE VIEW titus.radio_completed_current_assets_v1 AS
 SELECT s.intake_id,s.slot_id,s.asset_role,s.ordinal,s.original_filename,s.mime_type,
        s.byte_size,s.expected_sha256,r.asset_id,r.object_id,r.object_version,
        a.storage_bucket,a.storage_path
 FROM titus.radio_completed_production_intake_slots_v1 s
 JOIN titus.radio_completed_intake_asset_receipts_v1 r ON r.slot_id=s.slot_id
 JOIN titus.radio_completed_production_intakes_v1 i ON i.intake_id=s.intake_id
 JOIN transcript_core.assets a ON a.id=r.asset_id AND a.workspace_id=i.workspace_id
  AND a.provenance_class='observed_original'
  AND a.storage_bucket='transcript-core-completed-productions' AND a.storage_path=s.storage_path
  AND a.content_hash=s.expected_sha256 AND a.byte_size=s.byte_size AND a.mime_type=s.mime_type
 JOIN storage.objects o ON o.id=r.object_id AND o.version=r.object_version
  AND o.bucket_id=a.storage_bucket AND o.name=a.storage_path AND o.archived_at IS NULL
  AND coalesce(o.is_delete_marker,false)=false AND o.metadata->>'size'=s.byte_size::text
  AND o.metadata->>'mimetype'=s.mime_type
 JOIN storage.buckets b ON b.id=o.bucket_id AND b.public IS FALSE
 WHERE r.sha256=s.expected_sha256 AND r.byte_size=s.byte_size
  AND (SELECT count(*) FROM storage.objects x WHERE x.bucket_id=o.bucket_id AND x.name=o.name
   AND x.archived_at IS NULL AND coalesce(x.is_delete_marker,false)=false)=1;
REVOKE ALL ON titus.radio_completed_current_assets_v1 FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION titus.radio_completed_package_digest_v1(p_intake_id uuid)
RETURNS text LANGUAGE sql VOLATILE SET search_path TO pg_catalog AS $digest$
 SELECT CASE WHEN count(*)>0 AND count(*)=(SELECT count(*) FROM titus.radio_completed_production_intake_slots_v1 s
    WHERE s.intake_id=p_intake_id)
  THEN encode(sha256(convert_to(jsonb_agg(jsonb_build_object(
   'role',a.asset_role,'ordinal',a.ordinal,'name',a.original_filename,'mimeType',a.mime_type,
   'sha256',a.expected_sha256,'byteSize',a.byte_size) ORDER BY a.asset_role,a.ordinal)::text,'UTF8')),'hex')
  ELSE NULL END
 FROM titus.radio_completed_current_assets_v1 a WHERE a.intake_id=p_intake_id
$digest$;
REVOKE ALL ON FUNCTION titus.radio_completed_package_digest_v1(uuid) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION public.titus_radio_bind_completed_production_self_api_v1(
 p_intake_id uuid,p_work_id uuid,p_expression_id uuid,p_manifestation_id uuid,p_request_id uuid
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $bind$
DECLARE v_intake titus.radio_completed_production_intakes_v1%ROWTYPE;
 v_standing jsonb; v_digest text; v_meta uuid; v_primary uuid;
 v_prior titus.radio_completed_production_bindings_v1%ROWTYPE;
BEGIN
 IF p_intake_id IS NULL OR p_work_id IS NULL OR p_expression_id IS NULL OR p_manifestation_id IS NULL
 OR p_request_id IS NULL THEN RAISE EXCEPTION 'exact completed-production WEM correspondence required' USING ERRCODE='22023'; END IF;
 PERFORM titus.require_completed_intake_session_v1();
 v_intake:=titus.radio_completed_intake_current_self_v1(p_intake_id);
 v_standing:=titus.require_radio_completed_intake_self_v1(v_intake.ledger_id);
 IF (v_standing->>'responsibilityId')::uuid IS DISTINCT FROM v_intake.responsibility_id
 THEN RAISE EXCEPTION 'current source binding responsibility changed' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM transcript_core.workspace_memberships m WHERE m.workspace_id=v_intake.workspace_id
  AND m.user_id=auth.uid() AND m.role IN ('owner','editor') FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'current native workspace editor required' USING ERRCODE='42501'; END IF;
 -- Lock the exact intake, current objects and asset rows during binding.
 PERFORM 1 FROM titus.radio_completed_production_intakes_v1 WHERE intake_id=p_intake_id FOR UPDATE;
 PERFORM 1 FROM storage.objects o JOIN titus.radio_completed_current_assets_v1 a ON a.object_id=o.id
  WHERE a.intake_id=p_intake_id FOR SHARE OF o;
 PERFORM 1 FROM transcript_core.assets x JOIN titus.radio_completed_current_assets_v1 a ON a.asset_id=x.id
  WHERE a.intake_id=p_intake_id FOR SHARE OF x;
 v_digest:=titus.radio_completed_package_digest_v1(p_intake_id);
 IF v_digest IS NULL THEN RAISE EXCEPTION 'every original requires current verified custody' USING ERRCODE='23514'; END IF;
 SELECT a.asset_id INTO v_meta FROM titus.radio_completed_current_assets_v1 a
  WHERE a.intake_id=p_intake_id AND a.asset_role='publication_metadata';
 SELECT a.asset_id INTO v_primary FROM titus.radio_completed_current_assets_v1 a
  WHERE a.intake_id=p_intake_id AND a.asset_role='continuous_audio' AND a.ordinal=1;
 IF v_meta IS NULL OR v_primary IS NULL
 THEN RAISE EXCEPTION 'completed continuous-audio edition and metadata required' USING ERRCODE='22023'; END IF;

 -- The same native WEM correspondence predicate used by signed manuscript
 -- binding. Title agreement is required, but never treated as identity proof.
 -- The signed producer explicitly attests the correspondence by exact IDs.
 PERFORM 1 FROM wnph.historical_works w
 JOIN wnph.expressions e ON e.id=p_expression_id AND e.work_id=w.id
 JOIN wnph.expression_manifestations em ON em.expression_id=e.id AND em.manifestation_id=p_manifestation_id
 JOIN wnph.manifestations m ON m.id=p_manifestation_id AND m.status='established'
 WHERE w.id=p_work_id AND w.canonical_label=v_intake.title
 AND w.status='established' AND e.status='established' AND em.status='established'
 AND em.relationship_type='embodied_in'
 AND NOT EXISTS (
  SELECT 1 FROM wnph.expression_manifestations successor
  WHERE successor.supersedes_relationship_id=em.id
 )
 AND 1=(
  SELECT count(*) FROM wnph.expression_manifestations current_em
  WHERE current_em.expression_id=e.id AND current_em.manifestation_id=m.id
   AND NOT EXISTS (
    SELECT 1 FROM wnph.expression_manifestations successor
    WHERE successor.supersedes_relationship_id=current_em.id
   )
 )
 FOR SHARE OF w,e,em,m;
 IF NOT FOUND THEN RAISE EXCEPTION 'exact established native WEM and title required' USING ERRCODE='42501'; END IF;
 SELECT * INTO v_prior FROM titus.radio_completed_production_bindings_v1 b WHERE b.intake_id=p_intake_id;
 IF v_prior.binding_id IS NOT NULL THEN
  IF (v_prior.ledger_id,v_prior.producer_id,v_prior.work_id,v_prior.expression_id,v_prior.manifestation_id,
      v_prior.metadata_asset_id,v_prior.primary_asset_id,v_prior.package_sha256,v_prior.bound_by_person_id,v_prior.responsibility_id)
   IS DISTINCT FROM (v_intake.ledger_id,v_intake.institution_id,p_work_id,p_expression_id,p_manifestation_id,
      v_meta,v_primary,v_digest,v_intake.actor_id,v_intake.responsibility_id)
  THEN RAISE EXCEPTION 'conflicting completed production correspondence' USING ERRCODE='23505'; END IF;
 ELSE
  INSERT INTO titus.radio_completed_production_bindings_v1(intake_id,ledger_id,producer_id,work_id,expression_id,
   manifestation_id,metadata_asset_id,primary_asset_id,package_sha256,bound_by_person_id,responsibility_id,request_id)
  VALUES(p_intake_id,v_intake.ledger_id,v_intake.institution_id,p_work_id,p_expression_id,p_manifestation_id,
   v_meta,v_primary,v_digest,v_intake.actor_id,v_intake.responsibility_id,p_request_id)
  RETURNING * INTO v_prior;
 END IF;
 RETURN jsonb_build_object('contractVersion','titus_completed_production_binding_v1','bindingId',v_prior.binding_id,
  'intakeId',p_intake_id,'producerId',v_intake.institution_id,'workId',p_work_id,'expressionId',p_expression_id,
  'editionId',p_manifestation_id,'packageSha256',v_digest,'publicationApproved',false);
END $bind$;
REVOKE ALL ON FUNCTION public.titus_radio_bind_completed_production_self_api_v1(uuid,uuid,uuid,uuid,uuid)
 FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.titus_radio_bind_completed_production_self_api_v1(uuid,uuid,uuid,uuid,uuid) TO authenticated;

-- A verified-original preview permit exposes no private local filenames,
-- raw evidence contents or unrestricted object chooser. Only the producer
-- may preview, and only the current, verified display/audio/document roles.
CREATE FUNCTION public.titus_radio_completed_preview_asset_self_api_v1(p_intake_id uuid,p_slot_id uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $preview$
DECLARE v_intake titus.radio_completed_production_intakes_v1%ROWTYPE; v_asset record;
BEGIN
 PERFORM titus.require_completed_intake_session_v1();
 v_intake:=titus.radio_completed_intake_current_self_v1(p_intake_id);
 IF titus.radio_completed_package_digest_v1(p_intake_id) IS NULL
 THEN RAISE EXCEPTION 'complete verified originals required for preview' USING ERRCODE='42501'; END IF;
 SELECT * INTO v_asset FROM titus.radio_completed_current_assets_v1 a
 WHERE a.intake_id=p_intake_id AND a.slot_id=p_slot_id
 AND a.asset_role IN ('continuous_audio','class_audio','cover_art','companion_pdf','publication_metadata');
 IF NOT FOUND THEN RAISE EXCEPTION 'verified preview asset unavailable' USING ERRCODE='42501'; END IF;
 RETURN jsonb_build_object('contractVersion','titus_completed_preview_asset_v1',
  'intakeId',p_intake_id,'slotId',p_slot_id,'personId',v_intake.actor_id,'workspaceId',v_intake.workspace_id,
  'assetId',v_asset.asset_id,'role',v_asset.asset_role,'mimeType',v_asset.mime_type,
  'byteSize',v_asset.byte_size,'sha256',v_asset.expected_sha256,'bucket',v_asset.storage_bucket,'path',v_asset.storage_path,
  'publicationApproved',false);
END $preview$;
REVOKE ALL ON FUNCTION public.titus_radio_completed_preview_asset_self_api_v1(uuid,uuid)
 FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.titus_radio_completed_preview_asset_self_api_v1(uuid,uuid) TO authenticated;
