#!/usr/bin/env python3
"""Real-Git regressions for candidate provenance across a squash merge."""
from __future__ import annotations

import hashlib
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
HELPER = ROOT / "scripts/verify-exact-git-provenance.py"
PREFIX = "candidates/shared-atlas-ledger-recurrence-subject-correspondence-v1/"
CONTENTS = {
    "candidate.sql": "select 'immutable recurrence correction';\n",
    "reproduction.sql": "begin; select 'baseline reproduction'; rollback;\n",
    "postconditions.sql": "begin; select 'postconditions'; rollback;\n",
    "reproduction_v2.sql": "begin; select 'corrected baseline reproduction'; rollback;\n",
    "postconditions_v2.sql": "begin; select 'corrected postconditions'; rollback;\n",
}
SOURCE_CONTENTS = {
    **CONTENTS,
    "reproduction.sql": "begin; select 'original reproduction'; rollback;\n",
    "postconditions.sql": "begin; select 'original postconditions'; rollback;\n",
}


def run(args: list[str], *, cwd: Path | None = None, check: bool = True) -> str:
    result = subprocess.run(args, cwd=cwd, text=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    if check and result.returncode:
        raise SystemExit(f"command failed: {' '.join(args)}\n{result.stderr}")
    return result.stdout.strip()


def git(repo: Path, *args: str, check: bool = True) -> str:
    return run(["git", "-C", str(repo), *args], check=check)


def write_packet(repo: Path, values: dict[str, str] = CONTENTS) -> None:
    for name, content in values.items():
        path = repo / PREFIX / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(content, encoding="utf-8")


def make_commit(repo: Path, message: str) -> str:
    git(repo, "add", ".")
    git(repo, "commit", "-m", message)
    return git(repo, "rev-parse", "HEAD")


def invoke(source: Path, validator: Path, source_commit: str, admitted: str,
           validator_commit: str, pins: dict[str, str] | None = None) -> subprocess.CompletedProcess[str]:
    selected = CONTENTS if pins is None else pins
    cmd = ["python3", str(HELPER), "--source-repo", str(source), "--source-commit", source_commit,
           "--admitted-repo", str(validator), "--admitted-commit", admitted,
           "--validator-commit", validator_commit]
    for name, content in selected.items():
        blob = hashlib.sha1((f"blob {len(content.encode())}\0" + content).encode()).hexdigest()
        option = "--source-pin" if name == "candidate.sql" else "--pin"
        cmd.extend([option, f"{PREFIX}{name}={blob}"])
    return subprocess.run(cmd, text=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE)


def expect_reject(label: str, result: subprocess.CompletedProcess[str]) -> None:
    if result.returncode == 0:
        raise SystemExit(f"provenance regression accepted tampering: {label}")


def main() -> None:
    with tempfile.TemporaryDirectory(prefix="exact-git-provenance-") as temp:
        tmp = Path(temp)
        origin = tmp / "origin.git"
        producer = tmp / "producer"
        run(["git", "init", "--bare", str(origin)])
        producer.mkdir()
        run(["git", "init", "-b", "main", str(producer)])
        git(producer, "config", "user.name", "Provenance regression")
        git(producer, "config", "user.email", "provenance@example.invalid")
        (producer / "base.txt").write_text("canonical main base\n")
        base = make_commit(producer, "canonical main base")
        git(producer, "remote", "add", "origin", str(origin))
        git(producer, "push", "origin", "main")

        git(producer, "switch", "-c", "recurrence-candidate")
        write_packet(producer, SOURCE_CONTENTS)
        source_commit = make_commit(producer, "original recurrence candidate")
        git(producer, "push", "origin", "HEAD:refs/heads/recurrence-candidate")

        # A squash-style admission recreates the exact source tree from the
        # prior main parent; its commit is not descended from source_commit.
        git(producer, "switch", "main")
        write_packet(producer)
        admitted = make_commit(producer, "admit recurrence source by squash")
        git(producer, "push", "origin", "main")
        ancestry = subprocess.run(["git", "-C", str(producer), "merge-base", "--is-ancestor", source_commit, admitted],
                                  stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        if ancestry.returncode == 0:
            raise SystemExit("synthetic admission unexpectedly preserved original candidate ancestry")

        (producer / "validator-only.txt").write_text("later validator carrier\n")
        validator_commit = make_commit(producer, "later validator carrier")
        git(producer, "push", "origin", "main")

        # An unrelated commit with byte-identical SQL must not gain admission.
        git(producer, "switch", "--orphan", "unrelated-identical")
        for child in producer.iterdir():
            if child.name != ".git" and child.is_file():
                child.unlink()
        write_packet(producer)
        unrelated = make_commit(producer, "unrelated identical packet")
        git(producer, "push", "origin", "HEAD:refs/heads/unrelated-identical")

        source = tmp / "source-clone"
        validator = tmp / "validator-clone"
        run(["git", "clone", "--no-local", "--depth=1", "--branch", "recurrence-candidate", str(origin), str(source)])
        run(["git", "clone", "--no-local", "--depth=1", "--branch", "main", str(origin), str(validator)])
        source_object = subprocess.run(["git", "-C", str(validator), "cat-file", "-e", f"{source_commit}^{{commit}}"],
                                       stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        if source_object.returncode == 0:
            raise SystemExit("source commit unexpectedly exists in validator object database")
        if git(source, "rev-parse", "HEAD") != source_commit or git(validator, "rev-parse", "HEAD") != validator_commit:
            raise SystemExit("separate shallow clones did not preserve their pinned HEAD identities")
        # The admitted squash commit is the validator's parent and can now be
        # resolved by deepening only the captured validator HEAD.
        git(validator, "fetch", "--no-tags", "--deepen=8", "origin", validator_commit)
        good = invoke(source, validator, source_commit, admitted, validator_commit)
        if good.returncode:
            raise SystemExit(f"valid squash provenance was rejected: {good.stderr}")
        if git(validator, "rev-parse", "HEAD") != validator_commit or git(source, "rev-parse", "HEAD") != source_commit:
            raise SystemExit("provenance verification changed source or validator identities")

        # The recurrence SQL is pinned in the original commit. Its older
        # reproduction and postcondition versions are intentionally not used;
        # those validation assets are pinned independently from admitted main.
        if git(source, "rev-parse", f"{source_commit}:{PREFIX}reproduction.sql") == git(validator, "rev-parse", f"{admitted}:{PREFIX}reproduction.sql"):
            raise SystemExit("synthetic source must distinguish original and admitted reproduction blobs")
        changed_source = tmp / "changed-source-candidate"
        run(["git", "clone", "--no-local", "--depth=1", "--branch", "recurrence-candidate", str(origin), str(changed_source)])
        git(changed_source, "config", "user.name", "Provenance regression")
        git(changed_source, "config", "user.email", "provenance@example.invalid")
        changed_file = changed_source / PREFIX / "candidate.sql"
        changed_file.write_text("select 'tampered candidate';\n", encoding="utf-8")
        changed_source_commit = make_commit(changed_source, "tamper original candidate")
        expect_reject("original candidate SQL", invoke(changed_source, validator, changed_source_commit, admitted, validator_commit))

        for name in CONTENTS:
            bad_admitted = tmp / f"bad-admitted-{name}"
            run(["git", "clone", "--no-local", "--depth=1", "--branch", "main", str(origin), str(bad_admitted)])
            git(bad_admitted, "config", "user.name", "Provenance regression")
            git(bad_admitted, "config", "user.email", "provenance@example.invalid")
            bad_file = bad_admitted / PREFIX / name
            bad_file.write_text(bad_file.read_text(encoding="utf-8") + "tampered admitted\n", encoding="utf-8")
            bad_admitted_commit = make_commit(bad_admitted, f"tamper admitted {name}")
            (bad_admitted / "validator-only.txt").write_text("descendant of tampered admission\n", encoding="utf-8")
            bad_validator_commit = make_commit(bad_admitted, f"validator after tampered {name}")
            expect_reject(f"admitted tree {name}", invoke(source, bad_admitted, source_commit, bad_admitted_commit, bad_validator_commit))

        # Tampering any checked-out file is detected independently.
        for name in CONTENTS:
            target = validator / PREFIX / name
            original = target.read_text(encoding="utf-8")
            target.write_text(original + "tampered\n", encoding="utf-8")
            expect_reject(f"working tree {name}", invoke(source, validator, source_commit, admitted, validator_commit))
            target.write_text(original, encoding="utf-8")

        # The separate-root commit has the same three file blobs but is not
        # an admitted ancestor, so it cannot substitute for the squash pin.
        git(validator, "fetch", "--no-tags", "--depth=1", "origin", unrelated)
        expect_reject("unrelated identical-SQL commit", invoke(source, validator, source_commit, unrelated, validator_commit))

        # A fresh depth-one validator checkout lacks the admitted ancestor and
        # must fail closed instead of treating missing history as success.
        missing_history = tmp / "missing-history"
        run(["git", "clone", "--no-local", "--depth=1", "--branch", "main", str(origin), str(missing_history)])
        expect_reject("missing ancestry history", invoke(source, missing_history, source_commit, admitted, validator_commit))
        if git(validator, "rev-parse", "HEAD") != validator_commit or git(source, "rev-parse", "HEAD") != source_commit:
            raise SystemExit("negative provenance cases changed pinned source identities")
        if git(validator, "status", "--porcelain") or git(source, "status", "--porcelain"):
            raise SystemExit("provenance regression left source or validator worktrees dirty")
    print("PASS exact Git provenance across squash admission, separate shallow clones, tampering and missing history")


if __name__ == "__main__":
    main()
