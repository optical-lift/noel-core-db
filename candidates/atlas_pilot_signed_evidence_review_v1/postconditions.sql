-- Held structural/unsigned proof only. Actual signed review witness required.
DO $proof$
DECLARE s text;
BEGIN
 IF NOT EXISTS(SELECT 1 FROM pg_class WHERE oid='atlas.pilot_evidence_review_packets_v1'::regclass AND relrowsecurity)
 OR EXISTS(SELECT 1 FROM unnest(ARRAY['anon','authenticated','service_role']) r
 WHERE has_table_privilege(r,'atlas.pilot_evidence_review_packets_v1','SELECT,INSERT,UPDATE,DELETE'))
 OR EXISTS(SELECT 1 FROM atlas.pilot_evidence_review_packets_v1)
 THEN RAISE EXCEPTION 'Private empty packet custody required'; END IF;
 FOREACH s IN ARRAY ARRAY['public.read_pilot_evidence_review_self_api_v1(uuid,text)',
 'public.submit_pilot_evidence_review_self_api_v1(uuid,text,uuid,jsonb)',
 'public.decide_pilot_evidence_review_self_api_v1(uuid,text,uuid,text,text)'] LOOP
  IF to_regprocedure(s) IS NULL OR NOT has_function_privilege('authenticated',s,'EXECUTE')
  OR has_function_privilege('anon',s,'EXECUTE') OR has_function_privilege('service_role',s,'EXECUTE')
  THEN RAISE EXCEPTION 'Signed review ACL failed: %',s; END IF;
 END LOOP;
 FOREACH s IN ARRAY ARRAY['atlas.pilot_evidence_review_context_internal_v1(uuid,text)',
 'atlas.normalize_pilot_evidence_packet_internal_v1(text,jsonb)'] LOOP
  IF to_regprocedure(s) IS NULL OR EXISTS(SELECT 1 FROM unnest(ARRAY['anon','authenticated','service_role']) r
  WHERE has_function_privilege(r,s,'EXECUTE')) THEN RAISE EXCEPTION 'Private helper ACL failed: %',s; END IF;
 END LOOP;
 IF auth.uid() IS NULL THEN
  BEGIN PERFORM public.read_pilot_evidence_review_self_api_v1(gen_random_uuid(),'activation');
   RAISE EXCEPTION 'Unsigned review read accepted'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN PERFORM public.submit_pilot_evidence_review_self_api_v1(gen_random_uuid(),'activation',gen_random_uuid(),'{}');
   RAISE EXCEPTION 'Unsigned submission accepted'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
  BEGIN PERFORM public.decide_pilot_evidence_review_self_api_v1(gen_random_uuid(),'activation',gen_random_uuid(),'admit','not proof');
   RAISE EXCEPTION 'Unsigned decision accepted'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 END IF;
END;
$proof$;
