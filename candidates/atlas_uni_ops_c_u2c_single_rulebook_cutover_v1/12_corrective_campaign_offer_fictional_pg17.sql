-- Fictional extension of 08/10 transaction. Exact U2A and U2E source
-- executed here, but native authority functions are still TEST DOUBLES.
-- No GoTrue, production schema/data, or original Work issuer exercised.
DO $fixture_only$
BEGIN
 IF current_database()<>'corrective_synthetic' OR current_user<>'postgres'
    OR to_regnamespace('fixture') IS NULL
    OR EXISTS(SELECT 1 FROM atlas.governed_prework_candidate_offers_v1)
 THEN RAISE EXCEPTION 'Fresh fictional offer substrate required'; END IF;
END
$fixture_only$;
CREATE TABLE atlas.organizations(id uuid PRIMARY KEY);
CREATE TABLE atlas.ledgers(id uuid PRIMARY KEY);
CREATE TABLE atlas.principals(id uuid PRIMARY KEY,person_id uuid,status text);
INSERT INTO atlas.organizations VALUES(fixture.id('org'));
INSERT INTO atlas.ledgers VALUES(fixture.id('ledger'));
INSERT INTO reality.entities VALUES(fixture.id('owner'),'canonical','person','{}'),
 (fixture.id('worker'),'canonical','person','{}'),
 (fixture.id('outsider'),'canonical','person','{}');
INSERT INTO atlas.principals VALUES(fixture.id('principal'),fixture.id('owner'),'active'),
 (fixture.id('worker-principal'),fixture.id('worker'),'active'),
 (fixture.id('outsider-principal'),fixture.id('outsider'),'active');
ALTER TABLE atlas.company_work_standing_assignment_scopes
 ADD COLUMN scope_state text NOT NULL DEFAULT 'active',
 ADD COLUMN coverage_mode text NOT NULL DEFAULT 'ledger_all_work',
 ADD COLUMN worker_membership_id uuid,
 ADD COLUMN proposed_by_person_id uuid,
 ADD COLUMN valid_until timestamptz;
UPDATE atlas.company_work_standing_assignment_scopes SET proposed_by_person_id=fixture.id('owner');
ALTER TABLE atlas.rhythm_rules ADD COLUMN metadata jsonb NOT NULL DEFAULT '{"timezoneName":"UTC"}',
 ADD COLUMN label text NOT NULL DEFAULT 'Fictional rule';
ALTER TABLE atlas.rhythm_state ADD COLUMN due_at timestamptz;
ALTER TABLE atlas.growing_objects ADD COLUMN label text NOT NULL DEFAULT 'Fictional subject';
CREATE TABLE atlas.organization_memberships(id uuid PRIMARY KEY,person_id uuid,active boolean);
CREATE TABLE atlas.work_allocations(work_item_id uuid,state text,allocation_role text,
 assignee_canonical_person_id uuid,assignee_membership_id uuid);
-- The prior fixture's helpers are replaced only inside this disposable DB.
-- Test doubles deliberately distinguish the fake root and fake worker.
CREATE OR REPLACE FUNCTION atlas.foundry_current_signed_principal_v1()
RETURNS uuid LANGUAGE sql STABLE AS $$
 SELECT CASE current_setting('fixture.actor',true)
 WHEN 'root' THEN fixture.id('principal')
 WHEN 'worker' THEN fixture.id('worker-principal')
 WHEN 'outsider' THEN fixture.id('outsider-principal') END
$$;
CREATE FUNCTION atlas.current_principal_id_v1() RETURNS uuid LANGUAGE sql STABLE AS $$
 SELECT atlas.foundry_current_signed_principal_v1()
$$;
CREATE FUNCTION atlas.current_person_id_v1() RETURNS uuid LANGUAGE sql STABLE AS $$
 SELECT CASE current_setting('fixture.actor',true)
 WHEN 'root' THEN fixture.id('owner') WHEN 'worker' THEN fixture.id('worker')
 WHEN 'outsider' THEN fixture.id('outsider') END
$$;
CREATE OR REPLACE FUNCTION atlas.has_current_subject_disclosure_v1(uuid,uuid,text,text,uuid,text)
RETURNS boolean LANGUAGE sql STABLE AS $$
 SELECT $1=fixture.id('ledger') AND $2 IN(fixture.id('owner'),fixture.id('worker'))
 AND $3='spatial' AND $4='growing_object' AND $5 IN(fixture.id('weed-subject'),fixture.id('mow-subject'))
 AND $6 IN('identity','condition') AND current_setting('fixture.disclosure',true)='yes'
 AND ($2<>fixture.id('worker') OR current_setting('fixture.worker_disclosure',true) IS DISTINCT FROM 'no')
$$;
CREATE FUNCTION atlas.person_has_native_ledger_connection_v1(uuid,uuid,uuid)
RETURNS boolean LANGUAGE sql STABLE AS $$
 SELECT $1=fixture.id('org') AND $2=fixture.id('ledger')
 AND $3 IN(fixture.id('owner'),fixture.id('worker'))
$$;
CREATE FUNCTION atlas.principal_has_ledger_authority_v1(uuid,uuid)
RETURNS boolean LANGUAGE sql STABLE AS $$
 SELECT $1=fixture.id('principal') AND $2=fixture.id('ledger')
 AND current_setting('fixture.root_authority',true) IS DISTINCT FROM 'revoked'
$$;
CREATE FUNCTION atlas.block_governed_rulebook_evidence_mutation_v1()
RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN RAISE EXCEPTION 'Fictional immutable source' USING ERRCODE='42501'; END $$;

-- Replace only the empty synthetic offer table with the EXACT earlier
-- U2A offer definition, response, inbox, indexes, RLS, and API grants.
DROP TABLE atlas.governed_prework_candidate_offers_v1;
\ir ../atlas_uni_ops_c_u2_prework_candidate_offer_v1/candidate.sql
\ir ../atlas_uni_ops_c_u2_prework_candidate_offer_v1/finalize_accepted_source_bridge_held.sql
-- Restore original trigger from pinned 01 (function already installed).
CREATE TRIGGER governed_prework_canonical_rulebook_gate_v1
 BEFORE INSERT OR UPDATE OF offer_state,source_rule_id,
   subject_id,rule_version_id,property_rule_version_id
 ON atlas.governed_prework_candidate_offers_v1
 FOR EACH ROW EXECUTE FUNCTION atlas.require_single_rulebook_on_prework_transition_v1();

-- Exact held U2E sources checked out separately at immutable commit.
\ir ../../.fictional-u2e-source/candidates/atlas_uni_ops_c_u2e_seasonal_scheduler_mandate_v1/01_pending_campaign_root_source_held.sql
\ir ../../.fictional-u2e-source/candidates/atlas_uni_ops_c_u2e_seasonal_scheduler_mandate_v1/02_close_ungoverned_offer_and_finalizer_held.sql
\ir 11_corrective_campaign_offer_held.sql
CREATE FUNCTION fixture.day() RETURNS date LANGUAGE sql STABLE AS $$
 SELECT (now() AT TIME ZONE 'UTC')::date
$$;
CREATE FUNCTION fixture.campaign(rule_key text, action_key text) RETURNS uuid
LANGUAGE sql VOLATILE AS $$
 SELECT (atlas.approve_pending_seasonal_scheduler_campaign_self_api_v1(
  fixture.id('org'),fixture.id('ledger'),fixture.id('farm'),fixture.id(rule_key),
  fixture.id('scope'),fixture.day(),fixture.day()+2,ARRAY[1,2,3,4,5,6,7]::smallint[],
  'UTC','Fictional bounded source decision',fixture.id(action_key))->>'campaignId')::uuid
$$;
CREATE FUNCTION fixture.corrective_offer(campaign uuid,
 required boolean DEFAULT true,observation uuid DEFAULT fixture.id('observation'),
 action_id uuid DEFAULT fixture.id('causal-action'),
 causal_reason text DEFAULT 'Remove observed weeds before the existing downstream operation')
RETURNS jsonb LANGUAGE sql VOLATILE AS $$
 SELECT atlas.offer_one_corrective_candidate_for_seasonal_campaign_held_v1(
  campaign,fixture.day(),causal_reason,action_id,required,fixture.id('weed-state'),
  fixture.id('requirement'),fixture.id('downstream'),fixture.id('weed-policy'),
  fixture.id('weed-policy'),observation)
$$;
DO $offer_matrix$
DECLARE campaign uuid; mowing uuid; offer uuid; j jsonb; before_rows jsonb; after_rows jsonb;
  f regprocedure;
BEGIN
 -- No new direct API transport, including from service_role.
 FOREACH f IN ARRAY ARRAY[
 'atlas.offer_one_corrective_candidate_for_seasonal_campaign_held_v1(uuid,date,text,uuid,boolean,uuid,uuid,uuid,uuid,uuid,uuid)'::regprocedure,
 'atlas.offer_corrective_candidate_source_held_v1(uuid,date,text,uuid,jsonb)'::regprocedure,
 'atlas.offer_one_candidate_for_seasonal_campaign_internal_held_v1(uuid,date,text,uuid,jsonb)'::regprocedure,
 'atlas.corrective_offer_basis_current_held_v1(atlas.governed_prework_candidate_offers_v1,boolean)'::regprocedure,
 'public.offer_next_governed_prework_candidate_self_api_v1(uuid,uuid,uuid,uuid,uuid,date,date,smallint[],text,text,uuid)'::regprocedure,
 'public.finalize_accepted_governed_prework_self_api_v1(uuid)'::regprocedure
 ] LOOP
  IF has_function_privilege('anon',f,'EXECUTE')
   OR has_function_privilege('authenticated',f,'EXECUTE')
   OR has_function_privilege('service_role',f,'EXECUTE')
  THEN RAISE EXCEPTION 'Private or retired route gained execute: %',f; END IF;
 END LOOP;
 -- Original standing campaign, exact U2A offer and worker response preserved.
 -- Roll back this independent branch to avoid a second pending offer.
 BEGIN
  mowing:=fixture.campaign('mow-rule','mow-campaign');
  j:=atlas.offer_one_candidate_for_seasonal_campaign_self_api_v1(
     mowing,fixture.day(),'Fictional standing mowing visit',fixture.id('mow-offer'));
  IF j->>'state' IS DISTINCT FROM 'offered' THEN RAISE EXCEPTION 'Standing offer regression: %',j; END IF;
  offer:=(j->>'offerId')::uuid;
  PERFORM set_config('fixture.actor','worker',true);
  j:=atlas.respond_governed_prework_candidate_self_api_v1(offer,'accepted',fixture.id('mow-accept'));
  IF j->>'state' IS DISTINCT FROM 'accepted' OR j->>'originalWorkCreated' IS DISTINCT FROM 'false'
  THEN RAISE EXCEPTION 'Standing response regression'; END IF;
  RAISE EXCEPTION USING ERRCODE='P0002';
 EXCEPTION WHEN SQLSTATE 'P0002' THEN NULL; END;
 campaign:=fixture.campaign('weed-rule','weed-campaign');
 before_rows:=fixture.snapshot();
 -- Shared physical Subject alone cannot authorize a corrective offer.
 BEGIN
  PERFORM fixture.corrective_offer(campaign,false);
  RAISE EXCEPTION 'Missing explicit causal decision admitted';
 EXCEPTION WHEN SQLSTATE '42501' THEN NULL; END;
 BEGIN
  PERFORM fixture.corrective_offer(campaign,true,fixture.id('wrong-observation'));
  RAISE EXCEPTION 'Wrong observation admitted';
 EXCEPTION WHEN SQLSTATE '42501' THEN NULL; END;
 BEGIN
  PERFORM set_config('fixture.actor','outsider',true);
  PERFORM fixture.corrective_offer(campaign);
  RAISE EXCEPTION 'Outsider offered corrective work';
 EXCEPTION WHEN SQLSTATE '42501' THEN NULL; END;
 BEGIN
  PERFORM set_config('fixture.worker_disclosure','no',true);
  PERFORM fixture.corrective_offer(campaign);
  RAISE EXCEPTION 'Undisclosed recipient received offer';
 EXCEPTION WHEN SQLSTATE '42501' THEN NULL; END;
 BEGIN
  INSERT INTO atlas.work_items SELECT fixture.id('cap-'||n),fixture.id('org'),'open','fictional',NULL
    FROM generate_series(1,3) n;
  INSERT INTO atlas.work_allocations SELECT fixture.id('cap-'||n),'active','responsible',fixture.id('worker'),NULL
    FROM generate_series(1,3) n;
  PERFORM fixture.corrective_offer(campaign);
  RAISE EXCEPTION 'Existing capacity ceiling bypassed';
 EXCEPTION WHEN SQLSTATE '42501' THEN NULL; END;
 -- Calling the private source adapter without the shared campaign wrapper
 -- cannot leave an unlinked offer in a committed transaction.
 BEGIN
  PERFORM atlas.offer_corrective_candidate_source_held_v1(campaign,fixture.day(),
    'Fictional unlinked source attempt',fixture.id('unlinked-action'),
    jsonb_build_object('requiredBeforeDownstream',true,'rhythmStateId',fixture.id('weed-state'),
    'requirementId',fixture.id('requirement'),'downstreamWorkItemId',fixture.id('downstream'),
    'propertyRuleVersionId',fixture.id('weed-policy'),'effectiveRuleVersionId',fixture.id('weed-policy'),
    'observationId',fixture.id('observation')));
  SET CONSTRAINTS ALL IMMEDIATE;
  RAISE EXCEPTION 'Unlinked corrective offer survived deferred guard';
 EXCEPTION WHEN SQLSTATE '42501' THEN NULL; END;
 IF fixture.snapshot() IS DISTINCT FROM before_rows THEN RAISE EXCEPTION 'Failed offer changed rows'; END IF;
 j:=fixture.corrective_offer(campaign);
 IF j->>'state' IS DISTINCT FROM 'offered' OR j->>'originalWorkCreated' IS DISTINCT FROM 'false'
    OR j->>'schedulerAuthorized' IS DISTINCT FROM 'false'
 THEN RAISE EXCEPTION 'Corrective campaign offer not established: %',j; END IF;
 offer:=(j->>'offerId')::uuid;
 SET CONSTRAINTS ALL IMMEDIATE;
 IF (SELECT count(*) FROM atlas.governed_prework_candidate_offers_v1)<>1
    OR (SELECT count(*) FROM atlas.governed_seasonal_scheduler_campaign_offers_v1)<>1
    OR NOT atlas.governed_prework_offer_still_admissible_v1(offer)
 THEN RAISE EXCEPTION 'One-offer exact linkage failed'; END IF;
 j:=fixture.corrective_offer(campaign);
 IF j->>'offerId' IS DISTINCT FROM offer::text OR j->>'replayed' IS DISTINCT FROM 'true'
 THEN RAISE EXCEPTION 'Exact causal replay not stable'; END IF;
 BEGIN
  PERFORM fixture.corrective_offer(campaign,true,fixture.id('observation'),fixture.id('causal-action'),'Different causal explanation not approved');
  RAISE EXCEPTION 'Changed cause replay admitted';
 EXCEPTION WHEN SQLSTATE '42501' THEN NULL; END;
 BEGIN
  PERFORM fixture.corrective_offer(campaign,true,fixture.id('observation'),fixture.id('second-action'));
  RAISE EXCEPTION 'Second offer within same campaign admitted';
 EXCEPTION WHEN SQLSTATE '23514' THEN NULL; END;
 BEGIN
  PERFORM atlas.offer_one_candidate_for_seasonal_campaign_self_api_v1(campaign,fixture.day(),
    'Fictional standing path replay',fixture.id('causal-action'));
  RAISE EXCEPTION 'Standing route borrowed corrective source';
 EXCEPTION WHEN SQLSTATE '42501' THEN NULL; END;
 BEGIN
  UPDATE atlas.governed_prework_candidate_offers_v1 SET source_basis=source_basis||'{"causalReason":"changed"}' WHERE id=offer;
  RAISE EXCEPTION 'Frozen causal decision mutable';
 EXCEPTION WHEN SQLSTATE '42501' THEN NULL; END;
 BEGIN
  PERFORM set_config('fixture.actor','outsider',true);
  PERFORM atlas.respond_governed_prework_candidate_self_api_v1(offer,'accepted',fixture.id('wrong-accept'));
  RAISE EXCEPTION 'Wrong recipient accepted';
 EXCEPTION WHEN SQLSTATE '42501' THEN NULL; END;
 -- Revocation of the real campaign row must make acceptance impossible.
 BEGIN
  PERFORM atlas.revoke_pending_seasonal_scheduler_campaign_self_api_v1(campaign,'Fictional prospective revocation',fixture.id('revoke-action'));
  PERFORM set_config('fixture.actor','worker',true);
  PERFORM atlas.respond_governed_prework_candidate_self_api_v1(offer,'accepted',fixture.id('revoked-accept'));
  RAISE EXCEPTION 'Revoked campaign accepted';
 EXCEPTION WHEN SQLSTATE '42501' THEN NULL; END;
 BEGIN
  PERFORM set_config('fixture.root_authority','revoked',true);
  PERFORM set_config('fixture.actor','worker',true);
  PERFORM atlas.respond_governed_prework_candidate_self_api_v1(offer,'accepted',fixture.id('root-revoked-accept'));
  RAISE EXCEPTION 'Revoked root accepted';
 EXCEPTION WHEN SQLSTATE '42501' THEN NULL; END;
 BEGIN
  UPDATE atlas.care_observation_events SET observed_at=now()-interval '2 hours';
  UPDATE atlas.care_current_state SET last_observed_at=now()-interval '2 hours';
  PERFORM set_config('fixture.actor','worker',true);
  PERFORM atlas.respond_governed_prework_candidate_self_api_v1(offer,'accepted',fixture.id('stale-accept'));
  RAISE EXCEPTION 'Stale observation accepted';
 EXCEPTION WHEN SQLSTATE '42501' THEN NULL; END;
 -- Decline remains available even when evidence is stale.
 BEGIN
  UPDATE atlas.care_observation_events SET observed_at=now()-interval '2 hours';
  UPDATE atlas.care_current_state SET last_observed_at=now()-interval '2 hours';
  PERFORM set_config('fixture.actor','worker',true);
  j:=atlas.respond_governed_prework_candidate_self_api_v1(offer,'declined',fixture.id('decline'));
  IF j->>'state' IS DISTINCT FROM 'declined' THEN RAISE EXCEPTION 'Stale-source decline refused'; END IF;
  RAISE EXCEPTION USING ERRCODE='P0002';
 EXCEPTION WHEN SQLSTATE 'P0002' THEN NULL; END;
 PERFORM set_config('fixture.actor','worker',true);
 j:=atlas.read_governed_prework_candidate_inbox_self_api_v1();
 IF jsonb_array_length(j->'items')<>1 OR j->'items'->0->>'offerId' IS DISTINCT FROM offer::text
 THEN RAISE EXCEPTION 'Existing recipient inbox did not show exact offer'; END IF;
 j:=atlas.respond_governed_prework_candidate_self_api_v1(offer,'accepted',fixture.id('accept-action'));
 IF j->>'state' IS DISTINCT FROM 'accepted' OR j->>'originalWorkCreated' IS DISTINCT FROM 'false'
    OR j->>'responsibilityCreated' IS DISTINCT FROM 'false'
 THEN RAISE EXCEPTION 'Independent recipient response failed'; END IF;
 j:=atlas.respond_governed_prework_candidate_self_api_v1(offer,'accepted',fixture.id('accept-action'));
 IF j->>'replayed' IS DISTINCT FROM 'true' THEN RAISE EXCEPTION 'Worker response replay failed'; END IF;
 PERFORM set_config('fixture.actor','root',true);
 BEGIN
  PERFORM atlas.require_accepted_prework_standing_original_v1(fixture.id('org'),fixture.id('ledger'),
    fixture.id('weed-state'),fixture.id('scope'),'Remove observed weeds before the existing downstream operation',
    fixture.day(),fixture.day()+2,ARRAY[1,2,3,4,5,6,7]::smallint[],offer);
  RAISE EXCEPTION 'Old original issuer admitted corrective consent';
 EXCEPTION WHEN SQLSTATE '42501' THEN NULL; END;
 BEGIN
  UPDATE atlas.governed_prework_candidate_offers_v1
   SET offer_state='fulfilled',original_work_item_id=fixture.id('downstream') WHERE id=offer;
  RAISE EXCEPTION 'Corrective offer could be fulfilled without issuer';
 EXCEPTION WHEN SQLSTATE '42501' THEN NULL; END;
 after_rows:=fixture.snapshot();
 IF (after_rows-ARRAY['governed_prework_candidate_offers_v1','governed_seasonal_scheduler_campaign_offers_v1'])
 IS DISTINCT FROM (before_rows-ARRAY['governed_prework_candidate_offers_v1','governed_seasonal_scheduler_campaign_offers_v1'])
 THEN RAISE EXCEPTION 'Offer and response modified other fixture data'; END IF;
 RAISE NOTICE 'CORRECTIVE_CAMPAIGN_OFFER_AND_RESPONSE_FICTIONAL=PASS; WORK_ORIGINAL_ISSUANCE_DENIED; REAL_SIGNED_AUTHORITY=NOT_RUN';
END
$offer_matrix$;
