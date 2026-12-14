-- Source-owned dated Band occurrence, separate from ephemeral playback and Atlas Task completion.
begin;
create table neim.band_scheduled_rehearsals(
 id uuid primary key default gen_random_uuid(),
 band_id uuid not null references neim.bands(id),
 host_membership uuid not null references neim.band_memberships(id),
 host_musician_scope uuid not null,
 host_rehearsal_scope uuid not null,
 starts_at timestamptz not null,
 duration_minutes integer not null check(duration_minutes between 5 and 240),
 zone text not null check(char_length(zone) between 1 and 80),
 request_id uuid not null,
 created_at timestamptz not null default now(),
 canceled_at timestamptz,
 unique(host_membership,request_id),
 check(canceled_at is null or canceled_at>=created_at)
);
create index neim_band_scheduled_time_idx on neim.band_scheduled_rehearsals(band_id,starts_at);
create table neim.band_scheduled_participants(
 occurrence_id uuid not null references neim.band_scheduled_rehearsals(id),
 membership_id uuid not null references neim.band_memberships(id),
 response text not null default 'pending' check(response in ('pending','accepted','declined')),
 responded_at timestamptz,
 primary key(occurrence_id,membership_id),
 check((response='pending')=(responded_at is null))
);
alter table neim.band_scheduled_rehearsals enable row level security;
alter table neim.band_scheduled_participants enable row level security;
revoke all on neim.band_scheduled_rehearsals,neim.band_scheduled_participants from public,anon,authenticated,service_role;

create function public.neim_band_schedule_v1(p_request jsonb) returns jsonb
language plpgsql volatile security definer set search_path='' as $fn$
declare
 person uuid; op text:=p_request->>'op'; allowed text[];
 bid uuid; sid uuid; rid uuid; starts timestamptz; minutes integer; z text; answer text;
 b neim.bands%rowtype; m neim.band_memberships%rowtype; s neim.band_scheduled_rehearsals%rowtype;
 own_scope uuid; host_scope uuid; t timestamptz; result jsonb;
begin
 if jsonb_typeof(p_request) is distinct from 'object' or octet_length(p_request::text)>2048 then raise invalid_parameter_value;end if;
 allowed:=case op when 'list' then array['op','band']
 when 'schedule' then array['op','band','startsAt','durationMinutes','zone','requestId']
 when 'respond' then array['op','band','occurrence','response']
 when 'cancel' then array['op','band','occurrence'] end;
 if allowed is null or exists(select 1 from jsonb_object_keys(p_request) k where not(k=any(allowed))) then raise invalid_parameter_value;end if;
 person:=neim.current_person_v1();
 select g.initial_revision into own_scope from neim.musician_self_grants g where g.person_entity_id=person and g.revoked_at is null for share;
 if not found then raise insufficient_privilege;end if;
 bid:=(p_request->>'band')::uuid;
 select * into b from neim.bands q where q.id=bid and q.archived_at is null for update;
 if not found then raise insufficient_privilege;end if;
 select * into m from neim.band_memberships q where q.band_id=b.id and q.person_entity_id=person and q.ended_at is null;
 if not found or neim.current_person_v1() is distinct from person then raise insufficient_privilege;end if;
 t:=clock_timestamp();
 if op='schedule' then
  select g.scope into host_scope from neim.rehearsal_host_grants g where g.person_entity_id=person and g.revoked_at is null for share;
  if not found then raise insufficient_privilege;end if;
  if coalesce(p_request->>'startsAt','') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}([.][0-9]{1,3})?(Z|[+-][0-9]{2}:[0-9]{2})$' or jsonb_typeof(p_request->'durationMinutes') is distinct from 'number' or coalesce(p_request->>'durationMinutes','') !~ '^[0-9]{1,3}$' then raise invalid_parameter_value;end if;
  starts:=(p_request->>'startsAt')::timestamptz;minutes:=(p_request->>'durationMinutes')::integer;z:=p_request->>'zone';rid:=(p_request->>'requestId')::uuid;
  if rid is null or minutes not between 5 and 240 or z is null or not exists(select 1 from pg_timezone_names where name=z) then raise invalid_parameter_value;end if;
  select * into s from neim.band_scheduled_rehearsals q where q.host_membership=m.id and q.request_id=rid;
  if found then
   if s.starts_at is distinct from starts or s.duration_minutes is distinct from minutes or s.zone is distinct from z or s.host_musician_scope is distinct from own_scope or s.host_rehearsal_scope is distinct from host_scope then raise invalid_parameter_value;end if;
   return jsonb_build_object('id',s.id,'canceled',s.canceled_at is not null);
  end if;
  if starts<=t or starts>t+interval '366 days' then raise invalid_parameter_value;end if;
  if (select count(*) from neim.band_scheduled_rehearsals q where q.band_id=b.id and q.canceled_at is null and q.starts_at>t)>=50 or (select count(*) from neim.band_scheduled_rehearsals q where q.band_id=b.id and q.created_at>t-interval '1 day')>=50 then raise invalid_parameter_value;end if;
  -- This is an invitation, not an assertion of the members' availability.
  insert into neim.band_scheduled_rehearsals(band_id,host_membership,host_musician_scope,host_rehearsal_scope,starts_at,duration_minutes,zone,request_id)
  values(b.id,m.id,own_scope,host_scope,starts,minutes,z,rid) returning * into s;
  insert into neim.band_scheduled_participants(occurrence_id,membership_id,response,responded_at)
  select s.id,q.id,case when q.id=m.id then 'accepted' else 'pending' end,case when q.id=m.id then t else null end
  from neim.band_memberships q join neim.musician_self_grants g on g.person_entity_id=q.person_entity_id and g.revoked_at is null
  where q.band_id=b.id and q.ended_at is null;
  return jsonb_build_object('id',s.id,'canceled',false);
 end if;
 if op='list' then
  select coalesce(jsonb_agg(v.item order by v.starts_at,v.id),'[]'::jsonb) into result from (
   select q.id,q.starts_at,jsonb_build_object('id',q.id,'startsAt',q.starts_at,'durationMinutes',q.duration_minutes,'zone',q.zone,'host',q.host_membership=m.id,'response',p.response,
   'canceled',q.canceled_at is not null,'participants',case when q.host_membership=m.id then (
     select coalesce(jsonb_agg(jsonb_build_object('membership',pm.id,'name',case when char_length(btrim(e.display_name)) between 1 and 120 and e.display_name !~ '[[:cntrl:]]' then btrim(e.display_name) else 'Musician' end,'response',pp.response) order by pm.accepted_at,pm.id),'[]'::jsonb)
     from neim.band_scheduled_participants pp join neim.band_memberships pm on pm.id=pp.membership_id and pm.band_id=b.id and pm.ended_at is null
     join reality.entities e on e.id=pm.person_entity_id and e.entity_kind='person' and e.identity_state='canonical'
     join neim.musician_self_grants pg on pg.person_entity_id=pm.person_entity_id and pg.revoked_at is null
     where pp.occurrence_id=q.id
   ) else null end,'hostAvailable',exists(select 1 from neim.band_memberships hm join neim.musician_self_grants mg on mg.person_entity_id=hm.person_entity_id and mg.initial_revision=q.host_musician_scope and mg.revoked_at is null join neim.rehearsal_host_grants hg on hg.person_entity_id=hm.person_entity_id and hg.scope=q.host_rehearsal_scope and hg.revoked_at is null where hm.id=q.host_membership and hm.band_id=b.id and hm.ended_at is null)) item
   from neim.band_scheduled_rehearsals q join neim.band_scheduled_participants p on p.occurrence_id=q.id and p.membership_id=m.id
   where q.band_id=b.id and q.starts_at+make_interval(mins=>q.duration_minutes)>t-interval '1 day'
   order by q.starts_at,q.id limit 100
  ) v;
  return jsonb_build_object('band',b.id,'canSchedule',exists(select 1 from neim.rehearsal_host_grants g where g.person_entity_id=person and g.revoked_at is null),'occurrences',result);
 end if;
 sid:=(p_request->>'occurrence')::uuid;
 select * into s from neim.band_scheduled_rehearsals q where q.id=sid and q.band_id=b.id for update;
 if not found or not exists(select 1 from neim.band_scheduled_participants p where p.occurrence_id=s.id and p.membership_id=m.id) then raise insufficient_privilege;end if;
 if op='cancel' then
  if s.host_membership is distinct from m.id or s.host_musician_scope is distinct from own_scope then raise insufficient_privilege;end if;
  -- Original organizer may withdraw its invitation, even if hosting was subsequently revoked.
  update neim.band_scheduled_rehearsals q set canceled_at=t where q.id=s.id and q.canceled_at is null;
  return jsonb_build_object('id',s.id,'canceled',true);
 end if;
 answer:=p_request->>'response';
 if s.canceled_at is not null or s.starts_at<=t or s.host_membership=m.id or answer is null or answer not in ('accepted','declined') then raise invalid_parameter_value;end if;
 update neim.band_scheduled_participants p set response=answer,responded_at=t where p.occurrence_id=s.id and p.membership_id=m.id and p.response is distinct from answer;
 return jsonb_build_object('id',s.id,'response',answer);
end
$fn$;
revoke all on function public.neim_band_schedule_v1(jsonb) from public,anon,authenticated,service_role;
grant execute on function public.neim_band_schedule_v1(jsonb) to authenticated;
commit;
