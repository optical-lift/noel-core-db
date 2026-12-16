#!/usr/bin/env bash
# LOCAL TEST ONLY: exact unnumbered Atlas pilot integration.
# Restore blocks sourced from canonical clone harness at 3fefe3a2cc329b823cdf0f8a67d0f1526f45fd80.
# No numbered candidate, migration history mutation, or release path.
set -euo pipefail
umask 077
[[ $# == 3 || $# == 5 ]] || { echo 'Usage: run-local-only.sh SEALED_BASELINE APPROVED_MANIFEST_SHA256 PRIVATE_ARTIFACT_PARENT [ATLAS_CHECKOUT ATLAS_COMMIT]' >&2; exit 2; }
here="$(cd "$(dirname "$0")" && pwd)"
repo_root="$(cd "$here/../.." && pwd)"
bundle="$(cd "$1" && pwd)"
pin="$2"
parent="$(cd "$3" && pwd)"
composition_mode="${ATLAS_PILOT_RELEASE_COMPOSITION:-0}"
[[ "$composition_mode" == 0 || "$composition_mode" == 1 ]] || { echo "Invalid ATLAS_PILOT_RELEASE_COMPOSITION" >&2; exit 2; }
reviewed_admission="${ATLAS_PILOT_REVIEWED_ADMISSION:-0}"
[[ "$reviewed_admission" == 0 || ( "$reviewed_admission" == 1 && "$composition_mode" == 1 ) ]] || { echo "Reviewed admission requires exact release composition mode" >&2; exit 2; }
signed_review="${ATLAS_PILOT_SIGNED_REVIEW:-0}"
[[ "$signed_review" == 0 || ( "$signed_review" == 1 && "$reviewed_admission" == 1 ) ]] || { echo "Signed review requires reviewed admission and exact composition" >&2; exit 2; }
browser_mode=false
if [[ $# == 5 ]]; then
  atlas_root="$(cd "$4" && pwd)"
  atlas_sha="$5"
  [[ "$atlas_sha" =~ ^[a-f0-9]{40}$ ]]
  [[ "$(git -C "$atlas_root" rev-parse HEAD)" == "$atlas_sha" ]]
  git -C "$atlas_root" diff --quiet HEAD --
  git -C "$atlas_root" ls-files --error-unmatch scripts/local-acceptance/run-browser.py scripts/local-acceptance/connected-work-journal.mjs tests/browser/pilot-governor-journey.mjs >/dev/null
  [[ -n "${ATLAS_PLAYWRIGHT_PACKAGE_JSON:-}" && -f "$ATLAS_PLAYWRIGHT_PACKAGE_JSON" ]]
  [[ -n "${PLAYWRIGHT_BROWSERS_PATH:-}" && -d "$PLAYWRIGHT_BROWSERS_PATH" ]]
  browser_mode=true
fi
for name in NOEL_CORE_DATABASE_URL DATABASE_URL SUPABASE_DB_URL SUPABASE_ACCESS_TOKEN SUPABASE_SERVICE_ROLE_KEY SUPABASE_SECRET_KEY SUPABASE_URL SUPABASE_ANON_KEY SUPABASE_PUBLISHABLE_KEY PGHOST PGHOSTADDR PGPORT PGDATABASE PGUSER PGPASSWORD PGPASSFILE PGSERVICE PGSERVICEFILE PGOPTIONS DOCKER_HOST; do
  [[ -z "$(printenv "$name" || true)" ]] || { echo "Refusing inherited runtime setting: $name" >&2; exit 1; }
done
[[ "$(supabase --version | tail -n1)" == 2.116.0 ]]
command -v psql >/dev/null
[[ "$(docker context inspect --format '{{.Endpoints.docker.Host}}')" == unix:///* ]]
docker info >/dev/null 2>&1
python3 - "$repo_root" "$bundle" "$pin" "$parent" <<'PY'
import sys
sys.path.insert(0,sys.argv[1]+"/scripts")
from noel_dev_baseline import private_dir,verify
verify(private_dir(sys.argv[2]),sys.argv[3])
private_dir(sys.argv[4])
PY
python3 "$here/verify_sources.py" --parse
operations="$repo_root/candidates/shared_atlas_pilot_operational_authority_v1"
python3 "$operations/verify_sources.py"
governor="$repo_root/candidates/shared_atlas_pilot_governor_encounter_v1"
python3 "$governor/verify_sources.py"
# Require the exact reviewed worktree, including the integrated verifier.
git -C "$repo_root" diff --quiet HEAD -- "$here" "$operations" "$governor"
if [[ "$composition_mode" == 1 ]]; then
  release="$repo_root/candidates/atlas_los_domos_operational_pilot_v1"
  git -C "$repo_root" diff --quiet HEAD -- "$release"
  python3 "$release/verify_sources.py" --parse
fi
if [[ "$reviewed_admission" == 1 ]]; then
  admission="$repo_root/candidates/shared_atlas_pilot_reviewed_authority_admission_v1"
  git -C "$repo_root" diff --quiet HEAD -- "$admission"
  python3 -m py_compile "$admission/activation_probe.py" "$admission/operations_probe.py"
fi
if [[ "$signed_review" == 1 ]]; then
  review="$repo_root/candidates/atlas_pilot_signed_evidence_review_v1"
  git -C "$repo_root" diff --quiet HEAD -- "$review"
  python3 -m py_compile "$review/activation_probe.py" "$review/operations_probe.py"
fi
fixture="$repo_root/validation/fixtures/20261023142430_shared_existing_person_new_auth_claim_v1.sql"
# Read-only source identity, including exact existing fixture and local runner.
git -C "$repo_root" diff --quiet HEAD -- "$fixture" "$here/signed_probe.py"
[[ -s "$fixture" ]]
artifacts_dir="$(mktemp -d "$parent/pilot-acceptance.XXXXXXXX")"
runtime_dir="$(mktemp -d "$artifacts_dir/runtime.XXXXXXXX")"
project_dir="$runtime_dir/project"
roles_dump="$bundle/roles.sql"
schema_dump="$bundle/schema.sql"
schema_clone="$runtime_dir/reviewed-user-schema.sql"
phase="preflight"
local_started=false
finish() {
  result=$?
  trap - EXIT
  if [ "$local_started" = true ]; then
    if ! (cd "$project_dir" && supabase stop --no-backup) >"$artifacts_dir/cleanup.log" 2>&1; then
      echo "Disposable project cleanup failed; review $artifacts_dir/cleanup.log" >&2
      result=1
    fi
  fi
  printf 'scope=local-pilot-test-only\nmanifest_sha256=%s\nrelease_composition=%s\nreviewed_admission=%s\nsigned_review=%s\nnoel_commit=%s\nlast_phase=%s\nexit_status=%s\n' "$pin" "$composition_mode" "$reviewed_admission" "$signed_review" "$(git -C "$repo_root" rev-parse HEAD)" "$phase" "$result" >"$artifacts_dir/receipt.txt"
  if [ "$result" = 0 ]; then echo "PASS local signed diagnostic; $artifacts_dir/receipt.txt"; else echo "FAIL phase: $phase; private diagnostics: $artifacts_dir" >&2; fi
  # Only this newly created private scratch directory, never a persistent project.
  rm -rf "$runtime_dir"
  exit "$result"
}
trap finish EXIT
export TMPDIR="$runtime_dir"
phase="schema dump sanitation"
python3 - "$schema_dump" "$schema_clone" <<'PY'
import re
import sys
from pathlib import Path

source = Path(sys.argv[1])
target = Path(sys.argv[2])
lines = source.read_text(encoding='utf-8').splitlines(keepends=True)
pattern = re.compile(r'^\s*ALTER TABLE .+ (DISABLE|ENABLE) TRIGGER ALL;\s*$')
kept = []
disabled = 0
enabled = 0
for line in lines:
    match = pattern.match(line)
    if not match:
        kept.append(line)
    elif match.group(1) == 'DISABLE':
        disabled += 1
    else:
        enabled += 1
if disabled != enabled:
    raise SystemExit(
        f'unbalanced restore-only trigger toggles: {disabled} disable vs {enabled} enable'
    )
target.write_text(''.join(kept), encoding='utf-8')
print(f'removed {disabled + enabled} restore-only trigger toggle statement(s)')
PY

phase="disposable local Auth/REST startup"
mkdir -p "$project_dir"
cd "$project_dir"
supabase init --force
# Unique project identity and separate dynamic DB/API/shadow ports. All
# unrelated services disabled; never use the default persistent ports.
read -r local_database_port local_api_port local_shadow_port local_project_id < <(python3 - "$project_dir/supabase/config.toml" <<'PY'
from pathlib import Path
import re,secrets,socket,sys,uuid,tomllib
path=Path(sys.argv[1])
sockets=[]
try:
 for _ in range(3):
  sock=socket.socket()
  for attempt in range(256):
   port=38000+secrets.randbelow(23000)
   try:sock.bind(("0.0.0.0",port));break
   except OSError:continue
  else:raise SystemExit("No isolated port available")
  sockets.append(sock)
 db,api,shadow=[sock.getsockname()[1] for sock in sockets]
 identity="validation_pilot_"+uuid.uuid4().hex[:12]
 section="";out=[]
 for line in path.read_text().splitlines(keepends=True):
  raw=line.strip()
  if raw.startswith("[") and raw.endswith("]"):section=raw
  if section=="" and re.match(r"^project_id\s*=",raw):line=f'project_id = "{identity}"\n'
  elif section=="[db]" and re.match(r"^port\s*=",raw):line=f"port = {db}\n"
  elif section=="[db]" and re.match(r"^shadow_port\s*=",raw):line=f"shadow_port = {shadow}\n"
  elif section=="[api]" and re.match(r"^port\s*=",raw):line=f"port = {api}\n"
  out.append(line)
 text="".join(out);cfg=tomllib.loads(text)
 assert cfg["project_id"]==identity and cfg["db"]["port"]==db and cfg["db"]["shadow_port"]==shadow and cfg["api"]["port"]==api
 assert cfg["db"]["major_version"]==17
 path.write_text(text)
 print(db,api,shadow,identity)
finally:
 for sock in sockets:sock.close()
PY
)
[[ "$local_project_id" =~ ^validation_pilot_[0-9a-f]{12}$ ]]
database_url="postgresql://postgres:postgres@127.0.0.1:${local_database_port}/postgres"
# Fail on collision; do not stop or change another project.
! docker container inspect "supabase_db_$local_project_id" >/dev/null 2>&1
local_started=true
supabase start -x realtime,storage-api,imgproxy,mailpit,postgres-meta,studio,edge-runtime,logflare,vector,supavisor >"$artifacts_dir/startup.log" 2>&1
[[ "$(docker inspect --format '{{.State.Running}}' "supabase_db_$local_project_id")" == true ]]
docker port "supabase_db_$local_project_id" 5432/tcp | grep -Eq ":$local_database_port$"
[[ "$(psql "$database_url" -X -Atqc "select current_setting('server_version_num')::int/10000,current_user")" == '17|postgres' ]]
# Local CLI must identify the exact generated DB and API before any write.
python3 - "$database_url" "$local_api_port" <<'PY'
import subprocess,sys,urllib.parse
v={}
for line in subprocess.check_output(["supabase","status","-o","env"],text=True).splitlines():
 if "=" in line:
  k,x=line.split("=",1);v[k.strip()]=x.strip().strip('"')
assert v["DB_URL"]==sys.argv[1]
url=urllib.parse.urlparse(v["API_URL"])
assert url.scheme=="http" and url.hostname in ("127.0.0.1","localhost") and url.port==int(sys.argv[2])
PY
phase="production custom-role restore"
psql "$database_url" -X -v ON_ERROR_STOP=1 -f "$roles_dump" \
  >"$artifacts_dir/restore-roles.log" 2>&1

# Preserve the installed worker-owned functions during disposable restore.
# PostgreSQL ALTER ... OWNER requires SET authority even if pg_dump emits
# no standalone SET ROLE. Reuse the installed worker migration's temporary
# self-grant pattern, not broad persistent membership grants.
phase="prepare disposable worker-owner restore membership"
worker_restore_grant=false
restore_schema_input="$schema_clone"
if grep -Eq '(OWNER TO|SET ROLE)[[:space:]]+"?transcript_core_outbound_job_writer_v1"?[[:space:]]*;' "$schema_clone"; then
  [[ "$database_url" == "postgresql://postgres:postgres@127.0.0.1:${local_database_port}/postgres" ]]
  [[ "$local_database_port" =~ ^[0-9]+$ ]]
  (( local_database_port >= 38000 && local_database_port <= 60999 ))
  psql "$database_url" -X -v ON_ERROR_STOP=1 >"$artifacts_dir/restore-role-memberships.log" 2>&1 <<'SQL'
DO $worker_owner_restore$
BEGIN
 IF session_user <> 'postgres' OR current_user <> 'postgres' THEN
  RAISE EXCEPTION 'Unexpected disposable restore identity'; END IF;
 IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='transcript_core_outbound_job_writer_v1'
    AND NOT rolcanlogin AND NOT rolsuper AND NOT rolbypassrls)
 OR NOT EXISTS (SELECT 1 FROM pg_auth_members
    WHERE roleid='transcript_core_outbound_job_writer_v1'::regrole AND member='postgres'::regrole
      AND admin_option AND NOT inherit_option AND NOT set_option)
 OR EXISTS (SELECT 1 FROM pg_auth_members
    WHERE roleid='transcript_core_outbound_job_writer_v1'::regrole AND member='postgres'::regrole
      AND (grantor='postgres'::regrole OR inherit_option OR set_option))
 THEN RAISE EXCEPTION 'Refuse unexpected restored worker owner membership'; END IF;
 EXECUTE 'GRANT transcript_core_outbound_job_writer_v1 TO postgres WITH SET TRUE, INHERIT TRUE GRANTED BY postgres';
 IF NOT EXISTS (SELECT 1 FROM pg_auth_members
    WHERE roleid='transcript_core_outbound_job_writer_v1'::regrole AND member='postgres'::regrole
      AND grantor='postgres'::regrole AND set_option AND inherit_option)
 THEN RAISE EXCEPTION 'Disposable worker ownership restore grant missing'; END IF;
END
$worker_owner_restore$;
SQL
  worker_restore_grant=true
  phase="prepare disposable worker-owner schema creation grants"
  restore_schema_input="$runtime_dir/production-user-schema-worker-restore.sql"
  python3 "$repo_root/scripts/prepare-worker-owner-schema-restore.py" "$schema_clone" "$restore_schema_input"
fi

phase="production user-schema restore"
psql "$database_url" -X -v ON_ERROR_STOP=1 -f "$restore_schema_input" \
  >"$artifacts_dir/restore-schema.log" 2>&1

if [ "$worker_restore_grant" = true ]; then
  phase="restore original worker-owner membership boundary"
  psql "$database_url" -X -v ON_ERROR_STOP=1 >>"$artifacts_dir/restore-role-memberships.log" 2>&1 <<'SQL'
DO $worker_owner_cleanup$
BEGIN
 -- Restore only the two schema CREATE permissions used for ownership transfer.
 REVOKE CREATE ON SCHEMA transcript_core,transcript_core_worker_v1 FROM transcript_core_outbound_job_writer_v1;
 IF has_schema_privilege('transcript_core_outbound_job_writer_v1','transcript_core','CREATE')
 OR has_schema_privilege('transcript_core_outbound_job_writer_v1','transcript_core_worker_v1','CREATE')
 THEN RAISE EXCEPTION 'Worker owner schema CREATE boundary not restored'; END IF;
 EXECUTE 'REVOKE transcript_core_outbound_job_writer_v1 FROM postgres GRANTED BY postgres';
 IF NOT EXISTS (SELECT 1 FROM pg_auth_members
    WHERE roleid='transcript_core_outbound_job_writer_v1'::regrole AND member='postgres'::regrole
      AND admin_option AND NOT inherit_option AND NOT set_option)
 OR EXISTS (SELECT 1 FROM pg_auth_members
    WHERE roleid='transcript_core_outbound_job_writer_v1'::regrole AND member='postgres'::regrole
      AND (grantor='postgres'::regrole OR inherit_option OR set_option))
 THEN RAISE EXCEPTION 'Worker owner membership parity not restored'; END IF;
 RAISE NOTICE 'PASS disposable worker-owned schema restored; original membership boundary restored before validation';
END
$worker_owner_cleanup$;
SQL
fi

phase="fresh clone and canonical prerequisites"
[[ "$(psql "$database_url" -X -Atqc "select count(*) from auth.users")" == 0 ]]
[[ "$(psql "$database_url" -X -Atqc "select to_regclass('atlas.implementation_cases') is not null and to_regclass('ledger.onboarding_cases') is not null and to_regprocedure('atlas.existing_person_claim_signed_actor_v1()') is not null")" == t ]]
phase="canonical native Person planning prerequisite"
planning="$repo_root/supabase/migrations/20261213153253_atlas_native_person_planning_v1.sql"
[[ "$(git -C "$repo_root" hash-object "$planning")" == f209b55931dd3ab90573bb62d15054c36f4d0180 ]]
psql "$database_url" -X -v ON_ERROR_STOP=1 -f "$planning" >"$artifacts_dir/native-person-planning.log" 2>&1
if [[ "$composition_mode" == 1 ]]; then
  phase="exact separate first-time Person dependency"
  identity_commit=ea3a1f0bb8ed5df78c2705fd0bdce349bd80d634
  identity_path=candidates/shared_first_time_person_pilot_admission_v1
  git -C "$repo_root" show "$identity_commit:$identity_path/candidate.sql" >"$runtime_dir/identity.sql"
  git -C "$repo_root" show "$identity_commit:$identity_path/postconditions.sql" >"$runtime_dir/identity-postconditions.sql"
  [[ "$(git hash-object "$runtime_dir/identity.sql")" == 664fc59033860ee47f8d0f4592f4bcbc793ebb08 ]]
  [[ "$(git hash-object "$runtime_dir/identity-postconditions.sql")" == 14cc8d18feee6e042bcd0dbbfc6eadbaf3a2ef2d ]]
  psql "$database_url" -X -v ON_ERROR_STOP=1 -f "$runtime_dir/identity.sql" >"$artifacts_dir/identity-integration.log" 2>&1
  psql "$database_url" -X -v ON_ERROR_STOP=1 -f "$runtime_dir/identity-postconditions.sql" >"$artifacts_dir/identity-postconditions.log" 2>&1
  phase="exact composed operational release SQL execution"
  psql "$database_url" -X -v ON_ERROR_STOP=1 -f "$release/candidate.sql" >"$artifacts_dir/release-composition.log" 2>&1
  phase="exact composed release structural postconditions before fixtures"
  psql "$database_url" -X -v ON_ERROR_STOP=1 -f "$release/postconditions.sql" >"$artifacts_dir/release-postconditions.log" 2>&1
else
  phase="exact unnumbered integrated candidate execution"
  psql "$database_url" -X -v ON_ERROR_STOP=1 -f "$here/integration.sql" >"$artifacts_dir/integration.log" 2>&1
  phase="exact structural postconditions"
  psql "$database_url" -X -v ON_ERROR_STOP=1 -f "$here/postconditions.sql" >"$artifacts_dir/postconditions.log" 2>&1
fi
if [[ "$reviewed_admission" == 1 ]]; then
  phase="held reviewed authority admission companion"
  psql "$database_url" -X -v ON_ERROR_STOP=1 -f "$admission/candidate.sql" >"$artifacts_dir/reviewed-admission.log" 2>&1
  phase="held reviewed authority structural postconditions"
  psql "$database_url" -X -v ON_ERROR_STOP=1 -f "$admission/postconditions.sql" >"$artifacts_dir/reviewed-admission-postconditions.log" 2>&1
fi
if [[ "$signed_review" == 1 ]]; then
  phase="held signed evidence review companion"
  psql "$database_url" -X -v ON_ERROR_STOP=1 -f "$review/candidate.sql" >"$artifacts_dir/signed-review.log" 2>&1
  phase="held signed review structural postconditions"
  psql "$database_url" -X -v ON_ERROR_STOP=1 -f "$review/postconditions.sql" >"$artifacts_dir/signed-review-postconditions.log" 2>&1
fi
phase="fictional fixture"
psql "$database_url" -X -v ON_ERROR_STOP=1 -f "$fixture" >"$artifacts_dir/fixture.log" 2>&1
phase="genuine local GoTrue signed probe"
ATLAS_PILOT_PRIVATE_SQL_LOG="$artifacts_dir/signed.log" python3 "$here/signed_probe.py" --db-url "$database_url" --output "$artifacts_dir/pilot-signed.txt" >"$artifacts_dir/signed.log" 2>&1
test -s "$artifacts_dir/pilot-signed.txt"
# Preserve the completed prior regression before installing the separate extension.
phase="native activation extension source integrity"
activation="$repo_root/candidates/shared_atlas_pilot_native_ledger_activation_v1"
[[ "$(git hash-object "$activation/candidate.sql")" == 362623546d813b81d8fba98bd24efb8b20cb2114 ]]
[[ "$(git hash-object "$activation/postconditions.sql")" == 70c324d480e8c71184a08ab338167f2518998990 ]]
[[ "$(git hash-object "$activation/signed_probe.py")" == bc73184fe3e603d914140850cd78e84920edb983 ]]
if [[ "$composition_mode" == 0 ]]; then
  phase="held native activation SQL execution"
  psql "$database_url" -X -v ON_ERROR_STOP=1 -f "$activation/candidate.sql" >"$artifacts_dir/activation-integration.log" 2>&1
  phase="native activation structural postconditions"
  psql "$database_url" -X -v ON_ERROR_STOP=1 -f "$activation/postconditions.sql" >"$artifacts_dir/activation-postconditions.log" 2>&1
fi
phase="genuine fictional signed native activation"
activation_probe="$activation/signed_probe.py"
if [[ "$reviewed_admission" == 1 ]]; then activation_probe="$admission/activation_probe.py"; fi
if [[ "$signed_review" == 1 ]]; then activation_probe="$review/activation_probe.py"; fi
python3 "$activation_probe" --db-url "$database_url" --output "$artifacts_dir/activation-signed.txt" >"$artifacts_dir/activation-signed.log" 2>&1
test -s "$artifacts_dir/activation-signed.txt"
phase="operational extension source integrity"
python3 "$operations/verify_sources.py"
if [[ "$composition_mode" == 0 ]]; then
  phase="held exact operational authority and existing operation integration"
  for source in authority.sql existing_work_operations.sql existing_connection_operations.sql pilot_operations.sql allocation_guard.sql; do
    psql "$database_url" -X -v ON_ERROR_STOP=1 -f "$operations/$source" >"$artifacts_dir/operations-$source.log" 2>&1
  done
  phase="operational structural postconditions"
  psql "$database_url" -X -v ON_ERROR_STOP=1 -f "$operations/postconditions.sql" >"$artifacts_dir/operations-postconditions.log" 2>&1
fi
phase="genuine fictional signed contractor Work journey"
operations_probe="$operations/signed_probe.py"
if [[ "$reviewed_admission" == 1 ]]; then operations_probe="$admission/operations_probe.py"; fi
if [[ "$signed_review" == 1 ]]; then operations_probe="$review/operations_probe.py"; fi
python3 "$operations_probe" --db-url "$database_url" --output "$artifacts_dir/operations-signed.txt" >"$artifacts_dir/operations-signed.log" 2>&1
test -s "$artifacts_dir/operations-signed.txt"
phase="completed local signed contractor Work journey (fictional evidence only)"

# Independent extension, after the previously accepted complete signed journey.
phase="held operational governor source and signed acceptance"
if [[ "$composition_mode" == 0 ]]; then
  for source in operational_authority_boundary.sql governor_readers.sql standing_choices.sql connection_management.sql; do
    psql "$database_url" -X -v ON_ERROR_STOP=1 -f "$governor/$source" >"$artifacts_dir/governor-$source.log" 2>&1
  done
fi
phase="genuine fictional signed governor journey"
python3 "$governor/signed_probe.py" --db-url "$database_url" --output "$artifacts_dir/governor-signed.txt" >"$artifacts_dir/governor-signed.log" 2>&1
test -s "$artifacts_dir/governor-signed.txt"
if [[ "$signed_review" == 1 ]]; then
  phase="exact pilot alternate legacy signed privacy denials"
  python3 "$review/legacy_privacy_probe.py" --db-url "$database_url" --output "$artifacts_dir/legacy-privacy-signed.txt" >"$artifacts_dir/legacy-privacy-signed.log" 2>&1
  test -s "$artifacts_dir/legacy-privacy-signed.txt"
fi
phase="completed fictional signed governor and contractor Work journey"

# Explicit combined mode only: the same isolated runtime, after all signed
# database assertions and before the existing unconditional cleanup trap.
if [[ "$browser_mode" == true ]]; then
  phase="local signed prior Journal and two-Person positive browser journey"
  python3 "$atlas_root/scripts/local-acceptance/run-browser.py" "$database_url" "$local_api_port" "$artifacts_dir" "$repo_root" "$(git -C "$repo_root" rev-parse HEAD)" "$atlas_sha"
  test -s "$artifacts_dir/browser-acceptance.json"
  if [[ "$signed_review" == 1 ]]; then
    python3 - "$artifacts_dir/browser-acceptance.json" <<'PY'
import json,sys
with open(sys.argv[1]) as f: receipt=json.load(f)
if receipt.get('signedEvidenceReviewBrowser') is not True:
    raise SystemExit('Signed evidence-review browser acceptance missing')
PY
  fi
  phase="completed fictional signed governor and contractor Work journey and positive browser journey"
fi
