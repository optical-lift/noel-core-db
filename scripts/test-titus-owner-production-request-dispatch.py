#!/usr/bin/env python3
"""No database/credentials: test exact owner-only release issue dispatch parsing.

Do not create a production release issue in this test. Actual protected
workflow approval, custody checks and encrypted production URL remain separate.
"""
import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
REQUEST = ROOT / ".github/workflows/production-db-release-request.yml"
PARSER = ROOT / "scripts/production-db-release-request.py"
RELEASE = ROOT / ".github/workflows/production-db-release.yml"
VERSION = "20261104222535"
PROJECT = "zirqkouammpwxlqfbsvf"


def invoke(title, fields, valid):
    with tempfile.TemporaryDirectory(prefix="titus-release-request-") as td:
        output = Path(td) / "response"
        env = dict(os.environ, ISSUE_TITLE=title, ISSUE_BODY=fields,
                   GITHUB_OUTPUT=str(output))
        p = subprocess.run([sys.executable, str(PARSER)],
                           capture_output=True, text=True, env=env)
        if valid:
            assert p.returncode == 0, p.stderr
            value = output.read_text()
            expected_lane = re.search(r"^release_lane: (\S+)$", fields, re.M).group(1)
            assert f"release_lane={expected_lane}\n" in value
            assert f"migration_version={VERSION}\n" in value
            assert f"production_target={PROJECT}\n" in value
        else:
            assert p.returncode != 0, f"accepted invalid request: {title!r}"
            assert not output.exists(), "invalid request returned dispatch inputs"


def main():
    src = REQUEST.read_text()
    release = RELEASE.read_text()
    assert "github.event.issue.author_association == 'OWNER'" in src
    assert "github.event.issue.state == 'open'" in src
    assert "python3 scripts/production-db-release-request.py" in src
    assert "source_branch != \"main\"" in PARSER.read_text()
    assert "gh workflow run production-db-release.yml" in src
    for field in ("--ref main", "-f release_lane=", "-f migration_version=", "-f confirm_project_ref="):
        assert field in src
    assert "environment: production" in release
    assert "github.ref == 'refs/heads/main'" in release
    assert "- titus" in release
    assert "bash scripts/check-titus-formation-custody.sh" in release
    assert "scripts/release-production-migration.sh" in release
    assert "cancel-in-progress: false" in release
    parser = PARSER.read_text()
    for lane in ("atlas", "noel", "wnph", "titus", "shared"):
        assert f"\"{lane}\"" in parser

    fields = "\n".join([
        f"migration_version: {VERSION}",
        "release_lane: titus",
        f"production_target: {PROJECT}",
        "source_branch: main",
    ])
    invoke(f"Production release request: Titus {VERSION}", fields, True)
    noel_fields = fields.replace("release_lane: titus", "release_lane: noel")
    invoke(f"Production release request: Noel {VERSION}", noel_fields, True)
    invoke(f"Production release request: Atlas {VERSION}", fields, False)
    invoke(f"Production release request: Titus {VERSION}", fields.replace(
        "release_lane: titus", "release_lane: atlas"), False)
    invoke(f"Production release request: Titus {VERSION}", fields.replace(
        "source_branch: main", "source_branch: work"), False)
    invoke(f"Production release request: Titus {VERSION}", fields.replace(
        f"production_target: {PROJECT}", "production_target: other"), False)
    invoke(f"Production release request: Titus {VERSION}", fields.replace(
        "migration_version: " + VERSION, "migration_version: 123"), False)
    invoke(f"Production release request: Titus {VERSION}", fields + "\nrelease_lane: atlas", False)
    print("PASS: exact owner-only release issue parser, Noel/Titus lanes, wrong lane/name/"
          "target/branch/version and conflicting duplicates rejected; protected "
          "workflow selection unchanged. No release issue was created.")


if __name__ == "__main__":
    main()
