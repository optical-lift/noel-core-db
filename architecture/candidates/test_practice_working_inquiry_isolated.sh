#!/usr/bin/env bash
# Dependent isolated check for #3975 using the exact unchanged #3972 fixtures.
# Only creates a disposable network-none local Postgres container. No live DB URL,
# no credentials, no production-shaped clone, no migration or release operation.
set -euo pipefail
cd "$(dirname "$0")"
reference_sha="9d2b163cdad853ec6ff35232a05c824f0da5fa33"
image="${PRACTICE_TEST_IMAGE:-postgres:17}"
git cat-file -e "$reference_sha^{commit}" || { echo "Fetch exact Noel #3972 reference commit first." >&2; exit 2; }
command -v docker >/dev/null || { echo "Docker CLI not found." >&2; exit 2; }
docker info >/dev/null || { echo "Start Docker Desktop and wait for it to finish." >&2; exit 2; }
docker image inspect "$image" >/dev/null || { echo "Local image $image not found; no image pulled." >&2; exit 2; }
cid="$(docker run --pull never --network none --rm -d -e POSTGRES_HOST_AUTH_METHOD=trust "$image")"
trap 'docker stop "$cid" >/dev/null 2>&1 || true' EXIT
for i in {1..60}; do
 if docker exec "$cid" pg_isready -h 127.0.0.1 -U postgres >/dev/null 2>&1; then break; fi
 sleep 1
done
docker exec "$cid" pg_isready -h 127.0.0.1 -U postgres >/dev/null
{
 for name in practice_reference_fixture.sql shared_practice_reference_v1.sql practice_reference_checks.sql; do
   git show "$reference_sha:architecture/candidates/$name"
   printf '\n'
 done
 printf '\ncreate schema practice;\n'
 cat practice_private_working_inquiry_v1.sql practice_working_inquiry_checks.sql
} | docker exec -i "$cid" psql -X -v ON_ERROR_STOP=1 -U postgres -d postgres -q
