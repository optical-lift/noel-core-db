-- Structural checks on disposable clone, before any reviewed-authority fixture.
DO $proof$
DECLARE s text;
BEGIN
 FOREACH s IN ARRAY ARRAY[
  'atlas.prepare_reviewed_pilot_activation_internal_v1(uuid,uuid,uuid,text,uuid,text,uuid,text,uuid,text,text,timestamptz)',
  'atlas.admit_reviewed_pilot_operations_internal_v1(uuid,uuid,uuid,text,text[],timestamptz)'
 ] LOOP
  IF to_regprocedure(s) IS NULL OR has_function_privilege('anon',s,'EXECUTE')
  OR has_function_privilege('authenticated',s,'EXECUTE') OR has_function_privilege('service_role',s,'EXECUTE')
  OR EXISTS(SELECT 1 FROM pg_proc p CROSS JOIN LATERAL aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) a
    WHERE p.oid=to_regprocedure(s) AND a.grantee=0 AND a.privilege_type='EXECUTE')
  THEN RAISE EXCEPTION 'Private reviewed authority command ACL failure: %',s; END IF;
 END LOOP;
 IF EXISTS(SELECT 1 FROM reality.responsibility_relations
 WHERE establishment_kind IN ('reviewed_institutional_pilot_activation_v1','reviewed_institutional_pilot_operations_v1'))
 THEN RAISE EXCEPTION 'Reviewed authority candidate seeded a real or fictional relation'; END IF;
 BEGIN
 PERFORM atlas.prepare_reviewed_pilot_activation_internal_v1(NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL);
 RAISE EXCEPTION 'Empty activation decision unexpectedly admitted';
 EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 BEGIN
 PERFORM atlas.admit_reviewed_pilot_operations_internal_v1(NULL,NULL,NULL,NULL,NULL,NULL);
 RAISE EXCEPTION 'Empty operational decision unexpectedly admitted';
 EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
END;
$proof$;
