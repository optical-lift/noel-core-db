-- Test only. The offline parity gate must first authorize the exact delta.
BEGIN;
SET LOCAL search_path = pg_catalog;
DO $guard$
DECLARE
  f regprocedure;
BEGIN
  IF current_setting('sk101.disposable_clone', true) IS DISTINCT FROM 'true'
     OR current_database() <> 'postgres' OR current_user <> 'postgres'
     OR inet_server_addr() IS NULL
  THEN RAISE EXCEPTION 'REFUSE SK101 ACL repair outside disposable clone';
  END IF;
  FOREACH f IN ARRAY ARRAY[
    'public.shared_private_atlas_carrier_admit_management_service_v1(text,text,uuid)'::regprocedure,
    'public.shared_delegated_course_management_write_service_v1(text,uuid,text,uuid,uuid,integer,jsonb)'::regprocedure
  ] LOOP
    IF NOT EXISTS (
      SELECT 1 FROM pg_proc p WHERE p.oid=f AND p.proacl IS NOT NULL
      AND p.proowner='postgres'::regrole AND p.prosecdef
      AND p.proconfig=ARRAY['search_path=pg_catalog']
      AND (SELECT count(*) FROM aclexplode(p.proacl))=4
      AND (SELECT count(*) FROM aclexplode(p.proacl) a
           WHERE a.grantor=p.proowner AND a.grantee=ANY(ARRAY[
             'postgres'::regrole,'anon'::regrole,'authenticated'::regrole,'service_role'::regrole]::oid[])
           AND a.privilege_type='EXECUTE' AND NOT a.is_grantable)=4
    ) THEN RAISE EXCEPTION 'REFUSE SK101 unexpected local ACL';
    END IF;
  END LOOP;
END
$guard$;
REVOKE EXECUTE ON FUNCTION
  public.shared_private_atlas_carrier_admit_management_service_v1(text,text,uuid),
  public.shared_delegated_course_management_write_service_v1(text,uuid,text,uuid,uuid,integer,jsonb)
FROM anon, authenticated RESTRICT;
COMMIT;
