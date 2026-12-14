-- Run ONLY after synthetic-schema.sql and candidate.sql on an empty disposable database.
insert into neim.musician_self_grants(person_entity_id) values('30000000-0000-4000-8000-000000000001'),('30000000-0000-4000-8000-000000000002');
do $$begin
 if has_schema_privilege('authenticated','neim','USAGE') or has_table_privilege('authenticated','neim.musician_snapshots','SELECT') or has_function_privilege('anon','public.neim_musician_self_read_v1()','EXECUTE') or has_function_privilege('service_role','public.neim_musician_self_read_v1()','EXECUTE') then raise exception 'ACL leak'; end if;
end$$;
set role authenticated;
do $$
declare a jsonb; b jsonb; saved jsonb; payload jsonb := '{"version":1,"instrument":"Piano","instruments":{"Piano":{"part":"both","guide":true,"speed":0.7}},"practiceMarks":["silent:2:0","silent:2:0"]}'; rev uuid;
begin
 perform public.fixture_claims(1,1);
 a:=public.neim_musician_self_read_v1();
 if a->'snapshot'->'instrument' <> 'null'::jsonb or a is distinct from public.neim_musician_self_read_v1() then raise exception 'empty read'; end if;
 rev:=(a->>'revision')::uuid;
 saved:=public.neim_musician_self_compare_and_set_v1(rev,payload);
 if saved->'snapshot'->'practiceMarks' <> '["silent:2:0"]'::jsonb or saved->>'revision'=a->>'revision' then raise exception 'write result'; end if;
 if public.neim_musician_self_read_v1() is distinct from saved then raise exception 'readback'; end if;
 begin perform public.neim_musician_self_compare_and_set_v1(rev,payload);raise exception 'stale accepted';exception when sqlstate 'PT409' then null;end;
 begin perform public.neim_musician_self_compare_and_set_v1((saved->>'revision')::uuid,payload||'{"rawAudio":"x"}');raise exception 'unsafe payload';exception when invalid_parameter_value then null;end;
 perform public.fixture_claims(2,2); b:=public.neim_musician_self_read_v1();
 if b->'snapshot'->'instrument' <> 'null'::jsonb or b->>'revision'=a->>'revision' then raise exception 'cross person leakage';end if;
 begin perform public.neim_musician_self_compare_and_set_v1((saved->>'revision')::uuid,payload);raise exception 'cross person revision accepted';exception when sqlstate 'PT409' then null;end;
 perform public.fixture_claims(3,3);
 begin perform public.neim_musician_self_read_v1();raise exception 'ungranted person accepted';exception when insufficient_privilege then null;end;
 perform public.fixture_claims(1,4);
 begin perform public.neim_musician_self_read_v1();raise exception 'wrong session client accepted';exception when insufficient_privilege then null;end;
 perform public.fixture_claims(1,1,'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa');
 begin perform public.neim_musician_self_read_v1();raise exception 'wrong claim client accepted';exception when insufficient_privilege then null;end;
 perform public.fixture_claims(1,5);
 begin perform public.neim_musician_self_read_v1();raise exception 'expired session accepted';exception when insufficient_privilege then null;end;
 perform public.fixture_claims(2,1);
 begin perform public.neim_musician_self_read_v1();raise exception 'wrong session user accepted';exception when insufficient_privilege then null;end;
 perform set_config('request.jwt.claims','{}',false);
 begin perform public.neim_musician_self_read_v1();raise exception 'missing JWT accepted';exception when insufficient_privilege then null;end;
end$$;
reset role;
do $$begin if (select count(*) from neim.musician_snapshots)<>1 then raise exception 'read or rejected writes mutated data';end if;end$$;
update reality.auth_person_bindings set retired_at=now() where auth_user_id='10000000-0000-4000-8000-000000000001';
set role authenticated;
select public.fixture_claims(1,1);
do $$begin begin perform public.neim_musician_self_read_v1();raise exception 'retired binding accepted';exception when insufficient_privilege then null;end;end$$;
reset role;
update neim.musician_self_grants set revoked_at=now() where person_entity_id='30000000-0000-4000-8000-000000000002';
set role authenticated;
select public.fixture_claims(2,2);
do $$begin begin perform public.neim_musician_self_read_v1();raise exception 'revoked grant accepted';exception when insufficient_privilege then null;end;end$$;
reset role;
select 'PASS: synthetic PostgreSQL musician read/write, isolation, ACL, grant and revision denial' as result;
