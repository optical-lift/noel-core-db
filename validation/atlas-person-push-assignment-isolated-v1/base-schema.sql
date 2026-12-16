-- Disposable dependency fixture, NOT signed/current-schema proof.
create role anon nologin;
create role authenticated nologin;
create role service_role nologin;
create schema atlas;
create schema reality;
create table reality.entities(id uuid primary key,entity_kind text,identity_state text);
create table reality.auth_person_bindings(auth_user_id uuid,person_entity_id uuid,binding_state text,retired_at timestamptz);
create table atlas.principals(id uuid primary key,user_id uuid,person_id uuid,status text);
create table atlas.task_entries(id uuid primary key,owner_user_id uuid,status text,archived_at timestamptz,completed_at timestamptz,amendment_revision bigint default 0,sentence text);
create table atlas.personal_task_assignment_revisions_v1(id uuid primary key,task_id uuid,revision bigint,primary_person_id uuid,actor_person_id uuid,recorded_at timestamptz default now(),unique(task_id,revision));
create table atlas.personal_task_shared_completion_events_v1(task_id uuid,assignment_revision bigint,after_status text);
create table atlas.fixture_disclosure(task_id uuid,user_id uuid,allowed boolean,receipt_override jsonb,primary key(task_id,user_id));
create function atlas.personal_task_ready_person_v1(p_user uuid) returns uuid language sql stable as $$
select person_entity_id from reality.auth_person_bindings where auth_user_id=p_user and binding_state='active' and retired_at is null
$$;
-- Explicit stub of the native access boundary; exercise true signed core separately.
create function atlas.read_personal_task_assignment_operation_core_v1(p_user uuid,p_principal uuid,p_task uuid) returns jsonb language plpgsql stable as $$
declare d atlas.fixture_disclosure%rowtype; r atlas.personal_task_assignment_revisions_v1%rowtype;t atlas.task_entries%rowtype;
begin
select * into d from atlas.fixture_disclosure where task_id=p_task and user_id=p_user;
if not found or d.allowed is distinct from true then raise insufficient_privilege; end if;
if d.receipt_override is not null then return d.receipt_override; end if;
select * into r from atlas.personal_task_assignment_revisions_v1 where task_id=p_task order by revision desc limit 1;
select * into t from atlas.task_entries where id=p_task;
return jsonb_build_object('ok',true,'contractVersion','personal_task_assignment_read_v1','taskId',p_task,'actorPersonId',atlas.personal_task_ready_person_v1(p_user),'ownerPersonId',atlas.personal_task_ready_person_v1(t.owner_user_id),'primaryPersonId',r.primary_person_id,'revision',r.revision,'assignedToSelf',true,'archived',t.archived_at is not null,'task',jsonb_build_object('status',t.status,'sentence',t.sentence));
end;$$;
insert into reality.entities values ('00000000-0000-4000-8000-000000000101','person','canonical'),('00000000-0000-4000-8000-000000000102','person','canonical');
insert into reality.auth_person_bindings values ('00000000-0000-4000-8000-000000000001','00000000-0000-4000-8000-000000000101','active',null),('00000000-0000-4000-8000-000000000002','00000000-0000-4000-8000-000000000102','active',null);
insert into atlas.principals values ('00000000-0000-4000-8000-000000000202','00000000-0000-4000-8000-000000000002','00000000-0000-4000-8000-000000000102','active');
insert into atlas.task_entries(id,owner_user_id,status,sentence) values ('00000000-0000-4000-8000-000000000301','00000000-0000-4000-8000-000000000001','open','Private synthetic Task');
insert into atlas.fixture_disclosure values ('00000000-0000-4000-8000-000000000301','00000000-0000-4000-8000-000000000002',true,null);
