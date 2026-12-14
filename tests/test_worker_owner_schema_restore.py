"""Test the exact restore transformer and the actual harness block in PG17."""
import importlib.util
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT=Path(__file__).resolve().parents[1]
spec=importlib.util.spec_from_file_location("restore",ROOT/"scripts/prepare-worker-owner-schema-restore.py")
restore=importlib.util.module_from_spec(spec)
spec.loader.exec_module(restore)
OWNER=restore.OWNER
FIXTURE=f"""CREATE SCHEMA transcript_core AUTHORIZATION postgres;
CREATE SCHEMA transcript_core_worker_v1 AUTHORIZATION postgres;
CREATE FUNCTION transcript_core.a() RETURNS integer LANGUAGE sql AS 'SELECT 1';
ALTER FUNCTION transcript_core.a() OWNER TO {OWNER};
CREATE FUNCTION transcript_core.b() RETURNS integer LANGUAGE sql AS 'SELECT 2';
ALTER FUNCTION transcript_core.b() OWNER TO {OWNER};
CREATE FUNCTION transcript_core_worker_v1.c() RETURNS integer LANGUAGE sql AS 'SELECT 3';
ALTER FUNCTION "transcript_core_worker_v1".c() OWNER TO "{OWNER}";
GRANT USAGE ON SCHEMA transcript_core TO {OWNER};
"""

class RestoreProof(unittest.TestCase):
    def test_exact_insertion(self):
        result=restore.prepare(FIXTURE)
        self.assertEqual(result.count("GRANT CREATE ON SCHEMA "),2)
        for schema in restore.SCHEMAS:
            self.assertLess(result.index(f"CREATE SCHEMA {schema} AUTHORIZATION"), result.index(f"GRANT CREATE ON SCHEMA {schema} TO"))
        # All original lines remain in order and unmodified.
        self.assertEqual([line for line in result.splitlines() if line in FIXTURE.splitlines()],FIXTURE.splitlines())
    def test_denial(self):
        for source in (FIXTURE.replace("transcript_core_worker_v1","unrelated"), FIXTURE+f"SET ROLE {OWNER};\n", FIXTURE+f"ALTER TABLE transcript_core.secret OWNER TO {OWNER};\n",FIXTURE.replace("ALTER FUNCTION transcript_core.a()","ALTER FUNCTION\n transcript_core.a()")):
            with self.subTest(source=source):
                with self.assertRaises(ValueError): restore.prepare(source)
    @unittest.skipUnless(os.environ.get("WORKER_RESTORE_PG17")=="1","isolated PG17 CI only")
    def test_actual_harness_block(self):
        with tempfile.TemporaryDirectory() as tmp:
            root=Path(tmp)
            schema=root/"schema.sql"
            schema.write_text(FIXTURE)
            artifacts=root/"artifacts";artifacts.mkdir()
            harness=(ROOT/"scripts/validate-production-schema-clone.sh").read_text()
            block=harness.split("# Preserve the installed worker-owned functions",1)[1].split("# Exact v2 package:",1)[0]
            script="# Preserve the installed worker-owned functions"+block
            env={**os.environ,"database_url":"postgresql://postgres:postgres@127.0.0.1:38417/postgres","local_database_port":"38417","schema_clone":str(schema),"runtime_dir":tmp,"artifacts_dir":str(artifacts),"repo_root":str(ROOT)}
            run=subprocess.run(["bash","-euo","pipefail","-c",script],env=env,capture_output=True,text=True)
            if run.returncode:
                self.fail(run.stderr+"\n"+"\n".join(p.read_text() for p in artifacts.glob("*.log")))
            self.assertEqual(schema.read_text(),FIXTURE)
            sql=f"""SELECT (SELECT count(*)=3 FROM pg_proc WHERE proowner='{OWNER}'::regrole)
              AND NOT has_schema_privilege('{OWNER}','transcript_core','CREATE')
              AND NOT has_schema_privilege('{OWNER}','transcript_core_worker_v1','CREATE')
              AND has_schema_privilege('{OWNER}','transcript_core','USAGE')
              AND NOT has_schema_privilege('{OWNER}','transcript_core_worker_v1','USAGE')
              AND NOT pg_has_role('postgres','{OWNER}','SET')
              AND NOT pg_has_role('postgres','{OWNER}','USAGE')
              AND (SELECT count(*)=1 FROM pg_auth_members WHERE roleid='{OWNER}'::regrole)
              AND EXISTS(SELECT 1 FROM pg_auth_members WHERE roleid='{OWNER}'::regrole AND member='postgres'::regrole AND admin_option AND NOT inherit_option AND NOT set_option);"""
            out=subprocess.check_output(["psql",env["database_url"],"-XAt","-v","ON_ERROR_STOP=1","-c",sql],text=True).strip()
            self.assertEqual(out,"t")

if __name__=="__main__":
    unittest.main()
