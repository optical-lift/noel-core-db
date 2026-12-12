-- Read-only catalog assertions for the exact disposable capacity overlay.
-- Fictional row conservation and signed authority results are asserted by the
-- two-phase runner's private witnesses and RPC receipt, not by this catalog check.
DO $capacity_postconditions$
DECLARE
  proc regprocedure;
  rel regclass;
  max_identifier_length integer := current_setting('max_identifier_length')::integer;
  exact_count integer;
  expected record;
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_attribute a
    JOIN pg_class c ON c.oid=a.attrelid
    JOIN pg_namespace n ON n.oid=c.relnamespace
    WHERE n.nspname='atlas' AND c.relname='teaching_course_offerings'
      AND a.attname='learner_capacity' AND a.atttypid='integer'::regtype
      AND NOT a.attnotnull AND NOT a.attisdropped
  ) THEN RAISE EXCEPTION 'nullable integer Offering capacity column missing'; END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint c
    WHERE c.conrelid='atlas.teaching_course_offerings'::regclass
      AND c.conname='teaching_course_offerings_learner_capacity_positive'
      AND c.contype='c' AND pg_get_constraintdef(c.oid) ILIKE '%learner_capacity%> 0%'
  ) THEN RAISE EXCEPTION 'positive-or-null Offering capacity constraint missing'; END IF;

  FOR expected IN
    SELECT * FROM (VALUES
      ('shared_teaching_institution_offering_capacity_set_self_api_v1',
        ARRAY['p_offering','p_learner_capacity','p_request']::text[],
        ARRAY['uuid'::regtype::oid,'integer'::regtype::oid,'uuid'::regtype::oid]::oid[]),
      ('shared_teaching_institution_offering_capacity_read_self_api_v1',
        ARRAY['p_offering']::text[], ARRAY['uuid'::regtype::oid]::oid[]),
      ('shared_teaching_institution_participant_admit_self_api_v1',
        ARRAY['p_offering','p_teacher_offer','p_learner_offer','p_request']::text[],
        ARRAY['uuid'::regtype::oid,'uuid'::regtype::oid,'uuid'::regtype::oid,'uuid'::regtype::oid]::oid[]),
      ('shared_teaching_institution_offering_seat_release_self_api_v1',
        ARRAY['p_offering','p_admission_event','p_request']::text[],
        ARRAY['uuid'::regtype::oid,'uuid'::regtype::oid,'uuid'::regtype::oid]::oid[])
    ) AS rpc(rpc_name,arg_names,arg_types)
  LOOP
    IF octet_length(convert_to(expected.rpc_name,'UTF8'))>max_identifier_length THEN
      RAISE EXCEPTION 'capacity RPC identifier exceeds PostgreSQL max_identifier_length';
    END IF;
    SELECT count(*) INTO exact_count FROM pg_proc p
      JOIN pg_namespace n ON n.oid=p.pronamespace
      WHERE n.nspname='public' AND p.prokind='f'
        AND p.proname::text=expected.rpc_name AND p.proargtypes::oid[]=expected.arg_types;
    IF exact_count<>1 OR NOT EXISTS (
      SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
      WHERE n.nspname='public' AND p.prokind='f'
        AND p.proname::text=expected.rpc_name AND p.proargtypes::oid[]=expected.arg_types
        AND p.proargnames[1:cardinality(expected.arg_names)]=expected.arg_names
    ) THEN
      RAISE EXCEPTION 'capacity RPC exact stored identifier, signature, or argument names mismatch';
    END IF;
  END LOOP;

  IF EXISTS (
    SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public'
      AND p.proname::text IN (
        'shared_teaching_institution_participant_release_seat_self_api_v1',
        'shared_teaching_institution_participant_release_seat_self_api_v'
      )
      AND p.proargtypes::oid[]=ARRAY['uuid'::regtype::oid,'uuid'::regtype::oid,'uuid'::regtype::oid]::oid[]
  ) THEN RAISE EXCEPTION 'obsolete or truncated capacity seat-release RPC remains active'; END IF;
  RAISE NOTICE 'PASS capacity RPC exact stored identifiers and argument names/types (max_identifier_length=%)',max_identifier_length;

  FOREACH proc IN ARRAY ARRAY[
    'public.shared_teaching_institution_offering_capacity_set_self_api_v1(uuid,integer,uuid)'::regprocedure,
    'public.shared_teaching_institution_offering_capacity_read_self_api_v1(uuid)'::regprocedure,
    'public.shared_teaching_institution_participant_admit_self_api_v1(uuid,uuid,uuid,uuid)'::regprocedure,
    'public.shared_teaching_institution_offering_seat_release_self_api_v1(uuid,uuid,uuid)'::regprocedure
  ] LOOP
    IF NOT has_function_privilege('authenticated',proc,'EXECUTE') THEN
      RAISE EXCEPTION 'authenticated public capacity RPC grant missing for %',proc;
    END IF;
    IF has_function_privilege('anon',proc,'EXECUTE') THEN
      RAISE EXCEPTION 'capacity RPC unexpectedly executable by anon or PUBLIC: %',proc;
    END IF;
  END LOOP;

  IF (SELECT provolatile FROM pg_proc
      WHERE oid='public.shared_teaching_scheduled_class_discovery_self_api_v1(uuid,uuid,uuid)'::regprocedure)<>'v' THEN
    RAISE EXCEPTION 'scheduled Class discovery must remain VOLATILE';
  END IF;
  IF (SELECT provolatile FROM pg_proc
      WHERE oid='public.shared_teaching_institution_offering_capacity_read_self_api_v1(uuid)'::regprocedure)<>'v' THEN
    RAISE EXCEPTION 'capacity read must remain VOLATILE';
  END IF;

  FOREACH rel IN ARRAY ARRAY[
    'atlas.teaching_course_offering_capacity_events_v1'::regclass,
    'atlas.teaching_course_offering_admission_events_v1'::regclass,
    'atlas.teaching_course_offering_seat_release_events_v1'::regclass
  ] LOOP
    IF NOT (SELECT relrowsecurity FROM pg_class WHERE oid=rel) THEN
      RAISE EXCEPTION 'capacity history relation must enable RLS: %',rel;
    END IF;
    IF has_table_privilege('authenticated',rel,'INSERT') OR has_table_privilege('authenticated',rel,'UPDATE') OR
       has_table_privilege('authenticated',rel,'DELETE') OR has_table_privilege('authenticated',rel,'TRUNCATE') OR
       has_table_privilege('anon',rel,'INSERT') OR has_table_privilege('anon',rel,'UPDATE') OR
       has_table_privilege('anon',rel,'DELETE') OR has_table_privilege('anon',rel,'TRUNCATE') OR
       has_table_privilege('service_role',rel,'INSERT') OR has_table_privilege('service_role',rel,'UPDATE') OR
       has_table_privilege('service_role',rel,'DELETE') OR has_table_privilege('service_role',rel,'TRUNCATE') THEN
      RAISE EXCEPTION 'application roles must not mutate capacity history directly: %',rel;
    END IF;
    IF NOT EXISTS (
      SELECT 1 FROM pg_trigger t
      WHERE t.tgrelid=rel AND NOT t.tgisinternal AND t.tgname LIKE '%append_only%'
        AND (t.tgtype & 16)=16 AND (t.tgtype & 8)=8
    ) THEN RAISE EXCEPTION 'append-only UPDATE/DELETE trigger missing on %',rel; END IF;
  END LOOP;

  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint WHERE conrelid='atlas.teaching_course_offering_seat_release_events_v1'::regclass
      AND conname LIKE '%fkey%'
  ) THEN RAISE EXCEPTION 'seat release admission foreign-key integrity missing'; END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint WHERE conrelid='atlas.teaching_course_offering_admission_events_v1'::regclass
      AND conname LIKE '%learner_offer_id%'
  ) THEN RAISE EXCEPTION 'admission learner-offer foreign-key integrity missing'; END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_index i JOIN pg_class c ON c.oid=i.indrelid
    JOIN pg_namespace n ON n.oid=c.relnamespace
    WHERE n.nspname='atlas' AND c.relname='teaching_course_offering_admission_events_v1'
      AND i.indisvalid AND pg_get_indexdef(i.indexrelid) ILIKE '%offering_id, learner_person_id%'
  ) THEN RAISE EXCEPTION 'same-Person occupancy lookup index missing'; END IF;
  IF EXISTS (
    SELECT 1 FROM pg_constraint c
    WHERE c.conrelid='atlas.teaching_course_offering_admission_events_v1'::regclass
      AND c.contype='u' AND pg_get_constraintdef(c.oid) ILIKE '%offering_id, learner_person_id%'
  ) THEN RAISE EXCEPTION 'historical re-admission must not be blocked by unconditional Person uniqueness'; END IF;
END
$capacity_postconditions$;

SELECT 'PASS capacity RPC identifier catalog witness max_identifier_length=' ||
  current_setting('max_identifier_length') ||
  ' rpc_count=4 seat_release_name_bytes=' ||
  octet_length(convert_to('shared_teaching_institution_offering_seat_release_self_api_v1','UTF8'));
