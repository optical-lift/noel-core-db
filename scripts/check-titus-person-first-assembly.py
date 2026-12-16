#!/usr/bin/env python3
"""Reproduce the atomic candidate from exact reviewed component blobs."""
import hashlib,json,re
from pathlib import Path
root=Path(__file__).resolve().parents[1]
directory=root/"candidates/titus_person_first_integrated_v1/"
manifest=json.loads((directory/"components.json").read_text())
parts=[]
for component in manifest["components"]:
    path=component["path"]
    data=(root/path).read_bytes()
    assert hashlib.sha1(b"blob "+str(len(data)).encode()+b"\0"+data).hexdigest()==component["blob"],path
    s=data.decode()
    assert s.startswith("BEGIN;\n") and re.search(r"\nCOMMIT;\s*$",s),path
    inner=re.sub(r"\nCOMMIT;\s*$","\n",s.removeprefix("BEGIN;\n"))
    parts.append("\n-- Component: "+path+" ("+component["blob"]+")\n"+inner)
expected="BEGIN;\n-- Atomic Person-first Titus integration. Ordered, immutable candidate components.\n"+"".join(parts)+"\nCOMMIT;\n"
assert (directory/"candidate.sql").read_text()==expected,"integrated SQL differs from ordered components"
print("PASS exact seven-component atomic assembly")
