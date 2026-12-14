"""Exercise the actual protected request parser, not a duplicated parser."""
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import textwrap
import unittest

VERSION = "20261214012642"
RETIRED = "20261210221106"
HEAD = "bea51069fe11a4442499016640c5a37d0f3cb252"
OWNER = "optical-lift"
TARGET = "zirqkouammpwxlqfbsvf"

class NumberedOutboundWorkerRequest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        root = Path(__file__).resolve().parents[1]
        workflow = (root / ".github/workflows/production-schema-clone-validation.yml").read_text()
        cls.parser = textwrap.dedent(workflow.split("          python3 - <<'PY'\n", 1)[1].split("\n          PY\n", 1)[0])
        cls.workflow = workflow
        cls.harness = (root / "scripts/validate-production-schema-clone.sh").read_text()
    def run_request(self, version=VERSION, head=HEAD, actor=OWNER, lane="shared", target=TARGET, extra="", title=None):
        with tempfile.TemporaryDirectory() as directory:
            output = Path(directory) / "output"
            body = f"migration_version:{version}\nrelease_lane: {lane}\nproduction_target: {target}\ncandidate_sha: {head}\n{extra}"
            env = {**os.environ, "ISSUE_TITLE": title or f"Production schema validation request: {lane.title()} {version}", "ISSUE_BODY": body, "REQUEST_ACTOR": actor, "REPO_OWNER": OWNER, "GITHUB_OUTPUT": str(output)}
            result = subprocess.run([sys.executable, "-c", self.parser], env=env, capture_output=True, text=True)
            return result.returncode, output.read_text() if output.exists() else "", result.stderr
    def test_exact_request_executes_and_writes_real_output(self):
        rc, out, err = self.run_request()
        self.assertEqual(rc, 0, err)
        self.assertEqual(out, f"migration_version={VERSION}\nrelease_lane=shared\ncandidate_sha={HEAD}\n")
    def test_denials(self):
        for kwargs in ({"head":"a"*40},{"actor":"other"},{"lane":"titus"},{"target":"other"},{"extra":"candidate_sha: "+"b"*40},{"extra":"unexpected: value"},{"version":RETIRED,"head":"aee4ade1025b1528cbd6a1141b5bbf7754199614"},{"title":"Production schema validation request: Shared incorrect"}):
            with self.subTest(kwargs=kwargs):
                rc, out, err = self.run_request(**kwargs)
                self.assertNotEqual(rc,0,err)
                self.assertEqual(out,"")
    def test_same_pinned_signed_proof(self):
        for source in (self.workflow,self.harness):
            for pin in (HEAD, VERSION, "299de22df6ae4a713c5f89d9cc93f865d83c583c", "3d80118077933fcd5d4e3a34a13c61dcaaa3c732", "8042a323cc17588e1837f2f65eb7bd1ece0aace5", "4e9c183c58c070d786c9666bcc82197af673dbe3"):
                self.assertIn(pin,source)
        self.assertIn("verify_selected_application.py",self.harness)

if __name__ == "__main__":
    unittest.main()
