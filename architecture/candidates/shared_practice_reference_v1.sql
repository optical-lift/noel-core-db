-- REVIEW CANDIDATE ONLY. Not a numbered migration; do not run on production.
-- Shared lane: Noel publication + verified Atlas identity. No private research copied.
create schema practice_reference;
revoke all on schema practice_reference from public, anon, authenticated, service_role;
create table practice_reference.memberships (
 auth_user_id uuid not null references auth.users(id),
 person_id uuid not null,
 granted_at timestamptz not null default now(),
 revoked_at timestamptz,
 primary key(auth_user_id,person_id),
 check(revoked_at is null or revoked_at >= granted_at)
);
create table practice_reference.revisions (
 revision_id uuid primary key,
 root_id text not null,
 approved_at timestamptz,
 approval_receipt text,
 is_current boolean not null default false,
 check((approved_at is null and approval_receipt is null and not is_current) or (approved_at is not null and nullif(btrim(approval_receipt),'') is not null))
);
create unique index practice_reference_one_current on practice_reference.revisions(is_current) where is_current;
create table practice_reference.nodes (
 revision_id uuid not null references practice_reference.revisions,
 id text not null check(length(btrim(id))>0),
 label text not null check(length(btrim(label))>0),
 description text,
 is_term boolean not null default false,
 aliases text[] not null default '{}',
 primary key(revision_id,id)
);
alter table practice_reference.revisions add foreign key(revision_id,root_id) references practice_reference.nodes(revision_id,id) deferrable initially deferred;
create table practice_reference.edges (
 revision_id uuid not null,
 parent_id text not null,
 child_id text not null,
 ordinal integer not null check(ordinal>=0),
 primary key(revision_id,parent_id,child_id),
 unique(revision_id,parent_id,ordinal),
 foreign key(revision_id,parent_id) references practice_reference.nodes,
 foreign key(revision_id,child_id) references practice_reference.nodes,
 check(parent_id<>child_id)
);
create table practice_reference.pathways (
 revision_id uuid not null references practice_reference.revisions,
 id text not null,
 label text not null,
 aliases text[] not null default '{}',
 primary key(revision_id,id)
);
create table practice_reference.destinations (
 revision_id uuid not null,
 pathway_id text not null,
 node_id text not null,
 ordinal integer not null check(ordinal>=0),
 primary key(revision_id,pathway_id,node_id),
 unique(revision_id,pathway_id,ordinal),
 foreign key(revision_id,pathway_id) references practice_reference.pathways,
 foreign key(revision_id,node_id) references practice_reference.nodes
);
alter table practice_reference.memberships enable row level security;
alter table practice_reference.revisions enable row level security;
alter table practice_reference.nodes enable row level security;
alter table practice_reference.edges enable row level security;
alter table practice_reference.pathways enable row level security;
alter table practice_reference.destinations enable row level security;
revoke all on all tables in schema practice_reference from public, anon, authenticated, service_role;
-- No publication or membership write API in this slice.

-- Freeze reviewed content, including against concurrent draft edits.
create function practice_reference.guard_revision_v1() returns trigger
language plpgsql set search_path=pg_catalog as $$
begin
 if old.approved_at is not null then
  if tg_op='DELETE' then raise exception 'approved revision is immutable' using errcode='55000'; end if;
  if (new.revision_id,new.root_id,new.approved_at,new.approval_receipt) is distinct from
     (old.revision_id,old.root_id,old.approved_at,old.approval_receipt) then
   raise exception 'approved revision is immutable' using errcode='55000';
  end if;
 end if;
 if tg_op='DELETE' then return old; end if;
 return new;
end $$;
create trigger freeze_revision before update or delete on practice_reference.revisions
for each row execute function practice_reference.guard_revision_v1();
create function practice_reference.guard_content_v1() returns trigger
language plpgsql set search_path=pg_catalog as $$
declare rid uuid; approved timestamptz;
begin
 if tg_op='UPDATE' and new.revision_id<>old.revision_id then
  raise exception 'revision reassignment forbidden' using errcode='55000';
 end if;
 if tg_op='DELETE' then rid:=old.revision_id; else rid:=new.revision_id; end if;
 select approved_at into approved from practice_reference.revisions where revision_id=rid for update;
 if approved is not null then raise exception 'approved content is immutable' using errcode='55000'; end if;
 if tg_op='DELETE' then return old; end if;
 return new;
end $$;
create trigger freeze_nodes before insert or update or delete on practice_reference.nodes for each row execute function practice_reference.guard_content_v1();
create trigger freeze_edges before insert or update or delete on practice_reference.edges for each row execute function practice_reference.guard_content_v1();
create trigger freeze_pathways before insert or update or delete on practice_reference.pathways for each row execute function practice_reference.guard_content_v1();
create trigger freeze_destinations before insert or update or delete on practice_reference.destinations for each row execute function practice_reference.guard_content_v1();
revoke all on function practice_reference.guard_revision_v1(),practice_reference.guard_content_v1() from public,anon,authenticated,service_role;

create function practice_reference.read_self_v1() returns jsonb
language plpgsql security definer set search_path = pg_catalog as $$
declare u uuid; p uuid; r uuid; root text;
begin
 u := atlas.require_private_carrier_signed_user_v1();
 p := atlas.current_person_id_v1();
 if p is null or not exists(select 1 from practice_reference.memberships m where m.auth_user_id=u and m.person_id=p and m.revoked_at is null) then
  return jsonb_build_object('contractVersion','practice-reference-v1','status','unavailable');
 end if;
 select revision_id,root_id into r,root from practice_reference.revisions where is_current and approved_at is not null;
 if r is null then return jsonb_build_object('contractVersion','practice-reference-v1','status','unavailable'); end if;
 return jsonb_build_object(
 'contractVersion','practice-reference-v1','status','available','rootId',root,'revisionId',r,
 'nodes',coalesce((select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('id',n.id,'label',n.label,'description',n.description,'children',coalesce((select jsonb_agg(e.child_id order by e.ordinal) from practice_reference.edges e where e.revision_id=r and e.parent_id=n.id),'[]'::jsonb))) order by n.id) from practice_reference.nodes n where n.revision_id=r),'[]'::jsonb),
 'terms',coalesce((select jsonb_agg(jsonb_build_object('id',n.id,'aliases',n.aliases) order by n.id) from practice_reference.nodes n where n.revision_id=r and n.is_term),'[]'::jsonb),
 'pathways',coalesce((select jsonb_agg(jsonb_build_object('id',w.id,'label',w.label,'aliases',w.aliases,'destinationIds',coalesce((select jsonb_agg(d.node_id order by d.ordinal) from practice_reference.destinations d where d.revision_id=r and d.pathway_id=w.id),'[]'::jsonb)) order by w.id) from practice_reference.pathways w where w.revision_id=r),'[]'::jsonb)
 );
end $$;
revoke all on function practice_reference.read_self_v1() from public, anon, authenticated, service_role;
grant usage on schema practice_reference to authenticated;
grant execute on function practice_reference.read_self_v1() to authenticated;
create function public.practice_reference_self_v1() returns jsonb
language sql security invoker set search_path = pg_catalog as $$
 select practice_reference.read_self_v1();
$$;
revoke all on function public.practice_reference_self_v1() from public, anon, authenticated, service_role;
grant execute on function public.practice_reference_self_v1() to authenticated;
