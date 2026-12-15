DO $$ BEGIN
 IF to_regclass('titus.personal_accounts_v1') IS NULL OR to_regclass('titus.personal_places_v1') IS NULL OR
 NOT has_function_privilege('authenticated','public.titus_establish_university_self_api_v1(text,uuid)','EXECUTE') OR
 has_function_privilege('anon','public.titus_personal_places_self_api_v1()','EXECUTE') OR
 NOT has_function_privilege('authenticated','public.titus_radio_establish_personal_program_self_api_v1(uuid,text,uuid)','EXECUTE') OR
 has_function_privilege('anon','public.titus_radio_establish_personal_program_self_api_v1(uuid,text,uuid)','EXECUTE') OR
 has_function_privilege('service_role','public.titus_radio_personal_workspace_self_api_v1()','EXECUTE') OR
 has_table_privilege('authenticated','titus.personal_accounts_v1','SELECT') OR
 NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='titus.radio_stations_v1'::regclass AND conname='radio_station_owner_exactly_one_v1')
 THEN RAISE EXCEPTION 'Person-first establishment postcondition failed'; END IF;
END $$;
