#!/usr/bin/env python3
"""Executable contract tests for the protected production release request parser."""
import os
import subprocess
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).resolve().parents[1] / "scripts" / "production-db-release-request.py"


def body(lane="noel", version="20261209050711", target="zirqkouammpwxlqfbsvf", branch="main"):
    return (
        f"migration_version: {version}\\n"
        f"release_lane: {lane}\\n"
        f"production_target: {target}\\n"
        f"source_branch: {branch}\\n"
    )


class ReleaseRequestContractTests(unittest.TestCase):
    def run_parser(self, title, request_body):
        with tempfile.NamedTemporaryFile(mode="r+", encoding="utf-8") as output:
            env = os.environ | {
                "ISSUE_TITLE": title,
                "ISSUE_BODY": request_body,
                "GITHUB_OUTPUT": output.name,
            }
            result = subprocess.run(
                ["python3", str(SCRIPT)], env=env, text=True, capture_output=True
            )
            output.seek(0)
            return result, output.read()

    def test_noel_lane_resolves_exact_release(self):
        result, contents = self.run_parser(
            "Production release request: Noel 20261209050711", body()
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(
            contents,
            "migration_version=20261209050711\\n"
            "release_lane=noel\\n"
            "production_target=zirqkouammpwxlqfbsvf\\n",
        )

    def test_all_governed_lanes_have_exact_titles(self):
        for lane, label in (
            ("atlas", "Atlas"), ("noel", "Noel"), ("wnph", "WNPH"),
            ("titus", "Titus"), ("shared", "Shared"),
        ):
            with self.subTest(lane=lane):
                result, _ = self.run_parser(
                    f"Production release request: {label} 20261209050711",
                    body(lane=lane),
                )
                self.assertEqual(result.returncode, 0, result.stderr)

    def test_mismatched_title_target_branch_and_version_fail_closed(self):
        invalid = [
            ("Production release request: Atlas 20261209050711", body()),
            ("Production release request: Noel 20261209050711", body(target="other")),
            ("Production release request: Noel 20261209050711", body(branch="work/topic")),
            ("Production release request: Noel 2026120905071", body(version="2026120905071")),
        ]
        for title, request_body in invalid:
            with self.subTest(title=title, request_body=request_body):
                result, _ = self.run_parser(title, request_body)
                self.assertNotEqual(result.returncode, 0)


if __name__ == "__main__":
    unittest.main()
