#!/usr/bin/env python3
"""Fictional independent signed corrective-Need acceptance; disposable localhost only."""
import argparse, datetime as dt, importlib.util, json, re, uuid
from pathlib import Path
ROOT=Path(__file__).resolve().parents[2]
spec=importlib.util.spec_from_file_location("base",ROOT/"scripts/validate-atlas-work-prerequisite-signed-http.py")
base=importlib.util.module_from_spec(spec)
spec.loader.exec_module(base)
c1=base.c1
ORG,LEDGER=base.ORG,base.LEDGER
FARM="e5200000-0000-4000-8000-000000000b01"
SUBJECT="e5200000-0000-4000-8000-000000000d01"
RULE="e5200000-0000-4000-8000-000000000d03"
NEED="e5200000-0000-4000-8000-000000000d05"
OWNER="e5200000-0000-4000-8000-000000000101"
WORKER="e5200000-0000-4000-8000-000000000102"
def action(): return str(uuid.uuid4())
def check(v,m): 
    if not v: raise AssertionError(m)
def main():
    parser=argparse.ArgumentParser()
    parser.add_argument("--db-url",required=True)
    parser.add_argument("--output",required=True)
    parser.add_argument("--stale-after-accept",action="store_true")
    a=parser.parse_args()
    check(bool(re.fullmatch(r"postgres(?:ql)?://postgres:[^@/]+@127[.]0[.]0[.]1:[0-9]{4,5}/postgres",a.db_url)),"Refuse nonlocal database")
    def sql(q): return base.sql(a.db_url,q)
    check(sql(f"SELECT count(*) FROM atlas.growing_objects WHERE id='{SUBJECT}' AND stable_key='clone-test-observed-weed-bed'")=="1","Exact fictional Subject required")
    check(sql(f"SELECT count(*) FROM atlas.rhythm_state WHERE id='{NEED}' AND rhythm_key='weed_stewardship' AND rhythm_rule_id='{RULE}'")=="1","Exact fictional Need required")
    check(sql(f"SELECT count(*) FROM atlas.care_observation_events WHERE subject_id='{SUBJECT}'")=="0","Fixture has no actual observation")
    check(sql("SELECT count(*) FROM atlas.governed_prework_candidate_offers_v1")=="0","Fresh offers required")
    api,key=c1.local_status()
    tokens={}
    for name,uid in base.setup_auth(a.db_url):
        token,claims=c1.sign_in(api,key,name)
        sid=str(uuid.UUID(claims["session_id"]))
        check(claims.get("sub")==uid and sql(f"SELECT count(*) FROM auth.sessions WHERE id='{sid}' AND user_id='{uid}'")=="1","Independent signed fixture session required")
        tokens[name]=(token,sid)
    owner,worker,outsider=(tokens[k][0] for k in ("owner","worker","outsider"))
    def ok(actor,name,p): return base.allow(api,key,actor,name,p)
    def deny(actor,name,p,codes=("42501",)):
        status,o=base.rpc(api,key,actor,name,p)
        check(status in (400,401,403,409) and isinstance(o,dict) and o.get("code") in codes,
              f"{name}: denial expected, got {status} / {o.get('code') if isinstance(o,dict) else '?'}")
    tables=("work_items","work_allocations","work_execution_plans","work_execution_results","work_result_acceptances","tasks","planned_work_occurrences","task_release_queue_items")
    def counts(): return tuple(int(sql("SELECT count(*) FROM atlas."+t)) for t in tables)
    before=counts()
    scope=ok(owner,"propose_native_ledger_standing_scope_owner_self_api_v1",
      dict(p_organization_id=ORG,p_ledger_id=LEDGER,p_worker_person_id=WORKER,
           p_organization_unit_id=None,p_coverage_mode="ledger_all_work",p_operation_class=None,
           p_terms="Fictional exact disclosed corrective stewardship; no current original yet.",p_valid_until=None))["scopeId"]
    ok(worker,"respond_native_ledger_standing_scope_self_api_v1",dict(p_scope_id=scope,p_decision="accept"))
    for person in (OWNER,WORKER):
        for klass in ("identity","condition"):
            ok(owner,"governor_set_subject_disclosure_self_api_v1",
                dict(p_organization_id=ORG,p_ledger_id=LEDGER,p_target_person_id=person,
                    p_subject_domain="spatial",p_subject_kind="growing_object",p_subject_id=SUBJECT,
                    p_disclosure_class=klass,p_decision_kind="grant",p_source_action_id=action(),
                    p_reason="Explicit fictional corrective Subject field disclosure."))
    policy=dict(eligibilityMode="condition_triggered",desiredOutcome="Restore the fictional bed without harming its occupants.",
                triggerMode="condition_and_window",strategyDisposition="allow_action",maxObservationAgeSeconds=3600,seasonKeys=[])
    for kind,ref in (("property","property"),("subject",SUBJECT)):
        ok(owner,"adopt_governed_farm_rulebook_scope_self_api_v1",
          dict(p_organization_id=ORG,p_ledger_id=LEDGER,p_farm_id=FARM,p_source_rule_id=RULE,
           p_scope_kind=kind,p_scope_ref=ref,p_policy=policy,p_decision="active",
           p_expected_previous_version_id=None,p_action_id=action()))
    gov=ok(owner,"owner_decide_continuing_source_governance_self_api_v1",
      dict(p_organization_id=ORG,p_ledger_id=LEDGER,p_rhythm_state_id=NEED,p_scope_id=scope,
           p_authorization_method="standing_source_observed",p_governor_visibility="full_eligibility",
           p_worker_visibility="eligible_disclosed",p_eligibility_window="due",
           p_observation_max_age_seconds=3600,p_reason="Fictional current independently signed physical source only.",p_action_id=action()))
    day=dt.datetime.now(dt.timezone.utc).date()
    def offer_args():
        return dict(p_organization_id=ORG,p_ledger_id=LEDGER,p_farm_id=FARM,
          p_source_rule_id=RULE,p_accepted_standing_scope_id=scope,p_first_service_day=day.isoformat(),
          p_campaign_end_date=day.isoformat(),p_approved_iso_weekdays=[day.isoweekday()],
          p_timezone_name="UTC",p_reason="Fictional observed current Need and independent recipient choice.",p_action_id=action())
    offer_rpc="offer_next_governed_prework_candidate_self_api_v1"
    observe_rpc="record_standing_care_observation_self_api_v1"
    def observe_args(condition):
        return dict(p_organization_id=ORG,p_ledger_id=LEDGER,p_rhythm_state_id=NEED,
                    p_condition=condition,p_note="Fictional actor observation of the exact test Bed, not a live observation.",p_action_id=action())
    def observe(condition):
        o=ok(worker,observe_rpc,observe_args(condition))
        check(o.get("noWorkCreated") is True,"Observation must not issue Work")
        return str(uuid.UUID(o["sourceObservationId"]))
    def no_offer():
        o=ok(owner,offer_rpc,offer_args())
        check(o.get("state")=="no_source_eligible_candidate" and o.get("offerCreated") is False,
              "No signed qualifying physical Need must yield no offer")
    deny(outsider,observe_rpc,observe_args("heavy"))
    no_offer() # heavy historical card plus due clock insufficient
    observe("clear")
    no_offer()
    observe("row_readable")
    no_offer()
    check(counts()==before,"Observation, card or eligibility created Work/Task/plan")
    o1=observe("heavy")
    p1=offer_args()
    deny(worker,offer_rpc,p1)
    o=ok(owner,offer_rpc,p1)
    offer=str(uuid.UUID(o["offerId"]))
    check(o.get("candidateId")==NEED and counts()==before,"Wrong original or premature Work")
    check(sql(f"SELECT source_basis->'physicalEvidence'->>'observationId' FROM atlas.governed_prework_candidate_offers_v1 WHERE id='{offer}'")==o1,"Exact signed observation not frozen")
    reply="respond_governed_prework_candidate_self_api_v1"
    final="finalize_accepted_governed_prework_self_api_v1"
    def response(offer,decision):return dict(p_offer_id=offer,p_decision=decision,p_action_id=action())
    deny(owner,reply,response(offer,"accepted"))
    deny(owner,final,dict(p_offer_id=offer))
    observe("clear")
    deny(worker,reply,response(offer,"accepted"))
    ok(worker,reply,response(offer,"declined"))
    # A new signed observation and a new offer are required, not a silent refresh.
    observed=observe("medium_pressure")
    current=ok(owner,offer_rpc,offer_args())
    oid=str(uuid.UUID(current["offerId"]))
    check(sql(f"SELECT source_basis->'physicalEvidence'->>'observationId' FROM atlas.governed_prework_candidate_offers_v1 WHERE id='{oid}'")==observed,"Fresh offer did not freeze new basis")
    inbox=ok(worker,"read_governed_prework_candidate_inbox_self_api_v1",{})
    check(any(x.get("offerId")==oid for x in inbox.get("items",[])),"Worker inbox missing disclosed candidate")
    accept=response(oid,"accepted")
    deny(outsider,reply,accept)
    ok(worker,reply,accept)
    check(counts()==before,"Acceptance is not original issuance")
    deny(worker,final,dict(p_offer_id=oid))
    if a.stale_after_accept:
        observe("clear")
        deny(owner,final,dict(p_offer_id=oid))
        check(counts()==before,"Stale accepted observation issued Work")
        Path(a.output).write_text("PASS frozen accepted corrective Need invalidated by later signed clear; no Work, Task, Result or plan. Separate fresh fixture required for positive case.\n")
        return
    done=ok(owner,final,dict(p_offer_id=oid))
    wid=str(uuid.UUID(done["workItemId"]))
    check(done.get("originalWorkCreatedNow") is True and done.get("workerAcceptedFirst") is True,"Expected exact original")
    check(sql(f"SELECT count(*) FROM atlas.work_items w JOIN atlas.work_allocations al ON al.work_item_id=w.id JOIN atlas.work_execution_plans p ON p.responsible_allocation_id=al.id WHERE w.id='{wid}' AND w.source_object_id='{NEED}' AND w.result_contract_key='continuing_care_actual_v1' AND w.metadata->'acceptedPhysicalNeedBasis'->>'observationId'='{observed}' AND al.assignee_canonical_person_id='{WORKER}' AND al.state='active' AND p.plan_state='active'")=="1","Accepted physical basis, original, allocation, plan not aligned")
    check(tuple(x-y for x,y in zip(counts(),before))==(1,1,1,0,0,0,0,0),"Issuance created extra original, Result, legacy Task, occurrence or queue")
    replay=ok(owner,final,dict(p_offer_id=oid))
    check(replay.get("replayed") is True and replay.get("workItemId")==wid,"Replay must preserve one original")
    sql(f"DELETE FROM auth.sessions WHERE id='{tokens['owner'][1]}'")
    deny(owner,final,dict(p_offer_id=oid))
    Path(a.output).write_text("PASS signed observed corrective Need, old heavy card/clear/readable/clock insufficient, changed observation denies acceptance, independent uptake before one original, exact immutable physical basis, one allocation/plan, no Result or legacy Task/occurrence/queue, replay and revoked root denial. No Actual or automatic next Work tested.\n")
if __name__=="__main__": main()
