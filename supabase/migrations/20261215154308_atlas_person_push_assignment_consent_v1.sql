-- Atlas #789: explicit receiving-Person consent for new personal assignments.
-- Consent is bound to the exact canonical identity binding, not a device or sender.
-- No scheduler, queue, backfill, endpoint access or delivery authority.
BEGIN;

create table atlas.person_push_assignment_consent_events_v1 (
  binding_id uuid not null references reality.auth_person_bindings(id) on delete restrict,
  person_id uuid not null references reality.entities(id) on delete restrict,
  auth_user_id uuid not null references auth.users(id) on delete restrict,
  revision bigint not null check (revision>0),
  request_id uuid not null unique,
  enabled boolean not null,
  recorded_at timestamptz not null default clock_timestamp(),
  primary key (binding_id,revision)
);
alter table atlas.person_push_assignment_consent_events_v1 enable row level security;
revoke all on atlas.person_push_assignment_consent_events_v1 from public,anon,authenticated,service_role;

-- Resolve exactly one active canonical binding in BOTH directions. No caller
-- may use this function as an identity or delivery authorization endpoint.
create function atlas.person_push_assignment_consent_binding_internal_v1(p_person uuid,p_user uuid)
returns uuid language plpgsql stable security invoker set search_path=pg_catalog as $f$
declare v_binding uuid;
begin
  if p_person is null or p_user is null then return null; end if;
  select b.id into strict v_binding
    from reality.auth_person_bindings b
    join reality.entities e on e.id=b.person_entity_id
    where b.person_entity_id=p_person and b.auth_user_id=p_user
      and b.binding_state='active' and b.retired_at is null
      and e.entity_kind='person' and e.identity_state='canonical';
  if (select count(*) from reality.auth_person_bindings b
      where b.binding_state='active' and b.retired_at is null
        and (b.auth_user_id=p_user or b.person_entity_id=p_person))<>1 then return null; end if;
  return v_binding;
exception when no_data_found or too_many_rows then return null;
end; $f$;

create function atlas.person_push_assignment_consent_read_internal_v1(p_person uuid,p_user uuid,p_binding uuid)
returns jsonb language sql stable security invoker set search_path=pg_catalog as $f$
  select jsonb_build_object('contractVersion','atlas_person_push_assignment_consent_v1',
    'enabled',coalesce(e.enabled,false),'revision',coalesce(e.revision,0),
    'enabledSince',case when e.enabled then e.recorded_at else null end)
  from (select 1) s left join lateral (
    select c.enabled,c.revision,c.recorded_at from atlas.person_push_assignment_consent_events_v1 c
    where c.binding_id=p_binding and c.person_id=p_person and c.auth_user_id=p_user
    order by c.revision desc limit 1
  ) e on true
$f$;

create function public.atlas_person_push_assignment_consent_self_v1()
returns jsonb language plpgsql stable security definer set search_path=pg_catalog as $f$
declare v_person uuid:=atlas.person_push_require_self_v1(); v_user uuid:=auth.uid(); v_binding uuid;
begin
  v_binding:=atlas.person_push_assignment_consent_binding_internal_v1(v_person,v_user);
  if v_binding is null then raise insufficient_privilege; end if;
  return atlas.person_push_assignment_consent_read_internal_v1(v_person,v_user,v_binding);
end; $f$;

create function public.atlas_person_push_assignment_consent_change_self_v1(p_enabled boolean,p_expected_revision bigint,p_request_id uuid)
returns jsonb language plpgsql security definer set search_path=pg_catalog as $f$
declare v_person uuid:=atlas.person_push_require_self_v1(); v_user uuid:=auth.uid(); v_binding uuid;
  v_existing atlas.person_push_assignment_consent_events_v1%rowtype;
  v_current atlas.person_push_assignment_consent_events_v1%rowtype;
begin
  if p_enabled is null or p_expected_revision is null or p_expected_revision<0 or p_request_id is null then
    raise exception 'Explicit choice, revision and request identity required.' using errcode='22023';
  end if;
  perform pg_advisory_xact_lock(hashtextextended('atlas-person-push:'||v_person::text,0));
  v_binding:=atlas.person_push_assignment_consent_binding_internal_v1(v_person,v_user);
  if v_binding is null then raise insufficient_privilege; end if;
  select * into v_current from atlas.person_push_assignment_consent_events_v1
    where binding_id=v_binding order by revision desc limit 1;
  select * into v_existing from atlas.person_push_assignment_consent_events_v1 where request_id=p_request_id;
  if found then
    if v_existing.binding_id is distinct from v_binding or v_existing.person_id is distinct from v_person
      or v_existing.auth_user_id is distinct from v_user then raise insufficient_privilege; end if;
    if v_existing.enabled is distinct from p_enabled or v_existing.revision-1<>p_expected_revision
      or v_existing.revision is distinct from v_current.revision then
      raise exception 'Consent revision conflict.' using errcode='40001';
    end if;
    return atlas.person_push_assignment_consent_read_internal_v1(v_person,v_user,v_binding);
  end if;
  if coalesce(v_current.revision,0)<>p_expected_revision then
    raise exception 'Consent revision conflict.' using errcode='40001';
  end if;
  -- Repeating the same choice cannot reset the no-backfill boundary.
  if coalesce(v_current.enabled,false)=p_enabled then
    return atlas.person_push_assignment_consent_read_internal_v1(v_person,v_user,v_binding);
  end if;
  insert into atlas.person_push_assignment_consent_events_v1(binding_id,person_id,auth_user_id,revision,request_id,enabled)
    values(v_binding,v_person,v_user,p_expected_revision+1,p_request_id,p_enabled)
    on conflict(request_id) do nothing;
  if not found then raise exception 'Consent request unavailable.' using errcode='42501'; end if;
  return atlas.person_push_assignment_consent_read_internal_v1(v_person,v_user,v_binding);
end; $f$;

-- Compose current source and consent only. A later Clock-authorized claim
-- must repeat both checks and bind the consent revision; this is not a claim.
create function atlas.person_push_assignment_consented_source_internal_v1(p_assignment_event_id uuid)
returns jsonb language plpgsql stable security invoker set search_path=pg_catalog as $f$
declare v_source jsonb; v_person uuid; v_user uuid; v_binding uuid;
  v_consent atlas.person_push_assignment_consent_events_v1%rowtype;
begin
  v_source:=atlas.person_push_assignment_source_internal_v1(p_assignment_event_id);
  if v_source is null then return null; end if;
  v_person:=(v_source->>'recipientPersonId')::uuid;
  v_user:=(v_source->>'recipientAuthUserId')::uuid;
  v_binding:=atlas.person_push_assignment_consent_binding_internal_v1(v_person,v_user);
  if v_binding is null then return null; end if;
  select * into v_consent from atlas.person_push_assignment_consent_events_v1
    where binding_id=v_binding and person_id=v_person and auth_user_id=v_user
    order by revision desc limit 1;
  if not found or not v_consent.enabled or (v_source->>'recordedAt')::timestamptz<=v_consent.recorded_at
    or v_source->>'recordedAt' is null then return null; end if;
  return v_source || jsonb_build_object('consentRevision',v_consent.revision,
    'consentRecordedAt',v_consent.recorded_at,'consentBindingId',v_binding,'deliveryAuthorized',false);
end; $f$;

revoke all on function atlas.person_push_assignment_consent_binding_internal_v1(uuid,uuid),
  atlas.person_push_assignment_consent_read_internal_v1(uuid,uuid,uuid),
  atlas.person_push_assignment_consented_source_internal_v1(uuid) from public,anon,authenticated,service_role;
revoke all on function public.atlas_person_push_assignment_consent_self_v1(),
  public.atlas_person_push_assignment_consent_change_self_v1(boolean,bigint,uuid) from public,anon,authenticated,service_role;
grant execute on function public.atlas_person_push_assignment_consent_self_v1(),
  public.atlas_person_push_assignment_consent_change_self_v1(boolean,bigint,uuid) to authenticated;
COMMIT;
