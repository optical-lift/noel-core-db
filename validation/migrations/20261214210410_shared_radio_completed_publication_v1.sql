-- Disposable installation checks only, before fictional data is seeded.
DO $completed_publication_post$
DECLARE n text; f oid;
BEGIN
 IF NOT EXISTS(SELECT 1 FROM pg_constraint
   WHERE conrelid='titus.radio_verified_artifact_admissions_v1'::regclass
   AND conname='radio_verified_artifact_source_shape_v2' AND convalidated)
 OR to_regclass('titus.radio_completed_publication_packages_v1') IS NULL
 THEN RAISE EXCEPTION 'completed admission source shape unavailable'; END IF;
 FOREACH n IN ARRAY ARRAY[
  'public.titus_radio_admit_completed_production_self_api_v1(uuid)',
  'public.titus_radio_completed_publication_members_self_api_v1(uuid)',
  'public.titus_radio_completed_publication_asset_self_api_v1(uuid,uuid)',
  'public.titus_radio_completed_publication_storage_read_self_v1(text,text)'
 ] LOOP
  f:=to_regprocedure(n);
  IF f IS NULL OR NOT has_function_privilege('authenticated',f,'EXECUTE')
   OR has_function_privilege('anon',f,'EXECUTE') OR has_function_privilege('service_role',f,'EXECUTE')
   OR NOT (SELECT prosecdef AND proconfig=ARRAY['search_path=pg_catalog'] FROM pg_proc WHERE oid=f)
  THEN RAISE EXCEPTION 'completed publication signed boundary differs: %',n; END IF;
 END LOOP;
 IF has_table_privilege('authenticated','titus.radio_completed_publication_packages_v1','SELECT')
 OR has_table_privilege('anon','titus.radio_completed_publication_packages_v1','SELECT')
 OR has_table_privilege('service_role','titus.radio_completed_publication_packages_v1','SELECT')
 OR has_function_privilege('authenticated','titus.radio_completed_publication_members_self_v1(uuid)','EXECUTE')
 THEN RAISE EXCEPTION 'private evidence projection exposed'; END IF;
 IF NOT EXISTS(SELECT 1 FROM storage.buckets WHERE id='transcript-core-completed-productions' AND public IS FALSE)
 OR (SELECT count(*) FROM pg_policies WHERE schemaname='storage' AND tablename='objects'
  AND policyname IN ('radio_completed_intake_read_v1','radio_completed_intake_read_guard_v1')
  AND cmd='SELECT' AND qual LIKE '%titus_radio_completed_publication_storage_read_self_v1%')<>2
 OR (SELECT count(*) FROM pg_policies WHERE schemaname='storage' AND tablename='objects'
  AND policyname IN ('radio_completed_intake_insert_guard_v1','radio_completed_intake_update_guard_v1',
    'radio_completed_intake_delete_guard_v1','radio_completed_intake_anon_guard_v1')
  AND permissive='RESTRICTIVE')<>4
 THEN RAISE EXCEPTION 'completed publication Storage boundary differs'; END IF;
 IF EXISTS(SELECT 1 FROM titus.radio_verified_artifact_admissions_v1)
 OR EXISTS(SELECT 1 FROM titus.radio_publication_staging_v1)
 OR EXISTS(SELECT 1 FROM titus.radio_publication_receipts_v1)
 OR EXISTS(SELECT 1 FROM titus.radio_distribution_rights_v1)
 THEN RAISE EXCEPTION 'fresh disposable schema required'; END IF;
END $completed_publication_post$;
SELECT 'PASS completed publication installation only; no admission or publication' AS result;
