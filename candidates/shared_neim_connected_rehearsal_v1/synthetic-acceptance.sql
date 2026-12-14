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
select public.fixture_claims(1,1);
set role authenticated;
select public.neim_rehearsal_v1('{"op":"transport","seq":0,"action":"repeat","repeat":"phrase"}',:'leader') as phrase \gset
select public.neim_rehearsal_v1('{"op":"transport","seq":1,"action":"play"}',:'leader') as played \gset
select public.neim_rehearsal_v1('{"op":"transport","seq":1,"action":"pause"}',:'leader') as stale \gset
reset role;
-- Simulated lease loss in disposable fixture, no sleep and no real sessions.
update neim.rehearsal_rooms set last_leader_ms=extract(epoch from clock_timestamp())*1000-3000;
set role anon;
select public.neim_rehearsal_v1('{"op":"read"}',:'guest') as held \gset
reset role;
set role authenticated;
select public.neim_rehearsal_v1('{"op":"revoke","member":"m2"}',:'leader') as revoked \gset
reset role;
set role anon;
select public.neim_rehearsal_v1('{"op":"read"}',:'guest') as revoked_read \gset
reset role;
select public.fixture_claims(1,1);
set role authenticated;
select public.neim_rehearsal_v1('{"op":"invite","member":"m2"}',:'leader') as issued2 \gset
select (:'issued2'::jsonb->>'code') as invite2 \gset
reset role;
update neim.rehearsal_slots set invite_expiry_ms=0 where slot_id='m2';
set role anon;
select public.neim_rehearsal_v1(jsonb_build_object('op','join','code',:'invite2')) as expired \gset
reset role;
-- Revocation and regrant rotate scope; old room cannot reactivate.
update neim.rehearsal_host_grants set revoked_at=now();
update neim.rehearsal_host_grants set revoked_at=null;
set role authenticated;
select public.neim_rehearsal_v1('{"op":"read"}',:'leader') as old_scope \gset
reset role;
select
 (:'created'::jsonb->>'status')::int=200
 and (:'created'::jsonb#>>'{view,plan,levels,melody}')::int=25
 and (:'joined'::jsonb#>>'{view,member,id}')='m2'
 and not (:'joined'::jsonb->'view' ? 'plan')
 and not (:'joined'::jsonb->'view' ? 'slots')
 and (:'replay'::jsonb->>'status')::int=401
 and (:'denied'::jsonb->>'status')::int=403
 and (:'stolen'::jsonb->>'status')::int=401
 and (:'wrong_person'::jsonb->>'status')::int=401
 and (:'no_grant'::jsonb->>'status')::int=403
 and (:'phrase'::jsonb#>>'{view,transport,end}')::numeric=4.8
 and (:'played'::jsonb#>>'{view,transport,running}')::boolean
 and (:'stale'::jsonb->>'status')::int=409
 and not (:'held'::jsonb#>>'{view,transport,running}')::boolean
 and (:'revoked'::jsonb->>'status')::int=200
 and (:'revoked_read'::jsonb->>'status')::int=401
 and (:'expired'::jsonb->>'status')::int=401
 and (:'old_scope'::jsonb->>'status')::int=401 as ok \gset
\if :ok
 \echo PASS connected rehearsal durable authority lifecycle
\else
 \echo FAIL connected rehearsal durable authority lifecycle
 select 1/0;
\endif
do $fn$ begin
 if has_table_privilege('anon','neim.rehearsal_rooms','select') or has_table_privilege('authenticated','neim.rehearsal_slots','select') or has_table_privilege('service_role','neim.rehearsal_host_grants','update') or has_function_privilege('anon','neim.rehearsal_token_v1()','execute') or has_function_privilege('service_role','public.neim_rehearsal_v1(jsonb,text)','execute') then raise exception 'Unexpected direct authority';end if;
 if not has_function_privilege('anon','public.neim_rehearsal_v1(jsonb,text)','execute') then raise exception 'Missing scoped guest membrane';end if;
end $fn$;
