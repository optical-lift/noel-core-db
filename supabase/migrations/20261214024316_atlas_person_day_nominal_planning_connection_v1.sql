-- HELD SOURCE ONLY. Exact installed Person/day reader extension.
-- Installed source: e8796142cd9856dd01b4a07346d789c044f23011. Existing private helper from 20261213153253.
-- No new public function, grant, persistence, placement or reservation.
BEGIN;
DO $guard$
DECLARE f pg_proc%rowtype;
BEGIN
  SELECT * INTO f FROM pg_proc WHERE oid=to_regprocedure('atlas.personal_day_arbitration_and_fit_self_api_v1(date,uuid,integer)');
  IF f.oid IS NULL OR f.prosrc IS DISTINCT FROM $oldbody$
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
$oldbody$
     OR NOT f.prosecdef OR f.proowner::regrole::text<>'postgres'
     OR has_function_privilege('anon',f.oid,'EXECUTE')
     OR has_function_privilege('authenticated',f.oid,'EXECUTE')
     OR has_function_privilege('service_role',f.oid,'EXECUTE')
     OR to_regprocedure('atlas.personal_cumulative_planning_evidence_internal_v1(date,uuid)') IS NULL
  THEN RAISE EXCEPTION 'Installed Person/day source or private boundary differs'; END IF;
END
$guard$;
CREATE OR REPLACE FUNCTION atlas.personal_day_arbitration_and_fit_self_api_v1(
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
  v_nominal jsonb;
  v_exclude uuid;
  v_contract_count bigint;
  v_expected integer;
  v_minimum integer;
  v_maximum integer;
  v_movement text;
  v_window_allowed boolean;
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

  -- Reuse the installed private evidence reader. Exclude only the exact
  -- target's active plan on the inspected day, never arbitrary caller input.
  IF v_target->>'currentPlanState'='active'
     AND v_target->>'plannedServiceDate'=p_service_date::text THEN
    v_exclude := (v_target->>'currentPlanId')::uuid;
  END IF;
  v_nominal := atlas.personal_cumulative_planning_evidence_internal_v1(p_service_date,v_exclude);
  IF v_nominal->>'personId' IS DISTINCT FROM v_person::text
     OR v_nominal->>'serviceDate' IS DISTINCT FROM p_service_date::text
     OR v_nominal->>'contractVersion' IS DISTINCT FROM 'personal_cumulative_planning_evidence_internal_v1'
     OR (v_nominal->>'placementAuthorized')::boolean IS DISTINCT FROM false
     OR (v_nominal->>'completeCoverage')::boolean IS DISTINCT FROM false THEN
    RAISE EXCEPTION 'Exact Person nominal planning evidence required.' USING ERRCODE='42501';
  END IF;

  -- An estimate is available only from one active, exact original Work
  -- time contract. Keep the caller's requested comparison duration distinct.
  SELECT count(*),min(c.expected_duration_minutes),min(c.minimum_duration_minutes),
         min(c.maximum_duration_minutes),min(c.movement_policy)
    INTO v_contract_count,v_expected,v_minimum,v_maximum,v_movement
  FROM atlas.work_time_contracts c
  WHERE c.work_item_id=p_work_item_id AND c.contract_state='active'
    AND c.organization_id IS NOT DISTINCT FROM (v_target->>'organizationId')::uuid
    AND c.household_id IS NOT DISTINCT FROM (v_target->>'householdId')::uuid;
  IF v_contract_count<>1 OR v_expected IS NULL OR v_expected NOT BETWEEN 1 AND 1440
     OR (v_minimum IS NOT NULL AND v_expected<v_minimum)
     OR (v_maximum IS NOT NULL AND v_expected>v_maximum)
     OR v_movement='unplaced' THEN
    v_expected := NULL;
  END IF;

  -- The existing Company Work window law remains authoritative. This is
  -- only its read result, never a grant or permission to establish a plan.
  IF v_target->>'organizationId' IS NOT NULL AND v_target->>'householdId' IS NULL THEN
    v_window_allowed := coalesce((atlas.company_work_execution_plan_window_check_v1(
      p_work_item_id,p_service_date)->>'allowed')::boolean,false);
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
    'planningEvidence',jsonb_build_object(
      'contractVersion','person_day_nominal_planning_evidence_v1',
      'nominalPlanLoad',v_nominal->'nominalPlanLoad',
      'excludedOwnPlan',v_nominal->'excludedOwnPlan',
      'recordedEstimateMinutes',v_expected,
      'estimateSource',CASE WHEN v_expected IS NULL THEN 'unknown' ELSE 'single_active_work_time_contract' END,
      'sourceWorkDayAllowed',v_window_allowed,
      'completeCoverage',false,'placementAuthorized',false,
      'expectedMinutesAreNotReservations',true,
      'fixedContractOverlapNotReconciled',true
    ),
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
DO $post$
BEGIN
 IF has_function_privilege('authenticated','atlas.personal_day_arbitration_and_fit_self_api_v1(date,uuid,integer)','EXECUTE')
    OR NOT has_function_privilege('authenticated','public.personal_day_arbitration_and_fit_self_api_v1(date,uuid,integer)','EXECUTE')
    OR has_function_privilege('anon','public.personal_day_arbitration_and_fit_self_api_v1(date,uuid,integer)','EXECUTE')
    OR has_function_privilege('service_role','public.personal_day_arbitration_and_fit_self_api_v1(date,uuid,integer)','EXECUTE')
    OR has_function_privilege('authenticated','atlas.personal_cumulative_planning_evidence_internal_v1(date,uuid)','EXECUTE')
 THEN RAISE EXCEPTION 'Existing read boundary changed'; END IF;
END
$post$;
COMMIT;
