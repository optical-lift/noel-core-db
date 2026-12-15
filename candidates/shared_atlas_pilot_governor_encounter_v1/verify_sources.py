#!/usr/bin/env python3
"""Held source pins and PostgreSQL grammar, no database access."""
import ast,hashlib,re
from pathlib import Path
from pglast import parse_sql,parse_plpgsql
HERE=Path(__file__).resolve().parent
pins={
  "operational_authority_boundary.sql":"f7a10ba727144f17e6d743059fca3f217e1a7bc7",
  "connection_management.sql":"c50bb2741d6525803fcb27e921fbbc25abe80693",
  "governor_readers.sql": "5d0408b4c7a21c43ff1c20b3769d44d5d4484102",
  "standing_choices.sql": "718e3ffb10a5944d9b8ac7d797ec76a8d06fa001",
  "signed_probe.py": "c9eb63a1937c9d4a6aaeb6b68207200493a7fc67"
}
for name,pin in pins.items():
 data=(HERE/name).read_bytes()
 assert hashlib.sha1(b"blob "+str(len(data)).encode()+b"\0"+data).hexdigest()==pin,name
 if name.endswith(".py"):
  ast.parse(data.decode(),filename=name)
  continue
 src=data.decode()
 assert parse_sql(src),name
 matches=list(re.finditer(r"CREATE(?:\s+OR\s+REPLACE)?\s+FUNCTION\s+[a-z_]+\.[a-z_0-9]+\s*\([\s\S]*?\$(fn|function)\$[\s\S]*?\$\1\$;",src,re.I))
 assert len(matches)=={"operational_authority_boundary.sql":2,"connection_management.sql":1,"governor_readers.sql":4,"standing_choices.sql":1}[name],name
 for m in matches:
  fn=m.group()
  if not re.search(r"\bLANGUAGE\s+plpgsql\b",fn,re.I):continue
  try:parse_plpgsql(fn)
  except Exception as exc:
   if "LookupExplicitNamespace only supports pg_catalog and public" not in str(exc):raise
   parse_plpgsql(re.sub(r"\b(?:atlas|auth|ledger|reality|compatibility)\.","public.",fn,flags=re.I))
print("PASS exact held governor source and grammar; runtime acceptance still required")
