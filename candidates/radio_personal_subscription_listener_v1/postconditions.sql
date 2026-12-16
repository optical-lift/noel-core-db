DO $$ BEGIN
 IF has_function_privilege('authenticated','titus.radio_personal_offer_origin_current_v1(uuid)','EXECUTE')
 OR has_function_privilege('anon','public.titus_radio_accept_subscription_self_api_v1(uuid,uuid)','EXECUTE')
 OR has_table_privilege('authenticated','titus.radio_subscriptions_v1','INSERT')
 OR NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='titus.radio_subscriptions_v1'::regclass AND conname='radio_personal_subscription_scope_v1')
 THEN RAISE EXCEPTION 'personal subscription ACL or scope drift'; END IF;
END $$;
