-- Held universal correction: a canonical Ledger Subject need not have a
-- Local Intel entity. Preserve only explicitly established correspondence.
create or replace function ledger.materialize_recurrence_instance_service_v1(
  p_recurrence_instance_id uuid
) returns jsonb
language plpgsql security definer set search_path='' as $$
declare
  v_instance ledger.recurrence_instances%rowtype;
  v_series ledger.recurrence_series%rowtype;
  v_ledger ledger.ledgers%rowtype;
  v_subject uuid;
  v_local_intel_entity uuid;
  v_legacy_key text;
  v_subject_binding_count integer;
  v_legacy_binding_count integer;
  v_occurrence local_intel.occurrences%rowtype;
  v_stable_key text;
begin
  select * into v_instance
  from ledger.recurrence_instances i
  where i.id=p_recurrence_instance_id
  for update;
  if v_instance.id is null then
    raise exception 'Recurrence instance not found.' using errcode='P0002';
  end if;
  if v_instance.schedule_state in ('skipped','retired') then
    raise exception 'Skipped or retired recurrence instance cannot be materialized.' using errcode='23514';
  end if;

  select * into v_series
  from ledger.recurrence_series s
  where s.id=v_instance.recurrence_series_id;
  if v_series.id is null then
    raise exception 'Recurrence series not found.' using errcode='P0002';
  end if;

  select * into v_ledger
  from ledger.ledgers l
  where l.id=v_series.ledger_id
    and l.ledger_state='active'
    and l.retired_at is null
  for share;
  if v_ledger.id is null then
    raise exception 'Active canonical Ledger required for recurrence materialization.' using errcode='23514';
  end if;

  select e.id into v_subject
  from reality.entities e
  where e.id=v_ledger.subject_entity_id
    and e.identity_state='canonical'
  for share;
  if v_subject is null then
    raise exception 'Canonical Ledger Subject required for recurrence materialization.' using errcode='23514';
  end if;

  -- Resolve only the explicit Local Intel -> canonical Reality correspondence.
  -- UUID equality by itself never creates an association.
  select count(*), min(lb.legacy_key)
    into v_subject_binding_count, v_legacy_key
  from compatibility.legacy_bindings lb
  where lb.legacy_schema='local_intel'
    and lb.legacy_table='entities'
    and lb.disposition='maps_to'
    and lb.new_schema='reality'
    and lb.new_table='entities'
    and lb.new_id=v_subject;

  if v_subject_binding_count>1 then
    raise exception 'Ambiguous Local Intel correspondence for canonical Ledger Subject.'
      using errcode='23514';
  elsif v_subject_binding_count=1 then
    if v_legacy_key !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then
      raise exception 'Malformed Local Intel correspondence key for canonical Ledger Subject.'
        using errcode='23514';
    end if;

    v_local_intel_entity:=v_legacy_key::uuid;
    if not exists (
      select 1 from local_intel.entities e where e.id=v_local_intel_entity
    ) then
      raise exception 'Dangling Local Intel correspondence for canonical Ledger Subject.'
        using errcode='23514';
    end if;

    -- Check the inverse direction too: one historical Local Intel identity
    -- cannot point to competing canonical Subjects or dispositions.
    select count(*) into v_legacy_binding_count
    from compatibility.legacy_bindings lb
    where lb.legacy_schema='local_intel'
      and lb.legacy_table='entities'
      and case
        when lb.legacy_key ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
          then lb.legacy_key::uuid
        else null::uuid
      end=v_local_intel_entity;

    if v_legacy_binding_count<>1 then
      raise exception 'Contradictory Local Intel correspondence for canonical Ledger Subject.'
        using errcode='23514';
    end if;
  else
    v_local_intel_entity:=null;
  end if;

  if v_instance.occurrence_id is not null then
    select * into v_occurrence
    from local_intel.occurrences o
    where o.id=v_instance.occurrence_id;
    if v_occurrence.id is null then
      raise exception 'Materialized recurrence occurrence not found.' using errcode='P0002';
    end if;
  else
    v_stable_key:='ledger-recurrence:'||v_series.id::text||':'||v_instance.source_local_date::text;
    insert into local_intel.occurrences(
      stable_key,entity_id,title,occurrence_type,start_at,end_at,status,metadata,last_verified_at
    ) values(
      v_stable_key,v_local_intel_entity,v_series.title,v_series.occurrence_type,
      v_instance.expected_start_at,v_instance.expected_end_at,'scheduled',
      v_series.template_payload||jsonb_build_object(
        'recurrenceSeriesId',v_series.id,'recurrenceInstanceId',v_instance.id,
        'sourceLocalDate',v_instance.source_local_date,'localDate',v_instance.local_date,
        'scheduleState',v_instance.schedule_state,'timezoneName',v_series.timezone_name,
        'externalUid',v_series.external_uid,'sequence',v_series.sequence
      ),now()
    )
    on conflict(stable_key) do update
    set title=excluded.title,occurrence_type=excluded.occurrence_type,start_at=excluded.start_at,
        end_at=excluded.end_at,status=excluded.status,
        metadata=local_intel.occurrences.metadata||excluded.metadata,
        last_verified_at=now(),updated_at=now()
    returning * into v_occurrence;

    update ledger.recurrence_instances
    set occurrence_id=v_occurrence.id,realization_state='materialized',updated_at=now()
    where id=v_instance.id;

    perform ledger.bind_occurrence_to_calendar_service_v1(
      v_series.ledger_id,v_occurrence.id,array['recurrence_instance']::text[],
      jsonb_build_object('recurrenceSeriesId',v_series.id,'recurrenceInstanceId',v_instance.id),
      jsonb_build_object('source','ledger_recurrence_materialization_v1')
    );
  end if;

  return jsonb_build_object(
    'contractVersion','ledger_recurrence_materialization_v1','seriesId',v_series.id,
    'instanceId',v_instance.id,'occurrenceId',v_occurrence.id,
    'startAt',v_occurrence.start_at,'endAt',v_occurrence.end_at
  );
end;
$$;
