-- Fictional PG17-only continuation of 08, NOT genuine signed actor proof.
-- This is included inside 08's disposable transaction before ROLLBACK.
DO $revalidation_test$
DECLARE f regprocedure;
BEGIN
 IF current_database()<>'corrective_synthetic'
    OR current_user<>'postgres' OR to_regnamespace('fixture') IS NULL
 THEN RAISE EXCEPTION 'Fictional test substrate required'; END IF;
END
$revalidation_test$;
\ir 09_corrective_prework_evidence_revalidation_held.sql
CREATE FUNCTION fixture.matches(
 p_property uuid DEFAULT fixture.id('weed-policy'),
 p_effective uuid DEFAULT fixture.id('weed-policy'),
 p_observation uuid DEFAULT fixture.id('observation')
) RETURNS boolean LANGUAGE sql STABLE AS $$
 SELECT atlas.corrective_prework_evidence_matches_held_v1(
 fixture.id('org'),fixture.id('ledger'),fixture.id('farm'),fixture.id('weed-state'),
 fixture.id('requirement'),fixture.id('downstream'),$1,$2,$3)
$$;
DO $revalidation_matrix$
DECLARE baseline jsonb; root_receipt jsonb; f regprocedure;
BEGIN
 baseline:=fixture.snapshot();
 FOREACH f IN ARRAY ARRAY[
 'atlas.qualify_corrective_readiness_source_held_v1(uuid,uuid,uuid,uuid,uuid,uuid)'::regprocedure,
 'atlas.corrective_prework_evidence_matches_held_v1(uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid)'::regprocedure,
 'atlas.review_corrective_readiness_evidence_held_v1(uuid,uuid,uuid,uuid,uuid,uuid)'::regprocedure
 ] LOOP
 IF has_function_privilege('anon',f,'EXECUTE')
 OR has_function_privilege('authenticated',f,'EXECUTE')
 OR has_function_privilege('service_role',f,'EXECUTE')
 THEN RAISE EXCEPTION 'Private evidence helper became callable'; END IF;
 END LOOP;
 root_receipt:=fixture.review();
 PERFORM fixture.assert_review('corrective_evidence_qualified_for_governor_review',true);
 IF NOT fixture.matches() OR fixture.matches(fixture.id('wrong'))
 OR fixture.matches(fixture.id('weed-policy'),fixture.id('wrong'))
 OR fixture.matches(fixture.id('weed-policy'),fixture.id('weed-policy'),fixture.id('wrong'))
 OR fixture.matches(NULL)
 THEN RAISE EXCEPTION 'Exact frozen evidence agreement failed'; END IF;
 IF atlas.corrective_prework_evidence_matches_held_v1(
 fixture.id('wrong-org'),fixture.id('ledger'),fixture.id('farm'),fixture.id('weed-state'),
 fixture.id('requirement'),fixture.id('downstream'),fixture.id('weed-policy'),fixture.id('weed-policy'),fixture.id('observation'))
 THEN RAISE EXCEPTION 'Wrong organization matched'; END IF;
 -- The evidence helper does not provide actor authority; an outsider still
 -- cannot enter the root review. No public wrapper calls the private matcher.
 BEGIN
 PERFORM set_config('fixture.actor','outsider',true);
 PERFORM fixture.review();
 RAISE EXCEPTION 'Original root review accepted outsider';
 EXCEPTION WHEN SQLSTATE '42501' THEN NULL; END;
 BEGIN
 UPDATE atlas.care_observation_events SET observed_at=now()-interval '2 hours';
 UPDATE atlas.care_current_state SET last_observed_at=now()-interval '2 hours';
 IF fixture.matches() THEN RAISE EXCEPTION 'Stale evidence matched'; END IF;
 RAISE EXCEPTION USING ERRCODE='P0002';
 EXCEPTION WHEN SQLSTATE 'P0002' THEN NULL; END;
 BEGIN
 UPDATE atlas.work_items SET work_state='completed' WHERE id=fixture.id('downstream');
 IF fixture.matches() THEN RAISE EXCEPTION 'Terminal downstream Work matched'; END IF;
 RAISE EXCEPTION USING ERRCODE='P0002';
 EXCEPTION WHEN SQLSTATE 'P0002' THEN NULL; END;
 BEGIN
 INSERT INTO atlas.governed_farm_rulebook_scope_versions_v1
 SELECT fixture.id('weed-policy-revision'),organization_id,ledger_id,farm_id,source_rule_id,scope_key,scope_kind,2,'active',policy
 FROM atlas.governed_farm_rulebook_scope_versions_v1 WHERE id=fixture.id('weed-policy');
 IF fixture.matches() OR NOT fixture.matches(fixture.id('weed-policy-revision'),fixture.id('weed-policy-revision'))
 THEN RAISE EXCEPTION 'Policy revision did not invalidate frozen evidence'; END IF;
 RAISE EXCEPTION USING ERRCODE='P0002';
 EXCEPTION WHEN SQLSTATE 'P0002' THEN NULL; END;
 BEGIN
 INSERT INTO atlas.care_observation_events
 SELECT fixture.id('new-observation'),scope_kind,scope_id,subject_domain,subject_kind,subject_id,
 now()-interval '1 minute',condition_state,inferred_from_clock,observed_by_user_id,source_kind,metadata
 FROM atlas.care_observation_events WHERE id=fixture.id('observation');
 UPDATE atlas.care_current_state SET last_observation_id=fixture.id('new-observation'),last_observed_at=now()-interval '1 minute';
 IF fixture.matches() OR NOT fixture.matches(fixture.id('weed-policy'),fixture.id('weed-policy'),fixture.id('new-observation'))
 THEN RAISE EXCEPTION 'New observation did not invalidate frozen evidence'; END IF;
 RAISE EXCEPTION USING ERRCODE='P0002';
 EXCEPTION WHEN SQLSTATE 'P0002' THEN NULL; END;
 IF fixture.review() IS DISTINCT FROM root_receipt OR fixture.snapshot() IS DISTINCT FROM baseline
 THEN RAISE EXCEPTION 'Source refactor altered review or fixture'; END IF;
 RAISE NOTICE 'CORRECTIVE_FROZEN_EVIDENCE_REVALIDATION=PASS; ACTOR_AUTHORITY_NOT_GRANTED; OFFER_WRITER_UNCHANGED';
END
$revalidation_matrix$;
