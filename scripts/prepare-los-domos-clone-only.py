#!/usr/bin/env python3
"""Exact Los Domos disposable composition; never a numbered release artifact.
No database connections, no environment secrets and no executable user input.
Both source checkouts and every used source blob are fixed.
"""
import argparse,hashlib,re,subprocess
from pathlib import Path
HEADS={"pilot":"76ead50fbf24a50ee481c7f590c2a384f76862ba","identity":"ea3a1f0bb8ed5df78c2705fd0bdce349bd80d634"}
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
  "6fc3f9ccee3cd0676d0ffaeea53c2b0c5b527c2a",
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
  "ffe8530d297e164f34f9dc983a1afbc206734caa",
  "d45c0182fd784b0e85bc3971f4176394848e5ef8"
 ]
]
SUPPORT=[
 [
  "validation/fixtures/20261023142430_shared_existing_person_new_auth_claim_v1.sql",
  "c5d55518e647ca6971680e5487ad0e0e19fb92ab"
 ],
 [
  "candidates/shared_atlas_pilot_integrated_acceptance_v1/signed_probe.py",
  "e76f79dbcd4568e7f76f9e1f0a546ecc4c629c54"
 ],
 [
  "candidates/atlas_pilot_signed_evidence_review_v1/activation_probe.py",
  "69b3b718bcd93002bca540607d3e53c5fa9a81ca"
 ],
 [
  "candidates/atlas_pilot_delegated_evidence_preparation_v1/signed_probe.py",
  "7ab7e434fe9b3836dfb79416cb2689646f7457d6"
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

# Schema-only snapshots intentionally omit these installed non-user rows.
# Recover only the exact source INSERT for each installed command family;
# never restore production data or replay either migration.
CATALOG_SOURCES=[
 ("supabase/migrations/20261214012727_shared_atlas_operational_connection_v1.sql",
  "524b1378ada778b7814224ebcf89cc97ddfc0132",
  ["operational.context.discover","personal.task.search","personal.task.read",
   "personal.task.create","personal.task.update","personal.task.set_completion","personal.task.remove"]),
 ("supabase/migrations/20261215041741_shared_atlas_delegated_ledger_work_v1.sql",
  "3dbc32ad42f41a242ef61ec6a4d6f2f074df3dff",
  ["ledger.work.ledgers.read","ledger.work.people.read","ledger.work.create",
   "ledger.work.read","ledger.work.list","ledger.work.reassign"])
]
def catalog_fixture(root):
    parts=["-- Disposable configuration only, from immutable installed migrations.\nBEGIN;\n",
           """DO $catalog_preflight$ BEGIN
 IF (SELECT count(*) FROM auth.users)<>0
 OR (SELECT count(*) FROM atlas.delegated_agent_authorizations)<>0
 OR (SELECT count(*) FROM atlas.delegated_agent_credentials)<>0
 OR (SELECT count(*) FROM atlas.delegated_agent_carriers)<>0
 OR (SELECT count(*) FROM atlas.agent_command_definitions)<>1
 OR NOT EXISTS(SELECT 1 FROM atlas.agent_command_definitions
    WHERE command_key='institutional.pilot.evidence.prepare' AND command_version=1 AND status='active')
 THEN RAISE EXCEPTION 'Expected exact empty disposable clone plus held preparation definition'; END IF;
 END $catalog_preflight$;\n"""]
    keys=[]
    for path,sha,expected in CATALOG_SOURCES:
        source=checked(root,path,sha).decode()
        statements=re.findall(r"(?im)^INSERT INTO atlas\.agent_command_definitions\b[\s\S]*?;",source)
        assert len(statements)==1,path
        statement=statements[0]
        actual=re.findall(r"\('((?:operational\.context|personal\.task|ledger\.work)\.[a-z_.]+)'",statement)
        assert actual==expected,(path,actual)
        # Keywords such as 'update' are legitimate literal command actions.
        structural=re.sub(r"'(?:[^']|'')*'","''",statement)
        assert not re.search(r"\b(?:UPDATE|DELETE|ALTER|DROP|TRUNCATE|EXECUTE)\b",structural,re.I),path
        parts.extend(["-- Exact installed command registration from "+path+"; blob "+sha+"\n",statement,"\n"])
        keys.extend(expected)
    keys.append("institutional.pilot.evidence.prepare")
    quoted=",".join("'"+k+"'" for k in keys)
    parts.append(f"""DO $catalog_postcondition$ BEGIN
 IF (SELECT count(*) FROM atlas.agent_command_definitions)<>14
 OR (SELECT count(*) FROM atlas.agent_command_definitions WHERE command_version=1 AND status='active'
 AND command_key IN ({quoted}))<>14
 OR (SELECT count(*) FROM auth.users)<>0
 OR (SELECT count(*) FROM atlas.delegated_agent_authorizations)<>0
 OR (SELECT count(*) FROM atlas.delegated_agent_credentials)<>0
 OR (SELECT count(*) FROM atlas.delegated_agent_carriers)<>0
 THEN RAISE EXCEPTION 'Exact disposable command configuration mismatch'; END IF;
 END $catalog_postcondition$;
 COMMIT;\n""")
    return "".join(parts).encode()

def main():
    p=argparse.ArgumentParser()
    p.add_argument("--pilot",type=Path,required=True)
    p.add_argument("--identity",type=Path,required=True)
    p.add_argument("--composition",type=Path,required=True)
    p.add_argument("--postconditions",type=Path,required=True)
    p.add_argument("--verify",action="store_true")
    p.add_argument("--catalog-fixture",type=Path)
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
    if a.catalog_fixture:
        assert a.verify and a.catalog_fixture.name=="los-domos-command-catalog.sql","Catalog fixture only after exact composition verification"
        a.catalog_fixture.write_bytes(catalog_fixture(roots["pilot"]))
        print("PASS exact seven operational and six Ledger Work command registrations generated for disposable fixture")
    print("PASS five exact held packages, intermediate structural checks, six pinned fixture/witness sources; disposable only")
if __name__=="__main__":main()
