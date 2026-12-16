-- Disposable current-schema clone checks only; never production data.

-- POSTCONDITIONS pilot admission; commit 9cf2b92ab80e4c0603bca453dcd747e67dd57eda; candidates/atlas_noncommercial_institutional_pilot_admission_v1/postconditions.sql; blob 59b991adb910e3aeabe7fa4d6c7991442ccf8c7f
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
 -- The three admission wrappers above remain present. This composed package
 -- also installs the six signed activation/operations wrappers from later
 -- pinned stages, so validate the exact complete nine-function surface.
 FOREACH v_sig IN ARRAY ARRAY[
  'public.read_institutional_pilot_sponsor_self_api_v1(uuid)',
  'public.respond_institutional_pilot_sponsor_self_api_v1(uuid,text)',
  'public.admit_institutional_pilot_native_onboarding_self_api_v1(uuid,uuid)',
  'public.read_institutional_pilot_activation_self_api_v1(uuid)',
  'public.respond_institutional_pilot_activation_self_api_v1(uuid,text)',
  'public.activate_institutional_pilot_native_ledger_self_api_v1(uuid)',
  'public.revoke_institutional_pilot_standing_scope_self_api_v1(uuid,text)',
  'public.read_institutional_pilot_original_work_results_self_api_v1(uuid,uuid,uuid,integer)',
  'public.read_institutional_pilot_connection_management_self_api_v1(uuid,uuid)'
 ] LOOP
  IF to_regprocedure(v_sig) IS NULL
   OR NOT has_function_privilege('authenticated',v_sig,'EXECUTE')
   OR has_function_privilege('anon',v_sig,'EXECUTE')
   OR has_function_privilege('service_role',v_sig,'EXECUTE') THEN
   RAISE EXCEPTION 'Exact signed pilot wrapper identity/ACL failed: %',v_sig;
  END IF;
 END LOOP;
 IF (SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
   WHERE n.nspname='public' AND p.proname LIKE '%institutional_pilot%')<>9 THEN
  RAISE EXCEPTION 'Unexpected public pilot entrypoint outside exact nine-function surface';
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

-- POSTCONDITIONS native Person connection; commit e1992073e79dc36f686bcb4a90a23c2ecf9760a9; candidates/atlas_native_ledger_person_connection_consent_v1/postconditions.sql; blob e40c80aa475d5e89f3e25c86b1cee5369219608a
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

-- POSTCONDITIONS native Ledger activation; commit 8cec9c4389b2063eb1b8f3b4ae5c28178a34f15c; candidates/shared_atlas_pilot_native_ledger_activation_v1/postconditions.sql; blob 70c324d480e8c71184a08ab338167f2518998990
-- Structural and privacy postconditions on the disposable clone.
DO $proof$
DECLARE s text;
BEGIN
 IF NOT EXISTS(SELECT 1 FROM pg_class WHERE oid='atlas.institutional_pilot_activation_reviews'::regclass AND relrowsecurity)
 OR EXISTS(SELECT 1 FROM atlas.institutional_pilot_activation_reviews)
 THEN RAISE EXCEPTION 'Activation review table must be private and unseeded'; END IF;
 FOREACH s IN ARRAY ARRAY['anon','authenticated','service_role'] LOOP
  IF has_table_privilege(s,'atlas.institutional_pilot_activation_reviews','SELECT,INSERT,UPDATE,DELETE')
  THEN RAISE EXCEPTION 'Activation review table improperly exposed: %',s; END IF;
 END LOOP;
 FOREACH s IN ARRAY ARRAY[
 'atlas.pilot_activation_source_current_internal_v1(uuid,uuid)',
 'atlas.prepare_institutional_pilot_activation_review_internal_v1(uuid,uuid,uuid,text,uuid,text,uuid,text,text,text,timestamptz)',
 'atlas.withdraw_institutional_pilot_activation_review_internal_v1(uuid)',
 'atlas.institutional_pilot_activation_sponsor_internal_v1(uuid,text)',
 'atlas.activate_institutional_pilot_native_ledger_internal_v1(uuid)']
 LOOP
  IF to_regprocedure(s) IS NULL OR has_function_privilege('anon',s,'EXECUTE')
  OR has_function_privilege('authenticated',s,'EXECUTE') OR has_function_privilege('service_role',s,'EXECUTE')
  THEN RAISE EXCEPTION 'Private activation ACL failed: %',s; END IF;
 END LOOP;
 FOREACH s IN ARRAY ARRAY[
 'public.read_institutional_pilot_activation_self_api_v1(uuid)',
 'public.respond_institutional_pilot_activation_self_api_v1(uuid,text)',
 'public.activate_institutional_pilot_native_ledger_self_api_v1(uuid)']
 LOOP
  IF to_regprocedure(s) IS NULL OR NOT has_function_privilege('authenticated',s,'EXECUTE')
  OR has_function_privilege('anon',s,'EXECUTE') OR has_function_privilege('service_role',s,'EXECUTE')
  THEN RAISE EXCEPTION 'Signed activation ACL failed: %',s; END IF;
 END LOOP;
 IF (SELECT count(*) FROM pg_trigger WHERE tgrelid='ledger.ledgers'::regclass AND tgenabled='O'
 AND tgname IN ('ledger_activation_guard_v1','ledger_binding_context_identity_on_activation_v1','ledger_canonical_context_identity_guard_v1','ledger_activation_completes_onboarding_v1'))<>4
 THEN RAISE EXCEPTION 'Canonical native activation chain missing'; END IF;
END;
$proof$;

-- POSTCONDITIONS pilot operation authority; commit 8cec9c4389b2063eb1b8f3b4ae5c28178a34f15c; candidates/shared_atlas_pilot_operational_authority_v1/postconditions.sql; blob 807333fe61da23ee99fdd788dc0187825b28c0f1
DO $proof$
DECLARE s text;
BEGIN
 FOREACH s IN ARRAY ARRAY[
 'atlas.is_institutional_pilot_routing_internal_v1(uuid,uuid)',
 'atlas.pilot_operation_relation_internal_v1(uuid,uuid,uuid,text)',
 'atlas.pilot_or_legacy_work_operation_actor_internal_v1(uuid,uuid,text,boolean)',
 'atlas.pilot_standing_issuer_current_internal_v1(uuid,uuid,uuid,boolean)',
 'atlas.pilot_signed_session_current_internal_v1()']
 LOOP
  IF to_regprocedure(s) IS NULL OR has_function_privilege('anon',s,'EXECUTE')
   OR has_function_privilege('authenticated',s,'EXECUTE') OR has_function_privilege('service_role',s,'EXECUTE')
  THEN RAISE EXCEPTION 'Private operational ACL failed: %',s; END IF;
 END LOOP;
 FOREACH s IN ARRAY ARRAY[
 'public.revoke_institutional_pilot_standing_scope_self_api_v1(uuid,text)',
 'public.read_institutional_pilot_original_work_results_self_api_v1(uuid,uuid,uuid,integer)']
 LOOP
  IF to_regprocedure(s) IS NULL OR NOT has_function_privilege('authenticated',s,'EXECUTE')
   OR has_function_privilege('anon',s,'EXECUTE') OR has_function_privilege('service_role',s,'EXECUTE')
  THEN RAISE EXCEPTION 'Signed operational ACL failed: %',s; END IF;
 END LOOP;
 IF EXISTS(SELECT 1 FROM reality.responsibility_relations WHERE responsibility_key='institutional_pilot_operations')
 THEN RAISE EXCEPTION 'Operational authority must not be seeded'; END IF;
 IF EXISTS(SELECT 1 FROM atlas.institutional_pilot_activation_reviews r
 JOIN atlas.principal_ledger_authorities a ON a.ledger_id=r.activated_ledger_id)
 OR EXISTS(SELECT 1 FROM atlas.institutional_pilot_activation_reviews r
 JOIN atlas.organization_memberships m ON m.organization_id=r.routing_organization_id)
 THEN RAISE EXCEPTION 'Pilot legacy root or membership unexpectedly granted'; END IF;
END;
$proof$;

-- Governor-specific source and ACL contract, separate from signed behavior proof.
DO $governor$
DECLARE s text;
BEGIN
 FOREACH s IN ARRAY ARRAY[
  'atlas.native_ledger_operation_relation_internal_v1(uuid,uuid,uuid,text,text,jsonb)',
  'atlas.company_work_connected_person_choices_core_internal_v1(uuid,uuid,integer,uuid,boolean)',
  'public.company_work_connected_person_choices_operational_self_api_v1(uuid,uuid,integer,uuid)',
  'public.read_institutional_pilot_connection_management_self_api_v1(uuid,uuid)',
  'atlas.native_ledger_standing_scopes_self_api_v1()'
 ] LOOP
  IF to_regprocedure(s) IS NULL THEN RAISE EXCEPTION 'Pilot governor source missing: %',s; END IF;
 END LOOP;
 IF has_function_privilege('anon','public.company_work_connected_person_choices_operational_self_api_v1(uuid,uuid,integer,uuid)','EXECUTE')
  OR NOT has_function_privilege('authenticated','public.company_work_connected_person_choices_operational_self_api_v1(uuid,uuid,integer,uuid)','EXECUTE')
  OR has_function_privilege('service_role','public.company_work_connected_person_choices_operational_self_api_v1(uuid,uuid,integer,uuid)','EXECUTE')
 THEN RAISE EXCEPTION 'Operational Person reader ACL drift'; END IF;
 IF has_function_privilege('anon','public.read_institutional_pilot_connection_management_self_api_v1(uuid,uuid)','EXECUTE')
  OR NOT has_function_privilege('authenticated','public.read_institutional_pilot_connection_management_self_api_v1(uuid,uuid)','EXECUTE')
  OR has_function_privilege('service_role','public.read_institutional_pilot_connection_management_self_api_v1(uuid,uuid)','EXECUTE')
 THEN RAISE EXCEPTION 'Pilot connection management ACL drift'; END IF;
 IF EXISTS(SELECT 1 FROM reality.responsibility_relations WHERE responsibility_key='institutional_pilot_operations')
  OR EXISTS(SELECT 1 FROM atlas.institutional_pilot_activation_reviews)
 THEN RAISE EXCEPTION 'Production candidate must not seed pilot authority or evidence'; END IF;
END;
$governor$;
