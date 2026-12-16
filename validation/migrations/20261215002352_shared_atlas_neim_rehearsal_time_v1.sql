do $$ begin
 if has_function_privilege('anon','public.atlas_neim_rehearsal_time_self_api_v1(timestamptz,timestamptz)','execute') or has_function_privilege('service_role','public.atlas_neim_rehearsal_time_self_api_v1(timestamptz,timestamptz)','execute') or not has_function_privilege('authenticated','public.atlas_neim_rehearsal_time_self_api_v1(timestamptz,timestamptz)','execute') then raise exception 'Atlas Neim reader ACL';end if;
 if has_table_privilege('authenticated','neim.band_scheduled_rehearsals','select') or has_table_privilege('authenticated','neim.band_scheduled_participants','select') then raise exception 'Private source storage exposed';end if;
end $$;
select 'PASS native Atlas self projection ACL' as result;
