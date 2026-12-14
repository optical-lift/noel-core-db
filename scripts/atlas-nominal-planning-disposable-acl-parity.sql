-- TEST ONLY. No production migration. Proven exact clone-only extra direct grants.
BEGIN;
DO $before$
DECLARE
  f pg_proc%rowtype;
  s record;
  owner_oid oid := 'postgres'::regrole::oid;
  auth_oid oid := 'authenticated'::regrole::oid;
  anon_oid oid := 'anon'::regrole::oid;
  service_oid oid := 'service_role'::regrole::oid;
BEGIN
  IF current_setting('nominal_planning.disposable_clone',true) IS DISTINCT FROM 'true'
     OR current_database()<>'postgres' THEN
    RAISE EXCEPTION 'REFUSE nominal planning ACL parity outside disposable clone';
  END IF;
  FOR s IN SELECT * FROM (VALUES
    ('public.personal_day_arbitration_and_fit_self_api_v1(date,uuid,integer)',
     'SELECT atlas.personal_day_arbitration_and_fit_self_api_v1(p_service_date,p_work_item_id,p_duration_minutes);'),
    ('public.personal_day_commitment_correspondence_self_api_v1(date)',
     'SELECT atlas.personal_day_commitment_correspondence_self_api_v1(p_service_date);')
  ) AS wrappers(signature,body)
  LOOP
    SELECT * INTO f FROM pg_proc WHERE oid=to_regprocedure(s.signature);
    IF f.oid IS NULL OR f.proowner<>owner_oid OR NOT f.prosecdef
       OR f.provolatile<>'s' OR f.prorettype<>'jsonb'::regtype
       OR f.prolang<>(SELECT oid FROM pg_language WHERE lanname='sql')
       OR f.proconfig IS DISTINCT FROM ARRAY['search_path=""']
       OR btrim(f.prosrc,E' \n\r\t') IS DISTINCT FROM s.body
       OR f.proacl IS NULL
       OR NOT has_function_privilege('authenticated',f.oid,'EXECUTE')
       OR EXISTS (SELECT 1 FROM aclexplode(f.proacl) a
         WHERE a.grantor<>owner_oid OR a.grantee NOT IN (owner_oid,auth_oid,anon_oid,service_oid)
           OR a.privilege_type<>'EXECUTE' OR a.is_grantable)
       OR NOT EXISTS (SELECT 1 FROM aclexplode(f.proacl) a WHERE a.grantee=owner_oid)
       OR NOT EXISTS (SELECT 1 FROM aclexplode(f.proacl) a WHERE a.grantee=auth_oid)
       OR (has_function_privilege('anon',f.oid,'EXECUTE') AND NOT EXISTS
         (SELECT 1 FROM aclexplode(f.proacl) a WHERE a.grantee=anon_oid))
       OR (has_function_privilege('service_role',f.oid,'EXECUTE') AND NOT EXISTS
         (SELECT 1 FROM aclexplode(f.proacl) a WHERE a.grantee=service_oid))
    THEN RAISE EXCEPTION 'REFUSE nominal planning unexpected wrapper source or ACL: %',s.signature; END IF;
  END LOOP;
  FOR s IN SELECT * FROM (VALUES
    ('atlas.personal_day_arbitration_and_fit_self_api_v1(date,uuid,integer)',true),
    ('atlas.personal_cumulative_planning_evidence_internal_v1(date,uuid)',false)
  ) AS internals(signature,definer)
  LOOP
    SELECT * INTO f FROM pg_proc WHERE oid=to_regprocedure(s.signature);
    IF f.oid IS NULL OR f.proowner<>owner_oid OR f.prosecdef IS DISTINCT FROM s.definer
       OR f.proacl IS NULL
       OR f.proacl::text IS DISTINCT FROM '{postgres=X/postgres}'
       OR has_function_privilege('anon',f.oid,'EXECUTE')
       OR has_function_privilege('authenticated',f.oid,'EXECUTE')
       OR has_function_privilege('service_role',f.oid,'EXECUTE')
    THEN RAISE EXCEPTION 'REFUSE nominal planning unexpected private ACL: %',s.signature; END IF;
  END LOOP;
END
$before$;
-- Only the proven extra direct grants, only in the disposable clone.
REVOKE EXECUTE ON FUNCTION public.personal_day_arbitration_and_fit_self_api_v1(date,uuid,integer) FROM anon,service_role;
REVOKE EXECUTE ON FUNCTION public.personal_day_commitment_correspondence_self_api_v1(date) FROM anon,service_role;
DO $after$
DECLARE s text; f pg_proc%rowtype;
BEGIN
  FOREACH s IN ARRAY ARRAY[
    'public.personal_day_arbitration_and_fit_self_api_v1(date,uuid,integer)',
    'public.personal_day_commitment_correspondence_self_api_v1(date)'
  ] LOOP
    SELECT * INTO f FROM pg_proc WHERE oid=to_regprocedure(s);
    IF f.oid IS NULL OR f.proacl IS NULL
       OR has_function_privilege('anon',f.oid,'EXECUTE')
       OR NOT has_function_privilege('authenticated',f.oid,'EXECUTE')
       OR has_function_privilege('service_role',f.oid,'EXECUTE')
       OR (SELECT count(*) FROM aclexplode(f.proacl))<>2
       OR EXISTS (SELECT 1 FROM aclexplode(f.proacl) a
          WHERE a.grantor<>'postgres'::regrole::oid OR a.grantee NOT IN
            ('postgres'::regrole::oid,'authenticated'::regrole::oid)
            OR a.privilege_type<>'EXECUTE' OR a.is_grantable)
    THEN RAISE EXCEPTION 'REFUSE nominal planning clone parity postcondition: %',s; END IF;
  END LOOP;
END
$after$;
COMMIT;
SELECT 'PASS exact nominal planning disposable public wrapper ACL parity';
