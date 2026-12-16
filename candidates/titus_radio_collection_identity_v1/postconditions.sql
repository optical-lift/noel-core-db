DO $check$
BEGIN
 IF NOT (SELECT relrowsecurity FROM pg_class WHERE oid='titus.radio_collection_identity_revisions_v1'::regclass) THEN RAISE EXCEPTION 'identity RLS required'; END IF;
 IF EXISTS(SELECT 1 FROM (VALUES('anon'),('authenticated'),('service_role')) r(role_name)
 WHERE has_table_privilege(r.role_name,'titus.radio_collection_identity_revisions_v1','SELECT') OR has_table_privilege(r.role_name,'titus.radio_collection_identity_revisions_v1','INSERT') OR has_table_privilege(r.role_name,'titus.radio_collection_identity_revisions_v1','UPDATE') OR has_table_privilege(r.role_name,'titus.radio_collection_identity_revisions_v1','DELETE')) THEN RAISE EXCEPTION 'direct identity table authority'; END IF;
 IF EXISTS(SELECT 1 FROM (VALUES('public.titus_radio_collection_identity_self_api_v1(uuid,text)'),('public.titus_radio_change_collection_identity_self_api_v1(uuid,uuid,integer,uuid,text,uuid,text,text)')) f(sig)
 WHERE NOT has_function_privilege('authenticated',f.sig,'EXECUTE') OR has_function_privilege('anon',f.sig,'EXECUTE') OR has_function_privilege('service_role',f.sig,'EXECUTE')) THEN RAISE EXCEPTION 'signed identity ACL'; END IF;
 IF NOT has_function_privilege('service_role','public.titus_radio_shared_collection_identity_api_v1(uuid)','EXECUTE')
 OR has_function_privilege('anon','public.titus_radio_shared_collection_identity_api_v1(uuid)','EXECUTE')
 OR has_function_privilege('authenticated','public.titus_radio_shared_collection_identity_api_v1(uuid)','EXECUTE')
 THEN RAISE EXCEPTION 'shared identity relay ACL'; END IF;
 IF public.titus_radio_shared_collection_identity_api_v1(gen_random_uuid()) IS NOT NULL THEN RAISE EXCEPTION 'unknown sharing key must deny'; END IF;
 IF EXISTS(SELECT 1 FROM titus.radio_collection_identity_revisions_v1) THEN RAISE EXCEPTION 'no fabricated editorial defaults'; END IF;
END $check$;
