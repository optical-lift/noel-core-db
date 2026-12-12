#!/usr/bin/env python3
"""Require Track D capacity pins to agree at every consuming source boundary."""
from __future__ import annotations

import argparse
import hashlib
import hashlib
import re
import subprocess
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]


def require_once(source: str, pattern: str, expected: str, label: str) -> None:
    matches = re.findall(pattern, source, re.MULTILINE)
    if matches != [expected]:
        raise SystemExit(f"FAIL {label}: expected exactly {expected!r}, found {matches!r}")


def git_blob(path: Path) -> str:
    return subprocess.check_output(
        ["git", "-C", str(ROOT), "hash-object", str(path)], text=True
    ).strip()


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--capacity-root", type=Path, required=True)
    args = parser.parse_args()
    capacity = args.capacity_root.resolve()

    workflow = (ROOT / ".github/workflows/production-schema-clone-validation.yml").read_text()
    harness = (ROOT / "scripts/validate-production-schema-clone.sh").read_text()
    overlay = (ROOT / "scripts/prepare-titus-offering-capacity-overlay.py").read_text()
    request_block = workflow.split("if title == 'Production schema validation request: Shared Titus held Offering capacity':", 1)[1]
    request_block = request_block.split("if title == 'Production schema validation request: Shared Titus scheduled Offering delivery':", 1)[0]

    request_fields = {
        "phase_one_composition": "90a7489ff0b032db091581b473b159d32e0881f9",
        "capacity_candidate_sha": "0159815eab44dcafb6cdeafaac3bf247ead102b2",
        "capacity_sql_blob": "aa81cda8c550892041f566b8caecf58bcaf75d7a",
        "capacity_sql_sha256": "76520bb8643985c76d0ba32ddd5c552b467dea3a975d1d8b818baba03d60b867",
        "capacity_postconditions_blob": "e7cb76810d1f84fecaa1163bc785429196f0f5ee",
        "capacity_postconditions_sha256": "31cde623796e4350deffd078b3892760316cd6ce9587373cdab8da145be9339f",
        "capacity_probe_blob": "5d4b8f2a2fe253151f20f10cb74190b3bea92d4d",
        "capacity_preparer_blob": "5e38d6dec68bf4bf8546eadcd6c338045db52707",
        "capacity_runner_blob": "9e32ec92a46991d8008ee113d07735c25dc8dd3e",
        "capacity_contract_blob": "80ae3eeebfcf915021722ae3267e2687a95c3ee2",
        "capacity_strict_probe_blob": "1354b6f109a2d73d4e12e64568ff61931850b5e6",
        "capacity_strict_fixture_blob": "e3b23e2841f17eefc3c2fa5f33968873fb903683",
        "capacity_connected_regression_blob": "c08448d5495fd40917d466d2a92f05c945f7e982",
        "capacity_strict_runner_blob": "d7c9381138b19eeb0de893ebcac95e98b00a9a88",
        "derived_validator_blob": "f176344772e69233675391e9f1c2d7582fc18f2d",
        "derived_runner_blob": "4a6cc2eb9c4a9b226f4f0ff2cc85267b26c37c17",
        "derived_schedule_probe_blob": "66c919981be177f02495960ec569bd9a85aeb85c",
        "capacity_derived_participation_blob": "7308cf4f97d963d0c4de25538ce80049ba72e539",
    }
    for field, value in request_fields.items():
        require_once(request_block, rf"'{re.escape(field)}':'([0-9a-f]+)'", value,
                     f"owner request parser {field}")

    # Package-resolution workflow checks the same candidate and original bytes.
    workflow_capacity = workflow.split('if [[ "$MIGRATION_VERSION" == "held-titus-offering-capacity" ]]; then', 1)[1]
    workflow_capacity = workflow_capacity.split("migration_name=\"shared_titus_scheduled_offering_delivery_subject_correspondence_clone_only_v1\"", 1)[0]
    require_once(workflow_capacity, r'git -C capacity-source rev-parse HEAD\)" = ([0-9a-f]{40})',
                 request_fields["capacity_candidate_sha"], "workflow candidate commit")
    workflow_files = {
        "capacity.sql": request_fields["capacity_sql_blob"],
        "postconditions.sql": request_fields["capacity_postconditions_blob"],
        "signed_capacity_probe.mjs": request_fields["capacity_probe_blob"],
        "run_signed_capacity_clone.mjs": request_fields["capacity_runner_blob"],
        "prepare_signed_capacity_learners.mjs": request_fields["capacity_preparer_blob"],
        "capacity_contract.test.mjs": request_fields["capacity_contract_blob"],
        "signed_capacity_probe.strict.test.mjs": request_fields["capacity_strict_probe_blob"],
        "signed_capacity_probe.strict.fixture.mjs": request_fields["capacity_strict_fixture_blob"],
        "two_phase_runner.strict.test.mjs": request_fields["capacity_strict_runner_blob"],
    }
    for filename, value in workflow_files.items():
        require_once(workflow_capacity,
                     rf'git hash-object "\$cap/{re.escape(filename)}"\)" = ([0-9a-f]{{40}})',
                     value, f"workflow source file {filename}")
        actual = git_blob(capacity / filename)
        if actual != value:
            raise SystemExit(f"FAIL immutable capacity source {filename}: {actual}")
    for filename, value in {
        "capacity.sql": request_fields["capacity_sql_sha256"],
        "postconditions.sql": request_fields["capacity_postconditions_sha256"],
    }.items():
        actual = hashlib.sha256((capacity / filename).read_bytes()).hexdigest()
        if actual != value:
            raise SystemExit(f"FAIL immutable capacity SHA256 {filename}: {actual}")
    if workflow.count('test "$(git hash-object "$candidate_migration")" = 90a7489ff0b032db091581b473b159d32e0881f9') != 1:
        raise SystemExit("FAIL workflow phase-one composition pin")

    # The local harness consumes all SQL, strict RPC, driver, and final derived pins.
    harness_checks = {
        "signed_capacity_probe.strict.test.mjs": request_fields["capacity_strict_probe_blob"],
        "signed_capacity_probe.strict.fixture.mjs": request_fields["capacity_strict_fixture_blob"],
        "test-titus-offering-capacity-connected.mjs": request_fields["capacity_connected_regression_blob"],
        "two_phase_runner.strict.test.mjs": request_fields["capacity_strict_runner_blob"],
    }
    for filename, value in harness_checks.items():
        if filename == "test-titus-offering-capacity-connected.mjs":
            pattern = rf'git hash-object "\$repo_root/scripts/{re.escape(filename)}"\)" != ([0-9a-f]{{40}})'
        else:
            pattern = rf'git hash-object "\$capacity_source/{re.escape(filename)}"\)" != ([0-9a-f]{{40}})'
        require_once(harness,
                     pattern, value, f"local harness source file {filename}")
    for filename, value in {
        "run_institution_scenario.mjs": request_fields["derived_runner_blob"],
        "validate-titus-institution-signed-local.py": request_fields["derived_validator_blob"],
        "signed_participation_probe.mjs": request_fields["capacity_derived_participation_blob"],
        "signed_schedule_probe.mjs": request_fields["derived_schedule_probe_blob"],
    }.items():
        if value not in harness:
            raise SystemExit(f"FAIL local harness derived pin {filename}: {value}")
    if harness.count('"$(git hash-object "$candidate_migration")" != 90a7489ff0b032db091581b473b159d32e0881f9') != 1:
        raise SystemExit("FAIL local harness phase-one composition pin")

    workflow_derived = {
        "run_institution_scenario.mjs": request_fields["derived_runner_blob"],
        "validate-titus-institution-signed-local.py": request_fields["derived_validator_blob"],
        "signed_participation_probe.mjs": request_fields["capacity_derived_participation_blob"],
        "signed_schedule_probe.mjs": request_fields["derived_schedule_probe_blob"],
    }
    final_capacity_block = workflow_capacity.split(
        "python3 scripts/prepare-titus-offering-capacity-overlay.py", 1)[1]
    for filename, value in workflow_derived.items():
        require_once(final_capacity_block,
                     rf'git hash-object "\$overlay/[^" ]*/{re.escape(filename)}"\)" = ([0-9a-f]{{40}})',
                     value, f"workflow final derived file {filename}")

    # The overlay builder owns the complete source maps; compare them directly.
    for filename, value in workflow_files.items():
        if filename in ("capacity.sql", "postconditions.sql", "signed_capacity_probe.mjs",
                        "run_signed_capacity_clone.mjs", "prepare_signed_capacity_learners.mjs",
                        "capacity_contract.test.mjs", "signed_capacity_probe.strict.test.mjs",
                        "signed_capacity_probe.strict.fixture.mjs", "two_phase_runner.strict.test.mjs"):
            require_once(overlay, rf"'{re.escape(filename)}':'([0-9a-f]{{40}})'", value,
                         f"overlay source map {filename}")
    for filename, value in {
        "run_institution_scenario.mjs": request_fields["derived_runner_blob"],
        "validate-titus-institution-signed-local.py": request_fields["derived_validator_blob"],
        "signed_participation_probe.mjs": request_fields["capacity_derived_participation_blob"],
        "signed_schedule_probe.mjs": request_fields["derived_schedule_probe_blob"],
    }.items():
        require_once(overlay, rf"'{re.escape(filename)}':'([0-9a-f]{{40}})'", value,
                     f"overlay derived map {filename}")

    # Capacity uses the universal-recurrence intermediate overlay, while the
    # ordinary scheduled Offering request retains its original runner.
    recurrence_selectors = re.findall(
        r'if \[\[ "\$MIGRATION_VERSION" == "held-titus-scheduled-offering-delivery-subject-correspondence".*?\n\s*fi',
        workflow, re.S)
    recurrence_selector = next((item for item in recurrence_selectors if "3b8376caccfb55d49c0809778c128a74c3674854" in item), None)
    if not recurrence_selector or '"held-titus-offering-capacity"' not in recurrence_selector:
        raise SystemExit("FAIL capacity scope does not select the accepted recurrence intermediate pins")
    ordinary = re.search(
        r'elif \[\[ "\$MIGRATION_VERSION" == "held-titus-scheduled-offering-delivery" \]\]; then\s*test .*?\n\s*fi',
        workflow, re.S)
    if not ordinary or "650e590489d6a5e2a7b81be654cde96b05fb486d" not in ordinary.group(0):
        raise SystemExit("FAIL ordinary schedule scope runner pin changed")
    if "599454f91fd083275ecf2b5f8362965a3044cd12" not in recurrence_selector:
        raise SystemExit("FAIL wrong intermediate recurrence runner supplied")

    # Sanitized package-resolution reporting must include the distinct scope.
    failure = workflow.split("- name: Record sanitized Titus package resolution failure", 1)[1]
    failure = failure.split("- name: Publish validation summary", 1)[0]
    if "held-titus-offering-capacity" not in failure or \
       "shared_titus_offering_capacity_clone_only_v1" not in failure or \
       "phase_one_composition_verified" not in failure or \
       "capacity_overlay_reached" not in failure:
        raise SystemExit("FAIL capacity package-resolution failure reporting is incomplete")

    # Self-check the pin assertion itself: the exact expected value must reject
    # either a stale harness pin or an incorrect final derived executable.
    for bad in ("3ba3ae6791bb680bf1c31b4bd4ba0f489fcad407",
                "995e0a0cb98d464cef19b7822624ae2eea0a6cab",
                "0" * 40):
        try:
            require_once(f"pin={bad}", r"pin=([0-9a-f]{40})", request_fields["capacity_strict_probe_blob"], "negative self-check")
        except SystemExit:
            continue
        raise SystemExit("FAIL pin consistency negative self-check accepted an incorrect value")

    print("PASS Track D exact pin consistency: request parser, package workflow, local harness, overlay maps, actual candidate bytes, intermediate/final executables, and failure scope")


if __name__ == "__main__":
    main()
