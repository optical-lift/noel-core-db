-- HELD ONLY, never a migration. Corrective campaign offer, NOT original issuance.
-- Ordered AFTER exact 01/02 U2C, 06/09 corrective evidence and
-- U2E 01 campaign source (blob a558a8bd09e9e470ec82619193e3162b6818f0f7) and U2E 02 transport cutover.
-- Preserve owner 1C/2C/3C: one independently approved campaign, one offer,
-- <=120 inclusive days, separate future carrier, no successor.
-- All new operations are private; no new API-role EXECUTE, no new store.
-- A causal decision is explicitly made by the signed governor, not
-- inferred from sharing a Subject, a due date or a legacy dependency.
-- It references current physical evidence and exact downstream Work/Need.
-- The current compatibility root authority is reused, NOT migrated to a
-- new native root by this source. Final Work issuance remains denied.

CREATE FUNCTION atlas.corrective_offer_basis_current_held_v1(
 p_offer atlas.governed_prework_candidate_offers_v1,p_require_link boolean
) RETURNS boolean LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO ''
AS $basis$
DECLARE v atlas.governed_seasonal_scheduler_campaigns_v1%ROWTYPE;
 b jsonb:=p_offer.source_basis;
 c jsonb:=p_offer.source_basis->'correctiveReadiness';
BEGIN
 IF b->>'sourceKind' IS DISTINCT FROM 'native_corrective_readiness'
    OR b->>'contractVersion' IS DISTINCT FROM 'governed_prework_candidate_offer_v1'
    OR pg_catalog.jsonb_typeof(c) IS DISTINCT FROM 'object'
    OR c->'requiredBeforeDownstream' IS DISTINCT FROM 'true'::jsonb
    OR EXISTS(SELECT 1 FROM pg_catalog.jsonb_object_keys(c) k(key)
      WHERE k.key NOT IN ('requiredBeforeDownstream','rhythmStateId','requirementId',
        'downstreamWorkItemId','propertyRuleVersionId','effectiveRuleVersionId','observationId'))
    OR c->>'rhythmStateId' IS DISTINCT FROM p_offer.source_candidate_id::text
    OR c->>'propertyRuleVersionId' IS DISTINCT FROM p_offer.property_rule_version_id::text
    OR c->>'effectiveRuleVersionId' IS DISTINCT FROM p_offer.rule_version_id::text
    OR b->>'rootPersonId' IS DISTINCT FROM p_offer.offered_by_person_id::text
    OR b->>'decisionActionId' IS DISTINCT FROM p_offer.offered_action_id::text
    OR b->>'causalReason' IS DISTINCT FROM p_offer.reason
    OR pg_catalog.length(btrim(coalesce(p_offer.reason,''))) NOT BETWEEN 12 AND 1500
    OR p_offer.original_work_item_id IS NOT NULL
 THEN RETURN false; END IF;
 SELECT * INTO v FROM atlas.governed_seasonal_scheduler_campaigns_v1
 WHERE id=(b->>'campaignId')::uuid;
 IF v.id IS NULL OR v.organization_id IS DISTINCT FROM p_offer.organization_id
    OR v.ledger_id IS DISTINCT FROM p_offer.ledger_id
    OR v.farm_id IS DISTINCT FROM p_offer.farm_id
    OR v.source_rule_id IS DISTINCT FROM p_offer.source_rule_id
    OR v.accepted_standing_scope_id IS DISTINCT FROM p_offer.accepted_standing_scope_id
    OR v.target_person_id IS DISTINCT FROM p_offer.target_person_id
    OR v.approving_root_person_id IS DISTINCT FROM p_offer.offered_by_person_id
    OR v.approving_root_principal_id::text IS DISTINCT FROM b->>'rootPrincipalId'
    OR v.season_end IS DISTINCT FROM p_offer.campaign_end_date
    OR v.approved_iso_weekdays IS DISTINCT FROM p_offer.approved_iso_weekdays
    OR v.timezone_name IS DISTINCT FROM p_offer.timezone_name
    OR p_offer.first_service_day NOT BETWEEN v.season_start AND v.season_end
    OR NOT coalesce(extract(isodow FROM p_offer.first_service_day)::smallint=ANY(v.approved_iso_weekdays),false)
    OR p_offer.first_service_day<(pg_catalog.now() AT TIME ZONE v.timezone_name)::date
    OR p_offer.first_service_day>(pg_catalog.now() AT TIME ZONE v.timezone_name)::date+14
    OR NOT coalesce(atlas.seasonal_scheduler_campaign_current_v1(v.id),false)
    OR NOT coalesce(atlas.principal_has_ledger_authority_v1(v.approving_root_principal_id,v.ledger_id),false)
    OR NOT EXISTS(SELECT 1 FROM atlas.principals a
         WHERE a.id=v.approving_root_principal_id AND a.person_id=v.approving_root_person_id AND a.status='active')
    OR NOT coalesce(atlas.person_has_native_ledger_connection_v1(
      v.organization_id,v.ledger_id,v.approving_root_person_id),false)
    OR NOT EXISTS (SELECT 1 FROM atlas.rhythm_state s
         WHERE s.id=p_offer.source_candidate_id AND s.organization_id=v.organization_id
           AND s.farm_id=v.farm_id AND s.rhythm_rule_id=v.source_rule_id
           AND s.subject_id=p_offer.subject_id AND s.rhythm_key='weed_stewardship')
 THEN RETURN false; END IF;
 IF p_require_link IS DISTINCT FROM false AND NOT EXISTS(
   SELECT 1 FROM atlas.governed_seasonal_scheduler_campaign_offers_v1 l
    WHERE l.campaign_id=v.id AND l.offer_id=p_offer.id
      AND l.offered_action_id=p_offer.offered_action_id)
 THEN RETURN false; END IF;
 IF NOT coalesce(atlas.has_current_subject_disclosure_v1(
      v.ledger_id,v.approving_root_person_id,'spatial','growing_object',p_offer.subject_id,'identity'),false)
    OR NOT coalesce(atlas.has_current_subject_disclosure_v1(
      v.ledger_id,v.approving_root_person_id,'spatial','growing_object',p_offer.subject_id,'condition'),false)
    OR NOT coalesce(atlas.has_current_subject_disclosure_v1(
      v.ledger_id,v.target_person_id,'spatial','growing_object',p_offer.subject_id,'identity'),false)
    OR NOT coalesce(atlas.has_current_subject_disclosure_v1(
      v.ledger_id,v.target_person_id,'spatial','growing_object',p_offer.subject_id,'condition'),false)
 THEN RETURN false; END IF;
 RETURN coalesce(atlas.corrective_prework_evidence_matches_held_v1(
   v.organization_id,v.ledger_id,v.farm_id,p_offer.source_candidate_id,
   (c->>'requirementId')::uuid,(c->>'downstreamWorkItemId')::uuid,
   p_offer.property_rule_version_id,p_offer.rule_version_id,(c->>'observationId')::uuid),false);
EXCEPTION WHEN invalid_text_representation OR invalid_parameter_value THEN
 RETURN false;
END;
$basis$;
REVOKE ALL ON FUNCTION atlas.corrective_offer_basis_current_held_v1(
 atlas.governed_prework_candidate_offers_v1,boolean) FROM PUBLIC,anon,authenticated,service_role;

-- Use the existing gate, preserving common current scope, source day,
-- capacity and standing mowing behavior. Corrective evidence has its own
-- typed predicate; ordinary worker inbox/response still use this SAME gate.
CREATE OR REPLACE FUNCTION atlas.governed_prework_offer_still_admissible_v1(
 p_offer_id uuid
) RETURNS boolean
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO ''
AS $verify$
DECLARE
 v atlas.governed_prework_candidate_offers_v1%ROWTYPE;
 v_current_version uuid;
 v_property_status text;
 v_current_property_version uuid;
 v_open_count integer;
BEGIN
 SELECT * INTO v FROM atlas.governed_prework_candidate_offers_v1
 WHERE id=p_offer_id;
 IF v.id IS NULL OR v.offer_state NOT IN ('offered','accepted')
    OR (pg_catalog.now() AT TIME ZONE v.timezone_name)::date>v.first_service_day
    OR (pg_catalog.now() AT TIME ZONE v.timezone_name)::date>v.campaign_end_date
    OR NOT EXISTS(
      SELECT 1 FROM atlas.farms f
      JOIN atlas.farm_crop_ledger_custody_v1 c
        ON c.farm_id=f.id AND c.ledger_id=v.ledger_id
       AND c.custody_state='active' AND c.ended_at IS NULL
      WHERE f.id=v.farm_id AND f.organization_id=v.organization_id
        AND f.status='active')
    OR NOT EXISTS(SELECT 1 FROM atlas.ledger_organization_participations lop
      WHERE lop.organization_id=v.organization_id AND lop.ledger_id=v.ledger_id
        AND lop.status='active' AND lop.ended_at IS NULL
        AND lop.participation_kind='governing' AND lop.is_compatibility_primary=true)
    OR NOT atlas.person_has_native_ledger_connection_v1(
      v.organization_id,v.ledger_id,v.target_person_id)
 THEN RETURN false; END IF;

 IF NOT EXISTS (
   SELECT 1 FROM atlas.company_work_standing_assignment_scopes ss
   WHERE ss.id=v.accepted_standing_scope_id
     AND ss.organization_id=v.organization_id AND ss.ledger_id=v.ledger_id
     AND ss.worker_person_id=v.target_person_id
     AND ss.scope_state='active' AND ss.coverage_mode='ledger_all_work'
     AND ss.worker_membership_id IS NULL
     AND ss.proposed_by_person_id=v.offered_by_person_id
     AND ss.accepted_by_person_id=v.target_person_id
     AND ss.accepted_at IS NOT NULL
     AND (ss.valid_until IS NULL OR ss.valid_until>pg_catalog.now())
 ) THEN RETURN false; END IF;

 IF (v.source_basis->>'sourceKind'='native_corrective_readiness'
     OR v.source_basis ? 'correctiveReadiness') THEN
   IF NOT atlas.corrective_offer_basis_current_held_v1(v,true) THEN RETURN false; END IF;
 ELSE
 IF NOT EXISTS (
   SELECT 1 FROM atlas.rhythm_state s
   JOIN atlas.rhythm_bindings b ON b.id=s.rhythm_binding_id
     AND b.farm_id=s.farm_id AND b.organization_id=s.organization_id
     AND b.rhythm_rule_id=s.rhythm_rule_id AND b.active
   JOIN atlas.rhythm_rules r ON r.id=s.rhythm_rule_id
     AND r.status='active' AND r.validity_interval_seconds>0
   JOIN atlas.growing_objects g ON g.id=s.subject_id AND g.farm_id=s.farm_id
   JOIN reality.entities e ON e.id=g.id AND e.identity_state='canonical'
     AND e.entity_kind='growing_object'
     AND e.metadata->>'subjectDomain'='spatial'
   WHERE s.id=v.source_candidate_id
     AND s.farm_id=v.farm_id AND s.organization_id=v.organization_id
     AND s.rhythm_rule_id=v.source_rule_id
     AND s.subject_id=v.subject_id AND s.state<>'paused'
     AND s.rhythm_key='mowing'
     AND EXISTS(SELECT 1 FROM atlas.mowing_area_state m
        WHERE m.object_id=s.subject_id AND m.farm_id=s.farm_id
          AND m.organization_id=v.organization_id AND m.status<>'closed')
 ) OR NOT coalesce(atlas.has_current_subject_disclosure_v1(
      v.ledger_id,v.target_person_id,
      'spatial','growing_object',v.subject_id,'identity'),false)
    OR NOT coalesce(atlas.has_current_subject_disclosure_v1(
      v.ledger_id,v.target_person_id,
      'spatial','growing_object',v.subject_id,'condition'),false)
 THEN RETURN false; END IF;

 -- Preserve all source families' duplicate Work boundary. The legacy farm
 -- store remains a collision source, never an alternative original writer.
 IF EXISTS(SELECT 1 FROM atlas.work_items w
    WHERE w.organization_id=v.organization_id
      AND w.source_object_type='rhythm_state'
      AND w.source_object_id=v.source_candidate_id AND w.work_state='open')
    OR EXISTS(SELECT 1 FROM atlas.tasks t
      LEFT JOIN atlas.planned_work_occurrences p
       ON p.id=t.planned_occurrence_id
      WHERE t.farm_id=v.farm_id AND t.status IN ('open','blocked')
       AND (t.metadata->>'rhythm_state_id'=v.source_candidate_id::text
        OR (p.source_kind='rhythm_state'
           AND p.source_id=v.source_candidate_id)))
 THEN RETURN false; END IF;

 SELECT r.id,r.rule_status INTO v_current_property_version,v_property_status
 FROM atlas.governed_farm_rulebook_scope_versions_v1 r
 WHERE r.organization_id=v.organization_id AND r.ledger_id=v.ledger_id
   AND r.farm_id=v.farm_id AND r.source_rule_id=v.source_rule_id
   AND r.scope_key='property' ORDER BY r.rule_version DESC LIMIT 1;
 IF v_property_status IS DISTINCT FROM 'active'
   OR v_current_property_version IS DISTINCT FROM v.property_rule_version_id
 THEN RETURN false; END IF;

 SELECT r.id INTO v_current_version
 FROM atlas.governed_farm_rulebook_scope_versions_v1 r
 JOIN atlas.growing_objects g ON g.id=v.subject_id
 WHERE r.organization_id=v.organization_id AND r.ledger_id=v.ledger_id
  AND r.farm_id=v.farm_id AND r.source_rule_id=v.source_rule_id
  AND r.scope_key IN ('property','class:'||g.object_type,
                      'subject:'||g.id::text)
  AND NOT EXISTS(SELECT 1 FROM atlas.governed_farm_rulebook_scope_versions_v1 later
    WHERE later.organization_id=r.organization_id AND later.ledger_id=r.ledger_id
     AND later.farm_id=r.farm_id AND later.source_rule_id=r.source_rule_id
     AND later.scope_key=r.scope_key AND later.rule_version>r.rule_version)
 ORDER BY CASE r.scope_kind WHEN 'subject' THEN 1
     WHEN 'class' THEN 2 ELSE 3 END LIMIT 1;
 IF v_current_version IS DISTINCT FROM v.rule_version_id THEN RETURN false; END IF;

 -- The chosen policy has only standing eligibility and NO unresolved
 -- seasonal conditions. An observed-corrective policy must enter its
 -- genuine typed physical-condition adapter, not this basic first offer.
 IF NOT EXISTS(SELECT 1 FROM atlas.governed_farm_rulebook_scope_versions_v1 r
    WHERE r.id=v.rule_version_id AND r.rule_status='active'
     AND r.policy->>'eligibilityMode'='standing_stewardship'
     AND pg_catalog.jsonb_array_length(
      coalesce(r.policy->'seasonKeys','[]'::jsonb))=0)
 THEN RETURN false; END IF;

 END IF;
 -- Anna's chosen 3-open-original ceiling is an explicit per-offer cap,
 -- applied conservatively across every active institution allocation.
 SELECT count(DISTINCT w.id) INTO v_open_count
 FROM atlas.work_allocations a JOIN atlas.work_items w ON w.id=a.work_item_id
 WHERE w.work_state='open' AND a.state='active'
   AND a.allocation_role='responsible'
   AND (a.assignee_canonical_person_id=v.target_person_id
      OR EXISTS(SELECT 1 FROM atlas.organization_memberships m
       WHERE m.id=a.assignee_membership_id
         AND m.person_id=v.target_person_id AND m.active));
 RETURN v_open_count<3;
END;
$verify$;
REVOKE ALL ON FUNCTION atlas.governed_prework_offer_still_admissible_v1(uuid)
 FROM PUBLIC,anon,authenticated,service_role;

-- Freeze the causal decision and exact source identities. A decline does not
-- require current physical evidence. No fulfillment or identity editing.
CREATE FUNCTION atlas.freeze_corrective_offer_basis_held_v1()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $freeze$
DECLARE old_corrective boolean; new_corrective boolean;
BEGIN
 old_corrective:=coalesce(OLD.source_basis->>'sourceKind'='native_corrective_readiness',false)
   OR OLD.source_basis ? 'correctiveReadiness';
 new_corrective:=coalesce(NEW.source_basis->>'sourceKind'='native_corrective_readiness',false)
   OR NEW.source_basis ? 'correctiveReadiness';
 IF NOT old_corrective AND NOT new_corrective THEN RETURN NEW; END IF;
 IF NOT old_corrective OR NOT new_corrective
    OR (pg_catalog.to_jsonb(OLD)-ARRAY['offer_state','response_action_id','responding_principal_id','responded_at'])
        IS DISTINCT FROM
       (pg_catalog.to_jsonb(NEW)-ARRAY['offer_state','response_action_id','responding_principal_id','responded_at'])
    OR OLD.offer_state IS DISTINCT FROM 'offered'
    OR NEW.offer_state NOT IN ('accepted','declined')
    OR NEW.response_action_id IS NULL OR NEW.responded_at IS NULL
    OR atlas.foundry_current_signed_principal_v1() IS NULL
    OR atlas.foundry_current_signed_principal_v1() IS DISTINCT FROM NEW.responding_principal_id
    OR atlas.current_principal_id_v1() IS DISTINCT FROM NEW.responding_principal_id
    OR atlas.current_person_id_v1() IS DISTINCT FROM OLD.target_person_id
 THEN RAISE EXCEPTION 'Corrective offer source/response is immutable' USING ERRCODE='42501'; END IF;
 PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(
   'u2e:one-offer:'||(OLD.source_basis->>'campaignId'),0));
 RETURN NEW;
END;
$freeze$;
REVOKE ALL ON FUNCTION atlas.freeze_corrective_offer_basis_held_v1()
 FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER governed_corrective_offer_basis_frozen_held_v1
 BEFORE UPDATE ON atlas.governed_prework_candidate_offers_v1
 FOR EACH ROW EXECUTE FUNCTION atlas.freeze_corrective_offer_basis_held_v1();

CREATE OR REPLACE FUNCTION atlas.require_single_rulebook_on_prework_transition_v1()
RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $single$
DECLARE v_truth jsonb; v_root record; v_basis jsonb;
BEGIN
 IF NEW.source_basis->>'sourceKind'='native_corrective_readiness'
    OR NEW.source_basis ? 'correctiveReadiness' THEN
   v_basis:=NEW.source_basis;
   IF NEW.offer_state='fulfilled' THEN
     RAISE EXCEPTION 'Corrective original issuer is not yet admitted' USING ERRCODE='42501';
   END IF;
   IF TG_OP='INSERT' THEN
     IF NEW.offer_state IS DISTINCT FROM 'offered' THEN
       RAISE EXCEPTION 'Corrective evidence may create an offer only' USING ERRCODE='42501';
     END IF;
     SELECT * INTO v_root FROM atlas.require_governed_farm_rulebook_root_v1(
       NEW.organization_id,NEW.ledger_id,NEW.farm_id,NEW.source_rule_id);
     IF v_root.actor_person_id IS DISTINCT FROM NEW.offered_by_person_id
        OR v_root.actor_principal_id::text IS DISTINCT FROM v_basis->>'rootPrincipalId'
        OR NOT atlas.corrective_offer_basis_current_held_v1(NEW,false)
     THEN RAISE EXCEPTION 'Exact signed causal decision and current source required'
       USING ERRCODE='42501'; END IF;
   ELSIF NEW.offer_state='accepted' THEN
     IF OLD.offer_state IS DISTINCT FROM 'offered'
        OR atlas.foundry_current_signed_principal_v1() IS NULL
        OR atlas.foundry_current_signed_principal_v1() IS DISTINCT FROM NEW.responding_principal_id
        OR atlas.current_principal_id_v1() IS DISTINCT FROM NEW.responding_principal_id
        OR atlas.current_person_id_v1() IS DISTINCT FROM NEW.target_person_id
        OR NOT atlas.corrective_offer_basis_current_held_v1(NEW,true)
     THEN RAISE EXCEPTION 'Independent current recipient and source required'
       USING ERRCODE='42501'; END IF;
   END IF;
   RETURN NEW;
 END IF;
 IF NEW.offer_state IN ('offered','accepted','fulfilled') THEN
   PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(
     'uni-ops:canonical-subject:'||NEW.organization_id::text||':'||
        NEW.ledger_id::text||':'||NEW.subject_id::text,0));
   v_truth:=atlas.resolve_governed_canonical_farm_rule_authority_v1(
     NEW.organization_id,NEW.ledger_id,NEW.farm_id,
     NEW.source_rule_id,NEW.subject_id);
   IF v_truth->>'state' IS DISTINCT FROM 'native_source_admitted_for_offer'
      OR v_truth->>'candidateOfferAdmissible' IS DISTINCT FROM 'true'
      OR v_truth->>'crossSourceUncontested' IS DISTINCT FROM 'true'
      OR v_truth->>'propertyRuleVersionId'
         IS DISTINCT FROM NEW.property_rule_version_id::text
      OR v_truth->>'effectiveRuleVersionId'
         IS DISTINCT FROM NEW.rule_version_id::text
   THEN
     RAISE EXCEPTION 'Canonical Rulebook authority for this Subject is held'
      USING ERRCODE='42501';
   END IF;
 END IF;
 RETURN NEW;
END;
$single$;
REVOKE ALL ON FUNCTION atlas.require_single_rulebook_on_prework_transition_v1()
 FROM PUBLIC,anon,authenticated,service_role;

-- An unlinked corrective offer is not allowed to survive commit, even if
-- another private caller were incorrectly composed with the source adapter.
CREATE FUNCTION atlas.require_corrective_campaign_offer_link_held_v1()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $link$
BEGIN
 IF NEW.source_basis->>'sourceKind'='native_corrective_readiness'
    OR NEW.source_basis ? 'correctiveReadiness' THEN
   IF NOT EXISTS(SELECT 1 FROM atlas.governed_seasonal_scheduler_campaign_offers_v1 l
       WHERE l.campaign_id::text=NEW.source_basis->>'campaignId'
         AND l.offer_id=NEW.id AND l.offered_action_id=NEW.offered_action_id)
   THEN RAISE EXCEPTION 'Corrective offer requires atomic campaign linkage' USING ERRCODE='42501'; END IF;
 END IF;
 RETURN NULL;
END;
$link$;
REVOKE ALL ON FUNCTION atlas.require_corrective_campaign_offer_link_held_v1()
 FROM PUBLIC,anon,authenticated,service_role;
CREATE CONSTRAINT TRIGGER governed_corrective_offer_campaign_link_held_v1
 AFTER INSERT ON atlas.governed_prework_candidate_offers_v1
 DEFERRABLE INITIALLY DEFERRED FOR EACH ROW
 EXECUTE FUNCTION atlas.require_corrective_campaign_offer_link_held_v1();

-- New domain adapter for the existing campaign/offer store. NOT a separate
-- public offer route. Common campaign wrapper must bind the offer in the
-- same transaction and run the existing gate after linkage. No Work writes.
CREATE FUNCTION atlas.offer_corrective_candidate_source_held_v1(
 p_campaign_id uuid,p_first_service_day date,p_reason text,p_action_id uuid,p_source jsonb
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO ''
AS $corrective_offer$
DECLARE v atlas.governed_seasonal_scheduler_campaigns_v1%ROWTYPE;
 r record; s atlas.rhythm_state%ROWTYPE;
 o atlas.governed_prework_candidate_offers_v1%ROWTYPE;
BEGIN
 SELECT * INTO v FROM atlas.governed_seasonal_scheduler_campaigns_v1 WHERE id=p_campaign_id;
 IF v.id IS NULL OR p_action_id IS NULL OR p_first_service_day IS NULL
    OR pg_catalog.jsonb_typeof(p_source) IS DISTINCT FROM 'object'
    OR p_source->'requiredBeforeDownstream' IS DISTINCT FROM 'true'::jsonb
    OR pg_catalog.length(btrim(coalesce(p_reason,''))) NOT BETWEEN 12 AND 1500
 THEN RAISE EXCEPTION 'Explicit corrective causal decision required' USING ERRCODE='42501'; END IF;
 SELECT * INTO r FROM atlas.require_governed_farm_rulebook_root_v1(
   v.organization_id,v.ledger_id,v.farm_id,v.source_rule_id);
 IF r.actor_person_id IS DISTINCT FROM v.approving_root_person_id
    OR r.actor_principal_id IS DISTINCT FROM v.approving_root_principal_id
 THEN RAISE EXCEPTION 'Current exact campaign governor required' USING ERRCODE='42501'; END IF;
 PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('u2e:one-offer:'||v.id::text,0));
 PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(
  'u1b:'||v.organization_id::text||':'||v.ledger_id::text||':'||v.farm_id::text||':'||v.source_rule_id::text||':property',0));
 PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(
  'u2:offer:'||v.organization_id::text||':'||v.ledger_id::text||':'||v.farm_id::text||':'||v.source_rule_id::text,0));
 IF NOT coalesce(atlas.seasonal_scheduler_campaign_current_v1(v.id),false)
    OR EXISTS(SELECT 1 FROM atlas.governed_seasonal_scheduler_campaign_offers_v1 WHERE campaign_id=v.id)
 THEN RAISE EXCEPTION 'Campaign unavailable for a new corrective offer' USING ERRCODE='42501'; END IF;
 SELECT * INTO s FROM atlas.rhythm_state
 WHERE id=(p_source->>'rhythmStateId')::uuid AND organization_id=v.organization_id
   AND farm_id=v.farm_id AND rhythm_rule_id=v.source_rule_id
   AND rhythm_key='weed_stewardship' AND subject_kind='growing_object';
 IF s.id IS NULL THEN RAISE EXCEPTION 'Exact native corrective source required' USING ERRCODE='42501'; END IF;
 PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(
   'uni-ops:canonical-subject:'||v.organization_id::text||':'||v.ledger_id::text||':'||s.subject_id::text,0));
 -- The signed governor explicitly decides that corrective action is required
 -- before the exact downstream operation. Physical evidence is separately
 -- revalidated by the transition gate; this statement is not observation.
 INSERT INTO atlas.governed_prework_candidate_offers_v1(
   organization_id,ledger_id,farm_id,source_rule_id,source_candidate_id,
   subject_id,rule_version_id,property_rule_version_id,accepted_standing_scope_id,
   target_person_id,offered_by_person_id,first_service_day,campaign_end_date,
   approved_iso_weekdays,timezone_name,reason,source_basis,offered_action_id)
 VALUES(v.organization_id,v.ledger_id,v.farm_id,v.source_rule_id,s.id,
   s.subject_id,(p_source->>'effectiveRuleVersionId')::uuid,(p_source->>'propertyRuleVersionId')::uuid,
   v.accepted_standing_scope_id,v.target_person_id,r.actor_person_id,p_first_service_day,
   v.season_end,v.approved_iso_weekdays,v.timezone_name,btrim(p_reason),
   pg_catalog.jsonb_build_object('contractVersion','governed_prework_candidate_offer_v1',
    'sourceKind','native_corrective_readiness','campaignId',v.id,
    'rootPersonId',r.actor_person_id,'rootPrincipalId',r.actor_principal_id,
    'decisionActionId',p_action_id,'causalReason',btrim(p_reason),
    'correctiveReadiness',p_source,'physicalConditionAsserted',false,'workerConsentRecorded',false),
   p_action_id) RETURNING * INTO o;
 RETURN pg_catalog.jsonb_build_object('ok',true,'contractVersion','governed_prework_candidate_offer_v1',
   'state','offered','offerId',o.id,'candidateId',o.source_candidate_id,'targetPersonId',o.target_person_id,
   'originalWorkCreated',false,'responsibilityCreated',false);
END;
$corrective_offer$;
REVOKE ALL ON FUNCTION atlas.offer_corrective_candidate_source_held_v1(
 uuid,date,text,uuid,jsonb) FROM PUBLIC,anon,authenticated,service_role;

-- Existing one-offer campaign wrapper, common to standing and corrective.
CREATE FUNCTION atlas.offer_one_candidate_for_seasonal_campaign_internal_held_v1(
 p_campaign_id uuid,p_first_service_day date,p_reason text,p_action_id uuid,
 p_corrective jsonb
) RETURNS jsonb
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO ''
AS $offer_campaign$
DECLARE
 v atlas.governed_seasonal_scheduler_campaigns_v1%ROWTYPE;
 v_root record;
 v_prior atlas.governed_seasonal_scheduler_campaign_offers_v1%ROWTYPE;
 v_source jsonb;
 v_offer_id uuid;
 v_saved atlas.governed_prework_candidate_offers_v1%ROWTYPE;
BEGIN
 IF p_campaign_id IS NULL OR p_action_id IS NULL OR p_first_service_day IS NULL
 THEN RAISE EXCEPTION 'Exact approved campaign and operation required'
  USING ERRCODE='42501'; END IF;
 SELECT * INTO v FROM atlas.governed_seasonal_scheduler_campaigns_v1
 WHERE id=p_campaign_id;
 IF v.id IS NULL THEN RAISE EXCEPTION 'Unknown campaign' USING ERRCODE='42501'; END IF;
 SELECT * INTO v_root FROM atlas.require_governed_farm_rulebook_root_v1(
   v.organization_id,v.ledger_id,v.farm_id,v.source_rule_id);
 IF v_root.actor_person_id IS DISTINCT FROM v.approving_root_person_id
    OR NOT atlas.seasonal_scheduler_campaign_current_v1(v.id)
    OR p_first_service_day NOT BETWEEN v.season_start AND v.season_end
    OR NOT (EXTRACT(ISODOW FROM p_first_service_day)::smallint
       =ANY(v.approved_iso_weekdays))
 THEN RAISE EXCEPTION 'Campaign revoked, expired, changed or wrong day'
  USING ERRCODE='42501'; END IF;
 -- Root-only create and replay are protected by the same campaign lock.
 PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(
  'u2e:one-offer:'||v.id::text,0));
 IF NOT atlas.seasonal_scheduler_campaign_current_v1(v.id) THEN
   RAISE EXCEPTION 'Campaign no longer current under lock' USING ERRCODE='42501';
 END IF;
 SELECT * INTO v_prior FROM atlas.governed_seasonal_scheduler_campaign_offers_v1
 WHERE campaign_id=v.id;
 IF v_prior.id IS NOT NULL THEN
  IF v_prior.offered_action_id IS DISTINCT FROM p_action_id THEN
   RAISE EXCEPTION 'Campaign is already bound to one source candidate'
     USING ERRCODE='23514'; END IF;
  SELECT * INTO v_saved FROM atlas.governed_prework_candidate_offers_v1 WHERE id=v_prior.offer_id;
  IF v_saved.id IS NULL
     OR ((v_saved.source_basis->>'sourceKind'='native_corrective_readiness'
          OR v_saved.source_basis ? 'correctiveReadiness') IS DISTINCT FROM (p_corrective IS NOT NULL))
     OR (p_corrective IS NOT NULL AND (
        v_saved.source_basis->'correctiveReadiness' IS DISTINCT FROM p_corrective
        OR v_saved.first_service_day IS DISTINCT FROM p_first_service_day
        OR v_saved.reason IS DISTINCT FROM btrim(coalesce(p_reason,''))
        OR v_root.actor_principal_id IS DISTINCT FROM v.approving_root_principal_id
        OR NOT atlas.governed_prework_offer_still_admissible_v1(v_saved.id)))
  THEN RAISE EXCEPTION 'Campaign replay does not match current exact source' USING ERRCODE='42501'; END IF;
  RETURN pg_catalog.jsonb_build_object(
   'ok',true,'contractVersion','one_offer_seasonal_campaign_v1',
   'replayed',true,'campaignId',v.id,'offerId',v_prior.offer_id,
   'offerCreatedNow',false,'originalWorkCreated',false,
   'schedulerAuthorized',false,'nextCampaignPreapproved',false);
 END IF;
 IF p_corrective IS NULL THEN
 v_source:=atlas.offer_next_governed_prework_candidate_self_api_v1(
  v.organization_id,v.ledger_id,v.farm_id,v.source_rule_id,
  v.accepted_standing_scope_id,p_first_service_day,v.season_end,
  v.approved_iso_weekdays,v.timezone_name,p_reason,p_action_id);
 ELSE
 v_source:=atlas.offer_corrective_candidate_source_held_v1(
   v.id,p_first_service_day,p_reason,p_action_id,p_corrective);
 END IF;
 IF v_source->>'ok' IS DISTINCT FROM 'true'
    OR v_source->>'contractVersion' IS DISTINCT FROM
       'governed_prework_candidate_offer_v1'
 THEN RAISE EXCEPTION 'One first-party source offer was not verified'
  USING ERRCODE='23514'; END IF;
 IF v_source->>'state'='no_source_eligible_candidate' THEN
  RETURN pg_catalog.jsonb_build_object(
   'ok',true,'contractVersion','one_offer_seasonal_campaign_v1',
   'state','no_source_eligible_candidate','campaignId',v.id,
   'offerCreatedNow',false,'originalWorkCreated',false,
   'schedulerAuthorized',false,'nextCampaignPreapproved',false);
 END IF;
 IF v_source->>'state'<>'offered'
    OR coalesce(v_source->>'offerId','') !~
      '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
    OR v_source->>'targetPersonId' IS DISTINCT FROM v.target_person_id::text
    OR v_source->>'originalWorkCreated' IS DISTINCT FROM 'false'
 THEN RAISE EXCEPTION 'Source selection did not yield exactly one new prework offer'
  USING ERRCODE='23514'; END IF;
 v_offer_id:=(v_source->>'offerId')::uuid;
 INSERT INTO atlas.governed_seasonal_scheduler_campaign_offers_v1(
  campaign_id,offer_id,offered_action_id)
 VALUES(v.id,v_offer_id,p_action_id);
 IF p_corrective IS NOT NULL AND NOT atlas.governed_prework_offer_still_admissible_v1(v_offer_id)
 THEN RAISE EXCEPTION 'Corrective offer source changed before campaign linkage'
   USING ERRCODE='42501'; END IF;
 RETURN pg_catalog.jsonb_build_object(
  'ok',true,'contractVersion','one_offer_seasonal_campaign_v1',
  'state','offered','campaignId',v.id,'offerId',v_offer_id,
  'targetPersonId',v.target_person_id,
  'offerCreatedNow',true,'originalWorkCreated',false,
  'schedulerAuthorized',false,'nextCampaignPreapproved',false);
END;
$offer_campaign$;
REVOKE ALL ON FUNCTION atlas.offer_one_candidate_for_seasonal_campaign_internal_held_v1(
 uuid,date,text,uuid,jsonb) FROM PUBLIC,anon,authenticated,service_role;
CREATE OR REPLACE FUNCTION atlas.offer_one_candidate_for_seasonal_campaign_self_api_v1(
 p_campaign_id uuid,p_first_service_day date,p_reason text,p_action_id uuid
) RETURNS jsonb LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path TO ''
AS $existing_campaign$
 SELECT atlas.offer_one_candidate_for_seasonal_campaign_internal_held_v1(
  p_campaign_id,p_first_service_day,p_reason,p_action_id,NULL::jsonb);
$existing_campaign$;
REVOKE ALL ON FUNCTION atlas.offer_one_candidate_for_seasonal_campaign_self_api_v1(
 uuid,date,text,uuid) FROM PUBLIC,anon,authenticated,service_role;

-- Typed future signed-root entrypoint (PRIVATE, no public wrapper). Source
-- IDs come from current review, not a client-supplied assertion of evidence.
-- True is an explicit causal operating decision by the actual governor.
CREATE FUNCTION atlas.offer_one_corrective_candidate_for_seasonal_campaign_held_v1(
 p_campaign_id uuid,p_first_service_day date,p_reason text,p_action_id uuid,
 p_required_before_downstream boolean,p_rhythm_state_id uuid,p_requirement_id uuid,
 p_downstream_work_item_id uuid,p_property_rule_version_id uuid,
 p_effective_rule_version_id uuid,p_observation_id uuid
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO ''
AS $typed$
BEGIN
 IF p_required_before_downstream IS DISTINCT FROM true
    OR p_rhythm_state_id IS NULL OR p_requirement_id IS NULL OR p_downstream_work_item_id IS NULL
    OR p_property_rule_version_id IS NULL OR p_effective_rule_version_id IS NULL OR p_observation_id IS NULL
 THEN RAISE EXCEPTION 'Explicit exact corrective prerequisite decision required' USING ERRCODE='42501'; END IF;
 RETURN atlas.offer_one_candidate_for_seasonal_campaign_internal_held_v1(
  p_campaign_id,p_first_service_day,p_reason,p_action_id,
  pg_catalog.jsonb_build_object('requiredBeforeDownstream',true,'rhythmStateId',p_rhythm_state_id,
    'requirementId',p_requirement_id,'downstreamWorkItemId',p_downstream_work_item_id,
    'propertyRuleVersionId',p_property_rule_version_id,'effectiveRuleVersionId',p_effective_rule_version_id,
    'observationId',p_observation_id));
END;
$typed$;
REVOKE ALL ON FUNCTION atlas.offer_one_corrective_candidate_for_seasonal_campaign_held_v1(
 uuid,date,text,uuid,boolean,uuid,uuid,uuid,uuid,uuid,uuid)
 FROM PUBLIC,anon,authenticated,service_role;

-- Even an independently accepted corrective offer MUST NOT enter the old
-- human standing original writer. No carrier or original admission here.
CREATE OR REPLACE FUNCTION atlas.require_accepted_prework_standing_original_v1(
 p_organization_id uuid,p_ledger_id uuid,p_rhythm_state_id uuid,
 p_scope_id uuid,p_reason text,p_service_date date,
 p_campaign_end_date date,p_iso_weekdays smallint[],p_action_id uuid
) RETURNS void
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO ''
AS $require_offer$
DECLARE
 v_offer atlas.governed_prework_candidate_offers_v1%ROWTYPE;
 v_owner uuid;
BEGIN
 IF p_action_id IS NULL THEN
  RAISE EXCEPTION 'An accepted candidate must exist before original Work'
   USING ERRCODE='42501';
 END IF;
 SELECT * INTO v_offer FROM atlas.governed_prework_candidate_offers_v1
 WHERE id=p_action_id FOR SHARE;
 IF v_offer.id IS NULL OR v_offer.offer_state<>'accepted'
   OR v_offer.responded_at IS NULL
   OR v_offer.responding_principal_id IS NULL
   OR v_offer.response_action_id IS NULL
   OR v_offer.organization_id IS DISTINCT FROM p_organization_id
   OR v_offer.ledger_id IS DISTINCT FROM p_ledger_id
   OR v_offer.source_candidate_id IS DISTINCT FROM p_rhythm_state_id
   OR v_offer.accepted_standing_scope_id IS DISTINCT FROM p_scope_id
   OR v_offer.first_service_day IS DISTINCT FROM p_service_date
   OR v_offer.campaign_end_date IS DISTINCT FROM p_campaign_end_date
   OR v_offer.approved_iso_weekdays IS DISTINCT FROM p_iso_weekdays
   OR v_offer.reason IS DISTINCT FROM btrim(coalesce(p_reason,''))
 THEN
  RAISE EXCEPTION 'Original writer cannot bypass exact worker acceptance'
   USING ERRCODE='42501';
 END IF;
 IF v_offer.source_basis->>'sourceKind'='native_corrective_readiness'
    OR v_offer.source_basis ? 'correctiveReadiness' THEN
   RAISE EXCEPTION 'Corrective original requires separately admitted carrier and causal prerequisite transaction'
     USING ERRCODE='42501';
 END IF;
 -- Source-governed root must still exist at the instant of original creation.
 v_owner:=atlas.company_work_native_ledger_owner_self_v1(
  p_organization_id,p_ledger_id);
 IF v_owner IS DISTINCT FROM v_offer.offered_by_person_id
    OR NOT atlas.governed_prework_offer_still_admissible_v1(v_offer.id)
 THEN
  RAISE EXCEPTION 'Accepted candidate source, custody or capacity is stale'
   USING ERRCODE='42501';
 END IF;
END;
$require_offer$;
REVOKE ALL ON FUNCTION atlas.require_accepted_prework_standing_original_v1(
 uuid,uuid,uuid,uuid,text,date,date,smallint[],uuid) FROM PUBLIC,anon,authenticated,service_role;
