-- No production data touched.
do $$
declare r text;
begin
 foreach r in array array['anon','authenticated','service_role'] loop
  if has_function_privilege(r,'public.neim_musician_self_presence_v1()','EXECUTE') is distinct from (r='authenticated') then raise exception 'Unexpected Neim presence grant';end if;
 end loop;
 if not exists(select 1 from pg_proc where oid='public.neim_musician_self_presence_v1()'::regprocedure and prosecdef and provolatile='s' and 'search_path=""'=any(proconfig)) then raise exception 'Missing bounded self reader';end if;
end$$;
select 'PASS: self-only presence ACL' as result;
