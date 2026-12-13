import os
from pathlib import Path
import sys
import tempfile
import unittest
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/"scripts"))
import noel_dev_baseline as b

class BaselineTests(unittest.TestCase):
    def setUp(self):
        tmp=tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root=Path(tmp.name)
        self.src=self.root/"input"
        self.src.mkdir(mode=0o700)
        b.write_private(self.src/"roles.sql",b"CREATE ROLE fictional_reader NOLOGIN;")
        b.write_private(self.src/"schema.sql",b"CREATE SCHEMA fictional; CREATE TABLE fictional.items(id int); ALTER TABLE fictional.items ENABLE ROW LEVEL SECURITY;")

    def test_exact_bytes_and_independent_pin(self):
        bundle=self.root/"approved"
        pin=b.seal(self.src,bundle,"a"*40,"b"*64,"fictional-review")
        self.assertEqual(b.verify(bundle,pin)["postgres_major"],17)
        with self.assertRaises(b.Refusal):
            b.verify(bundle,"0"*64)
        (bundle/"schema.sql").write_text("CREATE SCHEMA changed;")
        with self.assertRaises(b.Refusal):
            b.verify(bundle,pin)

    def test_data_meta_and_password_denied(self):
        for sql in ("INSERT INTO fictional.items VALUES(1);","COPY fictional.items FROM STDIN;","SELECT 1;","WITH q AS (DELETE FROM fictional.items RETURNING *) SELECT * FROM q;","\\i /tmp/other.sql\nCREATE SCHEMA fictional;","DO $$ BEGIN EXECUTE 'SELECT 1'; END $$;","CREATE SERVER remote FOREIGN DATA WRAPPER postgres_fdw;","CREATE ROLE leaked PASSWORD 'not-for-development';","CREATE FUNCTION f() RETURNS text LANGUAGE sql AS $$ SELECT 'postgresql://u:p@host/db' $$;"):
            with self.subTest(sql=sql),self.assertRaises(b.Refusal):
                b.scan(sql.encode(),"schema")

    def test_prologue_and_restriction(self):
        self.assertEqual(b.scan(b"\\restrict ABC123\nSELECT pg_catalog.set_config('search_path', '', false);\nCREATE SCHEMA fictional;\n\\unrestrict ABC123\n","schema"),2)
        with self.assertRaises(b.Refusal):
            b.scan(b"\\restrict ABC\nCREATE SCHEMA fictional;\n\\unrestrict XYZ\n","schema")

    def test_local_publication_shape_not_subscription(self):
        self.assertEqual(b.scan(b"ALTER PUBLICATION supabase_realtime ADD TABLE fictional.items;", "schema"),1)
        for sql in (b"ALTER PUBLICATION supabase_realtime ADD TABLE fictional.items;",
                    b"CREATE SUBSCRIPTION fictional CONNECTION 'host=fictional' PUBLICATION other;",
                    b"ALTER SUBSCRIPTION fictional ENABLE;"):
            with self.assertRaises(b.Refusal):
                b.scan(sql,"roles")
        with self.assertRaises(b.Refusal):
            b.scan(b"CREATE SUBSCRIPTION fictional CONNECTION 'host=fictional' PUBLICATION other;","schema")
        with self.assertRaises(b.Refusal):
            b.scan(b"ALTER SUBSCRIPTION fictional ENABLE;","schema")

    def test_review_inventory_never_emits_literal(self):
        (self.src/"schema.sql").write_text(
            "CREATE SCHEMA fictional;\n-- https://fictional.invalid/private\n"
            "-- example@fictional.invalid\nALTER PUBLICATION supabase_realtime ADD TABLE fictional.items;\n")
        report=self.root/"review.json"
        result=b.review_inventory(self.src,report)
        self.assertEqual(result["schema.sql"]["matching_lines"]["url_or_connection"],1)
        self.assertEqual(result["schema.sql"]["matching_lines"]["email_like"],1)
        self.assertEqual(result["schema.sql"]["matching_lines"]["publication_or_subscription"],1)
        self.assertNotIn("fictional.invalid",report.read_text())
        self.assertEqual(report.stat().st_mode & 0o777,0o600)
        with self.assertRaises(FileExistsError):
            b.review_inventory(self.src,report)

    def test_role_scope_and_permissions(self):
        with self.assertRaises(b.Refusal):
            b.scan(b"CREATE TABLE fictional(id int);","roles")
        os.chmod(self.src/"roles.sql",0o644)
        with self.assertRaises(b.Refusal):
            b.inspect(self.src)

    def test_symlink_and_git_refused(self):
        (self.src/"schema.sql").unlink()
        (self.src/"schema.sql").symlink_to(self.src/"roles.sql")
        with self.assertRaises(b.Refusal):
            b.inspect(self.src)
        (self.root/".git").mkdir()
        with self.assertRaises(b.Refusal):
            b.private_dir(self.src)

if __name__=="__main__":
    unittest.main()
