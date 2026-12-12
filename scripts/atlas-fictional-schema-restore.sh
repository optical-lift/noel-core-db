#!/usr/bin/env bash
set -euo pipefail
: "${ATLAS_ROLES_DUMP:?}"
: "${ATLAS_SCHEMA_DUMP:?}"
db_url="${ATLAS_DISPOSABLE_DATABASE_URL:-postgresql://postgres:postgres@127.0.0.1:54322/postgres}"
test -s "$ATLAS_ROLES_DUMP" && test -s "$ATLAS_SCHEMA_DUMP"
case "$db_url" in postgresql://*127.0.0.1:54322/*|postgresql://*localhost:54322/*) ;; *) echo "restore target must be local Supabase PostgreSQL" >&2; exit 2;; esac
sanitized="$(mktemp)"
trap 'rm -f "$sanitized"' EXIT
python3 - "$ATLAS_SCHEMA_DUMP" "$sanitized" <<'PY'
import re,sys
from pathlib import Path
source,target=map(Path,sys.argv[1:]); pattern=re.compile(r'^\s*ALTER TABLE .+ (DISABLE|ENABLE) TRIGGER ALL;\s*$')
target.write_text("".join(line for line in source.read_text(encoding="utf-8").splitlines(keepends=True) if not pattern.match(line)),encoding="utf-8")
PY
psql --no-psqlrc --set ON_ERROR_STOP=1 "$db_url" -f "$ATLAS_ROLES_DUMP"
psql --no-psqlrc --set ON_ERROR_STOP=1 "$db_url" -f "$sanitized"
actual="$(psql --no-psqlrc --set ON_ERROR_STOP=1 -At "$db_url" -c 'select current_database();')"
test "$actual" = postgres
echo "PASS disposable schema restore: $actual"
