#!/usr/bin/env python3
"""Resolve an exact owner-authored production database release request."""
from __future__ import annotations

import os
import re
import sys
from pathlib import Path


PROJECT_REF = "zirqkouammpwxlqfbsvf"
LANE_TITLES = {
    "atlas": "Atlas",
    "noel": "Noel",
    "wnph": "WNPH",
    "titus": "Titus",
    "shared": "Shared",
}


def resolve_request(title: str, body: str) -> dict[str, str]:
    fields: dict[str, str] = {}
    for raw in body.splitlines():
        match = re.fullmatch(r"([a-z_]+):\\s*([^\\s]+)\\s*", raw)
        if not match:
            continue
        key, value = match.groups()
        if key in fields and fields[key] != value:
            raise ValueError(f"duplicate conflicting field: {key}")
        fields[key] = value

    required = ("migration_version", "release_lane", "production_target", "source_branch")
    missing = [key for key in required if key not in fields]
    if missing:
        raise ValueError("missing required release-request field(s): " + ", ".join(missing))

    version = fields["migration_version"]
    lane = fields["release_lane"]
    target = fields["production_target"]
    source_branch = fields["source_branch"]
    if not re.fullmatch(r"\\d{14}", version):
        raise ValueError("migration_version must be exactly 14 digits")
    if lane not in LANE_TITLES:
        raise ValueError("release_lane must be atlas, noel, wnph, titus, or shared")
    if target != PROJECT_REF:
        raise ValueError("production_target does not match noel-core production")
    if source_branch != "main":
        raise ValueError("source_branch must be main")

    expected_title = f"Production release request: {LANE_TITLES[lane]} {version}"
    if title != expected_title:
        raise ValueError(f"issue title must be exactly: {expected_title}")
    return {
        "migration_version": version,
        "release_lane": lane,
        "production_target": target,
    }


def main() -> int:
    try:
        resolved = resolve_request(
            os.environ.get("ISSUE_TITLE", ""),
            os.environ.get("ISSUE_BODY", ""),
        )
        output_path = os.environ.get("GITHUB_OUTPUT")
        if not output_path:
            raise ValueError("GITHUB_OUTPUT is required")
        with Path(output_path).open("a", encoding="utf-8") as output:
            for key, value in resolved.items():
                output.write(f"{key}={value}\\n")
    except (OSError, ValueError) as error:
        print(str(error), file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
