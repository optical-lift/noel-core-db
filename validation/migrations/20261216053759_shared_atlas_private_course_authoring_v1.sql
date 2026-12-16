-- Installation-only smoke; genuine signed lifecycle already accepted locally.
-- Does not create grants, credentials, real Courses or test identities.
DO $check$
DECLARE r record; f oid; role_name text;
BEGIN
 FOR r IN SELECT * FROM (VALUES
 ('atlas.private_course_outline_read_operation_core_v1(uuid,uuid)',NULL::text,false),
 ('atlas.private_course_material_read_operation_core_v1(uuid,uuid)',NULL::text,false),
 ('atlas.private_course_unit_read_operation_core_v1(uuid,uuid)',NULL::text,false),
 ('atlas.private_course_unit_create_operation_core_v1(uuid,uuid,uuid,uuid,uuid,text,text)',NULL::text,false),
 ('atlas.private_course_material_save_operation_core_v1(uuid,uuid,uuid,uuid,uuid,integer,text)',NULL::text,false),
 ('atlas.private_course_unit_save_operation_core_v1(uuid,uuid,uuid,uuid,uuid,integer,text)',NULL::text,false),
 ('atlas.private_course_management_read_core_v1(uuid,text,uuid,uuid,text)',NULL::text,false),
 ('atlas.private_course_management_write_core_v1(uuid,uuid,uuid,text,uuid,uuid,integer,jsonb)',NULL::text,false),
 ('atlas.require_delegated_private_course_v1(uuid,uuid,boolean)',NULL::text,false),
 ('public.shared_atlas_operational_extensions_status_self_v3()','authenticated',true),
 ('public.shared_atlas_private_course_authoring_read_service_v1(text,text,uuid,uuid,uuid,text)','service_role',true),
 ('public.shared_atlas_private_course_authoring_write_service_v1(text,text,uuid,uuid,uuid,integer,jsonb)','service_role',true),
 ('public.shared_teaching_confirm_composition_removal_self_v1(uuid,uuid,integer,jsonb)','authenticated',true)
 ) v(signature,allowed_role,definer) LOOP
 f:=to_regprocedure(r.signature);
 IF f IS NULL OR (SELECT prosecdef FROM pg_proc WHERE oid=f) IS DISTINCT FROM r.definer
 OR (SELECT proconfig FROM pg_proc WHERE oid=f) IS DISTINCT FROM ARRAY['search_path=pg_catalog']::text[]
 THEN RAISE EXCEPTION 'Authoring function metadata mismatch: %',r.signature; END IF;
 FOREACH role_name IN ARRAY ARRAY['anon','authenticated','service_role'] LOOP
 IF has_function_privilege(role_name,f,'EXECUTE') IS DISTINCT FROM coalesce(role_name=r.allowed_role,false)
 THEN RAISE EXCEPTION 'Authoring ACL mismatch: % %',r.signature,role_name; END IF;
 END LOOP;
 IF EXISTS(SELECT 1 FROM pg_proc p CROSS JOIN LATERAL aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) a
 WHERE p.oid=f AND a.grantee=0 AND a.privilege_type='EXECUTE') THEN
 RAISE EXCEPTION 'Authoring PUBLIC execute: %',r.signature; END IF;
 END LOOP;
 IF atlas.operational_extension_commands_v1('private_course_authoring') IS DISTINCT FROM
 ARRAY['teaching.private.course.authoring.read','teaching.private.course.authoring.write'] THEN
 RAISE EXCEPTION 'Authoring command family mismatch'; END IF;
 IF (SELECT count(*) FROM atlas.agent_command_definitions WHERE command_version=1 AND status='active'
 AND scope_kind='personal' AND confirmation_requirement='none' AND target_contract->>'kind'='principal'
 AND ((command_key='teaching.private.course.authoring.read' AND execution_class='read') OR
 (command_key='teaching.private.course.authoring.write' AND execution_class='commit')))<>2 THEN
 RAISE EXCEPTION 'Authoring command registry mismatch'; END IF;
 IF EXISTS(SELECT 1 FROM atlas.delegated_agent_authorizations WHERE allowed_command_keys&&ARRAY['teaching.private.course.authoring.read','teaching.private.course.authoring.write']) THEN
 RAISE EXCEPTION 'Installation unexpectedly enrolled an authoring grant'; END IF;
END
$check$;
