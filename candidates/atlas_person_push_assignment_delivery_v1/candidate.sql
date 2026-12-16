-- Atlas #789 bounded ordinary assignment opening and delivery.
-- Depends on exact accepted consent candidate and installed assignment source/device transport.
-- No scheduler installation, active rollout row, Task mutation or provider call.
BEGIN;

create table atlas.person_push_assignment_window_events_v1 (
  binding_id uuid not null references reality.auth_person_bindings(id) on delete restrict,
  person_id uuid not null references reality.entities(id) on delete restrict,
  auth_user_id uuid not null references auth.users(id) on delete restrict,
  revision bigint not null check(revision>0),
  request_id uuid not null unique,
  timezone text not null,
  start_minute integer not null check(start_minute>=0 and start_minute<1440),
  end_minute integer not null check(end_minute>start_minute and end_minute<=1440),
  show_details boolean not null,
  recorded_at timestamptz not null default clock_timestamp(),
  primary key(binding_id,revision)
);
-- Empty until a separately authorized production activation, AFTER sender
-- and application are ready. The activation instant prohibits old backfill.
create table atlas.person_push_assignment_activation_v1 (
  singleton boolean primary key default true check(singleton),
  activated_at timestamptz not null
);
create table atlas.person_push_assignment_attempts_v1 (
  id uuid primary key default gen_random_uuid(),
  assignment_event_id uuid not null references atlas.personal_task_assignment_revisions_v1(id) on delete restrict,
  task_id uuid not null references atlas.task_entries(id) on delete restrict,
  device_id uuid not null,
  person_id uuid not null,
  auth_user_id uuid not null,
  binding_id uuid not null references reality.auth_person_bindings(id) on delete restrict,
  consent_revision bigint not null,
  window_revision bigint not null,
  assignment_revision bigint not null,
  amendment_revision bigint,
  lease_id uuid not null unique default gen_random_uuid(),
  lease_until timestamptz not null,
  state text not null check(state in ('claimed','dispatching','accepted','rejected','stale','uncertain','cancelled')),
  claimed_at timestamptz not null,
  dispatched_at timestamptz,
  finished_at timestamptz,
  provider_status integer,
  unique(assignment_event_id,device_id),
  foreign key(device_id,person_id,auth_user_id) references atlas.person_push_devices_v1(id,person_id,auth_user_id) on delete restrict
);
alter table atlas.person_push_assignment_window_events_v1 enable row level security;
alter table atlas.person_push_assignment_activation_v1 enable row level security;
alter table atlas.person_push_assignment_attempts_v1 enable row level security;
revoke all on atlas.person_push_assignment_window_events_v1,atlas.person_push_assignment_activation_v1,atlas.person_push_assignment_attempts_v1 from public,anon,authenticated,service_role;

create function atlas.person_push_assignment_window_read_internal_v1(p_binding uuid,p_principal uuid)
returns jsonb language sql stable security invoker set search_path=pg_catalog as $f$
 select jsonb_build_object('contractVersion','atlas_person_push_assignment_window_v1',
   'timezone',atlas.principal_authoritative_timezone_v1(p_principal),
   'revision',coalesce(w.revision,0),'startMinute',w.start_minute,'endMinute',w.end_minute,
   'showDetails',coalesce(w.show_details,false),
   'configured',coalesce(w.timezone=atlas.principal_authoritative_timezone_v1(p_principal),false),
   'deliveryActive',exists(select 1 from atlas.person_push_assignment_activation_v1 a where a.singleton and a.activated_at<=statement_timestamp()))
 from (select 1) s left join lateral (
   select * from atlas.person_push_assignment_window_events_v1 e where e.binding_id=p_binding order by e.revision desc limit 1
 ) w on true
$f$;

create function public.atlas_person_push_assignment_window_self_v1()
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $f$
declare v_person uuid:=atlas.person_push_require_self_v1(); v_user uuid:=auth.uid(); v_binding uuid; v_principal uuid;
begin
 v_binding:=atlas.person_push_assignment_consent_binding_internal_v1(v_person,v_user);
 if v_binding is null then raise insufficient_privilege; end if;
 select p.id into strict v_principal from atlas.principals p where p.person_id=v_person and p.user_id=v_user and p.status='active';
 return atlas.person_push_assignment_window_read_internal_v1(v_binding,v_principal);
exception when no_data_found or too_many_rows then raise insufficient_privilege;
end; $f$;

create function public.atlas_person_push_assignment_window_change_self_v1(p_start_minute integer,p_end_minute integer,p_show_details boolean,p_expected_revision bigint,p_request_id uuid)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $f$
declare v_person uuid:=atlas.person_push_require_self_v1(); v_user uuid:=auth.uid(); v_binding uuid; v_principal uuid; v_tz text;
 v_old atlas.person_push_assignment_window_events_v1%rowtype; v_replay atlas.person_push_assignment_window_events_v1%rowtype;
begin
 if p_start_minute is null or p_end_minute is null or p_start_minute<0 or p_start_minute>=1440 or p_end_minute<=p_start_minute or p_end_minute>1440
   or p_show_details is null or p_expected_revision is null or p_expected_revision<0 or p_request_id is null then
   raise exception 'Choose a valid daytime reminder window.' using errcode='22023';
 end if;
 perform pg_advisory_xact_lock(hashtextextended('atlas-person-push:'||v_person::text,0));
 v_binding:=atlas.person_push_assignment_consent_binding_internal_v1(v_person,v_user);
 if v_binding is null then raise insufficient_privilege; end if;
 select p.id into strict v_principal from atlas.principals p where p.person_id=v_person and p.user_id=v_user and p.status='active';
 v_tz:=atlas.principal_authoritative_timezone_v1(v_principal);
 select * into v_old from atlas.person_push_assignment_window_events_v1 where binding_id=v_binding order by revision desc limit 1;
 select * into v_replay from atlas.person_push_assignment_window_events_v1 where request_id=p_request_id;
 if found then
   if v_replay.binding_id is distinct from v_binding or v_replay.person_id is distinct from v_person or v_replay.auth_user_id is distinct from v_user then raise insufficient_privilege; end if;
   if v_replay.revision is distinct from v_old.revision or v_replay.revision-1<>p_expected_revision or
      v_replay.start_minute<>p_start_minute or v_replay.end_minute<>p_end_minute or v_replay.show_details<>p_show_details or v_replay.timezone<>v_tz then
     raise exception 'Reminder window conflict.' using errcode='40001';
   end if;
   return atlas.person_push_assignment_window_read_internal_v1(v_binding,v_principal);
 end if;
 if coalesce(v_old.revision,0)<>p_expected_revision then raise exception 'Reminder window conflict.' using errcode='40001'; end if;
 if v_old.start_minute=p_start_minute and v_old.end_minute=p_end_minute and v_old.show_details=p_show_details and v_old.timezone=v_tz then
   return atlas.person_push_assignment_window_read_internal_v1(v_binding,v_principal);
 end if;
 insert into atlas.person_push_assignment_window_events_v1(binding_id,person_id,auth_user_id,revision,request_id,timezone,start_minute,end_minute,show_details)
 values(v_binding,v_person,v_user,p_expected_revision+1,p_request_id,v_tz,p_start_minute,p_end_minute,p_show_details)
 on conflict(request_id) do nothing;
 if not found then raise insufficient_privilege; end if;
 return atlas.person_push_assignment_window_read_internal_v1(v_binding,v_principal);
exception when no_data_found or too_many_rows then raise insufficient_privilege;
end; $f$;

-- Existing Principal Clock source and known unavailability veto an otherwise
-- explicitly permitted ordinary interruption. No claim of free time or new
-- planning/placement authority. Unknown timezone/identity/permission holds.
create function atlas.person_push_assignment_opening_internal_v1(p_event uuid,p_as_of timestamptz)
returns jsonb language plpgsql stable security invoker set search_path=pg_catalog as $f$
declare v_source jsonb; v_person uuid; v_user uuid; v_binding uuid; v_principal uuid; v_tz text; v_local timestamp;
 v_window atlas.person_push_assignment_window_events_v1%rowtype; v_capacity jsonb; v_day date; v_minutes integer;
 v_active timestamptz; v_first timestamptz; v_recorded timestamptz;
begin
 if p_as_of is null then return null; end if;
 select a.activated_at into v_active from atlas.person_push_assignment_activation_v1 a where a.singleton;
 if v_active is null or v_active>p_as_of then return null; end if;
 v_source:=atlas.person_push_assignment_consented_source_internal_v1(p_event);
 if v_source is null then return null; end if;
 v_recorded:=(v_source->>'recordedAt')::timestamptz;
 if v_recorded is null or v_recorded<=v_active or v_recorded>p_as_of then return null; end if;
 v_person:=(v_source->>'recipientPersonId')::uuid; v_user:=(v_source->>'recipientAuthUserId')::uuid;
 v_binding:=(v_source->>'consentBindingId')::uuid;
 select p.id into strict v_principal from atlas.principals p where p.person_id=v_person and p.user_id=v_user and p.status='active';
 select * into v_window from atlas.person_push_assignment_window_events_v1 w
 where w.binding_id=v_binding and w.person_id=v_person and w.auth_user_id=v_user order by revision desc limit 1;
 if not found then return null; end if;
 select min(w.recorded_at) into v_first from atlas.person_push_assignment_window_events_v1 w where w.binding_id=v_binding;
 if v_first is null or v_recorded<=v_first then return null; end if;
 v_tz:=atlas.principal_authoritative_timezone_v1(v_principal);
 if v_tz is null or v_tz<>v_window.timezone then return null; end if;
 v_local:=p_as_of at time zone v_tz; v_day:=v_local::date;
 v_minutes:=extract(hour from v_local)::integer*60+extract(minute from v_local)::integer;
 if v_minutes<v_window.start_minute or v_minutes>=v_window.end_minute then return null; end if;
 v_capacity:=atlas.principal_capacity_day_calculation_internal_v1(v_principal,v_day);
 if v_capacity is null or coalesce(v_capacity->>'capacityKnown','unknown') not in ('true','false') then return null; end if;
 if v_capacity->>'capacityKnown'='true' then
   if coalesce((v_capacity->>'availableElapsedMinutes')::integer,0)<=0 or
     v_capacity->>'startsAt' is null or v_capacity->>'endsAt' is null or
     p_as_of<(v_capacity->>'startsAt')::timestamptz or p_as_of>=(v_capacity->>'endsAt')::timestamptz then return null; end if;
 end if;
 if exists(select 1 from atlas.principal_capacity_blocks_v1 b where b.principal_id=v_principal and b.starts_at<=p_as_of and b.ends_at>p_as_of)
 or exists(select 1 from atlas.principal_capacity_adjustments a where a.principal_id=v_principal and a.active and a.starts_at<=p_as_of and a.ends_at>p_as_of and a.availability_fraction<1)
 or exists(select 1 from atlas.principal_clock_arbitration_v1(v_principal,v_day,p_as_of) c
   where c.right_to_floor_now and (c.timing_state='fixed_active' or c.protection_level in ('critical','protected'))) then return null; end if;
 return v_source||jsonb_build_object('principalId',v_principal,'windowRevision',v_window.revision,'showDetails',v_window.show_details,
   'openingEvaluatedAt',p_as_of,'openingKind','recipient_permitted_unblocked_ordinary','deliveryAuthorized',false);
exception when no_data_found or too_many_rows or insufficient_privilege or invalid_parameter_value then return null;
end; $f$;

-- One attempt per original event and registered device. A service caller
-- cannot supply a Person, event, time, endpoint or message. Claim is not send.
create function public.atlas_person_push_assignment_claim_next_service_v1()
returns jsonb language plpgsql security definer set search_path=pg_catalog as $f$
declare r record; v_source jsonb; v_attempt atlas.person_push_assignment_attempts_v1%rowtype; v_now timestamptz:=clock_timestamp(); v_active timestamptz;
begin
 select activated_at into v_active from atlas.person_push_assignment_activation_v1 where singleton;
 if v_active is null or v_active>v_now then return null; end if;
 update atlas.person_push_assignment_attempts_v1 set state=case when state='dispatching' then 'uncertain' else 'cancelled' end,finished_at=v_now
 where state in ('claimed','dispatching') and lease_until<=v_now;
 for r in
   select e.id event_id,d.id device_id,d.person_id,d.auth_user_id
   from atlas.personal_task_assignment_revisions_v1 e
   join atlas.person_push_devices_v1 d on d.person_id=e.primary_person_id and d.revoked_at is null and d.created_at<e.recorded_at
   where e.recorded_at>v_active and not exists(select 1 from atlas.person_push_assignment_attempts_v1 a where a.assignment_event_id=e.id and a.device_id=d.id)
   and atlas.person_push_assignment_opening_internal_v1(e.id,v_now) is not null
   order by e.recorded_at,e.id,d.id limit 32
 loop
   if not pg_try_advisory_xact_lock(hashtextextended('atlas-person-push:'||r.person_id::text,0)) then continue; end if;
   v_now:=clock_timestamp();
   v_source:=atlas.person_push_assignment_opening_internal_v1(r.event_id,v_now);
   if v_source is null or v_source->>'recipientPersonId' is distinct from r.person_id::text or v_source->>'recipientAuthUserId' is distinct from r.auth_user_id::text then continue; end if;
   if not exists(select 1 from atlas.person_push_devices_v1 d where d.id=r.device_id and d.person_id=r.person_id and d.auth_user_id=r.auth_user_id and d.revoked_at is null) then continue; end if;
   insert into atlas.person_push_assignment_attempts_v1(assignment_event_id,task_id,device_id,person_id,auth_user_id,binding_id,consent_revision,window_revision,assignment_revision,amendment_revision,lease_until,state,claimed_at)
   values(r.event_id,(v_source->>'taskId')::uuid,r.device_id,r.person_id,r.auth_user_id,(v_source->>'consentBindingId')::uuid,
     (v_source->>'consentRevision')::bigint,(v_source->>'windowRevision')::bigint,(v_source->>'currentRevision')::bigint,
     (v_source->>'amendmentRevision')::bigint,v_now+interval '60 seconds','claimed',v_now)
   on conflict(assignment_event_id,device_id) do nothing returning * into v_attempt;
   if found then return jsonb_build_object('contractVersion','atlas_person_push_assignment_delivery_v1','attemptId',v_attempt.id,'leaseId',v_attempt.lease_id); end if;
 end loop;
 return null;
end; $f$;

-- One-use pre-send gate: refresh actual source, consent, window, device and
-- lease. No second dispatch after a response or network uncertainty.
create function public.atlas_person_push_assignment_dispatch_service_v1(p_attempt_id uuid,p_lease_id uuid)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $f$
declare a atlas.person_push_assignment_attempts_v1%rowtype; d atlas.person_push_devices_v1%rowtype;
 v_config atlas.web_push_settings%rowtype; v_source jsonb; v_person uuid; v_detail jsonb; v_display jsonb:=null; v_now timestamptz;
begin
 select person_id into v_person from atlas.person_push_assignment_attempts_v1 where id=p_attempt_id and lease_id=p_lease_id and state='claimed';
 if not found then return null; end if;
 perform pg_advisory_xact_lock(hashtextextended('atlas-person-push:'||v_person::text,0));
 v_now:=clock_timestamp();
 select * into a from atlas.person_push_assignment_attempts_v1 where id=p_attempt_id and lease_id=p_lease_id and state='claimed' for update;
 if not found then return null; end if;
 v_source:=atlas.person_push_assignment_opening_internal_v1(a.assignment_event_id,v_now);
 select * into d from atlas.person_push_devices_v1 where id=a.device_id and person_id=a.person_id and auth_user_id=a.auth_user_id and revoked_at is null;
 if not found or a.lease_until<=v_now or v_source is null or v_source->>'taskId' is distinct from a.task_id::text or
   v_source->>'recipientPersonId' is distinct from a.person_id::text or v_source->>'recipientAuthUserId' is distinct from a.auth_user_id::text or
   v_source->>'consentBindingId' is distinct from a.binding_id::text or v_source->>'consentRevision' is distinct from a.consent_revision::text or
   v_source->>'windowRevision' is distinct from a.window_revision::text or v_source->>'currentRevision' is distinct from a.assignment_revision::text or
   v_source->>'amendmentRevision' is distinct from a.amendment_revision::text then
   update atlas.person_push_assignment_attempts_v1 set state='cancelled',finished_at=v_now where id=a.id; return null;
 end if;
 select * into v_config from atlas.web_push_settings where singleton;
 if not found then update atlas.person_push_assignment_attempts_v1 set state='cancelled',finished_at=v_now where id=a.id; return null; end if;
 if v_source->>'showDetails'='true' then
   v_detail:=atlas.read_personal_task_assignment_operation_core_v1(a.auth_user_id,(v_source->>'principalId')::uuid,a.task_id);
   if v_detail->>'ok' is distinct from 'true' or v_detail->>'taskId' is distinct from a.task_id::text or
     v_detail->>'revision' is distinct from a.assignment_revision::text or v_detail->>'assignedToSelf' is distinct from 'true' then
     update atlas.person_push_assignment_attempts_v1 set state='cancelled',finished_at=v_now where id=a.id; return null;
   end if;
   if jsonb_typeof(v_detail->'ownerName')='string' and jsonb_typeof(v_detail->'task'->'sentence')='string' then
     v_display:=jsonb_build_object('sender',left(regexp_replace(v_detail->>'ownerName','[[:cntrl:]]',' ','g'),80),
       'task',left(regexp_replace(v_detail->'task'->>'sentence','[[:cntrl:]]',' ','g'),160),'dueDate',v_detail->'task'->'dueDate');
   end if;
 end if;
 update atlas.person_push_assignment_attempts_v1 set state='dispatching',dispatched_at=v_now where id=a.id;
 return jsonb_build_object('contractVersion','atlas_person_push_assignment_delivery_v1','attemptId',a.id,'leaseId',a.lease_id,
   'endpoint',d.endpoint,'p256dh',d.p256dh,'auth',d.auth_key,'vapidSubject',v_config.vapid_subject,'vapidPublicKey',v_config.vapid_public_key,'vapidPrivateKey',v_config.vapid_private_key,
   'payload',jsonb_build_object('contractVersion','atlas_person_push_assignment_delivery_v1','kind','personal_assignment','taskId',a.task_id,'display',v_display));
end; $f$;

create function public.atlas_person_push_assignment_finish_service_v1(p_attempt_id uuid,p_lease_id uuid,p_provider_status integer)
returns boolean language plpgsql security definer set search_path=pg_catalog as $f$
declare a atlas.person_push_assignment_attempts_v1%rowtype; v_person uuid;
begin
 if p_provider_status is not null and p_provider_status not between 100 and 599 then raise invalid_parameter_value; end if;
 select person_id into v_person from atlas.person_push_assignment_attempts_v1 where id=p_attempt_id and lease_id=p_lease_id and state='dispatching';
 if not found then return false; end if;
 perform pg_advisory_xact_lock(hashtextextended('atlas-person-push:'||v_person::text,0));
 update atlas.person_push_assignment_attempts_v1 set state=case when p_provider_status between 200 and 299 then 'accepted'
   when p_provider_status in (404,410) then 'stale' when p_provider_status is null or p_provider_status in (408,429) or p_provider_status>=500 then 'uncertain' else 'rejected' end,
   provider_status=p_provider_status,finished_at=clock_timestamp()
 where id=p_attempt_id and lease_id=p_lease_id and state='dispatching' returning * into a;
 if not found then return false; end if;
 if p_provider_status in (404,410) then update atlas.person_push_devices_v1 set revoked_at=coalesce(revoked_at,clock_timestamp()),updated_at=clock_timestamp()
   where id=a.device_id and person_id=a.person_id and auth_user_id=a.auth_user_id; end if;
 return true;
end; $f$;

revoke all on function atlas.person_push_assignment_window_read_internal_v1(uuid,uuid),
 atlas.person_push_assignment_opening_internal_v1(uuid,timestamptz) from public,anon,authenticated,service_role;
revoke all on function public.atlas_person_push_assignment_window_self_v1(),
 public.atlas_person_push_assignment_window_change_self_v1(integer,integer,boolean,bigint,uuid),
 public.atlas_person_push_assignment_claim_next_service_v1(),
 public.atlas_person_push_assignment_dispatch_service_v1(uuid,uuid),
 public.atlas_person_push_assignment_finish_service_v1(uuid,uuid,integer) from public,anon,authenticated,service_role;
grant execute on function public.atlas_person_push_assignment_window_self_v1(),
 public.atlas_person_push_assignment_window_change_self_v1(integer,integer,boolean,bigint,uuid) to authenticated;
grant execute on function public.atlas_person_push_assignment_claim_next_service_v1(),
 public.atlas_person_push_assignment_dispatch_service_v1(uuid,uuid),
 public.atlas_person_push_assignment_finish_service_v1(uuid,uuid,integer) to service_role;
COMMIT;
