-- Installation-only checks for a schema-only disposable clone.
-- No synthetic fixture or actual publication may already exist.
DO $completed_intake_post$
DECLARE n text; p oid; empty_table boolean;
BEGIN
 FOREACH n IN ARRAY ARRAY[
  'titus.radio_completed_production_intakes_v1','titus.radio_completed_production_intake_slots_v1',
  'titus.radio_completed_intake_asset_receipts_v1','titus.radio_completed_production_bindings_v1',
  'titus.radio_completed_media_verifications_v1'
 ] LOOP
  IF to_regclass(n) IS NULL OR NOT (SELECT relrowsecurity FROM pg_class WHERE oid=to_regclass(n))
   OR has_table_privilege('anon',n,'SELECT,INSERT,UPDATE,DELETE')
   OR has_table_privilege('authenticated',n,'SELECT,INSERT,UPDATE,DELETE')
   OR has_table_privilege('service_role',n,'SELECT,INSERT,UPDATE,DELETE')
   OR NOT EXISTS(SELECT 1 FROM pg_trigger WHERE tgrelid=to_regclass(n) AND NOT tgisinternal
       AND tgfoid=to_regprocedure('titus.reject_radio_publication_mutation_v1()'))
   THEN RAISE EXCEPTION 'completed intake private original boundary differs: %',n; END IF;
  EXECUTE format('SELECT count(*)=0 FROM %s',to_regclass(n)) INTO STRICT empty_table;
  IF empty_table IS DISTINCT FROM true THEN RAISE EXCEPTION 'unexpected completed intake rows'; END IF;
 END LOOP;
 FOREACH n IN ARRAY ARRAY[
  'public.titus_radio_prepare_completed_intake_self_api_v1(uuid,uuid,text,jsonb)',
  'public.titus_radio_read_completed_intake_self_api_v1(uuid)',
  'public.titus_radio_completed_intake_slot_self_api_v1(uuid,uuid)',
  'public.titus_radio_completed_intake_storage_allowed_self_v1(text,text)',
  'public.titus_radio_completed_intake_verification_snapshot_self_api_v1(uuid,uuid)',
  'public.titus_radio_completed_intake_verified_self_api_v1(uuid)',
  'public.titus_radio_bind_completed_production_self_api_v1(uuid,uuid,uuid,uuid,uuid)',
  'public.titus_radio_completed_preview_asset_self_api_v1(uuid,uuid)'
 ] LOOP
  p:=to_regprocedure(n);
  IF p IS NULL OR NOT has_function_privilege('authenticated',p,'EXECUTE')
   OR has_function_privilege('anon',p,'EXECUTE') OR has_function_privilege('service_role',p,'EXECUTE')
   OR NOT (SELECT prosecdef AND proconfig=ARRAY['search_path=pg_catalog'] FROM pg_proc WHERE oid=p)
   THEN RAISE EXCEPTION 'completed intake signed API boundary differs: %',n; END IF;
 END LOOP;
 FOREACH n IN ARRAY ARRAY[
  'transcript_core_callback_v1.private_verify_completed_intake_asset_v1(uuid,uuid,uuid,text,text,bigint)',
  'transcript_core_callback_v1.private_verify_completed_media_structure_v1(uuid,jsonb)'
 ] LOOP
  p:=to_regprocedure(n);
  IF p IS NULL OR NOT has_function_privilege('transcript_core_private_callback_executor_v1',p,'EXECUTE')
   OR has_function_privilege('anon',p,'EXECUTE') OR has_function_privilege('authenticated',p,'EXECUTE')
   OR has_function_privilege('service_role',p,'EXECUTE')
   OR NOT (SELECT prosecdef AND proconfig=ARRAY['search_path=pg_catalog'] FROM pg_proc WHERE oid=p)
   THEN RAISE EXCEPTION 'restricted completed callback boundary differs: %',n; END IF;
 END LOOP;
 IF NOT EXISTS(SELECT 1 FROM storage.buckets WHERE id='transcript-core-completed-productions'
  AND public IS FALSE AND file_size_limit=536870912)
 OR (SELECT count(*) FROM pg_policies WHERE schemaname='storage' AND tablename='objects'
  AND policyname IN ('radio_completed_intake_insert_v1','radio_completed_intake_read_v1',
   'radio_completed_intake_insert_guard_v1','radio_completed_intake_read_guard_v1',
   'radio_completed_intake_update_guard_v1','radio_completed_intake_delete_guard_v1',
   'radio_completed_intake_anon_guard_v1'))<>7
 OR NOT EXISTS(SELECT 1 FROM pg_policies WHERE schemaname='storage' AND tablename='objects'
  AND policyname='radio_completed_intake_anon_guard_v1' AND cmd='ALL' AND permissive='RESTRICTIVE'
  AND roles=ARRAY['anon'::name])
 THEN RAISE EXCEPTION 'private completed storage boundary differs'; END IF;
 IF EXISTS(SELECT 1 FROM titus.radio_publication_receipts_v1)
 OR EXISTS(SELECT 1 FROM titus.radio_verified_artifact_admissions_v1)
 OR EXISTS(SELECT 1 FROM titus.radio_distribution_rights_v1)
 THEN RAISE EXCEPTION 'schema-only completed intake clone required'; END IF;
END $completed_intake_post$;
SELECT 'PASS completed-intake installation only; no admissions or publication' AS result;
