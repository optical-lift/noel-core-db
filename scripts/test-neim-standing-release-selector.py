#!/usr/bin/env python3
"""Execute the actual canonical selector, never start a clone or use production access."""
import os, pathlib, shutil, subprocess, tempfile
ROOT=pathlib.Path(__file__).resolve().parents[1]
source=(ROOT/"scripts/validate-production-schema-clone.sh").read_text()
selector=source[source.index("signed_neim_musician_probe=false"):source.index("signed_http_probe=false")]
names=["shared_neim_person_presence_v1","shared_neim_band_v1","shared_neim_band_rehearsal_v1","shared_neim_band_continuity_v1","shared_neim_band_recovery_v1","shared_neim_band_schedule_v1","shared_atlas_neim_rehearsal_time_v1"]
receipts=["PASS: genuine signed OAuth self presence (local issuer restored; canonical Person schema)","PASS: genuine signed OAuth standing Band (local issuer restored; canonical Person schema)","PASS: genuine signed OAuth Band rehearsal v1 (local issuer restored; canonical Person schema)","PASS: genuine signed OAuth Band continuity v1 (local issuer restored; canonical Person schema)","PASS: genuine signed OAuth Band recovery v1 (local issuer restored; canonical Person schema)","PASS: genuine signed OAuth Band schedule v1 (local issuer restored; canonical Person schema)","PASS: genuine signed OAuth Atlas Neim rehearsal time v1 (local issuer restored; canonical Person schema)"]
def run(root,sql,post,fixture="",lane="shared"):
    cmd=selector+'\nprintf "%s\\n" "$signed_neim_musician_probe" "$signed_neim_standing_probe" "${neim_standing_receipt:-}"'
    env={**os.environ,"repo_root":str(root),"candidate_migration":str(sql),"candidate_validation":str(post),"candidate_fixture":fixture,"lane":lane}
    return subprocess.run(["bash","-eu","-o","pipefail","-c",cmd],env=env,capture_output=True,text=True)
with tempfile.TemporaryDirectory() as td:
    tmp=pathlib.Path(td)
    shutil.copytree(ROOT/"candidates/shared_neim_musician_v1",tmp/"candidates/shared_neim_musician_v1")
    for name,receipt in zip(names,receipts):
        src=tmp/"candidates"/name
        shutil.copytree(ROOT/"candidates"/name,src)
        sql=tmp/("20261214123456_"+name+".sql")
        post=tmp/"post.sql"
        shutil.copyfile(src/"candidate.sql",sql);shutil.copyfile(src/"postconditions.sql",post)
        ok=run(tmp,sql,post)
        assert ok.returncode==0 and ok.stdout.splitlines()==["true","true",receipt],ok.stderr
        for p in [sql,post,src/"candidate.sql",src/"postconditions.sql",src/"local-oauth-proof.py",tmp/"candidates/shared_neim_musician_v1/configure-local-oauth.py"]:
            original=p.read_bytes();p.write_bytes(original+b"\n-- changed\n")
            try: assert run(tmp,sql,post).returncode==2,str(p)
            finally:p.write_bytes(original)
        assert run(tmp,sql,post,fixture="untrusted.sql").returncode==2
        assert run(tmp,sql,post,lane="atlas").returncode==2
        assert run(tmp,sql,"").returncode==2
        print("PASS exact selector and source mutation refusal:",name)
