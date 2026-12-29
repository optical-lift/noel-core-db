-- REVIEW CANDIDATE ONLY. Depends on shared_practice_reference_v1.sql (#3972).
-- Not a migration; no execution or release authorized. No private research copied.
-- Working inquiry is not a person, canonical encounter, clinical diagnosis or outcome.
create table practice.portal_working_inquiries (
 id uuid primary key,
 owner_auth_user_id uuid not null,
 owner_person_id uuid not null,
 revision_id uuid not null references practice_reference.revisions(revision_id),
 mode text not null check(mode in ('real','fictional')),
 subject_label text check(subject_label is null or length(subject_label) between 1 and 160),
 status text not null check(status in ('active','paused','concluded','discarded')),
 version bigint not null check(version>0),
 document jsonb not null check(jsonb_typeof(document)='object' and octet_length(document::text)<=262144),
 last_request_id uuid not null,
 updated_at timestamptz not null default clock_timestamp(),
 foreign key(owner_auth_user_id,owner_person_id) references practice_reference.memberships(auth_user_id,person_id),
 check(mode='real' or subject_label is null)
);
create index portal_working_inquiries_owner on practice.portal_working_inquiries(owner_auth_user_id,owner_person_id,updated_at desc);
alter table practice.portal_working_inquiries enable row level security;
revoke all on table practice.portal_working_inquiries from public,anon,authenticated,service_role;

-- Single projection expression, including for an old approved edition pinned to an owned inquiry.
create function practice_reference.project_approved_revision_v1(r uuid) returns jsonb
language plpgsql stable set search_path=pg_catalog as $$
declare root text;
begin
 select root_id into root from practice_reference.revisions where revision_id=r and approved_at is not null;
 if root is null then return jsonb_build_object('contractVersion','practice-reference-v1','status','unavailable'); end if;
 return jsonb_build_object(
 'contractVersion','practice-reference-v1','status','available','rootId',root,'revisionId',r,
 'nodes',coalesce((select jsonb_agg(jsonb_strip_nulls(jsonb_build_object('id',n.id,'label',n.label,'description',n.description,'children',coalesce((select jsonb_agg(e.child_id order by e.ordinal) from practice_reference.edges e where e.revision_id=r and e.parent_id=n.id),'[]'::jsonb))) order by n.id) from practice_reference.nodes n where n.revision_id=r),'[]'::jsonb),
 'terms',coalesce((select jsonb_agg(jsonb_build_object('id',n.id,'aliases',n.aliases) order by n.id) from practice_reference.nodes n where n.revision_id=r and n.is_term),'[]'::jsonb),
 'pathways',coalesce((select jsonb_agg(jsonb_build_object('id',w.id,'label',w.label,'aliases',w.aliases,'destinationIds',coalesce((select jsonb_agg(d.node_id order by d.ordinal) from practice_reference.destinations d where d.revision_id=r and d.pathway_id=w.id),'[]'::jsonb)) order by w.id) from practice_reference.pathways w where w.revision_id=r),'[]'::jsonb)
 );
end $$;
revoke all on function practice_reference.project_approved_revision_v1(uuid) from public,anon,authenticated,service_role;
-- Preserve the original current-edition authorization and public contract.
create or replace function practice_reference.read_self_v1() returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
declare u uuid; p uuid; r uuid;
begin
 u:=atlas.require_private_carrier_signed_user_v1();
 p:=atlas.current_person_id_v1();
 if p is null or not exists(select 1 from practice_reference.memberships m where m.auth_user_id=u and m.person_id=p and m.revoked_at is null) then
  return jsonb_build_object('contractVersion','practice-reference-v1','status','unavailable');
 end if;
 select revision_id into r from practice_reference.revisions where is_current and approved_at is not null;
 return practice_reference.project_approved_revision_v1(r);
end $$;

-- Resolve a scope's identity without changing its applied meaning when detached.
create function practice_reference.inquiry_scopes_v1(doc jsonb) returns table(scope_id text,scope jsonb)
language sql immutable set search_path=pg_catalog as $$
 select 'visit:'||k,v from jsonb_each(coalesce(doc->'model'->'occurrenceResolutions','{}')) as e(k,v)
 union all
 select 'group:'||(v->>'id'),v from jsonb_array_elements(coalesce(doc->'model'->'groups','[]')||coalesce(doc->'model'->'detachedScopes','[]')) as e(v)
$$;
revoke all on function practice_reference.inquiry_scopes_v1(jsonb) from public,anon,authenticated,service_role;

-- Browser-safe integer identities. No scalar coercion or decimal IDs.
create function practice_reference.inquiry_index_v1(j jsonb, lower_bound bigint default 1) returns boolean
language sql immutable set search_path=pg_catalog as $$
 select case when jsonb_typeof(j)='number' and length(j::text)<=16 and j::text ~ '^(0|[1-9][0-9]*)$'
   then j::text::numeric between lower_bound and 9007199254740991 else false end
$$;
revoke all on function practice_reference.inquiry_index_v1(jsonb,bigint) from public,anon,authenticated,service_role;

-- The document is practitioner-entered working state, not clinical truth.
-- Source-level invariants; exact signed and structural proof remains a release gate.
create function practice_reference.validate_inquiry_document_v1(r uuid,doc jsonb,prior jsonb) returns void
language plpgsql set search_path=pg_catalog as $$
declare m jsonb; v jsonb; s record; a jsonb; old_s record; old_a jsonb; new_s jsonb; new_a jsonb; ref text;
 old_v jsonb; new_v jsonb; order_row record; order_key jsonb; last_id bigint:=0; group_id text;
begin
 if doc is null or jsonb_typeof(doc)<>'object' or octet_length(doc::text)>262144 or
    exists(select 1 from jsonb_object_keys(doc) k where k not in ('model','annotations','displayOrders')) then raise exception 'invalid inquiry document' using errcode='22023'; end if;
 m:=doc->'model';
 if jsonb_typeof(m) is distinct from 'object' or jsonb_typeof(m->'visits') is distinct from 'array' or
    jsonb_typeof(doc->'annotations') is distinct from 'object' or jsonb_typeof(doc->'displayOrders') is distinct from 'object' or
    not practice_reference.inquiry_index_v1(m->'next') or
    m->'active' is distinct from 'true'::jsonb or
    (m ? 'nextGroup' and not practice_reference.inquiry_index_v1(m->'nextGroup')) or
    (m ? 'groups' and jsonb_typeof(m->'groups') is distinct from 'array') or
    (m ? 'detachedScopes' and jsonb_typeof(m->'detachedScopes') is distinct from 'array') or
    (m ? 'occurrenceResolutions' and jsonb_typeof(m->'occurrenceResolutions') is distinct from 'object') or
    exists(select 1 from jsonb_object_keys(m) k where k not in ('active','cursor','next','visits','nextGroup','groups','detachedScopes','occurrenceResolutions'))
 then raise exception 'invalid inquiry state' using errcode='22023'; end if;
 if jsonb_array_length(m->'visits')>1000 then raise exception 'invalid occurrence count' using errcode='22023'; end if;
 for v in select value from jsonb_array_elements(m->'visits') loop
  if jsonb_typeof(v) is distinct from 'object' then raise exception 'invalid occurrence object' using errcode='22023'; end if;
  if not practice_reference.inquiry_index_v1(v->'id') or (v->>'id')::bigint<=last_id or (v->>'id')::bigint >= (m->>'next')::bigint or
     v->'selected' is distinct from 'true'::jsonb or
     (v->>'parent' is not null and not practice_reference.inquiry_index_v1(v->'parent')) or
     (v->>'groupId' is not null and not practice_reference.inquiry_index_v1(v->'groupId')) or
     (v->>'formerGroupId' is not null and not practice_reference.inquiry_index_v1(v->'formerGroupId')) or
     (v->>'groupId' is not null and v->>'formerGroupId' is not null) or
     (v ? 'thread' and not practice_reference.inquiry_index_v1(v->'thread',0)) or
     jsonb_typeof(v->'conceptId') is distinct from 'string' or
     jsonb_typeof(v->'path') is distinct from 'array' or jsonb_array_length(v->'path')=0 or
     v->'path'->>-1 is distinct from v->>'conceptId' or
     exists(select 1 from jsonb_object_keys(v) k where k not in ('id','parent','conceptId','selected','path','groupId','formerGroupId','thread')) or
     (v->>'parent' is not null and not exists(select 1 from jsonb_array_elements(m->'visits') as e(item)
       where item->>'id'=v->>'parent' and (item->>'id')::bigint<(v->>'id')::bigint
        and item->>'groupId' is not distinct from v->>'groupId'
        and item->>'formerGroupId' is not distinct from v->>'formerGroupId'))
  then raise exception 'invalid occurrence or parent scope' using errcode='22023'; end if;
  last_id:=(v->>'id')::bigint;
  -- Search/direct navigation can jump between approved nodes; the recorded
  -- breadcrumb is not a claim that every consecutive pair is a causal edge.
  if exists(select 1 from jsonb_array_elements(v->'path') e(item) where jsonb_typeof(item) is distinct from 'string') then raise exception 'invalid reference path' using errcode='22023'; end if;
  for ref in select value from jsonb_array_elements_text(v->'path') loop
   if not exists(select 1 from practice_reference.nodes n where n.revision_id=r and n.id=ref) then raise exception 'unknown reference' using errcode='22023'; end if;
  end loop;
  if (v->>'groupId' is not null and not exists(select 1 from jsonb_array_elements(coalesce(m->'groups','[]')) g(item) where item->>'id'=v->>'groupId'))
   or (v->>'formerGroupId' is not null and not exists(select 1 from jsonb_array_elements(coalesce(m->'detachedScopes','[]')) g(item) where item->>'id'=v->>'formerGroupId'))
  then raise exception 'occurrence has no matching scope' using errcode='22023'; end if;
 end loop;
 if (m->>'cursor' is not null and (not practice_reference.inquiry_index_v1(m->'cursor') or not exists(select 1 from jsonb_array_elements(m->'visits') as e(item) where item->>'id'=m->>'cursor'))) or
    exists(select 1 from practice_reference.inquiry_scopes_v1(doc) group by scope_id having count(*)>1)
 then raise exception 'invalid cursor or duplicate resolution scope' using errcode='22023'; end if;
 for s in select * from practice_reference.inquiry_scopes_v1(doc) loop
  if jsonb_typeof(s.scope) is distinct from 'object' then raise exception 'invalid resolution object' using errcode='22023'; end if;
  if jsonb_typeof(s.scope->'actions') is distinct from 'array' or jsonb_typeof(s.scope->'rechecks') is distinct from 'object' or
     (s.scope ? 'concludedForNow' and jsonb_typeof(s.scope->'concludedForNow') is distinct from 'boolean') or
     (s.scope->>'targetId' is not null and (not practice_reference.inquiry_index_v1(s.scope->'targetId') or not exists(select 1 from jsonb_array_elements(m->'visits') as e(item) where item->>'id'=s.scope->>'targetId'))) or
     (s.scope->>'targetId' is null and (jsonb_array_length(s.scope->'actions')>0 or s.scope->'concludedForNow'='true'::jsonb)) or
     exists(select 1 from jsonb_array_elements(s.scope->'actions') as e(item) group by item->>'conceptId' having count(*)>1)
  then raise exception 'invalid resolution scope' using errcode='22023'; end if;
  if s.scope_id like 'visit:%' then
   if s.scope->>'targetId' is distinct from substring(s.scope_id from 7) or
      exists(select 1 from jsonb_object_keys(s.scope) k where k not in ('targetId','actions','rechecks','concludedForNow')) or
      not exists(select 1 from jsonb_array_elements(m->'visits') e(item) where item->>'id'=s.scope->>'targetId' and item->>'groupId' is null and item->>'formerGroupId' is null)
   then raise exception 'invalid individual resolution' using errcode='22023'; end if;
  else
   if not practice_reference.inquiry_index_v1(s.scope->'id') or not practice_reference.inquiry_index_v1(m->'nextGroup') or (s.scope->>'id')::bigint >= (m->>'nextGroup')::bigint or
      exists(select 1 from jsonb_object_keys(s.scope) k where k not in ('id','members','targetId','actions','rechecks','concludedForNow')) or
      jsonb_typeof(s.scope->'members') is distinct from 'array' or jsonb_array_length(s.scope->'members')<2 or
      exists(select 1 from jsonb_array_elements(s.scope->'members') as e(member) where not practice_reference.inquiry_index_v1(member) or not exists(select 1 from jsonb_array_elements(m->'visits') as vj(item) where item->'id'=member and item->>'groupId' is null and item->>'formerGroupId' is null)) or
      exists(select 1 from jsonb_array_elements(s.scope->'members') as e(member) group by member having count(*)>1)
   then raise exception 'invalid shared members' using errcode='22023'; end if;
   if s.scope->>'targetId' is not null and not exists(select 1 from jsonb_array_elements(m->'visits') as e(item)
      where item->>'id'=s.scope->>'targetId' and (s.scope->'members' @> jsonb_build_array(item->'id') or (item->>'groupId'=s.scope->>'id' and exists(select 1 from jsonb_array_elements(coalesce(m->'groups','[]')) active_g(g) where g->>'id'=s.scope->>'id')) or (item->>'formerGroupId'=s.scope->>'id' and exists(select 1 from jsonb_array_elements(coalesce(m->'detachedScopes','[]')) former_g(g) where g->>'id'=s.scope->>'id'))))
   then raise exception 'invalid shared target' using errcode='22023'; end if;
  end if;
  if exists(select 1 from jsonb_each(s.scope->'rechecks') as e(k,result) where jsonb_typeof(result) is distinct from 'string' or result#>>'{}' not in ('resolved','unresolved','undetermined') or
     (s.scope_id like 'visit:%' and k<>s.scope->>'targetId') or
     (s.scope_id like 'group:%' and k<>'group' and not exists(select 1 from jsonb_array_elements_text(s.scope->'members') as e(member) where member=k)))
     or (s.scope->'rechecks'<>'{}'::jsonb and not exists(select 1 from jsonb_array_elements(s.scope->'actions') as e(item) where item->'completed'='true'::jsonb))
  then raise exception 'invalid reported recheck' using errcode='22023'; end if;
  for a in select value from jsonb_array_elements(s.scope->'actions') loop
   if jsonb_typeof(a) is distinct from 'object' then raise exception 'invalid modality object' using errcode='22023'; end if;
   if jsonb_typeof(a->'completed') is distinct from 'boolean' or jsonb_typeof(a->'conceptId') is distinct from 'string' or
      exists(select 1 from jsonb_object_keys(a) k where k not in ('conceptId','completed','applicationPath','references','note','completion')) or
      not exists(select 1 from practice_reference.edges where revision_id=r and parent_id='action:address' and child_id=a->>'conceptId') or
      (a ? 'note' and (jsonb_typeof(a->'note')<>'string' or length(a->>'note')>16000)) or
      (a ? 'references' and jsonb_typeof(a->'references') is distinct from 'array')
   then raise exception 'invalid modality' using errcode='22023'; end if;
   if a ? 'applicationPath' then
    if jsonb_typeof(a->'applicationPath')<>'array' or jsonb_array_length(a->'applicationPath')<2 or a->'applicationPath'->>0 is distinct from a->>'conceptId' or
       a->'applicationPath'->>-1 not like 'application:%' or
       ((a->>'conceptId') ~ '^action:modality_[0-9]+$' and left(a->'applicationPath'->>-1,length('application:'||substring(a->>'conceptId' from 8)||'-')) is distinct from 'application:'||substring(a->>'conceptId' from 8)||'-') or
       exists(select 1 from jsonb_array_elements(a->'applicationPath') e(item) where jsonb_typeof(item) is distinct from 'string' or item#>>'{}' ~ '^(scripture:|research:|comparison:|resource:)') or
       exists(select 1 from jsonb_array_elements_text(a->'applicationPath') with ordinality x(id,i)
         where i>1 and not exists(select 1 from practice_reference.edges e where e.revision_id=r and e.child_id=x.id and e.parent_id=a->'applicationPath'->>((x.i-2)::integer)))
    then raise exception 'invalid application path' using errcode='22023'; end if;
   end if;
   if exists(select 1 from jsonb_array_elements(coalesce(a->'references','[]')) e(item) where jsonb_typeof(item) is distinct from 'string') or
      exists(select 1 from jsonb_array_elements(coalesce(a->'references','[]')) e(item) group by item having count(*)>1)
   then raise exception 'invalid attachment list' using errcode='22023'; end if;
   if jsonb_array_length(coalesce(a->'references','[]'))>0 and not (a ? 'applicationPath') and exists(
     with recursive reachable(id) as (
       select a->>'conceptId'
       union
       select e.child_id from reachable t join practice_reference.edges e on e.revision_id=r and e.parent_id=t.id
       where t.id=a->>'conceptId' or t.id like 'operation:%'
     ) select 1 from reachable where id like 'application:%'
   ) then raise exception 'select an application before attaching a reference' using errcode='22023'; end if;
   for ref in select value from jsonb_array_elements_text(coalesce(a->'references','[]')) loop
    if ref !~ '^(scripture:|research:|comparison:)' or not exists(select 1 from practice_reference.nodes n where n.revision_id=r and n.id=ref) then raise exception 'invalid attachment' using errcode='22023'; end if;
   end loop;
   if a ? 'completion' and (jsonb_typeof(a->'completion') is distinct from 'object' or
      a->'completed' is distinct from 'true'::jsonb or a->'completion'->>'kind' is distinct from 'read_aloud' or
      exists(select 1 from jsonb_object_keys(a->'completion') k where k not in ('kind','referenceId')) or
      not coalesce(a->'references' ? (a->'completion'->>'referenceId'),false) or
      not exists(select 1 from practice_reference.nodes n where n.revision_id=r and n.id=a->'completion'->>'referenceId' and n.id like 'scripture:%' and nullif(btrim(n.description),'') is not null))
   then raise exception 'invalid read-aloud receipt' using errcode='22023'; end if;
  end loop;
 end loop;
 -- A current member belongs to at most one active shared scope and has no
 -- independent resolution. Detached original members may be investigated again.
 if exists(select 1 from jsonb_array_elements(coalesce(m->'groups','[]')) g(item)
   cross join lateral jsonb_array_elements(g.item->'members') e(member) group by member having count(*)>1)
 or exists(select 1 from jsonb_array_elements(coalesce(m->'groups','[]')) g(item)
   cross join lateral jsonb_array_elements_text(g.item->'members') e(member)
   where coalesce(m->'occurrenceResolutions','{}') ? member)
 then raise exception 'conflicting active resolution scopes' using errcode='22023'; end if;
 if exists(select 1 from jsonb_each(doc->'annotations') as e(k,item)
    where k !~ '^[0-9]+$' or not exists(select 1 from jsonb_array_elements(m->'visits') as vj(vv) where vv->>'id'=k)
       or jsonb_typeof(item)<>'object' or
       exists(select 1 from jsonb_each(item) as f(field,val) where
         field not in ('note','source','link','observation','observationSource','attention','deferredNote')
         or jsonb_typeof(val)<>'string' or length(val#>>'{}')>16000)
       or (item ? 'attention' and item->>'attention' not in ('','deferred'))
       or (item ? 'observationSource' and item->>'observationSource' not in ('','Person reported','Direct observation','Measurement','Laboratory finding','Muscle-testing response','Interpretation')))
 then raise exception 'invalid occurrence writing' using errcode='22023'; end if;
 for order_row in select key,value from jsonb_each(doc->'displayOrders') loop
  if length(order_row.key)>128 or jsonb_typeof(order_row.value) is distinct from 'array' then raise exception 'invalid display order' using errcode='22023'; end if;
  order_key:=order_row.key::jsonb;
  if jsonb_typeof(order_key) is distinct from 'array' or jsonb_array_length(order_key)<>2 or
     (order_key->0<>'null'::jsonb and not practice_reference.inquiry_index_v1(order_key->0)) or
     (order_key->1<>'null'::jsonb and not practice_reference.inquiry_index_v1(order_key->1)) or
     order_row.key <> '['||coalesce(order_key->>0,'null')||','||coalesce(order_key->>1,'null')||']' or
     exists(select 1 from jsonb_array_elements(order_row.value) e(item) group by item having count(*)>1) or
     exists(select 1 from jsonb_array_elements(order_row.value) e(item) where not practice_reference.inquiry_index_v1(item) or
       not exists(select 1 from jsonb_array_elements(m->'visits') vj(vv) where vv->'id'=item and vv->>'parent' is not distinct from order_key->>0 and vv->>'groupId' is not distinct from order_key->>1))
  then raise exception 'invalid display order member' using errcode='22023'; end if;
 end loop;
 if prior is not null then
  if (m->>'next')::bigint < (prior->'model'->>'next')::bigint or coalesce((m->>'nextGroup')::bigint,1)<coalesce((prior->'model'->>'nextGroup')::bigint,1) then raise exception 'identity counters cannot move backward' using errcode='55000'; end if;
  for old_v in select value from jsonb_array_elements(prior->'model'->'visits') loop
   select item into new_v from jsonb_array_elements(m->'visits') e(item) where item->'id'=old_v->'id';
   if new_v is null then
    if old_v->>'groupId' is not null or old_v->>'formerGroupId' is not null or exists(select 1 from practice_reference.inquiry_scopes_v1(prior) q where q.scope->'targetId'=old_v->'id' or coalesce(q.scope->'members','[]') @> jsonb_build_array(old_v->'id'))
    then raise exception 'scoped occurrence cannot be removed' using errcode='55000'; end if;
   elsif new_v is distinct from old_v and not (
     old_v->>'groupId' is not null and new_v->>'groupId' is null and new_v->>'formerGroupId'=old_v->>'groupId'
     and new_v-'groupId'-'formerGroupId'=old_v-'groupId'-'formerGroupId'
     and exists(select 1 from jsonb_array_elements(coalesce(m->'detachedScopes','[]')) e(item) where item->>'id'=old_v->>'groupId'))
   then raise exception 'recorded occurrence cannot be reassigned' using errcode='55000'; end if;
  end loop;
  if exists(select 1 from jsonb_array_elements(m->'visits') e(item) where (item->>'id')::bigint < (prior->'model'->>'next')::bigint and not exists(select 1 from jsonb_array_elements(prior->'model'->'visits') o(old_item) where old_item->'id'=item->'id'))
  then raise exception 'retired occurrence identity cannot be reused' using errcode='55000'; end if;
  for old_s in select * from practice_reference.inquiry_scopes_v1(prior) loop
   select scope into new_s from practice_reference.inquiry_scopes_v1(doc) where scope_id=old_s.scope_id;
   if new_s is null then
    if old_s.scope_id not like 'visit:%' or jsonb_array_length(old_s.scope->'actions')>0 or old_s.scope->'concludedForNow'='true'::jsonb or old_s.scope->'rechecks'<>'{}'::jsonb or
       not exists(select 1 from jsonb_array_elements(coalesce(m->'groups','[]')||coalesce(m->'detachedScopes','[]')) e(item) where item->'members' @> jsonb_build_array(old_s.scope->'targetId'))
    then raise exception 'existing resolution cannot be removed' using errcode='55000'; end if;
    continue;
   end if;
   if old_s.scope->>'targetId' is not null and new_s->'targetId' is distinct from old_s.scope->'targetId' then raise exception 'resolution target cannot change' using errcode='55000'; end if;
   if old_s.scope_id like 'group:%' then
    group_id:=old_s.scope->>'id';
    if exists(select 1 from jsonb_array_elements(coalesce(prior->'model'->'detachedScopes','[]')) e(item) where item->>'id'=group_id) and
       (new_s is distinct from old_s.scope or not exists(select 1 from jsonb_array_elements(coalesce(m->'detachedScopes','[]')) e(item) where item->>'id'=group_id))
    then raise exception 'detached scope cannot be changed or restored' using errcode='55000'; end if;
    if (old_s.scope->>'targetId' is not null and new_s->'members' is distinct from old_s.scope->'members') or
       (old_s.scope->>'targetId' is null and not ((new_s->'members') @> (old_s.scope->'members')))
    then raise exception 'shared scope members cannot be removed or reassigned' using errcode='55000'; end if;
   end if;
   for old_a in select value from jsonb_array_elements(old_s.scope->'actions') loop
    select value into new_a from jsonb_array_elements(new_s->'actions') where value->>'conceptId'=old_a->>'conceptId';
    if new_a is null or (old_a->'completed'='true'::jsonb and new_a-'note' is distinct from old_a-'note') or
       (jsonb_array_length(coalesce(old_a->'references','[]'))>0 and (new_a->'applicationPath' is distinct from old_a->'applicationPath' or not (coalesce(new_a->'references','[]') @> (old_a->'references'))))
    then raise exception 'chosen or performed action cannot be removed or reassigned' using errcode='55000'; end if;
   end loop;
   if exists(select 1 from jsonb_object_keys(old_s.scope->'rechecks') k where not (new_s->'rechecks' ? k))
   then raise exception 'reported recheck cannot silently disappear' using errcode='55000'; end if;
  end loop;
  if exists(select 1 from practice_reference.inquiry_scopes_v1(doc) q where q.scope_id like 'group:%' and (q.scope->>'id')::bigint < coalesce((prior->'model'->>'nextGroup')::bigint,1) and not exists(select 1 from practice_reference.inquiry_scopes_v1(prior) o where o.scope_id=q.scope_id))
  then raise exception 'retired shared identity cannot be reused' using errcode='55000'; end if;
 end if;
end $$;
revoke all on function practice_reference.validate_inquiry_document_v1(uuid,jsonb,jsonb) from public,anon,authenticated,service_role;

-- One signed command membrane. Never accepts an owner identity from the client.
-- List has no writing; read includes pinned edition; mutations use version CAS.
create function practice_reference.working_inquiry_self_v1(
 operation text,inquiry_id uuid default null,expected_version bigint default null,
 request_id uuid default null,body jsonb default null
) returns jsonb
language plpgsql security definer set search_path=pg_catalog as $$
declare u uuid; p uuid; row_now practice.portal_working_inquiries%rowtype; r uuid; target_status text; doc jsonb;
begin
 u:=atlas.require_private_carrier_signed_user_v1();
 p:=atlas.current_person_id_v1();
 perform 1 from practice_reference.memberships where auth_user_id=u and person_id=p and revoked_at is null for share;
 if not found then return jsonb_build_object('status','unavailable'); end if;
 if operation='list' then
  return jsonb_build_object('status','available','items',coalesce((select jsonb_agg(jsonb_build_object('id',i.id,'mode',i.mode,'subjectLabel',i.subject_label,'state',i.status,'version',i.version,'updatedAt',i.updated_at) order by i.updated_at desc)
   from practice.portal_working_inquiries i where i.owner_auth_user_id=u and i.owner_person_id=p),'[]'));
 end if;
 if inquiry_id is null then raise exception 'inquiry required' using errcode='22023'; end if;
 if operation is null or operation not in ('read','create','save','pause','resume','conclude','discard') then raise exception 'invalid inquiry operation' using errcode='22023'; end if;
 if operation<>'read' and request_id is null then raise exception 'request required' using errcode='22023'; end if;
 if operation='create' then
  -- A lost create receipt must be replayable even after a newly approved
  -- edition supersedes the old one. Only a new session uses current edition.
  perform 1 from practice.portal_working_inquiries i where i.id=inquiry_id and i.owner_auth_user_id=u and i.owner_person_id=p for update;
  if not found then
   select revision_id into r from practice_reference.revisions where is_current and approved_at is not null;
   if r is null or body->>'revisionId' is distinct from r::text then return jsonb_build_object('status','unavailable'); end if;
   if body->>'mode' is null or body->>'mode' not in ('real','fictional') or (body->>'mode'='fictional' and body->>'subjectLabel' is not null) then raise exception 'invalid encounter mode' using errcode='22023'; end if;
   insert into practice.portal_working_inquiries(id,owner_auth_user_id,owner_person_id,revision_id,mode,subject_label,status,version,document,last_request_id)
    values(inquiry_id,u,p,r,body->>'mode',nullif(btrim(body->>'subjectLabel'),''),'active',1,
     '{"model":{"active":true,"cursor":null,"next":1,"visits":[]},"annotations":{},"displayOrders":{}}',request_id)
    on conflict(id) do nothing;
  end if;
 end if;
 select * into row_now from practice.portal_working_inquiries i where i.id=inquiry_id and i.owner_auth_user_id=u and i.owner_person_id=p for update;
 if not found then return jsonb_build_object('status','unavailable'); end if;
 if operation='create' and (row_now.last_request_id<>request_id or row_now.mode is distinct from body->>'mode' or row_now.subject_label is distinct from nullif(btrim(body->>'subjectLabel'),'') or row_now.revision_id::text is distinct from body->>'revisionId') then
  return jsonb_build_object('status','conflict'); end if;
 if operation not in ('read','create') then
  target_status:=case operation when 'save' then 'active' when 'resume' then 'active' when 'pause' then 'paused' when 'conclude' then 'concluded' when 'discard' then 'discarded' end;
  doc:=case when operation='save' then body else row_now.document end;
  if row_now.last_request_id=request_id then
   if row_now.version is distinct from expected_version+1 or row_now.status is distinct from target_status or row_now.document is distinct from doc then
    return jsonb_build_object('status','conflict'); end if;
  else
   if row_now.version is distinct from expected_version then return jsonb_build_object('status','conflict'); end if;
   if not ((row_now.status='active' and operation in ('save','pause','conclude','discard')) or
           (row_now.status='paused' and operation in ('resume','conclude','discard'))) then return jsonb_build_object('status','conflict'); end if;
   if operation='save' then perform practice_reference.validate_inquiry_document_v1(row_now.revision_id,doc,row_now.document); end if;
   update practice.portal_working_inquiries set document=doc,status=target_status,version=version+1,last_request_id=request_id,updated_at=clock_timestamp()
    where id=row_now.id returning * into row_now;
  end if;
 end if;
 return jsonb_build_object('status','available','id',row_now.id,'mode',row_now.mode,'subjectLabel',row_now.subject_label,
 'state',row_now.status,'version',row_now.version,'revisionId',row_now.revision_id,'document',row_now.document)
 ||case when operation in ('read','create','resume') then jsonb_build_object('reference',practice_reference.project_approved_revision_v1(row_now.revision_id)) else '{}'::jsonb end;
end $$;
revoke all on function practice_reference.working_inquiry_self_v1(text,uuid,bigint,uuid,jsonb) from public,anon,authenticated,service_role;
grant execute on function practice_reference.working_inquiry_self_v1(text,uuid,bigint,uuid,jsonb) to authenticated;
create function public.practice_working_inquiry_self_v1(operation text,inquiry_id uuid default null,expected_version bigint default null,request_id uuid default null,body jsonb default null)
returns jsonb language sql security invoker set search_path=pg_catalog as $$
 select practice_reference.working_inquiry_self_v1(operation,inquiry_id,expected_version,request_id,body);
$$;
revoke all on function public.practice_working_inquiry_self_v1(text,uuid,bigint,uuid,jsonb) from public,anon,authenticated,service_role;
grant execute on function public.practice_working_inquiry_self_v1(text,uuid,bigint,uuid,jsonb) to authenticated;
