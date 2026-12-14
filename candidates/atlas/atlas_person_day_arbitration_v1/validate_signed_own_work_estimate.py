#!/usr/bin/env python3
"""Disposable signed HTTP witness for held estimate authoring. Never production."""
import argparse
from concurrent.futures import ThreadPoolExecutor
import os
import re
import uuid
from datetime import datetime,timedelta
from zoneinfo import ZoneInfo
from pathlib import Path
import validate_signed_nominal_planning_connection as prior

def main():
    parser=argparse.ArgumentParser()
    parser.add_argument("--db-url",required=True)
    parser.add_argument("--output",required=True)
    args=parser.parse_args()
    check=prior.check
    sql=lambda query:prior.sql(args.db_url,query)
    check(bool(re.fullmatch(r"postgres(ql)?://[^@]+@127[.]0[.]0[.]1:[0-9]+/postgres",args.db_url)),"Refuse nonlocal database URL")
    check(not any(os.environ.get(k) for k in ("NOEL_CORE_DATABASE_URL","DATABASE_URL","SUPABASE_DB_URL","SUPABASE_ACCESS_TOKEN","SUPABASE_SERVICE_ROLE_KEY","SUPABASE_SECRET_KEY")),"Refuse privileged environment")
    signature="record_own_ledger_work_estimate_self_api_v1(uuid,uuid,uuid,uuid,integer,uuid)"
    for schema,allowed in (("public","true"),("atlas","false")):
        check(sql(f"""select (p.proowner::regrole::text='postgres' and p.prosecdef
          and p.proconfig=ARRAY['search_path=""']::text[]
          and has_function_privilege('authenticated',p.oid,'EXECUTE')={allowed}
          and not has_function_privilege('anon',p.oid,'EXECUTE')
          and not has_function_privilege('service_role',p.oid,'EXECUTE'))::text
          from pg_proc p where p.oid=to_regprocedure('{schema}.{signature}')""")=="true","Exact signed membrane")
    prior.setup_exact_responsibility_fixture(args.db_url)
    api,key=prior.c1.local_status()
    check(bool(re.match(r"^http://127[.]0[.]0[.]1:[0-9]+(?:/|$)",api)),"Loopback PostgREST only")
    tokens={}
    for name,uid in prior.base.setup_auth(args.db_url):
        token,claims=prior.c1.sign_in(api,key,name)
        check(claims.get("sub")==uid and bool(claims.get("session_id")),"Genuine signed session")
        sid=str(uuid.UUID(claims["session_id"]))
        check(sql(f"select count(*) from auth.sessions where id='{sid}' and user_id='{uid}'")=="1","Persisted signed session")
        tokens[name]=token
    owner,worker=tokens["owner"],tokens["worker"]
    def rpc(name,payload,token=owner): return prior.rpc(api,key,name,payload,token)
    def assign(work):
        status,receipt=rpc(prior.ASSIGN,dict(p_organization_id=prior.ORG,p_ledger_id=prior.LEDGER,
          p_work_item_id=work,p_target_person_id=prior.OWNER,p_service_date=None,p_action_id=str(uuid.uuid4()),
          p_reason="Fictional duration authoring acceptance."))
        check(status==200 and receipt.get("ok") is True,"Existing signed self assignment: "+prior.rpc_status(status,receipt))
        return str(uuid.UUID(receipt["allocationId"]))
    work,other=prior.WORK,prior.OTHER_WORK
    allocation,other_allocation=assign(work),assign(other)
    estimate="record_own_ledger_work_estimate_self_api_v1"
    read_estimate="read_own_ledger_work_estimate_self_api_v1"
    read_payload=dict(p_work_item_id=work,p_ledger_id=prior.LEDGER,p_allocation_id=allocation)
    status,empty=rpc(read_estimate,read_payload)
    check(status==200 and empty.get("authoringState")=="editable" and empty.get("contractId") is None
      and empty.get("expectedMinutes") is None and empty.get("readOnly") is True,"Exact empty estimate revision receipt")
    status,denied=rpc(read_estimate,read_payload,worker)
    check(status>=400,"Independent signed Person denied estimate revision read")
    day=(datetime.now(ZoneInfo("America/Chicago")).date()+timedelta(days=1)).isoformat()
    def fit(target): return rpc(prior.FIT,dict(p_service_date=day,p_work_item_id=target,p_duration_minutes=None))
    def snapshot():
        return sql(f"""select jsonb_build_array(
         (select count(*) from atlas.work_execution_plans where work_item_id in ('{work}','{other}')),
         (select count(*) from atlas.work_execution_plan_events where work_item_id in ('{work}','{other}')))::text""")
    before=snapshot()
    status,initial=fit(work)
    check(status==200 and initial["planningEvidence"]["recordedEstimateMinutes"] is None,"Unknown before authoring")
    payload=dict(p_work_item_id=work,p_ledger_id=prior.LEDGER,p_allocation_id=allocation,
      p_expected_contract_id=None,p_minutes=60,p_action_id=str(uuid.uuid4()))
    for change,token in [({},worker),({"p_allocation_id":other_allocation},owner),({"p_minutes":0},owner),({"p_minutes":1441},owner),({"p_ledger_id":str(uuid.uuid4())},owner)]:
        status,packet=rpc(estimate,{**payload,**change},token)
        check(status>=400,"Invalid or unauthorized estimate must be denied")
    check(sql(f"select count(*) from atlas.work_time_contracts where work_item_id='{work}'")=="0","Negative calls leave source untouched")
    status,receipt=rpc(estimate,payload)
    check(status==200 and receipt.get("ok") is True and receipt.get("workItemId")==work and receipt.get("allocationId")==allocation
      and receipt.get("expectedMinutes")==60 and receipt.get("noPlanMutation") is True,"Signed estimate receipt: "+prior.rpc_status(status,receipt))
    contract=str(uuid.UUID(receipt["contractId"]))
    status,current=rpc(read_estimate,read_payload)
    check(status==200 and current.get("authoringState")=="editable" and current.get("contractId")==contract
      and current.get("expectedMinutes")==60,"Signed revision read recovers exact current estimate")
    status,replay=rpc(estimate,payload)
    check(status==200 and replay.get("idempotent") is True and replay.get("contractId")==contract,"Same-action retry")
    status,denied=rpc(estimate,{**payload,"p_minutes":61})
    check(status>=400,"Conflicting retry denied")
    status,f=fit(work)
    check(status==200 and f["planningEvidence"]["recordedEstimateMinutes"]==60,"Existing fit recovers stored estimate")
    status,denied=rpc(estimate,{**payload,"p_minutes":90,"p_action_id":str(uuid.uuid4())})
    check(status>=400,"Stale prior contract denied")
    status,revised=rpc(estimate,{**payload,"p_expected_contract_id":contract,"p_minutes":90,"p_action_id":str(uuid.uuid4())})
    check(status==200 and revised.get("expectedMinutes")==90 and revised.get("contractId")!=contract,"Explicit estimate revision")
    check(sql(f"""select count(*) from atlas.work_time_contracts where work_item_id='{work}' and
      ((id='{contract}' and contract_state='superseded' and expected_duration_minutes=60)
      or (contract_state='active' and expected_duration_minutes=90))""")=="2","One active revision and preserved original")
    status,f=fit(work)
    check(status==200 and f["planningEvidence"]["recordedEstimateMinutes"]==90,"New signed fit estimate")
    # Competing edits use the same exact prior revision. Only one may win.
    current_id=str(uuid.UUID(revised["contractId"]))
    edits=[{**payload,"p_expected_contract_id":current_id,"p_minutes":minutes,
      "p_action_id":str(uuid.uuid4())} for minutes in (120,150)]
    with ThreadPoolExecutor(max_workers=2) as pool:
        attempts=list(pool.map(lambda edit:rpc(estimate,edit),edits))
    winners=[packet for status,packet in attempts if status==200 and packet.get("ok") is True]
    check(len(winners)==1 and sum(status>=400 for status,_ in attempts)==1,"Concurrent stale edit cannot overwrite winner")
    winner=winners[0]
    status,current=rpc(read_estimate,read_payload)
    check(status==200 and current.get("contractId")==winner.get("contractId") and
      current.get("expectedMinutes")==winner.get("expectedMinutes"),"Exact current winner readback")
    check(sql(f"select count(*) from atlas.work_time_contracts where work_item_id='{work}' and contract_state='active'")=="1",
      "Concurrent revisions preserve one active contract")
    # Fictional source-owned date constraint. No mutation of an actual user record.
    sql(f"""insert into atlas.work_time_contracts(organization_id,work_item_id,due_on_date,source_kind)
      values('{prior.ORG}','{other}','{day}','owner_authored_date_only_deadline')""")
    other_id=sql(f"select id from atlas.work_time_contracts where work_item_id='{other}' and contract_state='active'")
    status,external=rpc(read_estimate,{**read_payload,"p_work_item_id":other,"p_allocation_id":other_allocation})
    check(status==200 and external.get("authoringState")=="source_owned" and external.get("contractId")==other_id,"Source-owned revision is not editable")
    status,packet=rpc(estimate,{**payload,"p_work_item_id":other,"p_allocation_id":other_allocation,
        "p_expected_contract_id":other_id,"p_action_id":str(uuid.uuid4())})
    check(status>=400,"External source-owned contract not amended")
    check(sql(f"""select count(*) from atlas.work_time_contracts where id='{other_id}' and
       contract_state='active' and due_on_date='{day}' and expected_duration_minutes is null""")=="1","Source deadline preserved")
    check(snapshot()==before,"No estimate write creates or alters date-only plans")
    status,placed=rpc("owner_set_connected_person_work_day_self_api_v1",dict(
      p_work_item_id=work,p_ledger_id=prior.LEDGER,p_service_date=day,
      p_reason="Fictional explicit date acceptance after estimate authoring."))
    check(status==200 and placed.get("ok") is True,"Separate signed date-only placement")
    status,packet=fit(other)
    ev=packet.get("planningEvidence",{})
    check(status==200 and ev.get("nominalPlanLoad",{}).get("activeNominalPlanCount")==1
      and ev.get("nominalPlanLoad",{}).get("knownNominalExpectedMinutes")==winner.get("expectedMinutes"),
      "Existing cumulative load counts the current estimate once")
    status,packet=fit(work)
    ev=packet.get("planningEvidence",{})
    check(status==200 and ev.get("excludedOwnPlan") is True and
      ev.get("nominalPlanLoad",{}).get("knownNominalExpectedMinutes")==0,"Exact own-plan exclusion")
    Path(args.output).write_text("PASS signed own Work estimate; disposable clone only\n")
    print("PASS signed own Work estimate; disposable clone only")

if __name__=="__main__":
    main()
