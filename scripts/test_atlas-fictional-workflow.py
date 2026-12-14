#!/usr/bin/env python3
import os
import subprocess
import tempfile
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


    def test_local_service_readiness_retries_transient_http_failures(self):
        runtime_steps=self.workflow["jobs"]["runtime"]["steps"]
        export=next(step for step in runtime_steps
                    if step.get("name")=="Export verified local public configuration")
        run=export["run"]
        start=run.index("wait_http_200() {")
        end=run.index('wait_http_200 "Supabase Auth"',start)
        fragment=run[start:end] + '\nwait_http_200 "Mailpit" "http://127.0.0.1:54324/api/v1/messages?limit=1"\n'
        with tempfile.TemporaryDirectory() as temporary:
            root=Path(temporary)
            bin_dir=root/"bin";bin_dir.mkdir()
            state=root/"curl-count"
            curl=bin_dir/"curl"
            curl.write_text(chr(10).join([
                "#!/usr/bin/env bash",
                'count=0; [[ -f "$READINESS_TEST_COUNTER" ]] && count=$(cat "$READINESS_TEST_COUNTER")',
                'count=$((count+1)); echo "$count" > "$READINESS_TEST_COUNTER"',
                'if [ "$count" -ge 3 ]; then printf 200; exit 0; fi',
                'exit 22',
            ])+chr(10))
            curl.chmod(0o755)
            sleep=bin_dir/"sleep"
            sleep.write_text(chr(10).join(["#!/usr/bin/env bash","exit 0"])+chr(10))
            sleep.chmod(0o755)
            env=os.environ.copy()
            env.update({"PATH":f"{bin_dir}:{env['PATH']}","READINESS_TEST_COUNTER":str(state)})
            result=subprocess.run(["bash","-e","-c",fragment],env=env,capture_output=True,text=True)
            self.assertEqual(result.returncode,0,result.stderr)
            self.assertEqual(state.read_text().strip(),"3")

    def test_local_service_readiness_names_each_endpoint_and_suppresses_body(self):
        export=next(step for step in self.workflow["jobs"]["runtime"]["steps"]
                    if step.get("name")=="Export verified local public configuration")
        run=export["run"]
        for name,url in (
            ('"Supabase Auth"','$api_url/auth/v1/health'),
            ('"Supabase REST"','$api_url/rest/v1/'),
            ('"Mailpit"','http://127.0.0.1:54324/api/v1/messages?limit=1'),
        ):
            self.assertIn(f'wait_http_200 {name} "{url}"',run)
        self.assertIn("--output /dev/null --write-out '%{http_code}'",run)
        self.assertNotIn("--show-error",run)

    def test_local_config_export_uses_shell_aware_parser(self):
        step=next(step for step in self.workflow["jobs"]["runtime"]["steps"]
                  if step.get("name")=="Export verified local public configuration")
        self.assertIn("atlas-fictional-runtime-config.py",step["run"])
        self.assertNotIn("sed -n 's/^API_URL=//p'",step["run"])

    def test_config_parser_handles_cli_quoted_and_plain_values_and_rejects_invalid_input(self):
        helper=ROOT/"scripts/atlas-fictional-runtime-config.py"
        with tempfile.TemporaryDirectory() as temp:
            path=Path(temp)/"local.env"
            for content in (
                'API_URL="http://127.0.0.1:54321"\nANON_KEY="fictional-anon-key"\n',
                'API_URL=http://127.0.0.1:54321\nANON_KEY=fictional-anon-key\n',
            ):
                path.write_text(content)
                parsed=subprocess.run(["python3",str(helper),str(path)],capture_output=True,text=True)
                self.assertEqual(parsed.returncode,0,parsed.stderr)
                self.assertEqual(parsed.stdout.splitlines(),
                                 ["http://127.0.0.1:54321","fictional-anon-key"])
            path.write_text('API_URL="http://127.0.0.1:54321"\n')
            missing=subprocess.run(["python3",str(helper),str(path)],capture_output=True,text=True)
            self.assertNotEqual(missing.returncode,0)
            path.write_text('API_URL="http://127.0.0.1:54322"\nANON_KEY="fictional-anon-key"\n')
            wrong_url=subprocess.run(["python3",str(helper),str(path)],capture_output=True,text=True)
            self.assertNotEqual(wrong_url.returncode,0)


    def test_disposable_auth_templates_use_the_atlas_email_code_contract(self):
        runtime=next(step for step in self.workflow["jobs"]["runtime"]["steps"]
                     if step.get("name")=="Start disposable Supabase")["run"]
        self.assertIn("{{ .Token }}",runtime)
        self.assertIn("Your verification code:",runtime)
        self.assertIn("[auth.email.template.confirmation]",runtime)
        self.assertIn("[auth.email.template.magic_link]",runtime)
        self.assertEqual(runtime.count('content_path = "./supabase/templates/otp.html"'),2)
        self.assertLess(runtime.index("cat >>"),runtime.index("supabase start"))

if __name__=="__main__":
    unittest.main()
