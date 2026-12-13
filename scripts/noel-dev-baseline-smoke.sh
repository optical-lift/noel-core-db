#!/usr/bin/env bash
set -euo pipefail
umask 077
[[ $# == 3 ]] || { echo 'usage: noel-dev-baseline-smoke.sh BUNDLE APPROVED_MANIFEST_SHA256 PRIVATE_ARTIFACT_DIR' >&2; exit 2; }
root="$(cd "$(dirname "$0")/.." && pwd)"
bundle="$(cd "$1" && pwd)"
pin="$2"
artifacts="$(cd "$3" && pwd)"
for name in NOEL_CORE_DATABASE_URL DATABASE_URL SUPABASE_DB_URL SUPABASE_ACCESS_TOKEN SUPABASE_SERVICE_ROLE_KEY SUPABASE_SECRET_KEY; do
  [[ -z "$(printenv "$name" || true)" ]] || { echo 'Refusing inherited database or API credentials' >&2; exit 1; }
done
python3 "$root/scripts/noel_dev_baseline.py" verify "$bundle" --approved-manifest-sha256 "$pin"
python3 - "$root" "$artifacts" <<'PY'
import sys
sys.path.insert(0,sys.argv[1]+"/scripts")
from noel_dev_baseline import private_dir
private_dir(sys.argv[2])
PY
[[ "$(supabase --version | tail -n1)" == 2.116.0 ]]
command -v psql >/dev/null
docker info >/dev/null 2>&1
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
version="$(date -u +%Y%m%d%H%M%S)"
probe="$work/$(printf '%s_shared_development_baseline_smoke.sql' "$version")"
cat > "$probe" <<'SQL'
DO $baseline$
BEGIN
 IF current_setting('server_version_num')::integer NOT BETWEEN 170000 AND 179999 THEN
   RAISE EXCEPTION 'PostgreSQL 17 required';
 END IF;
 IF to_regclass('atlas.work_items') IS NULL OR to_regclass('reality.entities') IS NULL OR to_regclass('ledger.ledgers') IS NULL THEN
   RAISE EXCEPTION 'canonical development prerequisites missing';
 END IF;
END $baseline$;
SQL
cp "$bundle/roles.sql" "$bundle/schema.sql" "$bundle/manifest.json" "$work/"
python3 "$root/scripts/noel_dev_baseline.py" verify "$work" --approved-manifest-sha256 "$pin"
cd "$root"
bash scripts/validate-production-schema-clone.sh \
  --migration-version "$version" --release-lane shared \
  --candidate-migration "$probe" --roles-dump "$work/roles.sql" \
  --schema-dump "$work/schema.sql" --artifacts-dir "$artifacts" \
  >"$artifacts/development-baseline-smoke.log" 2>&1 \
  || { echo 'Baseline smoke failed; review private local diagnostics' >&2; exit 1; }
echo 'PASS disposable canonical baseline smoke; no production release'
