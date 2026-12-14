-- Read-only exact job readback, no execution.
do $fn$
begin
 if (select count(*) from cron.job where jobname='neim-rehearsal-expiry-v1')<>1 or not exists(select 1 from cron.job j where j.jobname='neim-rehearsal-expiry-v1' and j.schedule='* * * * *' and j.command='select neim.rehearsal_purge_expired_v1();' and j.username='postgres' and j.database=current_database() and j.active) then raise exception 'Exact active owner-only expiry job missing';end if;
 if has_function_privilege('anon','neim.rehearsal_purge_expired_v1()','EXECUTE') or has_function_privilege('authenticated','neim.rehearsal_purge_expired_v1()','EXECUTE') or has_function_privilege('service_role','neim.rehearsal_purge_expired_v1()','EXECUTE') then raise exception 'Unexpected public cleanup authority';end if;
end
$fn$;
select 'PASS exact Neim expiry scheduler catalog and private cleanup authority' as result;
