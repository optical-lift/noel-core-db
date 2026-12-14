-- HELD source-only mechanical native placement consolidation. Not a migration.
-- No authority expansion, Clock fit, legacy membership writer cutover, or release.
-- Source bodies recovered from versioned migrations; fifth includes released #2423 root guard.
BEGIN;
DO $preimage$
DECLARE r record; f pg_proc%rowtype;
BEGIN
  IF to_regprocedure('atlas.native_company_work_plan_transition_internal_v1(uuid,uuid,uuid,date,uuid,uuid,text,text,jsonb,jsonb,jsonb)') IS NOT NULL THEN
    RAISE EXCEPTION 'Existing transition helper; reconcile rather than overwrite';
  END IF;
  FOR r IN SELECT * FROM (VALUES
    ('atlas.connected_person_place_work_self_api_v1(uuid,date,text)','a166e614e81d2f2e883a7bc6522efff9','c09b2f91bba750d95b2ada2745263aff',true),
    ('atlas.owner_set_connected_person_work_day_self_api_v1(uuid,uuid,date,text)','18d75444286f5fd33aa8d28b5ae4d645','f36201097d82056bf2671a93c8157177',true),
    ('atlas.connected_ledger_direct_assign_self_api_v1(uuid,uuid,text,date,text)','f448b9196502c0630a59c9d4fa2dff37','0780ab153844a01a35a1103d76d28d41',true),
    ('atlas.owner_create_native_ledger_today_work_self_api_v1(uuid,uuid,uuid,text,date,date,text,boolean)','5d3110f2065fe093eb34ada440ef5765','3ce4f654a1ad24441b9b88ca8b9ac37d',true),
    ('atlas.owner_direct_assign_existing_original_work_self_api_v1(uuid,uuid,uuid,uuid,date,uuid,text)','2419472e52961b332988f9cf04e4bd39','20419a3e0829cc3ebabf51aecc0dccc8',false)
  ) AS x(signature,body_hash,definition_hash,authenticated_exec)
  LOOP
    SELECT * INTO f FROM pg_proc WHERE oid=to_regprocedure(r.signature);
    IF f.oid IS NULL OR md5(f.prosrc) IS DISTINCT FROM r.body_hash
      OR md5(pg_get_functiondef(f.oid)) IS DISTINCT FROM r.definition_hash
      OR f.proowner::regrole::text IS DISTINCT FROM 'postgres'
      OR f.proacl::text IS DISTINCT FROM
        (CASE WHEN r.authenticated_exec THEN '{postgres=X/postgres,authenticated=X/postgres}' ELSE '{postgres=X/postgres}' END)
      OR NOT f.prosecdef OR f.proconfig IS DISTINCT FROM ARRAY['search_path=""']::text[]
    THEN RAISE EXCEPTION 'STOP native placement source/owner/ACL drift: %',r.signature; END IF;
  END LOOP;
END;
$preimage$;

-- Private DML operation, not a permission. Only existing exact signed entrances
-- may call it after their own authority, source window and retry checks.
-- Work rows already locked or newly created in the same transaction at all five
-- entrances. Do not acquire new advisory locks here in reverse order.
CREATE FUNCTION atlas.native_company_work_plan_transition_internal_v1(
  p_work_item_id uuid,p_allocation_id uuid,p_expected_plan_id uuid,p_service_date date,
  p_actor_person_id uuid,p_actor_membership_id uuid,p_plan_reason text,p_event_reason text,
  p_insert_metadata jsonb,p_update_metadata jsonb,p_event_metadata jsonb
) RETURNS atlas.work_execution_plans LANGUAGE plpgsql VOLATILE SECURITY INVOKER
SET search_path TO ''
AS $transition$
DECLARE
  w atlas.work_items%rowtype;
  a atlas.work_allocations%rowtype;
  prior atlas.work_execution_plans%rowtype;
  result_plan atlas.work_execution_plans%rowtype;
  kind text;
BEGIN
  IF auth.uid() IS NULL OR p_actor_person_id IS NULL OR
    atlas.current_person_id_v1() IS DISTINCT FROM p_actor_person_id
  THEN RAISE EXCEPTION 'Exact signed planning actor required' USING ERRCODE='42501'; END IF;
  SELECT * INTO w FROM atlas.work_items WHERE id=p_work_item_id FOR UPDATE;
  IF w.id IS NULL OR w.work_state<>'open' OR w.organization_id IS NULL
    OR w.household_id IS NOT NULL
  THEN RAISE EXCEPTION 'Exact open institutional original required' USING ERRCODE='23514'; END IF;
  SELECT * INTO a FROM atlas.work_allocations WHERE id=p_allocation_id
    AND work_item_id=w.id AND organization_id=w.organization_id
    AND allocation_role='responsible' AND state='active'
    AND assignee_membership_id IS NULL AND assignee_canonical_person_id IS NOT NULL;
  IF a.id IS NULL THEN RAISE EXCEPTION 'Exact active native responsible allocation required' USING ERRCODE='23514'; END IF;
  SELECT * INTO prior FROM atlas.work_execution_plans
    WHERE work_item_id=w.id AND plan_state IN ('active','needs_replan') FOR UPDATE;
  IF prior.id IS DISTINCT FROM p_expected_plan_id OR
    (prior.id IS NOT NULL AND (prior.responsible_allocation_id IS DISTINCT FROM a.id
      OR prior.organization_id IS DISTINCT FROM w.organization_id))
  THEN RAISE EXCEPTION 'Current plan identity or allocation changed' USING ERRCODE='23514'; END IF;
  IF p_service_date IS NULL THEN
    IF prior.id IS NULL THEN RAISE EXCEPTION 'Exact plan required for withdrawal' USING ERRCODE='23514'; END IF;
    UPDATE atlas.work_execution_plans SET plan_state='withdrawn',plan_reason=p_plan_reason,
      metadata=metadata||p_update_metadata WHERE id=prior.id RETURNING * INTO result_plan;
    INSERT INTO atlas.work_execution_plan_events(
      organization_id,work_item_id,plan_id,event_kind,from_planned_service_date,
      from_exposure_service_date,actor_membership_id,reason,metadata)
    VALUES(w.organization_id,w.id,prior.id,'withdrawn',prior.planned_service_date,
      prior.exposure_service_date,p_actor_membership_id,p_event_reason,p_event_metadata);
    RETURN result_plan;
  END IF;
  IF prior.id IS NULL THEN
    INSERT INTO atlas.work_execution_plans(
      organization_id,work_item_id,responsible_allocation_id,assignee_membership_id,
      planned_by_membership_id,plan_state,first_planned_service_date,planned_service_date,
      exposure_service_date,plan_reason,metadata)
    VALUES(w.organization_id,w.id,a.id,NULL,p_actor_membership_id,'active',
      p_service_date,p_service_date,p_service_date,p_plan_reason,p_insert_metadata)
    RETURNING * INTO result_plan;
    kind:='planned';
  ELSE
    UPDATE atlas.work_execution_plans SET planned_service_date=p_service_date,
      exposure_service_date=p_service_date,plan_state='active',plan_reason=p_plan_reason,
      planned_by_membership_id=p_actor_membership_id,rollover_count=0,
      metadata=metadata||p_update_metadata WHERE id=prior.id RETURNING * INTO result_plan;
    kind:=CASE WHEN prior.planned_service_date IS DISTINCT FROM p_service_date THEN 'rescheduled' ELSE 'planned' END;
  END IF;
  INSERT INTO atlas.work_execution_plan_events(
    organization_id,work_item_id,plan_id,event_kind,from_planned_service_date,to_planned_service_date,
    from_exposure_service_date,to_exposure_service_date,actor_membership_id,reason,metadata)
  VALUES(w.organization_id,w.id,result_plan.id,kind,prior.planned_service_date,
    result_plan.planned_service_date,prior.exposure_service_date,result_plan.exposure_service_date,
    p_actor_membership_id,p_event_reason,p_event_metadata);
  RETURN result_plan;
END;
$transition$;
REVOKE ALL ON FUNCTION atlas.native_company_work_plan_transition_internal_v1(uuid,uuid,uuid,date,uuid,uuid,text,text,jsonb,jsonb,jsonb) FROM PUBLIC,anon,authenticated,service_role;

-- Exact versioned source: 20261027210656_atlas_unified_today_event_disclosure_work_authority_v1.sql / ad767ddfe21e4006ea7d84139dcbe94a72f449fb
CREATE OR REPLACE FUNCTION atlas.connected_person_place_work_self_api_v1(p_work_item_id uuid, p_service_date date, p_reason text DEFAULT 'Recipient selected the work day for their accepted Ledger responsibility.'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
   v_plan:=atlas.native_company_work_plan_transition_internal_v1(v_w.id,v_a.id,v_old.id,NULL,v_person,NULL,
     v_reason,v_reason,'{}'::jsonb,
     jsonb_build_object('actorPersonId',v_person,'source','person_self_unplan_v1'),
     jsonb_build_object('actorPersonId',v_person,'source','person_self_unplan_v1'));
   return jsonb_build_object('ok',true,'contractVersion','connected_person_work_placement_v1',
    'state','unplanned','workItemId',v_w.id,'ledgerId',v_ledger,
    'responsiblePersonId',v_person,'planId',v_old.id,'executionDate',null,'newWorkCreated',false);
 end if;
 v_window:=atlas.company_work_execution_plan_window_check_v1(v_w.id,p_service_date);
 if not coalesce((v_window->>'allowed')::boolean,false) then
  raise exception 'Requested work-on day conflicts with source Work window' using errcode='23514';end if;
 v_plan:=atlas.native_company_work_plan_transition_internal_v1(v_w.id,v_a.id,v_old.id,p_service_date,v_person,NULL,
   v_reason,v_reason,
   jsonb_build_object('actorPersonId',v_person,'source','person_self_place_v1','personNative',true),
   jsonb_build_object('actorPersonId',v_person,'sourceChange','person_self_place_v1'),
   jsonb_build_object('actorPersonId',v_person,'source','person_self_place_v1'));
 return jsonb_build_object('ok',true,'contractVersion','connected_person_work_placement_v1',
   'state','placed','workItemId',v_w.id,'ledgerId',v_ledger,
   'responsiblePersonId',v_person,'planId',v_plan.id,'executionDate',p_service_date,
   'newWorkCreated',false,'workerReadProven',false);
end$function$;

-- Exact versioned source: 20261119201852_atlas_native_shared_work_v1.sql / 09fae0e8dd7538747fd5ba09315d9253230a73aa
CREATE OR REPLACE FUNCTION atlas.owner_set_connected_person_work_day_self_api_v1(p_work_item_id uuid, p_ledger_id uuid, p_service_date date, p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_work atlas.work_items%rowtype;
  v_allocation atlas.work_allocations%rowtype;
  v_plan atlas.work_execution_plans%rowtype;
  v_old atlas.work_execution_plans%rowtype;
  v_owner uuid;
  v_owner_member uuid;
  v_native_intake boolean:=false;
  v_reason text:=nullif(btrim(coalesce(p_reason,'')),'');
  v_window jsonb;
  v_event text;
begin
  if auth.uid() is null or p_work_item_id is null or p_ledger_id is null
    or v_reason is null or length(v_reason) not between 12 and 1200 then
    raise exception 'Exact owner Work, Ledger and meaningful planning reason required.'
      using errcode='22023';
  end if;
  perform pg_advisory_xact_lock(hashtextextended(
    'atlas.company_work.responsibility:'||p_work_item_id::text,0));
  perform pg_advisory_xact_lock(hashtextextended(
    'atlas.company_work.plan:'||p_work_item_id::text,0));
  select * into v_work from atlas.work_items
    where id=p_work_item_id and work_state='open' for update;
  if v_work.id is null then raise exception 'Open Work required for date changes.'
    using errcode='23514'; end if;
  v_owner:=atlas.company_work_native_ledger_owner_self_v1(
    v_work.organization_id,p_ledger_id);
  -- Reuse the released exact accepted-intake governing authority. Do not
  -- manufacture a membership merely to place the original on a civil day.
  if v_work.source_object_type='ledger_work_intake' then
    v_owner:=atlas.native_intake_responsibility_owner_context_v1(v_work.organization_id,p_ledger_id,v_work.id);
    v_native_intake:=true;
    v_owner_member:=null;
  else
    v_owner_member:=atlas.current_effective_organization_membership_v1(
      v_work.organization_id);
    if not exists (
      select 1 from atlas.organization_memberships m
      where m.id=v_owner_member and m.organization_id=v_work.organization_id
        and m.person_id=v_owner and m.role='owner' and m.active
    ) then raise exception 'Current authenticated owner membership required.'
      using errcode='42501'; end if;
  end if;
  if not exists (
    select 1 from atlas.company_work_native_ledger_relevance rel
    where rel.organization_id=v_work.organization_id
      and rel.work_item_id=v_work.id
      and rel.ledger_id=p_ledger_id and rel.attribution_state='active'
      and (rel.evidence_kind in ('owner_attested','participant_attested') or
        (rel.evidence_kind='source_verified' and exists (
          select 1 from atlas.company_work_native_ledger_exact_source_v1(
            v_work.id,p_ledger_id) proof
          where proof.source_schema=rel.source_schema
            and proof.source_table=rel.source_table
            and proof.source_id=rel.source_id
        )))
  ) then raise exception 'Exact Ledger relevance required.' using errcode='42501'; end if;
  select * into v_allocation from atlas.work_allocations a
    where a.work_item_id=v_work.id and a.organization_id=v_work.organization_id
      and a.allocation_role='responsible' and a.state='active'
      and a.assignee_membership_id is null
      and a.assignee_canonical_person_id is not null
      and a.establishment_basis_kind in (
        'delegated_under_standing_scope','person_connection_receiver_uptake','original_subject_direct_assignment_v1','ledger_connection_direct_assignment')
      and a.establishment_basis->>'nativeLedgerId'=p_ledger_id::text
    limit 1;
  if v_allocation.id is null or not atlas.person_has_native_ledger_connection_v1(
    v_work.organization_id,p_ledger_id,v_allocation.assignee_canonical_person_id) then
    raise exception 'Active connected Person responsibility required.'
      using errcode='23514';
  end if;
  select * into v_old from atlas.work_execution_plans
    where work_item_id=v_work.id and plan_state in ('active','needs_replan')
    for update;
  if v_old.id is not null and
    v_old.responsible_allocation_id<>v_allocation.id then
    raise exception 'Current plan belongs to different responsibility.'
      using errcode='23514';
  end if;

  if p_service_date is null then
    if v_old.id is null then
      return jsonb_build_object('ok',true,
        'contractVersion','native_person_work_plan_v1',
        'state','already_unplanned','workItemId',v_work.id,
        'ledgerId',p_ledger_id,'responsiblePersonId',
        v_allocation.assignee_canonical_person_id,'newWorkCreated',false);
    end if;
    v_plan:=atlas.native_company_work_plan_transition_internal_v1(v_work.id,v_allocation.id,v_old.id,NULL,v_owner,v_owner_member,
      v_reason,v_reason,'{}'::jsonb,
      jsonb_build_object('sourceChange','native_person_owner_unplan_v1','actorPersonId',v_owner,'withdrawalReason',v_reason),
      jsonb_build_object('source','native_person_owner_unplan_v1','actorPersonId',v_owner));
    return jsonb_build_object('ok',true,
      'contractVersion','native_person_work_plan_v1',
      'state','unplanned','workItemId',v_work.id,'ledgerId',p_ledger_id,
      'planId',v_old.id,'responsiblePersonId',
      v_allocation.assignee_canonical_person_id,'newWorkCreated',false);
  end if;
  v_window:=atlas.company_work_execution_plan_window_check_v1(
    v_work.id,p_service_date);
  if not coalesce((v_window->>'allowed')::boolean,false) then
    raise exception 'Selected date conflicts with source-owned Work window (%).',
      v_window->>'state' using errcode='23514';
  end if;
  v_plan:=atlas.native_company_work_plan_transition_internal_v1(v_work.id,v_allocation.id,v_old.id,p_service_date,v_owner,v_owner_member,
    v_reason,v_reason,
    jsonb_build_object('source','native_person_owner_plan_v1','actorPersonId',v_owner),
    jsonb_build_object('sourceChange','native_person_owner_plan_v1','actorPersonId',v_owner),
    jsonb_build_object('source','native_person_owner_plan_v1','actorPersonId',v_owner));
  return jsonb_build_object('ok',true,
    'contractVersion','native_person_work_plan_v1',
    'state','planned','workItemId',v_work.id,
    'ledgerId',p_ledger_id,'planId',v_plan.id,
    'plannedServiceDate',v_plan.planned_service_date,
    'responsiblePersonId',v_allocation.assignee_canonical_person_id,
    'newWorkCreated',false,'workerReadProven',false);
end
$function$;

-- Exact versioned source: 20261021155715_atlas_ledger_connected_direct_assignment_v1.sql / c3448b6fd49660c9dcd92f588bd5f9fe1e5909b0
create or replace function atlas.connected_ledger_direct_assign_self_api_v1(
 p_ledger_id uuid,p_recipient_person_id uuid,p_sentence text,
 p_execution_date date,p_source_action_id text)
returns jsonb language plpgsql security definer set search_path='' as $fn$
declare v_sender uuid;v_org uuid;v_count integer;v_work atlas.work_items%rowtype;
 v_allocation atlas.work_allocations%rowtype;v_plan atlas.work_execution_plans%rowtype;
 v_title text:=nullif(btrim(coalesce(p_sentence,'')),'');
 v_action text:=nullif(btrim(coalesce(p_source_action_id,'')),'');
 v_key text;v_new boolean:=false;v_window jsonb;
begin
 if auth.uid() is null or (atlas.reality_access_self_api_v1()->>'state') is distinct from 'ready'
 then raise exception 'Signed-in canonical Person required' using errcode='42501';end if;
 v_sender:=atlas.current_person_id_v1();
 if p_ledger_id is null or p_recipient_person_id is null
  or v_sender=p_recipient_person_id or p_execution_date is null
  or v_title is null or length(v_title)>500
  or v_action is null or length(v_action)>128 then
    raise exception 'One actual Person, recipient, Ledger, work sentence and date required' using errcode='22023';end if;
 perform atlas.current_active_ledger_seat_v1(p_ledger_id);
 PERFORM 1 FROM atlas.capability_root_authority_context_self_v1(p_ledger_id);
 IF NOT FOUND THEN RAISE EXCEPTION 'Exact Ledger governing authority required' USING errcode='42501';END IF;
 select count(*),(array_agg(x.organization_id))[1] into v_count,v_org
 from atlas.ledger_organization_participations x
 join atlas.ledgers l on l.id=x.ledger_id and l.status='active'
 join ledger.ledgers nl on nl.id=x.ledger_id and nl.ledger_state='active' and nl.retired_at is null
 where x.ledger_id=p_ledger_id and x.status='active' and x.ended_at is null
   and x.participation_kind in ('governing','operating');
 if v_count<>1
  or not atlas.person_has_native_ledger_connection_v1(v_org,p_ledger_id,v_sender)
  or not atlas.person_has_native_ledger_connection_v1(v_org,p_ledger_id,p_recipient_person_id) then
  raise exception 'Both Persons must actively share this exact operating Ledger' using errcode='42501';end if;
 if not exists(select 1 from atlas.work_result_contract_policies policy
 where policy.contract_key='ordinary_company_work_worker_attestation_v1'
  and policy.active and policy.source_domain='organization'
  and policy.acceptance_mode='worker_attestation') then
    raise exception 'Ordinary Company Work result contract unavailable' using errcode='23514';end if;
 v_key:='ledger-direct:'||auth.uid()::text||':'||md5(v_action);
 perform pg_advisory_xact_lock(hashtextextended('atlas.ledger.direct:'||v_org::text||':'||v_key,0));
 select * into v_work from atlas.work_items
 where organization_id=v_org and stable_key=v_key for update;
 if v_work.id is null then
   insert into atlas.work_items(organization_id,title,work_state,source_object_type,
    created_by_user_id,stable_key,metadata,result_contract_key)
   values(v_org,v_title,'open','ledger_connected_direct_task',auth.uid(),v_key,
    jsonb_build_object('sourceContract','ledger_connected_direct_assignment_v1',
      'sourceSurface','personal_notebook_daily_log','sourceActionId',v_action,
      'createdByPersonId',v_sender,'recipientPersonId',p_recipient_person_id,
      'nativeLedgerId',p_ledger_id,'requestedExecutionDate',p_execution_date,
      'custody','institutional','noAcceptanceNeeded',true),
    'ordinary_company_work_worker_attestation_v1')
   returning * into v_work;
   v_new:=true;
   insert into atlas.company_work_native_ledger_relevance(
    organization_id,work_item_id,ledger_id,evidence_kind,
    attestation_source_ref,attestation_reason,established_by_person_id)
   values(v_org,v_work.id,p_ledger_id,'participant_attested',
    'atlas.work_items:'||v_work.id::text,
    'Authentic shared Ledger connection directly issued ordinary work to another connected Person.',
    v_sender);
   insert into atlas.company_work_result_contract_bindings_v1(
    organization_id,ledger_id,work_item_id,actor_person_id,actor_membership_id,
    contract_key,reason)
   values(v_org,p_ledger_id,v_work.id,v_sender,null,
    'ordinary_company_work_worker_attestation_v1',
    'Authentic connected Person directly assigned ordinary Work under shared Ledger connections.');
   insert into atlas.work_allocations(
    organization_id,work_item_id,assignee_membership_id,assignee_canonical_person_id,
    assigned_by_membership_id,allocation_role,state,allocated_at,establishment_basis_kind,
    establishment_basis,metadata)
   values(v_org,v_work.id,null,p_recipient_person_id,null,'responsible','active',now(),
    'ledger_connection_direct_assignment',
    jsonb_build_object('contractVersion','exact_work_responsibility_establishment_v2',
      'basisKind','ledger_connection_direct_assignment',
      'organizationId',v_org,'workItemId',v_work.id,'nativeLedgerId',p_ledger_id,
      'senderPersonId',v_sender,'assigneePersonId',p_recipient_person_id,
      'authorizationBasis','active_mutual_native_ledger_connections','establishedAt',now()),
    jsonb_build_object('source','ledger_connected_direct_assignment_v1',
      'senderPersonId',v_sender,'employeeSeatRequired',false,
      'workerReadProven',false,'recipientMayReschedule',true))
   returning * into v_allocation;
   v_window:=atlas.company_work_execution_plan_window_check_v1(v_work.id,p_execution_date);
   if not coalesce((v_window->>'allowed')::boolean,false) then
    raise exception 'Requested work day conflicts with Work source window' using errcode='23514';end if;
   v_plan:=atlas.native_company_work_plan_transition_internal_v1(v_work.id,v_allocation.id,NULL,p_execution_date,v_sender,NULL,
     'Original connected Person assigned dated Ledger Work under a shared active connection.',
     'Exact sender established an immediate work-on date in the recipient Person notebook.',
     jsonb_build_object('source','ledger_connected_direct_assignment_v1','senderPersonId',v_sender,'nativeLedgerId',p_ledger_id,'personNative',true),
     '{}'::jsonb,
     jsonb_build_object('source','ledger_connected_direct_assignment_v1','actorPersonId',v_sender));

 else
   if v_work.title is distinct from v_title
     or v_work.metadata->>'sourceActionId' is distinct from v_action
     or v_work.metadata->>'sourceContract' is distinct from 'ledger_connected_direct_assignment_v1'
     or v_work.metadata->>'createdByPersonId' is distinct from v_sender::text
     or v_work.metadata->>'recipientPersonId' is distinct from p_recipient_person_id::text
     or v_work.metadata->>'nativeLedgerId' is distinct from p_ledger_id::text
     or v_work.metadata->>'requestedExecutionDate' is distinct from p_execution_date::text
   then raise exception 'Reused source action refers to a different exact Work' using errcode='23505';end if;
   select * into v_allocation from atlas.work_allocations
    where work_item_id=v_work.id and establishment_basis_kind='ledger_connection_direct_assignment'
      and assignee_canonical_person_id=p_recipient_person_id
    order by allocated_at desc limit 1;
   select * into v_plan from atlas.work_execution_plans
    where work_item_id=v_work.id and responsible_allocation_id=v_allocation.id
    order by created_at limit 1;
   if v_allocation.id is null or v_plan.id is null then
     raise exception 'Original responsibility and day cannot be verified' using errcode='23514';end if;
 end if;
 return jsonb_build_object('ok',true,'contractVersion','ledger_connected_direct_assignment_v1',
  'state','assigned','workItemId',v_work.id,'allocationId',v_allocation.id,'planId',v_plan.id,
  'ledgerId',p_ledger_id,'responsiblePersonId',p_recipient_person_id,
  'executionDate',p_execution_date,'createdNow',v_new,
  'personDayPlacementEstablished',true,'acceptanceRequired',false,
  'employeeSeatRequired',false,'workerReadProven',false,
  'newPersonalTaskCreated',false);
end$fn$;

-- Exact versioned source: 20261021124704_atlas_build5_today_native_work_v1.sql / eab73ea2389c518991592559e5e8224367800507
create or replace function atlas.owner_create_native_ledger_today_work_self_api_v1(
  p_organization_id uuid,p_ledger_id uuid,p_scope_id uuid,
  p_sentence text,p_execution_date date,p_due_date date,
  p_source_action_id text,p_atlas_verification boolean default false)
returns jsonb language plpgsql security definer set search_path=''
as $function$
declare
  v_owner uuid;
  v_owner_membership uuid;
  v_scope atlas.company_work_standing_assignment_scopes%rowtype;
  v_work atlas.work_items%rowtype;
  v_plan atlas.work_execution_plans%rowtype;
  v_allocation jsonb;
  v_key text;
  v_title text:=nullif(btrim(coalesce(p_sentence,'')),'');
  v_action text:=nullif(btrim(coalesce(p_source_action_id,'')),'');
  v_class text:=case when p_atlas_verification then 'atlas_verification'
                     else 'ordinary' end;
  v_new boolean:=false;
begin
  if auth.uid() is null or p_organization_id is null or p_ledger_id is null
    or p_scope_id is null or v_title is null or length(v_title)>500
    or p_execution_date is null or v_action is null
    or length(v_action)>128 or p_atlas_verification is null
    or (p_due_date is not null and p_execution_date>p_due_date) then
    raise exception 'Exact task sentence, Ledger, accepted recipient scope and valid dates required.'
      using errcode='22023';
  end if;
  v_owner:=atlas.company_work_native_ledger_owner_self_v1(
    p_organization_id,p_ledger_id);
  v_owner_membership:=atlas.current_effective_organization_membership_v1(
    p_organization_id);
  if not exists (
    select 1 from atlas.organization_memberships m
    where m.id=v_owner_membership and m.organization_id=p_organization_id
      and m.person_id=v_owner and m.role='owner' and m.active
  ) then
    raise exception 'Current authenticated owner authority required.' using errcode='42501';
  end if;
  select * into v_scope from atlas.company_work_standing_assignment_scopes
    where id=p_scope_id for share;
  if v_scope.id is null or v_scope.organization_id<>p_organization_id
    or v_scope.ledger_id<>p_ledger_id
    or v_scope.proposed_by_person_id is distinct from v_owner
    or v_scope.worker_membership_id is not null
    or v_scope.scope_state<>'active' or v_scope.accepted_at is null
    or v_scope.accepted_by_person_id is distinct from v_scope.worker_person_id
    or (v_scope.valid_until is not null and v_scope.valid_until<=now())
    or v_scope.coverage_mode not in ('ledger_all_work','operation_class')
    or not atlas.person_has_native_ledger_connection_v1(
      p_organization_id,p_ledger_id,v_scope.worker_person_id) then
    raise exception 'Existing accepted exact Person/Ledger standing responsibility required.'
      using errcode='23514';
  end if;
  if not exists (
    select 1 from atlas.work_result_contract_policies policy
      where policy.contract_key='ordinary_company_work_worker_attestation_v1'
        and policy.active and policy.source_domain='organization'
        and policy.acceptance_mode='worker_attestation'
  ) then
    raise exception 'Ordinary Person result contract unavailable.' using errcode='23514';
  end if;
  v_key:='today-person-work:'||auth.uid()::text||':'||md5(v_action);
  perform pg_advisory_xact_lock(hashtextextended(
      'atlas.today.person.work:'||p_organization_id::text||':'||v_key,0));
  select * into v_work from atlas.work_items
    where organization_id=p_organization_id and stable_key=v_key for update;
  if v_work.id is not null then
    if v_work.title is distinct from v_title
      or v_work.work_state<>'open'
      or v_work.metadata->>'sourceActionId' is distinct from v_action
      or v_work.metadata->>'sourceScopeId' is distinct from p_scope_id::text
      or v_work.metadata->>'taskClassification' is distinct from v_class
      or not exists (
        select 1 from atlas.work_execution_plans p
          where p.work_item_id=v_work.id and p.plan_state='active'
          and p.planned_service_date=p_execution_date)
      or coalesce((select t.due_on_date from atlas.work_time_contracts t
          where t.work_item_id=v_work.id and t.contract_state='active'
          order by t.created_at desc limit 1),'0001-01-01'::date)
          is distinct from coalesce(p_due_date,'0001-01-01'::date) then
      raise exception 'Source action already belongs to a different Work request.'
        using errcode='23505';
    end if;
  else
    insert into atlas.work_items(
      organization_id,organization_unit_id,operation_class,
      title,work_state,source_object_type,source_object_id,
      created_by_user_id,stable_key,metadata)
    values (
      p_organization_id,
      case when v_scope.coverage_mode='operation_class'
        then v_scope.organization_unit_id else null end,
      case when v_scope.coverage_mode='operation_class'
        then v_scope.covered_operation_class else null end,
      v_title,'open',null,null,auth.uid(),v_key,
      jsonb_build_object(
        'sourceContract','today_native_ledger_work_v1',
        'sourceSurface','personal_notebook_daily_log',
        'sourceActionId',v_action,
        'sourceScopeId',p_scope_id,'taskClassification',v_class,
        'createdByPersonId',v_owner,'custody','institutional'))
    returning * into v_work;
    v_new:=true;

    insert into atlas.company_work_native_ledger_relevance(
      organization_id,work_item_id,ledger_id,evidence_kind,
      attestation_source_ref,attestation_reason,established_by_person_id)
    values (p_organization_id,v_work.id,p_ledger_id,'owner_attested',
      'atlas.work_items:'||v_work.id::text,
      'Owner-authored task on Today in the specified native Ledger.',v_owner);

    insert into atlas.company_work_result_contract_bindings_v1(
      organization_id,ledger_id,work_item_id,actor_person_id,
      actor_membership_id,contract_key,reason)
    values (p_organization_id,p_ledger_id,v_work.id,v_owner,v_owner_membership,
      'ordinary_company_work_worker_attestation_v1',
      'Owner issued ordinary notebook Work under an accepted Person responsibility.');
    update atlas.work_items set
      result_contract_key='ordinary_company_work_worker_attestation_v1'
    where id=v_work.id;

    v_allocation:=atlas.assign_native_ledger_company_work_under_scope_owner_self_api_v1(
      v_work.id,p_scope_id,
      'Owner gave exact Ledger Work through Today under a previously accepted standing responsibility.');
    if v_allocation->>'state'<>'assigned'
      or v_allocation->>'workItemId' is distinct from v_work.id::text then
      raise exception 'Canonical direct assignment was not confirmed.' using errcode='23514';
    end if;

    if p_due_date is not null then
      insert into atlas.work_time_contracts(
        organization_id,work_item_id,due_on_date,source_kind,metadata)
      values (p_organization_id,v_work.id,p_due_date,
        'owner_authored_date_only_deadline',
        jsonb_build_object('source','today_native_ledger_work_v1',
          'separateFromExecutionDate',true));
    end if;

    v_plan:=atlas.native_company_work_plan_transition_internal_v1(v_work.id,(v_allocation->>'allocationId')::uuid,NULL,p_execution_date,v_owner,v_owner_membership,
      'Owner explicitly placed assigned connected Person Work on this date.',
      'Explicit Person Day placement from Today.',
      jsonb_build_object('source','today_native_ledger_work_v1','personDayNotEmployeeWorkerDay',true),
      '{}'::jsonb,jsonb_build_object('source','today_native_ledger_work_v1'));

  end if;
  if v_plan.id is null then
    select * into v_plan from atlas.work_execution_plans
      where work_item_id=v_work.id and plan_state='active';
  end if;
  return jsonb_build_object(
    'ok',true,'contractVersion','today_native_ledger_work_v1',
    'workItemId',v_work.id,'ledgerId',p_ledger_id,
    'organizationId',p_organization_id,'responsiblePersonId',v_scope.worker_person_id,
    'scopeId',p_scope_id,'planId',v_plan.id,
    'executionDate',v_plan.planned_service_date,'dueDate',p_due_date,
    'taskClassification',v_class,'createdNow',v_new,
    'individualAcceptanceRequired',false,
    'personDayPlacementEstablished',true,'employeeWorkerDayCredentialCreated',false,
    'workerReadProven',false,'completionProven',false);
end
$function$;

-- Exact versioned source: 20261029204551_atlas_work_self_assignment_native_v1.sql / 5c8ac84573a2dfe8017277f0f5dcb820dfd5817d
CREATE OR REPLACE FUNCTION atlas.owner_direct_assign_existing_original_work_self_api_v1(p_organization_id uuid, p_ledger_id uuid, p_work_item_id uuid, p_target_person_id uuid, p_service_date date, p_action_id uuid, p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
 v_owner uuid;
 v_work atlas.work_items%rowtype;
 v_group atlas.work_decomposition_groups%rowtype;
 v_allocation atlas.work_allocations%rowtype;
 v_plan atlas.work_execution_plans%rowtype;
 v_window jsonb;
 v_reason text:=nullif(btrim(coalesce(p_reason,'')),'');
 v_created boolean:=false;
BEGIN
 IF p_organization_id IS NULL OR p_ledger_id IS NULL
    OR p_work_item_id IS NULL OR p_target_person_id IS NULL
    OR p_action_id IS NULL
    OR v_reason IS NULL OR length(v_reason) NOT BETWEEN 12 AND 1200 THEN
    RAISE EXCEPTION 'Exact existing Work, Person, action and reason required'
      USING ERRCODE='22023';
 END IF;
 v_owner:=atlas.company_work_native_ledger_owner_self_v1(
   p_organization_id,p_ledger_id);
 IF NOT atlas.person_has_native_ledger_connection_v1(
   p_organization_id,p_ledger_id,p_target_person_id) THEN
   RAISE EXCEPTION 'Direct allocation requires a genuinely connected Person'
      USING ERRCODE='42501';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended(
  'atlas.company_work.responsibility:'||p_work_item_id::text,0));
 PERFORM pg_advisory_xact_lock(hashtextextended(
  'atlas.company_work.plan:'||p_work_item_id::text,0));
 SELECT * INTO v_work FROM atlas.work_items
 WHERE id=p_work_item_id AND organization_id=p_organization_id FOR UPDATE;
 IF v_work.id IS NULL OR v_work.work_state<>'open'
   OR v_work.source_object_type<>'work_decomposition'
   OR v_work.result_contract_key NOT IN(
      'ordinary_company_work_worker_attestation_v1',
      'ordinary_company_work_manager_acceptance_v1'
   ) THEN
   RAISE EXCEPTION 'Only still-open original decomposed Work can be directly assigned.'
     USING ERRCODE='23514';
 END IF;
 SELECT g.* INTO v_group FROM atlas.work_decomposition_groups g
 JOIN atlas.work_decomposition_members m ON m.group_id=g.id
 WHERE m.child_work_item_id=v_work.id AND g.authorized_ledger_id=p_ledger_id
   AND g.parent_work_item_id=v_work.source_object_id;
 IF v_group.id IS NULL OR NOT EXISTS(
   SELECT 1 FROM atlas.company_work_native_ledger_relevance r
   WHERE r.organization_id=p_organization_id
     AND r.ledger_id=p_ledger_id AND r.work_item_id=v_work.id
     AND r.attribution_state='active'
 ) THEN RAISE EXCEPTION 'Exact governed Work/Subject Ledger provenance unavailable.'
    USING ERRCODE='42501'; END IF;
 IF EXISTS(
   SELECT 1 FROM atlas.work_allocations a
   WHERE a.organization_id=p_organization_id AND a.work_item_id=v_work.id
     AND a.state='active' AND a.allocation_role='responsible'
     AND (a.assignee_canonical_person_id IS DISTINCT FROM p_target_person_id
       OR a.establishment_basis_kind<>'original_subject_direct_assignment_v1'
       OR a.establishment_basis->>'sourceActionId'<>p_action_id::text)
 ) THEN RAISE EXCEPTION 'Another live responsibility or decision exists; use governed transfer.'
    USING ERRCODE='23514'; END IF;
 SELECT * INTO v_allocation FROM atlas.work_allocations a
 WHERE a.organization_id=p_organization_id AND a.work_item_id=v_work.id
   AND a.state='active' AND a.allocation_role='responsible'
   AND a.establishment_basis_kind='original_subject_direct_assignment_v1';
 IF v_allocation.id IS NOT NULL THEN
   SELECT * INTO v_plan FROM atlas.work_execution_plans p
   WHERE p.organization_id=p_organization_id AND p.work_item_id=v_work.id
     AND p.responsible_allocation_id=v_allocation.id AND p.plan_state='active'
   ORDER BY p.created_at LIMIT 1;
   IF v_allocation.assignee_canonical_person_id IS DISTINCT FROM p_target_person_id
       OR v_allocation.establishment_basis->>'sourceActionId' IS DISTINCT FROM p_action_id::text
       OR v_allocation.establishment_basis->>'requestedServiceDate' IS DISTINCT FROM p_service_date::text
       OR (p_service_date IS NOT NULL AND
           (v_plan.id IS NULL OR v_plan.planned_service_date IS DISTINCT FROM p_service_date))
       OR v_allocation.establishment_basis->>'decisionReason' IS DISTINCT FROM v_reason THEN
      RAISE EXCEPTION 'Exact original direct assignment retry differs from stored decision.'
        USING ERRCODE='23505';
   END IF;
 ELSE
   -- Responsibility is established independently of a work-on date. A caller
   -- may supply a date for prior signed-client compatibility; no date means
   -- no execution plan, no implied Today obligation, and no plan event.
   IF p_service_date IS NOT NULL THEN
     v_window:=atlas.company_work_execution_plan_window_check_v1(
       p_work_item_id,p_service_date);
     IF NOT coalesce((v_window->>'allowed')::boolean,false) THEN
       RAISE EXCEPTION 'Original Work may not be scheduled on requested day.'
         USING ERRCODE='23514';
     END IF;
   END IF; -- date/window validation does not guard allocation insertion
   INSERT INTO atlas.work_allocations(
     organization_id,work_item_id,assignee_membership_id,
     assignee_canonical_person_id,assigned_by_membership_id,
     allocation_role,state,allocated_at,establishment_basis_kind,
     establishment_basis,metadata
   ) VALUES(
     p_organization_id,p_work_item_id,NULL,p_target_person_id,NULL,
     'responsible','active',now(),'original_subject_direct_assignment_v1',
     jsonb_build_object(
       'contractVersion','exact_work_responsibility_establishment_v2',
       'basisKind','original_subject_direct_assignment_v1',
       'organizationId',p_organization_id,'nativeLedgerId',p_ledger_id,
       'workItemId',p_work_item_id,'decompositionId',v_group.id,
       'assigneePersonId',p_target_person_id,'senderPersonId',v_owner,
       'sourceActionId',p_action_id,'decisionReason',v_reason,
       'requestedServiceDate',p_service_date,
       'authorizationBasis','governor_exact_existing_original_work'),
     jsonb_build_object('source','original_subject_direct_assignment_v1',
       'sameOriginalCanonicalWork',true,'newTaskCreated',false,
       'employeeSeatRequired',false,'workerAttestedAsSelf',false)
   ) RETURNING * INTO v_allocation;
   IF p_service_date IS NOT NULL THEN
   v_plan:=atlas.native_company_work_plan_transition_internal_v1(p_work_item_id,v_allocation.id,NULL,p_service_date,v_owner,NULL,
     v_reason,v_reason,
     jsonb_build_object('source','original_subject_direct_assignment_v1','senderPersonId',v_owner,'originalDecompositionId',v_group.id,'workerAttestedAsSelf',false),
     '{}'::jsonb,
     jsonb_build_object('source','original_subject_direct_assignment_v1','governorPersonId',v_owner,'sourceActionId',p_action_id));

   END IF; -- optional execution plan (responsibility itself remains active)
   v_created:=true;
 END IF;
 RETURN jsonb_build_object(
   'ok',true,'contractVersion','original_subject_work_direct_responsibility_v1',
   'organizationId',p_organization_id,'ledgerId',p_ledger_id,
   'workItemId',v_work.id,'subjectDecompositionId',v_group.id,
   'targetPersonId',p_target_person_id,'allocationId',v_allocation.id,
   'planId',v_plan.id,'plannedServiceDate',v_plan.planned_service_date,
   'scheduleState',CASE WHEN v_plan.id IS NULL THEN 'unscheduled' ELSE 'scheduled' END,
   'responsibilityEstablished',true,
   'newWorkCreated',false,'newTaskCreated',false,
   'acceptanceQuestionCreated',false,
   'workerAttestedAsSelf',false,'employeeSeatRequired',false,
   'assignmentNew',v_created,'idempotent',NOT v_created);
END;
$function$;
DO $postcondition$
DECLARE r record; f pg_proc%rowtype; h oid:=to_regprocedure('atlas.native_company_work_plan_transition_internal_v1(uuid,uuid,uuid,date,uuid,uuid,text,text,jsonb,jsonb,jsonb)');
BEGIN
  IF h IS NULL OR EXISTS (SELECT 1 FROM pg_proc WHERE oid=h AND
      (prosecdef OR proowner::regrole::text IS DISTINCT FROM 'postgres'))
    OR has_function_privilege('anon',h,'EXECUTE')
    OR has_function_privilege('authenticated',h,'EXECUTE')
    OR has_function_privilege('service_role',h,'EXECUTE')
  THEN RAISE EXCEPTION 'Private native transition boundary failed'; END IF;
  FOR r IN SELECT * FROM (VALUES
    ('atlas.connected_person_place_work_self_api_v1(uuid,date,text)','a166e614e81d2f2e883a7bc6522efff9','c09b2f91bba750d95b2ada2745263aff',true),
    ('atlas.owner_set_connected_person_work_day_self_api_v1(uuid,uuid,date,text)','18d75444286f5fd33aa8d28b5ae4d645','f36201097d82056bf2671a93c8157177',true),
    ('atlas.connected_ledger_direct_assign_self_api_v1(uuid,uuid,text,date,text)','f448b9196502c0630a59c9d4fa2dff37','0780ab153844a01a35a1103d76d28d41',true),
    ('atlas.owner_create_native_ledger_today_work_self_api_v1(uuid,uuid,uuid,text,date,date,text,boolean)','5d3110f2065fe093eb34ada440ef5765','3ce4f654a1ad24441b9b88ca8b9ac37d',true),
    ('atlas.owner_direct_assign_existing_original_work_self_api_v1(uuid,uuid,uuid,uuid,date,uuid,text)','2419472e52961b332988f9cf04e4bd39','20419a3e0829cc3ebabf51aecc0dccc8',false)
  ) AS x(signature,body_hash,definition_hash,authenticated_exec)
  LOOP
    SELECT * INTO f FROM pg_proc WHERE oid=to_regprocedure(r.signature);
    IF f.oid IS NULL OR f.proowner::regrole::text IS DISTINCT FROM 'postgres'
      OR f.proacl::text IS DISTINCT FROM
        (CASE WHEN r.authenticated_exec THEN '{postgres=X/postgres,authenticated=X/postgres}' ELSE '{postgres=X/postgres}' END)
      OR NOT f.prosecdef OR f.proconfig IS DISTINCT FROM ARRAY['search_path=""']::text[]
      OR strpos(f.prosrc,'atlas.native_company_work_plan_transition_internal_v1(')=0
      OR f.prosrc ~* '(insert[[:space:]]+into|update|delete[[:space:]]+from)[[:space:]]+atlas[.]work_execution_plan(s|_events)'
    THEN RAISE EXCEPTION 'Native placement cutover/ACL assertion failed: %',r.signature; END IF;
  END LOOP;
END;
$postcondition$;
COMMIT;
-- HELD, clone-only next increment on the proven native-plan foundation.
-- No migration, public API, grant, plan write, authority change or release.
-- Nominal planned service dates are not actual intervals. Never return fit
-- or remaining minutes as if all personal commitments were already covered.
BEGIN;
CREATE FUNCTION atlas.personal_cumulative_planning_evidence_internal_v1(
  p_service_date date, p_exclude_plan_id uuid DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path TO ''
AS $evidence$
DECLARE
  v_person uuid;
  v_principal uuid;
  v_capacity jsonb;
  v_load jsonb;
  v_excluded_count bigint;
BEGIN
  IF auth.uid() IS NULL OR p_service_date IS NULL OR NOT isfinite(p_service_date)
     OR (atlas.reality_access_self_api_v1()->>'state') IS DISTINCT FROM 'ready' THEN
    RAISE EXCEPTION 'Signed Person and exact service date required' USING ERRCODE='42501';
  END IF;
  v_person:=atlas.current_person_id_v1();
  IF v_person IS NULL OR NOT EXISTS(
    SELECT 1 FROM personal.atlases pa
    WHERE pa.person_entity_id=v_person AND pa.atlas_state='active' AND pa.native
  ) THEN
    RAISE EXCEPTION 'Active native Personal Atlas required' USING ERRCODE='42501';
  END IF;
  v_principal:=atlas.personal_atlas_compatibility_principal_id_v1(v_person);
  IF v_principal IS NULL OR NOT EXISTS (
    SELECT 1 FROM atlas.principals p WHERE p.id=v_principal
      AND p.person_id=v_person AND p.user_id=auth.uid() AND p.status='active'
  ) THEN
    v_capacity:=jsonb_build_object('state','anchor_required','capacityKnown',false,
      'reason','Unique active compatibility Principal unavailable');
  ELSE
    -- Reuse the existing self-only calculation: unioned blocks, strictest
    -- overlapping reductions, known zero versus absent policy and timezone.
    -- Do not impersonate the subject or call another Person's private reader.
    v_capacity:=atlas.principal_capacity_day_state_v1(v_principal,p_service_date);
  END IF;
  WITH source_rows AS (
    SELECT p.id AS plan_id,p.plan_state,
      w.work_state,a.state AS allocation_state,a.allocation_role,
      p.organization_id,p.household_id,p.work_item_id,
      a.assignee_canonical_person_id AS direct_person,
      m.person_id AS membership_person,
      ip.person_id AS institutional_person,
      mip.person_id AS membership_record_person,
      hm.person_id AS household_person,
      m.user_id AS membership_user,hm.user_id AS household_user,
      a.assignee_membership_id AS membership_id,
      (m.id IS NULL OR atlas.organization_membership_eligible_on_date_v1(m.id,p.organization_id,p_service_date)) IS TRUE AS membership_eligible,
      (hm.id IS NULL OR hm.active) IS TRUE AS household_member_active,
      (p.household_id IS NULL OR h.status='active') IS TRUE AS household_active,
      (ip.id IS NULL OR ip.status='active') IS TRUE AS record_active,
      (mip.id IS NULL OR mip.status='active') IS TRUE AS membership_record_active,
      (a.id IS NOT NULL AND w.id IS NOT NULL
       AND a.work_item_id=p.work_item_id
       AND a.organization_id IS NOT DISTINCT FROM p.organization_id
       AND a.household_id IS NOT DISTINCT FROM p.household_id
       AND w.organization_id IS NOT DISTINCT FROM p.organization_id
       AND w.household_id IS NOT DISTINCT FROM p.household_id
       AND a.assignee_membership_id IS NOT DISTINCT FROM p.assignee_membership_id
       AND (a.assignee_membership_id IS NULL OR m.id IS NOT NULL)
       AND (a.assignee_institutional_person_record_id IS NULL OR ip.id IS NOT NULL)
       AND (m.institutional_person_record_id IS NULL OR mip.id IS NOT NULL)
       AND (a.assignee_household_member_id IS NULL OR hm.id IS NOT NULL)
      ) AS exact_custody,
      t.contract_count,t.expected_minutes,t.minimum_minutes,t.maximum_minutes,t.movement
    FROM atlas.work_execution_plans p
    LEFT JOIN atlas.work_allocations a ON a.id=p.responsible_allocation_id
    LEFT JOIN atlas.work_items w ON w.id=p.work_item_id
    LEFT JOIN atlas.organization_memberships m
      ON m.id=a.assignee_membership_id AND m.organization_id=a.organization_id
    LEFT JOIN atlas.institutional_person_records ip
      ON ip.id=a.assignee_institutional_person_record_id AND ip.organization_id=a.organization_id
    LEFT JOIN atlas.institutional_person_records mip
      ON mip.id=m.institutional_person_record_id AND mip.organization_id=m.organization_id
    LEFT JOIN atlas.households h ON h.id=p.household_id
    LEFT JOIN atlas.household_members hm
      ON hm.id=a.assignee_household_member_id AND hm.household_id=a.household_id
    LEFT JOIN LATERAL (
      SELECT count(*) AS contract_count,
        min(c.expected_duration_minutes) AS expected_minutes,
        min(c.minimum_duration_minutes) AS minimum_minutes,
        min(c.maximum_duration_minutes) AS maximum_minutes,
        min(c.movement_policy) AS movement
      FROM atlas.work_time_contracts c
      WHERE c.work_item_id=p.work_item_id AND c.contract_state='active'
        AND c.organization_id IS NOT DISTINCT FROM p.organization_id
        AND c.household_id IS NOT DISTINCT FROM p.household_id
    ) t ON true
    WHERE p.planned_service_date=p_service_date
      AND p.plan_state IN ('active','needs_replan')
  ), relevant AS (
    SELECT *,
      (exact_custody AND v_person=ANY(ARRAY[direct_person,membership_person,
          institutional_person,membership_record_person,household_person])
       AND NOT EXISTS(SELECT 1 FROM unnest(ARRAY[direct_person,membership_person,
          institutional_person,membership_record_person,household_person]) AS identities(person_id)
          WHERE person_id IS NOT NULL AND person_id<>v_person)
       AND (membership_user IS NULL OR membership_user=auth.uid())
       AND (household_user IS NULL OR household_user=auth.uid())
      ) IS TRUE AS resolved_identity
    FROM source_rows
    WHERE v_person=ANY(ARRAY[direct_person,membership_person,institutional_person,
          membership_record_person,household_person])
      OR membership_user=auth.uid() OR household_user=auth.uid()
  ), classified AS (
    SELECT *,
      (resolved_identity AND membership_eligible AND household_member_active
       AND household_active AND record_active AND membership_record_active
       AND work_state='open' AND allocation_state='active' AND allocation_role='responsible') IS TRUE AS valid_responsibility,
      (contract_count=1 AND expected_minutes IS NOT NULL
       AND expected_minutes>=0
       AND (minimum_minutes IS NULL OR expected_minutes>=minimum_minutes)
       AND (maximum_minutes IS NULL OR expected_minutes<=maximum_minutes)
       AND movement IS DISTINCT FROM 'unplaced') IS TRUE AS known_estimate
    FROM relevant
  ), kept AS (
    SELECT * FROM classified
    WHERE p_exclude_plan_id IS NULL OR plan_id<>p_exclude_plan_id
  )
  SELECT
    (SELECT count(*) FROM classified
       WHERE plan_id=p_exclude_plan_id AND valid_responsibility AND plan_state='active'),
    jsonb_build_object(
      'activeNominalPlanCount',count(*) FILTER (WHERE plan_state='active' AND valid_responsibility),
      'needsReplanCount',count(*) FILTER (WHERE plan_state='needs_replan' AND valid_responsibility),
      'unresolvedIdentityOrResponsibilityCount',count(*) FILTER (WHERE NOT valid_responsibility),
      'unknownDurationCount',count(*) FILTER (WHERE plan_state='active' AND valid_responsibility AND NOT known_estimate),
      'knownNominalExpectedMinutes',coalesce(sum(expected_minutes) FILTER
        (WHERE plan_state='active' AND valid_responsibility AND known_estimate),0),
      'fixedContractCount',count(*) FILTER (WHERE plan_state='active' AND valid_responsibility AND movement='fixed'),
      'institutionalActivePlanCount',count(*) FILTER
        (WHERE plan_state='active' AND valid_responsibility AND organization_id IS NOT NULL),
      'householdActivePlanCount',count(*) FILTER
        (WHERE plan_state='active' AND valid_responsibility AND household_id IS NOT NULL)
    )
  INTO v_excluded_count,v_load FROM kept;
  IF p_exclude_plan_id IS NOT NULL AND v_excluded_count<>1 THEN
    -- Exact own current plan on this date only. Never let caller discard
    -- somebody else's load or another day/withdrawn/ambiguous plan.
    RAISE EXCEPTION 'Exact own active plan on requested date required for exclusion' USING ERRCODE='42501';
  END IF;
  RETURN jsonb_build_object(
    'contractVersion','personal_cumulative_planning_evidence_internal_v1',
    'personId',v_person,'serviceDate',p_service_date,
    'capacityEvidence',v_capacity,'nominalPlanLoad',v_load,
    'excludedOwnPlan',p_exclude_plan_id IS NOT NULL,
    'completeCoverage',false,'placementAuthorized',false,
    'truthBoundary',jsonb_build_object(
      'dateKeyIsNotConfirmedExecutionInterval',true,
      'expectedMinutesAreNotReservations',true,
      'knownSumIsNotCompleteLoadWhenDurationOrIdentityUnknown',true,
      'unmappedAndExternalCommitmentsNotProvenCovered',true,
      'currentLedgerPlacementAuthorityNotProvenByThisReader',true,
      'participantAndUnscheduledResponsibilityNotCountedAsPlans',true,
      'fixedContractOverlapNotReconciled',true,
      'noCapacityDeductionOrFitDecision',true,
      'noWorkPlanOrCommitmentWrite',true
    )
  );
END;
$evidence$;
REVOKE ALL ON FUNCTION atlas.personal_cumulative_planning_evidence_internal_v1(date,uuid)
  FROM PUBLIC,anon,authenticated,service_role;
DO $postcondition$
DECLARE f pg_proc%rowtype;
BEGIN
  SELECT * INTO f FROM pg_proc
  WHERE oid=to_regprocedure('atlas.personal_cumulative_planning_evidence_internal_v1(date,uuid)');
  IF f.oid IS NULL OR f.prosecdef OR f.proowner::regrole::text<>'postgres'
    OR has_function_privilege('anon',f.oid,'EXECUTE')
    OR has_function_privilege('authenticated',f.oid,'EXECUTE')
    OR has_function_privilege('service_role',f.oid,'EXECUTE')
  THEN RAISE EXCEPTION 'Private invoker evidence boundary failed'; END IF;
END;
$postcondition$;
COMMIT;
