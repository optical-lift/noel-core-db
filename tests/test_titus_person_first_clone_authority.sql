-- Synthetic prior installed shape, including the observed expected ACLs.
CREATE ROLE anon;
CREATE ROLE authenticated;
CREATE ROLE service_role;
CREATE SCHEMA atlas;
CREATE SCHEMA titus;
CREATE FUNCTION atlas.private_course_create_operation_core_v1(uuid,uuid,uuid,text) RETURNS text LANGUAGE sql AS $$ SELECT 'core'::text $$;
CREATE FUNCTION public.shared_atlas_private_course_create_service_v1(text,uuid,text) RETURNS text LANGUAGE sql SECURITY DEFINER AS $$ SELECT 'service'::text $$;
CREATE FUNCTION public.shared_teaching_course_create_self_api_v1(uuid,text) RETURNS text LANGUAGE sql SECURITY DEFINER AS $$ SELECT 'human'::text $$;
CREATE FUNCTION titus.require_authoring_access_v1() RETURNS text LANGUAGE sql SECURITY DEFINER AS $$ SELECT 'authoring_grant_current_active_v1'::text $$;
REVOKE ALL ON FUNCTION atlas.private_course_create_operation_core_v1(uuid,uuid,uuid,text),public.shared_atlas_private_course_create_service_v1(text,uuid,text),public.shared_teaching_course_create_self_api_v1(uuid,text),titus.require_authoring_access_v1() FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.shared_teaching_course_create_self_api_v1(uuid,text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.shared_atlas_private_course_create_service_v1(text,uuid,text) TO service_role;
