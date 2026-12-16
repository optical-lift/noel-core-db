do $$
declare r text;t text;
begin
 foreach r in array array['anon','authenticated','service_role'] loop
  foreach t in array array['neim.band_last_setups','neim.band_part_defaults','neim.band_prepared_repertoire'] loop
   if has_table_privilege(r,t,'SELECT,INSERT,UPDATE,DELETE,TRUNCATE,REFERENCES,TRIGGER') then raise exception 'Band continuity ACL';end if;
  end loop;
  if has_function_privilege(r,'neim.remember_band_preparation_v1()','EXECUTE') or has_function_privilege(r,'public.neim_band_continuity_v1(uuid)','EXECUTE') is distinct from (r='authenticated') then raise exception 'Band continuity function ACL';end if;
 end loop;
 if (select count(*) from pg_class where oid in ('neim.band_last_setups'::regclass,'neim.band_part_defaults'::regclass,'neim.band_prepared_repertoire'::regclass) and relrowsecurity)<>3 then raise exception 'Missing RLS';end if;
 if not exists(select 1 from pg_trigger where tgrelid='neim.band_rehearsal_assignments'::regclass and tgname='neim_band_remember_preparation' and tgenabled='O' and not tgisinternal) then raise exception 'Missing exact preparation capture';end if;
 if exists(select 1 from neim.band_last_setups) or exists(select 1 from neim.band_part_defaults) or exists(select 1 from neim.band_prepared_repertoire) then raise exception 'Migration must not invent prior preparation';end if;
end$$;
select 'PASS private Band preparation continuity and read-only authority' as result;
