-- Held follow-on alternative to #3386 candidate; do not apply both.
-- Exact frozen #3386 base implementation plus explicit historical dependency admission.
-- HELD SOURCE CANDIDATE ONLY. Not a numbered migration or release.
-- Preserve all existing legacy context requirements. New original children
-- must prove exact native decomposition decision, current farm custody,
-- parent Work relevance and signed governor. No grant or disclosure change.
BEGIN;
DO $preimages$
BEGIN
  IF md5(pg_get_functiondef('atlas.guard_work_growing_object_context_v1()'::regprocedure)) IS DISTINCT FROM '2c7de5ef8fa2519a5afec4feecf28f4a' THEN
    RAISE EXCEPTION 'Exact preimage mismatch: guard_work_growing_object_context_v1';
  END IF;
  IF md5(pg_get_functiondef('atlas.split_original_canonical_work_owner_self_api_v1(uuid,uuid,uuid,jsonb,uuid,text)'::regprocedure)) IS DISTINCT FROM '7481966f13ace7e40aa9b2a51f91a309' THEN
    RAISE EXCEPTION 'Exact preimage mismatch: split_original_canonical_work_owner_self_api_v1';
  END IF;
  IF md5(pg_get_functiondef('atlas.owner_original_subject_choices_for_work_self_api_v1(uuid,uuid,uuid,integer,uuid)'::regprocedure)) IS DISTINCT FROM 'fd90b512cd44bccc76410860381c911c' THEN
    RAISE EXCEPTION 'Exact preimage mismatch: owner_original_subject_choices_for_work_self_api_v1';
  END IF;
END;
$preimages$;

CREATE OR REPLACE FUNCTION atlas.guard_work_growing_object_context_v1()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_ledger uuid;
  v_decider uuid;
BEGIN
  IF NEW.subject_domain<>'spatial'
     OR NEW.subject_kind<>'growing_object'
  THEN
    RETURN NEW;
  END IF;

  -- Native decomposition is a newly established original, not a fabricated
  -- legacy Task link. Admit only the exact source-owned decision/member pair.
  -- This branch is INSERT-only and conveys no disclosure or responsibility.
  IF NEW.provenance->>'source'='original_work_decomposition' THEN
    IF TG_OP<>'INSERT' OR auth.uid() IS NULL
       OR atlas.current_principal_id_v1() IS NULL
       OR NEW.organization_id IS NULL OR NEW.household_id IS NOT NULL
       OR NEW.created_by_membership_id IS NOT NULL
       OR NEW.relation_kind IS DISTINCT FROM 'acts_on'
       OR NEW.metadata IS DISTINCT FROM '{"confersAccess":false,"createsWork":false}'::jsonb
    THEN
      RAISE EXCEPTION 'Exact native decomposition context required' USING ERRCODE='42501';
    END IF;
    SELECT grp.authorized_ledger_id,grp.decided_by_person_id
      INTO v_ledger,v_decider
    FROM atlas.work_decomposition_members m
    JOIN atlas.work_decomposition_groups grp ON grp.id=m.group_id
    JOIN atlas.work_items child ON child.id=m.child_work_item_id
    JOIN atlas.work_items parent ON parent.id=grp.parent_work_item_id
    JOIN atlas.growing_objects obj ON obj.id=m.subject_id
    JOIN atlas.farms farm ON farm.id=obj.farm_id
    JOIN atlas.farm_crop_ledger_custody_v1 custody
      ON custody.farm_id=farm.id AND custody.ledger_id=grp.authorized_ledger_id
      AND custody.authority_domain='farm_crop_operations'
      AND custody.custody_state='active' AND custody.ended_at IS NULL
    WHERE m.child_work_item_id=NEW.work_item_id
      AND m.subject_domain=NEW.subject_domain AND m.subject_kind=NEW.subject_kind
      AND m.subject_id=NEW.subject_id AND obj.object_type='bed'
      AND child.organization_id=NEW.organization_id
      AND parent.organization_id=NEW.organization_id
      AND farm.organization_id=NEW.organization_id
      AND child.household_id IS NULL AND parent.household_id IS NULL
      AND child.source_object_type='work_decomposition'
      AND child.source_object_id=parent.id
      AND child.work_state='open' AND parent.work_state='open'
      AND child.metadata->>'canonicalWorkDecompositionGroupId'=grp.id::text
      AND child.metadata->>'originalParentWorkItemId'=parent.id::text
      AND child.metadata->>'partOrdinal'=m.part_ordinal::text
      AND child.metadata->>'notAnAssignment'='true'
      AND (parent.organization_unit_id IS NULL OR parent.organization_unit_id=farm.organization_unit_id)
      AND child.organization_unit_id IS NOT DISTINCT FROM farm.organization_unit_id
      AND NEW.provenance->>'parentWorkItemId'=parent.id::text
      AND NEW.provenance->>'decisionId'=grp.id::text
      AND NEW.provenance->>'nativeLedgerId'=grp.authorized_ledger_id::text
      AND atlas.work_prerequisite_ledger_scope_v1(NEW.organization_id,grp.authorized_ledger_id,parent.id)
      AND NOT EXISTS (SELECT 1 FROM atlas.work_allocations a WHERE a.work_item_id=child.id)
      AND NOT EXISTS (SELECT 1 FROM atlas.work_execution_plans p WHERE p.work_item_id=child.id)
      AND NOT EXISTS (SELECT 1 FROM atlas.work_item_context_links l WHERE l.work_item_id=child.id)
    FOR SHARE OF custody,farm,obj;
    IF NOT FOUND OR v_ledger IS NULL OR v_decider IS NULL THEN
      RAISE EXCEPTION 'Native decomposition source and exact farm custody unproven' USING ERRCODE='42501';
    END IF;
    IF atlas.company_work_native_ledger_owner_self_v1(NEW.organization_id,v_ledger) IS DISTINCT FROM v_decider
       OR NOT coalesce(atlas.principal_has_ledger_authority_v1(atlas.current_principal_id_v1(),v_ledger),false)
    THEN
      RAISE EXCEPTION 'Exact native decomposition governor required' USING ERRCODE='42501';
    END IF;
    RETURN NEW;
  END IF;

  -- An established work link does not automatically authorize reading it.
  -- This source-owned path requires a current exact-Ledger governor and
  -- separately verified real Work/farm/physical source at every creation.
  IF auth.uid() IS NULL
     OR atlas.current_principal_id_v1() IS NULL
     OR coalesce(NEW.provenance->>'humanConfirmed','false')<>'true'
     OR coalesce(NEW.provenance->>'reviewedObjectKey','')=''
     OR coalesce(NEW.provenance->>'reviewedWorkStableKey','')=''
     OR coalesce(NEW.metadata->>'confersAccess','false')='true'
     OR coalesce(NEW.metadata->>'createsWork','false')='true'
  THEN
    RAISE EXCEPTION 'governed work-context establishment required'
      USING ERRCODE='42501';
  END IF;

  BEGIN
    v_ledger := (NEW.provenance->>'nativeLedgerId')::uuid;
  EXCEPTION WHEN invalid_text_representation THEN
    RAISE EXCEPTION 'invalid native Ledger proof'
      USING ERRCODE='42501';
  END;
  IF v_ledger IS NULL
     OR NOT atlas.principal_has_ledger_authority_v1(
       atlas.current_principal_id_v1(), v_ledger
     )
  THEN
    RAISE EXCEPTION 'exact Ledger governor required'
      USING ERRCODE='42501';
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM atlas.work_items w
    JOIN atlas.tasks t
      ON t.id=w.source_object_id
     AND w.source_object_type IN ('legacy_task','legacy_task_slice')
    JOIN atlas.growing_objects g
      ON g.id=NEW.subject_id
    JOIN atlas.farms f
      ON f.id=g.farm_id AND f.id=t.farm_id
    JOIN atlas.farm_crop_ledger_custody_v1 custody
      ON custody.farm_id=f.id
     AND custody.ledger_id=v_ledger
     AND custody.custody_state='active'
     AND custody.ended_at IS NULL
    JOIN atlas.ledger_organization_participations lop
      ON lop.organization_id=w.organization_id
     AND lop.organization_id=f.organization_id
     AND lop.ledger_id=v_ledger
     AND lop.status='active' AND lop.ended_at IS NULL
     AND lop.participation_kind IN ('governing','operating')
    JOIN ledger.ledgers nl
      ON nl.id=lop.ledger_id
     AND nl.ledger_state='active' AND nl.retired_at IS NULL
    WHERE w.id=NEW.work_item_id
      AND w.organization_id=NEW.organization_id
      AND f.organization_unit_id=w.organization_unit_id
      AND t.zone_id=g.zone_id
      AND g.object_type='bed'
      AND w.work_state IN ('open','in_progress')
      AND g.stable_key=NEW.provenance->>'reviewedObjectKey'
      AND w.stable_key=NEW.provenance->>'reviewedWorkStableKey'
      AND t.id::text=NEW.provenance->>'originalTaskId'
      AND EXISTS (
        SELECT 1 FROM atlas.work_allocations a
        WHERE a.work_item_id=w.id AND a.state='active'
      )
      AND (
        w.source_object_type<>'legacy_task_slice'
        OR EXISTS (
          SELECT 1
          FROM atlas.company_work_legacy_slice_contract_provenance_v1 src
          WHERE src.work_item_id=w.id AND src.source_task_id=t.id
        )
      )
  ) THEN
    RAISE EXCEPTION 'physical Work source and exact Ledger custody unproven'
      USING ERRCODE='42501';
  END IF;
  RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION atlas.split_original_canonical_work_owner_self_api_v1(p_organization_id uuid, p_ledger_id uuid, p_parent_work_item_id uuid, p_parts jsonb, p_action_id uuid, p_decision_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
 v_owner uuid;
 v_parent atlas.work_items%rowtype;
 v_group atlas.work_decomposition_groups%rowtype;
 v_part jsonb;
 v_subject_domain text;
 v_subject_kind text;
 v_subject_id uuid;
 v_title text;
 v_instructions text;
 v_result_contract text;
 v_child uuid;
 v_unit uuid;
 v_ordinal integer:=0;
 v_fingerprint text;
 v_children jsonb:='[]'::jsonb;
 v_count integer;
 v_impact jsonb;
 v_historical boolean:=false;
 v_requirement atlas.work_requirements%ROWTYPE;
 v_resolver atlas.work_requirement_links%ROWTYPE;
 v_source_task atlas.tasks%ROWTYPE;
 v_source_occurrence atlas.planned_work_occurrences%ROWTYPE;
BEGIN
 IF p_organization_id IS NULL OR p_ledger_id IS NULL OR
    p_parent_work_item_id IS NULL OR p_action_id IS NULL OR
    jsonb_typeof(p_parts) IS DISTINCT FROM 'array' OR
    jsonb_array_length(p_parts) NOT BETWEEN 2 AND 12 OR
    length(btrim(coalesce(p_decision_reason,''))) NOT BETWEEN 12 AND 1600 THEN
   RAISE EXCEPTION 'Exact original Work, parts, action and decision required.' USING ERRCODE='22023';
 END IF;
 v_owner:=atlas.company_work_native_ledger_owner_self_v1(p_organization_id,p_ledger_id);
 -- Serializes retries and competing decompositions of the SAME original ID.
 PERFORM pg_advisory_xact_lock(hashtextextended(
   'atlas.work.decomposition:'||p_parent_work_item_id::text,0));
 SELECT * INTO v_parent FROM atlas.work_items
  WHERE id=p_parent_work_item_id AND organization_id=p_organization_id FOR UPDATE;
 IF v_parent.id IS NULL THEN
   RAISE EXCEPTION 'Original Work unavailable on governed Ledger.' USING ERRCODE='42501';
 END IF;
 IF NOT EXISTS (
   SELECT 1 FROM atlas.company_work_native_ledger_relevance rel
    WHERE rel.work_item_id=v_parent.id AND rel.organization_id=p_organization_id
      AND rel.ledger_id=p_ledger_id AND rel.attribution_state='active'
 ) THEN
   RAISE EXCEPTION 'Work lacks established relevance to governed Ledger.' USING ERRCODE='42501';
 END IF;
 IF NOT atlas.work_prerequisite_ledger_scope_v1(p_organization_id,p_ledger_id,v_parent.id)
    OR v_parent.household_id IS NOT NULL THEN
   RAISE EXCEPTION 'Exact original institutional Work scope required' USING ERRCODE='42501';
 END IF;
 v_fingerprint:=md5(p_parts::text||'|'||btrim(p_decision_reason));
 SELECT * INTO v_group FROM atlas.work_decomposition_groups
  WHERE parent_work_item_id=v_parent.id;
 IF v_group.id IS NOT NULL THEN
   IF v_group.authorized_ledger_id IS DISTINCT FROM p_ledger_id OR
      v_group.action_id IS DISTINCT FROM p_action_id OR
      v_group.source_fingerprint IS DISTINCT FROM v_fingerprint THEN
     RAISE EXCEPTION 'Work was already decomposed by a different decision.' USING ERRCODE='23505';
   END IF;
   IF EXISTS (
     SELECT 1 FROM atlas.work_decomposition_members m
     WHERE m.group_id=v_group.id AND m.subject_domain='spatial'
       AND m.subject_kind='growing_object'
       AND NOT EXISTS (
         SELECT 1 FROM atlas.growing_objects obj JOIN atlas.farms f ON f.id=obj.farm_id
         JOIN atlas.farm_crop_ledger_custody_v1 c ON c.farm_id=f.id
         WHERE obj.id=m.subject_id AND obj.object_type='bed'
           AND f.organization_id=p_organization_id
           AND c.ledger_id=p_ledger_id AND c.authority_domain='farm_crop_operations'
           AND c.custody_state='active' AND c.ended_at IS NULL
           AND (v_parent.organization_unit_id IS NULL OR v_parent.organization_unit_id=f.organization_unit_id)
       )
   ) THEN
     RAISE EXCEPTION 'Original decomposition physical custody no longer current' USING ERRCODE='42501';
   END IF;
   SELECT coalesce(jsonb_agg(jsonb_build_object(
      'workItemId',m.child_work_item_id,'resultContractKey',(
         SELECT w.result_contract_key FROM atlas.work_items w WHERE w.id=m.child_work_item_id
       ),'subjectDomain',m.subject_domain,
      'subjectKind',m.subject_kind,'subjectId',m.subject_id)
     ORDER BY m.part_ordinal),'[]'::jsonb) INTO v_children
     FROM atlas.work_decomposition_members m WHERE m.group_id=v_group.id;
   RETURN jsonb_build_object('ok',true,'contractVersion','original_canonical_work_decomposition_v1',
     'parentWorkItemId',v_parent.id,'decompositionId',v_group.id,'children',v_children,
     'idempotent',true,'parentHistoryPreserved',true,'childrenUnassigned',true);
 END IF;
 IF v_parent.work_state<>'open' THEN
   RAISE EXCEPTION 'Original Work must be open and current before decomposition.' USING ERRCODE='23514';
 END IF;
 -- Do not strand a Requirement, offer, relation, time contract, Result or
 -- independently executable carrier. This is not a generic retirement RPC.
 v_impact:=atlas.company_work_retirement_dependency_snapshot_v1(v_parent.id);
 IF jsonb_array_length(v_impact->'relations')<>0
    OR jsonb_array_length(v_impact->'pendingOfferIds')<>0
    OR jsonb_array_length(v_impact->'projectionIds')<>0
    OR jsonb_array_length(v_impact->'executionResultIds')<>0
    OR jsonb_array_length(v_impact->'activeTimeContractIds')<>0
    OR jsonb_array_length(v_impact->'automaticUnwind'->'activeAdapterIds')<>0
 THEN RAISE EXCEPTION 'Original Work dependencies require separate reconciliation' USING ERRCODE='23514'; END IF;
 v_historical:=coalesce(v_parent.source_object_type='legacy_task_slice',false)
    AND jsonb_array_length(v_impact->'requirements')=1;
 IF v_parent.source_object_type IN ('legacy_task','legacy_task_slice') AND NOT v_historical
 THEN RAISE EXCEPTION 'Historical source requires exact governed current-Need reconciliation' USING ERRCODE='23514'; END IF;
 IF NOT v_historical AND jsonb_array_length(v_impact->'requirements')<>0
 THEN RAISE EXCEPTION 'Requirement-bearing Work needs explicit reconciliation' USING ERRCODE='23514'; END IF;
 IF v_historical THEN
   -- Existing legacy source must be retired through its own source authority.
   -- Do not invoke a farm-wide release sweep here; no trigger bypass.
   SELECT * INTO v_source_task FROM atlas.tasks t
    WHERE t.id=v_parent.source_object_id AND t.organization_id=p_organization_id
    FOR UPDATE;
   IF v_source_task.id IS NULL OR v_source_task.status<>'archived'
      OR v_source_task.completed_at IS NOT NULL
      OR v_source_task.planned_occurrence_id IS NULL
   THEN RAISE EXCEPTION 'Retire exact legacy execution source before historical split' USING ERRCODE='23514'; END IF;
   SELECT * INTO v_source_occurrence FROM atlas.planned_work_occurrences o
    WHERE o.id=v_source_task.planned_occurrence_id
      AND o.farm_id=v_source_task.farm_id
      AND o.released_task_id=v_source_task.id FOR UPDATE;
   IF v_source_occurrence.id IS NULL OR v_source_occurrence.state<>'cancelled'
      OR EXISTS(SELECT 1 FROM atlas.tasks t WHERE t.parent_task_id=v_source_task.id
           OR t.metadata->>'parent_task_id'=v_source_task.id::text)
      OR EXISTS(SELECT 1 FROM atlas.work_execution_adapters a
           WHERE a.state='active' AND (a.task_id=v_source_task.id
             OR a.planned_occurrence_id=v_source_occurrence.id))
      OR EXISTS(SELECT 1 FROM atlas.task_release_queue_items q
           WHERE q.planned_occurrence_id=v_source_occurrence.id OR q.task_id=v_source_task.id)
      OR EXISTS(SELECT 1 FROM atlas.work_items w WHERE w.organization_id=p_organization_id
           AND w.source_object_id=v_source_task.id AND w.id<>v_parent.id
           AND w.work_state IN ('open','in_progress'))
      OR NOT EXISTS(SELECT 1 FROM atlas.company_work_legacy_slice_contract_provenance_v1 p
           WHERE p.organization_id=p_organization_id AND p.work_item_id=v_parent.id
             AND p.source_task_id=v_source_task.id AND p.work_stable_key=v_parent.stable_key)
   THEN RAISE EXCEPTION 'Exact retired legacy leaf and source provenance required' USING ERRCODE='23514'; END IF;
   SELECT * INTO v_resolver FROM atlas.work_requirement_links l
    WHERE l.work_item_id=v_parent.id AND l.organization_id=p_organization_id
      AND l.active AND l.link_role='resolves' FOR UPDATE;
   SELECT * INTO v_requirement FROM atlas.work_requirements r
    WHERE r.id=v_resolver.requirement_id AND r.organization_id=p_organization_id
      AND r.state='active' AND r.satisfied_at IS NULL AND r.cancelled_at IS NULL
      AND r.source_object_type='legacy_task' AND r.source_object_id=v_source_task.id
      AND r.organization_unit_id IS NOT DISTINCT FROM v_parent.organization_unit_id
    FOR UPDATE;
   IF v_resolver.id IS NULL OR v_requirement.id IS NULL
      OR EXISTS(SELECT 1 FROM atlas.work_requirement_links l
           WHERE l.requirement_id=v_requirement.id AND l.active AND l.id<>v_resolver.id)
      OR EXISTS(SELECT 1 FROM atlas.work_allocations a
           WHERE a.work_item_id=v_parent.id AND a.state='active'
             AND (a.allocation_role<>'responsible' OR a.establishment_basis_kind IS DISTINCT FROM 'self_adoption'
                  OR a.assignee_canonical_person_id IS NOT NULL))
      OR (SELECT count(*) FROM atlas.work_allocations a
          WHERE a.work_item_id=v_parent.id AND a.state='active')>1
      OR EXISTS(SELECT 1 FROM atlas.work_execution_plans p
           WHERE p.work_item_id=v_parent.id AND p.plan_state IN ('active','needs_replan')
             AND NOT EXISTS(SELECT 1 FROM atlas.work_allocations a
                WHERE a.id=p.responsible_allocation_id AND a.work_item_id=v_parent.id
                  AND a.state='active' AND a.establishment_basis_kind='self_adoption'))
   THEN RAISE EXCEPTION 'Exact historical resolver and responsibility custody required' USING ERRCODE='23514'; END IF;
   -- Each independently confirmed current Need must match the exact old
   -- reviewed physical link set. No invented Bed, no new authority inferred.
   IF jsonb_array_length(p_parts)<>(SELECT count(*) FROM atlas.work_item_context_links l
        WHERE l.work_item_id=v_parent.id)
      OR EXISTS(SELECT 1 FROM jsonb_array_elements(p_parts) q
        WHERE q.value->'confirmPresentNeed' IS DISTINCT FROM 'true'::jsonb
           OR q.value->>'historicalRequirementId' IS DISTINCT FROM v_requirement.id::text
           OR q.value->>'subjectDomain' IS DISTINCT FROM 'spatial'
           OR q.value->>'subjectKind' IS DISTINCT FROM 'growing_object'
           OR coalesce(q.value->>'resultContractKey',v_parent.result_contract_key)
                IS DISTINCT FROM v_parent.result_contract_key
           OR NOT EXISTS(SELECT 1 FROM atlas.work_item_context_links l
             JOIN atlas.growing_objects g ON g.id=l.subject_id
             WHERE l.work_item_id=v_parent.id AND l.organization_id=p_organization_id
               AND l.subject_domain='spatial' AND l.subject_kind='growing_object'
               AND l.relation_kind='acts_on' AND l.subject_id::text=q.value->>'subjectId'
               AND l.provenance->>'nativeLedgerId'=p_ledger_id::text
               AND l.provenance->>'originalTaskId'=v_source_task.id::text
               AND g.farm_id=v_source_task.farm_id AND g.zone_id=v_source_task.zone_id))
   THEN RAISE EXCEPTION 'Confirm each exact historical Subject current Need and Requirement; retain result policy' USING ERRCODE='23514'; END IF;
 END IF;
 -- No copies from old task rows; each part must be a different independently
 -- actionable original Subject with an admitted exact source.
 FOR v_part IN SELECT value FROM jsonb_array_elements(p_parts) LOOP
   v_ordinal:=v_ordinal+1;
   IF jsonb_typeof(v_part) IS DISTINCT FROM 'object' THEN
     RAISE EXCEPTION 'Each Work part must be a typed original Subject.' USING ERRCODE='22023';
   END IF;
   v_subject_domain:=nullif(btrim(v_part->>'subjectDomain'),'');
   v_subject_kind:=nullif(btrim(v_part->>'subjectKind'),'');
   v_title:=nullif(btrim(v_part->>'title'),'');
   v_instructions:=nullif(btrim(v_part->>'instructions'),'');
   v_result_contract:=coalesce(nullif(btrim(v_part->>'resultContractKey'),''),
     v_parent.result_contract_key);
   -- Preserving existing manager acceptance is the default. Changing it
   -- for one independently actionable part requires the governor's explicit
   -- physical worker-attestation decision, not an inferred old task setting.
   IF v_result_contract IS DISTINCT FROM v_parent.result_contract_key THEN
     IF v_parent.result_contract_key<>'ordinary_company_work_manager_acceptance_v1'
       OR v_result_contract<>'ordinary_company_work_worker_attestation_v1'
       OR coalesce(v_part->>'confirmWorkerAttestationAuthority','')<>'true'
       OR NOT EXISTS(
          SELECT 1 FROM atlas.work_result_contract_policies p
          WHERE p.contract_key=v_result_contract AND p.active
            AND p.source_domain='organization'
            AND p.acceptance_mode='worker_attestation'
       ) THEN
       RAISE EXCEPTION 'Original Work result authority change requires explicit authorized worker-attestation selection.'
         USING ERRCODE='23514';
     END IF;
   END IF;
   IF v_title IS NULL OR length(v_title)>300 OR
      length(coalesce(v_instructions,''))>3000 OR
      nullif(v_part->>'subjectId','') IS NULL THEN
     RAISE EXCEPTION 'Each part needs a meaningful bounded title and subject.' USING ERRCODE='22023';
   END IF;
   BEGIN v_subject_id:=(v_part->>'subjectId')::uuid;
   EXCEPTION WHEN others THEN
     RAISE EXCEPTION 'Invalid original Subject identifier.' USING ERRCODE='22023';
   END;
   IF btrim(v_part->>'subjectId') IS DISTINCT FROM v_subject_id::text THEN
     RAISE EXCEPTION 'Exact canonical original Subject identifier required' USING ERRCODE='22023';
   END IF;
   IF v_subject_domain='spatial' AND v_subject_kind='growing_object' THEN
     PERFORM 1 FROM atlas.growing_objects obj
       JOIN atlas.farms f ON f.id=obj.farm_id
       JOIN atlas.farm_crop_ledger_custody_v1 c ON c.farm_id=f.id
       WHERE obj.id=v_subject_id AND obj.object_type='bed'
         AND f.organization_id=p_organization_id
         AND c.ledger_id=p_ledger_id AND c.authority_domain='farm_crop_operations'
         AND c.custody_state='active' AND c.ended_at IS NULL
         AND (v_parent.organization_unit_id IS NULL OR v_parent.organization_unit_id=f.organization_unit_id)
       FOR SHARE OF c,f,obj;
     IF NOT FOUND THEN
       RAISE EXCEPTION 'Original Subject not admitted to governed Organization.'
         USING ERRCODE='42501';
     END IF;
   ELSIF v_subject_domain='temporal' AND v_subject_kind='occurrence' THEN
     IF NOT EXISTS(
       SELECT 1 FROM atlas.work_item_context_links c
       WHERE c.work_item_id=v_parent.id AND c.organization_id=p_organization_id
         AND c.subject_domain='temporal' AND c.subject_kind='occurrence'
         AND c.subject_id=v_subject_id
     ) THEN
       RAISE EXCEPTION 'Event part must retain its existing original Event link.'
         USING ERRCODE='42501';
     END IF;
   ELSE
     RAISE EXCEPTION 'Unverified Subject adapter; split is not authorized.'
       USING ERRCODE='42501';
   END IF;
   IF EXISTS (SELECT 1 FROM jsonb_array_elements(p_parts) q
     WHERE btrim(q.value->>'subjectDomain')=v_subject_domain
       AND btrim(q.value->>'subjectKind')=v_subject_kind
       AND lower(btrim(q.value->>'subjectId'))=v_subject_id::text
     GROUP BY btrim(q.value->>'subjectDomain'),btrim(q.value->>'subjectKind'),lower(btrim(q.value->>'subjectId'))
     HAVING count(*)>1) THEN
     RAISE EXCEPTION 'Each part must have a distinct original Subject.'
       USING ERRCODE='23505';
   END IF;
 END LOOP;
 INSERT INTO atlas.work_decomposition_groups(
   parent_work_item_id,authorized_ledger_id,action_id,
   source_fingerprint,decision_reason,decided_by_person_id)
 VALUES (v_parent.id,p_ledger_id,p_action_id,v_fingerprint,
   btrim(p_decision_reason),v_owner) RETURNING * INTO v_group;
 v_ordinal:=0;
 FOR v_part IN SELECT value FROM jsonb_array_elements(p_parts) LOOP
   v_ordinal:=v_ordinal+1;
   v_subject_domain:=btrim(v_part->>'subjectDomain');
   v_subject_kind:=btrim(v_part->>'subjectKind');
   v_subject_id:=(v_part->>'subjectId')::uuid;
   v_title:=btrim(v_part->>'title');
   v_instructions:=nullif(btrim(v_part->>'instructions'),'');
   v_result_contract:=coalesce(nullif(btrim(v_part->>'resultContractKey'),''),
     v_parent.result_contract_key);
   v_unit:=NULL;
   IF v_subject_domain='spatial' AND v_subject_kind='growing_object' THEN
     SELECT f.organization_unit_id INTO v_unit FROM atlas.growing_objects obj
       JOIN atlas.farms f ON f.id=obj.farm_id WHERE obj.id=v_subject_id;
   END IF;
   INSERT INTO atlas.work_items(
      organization_id,organization_unit_id,title,instructions,work_state,source_object_type,
      source_object_id,result_contract_key,created_by_user_id,stable_key,metadata)
   VALUES (
      p_organization_id,v_unit,v_title,v_instructions,'open','work_decomposition',
      v_parent.id,v_result_contract,auth.uid(),
      'decomposition:'||v_parent.id::text||':'||v_ordinal::text,
      jsonb_build_object(
        'canonicalWorkDecompositionGroupId',v_group.id,
        'originalParentWorkItemId',v_parent.id,
        'originalParentSourceType',v_parent.source_object_type,
        'originalParentSourceId',v_parent.source_object_id,
        'partOrdinal',v_ordinal,'notAnAssignment',true,
        'originalResultContractRetained',v_result_contract IS NOT DISTINCT FROM v_parent.result_contract_key,
        'resultAuthoritySelectedByGovernor',v_result_contract,
        'workerAttestationExplicit',v_result_contract='ordinary_company_work_worker_attestation_v1'
          AND v_result_contract IS DISTINCT FROM v_parent.result_contract_key
      )
   ) RETURNING id INTO v_child;
   INSERT INTO atlas.work_decomposition_members(
     group_id,child_work_item_id,part_ordinal,subject_domain,subject_kind,subject_id)
   VALUES (v_group.id,v_child,v_ordinal,v_subject_domain,v_subject_kind,v_subject_id);
   INSERT INTO atlas.work_item_context_links(
     organization_id,work_item_id,subject_domain,subject_kind,subject_id,
     relation_kind,provenance,metadata)
   VALUES (p_organization_id,v_child,v_subject_domain,v_subject_kind,v_subject_id,
     'acts_on',jsonb_build_object('source','original_work_decomposition',
     'parentWorkItemId',v_parent.id,'decisionId',v_group.id)
     || CASE WHEN v_subject_domain='spatial' AND v_subject_kind='growing_object'
          THEN jsonb_build_object('nativeLedgerId',p_ledger_id) ELSE '{}'::jsonb END,
     CASE WHEN v_subject_domain='spatial' AND v_subject_kind='growing_object'
          THEN '{"confersAccess":false,"createsWork":false}'::jsonb ELSE '{}'::jsonb END);
   INSERT INTO atlas.company_work_native_ledger_relevance(
     organization_id,work_item_id,ledger_id,evidence_kind,
     attestation_source_ref,attestation_reason,established_by_person_id)
   VALUES (p_organization_id,v_child,p_ledger_id,'owner_attested',
      'original-canonical-work:'||v_parent.id::text,
      btrim(p_decision_reason),v_owner);
   IF v_historical THEN
     -- A child advances the shared historical Requirement; no single child
     -- is asserted to resolve the entire original multi-Subject requirement.
     INSERT INTO atlas.work_requirement_links(
       organization_id,requirement_id,work_item_id,link_role,active,metadata)
     VALUES(p_organization_id,v_requirement.id,v_child,'advances',true,
       jsonb_build_object('source','governed_historical_current_need_decomposition_v1',
         'originalResolverLinkId',v_resolver.id,'decompositionId',v_group.id,
         'governorPersonId',v_owner,'presentNeedConfirmed',true,
         'requiresSeparateRequirementAdjudication',true,'noCompletionClaimed',true));
   END IF;
   v_children:=v_children||jsonb_build_array(jsonb_build_object(
      'workItemId',v_child,'resultContractKey',v_result_contract,
      'subjectDomain',v_subject_domain,
      'subjectKind',v_subject_kind,'subjectId',v_subject_id));
 END LOOP;
 IF v_historical THEN
   UPDATE atlas.work_requirement_links SET active=false,
     metadata=metadata||jsonb_build_object(
       'reconciledByCurrentNeedDecomposition',v_group.id,
       'originalRequirementPreserved',true,'noSatisfactionClaimed',true,
       'governorPersonId',v_owner)
   WHERE id=v_resolver.id AND active;
   IF NOT FOUND THEN RAISE EXCEPTION 'Historical resolver changed during reconciliation' USING ERRCODE='40001'; END IF;
 END IF;
 -- Stop the old combined Work from remaining an executable duplicate.
 -- Withdraw, do not rewrite or delete original plans, allocation or history.
 UPDATE atlas.work_execution_plans SET plan_state='withdrawn',
   plan_reason='Original Work decomposed into distinct current subjects.'
 WHERE work_item_id=v_parent.id AND plan_state IN ('active','needs_replan');
 UPDATE atlas.work_allocations SET state='released',
   released_at=now(),release_reason='Original Work decomposed; owner must establish distinct current responsibility.'
 WHERE work_item_id=v_parent.id AND state='active';
 UPDATE atlas.work_items SET work_state='superseded',
   metadata=metadata||jsonb_build_object('decomposedIntoWorkGroupId',v_group.id)
 WHERE id=v_parent.id AND work_state='open';
 GET DIAGNOSTICS v_count=ROW_COUNT;
 IF v_count<>1 THEN RAISE EXCEPTION 'Original Work was not retired atomically.' USING ERRCODE='23514'; END IF;
 RETURN jsonb_build_object('ok',true,'contractVersion','original_canonical_work_decomposition_v1',
   'parentWorkItemId',v_parent.id,'decompositionId',v_group.id,'children',v_children,
   'idempotent',false,'parentHistoryPreserved',true,'childrenUnassigned',true,
   'originalResultContractKey',v_parent.result_contract_key,
     'historicalRequirementId',v_requirement.id,
     'requirementSatisfactionClaimed',false);
END;
$function$;

CREATE OR REPLACE FUNCTION atlas.owner_original_subject_choices_for_work_self_api_v1(p_organization_id uuid, p_ledger_id uuid, p_work_item_id uuid, p_limit integer DEFAULT 80, p_after_subject_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
 v_person uuid;
 v_rows jsonb:='[]'::jsonb;
 v_next uuid;
 v_more boolean:=false;
BEGIN
 IF p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 100 OR p_work_item_id IS NULL THEN
  RAISE EXCEPTION 'Exact Work and bounded page required' USING ERRCODE='22023';
 END IF;
 v_person:=atlas.company_work_native_ledger_owner_self_v1(p_organization_id,p_ledger_id);
 IF NOT EXISTS(
    SELECT 1 FROM atlas.work_items w
    JOIN atlas.company_work_native_ledger_relevance rel
      ON rel.work_item_id=w.id AND rel.organization_id=w.organization_id
      AND rel.ledger_id=p_ledger_id AND rel.attribution_state='active'
    WHERE w.id=p_work_item_id AND w.organization_id=p_organization_id
      AND w.work_state='open'
 ) THEN
  RAISE EXCEPTION 'Original Work not admitted on this Ledger' USING ERRCODE='42501';
 END IF;
 WITH page AS(
  SELECT o.id, o.label, o.object_type,
   row_number() OVER(ORDER BY o.id) rn
  FROM atlas.growing_objects o
  JOIN atlas.farms f ON f.id=o.farm_id
  JOIN atlas.farm_crop_ledger_custody_v1 custody ON custody.farm_id=f.id
  JOIN atlas.work_items parent ON parent.id=p_work_item_id AND parent.organization_id=p_organization_id
  WHERE f.organization_id=p_organization_id AND o.object_type='bed'
    AND parent.household_id IS NULL
    AND (parent.organization_unit_id IS NULL OR parent.organization_unit_id=f.organization_unit_id)
    AND custody.ledger_id=p_ledger_id AND custody.authority_domain='farm_crop_operations'
    AND custody.custody_state='active' AND custody.ended_at IS NULL
    AND atlas.work_prerequisite_ledger_scope_v1(p_organization_id,p_ledger_id,parent.id)
    AND (p_after_subject_id IS NULL OR o.id>p_after_subject_id)
  ORDER BY o.id LIMIT p_limit+1
 )
 SELECT coalesce(jsonb_agg(jsonb_build_object(
    'subjectDomain','spatial','subjectKind','growing_object',
    'subjectId',q.id,'label',q.label,'kindLabel',q.object_type)
    ORDER BY q.id) FILTER(WHERE q.rn<=p_limit),'[]'::jsonb),
    count(*)>p_limit,(array_agg(q.id ORDER BY q.rn) FILTER(WHERE q.rn=p_limit))[1]
 INTO v_rows,v_more,v_next FROM page q;
 RETURN jsonb_build_object('ok',true,
   'contractVersion','owner_original_subject_choices_for_work_v1',
   'organizationId',p_organization_id,'ledgerId',p_ledger_id,
   'workItemId',p_work_item_id,'choices',v_rows,'hasMore',v_more,
   'nextAfterSubjectId',CASE WHEN v_more THEN v_next ELSE NULL END,
   'choicesAreNotResponsibilities',true);
END;
$function$;

COMMIT;
