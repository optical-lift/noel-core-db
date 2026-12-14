-- HELD SOURCE ONLY; no production execution. Noel #3730.
-- First narrow authoring increment: an explicit estimate on the signed Person's
-- own open native Ledger responsibility. Never mutate an external source contract.
BEGIN;
CREATE FUNCTION atlas.own_ledger_work_estimate_context_internal_v1(
  p_work_item_id uuid,p_ledger_id uuid,p_allocation_id uuid
) RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO ''
AS $function$
DECLARE
  v_person uuid;
  v_owner uuid;
  v_member uuid;
  v_work atlas.work_items%rowtype;
  v_allocation atlas.work_allocations%rowtype;
BEGIN
  IF auth.uid() IS NULL OR (atlas.reality_access_self_api_v1()->>'state') IS DISTINCT FROM 'ready'
  THEN RAISE EXCEPTION 'Signed canonical Person required.' USING ERRCODE='42501'; END IF;
  v_person:=atlas.current_person_id_v1();
  IF v_person IS NULL THEN RAISE EXCEPTION 'Canonical Person required.' USING ERRCODE='42501'; END IF;
  IF p_work_item_id IS NULL OR p_ledger_id IS NULL OR p_allocation_id IS NULL
  THEN RAISE EXCEPTION 'Exact original, allocation and Ledger required.' USING ERRCODE='22023'; END IF;
  SELECT * INTO v_work FROM atlas.work_items
    WHERE id=p_work_item_id AND work_state='open' AND organization_id IS NOT NULL AND household_id IS NULL;
  IF v_work.id IS NULL THEN RAISE EXCEPTION 'Exact open Ledger Work required.' USING ERRCODE='42501'; END IF;
  v_owner:=atlas.company_work_native_ledger_owner_self_v1(v_work.organization_id,p_ledger_id);
  IF v_work.source_object_type='ledger_work_intake' THEN
    v_owner:=atlas.native_intake_responsibility_owner_context_v1(v_work.organization_id,p_ledger_id,v_work.id);
  ELSE
    v_member:=atlas.current_effective_organization_membership_v1(v_work.organization_id);
    IF NOT EXISTS(SELECT 1 FROM atlas.organization_memberships m WHERE m.id=v_member
      AND m.organization_id=v_work.organization_id AND m.person_id=v_owner AND m.role='owner' AND m.active)
    THEN RAISE EXCEPTION 'Current owner membership required.' USING ERRCODE='42501'; END IF;
  END IF;
  IF v_owner IS DISTINCT FROM v_person THEN RAISE EXCEPTION 'Signed self-responsible owner required.' USING ERRCODE='42501'; END IF;
  IF NOT EXISTS (
    SELECT 1 FROM atlas.company_work_native_ledger_relevance rel
    WHERE rel.organization_id=v_work.organization_id AND rel.work_item_id=v_work.id
      AND rel.ledger_id=p_ledger_id AND rel.attribution_state='active'
      AND (rel.evidence_kind IN ('owner_attested','participant_attested') OR
        (rel.evidence_kind='source_verified' AND EXISTS (
          SELECT 1 FROM atlas.company_work_native_ledger_exact_source_v1(v_work.id,p_ledger_id) proof
          WHERE proof.source_schema=rel.source_schema AND proof.source_table=rel.source_table AND proof.source_id=rel.source_id)))
  ) THEN RAISE EXCEPTION 'Exact Ledger relevance required.' USING ERRCODE='42501'; END IF;
  SELECT * INTO v_allocation FROM atlas.work_allocations a
    WHERE a.id=p_allocation_id AND a.work_item_id=v_work.id AND a.organization_id=v_work.organization_id
      AND a.household_id IS NULL AND a.allocation_role='responsible' AND a.state='active'
      AND a.assignee_membership_id IS NULL AND a.assignee_canonical_person_id=v_person
      AND a.establishment_basis_kind IN ('delegated_under_standing_scope','person_connection_receiver_uptake',
        'original_subject_direct_assignment_v1','ledger_connection_direct_assignment')
      AND a.establishment_basis->>'nativeLedgerId'=p_ledger_id::text;
  IF v_allocation.id IS NULL OR NOT atlas.person_has_native_ledger_connection_v1(v_work.organization_id,p_ledger_id,v_person)
    OR EXISTS(SELECT 1 FROM atlas.work_allocations a WHERE a.work_item_id=v_work.id AND a.allocation_role='responsible'
      AND a.state='active' AND a.id<>v_allocation.id)
  THEN RAISE EXCEPTION 'Exact current self-responsibility required.' USING ERRCODE='42501'; END IF;

  RETURN jsonb_build_object('personId',v_person,'organizationId',v_work.organization_id,
    'workItemId',v_work.id,'allocationId',v_allocation.id,'ledgerId',p_ledger_id);
END
$function$;
ALTER FUNCTION atlas.own_ledger_work_estimate_context_internal_v1(uuid,uuid,uuid) OWNER TO postgres;
REVOKE ALL ON FUNCTION atlas.own_ledger_work_estimate_context_internal_v1(uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION atlas.read_own_ledger_work_estimate_self_api_v1(
  p_work_item_id uuid,p_ledger_id uuid,p_allocation_id uuid
) RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO ''
AS $function$
DECLARE
  v_context jsonb;
  v_contract atlas.work_time_contracts%rowtype;
  v_editable boolean;
BEGIN
  v_context:=atlas.own_ledger_work_estimate_context_internal_v1(p_work_item_id,p_ledger_id,p_allocation_id);
  SELECT * INTO v_contract FROM atlas.work_time_contracts WHERE work_item_id=p_work_item_id AND contract_state='active';
  v_editable:=v_contract.id IS NULL OR (
    v_contract.organization_id::text=v_context->>'organizationId' AND v_contract.household_id IS NULL AND
    v_contract.source_kind='responsible_person_explicit_duration_v1' AND
    v_contract.metadata->>'personId'=v_context->>'personId' AND
    v_contract.metadata->>'allocationId'=p_allocation_id::text AND
    v_contract.metadata->>'ledgerId'=p_ledger_id::text AND
    v_contract.earliest_lawful_at IS NULL AND v_contract.latest_lawful_at IS NULL AND
    v_contract.preferred_start_at IS NULL AND v_contract.preferred_end_at IS NULL AND
    v_contract.hard_finish_at IS NULL AND v_contract.due_on_date IS NULL AND
    v_contract.minimum_duration_minutes IS NULL AND v_contract.maximum_duration_minutes IS NULL AND
    v_contract.movement_policy='movable' AND v_contract.consequence_of_delay='{}'::jsonb);
  RETURN v_context||jsonb_build_object('ok',true,'contractVersion','read_own_ledger_work_estimate_self_api_v1',
    'contractId',v_contract.id,'expectedMinutes',v_contract.expected_duration_minutes,
    'authoringState',CASE WHEN coalesce(v_editable,false) THEN 'editable' ELSE 'source_owned' END,
    'readOnly',true,'noPlanMutation',true);
END
$function$;
ALTER FUNCTION atlas.read_own_ledger_work_estimate_self_api_v1(uuid,uuid,uuid) OWNER TO postgres;
REVOKE ALL ON FUNCTION atlas.read_own_ledger_work_estimate_self_api_v1(uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.read_own_ledger_work_estimate_self_api_v1(
  p_work_item_id uuid,p_ledger_id uuid,p_allocation_id uuid
) RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO ''
AS $function$
  SELECT atlas.read_own_ledger_work_estimate_self_api_v1($1,$2,$3);
$function$;
ALTER FUNCTION public.read_own_ledger_work_estimate_self_api_v1(uuid,uuid,uuid) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.read_own_ledger_work_estimate_self_api_v1(uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.read_own_ledger_work_estimate_self_api_v1(uuid,uuid,uuid) TO authenticated;

CREATE FUNCTION atlas.record_own_ledger_work_estimate_self_api_v1(
  p_work_item_id uuid,p_ledger_id uuid,p_allocation_id uuid,
  p_expected_contract_id uuid,p_minutes integer,p_action_id uuid
) RETURNS jsonb
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO ''
AS $function$
DECLARE
  v_person uuid;
  v_context jsonb;
  v_work atlas.work_items%rowtype;
  v_allocation atlas.work_allocations%rowtype;
  v_contract atlas.work_time_contracts%rowtype;
  v_new atlas.work_time_contracts%rowtype;
  v_source constant text := 'responsible_person_explicit_duration_v1';
  v_replay boolean := false;
BEGIN
  IF p_work_item_id IS NULL OR p_ledger_id IS NULL OR p_allocation_id IS NULL
    OR p_action_id IS NULL OR p_minutes IS NULL OR p_minutes NOT BETWEEN 1 AND 1440
  THEN RAISE EXCEPTION 'Exact original, allocation, Ledger, action and positive estimate required.' USING ERRCODE='22023'; END IF;
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Signed canonical Person required.' USING ERRCODE='42501'; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended('atlas.company_work.responsibility:'||p_work_item_id::text,0));
  PERFORM pg_advisory_xact_lock(hashtextextended('atlas.company_work.plan:'||p_work_item_id::text,0));
  v_context:=atlas.own_ledger_work_estimate_context_internal_v1(p_work_item_id,p_ledger_id,p_allocation_id);
  v_person:=(v_context->>'personId')::uuid;
  SELECT * INTO STRICT v_work FROM atlas.work_items WHERE id=p_work_item_id FOR UPDATE;
  SELECT * INTO STRICT v_allocation FROM atlas.work_allocations WHERE id=p_allocation_id FOR UPDATE;
  -- Reconfirm after obtaining row locks, including current responsibility.
  PERFORM atlas.own_ledger_work_estimate_context_internal_v1(p_work_item_id,p_ledger_id,p_allocation_id);

  SELECT * INTO v_contract FROM atlas.work_time_contracts WHERE work_item_id=v_work.id AND contract_state='active' FOR UPDATE;
  IF v_contract.id IS NOT NULL AND (v_contract.organization_id IS DISTINCT FROM v_work.organization_id OR v_contract.household_id IS NOT NULL)
  THEN RAISE EXCEPTION 'Existing contract custody differs.' USING ERRCODE='23514'; END IF;
  -- This source is duration-only. Never supersede or change event, production,
  -- deadline or other source-owned contracts. Broader field authority is held.
  IF v_contract.id IS NOT NULL AND (
    v_contract.source_kind IS DISTINCT FROM v_source OR
    v_contract.metadata->>'personId' IS DISTINCT FROM v_person::text OR
    v_contract.metadata->>'allocationId' IS DISTINCT FROM v_allocation.id::text OR
    v_contract.metadata->>'ledgerId' IS DISTINCT FROM p_ledger_id::text OR
    v_contract.earliest_lawful_at IS NOT NULL OR v_contract.latest_lawful_at IS NOT NULL OR
    v_contract.preferred_start_at IS NOT NULL OR v_contract.preferred_end_at IS NOT NULL OR
    v_contract.hard_finish_at IS NOT NULL OR v_contract.due_on_date IS NOT NULL OR
    v_contract.minimum_duration_minutes IS NOT NULL OR v_contract.maximum_duration_minutes IS NOT NULL OR
    v_contract.movement_policy IS DISTINCT FROM 'movable' OR v_contract.consequence_of_delay IS DISTINCT FROM '{}'::jsonb
  ) THEN RAISE EXCEPTION 'Existing source time contract requires its own authoring authority.' USING ERRCODE='42501'; END IF;
  IF v_contract.id IS NOT NULL AND v_contract.source_id=p_action_id THEN
    IF v_contract.expected_duration_minutes IS DISTINCT FROM p_minutes OR
      v_contract.metadata->>'priorContractId' IS DISTINCT FROM p_expected_contract_id::text
    THEN RAISE EXCEPTION 'Action identity already used for different estimate.' USING ERRCODE='23514'; END IF;
    v_new:=v_contract;v_replay:=true;
  ELSE
    IF v_contract.id IS DISTINCT FROM p_expected_contract_id
      OR EXISTS(SELECT 1 FROM atlas.work_time_contracts c WHERE c.work_item_id=v_work.id AND c.source_kind=v_source AND c.source_id=p_action_id)
    THEN RAISE EXCEPTION 'Estimate source changed; reread before authoring.' USING ERRCODE='40001'; END IF;
    IF v_contract.id IS NOT NULL THEN
      UPDATE atlas.work_time_contracts SET contract_state='superseded',superseded_at=statement_timestamp(),updated_at=statement_timestamp()
      WHERE id=v_contract.id;
    END IF;
    INSERT INTO atlas.work_time_contracts(organization_id,work_item_id,expected_duration_minutes,source_kind,source_id,metadata)
      VALUES(v_work.organization_id,v_work.id,p_minutes,v_source,p_action_id,
        jsonb_build_object('personId',v_person,'allocationId',v_allocation.id,'ledgerId',p_ledger_id,
          'actorUserId',auth.uid(),'priorContractId',v_contract.id,'authoringBasis','explicit_responsible_person_estimate',
          'noMovementAuthorityGranted',true))
      RETURNING * INTO v_new;
  END IF;
  RETURN jsonb_build_object('ok',true,'contractVersion','record_own_ledger_work_estimate_self_api_v1',
    'workItemId',v_work.id,'ledgerId',p_ledger_id,'organizationId',v_work.organization_id,
    'allocationId',v_allocation.id,'personId',v_person,'contractId',v_new.id,
    'expectedMinutes',v_new.expected_duration_minutes,'actionId',p_action_id,'idempotent',v_replay,
    'noPlanMutation',true,'noReservation',true,'noResultAssertion',true,'sourceHistoryPreserved',true);
END
$function$;
ALTER FUNCTION atlas.record_own_ledger_work_estimate_self_api_v1(uuid,uuid,uuid,uuid,integer,uuid) OWNER TO postgres;
REVOKE ALL ON FUNCTION atlas.record_own_ledger_work_estimate_self_api_v1(uuid,uuid,uuid,uuid,integer,uuid) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION public.record_own_ledger_work_estimate_self_api_v1(
  p_work_item_id uuid,p_ledger_id uuid,p_allocation_id uuid,
  p_expected_contract_id uuid,p_minutes integer,p_action_id uuid
) RETURNS jsonb LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path TO ''
AS $function$
  SELECT atlas.record_own_ledger_work_estimate_self_api_v1($1,$2,$3,$4,$5,$6);
$function$;
ALTER FUNCTION public.record_own_ledger_work_estimate_self_api_v1(uuid,uuid,uuid,uuid,integer,uuid) OWNER TO postgres;
REVOKE ALL ON FUNCTION public.record_own_ledger_work_estimate_self_api_v1(uuid,uuid,uuid,uuid,integer,uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.record_own_ledger_work_estimate_self_api_v1(uuid,uuid,uuid,uuid,integer,uuid) TO authenticated;
COMMIT;
