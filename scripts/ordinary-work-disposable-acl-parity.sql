-- TEST ONLY: exact clone restoration parity; source/clone comparator must first return repair.
-- Do not use on a linked/hosted database. No release migration identity.
BEGIN;
SET LOCAL search_path=pg_catalog;
DO $guard$
DECLARE f regprocedure;
BEGIN
 IF current_setting('atlas.ordinary_work_disposable_clone',true) IS DISTINCT FROM 'true'
    OR current_database()<>'postgres' OR current_user<>'postgres'
    OR inet_server_addr() IS NULL
 THEN RAISE EXCEPTION 'REFUSE ordinary Work ACL parity outside disposable clone'; END IF;
 FOREACH f IN ARRAY ARRAY[
   'public.personal_connected_task_choices_self_api_v1()'::regprocedure,
   'public.create_connected_personal_task_self_api_v1(text,date,uuid,uuid)'::regprocedure,
   'public.create_self_ledger_task_self_api_v1(uuid,text,date,uuid)'::regprocedure,
   'public.create_contextual_ledger_work_self_api_v1(uuid,uuid,uuid,text,uuid,date,boolean,uuid)'::regprocedure
 ] LOOP
   IF NOT EXISTS(SELECT 1 FROM pg_proc p WHERE p.oid=f AND p.proacl IS NOT NULL
      AND p.proowner='postgres'::regrole AND NOT p.prosecdef
      AND p.proconfig=ARRAY['search_path=""']
      AND (SELECT count(*) FROM aclexplode(p.proacl))=4
      AND (SELECT count(*) FROM aclexplode(p.proacl) a
           WHERE a.grantor=p.proowner AND a.grantee=ANY(ARRAY[
             'postgres'::regrole,'anon'::regrole,'authenticated'::regrole,'service_role'::regrole]::oid[])
           AND a.privilege_type='EXECUTE' AND NOT a.is_grantable)=4
      AND has_function_privilege('anon',p.oid,'EXECUTE')
      AND has_function_privilege('authenticated',p.oid,'EXECUTE')
      AND has_function_privilege('service_role',p.oid,'EXECUTE'))
   THEN RAISE EXCEPTION 'REFUSE unexpected local composer ACL: %',f; END IF;
 END LOOP;
END
$guard$;
REVOKE EXECUTE ON FUNCTION
  public.personal_connected_task_choices_self_api_v1(),
  public.create_connected_personal_task_self_api_v1(text,date,uuid,uuid),
  public.create_self_ledger_task_self_api_v1(uuid,text,date,uuid),
  public.create_contextual_ledger_work_self_api_v1(uuid,uuid,uuid,text,uuid,date,boolean,uuid)
FROM anon,service_role RESTRICT;
COMMIT;
