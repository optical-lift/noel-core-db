#!/usr/bin/env python3
"""Additional signed governor acceptance AFTER the unchanged contractor journey."""
import argparse,importlib.util,json,re,subprocess,uuid
from pathlib import Path
HERE=Path(__file__).resolve().parent
spec=importlib.util.spec_from_file_location("prior_operations",HERE.parent/"shared_atlas_pilot_operational_authority_v1"/"signed_probe.py")
p=importlib.util.module_from_spec(spec);spec.loader.exec_module(p)
check,sql,count,yes,deny,c1=p.check,p.sql,p.count,p.yes,p.deny,p.c1
def main():
 parser=argparse.ArgumentParser();parser.add_argument("--db-url",required=True);parser.add_argument("--output",required=True);a=parser.parse_args()
 db=a.db_url
 check(bool(re.fullmatch(r"postgres(ql)?://[^@]+@127[.]0[.]0[.]1:[0-9]+/postgres",db)),"Loopback only")
 env={}
 for line in subprocess.check_output(["supabase","status","-o","env"],text=True).splitlines():
  if "=" in line:
   k,v=line.split("=",1);env[k.strip()]=v.strip().strip('"')
 check(env.get("DB_URL")==db,"Exact local CLI endpoint required")
 check(sql(db,"select count(*) from auth.users where email not like '%@example.invalid'")=="0","Fictional only")
 api,key=c1.local_status()
 case=json.loads(sql(db,"select row_to_json(x) from (select r.activated_ledger_id,r.routing_organization_id,c.id,c.pilot_sponsor_person_id,c.pilot_sponsor_auth_id from atlas.institutional_pilot_activation_reviews r join atlas.implementation_cases c on c.id=r.implementation_case_id where r.activated_ledger_id is not null) x"))
 lid,org,person=[case[k] for k in ("activated_ledger_id","routing_organization_id","pilot_sponsor_person_id")]
 manager,mc=c1.sign_in(api,key,"owner");worker,wc=c1.sign_in(api,key,"pilot-new");second,sc=c1.sign_in(api,key,"worker");outsider,oc=c1.sign_in(api,key,"outsider")
 check(mc["sub"]==case["pilot_sponsor_auth_id"],"Exact sponsor")
 relation=sql(db,f"select id from reality.responsibility_relations where carrier_person_entity_id='{person}' and responsibility_key='institutional_pilot_operations' and scope->>'ledgerId'='{lid}' and relation_state='active'")
 check(bool(re.fullmatch(r"[0-9a-f-]{36}",relation)),"Exact prior fixture responsibility")
 root={"p_organization_id":org,"p_ledger_id":lid}
 management="read_institutional_pilot_connection_management_self_api_v1"
 m=yes(api,key,manager,management,root)
 check(all(m.get(k) is True for k in ("canProposeConnection","canWithdrawConnection","canProposeStanding","canRevokeStanding")) and m.get("actorPersonId")==person and m.get("pendingInvitations")==[],"Exact sender authority")
 for token in (worker,second,outsider):deny(api,key,token,management,root)
 deny(api,key,manager,management,dict(root,p_ledger_id=str(uuid.uuid4())))
 sql(db,f"update reality.responsibility_relations set permitted_operations=array_remove(permitted_operations,'ledger.connection.propose') where id='{relation}'")
 check(yes(api,key,manager,management,root).get("canProposeConnection") is False,"Separate proposal gate")
 sql(db,f"update reality.responsibility_relations set permitted_operations=array_append(permitted_operations,'ledger.connection.propose') where id='{relation}'")
 people="company_work_connected_person_choices_operational_self_api_v1"
 owner_people="company_work_connected_person_choices_owner_self_api_v1"
 read="company_work_accountability_native_ledger_self_api_v1"
 read_args=dict(root,p_scope="pilot_native_ledger",p_limit=100,p_after_work_item_id=None)
 people_args=dict(root,p_limit=100,p_after_person_id=None)
 standing="native_ledger_standing_scopes_self_api_v1"
 # The private common resolver is independent of sponsor status. The public
 # pilot admission adapter must still reject every nonsponsor, even one
 # with an explicitly established fictional relation of its own.
 worker_person=sql(db,f"select person_entity_id from reality.auth_person_bindings where auth_user_id='{wc['sub']}' and binding_state='active' and retired_at is null")
 check(bool(re.fullmatch(r"[0-9a-f-]{36}",worker_person)) and worker_person!=person,"Distinct fictional connected Person")
 def common(actor,op,scope_expr=None,organization=org,ledger=lid):
  scope_expr=scope_expr or f"(select scope from reality.responsibility_relations where id='{relation}')"
  return sql(db,f"select coalesce(atlas.native_ledger_operation_relation_internal_v1('{organization}','{ledger}','{actor}','{op}','institutional_pilot_operations',{scope_expr})::text,'')")
 for op in ("ledger.connection.propose","ledger.connection.withdraw","work.standing.propose","work.standing.revoke","work.create","work.assign","work.read","work.comment.read","work.comment.write","work.result.read"):
  check(common(person,op)==relation,"Common resolver lost exact existing operation: "+op)
  check(sql(db,f"select atlas.pilot_operation_relation_internal_v1('{org}','{lid}','{person}','{op}')")==relation,"Pilot adapter lost exact operation: "+op)
 check(common(person,"work.read","'{}'::jsonb")=="","Missing exact route scope")
 check(common(person,"work.read",f"(select scope||jsonb_build_object('boundaryKey','wrong') from reality.responsibility_relations where id='{relation}')")=="","Wrong boundary")
 check(common(person,"work.read",organization=str(uuid.uuid4()))=="","Wrong routing organization")
 check(common(person,"work.read",ledger=str(uuid.uuid4()))=="","Wrong Ledger")
 check(common(person,"finance.purchase")=="","Unlisted operation")
 check(common(worker_person,"work.read")=="","Seat alone is not authority")
 other=str(uuid.uuid4())
 sql(db,f"""insert into reality.responsibility_relations(id,carrier_person_entity_id,responsibility_key,title,jurisdiction_kind,jurisdiction_entity_id,permitted_operations,scope,establishment_kind,establishment_basis)
 select '{other}','{worker_person}',responsibility_key,'Fictional independent operational responsibility',jurisdiction_kind,jurisdiction_entity_id,array['work.read'],scope,'clone_fixture',jsonb_build_object('fixtureOnly',true)
 from reality.responsibility_relations where id='{relation}'""")
 try:
  check(common(worker_person,"work.read")==other,"Universal resolver must recognize independently established relation")
  check(common(worker_person,"work.assign")=="","Independent read is not assignment")
  check(sql(db,f"select coalesce(atlas.pilot_operation_relation_internal_v1('{org}','{lid}','{worker_person}','work.read')::text,'')")=="","Pilot admission must still deny nonsponsor")
  deny(api,key,worker,people,people_args)
  deny(api,key,worker,read,read_args)
  deny(api,key,worker,management,root)
  sql(db,f"update reality.responsibility_relations set relation_state='paused' where id='{other}'")
  check(common(worker_person,"work.read")=="","Paused independent relation")
 finally:
  sql(db,f"delete from reality.responsibility_relations where id='{other}'")
 rows=yes(api,key,manager,people,people_args)
 check(rows.get("authorityKind")=="institutional_pilot_operational_read" and rows.get("standingAssignmentPermitted") is True and rows.get("viewerPersonId")==person,"Exact operational roster")
 check(len(rows["items"])==3,"Only three fictional pilot participants")
 deny(api,key,manager,owner_people,people_args)
 deny(api,key,manager,read,dict(read_args,p_scope="native_ledger"))
 deny(api,key,manager,read,dict(read_args,p_scope="organization"))
 for token in (worker,second,outsider):
  deny(api,key,token,people,people_args)
  deny(api,key,token,read,read_args)
 deny(api,key,manager,people,dict(people_args,p_organization_id=str(uuid.uuid4())))
 deny(api,key,manager,read,dict(read_args,p_ledger_id=str(uuid.uuid4())))
 def page():
  status,d=p.p.w.rpc(api,key,manager,read,read_args)
  check(status==200 and d.get("contractVersion")=="company_work_accountability_native_ledger_v1" and d.get("authorityKind")=="institutional_pilot_operational_read" and d.get("organizationWideReadPermitted") is False and d.get("organizationWorkWithoutAnyCurrentNativeLedgerEvidenceCount") is None,"Exact operational accountability")
  return d
 old=page()
 check(len(old["items"])==1 and old["items"][0]["workState"]=="completed" and old["items"][0]["title"]=="Revisar la bomba de agua","Prior historical original visible")
 check(old["items"][0].get("lastResponsibleAllocation",{}).get("allocationState")=="completed","Completed responsibility preserved")
 # Each operation is evaluated separately. Work/Result read is not a write.
 for op in ("work.read","work.result.read","work.create","work.assign"):
  sql(db,f"update reality.responsibility_relations set permitted_operations=array_remove(permitted_operations,'{op}') where id='{relation}'")
  if op=="work.read":
   deny(api,key,manager,people,people_args);deny(api,key,manager,read,read_args)
  elif op=="work.result.read":deny(api,key,manager,read,read_args)
  else:
   check(yes(api,key,manager,people,people_args).get("standingAssignmentPermitted") is False,"No assignment without both operations")
   check(all(s.get("standingAssignmentPermitted") is False for s in yes(api,key,manager,standing,{}).get("outgoing",[]) if s.get("ledgerId")==lid),"Standing choice not admitted")
  sql(db,f"update reality.responsibility_relations set permitted_operations=array_append(permitted_operations,'{op}') where id='{relation}'")
 scopes=[s for s in yes(api,key,manager,standing,{})["outgoing"] if s.get("ledgerId")==lid and s.get("standingAssignmentPermitted") is True]
 check(len(scopes)==1 and scopes[0].get("workerName"),"Exact remaining accepted scope")
 date=sql(db,"select (now() at time zone 'America/Mexico_City')::date")
 args=dict(root,p_scope_id=scopes[0]["scopeId"],p_sentence="Revisar la cerca",p_execution_date=date,p_due_date=None,p_source_action_id=str(uuid.uuid4()),p_atlas_verification=False)
 before={t:count(db,t) for t in ("atlas.principal_ledger_authorities","atlas.organization_memberships","atlas.ledger_entitlements")}
 issued=yes(api,key,manager,"owner_create_native_ledger_today_work_self_api_v1",args)
 wid=issued["workItemId"]
 check(any(x["workItemId"]==wid and x["title"]==args["p_sentence"] and x["authorityKind"]=="institutional_pilot_operational_read" and x["responsibility"]["assigneePersonId"]==scopes[0]["workerPersonId"] for x in page()["items"]),"Same assigned Work in governor source")
 check(yes(api,key,manager,"owner_create_native_ledger_today_work_self_api_v1",args)["workItemId"]==wid,"Same original replay")
 result=yes(api,key,second,"report_connected_person_company_work_self_api_v1",{"p_work_item_id":wid,"p_result_kind":"blocked","p_idempotency_key":str(uuid.uuid4()),"p_payload":{"note":"Falta una pieza."}})
 check(result.get("workState")=="open","Blocked is not completion")
 result_args=dict(root,p_work_item_id=wid,p_limit=50)
 check(any(x["resultId"]==result["resultId"] and x["note"]=="Falta una pieza." for x in yes(api,key,manager,"read_institutional_pilot_original_work_results_self_api_v1",result_args)["items"]),"Actual report on same original")
 yes(api,key,manager,"append_native_original_work_comment_self_api_v1",dict(root,p_work_item_id=wid,p_source_action_id=str(uuid.uuid4()),p_body="Gracias. Revisa la pieza de repuesto."))
 sql(db,f"update reality.responsibility_relations set relation_state='paused' where id='{relation}'")
 deny(api,key,manager,people,people_args);deny(api,key,manager,read,read_args)
 sql(db,f"update reality.responsibility_relations set relation_state='active' where id='{relation}'")
 sql(db,f"delete from auth.sessions where id='{mc['session_id']}'::uuid")
 deny(api,key,manager,people,people_args);deny(api,key,manager,read,read_args)
 for t,n in before.items():check(count(db,t)==n,"No synthetic legacy authority: "+t)
 Path(a.output).write_text("PASS fictional governor source and original Work lifecycle. Browser, full indirect privacy, real governing custody and production still require acceptance.\n")
if __name__=="__main__":main()
