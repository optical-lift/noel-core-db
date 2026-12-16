-- Isolated native SQL role fixture only; no JWT simulation or provider sends.
\set ON_ERROR_STOP on
create function public.fixture_push_assert(p_ok boolean,p_label text) returns void language plpgsql as $f$
begin
 if p_ok is distinct from true then raise exception 'Failed: %',p_label; end if;
end; $f$;
create function public.fixture_push_error(p_sql text,p_state text) returns void language plpgsql security invoker as $f$
begin
 begin execute p_sql;
 exception when others then
   if sqlstate=p_state then return; end if;
   raise;
 end;
 raise exception 'Expected error %',p_state;
end; $f$;

set session authorization fixture_push_owner;
select public.fixture_push_assert(public.atlas_person_push_setup_self_v1()->'devices'='[]'::jsonb,'empty own devices');
select public.fixture_push_error(
 'select public.atlas_person_push_register_self_v1(''https://web.push.apple.com.evil.invalid/x'',repeat(''A'',87),repeat(''B'',22))','22023');
select public.atlas_person_push_register_self_v1('https://web.push.apple.com/fixture-one',repeat('A',87),repeat('B',22))->>'deviceId' as device \gset
select public.fixture_push_assert(public.atlas_person_push_register_self_v1('https://web.push.apple.com/fixture-one',repeat('A',87),repeat('B',22))->>'deviceId'=:'device','idempotent registration');
select public.fixture_push_assert(public.atlas_person_push_test_self_v1(:'device','a7890000-0000-4000-8000-000000000201')->>'state'='queued','queue explicit test');
select public.fixture_push_assert(public.atlas_person_push_test_self_v1(:'device','a7890000-0000-4000-8000-000000000201')->>'state'='queued','idempotent request');
select public.fixture_push_error(format('select public.atlas_person_push_test_self_v1(%L,%L)',:'device','a7890000-0000-4000-8000-000000000202'),'54000');
select public.fixture_push_error('select public.atlas_person_push_test_claim_service_v1(''a7890000-0000-4000-8000-000000000201'',''a7890000-0000-4000-8000-000000000001'')','42501');
reset session authorization;

set session authorization fixture_push_other;
select public.fixture_push_assert(public.atlas_person_push_setup_self_v1()->'devices'='[]'::jsonb,'other device undisclosed');
select public.fixture_push_error('select public.atlas_person_push_register_self_v1(''https://web.push.apple.com/fixture-one'',repeat(''A'',87),repeat(''B'',22))','42501');
select public.fixture_push_error(format('select public.atlas_person_push_revoke_self_v1(%L)',:'device'),'42501');
select public.fixture_push_error(format('select public.atlas_person_push_test_self_v1(%L,%L)',:'device','a7890000-0000-4000-8000-000000000201'),'42501');
select public.fixture_push_error('select public.atlas_person_push_test_status_self_v1(''a7890000-0000-4000-8000-000000000201'')','42501');
reset session authorization;
set session authorization fixture_push_unbound;
select public.fixture_push_error('select public.atlas_person_push_setup_self_v1()','42501');
reset session authorization;
set session authorization anon;
select public.fixture_push_error('select public.atlas_person_push_setup_self_v1()','42501');
reset session authorization;

set session authorization service_role;
select public.fixture_push_assert(public.atlas_person_push_test_claim_service_v1('a7890000-0000-4000-8000-000000000201','a7890000-0000-4000-8000-000000000002') is null,'wrong account claim');
select public.atlas_person_push_test_claim_service_v1('a7890000-0000-4000-8000-000000000201','a7890000-0000-4000-8000-000000000001')->>'leaseId' as lease \gset
select public.fixture_push_assert(public.atlas_person_push_test_claim_service_v1('a7890000-0000-4000-8000-000000000201','a7890000-0000-4000-8000-000000000001') is null,'duplicate claim');
select public.fixture_push_assert(not public.atlas_person_push_test_finish_service_v1('a7890000-0000-4000-8000-000000000201',gen_random_uuid(),201),'incorrect lease');
select public.fixture_push_assert(public.atlas_person_push_test_finish_service_v1('a7890000-0000-4000-8000-000000000201',:'lease',201),'provider receipt');
select public.fixture_push_assert(not public.atlas_person_push_test_finish_service_v1('a7890000-0000-4000-8000-000000000201',:'lease',201),'duplicate receipt');
reset session authorization;
set session authorization fixture_push_owner;
select public.fixture_push_assert(public.atlas_person_push_test_status_self_v1('a7890000-0000-4000-8000-000000000201')->>'state'='accepted','own provider receipt');
reset session authorization;
update atlas.person_push_test_requests_v1 set created_at=now()-interval '2 minutes' where id='a7890000-0000-4000-8000-000000000201';
set session authorization fixture_push_owner;
select public.fixture_push_assert(public.atlas_person_push_test_self_v1(:'device','a7890000-0000-4000-8000-000000000202')->>'state'='queued','second test');
select public.fixture_push_assert(public.atlas_person_push_revoke_self_v1(:'device')->>'active'='false','revoke own device');
select public.fixture_push_assert(public.atlas_person_push_test_status_self_v1('a7890000-0000-4000-8000-000000000202')->>'state'='cancelled','queued request cancelled');
select public.fixture_push_error('select public.atlas_person_push_register_self_v1(''https://web.push.apple.com/fixture-one'',repeat(''A'',87),repeat(''B'',22))','42501');
reset session authorization;
set session authorization service_role;
select public.fixture_push_assert(public.atlas_person_push_test_claim_service_v1('a7890000-0000-4000-8000-000000000202','a7890000-0000-4000-8000-000000000001') is null,'revoked claim');
reset session authorization;
-- Verify legacy sentinel rows, not merely absence of foreign keys.
select public.fixture_push_assert((select array_agg(id) from atlas.push_subscriptions)=array[1]
 and (select array_agg(id) from atlas.notification_outbox)=array[1]
 and (select array_agg(id) from atlas.notification_deliveries)=array[1]
 and (select array_agg(id) from atlas.task_notification_moments)=array[1],'legacy rows unchanged');
select 'PASS isolated SQL role lifecycle; NOT signed GoTrue or current-schema acceptance' as evidence;
