"""Native completion contention on the existing disposable fictional PG17 service."""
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



def uid(n):
    return f"32000000-0000-4000-8000-{n:012d}"


W = uid(1)
SOURCE = uid(2)
REVISION = uid(4)
PROFILE = sql("SELECT id FROM transcript_core.delivery_profiles "
              f"WHERE workspace_id='{W}' AND profile_key='private_audiobook_mp3';")
assert PROFILE
CLAIMS = json.dumps({"role": "authenticated", "is_anonymous": False,
                     "sub": U, "session_id": "00000000-0000-0000-0000-000000002101",
                     "exp": int(time.time()) + 3600})
AUTH = f"SET LOCAL test.listening_uid='{U}'; SET LOCAL test.listening_claims='{CLAIMS}'; "
EXPORT = "1" * 64


def last_json(raw):
    return json.loads(raw.splitlines()[-1])


def submit(p):
    return AUTH + ("SELECT transcript_core.submit_outbound_audiobook_job_v1("
                   f"'{W}','{p}','{REVISION}','{SOURCE}','{PROFILE}','{EXPORT}');")


def evidence(p):
    master, mp3 = {uid(5): (12, 13), uid(6): (16, 17), uid(7): (14, 15)}[p]
    return json.dumps({
        "original_object_id": uid(11), "original_object_version": "original-v1",
        "original_sha256": "a"*64, "original_byte_size": 20,
        "extracted_sha256": "b"*64, "intake_receipt_sha256": "c"*64,
        "master_object_id": uid(master), "master_object_version": "master-v1",
        "master_sha256": "d"*64, "master_byte_size": 100,
        "mp3_object_id": uid(mp3), "mp3_object_version": "mp3-v1",
        "mp3_sha256": "e"*64, "mp3_byte_size": 50,
        "export_receipt_sha256": "f"*64, "export_id": EXPORT,
        "publication_approved": False,
    })


def completion(p, job=None, lease=None):
    args = (f"'{p}','{REVISION}',1,'{PROFILE}','native_private_mp3_v1',"
            f"(SELECT configuration FROM transcript_core.delivery_profiles WHERE id='{PROFILE}'),"
            f"""'{{"fixture":"timeline"}}'::jsonb,'{evidence(p)}'::jsonb""")
    if job is None:
        return AUTH + "SELECT transcript_core_callback_v1.private_complete_verified_listening_production_v1(" + args + ");"
    return AUTH + "SELECT transcript_core.complete_verified_listening_with_job_internal_v1(" + args + f",'{job}',1,'{lease}');"


def claim():
    return last_json(sql(f"SELECT transcript_core_worker_v1.claim_next_v1('{W}');", worker=True))


def cancel(job):
    return ("SET LOCAL ROLE transcript_core_outbound_job_writer_v1; "
            f"SELECT transcript_core.apply_outbound_job_lease_v1('{job}','cancel',NULL,1,NULL);")


def state(p):
    return last_json(sql(
        "SELECT jsonb_build_object('jobs',(SELECT count(*) FROM transcript_core.processing_jobs "
        f"WHERE outbound_production_id='{p}'),'masters',(SELECT count(*) FROM transcript_core.production_masters "
        f"WHERE production_id='{p}'),'status',(SELECT status FROM transcript_core.processing_jobs "
        f"WHERE outbound_production_id='{p}'));"))


try:
    # Legacy completion wins the production lock; submission must wait and
    # observe the committed master, not create a conflicting managed intent.
    p = uid(6)
    a = hold(completion(p), marker="private_complete_verified_listening_production_v1")
    b = blocked(submit(p))
    finish(a, "COMMIT;\n")
    finish(b, denial="OUTBOUND_FIRST_ADMISSION_ONLY")
    assert state(p) == {"jobs": 0, "masters": 1, "status": None}
    print("OUTBOUND_LEGACY_FIRST_CONTENTION_PASS", flush=True)

    # Reverse ordering: submission wins; the waiting old callback sees the job.
    p = uid(5)
    a = hold(submit(p), marker="submit_outbound_audiobook_job_v1")
    b = blocked(completion(p))
    finish(a, "COMMIT;\n")
    finish(b, denial="OUTBOUND_COMPLETION_LEASE_REQUIRED")
    assert state(p) == {"jobs": 1, "masters": 0, "status": "queued"}
    print("OUTBOUND_SUBMISSION_FIRST_CONTENTION_PASS", flush=True)

    # Completion first: exact internal cancellation waits and then denies.
    c = claim()
    assert c["productionId"] == p
    job, lease = c["jobId"], c["leaseId"]
    a = hold(completion(p, job, lease), marker="complete_verified_listening_with_job_internal_v1")
    b = blocked(cancel(job))
    receipt = last_json(finish(a, "COMMIT;\n"))
    finish(b, denial="OUTBOUND_LEASE_DENIED")
    assert state(p) == {"jobs": 1, "masters": 1, "status": "ready"}
    recovered = last_json(sql(f"SELECT transcript_core_worker_v1.recover_completion_v1('{W}','{job}',1,'{lease}','{EXPORT}');", worker=True))
    assert recovered["state"] == "committed" and recovered["completionReceipt"] == receipt
    print("OUTBOUND_COMPLETION_FIRST_CONTENTION_PASS", flush=True)

    # Cancellation first: exact managed completion waits on job and fails,
    # leaving no master or delivery package for this production.
    p = uid(7)
    last_json(sql(submit(p)))
    c = claim()
    assert c["productionId"] == p
    job, lease = c["jobId"], c["leaseId"]
    a = hold(cancel(job), marker="apply_outbound_job_lease_v1")
    b = blocked(completion(p, job, lease))
    finish(a, "COMMIT;\n")
    finish(b, denial="OUTBOUND_LEASE_DENIED")
    assert state(p) == {"jobs": 1, "masters": 0, "status": "failed_terminal"}
    assert sql("SELECT count(*) FROM transcript_core.assets "
               f"WHERE workspace_id='{W}' AND storage_path LIKE '%/{p}/listening/%';") == "0"
    print("OUTBOUND_CANCELLATION_FIRST_CONTENTION_PASS", flush=True)
    print("OUTBOUND_NATIVE_COMPLETION_CONTENTION_PASS: four observed lock races; fictional metadata", flush=True)
finally:
    for proc in procs:
        if proc.poll() is None:
            proc.kill()
            proc.communicate(timeout=5)
