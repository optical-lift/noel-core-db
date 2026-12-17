#!/usr/bin/env python3
"""Exact pilot alternate legacy API denial, disposable fictional clone only."""
import argparse, importlib.util, json, re, subprocess, uuid
from pathlib import Path
HERE=Path(__file__).resolve().parent
spec=importlib.util.spec_from_file_location("pilot",HERE.parent/"shared_atlas_pilot_integrated_acceptance_v1"/"signed_probe.py")
p=importlib.util.module_from_spec(spec);spec.loader.exec_module(p)
def main():
 parser=argparse.ArgumentParser();parser.add_argument("--db-url",required=True);parser.add_argument("--output",required=True);a=parser.parse_args()
 db=a.db_url
 p.check(bool(re.fullmatch(r"postgres(ql)?://[^@]+@127[.]0[.]0[.]1:[0-9]+/postgres",db)),"Loopback only")
 env={}
 for line in subprocess.check_output(["supabase","status","-o","env"],text=True).splitlines():
  if "=" in line:
   k,v=line.split("=",1);env[k.strip()]=v.strip().strip('"')
 p.check(env.get("DB_URL")==db,"Exact disposable local CLI endpoint")
 p.check(p.count(db,"auth.users")=="7" and p.sql(db,"select count(*) from auth.users where email not like '%@example.invalid'")=="0","Fictional fixture only")
 api,key=p.c1.local_status()
 row=json.loads(p.sql(db,"select row_to_json(x) from (select c.id,r.activated_ledger_id ledger,c.pilot_sponsor_person_id sponsor,c.pilot_sponsor_auth_id sponsor_auth from atlas.institutional_pilot_activation_reviews r join atlas.implementation_cases c on c.id=r.implementation_case_id where r.activated_ledger_id is not null) x"))
 lid=row["ledger"]
 p.check(p.sql(db,f"select count(*) from atlas.principal_ledger_authorities where ledger_id='{lid}' and status='active' and authority_kind='root_governing'")=="0","Pilot has no legacy root")
 sessions={name:p.c1.sign_in(api,key,name) for name in ("owner","pilot-new","worker","outsider","no-seat","pilot-reviewer")}
 p.check(sessions["owner"][1]["sub"]==row["sponsor_auth"],"Exact sponsor actor")
 def person(name):
  return p.sql(db,f"select person_entity_id from reality.auth_person_bindings where auth_user_id='{sessions[name][1]['sub']}' and binding_state='active' and retired_at is null")
 p.check(all(re.fullmatch(r"[0-9a-f-]{36}",person(n)) for n in sessions),"Exact canonical actors")
 p.check(len({person(n) for n in sessions})==len(sessions),"Distinct actors")
 for n in ("owner","pilot-new","worker"):
  p.check(p.sql(db,f"select count(*) from ledger.seats where ledger_id='{lid}' and person_entity_id='{person(n)}' and seat_state='active' and ended_at is null")=="1","Exact connected participant")
 before={t:p.count(db,t) for t in ("atlas.work_items","atlas.work_allocations","atlas.ledger_work_intakes","atlas.principal_ledger_authorities","atlas.organization_memberships","ledger.seats","atlas.native_original_work_comments_v1")}
 date=p.sql(db,"select (now() at time zone 'America/Mexico_City')::date")
 denied=0
 for name,(token,claims) in sessions.items():
  target=person("pilot-new") if name=="owner" else row["sponsor"]
  tests=[
   ("connected_ledger_person_choices_self_api_v1",{"p_ledger_id":lid,"p_limit":50,"p_after_person_id":None}),
   ("connected_ledger_person_agenda_self_api_v1",{"p_ledger_id":lid,"p_person_id":target,"p_date":date,"p_limit":25}),
   ("connected_ledger_direct_assign_self_api_v1",{"p_ledger_id":lid,"p_recipient_person_id":target,"p_sentence":"Forbidden fictional peer assignment","p_execution_date":date,"p_source_action_id":str(uuid.uuid4())}),
   ("connected_ledger_send_dated_self_api_v1",{"p_ledger_id":lid,"p_recipient_person_id":target,"p_body":"Forbidden fictional notice","p_kind":"notice","p_source_action_id":str(uuid.uuid4()),"p_proposed_work_on":None}),
   ("ledger_work_inbox_root_self_api_v1",{"p_ledger_id":lid,"p_limit":50})]
  for name_rpc,args in tests:
   p.deny(api,key,token,name_rpc,args);denied+=1
 # Legacy implementation disclosure comparison after activation, not only
 # before. No distinguishable case-existence oracle in these four surfaces.
 missing=str(uuid.uuid4())
 for name in ("no-seat","pilot-reviewer"):
  for rpc in ("implementation_case_self_api_v2","implementation_case_workspace_self_api_v1","implementation_operating_knowledge_self_api_v1","implementation_reality_candidates_self_api_v2"):
   token=sessions[name][0]
   st,out=p.w.rpc(api,key,token,rpc,{"p_implementation_case_id":row["id"]})
   ms,empty=p.w.rpc(api,key,token,rpc,{"p_implementation_case_id":missing})
   p.check(st==ms and out==empty and isinstance(out,dict) and out.get("ok") is False,"Legacy active case disclosure: "+rpc)
 for t,n in before.items():p.check(p.count(db,t)==n,"Denied alternate operation changed "+t)
 Path(a.output).write_text(f"PASS {denied} exact signed legacy entrypoint denials and eight active-case disclosure comparisons; no measured Work, intake, seat or authority row change. Scope is named surfaces only; not exhaustive indirect privacy.\n")
if __name__=="__main__":main()
