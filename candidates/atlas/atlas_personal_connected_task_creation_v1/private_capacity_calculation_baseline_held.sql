-- HELD, disposable clone only. No runtime release or new access.
-- Source fence must pass independently on both fresh variants.
BEGIN;
DO $capacity_preimage$
DECLARE f pg_proc%rowtype; t pg_proc%rowtype;
BEGIN
  SELECT * INTO f FROM pg_proc WHERE oid=to_regprocedure('atlas.principal_capacity_day_state_v1(uuid,date)');
  SELECT * INTO t FROM pg_proc WHERE oid=to_regprocedure('atlas.principal_authoritative_timezone_v1(uuid)');
  IF f.oid IS NULL OR t.oid IS NULL
    OR md5(pg_get_functiondef(f.oid)) IS DISTINCT FROM 'b9639e6ba140e50d8ca16d0b0197bc38'
    OR md5(pg_get_functiondef(t.oid)) IS DISTINCT FROM 'f2318fce3a8ec89ebaa5751e18231a84'
    OR f.proowner::regrole::text IS DISTINCT FROM 'postgres'
    OR t.proowner::regrole::text IS DISTINCT FROM 'postgres'
    OR f.proacl IS NULL OR t.proacl IS NULL
    OR NOT (f.proacl @> ARRAY['postgres=X/postgres','authenticated=X/postgres','service_role=X/postgres']::aclitem[]
         AND f.proacl <@ ARRAY['postgres=X/postgres','authenticated=X/postgres','service_role=X/postgres']::aclitem[])
    OR NOT (t.proacl @> ARRAY['postgres=X/postgres']::aclitem[] AND t.proacl <@ ARRAY['postgres=X/postgres']::aclitem[])
    OR has_function_privilege('anon',f.oid,'EXECUTE')
    OR NOT has_function_privilege('authenticated',f.oid,'EXECUTE')
    OR NOT has_function_privilege('service_role',f.oid,'EXECUTE')
    OR has_function_privilege('anon',t.oid,'EXECUTE')
    OR has_function_privilege('authenticated',t.oid,'EXECUTE')
    OR has_function_privilege('service_role',t.oid,'EXECUTE')
    OR to_regprocedure('atlas.principal_capacity_day_calculation_internal_v1(uuid,date)') IS NOT NULL
    OR to_regprocedure('public.principal_capacity_day_calculation_internal_v1(uuid,date)') IS NOT NULL
  THEN RAISE EXCEPTION 'Exact installed capacity or timezone source/ACL preimage differs'; END IF;
END;
$capacity_preimage$;
COMMIT;
