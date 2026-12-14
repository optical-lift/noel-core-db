#!/usr/bin/env python3
"""Exact held operational extension integrity and grammar, no DB access."""
import ast,hashlib,re
from pathlib import Path
from pglast import parse_sql,parse_plpgsql
HERE=Path(__file__).resolve().parent
pins={
  "authority.sql": "3c168aaa9c400c4109b6b58082a6c9543b03e201",
  "existing_work_operations.sql": "e8c13b9fe8e79c0be679a01aa62230b421dcffca",
  "existing_connection_operations.sql": "5e956546ff657ff486dfe33fbe38c3a3aada4afb",
  "pilot_operations.sql": "7a023c2b409d6bdfe06e5c01729cad036ea00de4",
  "postconditions.sql": "807333fe61da23ee99fdd788dc0187825b28c0f1",
  "signed_probe.py": "026428c77df4d9885ff96923105dc45cf19dc220",
  "allocation_guard.sql": "b40eb6e82cfde5f94c44d00077af8be978c317ea"
}
for name,pin in pins.items():
 data=(HERE/name).read_bytes()
 assert hashlib.sha1(b"blob "+str(len(data)).encode()+b"\0"+data).hexdigest()==pin,"Exact operational blob mismatch: "+name
 if name.endswith(".py"):
  ast.parse(data.decode(),filename=name)
  continue
 src=data.decode()
 assert parse_sql(src),name
 matches=list(re.finditer(r"CREATE(?:\s+OR\s+REPLACE)?\s+FUNCTION\s+[a-z_]+\.[a-z_0-9]+\s*\([\s\S]*?\$(fn|function)\$[\s\S]*?\$\1\$;",src,re.I))
 assert len(matches)=={"authority.sql":5,"existing_work_operations.sql":9,"existing_connection_operations.sql":3,"pilot_operations.sql":2,"postconditions.sql":0,"allocation_guard.sql":1}[name],name
 for m in matches:
  fn=m.group()
  if not re.search(r"\bLANGUAGE\s+plpgsql\b",fn,re.I):continue
  try:parse_plpgsql(fn)
  except Exception as exc:
   if "LookupExplicitNamespace only supports pg_catalog and public" not in str(exc):raise
   parse_plpgsql(re.sub(r"\b(?:atlas|auth|ledger|reality|compatibility)\.","public.",fn,flags=re.I))
print("PASS exact operational source and grammar; actual clone execution still required")
