#!/usr/bin/env python3
"""Focused disposable-only extension of the existing genuine signed C1 proof.

Run with the existing protected carrier after its trusted fictional identity setup
and exact candidate/postconditions. No production credentials, mock claims,
extra roles, invented physical evidence, or new infrastructure.
"""
import argparse
import concurrent.futures
import importlib.util
import re
import uuid
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location("signed_base", ROOT / "scripts" / "validate-atlas-work-prerequisite-signed-http.py")
base = importlib.util.module_from_spec(spec)
spec.loader.exec_module(base)
c1 = base.c1
ORG, LEDGER = base.ORG, base.LEDGER
OWNER_PERSON = base.ROOT_PERSON
WORKER_PERSON = "e5200000-0000-4000-8000-000000000102"
OWNER_RPC = "record_native_original_work_done_owner_self_api_v1"
WORKER_RPC = "report_connected_person_company_work_self_api_v1"
WITNESS_RPC = "witness_connected_person_company_work_result_owner_self_api_v1"
check = base.check

def ident(value):
    check(isinstance(value,str) and str(uuid.UUID(value)) == value, "Exact source UUID required")
    return value

def main():
    p = argparse.ArgumentParser()
    p.add_argument("--db-url", required=True)
    p.add_argument("--output", required=True)
    args = p.parse_args()
    check(bool(re.fullmatch(r"postgres(ql)?://[^@]+@127[.]0[.]0[.]1:[0-9]+/postgres", args.db_url)), "Refuse nonlocal DB")
    def sql(query): return base.sql(args.db_url, query)
    check(sql("SELECT count(*) FROM auth.users WHERE id IN ('" + "','".join((c1.OWNER,c1.WORKER,c1.OUTSIDER,c1.NO_SEAT)) + "') AND email LIKE 'atlas-c1-%@example.invalid'") == "4",
          "Trusted fictional Auth identities must already be initialized by existing carrier")
    check(sql("SELECT count(*) FROM ledger.seats WHERE ledger_id='" + LEDGER + "'::uuid AND person_entity_id IN ('" + OWNER_PERSON + "','" + WORKER_PERSON + "') AND seat_state='active' AND ended_at IS NULL") == "2",
          "Existing fictional native owner and worker seats required")
    api,key = c1.local_status()
    def login(name,uid):
        token,claims = c1.sign_in(api,key,name)
        sid = ident(claims.get("session_id"))
        check(claims.get("sub") == uid and sql(f"SELECT count(*) FROM auth.sessions WHERE id='{sid}'::uuid AND user_id='{uid}'::uuid") == "1",
              "Genuine GoTrue session for exact independent fictional actor required")
        return token,sid
    owner,owner_sid = login("owner",c1.OWNER)
    worker,worker_sid = login("worker",c1.WORKER)
    outsider,_ = login("outsider",c1.OUTSIDER)
    no_seat,_ = login("no-seat",c1.NO_SEAT)
    check(owner_sid != worker_sid, "Independent signed actors required")
    def call(token,name,body): return base.rpc(api,key,token,name,body)
    def ok(token,name,body): return base.allow(api,key,token,name,body)
    def deny(token,name,body,label,codes=("42501",)):
        status,result = call(token,name,body)
        check(status in (400,401,403,409) and isinstance(result,dict) and result.get("code") in codes,
              f"{label}: expected source denial {codes}, got HTTP {status}, code {result.get('code') if isinstance(result,dict) else None}")
    def count(table,work,extra=""):
        return sql(f"SELECT count(*) FROM atlas.{table} WHERE work_item_id='{ident(work)}'::uuid {extra}")
    def create(label):
        result = ok(owner,"create_contextual_ledger_work_self_api_v1",
            dict(p_organization_id=ORG,p_ledger_id=LEDGER,p_occurrence_id=None,
                 p_sentence="Fictional document preparation — "+label,
                 p_recipient_person_id=WORKER_PERSON,p_execution_date=None,
                 p_unassigned=False,p_source_action_id=str(uuid.uuid4())))
        work,alloc = ident(result.get("workItemId")),ident(result.get("allocationId"))
        check(result.get("responsiblePersonId")==WORKER_PERSON and result.get("oneCanonicalWorkIdentity") is True
              and result.get("newPersonalTaskCreated") is False and result.get("planId") is None,
              "Exact ordinary original assignment required")
        check(sql(f"SELECT result_contract_key FROM atlas.work_items WHERE id='{work}'::uuid") == "ordinary_company_work_worker_attestation_v1",
              "Canonical ordinary Result contract required")
        check(count("work_execution_results",work)=="0" and count("work_execution_plans",work)=="0",
              "Authoring fabricated result or plan")
        return work,alloc
    def owner_args(work,alloc):
        return dict(p_organization_id=ORG,p_ledger_id=LEDGER,p_work_item_id=work,
                    p_expected_allocation_id=alloc,p_source_action_id=str(uuid.uuid4()),
                    p_note=None,p_occurrence_id=None)
    def worker_args(work,day):
        return dict(p_work_item_id=work,p_result_kind="completed",p_idempotency_key=str(uuid.uuid4()),
                    p_payload={"performedOnCivilDate":day,"performedOnTimezone":"UTC"})
    def total():
        return tuple(sql("SELECT count(*) FROM atlas."+t) for t in ("work_items","tasks","work_execution_plans","work_allocations"))
    def exactly_one(work):
        check(count("work_execution_results",work,"AND result_kind='completed'")=="1"
              and count("work_result_acceptances",work,"AND decision='accepted'")=="1"
              and count("work_lifecycle_events_v1",work,"AND event_kind='work_transition_applied' AND to_state='completed'")=="1",
              "One original Result, accepted evidence and authoritative Done required")
    work,alloc=create("owner declaration")
    action=owner_args(work,alloc)
    before=total()
    for token in (worker,outsider,no_seat):
        deny(token,OWNER_RPC,action,"Non-governor cannot declare institutional completion")
    deny(owner,OWNER_RPC,{**action,"p_ledger_id":c1.LEDGER_B},"Wrong Ledger")
    deny(owner,OWNER_RPC,{**action,"p_expected_allocation_id":str(uuid.uuid4())},"Stale allocation")
    deny(owner,WITNESS_RPC,dict(p_organization_id=ORG,p_ledger_id=LEDGER,p_work_item_id=work,
         p_result_kind="completed",p_idempotency_key=str(uuid.uuid4()),p_evidence=""),"Existing witness still requires actual evidence")
    check(count("work_execution_results",work)=="0" and total()==before,"Denied action mutated sources")
    receipt=ok(owner,OWNER_RPC,action)
    lifecycle=receipt.get("lifecycleReceipt",{})
    check(receipt.get("contractVersion")=="native_work_owner_recorded_completion_v1"
          and receipt.get("workItemId")==work and receipt.get("responsibleAllocationId")==alloc
          and receipt.get("recordedByPersonId")==OWNER_PERSON and receipt.get("responsiblePersonId")==WORKER_PERSON
          and receipt.get("workerAttested") is False and receipt.get("witnessEvidenceClaimed") is False
          and receipt.get("personalPerformanceNotClaimed") is True
          and lifecycle.get("personalPerformanceNotClaimed") is True
          and lifecycle.get("originalResultId")==receipt.get("resultId")
          and lifecycle.get("acceptedEvidenceId")==receipt.get("acceptanceId"),
          "Owner declaration must preserve recorder/responsibility without claiming performer")
    result_id=ident(receipt.get("resultId"))
    check(sql(f"""SELECT count(*) FROM atlas.work_execution_results r
        JOIN atlas.work_result_acceptances a ON a.execution_result_id=r.id
        WHERE r.id='{result_id}'::uuid AND r.reported_by_user_id='{c1.OWNER}'::uuid
          AND r.responsible_allocation_id='{alloc}'::uuid
          AND r.metadata->>'reportMode'='owner_recorded_completion'
          AND NOT (r.payload ? 'claimedPerformerPersonId')
          AND r.payload->'performedByPersonId'='null'::jsonb
          AND NOT (r.metadata ? 'performedOnBasis')
          AND a.acceptance_kind='owner_recorded_completion' AND a.decision='accepted'""")=="1",
          "Source falsely claimed worker performance or lost owner recorder")
    replay=ok(owner,OWNER_RPC,action)
    check(replay.get("idempotent") is True and replay.get("resultId")==result_id
          and replay.get("lifecycleReceipt",{}).get("eventId")==lifecycle.get("eventId"),"Same action must replay exact Done")
    deny(owner,OWNER_RPC,{**action,"p_note":"Different declaration"},"Same key with different note",("23505",))
    exactly_one(work)
    check(total()==before,"Completion created another original, allocation, Task or plan")
    status,page=call(owner,"company_work_accountability_native_ledger_self_api_v1",
            dict(p_organization_id=ORG,p_ledger_id=LEDGER,p_scope="native_ledger",p_limit=200,p_after_work_item_id=None))
    check(status==200 and isinstance(page,dict)
          and page.get("contractVersion")=="company_work_accountability_native_ledger_v1"
          and page.get("organizationId")==ORG
          and page.get("selectedNativeLedgerId")==LEDGER
          and page.get("scopeMode")=="native_ledger"
          and isinstance(page.get("items"),list),
          "Exact governing Ledger reader contract required")
    row=next((w for w in page.get("items",[]) if w.get("workItemId")==work),{})
    check(row.get("workState")=="completed" and row.get("latestAcceptedResult",{}).get("resultId")==result_id
          and row.get("latestAcceptedResult",{}).get("acceptanceKind")=="owner_recorded_completion",
          "Governor readback must preserve declaration mode")
    mine=ok(worker,"connected_person_my_work_self_api_v1",dict(p_limit=100,p_after_allocation_id=None))
    check(not any(w.get("workItemId")==work for w in mine.get("items",[])),"Owner-completed Work remains active")
    day=datetime.now(timezone.utc).date().isoformat()
    journal=ok(worker,"connected_person_company_work_day_self_api_v2",dict(p_date=day,p_timezone="UTC"))
    check(not any(w.get("workItemId")==work and w.get("journalBasis") in ("performed_on_day","recorded_on_day") for w in journal.get("items",[])),
          "Governor declaration became own worker journal attestation")
    print("PASS ordinary governor no-note Done, denials, same-key replay, collision, exact Ledger readback and no false worker journal")

    own,own_alloc=create("own Done")
    own_action=worker_args(own,day)
    before=total()
    own_receipt=ok(worker,WORKER_RPC,own_action)
    check(own_receipt.get("workItemId")==own and own_receipt.get("workState")=="completed"
          and own_receipt.get("reportMode")=="own_work", "Own Done receipt mismatch")
    exactly_one(own)
    journal=ok(worker,"connected_person_company_work_day_self_api_v2",dict(p_date=day,p_timezone="UTC"))
    check(any(w.get("workItemId")==own and w.get("allocationId")==own_alloc
          and w.get("journalBasis")=="performed_on_day" and w.get("performedOn")==day for w in journal.get("items",[])),
          "Released own-performed-day journal behavior lost")
    check(total()==before,"Own Done created another original or plan")
    print("PASS own Done and released actual-day journal")

    raced,raced_alloc=create("concurrent owner and worker Done")
    oa=owner_args(raced,raced_alloc); wa=worker_args(raced,day)
    before=total()
    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
        responses=[pool.submit(call,owner,OWNER_RPC,oa),pool.submit(call,worker,WORKER_RPC,wa)]
        results=[f.result() for f in responses]
    check(sum(status==200 and isinstance(value,dict) and value.get("ok") is True for status,value in results)==1,
          "Concurrent completion must return one winning original action")
    exactly_one(raced)
    check(total()==before,"Concurrent Done created new Work, allocation, Task or plan")
    print("PASS independently signed owner and responsible Person race: one Result, acceptance and Done")

    revoked,revoked_alloc=create("revoked session")
    before=total()
    sql(f"DELETE FROM auth.sessions WHERE id='{owner_sid}'::uuid AND user_id='{c1.OWNER}'::uuid")
    deny(owner,OWNER_RPC,owner_args(revoked,revoked_alloc),"Revoked governor session")
    check(count("work_execution_results",revoked)=="0" and total()==before,"Revoked action changed sources")
    print("PASS revoked session denial")
    Path(args.output).write_text("PASS fictional ordinary owner no-note Done, worker Done and journal, stale/wrong/unauthorized/collision/replay, signed concurrent owner-worker, revoked session, one Result/acceptance/transition, no new Work/Task/plan. Event regression uses existing independent signed carrier; additional physical and Event-linked owner scope checks remain separate.\n",encoding="utf-8")

if __name__=="__main__": main()
