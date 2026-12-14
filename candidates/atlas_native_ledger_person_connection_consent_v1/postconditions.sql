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
