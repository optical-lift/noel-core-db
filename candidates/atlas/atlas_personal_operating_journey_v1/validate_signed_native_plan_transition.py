#!/usr/bin/env python3
"""HELD mechanical placement compatibility proof, fresh fictional local clone only.
Run independently on canonical baseline and exact held candidate, never on a
production database or a clone already mutated by the other mode. No authority
expansion: the recipient must also be a real governor for positive self placement.
Existing signed helpers and source-owned fixture; no new privileges or claims.
"""
import argparse
import importlib.util
import json
import os
import re
import uuid
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
spec = importlib.util.spec_from_file_location(
    "native_plan_auth", ROOT / "scripts/validate-atlas-work-prerequisite-signed-http.py")
base = importlib.util.module_from_spec(spec)
spec.loader.exec_module(base)
c1 = base.c1
ORG, LEDGER, OTHER = c1.ORG, c1.LEDGER_A, c1.LEDGER_B
OWNER = "e5200000-0000-4000-8000-000000000101"
PEER = "e5200000-0000-4000-8000-000000000102"
SELF_WORK = "e5200000-0000-4000-8000-000000000971"
OTHER_WORK = "e5200000-0000-4000-8000-000000000972"
SEEDED = "e5200000-0000-4000-8000-000000000902"
SEEDED_ALLOCATION = "e5200000-0000-4000-8000-000000000983"
ASSIGN = "owner_direct_assign_existing_original_work_self_api_v1"
OWNER_DATE = "owner_set_connected_person_work_day_self_api_v1"
SELF_DATE = "connected_person_place_work_self_api_v1"
DIRECT = "connected_ledger_direct_assign_self_api_v1"
TODAY = "owner_create_native_ledger_today_work_self_api_v1"
HELPER = "atlas.native_company_work_plan_transition_internal_v1(uuid,uuid,uuid,date,uuid,uuid,text,text,jsonb,jsonb,jsonb)"
ENTRANCES = (
    ("atlas.connected_person_place_work_self_api_v1(uuid,date,text)", "a166e614e81d2f2e883a7bc6522efff9", True),
    ("atlas.owner_set_connected_person_work_day_self_api_v1(uuid,uuid,date,text)", "18d75444286f5fd33aa8d28b5ae4d645", True),
    ("atlas.connected_ledger_direct_assign_self_api_v1(uuid,uuid,text,date,text)", "f448b9196502c0630a59c9d4fa2dff37", True),
    ("atlas.owner_create_native_ledger_today_work_self_api_v1(uuid,uuid,uuid,text,date,date,text,boolean)", "5d3110f2065fe093eb34ada440ef5765", True),
    ("atlas.owner_direct_assign_existing_original_work_self_api_v1(uuid,uuid,uuid,uuid,date,uuid,text)", "2419472e52961b332988f9cf04e4bd39", False),
)

def check(v, label):
    c1.check(v, label)

def ident(value):
    return str(uuid.UUID(value))

def main():
    p = argparse.ArgumentParser()
    p.add_argument("--db-url", required=True)
    p.add_argument("--output", required=True)
    p.add_argument("--trace-output", required=True)
    p.add_argument("--variant", choices=("baseline", "consolidated"), required=True)
    args = p.parse_args()
    check(bool(re.fullmatch(r"postgres(ql)?://[^@]+@127[.]0[.]0[.]1:[0-9]+/postgres", args.db_url)),
          "Refuse nonlocal database URL")
    check(not any(os.environ.get(k) for k in ("NOEL_CORE_DATABASE_URL", "DATABASE_URL",
          "SUPABASE_DB_URL", "SUPABASE_ACCESS_TOKEN", "SUPABASE_SERVICE_ROLE_KEY",
          "SUPABASE_SECRET_KEY")), "Refuse production or privileged environment")
    sql = lambda q: c1.sql(args.db_url, q)
    check(sql(f"select count(*) from atlas.work_items where organization_id='{ORG}'::uuid") == "6",
          "Exact unmutated fictional native-edit fixture required")
    check(sql(f"select count(*) from atlas.work_allocations where id='{SEEDED_ALLOCATION}'::uuid and work_item_id='{SEEDED}'::uuid and state='active'") == "1",
          "Exact fictional existing responsibility required")
    check(sql(f"select count(*) from atlas.work_execution_plans where organization_id='{ORG}'::uuid") == "0",
          "Fresh clone must not contain prior plan mutations")
    for signature, fingerprint, authenticated in ENTRANCES:
        acl = "{postgres=X/postgres,authenticated=X/postgres}" if authenticated else "{postgres=X/postgres}"
        check(sql(f"select proacl::text from pg_proc where oid=to_regprocedure('{signature}')") == acl,
              "Exact restored entrance ACL required: " + signature)
        if args.variant == "baseline":
            check(sql(f"select md5(prosrc) from pg_proc where oid=to_regprocedure('{signature}')") == fingerprint,
                  "Baseline body drift: " + signature)
        else:
            check(sql(f"""select (strpos(prosrc,'atlas.native_company_work_plan_transition_internal_v1(')>0
              and prosrc !~* '(insert[[:space:]]+into|update|delete[[:space:]]+from)[[:space:]]+atlas[.]work_execution_plan(s|_events)')::text
              from pg_proc where oid=to_regprocedure('{signature}')""") == "true",
              "Consolidated entrance still contains direct write or lost helper: " + signature)
    if args.variant == "baseline":
        check(sql(f"select (to_regprocedure('{HELPER}') is null)::text") == "true", "Unexpected baseline helper")
    else:
        check(sql(f"""select (not prosecdef and proowner::regrole::text='postgres'
          and not has_function_privilege('anon',oid,'EXECUTE')
          and not has_function_privilege('authenticated',oid,'EXECUTE')
          and not has_function_privilege('service_role',oid,'EXECUTE'))::text
          from pg_proc where oid=to_regprocedure('{HELPER}')""") == "true",
          "Private invoker transition must not be directly callable")
    # Independent requests must also be comparable at the unaffected source
    # boundary. Capture digests, not source text or data, from this local clone.
    # Exclude only the five reviewed atlas definitions and the new private helper.
    def unaffected_schema():
        return json.loads(sql("""with f as (
          select n.nspname||'.'||p.proname||'('||pg_get_function_identity_arguments(p.oid)||')' as signature,
            md5(pg_get_functiondef(p.oid)||'|'||coalesce(p.proacl::text,'<default>')||
                '|'||p.proowner::regrole::text) as fingerprint
          from pg_proc p join pg_namespace n on n.oid=p.pronamespace
          where n.nspname in ('atlas','public','ledger','reality','personal','local_intel')
            and p.prokind in ('f','p')
            and not (n.nspname='atlas' and p.proname in (
              'connected_person_place_work_self_api_v1','owner_set_connected_person_work_day_self_api_v1',
              'connected_ledger_direct_assign_self_api_v1','owner_create_native_ledger_today_work_self_api_v1',
              'owner_direct_assign_existing_original_work_self_api_v1','native_company_work_plan_transition_internal_v1'))
        ), t as (
          select n.nspname||'.'||c.relname||'.'||g.tgname as signature,
            md5(pg_get_triggerdef(g.oid)||'|'||g.tgenabled::text) as fingerprint
          from pg_trigger g join pg_class c on c.oid=g.tgrelid
          join pg_namespace n on n.oid=c.relnamespace
          where n.nspname in ('atlas','public','ledger','reality','personal','local_intel')
            and not g.tgisinternal
        ), v as (
          select n.nspname||'.'||c.relname as signature,
            md5(pg_get_viewdef(c.oid)||'|'||coalesce(c.relacl::text,'<default>')||
              '|'||coalesce(c.reloptions::text,'')) as fingerprint
          from pg_class c join pg_namespace n on n.oid=c.relnamespace
          where n.nspname in ('atlas','public','ledger','reality','personal','local_intel')
            and c.relkind in ('v','m')
        ) select jsonb_build_object(
          'functions',(select jsonb_build_object('count',count(*),'digest',md5(string_agg(signature||':'||fingerprint,chr(10) order by signature))) from f),
          'triggers',(select jsonb_build_object('count',count(*),'digest',md5(string_agg(signature||':'||fingerprint,chr(10) order by signature))) from t),
          'views',(select jsonb_build_object('count',count(*),'digest',md5(string_agg(signature||':'||fingerprint,chr(10) order by signature))) from v))"""))
    source_boundary = unaffected_schema()
    check(all(x["count"] > 0 and x["digest"] for x in source_boundary.values()),
          "Unaffected schema fingerprint coverage missing")
    api, key = c1.local_status()
    check(bool(re.match(r"^http://127[.]0[.]0[.]1:[0-9]+(?:/|$)", api)), "Loopback signed HTTP only")
    sessions = {}
    for name, uid in base.setup_auth(args.db_url):
        token, claims = c1.sign_in(api, key, name)
        check(claims.get("sub") == uid and bool(claims.get("session_id")), "Distinct signed actor required")
        sid = ident(claims["session_id"])
        check(sql(f"select count(*) from auth.sessions where id='{sid}'::uuid and user_id='{uid}'::uuid") == "1",
              "Persisted local Auth session required")
        sessions[name] = token
    root, peer, outsider, noseat = (sessions[k] for k in ("owner", "worker", "outsider", "no-seat"))
    calls = []
    def rpc(token, name, data):
        return c1.rpc(api, key, name, data, token)
    def ok(token, name, data):
        status, out = rpc(token, name, data)
        check(status == 200 and isinstance(out, dict) and out.get("ok") is True,
              f"{name}: expected signed success; HTTP {status}, SQLSTATE {out.get('code') if isinstance(out, dict) else 'unknown'}")
        calls.append({"rpc": name, "receipt": out})
        return out
    def deny(token, name, data, codes=("42501",)):
        status, out = rpc(token, name, data)
        check(status >= 400 and status != 404 and isinstance(out, dict) and out.get("code") in codes,
              f"{name}: expected exact denial {codes}; HTTP {status}")
        calls.append({"rpc": name, "denied": out["code"], "status": status})
    def work_count():
        return int(sql(f"select count(*) from atlas.work_items where organization_id='{ORG}'::uuid"))
    def plans(work):
        return int(sql(f"select count(*) from atlas.work_execution_plans where work_item_id='{ident(work)}'::uuid"))
    def allocation_count(work):
        return int(sql(f"select count(*) from atlas.work_allocations where work_item_id='{ident(work)}'::uuid and state='active' and allocation_role='responsible'"))
    def history(work):
        return json.loads(sql(f"""select coalesce(jsonb_agg(jsonb_build_object(
          'kind',event_kind,'from',from_planned_service_date,'to',to_planned_service_date,
          'fromExposure',from_exposure_service_date,'toExposure',to_exposure_service_date,
          'actorMembership',actor_membership_id,'reason',reason,'metadata',metadata)
          order by created_at,id),'[]'::jsonb)
          from atlas.work_execution_plan_events where work_item_id='{ident(work)}'::uuid"""))
    def check_events(work, expected):
        rows = history(work)
        check([r["kind"] for r in rows] == expected, "Exact plan history transitions required: " + str(expected))
        return rows
    def plan_read(work, expected_id, allocation, day):
        work, expected_id, allocation = map(ident, (work, expected_id, allocation))
        check(sql(f"""select count(*) from atlas.work_execution_plans
          where id='{expected_id}'::uuid and work_item_id='{work}'::uuid
          and responsible_allocation_id='{allocation}'::uuid and assignee_membership_id is null
          and plan_state='active' and planned_service_date='{day}'::date
          and exposure_service_date='{day}'::date""") == "1", "Original plan, native Person allocation and date must match")
    carriers = ("atlas.tasks", "atlas.task_entries", "atlas.task_release_queue_items",
                "atlas.planned_work_occurrences", "atlas.worker_day_task_placements",
                "atlas.worker_day_task_placement_events", "atlas.work_execution_adapters")
    def carrier_snapshot():
        result = {}
        for relation in carriers:
            check(sql(f"select (to_regclass('{relation}') is not null)::text") == "true",
                  "Expected legacy carrier relation is missing: " + relation)
            result[relation] = sql(f"""select count(*)::text||':'||
                md5(coalesce(string_agg(to_jsonb(t)::text,chr(10) order by to_jsonb(t)::text),''))
                from {relation} t""")
        return result
    before = carrier_snapshot()
    # Fixed fictional dates and stable action IDs make the two independent
    # clone traces directly comparable, even across midnight.
    day1, day2, day3 = "2030-10-30", "2030-10-31", "2030-11-01"
    def action(label):
        return str(uuid.uuid5(uuid.NAMESPACE_URL, "atlas-five-entrance-clone-only:" + label))
    reason = "Synthetic exact ordinary Work date compatibility witness."
    def owner_date(work, day, ledger=LEDGER):
        return dict(p_work_item_id=work, p_ledger_id=ledger, p_service_date=day, p_reason=reason)
    def self_date(work, day):
        return dict(p_work_item_id=work, p_service_date=day, p_reason=reason)
    def assign(work, person, day):
        return dict(p_organization_id=ORG, p_ledger_id=LEDGER, p_work_item_id=work,
                    p_target_person_id=person, p_service_date=day, p_action_id=action(work), p_reason=reason)

    # Governor planning and the still-operative recipient governor restriction.
    for token in (peer, outsider, noseat):
        deny(token, OWNER_DATE, owner_date(SEEDED, day1))
        deny(token, SELF_DATE, self_date(SEEDED, day1))
    deny(root, OWNER_DATE, owner_date(SEEDED, day1, OTHER))
    check(plans(SEEDED) == 0 and not history(SEEDED), "Denial changed existing original")
    first = ok(root, OWNER_DATE, owner_date(SEEDED, day1))
    pid = ident(first["planId"])
    plan_read(SEEDED, pid, SEEDED_ALLOCATION, day1)
    same = ok(root, OWNER_DATE, owner_date(SEEDED, day1))
    check(same["planId"] == pid, "Existing governor same-day request changed plan identity")
    moved = ok(root, OWNER_DATE, owner_date(SEEDED, day2))
    check(moved["planId"] == pid, "Governor move replaced original plan")
    plan_read(SEEDED, pid, SEEDED_ALLOCATION, day2)
    cleared = ok(root, OWNER_DATE, owner_date(SEEDED, None))
    check(cleared["planId"] == pid and cleared["state"] == "unplanned", "Governor withdrawal changed original identity")
    events = check_events(SEEDED, ["planned", "planned", "rescheduled", "withdrawn"])
    check(events[0]["metadata"]["source"] == "native_person_owner_plan_v1"
          and events[0]["metadata"]["actorPersonId"] == OWNER
          and events[1]["from"] == day1 and events[1]["to"] == day1
          and events[2]["from"] == day1 and events[2]["to"] == day2
          and events[3]["metadata"]["source"] == "native_person_owner_unplan_v1",
          "Governor event provenance or date history changed")
    check(plans(SEEDED) == 1 and allocation_count(SEEDED) == 1, "Withdrawal erased responsibility or copied plan")

    # Decomposition assignment remains independently optional in date.
    own_request = assign(SELF_WORK, OWNER, None)
    deny(peer, ASSIGN, own_request)
    own = ok(root, ASSIGN, own_request)
    check(own.get("planId") is None and own.get("scheduleState") == "unscheduled" and
          plans(SELF_WORK) == 0 and not history(SELF_WORK), "Undated assignment created a plan")
    aid = ident(own["allocationId"])
    repeat = ok(root, ASSIGN, own_request)
    check(repeat["allocationId"] == aid and repeat["idempotent"] is True, "Assignment replay copied responsibility")
    # Same signed actor is both governor and exact responsible Person. This
    # is compatibility, NOT proof that an ordinary recipient can self-place.
    for token in (peer, outsider, noseat):
        deny(token, SELF_DATE, self_date(SELF_WORK, day1))
    own_first = ok(root, SELF_DATE, self_date(SELF_WORK, day1))
    self_pid = ident(own_first["planId"])
    plan_read(SELF_WORK, self_pid, aid, day1)
    idem = ok(root, SELF_DATE, self_date(SELF_WORK, day1))
    check(idem["planId"] == self_pid and idem.get("idempotent") is True and len(history(SELF_WORK)) == 1,
          "Self same-day retry created extra plan history")
    own_move = ok(root, SELF_DATE, self_date(SELF_WORK, day2))
    check(own_move["planId"] == self_pid, "Self move replaced plan")
    plan_read(SELF_WORK, self_pid, aid, day2)
    own_clear = ok(root, SELF_DATE, self_date(SELF_WORK, None))
    check(own_clear["state"] == "unplanned" and own_clear["planId"] == self_pid, "Self clear replaced plan")
    self_events = check_events(SELF_WORK, ["planned", "rescheduled", "withdrawn"])
    check(self_events[0]["metadata"]["source"] == "person_self_place_v1"
          and self_events[0]["metadata"]["actorPersonId"] == OWNER
          and self_events[1]["from"] == day1 and self_events[1]["to"] == day2
          and self_events[2]["metadata"]["source"] == "person_self_unplan_v1"
          and allocation_count(SELF_WORK) == 1, "Self event provenance or responsibility changed")

    dated_request = assign(OTHER_WORK, PEER, day1)
    other = ok(root, ASSIGN, dated_request)
    other_pid = ident(other["planId"])
    plan_read(OTHER_WORK, other_pid, other["allocationId"], day1)
    other_again = ok(root, ASSIGN, dated_request)
    check(other_again["idempotent"] is True and other_again["planId"] == other_pid and
          other_again["allocationId"] == other["allocationId"], "Dated original assignment replay copied plan")
    other_events = check_events(OTHER_WORK, ["planned"])
    check(other_events[0]["metadata"]["source"] == "original_subject_direct_assignment_v1"
          and other_events[0]["metadata"]["sourceActionId"] == dated_request["p_action_id"],
          "Decomposition event provenance changed")
    check(work_count() == 6, "Assignment or placement minted Work")

    # Existing root-only connected direct creation. Worker cannot create by
    # a mere seat (including spoofed editable JWT metadata).
    direct_request = dict(p_ledger_id=LEDGER, p_recipient_person_id=PEER,
        p_sentence="Synthetic direct Ledger compatibility original",
        p_execution_date=day1, p_source_action_id=action("direct"))
    deny(peer, DIRECT, {**direct_request, "p_recipient_person_id": OWNER})
    deny(outsider, DIRECT, direct_request)
    deny(noseat, DIRECT, direct_request)
    check(work_count() == 6, "Denied direct creation minted Work")
    direct = ok(root, DIRECT, direct_request)
    dw, dp = ident(direct["workItemId"]), ident(direct["planId"])
    plan_read(dw, dp, direct["allocationId"], day1)
    dr = ok(root, DIRECT, direct_request)
    check(dr["workItemId"] == dw and dr["planId"] == dp and dr["allocationId"] == direct["allocationId"],
          "Direct creation retry copied Work or plan")
    de = check_events(dw, ["planned"])[0]
    check(de["metadata"]["source"] == "ledger_connected_direct_assignment_v1"
          and de["metadata"]["actorPersonId"] == OWNER and work_count() == 7,
          "Direct creation event or original count changed")

    # Exercise the historically installed broad scope only as a compatibility
    # fixture, not a new universal consent rule. Actual worker signs acceptance.
    scope_args = dict(p_organization_id=ORG, p_ledger_id=LEDGER, p_worker_person_id=PEER,
        p_organization_unit_id=None, p_coverage_mode="ledger_all_work", p_operation_class=None,
        p_terms="Fictional standing scope solely for legacy Today compatibility proof.",
        p_valid_until=None)
    scope = ok(root, "propose_native_ledger_standing_scope_owner_self_api_v1", scope_args)
    sid = ident(scope["scopeId"])
    today_request = dict(p_organization_id=ORG, p_ledger_id=LEDGER, p_scope_id=sid,
        p_sentence="Synthetic Today compatibility original", p_execution_date=day1,
        p_due_date=day2, p_source_action_id=action("today"), p_atlas_verification=False)
    deny(root, TODAY, today_request, ("23514",))
    check(work_count() == 7, "Pending consent minted Work")
    consent = ok(peer, "respond_native_ledger_standing_scope_self_api_v1", dict(p_scope_id=sid,p_decision="accept"))
    check(consent.get("state") == "active" and consent.get("personConsentRecorded") is True, "Independent consent required")
    deny(peer, TODAY, today_request)
    deny(outsider, TODAY, today_request)
    deny(noseat, TODAY, today_request)
    deny(root, TODAY, {**today_request, "p_execution_date":day3}, ("22023",))
    check(work_count() == 7, "Denied Today creation minted Work")
    today = ok(root, TODAY, today_request)
    tw, tp = ident(today["workItemId"]), ident(today["planId"])
    ta = sql(f"select id from atlas.work_allocations where work_item_id='{tw}'::uuid and state='active' and allocation_role='responsible'")
    plan_read(tw, tp, ta, day1)
    tr = ok(root, TODAY, today_request)
    check(tr["workItemId"] == tw and tr["planId"] == tp and work_count() == 8, "Today retry copied Work or plan")
    te = check_events(tw, ["planned"])[0]
    check(te["metadata"]["source"] == "today_native_ledger_work_v1"
          and te["actorMembership"] is not None, "Today actor membership/event provenance changed")
    deny(root, OWNER_DATE, owner_date(tw, day3), ("23514",))
    plan_read(tw, tp, ta, day1)
    check_events(tw, ["planned"])
    check(carrier_snapshot() == before, "Native placement path changed legacy carrier rows")
    check(all(allocation_count(w) == 1 for w in (SEEDED, SELF_WORK, OTHER_WORK, dw, tw)),
          "More or less than one active responsible allocation")
    # Revoke only the synthetic existing root authority, no grants or new roles.
    sql(f"update atlas.principal_ledger_authorities set status='ended',ended_at=now() where id='{c1.ROOT_AUTHORITY}'::uuid")
    deny(root, OWNER_DATE, owner_date(SEEDED, day1))
    deny(root, SELF_DATE, self_date(SELF_WORK, day1))
    deny(root, DIRECT, {**direct_request,"p_source_action_id":action("revoked-direct")})
    check(work_count() == 8 and carrier_snapshot() == before, "Revocation denial mutated originals/carriers")
    # Compare complete semantic receipts, plan and event payloads across two
    # separately restored clones. Only independently generated identities
    # are normalized; never strip event reason, metadata, dates or state.
    labels = {pid: "seeded-plan", aid: "self-allocation", self_pid: "self-plan",
              ident(other["allocationId"]): "other-allocation", other_pid: "other-plan",
              dw: "direct-work", dp: "direct-plan", ident(direct["allocationId"]): "direct-allocation",
              sid: "scope", tw: "today-work", tp: "today-plan", ident(ta): "today-allocation"}
    def normalize(value):
        if isinstance(value, dict):
            return {k: normalize(v) for k, v in value.items()}
        if isinstance(value, list):
            return [normalize(v) for v in value]
        return labels.get(value, value) if isinstance(value, str) else value
    def plan_rows(work):
        return json.loads(sql(f"""select coalesce(jsonb_agg(jsonb_build_object(
          'id',id,'workItemId',work_item_id,'allocationId',responsible_allocation_id,
          'assigneeMembership',assignee_membership_id,'plannedBy',planned_by_membership_id,
          'state',plan_state,'first',first_planned_service_date,'planned',planned_service_date,
          'exposure',exposure_service_date,'rollovers',rollover_count,'reason',plan_reason,
          'metadata',metadata) order by created_at,id),'[]'::jsonb)
          from atlas.work_execution_plans where work_item_id='{ident(work)}'::uuid"""))
    check(unaffected_schema() == source_boundary, "Signed journey mutated unrelated source definitions")
    trace = normalize({
        "unaffectedSchema": source_boundary,
        "calls": calls,
        "originals": [{"work": w, "plans": plan_rows(w), "events": history(w),
                       "activeResponsibilityCount": allocation_count(w)}
                      for w in (SEEDED, SELF_WORK, OTHER_WORK, dw, tw)],
        "workCount": work_count(),
        "carrierRelations": sorted(before),
        "carrierRowsUnchangedWithinClone": True})
    Path(args.trace_output).parent.mkdir(parents=True, exist_ok=True)
    Path(args.trace_output).write_text(json.dumps(trace, sort_keys=True, indent=2) + "\n", encoding="utf-8")
    # Both independent variants must emit the same explicit semantic receipt.
    # This does not establish universal fit, capacity, ordinary self-placement,
    # household or membership cutover, or complete legacy retirement.
    receipt = "PASS native five-entrance mechanical compatibility: signed actor, exact allocation, place/move/withdraw, dated and undated assignment, creation/retry, consent, deadline, root revocation, plan history and legacy row invariance"
    Path(args.output).parent.mkdir(parents=True, exist_ok=True)
    Path(args.output).write_text(receipt + "\n", encoding="utf-8")
    print(receipt)

if __name__ == "__main__":
    main()
