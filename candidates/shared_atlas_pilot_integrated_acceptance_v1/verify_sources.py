#!/usr/bin/env python3
"""Verify exact held source snapshots. Does not connect to any database."""
from pathlib import Path
import hashlib,json,subprocess,sys
HERE=Path(__file__).resolve().parent
ROOT=HERE.parents[1]
pins=json.loads((HERE/"source-pins.json").read_text())
assert [p["pr"] for p in pins]==[3745,3743,3739]
def blob(data):return hashlib.sha1(b"blob "+str(len(data)).encode()+b"\0"+data).hexdigest()
planning=ROOT/"supabase/migrations/20261213153253_atlas_native_person_planning_v1.sql"
assert blob(planning.read_bytes())=="f209b55931dd3ab90573bb62d15054c36f4d0180", "Canonical native Person planning source drift"
def get(p,name):
 f=p["files"][name]
 data=subprocess.check_output(["git","show",p["commit"]+":"+f["path"]],cwd=ROOT)
 assert blob(data)==f["blob"],"Pinned blob mismatch"
 return data if data.endswith(b"\n") else data+b"\n"
src=b"-- DISPOSABLE INTEGRATION ONLY. Exact held source snapshots, not release SQL.\n"
post=b"-- Run before any fictional fixture. Exact component postconditions.\n"
for p in pins:
 src+=f"\n-- EXACT SOURCE PR {p['pr']} {p['commit']}\n".encode()+get(p,"candidate.sql")
 post+=f"\n-- EXACT POSTCONDITIONS PR {p['pr']} {p['commit']}\n".encode()+get(p,"postconditions.sql")
assert src==(HERE/"integration.sql").read_bytes(),"Integrated candidate differs from exact pins"
assert post==(HERE/"postconditions.sql").read_bytes(),"Integrated checks differ from exact pins"
assert src.count(b"\nBEGIN;\n")==3 and src.count(b"\nCOMMIT;\n")==3
assert b"Pilot activation held for governed operating model and runtime proof" in src
assert b"CREATE FUNCTION public.next_first_time_person_admission_self_api_v1()" in src
assert b"CREATE FUNCTION public.next_native_ledger_person_connection_self_api_v1()" in src
if "--parse" in sys.argv:
 import re
 from pglast import parse_sql, parse_plpgsql
 for data in (src,post):
  assert parse_sql(data.decode()),"SQL grammar check failed"
 # Outer SQL parsing treats dollar-quoted function bodies as strings.
 # Check the replaced legacy functions with the real PL/pgSQL parser, using
 # the existing repository's syntax-only namespace normalization if needed.
 legacy = list(re.finditer(r"CREATE OR REPLACE FUNCTION atlas\.[a-z_0-9]+\s*\([\s\S]*?\$function\$[\s\S]*?\$function\$;",src.decode(),re.IGNORECASE))
 assert len(legacy)==15, "Expected exact fifteen legacy definitions"
 parsed=0
 for match in legacy:
  fn=match.group(0)
  if not re.search(r"\bLANGUAGE\s+plpgsql\b",fn,re.IGNORECASE):
   continue
  try:
   parse_plpgsql(fn)
  except Exception as exc:
   if "LookupExplicitNamespace only supports pg_catalog and public" not in str(exc):
    raise
   normalized=re.sub(r"\b(?:atlas|auth|ledger|reality|local_intel|household)\.","public.",fn,flags=re.IGNORECASE)
   assert normalized!=fn,"Unresolved parser namespace"
   parse_plpgsql(normalized)
  parsed+=1
 assert parsed==11, "Unexpected legacy PL/pgSQL function count"
 assert b"v_provider_key !~ '^[a-z0-9][a-z0-9_:-]{0,79}$'" in src,"Exact anchored provider regex missing"
 print("PASS outer SQL and replaced legacy PL/pgSQL grammar; current-schema execution still required")
print("PASS exact held source pins and postconditions, canonical planning prerequisite pinned; NOT runtime acceptance")
