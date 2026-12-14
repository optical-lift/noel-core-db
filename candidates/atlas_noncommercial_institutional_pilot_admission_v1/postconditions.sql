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
