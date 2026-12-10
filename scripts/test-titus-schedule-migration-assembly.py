#!/usr/bin/env python3
"""Execute the schedule migration assembly block from the protected workflow.

This uses harmless SQL fixtures and the actual workflow shell source. It is a
source-only regression: no database, credentials, protected execution or
candidate content are required.
"""
from __future__ import annotations
import os
from pathlib import Path
import re
import subprocess
import tempfile
import textwrap

ROOT = Path(__file__).resolve().parents[1]
WORKFLOW = ROOT / ".github/workflows/production-schema-clone-validation.yml"
source = WORKFLOW.read_text(encoding="utf-8")
marker = '# Exact scheduled Offering acceptance package, admitted only through'
start = source.index(marker)
compose = source.index('              printf', start)
block_start = source.rfind('            {', start, compose)
block_end_marker = '            } > "$candidate_migration"'
block_end = source.index(block_end_marker, compose) + len(block_end_marker)
snippet = textwrap.dedent(source[block_start:block_end])
if r"printf '%s\\n'" in snippet or r"printf '\\n'" in snippet:
    raise SystemExit("source regression: assembly still contains double-escaped newlines")

names = [
    "u1/titus_account_context_candidate.sql",
    "u1/titus_institution_account_admission_issuer_candidate.sql",
    "matrix/ledger_correspondence.sql",
    "matrix/candidate.sql",
    "matrix/receipt_discovery.sql",
    "matrix/offering_binding.sql",
    "matrix/offering_lifecycle.sql",
    "matrix/participation.sql",
    "matrix/classroom_issuance.sql",
    "matrix/classroom_discovery.sql",
    "schedule/candidate.sql",
]
with tempfile.TemporaryDirectory(prefix="titus-schedule-assembly-source-") as tmp:
    root = Path(tmp)
    u1 = root / "u1"
    matrix = root / "matrix"
    schedule = root / "schedule"
    out = root / "composed.sql"
    fixture_bytes = {}
    for i, name in enumerate(names, start=1):
        path = root / name
        path.parent.mkdir(parents=True, exist_ok=True)
        data = f"-- source-{i}\n".encode()
        path.write_bytes(data)
        fixture_bytes[name] = data
    env = os.environ.copy()
    env.update({"u1": str(u1), "matrix": str(matrix), "schedule": str(schedule),
                "candidate_migration": str(out),
                "MIGRATION_VERSION": "held-titus-scheduled-offering-delivery"})
    subprocess.run(["bash", "-c", "set -euo pipefail\n" + snippet], env=env, check=True)
    expected = b"SET app.shared_course_clone = 'approved';\n\n" + b"\n".join(fixture_bytes[name] for name in names)
    actual = out.read_bytes()
    if actual != expected:
        raise SystemExit("source regression: extracted workflow assembly emitted unexpected migration bytes")
print("PASS extracted workflow migration assembly emits real line breaks")
