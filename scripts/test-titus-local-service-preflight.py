#!/usr/bin/env python3
"""Source regression for Titus local signed-service startup and preflight."""
import os
from pathlib import Path
import subprocess
import sys
import tempfile
from types import SimpleNamespace
import importlib.util

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "scripts"))
spec = importlib.util.spec_from_file_location("titus_preflight", ROOT / "scripts/validate-titus-local-service-preflight.py")
preflight = importlib.util.module_from_spec(spec)
spec.loader.exec_module(preflight)
EXPECTED_SCHEMAS = preflight.EXPECTED_SCHEMAS
PreflightFailure = preflight.PreflightFailure
evaluate = preflight.evaluate
parse_status_env = preflight.parse_status_env

HARNESS = (ROOT / "scripts/validate-production-schema-clone.sh").read_text()
PREFLIGHT = (ROOT / "scripts/validate-titus-local-service-preflight.py").read_text()
DB_URL = "postgresql://postgres:postgres@127.0.0.1:58930/postgres"
API = "http://127.0.0.1:54321"
ANON_SECRET = "SYNTHETIC_ANON_KEY_MUST_NOT_BE_LOGGED"
SERVICE_SECRET = "SYNTHETIC_SERVICE_ROLE_MUST_NOT_BE_LOGGED"


def source_order():
    startup = HARNESS.index('phase="disposable database startup"')
    predicate = HARNESS.index('if [ "$t5_signed_study" = true ] ||', startup)
    assert '[ "$signed_titus_institution_foundation" = true ]' in HARNESS[predicate:predicate + 260]
    assert '[ "$signed_titus_institutional_classroom_matrix" = true ]' in HARNESS[predicate:predicate + 300]
    assert 'supabase start -x realtime,storage-api,imgproxy,mailpit,postgres-meta,studio,edge-runtime,logflare,vector,supavisor' in HARNESS[predicate:predicate + 1500]

    matrix_admission = HARNESS.index('signed_titus_institutional_classroom_matrix=true')
    schedule_admission = HARNESS.index('signed_titus_institutional_classroom_matrix=true', matrix_admission + 1)
    assert matrix_admission < schedule_admission
    assert 'titus_scheduled_offering=true' in HARNESS[schedule_admission - 800:schedule_admission + 200]

    restore = HARNESS.index('phase="production user-schema restore"')
    migration = HARNESS.index('phase="candidate migration application"')
    postconditions = HARNESS.index('phase="candidate migration postconditions"')
    exposure = HARNESS.index('phase="Titus local API exposure on disposable clone"')
    signed = HARNESS.index('if [ "$signed_titus_institutional_classroom_matrix" = true ]; then', exposure + 1)
    assert restore < migration < postconditions < exposure < signed
    segment = HARNESS[exposure:signed]
    assert "ALTER ROLE authenticator IN DATABASE postgres SET pgrst.db_schemas = 'public,graphql_public,atlas';" in segment
    assert "NOTIFY pgrst, 'reload config'; NOTIFY pgrst, 'reload schema';" in segment
    assert 'python3 "$repo_root/scripts/validate-titus-local-service-preflight.py"' in segment
    assert 'test -z "${NOEL_CORE_DATABASE_URL:-}${DATABASE_URL:-}${SUPABASE_DB_URL:-}${SUPABASE_ACCESS_TOKEN:-}${SUPABASE_SERVICE_ROLE_KEY:-}${SUPABASE_SECRET_KEY:-}"' in segment
    assert '[[ "$database_url" =~ ^postgresql://postgres:postgres@127[.]0[.]0[.]1:[0-9]+/postgres$ ]]' in segment

    probe = HARNESS[signed:HARNESS.index('\nif [ "$signed_sk101_standing_management_probe"', signed)]
    assert '(cd "$project_dir"; RUN_SIGNED_SCHEDULE_PROBE=1 python3 "$matrix_candidate_dir/validate-titus-institution-signed-local.py"' in probe
    assert '(cd "$project_dir"; python3 "$matrix_candidate_dir/validate-titus-institution-signed-local.py"' in probe
    assert 'matrix_candidate_dir="$titus_institutional_classroom_matrix_root/candidates/' in probe
    assert 'artifacts_dir="$(cd "$artifacts_dir" && pwd)"' in HARNESS
    # The immutable candidates remain untouched; this carrier check only names pins.
    for pin in (
        "4e0585e1db414365db3f4fd957548cb64acf2d9b",
        "7c7752a723decaf870ae56350f6fa8aa75aa39e7",
        "839b36dc9dfcfb6aab47998875ceb0ba295d1bad",
        "965dbecfcc3010e4e0c933b229fefbae25b2fee1",
        "262b0cf721c7a8ef4f4fac36d9f0e4392c200ad5",
        "db8368b29966cc6d8251925b2522e8daa52de4a6",
        "fb101b49d921251a875661de8c585ad8adf47a0b",
    ):
        assert pin in HARNESS


def extracted_startup_calls():
    start = HARNESS.index('  set +e\n  if [ "$t5_signed_study" = true ]',
                          HARNESS.index('phase="disposable database startup"'))
    end = HARNESS.index("  startup_status=$?", start) + len("  startup_status=$?")
    branch = HARNESS[start:end]

    def execute(matrix=False, schedule=False, foundation=False, neim=False):
        with tempfile.TemporaryDirectory() as temp:
            calls = Path(temp) / "calls.txt"
            log = Path(temp) / "startup.log"
            shell = f"""set +e
supabase() {{ printf '%s\n' "$*" >> "$SUPABASE_CALLS"; return 0; }}
sleep() {{ :; }}
t5_signed_study=false
signed_neim_musician_probe={'true' if neim else 'false'}
signed_titus_institution_foundation={'true' if foundation else 'false'}
signed_titus_institutional_classroom_matrix={'true' if matrix else 'false'}
titus_scheduled_offering={'true' if schedule else 'false'}
startup_attempt=1
startup_max_attempts=1
startup_delays=(0)
startup_log="$STARTUP_LOG"
local_started=true
{branch}
printf 'RESULT=%s\n' "$startup_status"
"""
            env = dict(os.environ, SUPABASE_CALLS=str(calls), STARTUP_LOG=str(log))
            result = subprocess.run(["bash", "-c", shell], cwd=ROOT, env=env,
                                    text=True, capture_output=True, check=False)
            assert result.returncode == 0, result.stderr
            return calls.read_text().strip()

    expected = "start -x realtime,storage-api,imgproxy,mailpit,postgres-meta,studio,edge-runtime,logflare,vector,supavisor"
    assert execute(matrix=True) == expected, "matrix must select full signed-service startup"
    assert execute(matrix=True, schedule=True) == expected, "schedule must share the matrix startup"
    assert execute(foundation=True) == expected, "foundation must retain its existing startup"
    assert execute(neim=True) == expected, "Neim OAuth must select signed-service startup"
    assert execute() == "db start", "unrelated scopes must remain database-only"


def healthy(status_text=None, psql_lines=None, auth=200, rest=200):
    status_text = status_text or (
        f'API_URL="{API}"\nDB_URL="{DB_URL}"\nANON_KEY="{ANON_SECRET}"\n'
        f'SERVICE_ROLE_KEY="{SERVICE_SECRET}"\n'
    )
    psql_lines = psql_lines or ["postgres", "pgrst.db_schemas=" + EXPECTED_SCHEMAS]

    def status_runner(*args, **kwargs):
        return SimpleNamespace(returncode=0, stdout=status_text, stderr="PRIVATE_STATUS_ERROR")

    def psql_runner(db_url):
        return psql_lines

    def request_runner(url, headers):
        return auth if "/auth/v1/" in url else rest

    return evaluate(DB_URL, 58930, status_runner, psql_runner, request_runner)


def sanitized_failure(*args, **kwargs):
    try:
        healthy(*args, **kwargs)
    except PreflightFailure as failure:
        return "\n".join(failure.facts + ["FAIL " + failure.message])
    raise AssertionError("expected preflight failure")


def preflight_cases():
    facts = healthy()
    joined = "\n".join(facts)
    assert "ANON_SECRET" not in joined and ANON_SECRET not in joined and SERVICE_SECRET not in joined
    assert "PASS GoTrue and API gateway ready" in joined
    assert "PASS PostgREST Atlas schema exposure and reload confirmed" in joined

    missing_api = sanitized_failure(status_text=f'DB_URL="{DB_URL}"\nANON_KEY="{ANON_SECRET}"')
    assert "API URL field absent" in missing_api
    assert ANON_SECRET not in missing_api and SERVICE_SECRET not in missing_api

    missing_key = sanitized_failure(status_text=f'API_URL="{API}"\nDB_URL="{DB_URL}"')
    assert "Anon-key field absent" in missing_key
    assert API not in missing_key and DB_URL not in missing_key

    nonloopback = sanitized_failure(status_text=f'API_URL="https://example.invalid"\nDB_URL="{DB_URL}"\nANON_KEY="{ANON_SECRET}"')
    assert "API destination rejected as non-loopback" in nonloopback
    assert ANON_SECRET not in nonloopback

    wrong_identity = sanitized_failure(status_text=f'API_URL="{API}"\nDB_URL="postgresql://remote/postgres"\nANON_KEY="{ANON_SECRET}"')
    assert "Supabase CLI database identity rejected" in wrong_identity
    assert DB_URL not in wrong_identity and SERVICE_SECRET not in wrong_identity

    bad_schema = sanitized_failure(psql_lines=["postgres", "pgrst.db_schemas=public,graphql_public"])
    assert "Atlas-schema configuration failed" in bad_schema
    assert ANON_SECRET not in bad_schema

    bad_rest = sanitized_failure(rest=406)
    assert "PostgREST Atlas schema exposure or reload failed" in bad_rest

    # The runner never writes raw stdout/stderr or parsed credential values.
    for forbidden in (ANON_SECRET, SERVICE_SECRET, "PRIVATE_STATUS_ERROR", "API_URL=", "ANON_KEY="):
        assert forbidden not in PREFLIGHT


if __name__ == "__main__":
    source_order()
    extracted_startup_calls()
    preflight_cases()
    print("PASS Titus signed-service selection, ordering, local preflight, and sanitized diagnostics")
