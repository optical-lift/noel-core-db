-- Held structural source only. No Person, host grant, room or live migration is installed.
begin;
create table neim.rehearsal_host_grants (
 person_entity_id uuid primary key references reality.entities(id) on delete restrict,
 scope uuid not null default pg_catalog.gen_random_uuid(),
 granted_at timestamptz not null default now(),
 revoked_at timestamptz,
 check(revoked_at is null or revoked_at>=granted_at)
);
create function neim.rehearsal_grant_guard_v1() returns trigger language plpgsql set search_path='' as $fn$
begin
 if new.person_entity_id is distinct from old.person_entity_id then raise invalid_parameter_value; end if;
 if old.revoked_at is not null and new.revoked_at is null then new.scope:=pg_catalog.gen_random_uuid();
 elsif new.scope is distinct from old.scope then raise invalid_parameter_value; end if;
 return new;
end
$fn$;
create trigger rehearsal_grant_guard_v1 before update on neim.rehearsal_host_grants for each row execute function neim.rehearsal_grant_guard_v1();
create table neim.rehearsal_rooms (
 id uuid primary key default pg_catalog.gen_random_uuid(),
 host_person uuid not null references neim.rehearsal_host_grants(person_entity_id) on delete restrict,
 host_scope uuid not null,
 host_session uuid not null,
 leader_hash bytea not null unique,
 plan jsonb not null,
 transport jsonb not null,
 last_leader_ms numeric not null,
 expires_ms numeric not null
);
create index rehearsal_rooms_host_idx on neim.rehearsal_rooms(host_person);
create index rehearsal_rooms_expiry_idx on neim.rehearsal_rooms(expires_ms);
create table neim.rehearsal_slots (
 room_id uuid not null references neim.rehearsal_rooms(id) on delete cascade,
 slot_id text not null,
 member jsonb not null,
 invite_hash bytea unique,
 invite_expiry_ms numeric,
 member_hash bytea unique,
 primary key(room_id,slot_id),
 check((invite_hash is null)=(invite_expiry_ms is null)),
 check(invite_hash is null or member_hash is null)
);
-- A global bounded anonymous join budget, independent of caller-supplied network identity.
create table neim.rehearsal_join_budget (singleton boolean primary key check(singleton), bucket bigint not null, attempts integer not null check(attempts>=0));
alter table neim.rehearsal_host_grants enable row level security;
alter table neim.rehearsal_rooms enable row level security;
alter table neim.rehearsal_slots enable row level security;
alter table neim.rehearsal_join_budget enable row level security;
revoke all on neim.rehearsal_host_grants,neim.rehearsal_rooms,neim.rehearsal_slots,neim.rehearsal_join_budget from public,anon,authenticated,service_role;

-- Owner/scheduler-only maintenance. No caller-selected cutoff or public grant.
create function neim.rehearsal_purge_expired_v1() returns integer
language plpgsql volatile set search_path='' as $fn$
declare t numeric:=extract(epoch from clock_timestamp())*1000; n integer;
begin
 delete from neim.rehearsal_rooms q where q.expires_ms<=t;
 get diagnostics n=row_count;
 update neim.rehearsal_slots q set invite_hash=null,invite_expiry_ms=null where q.invite_expiry_ms<=t;
 return n;
end
$fn$;
revoke all on function neim.rehearsal_purge_expired_v1() from public,anon,authenticated,service_role;

-- Source-backed immutable prepared catalog; derived from Neim 1814378205c15ac5fb3d54c8f65a0a9af0d64df9 src/music.js.
-- Not a writable music library. New score revisions require a separately reviewed contract.
create function neim.rehearsal_score_v1(p_id text,p_revision integer) returns jsonb language sql immutable set search_path='' as $fn$
 select case when p_revision=2 then case p_id
  when 'silent' then '{"id":"silent","revision":2,"title":"Silent Night","key":"C","meter":"6/8","duration":28.8,"bars":[0,2.4,4.8,7.2,9.6,12,14.4,16.8,19.2,21.6,24,26.4,28.8],"countMs":2400}'::jsonb
  when 'away' then '{"id":"away","revision":2,"title":"Away in a Manger","key":"F","meter":"3/4","duration":28.8,"bars":[0,0.6,2.4,4.2,6,7.8,9.6,11.4,13.2,15,16.8,18.6,20.4,22.2,24,25.8,27.6,28.8],"countMs":1800}'::jsonb
  when 'faithful' then '{"id":"faithful","revision":2,"title":"O Come, All Ye Faithful","key":"G","meter":"4/4","duration":40,"bars":[0,0.5,2.5,4.5,6.5,8.5,10.5,12.5,14.5,16.5,18.5,20.5,22.5,24.5,26.5,28.5,30.5,32.5,34.5,36.5,38.5,40],"countMs":2000}'::jsonb
  when 'joy' then '{"id":"joy","revision":2,"title":"Joy to the World","key":"C","meter":"2/4","duration":28.5,"bars":[0,1.5,3,4.5,6,7.5,9,10.5,12,13.5,15,16.5,18,19.5,21,22.5,24,25.5,27,28.5],"countMs":1500}'::jsonb
 end end
$fn$;
create function neim.rehearsal_hash_v1(s text) returns bytea language sql immutable strict set search_path='' as $fn$
 select pg_catalog.sha256(pg_catalog.convert_to(s,'UTF8'))
$fn$;
create function neim.rehearsal_token_v1() returns text language sql volatile set search_path='' as $fn$
 select replace(pg_catalog.gen_random_uuid()::text||pg_catalog.gen_random_uuid()::text,'-','')
$fn$;
create function neim.rehearsal_code_v1() returns text language plpgsql volatile set search_path='' as $fn$
declare s text:=''; alphabet constant text:='23456789ABCDEFGHJKLMNPQRSTUVWXYZ';
begin
 for i in 1..10 loop s:=s||substr(alphabet,1+get_byte(uuid_send(pg_catalog.gen_random_uuid()),0)%32,1);end loop;return s;
end
$fn$;
create function neim.rehearsal_tempo_v1(v jsonb) returns boolean language sql immutable set search_path='' as $fn$
 select case when jsonb_typeof(v)='number' then (v::text)::numeric in (.5,.6,.7,.8,.9,1,1.1,1.2,1.3,1.4,1.5) else false end
$fn$;
-- Reconstruct the roster from admitted fields, never store arbitrary caller JSON.
create function neim.rehearsal_plan_v1(p jsonb) returns jsonb language plpgsql immutable set search_path='' as $fn$
declare score jsonb; m jsonb; members jsonb:='[]'; ids text[]:='{}'; humans text[]:='{}'; displays text[]:='{}'; k text; v jsonb; manual jsonb:='{}'; levels jsonb:='{}'; backing jsonb:='{}'; occupied jsonb:='[]'; roles text[]; d text;
begin
 if jsonb_typeof(p) is distinct from 'object' or octet_length(p::text)>20000 or jsonb_typeof(p->'revision') is distinct from 'number' or (p->>'revision')::numeric<>2 or not neim.rehearsal_tempo_v1(p->'tempo') or jsonb_typeof(p->'members') is distinct from 'array' or jsonb_typeof(p->'displays') is distinct from 'array' or jsonb_typeof(p->'overrides') is distinct from 'object' or jsonb_typeof(p->'countIn') is distinct from 'boolean' or jsonb_typeof(p->'beat') is distinct from 'boolean' then raise invalid_parameter_value;end if;
 score:=neim.rehearsal_score_v1(p->>'id',2);
 if score is null or jsonb_array_length(p->'members') not between 1 and 12 or jsonb_array_length(p->'displays')>2 then raise invalid_parameter_value;end if;
 for m in select value from jsonb_array_elements(p->'members') loop
  roles:=case m->>'instrument' when 'B♭ trumpet' then array['melody','harmony'] when 'Concert flute' then array['melody','harmony'] when 'Piano' then array['melody','piano','both','harmony'] when 'Guitar · standard tuning' then array['melody','guitar','harmony'] when 'Voice' then array['melody','harmony'] when 'Bass' then array['bass'] when 'Concert pitch' then array['melody','harmony'] when 'Concert pitch / other' then array['melody','harmony'] else array[]::text[] end;
  if jsonb_typeof(m) is distinct from 'object' or coalesce(m->>'id','') !~ '^m[1-9][0-9]{0,5}$' or m->>'id'=any(ids) or jsonb_typeof(m->'name') is distinct from 'string' or char_length(btrim(m->>'name')) not between 1 and 60 or m->>'name' ~ '[[:cntrl:]]' or not coalesce(m->>'part'=any(roles),false) or jsonb_typeof(m->'guide') is distinct from 'boolean' or (m ? 'easy' and jsonb_typeof(m->'easy') is distinct from 'boolean') or (m ? 'focus' and coalesce(m->>'focus','') not in ('both','left')) then raise invalid_parameter_value; end if;
  ids:=array_append(ids,m->>'id');
  if m->>'part'='both' then humans:=humans||array['melody','piano'];elsif m->>'part'<>'harmony' then humans:=array_append(humans,m->>'part');end if;
  members:=members||jsonb_build_array(jsonb_build_object('id',m->>'id','name',btrim(m->>'name'),'instrument',m->>'instrument','part',m->>'part','guide',m->'guide','easy',coalesce(m->'easy','false'::jsonb),'focus',coalesce(m->>'focus','both')));
 end loop;
 for v in select value from jsonb_array_elements(p->'displays') loop
  d:=v#>>'{}';if jsonb_typeof(v) is distinct from 'string' or not coalesce(d=any(ids),false) or d=any(displays) then raise invalid_parameter_value;end if;displays:=array_append(displays,d);
 end loop;
 for k,v in select * from jsonb_each(p->'overrides') loop
  if k not in ('melody','piano','guitar','bass') or jsonb_typeof(v) is distinct from 'number' then raise invalid_parameter_value;end if;
  if (v::text)::numeric not between 0 and 100 or trunc((v::text)::numeric)<>(v::text)::numeric then raise invalid_parameter_value;end if;manual:=manual||jsonb_build_object(k,v);
 end loop;
 foreach k in array array['melody','piano','guitar','bass'] loop
  if k=any(humans) then occupied:=occupied||to_jsonb(k);end if;
  backing:=backing||jsonb_build_object(k,not(k=any(humans)));
  levels:=levels||jsonb_build_object(k,coalesce(manual->k,to_jsonb(case when k=any(humans) then 0 else 100 end)));
 end loop;
 return (score-'bars'-'countMs')||jsonb_build_object('members',members,'tempo',p->'tempo','human',occupied,'backing',backing,'levels',levels,'overrides',manual,'displays',to_jsonb(displays),'countIn',p->'countIn','beat',p->'beat');
end
$fn$;
create function neim.rehearsal_position_v1(s jsonb,t numeric) returns numeric language plpgsql immutable set search_path='' as $fn$
declare a numeric:=(s->>'start')::numeric;b numeric:=(s->>'end')::numeric;x numeric:=(s->>'position')::numeric;
begin
 if (s->>'running')::boolean then x:=x+greatest(0,t-(s->>'at')::numeric)/1000*(s->>'tempo')::numeric;if (s->>'loop')::boolean and x>=b then return a+mod(x-a,b-a);end if;end if;
 return least(b,greatest(a,x));
end
$fn$;
create function neim.rehearsal_view_v1(r neim.rehearsal_rooms,member_id text,t numeric) returns jsonb language plpgsql stable set search_path='' as $fn$
declare base jsonb; extras jsonb;
begin
 base:=jsonb_build_object('room',r.id,'role',case when member_id is null then 'leader' else 'member' end,'score',jsonb_build_object('id',r.plan->'id','revision',r.plan->'revision','duration',r.plan->'duration'),'transport',r.transport,'serverNow',t,'expires',r.expires_ms);
 if member_id is null then select coalesce(jsonb_agg(jsonb_build_object('id',s.slot_id,'joined',s.member_hash is not null) order by s.slot_id),'[]'::jsonb) into extras from neim.rehearsal_slots s where s.room_id=r.id;return base||jsonb_build_object('plan',r.plan,'slots',extras);end if;
 select s.member into extras from neim.rehearsal_slots s where s.room_id=r.id and s.slot_id=member_id;
 return base||jsonb_build_object('member',extras);
end
$fn$;

-- This one bounded definer is the only public membrane. No raw table access.
-- Leader requires the verified existing Neim OAuth Person AND its separately granted host scope,
-- the original Auth session, and the room secret. Guests have only a single-slot capability.
-- Return explicit expected denials (not exceptions) so the anonymous attempt budget commits.
create function public.neim_rehearsal_v1(p_request jsonb,p_token text default null) returns jsonb language plpgsql volatile security definer set search_path='' as $fn$
declare op text:=p_request->>'op';action text:=p_request->>'action';t numeric; r neim.rehearsal_rooms%rowtype; sl neim.rehearsal_slots%rowtype; host neim.rehearsal_host_grants%rowtype; person uuid; sess uuid; secret text; h bytea; code text; slot text; is_leader boolean:=false; p jsonb; s jsonb; n jsonb; score jsonb; x numeric; a numeric; b numeric; anchor numeric; count_ms numeric; bucket_id bigint; attempts_count integer; kind text; member jsonb;
begin
 if jsonb_typeof(p_request) is distinct from 'object' or octet_length(p_request::text)>32768 or op is null then return jsonb_build_object('status',400);end if;
 t:=extract(epoch from clock_timestamp())*1000;
 if op='create' then
  begin person:=neim.current_person_v1();sess:=(auth.jwt()->>'session_id')::uuid;exception when insufficient_privilege or invalid_text_representation then return jsonb_build_object('status',401);end;
  select * into host from neim.rehearsal_host_grants g where g.person_entity_id=person and g.revoked_at is null for share;
  if not found then return jsonb_build_object('status',403);end if;
  begin if neim.current_person_v1() is distinct from person then return jsonb_build_object('status',401);end if;exception when insufficient_privilege then return jsonb_build_object('status',401);end;
  begin p:=neim.rehearsal_plan_v1(p_request->'plan');exception when invalid_parameter_value or invalid_text_representation or numeric_value_out_of_range then return jsonb_build_object('status',400);end;
  perform pg_advisory_xact_lock(208863412,1);
  perform neim.rehearsal_purge_expired_v1();
  delete from neim.rehearsal_rooms q where q.host_person=person and q.host_scope is distinct from host.scope;
  if exists(select 1 from neim.rehearsal_rooms q where q.host_person=person) or (select count(*) from neim.rehearsal_rooms)>=64 then return jsonb_build_object('status',429);end if;
  secret:=neim.rehearsal_token_v1();
  s:=jsonb_build_object('seq',0,'position',0,'at',t,'countStart',t,'running',false,'tempo',p->'tempo','start',0,'end',p->'duration','loop',false,'repeat','off');
  insert into neim.rehearsal_rooms(host_person,host_scope,host_session,leader_hash,plan,transport,last_leader_ms,expires_ms) values(person,host.scope,sess,neim.rehearsal_hash_v1(secret),p,s,t,t+7200000) returning * into r;
  for member in select value from jsonb_array_elements(p->'members') loop insert into neim.rehearsal_slots(room_id,slot_id,member) values(r.id,member->>'id',member);end loop;
  return jsonb_build_object('status',200,'token',secret,'view',neim.rehearsal_view_v1(r,null,t));
 end if;
 if op='join' then
  -- Count every join attempt before lookup. The cap is global and deliberately conservative.
  bucket_id:=floor(t/60000);
  insert into neim.rehearsal_join_budget as budget(singleton,bucket,attempts) values(true,bucket_id,1) on conflict(singleton) do update set bucket=excluded.bucket,attempts=case when budget.bucket=excluded.bucket then least(121,budget.attempts+1) else 1 end returning attempts into attempts_count;
  if attempts_count>120 then return jsonb_build_object('status',429);end if;
  code:=upper(regexp_replace(coalesce(p_request->>'code',''),'[- ]','','g'));
  if code !~ '^[23456789ABCDEFGHJKLMNPQRSTUVWXYZ]{10}$' then return jsonb_build_object('status',401);end if;
  h:=neim.rehearsal_hash_v1(code);select * into sl from neim.rehearsal_slots q where q.invite_hash=h;
  if not found then return jsonb_build_object('status',401);end if;
  select * into r from neim.rehearsal_rooms q where q.id=sl.room_id;
  if not found then return jsonb_build_object('status',401);end if;
  select * into host from neim.rehearsal_host_grants g where g.person_entity_id=r.host_person and g.scope=r.host_scope and g.revoked_at is null for share;
  if not found then return jsonb_build_object('status',401);end if;
  select * into r from neim.rehearsal_rooms q where q.id=sl.room_id for update;
  t:=extract(epoch from clock_timestamp())*1000;
  if not found or r.expires_ms<=t or not exists(select 1 from neim.rehearsal_host_grants g where g.person_entity_id=r.host_person and g.scope=r.host_scope and g.revoked_at is null) then return jsonb_build_object('status',401);end if;
  select * into sl from neim.rehearsal_slots q where q.room_id=r.id and q.slot_id=sl.slot_id and q.invite_hash=h and q.invite_expiry_ms>t and q.member_hash is null for update;
  if not found then return jsonb_build_object('status',401);end if;
  secret:=neim.rehearsal_token_v1();
  update neim.rehearsal_slots q set member_hash=neim.rehearsal_hash_v1(secret),invite_hash=null,invite_expiry_ms=null where q.room_id=r.id and q.slot_id=sl.slot_id;
  -- Join is also a transport read; settle the leader lease before returning.
  slot:=sl.slot_id;
 else
  if coalesce(p_token,'') !~ '^[a-f0-9]{64}$' then return jsonb_build_object('status',401);end if;
  h:=neim.rehearsal_hash_v1(p_token);
  select * into r from neim.rehearsal_rooms q where q.leader_hash=h;
  is_leader:=found;
  if is_leader then
   begin person:=neim.current_person_v1();sess:=(auth.jwt()->>'session_id')::uuid;exception when insufficient_privilege or invalid_text_representation then return jsonb_build_object('status',401);end;
   if person is distinct from r.host_person or sess is distinct from r.host_session then return jsonb_build_object('status',401);end if;
   select * into host from neim.rehearsal_host_grants g where g.person_entity_id=person and g.scope=r.host_scope and g.revoked_at is null for share;
   if not found then return jsonb_build_object('status',401);end if;
   select * into r from neim.rehearsal_rooms q where q.leader_hash=h for update;
   if not found then return jsonb_build_object('status',401);end if;
   begin if neim.current_person_v1() is distinct from person then return jsonb_build_object('status',401);end if;exception when insufficient_privilege then return jsonb_build_object('status',401);end;
  else
   select * into sl from neim.rehearsal_slots q where q.member_hash=h;if not found then return jsonb_build_object('status',401);end if;
   slot:=sl.slot_id;select * into r from neim.rehearsal_rooms q where q.id=sl.room_id;
   if not found then return jsonb_build_object('status',401);end if;
   select * into host from neim.rehearsal_host_grants g where g.person_entity_id=r.host_person and g.scope=r.host_scope and g.revoked_at is null for share;
   if not found then return jsonb_build_object('status',401);end if;
   select * into r from neim.rehearsal_rooms q where q.id=sl.room_id for update;
   if not found or not exists(select 1 from neim.rehearsal_slots q where q.room_id=r.id and q.slot_id=slot and q.member_hash=h) then return jsonb_build_object('status',401);end if;
  end if;
  t:=extract(epoch from clock_timestamp())*1000;
  if r.id is null or r.expires_ms<=t or not exists(select 1 from neim.rehearsal_host_grants g where g.person_entity_id=r.host_person and g.scope=r.host_scope and g.revoked_at is null) then return jsonb_build_object('status',401);end if;
 end if;
 s:=r.transport;anchor:=least(t,r.last_leader_ms+2500);x:=neim.rehearsal_position_v1(s,anchor);
 if (s->>'running')::boolean and (t>r.last_leader_ms+2500 or (not(s->>'loop')::boolean and anchor>=(s->>'at')::numeric and x>=(s->>'end')::numeric)) then
  s:=s||jsonb_build_object('seq',(s->>'seq')::bigint+1,'position',x,'running',false,'at',anchor,'countStart',anchor);update neim.rehearsal_rooms q set transport=s where q.id=r.id returning * into r;
 end if;
 if op='join' then return jsonb_build_object('status',200,'token',secret,'view',neim.rehearsal_view_v1(r,slot,t));end if;
 if op='read' then
  if is_leader then update neim.rehearsal_rooms q set last_leader_ms=t where q.id=r.id returning * into r;end if;return jsonb_build_object('status',200,'view',neim.rehearsal_view_v1(r,slot,t));
 end if;
 if op='leave' and not is_leader then update neim.rehearsal_slots q set member_hash=null where q.room_id=r.id and q.slot_id=slot;return jsonb_build_object('status',200,'ended',true);end if;
 if not is_leader then return jsonb_build_object('status',403);end if;
 if op='end' then delete from neim.rehearsal_rooms q where q.id=r.id;return jsonb_build_object('status',200,'ended',true);end if;
 if op in ('invite','revoke') then
  select * into sl from neim.rehearsal_slots q where q.room_id=r.id and q.slot_id=p_request->>'member' for update;
  if not found then return jsonb_build_object('status',400);end if;
  if op='revoke' then update neim.rehearsal_slots q set member_hash=null,invite_hash=null,invite_expiry_ms=null where q.room_id=r.id and q.slot_id=sl.slot_id;
  else
   if sl.member_hash is not null then return jsonb_build_object('status',409);end if;
   loop code:=neim.rehearsal_code_v1();begin update neim.rehearsal_slots q set invite_hash=neim.rehearsal_hash_v1(code),invite_expiry_ms=least(t+600000,r.expires_ms) where q.room_id=r.id and q.slot_id=sl.slot_id;exit;exception when unique_violation then null;end;end loop;
  end if;
  update neim.rehearsal_rooms q set last_leader_ms=t where q.id=r.id returning * into r;
  return jsonb_build_object('status',200,'view',neim.rehearsal_view_v1(r,null,t))||case when op='invite' then jsonb_build_object('code',code,'expires',least(t+600000,r.expires_ms)) else '{}'::jsonb end;
 end if;
 if op<>'transport' then return jsonb_build_object('status',400);end if;
 if p_request->'seq' is distinct from s->'seq' then return jsonb_build_object('status',409);end if;
 score:=neim.rehearsal_score_v1(r.plan->>'id',(r.plan->>'revision')::integer);
 x:=neim.rehearsal_position_v1(s,t);a:=(s->>'start')::numeric;b:=(s->>'end')::numeric;
 n:=s||jsonb_build_object('seq',(s->>'seq')::bigint+1,'position',x,'at',t,'countStart',t,'running',false);
 if action='play' then
  if (s->>'running')::boolean then return jsonb_build_object('status',409);end if;
  count_ms:=case when (r.plan->>'countIn')::boolean then (score->>'countMs')::numeric/(s->>'tempo')::numeric else 0 end;
  n:=n||jsonb_build_object('position',case when x>=b then a else x end,'countStart',t+900,'at',t+900+count_ms,'running',true);
 elsif action='pause' then null;
 elsif action='seek' then
  if jsonb_typeof(p_request->'position') is distinct from 'number' then return jsonb_build_object('status',400);end if;
  x:=(p_request->>'position')::numeric;if x<a or x>b then return jsonb_build_object('status',400);end if;n:=n||jsonb_build_object('position',x);
 elsif action='tempo' then
  if not neim.rehearsal_tempo_v1(p_request->'tempo') then return jsonb_build_object('status',400);end if;n:=n||jsonb_build_object('tempo',p_request->'tempo');
 elsif action='repeat' then
  kind:=p_request->>'repeat';if coalesce(kind,'') not in ('off','song','phrase','section') then return jsonb_build_object('status',400);end if;
  a:=0;b:=(score->>'duration')::numeric;
  if kind='phrase' then
   select (v.value::text)::numeric,(score->'bars'->least((v.ordinality+1)::integer,jsonb_array_length(score->'bars')-1))::text::numeric into a,b
   from jsonb_array_elements(score->'bars') with ordinality v(value,ordinality)
   where mod(v.ordinality,2)=1 and v.ordinality<jsonb_array_length(score->'bars') and (v.value::text)::numeric<=least(x,b-.00001) order by v.ordinality desc limit 1;
  elsif kind='section' then
   if jsonb_typeof(p_request->'start') is distinct from 'number' or jsonb_typeof(p_request->'end') is distinct from 'number' then return jsonb_build_object('status',400);end if;
   a:=(p_request->>'start')::numeric;b:=(p_request->>'end')::numeric;if a<0 or b>(score->>'duration')::numeric or b-a<.25 then return jsonb_build_object('status',400);end if;
  end if;
  n:=n||jsonb_build_object('start',a,'end',b,'repeat',kind,'loop',kind<>'off','position',case when kind in ('phrase','section') then a else greatest(a,least(b,x)) end);
 else return jsonb_build_object('status',400);
 end if;
 update neim.rehearsal_rooms q set transport=n,last_leader_ms=t where q.id=r.id returning * into r;
 return jsonb_build_object('status',200,'view',neim.rehearsal_view_v1(r,null,t));
end
$fn$;
revoke all on function neim.rehearsal_grant_guard_v1(),neim.rehearsal_score_v1(text,integer),neim.rehearsal_hash_v1(text),neim.rehearsal_token_v1(),neim.rehearsal_code_v1(),neim.rehearsal_tempo_v1(jsonb),neim.rehearsal_plan_v1(jsonb),neim.rehearsal_position_v1(jsonb,numeric),neim.rehearsal_view_v1(neim.rehearsal_rooms,text,numeric) from public,anon,authenticated,service_role;
revoke all on function public.neim_rehearsal_v1(jsonb,text) from public,anon,authenticated,service_role;
grant execute on function public.neim_rehearsal_v1(jsonb,text) to anon,authenticated;
commit;
