#!/usr/bin/env python3
"""Exercise both Titus migration assembly blocks from the protected workflow.

Uses harmless marker SQL only. It verifies source order and exact assembled
bytes for the classroom and scheduled Offering scopes without database access.
"""
from __future__ import annotations

import os
from pathlib import Path
import subprocess
import tempfile
import textwrap

ROOT = Path(__file__).resolve().parents[1]
WORKFLOW = ROOT / ".github/workflows/production-schema-clone-validation.yml"
source = WORKFLOW.read_text(encoding="utf-8")

MATRIX = [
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
]
SCHEDULE = MATRIX + ["schedule/candidate.sql"]
SCHEDULE_WITH_RECURRENCE = [
    "recurrence/candidates/shared-atlas-ledger-recurrence-subject-correspondence-v1/candidate.sql",
] + SCHEDULE

def extract(marker: str) -> str:
    start = source.index(marker)
    compose = source.index("              printf '%s\\n' \"SET app.shared_course_clone", start)
    block_start = source.rfind("            {", start, compose)
    block_end_marker = '            } > "$candidate_migration"'
    block_end = source.index(block_end_marker, compose) + len(block_end_marker)
    return textwrap.dedent(source[block_start:block_end])

def exercise(label: str, marker: str, ordered_sources: list[str]) -> None:
    snippet = extract(marker)
    def command(name: str) -> str:
        directory, filename = name.split("/", 1)
        if directory == "recurrence":
            return f'cat recurrence-correction/{filename}'
        variable = {"u1": "$u1", "matrix": "$matrix", "schedule": "$schedule",
                    "recurrence": "$recurrence_correction"}[directory]
        return f'cat "{variable}/{filename}"'

    positions = [snippet.index(command(name)) for name in ordered_sources]
    if positions != sorted(positions):
        raise SystemExit(f"{label}: workflow assembly order violates dependency order")

    with tempfile.TemporaryDirectory(prefix=f"titus-{label}-assembly-") as tmp:
        root = Path(tmp)
        out = root / "composed.sql"
        fixtures: dict[str, bytes] = {}
        for index, name in enumerate(ordered_sources, start=1):
            directory, filename = name.split("/", 1)
            path_root = root / ("recurrence-correction" if directory == "recurrence" else directory)
            path = path_root / filename
            path.parent.mkdir(parents=True, exist_ok=True)
            data = f"-- {label}-source-{index}\n".encode("utf-8")
            path.write_bytes(data)
            fixtures[name] = data

        env = os.environ.copy()
        env.update({
            "u1": str(root / "u1"),
            "matrix": str(root / "matrix"),
            "schedule": str(root / "schedule"),
            "recurrence_correction": str(root / "recurrence-correction"),
            "schedule_discovery_correction": str(root / "schedule-discovery-correction.sql"),
            "candidate_migration": str(out),
            "MIGRATION_VERSION": (
                "held-titus-institutional-classroom-matrix"
                if label == "classroom"
                else (
                    "held-titus-scheduled-offering-delivery-subject-correspondence"
                    if label == "schedule-with-recurrence"
                    else "held-titus-scheduled-offering-delivery"
                )
            ),
        })
        correction = root / "schedule-discovery-correction.sql"
        correction.write_bytes(b"-- schedule-discovery-correction\n")
        subprocess.run(
            ["bash", "-c", "set -euo pipefail\n" + snippet],
            env=env,
            cwd=root,
            check=True,
        )
        expected = (
            b"SET app.shared_course_clone = 'approved';\n"
            + b"".join(b"\n" + fixtures[name] for name in ordered_sources)
        )
        if label == "schedule-with-recurrence":
            expected += b"\n" + correction.read_bytes()
        if out.read_bytes() != expected:
            raise SystemExit(f"{label}: extracted workflow emitted unexpected migration bytes")

exercise(
    "classroom",
    'if [[ "$RELEASE_LANE" == "shared" && "$MIGRATION_VERSION" == "held-titus-institutional-classroom-matrix" ]]; then',
    MATRIX,
)
exercise(
    "schedule",
    "# Exact scheduled Offering acceptance package, admitted only through",
    SCHEDULE,
)
exercise(
    "schedule-with-recurrence",
    "# Exact scheduled Offering acceptance package, admitted only through",
    SCHEDULE_WITH_RECURRENCE,
)
print("PASS both extracted Titus workflow assemblies follow dependency order and emit exact fixture bytes")
