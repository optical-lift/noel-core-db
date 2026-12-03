-- Read-only, fixed-scope catalog inspection. Use only in Noel's authorized
-- protected snapshot step or against its disposable local clone.
\set ON_ERROR_STOP on
BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY;
SET LOCAL search_path = pg_catalog;
SET LOCAL statement_timeout = '15s';
SET LOCAL lock_timeout = '3s';
WITH targets(signature, expected_service) AS (VALUES
 ('public.shared_private_atlas_carrier_admit_management_service_v1(text,text,uuid)', true),
 ('public.shared_delegated_course_management_write_service_v1(text,uuid,text,uuid,uuid,integer,jsonb)', true),
 ('atlas.require_private_course_management_v1(text,uuid,text,boolean)', false)
), f AS (
 SELECT t.*, p.oid, p.proowner, p.pronamespace, p.prosecdef, p.proconfig, p.proacl
 FROM targets t LEFT JOIN pg_proc p ON p.oid = to_regprocedure(t.signature)
), details AS (
 SELECT signature, expected_service, oid IS NOT NULL AS present,
  pg_get_userbyid(proowner) AS owner, prosecdef AS security_definer, proconfig AS configuration,
  CASE WHEN oid IS NULL THEN NULL ELSE proacl IS NULL END AS uses_builtin_default_acl,
  CASE WHEN oid IS NULL THEN NULL ELSE has_function_privilege('anon', oid, 'EXECUTE') END AS anon_execute,
  CASE WHEN oid IS NULL THEN NULL ELSE has_function_privilege('authenticated', oid, 'EXECUTE') END AS authenticated_execute,
  CASE WHEN oid IS NULL THEN NULL ELSE has_function_privilege('service_role', oid, 'EXECUTE') END AS service_execute,
  COALESCE((SELECT jsonb_agg(jsonb_build_object(
    'grantee', CASE WHEN a.grantee = 0 THEN 'PUBLIC' ELSE pg_get_userbyid(a.grantee) END,
    'grantor', pg_get_userbyid(a.grantor), 'privilege', a.privilege_type,
    'grantable', a.is_grantable) ORDER BY a.grantee = 0 DESC,
    pg_get_userbyid(a.grantee), pg_get_userbyid(a.grantor), a.privilege_type, a.is_grantable)
   FROM aclexplode(COALESCE(f.proacl, acldefault('f', f.proowner))) a), '[]'::jsonb) AS acl,
  COALESCE((SELECT jsonb_agg(jsonb_build_object(
    'scope', CASE WHEN d.defaclnamespace = 0 THEN 'global' ELSE n.nspname END,
    'owner', pg_get_userbyid(d.defaclrole),
    'grantee', CASE WHEN a.grantee = 0 THEN 'PUBLIC' ELSE pg_get_userbyid(a.grantee) END,
    'grantor', pg_get_userbyid(a.grantor), 'privilege', a.privilege_type,
    'grantable', a.is_grantable) ORDER BY d.defaclnamespace = 0 DESC, n.nspname,
    a.grantee = 0 DESC, pg_get_userbyid(a.grantee), pg_get_userbyid(a.grantor), a.privilege_type, a.is_grantable)
   FROM pg_default_acl d LEFT JOIN pg_namespace n ON n.oid = d.defaclnamespace
   CROSS JOIN LATERAL aclexplode(d.defaclacl) a
   WHERE d.defaclobjtype = 'f' AND d.defaclrole = f.proowner
     AND (d.defaclnamespace = 0 OR d.defaclnamespace = f.pronamespace)), '[]'::jsonb) AS function_default_acl
 FROM f
)
SELECT jsonb_build_object('format', 'sk101-acl-catalog-v1', 'functions',
 jsonb_agg(to_jsonb(details) ORDER BY signature)) FROM details;
ROLLBACK;
