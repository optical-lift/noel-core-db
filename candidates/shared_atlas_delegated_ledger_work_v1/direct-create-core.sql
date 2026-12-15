CREATE OR REPLACE FUNCTION atlas.connected_ledger_direct_assign_operation_core_v1(p_actor_user_id uuid,p_actor_principal_id uuid,p_ledger_id uuid, p_recipient_person_id uuid, p_sentence text, p_execution_date date, p_source_action_id text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_sender uuid;v_org uuid;v_count integer;v_work atlas.work_items%rowtype;
 v_allocation atlas.work_allocations%rowtype;v_plan atlas.work_execution_plans%rowtype;
 v_title text:=nullif(btrim(coalesce(p_sentence,'')),'');
 v_action text:=nullif(btrim(coalesce(p_source_action_id,'')),'');
 v_key text;v_new boolean:=false;v_window jsonb;
begin
 SELECT c.person_id INTO STRICT v_sender FROM atlas.operational_ledger_work_context_v1(
  p_actor_user_id,p_actor_principal_id,p_ledger_id) c;
 if p_ledger_id is null or p_recipient_person_id is null
  or v_sender=p_recipient_person_id or p_execution_date is null
  or v_title is null or length(v_title)>500
  or v_action is null or length(v_action)>128 then
    raise exception 'One actual Person, recipient, Ledger, work sentence and date required' using errcode='22023';end if;
 -- Current seat and exact governing roots were checked by actor context.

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
 v_key:='ledger-direct:'||p_actor_user_id::text||':'||md5(v_action);
 perform pg_advisory_xact_lock(hashtextextended('atlas.ledger.direct:'||v_org::text||':'||v_key,0));
 select * into v_work from atlas.work_items
 where organization_id=v_org and stable_key=v_key for update;
 if v_work.id is null then
   insert into atlas.work_items(organization_id,title,work_state,source_object_type,
    created_by_user_id,stable_key,metadata,result_contract_key)
   values(v_org,v_title,'open','ledger_connected_direct_task',p_actor_user_id,v_key,
    jsonb_build_object('sourceContract','ledger_connected_direct_assignment_v1',
      'sourceSurface','personal_notebook_daily_log','sourceActionId',v_action,
      'createdByPersonId',v_sender,'recipientPersonId',p_recipient_person_id,
      'nativeLedgerId',p_ledger_id,'requestedExecutionDate',p_execution_date,
      'custody','institutional','noAcceptanceNeeded',true),
    'ordinary_company_work_worker_attestation_v1')
   returning * into v_work;
   -- Bind the exact new original to the already-admitted service context
   -- before the responsibility trigger checks the allocation insertion.
   perform set_config('atlas.delegated_ledger_work_context',
    jsonb_set(current_setting('atlas.delegated_ledger_work_context',true)::jsonb,
     '{workItemId}',to_jsonb(v_work.id::text),true)::text,true);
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
   v_plan:=atlas.native_company_work_plan_transition_operation_core_v1(p_actor_user_id,p_actor_principal_id,p_ledger_id,v_work.id,v_allocation.id,NULL,p_execution_date,v_sender,NULL,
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
end$function$;
REVOKE ALL ON FUNCTION atlas.connected_ledger_direct_assign_operation_core_v1(uuid,uuid,uuid,uuid,text,date,text) FROM PUBLIC,anon,authenticated,service_role;
