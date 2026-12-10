-- Run after candidate.sql in an authorized disposable PostgreSQL clone only.
-- Fictional data is isolated in one transaction and rolled back at the end.
begin;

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

create function pg_temp.recurrence_local_entity_v1(p_id uuid,p_label text,p_context_id uuid)
returns void
language sql
as $$
  insert into local_intel.entities(
    id,stable_key,entity_type,name,status,verification_state,metadata,local_context_id
  ) values(
    p_id,'validation-recurrence-local-'||p_label,'organization',
    'Fictional Local Intel correspondence fixture','active','source_verified',
    '{"validationFixture":true}'::jsonb,p_context_id
  )
$$;

create function pg_temp.recurrence_local_context_v1()
returns uuid
language plpgsql
as $$
declare
  v_suffix text:=replace(gen_random_uuid()::text,'-','');
  v_organization uuid;
  v_context uuid;
begin
  insert into atlas.organizations(stable_key,name,metadata)
  values('validation-recurrence-org-'||v_suffix,'Fictional recurrence validation organization',
    '{"validationFixture":true}'::jsonb)
  returning id into v_organization;
  insert into local_intel.local_contexts(stable_key,organization_id,name,metadata)
  values('validation-recurrence-context-'||v_suffix,v_organization,
    'Fictional recurrence validation context','{"validationFixture":true}'::jsonb)
  returning id into v_context;
  return v_context;
end
$$;

create function pg_temp.recurrence_expect_denial_v1(p_instance uuid,p_subject uuid,p_series uuid,p_state text)
returns void
language plpgsql
as $$
declare
  v_state text;
  v_caught boolean:=false;
begin
  begin
    perform ledger.materialize_recurrence_instance_service_v1(p_instance);
  exception when others then
    get stacked diagnostics v_state=returned_sqlstate;
    if v_state<>p_state then
      raise exception 'Recurrence denial SQLSTATE did not match its fixture expectation.';
    end if;
    v_caught:=true;
  end;
  if not v_caught then
    raise exception 'Recurrence materializer unexpectedly accepted a denied fixture.';
  end if;
  if exists(select 1 from ledger.recurrence_instances i where i.id=p_instance and i.occurrence_id is not null)
     or exists(select 1 from local_intel.occurrences o
       where o.stable_key='ledger-recurrence:'||p_series::text||':2027-01-11')
     or exists(select 1 from ledger.occurrence_calendar_bindings b
       join ledger.recurrence_series s on s.ledger_id=b.ledger_id where s.id=p_series) then
    raise exception 'Denied recurrence left a partial occurrence or calendar binding.';
  end if;
end
$$;

do $$
declare
  v_no_map record;
  v_same record;
  v_different record;
  v_equal_unmapped record;
  v_ambiguous record;
  v_dangling record;
  v_contradictory record;
  v_inactive record;
  v_replay record;
  v_result jsonb;
  v_occurrence_id uuid;
  v_before local_intel.occurrences%rowtype;
  v_after local_intel.occurrences%rowtype;
  v_local_id uuid;
  v_other_subject uuid;
  v_local_context_id uuid;
begin
  -- All Local Intel fixture entities live in one isolated fictional context.
  -- The no-correspondence canonical institutional Subject below is never
  -- associated with this context or represented by a Local Intel entity.
  v_local_context_id:=pg_temp.recurrence_local_context_v1();
  -- No Local Intel identity is a valid canonical schedule subject.
  raise notice 'phase=correspondence_no_local_intel';
  select * into v_no_map from pg_temp.recurrence_fixture_v1('no-local-intel');
  raise notice 'phase=correspondence_no_local_intel_materialization';
  v_result:=ledger.materialize_recurrence_instance_service_v1(v_no_map.instance_id);
  v_occurrence_id:=(v_result->>'occurrenceId')::uuid;
  if not exists(select 1 from local_intel.occurrences o where o.id=v_occurrence_id and o.entity_id is null)
     or not exists(select 1 from ledger.occurrence_calendar_bindings b
       where b.ledger_id=v_no_map.ledger_id and b.occurrence_id=v_occurrence_id and b.binding_state='active')
     or exists(select 1 from public.elm_local_calendar_events_v1 p where p.occurrence_id=v_occurrence_id) then
    raise exception 'No-Local-Intel recurrence failed optional association, binding, or private projection checks.';
  end if;

  -- Same-ID UUIDs require an explicit binding and retain that exact association.
  raise notice 'phase=correspondence_same_id_map';
  select * into v_same from pg_temp.recurrence_fixture_v1('same-id-map');
  perform pg_temp.recurrence_local_entity_v1(v_same.subject_id,'same-id',v_local_context_id);
  insert into compatibility.legacy_bindings(
    legacy_schema,legacy_table,legacy_key,disposition,new_schema,new_table,new_id,basis
  ) values('local_intel','entities',v_same.subject_id::text,'maps_to','reality','entities',
    v_same.subject_id,'{"validationFixture":true}'::jsonb);
  v_result:=ledger.materialize_recurrence_instance_service_v1(v_same.instance_id);
  v_occurrence_id:=(v_result->>'occurrenceId')::uuid;
  if not exists(select 1 from local_intel.occurrences o where o.id=v_occurrence_id and o.entity_id=v_same.subject_id) then
    raise exception 'Explicit same-ID correspondence was not preserved.';
  end if;

  -- A different historical UUID is accepted only through its exact registry row.
  raise notice 'phase=correspondence_different_id_map';
  select * into v_different from pg_temp.recurrence_fixture_v1('different-id-map');
  v_local_id:=gen_random_uuid();
  perform pg_temp.recurrence_local_entity_v1(v_local_id,'different-id',v_local_context_id);
  insert into compatibility.legacy_bindings(
    legacy_schema,legacy_table,legacy_key,disposition,new_schema,new_table,new_id,basis
  ) values('local_intel','entities',v_local_id::text,'maps_to','reality','entities',
    v_different.subject_id,'{"validationFixture":true}'::jsonb);
  v_result:=ledger.materialize_recurrence_instance_service_v1(v_different.instance_id);
  v_occurrence_id:=(v_result->>'occurrenceId')::uuid;
  if not exists(select 1 from local_intel.occurrences o where o.id=v_occurrence_id and o.entity_id=v_local_id) then
    raise exception 'Explicit different-ID correspondence did not use its mapped Local Intel ID.';
  end if;

  -- Equal UUIDs with no compatibility row are not an identity assertion.
  raise notice 'phase=correspondence_equal_id_unmapped';
  select * into v_equal_unmapped from pg_temp.recurrence_fixture_v1('equal-id-unmapped');
  perform pg_temp.recurrence_local_entity_v1(v_equal_unmapped.subject_id,'equal-unmapped',v_local_context_id);
  v_result:=ledger.materialize_recurrence_instance_service_v1(v_equal_unmapped.instance_id);
  v_occurrence_id:=(v_result->>'occurrenceId')::uuid;
  if not exists(select 1 from local_intel.occurrences o where o.id=v_occurrence_id and o.entity_id is null) then
    raise exception 'UUID equality without correspondence was treated as identity.';
  end if;

  -- Two Local Intel rows pointing at one canonical Subject are ambiguous.
  raise notice 'phase=correspondence_ambiguous_map';
  select * into v_ambiguous from pg_temp.recurrence_fixture_v1('ambiguous-map');
  v_local_id:=gen_random_uuid();
  v_other_subject:=gen_random_uuid();
  perform pg_temp.recurrence_local_entity_v1(v_local_id,'ambiguous-a',v_local_context_id);
  perform pg_temp.recurrence_local_entity_v1(gen_random_uuid(),'ambiguous-b',v_local_context_id);
  insert into compatibility.legacy_bindings(
    legacy_schema,legacy_table,legacy_key,disposition,new_schema,new_table,new_id,basis
  ) values
    ('local_intel','entities',v_local_id::text,'maps_to','reality','entities',v_ambiguous.subject_id,'{"validationFixture":true}'::jsonb),
    ('local_intel','entities',(select e.id::text from local_intel.entities e where e.stable_key='validation-recurrence-local-ambiguous-b'),'maps_to','reality','entities',v_ambiguous.subject_id,'{"validationFixture":true}'::jsonb);
  perform pg_temp.recurrence_expect_denial_v1(v_ambiguous.instance_id,v_ambiguous.subject_id,v_ambiguous.series_id,'23514');

  -- A matching-target row with a malformed Local Intel UUID is denied.
  raise notice 'phase=correspondence_malformed_map';
  select * into v_ambiguous from pg_temp.recurrence_fixture_v1('malformed-map');
  insert into compatibility.legacy_bindings(
    legacy_schema,legacy_table,legacy_key,disposition,new_schema,new_table,new_id,basis
  ) values('local_intel','entities','not-a-uuid','maps_to','reality','entities',
    v_ambiguous.subject_id,'{"validationFixture":true}'::jsonb);
  perform pg_temp.recurrence_expect_denial_v1(v_ambiguous.instance_id,v_ambiguous.subject_id,v_ambiguous.series_id,'23514');

  -- A canonical-target mapping whose legacy row is absent is dangling.
  raise notice 'phase=correspondence_dangling_map';
  select * into v_dangling from pg_temp.recurrence_fixture_v1('dangling-map');
  insert into compatibility.legacy_bindings(
    legacy_schema,legacy_table,legacy_key,disposition,new_schema,new_table,new_id,basis
  ) values('local_intel','entities',gen_random_uuid()::text,'maps_to','reality','entities',
    v_dangling.subject_id,'{"validationFixture":true}'::jsonb);
  perform pg_temp.recurrence_expect_denial_v1(v_dangling.instance_id,v_dangling.subject_id,v_dangling.series_id,'23514');

  -- One Local Intel historical identity cannot map to competing Subjects.
  raise notice 'phase=correspondence_contradictory_map';
  select * into v_contradictory from pg_temp.recurrence_fixture_v1('contradictory-map');
  v_local_id:=gen_random_uuid();
  v_other_subject:=gen_random_uuid();
  insert into reality.entities(id,stable_key,entity_kind,display_name,identity_state,metadata)
  values(v_other_subject,'validation-recurrence-other-'||v_other_subject,'organization',
    'Fictional competing Subject','canonical','{"validationFixture":true}'::jsonb);
  perform pg_temp.recurrence_local_entity_v1(v_local_id,'contradictory',v_local_context_id);
  insert into compatibility.legacy_bindings(
    legacy_schema,legacy_table,legacy_key,disposition,new_schema,new_table,new_id,basis
  ) values
    ('local_intel','entities',v_local_id::text,'maps_to','reality','entities',v_contradictory.subject_id,'{"validationFixture":true}'::jsonb),
    ('local_intel','entities',upper(v_local_id::text),'maps_to','reality','entities',v_other_subject,'{"validationFixture":true}'::jsonb);
  perform pg_temp.recurrence_expect_denial_v1(v_contradictory.instance_id,v_contradictory.subject_id,v_contradictory.series_id,'23514');

  -- An inactive Ledger cannot materialize, even if its recurrence exists.
  raise notice 'phase=correspondence_inactive_ledger';
  select * into v_inactive from pg_temp.recurrence_fixture_v1('inactive-ledger');
  update ledger.ledgers set ledger_state='retired',retired_at=now() where id=v_inactive.ledger_id;
  perform pg_temp.recurrence_expect_denial_v1(v_inactive.instance_id,v_inactive.subject_id,v_inactive.series_id,'23514');

  -- Replay returns the original identity and does not rewrite entity or history.
  raise notice 'phase=correspondence_replay_history';
  select * into v_replay from pg_temp.recurrence_fixture_v1('replay-history');
  v_result:=ledger.materialize_recurrence_instance_service_v1(v_replay.instance_id);
  v_occurrence_id:=(v_result->>'occurrenceId')::uuid;
  select * into v_before from local_intel.occurrences where id=v_occurrence_id;
  v_local_id:=gen_random_uuid();
  perform pg_temp.recurrence_local_entity_v1(v_local_id,'replay-history',v_local_context_id);
  insert into compatibility.legacy_bindings(
    legacy_schema,legacy_table,legacy_key,disposition,new_schema,new_table,new_id,basis
  ) values('local_intel','entities',v_local_id::text,'maps_to','reality','entities',
    v_replay.subject_id,'{"validationFixture":true}'::jsonb);
  v_result:=ledger.materialize_recurrence_instance_service_v1(v_replay.instance_id);
  select * into v_after from local_intel.occurrences where id=v_occurrence_id;
  if (v_result->>'occurrenceId')::uuid<>v_occurrence_id
     or v_after.id<>v_before.id
     or v_after.entity_id is distinct from v_before.entity_id
     or v_after.created_at is distinct from v_before.created_at
     or v_after.metadata is distinct from v_before.metadata
     or (select count(*) from local_intel.occurrences where stable_key=v_before.stable_key)<>1 then
    raise exception 'Recurrence replay changed an existing occurrence identity or history.';
  end if;

  -- Preserve the nullable FK, private base-table membrane, and signed API grants.
  if not exists(
      select 1 from information_schema.columns c
      where c.table_schema='local_intel' and c.table_name='occurrences'
        and c.column_name='entity_id' and c.is_nullable='YES'
    ) or not exists(
      select 1 from pg_catalog.pg_constraint c
      where c.conname='occurrences_entity_id_fkey'
        and c.conrelid='local_intel.occurrences'::regclass
        and c.confrelid='local_intel.entities'::regclass
    ) then
    raise exception 'Optional Local Intel association schema contract changed.';
  end if;
  if has_table_privilege('anon','local_intel.occurrences','SELECT')
     or has_table_privilege('authenticated','local_intel.occurrences','SELECT') then
    raise exception 'Local Intel occurrence base table is directly readable by an application role.';
  end if;
  if has_function_privilege('anon','ledger.materialize_recurrence_instance_service_v1(uuid)','EXECUTE')
     or has_function_privilege('authenticated','ledger.materialize_recurrence_instance_service_v1(uuid)','EXECUTE')
     or has_function_privilege('anon','atlas.materialize_ledger_recurrence_range_self_api_v1(uuid,uuid,date,date)','EXECUTE')
     or not has_function_privilege('authenticated','atlas.materialize_ledger_recurrence_range_self_api_v1(uuid,uuid,date,date)','EXECUTE') then
    raise exception 'Existing internal/signed recurrence function privilege posture changed.';
  end if;

  raise notice 'PASS optional Subject correspondence, malformed mapping denial, denial atomicity, replay/history, canonical bindings, and private public-calendar projection';
end
$$;

rollback;
