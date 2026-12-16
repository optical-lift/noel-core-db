#!/usr/bin/env python3
"""Verify the production candidate is an exact composite of pinned pilot sources."""
import argparse,hashlib,json,re,subprocess
from pathlib import Path
HERE=Path(__file__).resolve().parent
ROOT=HERE.parents[1]
def blob(data):return hashlib.sha1(b'blob '+str(len(data)).encode()+b'\0'+data).hexdigest()
def source(commit,path,pin):
 data=subprocess.check_output(['git','show',f'{commit}:{path}'],cwd=ROOT)
 assert blob(data)==pin,f'exact source blob mismatch: {path}'
 if not data.endswith(b'\n'):data+=b'\n'
 assert len(re.findall(rb'(?im)^\s*BEGIN\s*;\s*$',data))==1,f'outer begin drift: {path}'
 assert len(re.findall(rb'(?im)^\s*COMMIT\s*;\s*$',data))==1,f'outer commit drift: {path}'
 text=data.decode()
 text=re.sub(r'(?im)^\s*BEGIN\s*;\s*\n','',text,count=1)
 text=re.sub(r'(?im)^\s*COMMIT\s*;\s*\n?\s*$','',text,count=1)
 return text.rstrip()+'\n'

def verify_allocation_reconciliation():
 """Reproduce both installed and combined bodies from immutable source, not a trusted hash alone."""
 base_path='supabase/migrations/20261119041328_atlas_native_intake_responsibility_v1.sql'
 release_path='supabase/migrations/20261215041741_shared_atlas_delegated_ledger_work_v1.sql'
 historical_path='candidates/shared_atlas_pilot_operational_authority_v1/allocation_guard.sql'
 current_path='candidates/shared_atlas_pilot_operational_authority_v1/allocation_guard_current_schema.sql'
 def checked(path,pin):
  data=(ROOT/path).read_bytes()
  assert blob(data)==pin,f'Allocation reconciliation input drift: {path}'
  return data.decode()
 def body(sql):
  return re.search(r'CREATE OR REPLACE FUNCTION atlas\.guard_work_allocation_responsibility_establishment_v2\(\)[\s\S]*?AS (\$\w+\$)([\s\S]*?)\1;',sql)[2]
 def digest(text):return hashlib.md5(text.encode()).hexdigest()
 base=body(checked(base_path,'5fc59a4d3c3d24083037456bf3c488ae9318f3b6'))
 release=checked(release_path,'3dbc32ad42f41a242ef61ec6a4d6f2f074df3dff')
 historical=body(checked(historical_path,'b40eb6e82cfde5f94c44d00077af8be978c317ea'))
 current=checked(current_path,'6301c03b9358d1a1149851266fd7ce61536e6349')
 assert digest(base)=='411b87c710cee0e49ddbae84bf95e3f2'
 assert digest(historical)=='7e87ad31e3ca83bc9e6af8ed7aae3971'
 for key in ('intake','direct_root','direct_sender'):
  def literal(suffix):
   return re.search(key+'_'+suffix+r":='((?:[^']|'')*)';",release)[1].replace("''","'")
  old,new=literal('old'),literal('new')
  assert base.count(old)==historical.count(old)==1,key
  base=base.replace(old,new)
  historical=historical.replace(old,new)
 assert digest(base)=='7f0621ede81e6f9cf43475d661a91bad'
 assert digest(historical)=='0040a1a9d743af044546fa56bf73cc7c'
 assert body(current)==historical,'Installed delegated Ledger Work branch or pilot delta lost'
 assert "'7f0621ede81e6f9cf43475d661a91bad'" in current
 assert "'0040a1a9d743af044546fa56bf73cc7c'" in current
 assert "after_meta IS DISTINCT FROM before_meta" in current
 print('PASS exact current-schema allocation guard reconciliation: all three installed actor checks and held pilot delta retained; runtime acceptance still required')

def main():
 ap=argparse.ArgumentParser();ap.add_argument('--parse',action='store_true');args=ap.parse_args()
 pins=json.loads((HERE/'source-pins.json').read_text())
 verify_allocation_reconciliation()
 assert pins['releaseLane']=='atlas' and pins['migrationName']=='atlas_los_domos_operational_pilot_v1'
 preamble='''-- Atlas-owned Los Domos operational pilot candidate.\n-- Reproducible composite of accepted source candidates listed in source-pins.json.\n-- Source bodies are preserved; their transaction wrappers are omitted so one\n-- canonical transaction boundary owns the generated migration.\n-- No Person, Organization, Ledger, responsibility, membership, fixture, or evidence is seeded.\nBEGIN;\n'''
 expected=preamble
 for item in pins['sources']:
  expected+=f"\\n-- SOURCE {item['role']}; commit {item['commit']}; {item['path']}; blob {item['blob']}\\n".replace('\\n','\n')
  expected+=source(item['commit'],item['path'],item['blob'])
 expected+='\nCOMMIT;\n'
 candidate=(HERE/'candidate.sql').read_text()
 assert candidate==expected,'production candidate differs from exact pinned source composition'
 public_pilot_signatures=[
  'public.read_institutional_pilot_sponsor_self_api_v1(uuid)',
  'public.respond_institutional_pilot_sponsor_self_api_v1(uuid,text)',
  'public.admit_institutional_pilot_native_onboarding_self_api_v1(uuid,uuid)',
  'public.read_institutional_pilot_activation_self_api_v1(uuid)',
  'public.respond_institutional_pilot_activation_self_api_v1(uuid,text)',
  'public.activate_institutional_pilot_native_ledger_self_api_v1(uuid)',
  'public.revoke_institutional_pilot_standing_scope_self_api_v1(uuid,text)',
  'public.read_institutional_pilot_original_work_results_self_api_v1(uuid,uuid,uuid,integer)',
  'public.read_institutional_pilot_connection_management_self_api_v1(uuid,uuid)',
 ]
 for sig in public_pilot_signatures:
  name=sig.split('(',1)[0].split('.',1)[1]
  assert re.search(r'CREATE(?: OR REPLACE)? FUNCTION public\.'+re.escape(name)+r'\s*\(',candidate,re.I),f'missing public pilot wrapper: {sig}'
  assert f"'{sig}'" in (HERE/'postconditions.sql').read_text(),f'missing exact clone identity/ACL assertion: {sig}'
 actual_public_pilot_names=re.findall(r'CREATE(?: OR REPLACE)? FUNCTION public\.([a-z_0-9]*institutional_pilot[a-z_0-9_]*)\s*\(',candidate,re.I)
 assert sorted(actual_public_pilot_names)==sorted(sig.split('(',1)[0].split('.',1)[1] for sig in public_pilot_signatures),'public pilot wrapper set differs from the exact nine signatures'
 post='-- Disposable current-schema clone checks only; never production data.\n'
 for item in pins['postconditions']:
  data=subprocess.check_output(['git','show',f"{item['commit']}:{item['path']}"],cwd=ROOT)
  assert blob(data)==item['blob'],f"postcondition source blob mismatch: {item['path']}"
  if not data.endswith(b'\n'):data+=b'\n'
  post+=f"\\n-- POSTCONDITIONS {item['role']}; commit {item['commit']}; {item['path']}; blob {item['blob']}\\n".replace('\\n','\n')+data.decode()
 post+='\n'+(HERE/'governor-postconditions.sql').read_text()
 assert blob((HERE/'governor-postconditions.sql').read_bytes())==pins['governorPostconditionsBlob']
 post=post.replace(" IF (SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace\n   WHERE n.nspname='public' AND p.proname LIKE '%institutional_pilot%')<>3 THEN\n  RAISE EXCEPTION 'Unexpected public pilot entrypoint';\n END IF;\n", " -- The three admission wrappers above remain present. This composed package\n -- also installs the six signed activation/operations wrappers from later\n -- pinned stages, so validate the exact complete nine-function surface.\n FOREACH v_sig IN ARRAY ARRAY[\n  'public.read_institutional_pilot_sponsor_self_api_v1(uuid)',\n  'public.respond_institutional_pilot_sponsor_self_api_v1(uuid,text)',\n  'public.admit_institutional_pilot_native_onboarding_self_api_v1(uuid,uuid)',\n  'public.read_institutional_pilot_activation_self_api_v1(uuid)',\n  'public.respond_institutional_pilot_activation_self_api_v1(uuid,text)',\n  'public.activate_institutional_pilot_native_ledger_self_api_v1(uuid)',\n  'public.revoke_institutional_pilot_standing_scope_self_api_v1(uuid,text)',\n  'public.read_institutional_pilot_original_work_results_self_api_v1(uuid,uuid,uuid,integer)',\n  'public.read_institutional_pilot_connection_management_self_api_v1(uuid,uuid)'\n ] LOOP\n  IF to_regprocedure(v_sig) IS NULL\n   OR NOT has_function_privilege('authenticated',v_sig,'EXECUTE')\n   OR has_function_privilege('anon',v_sig,'EXECUTE')\n   OR has_function_privilege('service_role',v_sig,'EXECUTE') THEN\n   RAISE EXCEPTION 'Exact signed pilot wrapper identity/ACL failed: %',v_sig;\n  END IF;\n END LOOP;\n IF (SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace\n   WHERE n.nspname='public' AND p.proname LIKE '%institutional_pilot%')<>9 THEN\n  RAISE EXCEPTION 'Unexpected public pilot entrypoint outside exact nine-function surface';\n END IF;\n", 1)
 assert (HERE/'postconditions.sql').read_text()==post,'clone postconditions differ from exact pins'
 for name,pin in [('candidate.sql',pins['candidateBlob']),('postconditions.sql',pins['postconditionsBlob'])]:
  assert blob((HERE/name).read_bytes())==pin,f'{name} checksum mismatch'
 if args.parse:
  from pglast import parse_sql,parse_plpgsql
  for name in ('candidate.sql','postconditions.sql'):
   assert parse_sql((HERE/name).read_text()),f'outer SQL grammar failed: {name}'
  src=candidate
  matches=list(re.finditer(r'CREATE(?:\s+OR\s+REPLACE)?\s+FUNCTION\s+[a-z_]+\.[a-z_0-9]+\s*\([\s\S]*?\$(fn|function)\$[\s\S]*?\$\1\$;',src,re.I))
  parsed=0
  for m in matches:
   fn=m.group()
   if not re.search(r'\bLANGUAGE\s+plpgsql\b',fn,re.I):continue
   try:parse_plpgsql(fn)
   except Exception as exc:
    if 'LookupExplicitNamespace only supports pg_catalog and public' not in str(exc):raise
    fixed=re.sub(r'\b(?:atlas|auth|ledger|reality|compatibility)\.', 'public.',fn,flags=re.I)
    assert fixed!=fn
    parse_plpgsql(fixed)
   parsed+=1
  assert parsed>20,'Expected replaced PL/pgSQL source set'
  print(f'PASS exact 12-source composite and SQL/PLpgSQL grammar ({parsed} functions); current-schema clone still required')
 print('PASS production candidate contains no fixture or synthetic authority; clone checks remain separate')
if __name__=='__main__':main()
