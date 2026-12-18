-- Exact installed Radio relay ACL evidence; metadata only, read-only.
BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY;
SET LOCAL search_path=pg_catalog;
WITH targets(signature) AS (VALUES
 ('public.titus_radio_shared_listener_page_api_v1(uuid)'),
 ('public.titus_radio_shared_listener_asset_api_v1(uuid,uuid,uuid)')
), facts AS (
 SELECT t.signature, pg_get_userbyid(p.proowner) AS owner,
 p.prosecdef AS security_definer, md5(pg_get_functiondef(p.oid)) AS body_hash,
 has_function_privilege('anon',p.oid,'EXECUTE') AS anon_execute,
 has_function_privilege('authenticated',p.oid,'EXECUTE') AS authenticated_execute,
 has_function_privilege('service_role',p.oid,'EXECUTE') AS service_role_execute,
 coalesce((SELECT jsonb_agg(jsonb_build_array(
 CASE WHEN a.grantee=0 THEN 'PUBLIC' ELSE pg_get_userbyid(a.grantee) END,
 pg_get_userbyid(a.grantor),a.privilege_type,a.is_grantable)
 ORDER BY CASE WHEN a.grantee=0 THEN 'PUBLIC' ELSE pg_get_userbyid(a.grantee) END,
 pg_get_userbyid(a.grantor),a.privilege_type,a.is_grantable)
 FROM aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) a),'[]'::jsonb) AS acl
 FROM targets t LEFT JOIN pg_proc p ON p.oid=to_regprocedure(t.signature)
)
SELECT jsonb_object_agg(signature,to_jsonb(facts)-'signature') FROM facts;
ROLLBACK;
