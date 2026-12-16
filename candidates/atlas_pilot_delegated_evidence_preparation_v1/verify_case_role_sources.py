#!/usr/bin/env python3
"""Check the exact held case-role source delta without database access."""
import hashlib
import re
from pathlib import Path
from pglast import parse_plpgsql

HERE=Path(__file__).resolve().parent
ROOT=HERE.parents[1]
MODE='atlas.institutional_pilot_practitioner_credential_mode_internal_v1'
CURRENT='atlas.institutional_pilot_case_practitioner_current_internal_v1'
LEGACY='atlas.institutional_pilot_practitioner_current_internal_v1'
legacy=(ROOT/'supabase/migrations/20260908184649_atlas_practitioner_principal_identity_separation_v1.sql').read_bytes()
assert hashlib.sha1(b'blob '+str(len(legacy)).encode()+b'\0'+legacy).hexdigest()=='f9c26ac35119e5f7b7f911cffbc40a250b5ffef5'
sources=[ROOT/'candidates'/name/'candidate.sql' for name in (
 'atlas_los_domos_operational_pilot_v1',
 'shared_atlas_pilot_reviewed_authority_admission_v1',
 'atlas_pilot_signed_evidence_review_v1',
 'atlas_pilot_delegated_evidence_preparation_v1')]
defs={}
pattern=r'CREATE(?: OR REPLACE)? FUNCTION ((?:atlas|public)\.[a-z_0-9]+)\(([\s\S]*?)\)\s*RETURNS[\s\S]*?AS (\$\w+\$)([\s\S]*?)\3;'
for p in sources:
 for m in re.finditer(pattern,p.read_text(),re.I):
  defs[m[1]]=m
overlay=sources[-1].read_text().split('DO $case_practitioner_patch$',1)[1].split('$case_practitioner_patch$;',1)[0]
literal=r"'(?:[^']|'')*'"
array=rf'({literal}(?:,{literal})*)'
row=rf"\('([^']+)','([a-f0-9]{{32}})','([a-f0-9]{{32}})',ARRAY\[{array}\],ARRAY\[{array}\]\)"
rows=re.findall(row,overlay)
assert len(rows)==8,len(rows)
def strings(value):return [m[1:-1].replace("''","'") for m in re.findall(literal,value)]
def digest(body):return hashlib.md5(body.encode()).hexdigest()
expected={
 'atlas.admit_institutional_pilot_case_internal_v1',
 'atlas.read_institutional_pilot_sponsor_internal_v1',
 'atlas.respond_institutional_pilot_sponsor_internal_v1',
 'atlas.institutional_pilot_native_case_actor_internal_v1',
 'atlas.pilot_activation_source_current_internal_v1',
 'atlas.prepare_reviewed_pilot_activation_internal_v1',
 'atlas.pilot_evidence_review_actor_context_internal_v1',
 'public.read_pilot_preparation_self_api_v1'}
assert {s.split('(')[0] for s,*_ in rows}==expected
result={name:m[4] for name,m in defs.items()}
for signature,before,after,olds,news in rows:
 name=signature.split('(')[0]
 match=defs[name]
 body=match[4]
 assert digest(body)==before,name
 old,new=strings(olds),strings(news)
 assert len(old)==len(new)>0,name
 for x,y in zip(old,new):
  assert body.count(x)==1,name
  body=body.replace(x,y)
 assert digest(body)==after,name
 # Parse the exact patched PL/pgSQL function, not just the DO envelope.
 fn=match[0].replace(match[4],body,1)
 try:parse_plpgsql(fn)
 except Exception as exc:
  if 'LookupExplicitNamespace only supports pg_catalog and public' not in str(exc):raise
  parse_plpgsql(re.sub(r'\b(?:atlas|auth|ledger|reality|compatibility)\.','public.',fn,flags=re.I))
 result[name]=body
assert {name for name,body in result.items() if LEGACY+'(' in body}=={MODE}
assert {name for name,body in result.items() if CURRENT+'(' in body}==expected-{
 'atlas.admit_institutional_pilot_case_internal_v1','public.read_pilot_preparation_self_api_v1'}
assert "'credentialMode'" in result['atlas.admit_institutional_pilot_case_internal_v1']
assert "p.basis->>'credentialMode'=credential_mode" in result[CURRENT]
assert 'enforce_practitioner_principal_identity_separation_v1' not in sources[-1].read_text()
print('PASS eight pinned held function deltas and patched grammar; exact case assignment and legacy credential boundary preserved; runtime still required')
