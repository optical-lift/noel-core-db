DO $$ BEGIN
 IF has_function_privilege('anon','public.titus_radio_personal_right_self_api_v1(uuid,text,uuid,text)','EXECUTE')
 OR has_function_privilege('authenticated','titus.radio_right_evidence_current_v1(uuid,uuid,uuid)','EXECUTE')
 OR has_table_privilege('authenticated','titus.radio_distribution_rights_v1','INSERT')
 OR NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='titus.radio_distribution_rights_v1'::regclass AND conname='radio_right_exact_scope_v1')
 OR position('radio_right_evidence_current_v1' IN pg_get_functiondef('public.titus_radio_stage_edition_self_api_v1(uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid)'::regprocedure))=0
 OR position('radio_right_evidence_current_v1' IN pg_get_functiondef('public.titus_radio_publish_edition_self_api_v1(uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid)'::regprocedure))=0
 THEN RAISE EXCEPTION 'personal publisher scope drift'; END IF;
END $$;
