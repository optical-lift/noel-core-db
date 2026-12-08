-- HELD source-only. Apply after exact #3406 relevance repair in disposable clone.
-- Owner decisions 29/30/31/42/49. Existing scope and plan; no new table or scheduler.
-- Exact prior canonical source bodies fenced; drift refuses the entire transaction.
BEGIN;
DO $preflight$
DECLARE target regprocedure; expected text;
BEGIN
 target:=to_regprocedure('atlas.propose_native_ledger_exact_work_scope_owner_self_api_v1(uuid,uuid,uuid,uuid,text,timestamptz)');
 expected:=$old0$
DECLARE
 v_owner uuid;v_work atlas.work_items%rowtype;
 v_scope atlas.company_work_standing_assignment_scopes%rowtype;
 v_terms text:=nullif(btrim(coalesce(p_terms,'')),'');
BEGIN
 IF auth.uid() IS NULL OR p_worker_person_id IS NULL OR p_work_item_id IS NULL
   OR v_terms IS NULL OR length(v_terms) NOT BETWEEN 30 AND 3000
   OR (p_valid_until IS NOT NULL AND p_valid_until<=now()) THEN
   RAISE EXCEPTION 'Exact Work, Person and bounded terms required' USING ERRCODE='22023';
 END IF;
 v_owner:=atlas.company_work_native_ledger_owner_self_v1(p_organization_id,p_ledger_id);
 IF v_owner=p_worker_person_id OR NOT atlas.person_has_native_ledger_connection_v1(
   p_organization_id,p_ledger_id,p_worker_person_id) THEN
   RAISE EXCEPTION 'Another connected Person and native Ledger owner required'
    USING ERRCODE='42501'; END IF;
 SELECT * INTO v_work FROM atlas.work_items
 WHERE id=p_work_item_id AND organization_id=p_organization_id FOR SHARE;
 IF v_work.id IS NULL OR v_work.work_state<>'open' OR
   (v_work.result_contract_key IS NULL
    AND coalesce(v_work.source_object_type,'') NOT IN ('legacy_task','personal_dated_task')) THEN
   RAISE EXCEPTION 'Open original Work with lawful Result contract required'
    USING ERRCODE='23514'; END IF;
 IF EXISTS(SELECT 1 FROM atlas.work_item_context_links l
    WHERE l.organization_id=v_work.organization_id AND l.work_item_id=v_work.id
    AND l.subject_domain='spatial' AND l.subject_kind='growing_object') THEN
   RAISE EXCEPTION 'Protected spatial Work requires separate original Subject authority'
    USING ERRCODE='42501'; END IF;
 IF NOT EXISTS(SELECT 1 FROM atlas.company_work_native_ledger_relevance rel
   WHERE rel.organization_id=p_organization_id AND rel.ledger_id=p_ledger_id
     AND rel.work_item_id=v_work.id AND rel.attribution_state='active'
     AND (rel.evidence_kind='owner_attested' OR
       (rel.evidence_kind='source_verified' AND EXISTS(
        SELECT 1 FROM atlas.company_work_native_ledger_exact_source_v1(
          rel.work_item_id,rel.ledger_id) proof
        WHERE proof.source_schema=rel.source_schema
          AND proof.source_table=rel.source_table
          AND proof.source_id=rel.source_id)))) THEN
   RAISE EXCEPTION 'Exact established native Ledger Work relevance required'
    USING ERRCODE='23514'; END IF;
 IF EXISTS(SELECT 1 FROM atlas.work_allocations a
   WHERE a.work_item_id=v_work.id AND a.organization_id=p_organization_id
     AND a.state='active' AND a.allocation_role='responsible') THEN
   RAISE EXCEPTION 'Current responsible allocation needs governed transfer'
    USING ERRCODE='23514'; END IF;
 IF EXISTS(SELECT 1 FROM atlas.company_work_standing_assignment_scopes s
   WHERE s.organization_id=p_organization_id AND s.ledger_id=p_ledger_id
     AND s.worker_person_id=p_worker_person_id AND s.coverage_mode='exact_work'
     AND s.covered_work_item_id=v_work.id AND s.scope_state IN ('proposed','active')
     AND (s.valid_until IS NULL OR s.valid_until>now())) THEN
   RAISE EXCEPTION 'Exact Work scope already exists' USING ERRCODE='23505'; END IF;
 INSERT INTO atlas.company_work_standing_assignment_scopes(
   organization_id,ledger_id,worker_membership_id,worker_person_id,
   position_id,position_appointment_id,organization_unit_id,
   covered_operation_class,covered_work_item_id,coverage_mode,
   proposed_by_person_id,proposed_by_membership_id,proposal_terms,valid_until
 ) VALUES (p_organization_id,p_ledger_id,NULL,p_worker_person_id,
   NULL,NULL,NULL,NULL,v_work.id,'exact_work',v_owner,NULL,v_terms,p_valid_until)
 RETURNING * INTO v_scope;
 RETURN jsonb_build_object('ok',true,'contractVersion','native_ledger_standing_scope_v1',
   'scopeId',v_scope.id,'state','proposed','organizationId',p_organization_id,
   'ledgerId',p_ledger_id,'workerPersonId',p_worker_person_id,
   'coverageMode','exact_work','coveredWorkItemId',v_work.id,
   'workerConsentRecorded',false,'workAssigned',false,
   'newWorkCreated',false,'employeeSeatRequired',false);
END
$old0$;
 IF target IS NULL OR NOT EXISTS(SELECT 1 FROM pg_proc p WHERE p.oid=target AND p.prosrc=expected AND p.prosecdef AND p.prorettype='jsonb'::regtype) THEN
   RAISE EXCEPTION 'Planning source preimage drift: atlas.propose_native_ledger_exact_work_scope_owner_self_api_v1(uuid,uuid,uuid,uuid,text,timestamptz)'; END IF;
 target:=to_regprocedure('atlas.respond_native_ledger_standing_scope_self_api_v1(uuid,text)');
 expected:=$old1$
DECLARE
 v_self uuid:=atlas.current_person_id_v1();
 v_scope atlas.company_work_standing_assignment_scopes%ROWTYPE;
 v_decision text:=lower(btrim(coalesce(p_decision,'')));
BEGIN
 IF auth.uid() IS NULL OR v_self IS NULL OR p_scope_id IS NULL OR
    v_decision NOT IN ('accept','decline') THEN
   RAISE EXCEPTION 'Signed-in Person and exact decision required' USING ERRCODE='42501';
 END IF;
 SELECT * INTO v_scope FROM atlas.company_work_standing_assignment_scopes
    WHERE id=p_scope_id FOR UPDATE;
 IF v_scope.id IS NULL OR v_scope.worker_person_id IS DISTINCT FROM v_self OR
    v_scope.scope_state<>'proposed' OR v_scope.worker_membership_id IS NOT NULL THEN
   RAISE EXCEPTION 'No available native Person standing proposal' USING ERRCODE='42501';
 END IF;
 IF v_decision='decline' THEN
   UPDATE atlas.company_work_standing_assignment_scopes
     SET scope_state='declined',declined_at=now()
     WHERE id=v_scope.id;
   RETURN jsonb_build_object('ok',true,'contractVersion','native_ledger_standing_scope_v1',
     'scopeId',v_scope.id,'state','declined','assignmentCreated',false);
 END IF;
 IF (v_scope.valid_until IS NOT NULL AND v_scope.valid_until<=now()) OR
    NOT atlas.person_has_native_ledger_connection_v1(
      v_scope.organization_id,v_scope.ledger_id,v_self) THEN
   RAISE EXCEPTION 'Original Ledger connection or proposal is no longer effective'
     USING ERRCODE='23514';
 END IF;
 UPDATE atlas.company_work_standing_assignment_scopes SET
   scope_state='active',accepted_at=now(),accepted_by_person_id=v_self
   WHERE id=v_scope.id;
 RETURN jsonb_build_object('ok',true,'contractVersion','native_ledger_standing_scope_v1',
   'scopeId',v_scope.id,'state','active','personConsentRecorded',true,
   'assignmentCreated',false,'employeeSeatRequired',false);
END
$old1$;
 IF target IS NULL OR NOT EXISTS(SELECT 1 FROM pg_proc p WHERE p.oid=target AND p.prosrc=expected AND p.prosecdef AND p.prorettype='jsonb'::regtype) THEN
   RAISE EXCEPTION 'Planning source preimage drift: atlas.respond_native_ledger_standing_scope_self_api_v1(uuid,text)'; END IF;
 target:=to_regprocedure('atlas.native_ledger_standing_scopes_self_api_v1()');
 expected:=$old2$
DECLARE
 v_self uuid:=atlas.current_person_id_v1();
 v_incoming jsonb;
 v_outgoing jsonb;
BEGIN
 IF auth.uid() IS NULL OR v_self IS NULL THEN
   RAISE EXCEPTION 'Signed-in canonical Person required' USING ERRCODE='42501';
 END IF;
 SELECT coalesce(jsonb_agg(jsonb_build_object(
   'scopeId',s.id,'organizationId',s.organization_id,
   'ledgerId',s.ledger_id,'workerPersonId',s.worker_person_id,
   'organizationUnitId',s.organization_unit_id,'operationClass',s.covered_operation_class,
   'coveredWorkItemId',s.covered_work_item_id,'coverageMode',s.coverage_mode,
   'proposalTerms',s.proposal_terms,
   'state',s.scope_state,'acceptedAt',s.accepted_at,'validUntil',s.valid_until)
   ORDER BY s.proposed_at,s.id),'[]'::jsonb) INTO v_incoming
 FROM atlas.company_work_standing_assignment_scopes s
 WHERE s.worker_person_id=v_self AND s.worker_membership_id IS NULL
   AND s.scope_state IN ('proposed','active')
   AND atlas.person_has_native_ledger_connection_v1(
     s.organization_id,s.ledger_id,v_self);
 SELECT coalesce(jsonb_agg(jsonb_build_object(
   'scopeId',s.id,'organizationId',s.organization_id,
   'ledgerId',s.ledger_id,'workerPersonId',s.worker_person_id,
   'organizationUnitId',s.organization_unit_id,'operationClass',s.covered_operation_class,
   'coveredWorkItemId',s.covered_work_item_id,'coverageMode',s.coverage_mode,
   'proposalTerms',s.proposal_terms,
   'state',s.scope_state,'acceptedAt',s.accepted_at,'validUntil',s.valid_until)
   ORDER BY s.proposed_at,s.id),'[]'::jsonb) INTO v_outgoing
 FROM atlas.company_work_standing_assignment_scopes s
 WHERE s.proposed_by_person_id=v_self AND s.worker_membership_id IS NULL
   AND s.scope_state IN ('proposed','active');
 RETURN jsonb_build_object(
  'ok',true,'contractVersion','native_ledger_standing_scope_v1',
  'incoming',v_incoming,'outgoing',v_outgoing,
  'standingAcceptanceIsNotWorkAcceptance',true);
END
$old2$;
 IF target IS NULL OR NOT EXISTS(SELECT 1 FROM pg_proc p WHERE p.oid=target AND p.prosrc=expected AND p.prosecdef AND p.prorettype='jsonb'::regtype) THEN
   RAISE EXCEPTION 'Planning source preimage drift: atlas.native_ledger_standing_scopes_self_api_v1()'; END IF;
 target:=to_regprocedure('atlas.connected_person_place_work_self_api_v1(uuid,date,text)');
 expected:=$old3$
declare v_person uuid;v_w atlas.work_items%rowtype;v_a atlas.work_allocations%rowtype;
 v_ledger uuid;v_old atlas.work_execution_plans%rowtype;
 v_plan atlas.work_execution_plans%rowtype;v_window jsonb;v_kind text;
 v_reason text:=nullif(btrim(coalesce(p_reason,'')),'');
begin
 if auth.uid() is null or (atlas.reality_access_self_api_v1()->>'state') is distinct from 'ready'
 then raise exception 'Signed-in canonical Person required' using errcode='42501';end if;
 v_person:=atlas.current_person_id_v1();
 if p_work_item_id is null or v_reason is null or length(v_reason) not between 12 and 1200
 then raise exception 'Exact Work and meaningful placement reason required' using errcode='22023';end if;
 perform pg_advisory_xact_lock(hashtextextended(
   'atlas.company_work.responsibility:'||p_work_item_id::text,0));
 perform pg_advisory_xact_lock(hashtextextended(
   'atlas.company_work.plan:'||p_work_item_id::text,0));
 select * into v_w from atlas.work_items where id=p_work_item_id and work_state='open' for update;
 if v_w.id is null then raise exception 'Open Company Work required' using errcode='23514';end if;
 select * into v_a from atlas.work_allocations a
  where a.work_item_id=v_w.id and a.organization_id=v_w.organization_id
   and a.allocation_role='responsible' and a.state='active'
   and a.assignee_membership_id is null
   and a.assignee_canonical_person_id=v_person
   and a.establishment_basis_kind in ('person_connection_receiver_uptake','delegated_under_standing_scope','ledger_connection_direct_assignment','original_subject_direct_assignment_v1')
  order by a.allocated_at desc,a.id desc limit 1;
 if v_a.id is null then raise exception 'Only the active responsible Person may place their accepted Work' using errcode='42501';end if;
 v_ledger:=(v_a.establishment_basis->>'nativeLedgerId')::uuid;
 if v_ledger is null
   or not atlas.person_has_native_ledger_connection_v1(v_w.organization_id,v_ledger,v_person)
   or not exists(select 1 from atlas.company_work_native_ledger_relevance r
     where r.organization_id=v_w.organization_id and r.work_item_id=v_w.id
      and r.ledger_id=v_ledger and r.attribution_state='active')
 then raise exception 'Exact current Ledger connection and Work relevance required' using errcode='42501';end if;

 if not atlas.person_original_work_identity_disclosed_self_v1(v_w.organization_id,v_ledger,v_w.id,v_person)
 then raise exception 'Undisclosed original Work Subject unavailable' using errcode='42501';end if;
 -- Responsibility is not scheduling authority. Company execution plans
 -- may be placed/withdrawn only by actual native Ledger governors through
 -- this legacy endpoint until a separately delegated scheduler exists.
 perform atlas.company_work_native_ledger_owner_self_v1(v_w.organization_id,v_ledger);
 select * into v_old from atlas.work_execution_plans
   where work_item_id=v_w.id and organization_id=v_w.organization_id
     and plan_state in ('active','needs_replan') for update;
 if v_old.id is not null and v_old.responsible_allocation_id<>v_a.id
 then raise exception 'Existing plan belongs to another responsibility' using errcode='23514';end if;
 if v_old.id is not null and v_old.plan_state='active'
  and v_old.planned_service_date is not distinct from p_service_date
  and v_old.exposure_service_date is not distinct from p_service_date then
   return jsonb_build_object('ok',true,'contractVersion','connected_person_work_placement_v1',
    'state','already_placed','workItemId',v_w.id,'ledgerId',v_ledger,
    'responsiblePersonId',v_person,'planId',v_old.id,'executionDate',p_service_date,
    'newWorkCreated',false,'idempotent',true);
 end if;
 if p_service_date is null then
   if v_old.id is null then
    return jsonb_build_object('ok',true,'contractVersion','connected_person_work_placement_v1',
     'state','already_unplanned','workItemId',v_w.id,'ledgerId',v_ledger,
     'responsiblePersonId',v_person,'executionDate',null,'newWorkCreated',false);
   end if;
   update atlas.work_execution_plans set plan_state='withdrawn',plan_reason=v_reason,
    metadata=metadata||jsonb_build_object('actorPersonId',v_person,'source','person_self_unplan_v1')
    where id=v_old.id;
   insert into atlas.work_execution_plan_events(
     organization_id,work_item_id,plan_id,event_kind,
     from_planned_service_date,from_exposure_service_date,actor_membership_id,reason,metadata)
   values(v_w.organization_id,v_w.id,v_old.id,'withdrawn',
     v_old.planned_service_date,v_old.exposure_service_date,null,v_reason,
     jsonb_build_object('actorPersonId',v_person,'source','person_self_unplan_v1'));
   return jsonb_build_object('ok',true,'contractVersion','connected_person_work_placement_v1',
    'state','unplanned','workItemId',v_w.id,'ledgerId',v_ledger,
    'responsiblePersonId',v_person,'planId',v_old.id,'executionDate',null,'newWorkCreated',false);
 end if;
 v_window:=atlas.company_work_execution_plan_window_check_v1(v_w.id,p_service_date);
 if not coalesce((v_window->>'allowed')::boolean,false) then
  raise exception 'Requested work-on day conflicts with source Work window' using errcode='23514';end if;
 if v_old.id is null then
   insert into atlas.work_execution_plans(
    organization_id,work_item_id,responsible_allocation_id,assignee_membership_id,
    planned_by_membership_id,plan_state,first_planned_service_date,planned_service_date,
    exposure_service_date,plan_reason,metadata)
   values(v_w.organization_id,v_w.id,v_a.id,null,null,'active',
     p_service_date,p_service_date,p_service_date,v_reason,
     jsonb_build_object('actorPersonId',v_person,'source','person_self_place_v1',
      'personNative',true))
   returning * into v_plan;
   v_kind:='planned';
 else
   update atlas.work_execution_plans set
    planned_service_date=p_service_date,exposure_service_date=p_service_date,
    plan_state='active',plan_reason=v_reason,planned_by_membership_id=null,
    rollover_count=0,
    metadata=metadata||jsonb_build_object('actorPersonId',v_person,'sourceChange','person_self_place_v1')
    where id=v_old.id returning * into v_plan;
   v_kind:=case when v_old.planned_service_date is distinct from p_service_date
     then 'rescheduled' else 'planned' end;
 end if;
 insert into atlas.work_execution_plan_events(
    organization_id,work_item_id,plan_id,event_kind,
    from_planned_service_date,to_planned_service_date,
    from_exposure_service_date,to_exposure_service_date,
    actor_membership_id,reason,metadata)
 values(v_w.organization_id,v_w.id,v_plan.id,v_kind,
    v_old.planned_service_date,v_plan.planned_service_date,
    v_old.exposure_service_date,v_plan.exposure_service_date,
    null,v_reason,jsonb_build_object('actorPersonId',v_person,'source','person_self_place_v1'));
 return jsonb_build_object('ok',true,'contractVersion','connected_person_work_placement_v1',
   'state','placed','workItemId',v_w.id,'ledgerId',v_ledger,
   'responsiblePersonId',v_person,'planId',v_plan.id,'executionDate',p_service_date,
   'newWorkCreated',false,'workerReadProven',false);
end$old3$;
 IF target IS NULL OR NOT EXISTS(SELECT 1 FROM pg_proc p WHERE p.oid=target AND p.prosrc=expected AND p.prosecdef AND p.prorettype='jsonb'::regtype) THEN
   RAISE EXCEPTION 'Planning source preimage drift: atlas.connected_person_place_work_self_api_v1(uuid,date,text)'; END IF;
 target:=to_regprocedure('atlas.connected_person_my_work_self_api_v1(integer,uuid)');
 expected:=$old4$
DECLARE
  v_self uuid := atlas.current_person_id_v1();
  v_items jsonb := '[]'::jsonb;
  v_more boolean := false;
  v_next uuid := NULL;
BEGIN
  IF auth.uid() IS NULL OR v_self IS NULL THEN
    RAISE EXCEPTION 'Signed-in canonical Person required' USING errcode='42501';
  END IF;
  IF p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 100 THEN
    RAISE EXCEPTION 'Limit must be between 1 and 100' USING errcode='22023';
  END IF;

  WITH eligible AS MATERIALIZED (
    SELECT
      a.id allocation_id,w.id work_id,w.organization_id,
      (a.establishment_basis->>'nativeLedgerId')::uuid ledger_id,
      w.title,w.instructions,w.result_contract_key,
      latest_result.result_kind AS latest_result_kind,
      a.establishment_basis_kind,a.allocated_at,
      plan.id plan_id,plan.plan_state,
      plan.planned_service_date,plan.exposure_service_date,
      CASE WHEN plan.plan_state='active'
        AND plan.first_planned_service_date IS NOT NULL
        AND plan.first_planned_service_date IS DISTINCT FROM plan.planned_service_date
        AND last_plan_event.event_kind='rescheduled'
        AND last_plan_event.to_planned_service_date=plan.planned_service_date
        THEN plan.first_planned_service_date ELSE NULL
      END verified_moved_from_date,
      coalesce(plan_counts.current_plan_count,0) current_plan_count,
      coalesce(relevance.has_relevance,false) has_relevance
    FROM atlas.work_allocations a
    JOIN atlas.work_items w ON w.id=a.work_item_id
      AND w.organization_id=a.organization_id
    LEFT JOIN LATERAL (
      SELECT p.id,p.plan_state,p.planned_service_date,p.exposure_service_date,
        p.first_planned_service_date
      FROM atlas.work_execution_plans p
      WHERE p.work_item_id=w.id AND p.organization_id=w.organization_id
        AND p.responsible_allocation_id=a.id
        AND p.plan_state IN ('active','needs_replan')
      ORDER BY CASE WHEN p.plan_state='active' THEN 0 ELSE 1 END,
        p.updated_at DESC,p.id DESC LIMIT 1
    ) plan ON true
    -- Only the assigned person's latest result classification, never its private note.
    LEFT JOIN LATERAL (
      SELECT r.result_kind
      FROM atlas.work_execution_results r
      WHERE r.work_item_id=w.id AND r.responsible_allocation_id=a.id
      ORDER BY r.reported_at DESC,r.id DESC LIMIT 1
    ) latest_result ON true
    -- The last plan event, not a changed creation date or rollover count,
    -- proves a deliberate reschedule. No plan event => no migration claim.
    LEFT JOIN LATERAL (
      SELECT e.event_kind,e.to_planned_service_date
      FROM atlas.work_execution_plan_events e
      WHERE e.organization_id=w.organization_id
        AND e.work_item_id=w.id AND e.plan_id=plan.id
      ORDER BY e.created_at DESC,e.id DESC LIMIT 1
    ) last_plan_event ON true
    LEFT JOIN LATERAL (
      SELECT count(*)::integer current_plan_count
      FROM atlas.work_execution_plans p
      WHERE p.work_item_id=w.id AND p.organization_id=w.organization_id
        AND p.plan_state IN ('active','needs_replan')
    ) plan_counts ON true
    LEFT JOIN LATERAL (
      SELECT EXISTS (
        SELECT 1 FROM atlas.company_work_native_ledger_relevance x
        WHERE x.work_item_id=w.id AND x.organization_id=w.organization_id
          AND x.ledger_id=(a.establishment_basis->>'nativeLedgerId')::uuid
          AND x.attribution_state='active'
          AND (
            x.evidence_kind IN ('owner_attested','participant_attested')
            OR (x.evidence_kind='source_verified' AND EXISTS (
              SELECT 1
              FROM atlas.company_work_native_ledger_exact_source_v1(
                x.work_item_id,x.ledger_id
              ) verified
              WHERE verified.source_schema=x.source_schema
                AND verified.source_table=x.source_table
                AND verified.source_id=x.source_id
            ))
          )
      ) has_relevance
    ) relevance ON true
    WHERE a.allocation_role='responsible' AND a.state='active'
      AND a.assignee_canonical_person_id=v_self
      AND a.assignee_membership_id IS NULL
      AND a.establishment_basis_kind IN (
        'person_connection_receiver_uptake','delegated_under_standing_scope',
        'ledger_connection_direct_assignment','original_subject_direct_assignment_v1'
      )
      AND w.work_state='open'
      -- An active assignment/Seat alone does not authorize disclosing Work
      -- title or instructions after its native Ledger relevance is withdrawn.
      AND coalesce(relevance.has_relevance,false)
      AND atlas.person_original_work_identity_disclosed_self_v1(w.organization_id,(a.establishment_basis->>'nativeLedgerId')::uuid,w.id,v_self)
      AND (p_after_allocation_id IS NULL OR a.id>p_after_allocation_id)
      AND atlas.person_has_native_ledger_connection_v1(
        w.organization_id,(a.establishment_basis->>'nativeLedgerId')::uuid,v_self
      )
    ORDER BY a.id
    LIMIT p_limit+1
  ), numbered AS (
    SELECT e.*,row_number() OVER (ORDER BY e.allocation_id) rn
    FROM eligible e
  )
  SELECT
    coalesce(jsonb_agg(
      jsonb_build_object(
        'workItemId',r.work_id,'allocationId',r.allocation_id,
        'organizationId',r.organization_id,'ledgerId',r.ledger_id,
        'title',r.title,'instructions',r.instructions,
        'resultContractKey',r.result_contract_key,
        'latestResultKind',r.latest_result_kind,
        'establishmentBasisKind',r.establishment_basis_kind,
        'allocatedAt',r.allocated_at,'planId',r.plan_id,
        'planState',r.plan_state,'workOn',r.planned_service_date,
        'exposureDate',r.exposure_service_date,
        'verifiedMovedFromDate',r.verified_moved_from_date,
        'workRelevanceVerified',r.has_relevance,
        'canPlace',false,
        'scheduleState',CASE
          WHEN r.current_plan_count>1 THEN 'conflict'
          WHEN r.plan_id IS NULL AND r.current_plan_count>0 THEN 'unverified_plan'
          WHEN r.plan_id IS NULL THEN 'unscheduled'
          WHEN r.plan_state='needs_replan' THEN 'needs_replan'
          WHEN r.plan_state='active' AND
            r.planned_service_date IS NOT NULL AND
            r.exposure_service_date IS NOT NULL THEN 'scheduled'
          ELSE 'unverified_plan'
        END
      ) ORDER BY r.allocation_id
    ) FILTER(WHERE r.rn<=p_limit),'[]'::jsonb),
    count(*)>p_limit,
    (array_agg(r.allocation_id ORDER BY r.rn) FILTER (WHERE r.rn=p_limit))[1]
  INTO v_items,v_more,v_next
  FROM numbered r;

  RETURN jsonb_build_object(
    'ok',true,'contractVersion','connected_person_my_work_v1',
    'personId',v_self,'items',v_items,
    'hasMore',v_more,'nextAllocationId',CASE WHEN v_more THEN v_next ELSE NULL END,
    'sourceScope','active_responsible_person_native_ledger_work',
    'scheduleReadAcrossAllDates',true,
    'optionalRequestsExcluded',true,'noPersonalTaskCreated',true
  );
END
$old4$;
 IF target IS NULL OR NOT EXISTS(SELECT 1 FROM pg_proc p WHERE p.oid=target AND p.prosrc=expected AND p.prosecdef AND p.prorettype='jsonb'::regtype) THEN
   RAISE EXCEPTION 'Planning source preimage drift: atlas.connected_person_my_work_self_api_v1(integer,uuid)'; END IF;
 target:=to_regprocedure('atlas.connected_person_my_work_self_api_v2(integer,uuid)');
 expected:=$old5$
DECLARE
  v_self uuid := atlas.current_person_id_v1();
  v_items jsonb := '[]'::jsonb;
  v_more boolean := false;
  v_next uuid := NULL;
BEGIN
  IF auth.uid() IS NULL OR v_self IS NULL THEN
    RAISE EXCEPTION 'Signed-in canonical Person required' USING errcode='42501';
  END IF;
  IF p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 100 THEN
    RAISE EXCEPTION 'Limit must be between 1 and 100' USING errcode='22023';
  END IF;

  WITH eligible AS MATERIALIZED (
    SELECT
      a.id allocation_id,a.allocation_role,w.id work_id,w.organization_id,
      (a.establishment_basis->>'nativeLedgerId')::uuid ledger_id,
      w.title,w.instructions,w.result_contract_key,
      latest_result.result_kind AS latest_result_kind,
      a.establishment_basis_kind,a.allocated_at,
      plan.id plan_id,plan.plan_state,
      plan.planned_service_date,plan.exposure_service_date,
      CASE WHEN plan.plan_state='active'
        AND plan.first_planned_service_date IS NOT NULL
        AND plan.first_planned_service_date IS DISTINCT FROM plan.planned_service_date
        AND last_plan_event.event_kind='rescheduled'
        AND last_plan_event.to_planned_service_date=plan.planned_service_date
        THEN plan.first_planned_service_date ELSE NULL
      END verified_moved_from_date,
      coalesce(plan_counts.current_plan_count,0) current_plan_count,
      coalesce(relevance.has_relevance,false) has_relevance
    FROM atlas.work_allocations a
    JOIN atlas.work_items w ON w.id=a.work_item_id
      AND w.organization_id=a.organization_id
    LEFT JOIN atlas.work_allocations primary_carrier ON a.allocation_role='participant'
      AND primary_carrier.id::text=a.establishment_basis->>'primaryAllocationId'
      AND primary_carrier.work_item_id=w.id AND primary_carrier.organization_id=w.organization_id
      AND primary_carrier.allocation_role='responsible' AND primary_carrier.state='active'
      AND primary_carrier.assignee_membership_id IS NULL
      AND primary_carrier.assignee_canonical_person_id IS NOT NULL
      AND primary_carrier.establishment_basis->>'nativeLedgerId'=a.establishment_basis->>'nativeLedgerId'
    LEFT JOIN LATERAL (
      SELECT p.id,p.plan_state,p.planned_service_date,p.exposure_service_date,
        p.first_planned_service_date
      FROM atlas.work_execution_plans p
      WHERE p.work_item_id=w.id AND p.organization_id=w.organization_id
        AND p.responsible_allocation_id=CASE WHEN a.allocation_role='participant'
          THEN primary_carrier.id ELSE a.id END
        AND p.plan_state IN ('active','needs_replan')
      ORDER BY CASE WHEN p.plan_state='active' THEN 0 ELSE 1 END,
        p.updated_at DESC,p.id DESC LIMIT 1
    ) plan ON true
    -- Only the assigned person's latest result classification, never its private note.
    LEFT JOIN LATERAL (
      SELECT r.result_kind
      FROM atlas.work_execution_results r
      WHERE a.allocation_role='responsible' AND r.work_item_id=w.id AND r.responsible_allocation_id=a.id
      ORDER BY r.reported_at DESC,r.id DESC LIMIT 1
    ) latest_result ON true
    -- The last plan event, not a changed creation date or rollover count,
    -- proves a deliberate reschedule. No plan event => no migration claim.
    LEFT JOIN LATERAL (
      SELECT e.event_kind,e.to_planned_service_date
      FROM atlas.work_execution_plan_events e
      WHERE e.organization_id=w.organization_id
        AND e.work_item_id=w.id AND e.plan_id=plan.id
      ORDER BY e.created_at DESC,e.id DESC LIMIT 1
    ) last_plan_event ON true
    LEFT JOIN LATERAL (
      SELECT count(*)::integer current_plan_count
      FROM atlas.work_execution_plans p
      WHERE p.work_item_id=w.id AND p.organization_id=w.organization_id
        AND p.plan_state IN ('active','needs_replan')
    ) plan_counts ON true
    LEFT JOIN LATERAL (
      SELECT EXISTS (
        SELECT 1 FROM atlas.company_work_native_ledger_relevance x
        WHERE x.work_item_id=w.id AND x.organization_id=w.organization_id
          AND x.ledger_id=(a.establishment_basis->>'nativeLedgerId')::uuid
          AND x.attribution_state='active'
          AND (
            x.evidence_kind IN ('owner_attested','participant_attested')
            OR (x.evidence_kind='source_verified' AND EXISTS (
              SELECT 1
              FROM atlas.company_work_native_ledger_exact_source_v1(
                x.work_item_id,x.ledger_id
              ) verified
              WHERE verified.source_schema=x.source_schema
                AND verified.source_table=x.source_table
                AND verified.source_id=x.source_id
            ))
          )
      ) has_relevance
    ) relevance ON true
    WHERE a.state='active'
      AND a.assignee_canonical_person_id=v_self
      AND a.assignee_membership_id IS NULL
      AND ((a.allocation_role='responsible' AND a.establishment_basis_kind IN (
        'person_connection_receiver_uptake','delegated_under_standing_scope',
        'ledger_connection_direct_assignment','original_subject_direct_assignment_v1'
      )) OR (a.allocation_role='participant'
        AND a.establishment_basis_kind IN ('native_person_self_participation_v1','native_person_direct_participation_v1')
        AND a.assigned_by_membership_id IS NULL
        AND primary_carrier.id IS NOT NULL
        AND primary_carrier.assignee_canonical_person_id<>v_self
        AND relevance.has_relevance
        AND atlas.person_has_native_ledger_connection_v1(w.organization_id,
          (a.establishment_basis->>'nativeLedgerId')::uuid,primary_carrier.assignee_canonical_person_id)
        AND NOT EXISTS(SELECT 1 FROM atlas.work_item_context_links c
          WHERE c.organization_id=w.organization_id AND c.work_item_id=w.id
            AND NOT (
              (c.subject_domain='spatial' AND c.subject_kind='growing_object')
              OR (c.subject_domain='temporal' AND c.subject_kind='occurrence'
                AND atlas.has_current_subject_disclosure_v1((a.establishment_basis->>'nativeLedgerId')::uuid,
                    v_self,'event','occurrence',c.subject_id,'identity'))
            ))
        AND NOT EXISTS(SELECT 1 FROM atlas.work_allocations other
          WHERE other.work_item_id=w.id AND other.state='active'
            AND other.assignee_canonical_person_id=v_self AND other.id<>a.id)
      ))
      AND w.work_state='open'
      -- Preserve November 12 ACCESS-02 for EVERY allocation role before projection.
      AND coalesce(relevance.has_relevance,false)
      AND atlas.person_original_work_identity_disclosed_self_v1(w.organization_id,(a.establishment_basis->>'nativeLedgerId')::uuid,w.id,v_self)
      AND (p_after_allocation_id IS NULL OR a.id>p_after_allocation_id)
      AND atlas.person_has_native_ledger_connection_v1(
        w.organization_id,(a.establishment_basis->>'nativeLedgerId')::uuid,v_self
      )
    ORDER BY a.id
    LIMIT p_limit+1
  ), numbered AS (
    SELECT e.*,row_number() OVER (ORDER BY e.allocation_id) rn
    FROM eligible e
  )
  SELECT
    coalesce(jsonb_agg(
      jsonb_build_object(
        'workItemId',r.work_id,'allocationId',r.allocation_id,
        'allocationRole',r.allocation_role,
        'organizationId',r.organization_id,'ledgerId',r.ledger_id,
        'title',r.title,'instructions',r.instructions,
        'resultContractKey',r.result_contract_key,
        'latestResultKind',r.latest_result_kind,
        'establishmentBasisKind',r.establishment_basis_kind,
        'allocatedAt',r.allocated_at,'planId',r.plan_id,
        'planState',r.plan_state,'workOn',r.planned_service_date,
        'exposureDate',r.exposure_service_date,
        'verifiedMovedFromDate',r.verified_moved_from_date,
        'workRelevanceVerified',r.has_relevance,
        'canPlace',false,
        'scheduleState',CASE
          WHEN r.current_plan_count>1 THEN 'conflict'
          WHEN r.plan_id IS NULL AND r.current_plan_count>0 THEN 'unverified_plan'
          WHEN r.plan_id IS NULL THEN 'unscheduled'
          WHEN r.plan_state='needs_replan' THEN 'needs_replan'
          WHEN r.plan_state='active' AND
            r.planned_service_date IS NOT NULL AND
            r.exposure_service_date IS NOT NULL THEN 'scheduled'
          ELSE 'unverified_plan'
        END
      ) ORDER BY r.allocation_id
    ) FILTER(WHERE r.rn<=p_limit),'[]'::jsonb),
    count(*)>p_limit,
    (array_agg(r.allocation_id ORDER BY r.rn) FILTER (WHERE r.rn=p_limit))[1]
  INTO v_items,v_more,v_next
  FROM numbered r;

  RETURN jsonb_build_object(
    'ok',true,'contractVersion','connected_person_my_work_v2',
    'personId',v_self,'items',v_items,
    'hasMore',v_more,'nextAllocationId',CASE WHEN v_more THEN v_next ELSE NULL END,
    'sourceScope','active_responsible_or_participating_person_native_ledger_work',
    'scheduleReadAcrossAllDates',true,
    'optionalRequestsExcluded',true,'noPersonalTaskCreated',true
  );
END
$old5$;
 IF target IS NULL OR NOT EXISTS(SELECT 1 FROM pg_proc p WHERE p.oid=target AND p.prosrc=expected AND p.prosecdef AND p.prorettype='jsonb'::regtype) THEN
   RAISE EXCEPTION 'Planning source preimage drift: atlas.connected_person_my_work_self_api_v2(integer,uuid)'; END IF;
END
$preflight$;

ALTER TABLE atlas.company_work_standing_assignment_scopes
 ADD COLUMN recipient_planning_proposed boolean NOT NULL DEFAULT false,
 ADD COLUMN recipient_planning_accepted boolean NOT NULL DEFAULT false,
 ADD CONSTRAINT exact_work_recipient_planning_term_v1 CHECK (
   (NOT recipient_planning_proposed OR (coverage_mode IS NOT DISTINCT FROM 'exact_work' AND covered_work_item_id IS NOT NULL AND worker_membership_id IS NULL))
   AND (NOT recipient_planning_accepted OR (recipient_planning_proposed AND accepted_at IS NOT NULL AND accepted_by_person_id IS NOT NULL AND accepted_by_person_id=worker_person_id))
   AND (scope_state<>'active' OR recipient_planning_proposed=recipient_planning_accepted)
 );

CREATE FUNCTION atlas.guard_exact_work_recipient_planning_term_v1()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $guard$
BEGIN
 IF TG_OP='INSERT' THEN
   IF NEW.recipient_planning_accepted OR (NEW.recipient_planning_proposed AND NEW.scope_state<>'proposed') THEN
     RAISE EXCEPTION 'Planning term requires separate signed acceptance' USING ERRCODE='23514'; END IF;
 ELSE
   IF NEW.recipient_planning_proposed IS DISTINCT FROM OLD.recipient_planning_proposed THEN
     RAISE EXCEPTION 'Planning proposal is immutable; propose a new agreement' USING ERRCODE='23514'; END IF;
   IF OLD.recipient_planning_proposed AND
     ROW(NEW.organization_id,NEW.ledger_id,NEW.worker_person_id,NEW.covered_work_item_id,
         NEW.coverage_mode,NEW.proposed_by_person_id,NEW.proposal_terms,NEW.valid_until)
     IS DISTINCT FROM
     ROW(OLD.organization_id,OLD.ledger_id,OLD.worker_person_id,OLD.covered_work_item_id,
         OLD.coverage_mode,OLD.proposed_by_person_id,OLD.proposal_terms,OLD.valid_until) THEN
     RAISE EXCEPTION 'Exact planning agreement terms are immutable' USING ERRCODE='23514'; END IF;
   IF NEW.recipient_planning_accepted IS DISTINCT FROM OLD.recipient_planning_accepted AND NOT (
      NOT OLD.recipient_planning_accepted AND NEW.recipient_planning_accepted
      AND OLD.scope_state='proposed' AND NEW.scope_state='active'
      AND auth.uid() IS NOT NULL AND atlas.current_person_id_v1()=OLD.worker_person_id
      AND NEW.accepted_by_person_id=OLD.worker_person_id AND NEW.accepted_at IS NOT NULL
   ) THEN RAISE EXCEPTION 'Planning acceptance is immutable signed evidence' USING ERRCODE='42501'; END IF;
   IF OLD.recipient_planning_accepted AND
      ROW(NEW.accepted_at,NEW.accepted_by_person_id) IS DISTINCT FROM ROW(OLD.accepted_at,OLD.accepted_by_person_id)
   THEN RAISE EXCEPTION 'Planning consent evidence is immutable' USING ERRCODE='23514'; END IF;
 END IF;
 RETURN NEW;
END
$guard$;
REVOKE ALL ON FUNCTION atlas.guard_exact_work_recipient_planning_term_v1() FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER exact_work_recipient_planning_term_guard_v1 BEFORE INSERT OR UPDATE
 ON atlas.company_work_standing_assignment_scopes FOR EACH ROW
 EXECUTE FUNCTION atlas.guard_exact_work_recipient_planning_term_v1();

-- Same proposal and response mechanisms, versioned explicit boolean transport.
-- Old public callers keep the old false term; no retroactive entitlement.
CREATE FUNCTION atlas.propose_native_ledger_exact_work_scope_owner_self_api_v2(
 p_organization_id uuid,p_ledger_id uuid,p_worker_person_id uuid,p_work_item_id uuid,
 p_terms text,p_valid_until timestamptz,p_recipient_planning boolean
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $fn$
DECLARE
 v_owner uuid;v_work atlas.work_items%rowtype;
 v_scope atlas.company_work_standing_assignment_scopes%rowtype;
 v_terms text:=nullif(btrim(coalesce(p_terms,'')),'');
BEGIN
 IF p_recipient_planning IS NULL OR auth.uid() IS NULL OR p_worker_person_id IS NULL OR p_work_item_id IS NULL
   OR v_terms IS NULL OR length(v_terms) NOT BETWEEN 30 AND 3000
   OR (p_valid_until IS NOT NULL AND p_valid_until<=now()) THEN
   RAISE EXCEPTION 'Exact Work, Person and bounded terms required' USING ERRCODE='22023';
 END IF;
 v_owner:=atlas.company_work_native_ledger_owner_self_v1(p_organization_id,p_ledger_id);
 IF v_owner=p_worker_person_id OR NOT atlas.person_has_native_ledger_connection_v1(
   p_organization_id,p_ledger_id,p_worker_person_id) THEN
   RAISE EXCEPTION 'Another connected Person and native Ledger owner required'
    USING ERRCODE='42501'; END IF;
 SELECT * INTO v_work FROM atlas.work_items
 WHERE id=p_work_item_id AND organization_id=p_organization_id FOR SHARE;
 IF v_work.id IS NULL OR v_work.work_state<>'open' OR
   (v_work.result_contract_key IS NULL
    AND coalesce(v_work.source_object_type,'') NOT IN ('legacy_task','personal_dated_task')) THEN
   RAISE EXCEPTION 'Open original Work with lawful Result contract required'
    USING ERRCODE='23514'; END IF;
 IF p_recipient_planning AND (
    v_work.source_object_type IS DISTINCT FROM 'ledger_work_intake'
    OR v_work.result_contract_key IS DISTINCT FROM 'ordinary_company_work_worker_attestation_v1'
    OR NOT EXISTS(SELECT 1 FROM atlas.ledger_work_intakes i
      WHERE i.id=v_work.source_object_id AND i.work_item_id=v_work.id
        AND i.organization_id=p_organization_id AND i.ledger_id=p_ledger_id
        AND i.submitted_by_person_id=v_owner AND i.review_state='accepted_for_ledger'
        AND i.attention_date_proposal IS NULL)
    OR EXISTS(SELECT 1 FROM atlas.work_item_context_links c WHERE c.work_item_id=v_work.id)
    OR EXISTS(SELECT 1 FROM atlas.work_execution_plans p WHERE p.work_item_id=v_work.id
        AND p.plan_state IN ('active','needs_replan'))
 ) THEN RAISE EXCEPTION 'Recipient planning requires ordinary undated native original without other context'
    USING ERRCODE='23514'; END IF;
 IF EXISTS(SELECT 1 FROM atlas.work_item_context_links l
    WHERE l.organization_id=v_work.organization_id AND l.work_item_id=v_work.id
    AND l.subject_domain='spatial' AND l.subject_kind='growing_object') THEN
   RAISE EXCEPTION 'Protected spatial Work requires separate original Subject authority'
    USING ERRCODE='42501'; END IF;
 IF NOT EXISTS(SELECT 1 FROM atlas.company_work_native_ledger_relevance rel
   WHERE rel.organization_id=p_organization_id AND rel.ledger_id=p_ledger_id
     AND rel.work_item_id=v_work.id AND rel.attribution_state='active'
     AND (rel.evidence_kind='owner_attested' OR
       (rel.evidence_kind='source_verified' AND EXISTS(
        SELECT 1 FROM atlas.company_work_native_ledger_exact_source_v1(
          rel.work_item_id,rel.ledger_id) proof
        WHERE proof.source_schema=rel.source_schema
          AND proof.source_table=rel.source_table
          AND proof.source_id=rel.source_id)))) THEN
   RAISE EXCEPTION 'Exact established native Ledger Work relevance required'
    USING ERRCODE='23514'; END IF;
 IF EXISTS(SELECT 1 FROM atlas.work_allocations a
   WHERE a.work_item_id=v_work.id AND a.organization_id=p_organization_id
     AND a.state='active' AND a.allocation_role='responsible') THEN
   RAISE EXCEPTION 'Current responsible allocation needs governed transfer'
    USING ERRCODE='23514'; END IF;
 IF EXISTS(SELECT 1 FROM atlas.company_work_standing_assignment_scopes s
   WHERE s.organization_id=p_organization_id AND s.ledger_id=p_ledger_id
     AND s.worker_person_id=p_worker_person_id AND s.coverage_mode='exact_work'
     AND s.covered_work_item_id=v_work.id AND s.scope_state IN ('proposed','active')
     AND (s.valid_until IS NULL OR s.valid_until>now())) THEN
   RAISE EXCEPTION 'Exact Work scope already exists' USING ERRCODE='23505'; END IF;
 INSERT INTO atlas.company_work_standing_assignment_scopes(
   organization_id,ledger_id,worker_membership_id,worker_person_id,
   position_id,position_appointment_id,organization_unit_id,
   covered_operation_class,covered_work_item_id,coverage_mode,
   proposed_by_person_id,proposed_by_membership_id,proposal_terms,valid_until,recipient_planning_proposed
 ) VALUES (p_organization_id,p_ledger_id,NULL,p_worker_person_id,
   NULL,NULL,NULL,NULL,v_work.id,'exact_work',v_owner,NULL,v_terms,p_valid_until,p_recipient_planning)
 RETURNING * INTO v_scope;
 RETURN jsonb_build_object('ok',true,'contractVersion','native_ledger_standing_scope_v1',
   'scopeId',v_scope.id,'state','proposed','organizationId',p_organization_id,
   'ledgerId',p_ledger_id,'workerPersonId',p_worker_person_id,
   'coverageMode','exact_work','coveredWorkItemId',v_work.id,
   'recipientPlanningProposed',v_scope.recipient_planning_proposed,
   'recipientPlanningAccepted',false,'workerConsentRecorded',false,'workAssigned',false,
   'newWorkCreated',false,'employeeSeatRequired',false);
END
$fn$;
CREATE FUNCTION atlas.respond_native_ledger_standing_scope_self_api_v2(
 p_scope_id uuid,p_decision text,p_accept_recipient_planning boolean
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $fn$
DECLARE
 v_self uuid:=atlas.current_person_id_v1();
 v_scope atlas.company_work_standing_assignment_scopes%ROWTYPE;
 v_decision text:=lower(btrim(coalesce(p_decision,'')));
BEGIN
 IF auth.uid() IS NULL OR v_self IS NULL OR p_scope_id IS NULL OR
    v_decision NOT IN ('accept','decline') THEN
   RAISE EXCEPTION 'Signed-in Person and exact decision required' USING ERRCODE='42501';
 END IF;
 SELECT * INTO v_scope FROM atlas.company_work_standing_assignment_scopes
    WHERE id=p_scope_id FOR UPDATE;
 IF v_scope.id IS NULL OR v_scope.worker_person_id IS DISTINCT FROM v_self OR
    v_scope.scope_state<>'proposed' OR v_scope.worker_membership_id IS NOT NULL THEN
   RAISE EXCEPTION 'No available native Person standing proposal' USING ERRCODE='42501';
 END IF;
 IF p_accept_recipient_planning IS NULL OR
    (v_decision='accept' AND p_accept_recipient_planning IS DISTINCT FROM v_scope.recipient_planning_proposed)
    OR (v_decision='decline' AND p_accept_recipient_planning) THEN
   RAISE EXCEPTION 'Explicit acceptance of the exact proposed planning term required' USING ERRCODE='23514';
 END IF;
 IF v_decision='decline' THEN
   UPDATE atlas.company_work_standing_assignment_scopes
     SET scope_state='declined',declined_at=now()
     WHERE id=v_scope.id;
   RETURN jsonb_build_object('ok',true,'contractVersion','native_ledger_standing_scope_v1',
     'scopeId',v_scope.id,'state','declined','assignmentCreated',false);
 END IF;
 IF (v_scope.valid_until IS NOT NULL AND v_scope.valid_until<=now()) OR
    NOT atlas.person_has_native_ledger_connection_v1(
      v_scope.organization_id,v_scope.ledger_id,v_self) THEN
   RAISE EXCEPTION 'Original Ledger connection or proposal is no longer effective'
     USING ERRCODE='23514';
 END IF;
 UPDATE atlas.company_work_standing_assignment_scopes SET
   scope_state='active',accepted_at=now(),accepted_by_person_id=v_self,
   recipient_planning_accepted=p_accept_recipient_planning
   WHERE id=v_scope.id;
 RETURN jsonb_build_object('ok',true,'contractVersion','native_ledger_standing_scope_v1',
   'scopeId',v_scope.id,'state','active','recipientPlanningAccepted',p_accept_recipient_planning,'personConsentRecorded',true,
   'assignmentCreated',false,'employeeSeatRequired',false);
END
$fn$;
REVOKE ALL ON FUNCTION atlas.propose_native_ledger_exact_work_scope_owner_self_api_v2(uuid,uuid,uuid,uuid,text,timestamptz,boolean),
 atlas.respond_native_ledger_standing_scope_self_api_v2(uuid,text,boolean) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.propose_native_ledger_exact_work_scope_owner_self_api_v2(
 p_organization_id uuid,p_ledger_id uuid,p_worker_person_id uuid,p_work_item_id uuid,
 p_terms text,p_valid_until timestamptz,p_recipient_planning boolean
) RETURNS jsonb LANGUAGE sql SECURITY DEFINER SET search_path='' AS $fn$
 SELECT atlas.propose_native_ledger_exact_work_scope_owner_self_api_v2($1,$2,$3,$4,$5,$6,$7);
$fn$;
CREATE FUNCTION public.respond_native_ledger_standing_scope_self_api_v2(
 p_scope_id uuid,p_decision text,p_accept_recipient_planning boolean
) RETURNS jsonb LANGUAGE sql SECURITY DEFINER SET search_path='' AS $fn$
 SELECT atlas.respond_native_ledger_standing_scope_self_api_v2($1,$2,$3);
$fn$;
REVOKE ALL ON FUNCTION public.propose_native_ledger_exact_work_scope_owner_self_api_v2(uuid,uuid,uuid,uuid,text,timestamptz,boolean),
 public.respond_native_ledger_standing_scope_self_api_v2(uuid,text,boolean) FROM PUBLIC,anon,service_role;
GRANT EXECUTE ON FUNCTION public.propose_native_ledger_exact_work_scope_owner_self_api_v2(uuid,uuid,uuid,uuid,text,timestamptz,boolean),
 public.respond_native_ledger_standing_scope_self_api_v2(uuid,text,boolean) TO authenticated;

-- One private predicate. Current signed Person, exact native Work and current
-- accepted scope; no inferred scheduling from free text or a Ledger seat.
-- Only recipient-origin plans may be changed; governing plans stay untouched.
CREATE FUNCTION atlas.exact_native_work_recipient_planning_allowed_v1(
 p_work_id uuid,p_allocation_id uuid,p_person_id uuid
) RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $fn$
 SELECT auth.uid() IS NOT NULL AND p_person_id IS NOT NULL
   AND p_person_id=atlas.current_person_id_v1()
   AND EXISTS(
    SELECT 1 FROM atlas.work_items w
    JOIN atlas.work_allocations a ON a.work_item_id=w.id AND a.organization_id=w.organization_id
    JOIN atlas.company_work_standing_assignment_scopes s ON s.id::text=a.establishment_basis->>'scopeId'
    JOIN atlas.ledger_work_intakes i ON i.id=w.source_object_id AND i.work_item_id=w.id
      AND i.organization_id=w.organization_id AND i.ledger_id=s.ledger_id
    WHERE w.id=p_work_id AND a.id=p_allocation_id AND w.work_state='open'
      AND w.source_object_type='ledger_work_intake'
      AND w.result_contract_key='ordinary_company_work_worker_attestation_v1'
      AND i.review_state='accepted_for_ledger' AND i.attention_date_proposal IS NULL
      AND i.submitted_by_person_id=s.proposed_by_person_id
      AND a.allocation_role='responsible' AND a.state='active' AND a.assignee_membership_id IS NULL
      AND a.assignee_canonical_person_id=p_person_id AND a.establishment_basis_kind='delegated_under_standing_scope'
      AND a.establishment_basis->>'nativeLedgerId'=s.ledger_id::text
      AND s.organization_id=w.organization_id AND s.covered_work_item_id=w.id AND s.coverage_mode='exact_work'
      AND s.worker_membership_id IS NULL AND s.worker_person_id=p_person_id
      AND s.scope_state='active' AND s.accepted_by_person_id=p_person_id AND s.accepted_at IS NOT NULL
      AND (a.establishment_basis->>'scopeAcceptedAt')::timestamptz=s.accepted_at
      AND s.recipient_planning_proposed AND s.recipient_planning_accepted
      AND (s.valid_until IS NULL OR s.valid_until>now())
      AND EXISTS(SELECT 1 FROM atlas.principals issuer JOIN atlas.principal_ledger_authorities grantor
        ON grantor.principal_id=issuer.id AND grantor.ledger_id=s.ledger_id
        AND grantor.authority_kind='root_governing' AND grantor.status='active'
        WHERE issuer.person_id=s.proposed_by_person_id AND issuer.status='active')
      AND atlas.person_has_native_ledger_connection_v1(w.organization_id,s.ledger_id,p_person_id)
      AND atlas.person_original_work_identity_disclosed_self_v1(w.organization_id,s.ledger_id,w.id,p_person_id)
      AND EXISTS(SELECT 1 FROM atlas.company_work_native_ledger_relevance rel
        WHERE rel.work_item_id=w.id AND rel.organization_id=w.organization_id
          AND rel.ledger_id=s.ledger_id AND rel.attribution_state='active'
          AND (rel.evidence_kind='owner_attested' OR
            (rel.evidence_kind='source_verified' AND EXISTS(SELECT 1
              FROM atlas.company_work_native_ledger_exact_source_v1(w.id,s.ledger_id) proof
              WHERE proof.source_schema=rel.source_schema AND proof.source_table=rel.source_table
                AND proof.source_id=rel.source_id))))
      AND NOT EXISTS(SELECT 1 FROM atlas.work_item_context_links c WHERE c.work_item_id=w.id)
      AND (SELECT count(*) FROM atlas.work_execution_plans p WHERE p.work_item_id=w.id
           AND p.plan_state IN ('active','needs_replan'))<=1
      AND NOT EXISTS(SELECT 1 FROM atlas.work_execution_plans p WHERE p.work_item_id=w.id
         AND p.plan_state IN ('active','needs_replan') AND
         (p.responsible_allocation_id IS DISTINCT FROM a.id OR p.planned_by_membership_id IS NOT NULL
           OR p.metadata->>'source' IS DISTINCT FROM 'person_self_place_v1'
           OR p.metadata->>'actorPersonId' IS DISTINCT FROM p_person_id::text
           OR coalesce(p.metadata->>'sourceChange','person_self_place_v1')<>'person_self_place_v1'))
   );
$fn$;
REVOKE ALL ON FUNCTION atlas.exact_native_work_recipient_planning_allowed_v1(uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

-- Preserve existing signature, attributes, owner and grants. Only body changes.
DO $patch$
DECLARE target regprocedure; old_body text; new_body text; d text; before_acl aclitem[]; before_owner oid;
BEGIN
 target:='atlas.propose_native_ledger_exact_work_scope_owner_self_api_v1(uuid,uuid,uuid,uuid,text,timestamptz)'::regprocedure;
 old_body:=$old0$
DECLARE
 v_owner uuid;v_work atlas.work_items%rowtype;
 v_scope atlas.company_work_standing_assignment_scopes%rowtype;
 v_terms text:=nullif(btrim(coalesce(p_terms,'')),'');
BEGIN
 IF auth.uid() IS NULL OR p_worker_person_id IS NULL OR p_work_item_id IS NULL
   OR v_terms IS NULL OR length(v_terms) NOT BETWEEN 30 AND 3000
   OR (p_valid_until IS NOT NULL AND p_valid_until<=now()) THEN
   RAISE EXCEPTION 'Exact Work, Person and bounded terms required' USING ERRCODE='22023';
 END IF;
 v_owner:=atlas.company_work_native_ledger_owner_self_v1(p_organization_id,p_ledger_id);
 IF v_owner=p_worker_person_id OR NOT atlas.person_has_native_ledger_connection_v1(
   p_organization_id,p_ledger_id,p_worker_person_id) THEN
   RAISE EXCEPTION 'Another connected Person and native Ledger owner required'
    USING ERRCODE='42501'; END IF;
 SELECT * INTO v_work FROM atlas.work_items
 WHERE id=p_work_item_id AND organization_id=p_organization_id FOR SHARE;
 IF v_work.id IS NULL OR v_work.work_state<>'open' OR
   (v_work.result_contract_key IS NULL
    AND coalesce(v_work.source_object_type,'') NOT IN ('legacy_task','personal_dated_task')) THEN
   RAISE EXCEPTION 'Open original Work with lawful Result contract required'
    USING ERRCODE='23514'; END IF;
 IF EXISTS(SELECT 1 FROM atlas.work_item_context_links l
    WHERE l.organization_id=v_work.organization_id AND l.work_item_id=v_work.id
    AND l.subject_domain='spatial' AND l.subject_kind='growing_object') THEN
   RAISE EXCEPTION 'Protected spatial Work requires separate original Subject authority'
    USING ERRCODE='42501'; END IF;
 IF NOT EXISTS(SELECT 1 FROM atlas.company_work_native_ledger_relevance rel
   WHERE rel.organization_id=p_organization_id AND rel.ledger_id=p_ledger_id
     AND rel.work_item_id=v_work.id AND rel.attribution_state='active'
     AND (rel.evidence_kind='owner_attested' OR
       (rel.evidence_kind='source_verified' AND EXISTS(
        SELECT 1 FROM atlas.company_work_native_ledger_exact_source_v1(
          rel.work_item_id,rel.ledger_id) proof
        WHERE proof.source_schema=rel.source_schema
          AND proof.source_table=rel.source_table
          AND proof.source_id=rel.source_id)))) THEN
   RAISE EXCEPTION 'Exact established native Ledger Work relevance required'
    USING ERRCODE='23514'; END IF;
 IF EXISTS(SELECT 1 FROM atlas.work_allocations a
   WHERE a.work_item_id=v_work.id AND a.organization_id=p_organization_id
     AND a.state='active' AND a.allocation_role='responsible') THEN
   RAISE EXCEPTION 'Current responsible allocation needs governed transfer'
    USING ERRCODE='23514'; END IF;
 IF EXISTS(SELECT 1 FROM atlas.company_work_standing_assignment_scopes s
   WHERE s.organization_id=p_organization_id AND s.ledger_id=p_ledger_id
     AND s.worker_person_id=p_worker_person_id AND s.coverage_mode='exact_work'
     AND s.covered_work_item_id=v_work.id AND s.scope_state IN ('proposed','active')
     AND (s.valid_until IS NULL OR s.valid_until>now())) THEN
   RAISE EXCEPTION 'Exact Work scope already exists' USING ERRCODE='23505'; END IF;
 INSERT INTO atlas.company_work_standing_assignment_scopes(
   organization_id,ledger_id,worker_membership_id,worker_person_id,
   position_id,position_appointment_id,organization_unit_id,
   covered_operation_class,covered_work_item_id,coverage_mode,
   proposed_by_person_id,proposed_by_membership_id,proposal_terms,valid_until
 ) VALUES (p_organization_id,p_ledger_id,NULL,p_worker_person_id,
   NULL,NULL,NULL,NULL,v_work.id,'exact_work',v_owner,NULL,v_terms,p_valid_until)
 RETURNING * INTO v_scope;
 RETURN jsonb_build_object('ok',true,'contractVersion','native_ledger_standing_scope_v1',
   'scopeId',v_scope.id,'state','proposed','organizationId',p_organization_id,
   'ledgerId',p_ledger_id,'workerPersonId',p_worker_person_id,
   'coverageMode','exact_work','coveredWorkItemId',v_work.id,
   'workerConsentRecorded',false,'workAssigned',false,
   'newWorkCreated',false,'employeeSeatRequired',false);
END
$old0$;
 new_body:=$new0$
BEGIN
 RETURN atlas.propose_native_ledger_exact_work_scope_owner_self_api_v2(p_organization_id,p_ledger_id,p_worker_person_id,p_work_item_id,p_terms,p_valid_until,false);
END
$new0$;
 SELECT proacl,proowner INTO before_acl,before_owner FROM pg_proc WHERE oid=target;
 d:=pg_get_functiondef(target);
 IF (SELECT prosrc FROM pg_proc WHERE oid=target) IS DISTINCT FROM old_body OR
    length(d)-length(replace(d,old_body,''))<>length(old_body) THEN
   RAISE EXCEPTION 'Exact planning patch anchor drift: atlas.propose_native_ledger_exact_work_scope_owner_self_api_v1(uuid,uuid,uuid,uuid,text,timestamptz)'; END IF;
 EXECUTE replace(d,old_body,new_body);
 IF NOT EXISTS(SELECT 1 FROM pg_proc WHERE oid=target AND prosrc=new_body AND proowner=before_owner
      AND proacl IS NOT DISTINCT FROM before_acl) THEN
   RAISE EXCEPTION 'Planning patch source/ACL readback mismatch: atlas.propose_native_ledger_exact_work_scope_owner_self_api_v1(uuid,uuid,uuid,uuid,text,timestamptz)'; END IF;
 target:='atlas.respond_native_ledger_standing_scope_self_api_v1(uuid,text)'::regprocedure;
 old_body:=$old1$
DECLARE
 v_self uuid:=atlas.current_person_id_v1();
 v_scope atlas.company_work_standing_assignment_scopes%ROWTYPE;
 v_decision text:=lower(btrim(coalesce(p_decision,'')));
BEGIN
 IF auth.uid() IS NULL OR v_self IS NULL OR p_scope_id IS NULL OR
    v_decision NOT IN ('accept','decline') THEN
   RAISE EXCEPTION 'Signed-in Person and exact decision required' USING ERRCODE='42501';
 END IF;
 SELECT * INTO v_scope FROM atlas.company_work_standing_assignment_scopes
    WHERE id=p_scope_id FOR UPDATE;
 IF v_scope.id IS NULL OR v_scope.worker_person_id IS DISTINCT FROM v_self OR
    v_scope.scope_state<>'proposed' OR v_scope.worker_membership_id IS NOT NULL THEN
   RAISE EXCEPTION 'No available native Person standing proposal' USING ERRCODE='42501';
 END IF;
 IF v_decision='decline' THEN
   UPDATE atlas.company_work_standing_assignment_scopes
     SET scope_state='declined',declined_at=now()
     WHERE id=v_scope.id;
   RETURN jsonb_build_object('ok',true,'contractVersion','native_ledger_standing_scope_v1',
     'scopeId',v_scope.id,'state','declined','assignmentCreated',false);
 END IF;
 IF (v_scope.valid_until IS NOT NULL AND v_scope.valid_until<=now()) OR
    NOT atlas.person_has_native_ledger_connection_v1(
      v_scope.organization_id,v_scope.ledger_id,v_self) THEN
   RAISE EXCEPTION 'Original Ledger connection or proposal is no longer effective'
     USING ERRCODE='23514';
 END IF;
 UPDATE atlas.company_work_standing_assignment_scopes SET
   scope_state='active',accepted_at=now(),accepted_by_person_id=v_self
   WHERE id=v_scope.id;
 RETURN jsonb_build_object('ok',true,'contractVersion','native_ledger_standing_scope_v1',
   'scopeId',v_scope.id,'state','active','personConsentRecorded',true,
   'assignmentCreated',false,'employeeSeatRequired',false);
END
$old1$;
 new_body:=$new1$
BEGIN
 RETURN atlas.respond_native_ledger_standing_scope_self_api_v2(p_scope_id,p_decision,false);
END
$new1$;
 SELECT proacl,proowner INTO before_acl,before_owner FROM pg_proc WHERE oid=target;
 d:=pg_get_functiondef(target);
 IF (SELECT prosrc FROM pg_proc WHERE oid=target) IS DISTINCT FROM old_body OR
    length(d)-length(replace(d,old_body,''))<>length(old_body) THEN
   RAISE EXCEPTION 'Exact planning patch anchor drift: atlas.respond_native_ledger_standing_scope_self_api_v1(uuid,text)'; END IF;
 EXECUTE replace(d,old_body,new_body);
 IF NOT EXISTS(SELECT 1 FROM pg_proc WHERE oid=target AND prosrc=new_body AND proowner=before_owner
      AND proacl IS NOT DISTINCT FROM before_acl) THEN
   RAISE EXCEPTION 'Planning patch source/ACL readback mismatch: atlas.respond_native_ledger_standing_scope_self_api_v1(uuid,text)'; END IF;
 target:='atlas.native_ledger_standing_scopes_self_api_v1()'::regprocedure;
 old_body:=$old2$
DECLARE
 v_self uuid:=atlas.current_person_id_v1();
 v_incoming jsonb;
 v_outgoing jsonb;
BEGIN
 IF auth.uid() IS NULL OR v_self IS NULL THEN
   RAISE EXCEPTION 'Signed-in canonical Person required' USING ERRCODE='42501';
 END IF;
 SELECT coalesce(jsonb_agg(jsonb_build_object(
   'scopeId',s.id,'organizationId',s.organization_id,
   'ledgerId',s.ledger_id,'workerPersonId',s.worker_person_id,
   'organizationUnitId',s.organization_unit_id,'operationClass',s.covered_operation_class,
   'coveredWorkItemId',s.covered_work_item_id,'coverageMode',s.coverage_mode,
   'proposalTerms',s.proposal_terms,
   'state',s.scope_state,'acceptedAt',s.accepted_at,'validUntil',s.valid_until)
   ORDER BY s.proposed_at,s.id),'[]'::jsonb) INTO v_incoming
 FROM atlas.company_work_standing_assignment_scopes s
 WHERE s.worker_person_id=v_self AND s.worker_membership_id IS NULL
   AND s.scope_state IN ('proposed','active')
   AND atlas.person_has_native_ledger_connection_v1(
     s.organization_id,s.ledger_id,v_self);
 SELECT coalesce(jsonb_agg(jsonb_build_object(
   'scopeId',s.id,'organizationId',s.organization_id,
   'ledgerId',s.ledger_id,'workerPersonId',s.worker_person_id,
   'organizationUnitId',s.organization_unit_id,'operationClass',s.covered_operation_class,
   'coveredWorkItemId',s.covered_work_item_id,'coverageMode',s.coverage_mode,
   'proposalTerms',s.proposal_terms,
   'state',s.scope_state,'acceptedAt',s.accepted_at,'validUntil',s.valid_until)
   ORDER BY s.proposed_at,s.id),'[]'::jsonb) INTO v_outgoing
 FROM atlas.company_work_standing_assignment_scopes s
 WHERE s.proposed_by_person_id=v_self AND s.worker_membership_id IS NULL
   AND s.scope_state IN ('proposed','active');
 RETURN jsonb_build_object(
  'ok',true,'contractVersion','native_ledger_standing_scope_v1',
  'incoming',v_incoming,'outgoing',v_outgoing,
  'standingAcceptanceIsNotWorkAcceptance',true);
END
$old2$;
 new_body:=$new2$
DECLARE
 v_self uuid:=atlas.current_person_id_v1();
 v_incoming jsonb;
 v_outgoing jsonb;
BEGIN
 IF auth.uid() IS NULL OR v_self IS NULL THEN
   RAISE EXCEPTION 'Signed-in canonical Person required' USING ERRCODE='42501';
 END IF;
 SELECT coalesce(jsonb_agg(jsonb_build_object(
   'scopeId',s.id,'organizationId',s.organization_id,
   'ledgerId',s.ledger_id,'workerPersonId',s.worker_person_id,
   'organizationUnitId',s.organization_unit_id,'operationClass',s.covered_operation_class,
   'coveredWorkItemId',s.covered_work_item_id,'coverageMode',s.coverage_mode,
   'proposalTerms',s.proposal_terms,
   'recipientPlanningProposed',s.recipient_planning_proposed,'recipientPlanningAccepted',s.recipient_planning_accepted,
   'state',s.scope_state,'acceptedAt',s.accepted_at,'validUntil',s.valid_until)
   ORDER BY s.proposed_at,s.id),'[]'::jsonb) INTO v_incoming
 FROM atlas.company_work_standing_assignment_scopes s
 WHERE s.worker_person_id=v_self AND s.worker_membership_id IS NULL
   AND s.scope_state IN ('proposed','active')
   AND atlas.person_has_native_ledger_connection_v1(
     s.organization_id,s.ledger_id,v_self);
 SELECT coalesce(jsonb_agg(jsonb_build_object(
   'scopeId',s.id,'organizationId',s.organization_id,
   'ledgerId',s.ledger_id,'workerPersonId',s.worker_person_id,
   'organizationUnitId',s.organization_unit_id,'operationClass',s.covered_operation_class,
   'coveredWorkItemId',s.covered_work_item_id,'coverageMode',s.coverage_mode,
   'proposalTerms',s.proposal_terms,
   'recipientPlanningProposed',s.recipient_planning_proposed,'recipientPlanningAccepted',s.recipient_planning_accepted,
   'state',s.scope_state,'acceptedAt',s.accepted_at,'validUntil',s.valid_until)
   ORDER BY s.proposed_at,s.id),'[]'::jsonb) INTO v_outgoing
 FROM atlas.company_work_standing_assignment_scopes s
 WHERE s.proposed_by_person_id=v_self AND s.worker_membership_id IS NULL
   AND s.scope_state IN ('proposed','active');
 RETURN jsonb_build_object(
  'ok',true,'contractVersion','native_ledger_standing_scope_v1',
  'incoming',v_incoming,'outgoing',v_outgoing,
  'standingAcceptanceIsNotWorkAcceptance',true);
END
$new2$;
 SELECT proacl,proowner INTO before_acl,before_owner FROM pg_proc WHERE oid=target;
 d:=pg_get_functiondef(target);
 IF (SELECT prosrc FROM pg_proc WHERE oid=target) IS DISTINCT FROM old_body OR
    length(d)-length(replace(d,old_body,''))<>length(old_body) THEN
   RAISE EXCEPTION 'Exact planning patch anchor drift: atlas.native_ledger_standing_scopes_self_api_v1()'; END IF;
 EXECUTE replace(d,old_body,new_body);
 IF NOT EXISTS(SELECT 1 FROM pg_proc WHERE oid=target AND prosrc=new_body AND proowner=before_owner
      AND proacl IS NOT DISTINCT FROM before_acl) THEN
   RAISE EXCEPTION 'Planning patch source/ACL readback mismatch: atlas.native_ledger_standing_scopes_self_api_v1()'; END IF;
 target:='atlas.connected_person_place_work_self_api_v1(uuid,date,text)'::regprocedure;
 old_body:=$old3$
declare v_person uuid;v_w atlas.work_items%rowtype;v_a atlas.work_allocations%rowtype;
 v_ledger uuid;v_old atlas.work_execution_plans%rowtype;
 v_plan atlas.work_execution_plans%rowtype;v_window jsonb;v_kind text;
 v_reason text:=nullif(btrim(coalesce(p_reason,'')),'');
begin
 if auth.uid() is null or (atlas.reality_access_self_api_v1()->>'state') is distinct from 'ready'
 then raise exception 'Signed-in canonical Person required' using errcode='42501';end if;
 v_person:=atlas.current_person_id_v1();
 if p_work_item_id is null or v_reason is null or length(v_reason) not between 12 and 1200
 then raise exception 'Exact Work and meaningful placement reason required' using errcode='22023';end if;
 perform pg_advisory_xact_lock(hashtextextended(
   'atlas.company_work.responsibility:'||p_work_item_id::text,0));
 perform pg_advisory_xact_lock(hashtextextended(
   'atlas.company_work.plan:'||p_work_item_id::text,0));
 select * into v_w from atlas.work_items where id=p_work_item_id and work_state='open' for update;
 if v_w.id is null then raise exception 'Open Company Work required' using errcode='23514';end if;
 select * into v_a from atlas.work_allocations a
  where a.work_item_id=v_w.id and a.organization_id=v_w.organization_id
   and a.allocation_role='responsible' and a.state='active'
   and a.assignee_membership_id is null
   and a.assignee_canonical_person_id=v_person
   and a.establishment_basis_kind in ('person_connection_receiver_uptake','delegated_under_standing_scope','ledger_connection_direct_assignment','original_subject_direct_assignment_v1')
  order by a.allocated_at desc,a.id desc limit 1;
 if v_a.id is null then raise exception 'Only the active responsible Person may place their accepted Work' using errcode='42501';end if;
 v_ledger:=(v_a.establishment_basis->>'nativeLedgerId')::uuid;
 if v_ledger is null
   or not atlas.person_has_native_ledger_connection_v1(v_w.organization_id,v_ledger,v_person)
   or not exists(select 1 from atlas.company_work_native_ledger_relevance r
     where r.organization_id=v_w.organization_id and r.work_item_id=v_w.id
      and r.ledger_id=v_ledger and r.attribution_state='active')
 then raise exception 'Exact current Ledger connection and Work relevance required' using errcode='42501';end if;

 if not atlas.person_original_work_identity_disclosed_self_v1(v_w.organization_id,v_ledger,v_w.id,v_person)
 then raise exception 'Undisclosed original Work Subject unavailable' using errcode='42501';end if;
 -- Responsibility is not scheduling authority. Company execution plans
 -- may be placed/withdrawn only by actual native Ledger governors through
 -- this legacy endpoint until a separately delegated scheduler exists.
 perform atlas.company_work_native_ledger_owner_self_v1(v_w.organization_id,v_ledger);
 select * into v_old from atlas.work_execution_plans
   where work_item_id=v_w.id and organization_id=v_w.organization_id
     and plan_state in ('active','needs_replan') for update;
 if v_old.id is not null and v_old.responsible_allocation_id<>v_a.id
 then raise exception 'Existing plan belongs to another responsibility' using errcode='23514';end if;
 if v_old.id is not null and v_old.plan_state='active'
  and v_old.planned_service_date is not distinct from p_service_date
  and v_old.exposure_service_date is not distinct from p_service_date then
   return jsonb_build_object('ok',true,'contractVersion','connected_person_work_placement_v1',
    'state','already_placed','workItemId',v_w.id,'ledgerId',v_ledger,
    'responsiblePersonId',v_person,'planId',v_old.id,'executionDate',p_service_date,
    'newWorkCreated',false,'idempotent',true);
 end if;
 if p_service_date is null then
   if v_old.id is null then
    return jsonb_build_object('ok',true,'contractVersion','connected_person_work_placement_v1',
     'state','already_unplanned','workItemId',v_w.id,'ledgerId',v_ledger,
     'responsiblePersonId',v_person,'executionDate',null,'newWorkCreated',false);
   end if;
   update atlas.work_execution_plans set plan_state='withdrawn',plan_reason=v_reason,
    metadata=metadata||jsonb_build_object('actorPersonId',v_person,'source','person_self_unplan_v1')
    where id=v_old.id;
   insert into atlas.work_execution_plan_events(
     organization_id,work_item_id,plan_id,event_kind,
     from_planned_service_date,from_exposure_service_date,actor_membership_id,reason,metadata)
   values(v_w.organization_id,v_w.id,v_old.id,'withdrawn',
     v_old.planned_service_date,v_old.exposure_service_date,null,v_reason,
     jsonb_build_object('actorPersonId',v_person,'source','person_self_unplan_v1'));
   return jsonb_build_object('ok',true,'contractVersion','connected_person_work_placement_v1',
    'state','unplanned','workItemId',v_w.id,'ledgerId',v_ledger,
    'responsiblePersonId',v_person,'planId',v_old.id,'executionDate',null,'newWorkCreated',false);
 end if;
 v_window:=atlas.company_work_execution_plan_window_check_v1(v_w.id,p_service_date);
 if not coalesce((v_window->>'allowed')::boolean,false) then
  raise exception 'Requested work-on day conflicts with source Work window' using errcode='23514';end if;
 if v_old.id is null then
   insert into atlas.work_execution_plans(
    organization_id,work_item_id,responsible_allocation_id,assignee_membership_id,
    planned_by_membership_id,plan_state,first_planned_service_date,planned_service_date,
    exposure_service_date,plan_reason,metadata)
   values(v_w.organization_id,v_w.id,v_a.id,null,null,'active',
     p_service_date,p_service_date,p_service_date,v_reason,
     jsonb_build_object('actorPersonId',v_person,'source','person_self_place_v1',
      'personNative',true))
   returning * into v_plan;
   v_kind:='planned';
 else
   update atlas.work_execution_plans set
    planned_service_date=p_service_date,exposure_service_date=p_service_date,
    plan_state='active',plan_reason=v_reason,planned_by_membership_id=null,
    rollover_count=0,
    metadata=metadata||jsonb_build_object('actorPersonId',v_person,'sourceChange','person_self_place_v1')
    where id=v_old.id returning * into v_plan;
   v_kind:=case when v_old.planned_service_date is distinct from p_service_date
     then 'rescheduled' else 'planned' end;
 end if;
 insert into atlas.work_execution_plan_events(
    organization_id,work_item_id,plan_id,event_kind,
    from_planned_service_date,to_planned_service_date,
    from_exposure_service_date,to_exposure_service_date,
    actor_membership_id,reason,metadata)
 values(v_w.organization_id,v_w.id,v_plan.id,v_kind,
    v_old.planned_service_date,v_plan.planned_service_date,
    v_old.exposure_service_date,v_plan.exposure_service_date,
    null,v_reason,jsonb_build_object('actorPersonId',v_person,'source','person_self_place_v1'));
 return jsonb_build_object('ok',true,'contractVersion','connected_person_work_placement_v1',
   'state','placed','workItemId',v_w.id,'ledgerId',v_ledger,
   'responsiblePersonId',v_person,'planId',v_plan.id,'executionDate',p_service_date,
   'newWorkCreated',false,'workerReadProven',false);
end$old3$;
 new_body:=$new3$
declare v_person uuid;v_w atlas.work_items%rowtype;v_a atlas.work_allocations%rowtype;
 v_ledger uuid;v_old atlas.work_execution_plans%rowtype;
 v_plan atlas.work_execution_plans%rowtype;v_window jsonb;v_kind text;
 v_reason text:=nullif(btrim(coalesce(p_reason,'')),'');
begin
 if auth.uid() is null or (atlas.reality_access_self_api_v1()->>'state') is distinct from 'ready'
 then raise exception 'Signed-in canonical Person required' using errcode='42501';end if;
 v_person:=atlas.current_person_id_v1();
 if p_work_item_id is null or v_reason is null or length(v_reason) not between 12 and 1200
 then raise exception 'Exact Work and meaningful placement reason required' using errcode='22023';end if;
 perform pg_advisory_xact_lock(hashtextextended(
   'atlas.company_work.responsibility:'||p_work_item_id::text,0));
 perform pg_advisory_xact_lock(hashtextextended(
   'atlas.company_work.plan:'||p_work_item_id::text,0));
 select * into v_w from atlas.work_items where id=p_work_item_id and work_state='open' for update;
 if v_w.id is null then raise exception 'Open Company Work required' using errcode='23514';end if;
 select * into v_a from atlas.work_allocations a
  where a.work_item_id=v_w.id and a.organization_id=v_w.organization_id
   and a.allocation_role='responsible' and a.state='active'
   and a.assignee_membership_id is null
   and a.assignee_canonical_person_id=v_person
   and a.establishment_basis_kind in ('person_connection_receiver_uptake','delegated_under_standing_scope','ledger_connection_direct_assignment','original_subject_direct_assignment_v1')
  order by a.allocated_at desc,a.id desc limit 1;
 if v_a.id is null then raise exception 'Only the active responsible Person may place their accepted Work' using errcode='42501';end if;
 v_ledger:=(v_a.establishment_basis->>'nativeLedgerId')::uuid;
 if v_ledger is null
   or not atlas.person_has_native_ledger_connection_v1(v_w.organization_id,v_ledger,v_person)
   or not exists(select 1 from atlas.company_work_native_ledger_relevance r
     where r.organization_id=v_w.organization_id and r.work_item_id=v_w.id
      and r.ledger_id=v_ledger and r.attribution_state='active')
 then raise exception 'Exact current Ledger connection and Work relevance required' using errcode='42501';end if;

 if not atlas.person_original_work_identity_disclosed_self_v1(v_w.organization_id,v_ledger,v_w.id,v_person)
 then raise exception 'Undisclosed original Work Subject unavailable' using errcode='42501';end if;
 -- Preserve the old governor route; only an explicitly accepted, exact
 -- current ordinary planning term permits the non-governor alternative.
 -- Share-lock the scope against existing acceptance/revocation writers.
 if v_a.establishment_basis_kind='delegated_under_standing_scope' then
   perform 1 from atlas.company_work_standing_assignment_scopes s
     where s.id::text=v_a.establishment_basis->>'scopeId' for share;
 end if;
 if atlas.exact_native_work_recipient_planning_allowed_v1(v_w.id,v_a.id,v_person) IS NOT TRUE
 then perform atlas.company_work_native_ledger_owner_self_v1(v_w.organization_id,v_ledger); end if;
 select * into v_old from atlas.work_execution_plans
   where work_item_id=v_w.id and organization_id=v_w.organization_id
     and plan_state in ('active','needs_replan') for update;
 if v_old.id is not null and v_old.responsible_allocation_id<>v_a.id
 then raise exception 'Existing plan belongs to another responsibility' using errcode='23514';end if;
 if v_old.id is not null and v_old.plan_state='active'
  and v_old.planned_service_date is not distinct from p_service_date
  and v_old.exposure_service_date is not distinct from p_service_date then
   return jsonb_build_object('ok',true,'contractVersion','connected_person_work_placement_v1',
    'state','already_placed','workItemId',v_w.id,'ledgerId',v_ledger,
    'responsiblePersonId',v_person,'planId',v_old.id,'executionDate',p_service_date,
    'newWorkCreated',false,'idempotent',true);
 end if;
 if p_service_date is null then
   if v_old.id is null then
    return jsonb_build_object('ok',true,'contractVersion','connected_person_work_placement_v1',
     'state','already_unplanned','workItemId',v_w.id,'ledgerId',v_ledger,
     'responsiblePersonId',v_person,'executionDate',null,'newWorkCreated',false);
   end if;
   update atlas.work_execution_plans set plan_state='withdrawn',plan_reason=v_reason,
    metadata=metadata||jsonb_build_object('actorPersonId',v_person,'source','person_self_unplan_v1')
    where id=v_old.id;
   insert into atlas.work_execution_plan_events(
     organization_id,work_item_id,plan_id,event_kind,
     from_planned_service_date,from_exposure_service_date,actor_membership_id,reason,metadata)
   values(v_w.organization_id,v_w.id,v_old.id,'withdrawn',
     v_old.planned_service_date,v_old.exposure_service_date,null,v_reason,
     jsonb_build_object('actorPersonId',v_person,'source','person_self_unplan_v1'));
   return jsonb_build_object('ok',true,'contractVersion','connected_person_work_placement_v1',
    'state','unplanned','workItemId',v_w.id,'ledgerId',v_ledger,
    'responsiblePersonId',v_person,'planId',v_old.id,'executionDate',null,'newWorkCreated',false);
 end if;
 v_window:=atlas.company_work_execution_plan_window_check_v1(v_w.id,p_service_date);
 if not coalesce((v_window->>'allowed')::boolean,false) then
  raise exception 'Requested work-on day conflicts with source Work window' using errcode='23514';end if;
 if v_old.id is null then
   insert into atlas.work_execution_plans(
    organization_id,work_item_id,responsible_allocation_id,assignee_membership_id,
    planned_by_membership_id,plan_state,first_planned_service_date,planned_service_date,
    exposure_service_date,plan_reason,metadata)
   values(v_w.organization_id,v_w.id,v_a.id,null,null,'active',
     p_service_date,p_service_date,p_service_date,v_reason,
     jsonb_build_object('actorPersonId',v_person,'source','person_self_place_v1',
      'personNative',true))
   returning * into v_plan;
   v_kind:='planned';
 else
   update atlas.work_execution_plans set
    planned_service_date=p_service_date,exposure_service_date=p_service_date,
    plan_state='active',plan_reason=v_reason,planned_by_membership_id=null,
    rollover_count=0,
    metadata=metadata||jsonb_build_object('actorPersonId',v_person,'sourceChange','person_self_place_v1')
    where id=v_old.id returning * into v_plan;
   v_kind:=case when v_old.planned_service_date is distinct from p_service_date
     then 'rescheduled' else 'planned' end;
 end if;
 insert into atlas.work_execution_plan_events(
    organization_id,work_item_id,plan_id,event_kind,
    from_planned_service_date,to_planned_service_date,
    from_exposure_service_date,to_exposure_service_date,
    actor_membership_id,reason,metadata)
 values(v_w.organization_id,v_w.id,v_plan.id,v_kind,
    v_old.planned_service_date,v_plan.planned_service_date,
    v_old.exposure_service_date,v_plan.exposure_service_date,
    null,v_reason,jsonb_build_object('actorPersonId',v_person,'source','person_self_place_v1'));
 return jsonb_build_object('ok',true,'contractVersion','connected_person_work_placement_v1',
   'state','placed','workItemId',v_w.id,'ledgerId',v_ledger,
   'responsiblePersonId',v_person,'planId',v_plan.id,'executionDate',p_service_date,
   'newWorkCreated',false,'workerReadProven',false);
end$new3$;
 SELECT proacl,proowner INTO before_acl,before_owner FROM pg_proc WHERE oid=target;
 d:=pg_get_functiondef(target);
 IF (SELECT prosrc FROM pg_proc WHERE oid=target) IS DISTINCT FROM old_body OR
    length(d)-length(replace(d,old_body,''))<>length(old_body) THEN
   RAISE EXCEPTION 'Exact planning patch anchor drift: atlas.connected_person_place_work_self_api_v1(uuid,date,text)'; END IF;
 EXECUTE replace(d,old_body,new_body);
 IF NOT EXISTS(SELECT 1 FROM pg_proc WHERE oid=target AND prosrc=new_body AND proowner=before_owner
      AND proacl IS NOT DISTINCT FROM before_acl) THEN
   RAISE EXCEPTION 'Planning patch source/ACL readback mismatch: atlas.connected_person_place_work_self_api_v1(uuid,date,text)'; END IF;
 target:='atlas.connected_person_my_work_self_api_v1(integer,uuid)'::regprocedure;
 old_body:=$old4$
DECLARE
  v_self uuid := atlas.current_person_id_v1();
  v_items jsonb := '[]'::jsonb;
  v_more boolean := false;
  v_next uuid := NULL;
BEGIN
  IF auth.uid() IS NULL OR v_self IS NULL THEN
    RAISE EXCEPTION 'Signed-in canonical Person required' USING errcode='42501';
  END IF;
  IF p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 100 THEN
    RAISE EXCEPTION 'Limit must be between 1 and 100' USING errcode='22023';
  END IF;

  WITH eligible AS MATERIALIZED (
    SELECT
      a.id allocation_id,w.id work_id,w.organization_id,
      (a.establishment_basis->>'nativeLedgerId')::uuid ledger_id,
      w.title,w.instructions,w.result_contract_key,
      latest_result.result_kind AS latest_result_kind,
      a.establishment_basis_kind,a.allocated_at,
      plan.id plan_id,plan.plan_state,
      plan.planned_service_date,plan.exposure_service_date,
      CASE WHEN plan.plan_state='active'
        AND plan.first_planned_service_date IS NOT NULL
        AND plan.first_planned_service_date IS DISTINCT FROM plan.planned_service_date
        AND last_plan_event.event_kind='rescheduled'
        AND last_plan_event.to_planned_service_date=plan.planned_service_date
        THEN plan.first_planned_service_date ELSE NULL
      END verified_moved_from_date,
      coalesce(plan_counts.current_plan_count,0) current_plan_count,
      coalesce(relevance.has_relevance,false) has_relevance
    FROM atlas.work_allocations a
    JOIN atlas.work_items w ON w.id=a.work_item_id
      AND w.organization_id=a.organization_id
    LEFT JOIN LATERAL (
      SELECT p.id,p.plan_state,p.planned_service_date,p.exposure_service_date,
        p.first_planned_service_date
      FROM atlas.work_execution_plans p
      WHERE p.work_item_id=w.id AND p.organization_id=w.organization_id
        AND p.responsible_allocation_id=a.id
        AND p.plan_state IN ('active','needs_replan')
      ORDER BY CASE WHEN p.plan_state='active' THEN 0 ELSE 1 END,
        p.updated_at DESC,p.id DESC LIMIT 1
    ) plan ON true
    -- Only the assigned person's latest result classification, never its private note.
    LEFT JOIN LATERAL (
      SELECT r.result_kind
      FROM atlas.work_execution_results r
      WHERE r.work_item_id=w.id AND r.responsible_allocation_id=a.id
      ORDER BY r.reported_at DESC,r.id DESC LIMIT 1
    ) latest_result ON true
    -- The last plan event, not a changed creation date or rollover count,
    -- proves a deliberate reschedule. No plan event => no migration claim.
    LEFT JOIN LATERAL (
      SELECT e.event_kind,e.to_planned_service_date
      FROM atlas.work_execution_plan_events e
      WHERE e.organization_id=w.organization_id
        AND e.work_item_id=w.id AND e.plan_id=plan.id
      ORDER BY e.created_at DESC,e.id DESC LIMIT 1
    ) last_plan_event ON true
    LEFT JOIN LATERAL (
      SELECT count(*)::integer current_plan_count
      FROM atlas.work_execution_plans p
      WHERE p.work_item_id=w.id AND p.organization_id=w.organization_id
        AND p.plan_state IN ('active','needs_replan')
    ) plan_counts ON true
    LEFT JOIN LATERAL (
      SELECT EXISTS (
        SELECT 1 FROM atlas.company_work_native_ledger_relevance x
        WHERE x.work_item_id=w.id AND x.organization_id=w.organization_id
          AND x.ledger_id=(a.establishment_basis->>'nativeLedgerId')::uuid
          AND x.attribution_state='active'
          AND (
            x.evidence_kind IN ('owner_attested','participant_attested')
            OR (x.evidence_kind='source_verified' AND EXISTS (
              SELECT 1
              FROM atlas.company_work_native_ledger_exact_source_v1(
                x.work_item_id,x.ledger_id
              ) verified
              WHERE verified.source_schema=x.source_schema
                AND verified.source_table=x.source_table
                AND verified.source_id=x.source_id
            ))
          )
      ) has_relevance
    ) relevance ON true
    WHERE a.allocation_role='responsible' AND a.state='active'
      AND a.assignee_canonical_person_id=v_self
      AND a.assignee_membership_id IS NULL
      AND a.establishment_basis_kind IN (
        'person_connection_receiver_uptake','delegated_under_standing_scope',
        'ledger_connection_direct_assignment','original_subject_direct_assignment_v1'
      )
      AND w.work_state='open'
      -- An active assignment/Seat alone does not authorize disclosing Work
      -- title or instructions after its native Ledger relevance is withdrawn.
      AND coalesce(relevance.has_relevance,false)
      AND atlas.person_original_work_identity_disclosed_self_v1(w.organization_id,(a.establishment_basis->>'nativeLedgerId')::uuid,w.id,v_self)
      AND (p_after_allocation_id IS NULL OR a.id>p_after_allocation_id)
      AND atlas.person_has_native_ledger_connection_v1(
        w.organization_id,(a.establishment_basis->>'nativeLedgerId')::uuid,v_self
      )
    ORDER BY a.id
    LIMIT p_limit+1
  ), numbered AS (
    SELECT e.*,row_number() OVER (ORDER BY e.allocation_id) rn
    FROM eligible e
  )
  SELECT
    coalesce(jsonb_agg(
      jsonb_build_object(
        'workItemId',r.work_id,'allocationId',r.allocation_id,
        'organizationId',r.organization_id,'ledgerId',r.ledger_id,
        'title',r.title,'instructions',r.instructions,
        'resultContractKey',r.result_contract_key,
        'latestResultKind',r.latest_result_kind,
        'establishmentBasisKind',r.establishment_basis_kind,
        'allocatedAt',r.allocated_at,'planId',r.plan_id,
        'planState',r.plan_state,'workOn',r.planned_service_date,
        'exposureDate',r.exposure_service_date,
        'verifiedMovedFromDate',r.verified_moved_from_date,
        'workRelevanceVerified',r.has_relevance,
        'canPlace',false,
        'scheduleState',CASE
          WHEN r.current_plan_count>1 THEN 'conflict'
          WHEN r.plan_id IS NULL AND r.current_plan_count>0 THEN 'unverified_plan'
          WHEN r.plan_id IS NULL THEN 'unscheduled'
          WHEN r.plan_state='needs_replan' THEN 'needs_replan'
          WHEN r.plan_state='active' AND
            r.planned_service_date IS NOT NULL AND
            r.exposure_service_date IS NOT NULL THEN 'scheduled'
          ELSE 'unverified_plan'
        END
      ) ORDER BY r.allocation_id
    ) FILTER(WHERE r.rn<=p_limit),'[]'::jsonb),
    count(*)>p_limit,
    (array_agg(r.allocation_id ORDER BY r.rn) FILTER (WHERE r.rn=p_limit))[1]
  INTO v_items,v_more,v_next
  FROM numbered r;

  RETURN jsonb_build_object(
    'ok',true,'contractVersion','connected_person_my_work_v1',
    'personId',v_self,'items',v_items,
    'hasMore',v_more,'nextAllocationId',CASE WHEN v_more THEN v_next ELSE NULL END,
    'sourceScope','active_responsible_person_native_ledger_work',
    'scheduleReadAcrossAllDates',true,
    'optionalRequestsExcluded',true,'noPersonalTaskCreated',true
  );
END
$old4$;
 new_body:=$new4$
DECLARE
  v_self uuid := atlas.current_person_id_v1();
  v_items jsonb := '[]'::jsonb;
  v_more boolean := false;
  v_next uuid := NULL;
BEGIN
  IF auth.uid() IS NULL OR v_self IS NULL THEN
    RAISE EXCEPTION 'Signed-in canonical Person required' USING errcode='42501';
  END IF;
  IF p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 100 THEN
    RAISE EXCEPTION 'Limit must be between 1 and 100' USING errcode='22023';
  END IF;

  WITH eligible AS MATERIALIZED (
    SELECT
      a.id allocation_id,w.id work_id,w.organization_id,
      (a.establishment_basis->>'nativeLedgerId')::uuid ledger_id,
      w.title,w.instructions,w.result_contract_key,
      latest_result.result_kind AS latest_result_kind,
      a.establishment_basis_kind,a.allocated_at,
      plan.id plan_id,plan.plan_state,
      plan.planned_service_date,plan.exposure_service_date,
      CASE WHEN plan.plan_state='active'
        AND plan.first_planned_service_date IS NOT NULL
        AND plan.first_planned_service_date IS DISTINCT FROM plan.planned_service_date
        AND last_plan_event.event_kind='rescheduled'
        AND last_plan_event.to_planned_service_date=plan.planned_service_date
        THEN plan.first_planned_service_date ELSE NULL
      END verified_moved_from_date,
      coalesce(plan_counts.current_plan_count,0) current_plan_count,
      coalesce(relevance.has_relevance,false) has_relevance
    FROM atlas.work_allocations a
    JOIN atlas.work_items w ON w.id=a.work_item_id
      AND w.organization_id=a.organization_id
    LEFT JOIN LATERAL (
      SELECT p.id,p.plan_state,p.planned_service_date,p.exposure_service_date,
        p.first_planned_service_date
      FROM atlas.work_execution_plans p
      WHERE p.work_item_id=w.id AND p.organization_id=w.organization_id
        AND p.responsible_allocation_id=a.id
        AND p.plan_state IN ('active','needs_replan')
      ORDER BY CASE WHEN p.plan_state='active' THEN 0 ELSE 1 END,
        p.updated_at DESC,p.id DESC LIMIT 1
    ) plan ON true
    -- Only the assigned person's latest result classification, never its private note.
    LEFT JOIN LATERAL (
      SELECT r.result_kind
      FROM atlas.work_execution_results r
      WHERE r.work_item_id=w.id AND r.responsible_allocation_id=a.id
      ORDER BY r.reported_at DESC,r.id DESC LIMIT 1
    ) latest_result ON true
    -- The last plan event, not a changed creation date or rollover count,
    -- proves a deliberate reschedule. No plan event => no migration claim.
    LEFT JOIN LATERAL (
      SELECT e.event_kind,e.to_planned_service_date
      FROM atlas.work_execution_plan_events e
      WHERE e.organization_id=w.organization_id
        AND e.work_item_id=w.id AND e.plan_id=plan.id
      ORDER BY e.created_at DESC,e.id DESC LIMIT 1
    ) last_plan_event ON true
    LEFT JOIN LATERAL (
      SELECT count(*)::integer current_plan_count
      FROM atlas.work_execution_plans p
      WHERE p.work_item_id=w.id AND p.organization_id=w.organization_id
        AND p.plan_state IN ('active','needs_replan')
    ) plan_counts ON true
    LEFT JOIN LATERAL (
      SELECT EXISTS (
        SELECT 1 FROM atlas.company_work_native_ledger_relevance x
        WHERE x.work_item_id=w.id AND x.organization_id=w.organization_id
          AND x.ledger_id=(a.establishment_basis->>'nativeLedgerId')::uuid
          AND x.attribution_state='active'
          AND (
            x.evidence_kind IN ('owner_attested','participant_attested')
            OR (x.evidence_kind='source_verified' AND EXISTS (
              SELECT 1
              FROM atlas.company_work_native_ledger_exact_source_v1(
                x.work_item_id,x.ledger_id
              ) verified
              WHERE verified.source_schema=x.source_schema
                AND verified.source_table=x.source_table
                AND verified.source_id=x.source_id
            ))
          )
      ) has_relevance
    ) relevance ON true
    WHERE a.allocation_role='responsible' AND a.state='active'
      AND a.assignee_canonical_person_id=v_self
      AND a.assignee_membership_id IS NULL
      AND a.establishment_basis_kind IN (
        'person_connection_receiver_uptake','delegated_under_standing_scope',
        'ledger_connection_direct_assignment','original_subject_direct_assignment_v1'
      )
      AND w.work_state='open'
      -- An active assignment/Seat alone does not authorize disclosing Work
      -- title or instructions after its native Ledger relevance is withdrawn.
      AND coalesce(relevance.has_relevance,false)
      AND atlas.person_original_work_identity_disclosed_self_v1(w.organization_id,(a.establishment_basis->>'nativeLedgerId')::uuid,w.id,v_self)
      AND (p_after_allocation_id IS NULL OR a.id>p_after_allocation_id)
      AND atlas.person_has_native_ledger_connection_v1(
        w.organization_id,(a.establishment_basis->>'nativeLedgerId')::uuid,v_self
      )
    ORDER BY a.id
    LIMIT p_limit+1
  ), numbered AS (
    SELECT e.*,row_number() OVER (ORDER BY e.allocation_id) rn
    FROM eligible e
  )
  SELECT
    coalesce(jsonb_agg(
      jsonb_build_object(
        'workItemId',r.work_id,'allocationId',r.allocation_id,
        'organizationId',r.organization_id,'ledgerId',r.ledger_id,
        'title',r.title,'instructions',r.instructions,
        'resultContractKey',r.result_contract_key,
        'latestResultKind',r.latest_result_kind,
        'establishmentBasisKind',r.establishment_basis_kind,
        'allocatedAt',r.allocated_at,'planId',r.plan_id,
        'planState',r.plan_state,'workOn',r.planned_service_date,
        'exposureDate',r.exposure_service_date,
        'verifiedMovedFromDate',r.verified_moved_from_date,
        'workRelevanceVerified',r.has_relevance,
        'canPlace',atlas.exact_native_work_recipient_planning_allowed_v1(r.work_id,r.allocation_id,v_self),
        'scheduleState',CASE
          WHEN r.current_plan_count>1 THEN 'conflict'
          WHEN r.plan_id IS NULL AND r.current_plan_count>0 THEN 'unverified_plan'
          WHEN r.plan_id IS NULL THEN 'unscheduled'
          WHEN r.plan_state='needs_replan' THEN 'needs_replan'
          WHEN r.plan_state='active' AND
            r.planned_service_date IS NOT NULL AND
            r.exposure_service_date IS NOT NULL THEN 'scheduled'
          ELSE 'unverified_plan'
        END
      ) ORDER BY r.allocation_id
    ) FILTER(WHERE r.rn<=p_limit),'[]'::jsonb),
    count(*)>p_limit,
    (array_agg(r.allocation_id ORDER BY r.rn) FILTER (WHERE r.rn=p_limit))[1]
  INTO v_items,v_more,v_next
  FROM numbered r;

  RETURN jsonb_build_object(
    'ok',true,'contractVersion','connected_person_my_work_v1',
    'personId',v_self,'items',v_items,
    'hasMore',v_more,'nextAllocationId',CASE WHEN v_more THEN v_next ELSE NULL END,
    'sourceScope','active_responsible_person_native_ledger_work',
    'scheduleReadAcrossAllDates',true,
    'optionalRequestsExcluded',true,'noPersonalTaskCreated',true
  );
END
$new4$;
 SELECT proacl,proowner INTO before_acl,before_owner FROM pg_proc WHERE oid=target;
 d:=pg_get_functiondef(target);
 IF (SELECT prosrc FROM pg_proc WHERE oid=target) IS DISTINCT FROM old_body OR
    length(d)-length(replace(d,old_body,''))<>length(old_body) THEN
   RAISE EXCEPTION 'Exact planning patch anchor drift: atlas.connected_person_my_work_self_api_v1(integer,uuid)'; END IF;
 EXECUTE replace(d,old_body,new_body);
 IF NOT EXISTS(SELECT 1 FROM pg_proc WHERE oid=target AND prosrc=new_body AND proowner=before_owner
      AND proacl IS NOT DISTINCT FROM before_acl) THEN
   RAISE EXCEPTION 'Planning patch source/ACL readback mismatch: atlas.connected_person_my_work_self_api_v1(integer,uuid)'; END IF;
 target:='atlas.connected_person_my_work_self_api_v2(integer,uuid)'::regprocedure;
 old_body:=$old5$
DECLARE
  v_self uuid := atlas.current_person_id_v1();
  v_items jsonb := '[]'::jsonb;
  v_more boolean := false;
  v_next uuid := NULL;
BEGIN
  IF auth.uid() IS NULL OR v_self IS NULL THEN
    RAISE EXCEPTION 'Signed-in canonical Person required' USING errcode='42501';
  END IF;
  IF p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 100 THEN
    RAISE EXCEPTION 'Limit must be between 1 and 100' USING errcode='22023';
  END IF;

  WITH eligible AS MATERIALIZED (
    SELECT
      a.id allocation_id,a.allocation_role,w.id work_id,w.organization_id,
      (a.establishment_basis->>'nativeLedgerId')::uuid ledger_id,
      w.title,w.instructions,w.result_contract_key,
      latest_result.result_kind AS latest_result_kind,
      a.establishment_basis_kind,a.allocated_at,
      plan.id plan_id,plan.plan_state,
      plan.planned_service_date,plan.exposure_service_date,
      CASE WHEN plan.plan_state='active'
        AND plan.first_planned_service_date IS NOT NULL
        AND plan.first_planned_service_date IS DISTINCT FROM plan.planned_service_date
        AND last_plan_event.event_kind='rescheduled'
        AND last_plan_event.to_planned_service_date=plan.planned_service_date
        THEN plan.first_planned_service_date ELSE NULL
      END verified_moved_from_date,
      coalesce(plan_counts.current_plan_count,0) current_plan_count,
      coalesce(relevance.has_relevance,false) has_relevance
    FROM atlas.work_allocations a
    JOIN atlas.work_items w ON w.id=a.work_item_id
      AND w.organization_id=a.organization_id
    LEFT JOIN atlas.work_allocations primary_carrier ON a.allocation_role='participant'
      AND primary_carrier.id::text=a.establishment_basis->>'primaryAllocationId'
      AND primary_carrier.work_item_id=w.id AND primary_carrier.organization_id=w.organization_id
      AND primary_carrier.allocation_role='responsible' AND primary_carrier.state='active'
      AND primary_carrier.assignee_membership_id IS NULL
      AND primary_carrier.assignee_canonical_person_id IS NOT NULL
      AND primary_carrier.establishment_basis->>'nativeLedgerId'=a.establishment_basis->>'nativeLedgerId'
    LEFT JOIN LATERAL (
      SELECT p.id,p.plan_state,p.planned_service_date,p.exposure_service_date,
        p.first_planned_service_date
      FROM atlas.work_execution_plans p
      WHERE p.work_item_id=w.id AND p.organization_id=w.organization_id
        AND p.responsible_allocation_id=CASE WHEN a.allocation_role='participant'
          THEN primary_carrier.id ELSE a.id END
        AND p.plan_state IN ('active','needs_replan')
      ORDER BY CASE WHEN p.plan_state='active' THEN 0 ELSE 1 END,
        p.updated_at DESC,p.id DESC LIMIT 1
    ) plan ON true
    -- Only the assigned person's latest result classification, never its private note.
    LEFT JOIN LATERAL (
      SELECT r.result_kind
      FROM atlas.work_execution_results r
      WHERE a.allocation_role='responsible' AND r.work_item_id=w.id AND r.responsible_allocation_id=a.id
      ORDER BY r.reported_at DESC,r.id DESC LIMIT 1
    ) latest_result ON true
    -- The last plan event, not a changed creation date or rollover count,
    -- proves a deliberate reschedule. No plan event => no migration claim.
    LEFT JOIN LATERAL (
      SELECT e.event_kind,e.to_planned_service_date
      FROM atlas.work_execution_plan_events e
      WHERE e.organization_id=w.organization_id
        AND e.work_item_id=w.id AND e.plan_id=plan.id
      ORDER BY e.created_at DESC,e.id DESC LIMIT 1
    ) last_plan_event ON true
    LEFT JOIN LATERAL (
      SELECT count(*)::integer current_plan_count
      FROM atlas.work_execution_plans p
      WHERE p.work_item_id=w.id AND p.organization_id=w.organization_id
        AND p.plan_state IN ('active','needs_replan')
    ) plan_counts ON true
    LEFT JOIN LATERAL (
      SELECT EXISTS (
        SELECT 1 FROM atlas.company_work_native_ledger_relevance x
        WHERE x.work_item_id=w.id AND x.organization_id=w.organization_id
          AND x.ledger_id=(a.establishment_basis->>'nativeLedgerId')::uuid
          AND x.attribution_state='active'
          AND (
            x.evidence_kind IN ('owner_attested','participant_attested')
            OR (x.evidence_kind='source_verified' AND EXISTS (
              SELECT 1
              FROM atlas.company_work_native_ledger_exact_source_v1(
                x.work_item_id,x.ledger_id
              ) verified
              WHERE verified.source_schema=x.source_schema
                AND verified.source_table=x.source_table
                AND verified.source_id=x.source_id
            ))
          )
      ) has_relevance
    ) relevance ON true
    WHERE a.state='active'
      AND a.assignee_canonical_person_id=v_self
      AND a.assignee_membership_id IS NULL
      AND ((a.allocation_role='responsible' AND a.establishment_basis_kind IN (
        'person_connection_receiver_uptake','delegated_under_standing_scope',
        'ledger_connection_direct_assignment','original_subject_direct_assignment_v1'
      )) OR (a.allocation_role='participant'
        AND a.establishment_basis_kind IN ('native_person_self_participation_v1','native_person_direct_participation_v1')
        AND a.assigned_by_membership_id IS NULL
        AND primary_carrier.id IS NOT NULL
        AND primary_carrier.assignee_canonical_person_id<>v_self
        AND relevance.has_relevance
        AND atlas.person_has_native_ledger_connection_v1(w.organization_id,
          (a.establishment_basis->>'nativeLedgerId')::uuid,primary_carrier.assignee_canonical_person_id)
        AND NOT EXISTS(SELECT 1 FROM atlas.work_item_context_links c
          WHERE c.organization_id=w.organization_id AND c.work_item_id=w.id
            AND NOT (
              (c.subject_domain='spatial' AND c.subject_kind='growing_object')
              OR (c.subject_domain='temporal' AND c.subject_kind='occurrence'
                AND atlas.has_current_subject_disclosure_v1((a.establishment_basis->>'nativeLedgerId')::uuid,
                    v_self,'event','occurrence',c.subject_id,'identity'))
            ))
        AND NOT EXISTS(SELECT 1 FROM atlas.work_allocations other
          WHERE other.work_item_id=w.id AND other.state='active'
            AND other.assignee_canonical_person_id=v_self AND other.id<>a.id)
      ))
      AND w.work_state='open'
      -- Preserve November 12 ACCESS-02 for EVERY allocation role before projection.
      AND coalesce(relevance.has_relevance,false)
      AND atlas.person_original_work_identity_disclosed_self_v1(w.organization_id,(a.establishment_basis->>'nativeLedgerId')::uuid,w.id,v_self)
      AND (p_after_allocation_id IS NULL OR a.id>p_after_allocation_id)
      AND atlas.person_has_native_ledger_connection_v1(
        w.organization_id,(a.establishment_basis->>'nativeLedgerId')::uuid,v_self
      )
    ORDER BY a.id
    LIMIT p_limit+1
  ), numbered AS (
    SELECT e.*,row_number() OVER (ORDER BY e.allocation_id) rn
    FROM eligible e
  )
  SELECT
    coalesce(jsonb_agg(
      jsonb_build_object(
        'workItemId',r.work_id,'allocationId',r.allocation_id,
        'allocationRole',r.allocation_role,
        'organizationId',r.organization_id,'ledgerId',r.ledger_id,
        'title',r.title,'instructions',r.instructions,
        'resultContractKey',r.result_contract_key,
        'latestResultKind',r.latest_result_kind,
        'establishmentBasisKind',r.establishment_basis_kind,
        'allocatedAt',r.allocated_at,'planId',r.plan_id,
        'planState',r.plan_state,'workOn',r.planned_service_date,
        'exposureDate',r.exposure_service_date,
        'verifiedMovedFromDate',r.verified_moved_from_date,
        'workRelevanceVerified',r.has_relevance,
        'canPlace',false,
        'scheduleState',CASE
          WHEN r.current_plan_count>1 THEN 'conflict'
          WHEN r.plan_id IS NULL AND r.current_plan_count>0 THEN 'unverified_plan'
          WHEN r.plan_id IS NULL THEN 'unscheduled'
          WHEN r.plan_state='needs_replan' THEN 'needs_replan'
          WHEN r.plan_state='active' AND
            r.planned_service_date IS NOT NULL AND
            r.exposure_service_date IS NOT NULL THEN 'scheduled'
          ELSE 'unverified_plan'
        END
      ) ORDER BY r.allocation_id
    ) FILTER(WHERE r.rn<=p_limit),'[]'::jsonb),
    count(*)>p_limit,
    (array_agg(r.allocation_id ORDER BY r.rn) FILTER (WHERE r.rn=p_limit))[1]
  INTO v_items,v_more,v_next
  FROM numbered r;

  RETURN jsonb_build_object(
    'ok',true,'contractVersion','connected_person_my_work_v2',
    'personId',v_self,'items',v_items,
    'hasMore',v_more,'nextAllocationId',CASE WHEN v_more THEN v_next ELSE NULL END,
    'sourceScope','active_responsible_or_participating_person_native_ledger_work',
    'scheduleReadAcrossAllDates',true,
    'optionalRequestsExcluded',true,'noPersonalTaskCreated',true
  );
END
$old5$;
 new_body:=$new5$
DECLARE
  v_self uuid := atlas.current_person_id_v1();
  v_items jsonb := '[]'::jsonb;
  v_more boolean := false;
  v_next uuid := NULL;
BEGIN
  IF auth.uid() IS NULL OR v_self IS NULL THEN
    RAISE EXCEPTION 'Signed-in canonical Person required' USING errcode='42501';
  END IF;
  IF p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 100 THEN
    RAISE EXCEPTION 'Limit must be between 1 and 100' USING errcode='22023';
  END IF;

  WITH eligible AS MATERIALIZED (
    SELECT
      a.id allocation_id,a.allocation_role,w.id work_id,w.organization_id,
      (a.establishment_basis->>'nativeLedgerId')::uuid ledger_id,
      w.title,w.instructions,w.result_contract_key,
      latest_result.result_kind AS latest_result_kind,
      a.establishment_basis_kind,a.allocated_at,
      plan.id plan_id,plan.plan_state,
      plan.planned_service_date,plan.exposure_service_date,
      CASE WHEN plan.plan_state='active'
        AND plan.first_planned_service_date IS NOT NULL
        AND plan.first_planned_service_date IS DISTINCT FROM plan.planned_service_date
        AND last_plan_event.event_kind='rescheduled'
        AND last_plan_event.to_planned_service_date=plan.planned_service_date
        THEN plan.first_planned_service_date ELSE NULL
      END verified_moved_from_date,
      coalesce(plan_counts.current_plan_count,0) current_plan_count,
      coalesce(relevance.has_relevance,false) has_relevance
    FROM atlas.work_allocations a
    JOIN atlas.work_items w ON w.id=a.work_item_id
      AND w.organization_id=a.organization_id
    LEFT JOIN atlas.work_allocations primary_carrier ON a.allocation_role='participant'
      AND primary_carrier.id::text=a.establishment_basis->>'primaryAllocationId'
      AND primary_carrier.work_item_id=w.id AND primary_carrier.organization_id=w.organization_id
      AND primary_carrier.allocation_role='responsible' AND primary_carrier.state='active'
      AND primary_carrier.assignee_membership_id IS NULL
      AND primary_carrier.assignee_canonical_person_id IS NOT NULL
      AND primary_carrier.establishment_basis->>'nativeLedgerId'=a.establishment_basis->>'nativeLedgerId'
    LEFT JOIN LATERAL (
      SELECT p.id,p.plan_state,p.planned_service_date,p.exposure_service_date,
        p.first_planned_service_date
      FROM atlas.work_execution_plans p
      WHERE p.work_item_id=w.id AND p.organization_id=w.organization_id
        AND p.responsible_allocation_id=CASE WHEN a.allocation_role='participant'
          THEN primary_carrier.id ELSE a.id END
        AND p.plan_state IN ('active','needs_replan')
      ORDER BY CASE WHEN p.plan_state='active' THEN 0 ELSE 1 END,
        p.updated_at DESC,p.id DESC LIMIT 1
    ) plan ON true
    -- Only the assigned person's latest result classification, never its private note.
    LEFT JOIN LATERAL (
      SELECT r.result_kind
      FROM atlas.work_execution_results r
      WHERE a.allocation_role='responsible' AND r.work_item_id=w.id AND r.responsible_allocation_id=a.id
      ORDER BY r.reported_at DESC,r.id DESC LIMIT 1
    ) latest_result ON true
    -- The last plan event, not a changed creation date or rollover count,
    -- proves a deliberate reschedule. No plan event => no migration claim.
    LEFT JOIN LATERAL (
      SELECT e.event_kind,e.to_planned_service_date
      FROM atlas.work_execution_plan_events e
      WHERE e.organization_id=w.organization_id
        AND e.work_item_id=w.id AND e.plan_id=plan.id
      ORDER BY e.created_at DESC,e.id DESC LIMIT 1
    ) last_plan_event ON true
    LEFT JOIN LATERAL (
      SELECT count(*)::integer current_plan_count
      FROM atlas.work_execution_plans p
      WHERE p.work_item_id=w.id AND p.organization_id=w.organization_id
        AND p.plan_state IN ('active','needs_replan')
    ) plan_counts ON true
    LEFT JOIN LATERAL (
      SELECT EXISTS (
        SELECT 1 FROM atlas.company_work_native_ledger_relevance x
        WHERE x.work_item_id=w.id AND x.organization_id=w.organization_id
          AND x.ledger_id=(a.establishment_basis->>'nativeLedgerId')::uuid
          AND x.attribution_state='active'
          AND (
            x.evidence_kind IN ('owner_attested','participant_attested')
            OR (x.evidence_kind='source_verified' AND EXISTS (
              SELECT 1
              FROM atlas.company_work_native_ledger_exact_source_v1(
                x.work_item_id,x.ledger_id
              ) verified
              WHERE verified.source_schema=x.source_schema
                AND verified.source_table=x.source_table
                AND verified.source_id=x.source_id
            ))
          )
      ) has_relevance
    ) relevance ON true
    WHERE a.state='active'
      AND a.assignee_canonical_person_id=v_self
      AND a.assignee_membership_id IS NULL
      AND ((a.allocation_role='responsible' AND a.establishment_basis_kind IN (
        'person_connection_receiver_uptake','delegated_under_standing_scope',
        'ledger_connection_direct_assignment','original_subject_direct_assignment_v1'
      )) OR (a.allocation_role='participant'
        AND a.establishment_basis_kind IN ('native_person_self_participation_v1','native_person_direct_participation_v1')
        AND a.assigned_by_membership_id IS NULL
        AND primary_carrier.id IS NOT NULL
        AND primary_carrier.assignee_canonical_person_id<>v_self
        AND relevance.has_relevance
        AND atlas.person_has_native_ledger_connection_v1(w.organization_id,
          (a.establishment_basis->>'nativeLedgerId')::uuid,primary_carrier.assignee_canonical_person_id)
        AND NOT EXISTS(SELECT 1 FROM atlas.work_item_context_links c
          WHERE c.organization_id=w.organization_id AND c.work_item_id=w.id
            AND NOT (
              (c.subject_domain='spatial' AND c.subject_kind='growing_object')
              OR (c.subject_domain='temporal' AND c.subject_kind='occurrence'
                AND atlas.has_current_subject_disclosure_v1((a.establishment_basis->>'nativeLedgerId')::uuid,
                    v_self,'event','occurrence',c.subject_id,'identity'))
            ))
        AND NOT EXISTS(SELECT 1 FROM atlas.work_allocations other
          WHERE other.work_item_id=w.id AND other.state='active'
            AND other.assignee_canonical_person_id=v_self AND other.id<>a.id)
      ))
      AND w.work_state='open'
      -- Preserve November 12 ACCESS-02 for EVERY allocation role before projection.
      AND coalesce(relevance.has_relevance,false)
      AND atlas.person_original_work_identity_disclosed_self_v1(w.organization_id,(a.establishment_basis->>'nativeLedgerId')::uuid,w.id,v_self)
      AND (p_after_allocation_id IS NULL OR a.id>p_after_allocation_id)
      AND atlas.person_has_native_ledger_connection_v1(
        w.organization_id,(a.establishment_basis->>'nativeLedgerId')::uuid,v_self
      )
    ORDER BY a.id
    LIMIT p_limit+1
  ), numbered AS (
    SELECT e.*,row_number() OVER (ORDER BY e.allocation_id) rn
    FROM eligible e
  )
  SELECT
    coalesce(jsonb_agg(
      jsonb_build_object(
        'workItemId',r.work_id,'allocationId',r.allocation_id,
        'allocationRole',r.allocation_role,
        'organizationId',r.organization_id,'ledgerId',r.ledger_id,
        'title',r.title,'instructions',r.instructions,
        'resultContractKey',r.result_contract_key,
        'latestResultKind',r.latest_result_kind,
        'establishmentBasisKind',r.establishment_basis_kind,
        'allocatedAt',r.allocated_at,'planId',r.plan_id,
        'planState',r.plan_state,'workOn',r.planned_service_date,
        'exposureDate',r.exposure_service_date,
        'verifiedMovedFromDate',r.verified_moved_from_date,
        'workRelevanceVerified',r.has_relevance,
        'canPlace',atlas.exact_native_work_recipient_planning_allowed_v1(r.work_id,r.allocation_id,v_self),
        'scheduleState',CASE
          WHEN r.current_plan_count>1 THEN 'conflict'
          WHEN r.plan_id IS NULL AND r.current_plan_count>0 THEN 'unverified_plan'
          WHEN r.plan_id IS NULL THEN 'unscheduled'
          WHEN r.plan_state='needs_replan' THEN 'needs_replan'
          WHEN r.plan_state='active' AND
            r.planned_service_date IS NOT NULL AND
            r.exposure_service_date IS NOT NULL THEN 'scheduled'
          ELSE 'unverified_plan'
        END
      ) ORDER BY r.allocation_id
    ) FILTER(WHERE r.rn<=p_limit),'[]'::jsonb),
    count(*)>p_limit,
    (array_agg(r.allocation_id ORDER BY r.rn) FILTER (WHERE r.rn=p_limit))[1]
  INTO v_items,v_more,v_next
  FROM numbered r;

  RETURN jsonb_build_object(
    'ok',true,'contractVersion','connected_person_my_work_v2',
    'personId',v_self,'items',v_items,
    'hasMore',v_more,'nextAllocationId',CASE WHEN v_more THEN v_next ELSE NULL END,
    'sourceScope','active_responsible_or_participating_person_native_ledger_work',
    'scheduleReadAcrossAllDates',true,
    'optionalRequestsExcluded',true,'noPersonalTaskCreated',true
  );
END
$new5$;
 SELECT proacl,proowner INTO before_acl,before_owner FROM pg_proc WHERE oid=target;
 d:=pg_get_functiondef(target);
 IF (SELECT prosrc FROM pg_proc WHERE oid=target) IS DISTINCT FROM old_body OR
    length(d)-length(replace(d,old_body,''))<>length(old_body) THEN
   RAISE EXCEPTION 'Exact planning patch anchor drift: atlas.connected_person_my_work_self_api_v2(integer,uuid)'; END IF;
 EXECUTE replace(d,old_body,new_body);
 IF NOT EXISTS(SELECT 1 FROM pg_proc WHERE oid=target AND prosrc=new_body AND proowner=before_owner
      AND proacl IS NOT DISTINCT FROM before_acl) THEN
   RAISE EXCEPTION 'Planning patch source/ACL readback mismatch: atlas.connected_person_my_work_self_api_v2(integer,uuid)'; END IF;
END
$patch$;

-- New transports keep the same signed audience, not public or service roles.
-- These checks are mandatory before any signed execution; no ACL normalization
-- of existing functions is performed here.
DO $planning_postconditions$
DECLARE f regprocedure; expected_public boolean;
BEGIN
 FOREACH f IN ARRAY ARRAY[
   'atlas.guard_exact_work_recipient_planning_term_v1()'::regprocedure,
   'atlas.propose_native_ledger_exact_work_scope_owner_self_api_v2(uuid,uuid,uuid,uuid,text,timestamptz,boolean)'::regprocedure,
   'atlas.respond_native_ledger_standing_scope_self_api_v2(uuid,text,boolean)'::regprocedure,
   'atlas.exact_native_work_recipient_planning_allowed_v1(uuid,uuid,uuid)'::regprocedure,
   'public.propose_native_ledger_exact_work_scope_owner_self_api_v2(uuid,uuid,uuid,uuid,text,timestamptz,boolean)'::regprocedure,
   'public.respond_native_ledger_standing_scope_self_api_v2(uuid,text,boolean)'::regprocedure
 ] LOOP
   SELECT n.nspname='public' INTO expected_public FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE p.oid=f;
   IF NOT EXISTS(SELECT 1 FROM pg_proc p WHERE p.oid=f AND p.prosecdef AND 'search_path=""'=ANY(p.proconfig))
      OR has_function_privilege('anon',f,'EXECUTE')
      OR has_function_privilege('service_role',f,'EXECUTE')
      OR has_function_privilege('authenticated',f,'EXECUTE') IS DISTINCT FROM expected_public
      OR EXISTS(SELECT 1 FROM pg_proc p CROSS JOIN LATERAL aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) x
                WHERE p.oid=f AND x.grantee=0 AND x.privilege_type='EXECUTE')
   THEN RAISE EXCEPTION 'New planning source ACL/security contract differs: %',f; END IF;
 END LOOP;
 IF EXISTS(SELECT 1 FROM atlas.company_work_standing_assignment_scopes
     WHERE recipient_planning_proposed OR recipient_planning_accepted)
 THEN RAISE EXCEPTION 'Historical planning agreement was silently promoted'; END IF;
END
$planning_postconditions$;

COMMIT;
