begin;
insert into practice_reference.memberships(auth_user_id,person_id) values ('00000000-0000-4000-8000-000000000001','00000000-0000-4000-8000-000000000011');
insert into practice_reference.revisions(revision_id,root_id) values ('00000000-0000-4000-8000-000000000021','root'),('00000000-0000-4000-8000-000000000022','root');
insert into practice_reference.nodes(revision_id,id,label,is_term) values
 ('00000000-0000-4000-8000-000000000021','root','Approved fixture',false),
 ('00000000-0000-4000-8000-000000000021','term','Sample term',true),
 ('00000000-0000-4000-8000-000000000022','root','UNPUBLISHED FIXTURE',false);
insert into practice_reference.edges values ('00000000-0000-4000-8000-000000000021','root','term',0);
insert into practice_reference.pathways values ('00000000-0000-4000-8000-000000000021','sample','Sample pathway',array['example']);
insert into practice_reference.destinations values ('00000000-0000-4000-8000-000000000021','sample','term',0);
update practice_reference.revisions set approved_at=now(),approval_receipt='fictional receipt',is_current=true where revision_id='00000000-0000-4000-8000-000000000021';
set constraints all immediate;
do $$ begin
 begin update practice_reference.nodes set label='changed' where revision_id='00000000-0000-4000-8000-000000000021'; raise exception 'approved content mutation succeeded'; exception when sqlstate '55000' then null; end;
 begin update practice_reference.revisions set approval_receipt='changed' where is_current; raise exception 'approved revision mutation succeeded'; exception when sqlstate '55000' then null; end;
 if has_function_privilege('anon','public.practice_reference_self_v1()','execute') or has_function_privilege('service_role','public.practice_reference_self_v1()','execute') then raise exception 'unexpected execute'; end if;
 if has_table_privilege('authenticated','practice_reference.nodes','select') or has_table_privilege('authenticated','practice_reference.nodes','insert') then raise exception 'unexpected table grant'; end if;
end $$;
set local role authenticated;
do $$ begin
 begin perform public.practice_reference_self_v1(); raise exception 'unsigned read succeeded'; exception when insufficient_privilege then null; end;
end $$;
select set_config('fixture.user','00000000-0000-4000-8000-000000000001',true);
select set_config('fixture.person','00000000-0000-4000-8000-000000000011',true);
do $$ declare packet jsonb; begin
 packet:=public.practice_reference_self_v1();
 if packet->>'status' is distinct from 'available' or jsonb_array_length(packet->'nodes') is distinct from 2 or packet::text like '%UNPUBLISHED%' or packet#>>'{pathways,0,destinationIds,0}' is distinct from 'term' then raise exception 'bad approved projection'; end if;
 begin perform count(*) from practice_reference.nodes; raise exception 'direct read succeeded'; exception when insufficient_privilege then null; end;
end $$;
select set_config('fixture.user','00000000-0000-4000-8000-000000000002',true);
do $$ begin if public.practice_reference_self_v1()->>'status' is distinct from 'unavailable' then raise exception 'nonmember read'; end if; end $$;
select set_config('fixture.user','00000000-0000-4000-8000-000000000001',true);
select set_config('fixture.person','00000000-0000-4000-8000-000000000012',true);
do $$ begin if public.practice_reference_self_v1()->>'status' is distinct from 'unavailable' then raise exception 'changed identity read'; end if; end $$;
reset role;
update practice_reference.memberships set revoked_at=now();
set local role authenticated;
select set_config('fixture.person','00000000-0000-4000-8000-000000000011',true);
do $$ begin if public.practice_reference_self_v1()->>'status' is distinct from 'unavailable' then raise exception 'revoked read'; end if; end $$;
reset role;
rollback;
select 'PASS isolated mocked-identity SQL checks; signed clone NOT tested' as result;
