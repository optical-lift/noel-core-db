-- Actual held SQL and predecessor source; stub identity and Clock dependencies.
insert into atlas.person_push_assignment_activation_v1(activated_at) values(clock_timestamp());
insert into atlas.person_push_devices_v1(id,person_id,auth_user_id,endpoint,p256dh,auth_key,created_at,updated_at)
values('00000000-0000-4000-8000-000000000701','00000000-0000-4000-8000-000000000102','00000000-0000-4000-8000-000000000002','https://fixture.push.apple.com/device','fictional','fictional',clock_timestamp(),clock_timestamp());
set role authenticated;
select set_config('fixture.user','00000000-0000-4000-8000-000000000002',false);
do $test$ declare a jsonb;b jsonb;begin
 a:=public.atlas_person_push_assignment_window_self_v1();
 if a->>'configured'<>'false' or a->>'revision'<>'0' then raise exception 'Default window differs'; end if;
 perform public.atlas_person_push_assignment_consent_change_self_v1(true,0,'00000000-0000-4000-8000-000000000601');
 a:=public.atlas_person_push_assignment_window_change_self_v1(0,1440,false,0,'00000000-0000-4000-8000-000000000602');
 b:=public.atlas_person_push_assignment_window_change_self_v1(0,1440,false,0,'00000000-0000-4000-8000-000000000602');
 if a is distinct from b or a->>'configured'<>'true' or a->>'revision'<>'1' then raise exception 'Window save/replay differs'; end if;
 begin perform public.atlas_person_push_assignment_window_change_self_v1(120,60,false,1,gen_random_uuid()); raise exception 'Invalid hours accepted'; exception when invalid_parameter_value then null; end;
 begin perform public.atlas_person_push_assignment_window_change_self_v1(0,1440,false,0,gen_random_uuid()); raise exception 'Stale revision accepted'; exception when serialization_failure then null; end;
end; $test$;
reset role;
select set_config('fixture.user','',false);
insert into atlas.personal_task_assignment_revisions_v1(id,task_id,revision,primary_person_id,actor_person_id,recorded_at)
values('00000000-0000-4000-8000-000000000401','00000000-0000-4000-8000-000000000301',1,'00000000-0000-4000-8000-000000000102','00000000-0000-4000-8000-000000000101',clock_timestamp());
do $test$ declare a jsonb;b jsonb;begin
 if atlas.person_push_assignment_opening_internal_v1('00000000-0000-4000-8000-000000000401',clock_timestamp()) is null then raise exception 'Explicitly permitted source held unexpectedly'; end if;
 update atlas.fixture_clock_state set protected=true;
 if public.atlas_person_push_assignment_claim_next_service_v1() is not null then raise exception 'Protected Clock ignored'; end if;
 update atlas.fixture_clock_state set protected=false,mode='unavailable';
 if public.atlas_person_push_assignment_claim_next_service_v1() is not null then raise exception 'Known unavailability ignored'; end if;
 update atlas.fixture_clock_state set mode='missing';
 if public.atlas_person_push_assignment_claim_next_service_v1() is not null then raise exception 'Malformed capacity ignored'; end if;
 update atlas.fixture_clock_state set mode='unknown',tz='America/Chicago';
 if public.atlas_person_push_assignment_claim_next_service_v1() is not null then raise exception 'Changed timezone ignored'; end if;
 update atlas.fixture_clock_state set tz='UTC';
 insert into atlas.principal_capacity_blocks_v1 values('00000000-0000-4000-8000-000000000202',clock_timestamp()-interval '1 minute',clock_timestamp()+interval '1 minute');
 if public.atlas_person_push_assignment_claim_next_service_v1() is not null then raise exception 'Capacity block ignored'; end if;
 delete from atlas.principal_capacity_blocks_v1;
 insert into atlas.principal_capacity_adjustments values('00000000-0000-4000-8000-000000000202',true,clock_timestamp()-interval '1 minute',clock_timestamp()+interval '1 minute',0.5);
 if public.atlas_person_push_assignment_claim_next_service_v1() is not null then raise exception 'Capacity adjustment ignored'; end if;
 delete from atlas.principal_capacity_adjustments;
 a:=public.atlas_person_push_assignment_claim_next_service_v1();
 if a is null then raise exception 'Claim absent'; end if;
 if public.atlas_person_push_assignment_claim_next_service_v1() is not null then raise exception 'Duplicate claim'; end if;
 b:=public.atlas_person_push_assignment_dispatch_service_v1((a->>'attemptId')::uuid,(a->>'leaseId')::uuid);
 if b is null or b->'payload'->>'taskId'<>'00000000-0000-4000-8000-000000000301' or b->'payload'->'display' is distinct from 'null'::jsonb then raise exception 'Generic original Task payload differs'; end if;
 if public.atlas_person_push_assignment_dispatch_service_v1((a->>'attemptId')::uuid,(a->>'leaseId')::uuid) is not null then raise exception 'Second dispatch admitted'; end if;
 if not public.atlas_person_push_assignment_finish_service_v1((a->>'attemptId')::uuid,(a->>'leaseId')::uuid,201) then raise exception 'Provider acceptance not recorded'; end if;
 if public.atlas_person_push_assignment_finish_service_v1((a->>'attemptId')::uuid,(a->>'leaseId')::uuid,201) then raise exception 'Finish replay admitted'; end if;
 if public.atlas_person_push_assignment_claim_next_service_v1() is not null then raise exception 'Accepted assignment repeated'; end if;
end; $test$;
insert into atlas.task_entries(id,owner_user_id,status,sentence) values('00000000-0000-4000-8000-000000000302','00000000-0000-4000-8000-000000000001','open','Fictional next Task');
insert into atlas.fixture_disclosure values('00000000-0000-4000-8000-000000000302','00000000-0000-4000-8000-000000000002',true,null);
insert into atlas.personal_task_assignment_revisions_v1(id,task_id,revision,primary_person_id,actor_person_id,recorded_at)
values('00000000-0000-4000-8000-000000000402','00000000-0000-4000-8000-000000000302',1,'00000000-0000-4000-8000-000000000102','00000000-0000-4000-8000-000000000101',clock_timestamp());
do $test$ declare a jsonb;begin
 a:=public.atlas_person_push_assignment_claim_next_service_v1();
 if a is null then raise exception 'Second source absent'; end if;
 update atlas.task_entries set status='done' where id='00000000-0000-4000-8000-000000000302';
 if public.atlas_person_push_assignment_dispatch_service_v1((a->>'attemptId')::uuid,(a->>'leaseId')::uuid) is not null then raise exception 'Completed source dispatched'; end if;
 if (select state from atlas.person_push_assignment_attempts_v1 where id=(a->>'attemptId')::uuid)<>'cancelled' then raise exception 'Cancelled attempt not recorded'; end if;
end; $test$;
select 'PASS isolated bounded Clock vetoes, explicit hours, activation, dedup, exact pre-send and cancelled source';
