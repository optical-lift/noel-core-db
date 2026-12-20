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

-- Assert the projection obtains its canonical case lock before calling locking helpers.
DO $lock_order$
DECLARE body text;
BEGIN
 SELECT prosrc INTO body FROM pg_proc WHERE oid='public.read_institutional_pilot_cases_self_api_v1()'::regprocedure;
 IF position('ORDER BY c.id' in body)=0 OR position('FOR UPDATE OF c' in body)=0
 OR position('FOR UPDATE OF c' in body)>=position('atlas.institutional_pilot_case_practitioner_current_internal_v1(' in body)
 THEN RAISE EXCEPTION 'Case lock order contract missing'; END IF;
END;
$lock_order$;
