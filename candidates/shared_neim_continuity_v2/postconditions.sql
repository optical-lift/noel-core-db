-- Structural postconditions only; no mutation or real identities.
do $$
declare role_name text; fn text;
begin
 foreach role_name in array array['anon','authenticated','service_role'] loop
  if has_schema_privilege(role_name,'neim','USAGE') or has_table_privilege(role_name,'neim.musician_snapshots','SELECT,INSERT,UPDATE,DELETE') or has_table_privilege(role_name,'neim.musician_self_grants','SELECT,INSERT,UPDATE,DELETE') then
   raise exception 'Neim direct ACL leak';
  end if;
  foreach fn in array array['public.neim_musician_self_read_v1()','public.neim_musician_self_compare_and_set_v1(uuid,jsonb)','public.neim_musician_self_read_v2()','public.neim_musician_self_compare_and_set_v2(uuid,uuid,jsonb)'] loop
   if has_function_privilege(role_name,fn,'EXECUTE') is distinct from (role_name='authenticated') then raise exception 'Unexpected Neim RPC grant'; end if;
  end loop;
 end loop;
 if (select count(*) from pg_proc where oid in ('public.neim_musician_self_read_v2()'::regprocedure,'public.neim_musician_self_compare_and_set_v2(uuid,uuid,jsonb)'::regprocedure) and prosecdef and 'search_path=""'=any(proconfig))<>2 then raise exception 'Missing bounded definer';end if;
end$$;
select 'PASS: v2 continuity ACL and v1 compatibility' as result;
