-- Read-only postconditions; execute before fictional signed acceptance.
-- These apply to the new empty connected rehearsal membrane, never real user records.
do $fn$
declare tab text; r text; sig text; fn oid; helper text;
begin
 if to_regnamespace('neim') is null then raise exception 'Missing Neim schema';end if;
 foreach r in array array['anon','authenticated','service_role'] loop
  if has_schema_privilege(r,'neim','USAGE') or has_schema_privilege(r,'neim','CREATE') then raise exception 'Unexpected direct schema authority: %',r;end if;
 end loop;
 foreach tab in array array['rehearsal_host_grants','rehearsal_rooms','rehearsal_slots','rehearsal_join_budget'] loop
  if not exists(select 1 from pg_class c where c.oid=to_regclass('neim.'||tab) and c.relkind='r' and c.relrowsecurity) then raise exception 'Missing RLS table: %',tab;end if;
  foreach r in array array['anon','authenticated','service_role'] loop
   if has_table_privilege(r,'neim.'||tab,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER') then raise exception 'Direct table authority: % %',r,tab;end if;
  end loop;
 end loop;
 if exists(select 1 from neim.rehearsal_host_grants) or exists(select 1 from neim.rehearsal_rooms) or exists(select 1 from neim.rehearsal_slots) or exists(select 1 from neim.rehearsal_join_budget) then raise exception 'Connected rehearsal migration must not provision records';end if;
 fn:=to_regprocedure('public.neim_rehearsal_v1(jsonb,text)');
 if fn is null or not exists(select 1 from pg_proc p where p.oid=fn and p.prosecdef and p.provolatile='v' and p.proconfig @> array['search_path=""']) then raise exception 'Missing bounded public RPC definition';end if;
 if not has_function_privilege('anon',fn,'EXECUTE') or not has_function_privilege('authenticated',fn,'EXECUTE') or has_function_privilege('service_role',fn,'EXECUTE') then raise exception 'Unexpected RPC authority';end if;
 if exists(select 1 from pg_proc p cross join lateral aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) a where p.oid=fn and a.grantee=0 and a.privilege_type='EXECUTE') then raise exception 'PUBLIC can execute RPC';end if;
 foreach sig in array array['rehearsal_grant_guard_v1()','rehearsal_purge_expired_v1()','rehearsal_score_v1(text,integer)','rehearsal_hash_v1(text)','rehearsal_token_v1()','rehearsal_code_v1()','rehearsal_tempo_v1(jsonb)','rehearsal_plan_v1(jsonb)','rehearsal_position_v1(jsonb,numeric)','rehearsal_view_v1(neim.rehearsal_rooms,text,numeric)'] loop
  fn:=to_regprocedure('neim.'||sig);
  if fn is null then raise exception 'Missing helper: %',sig;end if;
  foreach r in array array['anon','authenticated','service_role'] loop
   if has_function_privilege(r,fn,'EXECUTE') then raise exception 'Direct helper authority: % %',r,sig;end if;
  end loop;
 end loop;
 if not exists(select 1 from pg_trigger where tgrelid='neim.rehearsal_host_grants'::regclass and tgname='rehearsal_grant_guard_v1' and not tgisinternal and tgenabled<>'D') then raise exception 'Missing host scope rotation';end if;
 if (neim.rehearsal_score_v1('silent',2)->>'duration')::numeric is distinct from 28.8 or (neim.rehearsal_score_v1('away',2)->>'duration')::numeric is distinct from 28.8 or (neim.rehearsal_score_v1('faithful',2)->>'duration')::numeric is distinct from 40 or (neim.rehearsal_score_v1('joy',2)->>'duration')::numeric is distinct from 28.5 or neim.rehearsal_score_v1('silent',1) is not null then raise exception 'Prepared score contract mismatch';end if;
end
$fn$;
select 'PASS connected rehearsal empty-store, RLS and role-scoped catalog postconditions' as result;
