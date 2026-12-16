BEGIN;
-- Additional editorial fields only. Existing presentation, rights, and delivery
-- contracts remain unchanged. A cover selection refers to a verified publication;
-- it never creates permission to see that publication or its artwork.
CREATE TABLE titus.radio_collection_identity_revisions_v1 (
 revision_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 program_id uuid NOT NULL REFERENCES titus.radio_programs_v1(program_id),
 publication_id uuid REFERENCES titus.radio_publication_receipts_v1(publication_id),
 person_id uuid NOT NULL REFERENCES titus.personal_accounts_v1(person_id),
 revision integer NOT NULL CHECK(revision>0),
 request_id uuid NOT NULL,
 publisher_label text CHECK(length(publisher_label) BETWEEN 1 AND 160 AND publisher_label=btrim(publisher_label) AND publisher_label!~'[[:cntrl:]]'),
 cover_publication_id uuid REFERENCES titus.radio_publication_receipts_v1(publication_id),
 publication_kind text CHECK(publication_kind IN ('podcast','audiobook','lecture','audio_series','other')),
 series_label text CHECK(length(series_label) BETWEEN 1 AND 160 AND series_label=btrim(series_label) AND series_label!~'[[:cntrl:]]'),
 recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 UNIQUE(person_id,request_id),
 CHECK((publication_id IS NULL AND publication_kind IS NULL AND series_label IS NULL)
    OR (publication_id IS NOT NULL AND publisher_label IS NULL AND cover_publication_id IS NULL))
);
CREATE UNIQUE INDEX radio_collection_identity_program_revision_v1 ON titus.radio_collection_identity_revisions_v1(program_id,revision) WHERE publication_id IS NULL;
CREATE UNIQUE INDEX radio_collection_identity_recording_revision_v1 ON titus.radio_collection_identity_revisions_v1(publication_id,revision) WHERE publication_id IS NOT NULL;
ALTER TABLE titus.radio_collection_identity_revisions_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON titus.radio_collection_identity_revisions_v1 FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER radio_collection_identity_immutable_v1 BEFORE UPDATE OR DELETE ON titus.radio_collection_identity_revisions_v1
 FOR EACH ROW EXECUTE FUNCTION titus.reject_radio_publication_mutation_v1();

CREATE FUNCTION titus.radio_collection_identity_fields_v1(p_program_id uuid,p_publication_id uuid)
RETURNS jsonb LANGUAGE sql STABLE SET search_path TO pg_catalog AS $fn$
 SELECT coalesce((SELECT jsonb_build_object('revision',r.revision,'publisherLabel',r.publisher_label,
  'coverPublicationId',r.cover_publication_id,'kind',r.publication_kind,'series',r.series_label)
 FROM titus.radio_collection_identity_revisions_v1 r
 WHERE r.program_id=p_program_id AND r.publication_id IS NOT DISTINCT FROM p_publication_id
 ORDER BY r.revision DESC LIMIT 1),
 jsonb_build_object('revision',0,'publisherLabel',NULL,'coverPublicationId',NULL,'kind',NULL,'series',NULL))
$fn$;
REVOKE ALL ON FUNCTION titus.radio_collection_identity_fields_v1(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

-- Internal projection receives only rows already authorized by the owning reader.
-- Never project a selected cover ID that is absent from that reader's catalog.
CREATE FUNCTION titus.radio_collection_identity_projection_v1(p_program_id uuid,p_rows jsonb,p_is_owner boolean)
RETURNS jsonb LANGUAGE sql STABLE SET search_path TO pg_catalog AS $fn$
 WITH settings AS (SELECT titus.radio_collection_identity_fields_v1(p_program_id,NULL) value),
 visible AS (SELECT r.value FROM jsonb_array_elements(p_rows) r(value)
 WHERE NOT p_is_owner OR r.value->>'state'='published')
 SELECT jsonb_build_object('contractVersion','titus_radio_collection_identity_v1',
 'settings',s.value||jsonb_build_object('coverPublicationId',
 CASE WHEN EXISTS(SELECT 1 FROM visible v WHERE v.value->>'publicationId'=s.value->>'coverPublicationId') THEN s.value->'coverPublicationId' ELSE 'null'::jsonb END),
 'recordings',coalesce((SELECT jsonb_agg(jsonb_build_object('publicationId',v.value->>'publicationId',
 'fields',titus.radio_collection_identity_fields_v1(p_program_id,(v.value->>'publicationId')::uuid)) ORDER BY v.value->>'publicationId') FROM visible v),'[]'::jsonb))
 FROM settings s
$fn$;
REVOKE ALL ON FUNCTION titus.radio_collection_identity_projection_v1(uuid,jsonb,boolean) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION public.titus_radio_collection_identity_self_api_v1(p_program_id uuid,p_view text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $fn$
DECLARE workspace jsonb; subs jsonb;
BEGIN
 IF p_program_id IS NULL OR p_view IS NULL OR p_view NOT IN ('owner','listener') THEN RAISE EXCEPTION 'exact collection required' USING ERRCODE='22023'; END IF;
 IF p_view='owner' THEN
  workspace:=public.titus_radio_personal_program_workspace_self_api_v1(p_program_id);
  RETURN titus.radio_collection_identity_projection_v1(p_program_id,workspace->'publications',true);
 END IF;
 subs:=public.titus_radio_subscribed_stations_self_api_v1();
 IF NOT EXISTS(SELECT 1 FROM jsonb_array_elements(subs->'subscriptions') x WHERE x->>'programId'=p_program_id::text)
 THEN RAISE EXCEPTION 'current subscription required' USING ERRCODE='42501'; END IF;
 workspace:=public.titus_radio_program_listening_library_self_api_v1(p_program_id);
 RETURN titus.radio_collection_identity_projection_v1(p_program_id,workspace->'recordings',false);
END $fn$;
REVOKE ALL ON FUNCTION public.titus_radio_collection_identity_self_api_v1(uuid,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.titus_radio_collection_identity_self_api_v1(uuid,text) TO authenticated;

CREATE FUNCTION public.titus_radio_shared_collection_identity_api_v1(p_share_key uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO pg_catalog AS $fn$
DECLARE page jsonb; program_key uuid;
BEGIN
 page:=public.titus_radio_shared_listener_page_api_v1(p_share_key);
 IF page IS NULL THEN RETURN NULL; END IF;
 IF page->>'scope'='program' THEN
  SELECT s.target_id INTO program_key FROM titus.radio_listener_shares_v1 s WHERE s.share_key=p_share_key AND s.scope='program';
 ELSE
  SELECT r.program_id INTO program_key FROM titus.radio_share_recordings_v1(p_share_key) r;
 END IF;
 IF program_key IS NULL THEN RETURN NULL; END IF;
 RETURN titus.radio_collection_identity_projection_v1(program_key,page->'recordings',false);
END $fn$;
REVOKE ALL ON FUNCTION public.titus_radio_shared_collection_identity_api_v1(uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.titus_radio_shared_collection_identity_api_v1(uuid) TO service_role;

CREATE FUNCTION public.titus_radio_change_collection_identity_self_api_v1(
 p_program_id uuid,p_publication_id uuid,p_expected_revision integer,p_request_id uuid,
 p_publisher_label text,p_cover_publication_id uuid,p_kind text,p_series text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $fn$
DECLARE actor uuid; owned_station uuid; current_revision integer; prior titus.radio_collection_identity_revisions_v1%ROWTYPE;
BEGIN
 IF p_program_id IS NULL OR p_expected_revision IS NULL OR p_expected_revision<0 OR p_request_id IS NULL
 OR (p_publisher_label IS NOT NULL AND (length(p_publisher_label) NOT BETWEEN 1 AND 160 OR p_publisher_label<>btrim(p_publisher_label) OR p_publisher_label~'[[:cntrl:]]'))
 OR (p_series IS NOT NULL AND (length(p_series) NOT BETWEEN 1 AND 160 OR p_series<>btrim(p_series) OR p_series~'[[:cntrl:]]'))
 OR (p_kind IS NOT NULL AND p_kind NOT IN ('podcast','audiobook','lecture','audio_series','other'))
 OR (p_publication_id IS NULL AND (p_kind IS NOT NULL OR p_series IS NOT NULL))
 OR (p_publication_id IS NOT NULL AND (p_publisher_label IS NOT NULL OR p_cover_publication_id IS NOT NULL))
 THEN RAISE EXCEPTION 'exact editorial identity fields required' USING ERRCODE='22023'; END IF;
 actor:=(titus.require_radio_completed_intake_self_v1(NULL)->>'personId')::uuid;
 SELECT st.station_id INTO owned_station FROM titus.radio_programs_v1 p JOIN titus.radio_stations_v1 st ON st.station_id=p.station_id
 WHERE p.program_id=p_program_id AND st.ledger_id IS NULL AND st.owner_person_id=actor AND p.retired_at IS NULL AND st.retired_at IS NULL
 AND p.established_at<=clock_timestamp() AND st.established_at<=clock_timestamp() FOR UPDATE OF p;
 IF owned_station IS NULL THEN RAISE EXCEPTION 'owned personal program required' USING ERRCODE='42501'; END IF;
 IF p_publication_id IS NOT NULL AND NOT EXISTS(
 SELECT 1 FROM titus.radio_share_current_publication_v1(p_publication_id) c WHERE c.program_id=p_program_id AND c.person_id=actor)
 THEN RAISE EXCEPTION 'current owned publication required' USING ERRCODE='42501'; END IF;
 IF p_cover_publication_id IS NOT NULL AND NOT EXISTS(
 SELECT 1 FROM titus.radio_share_current_publication_v1(p_cover_publication_id) c
 JOIN titus.radio_completed_current_assets_v1 m ON m.intake_id=c.intake_id AND m.asset_role='cover_art' AND m.ordinal=1
 WHERE c.program_id=p_program_id AND c.person_id=actor)
 THEN RAISE EXCEPTION 'verified current collection artwork required' USING ERRCODE='42501'; END IF;
 SELECT * INTO prior FROM titus.radio_collection_identity_revisions_v1 WHERE person_id=actor AND request_id=p_request_id;
 IF prior.revision_id IS NOT NULL THEN
  IF (prior.program_id,prior.publication_id,prior.revision,prior.publisher_label,prior.cover_publication_id,prior.publication_kind,prior.series_label)
 IS DISTINCT FROM (p_program_id,p_publication_id,p_expected_revision+1,p_publisher_label,p_cover_publication_id,p_kind,p_series)
 THEN RAISE EXCEPTION 'conflicting editorial identity retry' USING ERRCODE='23505'; END IF;
 RETURN jsonb_build_object('contractVersion','titus_radio_collection_identity_change_v1','programId',p_program_id,'publicationId',p_publication_id,
 'fields',jsonb_build_object('revision',prior.revision,'publisherLabel',prior.publisher_label,'coverPublicationId',prior.cover_publication_id,'kind',prior.publication_kind,'series',prior.series_label));
 END IF;
 current_revision:=(titus.radio_collection_identity_fields_v1(p_program_id,p_publication_id)->>'revision')::integer;
 IF current_revision<>p_expected_revision THEN RAISE EXCEPTION 'editorial identity changed; reload' USING ERRCODE='23505'; END IF;
 INSERT INTO titus.radio_collection_identity_revisions_v1(program_id,publication_id,person_id,revision,request_id,publisher_label,cover_publication_id,publication_kind,series_label)
 VALUES(p_program_id,p_publication_id,actor,current_revision+1,p_request_id,p_publisher_label,p_cover_publication_id,p_kind,p_series);
 RETURN jsonb_build_object('contractVersion','titus_radio_collection_identity_change_v1','programId',p_program_id,'publicationId',p_publication_id,
 'fields',titus.radio_collection_identity_fields_v1(p_program_id,p_publication_id));
END $fn$;
REVOKE ALL ON FUNCTION public.titus_radio_change_collection_identity_self_api_v1(uuid,uuid,integer,uuid,text,uuid,text,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.titus_radio_change_collection_identity_self_api_v1(uuid,uuid,integer,uuid,text,uuid,text,text) TO authenticated;
COMMIT;
