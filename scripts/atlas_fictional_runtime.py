#!/usr/bin/env python3
"""Connected fictional Atlas runtime with fail-closed canonical stages."""
from __future__ import annotations
import hashlib,json,os,subprocess,time,urllib.error,urllib.request
from pathlib import Path
def required(name):
    value=os.environ.get(name,"").strip()
    if not value: raise RuntimeError(f"missing required runtime contract: {name}")
    return value
def post_json(url,payload,headers):
    req=urllib.request.Request(url,data=json.dumps(payload).encode(),headers={**headers,"content-type":"application/json"},method="POST")
    try:
        with urllib.request.urlopen(req,timeout=15) as response: return response.status,json.loads(response.read() or b"{}")
    except urllib.error.HTTPError as exc: raise RuntimeError(f"canonical runtime operation failed: {url} status={exc.code}") from exc
def main():
    root=Path(required("ATLAS_RUNTIME_ROOT")); root.mkdir(parents=True,exist_ok=True)
    base=required("ATLAS_DISPOSABLE_SUPABASE_URL")
    if not base.startswith(("http://127.0.0.1:","http://localhost:")): raise RuntimeError("runtime URL must be loopback")
    anon=required("ATLAS_DISPOSABLE_ANON_KEY")
    if anon.lower().startswith("synthetic") or len(anon)<20: raise RuntimeError("anon key is not verified local service configuration")
    for forbidden in ("NOEL_CORE_DATABASE_URL","SUPABASE_SERVICE_ROLE_KEY","ATLAS_SOURCE_READ_TOKEN"):
        if os.environ.get(forbidden): raise RuntimeError(f"forbidden credential reached candidate runtime: {forbidden}")
    headers={"apikey":anon}; auth=base.rstrip()+"/auth/v1/signup"; users=[]
    for suffix in ("positive","outsider"):
        email=f"atlas-fictional-{suffix}-{int(time.time())}@example.test"; password=required("ATLAS_FICTIONAL_PASSWORD")
        status,body=post_json(auth,{"email":email,"password":password},{"apikey":anon})
        token=body.get("access_token")
        if not token: raise RuntimeError("local GoTrue did not return a signed fictional session")
        users.append({"email":email,"email_sha256":hashlib.sha256(email.encode()).hexdigest(),"role":suffix,"access_token":token})
    session=headers|{"authorization":"Bearer "+users[0]["access_token"]}
    contract={"admission":required("ATLAS_COMPLIMENTARY_ADMISSION_RPC"),"person":required("ATLAS_PERSON_ESTABLISH_RPC"),"household":required("ATLAS_HOUSEHOLD_ESTABLISH_RPC")}
    synthetic={"display_name":"Fictional Atlas Person","household_name":"Fictional Care Household","fixture_scope":"fictional_runtime_only"}
    receipts={}
    for key in ("admission","person"):
        status,_=post_json(base.rstrip()+"/rest/v1/rpc/"+contract[key],synthetic,session)
        if status not in (200,201,204): raise RuntimeError(f"{key} canonical operation did not succeed")
        receipts[key+"_receipt"]={"status":status,"rpc":contract[key]}
    token=required("ATLAS_HOUSEHOLD_INVITATION_TOKEN")
    status,_=post_json(base.rstrip()+"/rest/v1/rpc/"+contract["household"],{"p_token":token},session)
    if status not in (200,201,204): raise RuntimeError("Household canonical acceptance did not succeed")
    receipts["household_receipt"]={"status":status,"rpc":contract["household"]}
    (root/"identity_receipt.json").write_text(json.dumps({"status":"passed","identities":[u["email_sha256"] for u in users],"signed":"local_gotrue"},sort_keys=True))
    (root/"admission_receipt.json").write_text(json.dumps(receipts["admission_receipt"],sort_keys=True))
    (root/"household_receipt.json").write_text(json.dumps(receipts["household_receipt"],sort_keys=True))
    env=os.environ.copy(); env.update(NEXT_PUBLIC_SUPABASE_URL=base,NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY=anon)
    app=Path(required("ATLAS_SOURCE_DIR")); app_url=os.environ.get("ATLAS_APP_URL","http://127.0.0.1:3000")
    proc=subprocess.Popen(["npm","run","start","--","-H","127.0.0.1","-p","3000"],cwd=app,env=env,stdout=(root/"atlas.log").open("w"),stderr=subprocess.STDOUT)
    try:
        deadline=time.time()+90
        while time.time()<deadline:
            try:
                with urllib.request.urlopen(app_url,timeout=2) as response:
                    if response.status<500: break
            except Exception: time.sleep(1)
        else: raise RuntimeError("Atlas application readiness failed")
        subprocess.run(["node",str(Path(__file__).with_name("atlas_fictional_browser_test.mjs"))],env={**env,"ATLAS_APP_URL":app_url,"ATLAS_RUNTIME_ROOT":str(root),"ATLAS_FICTIONAL_EMAIL":users[0]["email"],"ATLAS_FICTIONAL_PASSWORD":required("ATLAS_FICTIONAL_PASSWORD")},check=True)
        (root/"runtime-receipt.json").write_text(json.dumps({"contract":"atlas_fictional_runtime_v1","status":"passed","production_credentials":"absent"},sort_keys=True))
    finally:
        proc.terminate(); proc.wait(timeout=15)
if __name__=="__main__": main()
