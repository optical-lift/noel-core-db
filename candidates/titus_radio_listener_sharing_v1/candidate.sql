BEGIN;
-- Explicit, revocable Person-authorized circulation separate from private publication.
-- No existing publication or Storage policy changes; there are no initial grants.
CREATE TABLE titus.radio_listener_shares_v1 (
 scope text NOT NULL CHECK(scope IN ('recording','program')),
 target_id uuid NOT NULL,
 person_id uuid NOT NULL,
 mode text NOT NULL CHECK(mode IN ('private','unlisted','public')),
 share_key uuid UNIQUE,
 revision bigint NOT NULL CHECK(revision>0),
 changed_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 PRIMARY KEY(scope,target_id),
 CHECK((mode='private')=(share_key IS NULL))
);
ALTER TABLE titus.radio_listener_shares_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON titus.radio_listener_shares_v1 FROM PUBLIC,anon,authenticated,service_role;

-- The share decision does not replace canonical current publication integrity.
-- One exact personal completed package and live program; no historical or institutional fallback.
CREATE FUNCTION titus.radio_share_current_publication_v1(p_publication_id uuid)
RETURNS TABLE(publication_id uuid,program_id uuid,person_id uuid,intake_id uuid,title text,published_at timestamptz)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO pg_catalog AS $fn$
 SELECT pr.publication_id,pr.program_id,pr.publisher_person_id,cp.intake_id,i.title,pr.published_at
 FROM titus.radio_publication_receipts_v1 pr
 JOIN titus.radio_verified_artifact_admissions_v1 a ON a.admission_id=pr.artifact_admission_id
  AND a.artifact_role='completed_production' AND a.work_id=pr.work_id
  AND a.expression_id=pr.expression_id AND a.manifestation_id=pr.manifestation_id
  AND a.artifact_sha256=a.readback_sha256
 JOIN titus.radio_completed_publication_packages_v1 cp ON cp.binding_id=a.completed_binding_id
  AND cp.ledger_id IS NULL AND cp.producer_id=pr.publisher_person_id
  AND cp.work_id=pr.work_id AND cp.expression_id=pr.expression_id AND cp.manifestation_id=pr.manifestation_id
  AND cp.asset_id=a.asset_id AND cp.artifact_sha256=a.artifact_sha256 AND cp.byte_size=a.byte_size
  AND cp.package_sha256=a.completed_package_sha256 AND cp.report_sha256=a.verification_receipt_sha256
 JOIN titus.radio_completed_production_intakes_v1 i ON i.intake_id=cp.intake_id AND i.actor_id=pr.publisher_person_id
 JOIN titus.radio_programs_v1 p ON p.program_id=pr.program_id AND p.retired_at IS NULL AND p.established_at<=clock_timestamp()
 JOIN titus.radio_stations_v1 st ON st.station_id=p.station_id AND st.ledger_id IS NULL
  AND st.owner_person_id=pr.publisher_person_id AND st.retired_at IS NULL AND st.established_at<=clock_timestamp()
 JOIN titus.radio_distribution_rights_v1 r ON r.right_id=pr.right_id
  AND r.work_id=pr.work_id AND r.expression_id=pr.expression_id AND r.manifestation_id=pr.manifestation_id
 WHERE pr.publication_id=p_publication_id AND pr.ledger_id IS NULL AND pr.publisher_responsibility_id IS NULL
 AND pr.published_at<=clock_timestamp()
 AND r.permitted_operations @> ARRAY['private_catalog','private_stream','private_read']::text[]
 AND titus.radio_right_evidence_current_v1(pr.right_id,NULL,pr.publisher_person_id)
$fn$;
REVOKE ALL ON FUNCTION titus.radio_share_current_publication_v1(uuid) FROM PUBLIC,anon,authenticated,service_role;

-- Read and change a share only through the existing signed Person/account boundary.
-- A private transition remains available even if the publication has become unavailable.
CREATE FUNCTION public.titus_radio_share_settings_self_api_v1(p_scope text,p_target_id uuid,p_mode text DEFAULT NULL,p_expected_revision bigint DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO pg_catalog AS $fn$
DECLARE actor uuid; owner_id uuid; existing titus.radio_listener_shares_v1%ROWTYPE;
 current_revision bigint; current_mode text; current_key uuid;
BEGIN
 IF p_scope IS NULL OR p_scope NOT IN ('recording','program') OR p_target_id IS NULL
 OR (p_mode IS NOT NULL AND p_mode NOT IN ('private','unlisted','public'))
 OR (p_mode IS NULL AND p_expected_revision IS NOT NULL)
 OR (p_mode IS NOT NULL AND (p_expected_revision IS NULL OR p_expected_revision<0))
 THEN RAISE EXCEPTION 'invalid sharing request' USING ERRCODE='22023'; END IF;
 actor:=(titus.require_radio_completed_intake_self_v1(NULL)->>'personId')::uuid;
 IF p_scope='program' THEN
  SELECT st.owner_person_id INTO owner_id FROM titus.radio_programs_v1 p JOIN titus.radio_stations_v1 st ON st.station_id=p.station_id
   WHERE p.program_id=p_target_id AND st.ledger_id IS NULL AND st.owner_person_id=actor
   AND p.retired_at IS NULL AND st.retired_at IS NULL AND p.established_at<=clock_timestamp() AND st.established_at<=clock_timestamp();
 ELSE
  SELECT pr.publisher_person_id INTO owner_id FROM titus.radio_publication_receipts_v1 pr
   JOIN titus.radio_programs_v1 p ON p.program_id=pr.program_id JOIN titus.radio_stations_v1 st ON st.station_id=p.station_id
   JOIN titus.radio_verified_artifact_admissions_v1 a ON a.admission_id=pr.artifact_admission_id AND a.artifact_role='completed_production'
   JOIN titus.radio_completed_production_bindings_v1 b ON b.binding_id=a.completed_binding_id
   JOIN titus.radio_completed_production_intakes_v1 i ON i.intake_id=b.intake_id AND i.actor_id=actor AND i.auth_user_id=auth.uid()
   WHERE pr.publication_id=p_target_id AND pr.ledger_id IS NULL AND st.ledger_id IS NULL
   AND pr.publisher_person_id=actor AND st.owner_person_id=actor;
 END IF;
 IF actor IS NULL OR owner_id IS DISTINCT FROM actor THEN RAISE EXCEPTION 'owned Radio target required' USING ERRCODE='42501'; END IF;
 -- Serialize the first write as well as updates; no stale toggle may override a newer decision.
 PERFORM pg_advisory_xact_lock(hashtextextended('titus-radio-share:'||p_scope||':'||p_target_id::text,0));
 SELECT * INTO existing FROM titus.radio_listener_shares_v1 s WHERE s.scope=p_scope AND s.target_id=p_target_id;
 IF existing.person_id IS NOT NULL AND existing.person_id IS DISTINCT FROM actor THEN RAISE EXCEPTION 'share owner changed' USING ERRCODE='42501'; END IF;
 current_revision:=coalesce(existing.revision,0); current_mode:=coalesce(existing.mode,'private'); current_key:=existing.share_key;
 IF p_mode IS NOT NULL THEN
  IF p_expected_revision<>current_revision THEN RAISE EXCEPTION 'sharing settings changed; reload' USING ERRCODE='23505'; END IF;
  IF p_mode<>'private' AND p_scope='recording' AND NOT EXISTS(SELECT 1 FROM titus.radio_share_current_publication_v1(p_target_id))
  THEN RAISE EXCEPTION 'current publication required' USING ERRCODE='42501'; END IF;
  IF p_mode<>current_mode THEN
   current_revision:=current_revision+1; current_mode:=p_mode;
   current_key:=CASE WHEN p_mode='private' THEN NULL ELSE gen_random_uuid() END;
   INSERT INTO titus.radio_listener_shares_v1(scope,target_id,person_id,mode,share_key,revision)
    VALUES(p_scope,p_target_id,actor,current_mode,current_key,current_revision)
   ON CONFLICT(scope,target_id) DO UPDATE SET mode=EXCLUDED.mode,share_key=EXCLUDED.share_key,revision=EXCLUDED.revision,changed_at=clock_timestamp();
  END IF;
 END IF;
 RETURN jsonb_build_object('contractVersion','titus_radio_share_settings_v1','scope',p_scope,'targetId',p_target_id,'mode',current_mode,'shareKey',current_key,'revision',current_revision);
END $fn$;
REVOKE ALL ON FUNCTION public.titus_radio_share_settings_self_api_v1(text,uuid,text,bigint) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.titus_radio_share_settings_self_api_v1(text,uuid,text,bigint) TO authenticated;

-- The browser receives only presentation coordinates, never bucket/path/token.
-- Only the trusted web relay can ask for a permit or shared catalog. Each request
-- rechecks the current share, publication, distribution evidence and immutable package.
CREATE FUNCTION titus.radio_share_recordings_v1(p_share_key uuid)
RETURNS TABLE(publication_id uuid,program_id uuid,person_id uuid,intake_id uuid,title text,published_at timestamptz,recording_key uuid)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO pg_catalog AS $fn$
 SELECT c.publication_id,c.program_id,c.person_id,c.intake_id,c.title,c.published_at,r.share_key
 FROM titus.radio_listener_shares_v1 s
 JOIN titus.radio_listener_shares_v1 r ON r.scope='recording' AND r.mode IN ('public','unlisted') AND r.person_id=s.person_id
 JOIN LATERAL titus.radio_share_current_publication_v1(r.target_id) c ON c.person_id=r.person_id
 WHERE s.share_key=p_share_key AND s.mode IN ('public','unlisted')
 AND ((s.scope='recording' AND r.target_id=s.target_id)
 OR (s.scope='program' AND c.program_id=s.target_id AND (r.mode='public' OR s.mode='unlisted')))
$fn$;
REVOKE ALL ON FUNCTION titus.radio_share_recordings_v1(uuid) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION public.titus_radio_shared_listener_page_api_v1(p_share_key uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO pg_catalog AS $fn$
DECLARE s titus.radio_listener_shares_v1%ROWTYPE; program_title text; program_key uuid; entries jsonb; n bigint;
BEGIN
 SELECT * INTO s FROM titus.radio_listener_shares_v1 x WHERE x.share_key=p_share_key AND x.mode IN ('public','unlisted');
 IF NOT FOUND THEN RETURN NULL; END IF;
 SELECT p.title,p.program_id INTO program_title,program_key FROM titus.radio_programs_v1 p
 JOIN titus.radio_stations_v1 st ON st.station_id=p.station_id
 WHERE st.ledger_id IS NULL AND st.owner_person_id=s.person_id AND st.retired_at IS NULL AND p.retired_at IS NULL
 AND st.established_at<=clock_timestamp() AND p.established_at<=clock_timestamp()
 AND p.program_id=CASE WHEN s.scope='program' THEN s.target_id ELSE (SELECT r.program_id FROM titus.radio_share_recordings_v1(p_share_key) r) END;
 IF NOT FOUND THEN RETURN NULL; END IF;
 SELECT count(*),coalesce(jsonb_agg(d.item ORDER BY d.published_at DESC,d.publication_id),'[]'::jsonb) INTO n,entries FROM (
 SELECT r.publication_id,r.published_at,jsonb_build_object('publicationId',r.publication_id,'shareKey',r.recording_key,
 'title',r.title,'publishedAt',r.published_at,'presentation',titus.radio_personal_presentation_v1(r.program_id,r.publication_id),
 'members',(SELECT jsonb_agg(jsonb_build_object('slotId',m.slot_id,'assetId',m.asset_id,'role',m.asset_role,
 'ordinal',m.ordinal,'mimeType',m.mime_type,'byteSize',m.byte_size,'sha256',m.expected_sha256) ORDER BY m.asset_role,m.ordinal)
 FROM titus.radio_completed_current_assets_v1 m WHERE m.intake_id=r.intake_id AND m.asset_role IN ('continuous_audio','class_audio','cover_art','companion_pdf','publication_metadata'))) item
 FROM titus.radio_share_recordings_v1(p_share_key) r ORDER BY r.published_at DESC,r.publication_id LIMIT 101
 ) d;
 IF n>100 OR (s.scope='recording' AND n<>1) THEN RETURN NULL; END IF;
 RETURN jsonb_build_object('contractVersion','titus_radio_shared_listener_page_v1','shareKey',p_share_key,'scope',s.scope,'mode',s.mode,
 'programTitle',program_title,'description',titus.radio_personal_presentation_v1(program_key,NULL)->>'description','recordings',entries);
END $fn$;
REVOKE ALL ON FUNCTION public.titus_radio_shared_listener_page_api_v1(uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.titus_radio_shared_listener_page_api_v1(uuid) TO service_role;

CREATE FUNCTION public.titus_radio_shared_listener_asset_api_v1(p_share_key uuid,p_publication_id uuid,p_slot_id uuid)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO pg_catalog AS $fn$
 SELECT jsonb_build_object('contractVersion','titus_radio_completed_publication_asset_v1',
 'publicationId',r.publication_id,'slotId',m.slot_id,'artifactId',m.asset_id,'role',m.asset_role,
 'ordinal',m.ordinal,'mimeType',m.mime_type,'byteSize',m.byte_size,'artifactSha256',m.expected_sha256,
 'storageBucket',m.storage_bucket,'storagePath',m.storage_path)
 FROM titus.radio_share_recordings_v1(p_share_key) r
 JOIN titus.radio_completed_current_assets_v1 m ON m.intake_id=r.intake_id
 WHERE r.publication_id=p_publication_id AND m.slot_id=p_slot_id
 AND m.asset_role IN ('continuous_audio','class_audio','cover_art','companion_pdf','publication_metadata')
$fn$;
REVOKE ALL ON FUNCTION public.titus_radio_shared_listener_asset_api_v1(uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.titus_radio_shared_listener_asset_api_v1(uuid,uuid,uuid) TO service_role;
COMMIT;
