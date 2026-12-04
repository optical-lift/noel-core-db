-- Read-only catalog postconditions for the held edition-rights candidate.
-- Run AFTER exact candidate installation in the governed disposable clone.
-- Not signed behavioral acceptance; no business rows or credentials read.
DO $check$
DECLARE
  t oid := to_regclass('atlas.teaching_course_institution_delivery_rights');
  f oid; signature text; role_name text; priv text; p record;
BEGIN
  IF t IS NULL OR NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_class WHERE oid=t AND relrowsecurity
  ) THEN RAISE EXCEPTION 'Edition rights table missing or RLS disabled'; END IF;

  FOREACH role_name IN ARRAY ARRAY['anon','authenticated','service_role'] LOOP
    FOREACH priv IN ARRAY ARRAY['SELECT','INSERT','UPDATE','DELETE','TRUNCATE','REFERENCES','TRIGGER'] LOOP
      IF pg_catalog.has_table_privilege(role_name,t,priv) THEN
        RAISE EXCEPTION 'Unexpected direct edition rights table privilege: % %', role_name,priv;
      END IF;
    END LOOP;
  END LOOP;
  IF EXISTS (
    SELECT 1 FROM pg_catalog.pg_class c
    CROSS JOIN LATERAL pg_catalog.aclexplode(coalesce(c.relacl,pg_catalog.acldefault('r',c.relowner))) a
    WHERE c.oid=t AND a.grantee=0
  ) THEN RAISE EXCEPTION 'PUBLIC edition rights table grant'; END IF;

  FOREACH signature IN ARRAY ARRAY[
    'public.shared_teaching_institution_delivery_right_offer_self_api_v1(uuid,uuid,uuid,uuid)',
    'public.shared_teaching_institution_delivery_right_decide_self_api_v1(uuid,text)'
  ] LOOP
    f:=to_regprocedure(signature);
    IF f IS NULL THEN RAISE EXCEPTION 'Missing exact API: %',signature; END IF;
    SELECT prosecdef,provolatile,proconfig,proacl,proowner INTO STRICT p
      FROM pg_catalog.pg_proc WHERE oid=f;
    IF NOT p.prosecdef OR p.provolatile<>'v'
       OR NOT coalesce(p.proconfig @> ARRAY['search_path=pg_catalog'],false)
    THEN RAISE EXCEPTION 'Unexpected API execution context: %',signature; END IF;
    IF NOT pg_catalog.has_function_privilege('authenticated',f,'EXECUTE')
       OR pg_catalog.has_function_privilege('anon',f,'EXECUTE')
       OR pg_catalog.has_function_privilege('service_role',f,'EXECUTE')
       OR EXISTS (SELECT 1 FROM pg_catalog.aclexplode(coalesce(p.proacl,pg_catalog.acldefault('f',p.proowner))) a WHERE a.grantee=0 AND a.privilege_type='EXECUTE')
    THEN RAISE EXCEPTION 'Unexpected API execute ACL: %',signature; END IF;
  END LOOP;

  IF NOT EXISTS (SELECT 1 FROM pg_catalog.pg_constraint
    WHERE conrelid=t AND confrelid='atlas.teaching_course_versions'::regclass
      AND contype='f' AND convalidated
      AND pg_catalog.pg_get_constraintdef(oid) LIKE 'FOREIGN KEY (course_id, course_version_id)%')
  OR NOT EXISTS (SELECT 1 FROM pg_catalog.pg_constraint
    WHERE conrelid=t AND confrelid='atlas.teaching_course_version_curriculum_snapshots'::regclass
      AND contype='f' AND convalidated
      AND pg_catalog.pg_get_constraintdef(oid) LIKE 'FOREIGN KEY (course_version_id)%')
  THEN RAISE EXCEPTION 'Missing exact edition or sealed snapshot FK'; END IF;

  -- Keep the released origin distinction. Do not remove it merely to make an
  -- existing Ledger-origin Offering point at a Person-origin Course.
  IF NOT EXISTS (SELECT 1 FROM pg_catalog.pg_constraint
    WHERE conrelid='atlas.teaching_courses'::regclass
      AND conname='teaching_courses_complete_origin_v1' AND convalidated
      AND pg_catalog.pg_get_constraintdef(oid) LIKE '%ledger_id IS NULL%'
      AND pg_catalog.pg_get_constraintdef(oid) LIKE '%ledger_id IS NOT NULL%')
  THEN RAISE EXCEPTION 'Released Course origin constraint missing or changed'; END IF;
END
$check$;
SELECT 'PASS edition-rights catalog and ACL postconditions (not signed acceptance)' AS receipt;
