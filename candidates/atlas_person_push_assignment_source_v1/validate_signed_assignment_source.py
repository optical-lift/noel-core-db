#!/usr/bin/env python3
"""Held signed current-schema acceptance. Disposable localhost clone only.
Apply the existing connected-original fixture and this candidate first.
Never run against production; no real delivery or fabricated JWT.
"""
import argparse
import importlib.util
import json
import re
import subprocess
import urllib.parse
import uuid
from pathlib import Path

ROOT=Path(__file__).resolve().parents[2]
spec=importlib.util.spec_from_file_location("work_auth",ROOT/"scripts/validate-atlas-work-prerequisite-signed-http.py")
base=importlib.util.module_from_spec(spec)
spec.loader.exec_module(base)
c1=base.c1
TASK="a6300000-0000-4000-8000-000000000201"
MEMBER="a6300000-0000-4000-8000-000000000302"
OWNER="e5200000-0000-4000-8000-000000000101"
PEER="e5200000-0000-4000-8000-000000000102"
OUTSIDER="e5200000-0000-4000-8000-000000000103"

def main():
 p=argparse.ArgumentParser()
 p.add_argument("--db-url",required=True)
 p.add_argument("--output",required=True)
 args=p.parse_args()
 check=c1.check
 check(bool(re.fullmatch(r"postgres(ql)?://[^@]+@127[.]0[.]0[.]1:[0-9]+/postgres",args.db_url)),"Disposable localhost only")
 sql=lambda q:c1.sql(args.db_url,q)
 check(sql("select count(*) from atlas.task_entries where id::text like 'a6300000-%'")=="6","Existing fictional connected assignment fixture required")
 # Tie the SQL and signed HTTP surfaces to the same explicitly running
 # local CLI project before mutating even fictional fixtures.
 status=subprocess.run(["supabase","status","-o","env"],capture_output=True,text=True,check=True)
 values={k.strip():v.strip().strip('"') for line in status.stdout.splitlines() if "=" in line for k,v in [line.split("=",1)]}
 def db_identity(url):
  parsed=urllib.parse.urlparse(url)
  check(parsed.scheme in ("postgres","postgresql") and parsed.hostname in ("127.0.0.1","localhost") and parsed.path=="/postgres" and not parsed.query and not parsed.fragment,"Local disposable database only")
  return (parsed.port,parsed.username,parsed.password,parsed.path)
 check(values.get("DB_URL") and db_identity(values["DB_URL"])==db_identity(args.db_url),"SQL and signed HTTP must use the same disposable CLI project")
 api,key=c1.local_status()
 base.setup_auth(args.db_url)
 tokens={}
 for who,uid in (("owner",c1.OWNER),("worker",c1.WORKER),("outsider",c1.OUTSIDER)):
  token,claims=c1.sign_in(api,key,who)
  check(claims.get("sub")==uid and claims.get("session_id"),"Actual distinct local signed actor")
  check(sql(f"select count(*) from auth.sessions where id='{claims['session_id']}'::uuid and user_id='{uid}'::uuid")=="1","Actual local session")
  tokens[who]=token
 o,w,x=(tokens[k] for k in ("owner","worker","outsider"))
 def rpc(token,name,payload):
  return c1.rpc(api,key,name,payload,token)
 def ok(token,name,payload):
  code,body=rpc(token,name,payload)
  check(code==200 and isinstance(body,dict) and body.get("ok") is True,f"{name}: HTTP {code}")
  return body
 def change(rev,primary,participants=(),action=None):
  return {"p_task_id":TASK,"p_expected_revision":rev,"p_primary_person_id":primary,"p_participant_person_ids":list(participants),"p_source_action_id":action or str(uuid.uuid4())}
 def source(event):
  event=str(uuid.UUID(event))
  raw=sql(f"select coalesce(atlas.person_push_assignment_source_internal_v1('{event}'::uuid)::text,'null')")
  return json.loads(raw)
 def admit(event,revision,current):
  r=source(event)
  check(isinstance(r,dict) and r.get("taskId")==TASK and r.get("recipientPersonId")==PEER and r.get("assignmentEventId")==event and r.get("assignmentRevision")==revision and r.get("currentRevision")==current and r.get("deliveryAuthorized") is False,"Exact current admission, no delivery authorization")
  check(set(r)=={"contractVersion","assignmentEventId","taskId","assignmentRevision","currentRevision","recipientPersonId","recipientAuthUserId","recordedAt","amendmentRevision","deliveryAuthorized"},"Minimal private evidence")
  return r
 change_rpc="change_personal_task_assignment_self_api_v1"
 read_rpc="read_personal_task_assignment_self_api_v1"
 count_before=sql(f"select count(*) from atlas.task_entries where id='{TASK}'")
 invitation=ok(o,"household_identity_invite_create_self_api_v1",{"p_member_id":MEMBER})
 ok(w,"household_identity_invite_accept_self_api_v1",{"p_token":invitation["token"]})
 payload=change(0,PEER)
 first=ok(o,change_rpc,payload)["assignmentEventId"]
 admit(first,1,1)
 check(ok(o,change_rpc,payload)["assignmentEventId"]==first,"Stable same-action event")
 admit(first,1,1)
 for role in ("anon","authenticated","service_role"):
  check(sql(f"select has_function_privilege('{role}','atlas.person_push_assignment_source_internal_v1(uuid)','execute')::text")=="false","Private invoker ACL")
 code,denial=rpc(x,read_rpc,{"p_task_id":TASK})
 check(code in (401,403) and isinstance(denial,dict) and denial.get("code")=="42501","Outsider original denied by source authority, not missing route")
 second=ok(o,change_rpc,change(1,PEER,[OWNER]))["assignmentEventId"]
 check(source(second) is None,"Participant edit does not create notification")
 admit(first,1,2)
 returned=ok(o,change_rpc,change(2,OWNER))["assignmentEventId"]
 check(source(first) is None and source(returned) is None,"Return invalidates old event, no self-notification")
 third=ok(o,change_rpc,change(3,PEER))["assignmentEventId"]
 admit(third,4,4)
 ok(w,"set_atlas_task_done_self_api_v1",{"p_task_id":TASK,"p_done":True})
 check(source(third) is None,"Completed original invalidated")
 ok(w,"set_atlas_task_done_self_api_v1",{"p_task_id":TASK,"p_done":False})
 check(source(third) is None,"Reopen does not resurrect")
 ok(o,change_rpc,change(4,OWNER))
 fourth=ok(o,change_rpc,change(5,PEER))["assignmentEventId"]
 admit(fourth,6,6)
 ok(w,"household_identity_link_disconnect_self_api_v1",{"p_member_id":MEMBER})
 check(source(fourth) is None,"Current connection revocation denies")
 check(sql(f"select count(*) from atlas.task_entries where id='{TASK}'")==count_before,"One original remains")
 Path(args.output).write_text("PASS signed native assignment source lifecycle, no delivery authority or duplicate Task.\n")
 print("PASS signed current-schema assignment source lifecycle")
if __name__=="__main__":
 main()
