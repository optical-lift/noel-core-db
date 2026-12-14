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
