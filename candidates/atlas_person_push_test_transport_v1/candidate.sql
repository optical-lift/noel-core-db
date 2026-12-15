-- Held Atlas #789: Person-owned iPhone device and explicit test transport.
-- No legacy queue, trigger, cron, Task, or provider deployment changes.
BEGIN;

create table atlas.person_push_devices_v1 (
  id uuid primary key default gen_random_uuid(),
  person_id uuid not null references reality.entities(id) on delete restrict,
  auth_user_id uuid not null references auth.users(id) on delete restrict,
  endpoint text not null unique check (length(endpoint) <= 4096 and endpoint ~ '^https://[a-z0-9-]+[.]push[.]apple[.]com/[A-Za-z0-9_./~%=-]+$'),
  p256dh text not null check (p256dh ~ '^[A-Za-z0-9_-]{87}$'),
  auth_key text not null check (auth_key ~ '^[A-Za-z0-9_-]{22}$'),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  revoked_at timestamptz,
  unique (id,person_id,auth_user_id)
);
create table atlas.person_push_test_requests_v1 (
  id uuid primary key,
  device_id uuid not null,
  person_id uuid not null,
  auth_user_id uuid not null,
  created_at timestamptz not null default now(),
  state text not null default 'queued' check (state in ('queued','claimed','accepted','rejected','stale','uncertain','cancelled')),
  lease_id uuid,
  lease_until timestamptz,
  provider_status integer,
  finished_at timestamptz,
  foreign key(device_id,person_id,auth_user_id) references atlas.person_push_devices_v1(id,person_id,auth_user_id) on delete restrict
);
create index person_push_test_requests_person_time_v1 on atlas.person_push_test_requests_v1(person_id,created_at desc);
alter table atlas.person_push_devices_v1 enable row level security;
alter table atlas.person_push_test_requests_v1 enable row level security;
revoke all on atlas.person_push_devices_v1,atlas.person_push_test_requests_v1 from public,anon,authenticated,service_role;

create function atlas.person_push_require_self_v1()
returns uuid language plpgsql stable security definer set search_path=pg_catalog as $f$
declare v_person uuid:=atlas.current_person_id_v1();
begin
  if auth.uid() is null or v_person is null then raise exception 'Sign in to your Atlas.' using errcode='42501'; end if;
  return v_person;
end; $f$;
revoke all on function atlas.person_push_require_self_v1() from public,anon,authenticated,service_role;

create function public.atlas_person_push_setup_self_v1()
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $f$
declare v_person uuid:=atlas.person_push_require_self_v1(); v_key text;
begin
  select vapid_public_key into v_key from atlas.web_push_settings where singleton;
  return jsonb_build_object('contractVersion','atlas_person_push_test_v1','vapidPublicKey',v_key,
    'devices',coalesce((select jsonb_agg(jsonb_build_object('deviceId',d.id,'active',d.revoked_at is null) order by d.created_at)
      from atlas.person_push_devices_v1 d where d.person_id=v_person and d.auth_user_id=auth.uid()),'[]'::jsonb));
end; $f$;

create function public.atlas_person_push_register_self_v1(p_endpoint text,p_p256dh text,p_auth_key text)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $f$
declare v_person uuid:=atlas.person_push_require_self_v1(); v_user uuid:=auth.uid(); v_device uuid;
begin
  if p_endpoint is null or length(p_endpoint)>4096 or p_endpoint !~ '^https://[a-z0-9-]+[.]push[.]apple[.]com/[A-Za-z0-9_./~%=-]+$'
     or p_p256dh is null or p_p256dh !~ '^[A-Za-z0-9_-]{87}$'
     or p_auth_key is null or p_auth_key !~ '^[A-Za-z0-9_-]{22}$' then
    raise exception 'Unsupported or incomplete Apple subscription.' using errcode='22023';
  end if;
  perform pg_advisory_xact_lock(hashtextextended('atlas-person-push:'||v_person::text,0));
  if not exists(select 1 from atlas.web_push_settings where singleton) then raise exception 'Push not configured.' using errcode='55000'; end if;
  if (select count(*) from atlas.person_push_devices_v1 d where d.person_id=v_person and d.revoked_at is null and d.endpoint<>p_endpoint)>=10 then
    raise exception 'Device limit reached.' using errcode='54000';
  end if;
  insert into atlas.person_push_devices_v1(person_id,auth_user_id,endpoint,p256dh,auth_key)
  values(v_person,v_user,p_endpoint,p_p256dh,p_auth_key)
  on conflict(endpoint) do update set updated_at=now()
    where person_push_devices_v1.revoked_at is null and person_push_devices_v1.person_id=v_person and person_push_devices_v1.auth_user_id=v_user
      and person_push_devices_v1.p256dh=excluded.p256dh and person_push_devices_v1.auth_key=excluded.auth_key
  returning id into v_device;
  if v_device is null then raise exception 'Register a fresh subscription.' using errcode='42501'; end if;
  return jsonb_build_object('contractVersion','atlas_person_push_test_v1','deviceId',v_device,'active',true);
end; $f$;

create function public.atlas_person_push_revoke_self_v1(p_device_id uuid)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $f$
declare v_person uuid:=atlas.person_push_require_self_v1(); v_user uuid:=auth.uid();
begin
  perform pg_advisory_xact_lock(hashtextextended('atlas-person-push:'||v_person::text,0));
  update atlas.person_push_devices_v1 set revoked_at=coalesce(revoked_at,now()),updated_at=now()
    where id=p_device_id and person_id=v_person and auth_user_id=v_user;
  if not found then raise exception 'Device unavailable.' using errcode='42501'; end if;
  update atlas.person_push_test_requests_v1 set state='cancelled',finished_at=now()
    where device_id=p_device_id and state='queued';
  return jsonb_build_object('contractVersion','atlas_person_push_test_v1','deviceId',p_device_id,'active',false);
end; $f$;

create function public.atlas_person_push_test_self_v1(p_device_id uuid,p_request_id uuid)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $f$
declare v_person uuid:=atlas.person_push_require_self_v1(); v_user uuid:=auth.uid(); v_state text;
begin
  if p_request_id is null then raise exception 'Request identity required.' using errcode='22023'; end if;
  perform pg_advisory_xact_lock(hashtextextended('atlas-person-push:'||v_person::text,0));
  select state into v_state from atlas.person_push_test_requests_v1
    where id=p_request_id and device_id=p_device_id and person_id=v_person and auth_user_id=v_user;
  if not found then
    perform 1 from atlas.person_push_devices_v1 where id=p_device_id and person_id=v_person and auth_user_id=v_user and revoked_at is null for update;
    if not found then raise exception 'Device unavailable.' using errcode='42501'; end if;
    if exists(select 1 from atlas.person_push_test_requests_v1 where person_id=v_person and created_at>now()-interval '1 minute')
      or (select count(*) from atlas.person_push_test_requests_v1 where person_id=v_person and created_at>now()-interval '1 day')>=10 then
      raise exception 'Test notification limit reached.' using errcode='54000';
    end if;
    insert into atlas.person_push_test_requests_v1(id,device_id,person_id,auth_user_id) values(p_request_id,p_device_id,v_person,v_user)
      on conflict(id) do nothing returning state into v_state;
    if v_state is null then raise exception 'Request unavailable.' using errcode='42501'; end if;
  end if;
  return jsonb_build_object('contractVersion','atlas_person_push_test_v1','requestId',p_request_id,'state',v_state);
end; $f$;

create function public.atlas_person_push_test_status_self_v1(p_request_id uuid)
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $f$
declare v_person uuid:=atlas.person_push_require_self_v1(); v_state text;
begin
  select case when state='claimed' and lease_until<now() then 'uncertain'
              when state='queued' and created_at<now()-interval '5 minutes' then 'cancelled' else state end
    into v_state from atlas.person_push_test_requests_v1 where id=p_request_id and person_id=v_person and auth_user_id=auth.uid();
  if not found then raise exception 'Request unavailable.' using errcode='42501'; end if;
  return jsonb_build_object('contractVersion','atlas_person_push_test_v1','requestId',p_request_id,'state',v_state);
end; $f$;

-- Service carrier calls only after independent verification of the signed requesting account.
-- No bulk claim, no legacy rows, no repeat of an ambiguous provider send.
create function public.atlas_person_push_test_claim_service_v1(p_request_id uuid,p_verified_user_id uuid)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $f$
declare v_req atlas.person_push_test_requests_v1%rowtype; v_dev atlas.person_push_devices_v1%rowtype; v_config atlas.web_push_settings%rowtype; v_lease uuid:=gen_random_uuid(); v_person uuid;
begin
  select person_id into v_person from atlas.person_push_test_requests_v1 where id=p_request_id and auth_user_id=p_verified_user_id;
  if not found then return null; end if;
  perform pg_advisory_xact_lock(hashtextextended('atlas-person-push:'||v_person::text,0));
  select * into v_req from atlas.person_push_test_requests_v1
    where id=p_request_id and auth_user_id=p_verified_user_id and state='queued' and created_at>now()-interval '5 minutes'
    for update skip locked;
  if not found then return null; end if;
  select * into v_dev from atlas.person_push_devices_v1
    where id=v_req.device_id and revoked_at is null;
  if not found or not exists(select 1 from reality.auth_person_bindings b join reality.entities e on e.id=b.person_entity_id
    where b.auth_user_id=v_req.auth_user_id and b.person_entity_id=v_req.person_id and b.binding_state='active' and b.retired_at is null
    and e.entity_kind='person' and e.identity_state='canonical') then
    update atlas.person_push_test_requests_v1 set state='cancelled',finished_at=now() where id=v_req.id; return null;
  end if;
  select * into v_config from atlas.web_push_settings where singleton;
  if not found then return null; end if;
  update atlas.person_push_test_requests_v1 set state='claimed',lease_id=v_lease,lease_until=now()+interval '60 seconds' where id=v_req.id;
  return jsonb_build_object('requestId',v_req.id,'leaseId',v_lease,'endpoint',v_dev.endpoint,'p256dh',v_dev.p256dh,'auth',v_dev.auth_key,
    'vapidSubject',v_config.vapid_subject,'vapidPublicKey',v_config.vapid_public_key,'vapidPrivateKey',v_config.vapid_private_key);
end; $f$;

create function public.atlas_person_push_test_finish_service_v1(p_request_id uuid,p_lease_id uuid,p_provider_status integer)
returns boolean language plpgsql security definer set search_path=pg_catalog as $f$
declare v_device uuid; v_person uuid;
begin
  if p_provider_status is not null and p_provider_status not between 100 and 599 then raise exception 'Invalid provider status.' using errcode='22023'; end if;
  select person_id into v_person from atlas.person_push_test_requests_v1 where id=p_request_id and lease_id=p_lease_id and state='claimed';
  if not found then return false; end if;
  perform pg_advisory_xact_lock(hashtextextended('atlas-person-push:'||v_person::text,0));
  update atlas.person_push_test_requests_v1 set state=case
    when p_provider_status between 200 and 299 then 'accepted'
    when p_provider_status in (404,410) then 'stale'
    when p_provider_status is null or p_provider_status in (408,429) or p_provider_status>=500 then 'uncertain'
    else 'rejected' end,provider_status=p_provider_status,finished_at=now()
    where id=p_request_id and state='claimed' and lease_id=p_lease_id
    returning device_id into v_device;
  if not found then return false; end if;
  if p_provider_status in (404,410) then update atlas.person_push_devices_v1 set revoked_at=coalesce(revoked_at,now()),updated_at=now() where id=v_device; end if;
  return true;
end; $f$;

revoke all on function public.atlas_person_push_setup_self_v1(),public.atlas_person_push_register_self_v1(text,text,text),public.atlas_person_push_revoke_self_v1(uuid),public.atlas_person_push_test_self_v1(uuid,uuid),public.atlas_person_push_test_status_self_v1(uuid) from public,anon,authenticated,service_role;
grant execute on function public.atlas_person_push_setup_self_v1(),public.atlas_person_push_register_self_v1(text,text,text),public.atlas_person_push_revoke_self_v1(uuid),public.atlas_person_push_test_self_v1(uuid,uuid),public.atlas_person_push_test_status_self_v1(uuid) to authenticated;
revoke all on function public.atlas_person_push_test_claim_service_v1(uuid,uuid),public.atlas_person_push_test_finish_service_v1(uuid,uuid,integer) from public,anon,authenticated,service_role;
grant execute on function public.atlas_person_push_test_claim_service_v1(uuid,uuid),public.atlas_person_push_test_finish_service_v1(uuid,uuid,integer) to service_role;

COMMIT;
