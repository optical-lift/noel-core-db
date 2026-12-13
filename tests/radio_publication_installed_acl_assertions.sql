-- Run after the exact held worker prerequisite and canonical Radio composition
-- have been installed into disposable PostgreSQL 17. This tests live catalog ACLs.
DO $radio_installed_acl$
DECLARE audio regprocedure;
        written regprocedure;
        rights_api regprocedure;
BEGIN
 IF current_setting('server_version_num')::integer NOT BETWEEN 170000 AND 179999 THEN
  RAISE EXCEPTION 'disposable PostgreSQL 17 required';
 END IF;
 IF current_setting('app.shared_course_clone',true) IS NOT NULL THEN
  RAISE EXCEPTION 'production composition must install without historical clone approval';
 END IF;
 audio:=to_regprocedure('transcript_core_callback_v1.private_complete_and_admit_radio_audio_v1(uuid,integer,uuid,uuid,uuid,uuid,uuid,integer,uuid,text,jsonb,jsonb,jsonb,jsonb)');
 written:=to_regprocedure('transcript_core_callback_v1.private_admit_radio_written_pdf_by_path_v1(uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb)');
 rights_api:=to_regprocedure('public.titus_radio_distribution_rights_self_api_v1(text,uuid,uuid,uuid,uuid,uuid,text,text,text[],timestamp with time zone,timestamp with time zone,uuid,text,uuid)');
 IF audio IS NULL OR written IS NULL OR rights_api IS NULL THEN
  RAISE EXCEPTION 'required canonical admission operation was not installed';
 END IF;
 IF EXISTS(SELECT 1 FROM pg_proc p CROSS JOIN LATERAL aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) a WHERE p.oid=audio AND a.grantee=0 AND a.privilege_type='EXECUTE')
  OR NOT has_function_privilege('transcript_core_private_callback_executor_v1',audio,'EXECUTE')
  OR has_function_privilege('transcript_core_private_callback_runtime_v1',audio,'EXECUTE')
  OR has_function_privilege('transcript_core_moonwell_job_runtime_v1',audio,'EXECUTE')
  OR has_function_privilege('anon',audio,'EXECUTE')
  OR has_function_privilege('authenticated',audio,'EXECUTE')
  OR has_function_privilege('service_role',audio,'EXECUTE')
 THEN RAISE EXCEPTION 'audio callback catalog privileges differ from restricted executor contract'; END IF;
 IF EXISTS(SELECT 1 FROM pg_proc p CROSS JOIN LATERAL aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) a WHERE p.oid=written AND a.grantee=0 AND a.privilege_type='EXECUTE')
  OR NOT has_function_privilege('transcript_core_private_callback_executor_v1',written,'EXECUTE')
  OR has_function_privilege('transcript_core_private_callback_runtime_v1',written,'EXECUTE')
  OR has_function_privilege('transcript_core_moonwell_job_runtime_v1',written,'EXECUTE')
  OR has_function_privilege('anon',written,'EXECUTE')
  OR has_function_privilege('authenticated',written,'EXECUTE')
  OR has_function_privilege('service_role',written,'EXECUTE')
 THEN RAISE EXCEPTION 'written callback catalog privileges differ from restricted executor contract'; END IF;
 IF EXISTS(SELECT 1 FROM pg_proc p CROSS JOIN LATERAL aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) a WHERE p.oid=rights_api AND a.grantee=0 AND a.privilege_type='EXECUTE')
  OR NOT has_function_privilege('authenticated',rights_api,'EXECUTE')
  OR has_function_privilege('anon',rights_api,'EXECUTE')
  OR has_function_privilege('service_role',rights_api,'EXECUTE')
 THEN RAISE EXCEPTION 'rights API catalog privileges do not require authenticated caller'; END IF;
 IF NOT EXISTS(SELECT 1 FROM pg_proc p WHERE p.oid=audio AND p.prosecdef
   AND p.proowner='postgres'::regrole AND p.proconfig @> ARRAY['search_path=pg_catalog'])
 THEN RAISE EXCEPTION 'audio callback ownership or definer search path is not canonical'; END IF;
 IF NOT EXISTS(SELECT 1 FROM pg_proc p WHERE p.oid=written AND p.prosecdef
   AND p.proowner='postgres'::regrole AND p.proconfig @> ARRAY['search_path=pg_catalog'])
 THEN RAISE EXCEPTION 'written callback ownership or definer search path is not canonical'; END IF;
 RAISE NOTICE 'PASS installed PostgreSQL 17 Radio ACL, owner, exact identity and clone-setting assertions';
END
$radio_installed_acl$;
