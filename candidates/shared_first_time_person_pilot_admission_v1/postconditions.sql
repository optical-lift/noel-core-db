-- Structural postconditions only. Execute in a disposable current-schema DB.
DO $proof$
DECLARE v_sig text;
BEGIN
 IF to_regclass('atlas.first_time_person_admission_one_open_or_accepted_v1') IS NULL
 OR NOT EXISTS(SELECT 1 FROM pg_class c WHERE c.oid='atlas.first_time_person_admission_cases'::regclass AND c.relrowsecurity)
 THEN RAISE EXCEPTION 'First-time identity case uniqueness/RLS missing'; END IF;
 IF has_table_privilege('anon','atlas.first_time_person_admission_cases','SELECT,INSERT,UPDATE,DELETE')
 OR has_table_privilege('authenticated','atlas.first_time_person_admission_cases','SELECT,INSERT,UPDATE,DELETE')
 OR has_table_privilege('service_role','atlas.first_time_person_admission_cases','SELECT,INSERT,UPDATE,DELETE')
 THEN RAISE EXCEPTION 'Private identity case exposed'; END IF;
 FOREACH v_sig IN ARRAY ARRAY[
 'atlas.first_time_person_reviewer_current_internal_v1(uuid,uuid)',
 'atlas.first_time_person_conflict_internal_v1(uuid,text)',
 'atlas.prepare_first_time_person_admission_internal_v1(uuid,text,text,uuid,text,uuid,uuid,text,timestamptz)',
 'atlas.withdraw_first_time_person_admission_internal_v1(uuid)',
 'atlas.first_time_person_signed_actor_internal_v1()']
 LOOP
 IF to_regprocedure(v_sig) IS NULL OR has_function_privilege('anon',v_sig,'EXECUTE')
 OR has_function_privilege('authenticated',v_sig,'EXECUTE') OR has_function_privilege('service_role',v_sig,'EXECUTE')
 THEN RAISE EXCEPTION 'Private admission ACL failed: %',v_sig; END IF;
 END LOOP;
 FOREACH v_sig IN ARRAY ARRAY[
 'public.read_first_time_person_admission_self_api_v1(uuid)',
 'public.respond_first_time_person_admission_self_api_v1(uuid,text,text)']
 LOOP
 IF to_regprocedure(v_sig) IS NULL OR has_function_privilege('anon',v_sig,'EXECUTE')
 OR NOT has_function_privilege('authenticated',v_sig,'EXECUTE')
 OR has_function_privilege('service_role',v_sig,'EXECUTE')
 THEN RAISE EXCEPTION 'Signed admission ACL failed: %',v_sig; END IF;
 END LOOP;
 IF EXISTS(SELECT 1 FROM atlas.first_time_person_admission_cases)
 THEN RAISE EXCEPTION 'Candidate must not seed real or synthetic cases'; END IF;
 BEGIN
 PERFORM atlas.prepare_first_time_person_admission_internal_v1(NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL);
 RAISE EXCEPTION 'Empty approval unexpectedly accepted';
 EXCEPTION WHEN invalid_parameter_value THEN NULL;
 END;
 IF auth.uid() IS NULL THEN
 BEGIN
 PERFORM public.read_first_time_person_admission_self_api_v1(gen_random_uuid());
 RAISE EXCEPTION 'Unsigned read unexpectedly accepted';
 EXCEPTION WHEN insufficient_privilege THEN NULL;
 END;
 BEGIN
 PERFORM public.respond_first_time_person_admission_self_api_v1(gen_random_uuid(),'accept','America/Chicago');
 RAISE EXCEPTION 'Unsigned decision unexpectedly accepted';
 EXCEPTION WHEN insufficient_privilege THEN NULL;
 END;
 END IF;
 IF EXISTS(SELECT 1 FROM atlas.first_time_person_admission_cases)
 THEN RAISE EXCEPTION 'Failed admission created evidence'; END IF;
END;
$proof$;

DO $discovery$
BEGIN
 IF to_regprocedure('public.next_first_time_person_admission_self_api_v1()') IS NULL
 OR has_function_privilege('anon','public.next_first_time_person_admission_self_api_v1()','EXECUTE')
 OR has_function_privilege('service_role','public.next_first_time_person_admission_self_api_v1()','EXECUTE')
 OR NOT has_function_privilege('authenticated','public.next_first_time_person_admission_self_api_v1()','EXECUTE') THEN
 RAISE EXCEPTION 'Recipient discovery ACL failed'; END IF;
 IF auth.uid() IS NULL THEN
 BEGIN
 PERFORM public.next_first_time_person_admission_self_api_v1();
 RAISE EXCEPTION 'Unsigned discovery unexpectedly accepted';
 EXCEPTION WHEN insufficient_privilege THEN NULL;
 END;
 END IF;
END;
$discovery$;
