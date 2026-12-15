\set ON_ERROR_STOP on
CREATE ROLE anon; CREATE ROLE authenticated; CREATE ROLE service_role;
CREATE SCHEMA reality; CREATE SCHEMA atlas; CREATE SCHEMA titus; CREATE SCHEMA auth;
CREATE TABLE reality.entities(id uuid PRIMARY KEY,entity_kind text,identity_state text);
CREATE TABLE reality.auth_person_bindings(auth_user_id uuid,person_entity_id uuid,binding_state text,retired_at timestamptz);
CREATE TABLE titus.personal_accounts_v1(person_id uuid PRIMARY KEY);
CREATE TABLE titus.pilot_fixture(person_id uuid PRIMARY KEY);
CREATE TABLE atlas.teaching_courses(id uuid PRIMARY KEY,course_key text,name text,status text,created_by_person_entity_id uuid,created_by_auth_user_id uuid,create_request_id uuid);
CREATE TABLE atlas.teaching_object_title_revisions(course_id uuid,object_kind text,object_id uuid,revision_number int,previous_title text);
CREATE FUNCTION public.fixture_uuid(n int) RETURNS uuid LANGUAGE sql IMMUTABLE AS $$ SELECT ('00000000-0000-4000-8000-'||lpad(n::text,12,'0'))::uuid $$;
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql AS $$ SELECT nullif(current_setting('test.user',true),'')::uuid $$;
CREATE FUNCTION atlas.current_person_for_private_course_v1() RETURNS uuid LANGUAGE sql SECURITY DEFINER AS $$ SELECT person_entity_id FROM reality.auth_person_bindings WHERE auth_user_id=auth.uid() AND binding_state='active' AND retired_at IS NULL $$;
CREATE FUNCTION titus.authoring_grant_current_active_v1(p_person uuid) RETURNS boolean LANGUAGE sql SECURITY DEFINER AS $$ SELECT EXISTS(SELECT 1 FROM titus.pilot_fixture WHERE person_id=p_person) $$;
CREATE FUNCTION titus.require_authoring_access_v1() RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER AS $$ DECLARE a uuid:=atlas.current_person_for_private_course_v1(); BEGIN IF NOT titus.authoring_grant_current_active_v1(a) THEN RAISE EXCEPTION 'pilot required' USING ERRCODE='42501'; END IF; RETURN a; END $$;
CREATE FUNCTION atlas.require_private_course_author_self_v1(p_course_id uuid,p_write boolean) RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER AS $$ BEGIN PERFORM titus.require_authoring_access_v1(); RETURN p_course_id; END $$;
CREATE FUNCTION atlas.operational_extension_actor_service_v1(p_token_hash text,p_extension text,p_command text) RETURNS TABLE(user_id uuid,person_id uuid) LANGUAGE sql AS $$ SELECT auth_user_id,person_entity_id FROM reality.auth_person_bindings WHERE auth_user_id=auth.uid() AND p_token_hash='fixture-authorized' $$;
CREATE FUNCTION public.shared_private_atlas_carrier_enroll_self_api_v1(p_course_id uuid,p_ends_at timestamptz) RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER AS $$ BEGIN PERFORM atlas.require_private_course_author_self_v1(p_course_id,true); RETURN p_course_id; END $$;
CREATE FUNCTION public.shared_private_atlas_carrier_enroll_working_self_api_v1(p_course_id uuid,p_ends_at timestamptz) RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER AS $$ BEGIN PERFORM atlas.require_private_course_author_self_v1(p_course_id,true); RETURN p_course_id; END $$;
CREATE FUNCTION public.shared_private_atlas_carrier_enroll_standing_self_api_v1(p_course_id uuid) RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER AS $$ BEGIN PERFORM atlas.require_private_course_author_self_v1(p_course_id,true); RETURN p_course_id; END $$;
CREATE FUNCTION public.shared_private_atlas_carrier_enroll_management_self_api_v1(p_course uuid,p_command text,p_ends_at timestamptz) RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER AS $$ BEGIN PERFORM atlas.require_private_course_author_self_v1(p_course,true); RETURN p_course; END $$;
CREATE FUNCTION public.shared_teaching_course_create_self_api_v1(p_request_id uuid,p_title text) RETURNS jsonb LANGUAGE sql SECURITY DEFINER AS $$ SELECT '{}'::jsonb $$;
CREATE FUNCTION public.shared_atlas_private_course_create_service_v1(p_token_hash text,p_request_id uuid,p_title text) RETURNS jsonb LANGUAGE sql SECURITY DEFINER AS $$ SELECT '{}'::jsonb $$;
CREATE FUNCTION public.titus_authoring_access_self_api_v1() RETURNS jsonb LANGUAGE sql SECURITY DEFINER AS $$ SELECT '{}'::jsonb $$;
REVOKE ALL ON FUNCTION public.shared_teaching_course_create_self_api_v1(uuid,text),public.titus_authoring_access_self_api_v1() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.shared_teaching_course_create_self_api_v1(uuid,text),public.titus_authoring_access_self_api_v1() TO authenticated;
REVOKE ALL ON FUNCTION public.shared_atlas_private_course_create_service_v1(text,uuid,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.shared_atlas_private_course_create_service_v1(text,uuid,text) TO service_role;
INSERT INTO reality.entities VALUES(fixture_uuid(1),'person','canonical'),(fixture_uuid(2),'person','canonical'),(fixture_uuid(3),'person','canonical');
INSERT INTO reality.auth_person_bindings VALUES(fixture_uuid(11),fixture_uuid(1),'active',NULL),(fixture_uuid(12),fixture_uuid(2),'active',NULL),(fixture_uuid(13),fixture_uuid(3),'active',NULL);
INSERT INTO titus.personal_accounts_v1 VALUES(fixture_uuid(1)),(fixture_uuid(2));
INSERT INTO titus.pilot_fixture VALUES(fixture_uuid(3));
\i candidates/titus_personal_human_authoring_v1/candidate.sql
\i candidates/titus_personal_human_authoring_v1/postconditions.sql
DO $$
DECLARE c uuid; result jsonb;
BEGIN
 PERFORM set_config('test.user',fixture_uuid(11)::text,false);
 IF public.titus_authoring_access_self_api_v1()->>'canUseTitus'<>'true' THEN RAISE EXCEPTION 'account owner denied'; END IF;
 result:=public.shared_teaching_course_create_self_api_v1(fixture_uuid(21),'Original Course');
 c:=(result->>'courseId')::uuid;
 IF public.shared_teaching_course_create_self_api_v1(fixture_uuid(21),'Original Course')->>'courseId'<>c::text THEN RAISE EXCEPTION 'replay changed identity'; END IF;
 PERFORM atlas.require_private_course_author_self_v1(c,true);
 BEGIN PERFORM public.shared_atlas_private_course_create_service_v1('fixture-authorized',fixture_uuid(22),'Agent course'); RAISE EXCEPTION 'account expanded agent create'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN PERFORM public.shared_private_atlas_carrier_enroll_self_api_v1(c,clock_timestamp()); RAISE EXCEPTION 'proposal enrollment expanded'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN PERFORM public.shared_private_atlas_carrier_enroll_working_self_api_v1(c,clock_timestamp()); RAISE EXCEPTION 'working enrollment expanded'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN PERFORM public.shared_private_atlas_carrier_enroll_standing_self_api_v1(c); RAISE EXCEPTION 'standing enrollment expanded'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN PERFORM public.shared_private_atlas_carrier_enroll_management_self_api_v1(c,'read',clock_timestamp()); RAISE EXCEPTION 'management enrollment expanded'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 PERFORM set_config('test.user',fixture_uuid(12)::text,false);
 BEGIN PERFORM atlas.require_private_course_author_self_v1(c,true); RAISE EXCEPTION 'foreign Course accepted'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN PERFORM atlas.require_private_course_author_self_v1(c,false); RAISE EXCEPTION 'foreign Course read'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 PERFORM set_config('test.user',fixture_uuid(13)::text,false);
 IF public.titus_authoring_access_self_api_v1()->>'canUseTitus'<>'true' THEN RAISE EXCEPTION 'legacy owner denied'; END IF;
 PERFORM public.shared_atlas_private_course_create_service_v1('fixture-authorized',fixture_uuid(23),'Pilot delegated Course');
 PERFORM set_config('test.user','',false);
 BEGIN PERFORM public.shared_teaching_course_create_self_api_v1(fixture_uuid(24),'No actor'); RAISE EXCEPTION 'unsigned create accepted'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
DO $$ BEGIN IF (SELECT count(*) FROM atlas.teaching_courses)<>2 THEN RAISE EXCEPTION 'unexpected Course writes'; END IF; END $$;
