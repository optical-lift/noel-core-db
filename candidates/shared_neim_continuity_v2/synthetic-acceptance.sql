-- Standalone disposable fictional database only, after v1 and v2.
insert into neim.musician_self_grants(person_entity_id) values('30000000-0000-4000-8000-000000000001'),('30000000-0000-4000-8000-000000000002');
set role authenticated;
do $$
declare a jsonb; b jsonb; saved jsonb; p jsonb:='{"version":1,"instrument":"Piano","instruments":{"Piano":{"part":"both","guide":true,"speed":0.8}},"practiceMarks":["silent:2:0"]}';
begin
 perform public.fixture_claims(1,1);a:=public.neim_musician_self_read_v2();
 if a-'scope' is distinct from public.neim_musician_self_read_v1() then raise exception 'v1 compatibility';end if;
 saved:=public.neim_musician_self_compare_and_set_v2((a->>'scope')::uuid,(a->>'revision')::uuid,p);
 if saved->>'scope'<>a->>'scope' or saved->>'revision'=a->>'revision' or saved->'snapshot'<>p then raise exception 'unstable scope or invalid save';end if;
 perform public.fixture_claims(2,2);b:=public.neim_musician_self_read_v2();
 if b->>'scope'=a->>'scope' then raise exception 'same scope across Persons';end if;
 -- Deliberately supply current target revision with OLD scope, not just stale revision.
 begin perform public.neim_musician_self_compare_and_set_v2((a->>'scope')::uuid,(b->>'revision')::uuid,p);raise exception 'cross scope write accepted';exception when sqlstate 'PT409' then null;end;
 if public.neim_musician_self_read_v2() is distinct from b then raise exception 'cross scope modified record';end if;
 perform public.fixture_claims(1,1);
 begin perform public.neim_musician_self_compare_and_set_v2((a->>'scope')::uuid,(a->>'revision')::uuid,p);raise exception 'stale revision accepted';exception when sqlstate 'PT409' then null;end;
 if public.neim_musician_self_read_v2() is distinct from saved then raise exception 'stale mutation';end if;
end$$;
reset role;
-- Same verified user/session rebound to a different canonical Person: scope must change.
update reality.auth_person_bindings set binding_state='retired',retired_at=now() where auth_user_id='10000000-0000-4000-8000-000000000001';
insert into reality.auth_person_bindings(auth_user_id,person_entity_id,binding_state) values('10000000-0000-4000-8000-000000000001','30000000-0000-4000-8000-000000000003','active');
insert into neim.musician_self_grants(person_entity_id) values('30000000-0000-4000-8000-000000000003');
do $$
declare old_scope uuid; new_scope uuid;
begin
 select initial_revision into old_scope from neim.musician_self_grants where person_entity_id='30000000-0000-4000-8000-000000000001';
 select initial_revision into new_scope from neim.musician_self_grants where person_entity_id='30000000-0000-4000-8000-000000000003';
 perform set_config('neim.fixture.old_scope',old_scope::text,false);
 perform set_config('neim.fixture.new_scope',new_scope::text,false);
end$$;
set role authenticated;
select public.fixture_claims(1,1);
do $$
declare a jsonb;
begin
 a:=public.neim_musician_self_read_v2();
 if a->>'scope'<>current_setting('neim.fixture.new_scope') then raise exception 'rebound scope mismatch';end if;
 begin perform public.neim_musician_self_compare_and_set_v2(current_setting('neim.fixture.old_scope')::uuid,(a->>'revision')::uuid,a->'snapshot');raise exception 'old scope accepted after rebind';exception when sqlstate 'PT409' then null;end;
end$$;
reset role;
-- Regrant must rotate the scope; provision/regrant authority remains separate.
update neim.musician_self_grants set revoked_at=now() where person_entity_id='30000000-0000-4000-8000-000000000003';
set role authenticated;
do $$begin begin perform public.neim_musician_self_read_v2();raise exception 'revoked grant read';exception when insufficient_privilege then null;end;end$$;
reset role;
update neim.musician_self_grants set granted_at=now(),revoked_at=null where person_entity_id='30000000-0000-4000-8000-000000000003';
set role authenticated;
do $$
declare a jsonb;
begin
 a:=public.neim_musician_self_read_v2();
 if a->>'scope'=current_setting('neim.fixture.new_scope') then raise exception 'regrant scope not rotated';end if;
 begin perform public.neim_musician_self_compare_and_set_v2(current_setting('neim.fixture.new_scope')::uuid,(a->>'revision')::uuid,a->'snapshot');raise exception 'prior grant scope accepted';exception when sqlstate 'PT409' then null;end;
end$$;
reset role;
select 'PASS: v2 stable grant scope, old-scope denial, stale revision, rebind and regrant' as result;
