-- Extend the existing isolated assignment fixture only; NOT a signed Auth proof.
create schema auth;
create table auth.users(id uuid primary key);
insert into auth.users select auth_user_id from reality.auth_person_bindings;
alter table reality.auth_person_bindings add column id uuid default gen_random_uuid() primary key;
create function auth.uid() returns uuid language sql stable as $f$
select nullif(current_setting('fixture.user',true),'')::uuid
$f$;
create function atlas.person_push_require_self_v1() returns uuid language plpgsql stable security definer set search_path=pg_catalog as $f$
declare v_person uuid;
begin
select person_entity_id into v_person from reality.auth_person_bindings where auth_user_id=auth.uid() and binding_state='active' and retired_at is null;
if v_person is null then raise insufficient_privilege; end if;
return v_person;
end; $f$;
revoke all on function atlas.person_push_require_self_v1() from public,anon,authenticated,service_role;
