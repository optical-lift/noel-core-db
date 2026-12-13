-- Structural postconditions: disposable clone only. No real identities or rows.
do $$
declare role_name text; fn text;
begin
 if to_regnamespace('neim') is null then raise exception 'Neim private schema missing'; end if;
 if not exists(select 1 from pg_class where oid='neim.musician_self_grants'::regclass and relrowsecurity)
 or not exists(select 1 from pg_class where oid='neim.musician_snapshots'::regclass and relrowsecurity)
 then raise exception 'Neim RLS missing'; end if;
 foreach role_name in array array['anon','authenticated','service_role'] loop
  if has_schema_privilege(role_name,'neim','USAGE') or has_schema_privilege(role_name,'neim','CREATE')
   or has_table_privilege(role_name,'neim.musician_self_grants','SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER')
   or has_table_privilege(role_name,'neim.musician_snapshots','SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER')
   or has_function_privilege(role_name,'neim.current_person_v1()','EXECUTE')
   or has_function_privilege(role_name,'neim.normalize_snapshot_v1(jsonb)','EXECUTE') then
    raise exception 'Neim private ACL leak to %',role_name;
  end if;
  foreach fn in array array['public.neim_musician_self_read_v1()','public.neim_musician_self_compare_and_set_v1(uuid,jsonb)'] loop
   if has_function_privilege(role_name,fn,'EXECUTE') is distinct from (role_name='authenticated') then
    raise exception 'Unexpected RPC execute grant % %',role_name,fn;
   end if;
  end loop;
 end loop;
 if (select count(*) from pg_proc where oid in ('public.neim_musician_self_read_v1()'::regprocedure,'public.neim_musician_self_compare_and_set_v1(uuid,jsonb)'::regprocedure) and prosecdef and 'search_path=""'=any(proconfig))<>2
 then raise exception 'Missing bounded definer configuration'; end if;
 if exists(select 1 from neim.musician_self_grants) or exists(select 1 from neim.musician_snapshots)
 then raise exception 'Structural installation unexpectedly provisioned data'; end if;
end$$;
select 'PASS: Neim clone structural ACL, RLS, fixed search_path, zero provisioned records' as result;
