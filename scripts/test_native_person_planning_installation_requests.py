#!/usr/bin/env python3
import os
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
WORKFLOW = ROOT / ".github/workflows/production-schema-clone-validation.yml"

NATIVE_TITLE = "Production schema validation request: Atlas native Person planning installation candidate signed native plan"
CUMULATIVE_TITLE = "Production schema validation request: Atlas native Person planning installation candidate cumulative evidence"
BASE = {
    "release_lane": "atlas",
    "production_target": "zirqkouammpwxlqfbsvf",
    "candidate_sha": "f8cd8c4c4a49101dc6eb7444b45ea998af1f5310",
    "migration_blob": "f209b55931dd3ab90573bb62d15054c36f4d0180",
    "fixture_blob": "78a163e06573a85fbdaf7c4e62dfbd0dfe4ccd5d",
    "native_plan_proof_blob": "b20dbb75ab4453fd1f5d374c07d66bdbba880956",
    "cumulative_proof_blob": "64b5329e4c546d1a79c84401018139b080f539c0",
}

class NativePlanningRequestTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        text = WORKFLOW.read_text()
        marker = "          python3 - <<'PY'\n"
        start = text.index(marker) + len(marker)
        end = text.index("\n          PY", start)
        cls.parser = "\n".join(line[10:] if line.startswith("          ") else line
                                for line in text[start:end].splitlines())

    def run_request(self, title, scope, selected, flag, extra=""):
        fields = {
            "diagnostic_scope": scope,
            **BASE,
            "selected_proof_blob": selected,
        }
        body = "\n".join(f"{key}: {value}" for key, value in fields.items()) + extra
        with tempfile.TemporaryDirectory() as temporary:
            output = Path(temporary) / "github-output"
            env = os.environ.copy()
            env.update({
                "ISSUE_TITLE": title,
                "ISSUE_BODY": body,
                "REQUEST_ACTOR": "optical-lift",
                "REPO_OWNER": "optical-lift",
                "GITHUB_OUTPUT": str(output),
            })
            result = subprocess.run(
                ["python3", "-c", self.parser],
                env=env,
                capture_output=True,
                text=True,
            )
            return result, output.read_text() if output.exists() else ""

    def test_signed_native_plan_request_writes_real_newline_separated_outputs(self):
        result, output = self.run_request(
            NATIVE_TITLE,
            "atlas_native_person_planning_installation_candidate_signed_native_plan_clone_only_v1",
            BASE["native_plan_proof_blob"],
            "native_plan_installation_probe",
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(output, (
            "migration_version=20261213153253\n"
            "release_lane=atlas\n"
            "candidate_sha=f8cd8c4c4a49101dc6eb7444b45ea998af1f5310\n"
            "native_plan_installation_probe=1\n"
        ))

    def test_cumulative_evidence_request_writes_real_newline_separated_outputs(self):
        result, output = self.run_request(
            CUMULATIVE_TITLE,
            "atlas_native_person_planning_installation_candidate_cumulative_evidence_clone_only_v1",
            BASE["cumulative_proof_blob"],
            "cumulative_installation_probe",
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(output, (
            "migration_version=20261213153253\n"
            "release_lane=atlas\n"
            "candidate_sha=f8cd8c4c4a49101dc6eb7444b45ea998af1f5310\n"
            "cumulative_installation_probe=1\n"
        ))

    def test_altered_candidate_pin_is_rejected(self):
        result, output = self.run_request(
            NATIVE_TITLE,
            "atlas_native_person_planning_installation_candidate_signed_native_plan_clone_only_v1",
            BASE["native_plan_proof_blob"],
            "native_plan_installation_probe",
            "migration_blob: " + "0" * 40 + "\n",
        )
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(output, "")

if __name__ == "__main__":
    unittest.main()
