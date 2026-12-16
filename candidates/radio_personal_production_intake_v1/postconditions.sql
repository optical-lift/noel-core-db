DO $check$
BEGIN
 IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='titus.radio_completed_production_intakes_v1'::regclass AND conname='radio_completed_intake_scope_v1')
 OR has_function_privilege('anon','public.titus_radio_prepare_completed_intake_self_api_v1(uuid,uuid,text,jsonb)','EXECUTE')
 OR has_function_privilege('authenticated','titus.require_radio_completed_intake_self_v1(uuid)','EXECUTE')
 OR has_function_privilege('authenticated','transcript_core_callback_v1.private_verify_completed_intake_asset_v1(uuid,uuid,uuid,text,text,bigint)','EXECUTE')
 THEN RAISE EXCEPTION 'personal intake scope or ACL drift'; END IF;
END $check$;
