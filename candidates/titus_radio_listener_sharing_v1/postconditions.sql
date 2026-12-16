DO $check$
BEGIN
 IF (SELECT count(*) FROM titus.radio_listener_shares_v1)<>0 THEN RAISE EXCEPTION 'new sharing must default to private'; END IF;
 IF NOT (SELECT relrowsecurity FROM pg_class WHERE oid='titus.radio_listener_shares_v1'::regclass) THEN RAISE EXCEPTION 'share RLS required'; END IF;
 IF EXISTS(SELECT 1 FROM (VALUES('anon'),('authenticated'),('service_role')) r(role_name)
  WHERE has_table_privilege(r.role_name,'titus.radio_listener_shares_v1','SELECT') OR has_table_privilege(r.role_name,'titus.radio_listener_shares_v1','INSERT') OR has_table_privilege(r.role_name,'titus.radio_listener_shares_v1','UPDATE'))
 THEN RAISE EXCEPTION 'direct share table authority'; END IF;
 IF NOT has_function_privilege('authenticated','public.titus_radio_share_settings_self_api_v1(text,uuid,text,bigint)','EXECUTE')
 OR has_function_privilege('anon','public.titus_radio_share_settings_self_api_v1(text,uuid,text,bigint)','EXECUTE')
 OR has_function_privilege('service_role','public.titus_radio_share_settings_self_api_v1(text,uuid,text,bigint)','EXECUTE')
 THEN RAISE EXCEPTION 'signed owner settings ACL'; END IF;
 IF EXISTS(SELECT 1 FROM (VALUES('public.titus_radio_shared_listener_page_api_v1(uuid)'),('public.titus_radio_shared_listener_asset_api_v1(uuid,uuid,uuid)')) f(signature)
 WHERE has_function_privilege('anon',f.signature,'EXECUTE') OR has_function_privilege('authenticated',f.signature,'EXECUTE') OR NOT has_function_privilege('service_role',f.signature,'EXECUTE'))
 THEN RAISE EXCEPTION 'relay only ACL'; END IF;
 IF public.titus_radio_shared_listener_page_api_v1(gen_random_uuid()) IS NOT NULL
 OR public.titus_radio_shared_listener_asset_api_v1(gen_random_uuid(),gen_random_uuid(),gen_random_uuid()) IS NOT NULL
 THEN RAISE EXCEPTION 'unknown link must fail closed'; END IF;
 IF (SELECT public FROM storage.buckets WHERE id='transcript-core-completed-productions') IS DISTINCT FROM false
 THEN RAISE EXCEPTION 'original bucket must stay private'; END IF;
END $check$;
