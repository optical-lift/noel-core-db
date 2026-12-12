#!/usr/bin/env python3
"""Detect persisted Git credential configuration without printing values."""
from __future__ import annotations

import argparse
import subprocess
import sys
from pathlib import Path

CREDENTIAL_KEY_PATTERN = r"^(http\..*\.extraheader|credential(\..*)?\.helper|core\.askpass)$"


def credential_config_names(repository: str | Path) -> tuple[str, ...]:
    proc = subprocess.run(
        [
            "git", "-C", str(repository), "config",
            "--show-origin", "--name-only", "--get-regexp",
            CREDENTIAL_KEY_PATTERN,
        ],
        check=False,
        stdout=subprocess.PIPE,
        stderr=subprocess.DEVNULL,
        text=True,
    )
    if proc.returncode == 1:
        return ()
    if proc.returncode != 0:
        raise RuntimeError("could not safely inspect Git credential configuration")
    names = []
    for line in proc.stdout.splitlines():
        # --name-only suppresses config values. Keep only the key field and
        # discard origin paths so neither values nor credential-store paths
        # can enter logs.
        key = line.split()[-1].strip().lower()
        if key:
            names.append(key)
    return tuple(names)


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--repository", required=True)
    args = parser.parse_args()
    try:
        names = credential_config_names(args.repository)
    except RuntimeError as exc:
        print(str(exc), file=sys.stderr)
        return 2
    if names:
        print("BLOCKED: persisted Git credential configuration detected")
        return 1
    print("PASS: no persisted Git credential configuration detected")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
