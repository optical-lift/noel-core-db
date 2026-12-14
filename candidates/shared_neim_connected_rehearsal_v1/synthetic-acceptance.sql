\set ON_ERROR_STOP on
-- Only fictional existing canonical Person fixture; host grant separate from musician self grant.
insert into neim.rehearsal_host_grants(person_entity_id) values('30000000-0000-4000-8000-000000000001');
select public.fixture_claims(1,1);
set role authenticated;
select public.neim_rehearsal_v1('{"op":"create","plan":{"id":"silent","revision":2,"tempo":1,"countIn":false,"beat":true,"members":[{"id":"m1","name":"Fixture trumpet","instrument":"B♭ trumpet","part":"melody","guide":true},{"id":"m2","name":"Fixture piano","instrument":"Piano","part":"both","guide":true}],"displays":["m1"],"overrides":{"melody":25}}}') as created \gset
select (:'created'::jsonb->>'token') as leader \gset
select public.neim_rehearsal_v1('{"op":"invite","member":"m2"}',:'leader') as issued \gset
select (:'issued'::jsonb->>'code') as invite \gset
reset role;
select set_config('request.jwt.claims','{"role":"anon"}',false);
set role anon;
select public.neim_rehearsal_v1(jsonb_build_object('op','join','code',:'invite')) as joined \gset
select (:'joined'::jsonb->>'token') as guest \gset
select public.neim_rehearsal_v1(jsonb_build_object('op','join','code',:'invite')) as replay \gset
select public.neim_rehearsal_v1('{"op":"transport","seq":0,"action":"play"}',:'guest') as denied \gset
select public.neim_rehearsal_v1('{"op":"read"}',:'leader') as stolen \gset
reset role;
select public.fixture_claims(2,2);
set role authenticated;
select public.neim_rehearsal_v1('{"op":"read"}',:'leader') as wrong_person \gset
select public.neim_rehearsal_v1('{"op":"create","plan":{}}') as no_grant \gset
reset role;
insert into auth.sessions(id,user_id,oauth_client_id,not_after) values('20000000-0000-4000-8000-000000000006','10000000-0000-4000-8000-000000000001','46736096-d646-4936-85c6-d42319de4589',now()+interval '1 hour');
select public.fixture_claims(1,6);
set role authenticated;
select public.neim_rehearsal_v1('{"op":"read"}',:'leader') as wrong_session \gset
reset role;
select public.fixture_claims(1,1);
set role authenticated;
select public.neim_rehearsal_v1('{"op":"transport","seq":0,"action":"repeat","repeat":"phrase"}',:'leader') as phrase \gset
select public.neim_rehearsal_v1('{"op":"transport","seq":1,"action":"play"}',:'leader') as played \gset
select public.neim_rehearsal_v1('{"op":"transport","seq":1,"action":"pause"}',:'leader') as stale \gset
reset role;
-- Simulated lease loss in disposable fixture, no sleep and no real sessions.
update neim.rehearsal_rooms set last_leader_ms=extract(epoch from clock_timestamp())*1000-3000;
select set_config('request.jwt.claims','{"role":"anon"}',false);
set role anon;
select public.neim_rehearsal_v1('{"op":"read"}',:'guest') as held \gset
reset role;
select public.fixture_claims(1,1);
set role authenticated;
select public.neim_rehearsal_v1('{"op":"revoke","member":"m2"}',:'leader') as revoked \gset
reset role;
select set_config('request.jwt.claims','{"role":"anon"}',false);
set role anon;
select public.neim_rehearsal_v1('{"op":"read"}',:'guest') as revoked_read \gset
reset role;
select public.fixture_claims(1,1);
set role authenticated;
select public.neim_rehearsal_v1('{"op":"invite","member":"m2"}',:'leader') as issued2 \gset
select (:'issued2'::jsonb->>'code') as invite2 \gset
reset role;
update neim.rehearsal_slots set invite_expiry_ms=0 where slot_id='m2';
select set_config('request.jwt.claims','{"role":"anon"}',false);
set role anon;
select public.neim_rehearsal_v1(jsonb_build_object('op','join','code',:'invite2')) as expired \gset
reset role;
-- Revocation and regrant rotate scope; old room cannot reactivate.
update neim.rehearsal_host_grants set revoked_at=now();
update neim.rehearsal_host_grants set revoked_at=null;
select public.fixture_claims(1,1);
set role authenticated;
select public.neim_rehearsal_v1('{"op":"read"}',:'leader') as old_scope \gset
reset role;
select coalesce(((:'created'::jsonb->>'status')::int=200),false) as ok \gset
\if :ok
 \echo PASS lifecycle assertion 1
\else
 \echo FAIL lifecycle assertion 1
 select 1/0;
\endif
select coalesce(((:'created'::jsonb#>>'{view,plan,levels,melody}')::int=25),false) as ok \gset
\if :ok
 \echo PASS lifecycle assertion 2
\else
 \echo FAIL lifecycle assertion 2
 select 1/0;
\endif
select coalesce(((:'joined'::jsonb#>>'{view,member,id}')='m2'),false) as ok \gset
\if :ok
 \echo PASS lifecycle assertion 3
\else
 \echo FAIL lifecycle assertion 3
 select 1/0;
\endif
select coalesce((not (:'joined'::jsonb->'view' ? 'plan')),false) as ok \gset
\if :ok
 \echo PASS lifecycle assertion 4
\else
 \echo FAIL lifecycle assertion 4
 select 1/0;
\endif
select coalesce((not (:'joined'::jsonb->'view' ? 'slots')),false) as ok \gset
\if :ok
 \echo PASS lifecycle assertion 5
\else
 \echo FAIL lifecycle assertion 5
 select 1/0;
\endif
select coalesce(((:'replay'::jsonb->>'status')::int=401),false) as ok \gset
\if :ok
 \echo PASS lifecycle assertion 6
\else
 \echo FAIL lifecycle assertion 6
 select 1/0;
\endif
select coalesce(((:'denied'::jsonb->>'status')::int=403),false) as ok \gset
\if :ok
 \echo PASS lifecycle assertion 7
\else
 \echo FAIL lifecycle assertion 7
 select 1/0;
\endif
select coalesce(((:'stolen'::jsonb->>'status')::int=401),false) as ok \gset
\if :ok
 \echo PASS lifecycle assertion 8
\else
 \echo FAIL lifecycle assertion 8
 select 1/0;
\endif
select coalesce(((:'wrong_person'::jsonb->>'status')::int=401),false) as ok \gset
\if :ok
 \echo PASS lifecycle assertion 9
\else
 \echo FAIL lifecycle assertion 9
 select 1/0;
\endif
select coalesce(((:'no_grant'::jsonb->>'status')::int=403),false) as ok \gset
\if :ok
 \echo PASS lifecycle assertion 10
\else
 \echo FAIL lifecycle assertion 10
 select 1/0;
\endif
select coalesce(((:'phrase'::jsonb#>>'{view,transport,end}')::numeric=4.8),false) as ok \gset
\if :ok
 \echo PASS lifecycle assertion 11
\else
 \echo FAIL lifecycle assertion 11
 select 1/0;
\endif
select coalesce(((:'played'::jsonb#>>'{view,transport,running}')::boolean),false) as ok \gset
\if :ok
 \echo PASS lifecycle assertion 12
\else
 \echo FAIL lifecycle assertion 12
 select 1/0;
\endif
select coalesce(((:'stale'::jsonb->>'status')::int=409),false) as ok \gset
\if :ok
 \echo PASS lifecycle assertion 13
\else
 \echo FAIL lifecycle assertion 13
 select 1/0;
\endif
select coalesce((not (:'held'::jsonb#>>'{view,transport,running}')::boolean),false) as ok \gset
\if :ok
 \echo PASS lifecycle assertion 14
\else
 \echo FAIL lifecycle assertion 14
 select 1/0;
\endif
select coalesce(((:'revoked'::jsonb->>'status')::int=200),false) as ok \gset
\if :ok
 \echo PASS lifecycle assertion 15
\else
 \echo FAIL lifecycle assertion 15
 select 1/0;
\endif
select coalesce(((:'revoked_read'::jsonb->>'status')::int=401),false) as ok \gset
\if :ok
 \echo PASS lifecycle assertion 16
\else
 \echo FAIL lifecycle assertion 16
 select 1/0;
\endif
select coalesce(((:'expired'::jsonb->>'status')::int=401),false) as ok \gset
\if :ok
 \echo PASS lifecycle assertion 17
\else
 \echo FAIL lifecycle assertion 17
 select 1/0;
\endif
select coalesce(((:'old_scope'::jsonb->>'status')::int=401),false) as ok \gset
\if :ok
 \echo PASS lifecycle assertion 18
\else
 \echo FAIL lifecycle assertion 18
 select 1/0;
\endif
select coalesce((:'wrong_session'::jsonb->>'status')::int=401,false) as ok \gset
\if :ok
 \echo PASS distinct verified session denied
\else
 \echo FAIL distinct verified session denied
 select 1/0;
\endif
\echo PASS connected rehearsal durable authority lifecycle
do $fn$ begin
 if has_table_privilege('anon','neim.rehearsal_rooms','select') or has_table_privilege('authenticated','neim.rehearsal_slots','select') or has_table_privilege('service_role','neim.rehearsal_host_grants','update') or has_function_privilege('anon','neim.rehearsal_token_v1()','execute') or has_function_privilege('service_role','public.neim_rehearsal_v1(jsonb,text)','execute') then raise exception 'Unexpected direct authority';end if;
 if not has_function_privilege('anon','public.neim_rehearsal_v1(jsonb,text)','execute') then raise exception 'Missing scoped guest membrane';end if;
end $fn$;

-- Private expiry cleanup removes abandoned rooms and all slot secrets through FK cascade.
update neim.rehearsal_rooms set expires_ms=0;
do $fn$
declare removed integer;
begin
 removed:=neim.rehearsal_purge_expired_v1();
 if removed<>1 then raise exception 'Expiry cleanup removed % rooms, expected 1',removed;end if;
 if exists(select 1 from neim.rehearsal_rooms) then raise exception 'Expired room remains';end if;
 if exists(select 1 from neim.rehearsal_slots) then raise exception 'Expired slot remains';end if;
 if has_function_privilege('anon','neim.rehearsal_purge_expired_v1()','execute') or has_function_privilege('authenticated','neim.rehearsal_purge_expired_v1()','execute') or has_function_privilege('service_role','neim.rehearsal_purge_expired_v1()','execute') then raise exception 'Unexpected cleanup authority';end if;
end $fn$;
\echo PASS private expiry cleanup and slot cascade
