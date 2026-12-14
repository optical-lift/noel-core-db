#!/usr/bin/env python3
"""Signed Person/day correspondence and fit witness, fresh fictional clone only."""
import argparse
import importlib.util
import json
import hashlib
import os
import re
import uuid
from datetime import date, datetime, timedelta
from pathlib import Path
from zoneinfo import ZoneInfo

ROOT = Path(__file__).resolve().parents[3]
spec = importlib.util.spec_from_file_location(
    "person_day_auth", ROOT / "scripts/validate-atlas-work-prerequisite-signed-http.py")
base = importlib.util.module_from_spec(spec)
spec.loader.exec_module(base)
c1 = base.c1

OWNER = "e5200000-0000-4000-8000-000000000101"
WORKER = "e5200000-0000-4000-8000-000000000102"
WORK = "e5200000-0000-4000-8000-000000000971"
OTHER_WORK = "e5200000-0000-4000-8000-000000000972"
ORG = "e5200000-0000-4000-8000-000000000801"
LEDGER = "e5200000-0000-4000-8000-000000000401"
ASSIGN = "owner_direct_assign_existing_original_work_self_api_v1"
CORRESPONDENCE = "personal_day_commitment_correspondence_self_api_v1"
FIT = "personal_day_arbitration_and_fit_self_api_v1"

def check(value, label):
    c1.check(value, label)

def sql(db, query):
    return c1.sql(db, query)

def rpc(api, key, name, payload, token):
    return c1.rpc(api, key, name, payload, token)

def setup_exact_responsibility_fixture(db):
    # Reuse the released self-assignment fixture's exact decomposition suffix.
    # The original generated nominal fixture has only generic Work 901/902;
    # the existing assignment operation lawfully refuses those identities.
    path = ROOT / "validation/fixtures/20261029204551_atlas_work_self_assignment_native_v1.sql"
    data = path.read_bytes()
    check(hashlib.sha1(b"blob " + str(len(data)).encode() + b"\\0" + data).hexdigest()
          == "fc8da3d425f2377b51fccfcc2c31d193359219f0",
          "Exact released self-assignment fixture required")
    marker = "-- Candidate-specific original decomposition is composed onto the existing"
    source = data.decode("utf-8")
    check(source.count(marker) == 1, "Exact decomposition suffix required")
    suffix = source[source.index(marker):]
    check(sql(db, f"""select count(*) from atlas.work_items
          where id in ('{WORK}','{OTHER_WORK}')""") == "0",
          "Fresh fictional decomposed originals required")
    sql(db, "BEGIN;\\n" + suffix + """
      -- Same source-owned fictional owner membership required by the existing
      -- signed owner date-only operation. Never create a responsibility or plan here.
      INSERT INTO atlas.organization_memberships
        (id,organization_id,user_id,person_id,role,active)
      VALUES ('e5200000-0000-4000-8000-000000000981',
              'e5200000-0000-4000-8000-000000000801',
              'e5200000-0000-4000-8000-000000000001',
              'e5200000-0000-4000-8000-000000000101','owner',true);
      UPDATE atlas.principals
      SET active_household_id='e5200000-0000-4000-8000-000000000c01'
      WHERE id='e5200000-0000-4000-8000-000000000111'
        AND person_id='e5200000-0000-4000-8000-000000000101'
        AND (active_household_id IS NULL OR
             active_household_id='e5200000-0000-4000-8000-000000000c01');
      INSERT INTO personal.atlases(person_entity_id,atlas_state,native)
      SELECT p.id,'active',true FROM reality.entities p
      WHERE p.id IN ('e5200000-0000-4000-8000-000000000101',
                     'e5200000-0000-4000-8000-000000000102')
        AND NOT EXISTS (SELECT 1 FROM personal.atlases a WHERE a.person_entity_id=p.id);
      COMMIT;""")
    check(sql(db, f"""select count(*) from atlas.work_items w
      join atlas.work_decomposition_members m on m.child_work_item_id=w.id
      join atlas.work_decomposition_groups g on g.id=m.group_id
      where w.id in ('{WORK}','{OTHER_WORK}') and w.work_state='open'
        and w.source_object_type='work_decomposition'
        and w.source_object_id=g.parent_work_item_id
        and g.authorized_ledger_id='{LEDGER}'
        and w.result_contract_key='ordinary_company_work_worker_attestation_v1'""") == "2",
        "Both fictional originals must satisfy existing signed assignment provenance")
    check(sql(db, f"""select count(*) from atlas.work_allocations
      where work_item_id in ('{WORK}','{OTHER_WORK}')""") == "0",
      "Responsibility must be established by actual signed RPC, not fixture DML")
    check(sql(db, f"""select count(*) from atlas.work_execution_plans
      where work_item_id in ('{WORK}','{OTHER_WORK}')""") == "0",
      "Placement must be established by actual signed RPC, not fixture DML")

def rpc_status(status, packet):
    # Bounded diagnostic; never include raw REST bodies, JWTs or database details.
    code = packet.get("code") if isinstance(packet, dict) else None
    return f"HTTP {status}, code {code if isinstance(code,str) and re.fullmatch(r'[A-Z0-9]{5,8}',code) else 'unavailable'}"

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--db-url", required=True)
    parser.add_argument("--output", required=True)
    args = parser.parse_args()
    check(bool(re.fullmatch(r"postgres(ql)?://[^@]+@127[.]0[.]0[.]1:[0-9]+/postgres", args.db_url)),
          "Refuse nonlocal database URL")
    check(not any(os.environ.get(k) for k in (
        "NOEL_CORE_DATABASE_URL", "DATABASE_URL", "SUPABASE_DB_URL",
        "SUPABASE_ACCESS_TOKEN", "SUPABASE_SERVICE_ROLE_KEY", "SUPABASE_SECRET_KEY")),
        "Refuse production or privileged environment")

    signatures = (
        "public.personal_day_commitment_correspondence_self_api_v1(date)",
        "public.personal_day_arbitration_and_fit_self_api_v1(date,uuid,integer)",
    )
    for signature in signatures:
        check(sql(args.db_url, f"""select (p.proowner::regrole::text='postgres'
          and p.prosecdef and p.proconfig=ARRAY['search_path=""']::text[]
          and p.proacl::text='{{postgres=X/postgres,authenticated=X/postgres}}'
          and not has_function_privilege('anon',p.oid,'EXECUTE')
          and not has_function_privilege('service_role',p.oid,'EXECUTE'))::text
          from pg_proc p where p.oid=to_regprocedure('{signature}')""") == "true",
          "Exact authenticated-only Person/day API boundary: " + signature)

    setup_exact_responsibility_fixture(args.db_url)
    api, key = c1.local_status()
    check(bool(re.match(r"^http://127[.]0[.]0[.]1:[0-9]+(?:/|$)", api)),
          "Loopback PostgREST only")
    sessions = {}
    for name, uid in base.setup_auth(args.db_url):
        token, claims = c1.sign_in(api, key, name)
        check(claims.get("sub") == uid and bool(claims.get("session_id")),
              "Genuine persisted GoTrue session required for " + name)
        sid = str(uuid.UUID(claims["session_id"]))
        check(sql(args.db_url, f"""select count(*) from auth.sessions
          where id='{sid}'::uuid and user_id='{uid}'::uuid""") == "1",
          "Signed Auth session must persist for " + name)
        sessions[name] = token
    owner, worker = sessions["owner"], sessions["worker"]
    service_day = (datetime.now(ZoneInfo("America/Chicago")).date() + timedelta(days=1)).isoformat()

    # Establish one exact fictional responsibility through the existing signed
    # owner operation. This is fixture setup on the throwaway clone only.
    assigned_status, assigned = rpc(api, key, ASSIGN, {
        "p_organization_id": ORG, "p_ledger_id": LEDGER,
        "p_work_item_id": WORK, "p_target_person_id": OWNER,
        "p_service_date": None, "p_action_id": str(uuid.uuid4()),
        "p_reason": "Fictional Person/day signed correspondence acceptance.",
    }, owner)
    check(assigned_status == 200 and isinstance(assigned, dict) and assigned.get("ok") is True,
          "Existing owner-authorized responsibility setup must pass: " + rpc_status(assigned_status, assigned))
    allocation_id = assigned.get("allocationId")
    check(bool(allocation_id), "Canonical responsibility allocation receipt required")
    check(sql(args.db_url, f"""select count(*) from atlas.work_allocations
      where id='{allocation_id}'::uuid and work_item_id='{WORK}'::uuid
        and assignee_canonical_person_id='{OWNER}'::uuid
        and assignee_membership_id is null and allocation_role='responsible'
        and state='active'""") == "1", "Exact canonical Person responsibility required")

    before_plans = sql(args.db_url, f"""select count(*) from atlas.work_execution_plans
      where work_item_id='{WORK}'::uuid""")
    before_events = sql(args.db_url, f"""select count(*) from atlas.work_execution_plan_events
      where work_item_id='{WORK}'::uuid""")

    status, context = rpc(api, key, CORRESPONDENCE, {"p_service_date": service_day}, owner)
    check(status == 200 and isinstance(context, dict) and context.get("ok") is True,
          "Signed correspondence reader must pass")
    check(context.get("contractVersion") == CORRESPONDENCE
          and context.get("personEntityId") == OWNER
          and context.get("serviceDate") == service_day,
          "Exact Person/day correspondence identity required")
    items = context.get("activeCanonicalWorkResponsibilities")
    target = next((x for x in items if x.get("canonicalWorkItemId") == WORK), None)
    check(target is not None and target.get("responsibilityAllocationId") == allocation_id,
          "Exact active allocation must correspond to canonical original Work")
    check(target.get("durationState") == "not_asserted_by_correspondence_reader"
          and target.get("estimatedMinutes") is None,
          "Correspondence reader must preserve unknown duration")
    check(context.get("truthBoundary", {}).get("noPlacementAuthority") is True
          and context.get("truthBoundary", {}).get("noScheduleMutation") is True,
          "Correspondence must remain read-only")

    fit_status, fit_unknown = rpc(api, key, FIT, {
        "p_service_date": service_day, "p_work_item_id": WORK,
        "p_duration_minutes": None,
    }, owner)
    check(fit_status == 200 and fit_unknown.get("fitState") == "unknown_duration"
          and fit_unknown.get("durationState") == "unknown",
          "Unknown duration must not be invented")
    fit_status, fit = rpc(api, key, FIT, {
        "p_service_date": service_day, "p_work_item_id": WORK,
        "p_duration_minutes": 45,
    }, owner)
    check(fit_status == 200 and fit.get("ok") is True
          and fit.get("personEntityId") == OWNER
          and fit.get("serviceDate") == service_day,
          "Signed contiguous-window fit request must pass")
    windows = fit.get("contiguousWindowCandidates")
    check(isinstance(windows, list) and any(w.get("durationFits") is True for w in windows),
          "Known 45-minute duration must fit a returned contiguous capacity window")
    check(fit.get("capacity", {}).get("capacityKnown") is True
          and fit.get("truthBoundary", {}).get("noReservationOrPlanMutation") is True
          and fit.get("truthBoundary", {}).get("knownWindowCandidateIsNotPlacementAuthority") is True,
          "Known capacity remains a read-only candidate, not placement authority")

    worker_status, worker_context = rpc(api, key, CORRESPONDENCE, {
        "p_service_date": service_day,
    }, worker)
    check(worker_status == 200 and worker_context.get("ok") is True
          and worker_context.get("personEntityId") == WORKER
          and all(x.get("canonicalWorkItemId") != WORK
                  for x in worker_context.get("activeCanonicalWorkResponsibilities", [])),
          "Independent signed Person must not see the owner's responsibility")
    deny_status, denied = rpc(api, key, FIT, {
        "p_service_date": service_day, "p_work_item_id": WORK,
        "p_duration_minutes": 45,
    }, worker)
    check(deny_status in (401, 403) and isinstance(denied, dict)
          and denied.get("code") == "42501",
          "Independent Person must be denied fit for Work without active responsibility")

    check(sql(args.db_url, f"""select count(*) from atlas.work_execution_plans
      where work_item_id='{WORK}'::uuid""") == before_plans
          and sql(args.db_url, f"""select count(*) from atlas.work_execution_plan_events
      where work_item_id='{WORK}'::uuid""") == before_events,
          "Correspondence and fit reads must not create or mutate a plan")

    # Exact signed reads before and after a real existing plan operation.
    initial = fit.get("planningEvidence")
    check(isinstance(initial, dict)
          and initial.get("contractVersion") == "person_day_nominal_planning_evidence_v1"
          and initial.get("completeCoverage") is False
          and initial.get("placementAuthorized") is False
          and initial.get("sourceWorkDayAllowed") is True
          and initial.get("excludedOwnPlan") is False,
          "Installed nominal evidence must remain advisory and source-scoped")
    other_work = OTHER_WORK
    # Explicit clone-only time-contract fixture, not an application estimate writer.
    check(sql(args.db_url, f"""select count(*) from atlas.work_time_contracts
       where work_item_id in ('{WORK}','{other_work}') and contract_state='active'""") == "0",
          "Fresh exact Work duration fixture")
    sql(args.db_url, f"""insert into atlas.work_time_contracts
      (organization_id,work_item_id,contract_state,expected_duration_minutes,movement_policy,source_kind)
      values ('{ORG}','{WORK}','active',45,'movable','clone_fixture'),
             ('{ORG}','{other_work}','active',120,'movable','clone_fixture')""")
    assigned_other_status, assigned_other = rpc(api,key,ASSIGN,{
        "p_organization_id":ORG,"p_ledger_id":LEDGER,"p_work_item_id":other_work,
        "p_target_person_id":OWNER,"p_service_date":service_day,
        "p_action_id":str(uuid.uuid4()),"p_reason":"Fictional competing nominal Work.",
    },owner)
    check(assigned_other_status==200 and assigned_other.get("ok") is True,
          "Signed competing original placement: " + rpc_status(assigned_other_status, assigned_other))
    status, packet = rpc(api,key,FIT,{
        "p_service_date":service_day,"p_work_item_id":WORK,"p_duration_minutes":None,
    },owner)
    ev=packet.get("planningEvidence",{})
    load=ev.get("nominalPlanLoad",{})
    check(status==200 and packet.get("durationMinutes") is None
          and ev.get("recordedEstimateMinutes")==45
          and ev.get("estimateSource")=="single_active_work_time_contract"
          and load.get("activeNominalPlanCount")==1
          and load.get("knownNominalExpectedMinutes")==120
          and ev.get("excludedOwnPlan") is False,
          "Recover exact source estimate; count competing Work without inventing duration")
    place_status, placed=rpc(api,key,"owner_set_connected_person_work_day_self_api_v1",{
        "p_work_item_id":WORK,"p_ledger_id":LEDGER,"p_service_date":service_day,
        "p_reason":"Fictional selected day acceptance."
    },owner)
    check(place_status==200 and placed.get("ok") is True,
          "Existing authorized date-only writer: " + rpc_status(place_status, placed))
    status, packet=rpc(api,key,FIT,{
        "p_service_date":service_day,"p_work_item_id":WORK,"p_duration_minutes":45,
    },owner)
    ev=packet.get("planningEvidence",{})
    check(status==200 and ev.get("excludedOwnPlan") is True
          and ev.get("nominalPlanLoad",{}).get("knownNominalExpectedMinutes")==120,
          "Fit excludes only the target's own current plan")
    denied_status, _=rpc(api,key,FIT,{
        "p_service_date":service_day,"p_work_item_id":WORK,"p_duration_minutes":45,
    },worker)
    check(denied_status in (401,403),"Independent Person denied expanded evidence")

    Path(args.output).write_text(json.dumps({
        "status": "passed",
        "contract": "atlas_person_day_nominal_planning_connection_signed_clone_v1",
        "nominal_load_and_own_plan_exclusion": "passed",
        "recorded_estimate": "passed",
        "signed_go_true_identities": 2,
        "canonical_responsibility": "owner_signed_rpc_and_catalog_readback",
        "unknown_duration": "preserved",
        "known_contiguous_window_fit": "passed",
        "independent_person_isolation": "passed",
        "plan_mutation_by_reader_or_fit": "none",
    }, sort_keys=True) + "\n", encoding="utf-8")
    print("PASS signed Person/day correspondence and fit; clone only")

if __name__ == "__main__":
    main()
