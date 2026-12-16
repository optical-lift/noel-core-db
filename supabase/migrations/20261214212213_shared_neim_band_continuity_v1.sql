-- Held: remember successfully opened Band setups, not private practice or attendance.
begin;
create table neim.band_last_setups (
 band_id uuid primary key references neim.bands(id) on delete restrict,
 composition text not null,revision integer not null,tempo numeric not null,
 overrides jsonb not null,count_in boolean not null,beat boolean not null,
 prepared_at timestamptz not null
);
create table neim.band_part_defaults (
 band_id uuid not null references neim.bands(id) on delete restrict,
 membership_id uuid not null references neim.band_memberships(id) on delete restrict,
 instrument text not null,part text not null,
 primary key(band_id,membership_id)
);
create table neim.band_prepared_repertoire (
 band_id uuid not null references neim.bands(id) on delete restrict,
 composition text not null,revision integer not null,last_prepared_at timestamptz not null,
 primary key(band_id,composition,revision)
);
alter table neim.band_last_setups enable row level security;
alter table neim.band_part_defaults enable row level security;
alter table neim.band_prepared_repertoire enable row level security;
revoke all on neim.band_last_setups,neim.band_part_defaults,neim.band_prepared_repertoire from public,anon,authenticated,service_role;

-- Capture only committed, authorized successful Band creates from their actual canonical room.
-- The trigger fires in the same transaction after each admitted assignment; it reads the
-- validated canonical room plan, not caller-supplied defaults or membership identity.
create function neim.remember_band_preparation_v1() returns trigger
language plpgsql set search_path='' as $fn$
declare b uuid;p jsonb;part_record jsonb;t timestamptz:=clock_timestamp();
begin
 select br.band_id,r.plan into strict b,p from neim.band_rehearsals br
 join neim.rehearsal_rooms r on r.id=br.room_id where br.room_id=new.room_id;
 select value into strict part_record from jsonb_array_elements(p->'members') where value->>'id'=new.slot_id;
 insert into neim.band_last_setups(band_id,composition,revision,tempo,overrides,count_in,beat,prepared_at)
 values(b,p->>'id',(p->>'revision')::integer,(p->>'tempo')::numeric,p->'overrides',(p->>'countIn')::boolean,(p->>'beat')::boolean,t)
 on conflict(band_id) do update set composition=excluded.composition,revision=excluded.revision,tempo=excluded.tempo,overrides=excluded.overrides,count_in=excluded.count_in,beat=excluded.beat,prepared_at=excluded.prepared_at;
 insert into neim.band_part_defaults(band_id,membership_id,instrument,part)
 values(b,new.membership_id,part_record->>'instrument',part_record->>'part')
 on conflict(band_id,membership_id) do update set instrument=excluded.instrument,part=excluded.part;
 insert into neim.band_prepared_repertoire(band_id,composition,revision,last_prepared_at)
 values(b,p->>'id',(p->>'revision')::integer,t)
 on conflict(band_id,composition,revision) do update set last_prepared_at=excluded.last_prepared_at;
 return new;
end
$fn$;
revoke all on function neim.remember_band_preparation_v1() from public,anon,authenticated,service_role;
create trigger neim_band_remember_preparation after insert on neim.band_rehearsal_assignments
 for each row execute function neim.remember_band_preparation_v1();

-- Shared Band information only. Current verified musician and active accepted membership.
-- No member preferences from personal snapshots; no names, rooms, tokens, session IDs,
-- attendance, performance claims, or ended/revoked membership defaults in the result.
create function public.neim_band_continuity_v1(p_band uuid) returns jsonb
language plpgsql volatile security definer set search_path='' as $fn$
declare person uuid:=neim.current_person_v1();last_setup jsonb;defaults jsonb;repertoire jsonb;
begin
 perform 1 from neim.musician_self_grants g where g.person_entity_id=person and g.revoked_at is null for share;
 if not found then raise insufficient_privilege;end if;
 perform 1 from neim.bands b where b.id=p_band and b.archived_at is null for share;
 if not found or not exists(select 1 from neim.band_memberships m where m.band_id=p_band and m.person_entity_id=person and m.ended_at is null) then raise insufficient_privilege;end if;
 if neim.current_person_v1() is distinct from person then raise insufficient_privilege;end if;
 select jsonb_build_object('id',s.composition,'revision',s.revision,'tempo',s.tempo,'overrides',s.overrides,'countIn',s.count_in,'beat',s.beat,'preparedAt',s.prepared_at)
 into last_setup from neim.band_last_setups s where s.band_id=p_band;
 select coalesce(jsonb_agg(jsonb_build_object('membership',d.membership_id,'instrument',d.instrument,'part',d.part) order by d.membership_id),'[]'::jsonb)
 into defaults from neim.band_part_defaults d join neim.band_memberships m on m.id=d.membership_id and m.band_id=d.band_id and m.ended_at is null
 join neim.musician_self_grants g on g.person_entity_id=m.person_entity_id and g.revoked_at is null
 join reality.entities e on e.id=m.person_entity_id and e.entity_kind='person' and e.identity_state='canonical' where d.band_id=p_band;
 select coalesce(jsonb_agg(jsonb_build_object('id',r.composition,'revision',r.revision,'preparedAt',r.last_prepared_at) order by r.last_prepared_at desc,r.composition,r.revision),'[]'::jsonb)
 into repertoire from (select * from neim.band_prepared_repertoire q where q.band_id=p_band order by q.last_prepared_at desc,q.composition,q.revision limit 50) r;
 return jsonb_build_object('band',p_band,'lastSetup',last_setup,'parts',defaults,'repertoire',repertoire);
end
$fn$;
revoke all on function public.neim_band_continuity_v1(uuid) from public,anon,authenticated,service_role;
grant execute on function public.neim_band_continuity_v1(uuid) to authenticated;
commit;
