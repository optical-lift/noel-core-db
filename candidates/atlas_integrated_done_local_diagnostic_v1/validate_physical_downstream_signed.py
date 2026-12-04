#!/usr/bin/env python3
"""Integrated local-only physical child journey; exact held source pair required."""
import argparse
import importlib.util
import re
import uuid
from pathlib import Path

ROOT=Path(__file__).resolve().parents[2]
spec=importlib.util.spec_from_file_location("trusted_base",ROOT/"scripts/validate-atlas-work-prerequisite-signed-http.py")
base=importlib.util.module_from_spec(spec)
spec.loader.exec_module(base)
c1=base.c1
ORG,LEDGER=base.ORG,base.LEDGER
FARM="e5200000-0000-4000-8000-000000000b01"
BED3="e5200000-0000-4000-8000-000000000b03"
BED4="e5200000-0000-4000-8000-000000000b04"
SPLIT="split_original_canonical_work_owner_self_api_v1"
CHOICES="owner_original_subject_choices_for_work_self_api_v1"
check=base.check

def uid(value):
    check(isinstance(value,str) and str(uuid.UUID(value))==value,"Exact UUID required")
    return value

def main():
    p=argparse.ArgumentParser()
    p.add_argument("--db-url",required=True)
    p.add_argument("--output",required=True)
    args=p.parse_args()
    check(bool(re.fullmatch(r"postgres(ql)?://[^@]+@127[.]0[.]0[.]1:[0-9]+/postgres",args.db_url)),"Refuse nonlocal database")
    def sql(q): return base.sql(args.db_url,q)
    check(sql(f"SELECT count(*) FROM atlas.farms WHERE id='{FARM}'::uuid AND stable_key='clone-universal-garden'")=="1","Exact synthetic farm required")
    check(sql(f"SELECT count(*) FROM atlas.farm_crop_ledger_custody_v1 WHERE farm_id='{FARM}'::uuid")=="0","Fresh fixture required; never reuse custody")
    api,key=c1.local_status()
    actors={}
    for name,expected in base.setup_auth(args.db_url):
        token,claims=c1.sign_in(api,key,name)
        sid=uid(claims.get("session_id"))
        check(claims.get("sub")==expected and sql(f"SELECT count(*) FROM auth.sessions WHERE id='{sid}'::uuid AND user_id='{expected}'::uuid")=="1","Independent genuine session required")
        actors[name]=token
    owner,worker=actors["owner"],actors["worker"]
    def ok(token,name,payload): return base.allow(api,key,token,name,payload)
    def deny(token,name,payload,code):
        status,body=base.rpc(api,key,token,name,payload)
        check(status in (400,401,403,409) and isinstance(body,dict) and body.get("code")==code,
              f"{name}: expected {code}, got HTTP {status}: {str(body)[:180]}")
    parent=ok(owner,"create_contextual_ledger_work_self_api_v1",
        dict(p_organization_id=ORG,p_ledger_id=LEDGER,p_occurrence_id=None,
             p_sentence="Synthetic native Work: measure and stake Beds 3 and 4",
             p_recipient_person_id=None,p_execution_date=None,p_unassigned=True,
             p_source_action_id=str(uuid.uuid4())))
    work=uid(parent.get("workItemId"))
    check(parent.get("allocationId") is None and parent.get("planId") is None
          and parent.get("reviewState")=="accepted_for_ledger"
          and parent.get("oneCanonicalWorkIdentity") is True,
          "Native parent must be genuinely authored, accepted and unassigned")
    check(sql(f"SELECT count(*) FROM atlas.ledger_work_intakes WHERE work_item_id='{work}'::uuid AND ledger_id='{LEDGER}'::uuid AND review_state='accepted_for_ledger'")=="1","Exact native intake required")
    choices=dict(p_organization_id=ORG,p_ledger_id=LEDGER,p_work_item_id=work,p_limit=100,p_after_subject_id=None)
    parts=[dict(subjectDomain="spatial",subjectKind="growing_object",subjectId=bed,
                title="Synthetic stake "+label,instructions="Measure this exact fictional Bed.")
           for bed,label in ((BED3,"Bed 3"),(BED4,"Bed 4"))]
    action=dict(p_organization_id=ORG,p_ledger_id=LEDGER,p_parent_work_item_id=work,
                p_parts=parts,p_action_id=str(uuid.uuid4()),
                p_decision_reason="Separate independently actionable fictional Beds.")
    def counts():
        return tuple(sql("SELECT count(*) FROM atlas."+t) for t in
                     ("work_items","work_decomposition_groups","work_decomposition_members","work_item_context_links","work_allocations","work_execution_plans","work_execution_results","work_result_acceptances","tasks"))
    before=counts()
    check(ok(owner,CHOICES,choices).get("choices")==[],"No farm custody means no physical choices")
    for who in ("worker","outsider","no-seat"):
        deny(actors[who],SPLIT,action,"42501")
        deny(actors[who],CHOICES,choices,"42501")
    deny(owner,SPLIT,action,"42501")
    check(counts()==before,"Denied split mutated source")
    custody=ok(owner,"establish_farm_crop_ledger_custody_self_api_v1",
        dict(p_farm_id=FARM,p_ledger_id=LEDGER,p_review={
            "cropLedgerBoundaryReviewed":True,"authorityDomain":"farm_crop_operations"}))
    uid(custody.get("custodyId"))
    admitted=ok(owner,CHOICES,choices).get("choices",[])
    check({BED3,BED4} <= {x.get("subjectId") for x in admitted},"Exact custody Bed choices missing")
    deny(owner,SPLIT,{**action,"p_ledger_id":c1.LEDGER_B},"42501")
    deny(owner,SPLIT,{**action,"p_parts":[parts[0],parts[0]]},"23505")
    check(counts()==before,"Denied split minted source")
    receipt=ok(owner,SPLIT,action)
    gid=uid(receipt.get("decompositionId"))
    children=receipt.get("children",[])
    check(receipt.get("parentHistoryPreserved") is True and receipt.get("childrenUnassigned") is True
          and receipt.get("parentWorkItemId")==work and len(children)==2
          and {x.get("subjectId") for x in children}=={BED3,BED4},"Native decomposition receipt mismatch")
    ids=[uid(x.get("workItemId")) for x in children]
    check(len(set(ids))==2 and work not in ids,"Expected separate original identities")
    check(sql(f"SELECT work_state FROM atlas.work_items WHERE id='{work}'::uuid")=="superseded","Parent history not conserved")
    for x in children:
        child=uid(x["workItemId"]); bed=uid(x["subjectId"])
        check(sql(f"""SELECT count(*) FROM atlas.work_item_context_links l
          JOIN atlas.work_decomposition_members m ON m.child_work_item_id=l.work_item_id
          WHERE l.work_item_id='{child}'::uuid AND l.subject_id='{bed}'::uuid
            AND m.group_id='{gid}'::uuid AND m.subject_id=l.subject_id
            AND l.provenance->>'nativeLedgerId'='{LEDGER}'
            AND l.provenance->>'parentWorkItemId'='{work}'
            AND l.metadata='{{"confersAccess":false,"createsWork":false}}'::jsonb""")=="1","Exact context/source receipt required")
    after=counts()
    check(tuple(int(a)-int(b) for a,b in zip(after,before))==(2,1,2,2,0,0,0,0,0),
          "Split fabricated responsibility, plan, Result, acceptance or Task")
    replay=ok(owner,SPLIT,action)
    check(replay.get("idempotent") is True and replay.get("decompositionId")==gid and replay.get("children")==children,"Replay changed original group")
    deny(owner,SPLIT,{**action,"p_decision_reason":"Different original decision."},"23505")
    check(counts()==after,"Replay or collision created extra state")
    mine=ok(worker,"connected_person_my_work_self_api_v1",dict(p_limit=100,p_after_allocation_id=None))
    check(not any(w.get("workItemId") in ids for w in mine.get("items",[])),"Context became responsibility")
    # Downstream signed journey on the two separately governed original children.
    import concurrent.futures
    import threading
    person="e5200000-0000-4000-8000-000000000102"
    bed3=next(x["workItemId"] for x in children if x["subjectId"]==BED3)
    bed4=next(x["workItemId"] for x in children if x["subjectId"]==BED4)
    def assign(child,day):
        action=dict(p_organization_id=ORG,p_ledger_id=LEDGER,p_work_item_id=child,
            p_target_person_id=person,p_service_date=day,p_action_id=str(uuid.uuid4()),
            p_reason="Establish exact fictional original responsibility.")
        deny(worker,"owner_direct_assign_existing_original_work_self_api_v1",action,"42501")
        receipt=ok(owner,"owner_direct_assign_existing_original_work_self_api_v1",action)
        check(receipt.get("workItemId")==child and receipt.get("targetPersonId")==person
              and receipt.get("newWorkCreated") is False and receipt.get("newTaskCreated") is False,
              "Assignment must preserve exact original")
        replay=ok(owner,"owner_direct_assign_existing_original_work_self_api_v1",action)
        check(replay.get("idempotent") is True and replay.get("allocationId")==receipt.get("allocationId"),
              "Assignment retry must preserve exact allocation")
        return uid(receipt.get("allocationId"))
    def subject(work,bed):
        return dict(p_organization_id=ORG,p_ledger_id=LEDGER,p_work_item_id=work,
            p_subject_domain="spatial",p_subject_kind="growing_object",p_subject_id=bed)
    def disclose(bed,cls,kind):
        receipt=ok(owner,"governor_set_subject_disclosure_self_api_v1",
            dict(p_organization_id=ORG,p_ledger_id=LEDGER,p_target_person_id=person,
                 p_subject_domain="spatial",p_subject_kind="growing_object",p_subject_id=bed,
                 p_disclosure_class=cls,p_decision_kind=kind,p_source_action_id=str(uuid.uuid4()),
                 p_reason="Review exact fictional Bed field class for original Work."))
        check(receipt.get("currentlyGranted") is (kind=="grant"),"Exact current disclosure decision required")
    def visible(child):
        page=ok(worker,"connected_person_my_work_self_api_v1",dict(p_limit=100,p_after_allocation_id=None))
        return [x for x in page.get("items",[]) if x.get("workItemId")==child]
    alloc3=assign(bed3,"2030-10-30")
    check(not visible(bed3),"Assignment alone disclosed physical Work")
    deny(worker,"connected_person_original_work_subject_self_api_v1",subject(bed3,BED3),"42501")
    disclose(BED3,"identity","grant")
    card=ok(worker,"connected_person_original_work_subject_self_api_v1",subject(bed3,BED3))
    check(card.get("subjectId")==BED3 and card.get("conditionDisclosed") is False
          and card.get("notesAndMetadataDisclosed") is False
          and card.get("fullFarmReaderAccessGranted") is False and not visible(bed3),
          "Identity-only disclosure must not expose condition or Work free text")
    disclose(BED3,"condition","grant")
    rows=visible(bed3)
    check(len(rows)==1 and rows[0].get("allocationId")==alloc3 and rows[0].get("workOn")=="2030-10-30"
          and not visible(bed4),"Exact Bed 3 assignment and date must not disclose Bed 4")
    deny(worker,"connected_person_original_work_subject_self_api_v1",subject(bed4,BED4),"42501")
    deny(actors["outsider"],"connected_person_original_work_subject_self_api_v1",subject(bed3,BED3),"42501")
    disclose(BED3,"condition","withhold")
    check(not visible(bed3),"Withheld condition must close Work free text")
    disclose(BED3,"condition","grant")
    check(len(visible(bed3))==1,"Regrant did not restore same original")
    print("PASS signed physical assignment and bounded identity/condition disclosure")
    # Independent signed sessions, two actions; exactly one accepted original Result.
    second,claims=c1.sign_in(api,key,"worker")
    first_claims=c1.jwt_payload(worker)
    sid=uid(claims.get("session_id"))
    check(claims.get("sub")==c1.WORKER and sid!=first_claims.get("session_id")
          and sql(f"SELECT count(*) FROM auth.sessions WHERE id='{sid}'::uuid AND user_id='{c1.WORKER}'::uuid")=="1",
          "Independent worker session required")
    report="report_connected_person_company_work_self_api_v1"
    payload=dict(p_work_item_id=bed3,p_result_kind="completed",
                 p_payload={"physicalActual":"Stakes installed on fictional Bed 3"})
    barrier=threading.Barrier(2)
    keys=[str(uuid.uuid4()),str(uuid.uuid4())]
    def compete(token,key_id):
        barrier.wait(timeout=15)
        return base.rpc(api,key,token,report,{**payload,"p_idempotency_key":key_id})
    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
        futures=[pool.submit(compete,t,k) for t,k in zip((worker,second),keys)]
        outcomes=[f.result(timeout=40) for f in futures]
    winners=[(i,r) for i,(status,r) in enumerate(outcomes)
             if status==200 and isinstance(r,dict) and r.get("ok") is True and r.get("workState")=="completed"]
    check(bool(winners),"No successful signed physical worker completion")
    for status,r in outcomes:
        check((status==200 and any(r is x for _,x in winners))
              or (status in (400,403,409) and isinstance(r,dict) and r.get("code") in ("23514","23505","42501")),
              f"Unexpected competing completion response: {status}: {str(r)[:160]}")
    def one_done(work):
        for table,where in (("work_execution_results","result_kind='completed'"),
                            ("work_result_acceptances","decision='accepted'"),
                            ("work_lifecycle_events_v1","event_kind='work_transition_applied' AND to_state='completed'")):
            check(sql(f"SELECT count(*) FROM atlas.{table} WHERE work_item_id='{work}'::uuid AND {where}")=="1",
                  "One original completion required: "+table)
    one_done(bed3)
    i,r=winners[0]; result=uid(r.get("resultId"))
    replay=ok(second,report,{**payload,"p_idempotency_key":keys[i]})
    check(replay.get("resultId")==result and replay.get("workState")=="completed","Exact winning action replay required")
    one_done(bed3)
    check(sql(f"SELECT work_state FROM atlas.work_items WHERE id='{bed4}'::uuid")=="open","Bed 3 completion also completed Bed 4")
    status,page=base.rpc(api,key,owner,"company_work_accountability_native_ledger_self_api_v1",
        dict(p_organization_id=ORG,p_ledger_id=LEDGER,p_scope="native_ledger",p_limit=200,p_after_work_item_id=None))
    check(status==200 and isinstance(page,dict) and page.get("contractVersion")=="company_work_accountability_native_ledger_v1"
          and page.get("organizationId")==ORG and page.get("selectedNativeLedgerId")==LEDGER
          and page.get("scopeMode")=="native_ledger","Exact owner Ledger reader required")
    row=next((x for x in page.get("items",[]) if x.get("workItemId")==bed3),{})
    check(row.get("workState")=="completed" and row.get("latestAcceptedResult",{}).get("resultId")==result,
          "Ledger readback must preserve signed worker Result")
    print("PASS signed physical worker race, one Result/acceptance/Done, replay and Ledger readback")
    # Separate ordinary Bed Work may be recorded by governor as state, not
    # claimed physical Actual. No special continuing-care contract is tested.
    alloc4=assign(bed4,None)
    check(sql(f"SELECT count(*) FROM atlas.work_execution_plans WHERE work_item_id='{bed4}'::uuid")=="0",
          "Undated responsibility must not invent plan")
    record=ok(owner,"record_native_original_work_done_owner_self_api_v1",
        dict(p_organization_id=ORG,p_ledger_id=LEDGER,p_work_item_id=bed4,
             p_expected_allocation_id=alloc4,p_source_action_id=str(uuid.uuid4()),p_note=None,p_occurrence_id=None))
    check(record.get("personalPerformanceNotClaimed") is True and record.get("workerAttested") is False
          and record.get("responsiblePersonId")==person,"No inferred performer on ordinary Bed state")
    one_done(bed4)
    check(sql(f"SELECT count(*) FROM atlas.work_execution_results WHERE work_item_id='{bed4}'::uuid AND payload->'performedByPersonId'='null'::jsonb AND metadata->>'reportMode'='owner_recorded_completion'")=="1",
          "Ordinary physical subject must preserve no-personal-performance state")
    print("PASS ordinary Bed 4 governor state-only Done, no claimed physical performer or schedule")
    Path(args.output).write_text("PASS signed native physical child assignment, identity/condition disclosure and withdrawal, worker concurrent Done and replay, exact Ledger readback, independent ordinary Bed governor state-only Done. Specialized care, legacy reviewed link parity and full regression remain separate.\n")

if __name__=="__main__": main()
