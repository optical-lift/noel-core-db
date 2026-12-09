#!/usr/bin/env python3
"""Prepare a verified temp-only overlay for the signed Titus classroom matrix.

The candidate checkout is never edited. The sole patch adds a cross-Offering
valid-cursor denial assertion to a disposable runner copy; all supplied source
pins are checked before the copy is made.
"""
from __future__ import annotations

import argparse
import hashlib
import shutil
import subprocess
from pathlib import Path

PINS = {
    "run_institution_scenario.mjs": "262b0cf721c7a8ef4f4fac36d9f0e4392c200ad5",
    "signed_participation_probe.mjs": "4eba52e0ce7ac4f6396247d60992013331bad9a7",
    "validate-titus-institution-signed-local.py": "fb101b49d921251a875661de8c585ad8adf47a0b",
    "signed_institution_setup.mjs": "3c9d2af1aee30a0d428cae5eeb78bc6d389c14ed",
    "signed_rights_probe.mjs": "8aa046c83718bb9aea6d1bfadb9d27a5c8b4cc38",
}
FIXTURE_PROVENANCE = "ab14549bd82b87e909357095ca79010194cea3d2"
DERIVED_RUNNER = "df46c72817f5e741efd5b724c044049a83f51d72"
ANCHOR = 'stage="isolation";\nconst denyCross=async(actor,name,params)=>{'
PATCH = '''stage="isolation";
assert.notEqual(first.submissionId,second.submissionId,"each live Offering must have a distinct valid submission cursor");
for (const [target, teacherOffer, foreignCursor] of [
 [offering,first.teacherOffer,second.submissionId],
 [secondOffering.offering,second.teacherOffer,first.submissionId],
]) {
 const crossCursor=await rpc(actors.teacher,"shared_teaching_institution_review_inbox_self_api_v1",
  {p_offering:target,p_teacher_offer:teacherOffer.p_request,p_before:foreignCursor});
 assert.equal(crossCursor.status,403,"foreign Offering submission cursor must be denied");
 assert.equal(crossCursor.data?.code,"42501","foreign Offering cursor must fail closed");
}
const denyCross=async(actor,name,params)=>{'''

def git_blob_sha(path: Path) -> str:
    data = path.read_bytes()
    return hashlib.sha1(b"blob " + str(len(data)).encode() + b"\0" + data).hexdigest()

def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--candidate-dir", required=True, type=Path)
    parser.add_argument("--candidate-root", required=True, type=Path)
    parser.add_argument("--output-root", required=True, type=Path)
    args = parser.parse_args()
    source = args.candidate_dir.resolve()
    root = args.candidate_root.resolve()
    output = args.output_root.resolve()
    if not source.is_dir() or output.exists():
        raise SystemExit("REFUSE missing source or pre-existing overlay output")
    # Verify every supplied executable source pin before copying or patching.
    for name, expected in PINS.items():
        path = source / name
        if git_blob_sha(path) != expected:
            raise SystemExit(f"REFUSE source pin mismatch: {name}")
    validator = (source / "validate-titus-institution-signed-local.py").read_text()
    # ab145 is fixture-correction provenance; fb101 is the expanded receipt
    # validator. These canonical Person correspondence assertions are retained.
    for required in (
        "def assert_person_correspondence(sql):",
        "signed canonical Principal Person correspondence required",
        "distinct mapped historical Person IDs required",
        "conflicting mapping must deny",
    ):
        if required not in validator:
            raise SystemExit("REFUSE fixture provenance assertions missing")
    prior = subprocess.run(
        ["git", "-C", str(root), "cat-file", "blob", FIXTURE_PROVENANCE],
        check=True, capture_output=True,
    ).stdout
    if hashlib.sha1(b"blob " + str(len(prior)).encode() + b"\0" + prior).hexdigest() != FIXTURE_PROVENANCE:
        raise SystemExit("REFUSE fixture-correction blob provenance mismatch")
    previous = prior.decode("utf-8")
    prior_stage = 'pattern=r"TITUS_DIAGNOSTIC stage=(startup|setup|rights|offering|participation) operation='
    current_stage = 'pattern=r"TITUS_DIAGNOSTIC stage=(startup|setup|rights|offering|participation|offering2|participation2|isolation|personal|ending|offering3|race) operation='
    prior_receipt = 'expected="PASS signed institutional edition rights, Offering and classroom scenario"'
    current_receipt = 'expected="PASS signed institutional rights, personal compatibility, two-Offering isolation, issuance, private writing, submission discovery, feedback, withdrawal and competing issue/withdrawal"'
    if previous.count(prior_stage) != 1 or previous.count(prior_receipt) != 1:
        raise SystemExit("REFUSE unexpected fixture-correction validator provenance")
    if previous.replace(prior_stage, current_stage, 1).replace(prior_receipt, current_receipt, 1) != validator:
        raise SystemExit("REFUSE validator differs beyond the approved diagnostic/receipt expansion")
    # Pin the validator's output boundary: synthetic tokens travel only on
    # private stdin; child output is captured and reduced to the sanitized
    # diagnostic contract or a static success receipt before artifacts exist.
    for required in (
        "input=json.dumps(payload)",
        "capture_output=True",
        'pattern=r"TITUS_DIAGNOSTIC stage=',
        "diagnostic=next((line for line in reversed(run.stderr.splitlines()) if re.fullmatch(pattern,line)),None)",
        'raise RuntimeError(diagnostic or "signed child failed without a sanitized diagnostic")',
        'check(run.stdout.strip()==expected,"missing signed institutional acceptance receipt")',
    ):
        if required not in validator:
            raise SystemExit("REFUSE validator output-sanitization contract missing")
    for forbidden in ("print(payload)", "print(run.stdout)", "print(run.stderr)",
                      "write_text(json.dumps(payload)", "write_text(run.stderr"):
        if forbidden in validator:
            raise SystemExit("REFUSE validator contains an unsanitized payload output path")
    shutil.copytree(source, output / "candidates/shared-titus-institution-delivery-rights-v1")
    scripts = root / "scripts"
    c1 = scripts / "validate-atlas-c1-signed-http.py"
    if not c1.is_file() or git_blob_sha(c1) != "1b82e698705e473280f1fc55b0e762bce243effb":
        raise SystemExit("REFUSE missing or unpinned local signed-auth helper")
    (output / "scripts").mkdir(parents=True)
    shutil.copy2(scripts / "validate-atlas-c1-signed-http.py",
                 output / "scripts/validate-atlas-c1-signed-http.py")
    temp_runner = output / "candidates/shared-titus-institution-delivery-rights-v1/run_institution_scenario.mjs"
    runner = temp_runner.read_text()
    if runner.count(ANCHOR) != 1:
        raise SystemExit("REFUSE exact runner patch anchor mismatch")
    temp_runner.write_text(runner.replace(ANCHOR, PATCH, 1))
    if git_blob_sha(temp_runner) != DERIVED_RUNNER:
        raise SystemExit("REFUSE derived runner hash mismatch")
    # The canonical checkout remains byte-exact.
    if git_blob_sha(source / "run_institution_scenario.mjs") != PINS["run_institution_scenario.mjs"]:
        raise SystemExit("REFUSE candidate runner was modified")
    print("PASS exact Titus matrix source pins, provenance assertions, temp-only cursor overlay, and derived runner hash")

if __name__ == "__main__":
    main()
