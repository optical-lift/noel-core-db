CREATE OR REPLACE FUNCTION atlas.native_company_work_plan_transition_operation_core_v1(p_actor_user_id uuid,p_actor_principal_id uuid,p_ledger_id uuid,p_work_item_id uuid, p_allocation_id uuid, p_expected_plan_id uuid, p_service_date date, p_actor_person_id uuid, p_actor_membership_id uuid, p_plan_reason text, p_event_reason text, p_insert_metadata jsonb, p_update_metadata jsonb, p_event_metadata jsonb)
 RETURNS atlas.work_execution_plans
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
DECLARE
  w atlas.work_items%rowtype;
  a atlas.work_allocations%rowtype;
  prior atlas.work_execution_plans%rowtype;
  result_plan atlas.work_execution_plans%rowtype;
  kind text;
BEGIN
  IF p_actor_person_id IS NULL THEN RAISE EXCEPTION 'Exact planning actor required' USING ERRCODE='42501'; END IF;
  SELECT * INTO w FROM atlas.work_items WHERE id=p_work_item_id FOR UPDATE;
  IF w.id IS NULL OR w.work_state<>'open' OR w.organization_id IS NULL
    OR w.household_id IS NOT NULL
  THEN RAISE EXCEPTION 'Exact open institutional original required' USING ERRCODE='23514'; END IF;
  PERFORM 1 FROM atlas.operational_ledger_work_context_v1(p_actor_user_id,p_actor_principal_id,p_ledger_id) c
  WHERE c.organization_id=w.organization_id AND c.person_id=p_actor_person_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'Exact current Ledger planning actor required' USING ERRCODE='42501'; END IF;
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
$function$;
REVOKE ALL ON FUNCTION atlas.native_company_work_plan_transition_operation_core_v1(uuid,uuid,uuid,uuid,uuid,uuid,date,uuid,uuid,text,text,jsonb,jsonb,jsonb) FROM PUBLIC,anon,authenticated,service_role;
