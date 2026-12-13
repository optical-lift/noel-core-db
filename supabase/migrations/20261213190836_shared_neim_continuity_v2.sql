-- Additive continuity contract; uses installed v1 custody and helpers.
-- No grants to real people, new tables, or personal data.
begin;
-- A revoked grant cannot resume a prior offline scope. Keep initial_revision stable for active grant writes.
create function neim.guard_continuity_scope_v2() returns trigger
language plpgsql set search_path = '' as $fn$
begin
 if new.person_entity_id is distinct from old.person_entity_id then
  raise invalid_parameter_value using message='Musician grant identity immutable';
 end if;
 if old.revoked_at is not null and new.revoked_at is null then
  new.initial_revision:=pg_catalog.gen_random_uuid();
 elsif new.initial_revision is distinct from old.initial_revision then
  raise invalid_parameter_value using message='Musician scope rotation requires regrant';
 end if;
 return new;
end
$fn$;
revoke all on function neim.guard_continuity_scope_v2() from public,anon,authenticated,service_role;
create trigger guard_continuity_scope_v2 before update on neim.musician_self_grants
for each row execute function neim.guard_continuity_scope_v2();

create function public.neim_musician_self_read_v2() returns jsonb
language plpgsql stable security definer set search_path = '' as $fn$
declare person uuid := neim.current_person_v1(); result jsonb;
begin
 select jsonb_build_object('scope',g.initial_revision,'revision',coalesce(s.revision,g.initial_revision),
   'snapshot',coalesce(s.snapshot,'{"version":1,"instrument":null,"instruments":{},"practiceMarks":[]}'::jsonb))
 into result from neim.musician_self_grants g left join neim.musician_snapshots s using(person_entity_id)
 where g.person_entity_id=person and g.revoked_at is null;
 if result is null then raise insufficient_privilege using message='Neim access denied'; end if;
 return result;
end
$fn$;


create function public.neim_musician_self_compare_and_set_v2(p_expected_scope uuid,p_expected_revision uuid,p_snapshot jsonb)
returns jsonb language plpgsql volatile security definer set search_path = '' as $fn$
declare person uuid := neim.current_person_v1(); initial uuid; current_revision uuid; normalized jsonb; new_revision uuid;
begin
 select g.initial_revision into initial from neim.musician_self_grants g
 where g.person_entity_id=person and g.revoked_at is null for update;
 if not found or neim.current_person_v1() is distinct from person then
  raise insufficient_privilege using message='Neim access denied';
 end if;
 if p_expected_scope is distinct from initial then
  raise sqlstate 'PT409' using message='Musician scope changed';
 end if;
 select s.revision into current_revision from neim.musician_snapshots s where s.person_entity_id=person;
 current_revision:=coalesce(current_revision,initial);
 if p_expected_revision is distinct from current_revision then
  raise sqlstate 'PT409' using message='Musician revision conflict';
 end if;
 normalized:=neim.normalize_snapshot_v1(p_snapshot);
 new_revision:=pg_catalog.gen_random_uuid();
 insert into neim.musician_snapshots(person_entity_id,revision,snapshot)
 values(person,new_revision,normalized)
 on conflict(person_entity_id) do update set revision=excluded.revision,snapshot=excluded.snapshot,updated_at=now();
 return jsonb_build_object('scope',initial,'revision',new_revision,'snapshot',normalized);
end
$fn$;

revoke all on function public.neim_musician_self_read_v2() from public,anon,authenticated,service_role;
revoke all on function public.neim_musician_self_compare_and_set_v2(uuid,uuid,jsonb) from public,anon,authenticated,service_role;
grant execute on function public.neim_musician_self_read_v2() to authenticated;
grant execute on function public.neim_musician_self_compare_and_set_v2(uuid,uuid,jsonb) to authenticated;
commit;
