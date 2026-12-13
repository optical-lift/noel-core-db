#!/usr/bin/env python3
import os
import subprocess
import unittest
from pathlib import Path
import yaml

ROOT=Path(__file__).resolve().parents[1]
WORKFLOW=ROOT/".github/workflows/atlas-fictional-runtime.yml"

class FictionalWorkflowTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.text=WORKFLOW.read_text()
        cls.workflow=yaml.load(cls.text,Loader=yaml.BaseLoader)

    def test_pull_request_and_issue_event_paths_are_structured_and_unique(self):
        triggers=self.workflow["on"]
        paths=triggers["pull_request"]["paths"]
        self.assertIsInstance(paths,list)
        self.assertEqual(len(paths),len(set(paths)))
        self.assertIn(".github/workflows/atlas-fictional-runtime.yml",paths)
        self.assertIn("scripts/atlas-fictional-browser_test.mjs",paths)
        self.assertIn("scripts/test_atlas-fictional-workflow.py",paths)
        self.assertNotIn("scripts/atlas_fictional_browser_test.mjs",paths)
        self.assertEqual(triggers["issues"]["types"],["opened","edited","reopened"])

    def test_unittest_command_is_not_duplicated(self):
        source=self.workflow["jobs"]["source-contract"]["steps"][-1]["run"]
        self.assertEqual(source.count("-m unittest"),1)

    def test_actual_runtime_credential_assertion_handles_absent_and_present_variable(self):
        runtime_steps=self.workflow["jobs"]["runtime"]["steps"]
        invocation=next(step for step in runtime_steps if step.get("name")=="Run connected fictional runtime")
        matches=[line.strip() for line in invocation["run"].splitlines()
                 if "NOEL_CORE_DATABASE_URL" in line and line.strip().startswith("test -z")]
        expected='test -z "${NOEL_CORE_DATABASE_URL:-}"'
        self.assertEqual(matches,[expected])
        command=matches[0]
        absent=os.environ.copy()
        absent.pop("NOEL_CORE_DATABASE_URL",None)
        allowed=subprocess.run(["bash","-e","-c",command],env=absent,capture_output=True,text=True)
        self.assertEqual(allowed.returncode,0,allowed.stderr)
        populated=os.environ.copy()
        populated["NOEL_CORE_DATABASE_URL"]="postgresql://forbidden.invalid/never-use"
        denied=subprocess.run(["bash","-e","-c",command],env=populated,capture_output=True,text=True)
        self.assertNotEqual(denied.returncode,0,"populated forbidden credential was accepted")

if __name__=="__main__":
    unittest.main()
