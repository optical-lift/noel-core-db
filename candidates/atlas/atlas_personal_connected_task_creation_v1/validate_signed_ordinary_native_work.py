#!/usr/bin/env python3
"""Held ordinary native Work proof: existing runtime, fictional localhost only.

Reuses the reviewed native-intake DML fixture and C1 genuine signed helpers.
Do not replay the already-versioned composer migration. No protected execution
is authorized by this source. The historical composer probe is unchanged.
"""
import argparse
import importlib.util
import re
import uuid
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

HERE=Path(__file__).resolve().parent
ROOT=HERE.parents[2]
spec=importlib.util.spec_from_file_location("atlas_work_auth",ROOT/"scripts/validate-atlas-work-prerequisite-signed-http.py")
base=importlib.util.module_from_spec(spec)
spec.loader.exec_module(base)
c1=base.c1
OWNER="e5200000-0000-4000-8000-000000000101"
PEER="e5200000-0000-4000-8000-000000000102"
OUTSIDER="e5200000-0000-4000-8000-000000000103"
NO_SEAT="e5200000-0000-4000-8000-000000000104"
ORG="e5200000-0000-4000-8000-000000000801"
LEDGER="e5200000-0000-4000-8000-000000000401"

def check(value,label): c1.check(value,label)

def main():
 p=argparse.ArgumentParser()
 p.add_argument("--db-url",required=True)
 p.add_argument("--output",required=True)
 p.add_argument("--journey", choices=("scheduled","unscheduled"), default="scheduled",
                help="Independent completion witness; scheduled remains the historical default.")
 args=p.parse_args()
 check(bool(re.fullmatch(r"postgres(ql)?://[^@]+@127[.]0[.]0[.]1:[0-9]+/postgres",args.db_url)),"Local database only")
 sql=lambda q:c1.sql(args.db_url,q)
 check(sql("select count(*) from atlas.work_items where id::text like 'e5200000-%'")=="3","Exact fictional native-intake fixture required")
 check(sql("select count(*) from atlas.work_result_contract_policies where contract_key='ordinary_company_work_worker_attestation_v1' and active and source_domain='organization' and acceptance_mode='worker_attestation'")=="1","Existing ordinary policy fixture required")
 api,key=c1.local_status()
 check(bool(re.match(r"^http://127[.]0[.]0[.]1:[0-9]+(?:/|$)",api)),"Local signed HTTP only")
 sessions={}
 for who,uid in base.setup_auth(args.db_url):
  token,claims=c1.sign_in(api,key,who)
  check(claims.get("sub")==uid and claims.get("session_id"),"Distinct signed actor required")
  session_id=str(uuid.UUID(claims["session_id"]))
  check(sql(f"select count(*) from auth.sessions where id='{session_id}'::uuid and user_id='{uid}'::uuid")=="1","Persisted local session required")
  sessions[who]=token
 o,w,x,z=(sessions[k] for k in ("owner","worker","outsider","no-seat"))
 def rpc(token,name,payload): return c1.rpc(api,key,name,payload,token)
 def ok(token,name,payload):
  code,value=rpc(token,name,payload)
  check(code==200 and isinstance(value,dict) and value.get("ok") is True,
        f"{name}: expected signed success, HTTP {code}, SQLSTATE {value.get('code') if isinstance(value,dict) else 'unknown'}")
  return value
 def deny(token,name,payload,codes=("42501",)):
  code,value=rpc(token,name,payload)
  check(code>=400 and code!=404 and isinstance(value,dict) and value.get("code") in codes,
        f"{name}: required source denial {codes}, HTTP {code}")
 def count(table): return int(sql(f"select count(*) from {table}"))
 org,ledger=ORG,LEDGER
 contextual="create_contextual_ledger_work_self_api_v1"
 def bound(event,person=None,date=None,unassigned=False):
  return {"p_organization_id":org,"p_ledger_id":ledger,"p_occurrence_id":event,
          "p_sentence":"Synthetic ordinary original","p_recipient_person_id":person,
          "p_execution_date":date,"p_unassigned":unassigned,"p_source_action_id":str(uuid.uuid4())}
 def ledger_item(work):
  code,packet=rpc(o,"company_work_accountability_native_ledger_self_api_v1",
    {"p_organization_id":org,"p_ledger_id":ledger,"p_scope":"native_ledger","p_limit":200,"p_after_work_item_id":None})
  check(code==200 and isinstance(packet,dict) and
        packet.get("contractVersion")=="company_work_accountability_native_ledger_v1" and
        packet.get("organizationId")==org and packet.get("selectedNativeLedgerId")==ledger and
        packet.get("facts",{}).get("privatePersonalAtlasNotRead") is True,
        "Exact signed governing Ledger read contract")
  rows=[row for row in packet["items"] if row.get("workItemId")==work]
  check(len(rows)==1,"One original in governing Ledger")
  return rows[0]
 task_count=count("atlas.task_entries")
 # First beta ordinary Work: newly authored native original, not a seeded
 # legacy_task, Event or physical Subject. Exact-Work consent is bounded;
 # this does not prove kind/amount standing-agreement capacity enforcement.
 my_work="connected_person_my_work_self_api_v1"
 propose_scope="propose_native_ledger_exact_work_scope_owner_self_api_v1"
 respond_scope="respond_native_ledger_standing_scope_self_api_v1"
 assign_scope="assign_native_ledger_company_work_under_scope_owner_self_api_v1"
 report="report_connected_person_company_work_self_api_v1"
 my_args={"p_limit":100,"p_after_allocation_id":None}
 def own_rows(token,work_id):
  packet=ok(token,my_work,my_args)
  check(packet.get("hasMore") is False,"Small fictional fixture must not hide rows beyond first page")
  return [row for row in packet["items"] if row.get("workItemId")==work_id]
 def work_allocations(work_id):
  return sql(f"select count(*) from atlas.work_allocations where work_item_id='{work_id}'::uuid")
 def work_plans(work_id):
  return sql(f"select count(*) from atlas.work_execution_plans where work_item_id='{work_id}'::uuid")
 before_native=int(sql("select count(*) from atlas.work_items"))
 native_args=bound(None,unassigned=True)
 native_args["p_sentence"]="Synthetic ordinary document review"
 # Wrong Ledger and no-seat actors may not manufacture an original.
 deny(x,contextual,native_args)
 deny(z,contextual,native_args)
 check(count("atlas.work_items")==before_native,"Denied author creates no original")
 native=ok(o,contextual,native_args)
 work=str(uuid.UUID(native["workItemId"]))
 check(native.get("reviewState")=="accepted_for_ledger" and
       native.get("responsiblePersonId") is None and native.get("allocationId") is None and
       native.get("planId") is None and native.get("executionDate") is None and
       native.get("occurrenceId") is None and native.get("oneCanonicalWorkIdentity") is True,
       "Native governor-authored original exists without assignment, Event or date")
 check(native==ok(o,contextual,native_args),"Unassigned author retry retains original")
 intake_id=str(uuid.UUID(native["intakeId"]))
 # Both distinct evidence classes must survive, with the same real author;
 # an exact original recording is not verified-source provenance or consent.
 def relevance_count(kind):
  return sql(f"select count(*) from atlas.company_work_native_ledger_relevance where work_item_id='{work}'::uuid and ledger_id='{ledger}'::uuid and attribution_state='active' and evidence_kind='{kind}' and established_by_person_id='{OWNER}'::uuid")
 check(relevance_count("participant_attested")=="1","Original participant provenance must survive")
 # The uncorrected runtime can still diagnose the standing-scope refusal
 # below. A successful proposal must have its lawful owner evidence.
 owner_evidence=relevance_count("owner_attested")
 check(sql(f"select source_object_type from atlas.work_items where id='{work}'::uuid")
       =="ledger_work_intake","Native original must not be rewritten as legacy Task")
 check(work_allocations(work)=="0" and work_plans(work)=="0" and
       not own_rows(w,work) and not own_rows(x,work) and not own_rows(z,work),"Unassigned original confers no recipient responsibility")
 status=ok(o,"ledger_work_submission_status_self_api_v1",{"p_intake_id":native["intakeId"]})
 check(status.get("workItemId")==work and status.get("reviewState")=="accepted_for_ledger" and
       status.get("title")==native_args["p_sentence"] and status.get("attentionDateProposal") is None,
       "Governor reads accepted original without allocation or proposed date")
 other_args=bound(None,unassigned=True)
 other_args["p_sentence"]="Synthetic unrelated ordinary document"
 other=str(uuid.UUID(ok(o,contextual,other_args)["workItemId"]))
 check(work!=other and sql("select count(*) from atlas.work_items")==str(before_native+2),
       "Two independently authored originals, not copies")
 terms={"p_organization_id":org,"p_ledger_id":ledger,"p_worker_person_id":PEER,
        "p_work_item_id":work,"p_terms":"Fictional Person accepts only this original document review.",
        "p_valid_until":None}
 # Diagnose the exact historical integration seam without fabricating an
 # owner attestation or accepting a 404/missing RPC as an authorization denial.
 # A future lawful source correction must let this same signed root proceed.
 deny(w,propose_scope,terms)
 deny(x,propose_scope,terms)
 deny(z,propose_scope,terms)
 scopes_before=count("atlas.company_work_standing_assignment_scopes")
 code,scope=rpc(o,propose_scope,terms)
 if code==400 and isinstance(scope,dict) and scope.get("code")=="23514" and scope.get("message")=="Exact established native Ledger Work relevance required":
  check(sql(f"select count(*) from atlas.company_work_native_ledger_relevance where work_item_id='{work}'::uuid and ledger_id='{ledger}'::uuid and attribution_state='active' and evidence_kind='participant_attested'")=="1" and
        count("atlas.company_work_standing_assignment_scopes")==scopes_before and work_allocations(work)=="0",
        "Relevance denial must preserve actual original and create no scope or responsibility")
  raise AssertionError("BLOCKED_NATIVE_INTAKE_RELEVANCE: accepted native intake not admitted by exact-scope source; no fabricated attestation or permission bypass")
 check(code==200 and isinstance(scope,dict) and scope.get("ok") is True,"Signed exact-scope proposal required")
 check(owner_evidence=="1" and relevance_count("owner_attested")=="1" and
       sql(f"select count(*) from atlas.company_work_native_ledger_relevance where work_item_id='{work}'::uuid and ledger_id='{ledger}'::uuid and attribution_state='active' and evidence_kind='owner_attested' and attestation_source_ref='atlas.ledger_work_intakes:{intake_id}'")=="1",
       "Owner evidence is tied to explicit authored intake, not seeded or invented")
 check(count("atlas.company_work_standing_assignment_scopes")==scopes_before+1,"One proposed scope only")
 sid=str(uuid.UUID(scope["scopeId"]))
 check(scope.get("coverageMode")=="exact_work" and scope.get("coveredWorkItemId")==work and
       scope.get("workerConsentRecorded") is False,"Proposal records no invented consent")
 allocation_args={"p_work_item_id":work,"p_scope_id":sid,
                  "p_reason":"Allocate existing ordinary original under signed exact scope."}
 deny(o,assign_scope,allocation_args,("23514",))
 check(work_allocations(work)=="0" and work_plans(work)=="0","Pending consent establishes no responsibility")
 deny(x,respond_scope,{"p_scope_id":sid,"p_decision":"accept"})
 deny(z,respond_scope,{"p_scope_id":sid,"p_decision":"accept"})
 response=ok(w,respond_scope,{"p_scope_id":sid,"p_decision":"accept"})
 check(response.get("state")=="active" and response.get("assignmentCreated") is False and
       response.get("personConsentRecorded") is True and work_allocations(work)=="0",
       "Signed acceptance alone does not allocate original")
 check(sql(f"select count(*) from atlas.company_work_standing_assignment_scopes where id='{sid}'::uuid and scope_state='active' and accepted_by_person_id='{PEER}'::uuid and accepted_at is not null")=="1",
       "Persisted consent belongs to actual recipient")
 deny(o,assign_scope,{**allocation_args,"p_work_item_id":other},("23514",))
 check(work_allocations(other)=="0" and work_plans(other)=="0","Exact scope cannot allocate other native original")
 deny(w,assign_scope,allocation_args)
 deny(x,assign_scope,allocation_args)
 deny(z,assign_scope,allocation_args)
 # Two requests cannot create two responsible allocations.
 with ThreadPoolExecutor(max_workers=2) as pool:
  futures=[pool.submit(rpc,o,assign_scope,allocation_args) for _ in range(2)]
  attempts=[f.result(timeout=40) for f in futures]
 successes=[value for code,value in attempts if code==200 and isinstance(value,dict) and value.get("ok") is True]
 check(bool(successes),"At least one exact authorized allocation must succeed")
 assigned=successes[0]
 aid=str(uuid.UUID(assigned["allocationId"]))
 for code,value in attempts:
  check(isinstance(value,dict) and
        ((code==200 and value.get("ok") is True and value.get("allocationId")==aid)
         or (code==400 and value.get("code")=="23514" and value.get("message")=="An active responsible Person already owns this Work")),
        "Concurrent allocation must return same identity or exact already-owned denial")
 check(assigned.get("workItemId")==work and assigned.get("scopeId")==sid and
       assigned.get("responsiblePersonId")==PEER and assigned.get("newWorkCreated") is False and
       assigned.get("workerAcceptancePerTaskRequired") is False and
       work_allocations(work)=="1" and work_plans(work)=="0",
       "Allocate same native original without second acceptance or forced date")
 # Existing command has no action-id: retry may explicitly reject the
 # already-active allocation but may never create another one.
 code,again=rpc(o,assign_scope,allocation_args)
 check(isinstance(again,dict) and
       ((code==200 and again.get("ok") is True and again.get("allocationId")==aid)
        or (code==400 and again.get("code")=="23514" and again.get("message")=="An active responsible Person already owns this Work")) and work_allocations(work)=="1",
       "Allocation retry must preserve one exact responsibility")
 rows=own_rows(w,work)
 check(len(rows)==1 and rows[0].get("allocationId")==aid and
       rows[0].get("scheduleState")=="unscheduled" and rows[0].get("planId") is None and
       not own_rows(x,work) and not own_rows(z,work),"Signed My Work exposes unscheduled original only to authorized Person")
 plan_args={"p_work_item_id":work,"p_service_date":"2030-11-06",
            "p_reason":"Fictional responsible Person independently selects a day."}
 deny(x,"connected_person_place_work_self_api_v1",plan_args)
 deny(z,"connected_person_place_work_self_api_v1",plan_args)
 if args.journey=="scheduled":
  plan=ok(w,"connected_person_place_work_self_api_v1",plan_args)
  check(plan.get("workItemId")==work and plan.get("executionDate")=="2030-11-06" and
        bool(plan.get("planId")) and work_allocations(work)=="1","Person selects plan on same original")
  day_packet=ok(w,"connected_person_company_work_day_self_api_v1",{"p_date":"2030-11-06"})
  check(sum(row.get("workItemId")==work and row.get("allocationId")==aid and
            row.get("planId")==plan["planId"] for row in day_packet["items"])==1,
        "One original and one responsibility in signed Person day")
 else:
  # Completion does not require placement. Do not fabricate a plan or bypass
  # authorization: only the distinct signed Result command is exercised here.
  check(work_plans(work)=="0" and work_allocations(work)=="1",
        "Unscheduled witness retains exact accepted responsibility and no plan")
  check(sql(f"select count(*) from atlas.work_execution_plan_events where work_item_id='{work}'::uuid")=="0",
        "Unscheduled witness has no plan history before Result")
 check(sql(f"select result_contract_key from atlas.work_items where id='{work}'::uuid")
       =="ordinary_company_work_worker_attestation_v1","Native original retains ordinary Result contract")
 # Fixed read-only synthetic carrier counts, optional held or retired
 # relations counted only if installed.
 relations=("atlas.work_items","atlas.task_entries","atlas.tasks",
            "atlas.task_release_queue_items","atlas.planned_work_occurrences",
            "atlas.work_execution_plans","atlas.company_work_initial_responsibility_offers",
            "atlas.governed_prework_candidate_offers_v1")
 def carrier_counts():
  return {relation:sql(f"select count(*) from {relation}") for relation in relations
          if sql(f"select to_regclass('{relation}') is not null") in ("t","true")}
 before_result=carrier_counts()
 result_args={"p_work_item_id":work,"p_result_kind":"completed",
              "p_idempotency_key":"clone-native-ordinary-document-review-complete",
              "p_payload":{"note":"Fictional ordinary document review performed."}}
 deny(x,report,result_args)
 deny(z,report,result_args)
 actual=ok(w,report,result_args)
 check(actual.get("workItemId")==work and actual.get("resultKind")=="completed" and
       actual.get("workState")=="completed" and bool(actual.get("resultId")),
       "Authorized worker completes newly authored native original")
 replay=ok(w,report,result_args)
 check(replay.get("resultId")==actual["resultId"],"Same Result identity on completion retry")
 check(sql(f"select count(*) from atlas.work_execution_results where work_item_id='{work}'::uuid")=="1" and
       sql(f"select count(*) from atlas.work_result_acceptances where work_item_id='{work}'::uuid and decision='accepted'")=="1" and
       sql(f"select count(*) from atlas.work_allocations where id='{aid}'::uuid and work_item_id='{work}'::uuid and state='completed'")=="1",
       "One truthful Result, acceptance and completed exact allocation")
 check(not own_rows(w,work),"Completed original leaves active My Work")
 item=ledger_item(work)
 check(item.get("workState")=="completed" and
       item.get("latestAcceptedResult",{}).get("resultId")==actual["resultId"] and
       item.get("latestAcceptedResult",{}).get("decision")=="accepted",
       "Governor reads same accepted Result on original")
 check(carrier_counts()==before_result and
       sql("select count(*) from atlas.work_items")==str(before_native+2) and
       sql("select count(*) from atlas.task_entries")==str(task_count),
       "Result creates no new counted Work, Task, offer, occurrence or plan carrier")
 check(work_allocations(other)=="0" and work_plans(other)=="0" and
       sql(f"select work_state from atlas.work_items where id='{other}'::uuid")=="open",
       "Unrelated original remains open and unassigned")
 if args.journey=="unscheduled":
  check(work_plans(work)=="0" and
        sql(f"select count(*) from atlas.work_execution_plan_events where work_item_id='{work}'::uuid")=="0",
        "Unscheduled Result and retry create neither plan nor plan history")
  receipt="PASS independent unscheduled ordinary original exact consent, allocation, same Result and counted carrier invariance; positive recipient placement not exercised or proven"
 else:
  receipt="PASS newly authored native ordinary original exact consent, allocation, personal placement, same Result and counted carrier invariance"
 print(receipt)
 Path(args.output).parent.mkdir(parents=True,exist_ok=True)
 Path(args.output).write_text(receipt+"\n")
if __name__=="__main__": main()
