-- FICTIONAL PG17 ONLY: minimal schema shapes for exact held SQL 01/06/07.
-- Auth/custody helpers below are test doubles, not real GoTrue or live RLS proof.
-- No production schema, credentials, rows, roles snapshot or network connection.
\set ON_ERROR_STOP on
BEGIN;
DO $preflight$
BEGIN
 IF current_database()<>'corrective_synthetic' OR current_user<>'postgres'
    OR current_setting('server_version_num')::int/10000<>17
    OR to_regnamespace('atlas') IS NOT NULL OR to_regnamespace('reality') IS NOT NULL
 THEN RAISE EXCEPTION 'Not a fresh fictional PG17 database'; END IF;
END
$preflight$;
CREATE ROLE anon NOLOGIN;
CREATE ROLE authenticated NOLOGIN;
CREATE ROLE service_role NOLOGIN;
CREATE SCHEMA atlas;
CREATE SCHEMA reality;
CREATE SCHEMA fixture;
CREATE FUNCTION fixture.id(text) RETURNS uuid LANGUAGE sql IMMUTABLE
 AS $$ SELECT md5($1)::uuid $$;
CREATE TABLE atlas.growing_objects(id uuid PRIMARY KEY,farm_id uuid,object_type text);
CREATE TABLE reality.entities(id uuid PRIMARY KEY,identity_state text,entity_kind text,metadata jsonb);
CREATE TABLE atlas.farms(id uuid PRIMARY KEY,organization_id uuid,status text);
CREATE TABLE atlas.farm_crop_ledger_custody_v1(farm_id uuid,ledger_id uuid,custody_state text,ended_at timestamptz);
CREATE TABLE atlas.ledger_organization_participations(organization_id uuid,ledger_id uuid,status text,ended_at timestamptz,participation_kind text,is_compatibility_primary boolean);
CREATE TABLE atlas.rhythm_state(id uuid PRIMARY KEY,organization_id uuid,farm_id uuid,subject_id uuid,rhythm_rule_id uuid,rhythm_binding_id uuid,subject_kind text,state text,rhythm_key text,last_qualifying_satisfaction_id uuid);
CREATE TABLE atlas.rhythm_rules(id uuid PRIMARY KEY,status text,validity_interval_seconds bigint);
CREATE TABLE atlas.rhythm_bindings(id uuid PRIMARY KEY,organization_id uuid,farm_id uuid,rhythm_rule_id uuid,active boolean);
CREATE TABLE atlas.mowing_area_state(object_id uuid,farm_id uuid,organization_id uuid,status text);
CREATE TABLE atlas.weed_cards(object_id uuid,farm_id uuid);
CREATE TABLE atlas.governed_rulebook_versions_v1(id uuid PRIMARY KEY,organization_id uuid,ledger_id uuid,subject_entity_id uuid,rule_status text,rule_key text,rule_version integer);
CREATE TABLE atlas.governed_farm_rulebook_scope_versions_v1(id uuid PRIMARY KEY,organization_id uuid,ledger_id uuid,farm_id uuid,source_rule_id uuid,scope_key text,scope_kind text,rule_version integer,rule_status text,policy jsonb);
CREATE TABLE atlas.governed_prework_candidate_offers_v1(id uuid PRIMARY KEY,organization_id uuid,ledger_id uuid,farm_id uuid,subject_id uuid,source_rule_id uuid,offer_state text,property_rule_version_id uuid,rule_version_id uuid);
CREATE TABLE atlas.work_requirements(id uuid PRIMARY KEY,organization_id uuid,state text,requirement_kind text,satisfied_at timestamptz,cancelled_at timestamptz,superseded_by_requirement_id uuid,earliest_relevant_at timestamptz);
CREATE TABLE atlas.work_items(id uuid PRIMARY KEY,organization_id uuid,work_state text,source_object_type text,source_object_id uuid);
CREATE TABLE atlas.work_requirement_links(requirement_id uuid,organization_id uuid,work_item_id uuid,active boolean,link_role text);
CREATE TABLE atlas.work_item_context_links(work_item_id uuid,organization_id uuid,subject_domain text,subject_kind text,relation_kind text,subject_id uuid);
CREATE TABLE atlas.care_current_state(id uuid PRIMARY KEY,scope_kind text,scope_id uuid,subject_domain text,subject_kind text,subject_id text,last_observation_id uuid,last_observed_at timestamptz,condition_state text);
CREATE TABLE atlas.care_observation_events(id uuid PRIMARY KEY,scope_kind text,scope_id uuid,subject_domain text,subject_kind text,subject_id text,observed_at timestamptz,condition_state text,inferred_from_clock boolean,observed_by_user_id uuid,source_kind text,metadata jsonb);
CREATE TABLE atlas.continuing_work_source_governance_events_v1(id uuid PRIMARY KEY,worker_scope_id uuid,organization_id uuid,ledger_id uuid,source_kind text,source_id uuid,authorization_method text);
CREATE TABLE atlas.company_work_standing_assignment_scopes(id uuid PRIMARY KEY,organization_id uuid,ledger_id uuid,worker_person_id uuid,accepted_by_person_id uuid,accepted_at timestamptz);
CREATE TABLE atlas.rhythm_satisfactions(id uuid PRIMARY KEY,rhythm_state_id uuid,satisfied_at timestamptz);
CREATE TABLE atlas.care_result_events(id uuid PRIMARY KEY,scope_kind text,scope_id uuid,subject_kind text,subject_id text,occurred_at timestamptz);
CREATE TABLE atlas.object_state(object_id uuid PRIMARY KEY,care_strategy text,care_strategy_set_at timestamptz);
CREATE TABLE atlas.tasks(id uuid PRIMARY KEY,farm_id uuid,status text,metadata jsonb,planned_occurrence_id uuid);
CREATE TABLE atlas.planned_work_occurrences(id uuid PRIMARY KEY,source_kind text,source_id uuid);
-- Test doubles ONLY: exercise caller-visible denial propagation without
-- claiming real signed sessions, Ledger authority or production schema parity.
CREATE FUNCTION atlas.company_work_native_ledger_owner_self_v1(uuid,uuid)
RETURNS uuid LANGUAGE plpgsql STABLE AS $$
BEGIN
 IF $1 IS DISTINCT FROM fixture.id('org') OR $2 IS DISTINCT FROM fixture.id('ledger')
 OR current_setting('fixture.actor',true) IS DISTINCT FROM 'root'
 THEN RAISE EXCEPTION 'fictional root denied' USING ERRCODE='42501'; END IF;
 RETURN fixture.id('owner');
END $$;
CREATE FUNCTION atlas.foundry_current_signed_principal_v1() RETURNS uuid LANGUAGE sql STABLE
 AS $$ SELECT CASE WHEN current_setting('fixture.actor',true)='root' THEN fixture.id('principal') END $$;
CREATE FUNCTION atlas.require_governed_farm_rulebook_root_v1(uuid,uuid,uuid,uuid)
RETURNS TABLE(actor_person_id uuid,actor_principal_id uuid,source_label text,cadence_seconds bigint)
LANGUAGE plpgsql STABLE AS $$
BEGIN
 IF $3 IS DISTINCT FROM fixture.id('farm') OR $4 NOT IN (fixture.id('weed-rule'),fixture.id('mow-rule'))
 THEN RAISE EXCEPTION 'fictional custody denied' USING ERRCODE='42501'; END IF;
 RETURN QUERY SELECT atlas.company_work_native_ledger_owner_self_v1($1,$2),
 atlas.foundry_current_signed_principal_v1(),'fictional'::text,86400::bigint;
END $$;
CREATE FUNCTION atlas.has_current_subject_disclosure_v1(uuid,uuid,text,text,uuid,text)
RETURNS boolean LANGUAGE sql STABLE AS $$
 SELECT $1=fixture.id('ledger') AND $2=fixture.id('owner') AND $3='spatial'
 AND $4='growing_object' AND $5 IN(fixture.id('weed-subject'),fixture.id('mow-subject'))
 AND $6 IN('identity','condition') AND current_setting('fixture.disclosure',true)='yes'
$$;
CREATE FUNCTION atlas.work_prerequisite_ledger_scope_v1(uuid,uuid,uuid)
RETURNS boolean LANGUAGE sql STABLE AS $$
 SELECT $1=fixture.id('org') AND $2=fixture.id('ledger') AND $3=fixture.id('downstream')
$$;
-- Deliberately permissive for missing/unknown, matching legacy helper's
-- relevant behavior. Held adapter must independently refuse unknown.
CREATE FUNCTION atlas.care_strategy_allows_ordinary_weeding_v1(uuid,date)
RETURNS boolean LANGUAGE sql STABLE AS $$
 SELECT coalesce((SELECT care_strategy NOT IN ('mow_and_hold','suppressed_by_tarp','mulch_hold','cover_crop_hold','resting_until_review','redesign_pending','removal_pending') FROM atlas.object_state WHERE object_id=$1),true)
$$;
-- Reuse exact original arbiter and attached transition trigger, then overlay.
\ir 01_single_authority_arbiter_held.sql
\ir 06_corrective_readiness_evidence_held.sql
\ir 07_corrective_readiness_postconditions_held.sql
SET LOCAL fixture.actor='root';
SET LOCAL fixture.disclosure='yes';
INSERT INTO atlas.farms VALUES (fixture.id('farm'),fixture.id('org'),'active');
INSERT INTO atlas.farm_crop_ledger_custody_v1 VALUES(fixture.id('farm'),fixture.id('ledger'),'active',NULL);
INSERT INTO atlas.ledger_organization_participations VALUES(fixture.id('org'),fixture.id('ledger'),'active',NULL,'governing',true);
INSERT INTO atlas.growing_objects
 SELECT fixture.id(k),fixture.id('farm'),'bed' FROM unnest(ARRAY['weed-subject','mow-subject']) k;
INSERT INTO reality.entities SELECT id,'canonical','growing_object','{"subjectDomain":"spatial"}' FROM atlas.growing_objects;
INSERT INTO atlas.rhythm_rules SELECT fixture.id(k),'active',86400 FROM unnest(ARRAY['weed-rule','mow-rule']) k;
INSERT INTO atlas.rhythm_bindings
 SELECT fixture.id(k||'-binding'),fixture.id('org'),fixture.id('farm'),fixture.id(k||'-rule'),true FROM unnest(ARRAY['weed','mow']) k;
INSERT INTO atlas.rhythm_state
 SELECT fixture.id(k||'-state'),fixture.id('org'),fixture.id('farm'),fixture.id(k||'-subject'),fixture.id(k||'-rule'),fixture.id(k||'-binding'),
 'growing_object','fallen_out_of_rhythm',CASE WHEN k='weed' THEN 'weed_stewardship' ELSE 'mowing' END,NULL FROM unnest(ARRAY['weed','mow']) k;
INSERT INTO atlas.weed_cards VALUES(fixture.id('weed-subject'),fixture.id('farm'));
INSERT INTO atlas.mowing_area_state VALUES(fixture.id('mow-subject'),fixture.id('farm'),fixture.id('org'),'open');
INSERT INTO atlas.governed_farm_rulebook_scope_versions_v1 VALUES
 (fixture.id('weed-policy'),fixture.id('org'),fixture.id('ledger'),fixture.id('farm'),fixture.id('weed-rule'),'property','property',1,'active',
 '{"eligibilityMode":"condition_triggered","triggerMode":"condition_only","strategyDisposition":"allow_action","maxObservationAgeSeconds":3600,"seasonKeys":[]}'),
 (fixture.id('mow-policy'),fixture.id('org'),fixture.id('ledger'),fixture.id('farm'),fixture.id('mow-rule'),'property','property',1,'active',
 '{"eligibilityMode":"standing_stewardship","seasonKeys":[]}');
INSERT INTO atlas.work_requirements VALUES(fixture.id('requirement'),fixture.id('org'),'active','operational',NULL,NULL,NULL,now()-interval '1 day');
INSERT INTO atlas.work_items VALUES(fixture.id('downstream'),fixture.id('org'),'open','fictional_requirement',fixture.id('requirement'));
INSERT INTO atlas.work_requirement_links VALUES(fixture.id('requirement'),fixture.id('org'),fixture.id('downstream'),true,'resolves');
INSERT INTO atlas.work_item_context_links VALUES(fixture.id('downstream'),fixture.id('org'),'spatial','growing_object','acts_on',fixture.id('weed-subject'));
INSERT INTO atlas.company_work_standing_assignment_scopes VALUES(fixture.id('scope'),fixture.id('org'),fixture.id('ledger'),fixture.id('worker'),fixture.id('worker'),now()-interval '1 day');
INSERT INTO atlas.continuing_work_source_governance_events_v1 VALUES(fixture.id('governance'),fixture.id('scope'),fixture.id('org'),fixture.id('ledger'),'rhythm_state',fixture.id('weed-state'),'standing_source_observed');
INSERT INTO atlas.care_observation_events VALUES
 (fixture.id('observation'),'farm',fixture.id('farm'),'farm','growing_object',fixture.id('weed-subject')::text,now()-interval '5 minutes','heavy',false,fixture.id('observer-user'),'standing_care_person_observation',
 jsonb_build_object('rhythmStateId',fixture.id('weed-state'),'ledgerId',fixture.id('ledger'),'governanceEventId',fixture.id('governance'),'workerPersonId',fixture.id('worker')));
INSERT INTO atlas.care_current_state VALUES(fixture.id('current'),'farm',fixture.id('farm'),'farm','growing_object',fixture.id('weed-subject')::text,fixture.id('observation'),now()-interval '5 minutes','heavy');
INSERT INTO atlas.object_state VALUES(fixture.id('weed-subject'),'active_hand_care',now()-interval '1 day');
CREATE FUNCTION fixture.review() RETURNS jsonb LANGUAGE sql STABLE AS $$
 SELECT atlas.review_corrective_readiness_evidence_held_v1(fixture.id('org'),fixture.id('ledger'),fixture.id('farm'),fixture.id('weed-state'),fixture.id('requirement'),fixture.id('downstream'))
$$;
CREATE FUNCTION fixture.assert_review(expected text, qualified boolean DEFAULT false)
RETURNS void LANGUAGE plpgsql AS $$
DECLARE j jsonb;
BEGIN
 j:=fixture.review();
 IF j->>'state' IS DISTINCT FROM expected OR j->>'evidenceQualified' IS DISTINCT FROM qualified::text
 OR j->>'candidateOfferAdmissible' IS DISTINCT FROM 'false'
 OR j->>'workCreated' IS DISTINCT FROM 'false'
 THEN RAISE EXCEPTION 'review expected %, got %',expected,j; END IF;
END $$;
CREATE FUNCTION fixture.snapshot() RETURNS jsonb LANGUAGE plpgsql AS $$
DECLARE t record; rows jsonb; result jsonb:='{}';
BEGIN
 FOR t IN SELECT tablename FROM pg_tables WHERE schemaname='atlas' ORDER BY tablename LOOP
  EXECUTE format('SELECT coalesce(jsonb_agg(to_jsonb(t) ORDER BY to_jsonb(t)::text),''[]''::jsonb) FROM atlas.%I t',t.tablename) INTO rows;
  result:=result||jsonb_build_object(t.tablename,rows);
 END LOOP;
 RETURN result;
END $$;
DO $tests$
DECLARE before_rows jsonb; j jsonb;
BEGIN
 before_rows:=fixture.snapshot();
 PERFORM fixture.assert_review('corrective_evidence_qualified_for_governor_review',true);
 PERFORM fixture.assert_review('corrective_evidence_qualified_for_governor_review',true);
 IF fixture.snapshot() IS DISTINCT FROM before_rows THEN RAISE EXCEPTION 'Review changed fixture rows'; END IF;
 j:=atlas.resolve_governed_canonical_farm_rule_authority_v1(fixture.id('org'),fixture.id('ledger'),fixture.id('farm'),fixture.id('mow-rule'),fixture.id('mow-subject'));
 IF j->>'state'<>'native_source_admitted_for_offer' OR j->>'candidateOfferAdmissible'<>'true'
 THEN RAISE EXCEPTION 'Standing mowing regression'; END IF;
 -- Existing offer trigger must deny weed even with qualified evidence.
 BEGIN
  INSERT INTO atlas.governed_prework_candidate_offers_v1 VALUES(fixture.id('forbidden-offer'),fixture.id('org'),fixture.id('ledger'),fixture.id('farm'),fixture.id('weed-subject'),fixture.id('weed-rule'),'offered',fixture.id('weed-policy'),fixture.id('weed-policy'));
  RAISE EXCEPTION 'Incorrect corrective offer admission';
 EXCEPTION WHEN SQLSTATE '42501' THEN NULL; END;
 -- Isolate negative cases in subtransactions and roll back each change.
 BEGIN
  UPDATE atlas.care_observation_events SET condition_state='clear';
  UPDATE atlas.care_current_state SET condition_state='clear';
  PERFORM fixture.assert_review('physical_condition_or_strategy_not_qualified');
  RAISE EXCEPTION USING ERRCODE='P0002';
 EXCEPTION WHEN SQLSTATE 'P0002' THEN NULL; END;
 BEGIN
  UPDATE atlas.object_state SET care_strategy='unknown';
  PERFORM fixture.assert_review('physical_condition_or_strategy_not_qualified');
  RAISE EXCEPTION USING ERRCODE='P0002';
 EXCEPTION WHEN SQLSTATE 'P0002' THEN NULL; END;
 BEGIN
  DELETE FROM atlas.object_state;
  PERFORM fixture.assert_review('physical_condition_or_strategy_not_qualified');
  RAISE EXCEPTION USING ERRCODE='P0002';
 EXCEPTION WHEN SQLSTATE 'P0002' THEN NULL; END;
 BEGIN
  UPDATE atlas.care_observation_events SET observed_at=now()-interval '2 hours';
  UPDATE atlas.care_current_state SET last_observed_at=now()-interval '2 hours';
  PERFORM fixture.assert_review('fresh_physical_observation_required');
  RAISE EXCEPTION USING ERRCODE='P0002';
 EXCEPTION WHEN SQLSTATE 'P0002' THEN NULL; END;
 BEGIN
  UPDATE atlas.care_observation_events SET inferred_from_clock=true;
  PERFORM fixture.assert_review('fresh_physical_observation_required');
  RAISE EXCEPTION USING ERRCODE='P0002';
 EXCEPTION WHEN SQLSTATE 'P0002' THEN NULL; END;
 BEGIN
  UPDATE atlas.care_observation_events SET metadata=metadata||'{"workerPersonId":"forged"}';
  PERFORM fixture.assert_review('fresh_physical_observation_required');
  RAISE EXCEPTION USING ERRCODE='P0002';
 EXCEPTION WHEN SQLSTATE 'P0002' THEN NULL; END;
 BEGIN
  INSERT INTO atlas.care_result_events VALUES(fixture.id('later-result'),'farm',fixture.id('farm'),'growing_object',fixture.id('weed-subject')::text,now());
  PERFORM fixture.assert_review('fresh_physical_observation_required');
  RAISE EXCEPTION USING ERRCODE='P0002';
 EXCEPTION WHEN SQLSTATE 'P0002' THEN NULL; END;
 BEGIN
  UPDATE atlas.work_items SET work_state='completed' WHERE id=fixture.id('downstream');
  PERFORM fixture.assert_review('held_downstream_source_unresolved_or_terminal');
  RAISE EXCEPTION USING ERRCODE='P0002';
 EXCEPTION WHEN SQLSTATE 'P0002' THEN NULL; END;
 BEGIN
  UPDATE atlas.work_item_context_links SET subject_id=fixture.id('mow-subject');
  PERFORM fixture.assert_review('held_downstream_source_unresolved_or_terminal');
  RAISE EXCEPTION USING ERRCODE='P0002';
 EXCEPTION WHEN SQLSTATE 'P0002' THEN NULL; END;
 BEGIN
  INSERT INTO atlas.work_items VALUES(fixture.id('duplicate'),fixture.id('org'),'open','rhythm_state',fixture.id('weed-state'));
  PERFORM fixture.assert_review('existing_original_work_requires_reconciliation');
  RAISE EXCEPTION USING ERRCODE='P0002';
 EXCEPTION WHEN SQLSTATE 'P0002' THEN NULL; END;
 BEGIN
  INSERT INTO atlas.tasks VALUES(fixture.id('old-task'),fixture.id('farm'),'blocked',jsonb_build_object('rhythm_state_id',fixture.id('weed-state')),NULL);
  PERFORM fixture.assert_review('existing_legacy_work_requires_reconciliation');
  RAISE EXCEPTION USING ERRCODE='P0002';
 EXCEPTION WHEN SQLSTATE 'P0002' THEN NULL; END;
 BEGIN
  UPDATE atlas.governed_farm_rulebook_scope_versions_v1 SET policy=policy||'{"seasonKeys":["summer"]}' WHERE id=fixture.id('weed-policy');
  PERFORM fixture.assert_review('held_rulebook');
  RAISE EXCEPTION USING ERRCODE='P0002';
 EXCEPTION WHEN SQLSTATE 'P0002' THEN NULL; END;
 BEGIN
  INSERT INTO atlas.governed_rulebook_versions_v1 VALUES(fixture.id('overlap'),fixture.id('org'),fixture.id('ledger'),fixture.id('weed-subject'),'active','conflict',1);
  PERFORM fixture.assert_review('held_rulebook');
  RAISE EXCEPTION USING ERRCODE='P0002';
 EXCEPTION WHEN SQLSTATE 'P0002' THEN NULL; END;
 BEGIN
  PERFORM set_config('fixture.disclosure','no',true);
  PERFORM fixture.review();
  RAISE EXCEPTION 'Undisclosed source allowed';
 EXCEPTION WHEN SQLSTATE '42501' THEN NULL; END;
 BEGIN
  PERFORM set_config('fixture.actor','outsider',true);
  PERFORM fixture.review();
  RAISE EXCEPTION 'Fictional outsider allowed';
 EXCEPTION WHEN SQLSTATE '42501' THEN NULL; END;
 PERFORM fixture.assert_review('corrective_evidence_qualified_for_governor_review',true);
 IF fixture.snapshot() IS DISTINCT FROM before_rows THEN RAISE EXCEPTION 'Fixture conservation failed'; END IF;
 RAISE NOTICE 'CORRECTIVE_FICTIONAL_MATRIX=PASS; REAL_GOTRUE_AUTHORITY=NOT_RUN; WORK_ADMISSION=NOT_IMPLEMENTED';
END
$tests$;
\ir 10_corrective_revalidation_fictional_pg17.sql
\ir 12_corrective_campaign_offer_fictional_pg17.sql
ROLLBACK;
SELECT CASE WHEN to_regnamespace('atlas') IS NULL AND to_regnamespace('fixture') IS NULL
 THEN 'FICTIONAL_SCHEMA_ROLLBACK=PASS' ELSE 'FICTIONAL_SCHEMA_ROLLBACK=FAIL' END;
