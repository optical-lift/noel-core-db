"""Run the actual released policy restore helper against a fictional PG17 catalog."""
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
HARNESS = (ROOT/"scripts/validate-production-schema-clone.sh").read_text()
HELPER = HARNESS.split("restore_released_native_storage_policies() {\n",1)[1].split("\n}\n\nif [ \"$version\" = 20261214020139 ]",1)[0]
GATE = 'if [ "$version" = 20261214020139 ]' + HARNESS.split('if [ "$version" = 20261214020139 ]',1)[1].split('\nphase="baseline domain schema lint"',1)[0]
SQL = "postgresql://postgres:postgres@127.0.0.1:38417/postgres"

class StorageRestore(unittest.TestCase):
    def test_order_and_existing_callback_path(self):
        self.assertLess(HARNESS.index("restore_released_native_storage_policies\nfi\n\nphase=\"baseline"),HARNESS.index('phase="candidate migration application"'))
        self.assertIn('if [ "$signed_private_callback_executor_probe" = true ] || [ "$signed_private_callback_runtime_probe" = true ]; then\n  restore_released_native_storage_policies', HARNESS)
        self.assertIn("d3ba560a91e6c042fc1c8601d6df08c1",HELPER)
    @unittest.skipUnless(os.environ.get("RADIO_RESTORE_PG17")=="1","isolated PG17 CI only")
    def test_exact_restored_policy_and_radio_alter(self):
        with tempfile.TemporaryDirectory() as tmp:
            candidate = ROOT/"candidate"
            migration = candidate/"supabase/migrations/20261214020139_shared_radio_publication_circulation_v1.sql"
            validation = candidate/"validation/migrations/20261214020139_shared_radio_publication_circulation_v1.sql"
            env = {**os.environ,"repo_root":str(ROOT),"artifacts_dir":tmp,"database_url":SQL,
                   "local_database_port":"38417","version":"20261214020139","lane":"shared",
                   "candidate_migration":str(migration),"candidate_validation":str(validation),"candidate_fixture":""}
            script = "restore_released_native_storage_policies() {\n"+HELPER+"\n}\n"+GATE
            # Reproduce the actual harness's changed working directory.
            # All real candidate SHA/blob/locality gates remain active.
            for rejected in ({"lane":"atlas"},{"candidate_validation":""},{"database_url":"postgresql://postgres:postgres@127.0.0.1:38418/postgres"},{"candidate_fixture":"unexpected"}):
                bad=subprocess.run(["bash","-euo","pipefail","-c",script],cwd=tmp,env={**env,**rejected},capture_output=True,text=True)
                self.assertEqual(bad.returncode,2,bad.stderr)
                self.assertIn("REFUSE Radio Storage parity",bad.stderr)
            run=subprocess.run(["bash","-euo","pipefail","-c",script],cwd=tmp,env=env,capture_output=True,text=True)
            if run.returncode:
                self.fail(run.stderr+"\n"+"\n".join(p.read_text() for p in Path(tmp).glob("*.log")))
            # Exercise the exact production ALTER POLICY statement, without
            # pretending the minimal fixture proves complete Radio admission.
            source=migration.read_text()
            start=source.index("ALTER POLICY transcript_core_listening_render_read_guard_v1")
            statement=source[start:source.index(";",start)+1]
            subprocess.run(["psql",SQL,"-X","-v","ON_ERROR_STOP=1","-c",statement],check=True)
            result=subprocess.check_output(["psql",SQL,"-XAt","-v","ON_ERROR_STOP=1","-c", """SELECT count(*)=1 FROM pg_policies WHERE schemaname='storage' AND tablename='objects' AND policyname='transcript_core_listening_render_read_guard_v1' AND permissive='RESTRICTIVE' AND cmd='SELECT' AND roles=ARRAY['authenticated'::name] AND qual LIKE '%titus_radio_private_artifact_storage_access_self_v1%' AND qual LIKE '%listening_render_storage_authorized_self_v1%';"""],text=True).strip()
            self.assertEqual(result,"t")

if __name__=="__main__":
    unittest.main()
