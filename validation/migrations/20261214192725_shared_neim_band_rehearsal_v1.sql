do $$
declare r text;t text;
begin
 foreach r in array array['anon','authenticated','service_role'] loop
  foreach t in array array['neim.band_rehearsals','neim.band_rehearsal_assignments'] loop
   if has_table_privilege(r,t,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER') then raise exception 'Band room direct ACL';end if;
  end loop;
  if has_function_privilege(r,'neim.rehearsal_operation_core_v1(jsonb,text)','EXECUTE') then raise exception 'Transport core bypass';end if;
  if has_function_privilege(r,'public.neim_rehearsal_v1(jsonb,text)','EXECUTE') is distinct from (r in ('anon','authenticated')) or has_function_privilege(r,'public.neim_band_rehearsal_v1(jsonb,text)','EXECUTE') is distinct from (r='authenticated') then raise exception 'Unexpected rehearsal membrane ACL';end if;
 end loop;
 if (select count(*) from pg_class where oid in ('neim.band_rehearsals'::regclass,'neim.band_rehearsal_assignments'::regclass) and relrowsecurity)<>2 then raise exception 'Missing RLS';end if;
 if exists(select 1 from neim.band_rehearsals) or exists(select 1 from neim.band_rehearsal_assignments) then raise exception 'Unexpected live Band rooms';end if;
end$$;
select 'PASS: guest membrane preserved; Band core private' as result;
