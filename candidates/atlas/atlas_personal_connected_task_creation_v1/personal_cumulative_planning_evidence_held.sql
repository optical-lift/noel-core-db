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
