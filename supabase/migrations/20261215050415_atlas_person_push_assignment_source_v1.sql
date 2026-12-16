begin;
-- Held Atlas #789 source-only bridge. Not a send authorization or scheduler.
-- Exact original assignment event in, minimal current source evidence out.
-- Invoker only; no service, browser, delegated or public execution grant.
create function atlas.person_push_assignment_source_internal_v1(p_assignment_event_id uuid)
returns jsonb language plpgsql stable security invoker set search_path = pg_catalog as $f$
declare
  v_event atlas.personal_task_assignment_revisions_v1%rowtype;
  v_current atlas.personal_task_assignment_revisions_v1%rowtype;
  v_task atlas.task_entries%rowtype;
  v_prior_person uuid;
  v_recipient_user uuid;
  v_principal uuid;
  v_owner uuid;
  v_receipt jsonb;
begin
  if p_assignment_event_id is null then return null; end if;
  select * into v_event from atlas.personal_task_assignment_revisions_v1 r
  where r.id=p_assignment_event_id;
  if not found or v_event.revision<1 or v_event.primary_person_id=v_event.actor_person_id then return null; end if;
  select * into v_current from atlas.personal_task_assignment_revisions_v1 r
  where r.task_id=v_event.task_id order by r.revision desc limit 1;
  if not found or v_current.revision<v_event.revision
    or v_current.primary_person_id is distinct from v_event.primary_person_id
    or exists(select 1 from atlas.personal_task_assignment_revisions_v1 r
      where r.task_id=v_event.task_id and r.revision>v_event.revision
        and r.primary_person_id is distinct from v_event.primary_person_id)
    or (select count(*) from atlas.personal_task_assignment_revisions_v1 r
      where r.task_id=v_event.task_id and r.revision between v_event.revision and v_current.revision)
      <> v_current.revision-v_event.revision+1 then return null; end if;
  -- A participant-only revision preserves the original assignment admission;
  -- leaving and returning to this recipient ends the earlier responsibility.
  select * into v_task from atlas.task_entries t where t.id=v_event.task_id;
  if not found or v_task.status is distinct from 'open' or v_task.archived_at is not null
    or v_task.completed_at is not null then return null; end if;
  -- A completed original must not resurrect its old assignment notification
  -- merely because the same responsibility is later reopened.
  if exists(select 1 from atlas.personal_task_shared_completion_events_v1 c
    where c.task_id=v_event.task_id and c.after_status='done'
      and c.assignment_revision>=v_event.revision) then return null; end if;
  v_owner:=atlas.personal_task_ready_person_v1(v_task.owner_user_id);
  if v_owner is null or v_owner is distinct from v_event.actor_person_id then return null; end if;
  if v_event.revision=1 then
    v_prior_person:=v_owner;
  else
    select r.primary_person_id into v_prior_person from atlas.personal_task_assignment_revisions_v1 r
    where r.task_id=v_event.task_id and r.revision=v_event.revision-1;
    if not found then return null; end if;
  end if;
  -- A participant-only edit, unchanged primary, or return to original owner
  -- is not a newly assigned primary responsibility for this first increment.
  if v_prior_person is null or v_prior_person=v_event.primary_person_id
    or v_owner=v_event.primary_person_id then return null; end if;
  select b.auth_user_id into strict v_recipient_user
  from reality.auth_person_bindings b
  join reality.entities e on e.id=b.person_entity_id and e.entity_kind='person' and e.identity_state='canonical'
  where b.person_entity_id=v_event.primary_person_id and b.binding_state='active' and b.retired_at is null;
  select p.id into strict v_principal from atlas.principals p
  where p.user_id=v_recipient_user and p.status='active' and p.person_id=v_event.primary_person_id;
  -- Reuse the actual recipient's current native disclosure operation; no
  -- impersonated session, invented claim, new ACL, or copied task content.
  v_receipt:=atlas.read_personal_task_assignment_operation_core_v1(v_recipient_user,v_principal,v_task.id);
  if v_receipt->>'ok' is distinct from 'true'
    or v_receipt->>'contractVersion' is distinct from 'personal_task_assignment_read_v1'
    or v_receipt->>'taskId' is distinct from v_task.id::text
    or v_receipt->>'actorPersonId' is distinct from v_event.primary_person_id::text
    or v_receipt->>'ownerPersonId' is distinct from v_owner::text
    or v_receipt->>'primaryPersonId' is distinct from v_event.primary_person_id::text
    or v_receipt->>'revision' is distinct from v_current.revision::text
    or v_receipt->>'assignedToSelf' is distinct from 'true'
    or v_receipt->>'archived' is distinct from 'false'
    or v_receipt->'task'->>'status' is distinct from 'open' then return null; end if;
  -- Evidence only: no task text, endpoint, delivery consent, time or receipt
  -- of display. An eventual claim must repeat this check before dispatch.
  return jsonb_build_object('contractVersion','atlas_person_push_assignment_source_v1',
    'assignmentEventId',v_event.id,'taskId',v_task.id,'assignmentRevision',v_event.revision,
    'currentRevision',v_current.revision,
    'recipientPersonId',v_event.primary_person_id,'recipientAuthUserId',v_recipient_user,
    'recordedAt',v_event.recorded_at,'amendmentRevision',v_task.amendment_revision,
    'deliveryAuthorized',false);
exception when no_data_found or too_many_rows or insufficient_privilege then
  return null;
end; $f$;
revoke all on function atlas.person_push_assignment_source_internal_v1(uuid)
  from public, anon, authenticated, service_role;
commit;
