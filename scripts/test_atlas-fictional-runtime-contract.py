#!/usr/bin/env python3
import unittest
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
class RuntimeContract(unittest.TestCase):
    def setUp(self):
        self.workflow=(ROOT/".github/workflows/atlas-fictional-runtime.yml").read_text()
        self.runner=(ROOT/"scripts/atlas_fictional_runtime.py").read_text()
        self.browser=(ROOT/"scripts/atlas-fictional-browser_test.mjs").read_text()
        self.request_parser=(ROOT/"scripts/atlas-fictional-request-parser.py").read_text()
    def test_exact_source_and_protected_environment(self):
        for marker in ("environment: production","NOEL_CORE_DATABASE_URL:","ATLAS_ROLES_DUMP:","ATLAS_SCHEMA_DUMP:"):
            self.assertIn(marker,self.workflow)
        self.assertIn("487ad627e240b372b44962a9f3b411ca25eb446a",self.request_parser)
        self.assertNotIn("--schema-only",self.workflow)
        self.assertIn("scripts/atlas-fictional-browser_test.mjs",self.workflow)
        self.assertIn("capture-schema:",self.workflow)
        self.assertIn("needs: capture-schema",self.workflow)
        capture=self.workflow.split("  runtime:",1)[0]
        runtime=self.workflow.split("  runtime:",1)[1]
        self.assertIn("NOEL_CORE_DATABASE_URL:",capture)
        self.assertNotIn("NOEL_CORE_DATABASE_URL: ${{ secrets.",runtime)
        self.assertIn("actions/upload-artifact@v4",capture)
        self.assertIn("actions/download-artifact@v4",runtime)
        self.assertIn("sha256sum --check schema-capture.sha256",runtime)
        self.assertIn("rm -rf \"$RUNNER_TEMP/atlas-schema-capture\"",runtime)
        self.assertIn("rm -f \"$HOME/.docker/config.json\"",runtime)
        self.assertEqual(self.workflow.count("ATLAS_HOUSEHOLD_WRITER_URL:"),1)
        self.assertEqual(self.workflow.count("ATLAS_HOME_READBACK_URL:"),1)
    def test_no_placeholder_or_unconditional_receipts(self):
        for source in (self.workflow,self.runner,self.browser):
            self.assertNotIn("synthetic-anon-key",source)
            self.assertNotIn('negative_permission_case:"verified"',source)
            self.assertNotIn('readback:"verified"',source)
        self.assertIn("raise RuntimeError",self.runner)
        self.assertIn('with_name("atlas-fictional-browser_test.mjs")',self.runner)
        self.assertIn("node --check scripts/atlas-fictional-browser_test.mjs",self.workflow)
    def test_runtime_requires_distinct_canonical_stages(self):
        for name in ("ATLAS_COMPLIMENTARY_ADMISSION_RPC","ATLAS_PERSON_VERIFY_RPC","ATLAS_HOUSEHOLD_MEMBER_UPSERT_RPC","ATLAS_HOUSEHOLD_INVITATION_CREATE_RPC","ATLAS_HOUSEHOLD_INVITATION_PREVIEW_RPC","ATLAS_HOUSEHOLD_INVITATION_ACCEPT_RPC"):
            self.assertIn(name,self.runner)
        self.assertIn("state",self.runner) ; self.assertIn("hasPrincipal",self.runner)
        self.assertNotIn("ATLAS_FICTIONAL_HOUSEHOLD_INVITATION_TOKEN",self.workflow)
        self.assertNotIn("ATLAS_HOUSEHOLD_INVITATION_TOKEN",self.runner)
        self.assertIn('invite_create,{"p_member_id":member_result["member"]["id"]},sessions[0]',self.runner)
        self.assertIn('preview,{"p_token":invitation},sessions[1]',self.runner)
        self.assertIn('accept,{"p_token":invitation},sessions[1]',self.runner)
        self.assertIn('"token_persisted":False',self.runner)
        for marker in ("identity_receipt","household_receipt","runtime-receipt"):
            self.assertIn(marker,self.runner)
    def test_browser_requires_actual_home_contract(self):
        for marker in ("principal_upsert_household_rhythm_api_v1","personal_setup_self_api_v1","Save weekly work","principal_household_rhythm_authoring_v1","canonical readback","signed outsider"):
            self.assertIn(marker,self.browser)
        self.assertIn("home-desktop.png",self.browser); self.assertIn("home-mobile.png",self.browser)
        self.assertIn('getByRole("button",{name:"Index · up one level",exact:true})',self.browser)
        self.assertIn('getByRole("button",{name:"Open Household work page",exact:true})',self.browser)
        self.assertNotIn('getByRole("button",{name:/Household work/i})',self.browser)
        self.assertIn('"Authorization":"Bearer "+token',self.browser)
        self.assertIn("writer request payload was not captured",self.browser)
        self.assertIn("signed outsider denial changed Household rhythm state",self.browser)
if __name__=="__main__":unittest.main()
