#!/usr/bin/env python3
"""Verify exact held source snapshots. Does not connect to any database."""
from pathlib import Path
import hashlib,json,subprocess,sys
HERE=Path(__file__).resolve().parent
ROOT=HERE.parents[1]
pins=json.loads((HERE/"source-pins.json").read_text())
assert [p["pr"] for p in pins]==[3745,3743,3739]
def blob(data):return hashlib.sha1(b"blob "+str(len(data)).encode()+b"\0"+data).hexdigest()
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
 from pglast import parse_sql
 for data in (src,post):
  assert parse_sql(data.decode()),"SQL grammar check failed"
 print("PASS outer SQL grammar; PL/pgSQL execution still required")
print("PASS exact 3 immutable held sources and postconditions, ordered; NOT runtime acceptance")
