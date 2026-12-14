-- Held additive canonical self-only presence. No new grants to Persons, no table mutations.
begin;
create function public.neim_musician_self_presence_v1() returns jsonb
language plpgsql stable security definer set search_path='' as $fn$
declare person uuid:=neim.current_person_v1(); result jsonb;
begin
 select jsonb_build_object('scope',g.initial_revision,'displayName',
  case when char_length(btrim(e.display_name)) between 1 and 120
   and e.display_name !~ '[[:cntrl:]]' then btrim(e.display_name) else null end)
 into result from neim.musician_self_grants g
 join reality.entities e on e.id=g.person_entity_id and e.entity_kind='person' and e.identity_state='canonical'
 where g.person_entity_id=person and g.revoked_at is null;
 if result is null then raise insufficient_privilege using message='Neim access denied'; end if;
 return result;
end
$fn$;
revoke all on function public.neim_musician_self_presence_v1() from public,anon,authenticated,service_role;
grant execute on function public.neim_musician_self_presence_v1() to authenticated;
commit;
