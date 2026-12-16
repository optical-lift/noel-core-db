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
