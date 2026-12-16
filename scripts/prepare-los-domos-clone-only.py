#!/usr/bin/env python3
"""Exact Los Domos disposable composition; never a numbered release artifact.
No database connections, no environment secrets and no executable user input.
Both source checkouts and every used source blob are fixed.
"""
import argparse,hashlib,re,subprocess
from pathlib import Path
HEADS={"pilot":"1a3f3b0afed7587d7fa3bd5d7d7caf00fb3f138b","identity":"ea3a1f0bb8ed5df78c2705fd0bdce349bd80d634"}
PACKAGES=[
 [
  "identity",
  "candidates/shared_first_time_person_pilot_admission_v1",
  "664fc59033860ee47f8d0f4592f4bcbc793ebb08",
  "14cc8d18feee6e042bcd0dbbfc6eadbaf3a2ef2d"
 ],
 [
  "pilot",
  "candidates/atlas_los_domos_operational_pilot_v1",
  "0ff3cefeebab99e405ff9d86511e96f2abea1d80",
  "1f36bd61c35a9c88917f5241461be047dad29894"
 ],
 [
  "pilot",
  "candidates/shared_atlas_pilot_reviewed_authority_admission_v1",
  "1fd01ce8c3dffe949771754b5dc7f2605018f656",
  "bb2c692b5709eae99b5aba47c7d2357c65ed7ba8"
 ],
 [
  "pilot",
  "candidates/atlas_pilot_signed_evidence_review_v1",
  "ba8275f62d9c5b28da918f985fbc518bcb795045",
  "11bbc73c2113493407d0173109f28080eadefdd6"
 ],
 [
  "pilot",
  "candidates/atlas_pilot_delegated_evidence_preparation_v1",
  "d6bf445cf0038e290abe0bf5c56244f571385efe",
  "7c8ea21eef4b3a44f3c236ef7fafd1cd7a1bbfb4"
 ]
]
SUPPORT=[
 [
  "validation/fixtures/20261023142430_shared_existing_person_new_auth_claim_v1.sql",
  "c5d55518e647ca6971680e5487ad0e0e19fb92ab"
 ],
 [
  "candidates/shared_atlas_pilot_integrated_acceptance_v1/signed_probe.py",
  "a1287c0e9f1004b46a442e52149e25847dee327f"
 ],
 [
  "candidates/atlas_pilot_signed_evidence_review_v1/activation_probe.py",
  "69b3b718bcd93002bca540607d3e53c5fa9a81ca"
 ],
 [
  "candidates/atlas_pilot_delegated_evidence_preparation_v1/signed_probe.py",
  "fe2770d3786e10a1c81eb83da1c37f3dbc25fc12"
 ],
 [
  "scripts/validate-atlas-c1-signed-http.py",
  "1b82e698705e473280f1fc55b0e762bce243effb"
 ],
 [
  "scripts/validate-atlas-work-prerequisite-signed-http.py",
  "eb3bbfb45848a7fca90cc503e153f1451d8d7471"
 ]
]
def checked(root,path,sha):
    p=root/path
    assert p.is_file() and not p.is_symlink(),path
    b=p.read_bytes()
    actual=hashlib.sha1(b"blob "+str(len(b)).encode()+b"\0"+b).hexdigest()
    assert actual==sha,"Exact source mismatch: "+path
    return b
def main():
    p=argparse.ArgumentParser()
    p.add_argument("--pilot",type=Path,required=True)
    p.add_argument("--identity",type=Path,required=True)
    p.add_argument("--composition",type=Path,required=True)
    p.add_argument("--postconditions",type=Path,required=True)
    p.add_argument("--verify",action="store_true")
    a=p.parse_args()
    roots={"pilot":a.pilot.resolve(),"identity":a.identity.resolve()}
    for name,root in roots.items():
        assert subprocess.check_output(["git","-C",str(root),"rev-parse","HEAD"],text=True).strip()==HEADS[name],name
    for path,sha in SUPPORT:checked(roots["pilot"],path,sha)
    assert re.fullmatch(r"[0-9]{14}_shared_atlas_los_domos_clone_only_v1[.]sql",a.composition.name)
    parts=[b"-- DISPOSABLE PROTECTED CLONE ONLY; NOT A RELEASABLE MIGRATION.\n"]
    for i,(root,folder,sql_sha,post_sha) in enumerate(PACKAGES):
        sql=checked(roots[root],folder+"/candidate.sql",sql_sha)
        post=checked(roots[root],folder+"/postconditions.sql",post_sha)
        parts.extend([sql,b"\n"])
        if i<len(PACKAGES)-1:parts.extend([post,b"\n"])
    expected=b"".join(parts)
    if a.verify:
        assert a.composition.read_bytes()==expected,"Composition byte drift"
        assert a.postconditions.read_bytes()==post,"Postcondition byte drift"
    else:
        a.composition.write_bytes(expected)
        a.postconditions.write_bytes(post)
    print("PASS five exact held packages, intermediate structural checks, six pinned fixture/witness sources; disposable only")
if __name__=="__main__":main()
