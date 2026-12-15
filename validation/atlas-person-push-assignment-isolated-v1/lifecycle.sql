-- Actual candidate against synthetic source records, no real delivery.
begin;
do $$
declare a uuid:='00000000-0000-4000-8000-000000000101'; b uuid:='00000000-0000-4000-8000-000000000102'; t uuid:='00000000-0000-4000-8000-000000000301'; e1 uuid:='00000000-0000-4000-8000-000000000401'; e2 uuid:='00000000-0000-4000-8000-000000000402'; e3 uuid:='00000000-0000-4000-8000-000000000403'; e4 uuid:='00000000-0000-4000-8000-000000000404'; r jsonb;
begin
insert into atlas.personal_task_assignment_revisions_v1(id,task_id,revision,primary_person_id,actor_person_id) values(e1,t,1,b,a);
r:=atlas.person_push_assignment_source_internal_v1(e1);
if r->>'assignmentEventId' is distinct from e1::text or r->>'taskId' is distinct from t::text or r->>'recipientPersonId' is distinct from b::text or r->>'deliveryAuthorized' is distinct from 'false' or r ? 'sentence' then raise exception 'Admission failed or over-disclosed'; end if;
if atlas.person_push_assignment_source_internal_v1(e1) is distinct from r then raise exception 'Repeat changed identity'; end if;
insert into atlas.personal_task_assignment_revisions_v1(id,task_id,revision,primary_person_id,actor_person_id) values(e2,t,2,b,a);
if atlas.person_push_assignment_source_internal_v1(e2) is not null or atlas.person_push_assignment_source_internal_v1(e1)->>'currentRevision' is distinct from '2' then raise exception 'Continuous primary identity failed'; end if;
update atlas.task_entries set amendment_revision=1 where id=t;
if atlas.person_push_assignment_source_internal_v1(e1)->>'amendmentRevision' is distinct from '1' then raise exception 'Amendment evidence missing'; end if;
update atlas.fixture_disclosure set allowed=false where task_id=t;
if atlas.person_push_assignment_source_internal_v1(e1) is not null then raise exception 'Revoked access admitted'; end if;
update atlas.fixture_disclosure set allowed=true,receipt_override='{"ok":true}' where task_id=t;
if atlas.person_push_assignment_source_internal_v1(e1) is not null then raise exception 'Malformed receipt admitted'; end if;
update atlas.fixture_disclosure set receipt_override=null where task_id=t;
update reality.auth_person_bindings set retired_at=now() where person_entity_id=b;
if atlas.person_push_assignment_source_internal_v1(e1) is not null then raise exception 'Retired binding admitted'; end if;
update reality.auth_person_bindings set retired_at=null where person_entity_id=b;
update atlas.task_entries set status='done',completed_at=now() where id=t;
if atlas.person_push_assignment_source_internal_v1(e1) is not null then raise exception 'Completed original admitted'; end if;
insert into atlas.personal_task_shared_completion_events_v1 values(t,2,'done');
update atlas.task_entries set status='open',completed_at=null where id=t;
if atlas.person_push_assignment_source_internal_v1(e1) is not null then raise exception 'Reopened original resurrected'; end if;
insert into atlas.personal_task_assignment_revisions_v1(id,task_id,revision,primary_person_id,actor_person_id) values(e3,t,3,a,a),(e4,t,4,b,a);
if atlas.person_push_assignment_source_internal_v1(e1) is not null or atlas.person_push_assignment_source_internal_v1(e3) is not null or atlas.person_push_assignment_source_internal_v1(e4)->>'assignmentEventId' is distinct from e4::text then raise exception 'Reassignment anchor failed'; end if;
update atlas.task_entries set archived_at=now() where id=t;
if atlas.person_push_assignment_source_internal_v1(e4) is not null then raise exception 'Archived original admitted'; end if;
raise notice 'PASS actual SQL admission, replay, continuity, amendment, denial, malformed receipt, binding retirement, completion/reopen, reassignment and archive';
end $$;
rollback;
