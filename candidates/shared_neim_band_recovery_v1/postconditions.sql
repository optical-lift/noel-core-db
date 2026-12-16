do $$ begin
 if has_function_privilege('anon','public.neim_band_rehearsal_v1(jsonb,text)','execute') or has_function_privilege('service_role','public.neim_band_rehearsal_v1(jsonb,text)','execute') or not has_function_privilege('authenticated','public.neim_band_rehearsal_v1(jsonb,text)','execute') then raise exception 'Band recovery ACL';end if;
 if position('host_session=sess' in pg_get_functiondef('public.neim_band_rehearsal_v1(jsonb,text)'::regprocedure))=0 then raise exception 'Missing host recovery';end if;
end $$;
select 'PASS Band recovery authority and rotation' as result;
