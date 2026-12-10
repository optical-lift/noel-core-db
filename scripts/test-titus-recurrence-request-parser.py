#!/usr/bin/env python3
"""Execute the protected workflow's exact owner-request parser with safe fixtures."""
from __future__ import annotations
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import textwrap

ROOT = Path(__file__).resolve().parents[1]
workflow = (ROOT / ".github/workflows/production-schema-clone-validation.yml").read_text()
readme = (ROOT / "candidates/shared-atlas-ledger-recurrence-subject-correspondence-v1/README.md").read_text()
match = re.search(r"python3 - <<'PY'\n(.*?)\n\s+PY\n", workflow, re.S)
if not match:
    raise SystemExit("protected request parser heredoc not found")
parser = textwrap.dedent(match.group(1))
body_match = re.search(r"\*\*Title:\*\* `([^`]+)`\s+```text\n(.*?)\n```", readme, re.S)
if not body_match:
    raise SystemExit("exact corrected request is absent from the candidate README")
corrected_title, corrected_body = body_match.groups()
corrected_body = corrected_body.replace(
    "reproduction_blob: f8cb04cd4b42fde27347b559aec6777ad120c5e5",
    "reproduction_blob: 541874a36566e527e909ab8e0144efd5298a413f",
).replace(
    "postconditions_blob: f37480189b098a52e43533155987e34517192a29",
    "postconditions_blob: 41ed2468526c71461228a7c84ddc24e910208454",
).replace(
    "postconditions_blob: 41ed2468526c71461228a7c84ddc24e910208454",
    "postconditions_blob: 41ed2468526c71461228a7c84ddc24e910208454\nschedule_discovery_correction_blob: b3de1f95ff36cf3a46315ad276e90e4c71d5a445",
)
old_title = "Production schema validation request: Shared Titus scheduled Offering delivery"
old_body = """diagnostic_scope: shared_titus_scheduled_offering_delivery_clone_only_v1
release_lane: shared
production_target: zirqkouammpwxlqfbsvf
candidate_sha: 839b36dc9dfcfb6aab47998875ceb0ba295d1bad
foundation_candidate_sha: 4e0585e1db414365db3f4fd957548cb64acf2d9b
schedule_sql_blob: 6f530d5ad125d074a69eaf6b9dcd411bc586da2b
fixture_blob: 0b6124ee5aaba39dfce8c34e98f4af51d5b4db47
probe_blob: 0150e5bf742c85ee3a5f00e1a09ac26d8cf7b0c3
test_blob: c6550155134b135581703717dde1a1f536afc4ae
signed_runner_blob: c0009cff32cab4fc39b36964bc8a952a19b811ae
signed_setup_blob: d5d5fe944f42085a3c4d3acfd9e7f88a4d935aae
signed_participation_blob: 9f84a64023b019c85d07926b838bc730139d9333
derived_participation_blob: 4d057865ab2b66e796edfb39d00c48b5d073e91e
derived_runner_blob: 650e590489d6a5e2a7b81be654cde96b05fb486d
derived_setup_blob: a96dff6c1bb5932abbb66a89c5d6cb76be470307
class_outline_helper_blob: 795dbf7d72ac7cf9e64e047cab2bf3e4eebbb0ef
receipt_validator_blob: edcc59a84890c0708bc5617c6996503c6fbab0f9"""

def run(title: str, body: str, accept: bool) -> dict[str, str]:
    with tempfile.TemporaryDirectory(prefix="titus-request-parser-") as td:
        output = Path(td) / "github-output"
        env = {**os.environ, "ISSUE_TITLE": title, "ISSUE_BODY": body,
               "REQUEST_ACTOR": "optical-lift", "REPO_OWNER": "optical-lift",
               "GITHUB_OUTPUT": str(output)}
        p = subprocess.run([sys.executable, "-c", parser], cwd=ROOT, env=env,
                           text=True, capture_output=True)
        if accept and p.returncode:
            raise SystemExit("exact request rejected: " + p.stderr)
        if not accept and not p.returncode:
            raise SystemExit("incorrect request was admitted")
        if not output.exists():
            return {}
        return dict(line.split("=", 1) for line in output.read_text().splitlines())

old = run(old_title, old_body, True)
if old.get("migration_version") != "held-titus-scheduled-offering-delivery" or "universal_recurrence_proof" in old:
    raise SystemExit("legacy scheduling request changed its scope or pins")
new = run(corrected_title, corrected_body, True)
if new.get("migration_version") != "held-titus-scheduled-offering-delivery-subject-correspondence" or new.get("universal_recurrence_proof") != "1":
    raise SystemExit("corrected request did not select the exact recurrence proof scope")
if new.get("schedule_discovery_correction_blob") != "b3de1f95ff36cf3a46315ad276e90e4c71d5a445":
    raise SystemExit("corrected request did not select the exact transaction-mode correction")
for field in ("recurrence_source_blob", "reproduction_blob", "postconditions_blob",
              "derived_schedule_probe_blob", "derived_validator_blob"):
    fields = dict(line.split(":", 1) for line in corrected_body.splitlines() if ":" in line)
    if field not in fields:
        raise SystemExit("request is missing pinned source: " + field)
changed = corrected_body.replace("reproduction_blob: 541874a36566e527e909ab8e0144efd5298a413f",
                                 "reproduction_blob: " + "0" * 40)
run(corrected_title, changed, False)
run(corrected_title, corrected_body + "\nextra_machine_field: forbidden", False)
print("PASS exact legacy and corrected owner-request parsers; corrected proof pins fail closed")

