-- HELD SOURCE-ONLY Person/day correspondence context. Not a migration.
-- Reads existing active canonical Work responsibility, current plan dates,
-- Principal capacity and Household/Owner sources. It does not fit or place Work.
BEGIN;

DO $preimage$
BEGIN
  IF to_regprocedure('atlas.personal_day_commitment_correspondence_self_api_v1(date)') IS NOT NULL
     OR to_regprocedure('public.personal_day_commitment_correspondence_self_api_v1(date)') IS NOT NULL THEN
    RAISE EXCEPTION 'Existing Person/day correspondence reader; reconcile source instead of replacing it';
  END IF;
END
$preimage$;

CREATE OR REPLACE FUNCTION atlas.personal_day_commitment_correspondence_self_api_v1(
  p_service_date date
) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  v_person uuid;
  v_principal uuid;
  v_household uuid;
  v_zone text;
  v_day_start timestamptz;
  v_day_end timestamptz;
  v_today date;
  v_capacity jsonb;
  v_commitments jsonb;
  v_events jsonb;
  v_rhythms jsonb;
  v_obligations jsonb;
BEGIN
  IF auth.uid() IS NULL
     OR (atlas.reality_access_self_api_v1()->>'state') IS DISTINCT FROM 'ready' THEN
    RAISE EXCEPTION 'Signed-in canonical Person required.' USING ERRCODE='42501';
  END IF;
  v_person := atlas.current_person_id_v1();
  IF v_person IS NULL THEN
    RAISE EXCEPTION 'Canonical Reality Person required.' USING ERRCODE='42501';
  END IF;
  IF p_service_date IS NULL THEN
    RAISE EXCEPTION 'Exact Person service date required.' USING ERRCODE='22023';
  END IF;

  v_principal := atlas.personal_atlas_compatibility_principal_id_v1(v_person);
  IF v_principal IS NULL THEN
    RAISE EXCEPTION 'Unique Personal capacity carrier required.' USING ERRCODE='42501';
  END IF;
  SELECT h.id, h.timezone
    INTO v_household, v_zone
  FROM atlas.principals p
  JOIN atlas.households h ON h.id=p.active_household_id AND h.status='active'
  WHERE p.id=v_principal AND p.person_id=v_person AND p.status='active'
  LIMIT 1;
  IF v_household IS NULL OR nullif(v_zone,'') IS NULL THEN
    RAISE EXCEPTION 'Current Person Household and timezone required.' USING ERRCODE='42501';
  END IF;

  v_today := (statement_timestamp() AT TIME ZONE v_zone)::date;
  IF p_service_date < v_today-14 OR p_service_date > v_today+30 THEN
    RAISE EXCEPTION 'Person/day context is limited to a near-term date.' USING ERRCODE='22023';
  END IF;
  v_day_start := p_service_date::timestamp AT TIME ZONE v_zone;
  v_day_end := (p_service_date+1)::timestamp AT TIME ZONE v_zone;
  v_capacity := atlas.principal_capacity_day_state_v1(v_principal,p_service_date);

  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'sourceKind','canonical_work_responsibility',
    'canonicalWorkItemId',w.id,
    'responsibilityAllocationId',a.id,
    'responsibilityState',a.state,
    'allocationBasisKind',a.establishment_basis_kind,
    'organizationId',w.organization_id,
    'householdId',w.household_id,
    'workState',w.work_state,
    'currentPlanId',p.id,
    'currentPlanState',p.plan_state,
    'plannedServiceDate',p.planned_service_date,
    'exposureServiceDate',p.exposure_service_date,
    'dayCorrespondence',case
      when p.plan_state='active' and p.planned_service_date=p_service_date then 'placed_on_day'
      when p.plan_state='active' then 'placed_on_another_day'
      when p.plan_state='needs_replan' then 'plan_needs_recalculation'
      else 'active_responsibility_without_current_placement'
    end,
    'durationState','not_asserted_by_correspondence_reader',
    'estimatedMinutes',null
  ) ORDER BY w.id,a.id),'[]'::jsonb)
  INTO v_commitments
  FROM atlas.work_allocations a
  JOIN atlas.work_items w ON w.id=a.work_item_id
  LEFT JOIN LATERAL (
    SELECT x.id,x.plan_state,x.planned_service_date,x.exposure_service_date
    FROM atlas.work_execution_plans x
    WHERE x.work_item_id=w.id
      AND x.responsible_allocation_id=a.id
      AND x.organization_id IS NOT DISTINCT FROM w.organization_id
      AND x.household_id IS NOT DISTINCT FROM w.household_id
    ORDER BY x.updated_at DESC,x.id DESC
    LIMIT 1
  ) p ON true
  WHERE a.assignee_canonical_person_id=v_person
    AND a.assignee_membership_id IS NULL
    AND a.allocation_role='responsible'
    AND a.state='active';

  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'sourceKind','household_event','sourceId',e.id,'title',e.title,
    'startsAt',e.starts_at,'endsAt',e.ends_at,'fixed',e.fixed,
    'blocksCapacity',e.blocks_capacity,'floorClass',e.floor_class)
    ORDER BY e.starts_at,e.id),'[]'::jsonb)
  INTO v_events
  FROM atlas.household_events e
  WHERE e.household_id=v_household AND (e.fixed OR e.blocks_capacity)
    AND e.starts_at<v_day_end AND e.ends_at>v_day_start;

  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'sourceKind','household_rhythm','sourceId',r.id,'stableKey',r.stable_key,
    'title',r.title,'windowStart',r.next_window_start,'windowEnd',r.next_window_end,
    'expectedMinutes',r.expected_minutes,'blocksCapacity',r.blocks_capacity,
    'floorClass',r.floor_class)
    ORDER BY r.next_window_start NULLS LAST,r.id),'[]'::jsonb)
  INTO v_rhythms
  FROM atlas.household_rhythms r
  WHERE r.household_id=v_household AND r.active
    AND r.next_window_start<v_day_end AND r.next_window_end>v_day_start;

  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'sourceKind','owner_obligation','sourceId',o.id,'stableKey',o.stable_key,
    'domain',o.domain,'title',o.title,'fixedAt',o.fixed_at,
    'mustBeginBy',o.must_begin_by,'mustFinishBy',o.must_finish_by,
    'preferredWindow',o.preferred_window,'expectedMinutes',o.expected_minutes,
    'protectionLevel',o.protection_level,'floorClass',o.floor_class,
    'ownerCapability',o.owner_capability,'status',o.status)
    ORDER BY coalesce(o.fixed_at,o.must_begin_by,o.must_finish_by),o.id),'[]'::jsonb)
  INTO v_obligations
  FROM atlas.owner_obligations o
  WHERE o.principal_id=v_principal
    AND o.status NOT IN ('completed','cancelled')
    AND (
      (o.fixed_at>=v_day_start AND o.fixed_at<v_day_end)
      OR (o.must_begin_by IS NOT NULL AND o.must_finish_by IS NOT NULL
          AND o.must_begin_by<v_day_end AND o.must_finish_by>=v_day_start)
      OR (o.preferred_window && tstzrange(v_day_start,v_day_end,'[)'))
    );

  RETURN jsonb_build_object(
    'ok',true,
    'contractVersion','personal_day_commitment_correspondence_self_api_v1',
    'personEntityId',v_person,'principalId',v_principal,'householdId',v_household,
    'serviceDate',p_service_date,'timezone',v_zone,
    'capacity',v_capacity,
    'activeCanonicalWorkResponsibilities',v_commitments,
    'fixedHouseholdEvents',v_events,
    'activeHouseholdRhythms',v_rhythms,
    'inWindowOwnerObligations',v_obligations,
    'sourceCoverage',jsonb_build_object(
      'externalCalendarCoverageEstablished',false,
      'activeResponsibilitiesUseExactPersonAndAllocation',true,
      'workDurationAvailableFromThisReader',false,
      'dateOnlyPlansAreNotTimeIntervals',true
    ),
    'truthBoundary',jsonb_build_object(
      'readOnly',true,'sourcePreserved',true,
      'activeAllocationIsCorrespondenceNotNewConsent',true,
      'noUnknownDurationInference',true,
      'noContiguousWindowFit',true,'noPlacementAuthority',true,
      'noScheduleMutation',true,'noClockAdmission',true,
      'noActualOrResultAssertion',true
    )
  );
END
$function$;

REVOKE ALL ON FUNCTION atlas.personal_day_commitment_correspondence_self_api_v1(date)
  FROM PUBLIC,anon,authenticated,service_role;

CREATE OR REPLACE FUNCTION public.personal_day_commitment_correspondence_self_api_v1(
  p_service_date date
) RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO ''
AS $function$
  SELECT atlas.personal_day_commitment_correspondence_self_api_v1(p_service_date);
$function$;

REVOKE ALL ON FUNCTION public.personal_day_commitment_correspondence_self_api_v1(date)
  FROM PUBLIC,anon,service_role;
GRANT EXECUTE ON FUNCTION public.personal_day_commitment_correspondence_self_api_v1(date)
  TO authenticated;

COMMIT;
