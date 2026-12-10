#!/usr/bin/env python3
"""Independent existing Person capacity lifecycle witness, disposable clone only.

Requires the exact synthetic fixture 78a163e06573a85fbdaf7c4e62dfbd0dfe4ccd5d
and existing local GoTrue helper. Uses genuinely issued local session claims
under the actual authenticated SQL role for existing Atlas-schema functions.
Not a signed HTTP route acceptance; no new grants, wrappers, or schema changes.
Diagnostic gap probes are rolled back and prevent a full acceptance receipt.
"""
import argparse
import importlib.util
import json
import os
import re
import subprocess
import uuid
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
spec = importlib.util.spec_from_file_location(
    "capacity_auth", ROOT / "scripts/validate-atlas-work-prerequisite-signed-http.py")
base = importlib.util.module_from_spec(spec)
spec.loader.exec_module(base)
c1 = base.c1
PEOPLE = {"owner": "e5200000-0000-4000-8000-000000000101",
          "worker": "e5200000-0000-4000-8000-000000000102"}
DAY = "2030-10-30"
NEXT = "2030-10-31"
EVIDENCE = "d6220000-0000-4000-8000-000000000001"
RECORD = "atlas.record_personal_capacity_block_self_api_v1"
TRANSITION = "atlas.transition_personal_capacity_block_self_api_v1"
LIST = "atlas.personal_capacity_blocks_self_api_v1"
READ = "atlas.principal_capacity_day_state_v1"

def check(condition, message):
    base.check(condition, message)

def lit(value):
    return "'" + str(value).replace("'", "''") + "'"

def ident(value):
    return str(uuid.UUID(value))

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--db-url", required=True)
    parser.add_argument("--output", required=True)
    parser.add_argument("--trace-output", required=True)
    parser.add_argument("--expect-extracted", action="store_true")
    args = parser.parse_args()
    check(bool(re.fullmatch(r"postgres(?:ql)?://[^@]+@127[.]0[.]0[.]1:[0-9]+/postgres", args.db_url)),
          "Disposable loopback database required")
    check(not any(os.environ.get(k) for k in ("NOEL_CORE_DATABASE_URL", "DATABASE_URL",
          "SUPABASE_DB_URL", "SUPABASE_ACCESS_TOKEN", "SUPABASE_SERVICE_ROLE_KEY",
          "SUPABASE_SECRET_KEY")), "Refuse production or privileged environment")
    sql = lambda q: c1.sql(args.db_url, q)
    # Fence exact installed definitions; this witness is independent of #3442.
    guarded = (
        (RECORD + "(jsonb)",),
        (TRANSITION + "(uuid,text,text)",),
        (LIST + "(timestamptz,timestamptz,boolean)",),
        (READ + "(uuid,date)",))
    for (signature,) in guarded:
        check(sql(f"select (position('require_current_auth_session_v1' in pg_get_functiondef(to_regprocedure({lit(signature)})))>0)::text") == "true",
              "Current-session guard missing from " + signature)
        check(sql(f"select has_function_privilege('authenticated',to_regprocedure({lit(signature)}),'execute')::text") == "true",
              "Existing authenticated execute missing")
    calculation_helper = "atlas.principal_capacity_day_calculation_internal_v1"
    calculation_sig = calculation_helper + "(uuid,date)"
    has_extracted = sql(f"select (to_regprocedure({lit(calculation_sig)}) is not null)::text") == "true"
    if args.expect_extracted:
        check(has_extracted, "Composed extraction helper missing")
        check(sql(f"select (position({lit(calculation_helper)} in pg_get_functiondef(to_regprocedure({lit(READ+"(uuid,date)")})))>0)::text") == "true",
              "Capacity day-state wrapper must delegate to the admitted extracted calculation")
        trace_extracted = True
    else:
        trace_extracted = has_extracted
    helper = "atlas.require_current_auth_session_v1"
    helper_sig = helper + "(uuid)"
    check(sql(f"select (to_regprocedure({lit(helper_sig)}) is not null)::text") == "true",
          "Exact internal session guard helper missing")
    for role in ("anon", "authenticated", "service_role"):
        check(sql(f"select has_function_privilege({lit(role)},to_regprocedure({lit(helper_sig)}),'execute')::text") == "false",
              "Internal session guard helper must not be client-callable: " + role)

    check(sql(f"select count(*) from atlas.work_items where organization_id='{c1.ORG}'") == "6",
          "Fresh original fictional fixture required")
    api, key = c1.local_status()
    claims = {}
    principals = {}
    trace = []
    gaps = []
    for name, uid in base.setup_auth(args.db_url):
        if name not in PEOPLE:
            continue
        _, claim = c1.sign_in(api, key, name)
        sid = ident(claim["session_id"])
        check(claim.get("sub") == uid and sql(f"select count(*) from auth.sessions where id='{sid}' and user_id='{uid}'") == "1",
              "Independent real local session missing")
        claims[name] = {"sub": uid, "session_id": sid, "role": "authenticated"}
        person = PEOPLE[name]
        # The reused fixture has an explicit owner Principal; other carriers
        # may have been created by triggers. Supply only missing fictional
        # compatibility fixture rows, never overwrite a conflicting identity.
        sql(f"""insert into personal.atlases(person_entity_id,atlas_state,native)
                select '{person}','active',true where not exists
                (select 1 from personal.atlases where person_entity_id='{person}');
            insert into atlas.principals(user_id,person_id,stable_key,name)
                select '{uid}','{person}','clone-capacity-lifecycle-{name}','Fictional {name}'
                where not exists (select 1 from atlas.principals where user_id='{uid}' or person_id='{person}')""")
        principal = ident(sql(f"select id from atlas.principals where person_id='{person}' and user_id='{uid}' and status='active'"))
        principals[name] = principal
        check(sql(f"select count(*) from personal.atlases where person_entity_id='{person}' and native and atlas_state='active'") == "1",
              "Exact active native Personal Atlas required")
        check(sql(f"select count(*) from atlas.principal_capacity_blocks where principal_id='{principal}'") == "0",
              "Fresh capacity fixture required")
        check(sql(f"select count(*) from atlas.principal_capacity_policies where principal_id='{principal}'") == "0",
              "Fresh policy fixture required")
        sql(f"""update atlas.principals set home_timezone='America/Chicago'
                where id='{principal}' and person_id='{person}' and user_id='{uid}';
            insert into atlas.principal_capacity_policies(principal_id,stable_key,name,weekdays,local_start,local_end,default_discretionary_minutes,maximum_planned_minutes,effective_from,active)
            values('{principal}','clone-capacity-lifecycle','Fictional window',array[0,1,2,3,4,5,6]::smallint[],'08:00','16:00',480,480,'{DAY}',true)""")
    check(len(set(principals.values())) == 2 and len({v["session_id"] for v in claims.values()}) == 2,
          "Two distinct Persons and sessions required")
    # A real foreign evidence row, not merely a missing UUID. Source fixture only.
    sql(f"""insert into atlas.evidence_records(id,scope_kind,scope_id,subject_domain,subject_kind,subject_id,evidence_kind,source_kind,source_key,value)
        values('{EVIDENCE}','person','{PEOPLE["worker"]}','personal','capacity','{PEOPLE["worker"]}','observation','clone_fixture','clone-capacity-evidence','{{}}'::jsonb)""")

    def invoke(actor, expression, expect=None, rollback=False, observe=False, role="authenticated"):
        claim = json.dumps(claims[actor], sort_keys=True) if actor else "{}"
        query = ("begin; set local role " + role + "; select set_config('request.jwt.claims',"
                 + lit(claim) + ",true); select " + expression + "; "
                 + ("rollback;" if rollback else "commit;"))
        result = subprocess.run(["psql", args.db_url, "-X", "-qAt", "-v", "ON_ERROR_STOP=1",
                                 "-v", "VERBOSITY=verbose", "-c", query],
                                capture_output=True, text=True)
        if result.returncode:
            match = re.search(r"ERROR:\s+([0-9A-Z]{5}):", result.stderr)
            code = match.group(1) if match else "unclassified"
            if observe:
                check(code != "unclassified", "Diagnostic SQL failure without classified SQLSTATE")
                return code, None
            check(code == expect, "Unexpected SQLSTATE: " + code + " expected " + str(expect))
            return None
        check(expect is None, "Expected source denial was not enforced")
        out = json.loads(result.stdout.strip().splitlines()[-1])
        return ("allowed", out) if observe else out

    def capacity(actor, day=DAY):
        result = invoke(actor, f"{READ}('{principals[actor]}','{day}'::date)")
        check(result["capacityKnown"] and result["timezone"] == "America/Chicago", "Exact timezone/policy")
        return result

    def assert_minutes(actor, day, blocked):
        result = capacity(actor, day)
        check(result["elapsedMinutes"] == 480 and result["blockedMinutes"] == blocked
              and result["maximumPlannedMinutes"] == 480 - blocked,
              f"Capacity mismatch {actor} {day}: expected {blocked} blocked")
        trace.append({"actor": actor, "day": day, "blockedMinutes": blocked,
                      "maximumPlannedMinutes": result["maximumPlannedMinutes"]})

    def record(actor, data, **kw):
        return invoke(actor, RECORD + "(" + lit(json.dumps(data, sort_keys=True)) + "::jsonb)", **kw)

    def transition(actor, block_id, operation, **kw):
        return invoke(actor, f"{TRANSITION}('{ident(block_id)}',{lit(operation)},'Fictional lifecycle')", **kw)

    def list_blocks(actor, inactive=False):
        return invoke(actor, f"{LIST}(null,null,{str(inactive).lower()})")["items"]

    def list_with_malformed_evidence(actor, block_id):
        claim = json.dumps(claims[actor], sort_keys=True)
        query = ("begin; update atlas.principal_capacity_blocks set metadata="
                 "jsonb_set(metadata,'{sourceEvidenceId}',to_jsonb('not-a-uuid'::text),true) "
                 + "where id='" + ident(block_id) + "' and principal_id='" + principals[actor] + "'; "
                 "set local role authenticated; select set_config('request.jwt.claims'," + lit(claim) + ",true); "
                 "select " + LIST + "(null,null,true); rollback;")
        result = subprocess.run(["psql", args.db_url, "-X", "-qAt", "-v", "ON_ERROR_STOP=1", "-c", query],
                                capture_output=True, text=True)
        check(result.returncode == 0, "Malformed legacy evidence metadata must not break capacity reads: " + result.stderr)
        payload = json.loads(result.stdout.strip().splitlines()[-1])
        row = next((item for item in payload["items"] if item["id"] == ident(block_id)), None)
        check(row is not None and row.get("sourceEvidenceId") is None,
              "Malformed evidence identity must be omitted from capacity read")
        trace.append({"diagnostic":"malformedSourceEvidenceMetadata","outcome":"allowed","sourceEvidenceId":None})

    def history(block_id, actor):
        # Verify exact event kind, transitions, and actor, not only counts.
        return json.loads(sql(f"""select coalesce(jsonb_agg(jsonb_build_object('kind',event_kind,
          'from',from_blocks_capacity,'to',to_blocks_capacity) order by occurred_at,id),'[]'::jsonb)
          from atlas.principal_capacity_block_events where capacity_block_id='{ident(block_id)}'
          and principal_id='{principals[actor]}' and actor_user_id='{claims[actor]["sub"]}'"""))

    def snapshot():
        return {table: sql(f"select md5(coalesce(jsonb_agg(to_jsonb(t) order by t.id)::text,'[]')) from atlas.{table} t")
                for table in ("work_items", "work_allocations", "work_execution_plans", "work_time_contracts")}

    before = snapshot()
    a = dict(sourceKey="clone-lifecycle-a", title="Fictional protection A", blockKind="appointment",
             startsAt=DAY+"T09:00:00-05:00", endsAt=DAY+"T10:00:00-05:00")
    b = dict(a, sourceKey="clone-lifecycle-b", title="Fictional protection B",
             startsAt=DAY+"T09:30:00-05:00", endsAt=DAY+"T10:30:00-05:00")
    assert_minutes("owner", DAY, 0)
    assert_minutes("worker", DAY, 0)
    first = record("owner", a)
    aid = ident(first["capacityBlock"]["id"])
    check(first["created"] and first["personEntityId"] == PEOPLE["owner"], "Exact owner source")
    assert_minutes("owner", DAY, 60)
    replay = record("owner", a)
    check(not replay["created"] and replay["capacityBlock"]["id"] == aid, "Exact replay")
    record("owner", dict(a, title="Conflicting retry"), expect="23505")
    bid = ident(record("owner", b)["capacityBlock"]["id"])
    assert_minutes("owner", DAY, 90)
    assert_minutes("worker", DAY, 0)
    # Same stable source key is not shared between Persons; worker owns its own evidence.
    worker = record("worker", dict(a, sourceEvidenceId=EVIDENCE))
    wid = ident(worker["capacityBlock"]["id"])
    check(wid != aid and worker["personEntityId"] == PEOPLE["worker"], "Independent source identity")
    assert_minutes("worker", DAY, 60)
    valid_worker_row = next((row for row in list_blocks("worker", True) if row["id"] == wid), None)
    check(valid_worker_row is not None and valid_worker_row.get("sourceEvidenceId") == EVIDENCE,
          "Valid Person-scoped evidence identity must remain readable")
    list_with_malformed_evidence("worker", wid)
    record("owner", dict(a, sourceKey="clone-foreign-evidence", sourceEvidenceId=EVIDENCE), expect="42501")
    transition("worker", aid, "cancel", expect="P0002")
    invoke("worker", f"{READ}('{principals['owner']}','{DAY}'::date)", expect="42501")
    invoke(None, LIST+"(null,null,true)", expect="42501", role="anon")
    check({row["id"] for row in list_blocks("worker", True)} == {wid}, "Worker read isolation")
    check({row["id"] for row in list_blocks("owner", True)} == {aid,bid}, "Owner read isolation")
    check(not transition("owner", aid, "cancel")["capacityBlock"]["blocksCapacity"], "Cancel exact source")
    assert_minutes("owner", DAY, 60)
    transition("owner", aid, "cancel")
    check({row["id"] for row in list_blocks("owner")} == {bid}, "Inactive block excluded from active read")
    check({row["id"] for row in list_blocks("owner", True)} == {aid,bid}, "Cancelled history retained")
    record("owner", a, expect="23505")  # Installed writer does not reopen on retry.
    check(transition("owner", aid, "reopen")["capacityBlock"]["blocksCapacity"], "Reopen original")
    transition("owner", aid, "reopen")
    assert_minutes("owner", DAY, 90)
    check(history(aid, "owner") == [{"kind":"recorded","from":None,"to":True},
           {"kind":"cancelled","from":True,"to":False},{"kind":"reopened","from":False,"to":True}],
          "Exact historical events and no extra events on retries")
    cross = dict(a, sourceKey="clone-lifecycle-cross", title="Fictional cross-day protection",
                 startsAt=DAY+"T15:30:00-05:00", endsAt=NEXT+"T08:30:00-05:00")
    cid = ident(record("owner", cross)["capacityBlock"]["id"])
    assert_minutes("owner", DAY, 120)
    assert_minutes("owner", NEXT, 30)
    transition("owner", cid, "cancel")
    assert_minutes("owner", DAY, 90)
    assert_minutes("owner", NEXT, 0)
    # Diagnostic negative tests: rollback even if the installed guard admits the request.
    # Neither a metadata claim nor a nonfinite timestamp is sufficient correspondence.
    code, out = record("owner", dict(a, sourceKey="clone-metadata-diagnostic",
                       metadata={"sourceEvidenceId":EVIDENCE}), rollback=True, observe=True)
    trace.append({"diagnostic":"foreignEvidenceInMetadata","outcome":code})
    if code == "allowed" and out["capacityBlock"].get("sourceEvidenceId") == EVIDENCE:
        gaps.append("Unvalidated metadata sourceEvidenceId is returned as evidence identity")
    elif code not in ("allowed", "42501", "22023"):
        gaps.append("Metadata diagnostic returned unexpected SQLSTATE " + code)
    code, _ = record("owner", dict(a, sourceKey="clone-infinite-diagnostic",
                       endsAt="infinity"), rollback=True, observe=True)
    trace.append({"diagnostic":"nonfiniteInterval","outcome":code})
    if code == "allowed":
        gaps.append("Nonfinite interval admitted")
    elif code != "22023":
        gaps.append("Nonfinite diagnostic returned unexpected SQLSTATE " + code)
    # Revocation is an observed guard test, not an invented assertion that it already exists.
    sql(f"delete from auth.sessions where id='{claims['owner']['session_id']}' and user_id='{claims['owner']['sub']}'")
    for label, expression in (
        ("revokedRead", LIST+"(null,null,true)"),
        ("revokedCapacityDayRead", f"{READ}('{principals['owner']}','{DAY}'::date)"),
        ("revokedRecord", RECORD+"("+lit(json.dumps(dict(a, sourceKey="clone-revoked-diagnostic")))+"::jsonb)"),
        ("revokedTransition", f"{TRANSITION}('{aid}','cancel','Fictional revoked probe')")):
        code, _ = invoke("owner", expression, rollback=True, observe=True)
        trace.append({"diagnostic":label,"outcome":code})
        if code == "allowed":
            gaps.append(label + " admitted under revoked session claims")
        elif code != "42501":
            gaps.append(label + " returned unexpected SQLSTATE " + code)
    check(before == snapshot(), "Capacity lifecycle must not change original Work or plans")
    Path(args.trace_output).write_text(json.dumps({"trace":trace,"gaps":gaps,"extractedCalculation":trace_extracted}, sort_keys=True)+"\n")
    receipt = ("FAIL existing Person capacity guard gaps: " + "; ".join(gaps) if gaps else
               "PASS existing Person capacity lifecycle under genuine local session claims and authenticated SQL role; no Work mutations")
    Path(args.output).write_text(receipt+"\n")
    check(not gaps, receipt)

if __name__ == "__main__":
    main()

