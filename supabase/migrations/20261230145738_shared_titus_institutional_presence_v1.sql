BEGIN;
-- No institution or curriculum seeded. Existing Place is the institutional original.
CREATE TABLE titus.institutional_presence_v1 (
 place_id uuid PRIMARY KEY REFERENCES titus.personal_places_v1(place_id) ON DELETE RESTRICT,
 slug text NOT NULL UNIQUE CHECK (slug ~ '^[a-z0-9]([a-z0-9-]{0,58}[a-z0-9])?$' AND slug NOT IN ('manage','api','admin','new','settings')),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE TABLE titus.institutional_presence_revisions_v1 (
 place_id uuid NOT NULL REFERENCES titus.institutional_presence_v1(place_id) ON DELETE RESTRICT,
 revision integer NOT NULL CHECK(revision>0),
 visible boolean NOT NULL,
 title text NOT NULL,
 content jsonb NOT NULL,
 actor_person_id uuid NOT NULL REFERENCES reality.entities(id) ON DELETE RESTRICT,
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 PRIMARY KEY(place_id,revision)
);
CREATE TABLE titus.institutional_presence_editor_events_v1 (
 event_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
 place_id uuid NOT NULL REFERENCES titus.institutional_presence_v1(place_id) ON DELETE RESTRICT,
 editor_person_id uuid NOT NULL REFERENCES reality.entities(id) ON DELETE RESTRICT,
 actor_person_id uuid NOT NULL REFERENCES reality.entities(id) ON DELETE RESTRICT,
 allowed boolean NOT NULL,
 created_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
CREATE INDEX ON titus.institutional_presence_editor_events_v1(place_id,editor_person_id,event_id DESC);
ALTER TABLE titus.institutional_presence_v1 ENABLE ROW LEVEL SECURITY;
ALTER TABLE titus.institutional_presence_revisions_v1 ENABLE ROW LEVEL SECURITY;
ALTER TABLE titus.institutional_presence_editor_events_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON titus.institutional_presence_v1,titus.institutional_presence_revisions_v1,titus.institutional_presence_editor_events_v1 FROM PUBLIC,anon,authenticated,service_role;

-- Only published presentation data is accepted; no IDs, source bodies, HTML or
-- material references. A prospective description is not course publication.
CREATE FUNCTION titus.institutional_presence_content_valid_v1(c jsonb)
RETURNS boolean LANGUAGE plpgsql IMMUTABLE SET search_path TO pg_catalog AS $$
DECLARE m jsonb; k text;
BEGIN
 IF c IS NULL OR jsonb_typeof(c) IS DISTINCT FROM 'object' OR octet_length(c::text)>48000 THEN RETURN false; END IF;
 IF NOT (c ?& ARRAY['intro','contact','study','prospectusUrl','modules']) OR (SELECT count(*) FROM jsonb_object_keys(c))<>5 THEN RETURN false; END IF;
 FOREACH k IN ARRAY ARRAY['intro','contact','study','prospectusUrl'] LOOP
  IF jsonb_typeof(c->k) IS DISTINCT FROM 'string' THEN RETURN false; END IF;
 END LOOP;
 IF length(c->>'intro')>5000 OR length(c->>'contact')>500 OR length(c->>'study')>5000
 OR position(chr(92) in (c->>'prospectusUrl'))>0 OR length(c->>'prospectusUrl')>2048 OR ((c->>'prospectusUrl')<>'' AND (c->>'prospectusUrl') !~ '^https://[A-Za-z0-9][A-Za-z0-9.-]*([/?#][^[:space:][:cntrl:]]*)?$') THEN RETURN false; END IF;
 IF jsonb_typeof(c->'modules') IS DISTINCT FROM 'array' THEN RETURN false; END IF;
 IF jsonb_array_length(c->'modules')>100 THEN RETURN false; END IF;
 FOR m IN SELECT value FROM jsonb_array_elements(c->'modules') LOOP
  IF jsonb_typeof(m) IS DISTINCT FROM 'object' THEN RETURN false; END IF;
  IF NOT (m ?& ARRAY['title','description']) OR (SELECT count(*) FROM jsonb_object_keys(m))<>2
     OR jsonb_typeof(m->'title') IS DISTINCT FROM 'string' OR jsonb_typeof(m->'description') IS DISTINCT FROM 'string'
     OR length(btrim(m->>'title')) NOT BETWEEN 1 AND 200 OR length(m->>'description')>2000 THEN RETURN false; END IF;
 END LOOP;
 RETURN true;
END $$;
REVOKE ALL ON FUNCTION titus.institutional_presence_content_valid_v1(jsonb) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION titus.institutional_presence_role_v1(p_place_id uuid,p_actor uuid)
RETURNS text LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO pg_catalog AS $$
 SELECT CASE WHEN p.founder_person_id=p_actor THEN 'founder'
 WHEN coalesce((SELECT e.allowed FROM titus.institutional_presence_editor_events_v1 e
 WHERE e.place_id=p.place_id AND e.editor_person_id=p_actor ORDER BY e.event_id DESC LIMIT 1),false) THEN 'editor' END
 FROM titus.personal_places_v1 p WHERE p.place_id=p_place_id AND p.place_kind='university'
 AND EXISTS(SELECT 1 FROM reality.entities e WHERE e.id=p_actor AND e.entity_kind='person' AND e.identity_state='canonical')
 AND EXISTS(SELECT 1 FROM titus.personal_accounts_v1 a WHERE a.person_id=p_actor)
$$;
REVOKE ALL ON FUNCTION titus.institutional_presence_role_v1(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

-- Anonymous projection is deliberately isolated from private Place collection.
CREATE FUNCTION public.titus_institutional_presence_public_api_v1(p_slug text)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO pg_catalog AS $$
 SELECT jsonb_build_object('contractVersion','titus_institutional_presence_v1','slug',h.slug,
 'title',r.title,'revision',r.revision,'visible',r.visible,'content',r.content)
 FROM titus.institutional_presence_v1 h JOIN titus.personal_places_v1 p ON p.place_id=h.place_id
 JOIN LATERAL (SELECT x.revision,x.visible,x.title,x.content FROM titus.institutional_presence_revisions_v1 x
 WHERE x.place_id=h.place_id ORDER BY x.revision DESC LIMIT 1) r ON true
 WHERE h.slug=p_slug AND p.place_kind='university' AND r.visible
$$;
REVOKE ALL ON FUNCTION public.titus_institutional_presence_public_api_v1(text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.titus_institutional_presence_public_api_v1(text) TO anon,authenticated;

CREATE FUNCTION public.titus_institutional_presence_self_api_v1(p_place_id uuid DEFAULT NULL,p_slug text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO pg_catalog AS $$
DECLARE actor uuid; target uuid; actor_role text; result jsonb;
BEGIN
 actor:=atlas.current_person_for_private_course_v1();
 IF (p_place_id IS NULL)=(p_slug IS NULL) THEN RAISE EXCEPTION 'one target required' USING ERRCODE='22023'; END IF;
 target:=p_place_id;
 IF p_slug IS NOT NULL THEN SELECT place_id INTO target FROM titus.institutional_presence_v1 WHERE slug=p_slug; END IF;
 actor_role:=titus.institutional_presence_role_v1(target,actor);
 IF actor_role IS NULL THEN RETURN NULL; END IF;
 SELECT jsonb_build_object('contractVersion','titus_institutional_presence_self_v1','placeId',p.place_id,
 'title',coalesce(r.title,p.title),'role',actor_role,'slug',h.slug,'revision',coalesce(r.revision,0),'visible',coalesce(r.visible,false),
 'content',coalesce(r.content,'{"intro":"","contact":"","study":"","prospectusUrl":"","modules":[]}'::jsonb))
 INTO result FROM titus.personal_places_v1 p LEFT JOIN titus.institutional_presence_v1 h USING(place_id)
 LEFT JOIN LATERAL (SELECT x.revision,x.visible,x.title,x.content FROM titus.institutional_presence_revisions_v1 x
 WHERE x.place_id=p.place_id ORDER BY x.revision DESC LIMIT 1) r ON true WHERE p.place_id=target;
 RETURN result;
END $$;
REVOKE ALL ON FUNCTION public.titus_institutional_presence_self_api_v1(uuid,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.titus_institutional_presence_self_api_v1(uuid,text) TO authenticated;

-- Serialize all writes (including grants/revocations) on the actual Place.
-- Expected revision prevents silent overwrite. Save preserves visibility;
-- separate founder-only activation and withdrawal create revisions too.
CREATE FUNCTION public.titus_institutional_presence_save_self_api_v1(p_place_id uuid,p_slug text,p_expected_revision integer,p_content jsonb,p_operation text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $$
DECLARE actor uuid; actor_role text; h titus.institutional_presence_v1%ROWTYPE; prior titus.institutional_presence_revisions_v1%ROWTYPE; next_visible boolean; next_content jsonb; next_title text;
BEGIN
 actor:=atlas.current_person_for_private_course_v1();
 PERFORM 1 FROM titus.personal_places_v1 WHERE place_id=p_place_id AND place_kind='university' FOR UPDATE;
 actor_role:=titus.institutional_presence_role_v1(p_place_id,actor);
 IF actor_role IS NULL THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501'; END IF;
 IF p_operation IS NULL OR p_operation NOT IN ('save','activate','withdraw') OR p_expected_revision IS NULL THEN RAISE EXCEPTION 'invalid operation' USING ERRCODE='22023'; END IF;
 SELECT * INTO h FROM titus.institutional_presence_v1 WHERE place_id=p_place_id;
 IF h.place_id IS NULL THEN
   IF actor_role<>'founder' OR p_operation<>'save' OR p_expected_revision<>0 THEN RAISE EXCEPTION 'founder must establish private homepage first' USING ERRCODE='42501'; END IF;
   INSERT INTO titus.institutional_presence_v1(place_id,slug) VALUES(p_place_id,p_slug) RETURNING * INTO h;
 END IF;
 IF h.slug IS DISTINCT FROM p_slug THEN RAISE EXCEPTION 'slug is immutable' USING ERRCODE='22023'; END IF;
 SELECT * INTO prior FROM titus.institutional_presence_revisions_v1 WHERE place_id=p_place_id ORDER BY revision DESC LIMIT 1;
 IF coalesce(prior.revision,0)<>p_expected_revision THEN RAISE EXCEPTION 'revision conflict' USING ERRCODE='23505'; END IF;
 IF p_operation='save' THEN
  next_content:=p_content;
  IF prior.revision IS NULL THEN SELECT title INTO next_title FROM titus.personal_places_v1 WHERE place_id=p_place_id; ELSE next_title:=prior.title; END IF;
  next_visible:=coalesce(prior.visible,false);
 ELSE
  IF actor_role<>'founder' OR prior.revision IS NULL THEN RAISE EXCEPTION 'founder publication authority required' USING ERRCODE='42501'; END IF;
  next_content:=prior.content; next_title:=prior.title; next_visible:=p_operation='activate';
 END IF;
 IF NOT titus.institutional_presence_content_valid_v1(next_content) THEN RAISE EXCEPTION 'invalid prospectus' USING ERRCODE='22023'; END IF;
 IF length(next_title) NOT BETWEEN 1 AND 200 THEN RAISE EXCEPTION 'invalid title' USING ERRCODE='22023'; END IF;
 IF next_visible AND length(btrim(next_content->>'intro'))=0 THEN RAISE EXCEPTION 'public introduction required' USING ERRCODE='22023'; END IF;
 INSERT INTO titus.institutional_presence_revisions_v1(place_id,revision,visible,title,content,actor_person_id)
 VALUES(p_place_id,p_expected_revision+1,next_visible,next_title,next_content,actor);
 RETURN jsonb_build_object('revision',p_expected_revision+1,'visible',next_visible,'slug',h.slug);
END $$;
REVOKE ALL ON FUNCTION public.titus_institutional_presence_save_self_api_v1(uuid,text,integer,jsonb,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.titus_institutional_presence_save_self_api_v1(uuid,text,integer,jsonb,text) TO authenticated;

CREATE FUNCTION public.titus_institutional_presence_editor_self_api_v1(p_place_id uuid,p_editor_person_id uuid,p_allowed boolean)
RETURNS boolean LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $$
DECLARE actor uuid;
BEGIN
 actor:=atlas.current_person_for_private_course_v1();
 PERFORM 1 FROM titus.personal_places_v1 WHERE place_id=p_place_id AND place_kind='university' FOR UPDATE;
 IF titus.institutional_presence_role_v1(p_place_id,actor) IS DISTINCT FROM 'founder' OR p_allowed IS NULL OR p_editor_person_id IS NULL OR p_editor_person_id=actor
 THEN RAISE EXCEPTION 'founder required' USING ERRCODE='42501'; END IF;
 IF p_allowed AND NOT EXISTS(SELECT 1 FROM reality.entities e JOIN titus.personal_accounts_v1 a ON a.person_id=e.id WHERE e.id=p_editor_person_id AND e.entity_kind='person' AND e.identity_state='canonical')
 THEN RAISE EXCEPTION 'canonical Titus participant required' USING ERRCODE='42501'; END IF;
 INSERT INTO titus.institutional_presence_editor_events_v1(place_id,editor_person_id,actor_person_id,allowed) VALUES(p_place_id,p_editor_person_id,actor,p_allowed);
 RETURN true;
END $$;
REVOKE ALL ON FUNCTION public.titus_institutional_presence_editor_self_api_v1(uuid,uuid,boolean) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.titus_institutional_presence_editor_self_api_v1(uuid,uuid,boolean) TO authenticated;
COMMIT;
