BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY;
SET LOCAL search_path=pg_catalog;
WITH targets(signature) AS (VALUES
 ('atlas.private_course_create_operation_core_v1(uuid,uuid,uuid,text)'),
 ('public.shared_atlas_private_course_create_service_v1(text,uuid,text)'),
 ('public.shared_teaching_course_create_self_api_v1(uuid,text)'),
 ('titus.require_authoring_access_v1()')
), facts AS (
 SELECT t.signature, pg_get_userbyid(p.proowner) AS owner,
 p.prosecdef AS security_definer, md5(p.prosrc) AS body_hash,
 position('require_human_authoring_access_v1' in p.prosrc)>0 AS human_guard,
 position('authoring_grant_current_active_v1' in p.prosrc)>0 AS pilot_guard,
 has_function_privilege('anon',p.oid,'EXECUTE') AS anon_execute,
 has_function_privilege('authenticated',p.oid,'EXECUTE') AS authenticated_execute,
 has_function_privilege('service_role',p.oid,'EXECUTE') AS service_role_execute,
 coalesce((SELECT jsonb_agg(jsonb_build_array(
 CASE WHEN a.grantee=0 THEN 'PUBLIC' ELSE pg_get_userbyid(a.grantee) END,
 pg_get_userbyid(a.grantor),a.privilege_type,a.is_grantable)
 ORDER BY a.grantee,a.grantor,a.privilege_type,a.is_grantable)
 FROM aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) a),'[]'::jsonb) AS acl
 FROM targets t LEFT JOIN pg_proc p ON p.oid=to_regprocedure(t.signature)
)
SELECT jsonb_object_agg(signature,to_jsonb(facts)-'signature') FROM facts;
ROLLBACK;
