-- Fixed-scope read-only catalog snapshot, no user records or function bodies.
\set ON_ERROR_STOP on
BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY;
SET LOCAL search_path=pg_catalog;
SET LOCAL statement_timeout='15s';
WITH targets(signature) AS (VALUES
 ('public.neim_musician_self_read_v1()'),
 ('public.neim_musician_self_compare_and_set_v1(uuid,jsonb)')
), f AS (
 SELECT t.signature,p.oid,p.proowner,p.prosecdef,p.proconfig,p.proacl,md5(p.prosrc) AS body_md5
 FROM targets t LEFT JOIN pg_proc p ON p.oid=to_regprocedure(t.signature)
), details AS (
 SELECT signature,oid IS NOT NULL AS present,pg_get_userbyid(proowner) AS owner,
 prosecdef AS security_definer,proconfig AS configuration,body_md5,
 has_function_privilege('anon',oid,'EXECUTE') AS anon_execute,
 has_function_privilege('authenticated',oid,'EXECUTE') AS authenticated_execute,
 has_function_privilege('service_role',oid,'EXECUTE') AS service_execute,
 coalesce((SELECT jsonb_agg(jsonb_build_object('grantee',CASE WHEN a.grantee=0 THEN 'PUBLIC' ELSE pg_get_userbyid(a.grantee) END,
 'grantor',pg_get_userbyid(a.grantor),'privilege',a.privilege_type,'grantable',a.is_grantable)
 ORDER BY CASE WHEN a.grantee=0 THEN 'PUBLIC' ELSE pg_get_userbyid(a.grantee) END,pg_get_userbyid(a.grantor),a.privilege_type,a.is_grantable)
 FROM aclexplode(coalesce(proacl,acldefault('f',proowner))) a),'[]'::jsonb) AS acl
 FROM f
)
SELECT jsonb_build_object('format','neim-v1-acl-parity','functions',jsonb_agg(to_jsonb(details) ORDER BY signature)) FROM details;
ROLLBACK;
