-- Fixed eight-function catalog inspection, read-only; no records or function bodies.
\set ON_ERROR_STOP on
BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY;
SET LOCAL search_path=pg_catalog;
SET LOCAL statement_timeout='15s';
SET LOCAL lock_timeout='3s';
WITH targets(signature) AS (VALUES
 ('atlas.personal_connected_task_choices_self_api_v1()'),
 ('public.personal_connected_task_choices_self_api_v1()'),
 ('atlas.create_connected_personal_task_self_api_v1(text,date,uuid,uuid)'),
 ('public.create_connected_personal_task_self_api_v1(text,date,uuid,uuid)'),
 ('atlas.create_self_ledger_task_self_api_v1(uuid,text,date,uuid)'),
 ('public.create_self_ledger_task_self_api_v1(uuid,text,date,uuid)'),
 ('atlas.create_contextual_ledger_work_self_api_v1(uuid,uuid,uuid,text,uuid,date,boolean,uuid)'),
 ('public.create_contextual_ledger_work_self_api_v1(uuid,uuid,uuid,text,uuid,date,boolean,uuid)')
), catalog AS (
 SELECT t.signature, p.oid, p.proowner, p.pronamespace, p.prosecdef,
        p.proconfig, p.proacl, md5(p.prosrc) AS body_md5
 FROM targets t LEFT JOIN pg_proc p ON p.oid=to_regprocedure(t.signature)
), details AS (
 SELECT signature, oid IS NOT NULL AS present, pg_get_userbyid(proowner) AS owner,
        prosecdef AS security_definer, proconfig AS configuration, body_md5,
        has_function_privilege('anon',oid,'EXECUTE') AS anon_execute,
        has_function_privilege('authenticated',oid,'EXECUTE') AS authenticated_execute,
        has_function_privilege('service_role',oid,'EXECUTE') AS service_execute,
        coalesce((SELECT jsonb_agg(jsonb_build_object(
          'grantee',CASE WHEN a.grantee=0 THEN 'PUBLIC' ELSE pg_get_userbyid(a.grantee) END,
          'grantor',pg_get_userbyid(a.grantor),'privilege',a.privilege_type,
          'grantable',a.is_grantable) ORDER BY a.grantee=0 DESC,pg_get_userbyid(a.grantee),pg_get_userbyid(a.grantor),a.privilege_type,a.is_grantable)
          FROM aclexplode(coalesce(proacl,acldefault('f',proowner))) a),'[]'::jsonb) AS acl,
        coalesce((SELECT jsonb_agg(jsonb_build_object(
          'scope',CASE WHEN d.defaclnamespace=0 THEN 'global' ELSE n.nspname END,
          'grantee',CASE WHEN a.grantee=0 THEN 'PUBLIC' ELSE pg_get_userbyid(a.grantee) END,
          'privilege',a.privilege_type,'grantable',a.is_grantable)
          ORDER BY d.defaclnamespace=0 DESC,n.nspname,pg_get_userbyid(a.grantee),a.privilege_type,a.is_grantable)
          FROM pg_default_acl d LEFT JOIN pg_namespace n ON n.oid=d.defaclnamespace
          CROSS JOIN LATERAL aclexplode(d.defaclacl) a
          WHERE d.defaclobjtype='f' AND d.defaclrole=catalog.proowner
            AND d.defaclnamespace IN (0,catalog.pronamespace)),'[]'::jsonb) AS function_default_acl
 FROM catalog
)
SELECT jsonb_build_object('scope','ordinary-work-source-catalog-v1','functions',jsonb_agg(to_jsonb(details) ORDER BY signature)) FROM details;
ROLLBACK;
