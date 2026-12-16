-- Structural only; signed behavior still required.
DO $proof$
BEGIN
 IF to_regprocedure('public.prepare_pilot_evidence_service_v1(text,uuid,uuid,text,uuid,jsonb)') IS NULL
 OR NOT has_function_privilege('service_role','public.prepare_pilot_evidence_service_v1(text,uuid,uuid,text,uuid,jsonb)','EXECUTE')
 OR has_function_privilege('authenticated','public.prepare_pilot_evidence_service_v1(text,uuid,uuid,text,uuid,jsonb)','EXECUTE')
 OR has_function_privilege('anon','public.prepare_pilot_evidence_service_v1(text,uuid,uuid,text,uuid,jsonb)','EXECUTE')
 OR has_function_privilege('service_role','public.decide_pilot_evidence_review_self_api_v1(uuid,text,uuid,text,text)','EXECUTE')
 OR has_function_privilege('service_role','public.enroll_pilot_preparation_self_api_v1(uuid,text,timestamptz)','EXECUTE')
 THEN RAISE EXCEPTION 'Preparation and judgment ACL separation failed'; END IF;
 IF NOT has_function_privilege('authenticated','public.read_pilot_preparation_self_api_v1(uuid,text)','EXECUTE')
 OR NOT has_function_privilege('authenticated','public.revoke_pilot_preparation_self_api_v1(uuid)','EXECUTE')
 OR has_function_privilege('service_role','public.read_pilot_preparation_self_api_v1(uuid,text)','EXECUTE')
 OR has_function_privilege('service_role','public.revoke_pilot_preparation_self_api_v1(uuid)','EXECUTE')
 OR has_function_privilege('anon','public.read_pilot_preparation_self_api_v1(uuid,text)','EXECUTE')
 OR has_function_privilege('anon','public.revoke_pilot_preparation_self_api_v1(uuid)','EXECUTE')
 THEN RAISE EXCEPTION 'Signed enrollment controls ACL mismatch'; END IF;
 IF EXISTS(SELECT 1 FROM atlas.delegated_agent_authorizations WHERE 'institutional.pilot.evidence.prepare'=ANY(allowed_command_keys))
 OR EXISTS(SELECT 1 FROM atlas.pilot_evidence_review_packets_v1 WHERE delegated_invocation_id IS NOT NULL)
 THEN RAISE EXCEPTION 'Held source seeded grant or packet'; END IF;
END;
$proof$;

-- The new case-scoped helpers must remain private. Preserve the canonical
-- credential separation trigger on both legacy authority tables.
DO $case_role_proof$
DECLARE s text;
BEGIN
 FOREACH s IN ARRAY ARRAY['atlas.institutional_pilot_practitioner_credential_mode_internal_v1(uuid,uuid)','atlas.institutional_pilot_case_practitioner_current_internal_v1(uuid,uuid,uuid)']
 LOOP
  IF to_regprocedure(s) IS NULL OR has_function_privilege('anon',s,'EXECUTE')
   OR has_function_privilege('authenticated',s,'EXECUTE') OR has_function_privilege('service_role',s,'EXECUTE')
  THEN RAISE EXCEPTION 'Private case practitioner role ACL mismatch'; END IF;
 END LOOP;
 IF (SELECT count(*) FROM pg_trigger t WHERE t.tgfoid=to_regprocedure('atlas.enforce_practitioner_principal_identity_separation_v1()')
  AND t.tgrelid IN ('atlas.principals'::regclass,'atlas.implementation_practitioners'::regclass)
  AND t.tgenabled IN ('O','A') AND NOT t.tgisinternal)<>2
 THEN RAISE EXCEPTION 'Legacy credential separation trigger missing'; END IF;
END;
$case_role_proof$;
