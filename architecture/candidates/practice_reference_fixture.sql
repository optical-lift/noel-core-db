-- Isolated fictional PostgreSQL fixture ONLY. Never run against a shared database.
create role anon nologin;
create role authenticated nologin;
create role service_role nologin;
create schema auth;
create schema atlas;
create table auth.users(id uuid primary key);
insert into auth.users values ('00000000-0000-4000-8000-000000000001'),('00000000-0000-4000-8000-000000000002');
-- Deliberately mocked identity functions; not signed-session acceptance.
create function atlas.require_private_carrier_signed_user_v1() returns uuid language plpgsql as $$
begin
 if nullif(current_setting('fixture.user',true),'') is null then raise exception 'unsigned' using errcode='42501'; end if;
 return current_setting('fixture.user')::uuid;
end $$;
create function atlas.current_person_id_v1() returns uuid language sql as $$
 select nullif(current_setting('fixture.person',true),'')::uuid
$$;
