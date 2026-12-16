#!/usr/bin/env python3
"""Disposable PG17 and genuine local GoTrue acceptance for held Ledger Work."""
import argparse
import base64
import hashlib
import importlib.util
import json
import os
import re
import subprocess
import tomllib
import uuid
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location(
    "atlas_work_signed", ROOT / "scripts/validate-atlas-work-prerequisite-signed-http.py"
)
signed = importlib.util.module_from_spec(spec)
spec.loader.exec_module(signed)
c1 = signed.c1

parser = argparse.ArgumentParser()
parser.add_argument("db_url")
parser.add_argument("--project-dir", required=True, type=Path,
                    help="Exact disposable local Supabase project directory")
parser.add_argument("--project-id", required=True,
                    help="Expected project_id in that project's config.toml")
args = parser.parse_args()
DB = args.db_url
PROJECT = args.project_dir.expanduser().resolve(strict=True)
config = PROJECT / "supabase" / "config.toml"
if not config.is_file():
    raise SystemExit("Exact disposable Supabase config.toml missing")
with config.open("rb") as stream:
    project_id = tomllib.load(stream).get("project_id")
if project_id != args.project_id:
    raise SystemExit("Disposable Supabase project_id mismatch")
if not re.fullmatch(r"postgresql://postgres:postgres@127[.]0[.]0[.]1:[0-9]+/postgres", DB):
    raise SystemExit("Refuse nonlocal database")
if any(os.getenv(k) for k in (
    "NOEL_CORE_DATABASE_URL", "DATABASE_URL", "SUPABASE_DB_URL",
    "SUPABASE_ACCESS_TOKEN", "SUPABASE_SERVICE_ROLE_KEY", "SUPABASE_SECRET_KEY"
)):
    raise SystemExit("Hosted credential environment forbidden")
local_status = subprocess.run(
    ["supabase", "--workdir", str(PROJECT), "status", "-o", "env"],
    cwd=PROJECT, capture_output=True, text=True
)
if local_status.returncode:
    raise SystemExit("Local Supabase status unavailable for verified project " + project_id)
status = dict(line.split("=", 1) for line in local_status.stdout.splitlines() if "=" in line)
if status.get("DB_URL", "").strip('"') != DB:
    raise SystemExit("Local Supabase project mismatch")
SERVICE = (status.get("SERVICE_ROLE_KEY") or status.get("SUPABASE_SERVICE_ROLE_KEY") or "").strip('"')
API = status.get("API_URL", "").strip('"').rstrip("/")
ANON = (status.get("ANON_KEY") or status.get("SUPABASE_ANON_KEY") or "").strip('"')
if not SERVICE or not ANON or not re.fullmatch(r"http://127[.]0[.]0[.]1:[0-9]+", API):
    raise SystemExit("Local Auth/REST stack unavailable")
print("PASS explicit disposable Supabase project and matching local database")

def check(value, message):
    if not value:
        raise AssertionError(message)

def sql(query):
    return c1.sql(DB, query)

def rpc(name, payload, token=None, service=False):
    return c1.request(API, SERVICE if service else ANON,
                      "/rest/v1/rpc/" + name, payload, SERVICE if service else token)

def ok(name, payload, token=None, service=False):
    code, value = rpc(name, payload, token, service)
    check(code == 200 and isinstance(value, dict),
          f"{name}: HTTP {code}, SQL {value.get('code') if isinstance(value, dict) else 'invalid'}"
          f", message {str(value.get('message'))[:160] if isinstance(value, dict) else ''}")
    return value

def denied(name, payload, token=None, service=False, codes=("42501",)):
    code, value = rpc(name, payload, token, service)
    check(code >= 400 and isinstance(value, dict) and value.get("code") in codes,
          f"{name}: expected denial {codes}, got HTTP {code}, "
          f"SQL {value.get('code') if isinstance(value, dict) else 'invalid'}, "
          f"message {str(value.get('message'))[:160] if isinstance(value, dict) else ''}")

OWNER = c1.OWNER
WORKER = c1.WORKER
OUTSIDER = c1.OUTSIDER
ORG = c1.ORG
LEDGER_A = c1.LEDGER_A
LEDGER_B = c1.LEDGER_B
OWNER_PERSON = "e5200000-0000-4000-8000-000000000101"
WORKER_PERSON = "e5200000-0000-4000-8000-000000000102"
OWNER_PRINCIPAL = "e5200000-0000-4000-8000-000000000111"

check(sql("select count(*) from atlas.agent_command_definitions "
          "where command_key like 'ledger.work.%'") == "6", "Six fixed commands required")
signed.setup_auth(DB)
sql(f"""
 INSERT INTO atlas.personal_atlas_access_grants(principal_id,grant_kind,basis)
 VALUES('{OWNER_PRINCIPAL}'::uuid,'disposable_test','{{"cloneOnly":true}}');
 INSERT INTO atlas.delegated_agent_carriers(stable_key,display_name,carrier_kind,provider_key,metadata)
 VALUES('chatgpt_atlas_private','Fictional Ledger Work carrier','ai_agent','openai',
 jsonb_build_object('pluginId','plugin_asdk_app_sites_4c5c75d7fb808191a0f80e42ba2ce6e1',
 'ownerPrincipalId','{OWNER_PRINCIPAL}'));
 INSERT INTO atlas.work_result_contract_policies(
  contract_key,source_domain,acceptance_mode,active,description)
 VALUES('ordinary_company_work_worker_attestation_v1','organization',
  'worker_attestation',true,'Fictional responsible Person attests completion');
 NOTIFY pgrst,'reload schema';
""")
sessions = {}
for name, user in (("owner", OWNER), ("worker", WORKER),
                   ("outsider", OUTSIDER), ("no-seat", c1.NO_SEAT)):
    token, claims = c1.sign_in(API, ANON, name)
    check(claims.get("sub") == user and claims.get("session_id"),
          f"{name}: genuine signed identity")
    check(sql("select count(*) from auth.sessions where id="
              f"'{claims['session_id']}'::uuid and user_id='{user}'::uuid") == "1",
          f"{name}: persisted signed session")
    sessions[name] = token
print("PASS four distinct genuinely signed fictional Atlas actors")

anchor = ok("shared_atlas_operational_connection_enroll_self_v1",
            {}, sessions["owner"])["authorizationId"]
raw_token = base64.urlsafe_b64encode(os.urandom(32)).decode().rstrip("=")
digest = hashlib.sha256(raw_token.encode()).hexdigest()
ok("shared_atlas_operational_connection_issue_service_v1",
   {"p_authorization": anchor, "p_token_hash": digest}, service=True)
check(sql("select count(*) from atlas.delegated_agent_credentials") == "1",
      "One reused operational credential")
print("PASS exact existing carrier and operational anchor")

private_before = ok("shared_atlas_operational_extensions_status_self_v2",
                    {}, sessions["owner"])
def check_private_isolation():
    check(ok("shared_atlas_operational_extensions_status_self_v2",
             {}, sessions["owner"]) == private_before,
          "Ledger grants must not change any personal extension status")
    check(ok("shared_atlas_operational_connection_context_service_v1",
             {"p_token_hash": digest}, service=True)["state"] == "ready",
          "Ledger grants must preserve the existing operational anchor")

base = {"p_token_hash": digest, "p_organization_id": ORG, "p_ledger_id": LEDGER_A}
denied("shared_atlas_ledger_work_people_service_v1",
       {**base, "p_limit": 100, "p_after_person_id": None}, service=True)
for name in ("worker", "outsider", "no-seat"):
    denied("shared_atlas_ledger_work_enroll_self_v1",
           {"p_ledger_id": LEDGER_A}, sessions[name])
denied("shared_atlas_ledger_work_enroll_self_v1",
       {"p_ledger_id": LEDGER_B}, sessions["owner"])
def ledger_status():
    result = ok("shared_atlas_ledger_work_status_self_v1", {}, sessions["owner"])
    check(result["contractVersion"] == "atlas_ledger_work_status_v1", "Signed Ledger settings contract")
    return {x["ledgerId"]: x for x in result["items"]}

initial_status = ledger_status()
check(initial_status[LEDGER_A]["state"] == "not_authorized"
      and initial_status[LEDGER_A]["eligible"] and LEDGER_B not in initial_status,
      "Signed settings disclose only current eligible Ledger before enrollment")
for name in ("worker", "outsider", "no-seat"):
    denied("shared_atlas_ledger_work_status_self_v1", {}, sessions[name])
denied("shared_atlas_ledger_work_status_self_v1", {}, service=True)
grant = ok("shared_atlas_ledger_work_enroll_self_v1",
           {"p_ledger_id": LEDGER_A}, sessions["owner"])["authorizationId"]
check(ok("shared_atlas_ledger_work_enroll_self_v1",
         {"p_ledger_id": LEDGER_A}, sessions["owner"])["authorizationId"] == grant,
      "Signed exact Ledger enrollment idempotency")
check(sql("select count(*) from atlas.delegated_agent_credentials") == "1",
      "No Ledger-specific credential")
check(ledger_status()[LEDGER_A]["state"] == "authorized"
      and ledger_status()[LEDGER_A]["authorizationIds"] == [grant],
      "Signed settings exact enrollment readback")
check_private_isolation()
print("PASS independently signed exact Ledger grant and cross-Ledger denial")

ledgers = ok("shared_atlas_ledger_work_ledgers_service_v1",
             {"p_token_hash": digest}, service=True)
check([x["ledgerId"] for x in ledgers["items"]] == [LEDGER_A],
      "Discovery must include only exact authorized Ledger")
people = ok("shared_atlas_ledger_work_people_service_v1",
            {**base, "p_limit": 100, "p_after_person_id": None}, service=True)
check({x["personId"] for x in people["items"]} == {OWNER_PERSON, WORKER_PERSON},
      "Connected Person discovery must match exact Ledger seats")
denied("shared_atlas_ledger_work_people_service_v1",
       {**base, "p_ledger_id": LEDGER_B,
        "p_limit": 100, "p_after_person_id": None}, service=True)
p1 = ok("shared_atlas_ledger_work_people_service_v1",
        {**base, "p_limit": 1, "p_after_person_id": None}, service=True)
check(p1["hasMore"] and p1["nextPersonId"] == p1["items"][0]["personId"],
      "First Person page has exact cursor")
p2 = ok("shared_atlas_ledger_work_people_service_v1",
        {**base, "p_limit": 1, "p_after_person_id": p1["nextPersonId"]}, service=True)
check(not p2["hasMore"] and p2["nextPersonId"] is None
      and p1["items"] + p2["items"] == people["items"], "Exact Person pagination")
print("PASS delegated Ledger and Person discovery")

def create(request_id=None, recipient=WORKER_PERSON, sentence="Fictional bartop delivery inquiry",
           day=None, details=None):
    return {**base, "p_sentence": sentence, "p_recipient_person_id": recipient,
            "p_execution_date": day, "p_source_action_id": request_id or str(uuid.uuid4()),
            "p_details": details}

first_request = create(details="Synthetic acceptance only")
first = ok("shared_atlas_ledger_work_create_service_v1", first_request, service=True)
check(first["oneCanonicalWorkIdentity"] is True and
      first["responsiblePersonId"] == WORKER_PERSON and
      first["executionDate"] is None and first["planId"] is None,
      "Undated original and responsibility")
work_id = first["workItemId"]
check(ok("shared_atlas_ledger_work_create_service_v1",
         first_request, service=True)["workItemId"] == work_id,
      "Idempotent retry must retain original Work")
print("PASS first fictional delegated original and idempotent retry", work_id)

denied("shared_atlas_ledger_work_create_service_v1",
       {**first_request, "p_sentence": "Conflicting fictional sentence"},
       service=True, codes=("23505",))
denied("shared_atlas_ledger_work_create_service_v1",
       create(recipient="e5200000-0000-4000-8000-000000000103"),
       service=True)
denied("shared_atlas_ledger_work_create_service_v1",
       {**create(), "p_ledger_id": LEDGER_B}, service=True)
denied("shared_atlas_ledger_work_create_service_v1",
       {**create(), "p_organization_id": str(uuid.uuid4())}, service=True)
check(sql("select count(*) from atlas.work_items") == "1",
      "Denied creates must roll back all originals")
check(sql("select count(*) from atlas.task_entries") == "0",
      "Ledger Work must not create a personal Task")
print("PASS conflicting retry, denied recipient and context, atomic rollback")

read = ok("shared_atlas_ledger_work_read_service_v1",
          {**base, "p_work_item_id": work_id}, service=True)
check(read["workItemId"] == work_id and read["allocationId"] == first["allocationId"]
      and read["executionDate"] is None and read["instructions"] == first_request["p_details"],
      "Exact original readback and no inferred date")
listed = ok("shared_atlas_ledger_work_list_service_v1",
            {**base, "p_limit": 100, "p_after_work_item_id": None}, service=True)
check(listed["contractVersion"] == "atlas_ledger_work_list_v1"
      and any(x["workItemId"] == work_id for x in listed["items"]),
      "Native accountability list must contain original")
denied("shared_atlas_ledger_work_read_service_v1",
       {**base, "p_work_item_id": str(uuid.uuid4())}, service=True)
denied("shared_atlas_ledger_work_read_service_v1",
       {**base, "p_ledger_id": LEDGER_B, "p_work_item_id": work_id}, service=True)
worker = sessions["worker"]
recipient = ok("connected_person_my_work_self_api_v2",
               {"p_limit": 100, "p_after_allocation_id": None}, worker)
check(work_id in str(recipient["items"]), "Recipient's signed native Work readback")
print("PASS exact read, accountability and signed recipient visibility")

change_id = str(uuid.uuid4())
change = {**base, "p_work_item_id": work_id,
          "p_expected_allocation_id": first["allocationId"],
          "p_target_person_id": OWNER_PERSON,
          "p_reason": "Fictional reassignment proof",
          "p_source_action_id": change_id}
revised = ok("shared_atlas_ledger_work_reassign_service_v1", change, service=True)
check(revised["workItemId"] == work_id and revised["previousAllocationId"] == first["allocationId"]
      and revised["newAllocationId"] != first["allocationId"]
      and revised["originalWorkPreserved"] is True, "Original Work and allocation history")
check(ok("shared_atlas_ledger_work_reassign_service_v1",
         change, service=True)["newAllocationId"] == revised["newAllocationId"],
      "Reassignment retry must preserve allocation")
denied("shared_atlas_ledger_work_reassign_service_v1",
       {**change, "p_source_action_id": str(uuid.uuid4())},
       service=True, codes=("40001",))
check(sql(f"select count(*) from atlas.work_allocations where work_item_id='{work_id}'::uuid") == "2",
      "Exactly two historical allocations after one reassignment")
check(sql(f"select count(*) from atlas.work_items where id='{work_id}'::uuid") == "1",
      "Original Work was never replaced")
print("PASS allocation CAS, idempotent reassignment and history")

race = {**change, "p_expected_allocation_id": revised["newAllocationId"],
        "p_target_person_id": WORKER_PERSON}
with ThreadPoolExecutor(max_workers=2) as pool:
    results = list(pool.map(lambda request_id: rpc(
        "shared_atlas_ledger_work_reassign_service_v1",
        {**race, "p_source_action_id": request_id}, service=True),
        (str(uuid.uuid4()), str(uuid.uuid4()))))
check(sorted(v.get("code", "ok") for _, v in results) == ["40001", "ok"],
      "Concurrent stale allocation must have exactly one winner")
check(sql(f"select count(*) from atlas.work_allocations where work_item_id='{work_id}'::uuid") == "3",
      "Concurrent race must add exactly one allocation")
print("PASS concurrent expected allocation serialization")

dated_request = create(sentence="Fictional dated equipment pickup", day="2030-11-04")
dated = ok("shared_atlas_ledger_work_create_service_v1", dated_request, service=True)
check(dated["workItemId"] != work_id and dated["planId"]
      and dated["executionDate"] == "2030-11-04" and dated["oneCanonicalWorkIdentity"] is True,
      "Dated native direct assignment")
dated_read = ok("shared_atlas_ledger_work_read_service_v1",
                {**base, "p_work_item_id": dated["workItemId"]}, service=True)
check(dated_read["planId"] == dated["planId"]
      and dated_read["responsiblePersonId"] == WORKER_PERSON,
      "Dated original readback")
check(ok("shared_atlas_ledger_work_create_service_v1",
         dated_request, service=True)["workItemId"] == dated["workItemId"],
      "Dated idempotent replay")
w1 = ok("shared_atlas_ledger_work_list_service_v1",
        {**base, "p_limit": 1, "p_after_work_item_id": None}, service=True)
check(w1["hasMore"] and w1["nextAfterWorkItemId"] == w1["items"][0]["workItemId"],
      "First Work page has exact cursor")
w2 = ok("shared_atlas_ledger_work_list_service_v1",
        {**base, "p_limit": 1, "p_after_work_item_id": w1["nextAfterWorkItemId"]}, service=True)
check(not w2["hasMore"] and w2["nextAfterWorkItemId"] is None
      and {x["workItemId"] for x in w1["items"]+w2["items"]} == {work_id, dated["workItemId"]},
      "Exact Work pagination")
print("PASS optional dated Work, original plan and retry")

atlas_http = ROOT.parent / "atlas" / "tests" / "ledger-work-local-http.mjs"
http_env = {**os.environ,
            "ATLAS_ACCEPT_API": API, "ATLAS_ACCEPT_DB": DB,
            "ATLAS_ACCEPT_PROJECT_DIR": str(PROJECT),
            "ATLAS_ACCEPT_PROJECT_ID": project_id,
            "ATLAS_ACCEPT_BEARER": raw_token, "ATLAS_ACCEPT_ORG": ORG,
            "ATLAS_ACCEPT_LEDGER": LEDGER_A,
            "ATLAS_ACCEPT_OWNER": OWNER_PERSON,
            "ATLAS_ACCEPT_WORKER": WORKER_PERSON,
            "ATLAS_ACCEPT_WORKER_JWT": sessions["worker"],
            "ATLAS_ACCEPT_ANON": ANON}
subprocess.run(["/Users/Cherith2/.nvm/versions/node/v22.22.2/bin/node", str(atlas_http)],
               check=True, env=http_env)

# Add a second independent root only after proving cross-Ledger denial.
sql(f"""insert into atlas.principal_ledger_authorities(
 id,principal_id,ledger_id,authority_kind,status,basis)
 values('{uuid.uuid4()}','{OWNER_PRINCIPAL}','{LEDGER_B}',
 'root_governing','active','fictional_second_ledger_acceptance')""")
second = ok("shared_atlas_ledger_work_enroll_self_v1",
            {"p_ledger_id": LEDGER_B}, sessions["owner"])["authorizationId"]
check(second != grant and
      {x["ledgerId"] for x in ok("shared_atlas_ledger_work_ledgers_service_v1",
                                {"p_token_hash": digest}, service=True)["items"]}
      == {LEDGER_A, LEDGER_B}, "Independent grants in two exact Ledgers")
check_private_isolation()
denied("shared_atlas_ledger_work_read_service_v1",
       {**base, "p_ledger_id": LEDGER_B, "p_work_item_id": work_id}, service=True)
ok("shared_atlas_ledger_work_revoke_self_v1",
   {"p_authorization_id": second}, sessions["owner"])
check([x["ledgerId"] for x in ok("shared_atlas_ledger_work_ledgers_service_v1",
                                 {"p_token_hash": digest}, service=True)["items"]]
      == [LEDGER_A], "Revoking B must preserve A")
check(ledger_status()[LEDGER_A]["authorizationIds"] == [grant]
      and ledger_status()[LEDGER_B]["state"] == "not_authorized",
      "Signed settings preserve independent grant after revocation")
check_private_isolation()
print("PASS separate exact-Ledger grants, cross-Ledger read denial and revocation")

sql("update ledger.seats set seat_state='paused' where id="
    "'e5200000-0000-4000-8000-000000000501'::uuid")
denied("shared_atlas_ledger_work_people_service_v1",
       {**base, "p_limit": 100, "p_after_person_id": None}, service=True)
sql("update ledger.seats set seat_state='active' where id="
    "'e5200000-0000-4000-8000-000000000501'::uuid")
check(ok("shared_atlas_ledger_work_people_service_v1",
         {**base, "p_limit": 100, "p_after_person_id": None}, service=True)["ok"] is True,
      "Restored current seat must restore exact scope")
sql("update atlas.principal_ledger_authorities set status='ended',ended_at=now() where id="
    "'e5200000-0000-4000-8000-000000000601'::uuid")
denied("shared_atlas_ledger_work_people_service_v1",
       {**base, "p_limit": 100, "p_after_person_id": None}, service=True)
lost = ledger_status()[LEDGER_A]
check(lost["state"] == "unavailable" and not lost["eligible"]
      and lost["ledgerName"] is None and lost["organizationId"] is None
      and lost["authorizationIds"] == [grant],
      "Lost governing authority hides Ledger details but preserves exact revocation reference")
print("PASS live seat and exact governing root revocation")

ok("shared_atlas_ledger_work_revoke_self_v1",
   {"p_authorization_id": grant}, sessions["owner"])
denied("shared_atlas_ledger_work_people_service_v1",
       {**base, "p_limit": 100, "p_after_person_id": None}, service=True)
denied("shared_atlas_ledger_work_create_service_v1", create(), service=True)
check(ok("shared_atlas_operational_connection_context_service_v1",
         {"p_token_hash": digest}, service=True)["state"] == "ready",
      "Revoked Ledger grant must leave operational anchor intact")
check_private_isolation()
ok("shared_atlas_operational_connection_revoke_self_v1",
   {"p_authorization": anchor}, sessions["owner"])
status_code, unavailable = rpc("shared_atlas_operational_connection_context_service_v1",
                               {"p_token_hash": digest}, service=True)
check(status_code == 200 and unavailable is None,
      "Revoked anchor credential must return the native null admission receipt")
denied("shared_atlas_ledger_work_create_service_v1", create(), service=True)
check(LEDGER_A not in ledger_status(), "Revoked and ineligible grant no longer disclosed")
print("PASS grant revocation, anchor isolation and credential revocation")

check(sql("select count(*) from atlas.task_entries") == "0",
      "No personal Task writes across full lifecycle")
print("PASS fictional signed database and REST Ledger Work acceptance")
