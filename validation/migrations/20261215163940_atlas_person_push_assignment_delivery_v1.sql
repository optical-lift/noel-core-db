-- Read-only installation smoke. No activation, fictional records or provider calls.
do $test$
declare f regprocedure; t regclass; r text;
begin
 foreach t in array array['atlas.person_push_assignment_window_events_v1'::regclass,'atlas.person_push_assignment_activation_v1'::regclass,'atlas.person_push_assignment_attempts_v1'::regclass] loop
  if not exists(select 1 from pg_class where oid=t and relrowsecurity) then raise exception 'RLS missing: %',t; end if;
  foreach r in array array['anon','authenticated','service_role'] loop
   if has_table_privilege(r,t,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER') then raise exception 'Direct private row access: %, %',r,t; end if;
  end loop;
 end loop;
 foreach f in array array['atlas.person_push_assignment_window_read_internal_v1(uuid,uuid)'::regprocedure,'atlas.person_push_assignment_opening_internal_v1(uuid,timestamptz)'::regprocedure] loop
  if exists(select 1 from pg_proc where oid=f and (prosecdef or provolatile<>'s')) then raise exception 'Private reader attribute mismatch'; end if;
  foreach r in array array['anon','authenticated','service_role'] loop
   if has_function_privilege(r,f,'execute') then raise exception 'Private reader exposed: %',f; end if;
  end loop;
 end loop;
 foreach f in array array['public.atlas_person_push_assignment_claim_next_service_v1()'::regprocedure,'public.atlas_person_push_assignment_dispatch_service_v1(uuid,uuid)'::regprocedure,'public.atlas_person_push_assignment_finish_service_v1(uuid,uuid,integer)'::regprocedure] loop
  if not has_function_privilege('service_role',f,'execute') or has_function_privilege('anon',f,'execute') or has_function_privilege('authenticated',f,'execute') then raise exception 'Carrier ACL differs: %',f; end if;
 end loop;
 foreach f in array array['public.atlas_person_push_assignment_window_self_v1()'::regprocedure,'public.atlas_person_push_assignment_window_change_self_v1(integer,integer,boolean,bigint,uuid)'::regprocedure] loop
  if not has_function_privilege('authenticated',f,'execute') or has_function_privilege('anon',f,'execute') or has_function_privilege('service_role',f,'execute') then raise exception 'Self ACL differs: %',f; end if;
 end loop;
 if exists(select 1 from atlas.person_push_assignment_activation_v1) then raise exception 'Installation must not activate delivery'; end if;
 if atlas.person_push_assignment_opening_internal_v1(null,statement_timestamp()) is not null then raise exception 'Unknown opening admitted'; end if;
 if public.atlas_person_push_assignment_claim_next_service_v1() is not null then raise exception 'Inactive rollout claimed'; end if;
end; $test$;
