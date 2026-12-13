#!/usr/bin/env python3
"""Execute the actual capacity catalog postconditions on disposable PostgreSQL 17."""
from __future__ import annotations
import os, re, subprocess, tempfile
import json
from pathlib import Path

root=Path(__file__).resolve().parent
sql=root/'postconditions.sql'
fixture=root/'postconditions.pg17-fixture.sql'
db=os.environ.get('CAPACITY_CATALOG_TEST_DATABASE_URL')
if not db: raise SystemExit('CAPACITY_CATALOG_TEST_DATABASE_URL is required')
if not re.fullmatch(r'postgres(?:ql)?://[^@]+@(?:127\.0\.0\.1|localhost):[0-9]+/postgres',db):
    raise SystemExit('catalog regression accepts only loopback disposable PostgreSQL')

def psql(args, *, check=True):
    return subprocess.run(['psql',db,'-X','-v','ON_ERROR_STOP=1','-v','VERBOSITY=verbose',*args],
      text=True,capture_output=True,check=check)

setup=psql(['-f',str(fixture)])
assert setup.returncode==0,setup.stderr
version=psql(['-At','-c','SHOW server_version']).stdout.strip()
assert version.startswith('17.'),f'PostgreSQL 17 required, got {version}'

# Exercise the exact psql -At serialization used by the production private witness.
bare_true=psql(['-At','-c','SELECT true']).stdout.strip()
bare_false=psql(['-At','-c','SELECT false']).stdout.strip()
json_true=psql(['-At','-c','SELECT to_jsonb(true)']).stdout.strip()
json_false=psql(['-At','-c','SELECT to_jsonb(false)']).stdout.strip()
assert (bare_true,bare_false,json_true,json_false)==('t','f','true','false'),(
    'PostgreSQL boolean serialization changed',bare_true,bare_false,json_true,json_false)
assert json.loads(json_true) is True and json.loads(json_false) is False
print('PASS actual psql -At boolean serialization bare=t/f JSON=true/false')

history_targets={
    'admission':('atlas.teaching_course_offering_admission_events_v1','admission_event_id'),
    'capacity':('atlas.teaching_course_offering_capacity_events_v1','capacity_event_id'),
    'release':('atlas.teaching_course_offering_seat_release_events_v1','seat_release_event_id'),
}
def witness(sql):
    result=psql(['-At','-c',sql])
    value=json.loads(result.stdout.strip())
    return value
def serialized_exists(table,key,event_id):
    assert (table,key) in history_targets.values(),(table,key)
    assert re.fullmatch(r'[0-9a-f-]{36}',event_id)
    value=witness(f"SELECT to_jsonb(EXISTS(SELECT 1 FROM {table} WHERE {key}='{event_id}'::uuid))")
    assert type(value) is bool,('history existence witness must decode to JSON boolean',value)
    return value
def resolve_history(event_id):
    matches=[kind for kind,(table,key) in history_targets.items() if serialized_exists(table,key,event_id)]
    if len(matches)!=1:
        raise ValueError('missing_event' if not matches else 'ambiguous_event')
    return matches[0]

expected_events={
    'admission':'00000000-0000-4000-8000-000000000801',
    'capacity':'00000000-0000-4000-8000-000000000802',
    'release':'00000000-0000-4000-8000-000000000803',
}
for kind,event_id in expected_events.items():
    assert resolve_history(event_id)==kind,(kind,event_id)
assert not serialized_exists(*history_targets['admission'],'00000000-0000-4000-8000-000000000898')
try:
    resolve_history('00000000-0000-4000-8000-000000000898')
except ValueError as error:
    assert str(error)=='missing_event'
else: raise AssertionError('missing event must fail closed')
try:
    resolve_history('00000000-0000-4000-8000-000000000899')
except ValueError as error:
    assert str(error)=='ambiguous_event'
else: raise AssertionError('ambiguous cross-relation event must fail closed')
print('PASS actual JSON-parsing witness exact admission/capacity/release lookup, missing and ambiguous events')

def row_snapshot(kind,event_id):
    table,key=history_targets[kind]
    value=witness(f"SELECT to_jsonb(h) FROM {table} h WHERE {key}='{event_id}'::uuid")
    assert isinstance(value,dict),('history row witness must be a JSON object',kind)
    return value
def assert_authenticated_update_denied(kind,event_id):
    table,key=history_targets[kind]
    before=row_snapshot(kind,event_id)
    sql=f"""BEGIN;
SET LOCAL ROLE authenticated;
DO $capacity_witness$
DECLARE denied_sqlstate text;
BEGIN
  BEGIN
    UPDATE {table} SET {key}={key} WHERE {key}='{event_id}'::uuid;
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS denied_sqlstate = RETURNED_SQLSTATE;
  END;
  RAISE NOTICE 'TITUS_CAPACITY_MUTATION_SQLSTATE=%',coalesce(denied_sqlstate,'none');
END
$capacity_witness$;
ROLLBACK;"""
    result=psql(['-c',sql],check=False)
    assert result.returncode==0,(kind,'explicit denial transaction did not complete and roll back',result.stderr)
    assert re.search(r'TITUS_CAPACITY_MUTATION_SQLSTATE=42501(?:\s|$)',result.stderr),(
        kind,'application-role denial must be SQLSTATE 42501',result.stderr)
    after=row_snapshot(kind,event_id)
    assert after==before,(kind,'history changed across denied update')
    print(f'PASS actual PostgreSQL authenticated UPDATE denial {kind} SQLSTATE=42501 history-preserved=true')
for kind,event_id in expected_events.items():
    assert_authenticated_update_denied(kind,event_id)

def run_post(source=sql, mutate=''):
    with tempfile.NamedTemporaryFile('w',suffix='.sql') as f:
        if mutate: f.write(mutate+'\n')
        f.write(f'\\i {source}\n');f.flush()
        return psql(['-1','-f',f.name],check=False)

# Prove PostgreSQL's actual oidvector lower bound and the normalized comparison.
probe=psql(['-At','-F','|','-c',"""SELECT array_lower(p.proargtypes::oid[],1),
 array_lower(ARRAY['uuid'::regtype::oid,'integer'::regtype::oid,'uuid'::regtype::oid]::oid[],1),
 (p.proargtypes::oid[]=ARRAY['uuid'::regtype::oid,'integer'::regtype::oid,'uuid'::regtype::oid]::oid[]),
 (ARRAY(SELECT a.type_oid FROM unnest(p.proargtypes::oid[]) WITH ORDINALITY AS a(type_oid,position) ORDER BY a.position)=
  ARRAY['uuid'::regtype::oid,'integer'::regtype::oid,'uuid'::regtype::oid]::oid[])
 FROM pg_proc p WHERE p.oid='public.catalog_argument_vector_probe(uuid,integer,uuid)'::regprocedure"""])
assert probe.returncode==0,probe.stderr
row=probe.stdout.strip().split('|')
assert row==['0','1','f','t'],f'expected actual PostgreSQL oidvector mismatch and normalized equality, got {row!r}'
print('PASS PG17 oidvector reproduction lower_bounds=0,1 direct_equality=false normalized_equality=true')

positive=run_post()
assert positive.returncode==0,positive.stderr
receipt='PASS capacity RPC identifier catalog witness max_identifier_length=63 rpc_count=4 seat_release_name_bytes=61'
assert receipt in positive.stdout,positive.stdout
print('PASS actual corrected capacity postconditions positive catalog receipt')

# Each probe runs in a single transaction; the expected assertion failure rolls the mutation back.
cases=[
 ('missing expected function','DROP FUNCTION public.shared_teaching_institution_offering_capacity_set_self_api_v1(uuid,integer,uuid);','rpc_exact_signature','shared_teaching_institution_offering_capacity_set_self_api_v1'),
 ('incorrect argument type','DROP FUNCTION public.shared_teaching_institution_offering_capacity_set_self_api_v1(uuid,integer,uuid); CREATE FUNCTION public.shared_teaching_institution_offering_capacity_set_self_api_v1(p_offering uuid,p_learner_capacity bigint,p_request uuid) RETURNS void LANGUAGE plpgsql AS $$ BEGIN RETURN; END $$;','rpc_exact_signature','shared_teaching_institution_offering_capacity_set_self_api_v1'),
 ('incorrect argument order','DROP FUNCTION public.shared_teaching_institution_offering_capacity_set_self_api_v1(uuid,integer,uuid); CREATE FUNCTION public.shared_teaching_institution_offering_capacity_set_self_api_v1(p_learner_capacity integer,p_offering uuid,p_request uuid) RETURNS void LANGUAGE plpgsql AS $$ BEGIN RETURN; END $$;','rpc_exact_signature','shared_teaching_institution_offering_capacity_set_self_api_v1'),
 ('incorrect argument name','DROP FUNCTION public.shared_teaching_institution_offering_capacity_set_self_api_v1(uuid,integer,uuid); CREATE FUNCTION public.shared_teaching_institution_offering_capacity_set_self_api_v1(p_wrong uuid,p_learner_capacity integer,p_request uuid) RETURNS void LANGUAGE plpgsql AS $$ BEGIN RETURN; END $$;','rpc_exact_signature','shared_teaching_institution_offering_capacity_set_self_api_v1'),
 ('obsolete truncated release identifier',"CREATE FUNCTION public.shared_teaching_institution_participant_release_seat_self_api_v(p_offering uuid,p_admission_event uuid,p_request uuid) RETURNS void LANGUAGE plpgsql AS $$ BEGIN RETURN; END $$;",'obsolete_release_identifier','shared_teaching_institution_offering_seat_release_self_api_v1'),
 ('missing authenticated grant','REVOKE EXECUTE ON FUNCTION public.shared_teaching_institution_offering_capacity_set_self_api_v1(uuid,integer,uuid) FROM authenticated;','authenticated_execute','shared_teaching_institution_offering_capacity_set_self_api_v1(uuid,integer,uuid)'),
 ('unauthorized anonymous grant','GRANT EXECUTE ON FUNCTION public.shared_teaching_institution_offering_capacity_set_self_api_v1(uuid,integer,uuid) TO anon;','anonymous_nonexecution','shared_teaching_institution_offering_capacity_set_self_api_v1(uuid,integer,uuid)'),
]
for label,mutate,assertion,operation in cases:
    result=run_post(mutate=mutate)
    witness=f'TITUS_CAPACITY_CATALOG_ASSERTION assertion={assertion} operation={operation} sqlstate=P0001'
    assert result.returncode!=0,label+' unexpectedly passed'
    assert witness in result.stderr,(label,result.stderr)
    assert re.search(r'ERROR:\s+P0001:',result.stderr), (label,'actual SQLSTATE missing',result.stderr)
    print(f'PASS actual PostgreSQL negative: {label} ({assertion}, SQLSTATE P0001)')

# PostgreSQL forbids a second function with the same schema/name/input-type signature.
duplicate=psql(['-v','VERBOSITY=verbose','-c',"CREATE FUNCTION public.shared_teaching_institution_offering_capacity_set_self_api_v1(p_offering uuid,p_learner_capacity integer,p_request uuid) RETURNS void LANGUAGE plpgsql AS $$ BEGIN RETURN; END $$"],check=False)
assert duplicate.returncode!=0 and re.search(r'ERROR:\s+42723:',duplicate.stderr),duplicate.stderr
print('PASS PostgreSQL rejects duplicate matching pg_proc signature at DDL boundary (SQLSTATE 42723)')
print(f'POSTGRES_VERSION={version}')
