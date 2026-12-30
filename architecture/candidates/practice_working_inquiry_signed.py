#!/usr/bin/env python3
"""Exact combined Practice reference + working-inquiry signed witness.
Only the existing protected disposable clone may supply this program with its
two reviewed candidate SQL sources and the existing fictional C1 fixture.
No mock auth, real person, live database, service key, or publication is used.
"""
import argparse
import copy
import importlib.util
import re
import subprocess
import threading
import uuid
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location(
    "work_auth", ROOT / "scripts/validate-atlas-work-prerequisite-signed-http.py")
w = importlib.util.module_from_spec(spec)
spec.loader.exec_module(w)
check = w.check
RPC = "practice_working_inquiry_self_v1"
REF = "practice_reference_self_v1"
UNAVAILABLE = {"status": "unavailable"}
CONFLICT = {"status": "conflict"}
REF_UNAVAILABLE = {"contractVersion": "practice-reference-v1", "status": "unavailable"}
R1 = "00000000-0000-4000-8000-000000000021"
R2 = "00000000-0000-4000-8000-000000000022"
A = "00000000-0000-4000-8000-000000000031"
B = "00000000-0000-4000-8000-000000000032"
SECOND_PERSON = "e5200000-0000-4000-8000-000000000103"
REF_TABLES = ("memberships", "revisions", "nodes", "edges", "pathways", "destinations")
PASS = "PASS Practice combined signed working-inquiry clone checks only. No runtime admission."

SEED = """
begin;
insert into practice_reference.revisions(revision_id,root_id) values
 ('00000000-0000-4000-8000-000000000021','root'),
 ('00000000-0000-4000-8000-000000000022','root');
insert into practice_reference.nodes(revision_id,id,label,description)
select '00000000-0000-4000-8000-000000000021'::uuid,id,label,description from (values
 ('root','Fictional chart',null),('term:a','Fixture concern A',null),
 ('term:b','Fixture concern B',null),('term:c','Fixture stepping stone',null),
 ('action:address','Fixture modalities',null),('action:modality_1','Fixture action',null),
 ('operation:modality_1','Fixture operation',null),
 ('application:modality_1-a','Fixture application',null),
 ('scripture:fixture','Fixture passage','Fictional reference body')
) v(id,label,description);
insert into practice_reference.nodes(revision_id,id,label) values
 ('00000000-0000-4000-8000-000000000022','root','New fictional chart');
insert into practice_reference.edges values
 ('00000000-0000-4000-8000-000000000021','root','term:a',0),
 ('00000000-0000-4000-8000-000000000021','root','term:b',1),
 ('00000000-0000-4000-8000-000000000021','root','term:c',2),
 ('00000000-0000-4000-8000-000000000021','action:address','action:modality_1',0),
 ('00000000-0000-4000-8000-000000000021','action:modality_1','operation:modality_1',0),
 ('00000000-0000-4000-8000-000000000021','operation:modality_1','application:modality_1-a',0);
update practice_reference.revisions set approved_at=now(),approval_receipt='fictional fixture',is_current=true
 where revision_id='00000000-0000-4000-8000-000000000021';
commit;
"""

DOC = {
    "model": {"active": True, "cursor": 3, "next": 4, "nextGroup": 2,
        "visits": [
            {"id": 1, "parent": None, "groupId": None, "conceptId": "term:a", "path": ["root", "term:a"], "selected": True, "thread": 0},
            {"id": 2, "parent": None, "groupId": None, "conceptId": "term:b", "path": ["term:b"], "selected": True, "thread": 1},
            {"id": 3, "parent": None, "groupId": 1, "conceptId": "term:c", "path": ["term:c"], "selected": True, "thread": 1},
        ],
        "groups": [{"id": 1, "members": [1, 2], "targetId": 3, "actions": [{
            "conceptId": "action:modality_1", "completed": True,
            "applicationPath": ["action:modality_1", "operation:modality_1", "application:modality_1-a"],
            "references": ["scripture:fixture"], "completion": {"kind": "read_aloud", "referenceId": "scripture:fixture"}
        }], "rechecks": {"group": "undetermined", "1": "unresolved"}}]},
    "annotations": {"1": {"observation": "Fictional report", "observationSource": "Person reported"}},
    "displayOrders": {"[null,null]": [2, 1]},
}


def run(db):
    check(re.fullmatch(r"postgres(?:ql)?://[^@/?#]+@127[.]0[.]0[.]1:[0-9]+/postgres", db),
          "Disposable local clone required")
    env = subprocess.check_output(["supabase", "status", "-o", "env"], text=True)
    check([s[7:].strip('"') for s in env.splitlines() if s.startswith("DB_URL=")] == [db],
          "Local stack mismatch")
    api, key = w.c1.local_status()
    check(re.fullmatch(r"http://(?:localhost|127[.]0[.]0[.]1):[0-9]+", api), "Local API only")

    def sql(q):
        return w.sql(db, q)

    def working_snapshot():
        return sql("select coalesce(jsonb_agg(to_jsonb(t) order by t.id),'[]') from practice.portal_working_inquiries t")

    def reference_snapshot():
        return [sql(f"select coalesce(jsonb_agg(to_jsonb(t) order by to_jsonb(t)), '[]') from practice_reference.{table} t")
                for table in REF_TABLES]

    expected = ",".join(f"e5200000-0000-4000-8000-{i:012d}" for i in range(1, 6))
    check(sql("select string_agg(id::text, ',' order by id) from auth.users") == expected,
          "Exact fictional C1 users required")
    check(reference_snapshot() == ["[]"] * len(REF_TABLES) and working_snapshot() == "[]",
          "Fresh combined Practice clone required")
    check(sql("""select count(*) from (select r.role, p.privilege
      from unnest(array['anon','authenticated','service_role']) r(role)
      cross join unnest(array['SELECT','INSERT','UPDATE','DELETE','TRUNCATE','REFERENCES','TRIGGER']) p(privilege)
      where has_table_privilege(r.role,'practice.portal_working_inquiries',p.privilege)) q""") == "0",
          "Direct table grant exposed")
    check(sql("""select count(*) from unnest(array['anon','service_role']) r(role)
      where has_function_privilege(r.role,'public.practice_working_inquiry_self_v1(text,uuid,bigint,uuid,jsonb)','execute')""") == "0",
          "Unexpected execution grant")

    tokens, sessions = {}, {}
    for name, uid in w.setup_auth(db):
        token, claims = w.c1.sign_in(api, key, name)
        check(claims.get("sub") == uid and claims.get("session_id"), "Signed actor mismatch")
        tokens[name], sessions[name] = token, str(uuid.UUID(claims["session_id"]))
        check(sql(f"select count(*) from auth.sessions where id='{sessions[name]}' and user_id='{uid}'") == "1",
              "Local signed session missing")
    tokens["owner2"], claims = w.c1.sign_in(api, key, "owner")
    sessions["owner2"] = str(uuid.UUID(claims["session_id"]))
    check(claims.get("sub") == w.c1.OWNER and sessions["owner2"] != sessions["owner"],
          "Distinct second signed owner session required")
    check(sql(f"select count(*) from auth.sessions where user_id='{w.c1.OWNER}' and id in ('{sessions['owner']}','{sessions['owner2']}')") == "2",
          "Two active local owner sessions required")
    print("PASS genuine independent local signed sessions")

    def call(actor, operation, iid=None, version=None, request=None, body=None):
        args = {"operation": operation}
        if iid is not None: args["inquiry_id"] = iid
        if version is not None: args["expected_version"] = version
        if request is not None: args["request_id"] = request
        if body is not None: args["body"] = body
        return w.rpc(api, key, tokens.get(actor), RPC, args)

    def read_ref(actor):
        return w.rpc(api, key, tokens.get(actor), REF, {})

    def available(result, **fields):
        status, obj = result
        check(status == 200 and isinstance(obj, dict) and obj.get("status") == "available",
              "Expected signed available receipt")
        check(all(obj.get(k) == v for k, v in fields.items()), "Signed receipt mismatch")
        return obj

    def rejected(result, code):
        status, obj = result
        check(status >= 400 and isinstance(obj, dict) and obj.get("code") == code,
              "Expected exact source rejection")

    def request_id():
        return str(uuid.uuid4())

    check(call(None, "list")[0] in (401, 403), "Anonymous working inquiry read")
    check(call(None, "create", A, request=request_id(), body={"mode":"fictional","revisionId":R1})[0] in (401,403),
          "Anonymous working inquiry write")
    check(call("owner", "list") == (200, UNAVAILABLE), "Unlisted owner could read")
    for actor in ("worker", "outsider", "no-seat"):
        check(call(actor, "list") == (200, UNAVAILABLE), "Unlisted signed actor could read")
        check(call(actor, "create", A, request=request_id(), body={"mode":"fictional","revisionId":R1}) == (200, UNAVAILABLE),
              "Unlisted signed actor could create")
    sql(f"insert into practice_reference.memberships(auth_user_id,person_id) values "
        f"('{w.c1.OWNER}','{w.ROOT_PERSON}'),('{w.c1.OUTSIDER}','{SECOND_PERSON}')")
    check(read_ref("owner") == (200, REF_UNAVAILABLE) and read_ref("outsider") == (200, REF_UNAVAILABLE),
          "No approved publication")
    sql(SEED)
    for actor in ("worker", "no-seat"):
        check(read_ref(actor) == (200, REF_UNAVAILABLE), "Nonmember publication disclosure")
        check(call(actor,"create",A,request=request_id(),body={"mode":"fictional","revisionId":R1}) == (200,UNAVAILABLE),
              "Nonmember working write")
    packet = available(read_ref("owner"), revisionId=R1, rootId="root")
    check(available(read_ref("outsider"), revisionId=R1, rootId="root") == packet,
          "Shared reference should have the same approved edition")
    check({n["id"] for n in packet["nodes"]} == {"root","term:a","term:b","term:c","action:address",
          "action:modality_1","operation:modality_1","application:modality_1-a","scripture:fixture"},
          "Unexpected publication node set")
    check(available(call("owner","list"),items=[]) and available(call("outsider","list"),items=[]),
          "Admitted lists not initially empty")
    reference_before = reference_snapshot()
    create = {"mode":"fictional","revisionId":R1,"subjectLabel":None}
    wrong = dict(create, subjectLabel="not fictional")
    rejected(call("owner","create",A,request=request_id(),body=wrong), "22023")
    req = request_id()
    ca = available(call("owner","create",A,request=req,body=create),id=A,version=1,state="active",revisionId=R1,reference=packet)
    check(call("owner2","create",A,request=req,body=create) == (200,ca), "Create replay receipt changed")
    cb = available(call("outsider","create",B,request=request_id(),body=create),id=B,version=1,state="active",reference=packet)
    before = working_snapshot()
    for iid, actor in ((A,"outsider"),(B,"owner")):
        check(call(actor,"read",iid) == (200,UNAVAILABLE), "Cross-owner read")
        check(call(actor,"save",iid,1,request_id(),DOC) == (200,UNAVAILABLE), "Cross-owner save")
        check(call(actor,"discard",iid,1,request_id()) == (200,UNAVAILABLE), "Cross-owner discard")
        check(call(actor,"create",iid,request=request_id(),body=create) == (200,UNAVAILABLE), "Cross-owner create collision")
    check(working_snapshot() == before, "Denied cross-owner action changed storage")
    rejected(w.rpc(api,key,tokens["owner"],RPC,{"operation":"list","owner_auth_user_id":w.c1.OUTSIDER}),"PGRST202")
    for actor, iid in (("owner",A),("outsider",B)):
        listing = available(call(actor,"list"))
        check([x["id"] for x in listing["items"]] == [iid], "Private listing escaped owner")
        check(set(listing["items"][0]) == {"id","mode","subjectLabel","state","version","updatedAt"}, "Listing disclosed extra fields")
    print("PASS signed admission, immutable reference and independent practitioner custody")

    bad = copy.deepcopy(DOC)
    bad["model"]["visits"][2]["groupId"] = 99
    rejected(call("owner","save",A,1,request_id(),bad),"22023")
    left, right = copy.deepcopy(DOC), copy.deepcopy(DOC)
    left["model"]["groups"][0]["actions"][0]["note"] = "First fictional writing"
    right["model"]["groups"][0]["actions"][0]["note"] = "Second fictional writing"
    candidates = [("owner",request_id(),left),("owner2",request_id(),right)]
    def submit(c):
        actor, rid, doc = c
        return call(actor,"save",A,1,rid,doc)
    barrier = threading.Barrier(2, timeout=10)
    def race_submit(c):
        barrier.wait()
        return submit(c)
    with ThreadPoolExecutor(max_workers=2) as pool:
        responses = list(pool.map(race_submit,candidates))
    check(sum(r == (200,CONFLICT) for r in responses) == 1, "Concurrent stale save not rejected")
    winners = [i for i,r in enumerate(responses) if r[0]==200 and r[1].get("status")=="available"]
    check(len(winners)==1, "Expected one signed concurrent writer")
    win = winners[0]
    actor, rid, doc = candidates[win]
    receipt = available(responses[win],version=2,document=doc,state="active")
    check(submit(candidates[win]) == (200,receipt), "Same-request retry changed receipt")
    check(call("owner","save",A,1,request_id(),doc)==(200,CONFLICT), "Stale version accepted")
    bad = copy.deepcopy(doc)
    bad["model"]["groups"][0]["actions"] = []
    bad["model"]["groups"][0]["rechecks"] = {}
    rejected(call("owner","save",A,2,request_id(),bad),"55000")
    check(available(call("owner2","read",A),version=2,document=doc,reference=packet), "Loss of performed action")
    pause_id = request_id()
    paused = available(call("owner","pause",A,2,pause_id),version=3,state="paused",document=doc)
    check(call("owner2","pause",A,2,pause_id)==(200,paused), "Pause retry changed receipt")
    check(call("owner","save",A,3,request_id(),doc)==(200,CONFLICT), "Paused write accepted")
    check(reference_snapshot()==reference_before, "Inquiry actions altered shared reference")
    sql(f"begin; update practice_reference.revisions set is_current=false where revision_id='{R1}'; "
        f"update practice_reference.revisions set is_current=true,approved_at=now(),approval_receipt='fictional new edition' where revision_id='{R2}'; commit;")
    available(read_ref("owner"),revisionId=R2)
    available(call("owner2","resume",A,3,request_id()),version=4,state="active",reference=packet,document=doc)
    available(call("owner","discard",A,4,request_id()),version=5,state="discarded",document=doc)
    check(call("owner","save",A,5,request_id(),doc)==(200,CONFLICT), "Final inquiry mutated")
    available(call("outsider","conclude",B,1,request_id()),version=2,state="concluded",document=cb["document"])
    print("PASS competing signed sessions, idempotency, pause and pinned resume, final states")

    stable = working_snapshot()
    sql(f"update practice_reference.memberships set revoked_at=now() where auth_user_id='{w.c1.OWNER}'")
    check(call("owner","list")== (200,UNAVAILABLE) and call("owner2","read",A)==(200,UNAVAILABLE),
          "Revoked membership still disclosed records")
    check(call("owner","create",A,request=request_id(),body=create)==(200,UNAVAILABLE),"Revoked write")
    check(read_ref("owner")== (200,REF_UNAVAILABLE),"Revoked publication")
    available(call("outsider","read",B),state="concluded")
    sql(f"update practice_reference.memberships set revoked_at=null where auth_user_id='{w.c1.OWNER}'")
    available(call("owner","read",A),state="discarded",document=doc,reference=packet)
    binding = f"auth_user_id='{w.c1.OWNER}' and person_entity_id='{w.ROOT_PERSON}'"
    def change_one(q):
        check(sql(f"with changed as ({q} returning 1) select count(*) from changed")=="1",
              "Expected one fictional authority change")
    change_one(f"update reality.auth_person_bindings set binding_state='retired',retired_at=now() where {binding} and binding_state='active' and retired_at is null")
    check(call("owner","read",A)==(200,UNAVAILABLE),"Retired Person binding disclosed inquiry")
    change_one(f"update reality.auth_person_bindings set binding_state='active',retired_at=null where {binding} and binding_state='retired'")
    available(call("owner","read",A),state="discarded")
    sid = f"id='{sessions['owner']}' and user_id='{w.c1.OWNER}'"
    change_one(f"update auth.sessions set not_after=now()-interval '1 second' where {sid}")
    w.deny(api,key,tokens["owner"],RPC,{"operation":"read","inquiry_id":A},"expired signed inquiry")
    change_one(f"update auth.sessions set not_after=now()+interval '1 minute' where {sid}")
    available(call("owner","read",A),state="discarded")
    change_one(f"delete from auth.sessions where {sid}")
    w.deny(api,key,tokens["owner"],RPC,{"operation":"read","inquiry_id":A},"deleted signed inquiry session")
    available(call("owner2","read",A),state="discarded")
    check(working_snapshot()==stable,"Authority changes mutated private inquiry history")
    print("PASS membership, binding and session revocation; separate practitioner and session preserved")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--db-url", required=True)
    parser.add_argument("--output", required=True)
    args = parser.parse_args()
    try:
        run(args.db_url)
    except Exception:
        raise SystemExit("FAIL Practice combined signed clone checks. Suppressed private diagnostics.") from None
    Path(args.output).write_text(PASS + "\n")
