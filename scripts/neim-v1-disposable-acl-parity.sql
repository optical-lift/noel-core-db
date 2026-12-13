-- Clone only: gate source/clone comparison first, never apply to hosted DB.
BEGIN;
SET LOCAL search_path=pg_catalog;
DO $guard$
DECLARE f regprocedure;
BEGIN
 IF current_setting('neim.disposable_acl_parity',true) IS DISTINCT FROM 'true'
 OR current_database()<>'postgres' OR current_user<>'postgres'
 OR inet_server_addr() IS NULL OR inet_server_port()<>5432 THEN
  RAISE EXCEPTION 'REFUSE Neim ACL repair outside disposable clone';
 END IF;
 FOREACH f IN ARRAY ARRAY['public.neim_musician_self_read_v1()'::regprocedure,
 'public.neim_musician_self_compare_and_set_v1(uuid,jsonb)'::regprocedure] LOOP
  IF NOT EXISTS (SELECT 1 FROM pg_proc p WHERE p.oid=f
   AND p.proowner='postgres'::regrole AND p.prosecdef
   AND p.proconfig=ARRAY['search_path=""']
   AND p.proacl IS NOT NULL
   AND (SELECT count(*) FROM aclexplode(p.proacl) a WHERE a.grantee=ANY(ARRAY['postgres'::regrole,'authenticated'::regrole]::oid[]) AND a.grantor=p.proowner AND a.privilege_type='EXECUTE' AND NOT a.is_grantable)=2
   AND NOT EXISTS (SELECT 1 FROM aclexplode(p.proacl) a WHERE a.grantor<>p.proowner OR a.privilege_type<>'EXECUTE' OR a.is_grantable OR a.grantee<>ALL(ARRAY[0::oid,'postgres'::regrole::oid,'authenticated'::regrole::oid,'anon'::regrole::oid,'service_role'::regrole::oid]))
  ) THEN RAISE EXCEPTION 'REFUSE unexpected local Neim ACL'; END IF;
 END LOOP;
END
$guard$;
REVOKE EXECUTE ON FUNCTION public.neim_musician_self_read_v1(),public.neim_musician_self_compare_and_set_v1(uuid,jsonb) FROM PUBLIC,anon,service_role RESTRICT;
COMMIT;
