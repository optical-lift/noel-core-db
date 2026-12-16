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
