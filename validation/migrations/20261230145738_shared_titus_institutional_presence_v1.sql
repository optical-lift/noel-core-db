DO $$
DECLARE f text; t text;
BEGIN
 FOREACH t IN ARRAY ARRAY['institutional_presence_v1','institutional_presence_revisions_v1','institutional_presence_editor_events_v1'] LOOP
  IF NOT EXISTS(SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname='titus' AND c.relname=t AND c.relrowsecurity)
  OR has_table_privilege('anon','titus.'||t,'SELECT') OR has_table_privilege('authenticated','titus.'||t,'INSERT') OR has_table_privilege('authenticated','titus.'||t,'SELECT') THEN RAISE EXCEPTION 'presence table membrane failed: %',t; END IF;
 END LOOP;
 IF NOT has_function_privilege('anon','public.titus_institutional_presence_public_api_v1(text)','EXECUTE')
 THEN RAISE EXCEPTION 'public projection unavailable'; END IF;
 FOREACH f IN ARRAY ARRAY['public.titus_institutional_presence_self_api_v1(uuid,text)','public.titus_institutional_presence_save_self_api_v1(uuid,text,integer,jsonb,text)','public.titus_institutional_presence_editor_self_api_v1(uuid,uuid,boolean)'] LOOP
  IF has_function_privilege('anon',f,'EXECUTE') OR NOT has_function_privilege('authenticated',f,'EXECUTE') THEN RAISE EXCEPTION 'signed boundary failed: %',f; END IF;
 END LOOP;
END $$;
