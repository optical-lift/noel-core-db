-- HELD source only; prerequisite exact R01 governance/observation and U1B.
-- One bounded physical-source reader, never a Work writer or public route.
-- No old Weed Card condition, due date, or client assertion supplies evidence.
CREATE FUNCTION atlas.governed_prework_observed_weed_basis_v1(
 p_org uuid,p_ledger uuid,p_farm uuid,p_rule uuid,p_candidate uuid,
 p_property_version uuid,p_effective_version uuid
) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO ''
AS $basis$
DECLARE
 s atlas.rhythm_state%ROWTYPE;
 r atlas.rhythm_rules%ROWTYPE;
 g atlas.continuing_work_source_governance_events_v1%ROWTYPE;
 sc atlas.company_work_standing_assignment_scopes%ROWTYPE;
 c atlas.care_current_state%ROWTYPE;
 e atlas.care_observation_events%ROWTYPE;
 pv atlas.governed_farm_rulebook_scope_versions_v1%ROWTYPE;
 ev atlas.governed_farm_rulebook_scope_versions_v1%ROWTYPE;
 age_seconds integer;
 today date;
 window_at timestamptz;
 last_satisfied timestamptz;
BEGIN
 SELECT * INTO s FROM atlas.rhythm_state
 WHERE id=p_candidate AND organization_id=p_org AND farm_id=p_farm
   AND rhythm_rule_id=p_rule AND subject_kind='growing_object'
   AND rhythm_key='weed_stewardship' AND state<>'paused';
 IF s.id IS NULL THEN RETURN NULL; END IF;
 SELECT rr.* INTO r FROM atlas.rhythm_rules rr
 JOIN atlas.rhythm_bindings b ON b.rhythm_rule_id=rr.id
 WHERE rr.id=p_rule AND rr.status='active' AND rr.validity_interval_seconds>0
   AND b.id=s.rhythm_binding_id AND b.organization_id=p_org
   AND b.farm_id=p_farm AND b.active;
 IF r.id IS NULL OR NOT EXISTS(
   SELECT 1 FROM atlas.weed_cards wc
   JOIN atlas.growing_objects obj ON obj.id=wc.object_id AND obj.farm_id=wc.farm_id
   JOIN reality.entities ent ON ent.id=obj.id AND ent.identity_state='canonical'
     AND ent.entity_kind='growing_object' AND ent.metadata->>'subjectDomain'='spatial'
   JOIN atlas.farms f ON f.id=wc.farm_id AND f.organization_id=p_org AND f.status='active'
   JOIN atlas.farm_crop_ledger_custody_v1 fc ON fc.farm_id=f.id AND fc.ledger_id=p_ledger
     AND fc.custody_state='active' AND fc.ended_at IS NULL
   JOIN atlas.ledger_organization_participations lp ON lp.organization_id=p_org
     AND lp.ledger_id=p_ledger AND lp.status='active' AND lp.ended_at IS NULL
     AND lp.participation_kind='governing' AND lp.is_compatibility_primary
   WHERE wc.object_id=s.subject_id AND wc.farm_id=p_farm)
 THEN RETURN NULL; END IF;
 SELECT * INTO pv FROM atlas.governed_farm_rulebook_scope_versions_v1
 WHERE id=p_property_version AND organization_id=p_org AND ledger_id=p_ledger
   AND farm_id=p_farm AND source_rule_id=p_rule AND scope_key='property'
   AND rule_status='active';
 SELECT * INTO ev FROM atlas.governed_farm_rulebook_scope_versions_v1
 WHERE id=p_effective_version AND organization_id=p_org AND ledger_id=p_ledger
   AND farm_id=p_farm AND source_rule_id=p_rule AND rule_status='active'
   AND scope_key IN ('property','subject:'||s.subject_id::text,
     'class:'||(SELECT object_type FROM atlas.growing_objects WHERE id=s.subject_id));
 IF pv.id IS NULL OR ev.id IS NULL
 OR EXISTS(SELECT 1 FROM (VALUES(pv.policy),(ev.policy)) x(policy)
     WHERE policy->>'eligibilityMode' IS DISTINCT FROM 'condition_triggered'
       OR policy->>'triggerMode' IS DISTINCT FROM 'condition_and_window'
       OR policy->>'strategyDisposition' IS DISTINCT FROM 'allow_action'
       OR coalesce(policy->>'maxObservationAgeSeconds','') !~ '^[0-9]{1,7}$'
       OR coalesce(policy->'seasonKeys','[]'::jsonb) IS DISTINCT FROM '[]'::jsonb)
 THEN RETURN NULL; END IF;
 IF (pv.policy->>'maxObservationAgeSeconds')::integer NOT BETWEEN 60 AND 2592000
 OR (ev.policy->>'maxObservationAgeSeconds')::integer NOT BETWEEN 60 AND 2592000
 THEN RETURN NULL; END IF;
 SELECT * INTO g FROM atlas.continuing_work_source_governance_events_v1
 WHERE organization_id=p_org AND ledger_id=p_ledger
   AND source_kind='rhythm_state' AND source_id=s.id
 ORDER BY recorded_at DESC,id DESC LIMIT 1;
 IF g.id IS NULL OR g.authorization_method<>'standing_source_observed'
    OR g.worker_visibility<>'eligible_disclosed' THEN RETURN NULL; END IF;
 SELECT * INTO sc FROM atlas.company_work_standing_assignment_scopes
 WHERE id=g.worker_scope_id AND organization_id=p_org AND ledger_id=p_ledger
   AND scope_state='active' AND worker_membership_id IS NULL
   AND coverage_mode='ledger_all_work' AND proposed_by_person_id=g.decided_by_person_id
   AND accepted_by_person_id=worker_person_id AND accepted_at IS NOT NULL
   AND (valid_until IS NULL OR valid_until>now());
 IF sc.id IS NULL OR NOT atlas.person_has_native_ledger_connection_v1(p_org,p_ledger,sc.worker_person_id)
 OR NOT coalesce(atlas.has_current_subject_disclosure_v1(p_ledger,sc.worker_person_id,
    'spatial','growing_object',s.subject_id,'identity'),false)
 OR NOT coalesce(atlas.has_current_subject_disclosure_v1(p_ledger,sc.worker_person_id,
    'spatial','growing_object',s.subject_id,'condition'),false)
 THEN RETURN NULL; END IF;
 age_seconds:=least(g.observation_max_age_seconds,
    (pv.policy->>'maxObservationAgeSeconds')::integer,
    (ev.policy->>'maxObservationAgeSeconds')::integer);
 today:=(now() AT TIME ZONE coalesce(nullif(r.metadata->>'timezoneName',''),'UTC'))::date;
 window_at:=CASE g.eligibility_window WHEN 'warning' THEN s.warning_at ELSE s.due_at END;
 IF window_at IS NULL OR window_at>now()
    OR NOT coalesce(atlas.care_strategy_allows_ordinary_weeding_v1(s.subject_id,today),false)
 THEN RETURN NULL; END IF;
 SELECT sat.satisfied_at INTO last_satisfied FROM atlas.rhythm_satisfactions sat
 WHERE sat.id=s.last_qualifying_satisfaction_id AND sat.rhythm_state_id=s.id;
 SELECT * INTO c FROM atlas.care_current_state
 WHERE scope_kind='farm' AND scope_id=p_farm AND subject_domain='farm'
 AND subject_kind='growing_object' AND subject_id=s.subject_id::text;
 SELECT * INTO e FROM atlas.care_observation_events
 WHERE id=c.last_observation_id AND scope_kind='farm' AND scope_id=p_farm
   AND subject_domain='farm' AND subject_kind='growing_object'
   AND subject_id=s.subject_id::text AND source_kind='standing_care_person_observation'
   AND inferred_from_clock=false AND observed_by_user_id IS NOT NULL
   AND metadata->>'rhythmStateId'=s.id::text AND metadata->>'ledgerId'=p_ledger::text
   AND metadata->>'workerPersonId'=sc.worker_person_id::text
   AND metadata->>'governanceEventId'=g.id::text
   AND observed_at>=g.recorded_at AND observed_at<=now()
   AND observed_at>=now()-age_seconds*interval '1 second'
   AND observed_at>coalesce(last_satisfied,'-infinity'::timestamptz)
   -- Narrow first corrective cohort. Inspection/readable is not correction.
   AND condition_state IN ('medium_pressure','heavy')
   AND EXISTS(SELECT 1 FROM reality.auth_person_bindings ap
     WHERE ap.auth_user_id=observed_by_user_id AND ap.person_entity_id=sc.worker_person_id
       AND ap.binding_state='active' AND ap.retired_at IS NULL);
 IF c.id IS NULL OR e.id IS NULL
 OR c.last_observed_at IS DISTINCT FROM e.observed_at
 OR c.condition_state IS DISTINCT FROM e.condition_state
 THEN RETURN NULL; END IF;
 RETURN jsonb_build_object('observationId',e.id,'observedAt',e.observed_at,
  'condition',e.condition_state,'governanceEventId',g.id,
  'standingScopeId',sc.id,'observedByPersonId',sc.worker_person_id,
  'sourceCandidateId',s.id,'propertyRuleVersionId',pv.id,
  'effectiveRuleVersionId',ev.id,'maximumAgeSeconds',age_seconds);
END;
$basis$;
REVOKE ALL ON FUNCTION atlas.governed_prework_observed_weed_basis_v1(
 uuid,uuid,uuid,uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

-- Match the existing signed observation and source-policy writer locks.
-- Lock the exact projection pointer before revalidating a frozen basis.
-- No mutation, no alternative authority.
CREATE FUNCTION atlas.lock_governed_prework_weed_basis_v1(
 p_org uuid,p_ledger uuid,p_farm uuid,p_candidate uuid,p_subject uuid
) RETURNS void LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO ''
AS $lock$
BEGIN
 PERFORM pg_advisory_xact_lock(hashtextextended(
   'atlas.continuing-source-policy:'||p_org||':'||p_ledger||':'||p_candidate,0));
 PERFORM pg_advisory_xact_lock(hashtextextended(
   'atlas.standing-physical-observation:'||p_org||':'||p_candidate,0));
 PERFORM 1 FROM atlas.care_current_state c
 WHERE c.scope_kind='farm' AND c.scope_id=p_farm AND c.subject_domain='farm'
   AND c.subject_kind='growing_object' AND c.subject_id=p_subject::text FOR SHARE;
END;
$lock$;
REVOKE ALL ON FUNCTION atlas.lock_governed_prework_weed_basis_v1(uuid,uuid,uuid,uuid,uuid)
 FROM PUBLIC,anon,authenticated,service_role;
