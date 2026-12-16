CREATE OR REPLACE FUNCTION atlas.work_focus_owner_reassignment_preflight_operation_core_v1(p_actor_user_id uuid,p_actor_principal_id uuid,p_organization_id uuid, p_ledger_id uuid, p_work_item_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_owner uuid; v_old atlas.work_allocations%rowtype; n integer;
BEGIN
 v_owner:=atlas.native_intake_responsibility_owner_operation_core_v1(
   p_actor_user_id,p_actor_principal_id,p_organization_id,p_ledger_id,p_work_item_id);
 SELECT count(*) INTO n FROM atlas.work_allocations
  WHERE work_item_id=p_work_item_id AND allocation_role='responsible' AND state='active';
 SELECT * INTO v_old FROM atlas.work_allocations
  WHERE work_item_id=p_work_item_id AND allocation_role='responsible' AND state='active'
  ORDER BY id LIMIT 1;
 IF n>1 OR (n=1 AND (v_old.assignee_canonical_person_id IS NULL
       OR v_old.assignee_membership_id IS NOT NULL
       OR v_old.organization_id IS DISTINCT FROM p_organization_id
       OR v_old.establishment_basis_kind IS NULL
       OR v_old.establishment_basis_kind NOT IN ('person_connection_receiver_uptake','ledger_connection_direct_assignment')
       OR v_old.establishment_basis->>'nativeLedgerId' IS DISTINCT FROM p_ledger_id::text))
 OR EXISTS(SELECT 1 FROM atlas.work_execution_plans WHERE work_item_id=p_work_item_id
      AND plan_state IN ('active','needs_replan'))
 OR EXISTS(SELECT 1 FROM atlas.work_execution_results WHERE work_item_id=p_work_item_id)
 OR EXISTS(SELECT 1 FROM atlas.work_result_acceptances WHERE work_item_id=p_work_item_id)
 OR EXISTS(SELECT 1 FROM atlas.company_work_initial_responsibility_offers
      WHERE work_item_id=p_work_item_id AND offer_state='offered')
 THEN RAISE EXCEPTION 'Existing responsibility, plan, result or offer requires separate reconciliation' USING ERRCODE='23514';END IF;
 RETURN jsonb_build_object('ok',true,'contractVersion','canonical_work_direct_reassignment_preflight_v1',
   'organizationId',p_organization_id,'ledgerId',p_ledger_id,'workItemId',p_work_item_id,
   'currentAllocationId',v_old.id,'currentPersonId',v_old.assignee_canonical_person_id,
   'canAssign',n=0,'canReassign',n=1,'governingPersonId',v_owner);
END;
$function$;
REVOKE ALL ON FUNCTION atlas.work_focus_owner_reassignment_preflight_operation_core_v1(uuid,uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
