#!/usr/bin/env python3
import re, unittest
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
WF=ROOT/".github/workflows/atlas-fictional-runtime.yml"
class RuntimeContract(unittest.TestCase):
    def setUp(self):
        self.workflow=WF.read_text()
        self.runner=(ROOT/"scripts/atlas_fictional_runtime.py").read_text()
        self.browser=(ROOT/"scripts/atlas_fictional_browser_test.mjs").read_text()
    def test_exact_source_and_protected_environment(self):
        self.assertIn("environment: production",self.workflow)
        self.assertIn("a18118e0d475bc26d0d2bc18285cd84ad75869df",self.workflow)
        self.assertIn("NOEL_CORE_DATABASE_URL:",self.workflow)
        self.assertIn("ATLAS_ROLES_DUMP:",self.workflow)
        self.assertIn("ATLAS_SCHEMA_DUMP:",self.workflow)
        self.assertNotIn("--schema-only",self.workflow)
    def test_no_placeholder_or_unconditional_receipts(self):
        for source in (self.workflow,self.runner,self.browser):
            self.assertNotIn("synthetic-anon-key",source)
            self.assertNotIn("negative_permission_case:\"verified\"",source)
            self.assertNotIn("readback:\"verified\"",source)
        self.assertIn("raise RuntimeError",self.runner)
    def test_runtime_requires_canonical_stage_contract(self):
        for name in ("ATLAS_COMPLIMENTARY_ADMISSION_RPC","ATLAS_PERSON_ESTABLISH_RPC","ATLAS_HOUSEHOLD_ESTABLISH_RPC","ATLAS_HOUSEHOLD_INVITATION_TOKEN"):
            self.assertIn(name,self.runner)
        for marker in ("identity_receipt","admission_receipt","household_receipt"):
            self.assertIn(marker,self.runner)
    def test_browser_requires_explicit_outcomes(self):
        for marker in ("ATLAS_HOME_CARE_SELECTOR","ATLAS_HOME_CONFIRM_SELECTOR","ATLAS_HOME_READBACK_URL","ATLAS_NEGATIVE_URL"):
            self.assertIn(marker,self.browser)
        self.assertIn("expected_status",self.browser)
        self.assertIn("readback",self.browser)
if __name__=="__main__": unittest.main()
