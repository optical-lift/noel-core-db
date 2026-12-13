#!/usr/bin/env bash
set -euo pipefail
: "${ATLAS_ROLES_DUMP:?}"
: "${ATLAS_SCHEMA_DUMP:?}"
db_url="${ATLAS_DISPOSABLE_DATABASE_URL:-postgresql://postgres:postgres@127.0.0.1:54322/postgres}"
test -s "$ATLAS_ROLES_DUMP" && test -s "$ATLAS_SCHEMA_DUMP"
case "$db_url" in postgresql://*127.0.0.1:54322/*|postgresql://*localhost:54322/*) ;; *) echo "restore target must be local Supabase PostgreSQL" >&2; exit 2;; esac
sanitized="$(mktemp)"
trap 'rm -f "$sanitized"' EXIT
python3 scripts/atlas-fictional-schema-sanitize.py "$ATLAS_SCHEMA_DUMP" "$sanitized"
psql --no-psqlrc --set ON_ERROR_STOP=1 "$db_url" -f "$ATLAS_ROLES_DUMP"
psql --no-psqlrc --set ON_ERROR_STOP=1 "$db_url" -f "$sanitized"
# Supabase's restored default privileges can grant EXECUTE to anon even when
# production's exact function ACL excludes anon. Reproduce the live ACL boundary
# for this one invitation redemption function inside the disposable clone.
psql --no-psqlrc --set ON_ERROR_STOP=1 "$db_url" --command='REVOKE ALL ON FUNCTION public.redeem_personal_atlas_complimentary_test_self_api_v1(text) FROM anon'
actual="$(psql --no-psqlrc --set ON_ERROR_STOP=1 -At "$db_url" -c 'select current_database();')"
test "$actual" = postgres
echo "PASS disposable schema restore: $actual"
