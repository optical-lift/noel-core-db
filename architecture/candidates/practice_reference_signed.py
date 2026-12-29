"""Protected disposable clone only. Use the existing C1 claim fixture
20261023142430_shared_existing_person_new_auth_claim_v1.sql and reviewed
Practice candidate. Never load practice_reference_fixture.sql here.
The protected runner owns application of SQL and destruction of the clone.
"""
import argparse
import importlib.util
import re
import subprocess
import uuid
from pathlib import Path

root = Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location(
    "work_auth", root / "scripts/validate-atlas-work-prerequisite-signed-http.py")
w = importlib.util.module_from_spec(spec)
spec.loader.exec_module(w)
check = w.check
rpc = "practice_reference_self_v1"
hidden = {"contractVersion": "practice-reference-v1", "status": "unavailable"}
tables = ("memberships", "revisions", "nodes", "edges", "pathways", "destinations")


def run(db):
    check(re.fullmatch(r"postgres(?:ql)?://[^@/?#]+@127[.]0[.]0[.]1:[0-9]+/postgres", db),
          "Disposable local clone required")
    env = subprocess.check_output(["supabase", "status", "-o", "env"], text=True)
    check([s[7:].strip('"') for s in env.splitlines() if s.startswith("DB_URL=")] == [db],
          "Local stack mismatch")
    api, key = w.c1.local_status()
    check(re.fullmatch(r"http://(?:localhost|127[.]0[.]0[.]1):[0-9]+", api), "Local API only")

    def sql(query):
        return w.sql(db, query)

    def snapshot():
        return [sql(f"select coalesce(jsonb_agg(to_jsonb(t) order by to_jsonb(t)), '[]') "
                    f"from practice_reference.{table} t") for table in tables]

    expected = ",".join(f"e5200000-0000-4000-8000-{i:012d}" for i in range(1, 6))
    check(sql("select string_agg(id::text, ',' order by id) from auth.users") == expected,
          "Exact fictional C1 users required")
    check(snapshot() == ["[]"] * len(tables), "Fresh Practice clone required")
    tokens = {}
    for name, uid in w.setup_auth(db):
        token, claims = w.c1.sign_in(api, key, name)
        check(claims.get("sub") == uid and claims.get("session_id"), "Signed actor mismatch")
        tokens[name] = token
        if name == "owner":
            session = uuid.UUID(claims["session_id"])

    def read(name):
        return w.rpc(api, key, tokens.get(name), rpc, {})

    check(read(None)[0] in (401, 403), "Anonymous read was not refused")
    check(read("owner") == (200, hidden), "Unlisted signed actor")
    sql(f"""insert into practice_reference.memberships(auth_user_id,person_id)
            values ('{w.c1.OWNER}', '{w.ROOT_PERSON}');""")
    check(read("owner") == (200, hidden), "No current publication")
    sql(SEED)
    before = snapshot()
    for name in ("worker", "outsider", "no-seat"):
        check(read(name) == (200, hidden), "Nonmember disclosure")
    status, error = w.rpc(api, key, tokens["worker"], rpc, {"p_person_id": w.ROOT_PERSON})
    check(status == 404 and error.get("code") == "PGRST202", "Unexpected identity argument")
    check(read("owner") == (200, PACKET), "Unexpected publication or extra fields")
    check(snapshot() == before, "Read changed Practice records")
    sql("update practice_reference.memberships set revoked_at=now()")
    check(read("owner") == (200, hidden), "Revoked access")
    sql("update practice_reference.memberships set revoked_at=null")
    check(read("owner") == (200, PACKET), "Membership restoration")
    # Change each authority independently while retaining the same signed token.
    # Only the five-user disposable fixture above may reach these mutations.
    def change_one(statement):
        check(sql(f"with changed as ({statement} returning 1) select count(*) from changed")
              == "1", "Expected exactly one fictional authority change")

    actor = f"auth_user_id='{w.c1.OWNER}' and person_entity_id='{w.ROOT_PERSON}'"
    binding = "update reality.auth_person_bindings set "
    change_one(binding + f"binding_state='retired', retired_at=now() where {actor} "
               "and binding_state='active' and retired_at is null")
    check(read("owner") == (200, hidden), "Retired Person binding disclosed publication")
    change_one(binding + f"binding_state='active', retired_at=null where {actor} "
               "and binding_state='retired'")
    check(read("owner") == (200, PACKET), "Restored binding did not restore access")
    sid = f"id='{session}' and user_id='{w.c1.OWNER}'"
    change_one(f"update auth.sessions set not_after=now()-interval '1 second' where {sid}")
    w.deny(api, key, tokens["owner"], rpc, {}, "expired session")
    change_one(f"update auth.sessions set not_after=now()+interval '1 minute' where {sid}")
    check(read("owner") == (200, PACKET), "Session control failed before revocation")
    check(snapshot() == before, "Authority checks changed Practice records")
    sql(f"delete from auth.sessions where id='{session}' and user_id='{w.c1.OWNER}'")
    w.deny(api, key, tokens["owner"], rpc, {}, "revoked session")


SEED = """
begin;
insert into practice_reference.revisions(revision_id, root_id) values
 ('00000000-0000-4000-8000-000000000021','root'),
 ('00000000-0000-4000-8000-000000000022','root');
insert into practice_reference.nodes(revision_id,id,label,is_term) values
 ('00000000-0000-4000-8000-000000000021','root','Approved fixture',false),
 ('00000000-0000-4000-8000-000000000021','term','Sample term',true),
 ('00000000-0000-4000-8000-000000000022','root','Unpublished fixture',false);
insert into practice_reference.edges values ('00000000-0000-4000-8000-000000000021','root','term',0);
insert into practice_reference.pathways values ('00000000-0000-4000-8000-000000000021','sample','Sample pathway',array['example']);
insert into practice_reference.destinations values ('00000000-0000-4000-8000-000000000021','sample','term',0);
update practice_reference.revisions set approved_at=now(),approval_receipt='fixture',is_current=true
 where revision_id='00000000-0000-4000-8000-000000000021';
commit;
"""
PACKET = dict(hidden, status="available", rootId="root",
              revisionId="00000000-0000-4000-8000-000000000021",
              nodes=[dict(id="root", label="Approved fixture", children=["term"]),
                     dict(id="term", label="Sample term", children=[])],
              terms=[dict(id="term", aliases=[])],
              pathways=[dict(id="sample", label="Sample pathway", aliases=["example"],
                             destinationIds=["term"])])

if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--db-url", required=True)
    parser.add_argument("--output", required=True)
    args = parser.parse_args()
    try:
        run(args.db_url)
    except Exception:
        raise SystemExit("FAIL Practice signed clone checks. Suppressed private diagnostics.") from None
    Path(args.output).write_text("PASS Practice signed clone checks only. No runtime admission.\n")
