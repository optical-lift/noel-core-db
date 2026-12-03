-- HELD SOURCE ONLY: split the already executed 06 evidence predicate
-- from actor-specific authorization, for future use by the ONE U2 offer gate.
-- Install after exact 06 blob 8f87df7c808b5f95bfc8d38ce49ef3ee9f2f207f.
-- No existing offer, worker inbox, response, finalizer, campaign or
-- Work writer is modified; the prior mowing-only offer guard stays intact.
-- This is private internal evidence, not a session, consent or capability.
CREATE FUNCTION atlas.qualify_corrective_readiness_source_held_v1(
 p_organization_id uuid,p_ledger_id uuid,p_farm_id uuid,p_rhythm_state_id uuid,
 p_requirement_id uuid,p_downstream_work_item_id uuid
) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO ''
AS $source$
DECLARE
 v_state atlas.rhythm_state%ROWTYPE;
 v_policy jsonb;
 v_current atlas.care_current_state%ROWTYPE;
 v_obs atlas.care_observation_events%ROWTYPE;
 v_last_satisfied timestamptz;
 v_status text:='source_unavailable';
 v_age integer;
BEGIN
 IF p_organization_id IS NULL OR p_ledger_id IS NULL OR p_farm_id IS NULL
    OR p_rhythm_state_id IS NULL OR p_requirement_id IS NULL
    OR p_downstream_work_item_id IS NULL
 THEN RETURN pg_catalog.jsonb_build_object('ok',false,'state','source_unavailable',
     'evidenceQualified',false,'candidateOfferAdmissible',false,'workCreated',false);
 END IF;
 SELECT s.* INTO v_state FROM atlas.rhythm_state s
 WHERE s.id=p_rhythm_state_id AND s.organization_id=p_organization_id
   AND s.farm_id=p_farm_id AND s.subject_kind='growing_object'
   AND s.rhythm_key='weed_stewardship' AND s.state<>'paused';
 IF v_state.id IS NULL THEN
   RETURN pg_catalog.jsonb_build_object('ok',false,'state','source_unavailable',
     'evidenceQualified',false,'candidateOfferAdmissible',false,'workCreated',false);
 END IF;
 -- Work scope is independently current even for a source-only read.
 IF NOT coalesce(atlas.work_prerequisite_ledger_scope_v1(
   p_organization_id,p_ledger_id,p_downstream_work_item_id),false)
 THEN RETURN pg_catalog.jsonb_build_object('ok',false,'state','source_unavailable',
     'evidenceQualified',false,'candidateOfferAdmissible',false,'workCreated',false);
 END IF;
 v_policy:=atlas.resolve_governed_canonical_farm_rule_authority_v1(
   p_organization_id,p_ledger_id,p_farm_id,v_state.rhythm_rule_id,v_state.subject_id);
 IF v_policy->>'state' IS DISTINCT FROM 'native_corrective_policy_requires_evidence'
    OR v_policy->>'crossSourceUncontested' IS DISTINCT FROM 'true'
 THEN
   RETURN pg_catalog.jsonb_build_object('ok',true,'state','held_rulebook',
     'evidenceQualified',false,'candidateOfferAdmissible',false,'workCreated',false);
 END IF;
 v_age:=(v_policy->>'maxObservationAgeSeconds')::integer;
 IF NOT EXISTS (
   SELECT 1 FROM atlas.work_requirements r
   JOIN atlas.work_requirement_links l ON l.requirement_id=r.id
     AND l.organization_id=r.organization_id AND l.active AND l.link_role='resolves'
   JOIN atlas.work_items w ON w.id=l.work_item_id
     AND w.organization_id=r.organization_id AND w.work_state='open'
   JOIN atlas.work_item_context_links c ON c.work_item_id=w.id
     AND c.organization_id=w.organization_id AND c.subject_domain='spatial'
     AND c.subject_kind='growing_object' AND c.relation_kind='acts_on'
     AND c.subject_id=v_state.subject_id
   WHERE r.id=p_requirement_id AND r.organization_id=p_organization_id
     AND r.state='active' AND r.requirement_kind='operational'
     AND w.id=p_downstream_work_item_id
     AND r.satisfied_at IS NULL AND r.cancelled_at IS NULL
     AND r.superseded_by_requirement_id IS NULL
     AND (r.earliest_relevant_at IS NULL OR r.earliest_relevant_at<=pg_catalog.now())
 ) THEN
   RETURN pg_catalog.jsonb_build_object('ok',true,
     'state','held_downstream_source_unresolved_or_terminal',
     'evidenceQualified',false,'candidateOfferAdmissible',false,'workCreated',false);
 END IF;
 -- Read the exact current observation projection and its original human
 -- source; historical maintenance condition or rhythm age is not evidence.
 SELECT c.* INTO v_current FROM atlas.care_current_state c
 WHERE c.scope_kind='farm' AND c.scope_id=p_farm_id
   AND c.subject_domain='farm' AND c.subject_kind='growing_object'
   AND c.subject_id=v_state.subject_id::text;
 SELECT e.* INTO v_obs FROM atlas.care_observation_events e
 WHERE e.id=v_current.last_observation_id
   AND e.scope_kind='farm' AND e.scope_id=p_farm_id
   AND e.subject_domain='farm' AND e.subject_kind='growing_object'
   AND e.subject_id=v_state.subject_id::text
   AND e.inferred_from_clock IS FALSE AND e.observed_by_user_id IS NOT NULL
   AND e.source_kind='standing_care_person_observation'
   AND e.metadata->>'rhythmStateId'=v_state.id::text
   AND e.metadata->>'ledgerId'=p_ledger_id::text
   AND EXISTS (
     SELECT 1 FROM atlas.continuing_work_source_governance_events_v1 g
     JOIN atlas.company_work_standing_assignment_scopes ss
       ON ss.id=g.worker_scope_id AND ss.organization_id=g.organization_id
       AND ss.ledger_id=g.ledger_id
     WHERE g.id::text=e.metadata->>'governanceEventId'
       AND g.organization_id=p_organization_id AND g.ledger_id=p_ledger_id
       AND g.source_kind='rhythm_state' AND g.source_id=v_state.id
       AND g.authorization_method='standing_source_observed'
       AND ss.worker_person_id::text=e.metadata->>'workerPersonId'
       AND ss.accepted_by_person_id=ss.worker_person_id
       AND ss.accepted_at IS NOT NULL AND ss.accepted_at<=e.observed_at
   );
 SELECT s.satisfied_at INTO v_last_satisfied FROM atlas.rhythm_satisfactions s
 WHERE s.id=v_state.last_qualifying_satisfaction_id AND s.rhythm_state_id=v_state.id;
 IF v_current.id IS NULL OR v_obs.id IS NULL OR v_obs.observed_at IS NULL
    OR v_current.last_observed_at IS DISTINCT FROM v_obs.observed_at
    OR v_current.condition_state IS DISTINCT FROM v_obs.condition_state
    OR v_obs.observed_at>pg_catalog.now()
    OR v_obs.observed_at<pg_catalog.now()-(v_age*interval '1 second')
    OR (v_state.last_qualifying_satisfaction_id IS NOT NULL AND v_last_satisfied IS NULL)
    OR v_obs.observed_at<=coalesce(v_last_satisfied,'-infinity'::timestamptz)
    OR EXISTS(SELECT 1 FROM atlas.care_observation_events newer
       WHERE newer.scope_kind='farm' AND newer.scope_id=p_farm_id
         AND newer.subject_domain='farm' AND newer.subject_kind='growing_object'
         AND newer.subject_id=v_state.subject_id::text
         AND newer.id<>v_obs.id AND newer.observed_at>=v_obs.observed_at)
    OR EXISTS(SELECT 1 FROM atlas.care_result_events result
       WHERE result.scope_kind='farm' AND result.scope_id=p_farm_id
         AND result.subject_kind='growing_object'
         AND result.subject_id=v_state.subject_id::text
         AND result.occurred_at>=v_obs.observed_at)
 THEN v_status:='fresh_physical_observation_required';
 ELSE
   -- Inspect-only and clear are NOT affirmative weed-removal evidence.
   -- The live compatibility helper is permissive for unknown/missing
   -- strategy, so explicitly require a known native allow strategy too.
   -- No named season or timed window is admitted by this bounded source.
   IF coalesce(v_obs.condition_state,'') NOT IN ('medium_pressure','heavy')
      OR NOT EXISTS(SELECT 1 FROM atlas.object_state os
           WHERE os.object_id=v_state.subject_id
             AND os.care_strategy IN ('active_hand_care','targeted_recovery')
             AND os.care_strategy_set_at IS NOT NULL)
      OR NOT coalesce(atlas.care_strategy_allows_ordinary_weeding_v1(
          v_state.subject_id,current_date),false)
   THEN v_status:='physical_condition_or_strategy_not_qualified';
   ELSIF EXISTS(SELECT 1 FROM atlas.work_items w
       WHERE w.organization_id=p_organization_id
         AND w.source_object_type='rhythm_state'
         AND w.source_object_id=v_state.id AND w.work_state='open')
   THEN v_status:='existing_original_work_requires_reconciliation';
   ELSIF EXISTS(SELECT 1 FROM atlas.tasks t
       LEFT JOIN atlas.planned_work_occurrences o ON o.id=t.planned_occurrence_id
       WHERE t.farm_id=p_farm_id AND t.status IN ('open','blocked')
         AND (t.metadata->>'rhythm_state_id'=v_state.id::text
           OR (o.source_kind='rhythm_state' AND o.source_id=v_state.id)))
   THEN v_status:='existing_legacy_work_requires_reconciliation';
   ELSE v_status:='corrective_evidence_qualified_for_governor_review';
   END IF;
 END IF;
 RETURN pg_catalog.jsonb_build_object('ok',true,'state',v_status,
   'contractVersion','corrective_readiness_evidence_held_v1',
   'rhythmStateId',v_state.id,'requirementId',p_requirement_id,
   'downstreamWorkItemId',p_downstream_work_item_id,
   'propertyRuleVersionId',v_policy->'propertyRuleVersionId',
   'effectiveRuleVersionId',v_policy->'effectiveRuleVersionId',
   'observationId',CASE WHEN v_status='corrective_evidence_qualified_for_governor_review' THEN v_obs.id ELSE NULL END,
   'evidenceQualified',v_status='corrective_evidence_qualified_for_governor_review',
   'requiresIndependentGovernorReview',true,'requiresAcceptedFirstAdmission',true,
   'candidateOfferAdmissible',false,'policyExecutable',false,
   'workCreated',false,'prerequisiteEstablished',false,'clockAdmitted',false);
END;
$source$;
REVOKE ALL ON FUNCTION atlas.qualify_corrective_readiness_source_held_v1(
 uuid,uuid,uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

-- The original root membrane is retained: independently current signed
-- root, actual farm source custody, both disclosures and exact Ledger Work
-- relevance. Delegate only the pure evidence evaluation after these checks.
CREATE OR REPLACE FUNCTION atlas.review_corrective_readiness_evidence_held_v1(
 p_organization_id uuid,p_ledger_id uuid,p_farm_id uuid,p_rhythm_state_id uuid,
 p_requirement_id uuid,p_downstream_work_item_id uuid
) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO ''
AS $review$
DECLARE
 v_actor uuid;
 v_state atlas.rhythm_state%ROWTYPE;
BEGIN
 -- Independently current signed Ledger-root; no service-role imitation.
 v_actor:=atlas.company_work_native_ledger_owner_self_v1(
   p_organization_id,p_ledger_id);
 IF v_actor IS NULL OR atlas.foundry_current_signed_principal_v1() IS NULL
    OR p_rhythm_state_id IS NULL OR p_requirement_id IS NULL
    OR p_downstream_work_item_id IS NULL OR p_farm_id IS NULL
 THEN RAISE EXCEPTION 'Exact current governing source required' USING ERRCODE='42501'; END IF;
 SELECT s.* INTO v_state FROM atlas.rhythm_state s
 WHERE s.id=p_rhythm_state_id AND s.organization_id=p_organization_id
   AND s.farm_id=p_farm_id AND s.subject_kind='growing_object'
   AND s.rhythm_key='weed_stewardship' AND s.state<>'paused';
 IF v_state.id IS NULL THEN
   RETURN pg_catalog.jsonb_build_object('ok',false,'state','source_unavailable',
     'evidenceQualified',false,'candidateOfferAdmissible',false,'workCreated',false);
 END IF;
 PERFORM atlas.require_governed_farm_rulebook_root_v1(
   p_organization_id,p_ledger_id,p_farm_id,v_state.rhythm_rule_id);
 IF NOT coalesce(atlas.has_current_subject_disclosure_v1(
       p_ledger_id,v_actor,'spatial','growing_object',v_state.subject_id,'identity'),false)
    OR NOT coalesce(atlas.has_current_subject_disclosure_v1(
       p_ledger_id,v_actor,'spatial','growing_object',v_state.subject_id,'condition'),false)
    OR NOT coalesce(atlas.work_prerequisite_ledger_scope_v1(
       p_organization_id,p_ledger_id,p_downstream_work_item_id),false)
 THEN RAISE EXCEPTION 'Exact current Subject and Work scope required' USING ERRCODE='42501'; END IF;
 RETURN atlas.qualify_corrective_readiness_source_held_v1(
   p_organization_id,p_ledger_id,p_farm_id,p_rhythm_state_id,
   p_requirement_id,p_downstream_work_item_id);
END;
$review$;
REVOKE ALL ON FUNCTION atlas.review_corrective_readiness_evidence_held_v1(
 uuid,uuid,uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

-- Revalidation of frozen evidence identities for a future existing U2
-- offer transition. A true result is evidence agreement only. It is NOT
-- a root/recipient check, selection, acceptance, capacity lock, issue,
-- permission, reservation, or a callable client API.
-- No use in any current issuer until causal readiness, real native actor,
-- independent disclosure and accepted-first transitions have been proven.
CREATE FUNCTION atlas.corrective_prework_evidence_matches_held_v1(
 p_organization_id uuid,p_ledger_id uuid,p_farm_id uuid,p_rhythm_state_id uuid,
 p_requirement_id uuid,p_downstream_work_item_id uuid,
 p_property_rule_version_id uuid,p_effective_rule_version_id uuid,p_observation_id uuid
) RETURNS boolean
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO ''
AS $matches$
DECLARE v_source jsonb;
BEGIN
 IF p_property_rule_version_id IS NULL OR p_effective_rule_version_id IS NULL
    OR p_observation_id IS NULL THEN RETURN false; END IF;
 v_source:=atlas.qualify_corrective_readiness_source_held_v1(
   p_organization_id,p_ledger_id,p_farm_id,p_rhythm_state_id,
   p_requirement_id,p_downstream_work_item_id);
 RETURN coalesce(
   v_source->>'state'='corrective_evidence_qualified_for_governor_review'
   AND v_source->>'evidenceQualified'='true'
   AND v_source->>'candidateOfferAdmissible'='false'
   AND v_source->>'workCreated'='false'
   AND v_source->>'rhythmStateId'=p_rhythm_state_id::text
   AND v_source->>'requirementId'=p_requirement_id::text
   AND v_source->>'downstreamWorkItemId'=p_downstream_work_item_id::text
   AND v_source->>'propertyRuleVersionId'=p_property_rule_version_id::text
   AND v_source->>'effectiveRuleVersionId'=p_effective_rule_version_id::text
   AND v_source->>'observationId'=p_observation_id::text,false);
END;
$matches$;
REVOKE ALL ON FUNCTION atlas.corrective_prework_evidence_matches_held_v1(
 uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid)
 FROM PUBLIC,anon,authenticated,service_role;
