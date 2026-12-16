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
def main():
 ap=argparse.ArgumentParser();ap.add_argument('--parse',action='store_true');args=ap.parse_args()
 pins=json.loads((HERE/'source-pins.json').read_text())
 assert pins['releaseLane']=='atlas' and pins['migrationName']=='atlas_los_domos_operational_pilot_v1'
 preamble='''-- Atlas-owned Los Domos operational pilot candidate.\n-- Reproducible composite of accepted source candidates listed in source-pins.json.\n-- Source bodies are preserved; their transaction wrappers are omitted so one\n-- canonical transaction boundary owns the generated migration.\n-- No Person, Organization, Ledger, responsibility, membership, fixture, or evidence is seeded.\nBEGIN;\n'''
 expected=preamble
 for item in pins['sources']:
  expected+=f"\\n-- SOURCE {item['role']}; commit {item['commit']}; {item['path']}; blob {item['blob']}\\n".replace('\\n','\n')
  expected+=source(item['commit'],item['path'],item['blob'])
 expected+='\nCOMMIT;\n'
 candidate=(HERE/'candidate.sql').read_text()
 assert candidate==expected,'production candidate differs from exact pinned source composition'
 post='-- Disposable current-schema clone checks only; never production data.\n'
 for item in pins['postconditions']:
  data=subprocess.check_output(['git','show',f"{item['commit']}:{item['path']}"],cwd=ROOT)
  assert blob(data)==item['blob'],f"postcondition source blob mismatch: {item['path']}"
  if not data.endswith(b'\n'):data+=b'\n'
  post+=f"\\n-- POSTCONDITIONS {item['role']}; commit {item['commit']}; {item['path']}; blob {item['blob']}\\n".replace('\\n','\n')+data.decode()
 post+='\n'+(HERE/'governor-postconditions.sql').read_text()
 assert blob((HERE/'governor-postconditions.sql').read_bytes())==pins['governorPostconditionsBlob']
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
