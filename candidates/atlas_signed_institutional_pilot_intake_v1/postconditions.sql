-- Clone-only structural checks; signed lifecycle tests are additional.
DO $checks$
DECLARE f text;
BEGIN
 FOREACH f IN ARRAY ARRAY['public.read_institutional_pilot_intake_self_api_v1()','public.admit_institutional_pilot_case_self_api_v1(uuid)','public.read_institutional_pilot_cases_self_api_v1()'] LOOP
 IF to_regprocedure(f) IS NULL OR NOT has_function_privilege('authenticated',f,'EXECUTE')
 OR has_function_privilege('anon',f,'EXECUTE') OR has_function_privilege('service_role',f,'EXECUTE')
 THEN RAISE EXCEPTION 'Pilot intake public membrane ACL mismatch: %',f; END IF;
 END LOOP;
 IF has_function_privilege('authenticated','atlas.pilot_intake_context_internal_v1(uuid)','EXECUTE')
 OR has_function_privilege('service_role','atlas.pilot_intake_context_internal_v1(uuid)','EXECUTE')
 OR has_function_privilege('authenticated','atlas.admit_institutional_pilot_case_internal_v1(uuid,text,uuid,text,text,uuid,uuid,uuid,uuid,timestamptz)','EXECUTE')
 THEN RAISE EXCEPTION 'Private admission carrier exposed'; END IF;
END;
$checks$;
