#!/usr/bin/env python3
"""Execute the actual capacity catalog postconditions on disposable PostgreSQL 17."""
from __future__ import annotations
import os, re, subprocess, tempfile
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
 ('missing authenticated grant','REVOKE EXECUTE ON FUNCTION public.shared_teaching_institution_offering_capacity_set_self_api_v1(uuid,integer,uuid) FROM authenticated;','authenticated_execute','public.shared_teaching_institution_offering_capacity_set_self_api_v1(uuid,integer,uuid)'),
 ('unauthorized anonymous grant','GRANT EXECUTE ON FUNCTION public.shared_teaching_institution_offering_capacity_set_self_api_v1(uuid,integer,uuid) TO anon;','anonymous_nonexecution','public.shared_teaching_institution_offering_capacity_set_self_api_v1(uuid,integer,uuid)'),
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
