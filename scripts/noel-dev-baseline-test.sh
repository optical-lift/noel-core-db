#!/usr/bin/env bash
# Ordinary candidate execution from an independently approved local baseline.
set -euo pipefail
umask 077
if [[ $# != 7 && $# != 9 && $# != 11 ]]; then
  echo 'Usage: noel-dev-baseline-test.sh BUNDLE MANIFEST_SHA256 ARTIFACT_PARENT LANE VERSION CANDIDATE SQL_SHA256 [FIXTURE SHA256 [POSTCONDITIONS SHA256]]' >&2
  exit 2
fi
root="$(cd "$(dirname "$0")/.." && pwd)"
bundle="$1"; pin="$2"; parent="$3"; lane="$4"; version="$5"
shift 5
# Refuse hosted DB/API credentials and libpq overrides, including indirectly
# selected services. The established clone harness constructs its own URL.
for name in NOEL_CORE_DATABASE_URL DATABASE_URL SUPABASE_DB_URL SUPABASE_ACCESS_TOKEN SUPABASE_SERVICE_ROLE_KEY SUPABASE_SECRET_KEY SUPABASE_URL SUPABASE_ANON_KEY SUPABASE_PUBLISHABLE_KEY PGHOST PGHOSTADDR PGPORT PGDATABASE PGUSER PGPASSWORD PGPASSFILE PGSERVICE PGSERVICEFILE PGOPTIONS DOCKER_HOST; do
  [[ -z "$(printenv "$name" || true)" ]] || { echo "Refusing inherited runtime setting: $name" >&2; exit 1; }
done
[[ "$lane" =~ ^(atlas|wnph|titus|noel|shared)$ && "$version" =~ ^[0-9]{14}$ ]]
# Match the canonical harness versioned migration identity, without renaming
# reviewed candidates (their basenames can select mandatory signed checks).
[[ "$(basename "$1")" == "$version"_*.sql ]] || { echo "Candidate filename must begin with $version and underscore" >&2; exit 2; }
[[ "$(supabase --version | tail -n1)" == 2.116.0 ]]
command -v psql >/dev/null
# Unix socket only; operators must use a locally controlled Docker runtime.
endpoint="$(docker context inspect --format '{{.Endpoints.docker.Host}}')"
[[ "$endpoint" == unix:///* ]] || { echo 'Refusing non-local Docker endpoint' >&2; exit 1; }
docker info >/dev/null 2>&1
# Validate custody and exact pinned input bytes, then use private copies.
# Candidate SQL is trusted reviewed engineering source, not untrusted SQL.
work="$(python3 - "$root" "$bundle" "$pin" "$parent" "$@" <<'PY'
import sys, tempfile, shutil, hashlib, re
from pathlib import Path
root, bundle, pin, parent, *args = sys.argv[1:]
sys.path.insert(0,root+"/scripts")
from noel_dev_baseline import private_dir, verify, read_private, write_private
bundle=private_dir(bundle)
parent=private_dir(parent)
verify(bundle,pin)
work=Path(tempfile.mkdtemp(prefix="candidate-",dir=parent))
try:
    inputs=work/"inputs"
    inputs.mkdir(mode=0o700)
    approved=work/"baseline"
    approved.mkdir(mode=0o700)
    for name in ("roles.sql","schema.sql","manifest.json"):
        write_private(approved/name,read_private(bundle,name))
    verify(approved,pin)
    for i,label in enumerate(("candidate","fixture","validation")[:len(args)//2]):
        file=Path(args[2*i])
        expected=args[2*i+1]
        if not re.fullmatch(r"[A-Za-z0-9_.-]+\.sql",file.name) or file.is_symlink() or not file.is_file():
            raise ValueError("Expected regular reviewed SQL file")
        data=file.read_bytes()
        if not data or hashlib.sha256(data).hexdigest()!=expected:
            raise ValueError("SQL input digest mismatch: "+label)
        target=inputs/label
        target.mkdir(mode=0o700)
        write_private(target/file.name,data)
    (work/"tmp").mkdir(mode=0o700)
    (work/"diagnostics").mkdir(mode=0o700)
    print(work)
except BaseException:
    shutil.rmtree(work)
    raise
PY
)"
cleanup() { rm -rf "$work/baseline" "$work/inputs" "$work/tmp"; }
trap cleanup EXIT
candidate="$work/inputs/candidate/$(basename "$1")"
args=(--migration-version "$version" --release-lane "$lane" --candidate-migration "$candidate" --roles-dump "$work/baseline/roles.sql" --schema-dump "$work/baseline/schema.sql" --artifacts-dir "$work/diagnostics")
if [[ $# -ge 4 ]]; then args+=(--candidate-fixture "$work/inputs/fixture/$(basename "$3")"); fi
if [[ $# -eq 6 ]]; then args+=(--candidate-validation "$work/inputs/validation/$(basename "$5")"); fi
printf 'manifest_sha256=%s\nlane=%s\nversion=%s\ncandidate_sha256=%s\n' "$pin" "$lane" "$version" "$2" >"$work/receipt.txt"
if [[ $# -ge 4 ]]; then printf 'fixture_sha256=%s\n' "$4" >>"$work/receipt.txt"; fi
if [[ $# -eq 6 ]]; then printf 'validation_sha256=%s\n' "$6" >>"$work/receipt.txt"; fi
export TMPDIR="$work/tmp"
cd "$root"
if bash scripts/validate-production-schema-clone.sh "${args[@]}" >"$work/diagnostics/local-candidate.log" 2>&1; then
  printf 'result=PASS\n' >>"$work/receipt.txt"
  echo "PASS ordinary local candidate test; receipt: $work/receipt.txt"
else
  printf 'result=FAIL\n' >>"$work/receipt.txt"
  echo "FAIL ordinary local candidate test; private diagnostics: $work/diagnostics" >&2
  exit 1
fi
