-- Local diagnostic structural checks; not production release acceptance.
DO $proof$
DECLARE
  t text;
  role_name text;
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_trigger
    WHERE tgrelid='atlas.work_item_context_links'::regclass
      AND tgname='work_growing_object_context_guard_v1'
      AND tgfoid='atlas.guard_work_growing_object_context_v1()'::regprocedure
      AND tgenabled IN ('O','A') AND NOT tgisinternal
  ) THEN RAISE EXCEPTION 'Physical context guard not active'; END IF;
  FOREACH t IN ARRAY ARRAY['atlas.work_decomposition_groups','atlas.work_decomposition_members']
  LOOP
    IF NOT EXISTS(SELECT 1 FROM pg_class WHERE oid=t::regclass AND relrowsecurity)
    THEN RAISE EXCEPTION 'Private decomposition custody missing RLS: %',t; END IF;
    FOREACH role_name IN ARRAY ARRAY['anon','authenticated','service_role']
    LOOP
      IF has_table_privilege(role_name,t,'INSERT,UPDATE,DELETE,TRUNCATE')
      THEN RAISE EXCEPTION 'Unexpected direct decomposition writer: %, %',role_name,t; END IF;
    END LOOP;
  END LOOP;
  IF EXISTS (SELECT 1 FROM atlas.work_decomposition_groups)
     OR EXISTS (SELECT 1 FROM atlas.work_decomposition_members)
     OR EXISTS (SELECT 1 FROM atlas.work_items WHERE source_object_type='work_decomposition')
  THEN RAISE EXCEPTION 'Repair must not fabricate decomposed work'; END IF;
  IF position('Native decomposition source and exact farm custody unproven' in pg_get_functiondef('atlas.guard_work_growing_object_context_v1()'::regprocedure))=0
     OR position('governed work-context establishment required' in pg_get_functiondef('atlas.guard_work_growing_object_context_v1()'::regprocedure))=0
  THEN RAISE EXCEPTION 'Both original and native guard branches required'; END IF;
  RAISE NOTICE 'PASS local physical source structural checks; no decomposed originals created by SQL';
END;
$proof$;
