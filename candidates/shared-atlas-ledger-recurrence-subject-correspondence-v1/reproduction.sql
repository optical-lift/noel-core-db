-- Disposable-clone-only baseline reproduction; run before candidate.sql.
-- All fictional records roll back. The only emitted result is a fixed PASS.
begin;

create function pg_temp.recurrence_fixture_v1(p_label text)
returns table(subject_id uuid,ledger_id uuid,series_id uuid,instance_id uuid)
language plpgsql
as $$
declare
  v_case uuid:=gen_random_uuid();
  v_onboarding uuid:=gen_random_uuid();
begin
  subject_id:=gen_random_uuid();
  ledger_id:=gen_random_uuid();
  series_id:=gen_random_uuid();
  instance_id:=gen_random_uuid();
  insert into reality.entities(id,stable_key,entity_kind,display_name,identity_state,metadata)
  values(subject_id,'validation-recurrence-subject-'||v_case,'organization',
    'Fictional recurrence fixture','canonical','{"validationFixture":true}'::jsonb);
  insert into ledger.onboarding_cases(id,subject_entity_id,desired_ledger_name,onboarding_basis)
  values(v_onboarding,subject_id,'Fictional recurrence fixture', '{"validationFixture":true}'::jsonb);
  insert into ledger.ledgers(id,subject_entity_id,onboarding_case_id,stable_key,name,ledger_state)
  values(ledger_id,subject_id,v_onboarding,
    'validation-recurrence-ledger-'||v_case,'Fictional recurrence fixture','active');
  insert into ledger.recurrence_series(
    id,ledger_id,stable_key,title,occurrence_type,frequency,interval_count,timezone_name,
    effective_start_date,weekdays,month_ordinals,all_day,local_start_time,local_end_time,series_state
  ) values(
    series_id,ledger_id,'validation-recurrence-series-'||v_case,'Fictional recurrence fixture',
    'teaching_session','daily',1,'UTC',date '2027-01-11','{}'::smallint[],'{}'::smallint[],false,
    time '19:00',time '20:30','active'
  );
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
begin
  select * into v_fixture from pg_temp.recurrence_fixture_v1('baseline-no-local-intel');
  begin
    perform ledger.materialize_recurrence_instance_service_v1(v_fixture.instance_id);
  exception when foreign_key_violation then
    get stacked diagnostics
      v_state=returned_sqlstate,
      v_constraint=constraint_name,
      v_schema=schema_name,
      v_table=table_name;
    if v_state<>'23503'
       or v_constraint<>'occurrences_entity_id_fkey'
       or v_schema<>'local_intel'
       or v_table<>'occurrences' then
      raise exception 'Baseline recurrence failure differs from expected sanitized signature.';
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
