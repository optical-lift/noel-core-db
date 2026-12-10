#!/usr/bin/env python3
"""Exercise the Track C checkout, overlay allocation, and failure evidence.

The workflow fragments run against disposable Git repositories and temporary
directories. The pinned Titus candidate bytes are read from their immutable
commit; no database, credentials, or protected workflow is used.
"""
from __future__ import annotations

from io import BytesIO
import os
from pathlib import Path
import shutil
import subprocess
import tarfile
import tempfile
import textwrap

ROOT = Path(__file__).resolve().parents[1]
WORKFLOW = ROOT / ".github/workflows/production-schema-clone-validation.yml"
source = WORKFLOW.read_text(encoding="utf-8")
EXPECTED_HEAD = "839b36dc9dfcfb6aab47998875ceb0ba295d1bad"
FOUNDATION_HEAD = "4e0585e1db414365db3f4fd957548cb64acf2d9b"


def run(args: list[str], *, cwd: Path | None = None, env: dict[str, str] | None = None,
        check: bool = True, capture: bool = True) -> subprocess.CompletedProcess[str]:
    return subprocess.run(args, cwd=cwd, env=env, check=check, text=True,
                          stdout=subprocess.PIPE if capture else None,
                          stderr=subprocess.PIPE if capture else None)


def step_script(name: str) -> str:
    marker = f"      - name: {name}\n"
    start = source.index(marker) + len(marker)
    next_step = source.find("\n      - name:", start)
    block = source[start:] if next_step < 0 else source[start:next_step]
    run_marker = "        run: |\n"
    if run_marker not in block:
        raise SystemExit(f"missing executable run block for {name}")
    return textwrap.dedent(block.split(run_marker, 1)[1])


def schedule_package_block() -> str:
    marker = '          if [[ "$RELEASE_LANE" == "shared" && ( "$MIGRATION_VERSION" == "held-titus-scheduled-offering-delivery" || "$MIGRATION_VERSION" == "held-titus-scheduled-offering-delivery-subject-correspondence" || "$MIGRATION_VERSION" == "held-titus-offering-capacity" ) ]]; then'
    start = source.index(marker)
    end = source.index('          if [[ "$RELEASE_LANE" == "shared" && "$MIGRATION_VERSION" == "held-titus-institution-foundation" ]]; then', start)
    return textwrap.dedent(source[start:end])


def git_provenance_commands() -> str:
    block = schedule_package_block()
    start = block.index('test "$(git -C candidate rev-parse HEAD)" = "$expected_head"')
    end = block.index('test "$(git -C titus-u1 rev-parse HEAD)"', start)
    commands = block[start:end]
    if "--depth=64" not in commands or "cat-file -e \"$foundation_head^{commit}\"" not in commands:
        raise SystemExit("scheduled package must fetch depth 64 and resolve the foundation object")
    if "merge-base --is-ancestor" not in commands:
        raise SystemExit("scheduled package must independently assert Git ancestry")
    return commands


def candidate_archive(destination: Path) -> None:
    destination.mkdir(parents=True)
    members = [
        "candidates/shared-titus-institution-delivery-rights-v1",
        "candidates/shared-teaching-offering-occurrence-v1",
        "scripts/validate-atlas-c1-signed-http.py",
    ]
    archive = subprocess.run(["git", "archive", EXPECTED_HEAD, *members], cwd=ROOT,
                             check=True, stdout=subprocess.PIPE).stdout
    with tarfile.open(fileobj=BytesIO(archive), mode="r:") as tar:
        tar.extractall(destination, filter="data")


def git_provenance_regression(tmp: Path) -> None:
    tmp.mkdir(parents=True)
    origin = tmp / "lineage.git"
    producer = tmp / "producer"
    run(["git", "init", "--bare", str(origin)])
    producer.mkdir()
    run(["git", "init", str(producer)])
    run(["git", "config", "user.name", "Track C source regression"], cwd=producer)
    run(["git", "config", "user.email", "track-c-test@example.invalid"], cwd=producer)
    (producer / "lineage.txt").write_text("foundation\n")
    run(["git", "add", "lineage.txt"], cwd=producer)
    run(["git", "commit", "-m", "synthetic institutional foundation"], cwd=producer)
    foundation = run(["git", "rev-parse", "HEAD"], cwd=producer).stdout.strip()
    run(["git", "remote", "add", "origin", str(origin)], cwd=producer)
    run(["git", "push", "origin", "HEAD:refs/heads/main"], cwd=producer)
    for index in range(1, 44):
        (producer / "lineage.txt").write_text(f"descendant {index}\n")
        run(["git", "add", "lineage.txt"], cwd=producer)
        run(["git", "commit", "-m", f"descendant {index}"], cwd=producer)
    candidate = run(["git", "rev-parse", "HEAD"], cwd=producer).stdout.strip()
    run(["git", "push", "origin", "HEAD:refs/heads/main"], cwd=producer)

    run(["git", "switch", "--orphan", "unrelated"], cwd=producer)
    for child in producer.iterdir():
        if child.name != ".git" and child.is_file():
            child.unlink()
    (producer / "unrelated.txt").write_text("separate root\n")
    run(["git", "add", "unrelated.txt"], cwd=producer)
    run(["git", "commit", "-m", "unrelated root"], cwd=producer)
    unrelated = run(["git", "rev-parse", "HEAD"], cwd=producer).stdout.strip()
    run(["git", "push", "origin", "HEAD:refs/heads/unrelated"], cwd=producer)
    if run(["git", "rev-list", "--count", f"{foundation}..{candidate}"], cwd=producer).stdout.strip() != "43":
        raise SystemExit("synthetic lineage must have exactly 43 descendant commits")

    checkout = tmp / "candidate"
    run(["git", "clone", "--no-checkout", "--no-local", "--depth=1", str(origin), str(checkout)])
    run(["git", "fetch", "--no-tags", "--depth=1", "origin", candidate], cwd=checkout)
    run(["git", "checkout", "--detach", "FETCH_HEAD"], cwd=checkout)
    head_before = run(["git", "rev-parse", "HEAD"], cwd=checkout).stdout.strip()

    run(["git", "fetch", "--no-tags", "--depth=20", "origin", candidate], cwd=checkout)
    shallow_foundation = run(["git", "cat-file", "-e", f"{foundation}^{{commit}}"], cwd=checkout, check=False)
    if shallow_foundation.returncode == 0:
        raise SystemExit("depth-20 fetch unexpectedly resolved the 43-commit-old foundation")
    shallow_ancestry = run(["git", "merge-base", "--is-ancestor", foundation, candidate], cwd=checkout, check=False)
    if shallow_ancestry.returncode == 0:
        raise SystemExit("depth-20 fetch unexpectedly proved the distant foundation ancestry")

    env = os.environ.copy()
    env.update({"expected_head": candidate, "foundation_head": foundation,
                "MIGRATION_VERSION": "held-titus-scheduled-offering-delivery"})
    run(["bash", "-c", "set -euo pipefail\n" + git_provenance_commands()], cwd=tmp, env=env)
    if run(["git", "rev-parse", "HEAD"], cwd=checkout).stdout.strip() != head_before:
        raise SystemExit("corrected fetch changed the checked-out candidate HEAD")
    if run(["git", "status", "--porcelain"], cwd=checkout).stdout.strip():
        raise SystemExit("corrected fetch modified candidate repository content")

    run(["git", "fetch", "--no-tags", "--depth=64", "origin", unrelated], cwd=checkout)
    false_ancestry = run(["git", "merge-base", "--is-ancestor", foundation, unrelated], cwd=checkout, check=False)
    if false_ancestry.returncode == 0:
        raise SystemExit("unrelated existing commit incorrectly passed the ancestry assertion")
    missing = "0000000000000000000000000000000000000000"
    missing_foundation = run(["git", "cat-file", "-e", f"{missing}^{{commit}}"], cwd=checkout, check=False)
    if missing_foundation.returncode == 0:
        raise SystemExit("missing foundation unexpectedly resolved")
    if run(["git", "rev-parse", "HEAD"], cwd=checkout).stdout.strip() != head_before:
        raise SystemExit("negative provenance checks changed the checked-out candidate HEAD")
    if run(["git", "status", "--porcelain"], cwd=checkout).stdout.strip():
        raise SystemExit("negative provenance checks modified candidate repository content")


def exact_candidate_regression(tmp: Path) -> None:
    tmp.mkdir(parents=True)
    origin_url = run(["git", "remote", "get-url", "origin"], cwd=ROOT).stdout.strip()
    checkout = tmp / "candidate"
    run(["git", "init", str(checkout)])
    run(["git", "remote", "add", "origin", origin_url], cwd=checkout)
    run(["git", "fetch", "--no-tags", "--depth=1", "origin", EXPECTED_HEAD], cwd=checkout)
    run(["git", "checkout", "--detach", "FETCH_HEAD"], cwd=checkout)
    head_before = run(["git", "rev-parse", "HEAD"], cwd=checkout).stdout.strip()
    env = os.environ.copy()
    env.update({"expected_head": EXPECTED_HEAD, "foundation_head": FOUNDATION_HEAD,
                "MIGRATION_VERSION": "held-titus-scheduled-offering-delivery"})
    run(["bash", "-c", "set -euo pipefail\n" + git_provenance_commands()], cwd=tmp, env=env)
    merge_base = run(["git", "merge-base", FOUNDATION_HEAD, EXPECTED_HEAD], cwd=checkout).stdout.strip()
    count = run(["git", "rev-list", "--count", f"{FOUNDATION_HEAD}..{EXPECTED_HEAD}"], cwd=checkout).stdout.strip()
    if merge_base != FOUNDATION_HEAD or count != "43":
        raise SystemExit("pinned Track C ancestry did not resolve to the exact 43-commit relationship")
    if run(["git", "rev-parse", "HEAD"], cwd=checkout).stdout.strip() != head_before:
        raise SystemExit("pinned provenance fetch changed the immutable candidate HEAD")
    if run(["git", "status", "--porcelain"], cwd=checkout).stdout.strip():
        raise SystemExit("pinned provenance fetch modified candidate content")


def pinned_composition_regression(tmp: Path) -> None:
    tmp.mkdir(parents=True)
    u1_root = tmp / "u1-source"
    schedule_root = tmp / "candidate-source"
    candidate_archive(schedule_root)
    u1_root.mkdir()
    u1_commit = "9847add22ef2174ddfa302453dad86d82a7e8c5a"
    # Source CI starts from a shallow checkout. Fetch the separately pinned
    # held U1 tree with ordinary repository read access before archiving it.
    run(["git", "fetch", "--no-tags", "--depth=1", "origin", u1_commit], cwd=ROOT)
    members = ["candidates/shared-teaching-course-clean-cutover-v1"]
    archive = subprocess.run(["git", "archive", u1_commit, *members], cwd=ROOT,
                             check=True, stdout=subprocess.PIPE).stdout
    with tarfile.open(fileobj=BytesIO(archive), mode="r:") as tar:
        tar.extractall(u1_root, filter="data")
    workflow_block = schedule_package_block()
    compose_command = workflow_block.index("printf '%s\\n' \"SET app.shared_course_clone")
    compose_start = workflow_block.rfind("{", 0, compose_command)
    compose_end_marker = '} > "$candidate_migration"'
    compose_end = workflow_block.index(compose_end_marker, compose_start) + len(compose_end_marker)
    compose = workflow_block[compose_start:compose_end]
    out = tmp / "composed-scheduled-offering.sql"
    env = os.environ.copy()
    env.update({
        "u1": str(u1_root / "candidates/shared-teaching-course-clean-cutover-v1"),
        "matrix": str(schedule_root / "candidates/shared-titus-institution-delivery-rights-v1"),
        "schedule": str(schedule_root / "candidates/shared-teaching-offering-occurrence-v1"),
        "schedule_discovery_correction": str(ROOT / "candidates/shared-teaching-offering-occurrence-v1/scheduled_discovery_transaction_mode.sql"),
        "candidate_migration": str(out),
        "MIGRATION_VERSION": "held-titus-scheduled-offering-delivery",
    })
    run(["bash", "-c", "set -euo pipefail\n" + compose], cwd=ROOT, env=env)
    actual = run(["git", "hash-object", str(out)], cwd=ROOT).stdout.strip()
    expected = "965dbecfcc3010e4e0c933b229fefbae25b2fee1"
    if actual != expected:
        raise SystemExit(f"exact scheduled migration composition changed: {actual}")

    recurrence_root = tmp / "recurrence-correction"
    recurrence_sql = recurrence_root / "candidates/shared-atlas-ledger-recurrence-subject-correspondence-v1/candidate.sql"
    recurrence_sql.parent.mkdir(parents=True)
    source_sql = ROOT / "candidates/shared-atlas-ledger-recurrence-subject-correspondence-v1/candidate.sql"
    shutil.copyfile(source_sql, recurrence_sql)
    if run(["git", "hash-object", str(recurrence_sql)], cwd=ROOT).stdout.strip() != "a6c87d586cd1205583ac1b430de90a0a241f1844":
        raise SystemExit("held universal recurrence candidate blob changed")
    corrected = tmp / "composed-scheduled-offering-with-recurrence.sql"
    corrected_env = env.copy()
    corrected_env.update({
        "MIGRATION_VERSION": "held-titus-scheduled-offering-delivery-subject-correspondence",
        "candidate_migration": str(corrected),
    })
    run(["bash", "-c", "set -euo pipefail\n" + compose], cwd=tmp, env=corrected_env)
    corrected_hash = run(["git", "hash-object", str(corrected)], cwd=ROOT).stdout.strip()
    if corrected_hash != "90a7489ff0b032db091581b473b159d32e0881f9":
        raise SystemExit(f"dependent corrected composition changed: {corrected_hash}")


def overlay_regression(tmp: Path) -> None:
    tmp.mkdir(parents=True)
    allocation = schedule_package_block()
    start = allocation.index('schedule_run_root="$(mktemp -d')
    end = allocation.index('test ! -e "$overlay"', start) + len('test ! -e "$overlay"')
    allocation = textwrap.dedent(allocation[start:end])
    runner_temp = tmp / "runner-temp"
    runner_temp.mkdir()
    output = tmp / "github-output.txt"
    env = os.environ.copy()
    env.update({"RUNNER_TEMP": str(runner_temp), "GITHUB_OUTPUT": str(output),
                "MIGRATION_VERSION": "held-titus-scheduled-offering-delivery-subject-correspondence"})
    run(["bash", "-c", "set -euo pipefail\n" + allocation], cwd=ROOT, env=env)
    published = dict(line.split("=", 1) for line in output.read_text().splitlines())
    run_root = Path(published["matrix_run_root"])
    overlay = Path(published["matrix_overlay_root"])
    scratch = run_root / "scratch"
    if not run_root.is_dir() or not scratch.is_dir() or overlay.exists():
        raise SystemExit("actual scheduled directory-allocation block produced the wrong initial state")

    capacity_output = tmp / "capacity-github-output.txt"
    capacity_env = env.copy()
    capacity_env.update({"GITHUB_OUTPUT": str(capacity_output),
                         "MIGRATION_VERSION": "held-titus-offering-capacity"})
    run(["bash", "-c", "set -euo pipefail\n" + allocation], cwd=ROOT, env=capacity_env)
    capacity_fields = dict(line.split("=", 1) for line in capacity_output.read_text().splitlines())
    if capacity_fields.get("run_signed_capacity_probe") != "1":
        raise SystemExit("distinct capacity allocation did not enable the separately signed phase-two runner")

    source_root = tmp / "candidate-source"
    candidate_archive(source_root)
    matrix = source_root / "candidates/shared-titus-institution-delivery-rights-v1"
    schedule = source_root / "candidates/shared-teaching-offering-occurrence-v1"
    preparer = ROOT / "scripts/prepare-titus-scheduled-offering-overlay.py"
    run(["python3", str(preparer), "--candidate-matrix-dir", str(matrix),
         "--candidate-schedule-dir", str(schedule), "--candidate-root", str(source_root),
         "--output-root", str(overlay)], cwd=ROOT)
    if not overlay.is_dir():
        raise SystemExit("pinned schedule overlay preparer did not create its output")
    derived = {
        "candidates/shared-titus-institution-delivery-rights-v1/run_institution_scenario.mjs": "650e590489d6a5e2a7b81be654cde96b05fb486d",
        "candidates/shared-titus-institution-delivery-rights-v1/signed_participation_probe.mjs": "4d057865ab2b66e796edfb39d00c48b5d073e91e",
        "candidates/shared-titus-institution-delivery-rights-v1/signed_institution_setup.mjs": "a96dff6c1bb5932abbb66a89c5d6cb76be470307",
        "scripts/titus-schedule-class-outline.mjs": "795dbf7d72ac7cf9e64e047cab2bf3e4eebbb0ef",
        "scripts/validate-atlas-c1-signed-http.py": "1b82e698705e473280f1fc55b0e762bce243effb",
        "candidates/shared-titus-institution-delivery-rights-v1/postconditions.sql": "b5bf3a3c1c7bc19343e938e511228574a54ba6d5",
        "candidates/shared-titus-institution-delivery-rights-v1/signed_rights_probe.mjs": "8aa046c83718bb9aea6d1bfadb9d27a5c8b4cc38",
        "candidates/shared-teaching-offering-occurrence-v1/candidate.sql": "6f530d5ad125d074a69eaf6b9dcd411bc586da2b",
        "candidates/shared-teaching-offering-occurrence-v1/fixture.json": "0b6124ee5aaba39dfce8c34e98f4af51d5b4db47",
        "candidates/shared-teaching-offering-occurrence-v1/signed_schedule_probe.mjs": "0150e5bf742c85ee3a5f00e1a09ac26d8cf7b0c3",
        "candidates/shared-teaching-offering-occurrence-v1/schedule_contract.test.mjs": "c6550155134b135581703717dde1a1f536afc4ae",
    }
    for relative, expected in derived.items():
        actual = run(["git", "hash-object", str(overlay / relative)], cwd=ROOT).stdout.strip()
        if actual != expected:
            raise SystemExit(f"derived overlay pin changed: {relative}")

    occupied = tmp / "occupied-overlay"
    occupied.mkdir()
    sentinel = occupied / "preserve.txt"
    sentinel.write_text("existing output must remain untouched\n")
    rejected = run(["python3", str(preparer), "--candidate-matrix-dir", str(matrix),
                    "--candidate-schedule-dir", str(schedule), "--candidate-root", str(source_root),
                    "--output-root", str(occupied)], cwd=ROOT, check=False)
    if rejected.returncode == 0 or sentinel.read_text() != "existing output must remain untouched\n":
        raise SystemExit("overlay preparer did not preserve and reject a pre-existing output directory")

    cleanup = step_script("Clean Titus matrix temporary overlay")
    unrelated_sentinel = runner_temp / "preserve-this-sibling"
    unrelated_sentinel.write_text("outside the allocated root\n")
    cleanup_env = os.environ.copy()
    cleanup_env.update({"MATRIX_RUN_ROOT": str(run_root), "RUNNER_TEMP": str(runner_temp)})
    run(["bash", "-c", "set -euo pipefail\n" + cleanup], cwd=ROOT, env=cleanup_env)
    if run_root.exists() or unrelated_sentinel.read_text() != "outside the allocated root\n":
        raise SystemExit("actual cleanup block did not limit removal to the allocated run root")


def failure_summary_regression(tmp: Path) -> None:
    tmp.mkdir(parents=True)
    marker = "      - name: Record sanitized Titus package resolution failure\n"
    if marker not in source:
        raise SystemExit("sanitized package-resolution fallback step is missing")
    block = source[source.index(marker):]
    condition = block.split("        shell: bash", 1)[0]
    for fragment in ("steps.migration.outcome == 'failure'", "steps.validation.outcome == 'skipped'",
                     "steps.request.outputs.migration_version == 'held-titus-scheduled-offering-delivery'",
                     "steps.request.outputs.migration_version == 'held-titus-scheduled-offering-delivery-subject-correspondence'"):
        if fragment not in condition:
            raise SystemExit("failure fallback is not limited to a failed schedule resolution before harness execution")
    script = step_script("Record sanitized Titus package resolution failure")
    runner_temp = tmp / "fallback-temp"
    env = os.environ.copy()
    env.update({"RUNNER_TEMP": str(runner_temp), "REQUEST_ISSUE": "3484", "WORKFLOW_RUN": "48458294509",
                "MIGRATION_VERSION": "held-titus-scheduled-offering-delivery"})
    run(["bash", "-c", "set -euo pipefail\n" + script], cwd=ROOT, env=env)
    summary = runner_temp / "production-schema-validation-artifacts/summary.md"
    text = summary.read_text()
    for required in ("scheduling package resolution failed", "package_resolution", "#3484",
                     "48458294509", EXPECTED_HEAD, FOUNDATION_HEAD,
                     "Migration composition: not verified", "Validation harness: not executed",
                     "Signed acceptance: not established"):
        if required not in text:
            raise SystemExit("fallback summary omits required sanitized evidence: " + required)
    if any(secret in text for secret in ("NOEL_CORE_DATABASE_URL", "production-user-schema.sql", "postgresql://")):
        raise SystemExit("fallback summary contains a prohibited diagnostic detail")
    summary.write_text("normal harness summary remains authoritative\n")
    run(["bash", "-c", "set -euo pipefail\n" + script], cwd=ROOT, env=env)
    if summary.read_text() != "normal harness summary remains authoritative\n":
        raise SystemExit("fallback overwrote an existing harness summary")
    corrected_temp = tmp / "fallback-corrected-temp"
    corrected_env = env.copy()
    corrected_env.update({
        "RUNNER_TEMP": str(corrected_temp),
        "MIGRATION_VERSION": "held-titus-scheduled-offering-delivery-subject-correspondence",
    })
    run(["bash", "-c", "set -euo pipefail\n" + script], cwd=ROOT, env=corrected_env)
    corrected_summary = corrected_temp / "production-schema-validation-artifacts/summary.md"
    corrected_text = corrected_summary.read_text()
    if "e8377482ce37cba6f27b70fa63d97bb20f5b66aa" not in corrected_text or "a6c87d586cd1205583ac1b430de90a0a241f1844" not in corrected_text:
        raise SystemExit("corrected package fallback omits its candidate identities")
    if "continue-on-error" in block.split("      - name: Publish validation summary", 1)[0]:
        raise SystemExit("fallback must not turn the failed package resolution into success")


def main() -> None:
    with tempfile.TemporaryDirectory(prefix="titus-scheduled-execution-guards-") as raw:
        tmp = Path(raw)
        git_provenance_regression(tmp / "synthetic")
        exact_candidate_regression(tmp / "pinned")
        pinned_composition_regression(tmp / "composition")
        overlay_regression(tmp / "overlay")
        failure_summary_regression(tmp / "summary")
    print("PASS Track C depth-64 ancestry, exact pinned merge base, overlay allocation and cleanup, and sanitized early-failure evidence")


if __name__ == "__main__":
    main()
