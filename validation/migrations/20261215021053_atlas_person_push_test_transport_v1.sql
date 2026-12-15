-- Run only on disposable current-schema candidate clone.
do $test$
declare f text; t text;
begin
  foreach t in array array['atlas.person_push_devices_v1','atlas.person_push_test_requests_v1'] loop
    if not exists(select 1 from pg_class where oid=to_regclass(t) and relrowsecurity) then raise exception 'RLS absent: %',t; end if;
    if has_table_privilege('authenticated',t,'SELECT,INSERT,UPDATE,DELETE')
       or has_table_privilege('anon',t,'SELECT,INSERT,UPDATE,DELETE')
       or has_table_privilege('service_role',t,'SELECT,INSERT,UPDATE,DELETE') then raise exception 'Direct table privilege: %',t; end if;
  end loop;
  foreach f in array array[
    'public.atlas_person_push_setup_self_v1()',
    'public.atlas_person_push_register_self_v1(text,text,text)',
    'public.atlas_person_push_revoke_self_v1(uuid)',
    'public.atlas_person_push_test_self_v1(uuid,uuid)',
    'public.atlas_person_push_test_status_self_v1(uuid)'
  ] loop
    if not has_function_privilege('authenticated',f,'EXECUTE') or has_function_privilege('anon',f,'EXECUTE') or has_function_privilege('service_role',f,'EXECUTE') then raise exception 'Incorrect self ACL: %',f; end if;
  end loop;
  foreach f in array array[
    'public.atlas_person_push_test_claim_service_v1(uuid,uuid)',
    'public.atlas_person_push_test_finish_service_v1(uuid,uuid,integer)'
  ] loop
    if not has_function_privilege('service_role',f,'EXECUTE') or has_function_privilege('anon',f,'EXECUTE') or has_function_privilege('authenticated',f,'EXECUTE') then raise exception 'Incorrect service ACL: %',f; end if;
  end loop;
  if exists(select 1 from atlas.person_push_devices_v1) or exists(select 1 from atlas.person_push_test_requests_v1) then raise exception 'Unexpected initial device/test rows'; end if;
end; $test$;
