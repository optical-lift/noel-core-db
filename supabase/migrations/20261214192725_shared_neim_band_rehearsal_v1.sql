-- Held: preserve installed transport, distinguish signed Band rooms from guest rooms.
begin;
create table neim.band_rehearsals(
 room_id uuid primary key references neim.rehearsal_rooms(id) on delete cascade,
 band_id uuid not null unique references neim.bands(id),
 host_membership uuid not null references neim.band_memberships(id),
 host_musician_scope uuid not null
);
create table neim.band_rehearsal_assignments(
 room_id uuid not null references neim.band_rehearsals(room_id) on delete cascade,
 slot_id text not null, membership_id uuid not null references neim.band_memberships(id),
 member_session uuid, member_scope uuid,
 primary key(room_id,slot_id),unique(room_id,membership_id),
 foreign key(room_id,slot_id) references neim.rehearsal_slots(room_id,slot_id) on delete cascade,
 check((member_session is null)=(member_scope is null))
);
alter table neim.band_rehearsals enable row level security;
alter table neim.band_rehearsal_assignments enable row level security;
revoke all on neim.band_rehearsals,neim.band_rehearsal_assignments from public,anon,authenticated,service_role;
alter function public.neim_rehearsal_v1(jsonb,text) set schema neim;
alter function neim.neim_rehearsal_v1(jsonb,text) rename to rehearsal_operation_core_v1;
revoke all on function neim.rehearsal_operation_core_v1(jsonb,text) from public,anon,authenticated,service_role;
create function public.neim_rehearsal_v1(p_request jsonb,p_token text default null) returns jsonb
language plpgsql volatile security definer set search_path='' as $fn$
declare h bytea; code text;
begin
 if coalesce(p_token,'') ~ '^[a-f0-9]{64}$' then
  h:=neim.rehearsal_hash_v1(p_token);
  if exists(select 1 from neim.band_rehearsals b join neim.rehearsal_rooms r on r.id=b.room_id where r.leader_hash=h)
   or exists(select 1 from neim.band_rehearsals b join neim.rehearsal_slots s on s.room_id=b.room_id where s.member_hash=h) then
   return jsonb_build_object('status',401);
  end if;
 end if;
 if p_request->>'op'='join' then
  code:=upper(regexp_replace(coalesce(p_request->>'code',''),'[- ]','','g'));
  if code ~ '^[23456789ABCDEFGHJKLMNPQRSTUVWXYZ]{10}$' and exists(select 1 from neim.band_rehearsals b join neim.rehearsal_slots s on s.room_id=b.room_id where s.invite_hash=neim.rehearsal_hash_v1(code)) then return jsonb_build_object('status',401);end if;
 end if;
 return neim.rehearsal_operation_core_v1(p_request,p_token);
end
$fn$;
revoke all on function public.neim_rehearsal_v1(jsonb,text) from public,anon,authenticated,service_role;
grant execute on function public.neim_rehearsal_v1(jsonb,text) to anon,authenticated;
create function public.neim_band_rehearsal_v1(p_request jsonb,p_token text default null) returns jsonb
language plpgsql volatile security definer set search_path='' as $fn$
declare person uuid;sess uuid;own_scope uuid;op text:=p_request->>'op';bid uuid;
 b neim.bands%rowtype;m neim.band_memberships%rowtype;br neim.band_rehearsals%rowtype;
 r neim.rehearsal_rooms%rowtype;s neim.rehearsal_slots%rowtype;a neim.band_rehearsal_assignments%rowtype;
 h bytea;t numeric;secret text;result jsonb;p jsonb;members jsonb:='[]';item jsonb;
 member_id uuid;member_ids uuid[]:='{}';canonical_name text;allowed text[];assignment_map jsonb;
begin
 if jsonb_typeof(p_request) is distinct from 'object' or octet_length(p_request::text)>32768 then return jsonb_build_object('status',400);end if;
 allowed:=case op when 'discover' then array['op','band'] when 'create' then array['op','band','plan','assignments']
 when 'join' then array['op','band'] when 'read' then array['op','band'] when 'leave' then array['op','band'] when 'end' then array['op','band']
 when 'revoke' then array['op','band','member'] when 'transport' then array['op','band','action','seq','position','tempo','repeat','start','end'] end;
 if allowed is null or exists(select 1 from jsonb_object_keys(p_request) k where not(k=any(allowed))) then return jsonb_build_object('status',400);end if;
 begin person:=neim.current_person_v1();sess:=(auth.jwt()->>'session_id')::uuid;exception when insufficient_privilege or invalid_text_representation then return jsonb_build_object('status',401);end;
 begin bid:=(p_request->>'band')::uuid;exception when invalid_text_representation then return jsonb_build_object('status',400);end;
 select g.initial_revision into own_scope from neim.musician_self_grants g where g.person_entity_id=person and g.revoked_at is null for share;
 if not found then return jsonb_build_object('status',403);end if;
 select * into b from neim.bands q where q.id=bid and q.archived_at is null for update;
 if not found then return jsonb_build_object('status',403);end if;
 select * into m from neim.band_memberships q where q.band_id=b.id and q.person_entity_id=person and q.ended_at is null;
 if not found then return jsonb_build_object('status',403);end if;
 begin if neim.current_person_v1() is distinct from person then return jsonb_build_object('status',401);end if;exception when insufficient_privilege then return jsonb_build_object('status',401);end;
 if op in ('discover','create','join') and p_token is not null then return jsonb_build_object('status',400);end if;
 select * into br from neim.band_rehearsals q where q.band_id=b.id;
 t:=extract(epoch from clock_timestamp())*1000;
 if op='create' then
  if exists(select 1 from neim.band_rehearsals q join neim.rehearsal_rooms rr on rr.id=q.room_id where q.band_id=b.id and rr.expires_ms>t) then return jsonb_build_object('status',409);end if;
  begin
   p:=neim.rehearsal_plan_v1(p_request->'plan');assignment_map:=p_request->'assignments';
   if jsonb_typeof(assignment_map) is distinct from 'object' or (select count(*) from jsonb_object_keys(assignment_map))<>jsonb_array_length(p->'members') then return jsonb_build_object('status',400);end if;
   for item in select value from jsonb_array_elements(p->'members') loop
    member_id:=(assignment_map->>(item->>'id'))::uuid;
    if member_id is null or member_id=any(member_ids) then return jsonb_build_object('status',400);end if;
    select e.display_name into canonical_name from neim.band_memberships mm join reality.entities e on e.id=mm.person_entity_id and e.identity_state='canonical' and e.entity_kind='person'
      join neim.musician_self_grants g on g.person_entity_id=mm.person_entity_id and g.revoked_at is null where mm.id=member_id and mm.band_id=b.id and mm.ended_at is null;
    if not found then return jsonb_build_object('status',403);end if;
    members:=members||jsonb_build_array(item||jsonb_build_object('name',case when char_length(btrim(canonical_name)) between 1 and 120 and canonical_name !~ '[[:cntrl:]]' then left(btrim(canonical_name),60) else 'Musician' end));member_ids:=array_append(member_ids,member_id);
   end loop;
  exception when invalid_parameter_value or invalid_text_representation or numeric_value_out_of_range then return jsonb_build_object('status',400);end;
  result:=neim.rehearsal_operation_core_v1(jsonb_build_object('op','create','plan',p||jsonb_build_object('members',members)),null);
  if result->>'status'<>'200' then return result;end if;
  insert into neim.band_rehearsals(room_id,band_id,host_membership,host_musician_scope) values((result->'view'->>'room')::uuid,b.id,m.id,own_scope) returning * into br;
  for item in select value from jsonb_array_elements(members) loop
   insert into neim.band_rehearsal_assignments(room_id,slot_id,membership_id) values(br.room_id,item->>'id',(assignment_map->>(item->>'id'))::uuid);
  end loop;
  return result;
 end if;
 if br.room_id is null then
  if op='discover' then return jsonb_build_object('status',200,'active',false);end if;
  return jsonb_build_object('status',401);
 end if;
 select rr.* into r from neim.rehearsal_rooms rr
 join neim.rehearsal_host_grants hg on hg.person_entity_id=rr.host_person and hg.scope=rr.host_scope and hg.revoked_at is null
 join neim.band_memberships hm on hm.id=br.host_membership and hm.band_id=b.id and hm.person_entity_id=rr.host_person and hm.ended_at is null
 join neim.musician_self_grants mg on mg.person_entity_id=rr.host_person and mg.initial_revision=br.host_musician_scope and mg.revoked_at is null
 where rr.id=br.room_id and rr.expires_ms>t for share of hg;
 if not found then
  if op='discover' then return jsonb_build_object('status',200,'active',false);end if;
  return jsonb_build_object('status',401);
 end if;
 select * into r from neim.rehearsal_rooms rr where rr.id=br.room_id for update;
 if not found or r.expires_ms<=extract(epoch from clock_timestamp())*1000 then return jsonb_build_object('status',401);end if;
 select * into a from neim.band_rehearsal_assignments q where q.room_id=r.id and q.membership_id=m.id;
 if op='discover' then
  if a.slot_id is null or r.host_person=person then return jsonb_build_object('status',200,'active',false);end if;
  select * into s from neim.rehearsal_slots q where q.room_id=r.id and q.slot_id=a.slot_id;
  return jsonb_build_object('status',200,'active',true,'score',jsonb_build_object('id',r.plan->'id','revision',r.plan->'revision','duration',r.plan->'duration'),'member',s.member,'expires',r.expires_ms,'joined',s.member_hash is not null);
 end if;
 if op='join' then
  if a.slot_id is null or r.host_person=person then return jsonb_build_object('status',403);end if;
  select * into s from neim.rehearsal_slots q where q.room_id=r.id and q.slot_id=a.slot_id for update;
  if s.member_hash is not null then return jsonb_build_object('status',409);end if;
  secret:=neim.rehearsal_token_v1();
  update neim.rehearsal_slots q set member_hash=neim.rehearsal_hash_v1(secret),invite_hash=null,invite_expiry_ms=null where q.room_id=r.id and q.slot_id=a.slot_id;
  update neim.band_rehearsal_assignments q set member_session=sess,member_scope=own_scope where q.room_id=r.id and q.slot_id=a.slot_id;
  result:=neim.rehearsal_operation_core_v1('{"op":"read"}'::jsonb,secret);
  if result->>'status'<>'200' then raise insufficient_privilege;end if;
  return result||jsonb_build_object('token',secret);
 end if;
 if coalesce(p_token,'') !~ '^[a-f0-9]{64}$' then return jsonb_build_object('status',401);end if;
 h:=neim.rehearsal_hash_v1(p_token);
 if r.leader_hash=h then
  if r.host_person is distinct from person or r.host_session is distinct from sess or op='leave' then return jsonb_build_object('status',401);end if;
  result:=neim.rehearsal_operation_core_v1(p_request-'band',p_token);
  if op='revoke' and result->>'status'='200' then update neim.band_rehearsal_assignments q set member_session=null,member_scope=null where q.room_id=r.id and q.slot_id=p_request->>'member';end if;
  return result;
 end if;
 if a.slot_id is null or a.member_session is distinct from sess or a.member_scope is distinct from own_scope then return jsonb_build_object('status',401);end if;
 select * into s from neim.rehearsal_slots q where q.room_id=r.id and q.slot_id=a.slot_id and q.member_hash=h;
 if not found then return jsonb_build_object('status',401);end if;
 if op not in ('read','leave') then return jsonb_build_object('status',403);end if;
 result:=neim.rehearsal_operation_core_v1(p_request-'band',p_token);
 if op='leave' and result->>'status'='200' then update neim.band_rehearsal_assignments q set member_session=null,member_scope=null where q.room_id=r.id and q.slot_id=a.slot_id;end if;
 return result;
end
$fn$;
revoke all on function public.neim_band_rehearsal_v1(jsonb,text) from public,anon,authenticated,service_role;
grant execute on function public.neim_band_rehearsal_v1(jsonb,text) to authenticated;
commit;
