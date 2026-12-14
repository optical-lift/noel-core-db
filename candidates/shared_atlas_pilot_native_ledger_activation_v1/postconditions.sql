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
