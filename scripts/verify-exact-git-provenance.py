#!/usr/bin/env python3
"""Fail-closed provenance checks across separate and squash-merged Git repos."""
from __future__ import annotations

import argparse
from pathlib import Path, PurePosixPath
import re
import subprocess
import sys


def git(repo: Path, *args: str, check: bool = True) -> str:
    result = subprocess.run(["git", "-C", str(repo), *args], text=True,
                            stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    if check and result.returncode:
        raise ValueError(f"git {' '.join(args)} failed: {result.stderr.strip()}")
    return result.stdout.strip()


def verify_commit(repo: Path, expected: str, label: str) -> None:
    actual = git(repo, "rev-parse", "--verify", f"{expected}^{{commit}}")
    if actual != expected:
        raise ValueError(f"{label} does not resolve to its exact pinned commit")


def tree_blob(repo: Path, commit: str, path: str, expected: str, label: str) -> None:
    actual = git(repo, "rev-parse", "--verify", f"{commit}:{path}")
    if actual != expected:
        raise ValueError(f"{label} tree blob mismatch: {path}")


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--source-repo", type=Path, required=True)
    parser.add_argument("--source-commit", required=True)
    parser.add_argument("--admitted-repo", type=Path, required=True)
    parser.add_argument("--admitted-commit", required=True)
    parser.add_argument("--validator-commit", required=True)
    parser.add_argument("--source-pin", action="append", required=True,
                        help="path=git-blob that must occur in the original candidate commit")
    parser.add_argument("--pin", action="append", required=True,
                        help="path=git-blob pinned in admitted and executing validator trees")
    args = parser.parse_args()
    try:
        source_repo = args.source_repo.resolve()
        admitted_repo = args.admitted_repo.resolve()
        verify_commit(source_repo, args.source_commit, "original candidate")
        verify_commit(admitted_repo, args.admitted_commit, "admitted squash commit")
        verify_commit(admitted_repo, args.validator_commit, "captured validator HEAD")
        actual_head = git(admitted_repo, "rev-parse", "HEAD")
        if actual_head != args.validator_commit:
            raise ValueError("captured validator HEAD changed during validation")
        ancestry = subprocess.run(
            ["git", "-C", str(admitted_repo), "merge-base", "--is-ancestor",
             args.admitted_commit, args.validator_commit],
            stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
        if ancestry.returncode != 0:
            shallow = git(admitted_repo, "rev-parse", "--is-shallow-repository") == "true"
            detail = "history is shallow or unavailable" if shallow else "commits are unrelated"
            raise ValueError(f"admitted squash commit is not proven as validator ancestry ({detail})")

        source_pins: dict[str, str] = {}
        admitted_pins: dict[str, str] = {}
        for source_spec in args.source_pin:
            if "=" not in source_spec:
                raise ValueError("source pin must be path=git-blob")
            relative, expected = source_spec.rsplit("=", 1)
            path = PurePosixPath(relative)
            if path.is_absolute() or ".." in path.parts or not re.fullmatch(r"[0-9a-f]{40}", expected):
                raise ValueError("source pin path or blob is invalid")
            normalized = path.as_posix()
            if normalized in source_pins and source_pins[normalized] != expected:
                raise ValueError(f"conflicting source pins for {normalized}")
            source_pins[normalized] = expected
            admitted_pins[normalized] = expected
            tree_blob(source_repo, args.source_commit, normalized, expected, "original candidate")

        for spec in args.pin:
            if "=" not in spec:
                raise ValueError("pin must be path=git-blob")
            relative, expected = spec.rsplit("=", 1)
            path = PurePosixPath(relative)
            if path.is_absolute() or ".." in path.parts or not re.fullmatch(r"[0-9a-f]{40}", expected):
                raise ValueError("pin path or blob is invalid")
            normalized = path.as_posix()
            if normalized in admitted_pins and admitted_pins[normalized] != expected:
                raise ValueError(f"conflicting pins for {normalized}")
            admitted_pins[normalized] = expected

        for normalized, expected in admitted_pins.items():
            tree_blob(admitted_repo, args.admitted_commit, normalized, expected, "admitted squash")
            tree_blob(admitted_repo, args.validator_commit, normalized, expected, "validator HEAD")
            working = admitted_repo.joinpath(*PurePosixPath(normalized).parts)
            actual = git(admitted_repo, "hash-object", str(working))
            if actual != expected:
                raise ValueError(f"working-tree blob mismatch: {normalized}")
        print("PASS exact original, admitted squash, validator HEAD and working-tree provenance")
        return 0
    except (OSError, ValueError, subprocess.SubprocessError) as exc:
        print(f"FAIL exact Git provenance: {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
