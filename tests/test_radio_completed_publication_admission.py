"""Source contract and real PG17 exact ALTER rehearsal (not signed acceptance)."""
from pathlib import Path
import os
import re
import subprocess
import unittest
from pglast import parse_sql, ast
ROOT=Path(__file__).resolve().parents[1]
SOURCE=(ROOT/"candidates/radio_completed_publication_v1/admission.sql").read_text()
class AdmissionSource(unittest.TestCase):
    def test_private_native_source_extension(self):
        statements=parse_sql(SOURCE)
        self.assertEqual([i for i,s in enumerate(statements) if isinstance(s.stmt,ast.TransactionStmt)],[0,len(statements)-1])
        self.assertIn("completed_binding_id uuid UNIQUE REFERENCES titus.radio_completed_production_bindings_v1",SOURCE)
        self.assertIn("b.package_sha256=titus.radio_completed_package_digest_v1(b.intake_id)",SOURCE)
        self.assertIn("x.object_version",SOURCE)
        self.assertIn("successor.supersedes_relationship_id=current_em.id",SOURCE)
        self.assertIn("v.report_sha256=encode(sha256",SOURCE)
        self.assertIn("classContentEquivalenceVerified'='false'::jsonb",SOURCE)
        self.assertIn("PERFORM titus.require_completed_intake_session_v1()",SOURCE)
        self.assertIn("PERFORM public.titus_radio_bind_completed_production_self_api_v1(",SOURCE)
        self.assertIn("FOR UPDATE",SOURCE)
        self.assertIn("'publicationApproved',false",SOURCE)
        self.assertNotRegex(SOURCE,r"(?i)INSERT\s+INTO\s+(?:transcript_core|titus\.radio_(?:publication|distribution|subscription))")
        self.assertNotRegex(SOURCE,r"(?i)ALTER\s+POLICY|CREATE\s+POLICY")
        self.assertEqual(len(re.findall(r"(?im)^CREATE FUNCTION public\.",SOURCE)),1)
    def test_existing_publisher_and_listener_source_extensions(self):
        folder=ROOT/"candidates/radio_completed_publication_v1"
        publisher=(folder/"publisher.sql").read_text()
        listener=(folder/"listener.sql").read_text()
        composed=(folder/"candidate.sql").read_text()
        self.assertEqual(composed,SOURCE.rstrip()[:-7]+"\n"+publisher.rstrip()+"\n\n"+listener.rstrip()+"\n\nCOMMIT;\n")
        statements=parse_sql(composed)
        self.assertEqual([i for i,s in enumerate(statements) if isinstance(s.stmt,ast.TransactionStmt)],[0,len(statements)-1])
        for part in (publisher,listener):
            self.assertGreater(len(parse_sql(part)),0)
            self.assertNotRegex(part,r"(?i)INSERT\s+INTO\s+(?:transcript_core|titus\.radio_distribution_rights)")
        for name in ("stage_edition","publish_edition","publication_workspace"):
            self.assertIn("CREATE OR REPLACE FUNCTION public.titus_radio_"+name+"_self_api_v1",publisher)
        for part in (publisher,listener):
            self.assertIn("cp.package_sha256=",part)
            self.assertIn("cp.report_sha256=",part)
            self.assertIn("cp.ledger_id=",part)
            self.assertIn("private_stream','private_read",part)
        self.assertIn("CREATE OR REPLACE FUNCTION titus.radio_publication_entitled_self_v1",listener)
        self.assertIn("CREATE OR REPLACE FUNCTION public.titus_radio_catalog_self_api_v1",listener)
        self.assertIn("m.asset_role IN ('continuous_audio','class_audio','cover_art','companion_pdf','publication_metadata')",listener)
        self.assertNotIn("mastering_manifest",listener)
        self.assertNotIn("release_receipt",listener)
        self.assertNotIn("approval_status",listener)
        self.assertEqual(re.findall(r"(?im)^ALTER POLICY (\w+)",listener),
            ["radio_completed_intake_read_v1","radio_completed_intake_read_guard_v1"])
        self.assertNotIn("private_download",listener)
    def test_exact_admission_alter_pg17(self):
        db=os.environ.get("RADIO_ADMISSION_TEST_DB")
        self.assertEqual(db,"postgresql://postgres:postgres@127.0.0.1:5432/postgres","disposable test DSN required")
        version=subprocess.check_output(["psql",db,"-XAt","-c","show server_version_num"],text=True).strip()
        self.assertTrue(170000<=int(version)<180000)
        alter=SOURCE.split("ALTER TABLE titus.radio_verified_artifact_admissions_v1",1)[1].split(") IS TRUE);",1)[0]
        actual="ALTER TABLE titus.radio_verified_artifact_admissions_v1"+alter+") IS TRUE);"
        fixtures=ROOT/"candidates/radio_completed_publication_v1"
        script=(fixtures/"constraint_fixture.sql").read_text()+actual+"\n"+(fixtures/"constraint_assertions.sql").read_text()
        result=subprocess.run(["psql",db,"-X","-v","ON_ERROR_STOP=1"],input=script,text=True,capture_output=True)
        self.assertEqual(result.returncode,0,result.stderr)
if __name__=="__main__":
    unittest.main()
