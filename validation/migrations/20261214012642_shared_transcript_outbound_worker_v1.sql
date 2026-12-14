-- Held shared outbound source postconditions. No production writes.
-- Retain the prior exact runtime and executor assertions. The namespace
-- contains one additional ungranted function; the executable count stays two.
-- Read-only source/ACL postconditions for held private executor candidate.
-- No real source, user, profile, media, publication or listener is written.
DO $private_executor_postconditions$
DECLARE
  role_name text := 'transcript_core_private_callback_executor_v1';
  f regprocedure;
  original regprocedure :=
    'transcript_core.register_verified_manuscript_original_v1(uuid,uuid,text,text,bigint,text)'::regprocedure;
  completion regprocedure :=
    'transcript_core.complete_verified_listening_production_v1(uuid,uuid,integer,uuid,text,jsonb,jsonb,jsonb)'::regprocedure;
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_roles r WHERE r.rolname=role_name
      AND NOT r.rolcanlogin AND NOT r.rolsuper AND NOT r.rolbypassrls
      AND NOT r.rolcreaterole AND NOT r.rolcreatedb AND NOT r.rolreplication
  ) THEN RAISE EXCEPTION 'Missing or overpowered NOLOGIN private executor'; END IF;
  IF NOT has_schema_privilege(role_name,'transcript_core_callback_v1','USAGE')
     OR has_schema_privilege(role_name,'transcript_core_callback_v1','CREATE')
     OR has_schema_privilege(role_name,'transcript_core','USAGE')
     OR has_schema_privilege(role_name,'auth','USAGE')
     OR has_schema_privilege(role_name,'storage','USAGE')
     OR has_schema_privilege('anon','transcript_core_callback_v1','USAGE')
     OR has_schema_privilege('authenticated','transcript_core_callback_v1','USAGE')
     OR has_schema_privilege('service_role','transcript_core_callback_v1','USAGE')
  THEN RAISE EXCEPTION 'Dedicated callback schema boundary or client grants changed'; END IF;
  IF (SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
      WHERE n.nspname='transcript_core_callback_v1')<>3
  THEN RAISE EXCEPTION 'Candidate callback namespace must contain exactly three functions, only two executable'; END IF;
  IF has_function_privilege(role_name,original,'EXECUTE')
     OR has_function_privilege(role_name,completion,'EXECUTE')
  THEN RAISE EXCEPTION 'Private role must not invoke original invoker functions'; END IF;
  IF EXISTS (
    SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
    WHERE n.nspname='transcript_core'
    AND c.relkind IN ('r','p','v','m','f')
    AND (has_table_privilege(role_name,c.oid,'SELECT') OR
         has_table_privilege(role_name,c.oid,'INSERT') OR
         has_table_privilege(role_name,c.oid,'UPDATE') OR
         has_table_privilege(role_name,c.oid,'DELETE'))
  ) THEN RAISE EXCEPTION 'Private executor acquired direct source table privilege'; END IF;

  FOREACH f IN ARRAY ARRAY[
    'transcript_core_callback_v1.private_register_verified_manuscript_original_v1(uuid,uuid,text,text,bigint,text)'::regprocedure,
    'transcript_core_callback_v1.private_complete_verified_listening_production_v1(uuid,uuid,integer,uuid,text,jsonb,jsonb,jsonb)'::regprocedure
  ] LOOP
    IF NOT EXISTS (
      SELECT 1 FROM pg_proc p WHERE p.oid=f AND p.prosecdef
        AND pg_get_userbyid(p.proowner)='postgres'
        AND p.proconfig @> ARRAY['search_path=pg_catalog']::text[]
    ) THEN RAISE EXCEPTION 'Private callback wrapper owner/definer/search_path mismatch'; END IF;
    IF NOT has_function_privilege(role_name,f,'EXECUTE')
       OR has_function_privilege('anon',f,'EXECUTE')
       OR has_function_privilege('authenticated',f,'EXECUTE')
       OR has_function_privilege('service_role',f,'EXECUTE')
    THEN RAISE EXCEPTION 'Private callback wrapper grant escaped executor'; END IF;
  END LOOP;
  IF (
    SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='transcript_core_callback_v1'
      AND has_function_privilege(role_name,p.oid,'EXECUTE')
  )<>2 THEN RAISE EXCEPTION 'Private executor has more than the two fixed callbacks'; END IF;
END $private_executor_postconditions$;

-- HELD source-only/read-only strict runtime role ACL postconditions.
-- Run on fictional PG17 or disposable full production-schema clone ONLY.
DO $runtime_postconditions$
DECLARE
  runtime text := 'transcript_core_private_callback_runtime_v1';
  executor text := 'transcript_core_private_callback_executor_v1';
  f regprocedure;
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_roles r JOIN pg_authid a ON a.oid=r.oid
    WHERE r.rolname=runtime AND r.rolcanlogin AND NOT r.rolinherit
      AND NOT r.rolsuper AND NOT r.rolbypassrls
      AND NOT r.rolcreaterole AND NOT r.rolcreatedb AND NOT r.rolreplication
      AND a.rolpassword IS NULL
  ) THEN RAISE EXCEPTION 'Runtime login must be powerless and passwordless'; END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_roles r WHERE r.rolname=executor
      AND NOT r.rolcanlogin AND NOT r.rolinherit
  ) THEN RAISE EXCEPTION 'Executor changed from NOLOGIN NOINHERIT'; END IF;

  -- EXACTLY one membership: SET-only into fixed executor, never inherited,
  -- never administrative, no unrelated role memberships or role delegates.
  IF (SELECT count(*)
      FROM pg_auth_members m JOIN pg_roles r ON r.oid=m.member
      WHERE r.rolname=runtime) <> 1 OR
     -- PostgreSQL 17 creator custody can include one inert
     -- postgres -> runtime administration edge: ADMIN TRUE but
     -- SET FALSE and INHERIT FALSE. Isolated fixtures may have zero.
     -- Reject extra edges or any different privilege-bearing member.
     (SELECT count(*)
      FROM pg_auth_members m JOIN pg_roles r ON r.oid=m.roleid
      WHERE r.rolname=runtime) > 1 OR
     EXISTS (
       SELECT 1 FROM pg_auth_members m
       JOIN pg_roles r ON r.oid=m.roleid
       JOIN pg_roles u ON u.oid=m.member
       WHERE r.rolname=runtime
         AND NOT (u.rolname='postgres' AND m.admin_option
                  AND NOT m.inherit_option AND NOT m.set_option)
     ) OR
     NOT EXISTS (
       SELECT 1 FROM pg_auth_members m
       JOIN pg_roles r ON r.oid=m.roleid
       JOIN pg_roles u ON u.oid=m.member
       WHERE r.rolname=executor AND u.rolname=runtime
         AND m.set_option AND NOT m.inherit_option AND NOT m.admin_option
     )
  THEN RAISE EXCEPTION 'Private runtime acquired unexpected role membership'; END IF;
  IF NOT pg_has_role(runtime,executor,'SET')
     OR pg_has_role(runtime,executor,'USAGE')
     OR pg_has_role('anon',executor,'SET')
     OR pg_has_role('authenticated',executor,'SET')
     OR pg_has_role('service_role',executor,'SET')
  THEN RAISE EXCEPTION 'SET authority or client denial changed'; END IF;

  IF has_schema_privilege(runtime,'transcript_core_callback_v1','USAGE')
     OR has_schema_privilege(runtime,'transcript_core','USAGE')
     OR has_schema_privilege(runtime,'auth','USAGE')
     OR has_schema_privilege(runtime,'storage','USAGE')
     OR has_schema_privilege(runtime,'public','CREATE')
  THEN RAISE EXCEPTION 'Direct runtime schema privilege escaped'; END IF;
  IF EXISTS (
    SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
    WHERE n.nspname IN ('transcript_core','auth','storage')
      AND c.relkind IN ('r','p','v','m','f')
      AND (has_table_privilege(runtime,c.oid,'SELECT')
        OR has_table_privilege(runtime,c.oid,'INSERT')
        OR has_table_privilege(runtime,c.oid,'UPDATE')
        OR has_table_privilege(runtime,c.oid,'DELETE'))
  ) THEN RAISE EXCEPTION 'Private runtime has direct source table privileges'; END IF;
  -- PostgreSQL roles inherit the baseline grants held by PUBLIC, even
  -- when NOINHERIT is specified. The fresh login MUST NOT expose any
  -- directly callable non-system function unavailable to the existing
  -- anonymous role before an explicit SET LOCAL ROLE to the executor.
  -- This compares effective schema USAGE AND function EXECUTE, not EXECUTE
  -- alone; public SECURITY DEFINER functions remain baseline existing
  -- surface, not newly claimed as one of the two private callbacks.
  IF EXISTS (
    SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname NOT IN ('pg_catalog','information_schema')
      AND has_schema_privilege(runtime,n.oid,'USAGE')
      AND has_function_privilege(runtime,p.oid,'EXECUTE')
      AND NOT (
        has_schema_privilege('anon',n.oid,'USAGE')
        AND has_function_privilege('anon',p.oid,'EXECUTE')
      )
  ) THEN RAISE EXCEPTION 'Runtime direct function surface exceeds anonymous baseline'; END IF;
  IF EXISTS (
    SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
    WHERE n.nspname NOT IN ('pg_catalog','information_schema')
      AND c.relkind IN ('r','p','v','m','f')
      AND (
        (has_table_privilege(runtime,c.oid,'SELECT')
         AND NOT has_table_privilege('anon',c.oid,'SELECT'))
        OR (has_table_privilege(runtime,c.oid,'INSERT')
         AND NOT has_table_privilege('anon',c.oid,'INSERT'))
        OR (has_table_privilege(runtime,c.oid,'UPDATE')
         AND NOT has_table_privilege('anon',c.oid,'UPDATE'))
        OR (has_table_privilege(runtime,c.oid,'DELETE')
         AND NOT has_table_privilege('anon',c.oid,'DELETE'))
      )
  ) THEN RAISE EXCEPTION 'Runtime direct table surface exceeds anonymous baseline'; END IF;

  FOREACH f IN ARRAY ARRAY[
    'transcript_core_callback_v1.private_register_verified_manuscript_original_v1(uuid,uuid,text,text,bigint,text)'::regprocedure,
    'transcript_core_callback_v1.private_complete_verified_listening_production_v1(uuid,uuid,integer,uuid,text,jsonb,jsonb,jsonb)'::regprocedure
  ] LOOP
    IF has_function_privilege(runtime,f,'EXECUTE')
    THEN RAISE EXCEPTION 'Runtime can execute wrapper without SET ROLE'; END IF;
  END LOOP;
END $runtime_postconditions$;

DO $outbound_postconditions$
DECLARE
 writer constant text := 'transcript_core_outbound_job_writer_v1';
 worker constant text := 'transcript_core_moonwell_job_runtime_v1';
 f regprocedure := 'transcript_core_callback_v1.private_complete_outbound_listening_v1(uuid,uuid,integer,uuid,text,jsonb,jsonb,jsonb,uuid,integer,uuid,jsonb)'::regprocedure;
 actor text;
 actual text[];
BEGIN
 FOREACH actor IN ARRAY ARRAY[writer,worker] LOOP
  IF NOT EXISTS(SELECT 1 FROM pg_roles r JOIN pg_authid a ON a.oid=r.oid
    WHERE r.rolname=actor AND NOT r.rolcanlogin AND NOT r.rolinherit AND NOT r.rolsuper
    AND NOT r.rolbypassrls AND NOT r.rolcreaterole AND NOT r.rolcreatedb AND NOT r.rolreplication
    AND a.rolpassword IS NULL)
  OR EXISTS(SELECT 1 FROM pg_auth_members m JOIN pg_roles u ON u.oid=m.member WHERE u.rolname=actor)
  OR EXISTS(SELECT 1 FROM pg_auth_members m JOIN pg_roles r ON r.oid=m.roleid
    JOIN pg_roles u ON u.oid=m.member JOIN pg_roles g ON g.oid=m.grantor
    WHERE r.rolname=actor AND NOT(u.rolname='postgres' AND g.rolsuper
      AND m.admin_option AND NOT m.set_option AND NOT m.inherit_option))
  OR (SELECT count(*) FROM pg_auth_members m JOIN pg_roles r ON r.oid=m.roleid WHERE r.rolname=actor)>1
  THEN RAISE EXCEPTION 'Outbound role or creator-only edge mismatch: %',actor; END IF;
  IF has_schema_privilege(actor,'transcript_core','CREATE') OR
     has_schema_privilege(actor,'transcript_core_worker_v1','CREATE') OR
     has_schema_privilege(actor,'transcript_core_callback_v1','USAGE')
  THEN RAISE EXCEPTION 'Outbound installation-only authority escaped: %',actor; END IF;
 END LOOP;
 IF NOT EXISTS(SELECT 1 FROM pg_proc p WHERE p.oid=f AND p.prosecdef
   AND pg_get_userbyid(p.proowner)='postgres' AND p.proconfig @> ARRAY['search_path=pg_catalog']::text[])
 THEN RAISE EXCEPTION 'Managed callback owner/definer/search path mismatch'; END IF;
 FOREACH actor IN ARRAY ARRAY['anon','authenticated','service_role',writer,worker,
  'transcript_core_private_callback_executor_v1','transcript_core_private_callback_runtime_v1'] LOOP
  IF has_function_privilege(actor,f,'EXECUTE') THEN
    RAISE EXCEPTION 'Managed callback default-deny escaped: %',actor;
  END IF;
 END LOOP;
 SELECT array_agg(p.proname::text ORDER BY p.proname) INTO actual
 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
 WHERE n.nspname='transcript_core_worker_v1' AND has_function_privilege(worker,p.oid,'EXECUTE');
 IF actual IS DISTINCT FROM ARRAY['claim_next_v1','heartbeat_v1','reap_next_exhausted_v1','recover_completion_v1','report_failure_v1']::text[]
 OR (SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname='transcript_core_worker_v1')<>12
 THEN RAISE EXCEPTION 'Exact existing five-operation worker boundary changed'; END IF;
 IF NOT has_schema_privilege(worker,'transcript_core_worker_v1','USAGE')
 OR has_schema_privilege(worker,'transcript_core','USAGE')
 OR has_schema_privilege(worker,'auth','USAGE')
 OR has_schema_privilege(worker,'storage','USAGE')
 THEN RAISE EXCEPTION 'Worker private schema boundary changed'; END IF;
 IF EXISTS(SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
  WHERE n.nspname IN ('transcript_core','auth','storage') AND c.relkind IN ('r','p','v','m','f')
  AND (has_any_column_privilege(worker,c.oid,'SELECT,INSERT,UPDATE,REFERENCES')
       OR has_table_privilege(worker,c.oid,'DELETE,TRUNCATE,TRIGGER')))
 THEN RAISE EXCEPTION 'Worker direct native table authority escaped'; END IF;
 IF EXISTS(SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
  WHERE n.nspname IN ('transcript_core','auth','storage') AND c.relkind IN ('r','p','v','m','f')
  AND c.oid<>'transcript_core.processing_jobs'::regclass
  AND (has_any_column_privilege(writer,c.oid,'INSERT,UPDATE,REFERENCES')
       OR has_table_privilege(writer,c.oid,'DELETE,TRUNCATE,TRIGGER')))
 THEN RAISE EXCEPTION 'Writer unexpected native table mutation authority'; END IF;
 IF EXISTS(SELECT 1 FROM transcript_core.outbound_worker_principals_v1)
 OR EXISTS(SELECT 1 FROM transcript_core.outbound_render_dispatch_admissions_v1)
 OR EXISTS(SELECT 1 FROM transcript_core.outbound_render_review_selections_v1)
 THEN RAISE EXCEPTION 'Worker enrollment or real authority admission unexpectedly present'; END IF;
END $outbound_postconditions$;
SELECT 'OUTBOUND_ATOMIC_INSTALL_POSTCONDITIONS_PASS: default-deny managed callback, existing five-operation worker, no login/enrollment/render grant, no installation privilege residue' AS result;
