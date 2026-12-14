#!/usr/bin/env python3
"""Actual local pg_cron worker witness. No remote database or production credential."""
import importlib.util, subprocess, time
from pathlib import Path
BASE=Path(__file__).resolve().parent
V1=BASE.parent/"shared_neim_musician_v1"
ROOM=BASE.parent/"shared_neim_connected_rehearsal_v1"
spec=importlib.util.spec_from_file_location("admitted_neim_oauth",V1/"local-oauth-proof.py")
v1=importlib.util.module_from_spec(spec)
spec.loader.exec_module(v1)
check,sql=v1.check,v1.sql
def main():
    v1.API,v1.DB,v1.ANON,v1.SERVICE=v1.local_status()
    check(sql("select count(*) from auth.users")=="0","Require fresh isolated Auth")
    sql("create schema reality; create table reality.entities(id uuid primary key,entity_kind text,identity_state text); create table reality.auth_person_bindings(id uuid primary key default gen_random_uuid(),auth_user_id uuid,person_entity_id uuid,binding_state text,retired_at timestamptz);")
    sql((V1/"candidate.sql").read_text())
    sql((ROOM/"candidate.sql").read_text())
    # The local extension setup is test infrastructure; production already has pg_cron.
    sql("create extension if not exists pg_cron;")
    check(sql("select current_user")=="postgres","Local fixture owner mismatch")
    sql("""insert into reality.entities values('30000000-0000-4000-8000-000000000001','person','canonical'),('30000000-0000-4000-8000-000000000002','person','canonical');
    insert into neim.rehearsal_host_grants(person_entity_id) select id from reality.entities;
    insert into neim.rehearsal_rooms(id,host_person,host_scope,host_session,leader_hash,plan,transport,last_leader_ms,expires_ms)
     select case when person_entity_id='30000000-0000-4000-8000-000000000001' then '40000000-0000-4000-8000-000000000001'::uuid else '40000000-0000-4000-8000-000000000002'::uuid end,
      person_entity_id,scope,gen_random_uuid(),sha256(convert_to(person_entity_id::text,'UTF8')),'{}','{}',0,
      case when person_entity_id='30000000-0000-4000-8000-000000000001' then 0 else extract(epoch from clock_timestamp())*1000+3600000 end
      from neim.rehearsal_host_grants;
    insert into neim.rehearsal_slots(room_id,slot_id,member,invite_hash,invite_expiry_ms)
      select id,'m1','{}',sha256(convert_to(id::text,'UTF8')),0 from neim.rehearsal_rooms;
    insert into neim.rehearsal_slots(room_id,slot_id,member,invite_hash,invite_expiry_ms)
      select id,'m2','{}',sha256(convert_to(id::text||'m2','UTF8')),extract(epoch from clock_timestamp())*1000+3600000 from neim.rehearsal_rooms where expires_ms>0;""")
    sql((BASE/"candidate.sql").read_text())
    sql((BASE/"postconditions.sql").read_text())
    # Reapplying must fail, without overwriting the exact existing job.
    result=subprocess.run(["psql",v1.DB,"-X","-Atq","-v","ON_ERROR_STOP=1"],input=(BASE/"candidate.sql").read_text(),text=True,capture_output=True)
    check(result.returncode!=0 and "job name already exists" in result.stderr,"Duplicate schedule was not rejected")
    sql((BASE/"postconditions.sql").read_text())
    print("PASS duplicate named scheduler refused without replacement",flush=True)
    # No direct invocation: verify actual scheduled worker, not a simulated timer or manual purge.
    deadline=time.monotonic()+140
    while time.monotonic()<deadline:
        if sql("""select count(*) from cron.job_run_details d join cron.job j using(jobid) where j.jobname='neim-rehearsal-expiry-v1' and d.status='succeeded'""")!="0": break
        time.sleep(2)
    else: raise AssertionError("Actual pg_cron worker did not report success")
    check(sql("select count(*) from neim.rehearsal_rooms")=="1","Expired room remains or active room deleted")
    check(sql("select count(*) from neim.rehearsal_rooms where id='40000000-0000-4000-8000-000000000002'")=="1","Active room not preserved")
    check(sql("select count(*) from neim.rehearsal_slots where room_id='40000000-0000-4000-8000-000000000001'")=="0","Expired room slot remains")
    check(sql("select count(*) from neim.rehearsal_slots where room_id='40000000-0000-4000-8000-000000000002' and slot_id='m1' and invite_hash is null and invite_expiry_ms is null")=="1","Expired invitation not cleared")
    check(sql("select count(*) from neim.rehearsal_slots where room_id='40000000-0000-4000-8000-000000000002' and slot_id='m2' and invite_hash is not null")=="1","Active invitation not preserved")
    sql((BASE/"postconditions.sql").read_text())
    print("PASS: actual local pg_cron worker purged only expired room/slots and expired invitation; active room and invitation preserved",flush=True)
if __name__=="__main__":main()
