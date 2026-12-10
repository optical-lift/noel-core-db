#!/usr/bin/env python3
"""Prepare the pinned institutional matrix runner overlay in a disposable directory."""
from __future__ import annotations
import argparse, shutil, subprocess
from pathlib import Path
from titus_signed_runner_overlay import git_blob_sha,patch_matrix_runner,patch_participation_probe

PINS = {
 "run_institution_scenario.mjs":"262b0cf721c7a8ef4f4fac36d9f0e4392c200ad5",
 "signed_participation_probe.mjs":"4eba52e0ce7ac4f6396247d60992013331bad9a7",
 "validate-titus-institution-signed-local.py":"fb101b49d921251a875661de8c585ad8adf47a0b",
 "signed_institution_setup.mjs":"3c9d2af1aee30a0d428cae5eeb78bc6d389c14ed",
 "signed_rights_probe.mjs":"8aa046c83718bb9aea6d1bfadb9d27a5c8b4cc38",
}
FIXTURE_PROVENANCE="ab14549bd82b87e909357095ca79010194cea3d2"
DERIVED_RUNNER="db8368b29966cc6d8251925b2522e8daa52de4a6"
DERIVED_PARTICIPATION="91809706fbe68d9b3c2ab2ac1de56077488a0ee8"

def main():
 p=argparse.ArgumentParser()
 p.add_argument("--candidate-dir",required=True,type=Path)
 p.add_argument("--candidate-root",required=True,type=Path)
 p.add_argument("--output-root",required=True,type=Path)
 a=p.parse_args(); source=a.candidate_dir.resolve();root=a.candidate_root.resolve();out=a.output_root.resolve()
 if not source.is_dir() or out.exists(): raise SystemExit("REFUSE missing source or pre-existing overlay output")
 for name,expected in PINS.items():
  if git_blob_sha(source/name)!=expected: raise SystemExit("REFUSE source pin mismatch: "+name)
 validator=(source/"validate-titus-institution-signed-local.py").read_text()
 required=("def assert_person_correspondence(sql):","signed canonical Principal Person correspondence required",
  "distinct mapped historical Person IDs required","conflicting mapping must deny")
 if any(x not in validator for x in required): raise SystemExit("REFUSE fixture provenance assertions missing")
 prior=subprocess.run(["git","-C",str(root),"cat-file","blob",FIXTURE_PROVENANCE],check=True,capture_output=True).stdout
 import hashlib
 if hashlib.sha1(b"blob "+str(len(prior)).encode()+b"\0"+prior).hexdigest()!=FIXTURE_PROVENANCE:
  raise SystemExit("REFUSE fixture-correction blob provenance mismatch")
 previous=prior.decode()
 prior_stage='pattern=r"TITUS_DIAGNOSTIC stage=(startup|setup|rights|offering|participation) operation='
 current_stage='pattern=r"TITUS_DIAGNOSTIC stage=(startup|setup|rights|offering|participation|offering2|participation2|isolation|personal|ending|offering3|race) operation='
 prior_receipt='expected="PASS signed institutional edition rights, Offering and classroom scenario"'
 current_receipt='expected="PASS signed institutional rights, personal compatibility, two-Offering isolation, issuance, private writing, submission discovery, feedback, withdrawal and competing issue/withdrawal"'
 if previous.count(prior_stage)!=1 or previous.count(prior_receipt)!=1 or previous.replace(prior_stage,current_stage,1).replace(prior_receipt,current_receipt,1)!=validator:
  raise SystemExit("REFUSE validator differs beyond the approved diagnostic/receipt expansion")
 for x in ("input=json.dumps(payload)","capture_output=True",'pattern=r"TITUS_DIAGNOSTIC stage=',
  'diagnostic=next((line for line in reversed(run.stderr.splitlines()) if re.fullmatch(pattern,line)),None)',
  'raise RuntimeError(diagnostic or "signed child failed without a sanitized diagnostic")',
  'check(run.stdout.strip()==expected,"missing signed institutional acceptance receipt")'):
  if x not in validator: raise SystemExit("REFUSE validator output-sanitization contract missing")
 for x in ("print(payload)","print(run.stdout)","print(run.stderr)","write_text(json.dumps(payload)","write_text(run.stderr"):
  if x in validator: raise SystemExit("REFUSE validator contains an unsanitized payload output path")
 shutil.copytree(source,out/"candidates/shared-titus-institution-delivery-rights-v1")
 probe=out/"candidates/shared-titus-institution-delivery-rights-v1/signed_participation_probe.mjs"
 probe.write_text(patch_participation_probe(probe.read_text()))
 if git_blob_sha(probe)!=DERIVED_PARTICIPATION: raise SystemExit("REFUSE derived institutional participation probe hash mismatch")
 scripts=Path(__file__).parent
 helper=scripts/"validate-atlas-c1-signed-http.py"
 if not helper.is_file() or git_blob_sha(helper)!="1b82e698705e473280f1fc55b0e762bce243effb":
  raise SystemExit("REFUSE missing or unpinned local signed-auth helper")
 (out/"scripts").mkdir(parents=True)
 shutil.copy2(helper,out/"scripts/validate-atlas-c1-signed-http.py")
 runner=out/"candidates/shared-titus-institution-delivery-rights-v1/run_institution_scenario.mjs"
 runner.write_text(patch_matrix_runner(runner.read_text()))
 if git_blob_sha(runner)!=DERIVED_RUNNER: raise SystemExit("REFUSE derived matrix runner hash mismatch")
 if git_blob_sha(source/"run_institution_scenario.mjs")!=PINS["run_institution_scenario.mjs"]:
  raise SystemExit("REFUSE immutable institutional runner changed")
 print("PASS pinned institutional witness and participation overlays, cursor isolation assertions, fixture provenance, and derived hashes")
if __name__=="__main__": main()
