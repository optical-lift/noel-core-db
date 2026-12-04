#!/usr/bin/env python3
"""Held local-only native decomposition diagnostic, not production acceptance."""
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
    # Withdrawal of the source custody must prevent new choices, new split,
    # and replay disclosure, without deleting prior child history.
    ended=ok(owner,"end_farm_crop_ledger_custody_self_api_v1",
        dict(p_farm_id=FARM,p_ledger_id=LEDGER))
    check(ended.get("ended") is True,"Exact signed farm custody must end")
    deny(owner,SPLIT,action,"42501")
    check(counts()==after,"Ended custody altered decomposition history")
    second=ok(owner,"create_contextual_ledger_work_self_api_v1",
        dict(p_organization_id=ORG,p_ledger_id=LEDGER,p_occurrence_id=None,
             p_sentence="Synthetic native Work after custody withdrawal",
             p_recipient_person_id=None,p_execution_date=None,p_unassigned=True,
             p_source_action_id=str(uuid.uuid4())))
    second_id=uid(second.get("workItemId"))
    before_ended=counts()
    check(ok(owner,CHOICES,{**choices,"p_work_item_id":second_id}).get("choices")==[],
          "Ended custody still exposes physical choices")
    deny(owner,SPLIT,{**action,"p_parent_work_item_id":second_id,
                     "p_action_id":str(uuid.uuid4())},"42501")
    check(counts()==before_ended,"Denied post-withdrawal split mutated source")
    print("PASS ended custody blocks replay, new choices and new split; history conserved")
    Path(args.output).write_text("PASS native original parent, exact farm custody choices and signed decomposition, wrong Ledger and actors denied, missing custody denied, duplicate rejection, parent history, unassigned children, no access/Result/Task/plan creation, replay, ended custody denial. Separate legacy Bed and Event regressions required.\n")

if __name__=="__main__": main()
