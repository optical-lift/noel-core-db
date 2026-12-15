-- Isolated SQL role fixture: real candidate, stubbed signed identity only.
insert into atlas.personal_task_assignment_revisions_v1(id,task_id,revision,primary_person_id,actor_person_id,recorded_at)
values('00000000-0000-4000-8000-000000000401','00000000-0000-4000-8000-000000000301',1,'00000000-0000-4000-8000-000000000102','00000000-0000-4000-8000-000000000101',clock_timestamp());
do $test$ begin
if atlas.person_push_assignment_source_internal_v1('00000000-0000-4000-8000-000000000401') is null then raise exception 'Underlying source not admitted'; end if;
if atlas.person_push_assignment_consented_source_internal_v1('00000000-0000-4000-8000-000000000401') is not null then raise exception 'Default consent must be off'; end if;
end; $test$;
set role authenticated;
select set_config('fixture.user','00000000-0000-4000-8000-000000000002',false);
do $test$
declare a jsonb; b jsonb;
begin
a:=public.atlas_person_push_assignment_consent_self_v1();
if a->>'enabled'<>'false' or a->>'revision'<>'0' then raise exception 'Default consent differs'; end if;
a:=public.atlas_person_push_assignment_consent_change_self_v1(true,0,'00000000-0000-4000-8000-000000000501');
b:=public.atlas_person_push_assignment_consent_change_self_v1(true,0,'00000000-0000-4000-8000-000000000501');
if a is distinct from b or a->>'enabled'<>'true' or a->>'revision'<>'1' or a->>'enabledSince' is null then raise exception 'Enable/replay failed: %, %',a,b; end if;
b:=public.atlas_person_push_assignment_consent_change_self_v1(true,1,'00000000-0000-4000-8000-000000000502');
if a is distinct from b then raise exception 'Same choice reset cutoff'; end if;
begin perform public.atlas_person_push_assignment_consent_change_self_v1(false,0,'00000000-0000-4000-8000-000000000503'); raise exception 'Stale write accepted'; exception when serialization_failure then null; end;
end; $test$;
reset role;
do $test$ begin
if atlas.person_push_assignment_consented_source_internal_v1('00000000-0000-4000-8000-000000000401') is not null then raise exception 'Historical assignment admitted after opt-in'; end if;
end; $test$;
insert into atlas.task_entries(id,owner_user_id,status,sentence) values('00000000-0000-4000-8000-000000000302','00000000-0000-4000-8000-000000000001','open','Fictional new responsibility');
insert into atlas.fixture_disclosure values('00000000-0000-4000-8000-000000000302','00000000-0000-4000-8000-000000000002',true,null);
insert into atlas.personal_task_assignment_revisions_v1(id,task_id,revision,primary_person_id,actor_person_id,recorded_at)
values('00000000-0000-4000-8000-000000000402','00000000-0000-4000-8000-000000000302',1,'00000000-0000-4000-8000-000000000102','00000000-0000-4000-8000-000000000101',clock_timestamp());
do $test$ declare a jsonb; begin
a:=atlas.person_push_assignment_consented_source_internal_v1('00000000-0000-4000-8000-000000000402');
if a is null or a->>'consentRevision'<>'1' or a->>'deliveryAuthorized'<>'false' then raise exception 'New consented event evidence differs'; end if;
end; $test$;
set role authenticated;
select set_config('fixture.user','00000000-0000-4000-8000-000000000001',false);
do $test$ begin
if public.atlas_person_push_assignment_consent_self_v1()->>'enabled'<>'false' then raise exception 'Cross-person consent disclosure'; end if;
begin perform public.atlas_person_push_assignment_consent_change_self_v1(true,0,'00000000-0000-4000-8000-000000000501'); raise exception 'Foreign request reused'; exception when insufficient_privilege then null; end;
end; $test$;
select set_config('fixture.user','00000000-0000-4000-8000-000000000002',false);
do $test$ begin
if public.atlas_person_push_assignment_consent_change_self_v1(false,1,'00000000-0000-4000-8000-000000000504')->>'revision'<>'2' then raise exception 'Disable failed'; end if;
begin perform public.atlas_person_push_assignment_consent_change_self_v1(true,0,'00000000-0000-4000-8000-000000000501'); raise exception 'Stale enable replay accepted'; exception when serialization_failure then null; end;
end; $test$;
reset role;
do $test$ begin
if atlas.person_push_assignment_consented_source_internal_v1('00000000-0000-4000-8000-000000000402') is not null then raise exception 'Revoked consent admitted'; end if;
end; $test$;
set role authenticated;
select set_config('fixture.user','00000000-0000-4000-8000-000000000002',false);
select public.atlas_person_push_assignment_consent_change_self_v1(true,2,'00000000-0000-4000-8000-000000000505');
reset role;
do $test$ begin
if atlas.person_push_assignment_consented_source_internal_v1('00000000-0000-4000-8000-000000000402') is not null then raise exception 'Re-enable resurrected historical assignment'; end if;
if (select count(*) from atlas.person_push_assignment_consent_events_v1)<>3 then raise exception 'Consent history count differs'; end if;
end; $test$;
update reality.auth_person_bindings set binding_state='retired',retired_at=clock_timestamp() where auth_user_id='00000000-0000-4000-8000-000000000002';
insert into reality.auth_person_bindings(auth_user_id,person_entity_id,binding_state,retired_at)
values('00000000-0000-4000-8000-000000000002','00000000-0000-4000-8000-000000000102','active',null);
set role authenticated;
do $test$ begin
if public.atlas_person_push_assignment_consent_self_v1()->>'enabled'<>'false' then raise exception 'Consent inherited across identity binding'; end if;
end; $test$;
reset role;
select 'PASS isolated explicit consent, default off, replay, stale revision, cross-Person denial, no backfill, revoke/re-enable and binding replacement';
