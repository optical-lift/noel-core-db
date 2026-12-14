do $$
declare r text;t text;
begin
 foreach r in array array['anon','authenticated','service_role'] loop
  foreach t in array array['neim.bands','neim.band_memberships','neim.band_invitations'] loop
   if has_table_privilege(r,t,'SELECT,INSERT,UPDATE,DELETE') then raise exception 'Band table ACL leak';end if;
  end loop;
  if has_function_privilege(r,'public.neim_band_v1(jsonb)','EXECUTE') is distinct from (r='authenticated') then raise exception 'Unexpected Band RPC grant';end if;
 end loop;
 if (select count(*) from pg_class where oid in ('neim.bands'::regclass,'neim.band_memberships'::regclass,'neim.band_invitations'::regclass) and relrowsecurity)<>3 then raise exception 'Missing Band RLS';end if;
 if not exists(select 1 from pg_proc where oid='public.neim_band_v1(jsonb)'::regprocedure and prosecdef and 'search_path=""'=any(proconfig)) then raise exception 'Missing bounded Band definer';end if;
end$$;
select 'PASS: closed Band tables and signed RPC only' as result;
