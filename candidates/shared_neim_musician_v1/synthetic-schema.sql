-- Synthetic standalone PostgreSQL fixture ONLY. Never run on Supabase/production.
create role anon nologin;
create role authenticated nologin;
create role service_role nologin;
create schema auth;
create schema reality;
create table auth.users(id uuid primary key,deleted_at timestamptz,banned_until timestamptz,is_anonymous boolean not null default false);
create table auth.oauth_clients(id uuid primary key,deleted_at timestamptz,client_type text,token_endpoint_auth_method text);
create table auth.sessions(id uuid primary key,user_id uuid references auth.users,oauth_client_id uuid references auth.oauth_clients,not_after timestamptz);
create table reality.entities(id uuid primary key,entity_kind text,identity_state text);
create table reality.auth_person_bindings(id uuid primary key default gen_random_uuid(),auth_user_id uuid,person_entity_id uuid,binding_state text,retired_at timestamptz);
create function auth.jwt() returns jsonb language sql stable as $$select coalesce(nullif(current_setting('request.jwt.claims',true),''),'{}')::jsonb$$;
create function auth.uid() returns uuid language sql stable as $$select (auth.jwt()->>'sub')::uuid$$;
insert into auth.oauth_clients values('46736096-d646-4936-85c6-d42319de4589',null,'public','none'),('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',null,'public','none');
insert into auth.users(id) values('10000000-0000-4000-8000-000000000001'),('10000000-0000-4000-8000-000000000002'),('10000000-0000-4000-8000-000000000003');
insert into auth.sessions values
 ('20000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000001','46736096-d646-4936-85c6-d42319de4589',now()+interval '1 hour'),
 ('20000000-0000-4000-8000-000000000002','10000000-0000-4000-8000-000000000002','46736096-d646-4936-85c6-d42319de4589',now()+interval '1 hour'),
 ('20000000-0000-4000-8000-000000000003','10000000-0000-4000-8000-000000000003','46736096-d646-4936-85c6-d42319de4589',now()+interval '1 hour'),
 ('20000000-0000-4000-8000-000000000004','10000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',now()+interval '1 hour'),
 ('20000000-0000-4000-8000-000000000005','10000000-0000-4000-8000-000000000001','46736096-d646-4936-85c6-d42319de4589',now()-interval '1 hour');
insert into reality.entities values('30000000-0000-4000-8000-000000000001','person','canonical'),('30000000-0000-4000-8000-000000000002','person','canonical'),('30000000-0000-4000-8000-000000000003','person','canonical');
insert into reality.auth_person_bindings(auth_user_id,person_entity_id,binding_state)
 select ('10000000-0000-4000-8000-00000000000'||i)::uuid,('30000000-0000-4000-8000-00000000000'||i)::uuid,'active' from generate_series(1,3)i;
-- This helper simulates verified PostgREST request claims ONLY in the disposable test.
create function public.fixture_claims(u int,s int,client text default '46736096-d646-4936-85c6-d42319de4589') returns text language sql as $$
 select set_config('request.jwt.claims',jsonb_build_object('sub','10000000-0000-4000-8000-00000000000'||u,'session_id','20000000-0000-4000-8000-00000000000'||s,'client_id',client,'iss','https://zirqkouammpwxlqfbsvf.supabase.co/auth/v1','role','authenticated','aud','authenticated','exp',extract(epoch from now()+interval '1 hour'))::text,false)
$$;
