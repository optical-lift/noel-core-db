"""Ordinary integrity-only publication is separate from optional structural evidence."""
from pathlib import Path
import unittest
from pglast import parse_sql

ROOT=Path(__file__).resolve().parents[1]
PATH=ROOT/"candidates/radio_ordinary_upload_publication_v1"

class OrdinaryPublication(unittest.TestCase):
    def test_exact_existing_strong_branch_and_basic_current_custody(self):
        sql=(PATH/"candidate.sql").read_text()
        old=(ROOT/"candidates/radio_completed_publication_v1/admission.sql").read_text()
        old=old.split("CREATE VIEW titus.radio_completed_publication_packages_v1 AS",1)[1].split("REVOKE ALL ON titus.radio_completed_publication_packages_v1",1)[0].strip().rstrip(";")
        strong,basic=sql.split(" UNION ALL",1)
        self.assertIn(old,strong)
        self.assertIn("titus_completed_original_integrity_v1",basic)
        self.assertIn("'fullAudioDecode',false",basic)
        self.assertIn("'embeddedChaptersMatch',false",basic)
        self.assertIn("'classDurationsMatch',false",basic)
        self.assertIn("b.package_sha256=titus.radio_completed_package_digest_v1(b.intake_id)",basic)
        self.assertIn("prior.verification_receipt_sha256=proof.report_sha256",basic)
        self.assertIn("NOT EXISTS (SELECT 1 FROM titus.radio_completed_media_verifications_v1 stronger",basic)
        self.assertNotIn("INSERT INTO",sql)
        self.assertNotIn("GRANT EXECUTE",sql)
        self.assertEqual(len(parse_sql(sql)),4)
        self.assertEqual(len(parse_sql((PATH/"postconditions.sql").read_text())),1)
