-- Held standing musical association; does not grant live host authority or change personal practice.
begin;
create table neim.bands (
 id uuid primary key default pg_catalog.gen_random_uuid(),
 owner_person uuid not null references reality.entities(id) on delete restrict,
 name text not null check(char_length(name) between 1 and 80 and name !~ '[[:cntrl:]]'),
 created_at timestamptz not null default now(), archived_at timestamptz
);
create table neim.band_memberships (
 id uuid primary key default pg_catalog.gen_random_uuid(),
 band_id uuid not null references neim.bands(id) on delete restrict,
 person_entity_id uuid not null references reality.entities(id) on delete restrict,
 accepted_at timestamptz not null default now(), ended_at timestamptz,
 check(ended_at is null or ended_at>=accepted_at)
);
create unique index neim_band_active_membership_uq on neim.band_memberships(band_id,person_entity_id) where ended_at is null;
create index neim_band_person_idx on neim.band_memberships(person_entity_id) where ended_at is null;
create table neim.band_invitations (
 id uuid primary key default pg_catalog.gen_random_uuid(),
 band_id uuid not null references neim.bands(id) on delete restrict,
 token_hash bytea not null unique,
 created_at timestamptz not null default now(), expires_at timestamptz not null,
 revoked_at timestamptz, redeemed_at timestamptz,
 redeemed_membership uuid references neim.band_memberships(id) on delete restrict,
 check(expires_at>created_at),check((redeemed_at is null)=(redeemed_membership is null)),
 check(revoked_at is null or redeemed_at is null)
);
create index neim_band_invite_band_idx on neim.band_invitations(band_id);
alter table neim.bands enable row level security;
alter table neim.band_memberships enable row level security;
alter table neim.band_invitations enable row level security;
revoke all on neim.bands,neim.band_memberships,neim.band_invitations from public,anon,authenticated,service_role;

create function public.neim_band_v1(p_request jsonb) returns jsonb
language plpgsql volatile security definer set search_path='' as $fn$
declare
 person uuid:=neim.current_person_v1(); op text:=p_request->>'op'; allowed text[];
 band_id uuid; member_id uuid; invitation_id uuid; band neim.bands%rowtype;
 invitation neim.band_invitations%rowtype; membership neim.band_memberships%rowtype;
 band_name text; secret text; digest bytea; t timestamptz; result jsonb;
begin
 if jsonb_typeof(p_request) is distinct from 'object' or octet_length(p_request::text)>2048 then raise invalid_parameter_value;end if;
 allowed:=case op when 'list' then array['op'] when 'create' then array['op','name']
 when 'accept' then array['op','token'] when 'read' then array['op','band']
 when 'invite' then array['op','band'] when 'leave' then array['op','band']
 when 'archive' then array['op','band'] when 'remove' then array['op','band','member']
 when 'revoke_invite' then array['op','band','invitation'] end;
 if allowed is null or exists(select 1 from jsonb_object_keys(p_request) k where not(k=any(allowed))) then raise invalid_parameter_value;end if;
 -- Serialize create and prevent an active grant from being revoked during mutation.
 if op in ('create','accept') then
  perform 1 from neim.musician_self_grants g where g.person_entity_id=person and g.revoked_at is null for update;
 else
  perform 1 from neim.musician_self_grants g where g.person_entity_id=person and g.revoked_at is null for share;
 end if;
 if not found or neim.current_person_v1() is distinct from person then raise insufficient_privilege;end if;
 t:=clock_timestamp();
 if op='list' then
  select coalesce(jsonb_agg(jsonb_build_object('id',b.id,'name',b.name,'owner',b.owner_person=person) order by b.name,b.id),'[]'::jsonb) into result
  from neim.band_memberships m join neim.bands b on b.id=m.band_id where m.person_entity_id=person and m.ended_at is null and b.archived_at is null;
  return jsonb_build_object('bands',result);
 end if;
 if op='create' then
  if jsonb_typeof(p_request->'name') is distinct from 'string' then raise invalid_parameter_value;end if;
  band_name:=btrim(p_request->>'name');
  if char_length(band_name) not between 1 and 80 or band_name ~ '[[:cntrl:]]' then raise invalid_parameter_value;end if;
  if (select count(*) from neim.bands b where b.owner_person=person and b.archived_at is null)>=20 or (select count(*) from neim.band_memberships m join neim.bands b on b.id=m.band_id where m.person_entity_id=person and m.ended_at is null and b.archived_at is null)>=100 then raise invalid_parameter_value;end if;
  insert into neim.bands(owner_person,name) values(person,band_name) returning * into band;
  insert into neim.band_memberships(band_id,person_entity_id) values(band.id,person);
  return jsonb_build_object('id',band.id,'name',band.name,'owner',true);
 end if;
 if op='accept' then
  secret:=p_request->>'token';
  if coalesce(secret,'') !~ '^[a-f0-9]{64}$' then raise insufficient_privilege;end if;
  digest:=pg_catalog.sha256(pg_catalog.convert_to(secret,'UTF8'));
  select i.band_id into band_id from neim.band_invitations i where i.token_hash=digest;
  if not found then raise insufficient_privilege;end if;
 else
  band_id:=(p_request->>'band')::uuid;
 end if;
 -- All changes to a given band share the same lock order, including accept vs revoke.
 select * into band from neim.bands b where b.id=band_id and b.archived_at is null for update;
 if not found then raise insufficient_privilege;end if;
 t:=clock_timestamp();
 if op='accept' then
  select * into invitation from neim.band_invitations i where i.band_id=band.id and i.token_hash=digest and i.revoked_at is null and i.redeemed_at is null and i.expires_at>t for update;
  if not found or exists(select 1 from neim.band_memberships m where m.band_id=band.id and m.person_entity_id=person and m.ended_at is null) then raise insufficient_privilege;end if;
  if (select count(*) from neim.band_memberships m where m.band_id=band.id and m.ended_at is null)>=12 then raise invalid_parameter_value;end if;
  if (select count(*) from neim.band_memberships m join neim.bands b on b.id=m.band_id where m.person_entity_id=person and m.ended_at is null and b.archived_at is null)>=100 then raise invalid_parameter_value;end if;
  insert into neim.band_memberships(band_id,person_entity_id) values(band.id,person) returning * into membership;
  update neim.band_invitations i set redeemed_at=t,redeemed_membership=membership.id where i.id=invitation.id;
  return jsonb_build_object('id',band.id,'name',band.name,'owner',false);
 end if;
 select * into membership from neim.band_memberships m where m.band_id=band.id and m.person_entity_id=person and m.ended_at is null;
 if not found then raise insufficient_privilege;end if;
 if op='read' then
  select coalesce(jsonb_agg(jsonb_build_object('id',m.id,'name',case when char_length(btrim(e.display_name)) between 1 and 120 and e.display_name !~ '[[:cntrl:]]' then btrim(e.display_name) else 'Musician' end,'owner',m.person_entity_id=band.owner_person,'self',m.person_entity_id=person) order by m.accepted_at,m.id),'[]'::jsonb) into result
  from neim.band_memberships m join reality.entities e on e.id=m.person_entity_id and e.entity_kind='person' and e.identity_state='canonical'
  join neim.musician_self_grants g on g.person_entity_id=m.person_entity_id and g.revoked_at is null
  where m.band_id=band.id and m.ended_at is null;
  return jsonb_build_object('id',band.id,'name',band.name,'owner',band.owner_person=person,'members',result) ||
   case when band.owner_person=person then jsonb_build_object('invitations',
    (select coalesce(jsonb_agg(jsonb_build_object('id',i.id,'expiresAt',i.expires_at) order by i.created_at),'[]'::jsonb) from neim.band_invitations i where i.band_id=band.id and i.revoked_at is null and i.redeemed_at is null and i.expires_at>t)) else '{}'::jsonb end;
 end if;
 if op='leave' then
  if band.owner_person=person then raise insufficient_privilege;end if;
  update neim.band_memberships m set ended_at=t where m.id=membership.id;
  return jsonb_build_object('left',true);
 end if;
 if band.owner_person is distinct from person then raise insufficient_privilege;end if;
 if op='invite' then
  if (select count(*) from neim.band_invitations i where i.band_id=band.id and i.revoked_at is null and i.redeemed_at is null and i.expires_at>t)>=12 or (select count(*) from neim.band_invitations i where i.band_id=band.id and i.created_at>t-interval '1 day')>=24 then raise invalid_parameter_value;end if;
  secret:=replace(pg_catalog.gen_random_uuid()::text||pg_catalog.gen_random_uuid()::text,'-','');
  insert into neim.band_invitations(band_id,token_hash,expires_at) values(band.id,pg_catalog.sha256(pg_catalog.convert_to(secret,'UTF8')),t+interval '7 days') returning * into invitation;
  return jsonb_build_object('id',invitation.id,'token',secret,'expiresAt',invitation.expires_at);
 elsif op='revoke_invite' then
  invitation_id:=(p_request->>'invitation')::uuid;
  update neim.band_invitations i set revoked_at=t where i.id=invitation_id and i.band_id=band.id and i.revoked_at is null and i.redeemed_at is null;
  if not found then raise insufficient_privilege;end if;
  return jsonb_build_object('revoked',true);
 elsif op='remove' then
  member_id:=(p_request->>'member')::uuid;
  update neim.band_memberships m set ended_at=t where m.id=member_id and m.band_id=band.id and m.person_entity_id<>person and m.ended_at is null;
  if not found then raise insufficient_privilege;end if;
  return jsonb_build_object('removed',true);
 elsif op='archive' then
  update neim.bands b set archived_at=t where b.id=band.id;
  update neim.band_memberships m set ended_at=t where m.band_id=band.id and m.ended_at is null;
  update neim.band_invitations i set revoked_at=t where i.band_id=band.id and i.revoked_at is null and i.redeemed_at is null;
  return jsonb_build_object('archived',true);
 end if;
 raise invalid_parameter_value;
end
$fn$;
revoke all on function public.neim_band_v1(jsonb) from public,anon,authenticated,service_role;
grant execute on function public.neim_band_v1(jsonb) to authenticated;
commit;
