-- Read-only native Atlas projection of Neim-owned rehearsal occurrences.
begin;
create function public.atlas_neim_rehearsal_time_self_api_v1(p_from timestamptz,p_to timestamptz) returns jsonb
language plpgsql stable security definer set search_path='' as $fn$
declare
 uid uuid:=auth.uid(); claims jsonb:=auth.jwt(); sid uuid; person uuid; n bigint;
 result jsonb; capped boolean;
begin
 if p_from is null or p_to is null or not isfinite(p_from) or not isfinite(p_to) or p_to<=p_from or p_to-p_from>interval '93 days' then raise invalid_parameter_value;end if;
 -- Only a genuine native Atlas session. No Neim/Titus OAuth or delegated caller identity.
 begin sid:=(claims->>'session_id')::uuid;exception when invalid_text_representation then raise insufficient_privilege;end;
 if uid is null or sid is null or claims->>'role' is distinct from 'authenticated' or nullif(claims->>'client_id','') is not null then raise insufficient_privilege;end if;
 select count(*),(array_agg(b.person_entity_id))[1] into n,person
 from auth.sessions s join auth.users u on u.id=s.user_id and u.deleted_at is null and not u.is_anonymous and (u.banned_until is null or u.banned_until<=now())
 join reality.auth_person_bindings b on b.auth_user_id=u.id and b.binding_state='active' and b.retired_at is null
 join reality.entities e on e.id=b.person_entity_id and e.entity_kind='person' and e.identity_state='canonical'
 where s.id=sid and s.user_id=uid and s.oauth_client_id is null and (s.not_after is null or s.not_after>now())
 and exists(select 1 from personal.atlases a where a.person_entity_id=e.id and a.native and a.atlas_state='active');
 if n<>1 or person is null then raise insufficient_privilege;end if;
 -- Non-musicians have no admitted Neim items. Never expose another musician's response.
 select coalesce(jsonb_agg(v.item order by v.start_at,v.id) filter(where v.rn<=200),'[]'::jsonb),count(*)>200 into result,capped
 from (
  select q.id,q.starts_at start_at,row_number() over(order by q.starts_at,q.id) rn,
   jsonb_build_object('id',q.id,'bandId',b.id,'bandName',b.name,'startsAt',q.starts_at,
   'endsAt',q.starts_at+make_interval(mins=>q.duration_minutes),'response',p.response,
   'canceled',q.canceled_at is not null,'hostAvailable',exists(
    select 1 from neim.band_memberships hm join neim.musician_self_grants mg on mg.person_entity_id=hm.person_entity_id and mg.initial_revision=q.host_musician_scope and mg.revoked_at is null
    join neim.rehearsal_host_grants hg on hg.person_entity_id=hm.person_entity_id and hg.scope=q.host_rehearsal_scope and hg.revoked_at is null
    where hm.id=q.host_membership and hm.band_id=b.id and hm.ended_at is null)) item
  from neim.band_scheduled_rehearsals q join neim.bands b on b.id=q.band_id and b.archived_at is null
  join neim.band_scheduled_participants p on p.occurrence_id=q.id
  join neim.band_memberships m on m.id=p.membership_id and m.band_id=b.id and m.person_entity_id=person and m.ended_at is null
  join neim.musician_self_grants g on g.person_entity_id=person and g.revoked_at is null
  where q.starts_at<p_to and q.starts_at+make_interval(mins=>q.duration_minutes)>p_from
  order by q.starts_at,q.id limit 201
 ) v;
 return jsonb_build_object('contractVersion','atlas_neim_rehearsal_time_self_v1','from',p_from,'to',p_to,'partial',capped,'items',result);
end
$fn$;
revoke all on function public.atlas_neim_rehearsal_time_self_api_v1(timestamptz,timestamptz) from public,anon,authenticated,service_role;
grant execute on function public.atlas_neim_rehearsal_time_self_api_v1(timestamptz,timestamptz) to authenticated;
commit;
