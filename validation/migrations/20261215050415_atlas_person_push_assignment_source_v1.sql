-- Execute only against disposable exact-current schema after candidate.sql.
do $test$
declare f regprocedure:='atlas.person_push_assignment_source_internal_v1(uuid)'::regprocedure;
begin
  if exists(select 1 from pg_proc p where p.oid=f and (p.prosecdef or p.provolatile<>'s')) then
    raise exception 'Assignment source must remain stable, invoker-only';
  end if;
  if has_function_privilege('anon',f,'EXECUTE') or has_function_privilege('authenticated',f,'EXECUTE')
    or has_function_privilege('service_role',f,'EXECUTE') then
    raise exception 'Assignment source unexpectedly exposed';
  end if;
  if atlas.person_push_assignment_source_internal_v1(null) is not null then
    raise exception 'Missing event admitted';
  end if;
  if atlas.person_push_assignment_source_internal_v1('00000000-0000-4000-8000-000000000000') is not null then
    raise exception 'Unknown event admitted';
  end if;
end; $test$;
