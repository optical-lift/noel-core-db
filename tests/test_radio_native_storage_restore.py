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
    def test_corrected_numbered_carrier_is_pinned_and_mandatory(self):
        workflow = (ROOT/".github/workflows/production-schema-clone-validation.yml").read_text()
        version = "20261214034915"
        head = "24e718bf50bc67143972714b21a2e439e9805a8d"
        blob = "2bd472da68b0e2f12a3c543d1c6a44d69ef5beed"
        worker = "9a39d1539ce8643798396b32f81e391497bc38e9"
        for pin in (version, head, blob, worker, "9eb034153fd4c935959c9b329ee5ecbb53ff32a1"):
            self.assertIn(pin,HARNESS)
            self.assertIn(pin,workflow)
        early = HARNESS.index("REFUSE unpinned corrected Radio signed carrier or hosted credentials")
        startup = HARNESS.index('elif [ "$signed_radio_publication_probe" = true ]; then')
        restore = HARNESS.index('phase="verify corrected Radio local Storage baseline restoration"')
        application = HARNESS.index('phase="candidate migration application"')
        postconditions = HARNESS.index('>"$artifacts_dir/postconditions.log"')
        foundation = HARNESS.index('phase="corrected Radio signed canonical fixture foundation"')
        artifacts = HARNESS.index('phase="corrected Radio signed native worker and written artifact admissions"')
        circulation = HARNESS.index('phase="corrected Radio signed publication, listening, written and revocation journey"')
        lint = HARNESS.index('phase="candidate domain schema lint"')
        self.assertEqual(sorted([early,startup,restore,application,postconditions,foundation,artifacts,circulation,lint]),
                         [early,startup,restore,application,postconditions,foundation,artifacts,circulation,lint])
        self.assertIn('signed_radio_publication_probe=true',HARNESS[early:startup])
        self.assertIn('restore_released_native_storage_policies',HARNESS[restore:application])
        self.assertIn('restore_radio_released_base_storage_policies',HARNESS[restore:application])
        self.assertNotIn('storage-api',HARNESS[startup:HARNESS.index('elif',startup+5)])
        self.assertIn('data["signedCirculationJourney"]=="PASS"',HARNESS[circulation:lint])
        self.assertIn('data["migrationVersion"]=="20261214034915"',HARNESS[circulation:lint])
        self.assertIn('data["livePublication"] is False',HARNESS[circulation:lint])
        self.assertIn('--worker-source-root "$radio_worker_root"',HARNESS[artifacts:circulation])
        self.assertNotIn('restore_released_native_storage_policies',HARNESS[foundation:lint])

    @unittest.skipUnless(os.environ.get("RADIO_RESTORE_PG17")=="1","isolated PG17 CI only")
    def test_base_permissive_policies_restore_from_exact_native_witness(self):
        # Execute the actual clone restoration function, not a policy substitute.
        helper = HARNESS.split("restore_radio_released_base_storage_policies() {\n",1)[1].split("\n}\n",1)[0]
        script = "restore_radio_released_base_storage_policies() {\n"+helper+"\n}\nrestore_radio_released_base_storage_policies"
        with tempfile.TemporaryDirectory() as tmp:
            env={**os.environ,"radio_worker_root":str(ROOT/"radio-worker-proof"),
                 "database_url":SQL,"local_database_port":"38417","artifacts_dir":tmp}
            for bad in ({"local_database_port":"38418"},{"DATABASE_URL":"forbidden"}):
                denied=subprocess.run(["bash","-euo","pipefail","-c",script],env={**env,**bad},capture_output=True,text=True)
                self.assertEqual(denied.returncode,2,denied.stderr)
            for _ in range(2):
                run=subprocess.run(["bash","-euo","pipefail","-c",script],env=env,capture_output=True,text=True)
                if run.returncode:
                    self.fail(run.stderr+"\n"+(Path(tmp)/"radio-base-storage-policy-parity.log").read_text())
            result=subprocess.check_output(["psql",SQL,"-XAt","-v","ON_ERROR_STOP=1","-c",
                "SELECT count(*)=2 FROM pg_policies WHERE schemaname='storage' AND tablename='objects' "
                "AND policyname IN ('transcript_core_source_insert','transcript_core_asset_read') "
                "AND permissive='PERMISSIVE' AND roles=ARRAY['authenticated'::name];"],text=True).strip()
            self.assertEqual(result,"t")
            # The witness must reject a differing policy instead of replacing it.
            subprocess.run(["psql",SQL,"-X","-v","ON_ERROR_STOP=1","-c",
                "ALTER POLICY transcript_core_source_insert ON storage.objects WITH CHECK (false);"],check=True)
            denied=subprocess.run(["bash","-euo","pipefail","-c",script],env=env,capture_output=True,text=True)
            self.assertNotEqual(denied.returncode,0)
            self.assertIn("Unexpected existing clone policy shape",(Path(tmp)/"radio-base-storage-policy-parity.log").read_text())
            subprocess.run(["psql",SQL,"-X","-v","ON_ERROR_STOP=1","-c",
                "DROP POLICY transcript_core_source_insert ON storage.objects; DROP POLICY transcript_core_asset_read ON storage.objects;"],check=True)

    def test_completed_intake_exact_owner_request_and_local_api_config(self):
        import sys
        workflow=(ROOT/".github/workflows/production-schema-clone-validation.yml").read_text()
        # Run the actual request parser, including negative envelopes.
        start=workflow.index("          import os\n")
        end=workflow.index("\n          PY",start)
        parser="\n".join(line[10:] for line in workflow[start:end].splitlines())
        fields={"diagnostic_scope":"shared_radio_completed_intake_clone_only_v1",
            "release_lane":"shared","production_target":"zirqkouammpwxlqfbsvf",
            "candidate_sha":"942f98523a25401b6471afba322f8ca9e22968a1",
            "candidate_blob":"dc4e30e80b3ff1868f3aa9d47a30cc4c39f8bb70",
            "postconditions_blob":"cc56dabcb26e3a1f577a303bb2a3f3e5c9f7bd85",
            "signed_witness_blob":"8b284d70777faa707f8d47f0932cf53bbc6b760e"}
        with tempfile.TemporaryDirectory() as tmp:
            output=Path(tmp)/"request"
            env={**os.environ,"ISSUE_TITLE":"Production schema validation request: Shared Radio completed intake signed clone",
                "ISSUE_BODY":"\n".join(k+": "+v for k,v in fields.items()),
                "REQUEST_ACTOR":"fictional-owner","REPO_OWNER":"fictional-owner","GITHUB_OUTPUT":str(output)}
            for bad in ({"REQUEST_ACTOR":"unrelated"},{"ISSUE_BODY":env["ISSUE_BODY"].replace(fields["candidate_blob"],"0"*40)},
                        {"ISSUE_BODY":env["ISSUE_BODY"]+"\nextra: invalid"}):
                result=subprocess.run([sys.executable,"-c",parser],env={**env,**bad},capture_output=True,text=True)
                self.assertNotEqual(result.returncode,0)
                self.assertFalse(output.exists())
            result=subprocess.run([sys.executable,"-c",parser],env=env,capture_output=True,text=True)
            self.assertEqual(result.returncode,0,result.stderr)
            self.assertEqual(output.read_text(),"migration_version=held-radio-completed-intake\nrelease_lane=shared\ncandidate_sha="+fields["candidate_sha"]+"\n")
            # The generated numbered identity must use the identical signed gate,
            # not generic clone-only validation. Exercise actual request parser.
            output.unlink()
            numbered={"migration_version":"20261214185219","release_lane":"shared",
                "production_target":"zirqkouammpwxlqfbsvf",
                "candidate_sha":"4c16004c3938810699711270144dab0cdea7989f"}
            nenv={**env,"ISSUE_TITLE":"Production schema validation request: Shared 20261214185219",
                "ISSUE_BODY":"\n".join(k+": "+v for k,v in numbered.items())}
            for bad in ({"REQUEST_ACTOR":"unrelated"},
                        {"ISSUE_BODY":nenv["ISSUE_BODY"].replace(numbered["candidate_sha"],"0"*40)},
                        {"ISSUE_BODY":nenv["ISSUE_BODY"]+"\nextra: invalid"}):
                result=subprocess.run([sys.executable,"-c",parser],env={**nenv,**bad},capture_output=True,text=True)
                self.assertNotEqual(result.returncode,0)
                self.assertFalse(output.exists())
            result=subprocess.run([sys.executable,"-c",parser],env=nenv,capture_output=True,text=True)
            self.assertEqual(result.returncode,0,result.stderr)
            self.assertEqual(output.read_text(),"migration_version=20261214185219\nrelease_lane=shared\ncandidate_sha="+numbered["candidate_sha"]+"\n")
            # Run the actual config transformation for old and new paths.
            marker='python3 - "$project_dir/supabase/config.toml" "$local_database_port" "$version" "$signed_radio_completed_intake_probe" <<\'PY\'\n'
            config_script=HARNESS.split(marker,1)[1].split("\nPY\n",1)[0]
            config=Path(tmp)/"config.toml"
            for enabled,expected in (("false","54321"),("true","55321")):
                config.write_text('project_id = "fixture"\n[api]\nport = 54321\n[db]\nport = 54322\n')
                result=subprocess.run([sys.executable,"-c",config_script,str(config),"38417","20261214000000",enabled],capture_output=True,text=True)
                self.assertEqual(result.returncode,0,result.stderr)
                self.assertIn("[api]\nport = "+expected,config.read_text())
                self.assertIn("[db]\nport = 38417",config.read_text())
        self.assertLess(workflow.index("Snapshot production user schemas read-only"),workflow.index("Checkout immutable candidate"))
        gate=HARNESS.index("REFUSE unpinned completed intake clone")
        startup=HARNESS.index('elif [ "$signed_radio_completed_intake_probe" = true ]; then')
        post=HARNESS.index('phase="candidate migration postconditions"')
        proof=HARNESS.index('phase="completed intake signed originals, private preview and media structure"')
        lint=HARNESS.index('phase="candidate domain schema lint"')
        self.assertEqual(sorted([gate,startup,post,proof,lint]),[gate,startup,post,proof,lint])
        self.assertIn("externalAdmission=False,browserAcceptance=False,livePublication=False",HARNESS[proof:lint])
        self.assertIn('if [ "$version" = 20261214185219 ] ||',HARNESS[:gate])
        self.assertIn('completed_expected_head=4c16004c3938810699711270144dab0cdea7989f',HARNESS[:gate])
        self.assertIn('cmp "$src" "$candidate_migration"',workflow)
        self.assertIn('cmp "$post" "$numbered_post"',workflow)

    def test_completed_publication_exact_owner_request_and_signed_gate(self):
        import sys
        workflow=(ROOT/".github/workflows/production-schema-clone-validation.yml").read_text()
        start=workflow.index("          import os\n")
        end=workflow.index("\n          PY",start)
        parser="\n".join(line[10:] for line in workflow[start:end].splitlines())
        fields={"diagnostic_scope":"shared_radio_completed_publication_clone_only_v1",
            "release_lane":"shared","production_target":"zirqkouammpwxlqfbsvf",
            "candidate_sha":"b685d78171196395258e905e464bd5af0d5390d2",
            "candidate_blob":"a45d80771e06f31152fc2f6f910c92442962bd14",
            "postconditions_blob":"0c51a762d0ddbe969368f19808d39b78b2ce5bd3",
            "signed_witness_blob":"cfa6c82b235a4b31118051a55382feec3b5cb04c"}
        with tempfile.TemporaryDirectory() as tmp:
            output=Path(tmp)/"request"
            env={**os.environ,"ISSUE_TITLE":"Production schema validation request: Shared Radio completed publication signed clone",
                "ISSUE_BODY":"\n".join(k+": "+v for k,v in fields.items()),
                "REQUEST_ACTOR":"fictional-owner","REPO_OWNER":"fictional-owner","GITHUB_OUTPUT":str(output)}
            negatives=[{"REQUEST_ACTOR":"unrelated"},{"ISSUE_BODY":env["ISSUE_BODY"]+"\nextra: invalid"}]
            negatives.extend({"ISSUE_BODY":env["ISSUE_BODY"].replace(fields[key],"0"*40)}
                for key in ("candidate_sha","candidate_blob","postconditions_blob","signed_witness_blob"))
            for bad in negatives:
                result=subprocess.run([sys.executable,"-c",parser],env={**env,**bad},capture_output=True,text=True)
                self.assertNotEqual(result.returncode,0)
                self.assertFalse(output.exists())
            result=subprocess.run([sys.executable,"-c",parser],env=env,capture_output=True,text=True)
            self.assertEqual(result.returncode,0,result.stderr)
            self.assertEqual(output.read_text(),"migration_version=held-radio-completed-publication\nrelease_lane=shared\ncandidate_sha="+fields["candidate_sha"]+"\n")
            output.unlink()
            numbered={"migration_version":"20261214210410","release_lane":"shared",
                "production_target":"zirqkouammpwxlqfbsvf",
                "candidate_sha":"ce0680c59b23047a79c2f4f9e4acf77fab8eb445"}
            nenv={**env,"ISSUE_TITLE":"Production schema validation request: Shared 20261214210410",
                "ISSUE_BODY":"\n".join(k+": "+v for k,v in numbered.items())}
            for bad in ({"REQUEST_ACTOR":"unrelated"},
                        {"ISSUE_BODY":nenv["ISSUE_BODY"].replace(numbered["candidate_sha"],"0"*40)},
                        {"ISSUE_BODY":nenv["ISSUE_BODY"]+"\nextra: invalid"}):
                result=subprocess.run([sys.executable,"-c",parser],env={**nenv,**bad},capture_output=True,text=True)
                self.assertNotEqual(result.returncode,0)
                self.assertFalse(output.exists())
            result=subprocess.run([sys.executable,"-c",parser],env=nenv,capture_output=True,text=True)
            self.assertEqual(result.returncode,0,result.stderr)
            self.assertEqual(output.read_text(),"migration_version=20261214210410\nrelease_lane=shared\ncandidate_sha="+numbered["candidate_sha"]+"\n")
        self.assertIn('if [ "$version" = 20261214210410 ] ||',HARNESS)
        self.assertIn('completed_expected_head=ce0680c59b23047a79c2f4f9e4acf77fab8eb445',HARNESS)
        self.assertIn('candidate_migration="candidate/supabase/migrations/${version}_shared_radio_completed_publication_v1.sql"',workflow)
        self.assertIn('numbered_post="candidate/validation/migrations/${version}_shared_radio_completed_publication_v1.sql"',workflow)
        gate=HARNESS.index("REFUSE unpinned completed publication clone")
        startup=HARNESS.index('elif [ "$signed_radio_completed_intake_probe" = true ]; then')
        post=HARNESS.index('phase="candidate migration postconditions"')
        proof=HARNESS.index('phase="completed publication signed original circulation and revocation"')
        lint=HARNESS.index('phase="candidate domain schema lint"')
        self.assertEqual(sorted([gate,startup,post,proof,lint]),[gate,startup,post,proof,lint])
        for value in (fields["candidate_sha"],fields["candidate_blob"],fields["postconditions_blob"],fields["signed_witness_blob"]):
            self.assertIn(value,workflow)
            self.assertIn(value,HARNESS[:gate])
        self.assertIn("subscriptionEnding=True,rightRevocation=True",HARNESS[proof:lint])
        self.assertIn("offlineAuthorization=False,playbackEvidence=False",HARNESS[proof:lint])
        self.assertIn("signed_radio_completed_intake_probe=true\n  signed_radio_completed_publication_probe=true",HARNESS)

    @unittest.skipUnless(os.environ.get("RADIO_RESTORE_PG17")=="1","isolated PG17 CI only")
    def test_completed_intake_restore_and_exact_publication_alter(self):
        helper=HARNESS.split("restore_radio_completed_intake_storage_parity() {\n",1)[1].split("\n}\n",1)[0]
        script="restore_radio_completed_intake_storage_parity() {\n"+helper+"\n}\nrestore_radio_completed_intake_storage_parity"
        def psql(q):
            return subprocess.check_output(["psql",SQL,"-XAt","-v","ON_ERROR_STOP=1","-c",q],text=True).strip()
        psql("""CREATE ROLE anon NOLOGIN;
          CREATE TABLE storage.buckets(id text PRIMARY KEY,name text,public boolean,file_size_limit bigint,allowed_mime_types text[]);
          CREATE FUNCTION public.titus_radio_completed_intake_storage_allowed_self_v1(text,text) RETURNS boolean LANGUAGE sql AS 'SELECT false';
          CREATE FUNCTION public.titus_radio_completed_publication_storage_read_self_v1(text,text) RETURNS boolean LANGUAGE sql AS 'SELECT false';""")
        with tempfile.TemporaryDirectory() as tmp:
            env={**os.environ,"repo_root":str(ROOT),"database_url":SQL,"local_database_port":"38417","artifacts_dir":tmp}
            for bad in ({"local_database_port":"38418"},{"DATABASE_URL":"forbidden"}):
                denied=subprocess.run(["bash","-euo","pipefail","-c",script],cwd=tmp,env={**env,**bad},capture_output=True,text=True)
                self.assertEqual(denied.returncode,2,denied.stderr)
            result=subprocess.run(["bash","-euo","pipefail","-c",script],cwd=tmp,env=env,capture_output=True,text=True)
            if result.returncode:
                self.fail(result.stderr+"\n"+(Path(tmp)/"radio-completed-storage-parity.log").read_text())
        self.assertEqual(psql("SELECT count(*)=7 FROM pg_policies WHERE schemaname='storage' AND tablename='objects' AND policyname LIKE 'radio_completed_intake_%'"),"t")
        self.assertEqual(psql("SELECT count(*)=1 FROM storage.buckets WHERE id='transcript-core-completed-productions' AND public=false AND file_size_limit=536870912"),"t")
        publication=ROOT/"radio-completed-publication-proof/candidates/radio_completed_publication_v1/candidate.sql"
        self.assertEqual(subprocess.check_output(["git","hash-object",str(publication)],text=True).strip(),"a45d80771e06f31152fc2f6f910c92442962bd14")
        source=publication.read_text()
        for name in ("radio_completed_intake_read_v1","radio_completed_intake_read_guard_v1"):
            begin=source.index("ALTER POLICY "+name+" ON storage.objects")
            psql(source[begin:source.index(";",begin)+1])
        self.assertEqual(psql("SELECT count(*)=2 FROM pg_policies WHERE schemaname='storage' AND tablename='objects' AND policyname IN ('radio_completed_intake_read_v1','radio_completed_intake_read_guard_v1') AND qual LIKE '%titus_radio_completed_publication_storage_read_self_v1%'"),"t")
        self.assertEqual(psql("SELECT count(*)=1 FROM pg_policies WHERE schemaname='storage' AND policyname='radio_completed_intake_read_guard_v1' AND permissive='RESTRICTIVE'"),"t")
        self.assertEqual(psql("SELECT count(*)=4 FROM pg_policies WHERE schemaname='storage' AND policyname IN ('radio_completed_intake_insert_guard_v1','radio_completed_intake_update_guard_v1','radio_completed_intake_delete_guard_v1','radio_completed_intake_anon_guard_v1') AND permissive='RESTRICTIVE'"),"t")
        self.assertLess(HARNESS.index("  restore_radio_completed_intake_storage_parity\nfi"),HARNESS.index('phase="candidate migration application"'))

    def test_early_preflight_failure_retains_summary_and_cleans_runtime(self):
        finish=HARNESS.split("finish() {\n",1)[1].split("trap finish EXIT",1)[0]
        self.assertLess(HARNESS.index("trap finish EXIT"),HARNESS.index("REFUSE unpinned corrected Radio signed carrier"))
        with tempfile.TemporaryDirectory() as tmp:
            runtime=Path(tmp)/"runtime"
            artifacts=Path(tmp)/"artifacts"
            runtime.mkdir()
            artifacts.mkdir()
            env={**os.environ,"runtime_dir":str(runtime),"artifacts_dir":str(artifacts),
                 "local_started":"false","phase":"corrected Radio local fictional media prerequisite"}
            result=subprocess.run(["bash","-euo","pipefail","-c","finish() {\n"+finish+"trap finish EXIT\nexit 2"],env=env,capture_output=True,text=True)
            self.assertEqual(result.returncode,2,result.stderr)
            self.assertFalse(runtime.exists())
            self.assertIn("FAILED during corrected Radio local fictional media prerequisite",(artifacts/"summary.md").read_text())

    @unittest.skipUnless(os.environ.get("RADIO_RESTORE_PG17")=="1","isolated media CI only")
    def test_real_fixture_codec_roundtrip(self):
        import importlib.util
        spec=importlib.util.spec_from_file_location("radio_media",ROOT/"scripts/prepare-radio-native-artifact-fixture.py")
        module=importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        wav,mp3=module.make_audio(1)
        self.assertTrue(wav.startswith(b"RIFF"))
        self.assertGreater(len(mp3),1000)
        self.assertNotEqual(module.sha(mp3),module.sha(module.make_audio(2)[1]))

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
