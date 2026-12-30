\set ON_ERROR_STOP on
-- ONLY a fresh isolated fictional PostgreSQL database. The minimal identity
-- seam is a test double; this does not prove real GoTrue or full-schema access.
CREATE ROLE anon; CREATE ROLE authenticated; CREATE ROLE service_role;
CREATE SCHEMA reality; CREATE SCHEMA atlas; CREATE SCHEMA titus;
CREATE TABLE reality.entities(id uuid PRIMARY KEY, entity_kind text, identity_state text);
CREATE TABLE titus.personal_accounts_v1(person_id uuid PRIMARY KEY);
CREATE TABLE titus.personal_places_v1(place_id uuid PRIMARY KEY,founder_person_id uuid,title text,place_kind text);
CREATE FUNCTION public.fixture_id(n int) RETURNS uuid LANGUAGE sql IMMUTABLE AS $$ SELECT ('00000000-0000-4000-8000-'||lpad(n::text,12,'0'))::uuid $$;
CREATE FUNCTION atlas.current_person_for_private_course_v1() RETURNS uuid LANGUAGE sql STABLE AS $$ SELECT nullif(current_setting('test.person',true),'')::uuid $$;
INSERT INTO reality.entities SELECT fixture_id(n),'person','canonical' FROM generate_series(1,4)n;
INSERT INTO titus.personal_accounts_v1 SELECT fixture_id(n) FROM generate_series(1,3)n;
INSERT INTO titus.personal_places_v1 VALUES
 (fixture_id(11),fixture_id(1),'Fictional university','university'),
 (fixture_id(12),fixture_id(3),'Other university','university'),
 (fixture_id(13),fixture_id(1),'Fictional Radio','independent_radio');
\i candidates/shared_titus_institutional_presence_v1/candidate.sql
\i candidates/shared_titus_institutional_presence_v1/postconditions.sql
SET ROLE authenticated;
DO $$
DECLARE c jsonb := '{"intro":"Fictional approved intro","contact":"","study":"Workload","prospectusUrl":"","modules":[{"title":"Module","description":"Approved overview"}]}'::jsonb;
 r jsonb; target uuid:=fixture_id(11); slug text:='fictional-university';
BEGIN
 PERFORM set_config('test.person',fixture_id(1)::text,false);
 r:=public.titus_institutional_presence_self_api_v1(target,NULL);
 IF r->>'role' IS DISTINCT FROM 'founder' OR r->>'revision' IS DISTINCT FROM '0' THEN RAISE EXCEPTION 'blank founder encounter failed'; END IF;
 BEGIN PERFORM public.titus_institutional_presence_save_self_api_v1(fixture_id(13),'radio',0,c,'save'); RAISE EXCEPTION 'Radio Place admitted'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 r:=public.titus_institutional_presence_save_self_api_v1(target,slug,0,c,'save');
 IF r->>'visible' IS DISTINCT FROM 'false' OR public.titus_institutional_presence_public_api_v1(slug) IS NOT NULL THEN RAISE EXCEPTION 'first save exposed'; END IF;
 BEGIN PERFORM public.titus_institutional_presence_editor_self_api_v1(target,fixture_id(4),true); RAISE EXCEPTION 'unestablished editor granted'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 PERFORM public.titus_institutional_presence_editor_self_api_v1(target,fixture_id(2),true);
 PERFORM set_config('test.person',fixture_id(3)::text,false);
 IF public.titus_institutional_presence_self_api_v1(target,NULL) IS NOT NULL THEN RAISE EXCEPTION 'outsider received private draft'; END IF;
 BEGIN PERFORM public.titus_institutional_presence_save_self_api_v1(target,slug,1,c,'save'); RAISE EXCEPTION 'outsider saved'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN PERFORM public.titus_institutional_presence_save_self_api_v1(fixture_id(12),slug,0,c,'save'); RAISE EXCEPTION 'duplicate slug accepted'; EXCEPTION WHEN unique_violation THEN NULL; END;
 PERFORM set_config('test.person',fixture_id(2)::text,false);
 r:=public.titus_institutional_presence_self_api_v1(NULL,slug);
 IF r->>'role' IS DISTINCT FROM 'editor' THEN RAISE EXCEPTION 'editor encounter absent'; END IF;
 BEGIN PERFORM public.titus_institutional_presence_save_self_api_v1(target,slug,1,c,'activate'); RAISE EXCEPTION 'editor activated'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN PERFORM public.titus_institutional_presence_editor_self_api_v1(target,fixture_id(3),true); RAISE EXCEPTION 'editor delegated'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN PERFORM public.titus_institutional_presence_save_self_api_v1(fixture_id(12),'other',0,c,'save'); RAISE EXCEPTION 'editor crossed Place'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 PERFORM set_config('test.person',fixture_id(1)::text,false);
 PERFORM public.titus_institutional_presence_save_self_api_v1(target,slug,1,c,'activate');
 r:=public.titus_institutional_presence_public_api_v1(slug);
 IF r->>'revision' IS DISTINCT FROM '2' OR r->>'title' IS DISTINCT FROM 'Fictional university' OR r ? 'placeId' OR r ? 'role' OR r->'content' IS DISTINCT FROM c THEN RAISE EXCEPTION 'public projection failed'; END IF;
 PERFORM set_config('test.person',fixture_id(2)::text,false);
 c:=jsonb_set(c,'{intro}','"Fictional edited intro"');
 PERFORM public.titus_institutional_presence_save_self_api_v1(target,slug,2,c,'save');
 IF public.titus_institutional_presence_public_api_v1(slug)->'content' IS DISTINCT FROM c THEN RAISE EXCEPTION 'public save not immediately visible'; END IF;
 BEGIN PERFORM public.titus_institutional_presence_save_self_api_v1(target,slug,2,c,'save'); RAISE EXCEPTION 'stale save accepted'; EXCEPTION WHEN unique_violation THEN NULL; END;
 BEGIN PERFORM public.titus_institutional_presence_save_self_api_v1(target,'different-address',3,c,'save'); RAISE EXCEPTION 'slug changed'; EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 BEGIN PERFORM public.titus_institutional_presence_save_self_api_v1(target,slug,3,c||'{"studentRecords":[]}'::jsonb,'save'); RAISE EXCEPTION 'private extra field accepted'; EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 BEGIN PERFORM public.titus_institutional_presence_save_self_api_v1(target,slug,3,c,'withdraw'); RAISE EXCEPTION 'editor withdrew'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 PERFORM set_config('test.person',fixture_id(1)::text,false);
 PERFORM public.titus_institutional_presence_editor_self_api_v1(target,fixture_id(2),false);
 PERFORM set_config('test.person',fixture_id(2)::text,false);
 IF public.titus_institutional_presence_self_api_v1(target,NULL) IS NOT NULL THEN RAISE EXCEPTION 'revoked editor reads self'; END IF;
 BEGIN PERFORM public.titus_institutional_presence_save_self_api_v1(target,slug,3,c,'save'); RAISE EXCEPTION 'revoked editor saved'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 PERFORM set_config('test.person',fixture_id(1)::text,false);
 PERFORM public.titus_institutional_presence_save_self_api_v1(target,slug,3,c,'withdraw');
 IF public.titus_institutional_presence_public_api_v1(slug) IS NOT NULL THEN RAISE EXCEPTION 'withdrawn edition leaked'; END IF;
 PERFORM public.titus_institutional_presence_save_self_api_v1(target,slug,4,c,'activate');
END $$;
RESET ROLE;
-- A private Place rename must not silently modify an approved edition.
UPDATE titus.personal_places_v1 SET title='Unapproved private rename' WHERE place_id=fixture_id(11);
SET ROLE anon;
DO $$ BEGIN
 IF public.titus_institutional_presence_public_api_v1('fictional-university')->>'title' IS DISTINCT FROM 'Fictional university' THEN RAISE EXCEPTION 'anonymous projection drift'; END IF;
 BEGIN PERFORM public.titus_institutional_presence_self_api_v1(fixture_id(11),NULL); RAISE EXCEPTION 'anonymous self read'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN PERFORM public.titus_institutional_presence_save_self_api_v1(fixture_id(11),'fictional-university',5,'{}','withdraw'); RAISE EXCEPTION 'anonymous write'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN PERFORM public.titus_institutional_presence_editor_self_api_v1(fixture_id(11),fixture_id(3),true); RAISE EXCEPTION 'anonymous grant'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;
DO $$ BEGIN
 IF (SELECT count(*) FROM titus.institutional_presence_revisions_v1 WHERE place_id=fixture_id(11))<>5 THEN RAISE EXCEPTION 'revision history lost'; END IF;
END $$;
