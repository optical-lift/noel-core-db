do $$ begin
 if has_function_privilege('anon','public.neim_band_schedule_v1(jsonb)','execute') or has_function_privilege('service_role','public.neim_band_schedule_v1(jsonb)','execute') or not has_function_privilege('authenticated','public.neim_band_schedule_v1(jsonb)','execute') then raise exception 'Band schedule ACL';end if;
 if (select count(*) from pg_class c join pg_namespace n on n.oid=c.relnamespace where n.nspname='neim' and c.relname in ('band_scheduled_rehearsals','band_scheduled_participants') and c.relrowsecurity)<>2 then raise exception 'Band schedule RLS';end if;
 if has_table_privilege('authenticated','neim.band_scheduled_rehearsals','select') or has_table_privilege('authenticated','neim.band_scheduled_participants','select') then raise exception 'Band schedule table access';end if;
end $$;
select 'PASS source-owned Band schedule ACL and private storage' as result;
