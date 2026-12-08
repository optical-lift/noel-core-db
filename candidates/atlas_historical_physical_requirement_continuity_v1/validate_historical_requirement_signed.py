#!/usr/bin/env python3
"""Held, local-only post-retirement historical Requirement continuity diagnostic."""
import argparse
import importlib.util
import json
import re
import uuid
from pathlib import Path
ROOT=Path(__file__).resolve().parents[2]
spec=importlib.util.spec_from_file_location("base",ROOT/"scripts/validate-atlas-work-prerequisite-signed-http.py")
base=importlib.util.module_from_spec(spec)
spec.loader.exec_module(base)
c1=base.c1
ORG,LEDGER=base.ORG,base.LEDGER
FARM="e5200000-0000-4000-8000-000000000b01"
BEDS=("e5200000-0000-4000-8000-000000000b03","e5200000-0000-4000-8000-000000000b04")
TASK="ed420000-0000-4000-8000-000000000005"
OCC="ed420000-0000-4000-8000-000000000004"
PARENT="ed420000-0000-4000-8000-000000000008"
REQ="ed420000-0000-4000-8000-000000000010"
LINK="ed420000-0000-4000-8000-000000000011"
ALLOC="ed420000-0000-4000-8000-000000000012"
PLAN="ed420000-0000-4000-8000-000000000013"
RPC="split_original_canonical_work_owner_self_api_v1"
def main():
    parser=argparse.ArgumentParser()
    parser.add_argument("--db-url",required=True)
    parser.add_argument("--output",required=True)
    args=parser.parse_args()
    check=base.check
    check(bool(re.fullmatch(r"postgres(ql)?://[^@]+@127[.]0[.]0[.]1:[0-9]+/postgres",args.db_url)),"Refuse nonlocal database")
    def sql(q): return base.sql(args.db_url,q)
    check(sql(f"SELECT count(*) FROM atlas.farms WHERE id='{FARM}' AND stable_key='clone-universal-garden'")=="1","Fictional farm required")
    check(sql(f"SELECT count(*) FROM atlas.work_items WHERE id='{PARENT}' AND stable_key='fictional-historical-combined-bed-work' AND work_state='open'")=="1","Fresh exact fictional parent required")
    check(sql(f"SELECT count(*) FROM atlas.tasks t JOIN atlas.planned_work_occurrences o ON o.id=t.planned_occurrence_id AND o.released_task_id=t.id WHERE t.id='{TASK}' AND o.id='{OCC}' AND t.status='archived' AND o.state='cancelled'")=="1","Fictional source must already be retired; does not test retirement")
    api,key=c1.local_status()
    tokens={}
    for name,expected in base.setup_auth(args.db_url):
        bearer,claims=c1.sign_in(api,key,name)
        sid=str(uuid.UUID(claims["session_id"]))
        check(claims.get("sub")==expected and sql(f"SELECT count(*) FROM auth.sessions WHERE id='{sid}' AND user_id='{expected}'")=="1","Real independent fictional session required")
        tokens[name]=bearer
    owner,worker=tokens["owner"],tokens["worker"]
    def ok(token,name,payload): return base.allow(api,key,token,name,payload)
    def deny(token,name,payload,code):
        status,obj=base.rpc(api,key,token,name,payload)
        check(status in (400,401,403,409) and isinstance(obj,dict) and obj.get("code")==code,
              f"{name}: expected {code}, got {status}: {str(obj)[:200]}")
    ok(owner,"establish_farm_crop_ledger_custody_self_api_v1",
       dict(p_farm_id=FARM,p_ledger_id=LEDGER,p_review={"cropLedgerBoundaryReviewed":True,"authorityDomain":"farm_crop_operations"}))
    for i,bed in enumerate(BEDS,3):
        body=dict(p_ledger_id=LEDGER,p_work_item_id=PARENT,p_object_id=bed,
            p_review={"humanConfirmed":True,"reviewedWorkStableKey":"fictional-historical-combined-bed-work","reviewedObjectKey":f"clone-upick-bed-{i}"})
        receipt=ok(owner,"establish_work_growing_object_context_self_api_v1",body)
        check(receipt.get("created") is True and receipt.get("confersAccess") is False,"Original reviewed legacy link path lost")
        again=ok(owner,"establish_work_growing_object_context_self_api_v1",body)
        check(again.get("created") is False and again.get("contextId")==receipt.get("contextId"),"Legacy reviewed link replay changed identity")
    print("PASS existing signed legacy reviewed context insertion and replay")
    def original_state():
        return tuple(sql(q) for q in (
          f"SELECT row_to_json(r)::text FROM atlas.work_requirements r WHERE id='{REQ}'",
          f"SELECT row_to_json(t)::text FROM atlas.tasks t WHERE id='{TASK}'",
          f"SELECT row_to_json(o)::text FROM atlas.planned_work_occurrences o WHERE id='{OCC}'",
          f"SELECT jsonb_agg(to_jsonb(l) ORDER BY l.id)::text FROM atlas.work_item_context_links l WHERE work_item_id='{PARENT}'",
          f"SELECT establishment_basis::text FROM atlas.work_allocations WHERE id='{ALLOC}'",
          f"SELECT concat_ws('|',first_planned_service_date,planned_service_date,exposure_service_date,responsible_allocation_id) FROM atlas.work_execution_plans WHERE id='{PLAN}'"))
    immutable=original_state()
    def counts():
        return tuple(int(sql("SELECT count(*) FROM atlas."+t)) for t in
          ("work_items","work_decomposition_groups","work_decomposition_members","work_item_context_links","work_requirement_links","work_allocations","work_execution_plans","work_execution_results","work_result_acceptances","tasks"))
    before=counts()
    parts=[dict(subjectDomain="spatial",subjectKind="growing_object",subjectId=bed,
          title=f"Fictional renewed measure and stake Bed {i}",instructions="Exact independently confirmed present need.",
          confirmPresentNeed=True,historicalRequirementId=REQ)
          for i,bed in enumerate(BEDS,3)]
    action=dict(p_organization_id=ORG,p_ledger_id=LEDGER,p_parent_work_item_id=PARENT,
       p_parts=parts,p_action_id=str(uuid.uuid4()),p_decision_reason="Both exact fictional Beds still need independent current Work.")
    for who in ("worker","outsider","no-seat"):
        deny(tokens[who],RPC,action,"42501")
    deny(owner,RPC,{**action,"p_parts":[{**parts[0],"confirmPresentNeed":False},parts[1]]},"23514")
    deny(owner,RPC,{**action,"p_parts":[{**parts[0],"historicalRequirementId":str(uuid.uuid4())},parts[1]]},"23514")
    deny(owner,RPC,{**action,"p_parts":[{**parts[0],"subjectId":"e5200000-0000-4000-8000-000000000b05"},parts[1]]},"23514")
    deny(owner,RPC,{**action,"p_parts":[{**parts[0],"resultContractKey":"ordinary_company_work_worker_attestation_v1","confirmWorkerAttestationAuthority":True},parts[1]]},"23514")
    deny(worker,"report_self_responsible_company_work_self_api_v1",
        dict(p_work_item_id=PARENT,p_result_kind="completed",p_idempotency_key=str(uuid.uuid4()),p_payload={}),"42501")
    check(counts()==before and original_state()==immutable,"Denied attempt changed historical source")
    result=ok(owner,RPC,action)
    children=result.get("children",[])
    check(result.get("historicalRequirementId")==REQ and result.get("requirementSatisfactionClaimed") is False
          and result.get("childrenUnassigned") is True and len(children)==2
          and {x["subjectId"] for x in children}==set(BEDS),"Wrong continuity receipt")
    ids=[str(uuid.UUID(x["workItemId"])) for x in children]
    check(len(set(ids))==2 and PARENT not in ids,"Distinct original identities required")
    check(all(x.get("resultContractKey")=="ordinary_company_work_manager_acceptance_v1" for x in children),"Historical policy changed")
    check(original_state()==immutable,"Requirement, source, reviewed links, old dates or responsibility basis changed")
    check(sql(f"SELECT work_state FROM atlas.work_items WHERE id='{PARENT}'")=="superseded","Parent not superseded")
    check(sql(f"SELECT state FROM atlas.work_allocations WHERE id='{ALLOC}'")=="released","Old allocation not released")
    check(sql(f"SELECT plan_state FROM atlas.work_execution_plans WHERE id='{PLAN}'")=="withdrawn","Old plan not withdrawn")
    check(sql(f"SELECT active::text FROM atlas.work_requirement_links WHERE id='{LINK}'")=="false","Old resolver remains active")
    for child in ids:
        check(sql(f"SELECT count(*) FROM atlas.work_requirement_links WHERE requirement_id='{REQ}' AND work_item_id='{child}' AND active AND link_role='advances' AND metadata->>'requiresSeparateRequirementAdjudication'='true'")=="1","Exact partial contribution missing")
    after=counts()
    check(tuple(a-b for a,b in zip(after,before))==(2,1,2,2,2,0,0,0,0,0),"Reconciliation created unintended objects")
    replay=ok(owner,RPC,action)
    check(replay.get("idempotent") is True and replay.get("children")==children and counts()==after,"Replay duplicated reconciliation")
    check(original_state()==immutable,"History changed during replay")
    Path(args.output).write_text("PASS fictional retired legacy source: reviewed context parity, exact current Need, protected original Requirement and partial advances, source/old dates/basis invariance, historical allocation release/plan withdrawal, unchanged policy, denials and replay. Source retirement, concurrent competing dependency writes and separate Requirement adjudication not proven.\n")
if __name__=="__main__": main()
