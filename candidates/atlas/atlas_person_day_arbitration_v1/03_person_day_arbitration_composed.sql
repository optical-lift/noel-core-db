-- HELD SOURCE-ONLY Person/day composed package; not a migration.
-- Components are exact Noel main blobs 8dac6b21 and e8f28286.
-- Transaction wrappers are composed once so the pair installs atomically.
BEGIN;
-- HELD SOURCE-ONLY Person/day correspondence context. Not a migration.
-- Reads existing active canonical Work responsibility, current plan dates,
-- Principal capacity and Household/Owner sources. It does not fit or place Work.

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

-- HELD SOURCE-ONLY Person/day arbitration and contiguous-window candidate read.
-- Reuses correspondence and installed Principal capacity sources; no placement.

DO $preimage$
BEGIN
  IF to_regprocedure('atlas.personal_day_arbitration_and_fit_self_api_v1(date,uuid,integer)') IS NOT NULL
     OR to_regprocedure('public.personal_day_arbitration_and_fit_self_api_v1(date,uuid,integer)') IS NOT NULL THEN
    RAISE EXCEPTION 'Existing Person/day arbitration read; reconcile source instead of replacing it';
  END IF;
  IF to_regprocedure('atlas.personal_day_commitment_correspondence_self_api_v1(date)') IS NULL THEN
    RAISE EXCEPTION 'Accepted Person/day correspondence source required';
  END IF;
END
$preimage$;

CREATE FUNCTION atlas.personal_day_arbitration_and_fit_self_api_v1(
  p_service_date date,
  p_work_item_id uuid,
  p_duration_minutes integer DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  v_context jsonb;
  v_capacity jsonb;
  v_person uuid;
  v_principal uuid;
  v_day_start timestamptz;
  v_day_end timestamptz;
  v_duration integer;
  v_target jsonb;
  v_occupied tstzmultirange;
  v_free tstzmultirange;
  v_windows jsonb := '[]'::jsonb;
  v_window jsonb;
  v_row record;
  v_adjustments integer := 0;
  v_other_unplaced integer := 0;
  v_other_on_day integer := 0;
  v_attention_sequence jsonb := '[]'::jsonb;
  v_state text;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Signed-in canonical Person required.' USING ERRCODE='42501';
  END IF;
  IF p_service_date IS NULL OR p_work_item_id IS NULL THEN
    RAISE EXCEPTION 'Exact service date and canonical Work item required.' USING ERRCODE='22023';
  END IF;
  IF p_duration_minutes IS NOT NULL AND (p_duration_minutes < 1 OR p_duration_minutes > 1440) THEN
    RAISE EXCEPTION 'Duration must be a known positive number of minutes no greater than one day.' USING ERRCODE='22023';
  END IF;

  v_context := atlas.personal_day_commitment_correspondence_self_api_v1(p_service_date);
  v_person := (v_context->>'personEntityId')::uuid;
  v_principal := (v_context->>'principalId')::uuid;
  v_capacity := v_context->'capacity';

  SELECT item INTO v_target
  FROM jsonb_array_elements(v_context->'activeCanonicalWorkResponsibilities') item
  WHERE item->>'canonicalWorkItemId'=p_work_item_id::text
    AND item->>'responsibilityState'='active'
    AND item->>'workState'='open'
  LIMIT 1;
  IF v_target IS NULL THEN
    RAISE EXCEPTION 'Exact open Work with this signed Person active responsibility required.' USING ERRCODE='42501';
  END IF;

  IF coalesce((v_capacity->>'capacityKnown')::boolean,false)
     AND nullif(v_capacity->>'startsAt','') IS NOT NULL
     AND nullif(v_capacity->>'endsAt','') IS NOT NULL THEN
    v_day_start := (v_capacity->>'startsAt')::timestamptz;
    v_day_end := (v_capacity->>'endsAt')::timestamptz;

    SELECT coalesce(range_agg(tstzrange(b.starts_at,b.ends_at,'[)')),'{}'::tstzmultirange)
      INTO v_occupied
    FROM (
      SELECT x.starts_at,x.ends_at
      FROM atlas.principal_capacity_blocks_v1 x
      WHERE x.principal_id=v_principal AND x.ends_at>v_day_start AND x.starts_at<v_day_end
      UNION
      SELECT e.starts_at,e.ends_at
      FROM atlas.household_events e
      JOIN atlas.principals p ON p.active_household_id=e.household_id
      WHERE p.id=v_principal AND e.fixed AND NOT e.blocks_capacity
        AND e.ends_at>v_day_start AND e.starts_at<v_day_end
    ) b;

    v_free := tstzmultirange(tstzrange(v_day_start,v_day_end,'[)')) - v_occupied;
    FOR v_row IN
      SELECT lower(piece) AS starts_at,upper(piece) AS ends_at
      FROM unnest(v_free) AS piece
      ORDER BY lower(piece)
    LOOP
      v_window := jsonb_build_object(
        'startsAt',v_row.starts_at,'endsAt',v_row.ends_at,
        'elapsedMinutes',floor(extract(epoch FROM (v_row.ends_at-v_row.starts_at))/60)::integer,
        'durationFits',CASE WHEN p_duration_minutes IS NULL THEN NULL
          ELSE extract(epoch FROM (v_row.ends_at-v_row.starts_at))/60 >= p_duration_minutes END,
        'timeSource','effective_capacity_policy_minus_recorded_fixed_blocks'
      );
      v_windows := v_windows || jsonb_build_array(v_window);
    END LOOP;

    SELECT count(*) INTO v_adjustments
    FROM atlas.principal_capacity_adjustments a
    WHERE a.principal_id=v_principal AND a.active
      AND a.ends_at>v_day_start AND a.starts_at<v_day_end
      AND a.availability_fraction<1;
  END IF;

  SELECT count(*) FILTER(WHERE item->>'dayCorrespondence'='placed_on_day'),
         count(*) FILTER(WHERE item->>'dayCorrespondence' IN
           ('active_responsibility_without_current_placement','plan_needs_recalculation'))
    INTO v_other_on_day,v_other_unplaced
  FROM jsonb_array_elements(v_context->'activeCanonicalWorkResponsibilities') item
  WHERE item->>'canonicalWorkItemId'<>p_work_item_id::text;

  IF NOT coalesce((v_capacity->>'capacityKnown')::boolean,false)
     OR v_day_start IS NULL OR v_day_end IS NULL THEN
    v_state := CASE WHEN v_capacity->>'availabilityState'='confirmed_unavailable'
      THEN 'known_zero_capacity' ELSE 'capacity_unknown' END;
  ELSIF p_duration_minutes IS NULL THEN
    v_state := 'unknown_duration';
  ELSIF NOT EXISTS (
    SELECT 1 FROM jsonb_array_elements(v_windows) w
    WHERE coalesce((w->>'durationFits')::boolean,false)
  ) THEN
    v_state := 'no_contiguous_known_window';
  ELSIF v_adjustments>0 THEN
    v_state := 'window_candidate_with_adjusted_capacity';
  ELSIF v_other_on_day>0 OR v_other_unplaced>0 THEN
    v_state := 'window_candidate_with_unarbitrated_work';
  ELSE
    v_state := 'window_candidate_from_recorded_blocks';
  END IF;

  WITH entries AS (
    SELECT
      'household_event'::text AS source_kind,
      item->>'sourceId' AS source_id,
      item->>'title' AS title,
      nullif(item->>'startsAt','')::timestamptz AS known_time,
      jsonb_build_object(
        'sourceKind','household_event','sourceId',item->>'sourceId','title',item->>'title',
        'startsAt',item->'startsAt','endsAt',item->'endsAt',
        'floorClass',item->'floorClass','protectionLevel',item->'protectionLevel',
        'orderingBasis','recorded_fixed_or_capacity_block_interval',
        'priorityRank',null
      ) AS entry
    FROM jsonb_array_elements(coalesce(v_context->'fixedHouseholdEvents','[]'::jsonb)) item
    UNION ALL
    SELECT
      'household_rhythm',item->>'sourceId',item->>'title',
      nullif(item->>'windowStart','')::timestamptz,
      jsonb_build_object(
        'sourceKind','household_rhythm','sourceId',item->>'sourceId','title',item->>'title',
        'windowStart',item->'windowStart','windowEnd',item->'windowEnd',
        'expectedMinutes',item->'expectedMinutes','floorClass',item->'floorClass',
        'orderingBasis','recorded_household_window','priorityRank',null
      )
    FROM jsonb_array_elements(coalesce(v_context->'activeHouseholdRhythms','[]'::jsonb)) item
    UNION ALL
    SELECT
      'owner_obligation',item->>'sourceId',item->>'title',
      coalesce(nullif(item->>'fixedAt','')::timestamptz,
               nullif(item->>'mustBeginBy','')::timestamptz,
               nullif(item->>'mustFinishBy','')::timestamptz),
      jsonb_build_object(
        'sourceKind','owner_obligation','sourceId',item->>'sourceId','title',item->>'title',
        'fixedAt',item->'fixedAt','mustBeginBy',item->'mustBeginBy',
        'mustFinishBy',item->'mustFinishBy','preferredWindow',item->'preferredWindow',
        'expectedMinutes',item->'expectedMinutes','protectionLevel',item->'protectionLevel',
        'orderingBasis',CASE WHEN item->>'fixedAt' IS NOT NULL THEN 'recorded_fixed_time'
          WHEN item->>'mustFinishBy' IS NOT NULL THEN 'recorded_start_or_deadline'
          ELSE 'recorded_obligation_window' END,
        'priorityRank',null
      )
    FROM jsonb_array_elements(coalesce(v_context->'inWindowOwnerObligations','[]'::jsonb)) item
    UNION ALL
    SELECT
      'canonical_work_responsibility',item->>'canonicalWorkItemId',item->>'canonicalWorkItemId',
      NULL::timestamptz,
      jsonb_build_object(
        'sourceKind','canonical_work_responsibility',
        'canonicalWorkItemId',item->>'canonicalWorkItemId',
        'responsibilityAllocationId',item->>'responsibilityAllocationId',
        'currentPlanId',item->>'currentPlanId','plannedServiceDate',item->'plannedServiceDate',
        'dayCorrespondence',item->>'dayCorrespondence',
        'durationState','unknown_unless_supplied_for_this_fit_request',
        'orderingBasis','recorded_work_responsibility_and_date_only_plan',
        'priorityRank',null
      )
    FROM jsonb_array_elements(coalesce(v_context->'activeCanonicalWorkResponsibilities','[]'::jsonb)) item
  )
  SELECT coalesce(jsonb_agg(entry ORDER BY known_time NULLS LAST,source_kind,source_id),'[]'::jsonb)
    INTO v_attention_sequence
  FROM entries;

  RETURN jsonb_build_object(
    'ok',true,
    'contractVersion','personal_day_arbitration_and_fit_self_api_v1',
    'personEntityId',v_person,'principalId',v_principal,
    'serviceDate',p_service_date,'timezone',v_context->>'timezone',
    'target',v_target,
    'commonAttentionSequence',v_attention_sequence,
    'commonAttentionSequenceBasis','chronological_order_of_recorded_time_constraints_then_date_only_responsibilities',
    'priorityRankingState','not_ranked_without_source_priority_evidence',
    'arbitrationInputs',jsonb_build_object(
      'fixedHouseholdEvents',v_context->'fixedHouseholdEvents',
      'activeHouseholdRhythms',v_context->'activeHouseholdRhythms',
      'inWindowOwnerObligations',v_context->'inWindowOwnerObligations',
      'activeCanonicalWorkResponsibilities',v_context->'activeCanonicalWorkResponsibilities',
      'otherPlacedOnDayCount',v_other_on_day,
      'otherUnplacedOrNeedsReplanCount',v_other_unplaced
    ),
    'durationMinutes',p_duration_minutes,
    'durationState',CASE WHEN p_duration_minutes IS NULL THEN 'unknown' ELSE 'provided_for_this_fit_request' END,
    'capacity',v_capacity,'contiguousWindowCandidates',v_windows,
    'fitState',v_state,
    'sourceCoverage',jsonb_build_object(
      'externalCalendarCoverageEstablished',false,
      'dateOnlyPlansAreTimeIntervals',false,
      'nominalCapacityAdjustmentMinutesAreNotContiguousTime',true,
      'otherDateOnlyWorkMayCompete',v_other_on_day>0 OR v_other_unplaced>0
    ),
    'truthBoundary',jsonb_build_object(
      'readOnly',true,'usesCanonicalWorkCorrespondence',true,
      'usesInstalledPrincipalCapacity',true,
      'knownWindowCandidateIsNotPlacementAuthority',true,
      'noReservationOrPlanMutation',true,
      'noClockAdmission',true,'noActualOrResultAssertion',true
    )
  );
END
$function$;

REVOKE ALL ON FUNCTION atlas.personal_day_arbitration_and_fit_self_api_v1(date,uuid,integer)
  FROM PUBLIC,anon,authenticated,service_role;

CREATE OR REPLACE FUNCTION public.personal_day_arbitration_and_fit_self_api_v1(
  p_service_date date,p_work_item_id uuid,p_duration_minutes integer DEFAULT NULL
) RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO ''
AS $function$
  SELECT atlas.personal_day_arbitration_and_fit_self_api_v1(p_service_date,p_work_item_id,p_duration_minutes);
$function$;

REVOKE ALL ON FUNCTION public.personal_day_arbitration_and_fit_self_api_v1(date,uuid,integer)
  FROM PUBLIC,anon,service_role;
GRANT EXECUTE ON FUNCTION public.personal_day_arbitration_and_fit_self_api_v1(date,uuid,integer)
  TO authenticated;
COMMIT;
