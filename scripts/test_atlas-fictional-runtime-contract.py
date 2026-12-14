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
        self.restore=(ROOT/"scripts/atlas-fictional-schema-restore.sh").read_text()
        self.sanitizer=(ROOT/"scripts/atlas-fictional-schema-sanitize.py").read_text()
    def test_exact_source_and_protected_environment(self):
        for marker in ("environment: production","NOEL_CORE_DATABASE_URL:","ATLAS_ROLES_DUMP:","ATLAS_SCHEMA_DUMP:"):
            self.assertIn(marker,self.workflow)
        self.assertIn("487ad627e240b372b44962a9f3b411ca25eb446a",self.request_parser)
        self.assertNotIn("--schema-only",self.workflow)
        self.assertIn("scripts/atlas-fictional-browser_test.mjs",self.workflow)
        self.assertIn("NEXT_PUBLIC_ATLAS_COMPLIMENTARY_TESTING_ENABLED=true",self.workflow)
        self.assertIn("ATLAS_DISPOSABLE_DATABASE_URL:",self.workflow)
        self.assertNotIn("\\${{",self.workflow)
        self.assertIn("ISSUE_TITLE: ${{ github.event.issue.title }}",self.workflow)
        self.assertIn("scripts/atlas-fictional-browser_test.mjs",self.workflow)
        self.assertNotIn("scripts/atlas_fictional_browser_test.mjs",self.workflow)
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
        self.assertIn("atlas-fictional-schema-sanitize.py",self.restore)
        self.assertIn("REVOKE ALL ON FUNCTION public.redeem_personal_atlas_complimentary_test_self_api_v1(text) FROM anon",self.restore)
        self.assertIn("disabled != enabled",self.sanitizer)
        self.assertIn("unbalanced restore-only trigger toggles",self.sanitizer)
    def test_no_placeholder_or_unconditional_receipts(self):
        for source in (self.workflow,self.runner,self.browser):
            self.assertNotIn("synthetic-anon-key",source)
            self.assertNotIn('negative_permission_case:"verified"',source)
            self.assertNotIn('readback:"verified"',source)
        self.assertIn("raise RuntimeError",self.runner)
        self.assertIn('with_name("atlas-fictional-browser_test.mjs")',self.runner)
        self.assertIn("node --check scripts/atlas-fictional-browser_test.mjs",self.workflow)
    def test_runtime_issues_only_local_disposable_complimentary_codes(self):
        self.assertIn("personal_atlas_complimentary_test_invitations",self.runner)
        self.assertIn("code_digest",self.runner)
        self.assertIn("expires_at",self.runner)
        self.assertIn("psql",self.runner)
        self.assertIn("ATLAS_DISPOSABLE_DATABASE_URL",self.runner)
        self.assertIn("fictional admission seed target must be the exact loopback clone",self.runner)
        self.assertIn('env.pop(name,None)',self.runner)
        self.assertNotIn("/auth/v1/signup",self.runner)
        self.assertNotIn("access_token",self.runner)
        self.assertNotIn("ATLAS_FICTIONAL_PASSWORD",self.workflow)
        self.assertNotIn("NOEL_CORE_DATABASE_URL: ${{ secrets.NOEL_CORE_DATABASE_URL }}",self.workflow.split("  runtime:",1)[1])
        self.assertIn("Atlas email OTP and local disposable invitation",self.runner)
        self.assertIn("verify_local_admission_contract(database_url)",self.runner)
        self.assertIn("personal_atlas_complimentary_test_invitations",self.runner)
        self.assertIn("redeem_personal_atlas_complimentary_test_self_api_v1",self.runner)
        self.assertIn("extensions.digest(v_code,'sha256')",self.runner)
        self.assertIn("'authenticated_cannot_read_table'",self.runner)
        self.assertIn("has_table_privilege('authenticated'",self.runner)
        self.assertIn("def verify_evidence(root):",self.runner)
        self.assertIn("fictional evidence contains an unexpected file or symlink",self.runner)
        self.assertIn("fictional evidence failed credential and identity sanitation",self.runner)
        self.assertIn("atlas-fictional-app.log",self.runner)
        self.assertNotIn('root/"atlas.log"',self.runner)
    def test_canonical_household_identity_stages_use_two_signed_people(self):
        for marker in ("personal_household_upsert_member_self_api_v1","household_identity_invite_create_self_api_v1","household_identity_invite_preview_self_api_v1","household_identity_invite_accept_self_api_v1"):
            self.assertIn(marker,self.browser)
        self.assertIn('preview.data.accessGranted!==false',self.browser)
        self.assertIn('accepted.data.notebookMerged!==false',self.browser)
        self.assertIn('accepted.data.householdMemberModified!==false',self.browser)
        self.assertIn("token_persisted:false",self.browser)
    def test_browser_uses_supported_atlas_email_and_bookplate_ui(self):
        for marker in ('Have an Atlas access code?','Your Atlas email','Complimentary access code','Email verification code','Verify code →','Your name','continue →','Pause Foundry'):
            self.assertIn(marker,self.browser)
        self.assertIn("/api/v1/messages",self.browser)
        self.assertIn("/api/v1/message/",self.browser)
        self.assertNotIn("auth/v1/token?grant_type=password",self.browser)
        self.assertNotIn("localStorage.setItem",self.browser)
        self.assertIn("mailpitOtpFor",self.browser)
        self.assertIn('input[aria-label="Your name"]:visible',self.browser)
        self.assertIn('[aria-label="Optional personal email connection"] button[aria-label="Pause Foundry"]:visible',self.browser)
        self.assertIn('same governed',self.browser)
        self.assertNotIn('Not now · continue',self.browser)
        self.assertIn('visibleName.count()!==1',self.browser)
        self.assertIn('button:visible',self.browser)
        self.assertIn('continueButton.count()!==1',self.browser)
        self.assertIn('supabaseUrl+"/auth/v1/user"',self.browser)
        self.assertIn("genuine_distinct_GoTrue_sessions:true",self.browser)
        self.assertIn("independent OTP flows did not produce distinct signed GoTrue Persons",self.browser)
    def test_browser_requires_actual_home_contract_and_signed_denial(self):
        for marker in ("principal_upsert_household_rhythm_api_v1","personal_setup_self_api_v1","Save weekly work","principal_household_rhythm_authoring_v1","Expand Home","Open Home page",'getByRole("article",{name:"Household work",exact:true})',"signed second Person owner-bound Household operation","denied with 403","changed owner's Household rhythm state"):
            self.assertIn(marker,self.browser)
        self.assertNotIn("Household work Index category absent",self.browser)
        self.assertIn("home-desktop.png",self.browser)
        self.assertIn("home-mobile.png",self.browser)
        self.assertIn("writer request payload was not captured",self.browser)
        self.assertIn("canonical readback identity failed",self.browser)
        self.assertIn("personal_household_members_self_api_v1",self.browser)
        self.assertIn("invitationBefore.data.state!==\"pending\"",self.browser)
        self.assertIn("changed the pending invitation state",self.browser)
        self.assertIn("changed the affected Household member state",self.browser)
        self.assertIn('denial_invariants:"rhythm_invitation_member_state_unchanged"',self.browser)
        self.assertIn('"principal_upsert_household_rhythm_api_v1"',self.browser)
        self.assertIn("outsider care record crossed into the owner's canonical Household read",self.browser)
        self.assertIn("owner care record crossed into the independent Person's canonical Household read",self.browser)
        self.assertIn("care_record_isolation:",self.browser)

    def test_invitation_preflight_reports_only_bounded_contract_labels(self):
        start=self.runner.index("def verify_local_admission_contract(database_url):")
        end=self.runner.index("\ndef verify_evidence(root):",start)
        preflight=self.runner[start:end]
        for label in ("table_present","required_columns","anon_cannot_read_table",
                      "authenticated_cannot_read_table","exact_signature","security_definer",
                      "authenticated_can_execute","anon_cannot_execute","verified_email_guard",
                      "digest_match","issued_and_unexpired","serialized_claim","no_stripe_obligation"):
            self.assertIn("'"+label+"'",preflight)
        self.assertIn("json.loads(result.stdout.strip())",preflight)
        self.assertIn("local complimentary invitation contract failed checks: ",preflight)
        self.assertNotIn("print(result.stdout)",preflight)
        self.assertNotIn("p.prosrc,",preflight)

if __name__=="__main__":unittest.main()
