#!/usr/bin/env python3
"""Real-Git regressions for original and revised provenance admissions."""
from __future__ import annotations

import hashlib
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
HELPER = ROOT / "scripts/verify-exact-git-provenance.py"
PREFIX = "candidates/shared-atlas-ledger-recurrence-subject-correspondence-v1/"
ORIGINAL_CONTENTS = {
    "candidate.sql": "select 'immutable recurrence correction';\n",
    "reproduction.sql": "begin; select 'original baseline reproduction'; rollback;\n",
    "postconditions.sql": "begin; select 'original postconditions'; rollback;\n",
}
REVISED_CONTENTS = {
    "reproduction_v2.sql": "begin; select 'corrected baseline reproduction'; rollback;\n",
    "postconditions_v2.sql": "begin; select 'corrected postconditions'; rollback;\n",
}
ALL_CONTENTS = {**ORIGINAL_CONTENTS, **REVISED_CONTENTS}


def run(args: list[str], *, cwd: Path | None = None, check: bool = True) -> str:
    result = subprocess.run(args, cwd=cwd, text=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    if check and result.returncode:
        raise SystemExit(f"command failed: {' '.join(args)}\n{result.stderr}")
    return result.stdout.strip()


def git(repo: Path, *args: str, check: bool = True) -> str:
    return run(["git", "-C", str(repo), *args], check=check)


def write_packet(repo: Path, values: dict[str, str]) -> None:
    for name, content in values.items():
        path = repo / PREFIX / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(content, encoding="utf-8")


def make_commit(repo: Path, message: str) -> str:
    git(repo, "add", ".")
    git(repo, "commit", "-m", message)
    return git(repo, "rev-parse", "HEAD")


def blob(content: str) -> str:
    return hashlib.sha1((f"blob {len(content.encode())}\0" + content).encode()).hexdigest()


def pin_set(values: dict[str, str]) -> dict[str, str]:
    return {name: blob(content) for name, content in values.items()}


ORIGINAL_PINS = pin_set(ORIGINAL_CONTENTS)
REVISED_PINS = pin_set({"candidate.sql": ORIGINAL_CONTENTS["candidate.sql"], **REVISED_CONTENTS})
COMBINED_PINS = {**ORIGINAL_PINS, **{k: v for k, v in REVISED_PINS.items() if k != "candidate.sql"}}


def invoke(source: Path, validator: Path, source_commit: str, admitted: str,
           validator_commit: str, pins: dict[str, str]) -> subprocess.CompletedProcess[str]:
    cmd = ["python3", str(HELPER), "--source-repo", str(source), "--source-commit", source_commit,
           "--admitted-repo", str(validator), "--admitted-commit", admitted,
           "--validator-commit", validator_commit]
    for name, expected in pins.items():
        option = "--source-pin" if name == "candidate.sql" else "--pin"
        cmd.extend([option, f"{PREFIX}{name}={expected}"])
    return subprocess.run(cmd, text=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE)


def expect_reject(label: str, result: subprocess.CompletedProcess[str]) -> None:
    if result.returncode == 0:
        raise SystemExit(f"provenance regression accepted invalid state: {label}")


def clone(origin: Path, target: Path, branch: str = "main") -> None:
    run(["git", "clone", "--no-local", "--depth=1", "--branch", branch, str(origin), str(target)])


def configure(repo: Path) -> None:
    git(repo, "config", "user.name", "Provenance regression")
    git(repo, "config", "user.email", "provenance@example.invalid")


def main() -> None:
    with tempfile.TemporaryDirectory(prefix="exact-git-provenance-") as temp:
        tmp = Path(temp)
        origin = tmp / "origin.git"
        producer = tmp / "producer"
        run(["git", "init", "--bare", str(origin)])
        producer.mkdir()
        run(["git", "init", "-b", "main", str(producer)])
        configure(producer)
        (producer / "base.txt").write_text("canonical main base\n")
        make_commit(producer, "canonical main base")
        git(producer, "remote", "add", "origin", str(origin))
        git(producer, "push", "origin", "main")

        # Original candidate carries only implementation and original proofs.
        git(producer, "switch", "-c", "recurrence-candidate")
        write_packet(producer, ORIGINAL_CONTENTS)
        source_commit = make_commit(producer, "original recurrence candidate")
        git(producer, "push", "origin", "HEAD:refs/heads/recurrence-candidate")

        # Original squash admission preserves those original files only.
        git(producer, "switch", "main")
        write_packet(producer, ORIGINAL_CONTENTS)
        original_admission = make_commit(producer, "admit original recurrence source by squash")
        git(producer, "push", "origin", "main")
        ancestry = subprocess.run(["git", "-C", str(producer), "merge-base", "--is-ancestor",
                                   source_commit, original_admission], stdout=subprocess.PIPE,
                                  stderr=subprocess.PIPE)
        if ancestry.returncode == 0:
            raise SystemExit("synthetic squash admission unexpectedly preserved candidate ancestry")

        # A later canonical commit adds only the newly versioned proof files.
        write_packet(producer, REVISED_CONTENTS)
        revised_admission = make_commit(producer, "admit revised validation fixtures")
        git(producer, "push", "origin", "main")
        # A later validator captures both admissions in its ancestry.
        (producer / "validator-only.txt").write_text("later validator carrier\n")
        validator_commit = make_commit(producer, "later validator carrier")
        git(producer, "push", "origin", "main")

        # Identical content in an unrelated root must not create admission.
        git(producer, "switch", "--orphan", "unrelated-identical")
        for child in producer.iterdir():
            if child.name != ".git" and child.is_file():
                child.unlink()
        write_packet(producer, ALL_CONTENTS)
        unrelated = make_commit(producer, "unrelated identical packet")
        git(producer, "push", "origin", "HEAD:refs/heads/unrelated-identical")

        source = tmp / "source-clone"
        validator = tmp / "validator-clone"
        clone(origin, source, "recurrence-candidate")
        clone(origin, validator)
        if git(source, "rev-parse", "HEAD") != source_commit or git(validator, "rev-parse", "HEAD") != validator_commit:
            raise SystemExit("separate shallow clones did not preserve pinned source and validator HEADs")
        if git(validator, "cat-file", "-e", f"{source_commit}^{{commit}}", check=False):
            raise SystemExit("candidate source commit unexpectedly exists in validator clone")
        git(validator, "fetch", "--no-tags", "--deepen=8", "origin", validator_commit)

        # This reproduces the prior bug: v2 files were incorrectly required
        # to exist at the original admission, where they were not yet admitted.
        expect_reject("combined pins against original admission",
                      invoke(source, validator, source_commit, original_admission, validator_commit, COMBINED_PINS))
        old_ok = invoke(source, validator, source_commit, original_admission, validator_commit, ORIGINAL_PINS)
        if old_ok.returncode:
            raise SystemExit(f"original implementation admission rejected: {old_ok.stderr}")
        revised_ok = invoke(source, validator, source_commit, revised_admission, validator_commit, REVISED_PINS)
        if revised_ok.returncode:
            raise SystemExit(f"revised fixture admission rejected: {revised_ok.stderr}")
        if git(validator, "rev-parse", "HEAD") != validator_commit or git(source, "rev-parse", "HEAD") != source_commit:
            raise SystemExit("a successful verifier invocation changed a pinned checkout HEAD")

        # A depth-one checkout cannot prove the revised admission ancestor.
        missing_history = tmp / "missing-revised-history"
        clone(origin, missing_history)
        expect_reject("missing revised admission history",
                      invoke(source, missing_history, source_commit, revised_admission, validator_commit, REVISED_PINS))

        # Modified source implementation must fail its original source pin.
        changed_source = tmp / "changed-source"
        clone(origin, changed_source, "recurrence-candidate")
        configure(changed_source)
        (changed_source / PREFIX / "candidate.sql").write_text("select 'tampered candidate';\n", encoding="utf-8")
        changed_source_commit = make_commit(changed_source, "tamper original implementation")
        expect_reject("modified original implementation",
                      invoke(changed_source, validator, changed_source_commit, original_admission,
                             validator_commit, ORIGINAL_PINS))

        # Each historical proof file is independently protected at its own
        # admission stage and at the later executing validator tree.
        for name in ("reproduction.sql", "postconditions.sql"):
            bad = tmp / f"bad-original-{name}"
            clone(origin, bad)
            configure(bad)
            path = bad / PREFIX / name
            path.write_text(path.read_text(encoding="utf-8") + "tampered\n", encoding="utf-8")
            bad_admission = make_commit(bad, f"tamper original proof {name}")
            (bad / "after-tamper.txt").write_text(f"validator after {name}\n")
            bad_validator = make_commit(bad, "validator after tampered original proof")
            expect_reject(f"modified historical proof {name}",
                          invoke(source, bad, source_commit, bad_admission, bad_validator, ORIGINAL_PINS))

        for name in ("reproduction_v2.sql", "postconditions_v2.sql"):
            bad = tmp / f"bad-revised-{name}"
            clone(origin, bad)
            configure(bad)
            path = bad / PREFIX / name
            path.write_text(path.read_text(encoding="utf-8") + "tampered\n", encoding="utf-8")
            bad_admission = make_commit(bad, f"tamper revised proof {name}")
            (bad / "after-tamper.txt").write_text(f"validator after {name}\n")
            bad_validator = make_commit(bad, "validator after tampered revised proof")
            expect_reject(f"modified revised proof {name}",
                          invoke(source, bad, source_commit, bad_admission, bad_validator, REVISED_PINS))

        # Tampering in the executing working tree is detected for every pin.
        for name in ALL_CONTENTS:
            target = validator / PREFIX / name
            original = target.read_text(encoding="utf-8")
            target.write_text(original + "tampered working tree\n", encoding="utf-8")
            pins = ORIGINAL_PINS if name in ORIGINAL_PINS else REVISED_PINS
            admission = original_admission if name in ORIGINAL_PINS else revised_admission
            expect_reject(f"modified validator working file {name}",
                          invoke(source, validator, source_commit, admission, validator_commit, pins))
            target.write_text(original, encoding="utf-8")

        git(validator, "fetch", "--no-tags", "--depth=1", "origin", unrelated)
        expect_reject("unrelated matching-content commit",
                      invoke(source, validator, source_commit, unrelated, validator_commit, ORIGINAL_PINS))
        if git(validator, "rev-parse", "HEAD") != validator_commit or git(source, "rev-parse", "HEAD") != source_commit:
            raise SystemExit("a negative verifier case changed a pinned checkout HEAD")
        if git(validator, "status", "--porcelain") or git(source, "status", "--porcelain"):
            raise SystemExit("provenance regression left source or validator worktrees dirty")

    print("PASS separate original/revised admissions, shallow-history denial, exact pins, tampering and immutable HEADs")


if __name__ == "__main__":
    main()
