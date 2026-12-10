-- Disposable-clone-only baseline reproduction; run before candidate.sql.
-- All fictional records roll back. The only emitted result is a fixed PASS.
begin;

-- Confirm the historical invalid constructor still fails through the native
-- activation guard. The nested exception block rolls back its fictional rows.
do $$
declare
  v_subject uuid:=gen_random_uuid();
  v_onboarding uuid:=gen_random_uuid();
  v_ledger uuid:=gen_random_uuid();
  v_state text;
  v_caught boolean:=false;
begin
  raise notice 'phase=invalid_onboarding_preparation scenario=original_requested_case';
  insert into reality.entities(id,stable_key,entity_kind,display_name,identity_state,metadata)
  values(v_subject,'validation-recurrence-invalid-subject-'||v_subject,'organization',
    'Fictional invalid recurrence fixture','canonical','{"validationFixture":true}'::jsonb);
  insert into ledger.onboarding_cases(
    id,subject_entity_id,desired_ledger_name,onboarding_basis
  ) values(
    v_onboarding,v_subject,'Fictional invalid recurrence fixture','{"validationFixture":true}'::jsonb
  );
  begin
    raise notice 'phase=invalid_ledger_activation scenario=original_requested_case';
    insert into ledger.ledgers(id,subject_entity_id,onboarding_case_id,stable_key,name,ledger_state)
    values(v_ledger,v_subject,v_onboarding,'validation-recurrence-invalid-ledger-'||v_ledger,
      'Fictional invalid recurrence fixture','active');
  exception when others then
    get stacked diagnostics v_state=returned_sqlstate;
    if v_state<>'23514' then
      raise exception 'Original invalid Ledger onboarding constructor failed phase=invalid_ledger_activation SQLSTATE=% expected=23514',
        case when v_state in ('23503','23514','23505','23502','42601','42703','42P01','42883','22023','40001','40P01') then v_state else 'other' end;
    end if;
    v_caught:=true;
  end;
  if not v_caught then
    raise exception 'Original invalid Ledger onboarding constructor unexpectedly activated.';
  end if;
  raise notice 'PASS original invalid onboarding rejected SQLSTATE=23514 phase=ledger_activation scenario=original_requested_case';
end
$$;

create function pg_temp.recurrence_fixture_v1(p_label text)
returns table(subject_id uuid,ledger_id uuid,series_id uuid,instance_id uuid)
language plpgsql
as $$
declare
  v_case uuid:=gen_random_uuid();
  v_onboarding uuid:=gen_random_uuid();
  v_practitioner uuid:=gen_random_uuid();
begin
  subject_id:=gen_random_uuid();
  ledger_id:=gen_random_uuid();
  series_id:=gen_random_uuid();
  instance_id:=gen_random_uuid();
  raise notice 'phase=fictional_subject_preparation';
  insert into reality.entities(id,stable_key,entity_kind,display_name,identity_state,metadata)
  values(subject_id,'validation-recurrence-subject-'||v_case,'organization',
    'Fictional recurrence fixture','canonical','{"validationFixture":true}'::jsonb);
  raise notice 'phase=fictional_practitioner_preparation';
  insert into reality.entities(id,stable_key,entity_kind,display_name,identity_state,metadata)
  values(v_practitioner,'validation-recurrence-practitioner-'||v_case,'person',
    'Fictional recurrence practitioner','canonical','{"validationFixture":true}'::jsonb);
  raise notice 'phase=onboarding_preparation';
  insert into ledger.onboarding_cases(
    id,subject_entity_id,practitioner_person_entity_id,desired_ledger_name,
    onboarding_state,case_kind,onboarding_basis
  ) values(
    v_onboarding,subject_id,v_practitioner,'Fictional recurrence fixture',
    'ready_to_activate','practitioner_onboarding','{"validationFixture":true}'::jsonb
  );
  raise notice 'phase=ledger_activation';
  insert into ledger.ledgers(id,subject_entity_id,onboarding_case_id,stable_key,name,ledger_state)
  values(ledger_id,subject_id,v_onboarding,
    'validation-recurrence-ledger-'||v_case,'Fictional recurrence fixture','active');
  raise notice 'phase=canonical_context_verification';
  if not exists(
    select 1 from ledger.ledgers l
    join ledger.onboarding_cases oc on oc.id=l.onboarding_case_id
    join reality.entities subject on subject.id=l.subject_entity_id
    join reality.entities practitioner on practitioner.id=oc.practitioner_person_entity_id
    join reality.entities context on context.id=l.canonical_context_entity_id
    where l.id=ledger_id
      and l.ledger_state='active'
      and l.subject_entity_id=subject_id
      and subject.stable_key='validation-recurrence-subject-'||v_case
      and subject.entity_kind='organization'
      and subject.identity_state='canonical'
      and oc.id=v_onboarding
      and oc.subject_entity_id=subject_id
      and oc.practitioner_person_entity_id=v_practitioner
      and practitioner.entity_kind='person'
      and practitioner.identity_state='canonical'
      and oc.onboarding_state='completed'
      and oc.ready_at is not null
      and oc.completed_at is not null
      and l.canonical_context_entity_id is not null
      and context.id<>subject_id
      and context.entity_kind='ledger_context'
      and context.identity_state='canonical'
      and context.stable_key='ledger_context:'||ledger_id::text
  ) then
    raise exception 'Native fictional Ledger activation or generated context assertions failed.';
  end if;
  raise notice 'phase=recurrence_series_creation';
  insert into ledger.recurrence_series(
    id,ledger_id,stable_key,title,occurrence_type,frequency,interval_count,timezone_name,
    effective_start_date,weekdays,month_ordinals,all_day,local_start_time,local_end_time,series_state
  ) values(
    series_id,ledger_id,'validation-recurrence-series-'||v_case,'Fictional recurrence fixture',
    'teaching_session','daily',1,'UTC',date '2027-01-11','{}'::smallint[],'{}'::smallint[],false,
    time '19:00',time '20:30','active'
  );
  raise notice 'phase=recurrence_instance_creation';
  insert into ledger.recurrence_instances(
    id,recurrence_series_id,source_local_date,local_date,expected_start_at,expected_end_at,schedule_state
  ) values(
    instance_id,series_id,date '2027-01-11',date '2027-01-11',
    timestamptz '2027-01-11 19:00:00+00',timestamptz '2027-01-11 20:30:00+00','expected'
  );
  return next;
end
$$;

do $$
declare
  v_fixture record;
  v_state text;
  v_constraint text;
  v_schema text;
  v_table text;
  v_caught boolean:=false;
  v_relation text;
begin
  select * into v_fixture from pg_temp.recurrence_fixture_v1('baseline-no-local-intel');
  begin
    raise notice 'phase=baseline_materialization scenario=baseline_no_local_intel';
    perform ledger.materialize_recurrence_instance_service_v1(v_fixture.instance_id);
  exception when others then
    get stacked diagnostics
      v_state=returned_sqlstate,
      v_constraint=constraint_name,
      v_schema=schema_name,
      v_table=table_name;
    if v_state<>'23503'
       or v_constraint<>'occurrences_entity_id_fkey'
       or v_schema<>'local_intel'
       or v_table<>'occurrences' then
      v_relation:=case
        when v_schema='local_intel' and v_table in ('occurrences','entities','local_contexts') then v_schema||'.'||v_table
        when v_schema='ledger' and v_table in ('ledgers','onboarding_cases','recurrence_series','recurrence_instances','occurrence_calendar_bindings') then v_schema||'.'||v_table
        when v_schema='reality' and v_table='entities' then v_schema||'.'||v_table
        else 'other'
      end;
      raise exception 'Baseline reproduction failed phase=baseline_materialization scenario=baseline_no_local_intel SQLSTATE=% constraint=% relation=%; expected SQLSTATE=23503 constraint=occurrences_entity_id_fkey relation=local_intel.occurrences',
        case when v_state in ('23503','23514','23505','23502','42601','42703','42P01','42883','22023','40001','40P01') then v_state else 'other' end,
        case when v_constraint='occurrences_entity_id_fkey' then v_constraint else 'other' end,
        v_relation;
    end if;
    v_caught:=true;
  end;
  if not v_caught then
    raise exception 'Baseline recurrence materializer unexpectedly succeeded.';
  end if;
  if exists(select 1 from ledger.recurrence_instances i where i.id=v_fixture.instance_id and i.occurrence_id is not null)
     or exists(select 1 from local_intel.occurrences o where o.stable_key='ledger-recurrence:'||v_fixture.series_id::text||':2027-01-11')
     or exists(select 1 from ledger.occurrence_calendar_bindings b where b.ledger_id=v_fixture.ledger_id) then
    raise exception 'Failed baseline recurrence left a partial occurrence or calendar binding.';
  end if;
  raise notice 'PASS baseline failure SQLSTATE=23503 constraint=occurrences_entity_id_fkey relation=local_intel.occurrences phase=occurrence_insert; no partial materialization';
end
$$;

rollback;
