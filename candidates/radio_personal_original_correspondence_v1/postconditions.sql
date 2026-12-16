DO $$ BEGIN
 IF has_function_privilege('anon','public.titus_radio_declare_personal_original_self_api_v1(uuid,uuid,boolean)','EXECUTE')
 OR NOT has_function_privilege('authenticated','public.titus_radio_declare_personal_original_self_api_v1(uuid,uuid,boolean)','EXECUTE')
 OR has_table_privilege('authenticated','titus.radio_personal_original_declarations_v1','INSERT')
 OR position('personal original declaration required' IN pg_get_functiondef('public.titus_radio_bind_completed_production_self_api_v1(uuid,uuid,uuid,uuid,uuid)'::regprocedure))=0
 THEN RAISE EXCEPTION 'original declaration boundary mismatch'; END IF;
END $$;
