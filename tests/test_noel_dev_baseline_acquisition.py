"""Exercise the exact embedded acquisition controller without production access."""
import hashlib
import os
from pathlib import Path
import re
import shutil
import subprocess
import tarfile
import tempfile
import textwrap
import unittest
import io

WORKFLOW=(Path(__file__).resolve().parents[1]/".github/workflows/noel-development-baseline-acquisition.yml").read_text()
PARSER=textwrap.dedent(WORKFLOW.split("          python3 - <<'PY'\n",1)[1].split("          PY\n",1)[0])
ACQUIRE=textwrap.dedent(WORKFLOW.split("      - name: Read schema and password-free role snapshot; encrypt quarantine\n",1)[1].split("        run: |\n",1)[1].split("      - name: Publish encrypted transfer only\n",1)[0])
PIN="a"*40
TARGET="zirqkouammpwxlqfbsvf"

class AcquisitionTests(unittest.TestCase):
    def setUp(self):
        t=tempfile.TemporaryDirectory()
        self.addCleanup(t.cleanup)
        self.root=Path(t.name)
        self.env={k:v for k,v in os.environ.items() if k in ("PATH","HOME","LANG","LC_ALL")}
        self.env.update(CONTROLLER=PIN,GITHUB_OUTPUT=str(self.root/"out"),RUNNER_TEMP=str(self.root))

    def body(self,recipient="age1"+"a"*58):
        return "\n".join(("contract: noel_development_baseline_quarantine_v1","controller_sha: "+PIN,"production_target: "+TARGET,"age_recipient: "+recipient))

    def parser(self,body):
        return subprocess.run(["python3","-c",PARSER],env={**self.env,"BODY":body},capture_output=True)

    def test_parser_exact_fields_and_refusals(self):
        self.assertEqual(self.parser(self.body()).returncode,0)
        self.assertEqual((self.root/"out").read_text(),"recipient=age1"+"a"*58+"\n")
        for body in (self.body()+"\ncontroller_sha: "+PIN,self.body().replace(PIN,"b"*40),
                     self.body().replace(TARGET,"wrong"),self.body()+"\nextra: value",
                     self.body().replace("age1","wrong"),self.body()+"\nnot a field"):
            with self.subTest(body=body):
                self.assertNotEqual(self.parser(body).returncode,0)

    @unittest.skipUnless(shutil.which("age") and shutil.which("age-keygen"),"age required")
    def test_actual_encrypted_transfer_and_no_plaintext(self):
        key=self.root/"test-key"
        subprocess.run(["age-keygen","-o",str(key)],check=True,capture_output=True)
        recipient=subprocess.check_output(["age-keygen","-y",str(key)],text=True).strip()
        self.assertEqual(self.parser(self.body(recipient)).returncode,0)
        binpath=self.root/"bin"
        binpath.mkdir()
        fake=binpath/"supabase"
        fake.write_text("""#!/usr/bin/env python3
import os, pathlib, sys
args=sys.argv[1:]
assert args[:3]==['db','dump','--db-url']
assert args[3]=='fictional-not-a-connection'
assert args[4] in ('--role-only','--file')
assert '--data-only' not in args
if '--role-only' in args:
    assert args[4:-1]==['--role-only','--file']
    data='CREATE ROLE fictional_reader NOLOGIN;\\n' if os.getenv('MOCK_ROLE_PASSWORD')!='1' else "CREATE ROLE fictional_reader PASSWORD 'fictional-password';\\n"
else:
    assert args[4:-1]==['--file']
    data='CREATE SCHEMA fictional;\\n'
pathlib.Path(args[-1]).write_text(data)
""")
        fake.chmod(0o700)
        env={**self.env,"PATH":str(binpath)+os.pathsep+self.env["PATH"],
             "NOEL_CORE_DATABASE_URL":"fictional-not-a-connection","RECIPIENT":recipient}
        result=subprocess.run(["bash","-c",ACQUIRE],env=env,capture_output=True)
        self.assertEqual(result.returncode,0,result.stderr.decode())
        out=self.root/"noel-baseline-encrypted"
        self.assertEqual([p.name for p in out.iterdir()],["quarantine.tar.age"])
        encrypted=out/"quarantine.tar.age"
        self.assertFalse(list(self.root.glob("noel-baseline-raw.*")))
        self.assertNotIn(b"CREATE SCHEMA",encrypted.read_bytes())
        raw=subprocess.check_output(["age","-d","-i",str(key),str(encrypted)])
        with tarfile.open(fileobj=io.BytesIO(raw),mode="r:") as archive:
            self.assertEqual(set(archive.getnames()),{"roles.sql","schema.sql","controller.sha","SHA256SUMS"})
            sums=archive.extractfile("SHA256SUMS").read().decode().splitlines()
            for line in sums:
                sha,name=line.split()
                self.assertEqual(hashlib.sha256(archive.extractfile(name).read()).hexdigest(),sha)
            self.assertEqual(archive.extractfile("controller.sha").read(),(PIN+"\n").encode())
        shutil.rmtree(out)
        denied=subprocess.run(["bash","-c",ACQUIRE],env={**env,"MOCK_ROLE_PASSWORD":"1"},capture_output=True)
        self.assertNotEqual(denied.returncode,0)
        self.assertFalse((out/"quarantine.tar.age").exists())
        self.assertFalse(list(self.root.glob("noel-baseline-raw.*")))
        self.assertNotIn(b"fictional-password",denied.stdout+denied.stderr)

if __name__=="__main__":
    unittest.main()
