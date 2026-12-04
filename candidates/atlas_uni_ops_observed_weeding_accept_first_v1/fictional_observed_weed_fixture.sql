-- HELD UNI-OPS Option A: fictional weeding source only, NEVER production.
-- Tested after exact 18-source local clone application. This is first-party
-- observational source data for a clearly fictional area, NOT a simulated
-- signed root policy decision or worker acceptance.
SET uniops.disposable_signed = 'true';
DO $guard$
BEGIN
  IF current_database()<>'postgres'
   OR current_setting('uniops.disposable_signed',true) IS DISTINCT FROM 'true'
   OR (SELECT count(*) FROM auth.users WHERE id IN (
     'e5200000-0000-4000-8000-000000000001'::uuid,
     'e5200000-0000-4000-8000-000000000002'::uuid,
     'e5200000-0000-4000-8000-000000000003'::uuid,
     'e5200000-0000-4000-8000-000000000004'::uuid))<>4
   OR (SELECT count(*) FROM atlas.farms WHERE
      id='e5200000-0000-4000-8000-000000000b01'::uuid
      AND organization_id='e5200000-0000-4000-8000-000000000801'::uuid)<>1
   OR to_regclass('atlas.governed_prework_candidate_offers_v1') IS NULL
   OR to_regclass('atlas.historical_self_adoption_review_events_v1') IS NULL
   OR EXISTS (SELECT 1 FROM atlas.governed_prework_candidate_offers_v1)
  THEN RAISE EXCEPTION 'Refusing fixture outside known clean signed clone' USING ERRCODE='42501';
  END IF;
END; $guard$;

-- Reviewer Principal maps to existing independently authenticated worker,
-- as in the source-owned U1A fictional signed fixture. It does NOT record
-- approval, policy adoption or delegated Work acceptance.
INSERT INTO atlas.principals(id,user_id,person_id,stable_key,name,status)
SELECT 'e5200000-0000-4000-8000-000000000112'::uuid,
 'e5200000-0000-4000-8000-000000000002'::uuid,
 'e5200000-0000-4000-8000-000000000102'::uuid,
 'u2-test-connected-worker-principal','Fictional connected worker','active'
WHERE NOT EXISTS (SELECT 1 FROM atlas.principals
                  WHERE user_id='e5200000-0000-4000-8000-000000000002'::uuid);

-- A NEW fictional native Area, not the existing Bed 3 care example.
INSERT INTO reality.entities(id,stable_key,entity_kind,display_name,identity_state,metadata)
VALUES ('e5200000-0000-4000-8000-000000000d01',
'clone-test-observed-weed-bed-reality','growing_object',
'Fictional weeding area, not actual Elm ground','canonical',
'{"subjectDomain":"spatial","cloneFixture":true}'::jsonb);
INSERT INTO atlas.growing_objects(id,farm_id,stable_key,label,object_type,metadata)
VALUES ('e5200000-0000-4000-8000-000000000d01',
'e5200000-0000-4000-8000-000000000b01',
'clone-test-observed-weed-bed','Fictional weeding area','bed',
'{"cloneFixture":true}'::jsonb);

-- The synthetic native Ledger's farm-crop custody and current rhythm source
-- pre-exist the signed policy decision and recipient's own consent.
-- This fictional rule defines exactly one potential terminal Result: a genuinely
-- signed full weeding Actual, with observed clear condition. It is NOT evidence
-- that mowing already occurred, an approved Rulebook, a Work offer, or consent.
-- Owner/reviewer and worker must still independently sign the governed steps.
INSERT INTO atlas.farm_crop_ledger_custody_v1(
 id,farm_id,ledger_id,established_by_principal_id,adjudication)
VALUES ('e5200000-0000-4000-8000-000000000d02',
'e5200000-0000-4000-8000-000000000b01',
'e5200000-0000-4000-8000-000000000401',
'e5200000-0000-4000-8000-000000000111',
'{"cloneFixture":true,"evidence":"synthetic farm-crop ledger custody"}'::jsonb);
INSERT INTO atlas.rhythm_rules(
 id,organization_id,farm_id,rule_key,rhythm_key,version,label,status,
 validity_interval_seconds,qualifying_touches,metadata)
VALUES ('e5200000-0000-4000-8000-000000000d03',
'e5200000-0000-4000-8000-000000000801',
'e5200000-0000-4000-8000-000000000b01',
'clone-observed-weed-stewardship','weed_stewardship',1,'Fictional weeding stewardship','active',
604800,'[{"effect":"full","sourceKind":"object","sourceEvent":"weeded_reset"}]'::jsonb,'{"timezoneName":"UTC","cloneFixture":true}'::jsonb);
INSERT INTO atlas.rhythm_bindings(
 id,organization_id,farm_id,rhythm_rule_id,binding_key,
 inheritance_layer,subject_kind,subject_id)
VALUES ('e5200000-0000-4000-8000-000000000d04',
'e5200000-0000-4000-8000-000000000801',
'e5200000-0000-4000-8000-000000000b01',
'e5200000-0000-4000-8000-000000000d03',
'clone-observed-weed-bed','subject_override','growing_object',
'e5200000-0000-4000-8000-000000000d01');
INSERT INTO atlas.rhythm_state(
 id,organization_id,farm_id,rhythm_binding_id,rhythm_rule_id,rhythm_key,
 subject_kind,subject_id,state,effective_rule_version,visibility_scope,due_at)
VALUES ('e5200000-0000-4000-8000-000000000d05',
'e5200000-0000-4000-8000-000000000801',
'e5200000-0000-4000-8000-000000000b01',
'e5200000-0000-4000-8000-000000000d04',
'e5200000-0000-4000-8000-000000000d03','weed_stewardship','growing_object',
'e5200000-0000-4000-8000-000000000d01',
'due',1,'assigned_worker',now()-interval '1 day');
-- Existing card is deliberately heavy but is NOT a signed observation.
INSERT INTO atlas.weed_cards(farm_id,object_id,card_key,current_condition,target_condition,metadata)
VALUES ('e5200000-0000-4000-8000-000000000b01',
'e5200000-0000-4000-8000-000000000d01','clone-observed-weed-bed-card',
'heavy','clear','{"cloneFixture":true,"notCurrentNeedEvidence":true}'::jsonb);

DO $check$
BEGIN
 IF EXISTS(SELECT 1 FROM atlas.care_observation_events WHERE subject_id='e5200000-0000-4000-8000-000000000d01') THEN RAISE EXCEPTION 'Fixture must not assert prior signed physical evidence'; END IF;
 IF (SELECT count(*) FROM atlas.rhythm_state
     WHERE id='e5200000-0000-4000-8000-000000000d05'::uuid
       AND rhythm_key='weed_stewardship')<>1
 OR (SELECT r.qualifying_touches FROM atlas.rhythm_rules r
     WHERE r.id='e5200000-0000-4000-8000-000000000d03'::uuid)
     IS DISTINCT FROM '[{"effect":"full","sourceKind":"object","sourceEvent":"weeded_reset"}]'::jsonb
 OR (SELECT count(*) FROM atlas.governed_farm_rulebook_scope_versions_v1)<>0
 OR (SELECT count(*) FROM atlas.governed_prework_candidate_offers_v1)<>0
 OR (SELECT count(*) FROM atlas.work_items
     WHERE source_object_id='e5200000-0000-4000-8000-000000000d05'::uuid)<>0
 THEN RAISE EXCEPTION 'Test fixture illegally preapproved policy or Work' USING ERRCODE='23514';
 END IF;
END; $check$;
