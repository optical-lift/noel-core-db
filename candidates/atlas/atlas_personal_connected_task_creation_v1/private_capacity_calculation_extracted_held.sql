-- HELD, disposable clone only. No runtime release or new access.
-- Source fence must pass independently on both fresh variants.
BEGIN;
DO $capacity_preimage$
DECLARE f pg_proc%rowtype; t pg_proc%rowtype;
BEGIN
  SELECT * INTO f FROM pg_proc WHERE oid=to_regprocedure('atlas.principal_capacity_day_state_v1(uuid,date)');
  SELECT * INTO t FROM pg_proc WHERE oid=to_regprocedure('atlas.principal_authoritative_timezone_v1(uuid)');
  IF f.oid IS NULL OR t.oid IS NULL
    OR md5(pg_get_functiondef(f.oid)) IS DISTINCT FROM 'b9639e6ba140e50d8ca16d0b0197bc38'
    OR md5(pg_get_functiondef(t.oid)) IS DISTINCT FROM 'f2318fce3a8ec89ebaa5751e18231a84'
    OR f.proowner::regrole::text IS DISTINCT FROM 'postgres'
    OR t.proowner::regrole::text IS DISTINCT FROM 'postgres'
    OR f.proacl IS NULL OR t.proacl IS NULL
    OR NOT (f.proacl @> ARRAY['postgres=X/postgres','authenticated=X/postgres','service_role=X/postgres']::aclitem[]
         AND f.proacl <@ ARRAY['postgres=X/postgres','authenticated=X/postgres','service_role=X/postgres']::aclitem[])
    OR NOT (t.proacl @> ARRAY['postgres=X/postgres']::aclitem[] AND t.proacl <@ ARRAY['postgres=X/postgres']::aclitem[])
    OR has_function_privilege('anon',f.oid,'EXECUTE')
    OR NOT has_function_privilege('authenticated',f.oid,'EXECUTE')
    OR NOT has_function_privilege('service_role',f.oid,'EXECUTE')
    OR has_function_privilege('anon',t.oid,'EXECUTE')
    OR has_function_privilege('authenticated',t.oid,'EXECUTE')
    OR has_function_privilege('service_role',t.oid,'EXECUTE')
    OR to_regprocedure('atlas.principal_capacity_day_calculation_internal_v1(uuid,date)') IS NOT NULL
    OR to_regprocedure('public.principal_capacity_day_calculation_internal_v1(uuid,date)') IS NOT NULL
  THEN RAISE EXCEPTION 'Exact installed capacity or timezone source/ACL preimage differs'; END IF;
END;
$capacity_preimage$;

CREATE FUNCTION atlas.principal_capacity_day_calculation_internal_v1(p_principal_id uuid, p_day date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY INVOKER
 SET search_path TO 'pg_catalog', 'atlas', 'auth'
AS $function$
declare
  v_principal atlas.principals%rowtype;
  v_policy atlas.principal_capacity_policies%rowtype;
  v_timezone text;
  v_start timestamptz;
  v_end timestamptz;
  v_elapsed integer:=0;
  v_blocked integer:=0;
  v_available integer:=0;
  v_adjusted_loss integer:=0;
  v_adjusted_available integer:=0;
  v_discretionary integer:=0;
  v_maximum integer:=0;
begin
  if p_day is null then raise exception 'A Principal capacity date is required.' using errcode='22023'; end if;
  select * into v_principal from atlas.principals where id=p_principal_id;
  if v_principal.id is null then raise exception 'Principal not found.' using errcode='P0002'; end if;
  if auth.uid() is not null and v_principal.user_id<>auth.uid() then
    raise exception 'Principal capacity may only be read by that Principal.' using errcode='42501';
  end if;
  v_timezone:=atlas.principal_authoritative_timezone_v1(p_principal_id);

  select * into v_policy
  from atlas.principal_capacity_policies p
  where p.principal_id=p_principal_id and p.active
    and p.effective_from<=p_day
    and (p.effective_through is null or p.effective_through>=p_day)
    and extract(dow from p_day)::smallint=any(p.weekdays)
  order by p.effective_from desc,p.created_at desc
  limit 1;

  if v_policy.id is null then
    return jsonb_build_object(
      'contractVersion','principal_capacity_day_state_v2',
      'principalId',p_principal_id,'serviceDate',p_day,
      'state','anchor_required','capacityKnown',false,
      'timezone',v_timezone,
      'reason','No effective Principal Capacity policy defines this day.'
    );
  end if;

  if v_policy.local_start is null and v_policy.local_end is null then
    -- Source-affirmed zero has no positive time interval to fabricate.
    -- It is KNOWN, not a missing capacity anchor, and never free time.
    return jsonb_build_object(
      'contractVersion','principal_capacity_day_state_v2',
      'principalId',p_principal_id,'serviceDate',p_day,
      'state','resolved','capacityKnown',true,'timezone',v_timezone,
      'policyId',v_policy.id,'availabilityState','confirmed_unavailable',
      'startsAt',null,'endsAt',null,
      'elapsedMinutes',0,'blockedMinutes',0,
      'availableElapsedMinutesBeforeAdjustments',0,
      'reducedCapacityEquivalentMinutes',0,
      'availableElapsedMinutes',0,
      'discretionaryCapacityMinutes',0,'maximumPlannedMinutes',0,
      'truthBoundary',jsonb_build_object(
        'ownerConfirmedNoAvailability',true,
        'noFabricatedTimeInterval',true,
        'confirmedZeroCapacityLivesInPolicy',true,
        'noCapacityBlockWasSynthesized',true,
        'partialAvailabilityLivesInCapacityAdjustments',true,
        'adjustmentsDoNotCreateClockCandidates',true
      )
    );
  end if;

  v_start:=(p_day::timestamp+v_policy.local_start) at time zone v_timezone;
  v_end:=(p_day::timestamp+v_policy.local_end) at time zone v_timezone;
  v_elapsed:=greatest(0,round(extract(epoch from (v_end-v_start))/60.0)::integer);

  with spans as (
    select tstzrange(greatest(b.starts_at,v_start),least(b.ends_at,v_end),'[)') as span
    from atlas.principal_capacity_blocks_v1 b
    where b.principal_id=p_principal_id
      and b.ends_at>v_start and b.starts_at<v_end
  ), merged as (
    select range_agg(span) as spans from spans where not isempty(span)
  )
  select coalesce(sum(round(extract(epoch from (upper(r)-lower(r)))/60.0)::integer),0)
  into v_blocked
  from merged m
  cross join lateral unnest(m.spans) r;

  v_available:=greatest(v_elapsed-v_blocked,0);

  -- For each instant, only the strictest active availability fraction applies.
  -- This prevents overlapping causes from being multiplicatively double-counted.
  with bounds as (
    select v_start as t union select v_end
    union
    select greatest(a.starts_at,v_start)
    from atlas.principal_capacity_adjustments a
    where a.principal_id=p_principal_id and a.active and a.ends_at>v_start and a.starts_at<v_end
    union
    select least(a.ends_at,v_end)
    from atlas.principal_capacity_adjustments a
    where a.principal_id=p_principal_id and a.active and a.ends_at>v_start and a.starts_at<v_end
    union
    select greatest(b.starts_at,v_start)
    from atlas.principal_capacity_blocks_v1 b
    where b.principal_id=p_principal_id and b.ends_at>v_start and b.starts_at<v_end
    union
    select least(b.ends_at,v_end)
    from atlas.principal_capacity_blocks_v1 b
    where b.principal_id=p_principal_id and b.ends_at>v_start and b.starts_at<v_end
  ), segments as (
    select t as s,lead(t) over(order by t) as e from bounds
  ), rated as (
    select s,e,
      case when exists(
        select 1 from atlas.principal_capacity_blocks_v1 b
        where b.principal_id=p_principal_id and b.starts_at<e and b.ends_at>s
      ) then 0::numeric
      else coalesce((
        select min(a.availability_fraction)
        from atlas.principal_capacity_adjustments a
        where a.principal_id=p_principal_id and a.active and a.starts_at<e and a.ends_at>s
      ),1::numeric) end as fraction
    from segments where e is not null and e>s
  )
  select greatest(0,round(sum(extract(epoch from (e-s))/60.0*fraction))::integer)
  into v_adjusted_available
  from rated;

  v_adjusted_available:=coalesce(v_adjusted_available,v_available);
  v_adjusted_loss:=greatest(v_available-v_adjusted_available,0);
  v_discretionary:=least(v_policy.default_discretionary_minutes,v_adjusted_available);
  v_maximum:=least(v_policy.maximum_planned_minutes,v_adjusted_available);

  return jsonb_build_object(
    'contractVersion','principal_capacity_day_state_v2',
    'principalId',p_principal_id,'serviceDate',p_day,
    'state','resolved','capacityKnown',true,'timezone',v_timezone,
    'policyId',v_policy.id,'startsAt',v_start,'endsAt',v_end,
    'elapsedMinutes',v_elapsed,'blockedMinutes',v_blocked,
    'availableElapsedMinutesBeforeAdjustments',v_available,
    'reducedCapacityEquivalentMinutes',v_adjusted_loss,
    'availableElapsedMinutes',v_adjusted_available,
    'discretionaryCapacityMinutes',v_discretionary,
    'maximumPlannedMinutes',v_maximum,
    'truthBoundary',jsonb_build_object(
      'zeroAvailabilityLivesInCapacityBlocks',true,
      'partialAvailabilityLivesInCapacityAdjustments',true,
      'overlappingAdjustmentsUseStrictestFractionNotMultiplication',true,
      'adjustmentsDoNotCreateClockCandidates',true
    )
  );
end;
$function$;

REVOKE ALL ON FUNCTION atlas.principal_capacity_day_calculation_internal_v1(uuid,date) FROM PUBLIC,anon,authenticated,service_role;
-- Keep existing entrypoint OID, exact signature, owner, ACL, volatility and
-- definer context. The extracted body retains its original auth.uid guard
-- and calls the unchanged private authoritative timezone function.
CREATE OR REPLACE FUNCTION atlas.principal_capacity_day_state_v1(p_principal_id uuid, p_day date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'atlas', 'auth'
AS $function$
BEGIN
  RETURN atlas.principal_capacity_day_calculation_internal_v1(p_principal_id,p_day);
END;
$function$;
DO $capacity_postcondition$
DECLARE f pg_proc%rowtype; t pg_proc%rowtype; c pg_proc%rowtype;
BEGIN
  SELECT * INTO f FROM pg_proc WHERE oid=to_regprocedure('atlas.principal_capacity_day_state_v1(uuid,date)');
  SELECT * INTO t FROM pg_proc WHERE oid=to_regprocedure('atlas.principal_authoritative_timezone_v1(uuid)');
  SELECT * INTO c FROM pg_proc WHERE oid=to_regprocedure('atlas.principal_capacity_day_calculation_internal_v1(uuid,date)');
  IF f.oid IS NULL OR t.oid IS NULL OR c.oid IS NULL
    OR md5(c.prosrc) IS DISTINCT FROM 'acecacd4b25e075f74999e331595246a'
    OR md5(pg_get_functiondef(t.oid)) IS DISTINCT FROM 'f2318fce3a8ec89ebaa5751e18231a84'
    OR f.proowner::regrole::text IS DISTINCT FROM 'postgres'
    OR c.proowner::regrole::text IS DISTINCT FROM 'postgres'
    OR NOT f.prosecdef OR c.prosecdef
    OR f.provolatile IS DISTINCT FROM 's' OR c.provolatile IS DISTINCT FROM 's'
    OR f.proconfig IS DISTINCT FROM ARRAY['search_path=pg_catalog, atlas, auth']
    OR c.proconfig IS DISTINCT FROM f.proconfig
    OR f.proacl IS NULL OR c.proacl IS NULL
    OR NOT (f.proacl @> ARRAY['postgres=X/postgres','authenticated=X/postgres','service_role=X/postgres']::aclitem[]
         AND f.proacl <@ ARRAY['postgres=X/postgres','authenticated=X/postgres','service_role=X/postgres']::aclitem[])
    OR NOT (c.proacl @> ARRAY['postgres=X/postgres']::aclitem[] AND c.proacl <@ ARRAY['postgres=X/postgres']::aclitem[])
    OR has_function_privilege('anon',f.oid,'EXECUTE')
    OR NOT has_function_privilege('authenticated',f.oid,'EXECUTE')
    OR NOT has_function_privilege('service_role',f.oid,'EXECUTE')
    OR has_function_privilege('anon',c.oid,'EXECUTE')
    OR has_function_privilege('authenticated',c.oid,'EXECUTE')
    OR has_function_privilege('service_role',c.oid,'EXECUTE')
    OR to_regprocedure('public.principal_capacity_day_calculation_internal_v1(uuid,date)') IS NOT NULL
  THEN RAISE EXCEPTION 'Capacity extraction altered source or authority contract'; END IF;
END;
$capacity_postcondition$;
COMMIT;
