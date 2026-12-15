-- Disposable PG16 only. Deliberately minimal source-dependency fixture.
-- Native SQL session identities stand in for the Auth boundary here.
-- This is NOT a GoTrue, JWT, or current-production-schema proof.
create role anon nologin;
create role authenticated nologin;
create role service_role nologin;
create role fixture_push_owner nologin in role authenticated;
create role fixture_push_other nologin in role authenticated;
create role fixture_push_unbound nologin in role authenticated;
create schema auth;
create schema reality;
create schema atlas;
create table auth.users(id uuid primary key);
create table reality.entities(id uuid primary key,entity_kind text not null,identity_state text not null);
create table reality.auth_person_bindings(auth_user_id uuid references auth.users,person_entity_id uuid references reality.entities,binding_state text not null,retired_at timestamptz);
create function auth.uid() returns uuid language sql stable set search_path=pg_catalog as $f$
 select case session_user
 when 'fixture_push_owner' then 'a7890000-0000-4000-8000-000000000001'::uuid
 when 'fixture_push_other' then 'a7890000-0000-4000-8000-000000000002'::uuid
 when 'fixture_push_unbound' then 'a7890000-0000-4000-8000-000000000003'::uuid
 else null end
$f$;
create function atlas.current_person_id_v1() returns uuid language sql stable security definer set search_path=pg_catalog as $f$
 select b.person_entity_id from reality.auth_person_bindings b join reality.entities e on e.id=b.person_entity_id
 where b.auth_user_id=auth.uid() and b.binding_state='active' and b.retired_at is null
 and e.entity_kind='person' and e.identity_state='canonical'
$f$;
create table atlas.web_push_settings(singleton boolean primary key check(singleton),vapid_subject text not null,vapid_public_key text not null,vapid_private_key text not null,dispatch_token text not null,dispatcher_url text not null);
insert into atlas.web_push_settings values(true,'mailto:fixture@example.invalid','synthetic-public','synthetic-private','synthetic-token','https://example.invalid/no-delivery');
insert into auth.users values('a7890000-0000-4000-8000-000000000001'),('a7890000-0000-4000-8000-000000000002'),('a7890000-0000-4000-8000-000000000003');
insert into reality.entities values('a7890000-0000-4000-8000-000000000101','person','canonical'),('a7890000-0000-4000-8000-000000000102','person','canonical');
insert into reality.auth_person_bindings values
 ('a7890000-0000-4000-8000-000000000001','a7890000-0000-4000-8000-000000000101','active',null),
 ('a7890000-0000-4000-8000-000000000002','a7890000-0000-4000-8000-000000000102','active',null);
-- Guard rails: the candidate must not need or write any legacy operational table.
create table atlas.push_subscriptions(id integer primary key);
create table atlas.notification_outbox(id integer primary key);
create table atlas.notification_deliveries(id integer primary key);
create table atlas.task_notification_moments(id integer primary key);
insert into atlas.push_subscriptions values(1);
insert into atlas.notification_outbox values(1);
insert into atlas.notification_deliveries values(1);
insert into atlas.task_notification_moments values(1);
grant usage on schema public to anon,authenticated,service_role;
