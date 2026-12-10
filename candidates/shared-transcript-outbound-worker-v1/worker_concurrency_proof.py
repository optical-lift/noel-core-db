"""Real concurrent PostgreSQL sessions, synthetic identities and rows only.

Uses the existing disposable PG17 workflow service. No credential or network
authentication proof: fixture admin models NOLOGIN worker session identity.
"""
import json
import os
import subprocess
import time

EXPECTED = {
    "PGHOST": "localhost", "PGPORT": "5432", "PGUSER": "postgres",
    "PGDATABASE": "postgres", "PGPASSWORD": "ephemeral-fixture-only",
}
if any(os.environ.get(k) != v for k, v in EXPECTED.items()):
    raise SystemExit("Disposable fixture environment required")
BASE = ["psql", "-X", "-qAt", "-v", "ON_ERROR_STOP=1"]
ROLE = "transcript_core_moonwell_job_runtime_v1"
W = "31000000-0000-4000-8000-000000000001"
J = "31000000-0000-4000-8000-000000000008"
U = "00000000-0000-0000-0000-000000001101"
A = "outbound_race_a"
B = "outbound_race_b"
procs = []


def env(name):
    return dict(os.environ, PGAPPNAME=name,
                PGOPTIONS="-c statement_timeout=18000 -c lock_timeout=15000 "
                          "-c idle_in_transaction_session_timeout=30000")


def launch(name, *args):
    p = subprocess.Popen(BASE + list(args), stdin=subprocess.PIPE,
                         stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                         text=True, env=env(name))
    procs.append(p)
    return p


def finish(p, statement=None, denial=None):
    out, err = p.communicate(statement, timeout=20)
    if denial is None:
        assert p.returncode == 0, err
    else:
        assert p.returncode != 0 and denial in err, (p.returncode, err)
    return out.strip()


def sql(statement, worker=False, denial=None):
    prefix = f"SET SESSION AUTHORIZATION {ROLE}; " if worker else ""
    return finish(launch("outbound_race_probe", "-c", prefix + statement),
                  denial=denial)


def until(statement):
    deadline = time.monotonic() + 8
    while time.monotonic() < deadline:
        if sql(statement) == "t":
            return
        time.sleep(0.05)
    raise AssertionError("Expected PostgreSQL session state not observed")


def hold(statement, worker=False, marker=""):
    p = launch(A)
    auth = f"SET LOCAL SESSION AUTHORIZATION {ROLE};\n" if worker else ""
    p.stdin.write("BEGIN;\n" + auth + statement + "\n")
    p.stdin.flush()
    until("SELECT EXISTS(SELECT 1 FROM pg_stat_activity "
          "WHERE application_name='outbound_race_a' "
          "AND state='idle in transaction' "
          f"AND query LIKE '%{marker}%')")
    return p


def blocked(statement, worker=False):
    prefix = f"SET SESSION AUTHORIZATION {ROLE}; " if worker else ""
    p = launch(B, "-c", prefix + statement)
    until("SELECT EXISTS(SELECT 1 FROM pg_stat_activity b "
          "JOIN pg_stat_activity a ON a.pid=ANY(pg_blocking_pids(b.pid)) "
          "WHERE b.application_name='outbound_race_b' "
          "AND a.application_name='outbound_race_a' AND b.wait_event_type='Lock')")
    assert p.poll() is None
    return p


def receipt(raw):
    result = json.loads(raw)
    assert result["jobId"] == J
    assert result["status"] == "processing" and result["attempt"] == 1
    assert result["leaseId"]
    return result


def persisted():
    return json.loads(sql(
        "SELECT jsonb_build_object('status',status,'attempt',attempt,"
        "'leaseId',outbound_lease_id,'expires',outbound_lease_expires_at) "
        f"FROM transcript_core.processing_jobs WHERE id='{J}'"))


CLAIM = f"SELECT coalesce(transcript_core_worker_v1.claim_next_v1('{W}')::text,'NO_JOB');"
MEMBER = f"workspace_id='{W}' AND user_id='{U}'"
DOWNGRADE = f"UPDATE transcript_core.workspace_memberships SET role='viewer' WHERE {MEMBER};"
RESTORE = f"UPDATE transcript_core.workspace_memberships SET role='owner' WHERE {MEMBER};"
DISABLE = f"UPDATE transcript_core.outbound_worker_assignments_v1 SET enabled=false WHERE workspace_id='{W}';"

try:
    assert persisted()["status"] == "queued"
    # First actual transaction claims but has not committed; another actual
    # worker connection must skip the locked row, not return a competing lease.
    a = hold(CLAIM, worker=True, marker="claim_next_v1")
    assert sql(CLAIM, worker=True) == "NO_JOB"
    assert persisted()["attempt"] == 0
    first = receipt(finish(a, "ROLLBACK;\n"))
    assert persisted()["status"] == "queued"
    winner = receipt(sql(CLAIM, worker=True))
    assert winner["leaseId"] != first["leaseId"]
    assert persisted()["leaseId"] == winner["leaseId"]
    assert sql(CLAIM, worker=True) == "NO_JOB"
    print("OUTBOUND_CONCURRENT_CLAIM_PASS: skip locked, rollback, fresh winner, committed duplicate denied", flush=True)

    # A heartbeat transaction holds producer and assignment share locks.
    # A real concurrent membership downgrade cannot commit ahead of it.
    heartbeat = (f"SELECT transcript_core_worker_v1.heartbeat_v1('{W}','{J}',1,"
                 f"'{winner['leaseId']}');")
    a = hold(heartbeat, worker=True, marker="heartbeat_v1")
    b = blocked(DOWNGRADE)
    assert receipt(finish(a, "COMMIT;\n"))["leaseId"] == winner["leaseId"]
    finish(b)
    before = persisted()
    sql(heartbeat, worker=True, denial="OUTBOUND_PRODUCER_NOT_CURRENT")
    sql(RESTORE)
    sql(heartbeat, worker=True, denial="OUTBOUND_PRODUCER_NOT_CURRENT")
    assert persisted() == before
    print("OUTBOUND_CONCURRENT_PRODUCER_REVOCATION_PASS: observed lock wait, committed downgrade, restored role denied", flush=True)

    # Opposite direction: a revocation transaction owns the assignment row.
    # The worker must wait, then re-evaluate the committed disabled predicate.
    a = hold(DISABLE, marker="outbound_worker_assignments_v1")
    b = blocked(heartbeat, worker=True)
    finish(a, "COMMIT;\n")
    finish(b, denial="OUTBOUND_PRINCIPAL_NOT_ASSIGNED")
    sql(f"UPDATE transcript_core.outbound_worker_assignments_v1 SET enabled=true WHERE workspace_id='{W}';")
    sql(heartbeat, worker=True, denial="OUTBOUND_JOB_UNAVAILABLE")
    assert persisted() == before
    assert sql("SELECT count(*) FROM transcript_core.processing_jobs "
               "WHERE job_type='transcribe_recording' AND status='ready' AND attempt=1") == "1"
    print("OUTBOUND_CONCURRENT_ASSIGNMENT_REVOCATION_PASS: observed lock wait, revocation wins, old lease denied", flush=True)
    print("OUTBOUND_WORKER_CONCURRENCY_PASS: three real multi-session scenarios; synthetic principal only", flush=True)
finally:
    for p in procs:
        if p.poll() is None:
            p.kill()
            p.communicate(timeout=5)
