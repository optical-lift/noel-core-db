DO $check$
DECLARE name text;
BEGIN
 IF position('require_human_authoring_access_v1' IN pg_get_functiondef('public.shared_teaching_course_create_self_api_v1(uuid,text)'::regprocedure))=0 OR
 position('authoring_grant_current_active_v1' IN pg_get_functiondef('public.shared_atlas_private_course_create_service_v1(text,uuid,text)'::regprocedure))=0 OR
 position('authoring_grant_current_active_v1' IN pg_get_functiondef('titus.require_authoring_access_v1()'::regprocedure))=0 OR
 has_function_privilege('authenticated','atlas.private_course_create_operation_core_v1(uuid,uuid,uuid,text)','EXECUTE') OR
 has_function_privilege('service_role','atlas.private_course_create_operation_core_v1(uuid,uuid,uuid,text)','EXECUTE') OR
 has_function_privilege('anon','public.shared_teaching_course_create_self_api_v1(uuid,text)','EXECUTE') THEN RAISE EXCEPTION 'human/delegated authority separation differs'; END IF;
 FOREACH name IN ARRAY ARRAY['public.shared_private_atlas_carrier_enroll_self_api_v1(uuid,timestamp with time zone)','public.shared_private_atlas_carrier_enroll_working_self_api_v1(uuid,timestamp with time zone)','public.shared_private_atlas_carrier_enroll_standing_self_api_v1(uuid)','public.shared_private_atlas_carrier_enroll_management_self_api_v1(uuid,text,timestamp with time zone)'] LOOP
 IF position('PERFORM titus.require_authoring_access_v1();' IN pg_get_functiondef(to_regprocedure(name)))=0 THEN RAISE EXCEPTION 'pilot enrollment prerequisite missing: %',name; END IF;
 END LOOP;
END $check$;
