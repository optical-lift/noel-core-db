#!/usr/bin/env bash
set -euo pipefail
: "${ATLAS_ROLES_DUMP:?}"
: "${ATLAS_SCHEMA_DUMP:?}"
db_url="${ATLAS_DISPOSABLE_DATABASE_URL:-postgresql://postgres:postgres@127.0.0.1:54322/postgres}"
test "${db_url#*://}" != "$db_url" || true
test -s "$ATLAS_ROLES_DUMP"
test -s "$ATLAS_SCHEMA_DUMP"
case "$db_url" in postgresql://*127.0.0.1:54322/*|postgresql://*localhost:54322/*) ;; *) echo "restore target must be local Supabase PostgreSQL" >&2; exit 2;; esac
psql --no-psqlrc --set ON_ERROR_STOP=1 "$db_url" -f "$ATLAS_ROLES_DUMP"
psql --no-psqlrc --set ON_ERROR_STOP=1 "$db_url" -f "$ATLAS_SCHEMA_DUMP"
actual="$(psql --no-psqlrc --set ON_ERROR_STOP=1 -At "$db_url" -c 'select current_database();')"
test "$actual" = postgres
echo "PASS disposable schema restore: $actual"
