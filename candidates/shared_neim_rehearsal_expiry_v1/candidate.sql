-- Held scheduling candidate. Install only after the exact connected rehearsal migration.
-- A single named, owner-run job. Refuse collisions; never overwrite an existing job.
begin;
do $fn$
declare job bigint;
begin
 if current_user<>'postgres' then raise insufficient_privilege using message='Neim expiry scheduler requires governed postgres migration authority'; end if;
 if not exists(select 1 from pg_catalog.pg_extension where extname='pg_cron')
   or to_regprocedure('cron.schedule(text,text,text)') is null
   or to_regprocedure('neim.rehearsal_purge_expired_v1()') is null then
  raise exception 'Required installed Neim and pg_cron foundations missing';
 end if;
 if exists(select 1 from cron.job where jobname='neim-rehearsal-expiry-v1') then raise exception 'Neim expiry job name already exists';end if;
 if not exists(select 1 from pg_catalog.pg_proc p where p.oid='neim.rehearsal_purge_expired_v1()'::regprocedure and p.proowner='postgres'::regrole and p.provolatile='v' and not p.prosecdef and p.proconfig @> array['search_path=""']) then raise exception 'Unexpected cleanup authority';end if;
 if has_function_privilege('anon','neim.rehearsal_purge_expired_v1()','EXECUTE') or has_function_privilege('authenticated','neim.rehearsal_purge_expired_v1()','EXECUTE') or has_function_privilege('service_role','neim.rehearsal_purge_expired_v1()','EXECUTE') then raise exception 'Cleanup is not private';end if;
 job:=cron.schedule('neim-rehearsal-expiry-v1','* * * * *','select neim.rehearsal_purge_expired_v1();');
 if not exists(select 1 from cron.job j where j.jobid=job and j.jobname='neim-rehearsal-expiry-v1' and j.schedule='* * * * *' and j.command='select neim.rehearsal_purge_expired_v1();' and j.username='postgres' and j.database=current_database() and j.active) then raise exception 'Neim expiry job was not installed exactly';end if;
end
$fn$;
commit;
