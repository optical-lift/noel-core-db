-- HELD composed Person capacity extraction and lifecycle installation candidate.
-- Source extraction SQL blob: 095f3849ad2f4134bc94279942e9440d533cc75a
-- Source lifecycle correction SQL blob: 7852bf8ec02c8d9f444a918977a3e608904c1589
-- Applies the unchanged extraction and lifecycle definitions in dependency order.
-- Source proof passed only on the governed disposable production-schema clone.
-- Production installation requires separate exact source admission and approval.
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

-- HELD ONLY: narrow runtime-driven Person capacity guard correction.
-- Requires a separate exact protected clone admission and must never be released as-is.
-- Internal guard for database-side tests and functions: a JWT user claim alone
-- does not prove the GoTrue session is still active.
create or replace function atlas.require_current_auth_session_v1(p_user_id uuid)
returns void
language plpgsql
stable
security definer
set search_path=pg_catalog,auth
as $function$
declare
  v_session_id uuid;
begin
  if p_user_id is null then
    raise exception 'Current signed-in session required.' using errcode='42501';
  end if;
  begin
    v_session_id:=nullif(auth.jwt()->>'session_id','')::uuid;
  exception when others then
    raise exception 'Current signed-in session required.' using errcode='42501';
  end;
  if v_session_id is null or not exists(
    select 1 from auth.sessions s where s.id=v_session_id and s.user_id=p_user_id
  ) then
    raise exception 'Current signed-in session required.' using errcode='42501';
  end if;
end
$function$;
revoke all on function atlas.require_current_auth_session_v1(uuid) from public,anon,authenticated,service_role;

create or replace function atlas.record_personal_capacity_block_self_api_v1(p_input jsonb)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog','atlas','auth','personal'
as $function$
declare
  v_user_id uuid:=auth.uid();
  v_person_id uuid;
  v_personal_atlas_id uuid;
  v_compat_principal_id uuid;
  v_source_key text;
  v_title text;
  v_block_kind text;
  v_starts_at timestamptz;
  v_ends_at timestamptz;
  v_context text;
  v_source_evidence_id uuid;
  v_metadata jsonb;
  v_expected_metadata jsonb;
  v_row atlas.principal_capacity_blocks%rowtype;
  v_existing atlas.principal_capacity_blocks%rowtype;
  v_timezone text;
  v_created boolean:=false;
begin
  if v_user_id is null then raise exception 'Sign in required.' using errcode='42501'; end if;
  perform atlas.require_current_auth_session_v1(v_user_id);
  v_person_id:=atlas.current_person_id_v1();
  if v_person_id is null then raise exception 'Canonical Reality Person required.' using errcode='42501'; end if;

  select pa.id into v_personal_atlas_id
  from personal.atlases pa
  where pa.person_entity_id=v_person_id and pa.atlas_state='active' and pa.native;
  if v_personal_atlas_id is null then raise exception 'Active Personal Atlas required.' using errcode='42501'; end if;

  v_compat_principal_id:=atlas.personal_atlas_compatibility_principal_id_v1(v_person_id);
  if v_compat_principal_id is null then raise exception 'Personal capacity compatibility carrier unavailable.' using errcode='42501'; end if;

  if p_input is null or jsonb_typeof(p_input)<>'object' then
    raise exception 'Personal capacity input must be an object.' using errcode='22023';
  end if;

  v_source_key:=nullif(btrim(p_input->>'sourceKey'),'');
  v_title:=nullif(btrim(p_input->>'title'),'');
  v_block_kind:=nullif(btrim(p_input->>'blockKind'),'');
  v_context:=nullif(btrim(p_input->>'context'),'');
  v_source_evidence_id:=nullif(btrim(p_input->>'sourceEvidenceId'),'')::uuid;
  v_metadata:=coalesce(case when jsonb_typeof(p_input->'metadata')='object' then p_input->'metadata' end,'{}'::jsonb)-'sourceEvidenceId';

  begin
    v_starts_at:=nullif(btrim(p_input->>'startsAt'),'')::timestamptz;
    v_ends_at:=nullif(btrim(p_input->>'endsAt'),'')::timestamptz;
  exception when others then
    raise exception 'startsAt and endsAt must be valid timestamps.' using errcode='22023';
  end;

  if v_source_key is null or v_title is null or v_block_kind is null or v_starts_at is null or v_ends_at is null then
    raise exception 'sourceKey, title, blockKind, startsAt, and endsAt are required.' using errcode='22023';
  end if;
  if not isfinite(v_starts_at) or not isfinite(v_ends_at) then
    raise exception 'startsAt and endsAt must be finite timestamps.' using errcode='22023';
  end if;
  if v_ends_at<=v_starts_at then raise exception 'endsAt must be later than startsAt.' using errcode='22023'; end if;
  if v_block_kind not in ('human_fixed','household','family','travel','appointment','recovery','other') then
    raise exception 'Unsupported personal capacity block kind.' using errcode='22023';
  end if;

  if v_source_evidence_id is not null and not exists(
    select 1 from atlas.evidence_records e
    where e.id=v_source_evidence_id and e.scope_kind='person' and e.scope_id=v_person_id
  ) then
    raise exception 'sourceEvidenceId must identify evidence owned by the Reality Person.' using errcode='42501';
  end if;

  v_timezone:=atlas.principal_authoritative_timezone_v1(v_compat_principal_id);

  v_expected_metadata:=v_metadata
    ||case when v_source_evidence_id is null then '{}'::jsonb else jsonb_build_object('sourceEvidenceId',v_source_evidence_id) end
    ||case when v_context is null then '{}'::jsonb else jsonb_build_object('userContext',v_context) end
    ||jsonb_build_object(
      'authoringContract','personal_capacity_block_self_writer_v1',
      'authoritativeTimezone',v_timezone,
      'personEntityId',v_person_id,
      'personalAtlasId',v_personal_atlas_id,
      'legacyPrincipalStorageOnly',true,
      'truthBoundary',jsonb_build_object(
        'intervalExplicitlyConfirmed',true,'completeUnavailabilityExplicitlyConfirmed',true,
        'diagnosisNotInferred',true,'causeNotInferred',true,'contextIsNotConsequence',true,
        'priorityScoreNotCreated',true,'taskNotCreated',true,'clockPlacementNotCreatedByWriter',true,
        'unavailableMinutesAreNotDiscretionaryCapacity',true,'protectedStrategyIsNotCapacityBlock',true
      )
    );

  select * into v_existing
  from atlas.principal_capacity_blocks b
  where b.principal_id=v_compat_principal_id
    and b.source_type='principal_self_capacity_v1'
    and b.source_id=v_source_key;

  if v_existing.id is not null then
    if v_existing.title is distinct from v_title
       or v_existing.block_kind is distinct from v_block_kind
       or v_existing.starts_at is distinct from v_starts_at
       or v_existing.ends_at is distinct from v_ends_at
       or v_existing.blocks_capacity is distinct from true
       or v_existing.floor_class is distinct from 1
       or v_existing.protection_level is distinct from 'critical'
       or v_existing.interruptibility is distinct from 'should_not_interrupt'
       or v_existing.metadata is distinct from v_expected_metadata then
      raise exception 'sourceKey retry does not match existing personal capacity block.' using errcode='23505';
    end if;
    v_row:=v_existing;
  else
    insert into atlas.principal_capacity_blocks(
      principal_id,title,block_kind,starts_at,ends_at,blocks_capacity,
      floor_class,protection_level,interruptibility,reason_for_floor,
      source_type,source_id,consequence,metadata
    ) values (
      v_compat_principal_id,v_title,v_block_kind,v_starts_at,v_ends_at,true,
      1,'critical','should_not_interrupt',
      'User-confirmed fixed interval in which personal capacity is unavailable.',
      'principal_self_capacity_v1',v_source_key,null,v_expected_metadata
    )
    returning * into v_row;
    v_created:=true;

    insert into atlas.principal_capacity_block_events(
      capacity_block_id,principal_id,actor_user_id,event_kind,
      from_blocks_capacity,to_blocks_capacity,reason,metadata
    ) values (
      v_row.id,v_compat_principal_id,v_user_id,'recorded',null,true,null,
      jsonb_build_object(
        'sourceKey',v_source_key,
        'authoringContract','personal_capacity_block_self_writer_v1',
        'personEntityId',v_person_id
      )
    );
  end if;

  return jsonb_build_object(
    'ok',true,'created',v_created,
    'contractVersion','personal_capacity_block_self_writer_v1',
    'personEntityId',v_person_id,'personalAtlasId',v_personal_atlas_id,
    'capacityBlock',jsonb_build_object(
      'id',v_row.id,'title',v_row.title,'blockKind',v_row.block_kind,
      'startsAt',v_row.starts_at,'endsAt',v_row.ends_at,'blocksCapacity',v_row.blocks_capacity,
      'context',nullif(v_row.metadata->>'userContext',''),'sourceKey',v_row.source_id,
      'sourceEvidenceId',nullif(v_row.metadata->>'sourceEvidenceId','')
    ),
    'capacityStateOnStartDate',atlas.principal_capacity_day_state_v1(
      v_compat_principal_id,(v_starts_at at time zone v_timezone)::date
    ),
    'truthBoundary',jsonb_build_object(
      'writerOwnsOnlyExplicitCompleteTemporaryUnavailability',true,
      'doesNotCreateTask',true,'doesNotCreateOwnerObligation',true,
      'writerDoesNotPlaceClockWork',true,'doesNotInferCause',true,
      'legacyPrincipalStorageOnly',true
    )
  );
end
$function$;

revoke all on function atlas.record_personal_capacity_block_self_api_v1(jsonb) from public,anon;
grant execute on function atlas.record_personal_capacity_block_self_api_v1(jsonb) to authenticated;

create or replace function atlas.transition_personal_capacity_block_self_api_v1(
  p_capacity_block_id uuid,
  p_transition text,
  p_reason text default null
)
returns jsonb
language plpgsql
security definer
set search_path to 'pg_catalog','atlas','auth','personal'
as $function$
declare
  v_user_id uuid:=auth.uid();
  v_person_id uuid;
  v_personal_atlas_id uuid;
  v_compat_principal_id uuid;
  v_row atlas.principal_capacity_blocks%rowtype;
  v_transition text:=lower(nullif(btrim(p_transition),''));
  v_reason text:=nullif(btrim(coalesce(p_reason,'')),'');
  v_target boolean;
  v_event text;
begin
  if v_user_id is null then raise exception 'Sign in required.' using errcode='42501'; end if;
  perform atlas.require_current_auth_session_v1(v_user_id);
  v_person_id:=atlas.current_person_id_v1();
  if v_person_id is null then raise exception 'Canonical Reality Person required.' using errcode='42501'; end if;

  select pa.id into v_personal_atlas_id
  from personal.atlases pa
  where pa.person_entity_id=v_person_id and pa.atlas_state='active' and pa.native;
  if v_personal_atlas_id is null then raise exception 'Active Personal Atlas required.' using errcode='42501'; end if;

  v_compat_principal_id:=atlas.personal_atlas_compatibility_principal_id_v1(v_person_id);
  if v_compat_principal_id is null then raise exception 'Personal capacity compatibility carrier unavailable.' using errcode='42501'; end if;

  if p_capacity_block_id is null or v_transition is null then
    raise exception 'capacityBlockId and transition are required.' using errcode='22023';
  end if;
  if v_transition not in ('cancel','reopen') then
    raise exception 'transition must be cancel or reopen.' using errcode='22023';
  end if;

  select * into v_row
  from atlas.principal_capacity_blocks b
  where b.id=p_capacity_block_id
    and b.principal_id=v_compat_principal_id
    and b.source_type='principal_self_capacity_v1'
  for update;

  if v_row.id is null then raise exception 'Personal capacity block not found.' using errcode='P0002'; end if;

  v_target:=v_transition='reopen';
  v_event:=case when v_target then 'reopened' else 'cancelled' end;

  if v_row.blocks_capacity is distinct from v_target then
    insert into atlas.principal_capacity_block_events(
      capacity_block_id,principal_id,actor_user_id,event_kind,
      from_blocks_capacity,to_blocks_capacity,reason,metadata
    ) values (
      v_row.id,v_compat_principal_id,v_user_id,v_event,
      v_row.blocks_capacity,v_target,v_reason,
      jsonb_build_object(
        'transitionContract','personal_capacity_block_self_transition_v1',
        'personEntityId',v_person_id
      )
    );
    update atlas.principal_capacity_blocks
    set blocks_capacity=v_target,updated_at=now()
    where id=v_row.id returning * into v_row;
  end if;

  return jsonb_build_object(
    'ok',true,'contractVersion','personal_capacity_block_self_transition_v1',
    'personEntityId',v_person_id,'personalAtlasId',v_personal_atlas_id,
    'capacityBlock',jsonb_build_object(
      'id',v_row.id,'title',v_row.title,'startsAt',v_row.starts_at,'endsAt',v_row.ends_at,
      'blocksCapacity',v_row.blocks_capacity,'sourceKey',v_row.source_id
    ),
    'transition',v_transition,
    'truthBoundary',jsonb_build_object(
      'cancelDoesNotDeleteHistory',true,'transitionHistoryLivesInEvents',true,
      'reopenRestoresOnlyCapacityBlockingState',true,'transitionDoesNotCreateTask',true,
      'legacyPrincipalStorageOnly',true
    )
  );
end
$function$;

revoke all on function atlas.transition_personal_capacity_block_self_api_v1(uuid,text,text) from public,anon;
grant execute on function atlas.transition_personal_capacity_block_self_api_v1(uuid,text,text) to authenticated;

create or replace function atlas.personal_capacity_blocks_self_api_v1(
  p_start_at timestamptz default null,
  p_end_at timestamptz default null,
  p_include_inactive boolean default false
)
returns jsonb
language plpgsql
stable
security definer
set search_path to 'pg_catalog','atlas','auth','personal'
as $function$
declare
  v_user_id uuid:=auth.uid();
  v_person_id uuid;
  v_personal_atlas_id uuid;
  v_compat_principal_id uuid;
  v_items jsonb;
begin
  if v_user_id is null then raise exception 'Sign in required.' using errcode='42501'; end if;
  perform atlas.require_current_auth_session_v1(v_user_id);
  v_person_id:=atlas.current_person_id_v1();
  if v_person_id is null then raise exception 'Canonical Reality Person required.' using errcode='42501'; end if;

  select pa.id into v_personal_atlas_id
  from personal.atlases pa
  where pa.person_entity_id=v_person_id and pa.atlas_state='active' and pa.native;
  if v_personal_atlas_id is null then raise exception 'Active Personal Atlas required.' using errcode='42501'; end if;

  v_compat_principal_id:=atlas.personal_atlas_compatibility_principal_id_v1(v_person_id);
  if v_compat_principal_id is null then raise exception 'Personal capacity compatibility carrier unavailable.' using errcode='42501'; end if;

  if p_start_at is not null and p_end_at is not null and p_end_at<=p_start_at then
    raise exception 'endAt must be later than startAt.' using errcode='22023';
  end if;

  select coalesce(jsonb_agg(jsonb_build_object(
    'id',b.id,'title',b.title,'blockKind',b.block_kind,'startsAt',b.starts_at,'endsAt',b.ends_at,
    'blocksCapacity',b.blocks_capacity,'context',nullif(b.metadata->>'userContext',''),
    'sourceKey',b.source_id,'sourceEvidenceId',case
      when b.metadata->>'sourceEvidenceId' ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then (
        select e.id from atlas.evidence_records e
        where e.id=(b.metadata->>'sourceEvidenceId')::uuid
          and e.scope_kind='person' and e.scope_id=v_person_id
      )
      else null
    end,
    'createdAt',b.created_at,'updatedAt',b.updated_at
  ) order by b.starts_at,b.created_at,b.id),'[]'::jsonb)
  into v_items
  from atlas.principal_capacity_blocks b
  where b.principal_id=v_compat_principal_id
    and b.source_type='principal_self_capacity_v1'
    and (p_include_inactive or b.blocks_capacity)
    and (p_start_at is null or b.ends_at>p_start_at)
    and (p_end_at is null or b.starts_at<p_end_at);

  return jsonb_build_object(
    'ok',true,
    'contractVersion','personal_capacity_blocks_self_v1',
    'personEntityId',v_person_id,
    'personalAtlasId',v_personal_atlas_id,
    'count',jsonb_array_length(v_items),
    'items',v_items,
    'truthBoundary',jsonb_build_object(
      'listIsCapacityTruthNotPriorityOrder',true,
      'contextIsNotConsequence',true,
      'inactiveRowsRemainHistoricalEvidence',true,
      'legacyPrincipalStorageOnly',true
    )
  );
end
$function$;

revoke all on function atlas.personal_capacity_blocks_self_api_v1(timestamptz,timestamptz,boolean) from public,anon;
grant execute on function atlas.personal_capacity_blocks_self_api_v1(timestamptz,timestamptz,boolean) to authenticated,service_role;

create or replace function atlas.principal_capacity_day_state_v1(p_principal_id uuid,p_day date)
returns jsonb
language plpgsql
stable
security definer
set search_path=pg_catalog,atlas,auth
as $function$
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
  v_extracted_result jsonb;
begin
  if p_day is null then raise exception 'A Principal capacity date is required.' using errcode='22023'; end if;
  select * into v_principal from atlas.principals where id=p_principal_id;
  if v_principal.id is null then raise exception 'Principal not found.' using errcode='P0002'; end if;
  if auth.uid() is not null then perform atlas.require_current_auth_session_v1(auth.uid()); end if;
  if auth.uid() is not null and v_principal.user_id<>auth.uid() then
    raise exception 'Principal capacity may only be read by that Principal.' using errcode='42501';
  end if;
  -- If the independently extracted calculation helper has already been
  -- admitted in this composed clone, keep using it. The standalone correction
  -- fixture has no helper and continues through the original calculation body.
  if to_regprocedure('atlas.principal_capacity_day_calculation_internal_v1(uuid,date)') is not null then
    execute 'select atlas.principal_capacity_day_calculation_internal_v1($1,$2)'
      into v_extracted_result using p_principal_id,p_day;
    return v_extracted_result;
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


COMMIT;
