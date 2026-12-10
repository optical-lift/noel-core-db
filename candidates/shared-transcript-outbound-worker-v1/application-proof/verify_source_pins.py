"""Pin every proof-only source snapshot by exact Git blob identity."""
import hashlib
import json
from pathlib import Path
root=Path(__file__).resolve().parent
m=json.loads((root/"source-pins.json").read_text())
def blob(path):
    b=path.read_bytes()
    return hashlib.sha1(b"blob "+str(len(b)).encode()+b"\0"+b).hexdigest()
assert set(p.name for p in (root/"source").iterdir() if p.is_file())==set(m["source"])
for name,sha in m["source"].items():
    assert blob(root/"source"/name)==sha,name
assert blob(root/"verify_private_callback_application_signed.py")==m["previous_application_helper_blob"]
print("PASS exact Transcript Core and previously reviewed proof helper source pins")
