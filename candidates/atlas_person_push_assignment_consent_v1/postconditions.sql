-- Read-only installation smoke against the actual disposable schema.
do $test$
declare f regprocedure; r record;
begin
  if not exists(select 1 from pg_class where oid='atlas.person_push_assignment_consent_events_v1'::regclass and relrowsecurity) then raise exception 'Consent history RLS missing'; end if;
  foreach f in array array['atlas.person_push_assignment_consent_binding_internal_v1(uuid,uuid)'::regprocedure,
    'atlas.person_push_assignment_consent_read_internal_v1(uuid,uuid,uuid)'::regprocedure,
    'atlas.person_push_assignment_consented_source_internal_v1(uuid)'::regprocedure] loop
    if exists(select 1 from pg_proc where oid=f and (prosecdef or provolatile<>'s')) or
      has_function_privilege('anon',f,'execute') or has_function_privilege('authenticated',f,'execute') or has_function_privilege('service_role',f,'execute') then
      raise exception 'Private consent function exposure: %',f;
    end if;
  end loop;
  foreach f in array array['public.atlas_person_push_assignment_consent_self_v1()'::regprocedure,
    'public.atlas_person_push_assignment_consent_change_self_v1(boolean,bigint,uuid)'::regprocedure] loop
    if not has_function_privilege('authenticated',f,'execute') or has_function_privilege('anon',f,'execute') or has_function_privilege('service_role',f,'execute') then raise exception 'Signed self-only ACL differs: %',f; end if;
  end loop;
  for r in select rolname from pg_roles where rolname in ('anon','authenticated','service_role') loop
    if has_table_privilege(r.rolname,'atlas.person_push_assignment_consent_events_v1','SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER') then raise exception 'Direct consent history access: %',r.rolname; end if;
  end loop;
  if atlas.person_push_assignment_consented_source_internal_v1(null) is not null then raise exception 'Unknown event admitted'; end if;
end; $test$;
