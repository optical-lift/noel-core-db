#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
image="${PRACTICE_TEST_IMAGE:-postgres:17}"
command -v docker >/dev/null || { echo "Docker CLI not found." >&2; exit 2; }
docker info >/dev/null || { echo "Cannot reach Docker. Start Docker Desktop and wait for it to finish starting, then retry." >&2; exit 2; }
docker image inspect "$image" >/dev/null || { echo "Cannot inspect local image $image. No image pulled." >&2; exit 2; }
cid="$(docker run --pull never --network none --rm -d -e POSTGRES_HOST_AUTH_METHOD=trust "$image")"
trap 'docker stop "$cid" >/dev/null 2>&1 || true' EXIT
for i in {1..60}; do
 if docker exec "$cid" pg_isready -h 127.0.0.1 -U postgres >/dev/null 2>&1; then break; fi
 sleep 1
done
docker exec "$cid" pg_isready -h 127.0.0.1 -U postgres >/dev/null
cat practice_reference_fixture.sql shared_practice_reference_v1.sql practice_reference_checks.sql | docker exec -i "$cid" psql -X -v ON_ERROR_STOP=1 -U postgres -d postgres -q
