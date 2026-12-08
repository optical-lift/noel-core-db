-- Disposable-clone assertions only. Run after ledger_scope_held.sql.
DO $assert$
DECLARE f oid; r text; p record;
BEGIN
 f:=to_regprocedure('atlas.operational_discovery_ledger_scope_v1(uuid,uuid,uuid,text,uuid,integer)');
 IF f IS NULL THEN RAISE EXCEPTION 'missing private discovery projection'; END IF;
 SELECT prosecdef,provolatile,proconfig INTO p FROM pg_proc WHERE oid=f;
 IF p.prosecdef OR p.provolatile<>'s' OR p.proconfig IS DISTINCT FROM ARRAY['search_path=pg_catalog']::text[] THEN
   RAISE EXCEPTION 'unexpected discovery execution context';
 END IF;
 FOREACH r IN ARRAY ARRAY['anon','authenticated','service_role'] LOOP
   IF has_function_privilege(r,f,'EXECUTE') THEN RAISE EXCEPTION 'unexpected execute: %',r; END IF;
 END LOOP;
 IF EXISTS (SELECT 1 FROM pg_proc q CROSS JOIN LATERAL aclexplode(coalesce(q.proacl,acldefault('f',q.proowner))) x
             WHERE q.oid=f AND x.grantee=0 AND x.privilege_type='EXECUTE') THEN
   RAISE EXCEPTION 'public execute';
 END IF;
 IF EXISTS (SELECT 1 FROM atlas.agent_command_definitions WHERE command_key IN
    ('operational.ledger.discover','teaching.institution.course.discover')) THEN
   RAISE EXCEPTION 'candidate must not register commands';
 END IF;
 IF atlas.operational_discovery_ledger_scope_v1(NULL,NULL,NULL,'operational.ledger.discover',NULL,10) IS NOT NULL THEN
   RAISE EXCEPTION 'null authority disclosed';
 END IF;
END
$assert$;
