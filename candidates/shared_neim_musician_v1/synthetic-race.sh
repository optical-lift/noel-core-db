#!/usr/bin/env bash
# Fictional standalone database only. No production environment or credential.
set -euo pipefail
test "$PGHOST" = 127.0.0.1
test "$PGDATABASE" = neim_fixture
psql -X -v ON_ERROR_STOP=1 -q -c "insert into neim.musician_self_grants(person_entity_id) values('30000000-0000-4000-8000-000000000003')"
revision="$(psql -X -v ON_ERROR_STOP=1 -Atq -c "select initial_revision from neim.musician_self_grants where person_entity_id='30000000-0000-4000-8000-000000000003'")"
[[ "$revision" =~ ^[0-9a-f-]{36}$ ]]
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
for i in 1 2; do
 (
 psql -X -v ON_ERROR_STOP=1 -v VERBOSITY=verbose -q -c "set role authenticated; select public.fixture_claims(3,3); select public.neim_musician_self_compare_and_set_v1('$revision','{\"version\":1,\"instrument\":null,\"instruments\":{},\"practiceMarks\":[\"silent:2:$i\"]}'::jsonb)"
 ) >"$tmp/$i.log" 2>&1 &
 if [ "$i" = 1 ]; then first=$!; else second=$!; fi
done
r1=0; r2=0
wait "$first" || r1=$?
wait "$second" || r2=$?
if [ "$r1" = 0 ] && [ "$r2" != 0 ]; then
 grep -q PT409 "$tmp/2.log"
elif [ "$r2" = 0 ] && [ "$r1" != 0 ]; then
 grep -q PT409 "$tmp/1.log"
else
 cat "$tmp/1.log" "$tmp/2.log"
 exit 1
fi
test "$(psql -X -v ON_ERROR_STOP=1 -Atq -c "select count(*) from neim.musician_snapshots where person_entity_id='30000000-0000-4000-8000-000000000003' and revision<>'$revision'")" = 1
echo 'PASS: two competing CAS writes using the same revision admit exactly one'
