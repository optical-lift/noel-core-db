#!/usr/bin/env python3
"""Held private evidence test, disposable clone only.
Uses genuine local GoTrue sessions for source authoring and negative HTTP checks.
The internal reader is evaluated by the local clone administrator in a
transaction scoped to the exact verified session claims; no public wrapper
or new grant is installed. This is NOT a signed public read API acceptance.
"""
import argparse
import importlib.util
import json
import os
import re
import subprocess
import uuid
from pathlib import Path

ROOT=Path(__file__).resolve().parents[3]
spec=importlib.util.spec_from_file_location("capacity_auth",ROOT/"scripts/validate-atlas-work-prerequisite-signed-http.py")
base=importlib.util.module_from_spec(spec)
spec.loader.exec_module(base)
c1=base.c1
OWNER="e5200000-0000-4000-8000-000000000101"
PRINCIPAL="e5200000-0000-4000-8000-000000000111"
HOUSE="e5200000-0000-4000-8000-000000000c01"
INSTANCE="e5200000-0000-4000-8000-000000000c03"
SELF_WORK="e5200000-0000-4000-8000-000000000971"
PEER_WORK="e5200000-0000-4000-8000-000000000902"
SECOND_ORG="f5210000-0000-4000-8000-000000000010"
SECOND_MEMBER="d6210000-0000-4000-8000-000000000001"
SECOND_WORK="d6210000-0000-4000-8000-000000000002"
SECOND_ALLOC="d6210000-0000-4000-8000-000000000003"
SECOND_PLAN="d6210000-0000-4000-8000-000000000004"
DAY="2030-10-30"
F="atlas.personal_cumulative_planning_evidence_internal_v1"
SIG=F+"(date,uuid)"

def ident(x): return str(uuid.UUID(x))
def check(x,message): base.check(x,message)
def literal(x): return "'"+x.replace("'","''")+"'"

def main():
    p=argparse.ArgumentParser()
    p.add_argument("--db-url",required=True)
    p.add_argument("--output",required=True)
    p.add_argument("--variant",choices=("baseline","extracted"),required=True)
    p.add_argument("--trace-output",required=True)
    args=p.parse_args()
    check(bool(re.fullmatch(r"postgres(?:ql)?://[^@]+@127[.]0[.]0[.]1:[0-9]+/postgres",args.db_url)),"Loopback database only")
    check(not any(os.environ.get(k) for k in ("NOEL_CORE_DATABASE_URL","DATABASE_URL","SUPABASE_DB_URL","SUPABASE_ACCESS_TOKEN","SUPABASE_SERVICE_ROLE_KEY","SUPABASE_SECRET_KEY")),"Refuse production or privileged environment")
    sql=lambda q: c1.sql(args.db_url,q)
    check(sql(f"select count(*) from atlas.work_items where organization_id='{c1.ORG}'")=="6","Fresh original fictional Work fixture required")
    check(sql(f"select count(*) from atlas.household_need_occurrences_v1 where household_id='{HOUSE}'")=="0","Fresh Household fixture required")
    check(sql(f"select count(*) from atlas.work_execution_plans where organization_id in ('{c1.ORG}','{SECOND_ORG}') or household_id='{HOUSE}'")=="0","No prior placement mutations")
    check(sql(f"""select (not prosecdef and proowner::regrole::text='postgres'
      and not has_function_privilege('anon',oid,'EXECUTE')
      and not has_function_privilege('authenticated',oid,'EXECUTE')
      and not has_function_privilege('service_role',oid,'EXECUTE'))::text
      from pg_proc where oid=to_regprocedure('{SIG}')""")=="true","Private invoker, no callable client grants")
    check(sql("select (to_regprocedure('public.personal_cumulative_planning_evidence_internal_v1(date,uuid)') is null)::text")=="true","No public transport")
    helper="atlas.principal_capacity_day_calculation_internal_v1"
    sig=helper+"(uuid,date)"
    check(sql(f"select (to_regprocedure('{sig}') is not null)::text")==("true" if args.variant=="extracted" else "false"),"Exact variant helper presence")
    check(sql("select (to_regprocedure('public.principal_capacity_day_calculation_internal_v1(uuid,date)') is null)::text")=="true","No public transport for calculation")
    if args.variant=="extracted":
        check(sql(f"""select (not prosecdef and proowner::regrole::text='postgres'
          and md5(prosrc)='acecacd4b25e075f74999e331595246a'
          and not has_function_privilege('anon',oid,'EXECUTE')
          and not has_function_privilege('authenticated',oid,'EXECUTE')
          and not has_function_privilege('service_role',oid,'EXECUTE'))::text
          from pg_proc where oid=to_regprocedure('{sig}')""")=="true","Private invoker exact prior body and no client grant")
    trace=[]
    api,key=c1.local_status()
    tokens={}; claims={}
    for name,uid in base.setup_auth(args.db_url):
        token,claim=c1.sign_in(api,key,name)
        sid=ident(claim["session_id"])
        check(claim.get("sub")==uid and sql(f"select count(*) from auth.sessions where id='{sid}' and user_id='{uid}'")=="1","Distinct persisted local GoTrue session")
        tokens[name]=token; claims[name]={"sub":uid,"session_id":sid,"role":"authenticated"}
    def ok(actor,name,data):
        return base.allow(api,key,tokens[actor],name,data)
    def local(actor,q,read_only=True,deny=False):
        # Never supply arbitrary subject IDs. These claims come from the
        # actual independently signed fictional sessions above. SQL tests
        # the private reader as its owning invoker, not as an exposed API.
        claim=json.dumps(claims[actor],sort_keys=True)
        prefix="begin "+("read only; " if read_only else "; ")
        query=prefix+"select set_config('request.jwt.claims',"+literal(claim)+",true); "+q+("; rollback;" if read_only else "; commit;")
        result=subprocess.run(["psql",args.db_url,"-X","-qAt","-v","ON_ERROR_STOP=1","-v","VERBOSITY=verbose","-c",query],capture_output=True,text=True)
        if deny:
            check(result.returncode!=0 and "42501" in result.stderr,"Expected exact private SQL denial")
            return None
        check(result.returncode==0,"Local fixture or private read failed: "+result.stderr[-700:])
        return result.stdout.strip().splitlines()[-1] if result.stdout.strip() else ""
    def own_capacity_as_authenticated(day=DAY):
        return json.loads(local("owner",f"set local role authenticated; select atlas.principal_capacity_day_state_v1('{PRINCIPAL}','{day}'::date)"))
    # Independent signed session, actual role privilege and existing cross-Principal denial.
    # No synthetic public API or service key. No permission changes to old wrapper.
    local("worker",f"set local role authenticated; select atlas.principal_capacity_day_state_v1('{PRINCIPAL}','{DAY}'::date)",deny=True)
    local("owner",f"set local role anon; select atlas.principal_capacity_day_state_v1('{PRINCIPAL}','{DAY}'::date)",deny=True)
    if args.variant=="extracted":
        for role in ("anon","authenticated","service_role"):
            local("owner",f"set local role {role}; select {helper}('{PRINCIPAL}','{DAY}'::date)",deny=True)
    trace.append({"crossPrincipalDenied":True,"anonymousDenied":True,"privateCalculationNotGranted":True})
    def read(actor,exclude=None,day=DAY,deny=False):
        excluded="null" if exclude is None else literal(ident(exclude))+"::uuid"
        raw=local(actor,f"select {F}('{day}'::date,{excluded})",deny=deny)
        if deny:
            trace.append({"actor":actor,"day":day,"exclusionRequested":exclude is not None,"deniedSqlstate":"42501"})
        if deny: return
        out=json.loads(raw)
        check(out["completeCoverage"] is False and out["placementAuthorized"] is False,"Never claim fit or authority")
        check(out["truthBoundary"]["noCapacityDeductionOrFitDecision"] is True,"No fabricated remaining minutes")
        if actor=="owner":
            check(own_capacity_as_authenticated(day)==out["capacityEvidence"],"Signed role existing wrapper equals private evidence capacity result")
        normalized=json.loads(json.dumps(out))
        cap=normalized["capacityEvidence"]
        if cap.get("policyId"):
            # Normalize only a generated UUID after checking its exact source row.
            key=sql(f"select stable_key from atlas.principal_capacity_policies where id='{ident(cap['policyId'])}' and principal_id='{ident(cap['principalId'])}'")
            check(bool(key),"Generated policy ID must resolve to exact stable source")
            cap["policyId"]="source:"+key
        trace.append({"actor":actor,"day":day,"exclusionRequested":exclude is not None,"result":normalized})
        return out
    # Source fixtures only: exact existing owner bridge and local timezone.
    sql(f"""update atlas.principals set home_timezone='America/Chicago'
      where id='{PRINCIPAL}' and person_id='{OWNER}' and user_id='{c1.OWNER}'""")
    before=read("owner")
    check(before["capacityEvidence"]["capacityKnown"] is False,"Absent policy is unknown")
    check(before["nominalPlanLoad"]["activeNominalPlanCount"]==0,"No plans initially")
    # Existing native source authoring: signed original assignment, peer
    # placement, and real Household observation/establishment. No extra
    # authority is conferred by the private reader.
    a=ok("owner","owner_direct_assign_existing_original_work_self_api_v1",dict(
      p_organization_id=c1.ORG,p_ledger_id=c1.LEDGER_A,p_work_item_id=SELF_WORK,
      p_target_person_id=OWNER,p_service_date=DAY,
      p_action_id="d6210000-0000-4000-8000-000000000010",
      p_reason="Fictional cumulative planning exact original assignment."))
    own_plan=ident(a["planId"])
    peer=ok("owner","owner_set_connected_person_work_day_self_api_v1",dict(
      p_work_item_id=PEER_WORK,p_ledger_id=c1.LEDGER_A,p_service_date=DAY,
      p_reason="Fictional peer plan must not enter owner load."))
    peer_plan=ident(peer["planId"])
    observation=ok("owner","record_household_laundry_observation_self_api_v1",dict(
      p_kernel_instance_id=INSTANCE,p_action_id="d6210000-0000-4000-8000-000000000011",
      p_observation="Fictional laundry load ready for processing."))
    hw=ok("owner","establish_household_laundry_original_work_self_api_v1",dict(
      p_kernel_instance_id=INSTANCE,p_observation_id=ident(observation["observationId"]),
      p_action_id="d6210000-0000-4000-8000-000000000012",
      p_self_carried=True,p_assignee_household_member_id=None))
    household_work=ident(hw["workItemId"]); household_alloc=ident(hw["allocationId"])
    check(hw["assignedCanonicalPersonId"]==OWNER,"Exact self-carried Household original")
    # Seed existing-carrier evidence on the disposable clone only. Second
    # institution uses the established membership self-adoption provenance
    # contract, not a new API or a claim that the Person accepted real Work.
    # Household has no universal plan writer yet: exercise its existing
    # native custody trigger using the actual local governor claims.
    local("owner",f"""
      insert into atlas.organization_memberships(id,organization_id,user_id,person_id,role,active)
      values('{SECOND_MEMBER}','{SECOND_ORG}','{c1.OWNER}','{OWNER}','owner',true);
      insert into atlas.work_items(id,organization_id,title,work_state,source_object_type,source_object_id)
      values('{SECOND_WORK}','{SECOND_ORG}','Fictional second-institution original','open','clone_fixture','{SECOND_WORK}');
      insert into atlas.work_allocations(id,organization_id,work_item_id,assignee_membership_id,assigned_by_membership_id,allocation_role,state,establishment_basis_kind,establishment_basis)
      values('{SECOND_ALLOC}','{SECOND_ORG}','{SECOND_WORK}','{SECOND_MEMBER}','{SECOND_MEMBER}','responsible','active','self_adoption',
      jsonb_build_object('contractVersion','exact_work_responsibility_establishment_v2','basisKind','self_adoption','organizationId','{SECOND_ORG}','workItemId','{SECOND_WORK}','assigneeMembershipId','{SECOND_MEMBER}','actorMembershipId','{SECOND_MEMBER}','sourceKind','clone_fixture','sourceId','{SECOND_WORK}'));
      insert into atlas.work_execution_plans(id,organization_id,work_item_id,responsible_allocation_id,assignee_membership_id,planned_by_membership_id,plan_state,first_planned_service_date,planned_service_date,exposure_service_date,plan_reason)
      values('{SECOND_PLAN}','{SECOND_ORG}','{SECOND_WORK}','{SECOND_ALLOC}','{SECOND_MEMBER}','{SECOND_MEMBER}','active','{DAY}','{DAY}','{DAY}','Fictional historical placement evidence');
      insert into atlas.work_execution_plans(household_id,work_item_id,responsible_allocation_id,plan_state,first_planned_service_date,planned_service_date,exposure_service_date,plan_reason)
      values('{HOUSE}','{household_work}','{household_alloc}','active','{DAY}','{DAY}','{DAY}','Fictional Household placement evidence')
    """,read_only=False)
    # Two exact known estimates, one intentionally unknown; the peer plan
    # has no bearing on owner totals. Source kind must be valid in the
    # restored table; use the same ordinary source contract as native Today.
    sql(f"""insert into atlas.work_time_contracts(organization_id,work_item_id,contract_state,expected_duration_minutes,movement_policy,source_kind)
      values('{c1.ORG}','{SELF_WORK}','active',60,'movable','clone_fixture'),
      ('{SECOND_ORG}','{SECOND_WORK}','active',90,'bounded','clone_fixture')""")
    load=read("owner")["nominalPlanLoad"]
    check(load["activeNominalPlanCount"]==3 and load["institutionalActivePlanCount"]==2
      and load["householdActivePlanCount"]==1 and load["knownNominalExpectedMinutes"]==150
      and load["unknownDurationCount"]==1,"Cumulative load across two institutions and Household; unknown distinct from zero")
    excluded=read("owner",own_plan)["nominalPlanLoad"]
    check(excluded["activeNominalPlanCount"]==2 and excluded["knownNominalExpectedMinutes"]==90
      and excluded["unknownDurationCount"]==1,"Exclude exact own plan once")
    read("owner",peer_plan,deny=True)
    read("owner",own_plan,day="2030-10-31",deny=True)
    # Existing capacity math: 8h, overlapping 60+60-minute blocks with 30
    # overlap = 90 blocked. Overlapping reductions use strictest fraction:
    # 12-13 at .5 and 13-15 at .25 => 120 minutes equivalent loss.
    sql(f"""insert into atlas.principal_capacity_policies(principal_id,stable_key,name,weekdays,local_start,local_end,default_discretionary_minutes,maximum_planned_minutes,effective_from,active)
       values('{PRINCIPAL}','clone-cumulative-policy','Fictional workday',array[0,1,2,3,4,5,6]::smallint[],'08:00','16:00',480,480,'{DAY}',true);
       insert into atlas.principal_capacity_blocks(principal_id,title,block_kind,starts_at,ends_at,blocks_capacity,floor_class,protection_level,interruptibility,reason_for_floor,source_type)
       values('{PRINCIPAL}','Fictional commitment A','human_fixed','{DAY} 09:00 America/Chicago','{DAY} 10:00 America/Chicago',true,2,'protected','should_not_interrupt','Fictional independently established fixed time','clone_fixture'),
       ('{PRINCIPAL}','Fictional commitment B','human_fixed','{DAY} 09:30 America/Chicago','{DAY} 10:30 America/Chicago',true,2,'protected','should_not_interrupt','Fictional independently established fixed time','clone_fixture');
       insert into atlas.principal_capacity_adjustments(principal_id,title,adjustment_kind,starts_at,ends_at,availability_fraction,active,source_type)
       values('{PRINCIPAL}','Fictional reduction A','reduced_capacity','{DAY} 12:00 America/Chicago','{DAY} 14:00 America/Chicago',0.5,true,'clone_fixture'),
       ('{PRINCIPAL}','Fictional reduction B','reduced_capacity','{DAY} 13:00 America/Chicago','{DAY} 15:00 America/Chicago',0.25,true,'clone_fixture')""")
    current=read("owner")
    cap=current["capacityEvidence"]
    check(cap["capacityKnown"] is True and cap["elapsedMinutes"]==480 and cap["blockedMinutes"]==90
      and cap["reducedCapacityEquivalentMinutes"]==120 and cap["maximumPlannedMinutes"]==270,
      "Reuse exact unioned blocks and strictest overlapping capacity math")
    check(current["nominalPlanLoad"]==load,"Capacity changes must not erase or replicate Work")
    # Known zero must not turn into unknown, and does not delete the Work.
    sql(f"""update atlas.principal_capacity_policies set local_start=null,local_end=null,
      default_discretionary_minutes=0,maximum_planned_minutes=0
      where principal_id='{PRINCIPAL}' and stable_key='clone-cumulative-policy'""")
    zero=read("owner")
    check(zero["capacityEvidence"]["capacityKnown"] is True
      and zero["capacityEvidence"]["maximumPlannedMinutes"]==0
      and zero["nominalPlanLoad"]==load,"Confirmed zero does not erase responsibility")
    # Check that a second actual Person sees only that Person's nominal load,
    # not the governor's cross-institution or Household plans.
    other=read("worker")
    check(other["nominalPlanLoad"]["activeNominalPlanCount"]==1
      and other["nominalPlanLoad"]["householdActivePlanCount"]==0
      and other["nominalPlanLoad"]["knownNominalExpectedMinutes"]==0
      and other["nominalPlanLoad"]["unknownDurationCount"]==1,
      "Another signed Person must not inherit owner plan load")
    read("worker",own_plan,deny=True)
    # Exact role/source guard: mark only a fictional old membership carrier
    # ineligible and ensure that unresolved evidence is not counted as known.
    sql(f"update atlas.organization_memberships set eligibility_ends_on='2030-10-29' where id='{SECOND_MEMBER}'")
    stale=read("owner")["nominalPlanLoad"]
    check(stale["activeNominalPlanCount"]==2 and stale["knownNominalExpectedMinutes"]==60
      and stale["unresolvedIdentityOrResponsibilityCount"]==1,
      "Stale carrier is unresolved, not silently known load")
    read("owner",SECOND_PLAN,deny=True)
    # Client roles cannot invoke internal evidence by guessing endpoint name.
    for token in [None,*tokens.values()]:
        status,_=base.rpc(api,key,token,"personal_cumulative_planning_evidence_internal_v1",{"p_service_date":DAY,"p_exclude_plan_id":None})
        check(status in (401,403,404),"Private helper must not be exposed over HTTP")
    # Revoke exact local signed session; private reader must not treat stale
    # claims as current access. Only fixture session is affected.
    sql(f"delete from auth.sessions where id='{claims['owner']['session_id']}' and user_id='{c1.OWNER}'")
    read("owner",deny=True)
    Path(args.trace_output).write_text(json.dumps(trace,sort_keys=True,separators=(",",":"))+"\n")
    # Both variants run the identical prior cumulative assertions. Preserve
    # their receipt, and compare complete normalized traces externally.
    Path(args.output).write_text("PASS private cumulative nominal evidence: two institutions, Household, exact exclusion, unknown duration, overlapping capacity math, no fit or placement authority, revoked session denial. Second-institution and Household plan rows are clone fixture evidence, not signed plan authoring or universal fit proof.\n")
if __name__=="__main__":
    main()
