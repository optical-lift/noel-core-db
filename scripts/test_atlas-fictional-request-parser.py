#!/usr/bin/env python3
import subprocess,sys,tempfile,unittest
from pathlib import Path
from importlib.machinery import SourceFileLoader
parser=SourceFileLoader("runtime_request_parser",str(Path(__file__).with_name("atlas-fictional-request-parser.py"))).load_module()
GOOD="""contract: atlas_fictional_runtime_v1
atlas_sha: 487ad627e240b372b44962a9f3b411ca25eb446a
diagnostic_scope: atlas_fictional_home_runtime_clone_only_v1
release_lane: atlas
production_target: zirqkouammpwxlqfbsvf
"""
class RequestParserTests(unittest.TestCase):
    def test_exact_body(self):
        self.assertEqual(parser.parse(GOOD)["atlas_sha"],"487ad627e240b372b44962a9f3b411ca25eb446a")
    def test_incorrect_field_rejected(self):
        with self.assertRaises(ValueError): parser.parse(GOOD.replace("release_lane: atlas","release_lane: wnph"))
    def test_conflicting_duplicate_rejected(self):
        with self.assertRaises(ValueError): parser.parse(GOOD+"atlas_sha: "+"0"*40+"\n")
    def test_altered_pin_rejected(self):
        with self.assertRaises(ValueError): parser.parse(GOOD.replace("487ad627e240b372b44962a9f3b411ca25eb446a","0"*40))
    def test_cli_writes_github_output(self):
        with tempfile.TemporaryDirectory() as d:
            p=Path(d); body=p/"body"; out=p/"github-output"; body.write_text(GOOD)
            result=subprocess.run([sys.executable,str(Path(__file__).with_name("atlas-fictional-request-parser.py")),
                "--title","Atlas fictional runtime: signed Home journey","--title","Atlas fictional runtime: signed Home journey","--body",str(body),"--output",str(out)],capture_output=True,text=True)
            self.assertEqual(result.returncode,0,result.stderr)
            self.assertEqual(out.read_text(),"atlas_sha=487ad627e240b372b44962a9f3b411ca25eb446a\n")
    def test_cli_rejects_conflicting_duplicate(self):
        with tempfile.TemporaryDirectory() as d:
            p=Path(d); body=p/"body"; out=p/"github-output"; body.write_text(GOOD+"atlas_sha: "+"0"*40+"\n")
            result=subprocess.run([sys.executable,str(Path(__file__).with_name("atlas-fictional-request-parser.py")),
                "--body",str(body),"--output",str(out)],capture_output=True,text=True)
            self.assertNotEqual(result.returncode,0)
            self.assertFalse(out.exists())
if __name__=="__main__": unittest.main()
