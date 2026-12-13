-- Held shared structural candidate; not a generated migration or authorization to apply.
-- No real Person or grant rows. Canonical Person remains in reality.
begin;
create schema neim;
revoke all on schema neim from public, anon, authenticated, service_role;

create table neim.musician_self_grants (
 person_entity_id uuid primary key references reality.entities(id) on delete restrict,
 initial_revision uuid not null default pg_catalog.gen_random_uuid(),
 granted_at timestamptz not null default now(),
 revoked_at timestamptz,
 check(revoked_at is null or revoked_at >= granted_at)
);
create table neim.musician_snapshots (
 person_entity_id uuid primary key references neim.musician_self_grants(person_entity_id) on delete restrict,
 revision uuid not null default pg_catalog.gen_random_uuid(),
 snapshot jsonb not null,
 updated_at timestamptz not null default now()
);
alter table neim.musician_self_grants enable row level security;
alter table neim.musician_snapshots enable row level security;
revoke all on all tables in schema neim from public, anon, authenticated, service_role;

-- Call only from the two bounded definer RPCs. JWT authority comes from the
-- verified Data API session, never request arguments or editable user metadata.
create function neim.current_person_v1() returns uuid
language plpgsql stable set search_path = '' as $fn$
declare
 c jsonb := auth.jwt();
 u uuid;
 s uuid;
 person uuid;
 n bigint;
 client constant uuid := '46736096-d646-4936-85c6-d42319de4589';
begin
 begin
  u := auth.uid();
  s := (c->>'session_id')::uuid;
  if c->>'role' is distinct from 'authenticated' or
     c->>'client_id' is distinct from client::text or
     c->>'iss' is distinct from 'https://zirqkouammpwxlqfbsvf.supabase.co/auth/v1' or
     c->>'aud' is distinct from 'authenticated' or
     jsonb_typeof(c->'exp') is distinct from 'number' or
     (c->>'exp')::numeric <= extract(epoch from now()) or u is null or s is null then
   raise insufficient_privilege using message='Neim access denied';
  end if;
 exception when invalid_text_representation or numeric_value_out_of_range then
  raise insufficient_privilege using message='Neim access denied';
 end;
 select count(*), (array_agg(b.person_entity_id))[1] into n,person
 from auth.sessions ss
 join auth.users au on au.id=ss.user_id and au.deleted_at is null and not au.is_anonymous
   and (au.banned_until is null or au.banned_until<=now())
 join auth.oauth_clients oc on oc.id=ss.oauth_client_id and oc.deleted_at is null
   and oc.client_type::text='public' and oc.token_endpoint_auth_method='none'
 join reality.auth_person_bindings b on b.auth_user_id=ss.user_id
   and b.binding_state='active' and b.retired_at is null
 join reality.entities e on e.id=b.person_entity_id and e.entity_kind='person' and e.identity_state='canonical'
 where ss.id=s and ss.user_id=u and ss.oauth_client_id=client
   and (ss.not_after is null or ss.not_after>now());
 if n<>1 or person is null then raise insufficient_privilege using message='Neim access denied'; end if;
 return person;
end
$fn$;

create function neim.normalize_snapshot_v1(p jsonb) returns jsonb
language plpgsql immutable set search_path = '' as $fn$
declare k text; v jsonb; m jsonb; marks jsonb;
begin
 if jsonb_typeof(p) is distinct from 'object' or octet_length(p::text)>65536 then
  raise invalid_parameter_value using message='Invalid musician snapshot';
 end if;
 if not (p ?& array['version','instrument','instruments','practiceMarks']) or
   (select count(*) from jsonb_object_keys(p))<>4 or
   p->'version' is distinct from '1'::jsonb or
   jsonb_typeof(p->'instruments') is distinct from 'object' or
   jsonb_typeof(p->'practiceMarks') is distinct from 'array' then
  raise invalid_parameter_value using message='Invalid musician snapshot';
 end if;
 if (select count(*) from jsonb_object_keys(p->'instruments'))>64 or jsonb_array_length(p->'practiceMarks')>500 or
    (p->'instrument' <> 'null'::jsonb and
      (jsonb_typeof(p->'instrument') is distinct from 'string' or not (p->'instruments' ? (p->>'instrument')))) then
  raise invalid_parameter_value using message='Invalid musician snapshot';
 end if;
 for k,v in select * from jsonb_each(p->'instruments') loop
  if char_length(k) not between 1 and 80 or k ~ '[[:cntrl:]]|^[[:space:]]|[[:space:]]$' or
      k in ('__proto__','constructor','prototype') or jsonb_typeof(v) is distinct from 'object' then
   raise invalid_parameter_value using message='Invalid instrument setup';
  end if;
  if (select count(*) from jsonb_object_keys(v))<>3 or not (v ?& array['part','guide','speed']) or
     jsonb_typeof(v->'part') is distinct from 'string' or v->>'part' not in ('melody','both','chords','harmony') or
     jsonb_typeof(v->'guide') is distinct from 'boolean' or jsonb_typeof(v->'speed') is distinct from 'number' or
     (v->>'speed')::numeric not in (.5,.6,.7,.8,.9,1,1.1,1.2,1.3,1.4,1.5) then
   raise invalid_parameter_value using message='Invalid instrument setup';
  end if;
 end loop;
 for m in select value from jsonb_array_elements(p->'practiceMarks') loop
  if jsonb_typeof(m) is distinct from 'string' or (m #>> '{}') !~ '^[a-z0-9][a-z0-9_-]{0,63}:[1-9][0-9]{0,8}:(0|[1-9][0-9]{0,5})$' then
   raise invalid_parameter_value using message='Invalid practice mark';
  end if;
 end loop;
 select coalesce(jsonb_agg(mark order by mark),'[]'::jsonb) into marks
 from (select distinct value #>> '{}' as mark from jsonb_array_elements(p->'practiceMarks')) q;
 return jsonb_build_object('version',1,'instrument',p->'instrument','instruments',p->'instruments','practiceMarks',marks);
end
$fn$;

-- Read is side-effect-free, including first access. Empty revision belongs to grant.
create function public.neim_musician_self_read_v1() returns jsonb
language plpgsql stable security definer set search_path = '' as $fn$
declare person uuid := neim.current_person_v1(); result jsonb;
begin
 select jsonb_build_object('revision',coalesce(s.revision,g.initial_revision),
   'snapshot',coalesce(s.snapshot,'{"version":1,"instrument":null,"instruments":{},"practiceMarks":[]}'::jsonb))
 into result from neim.musician_self_grants g left join neim.musician_snapshots s using(person_entity_id)
 where g.person_entity_id=person and g.revoked_at is null;
 if result is null then raise insufficient_privilege using message='Neim access denied'; end if;
 return result;
end
$fn$;

-- Lock grant for all writes, including first insert. No last-write-wins or replay.
create function public.neim_musician_self_compare_and_set_v1(p_expected_revision uuid,p_snapshot jsonb)
returns jsonb language plpgsql volatile security definer set search_path = '' as $fn$
declare person uuid := neim.current_person_v1(); initial uuid; current_revision uuid; normalized jsonb; new_revision uuid;
begin
 select g.initial_revision into initial from neim.musician_self_grants g
 where g.person_entity_id=person and g.revoked_at is null for update;
 if not found or neim.current_person_v1() is distinct from person then
  raise insufficient_privilege using message='Neim access denied';
 end if;
 select s.revision into current_revision from neim.musician_snapshots s where s.person_entity_id=person;
 current_revision:=coalesce(current_revision,initial);
 if p_expected_revision is distinct from current_revision then
  raise sqlstate 'PT409' using message='Musician revision conflict';
 end if;
 normalized:=neim.normalize_snapshot_v1(p_snapshot);
 new_revision:=pg_catalog.gen_random_uuid();
 insert into neim.musician_snapshots(person_entity_id,revision,snapshot)
 values(person,new_revision,normalized)
 on conflict(person_entity_id) do update set revision=excluded.revision,snapshot=excluded.snapshot,updated_at=now();
 return jsonb_build_object('revision',new_revision,'snapshot',normalized);
end
$fn$;
revoke all on all functions in schema neim from public,anon,authenticated,service_role;
revoke all on function public.neim_musician_self_read_v1() from public,anon,authenticated,service_role;
revoke all on function public.neim_musician_self_compare_and_set_v1(uuid,jsonb) from public,anon,authenticated,service_role;
grant execute on function public.neim_musician_self_read_v1() to authenticated;
grant execute on function public.neim_musician_self_compare_and_set_v1(uuid,jsonb) to authenticated;
commit;
