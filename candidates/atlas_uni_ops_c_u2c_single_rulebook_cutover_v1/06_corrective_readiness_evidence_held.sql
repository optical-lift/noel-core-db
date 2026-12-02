-- HELD SOURCE ONLY. DO NOT APPLY AS A MIGRATION.
-- Overlay only after the exact original U2C arbiter blob 4bf387ad518b4eaffa4d90de8e468906404cd703
-- plus U1A/U1B, R01 observation sources, and native Work prerequisite source.
-- Original U2C offer transition and its mowing-only acceptance gate stay unchanged.
-- A corrective evidence receipt NEVER constitutes executable eligibility or an offer.
CREATE OR REPLACE FUNCTION atlas.resolve_governed_canonical_farm_rule_authority_v1(
 p_organization_id uuid,p_ledger_id uuid,p_farm_id uuid,
 p_source_rule_id uuid,p_subject_id uuid
) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO ''
AS $arbiter$
DECLARE
 v_object atlas.growing_objects%ROWTYPE;
 v_parent atlas.governed_farm_rulebook_scope_versions_v1%ROWTYPE;
 v_effective atlas.governed_farm_rulebook_scope_versions_v1%ROWTYPE;
 v_u1a_disputed boolean;
 v_corrective_source boolean;
 v_mowing_source boolean;
BEGIN
 IF p_organization_id IS NULL OR p_ledger_id IS NULL
    OR p_farm_id IS NULL OR p_source_rule_id IS NULL OR p_subject_id IS NULL
 THEN
   RETURN pg_catalog.jsonb_build_object(
    'ok',false,'state','unavailable','candidateOfferAdmissible',false,
    'policyExecutable',false);
 END IF;
 -- Verify actual canonical Subject, native source relationship, existing
 -- farm crop custody and governing Ledger. This is NOT a general Subject
 -- disclosure function; the caller must independently prove its actor.
 SELECT g.* INTO v_object FROM atlas.growing_objects g
 JOIN reality.entities re ON re.id=g.id AND re.identity_state='canonical'
   AND re.entity_kind='growing_object'
   AND re.metadata->>'subjectDomain'='spatial'
 WHERE g.id=p_subject_id AND g.farm_id=p_farm_id;
 IF v_object.id IS NULL OR NOT EXISTS(
   SELECT 1 FROM atlas.farms f
   JOIN atlas.farm_crop_ledger_custody_v1 c ON c.farm_id=f.id
     AND c.ledger_id=p_ledger_id AND c.custody_state='active'
     AND c.ended_at IS NULL
   JOIN atlas.ledger_organization_participations lop
     ON lop.organization_id=f.organization_id AND lop.ledger_id=c.ledger_id
    AND lop.status='active' AND lop.ended_at IS NULL
    AND lop.participation_kind='governing'
    AND lop.is_compatibility_primary=true
   WHERE f.id=p_farm_id AND f.organization_id=p_organization_id
     AND f.status='active')
    OR NOT EXISTS(
      SELECT 1 FROM atlas.rhythm_state s
      JOIN atlas.rhythm_rules r ON r.id=s.rhythm_rule_id
        AND r.status='active' AND r.validity_interval_seconds>0
      JOIN atlas.rhythm_bindings b ON b.id=s.rhythm_binding_id
        AND b.organization_id=s.organization_id AND b.farm_id=s.farm_id
        AND b.rhythm_rule_id=s.rhythm_rule_id AND b.active
      WHERE s.organization_id=p_organization_id AND s.farm_id=p_farm_id
        AND s.subject_id=p_subject_id AND s.rhythm_rule_id=p_source_rule_id
        AND s.subject_kind='growing_object' AND s.state<>'paused'
        -- Corrective source recognition alone is NOT offer authority.
        AND ((s.rhythm_key='mowing'
        AND EXISTS(SELECT 1 FROM atlas.mowing_area_state m
          WHERE m.object_id=s.subject_id AND m.farm_id=s.farm_id
            AND m.organization_id=s.organization_id AND m.status<>'closed')) OR (s.rhythm_key='weed_stewardship'
        AND EXISTS(SELECT 1 FROM atlas.weed_cards c
          WHERE c.object_id=s.subject_id AND c.farm_id=s.farm_id))))
 THEN
   RETURN pg_catalog.jsonb_build_object('ok',false,
    'state','native_source_unavailable','candidateOfferAdmissible',false,
    'policyExecutable',false);
 END IF;

 -- A source decision is unresolved until its owning historical path
 -- explicitly retires it. Current Foundry custody revocation never makes
 -- a still-active U1A policy transferable to another source family.
 SELECT EXISTS (
  SELECT 1 FROM atlas.governed_rulebook_versions_v1 a
  WHERE a.organization_id=p_organization_id AND a.ledger_id=p_ledger_id
    AND a.subject_entity_id=p_subject_id
    AND a.rule_status<>'retired'
    AND NOT EXISTS (
      SELECT 1 FROM atlas.governed_rulebook_versions_v1 later
      WHERE later.organization_id=a.organization_id
        AND later.ledger_id=a.ledger_id
        AND later.rule_key=a.rule_key
        AND later.rule_version>a.rule_version)
 ) INTO v_u1a_disputed;
 IF v_u1a_disputed THEN
   RETURN pg_catalog.jsonb_build_object(
     'ok',true,'contractVersion','governed_single_rulebook_authority_v1',
     'state','held_cross_source_unreconciled',
     'authoritySource','none','candidateOfferAdmissible',false,
     'policyExecutable',false,'workCreated',false,
     'subjectId',p_subject_id,'sourceRuleId',p_source_rule_id,
     'reconciliationRequired',true);
 END IF;

 -- Latest property policy is always the umbrella. Pausing or retiring it
 -- suspends all child source choices; an older active cannot reappear.
 SELECT r.* INTO v_parent FROM atlas.governed_farm_rulebook_scope_versions_v1 r
 WHERE r.organization_id=p_organization_id AND r.ledger_id=p_ledger_id
   AND r.farm_id=p_farm_id AND r.source_rule_id=p_source_rule_id
   AND r.scope_key='property'
 ORDER BY r.rule_version DESC LIMIT 1;
 IF v_parent.id IS NULL THEN
   RETURN pg_catalog.jsonb_build_object('ok',true,
    'contractVersion','governed_single_rulebook_authority_v1',
    'state','not_established','authoritySource','none',
    'candidateOfferAdmissible',false,'policyExecutable',false,
    'workCreated',false,'subjectId',p_subject_id,
    'sourceRuleId',p_source_rule_id);
 END IF;
 IF v_parent.rule_status<>'active' THEN
   RETURN pg_catalog.jsonb_build_object('ok',true,
    'contractVersion','governed_single_rulebook_authority_v1',
    'state','held_property_umbrella',
    'authoritySource','none','candidateOfferAdmissible',false,
    'policyExecutable',false,'workCreated',false,
    'subjectId',p_subject_id,'sourceRuleId',p_source_rule_id);
 END IF;

 SELECT r.* INTO v_effective
 FROM atlas.governed_farm_rulebook_scope_versions_v1 r
 WHERE r.organization_id=p_organization_id AND r.ledger_id=p_ledger_id
   AND r.farm_id=p_farm_id AND r.source_rule_id=p_source_rule_id
   AND r.scope_key IN ('property','class:'||v_object.object_type,
                      'subject:'||p_subject_id::text)
   AND NOT EXISTS (
     SELECT 1 FROM atlas.governed_farm_rulebook_scope_versions_v1 later
     WHERE later.organization_id=r.organization_id
       AND later.ledger_id=r.ledger_id AND later.farm_id=r.farm_id
       AND later.source_rule_id=r.source_rule_id
       AND later.scope_key=r.scope_key
       AND later.rule_version>r.rule_version)
 ORDER BY CASE r.scope_kind WHEN 'subject' THEN 1
     WHEN 'class' THEN 2 ELSE 3 END LIMIT 1;
 IF v_effective.id IS NULL OR v_effective.rule_status<>'active'
 THEN
   RETURN pg_catalog.jsonb_build_object('ok',true,
    'contractVersion','governed_single_rulebook_authority_v1',
    'state','held_effective_scope',
    'authoritySource','none','candidateOfferAdmissible',false,
    'policyExecutable',false,'workCreated',false,
    'subjectId',p_subject_id,'sourceRuleId',p_source_rule_id);
 END IF;


 -- This is the same original arbiter, with a separate non-admitting
 -- evidence-review outcome for a real corrective weed source. Never permit
 -- a weed source to fall through to the existing standing mowing outcome.
 SELECT EXISTS (
   SELECT 1 FROM atlas.rhythm_state s
   JOIN atlas.rhythm_rules r ON r.id=s.rhythm_rule_id
     AND r.status='active' AND r.validity_interval_seconds>0
   JOIN atlas.rhythm_bindings b ON b.id=s.rhythm_binding_id
     AND b.organization_id=s.organization_id AND b.farm_id=s.farm_id
     AND b.rhythm_rule_id=s.rhythm_rule_id AND b.active
   WHERE s.organization_id=p_organization_id AND s.farm_id=p_farm_id
     AND s.subject_id=p_subject_id AND s.rhythm_rule_id=p_source_rule_id
     AND s.subject_kind='growing_object' AND s.state<>'paused'
     AND s.rhythm_key='weed_stewardship'
        AND EXISTS(SELECT 1 FROM atlas.weed_cards c
          WHERE c.object_id=s.subject_id AND c.farm_id=s.farm_id)
 ) INTO v_corrective_source;
 SELECT EXISTS (
   SELECT 1 FROM atlas.rhythm_state s
   JOIN atlas.rhythm_rules r ON r.id=s.rhythm_rule_id
     AND r.status='active' AND r.validity_interval_seconds>0
   JOIN atlas.rhythm_bindings b ON b.id=s.rhythm_binding_id
     AND b.organization_id=s.organization_id AND b.farm_id=s.farm_id
     AND b.rhythm_rule_id=s.rhythm_rule_id AND b.active
   WHERE s.organization_id=p_organization_id AND s.farm_id=p_farm_id
     AND s.subject_id=p_subject_id AND s.rhythm_rule_id=p_source_rule_id
     AND s.subject_kind='growing_object' AND s.state<>'paused'
     AND s.rhythm_key='mowing'
        AND EXISTS(SELECT 1 FROM atlas.mowing_area_state m
          WHERE m.object_id=s.subject_id AND m.farm_id=s.farm_id
            AND m.organization_id=s.organization_id AND m.status<>'closed')
 ) INTO v_mowing_source;
 IF v_corrective_source THEN
   -- Only exact condition-only, season-free approved policy is supported.
   -- Mixed source semantics, a named season, a physical timing window,
   -- paused scopes, or either non-allowing strategy must remain held.
   IF v_mowing_source
      OR v_parent.policy->>'eligibilityMode' IS DISTINCT FROM 'condition_triggered'
      OR v_effective.policy->>'eligibilityMode' IS DISTINCT FROM 'condition_triggered'
      OR v_parent.policy->>'triggerMode' IS DISTINCT FROM 'condition_only'
      OR v_effective.policy->>'triggerMode' IS DISTINCT FROM 'condition_only'
      OR v_parent.policy->>'strategyDisposition' IS DISTINCT FROM 'allow_action'
      OR v_effective.policy->>'strategyDisposition' IS DISTINCT FROM 'allow_action'
      OR coalesce(v_parent.policy->'seasonKeys','[]'::jsonb) <> '[]'::jsonb
      OR coalesce(v_effective.policy->'seasonKeys','[]'::jsonb) <> '[]'::jsonb
      OR coalesce(v_parent.policy->>'maxObservationAgeSeconds','') !~ '^[0-9]{1,7}
 -- corrective physical conditions. A clock NEVER proves observed weeds.
 IF v_parent.policy->>'eligibilityMode'<>'standing_stewardship'
    OR v_effective.policy->>'eligibilityMode'<>'standing_stewardship'
    OR pg_catalog.jsonb_typeof(coalesce(
      v_effective.policy->'seasonKeys','[]'::jsonb))<>'array'
    OR pg_catalog.jsonb_array_length(coalesce(
      v_effective.policy->'seasonKeys','[]'::jsonb))<>0
    OR pg_catalog.jsonb_typeof(coalesce(
      v_parent.policy->'seasonKeys','[]'::jsonb))<>'array'
    OR pg_catalog.jsonb_array_length(coalesce(
      v_parent.policy->'seasonKeys','[]'::jsonb))<>0
 THEN
   RETURN pg_catalog.jsonb_build_object('ok',true,
    'contractVersion','governed_single_rulebook_authority_v1',
    'state','held_evidence_or_season',
    'authoritySource','none','candidateOfferAdmissible',false,
    'policyExecutable',false,'workCreated',false,
    'subjectId',p_subject_id,'sourceRuleId',p_source_rule_id);
 END IF;

 RETURN pg_catalog.jsonb_build_object(
   'ok',true,'contractVersion','governed_single_rulebook_authority_v1',
   'state','native_source_admitted_for_offer',
   'authoritySource','native_farm_rulebook_v1',
   'sourceRuleId',p_source_rule_id,'subjectId',p_subject_id,
   'propertyRuleVersionId',v_parent.id,
   'effectiveRuleVersionId',v_effective.id,
   'effectiveScopeKind',v_effective.scope_kind,
   'sourceOnly',true,'crossSourceUncontested',true,
   'candidateOfferAdmissible',true,'policyExecutable',false,
   'workCreated',false,'physicalConditionAsserted',false);
END;
$arbiter$;
REVOKE ALL ON FUNCTION atlas.resolve_governed_canonical_farm_rule_authority_v1(
 uuid,uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

      OR coalesce(v_effective.policy->>'maxObservationAgeSeconds','') !~ '^[0-9]{1,7}
 -- corrective physical conditions. A clock NEVER proves observed weeds.
 IF v_parent.policy->>'eligibilityMode'<>'standing_stewardship'
    OR v_effective.policy->>'eligibilityMode'<>'standing_stewardship'
    OR pg_catalog.jsonb_typeof(coalesce(
      v_effective.policy->'seasonKeys','[]'::jsonb))<>'array'
    OR pg_catalog.jsonb_array_length(coalesce(
      v_effective.policy->'seasonKeys','[]'::jsonb))<>0
    OR pg_catalog.jsonb_typeof(coalesce(
      v_parent.policy->'seasonKeys','[]'::jsonb))<>'array'
    OR pg_catalog.jsonb_array_length(coalesce(
      v_parent.policy->'seasonKeys','[]'::jsonb))<>0
 THEN
   RETURN pg_catalog.jsonb_build_object('ok',true,
    'contractVersion','governed_single_rulebook_authority_v1',
    'state','held_evidence_or_season',
    'authoritySource','none','candidateOfferAdmissible',false,
    'policyExecutable',false,'workCreated',false,
    'subjectId',p_subject_id,'sourceRuleId',p_source_rule_id);
 END IF;

 RETURN pg_catalog.jsonb_build_object(
   'ok',true,'contractVersion','governed_single_rulebook_authority_v1',
   'state','native_source_admitted_for_offer',
   'authoritySource','native_farm_rulebook_v1',
   'sourceRuleId',p_source_rule_id,'subjectId',p_subject_id,
   'propertyRuleVersionId',v_parent.id,
   'effectiveRuleVersionId',v_effective.id,
   'effectiveScopeKind',v_effective.scope_kind,
   'sourceOnly',true,'crossSourceUncontested',true,
   'candidateOfferAdmissible',true,'policyExecutable',false,
   'workCreated',false,'physicalConditionAsserted',false);
END;
$arbiter$;
REVOKE ALL ON FUNCTION atlas.resolve_governed_canonical_farm_rule_authority_v1(
 uuid,uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

   THEN
     RETURN pg_catalog.jsonb_build_object('ok',true,
       'contractVersion','governed_single_rulebook_authority_v1',
       'state','held_corrective_policy_or_season','authoritySource','none',
       'candidateOfferAdmissible',false,'policyExecutable',false,'workCreated',false);
   END IF;
   IF (v_parent.policy->>'maxObservationAgeSeconds')::integer NOT BETWEEN 60 AND 2592000
      OR (v_effective.policy->>'maxObservationAgeSeconds')::integer NOT BETWEEN 60 AND 2592000
   THEN
     RETURN pg_catalog.jsonb_build_object('ok',true,
       'state','held_corrective_policy_or_season','candidateOfferAdmissible',false,
       'policyExecutable',false,'workCreated',false);
   END IF;
   RETURN pg_catalog.jsonb_build_object('ok',true,
     'contractVersion','governed_single_rulebook_authority_v1',
     'state','native_corrective_policy_requires_evidence',
     'authoritySource','native_farm_rulebook_v1',
     'sourceRuleId',p_source_rule_id,'subjectId',p_subject_id,
     'propertyRuleVersionId',v_parent.id,
     'effectiveRuleVersionId',v_effective.id,
     'effectiveScopeKind',v_effective.scope_kind,
     'maxObservationAgeSeconds',least(
       (v_parent.policy->>'maxObservationAgeSeconds')::integer,
       (v_effective.policy->>'maxObservationAgeSeconds')::integer),
     'sourceOnly',true,'crossSourceUncontested',true,
     'candidateOfferAdmissible',false,'policyExecutable',false,
     'workCreated',false,'physicalConditionAsserted',false);
 END IF;
 IF NOT v_mowing_source THEN
   RETURN pg_catalog.jsonb_build_object('ok',false,'state','native_source_unavailable',
     'candidateOfferAdmissible',false,'policyExecutable',false);
 END IF;

 -- Option C's first standing adapter does not resolve named seasons or
 -- corrective physical conditions. A clock NEVER proves observed weeds.
 IF v_parent.policy->>'eligibilityMode'<>'standing_stewardship'
    OR v_effective.policy->>'eligibilityMode'<>'standing_stewardship'
    OR pg_catalog.jsonb_typeof(coalesce(
      v_effective.policy->'seasonKeys','[]'::jsonb))<>'array'
    OR pg_catalog.jsonb_array_length(coalesce(
      v_effective.policy->'seasonKeys','[]'::jsonb))<>0
    OR pg_catalog.jsonb_typeof(coalesce(
      v_parent.policy->'seasonKeys','[]'::jsonb))<>'array'
    OR pg_catalog.jsonb_array_length(coalesce(
      v_parent.policy->'seasonKeys','[]'::jsonb))<>0
 THEN
   RETURN pg_catalog.jsonb_build_object('ok',true,
    'contractVersion','governed_single_rulebook_authority_v1',
    'state','held_evidence_or_season',
    'authoritySource','none','candidateOfferAdmissible',false,
    'policyExecutable',false,'workCreated',false,
    'subjectId',p_subject_id,'sourceRuleId',p_source_rule_id);
 END IF;

 RETURN pg_catalog.jsonb_build_object(
   'ok',true,'contractVersion','governed_single_rulebook_authority_v1',
   'state','native_source_admitted_for_offer',
   'authoritySource','native_farm_rulebook_v1',
   'sourceRuleId',p_source_rule_id,'subjectId',p_subject_id,
   'propertyRuleVersionId',v_parent.id,
   'effectiveRuleVersionId',v_effective.id,
   'effectiveScopeKind',v_effective.scope_kind,
   'sourceOnly',true,'crossSourceUncontested',true,
   'candidateOfferAdmissible',true,'policyExecutable',false,
   'workCreated',false,'physicalConditionAsserted',false);
END;
$arbiter$;
REVOKE ALL ON FUNCTION atlas.resolve_governed_canonical_farm_rule_authority_v1(
 uuid,uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;


-- Exact root-only corrective readiness evidence receipt. No offer, admission,
-- requirement, relationship, observation, assignment, result, or Work write.
-- This private source adapter is NOT a second policy arbiter: it consumes
-- the exact current property/effective rule versions of the existing one.
-- The downstream Work's existing typed acts_on context and active resolves
-- link must already exist; no source IDs are translated from legacy Tasks.
CREATE FUNCTION atlas.review_corrective_readiness_evidence_held_v1(
 p_organization_id uuid,p_ledger_id uuid,p_farm_id uuid,p_rhythm_state_id uuid,
 p_requirement_id uuid,p_downstream_work_item_id uuid
) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO ''
AS $readiness$
DECLARE
 v_actor uuid;
 v_state atlas.rhythm_state%ROWTYPE;
 v_policy jsonb;
 v_current atlas.care_current_state%ROWTYPE;
 v_obs atlas.care_observation_events%ROWTYPE;
 v_last_satisfied timestamptz;
 v_status text:='source_unavailable';
 v_age integer;
 v_today date;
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
   AND e.metadata->>'ledgerId'=p_ledger_id::text;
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
   -- Reuse the existing native strategy predicate; do not invent a seasonal
   -- window. UTC day boundary is conservatively held unless the observation
   -- and current UTC dates agree with the policy's local day in later assembly.
   -- For this non-admitting receipt require the strategy on both dates.
   IF coalesce(v_obs.condition_state,'') NOT IN ('medium_pressure','heavy')
      OR NOT coalesce(atlas.care_strategy_allows_ordinary_weeding_v1(
          v_state.subject_id,(v_obs.observed_at AT TIME ZONE 'UTC')::date),false)
      OR NOT coalesce(atlas.care_strategy_allows_ordinary_weeding_v1(
          v_state.subject_id,(pg_catalog.now() AT TIME ZONE 'UTC')::date),false)
   THEN v_status:='physical_condition_or_strategy_not_qualified';
   ELSIF EXISTS(SELECT 1 FROM atlas.work_items w
       WHERE w.organization_id=p_organization_id
         AND w.source_object_type='rhythm_state'
         AND w.source_object_id=v_state.id AND w.work_state='open')
   THEN v_status:='existing_original_work_requires_reconciliation';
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
$readiness$;
REVOKE ALL ON FUNCTION atlas.review_corrective_readiness_evidence_held_v1(
 uuid,uuid,uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
