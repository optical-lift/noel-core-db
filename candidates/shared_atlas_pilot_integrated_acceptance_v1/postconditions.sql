-- Run before any fictional fixture. Exact component postconditions.

-- EXACT POSTCONDITIONS PR 3745 ea3a1f0bb8ed5df78c2705fd0bdce349bd80d634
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

-- EXACT POSTCONDITIONS PR 3743 9cf2b92ab80e4c0603bca453dcd747e67dd57eda
-- Structural acceptance only, not signed actor proof.
DO $proof$
DECLARE v_sig text; v_count bigint;
BEGIN
 IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='atlas.implementation_cases'::regclass
   AND conname='implementation_cases_exact_origin_v1'
   AND pg_get_constraintdef(oid) LIKE '%institutional_pilot%')
 OR NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='atlas.implementation_cases'::regclass
   AND conname='implementation_cases_pilot_shape_v1')
 OR to_regclass('atlas.implementation_pilot_approval_uq') IS NULL
 OR to_regclass('atlas.implementation_pilot_open_boundary_uq') IS NULL THEN
  RAISE EXCEPTION 'Pilot origin or uniqueness guard absent';
 END IF;
 FOREACH v_sig IN ARRAY ARRAY[
 'atlas.institutional_pilot_actor_current_internal_v1(uuid,uuid)',
 'atlas.institutional_pilot_practitioner_current_internal_v1(uuid,uuid)',
 'atlas.admit_institutional_pilot_case_internal_v1(uuid,text,uuid,text,text,uuid,uuid,uuid,uuid,timestamptz)',
 'atlas.read_institutional_pilot_sponsor_internal_v1(uuid)',
 'atlas.respond_institutional_pilot_sponsor_internal_v1(uuid,text)']
 LOOP
  IF to_regprocedure(v_sig) IS NULL OR
   has_function_privilege('anon',v_sig,'EXECUTE') OR
   has_function_privilege('authenticated',v_sig,'EXECUTE') OR
   has_function_privilege('service_role',v_sig,'EXECUTE') THEN
   RAISE EXCEPTION 'Pilot private ACL failed: %',v_sig;
  END IF;
 END LOOP;
 FOREACH v_sig IN ARRAY ARRAY[
 'public.read_institutional_pilot_sponsor_self_api_v1(uuid)',
 'public.respond_institutional_pilot_sponsor_self_api_v1(uuid,text)',
 'public.admit_institutional_pilot_native_onboarding_self_api_v1(uuid,uuid)']
 LOOP
  IF to_regprocedure(v_sig) IS NULL OR
   has_function_privilege('anon',v_sig,'EXECUTE') OR
   NOT has_function_privilege('authenticated',v_sig,'EXECUTE') OR
   has_function_privilege('service_role',v_sig,'EXECUTE') THEN
   RAISE EXCEPTION 'Exact signed pilot wrapper ACL failed: %',v_sig;
  END IF;
 END LOOP;
 IF (SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
   WHERE n.nspname='public' AND p.proname LIKE '%institutional_pilot%')<>3 THEN
  RAISE EXCEPTION 'Unexpected public pilot entrypoint';
 END IF;
 SELECT count(*) INTO v_count FROM atlas.implementation_cases WHERE case_origin='institutional_pilot';
 IF v_count<>0 THEN RAISE EXCEPTION 'Candidate must not seed pilot cases'; END IF;
 BEGIN
  PERFORM atlas.admit_institutional_pilot_case_internal_v1(NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL);
  RAISE EXCEPTION 'Empty approval unexpectedly accepted';
 EXCEPTION WHEN invalid_parameter_value THEN NULL;
 END;
 IF EXISTS(SELECT 1 FROM atlas.implementation_cases WHERE case_origin='institutional_pilot') THEN
  RAISE EXCEPTION 'Failed approval created a case';
 END IF;
END;
$proof$;

DO $native_hold$
BEGIN
 IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='atlas.implementation_cases'::regclass AND conname='implementation_pilot_native_link_uq')
 OR NOT EXISTS(SELECT 1 FROM pg_trigger WHERE tgrelid='ledger.onboarding_cases'::regclass AND tgname='ledger_held_institutional_pilot_onboarding_v1' AND tgenabled='O') THEN
  RAISE EXCEPTION 'Native pilot link or hard hold missing'; END IF;
 IF has_function_privilege('authenticated','atlas.admit_institutional_pilot_native_onboarding_internal_v1(uuid,uuid)','EXECUTE')
 OR has_function_privilege('anon','atlas.admit_institutional_pilot_native_onboarding_internal_v1(uuid,uuid)','EXECUTE')
 OR has_function_privilege('service_role','atlas.admit_institutional_pilot_native_onboarding_internal_v1(uuid,uuid)','EXECUTE') THEN
  RAISE EXCEPTION 'Private native admission improperly exposed'; END IF;
 IF EXISTS(SELECT 1 FROM ledger.onboarding_cases WHERE onboarding_basis->>'source'='institutional_pilot_native_admission_v1') THEN
  RAISE EXCEPTION 'Candidate must not seed native pilot onboarding'; END IF;
END;
$native_hold$;

-- EXACT POSTCONDITIONS PR 3739 e1992073e79dc36f686bcb4a90a23c2ecf9760a9
-- Disposable clone only; structural admission, not signed behavioral proof.
DO $proof$
DECLARE v_sig text; v_role text;
BEGIN
 IF NOT (SELECT relrowsecurity FROM pg_class WHERE oid='atlas.native_ledger_person_connection_invites'::regclass) THEN
   RAISE EXCEPTION 'Private invite RLS absent';
 END IF;
 FOREACH v_role IN ARRAY ARRAY['anon','authenticated','service_role'] LOOP
   IF has_table_privilege(v_role,'atlas.native_ledger_person_connection_invites','SELECT,INSERT,UPDATE,DELETE')
      OR has_function_privilege(v_role,'atlas.native_ledger_connection_actor_internal_v1()','EXECUTE')
      OR has_function_privilege(v_role,'atlas.native_ledger_connection_proposer_current_internal_v1(uuid,uuid,uuid,uuid,uuid)','EXECUTE') THEN
     RAISE EXCEPTION 'Direct invitation/authority bypass: %',v_role;
   END IF;
 END LOOP;
 FOREACH v_sig IN ARRAY ARRAY[
 'public.propose_native_ledger_person_connection_self_api_v1(uuid,uuid,uuid,uuid,text,timestamptz)',
 'public.read_native_ledger_person_connection_self_api_v1(uuid)',
 'public.respond_native_ledger_person_connection_self_api_v1(uuid,text)',
 'public.withdraw_native_ledger_person_connection_self_api_v1(uuid,uuid,uuid)'] LOOP
   IF NOT has_function_privilege('authenticated',v_sig,'EXECUTE')
      OR has_function_privilege('anon',v_sig,'EXECUTE')
      OR has_function_privilege('service_role',v_sig,'EXECUTE') THEN
     RAISE EXCEPTION 'Incorrect signed membrane privileges: %',v_sig;
   END IF;
 END LOOP;
 IF EXISTS(SELECT 1 FROM atlas.native_ledger_person_connection_invites) THEN
   RAISE EXCEPTION 'Candidate must not provision real or fixture invitations';
 END IF;
END;
$proof$;

DO $discovery$
BEGIN
 IF to_regprocedure('public.next_native_ledger_person_connection_self_api_v1()') IS NULL
 OR has_function_privilege('anon','public.next_native_ledger_person_connection_self_api_v1()','EXECUTE')
 OR has_function_privilege('service_role','public.next_native_ledger_person_connection_self_api_v1()','EXECUTE')
 OR NOT has_function_privilege('authenticated','public.next_native_ledger_person_connection_self_api_v1()','EXECUTE') THEN
 RAISE EXCEPTION 'Recipient discovery ACL failed'; END IF;
 IF auth.uid() IS NULL THEN
 BEGIN
 PERFORM public.next_native_ledger_person_connection_self_api_v1();
 RAISE EXCEPTION 'Unsigned discovery unexpectedly accepted';
 EXCEPTION WHEN insufficient_privilege THEN NULL;
 END;
 END IF;
END;
$discovery$;
