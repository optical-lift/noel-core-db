#!/usr/bin/env python3
"""Connected fictional Atlas runtime with fail-closed canonical stages."""
from __future__ import annotations
import hashlib,json,os,subprocess,time,uuid,urllib.error,urllib.request
from pathlib import Path
def required(name):
    value=os.environ.get(name,"").strip()
    if not value: raise RuntimeError(f"missing required runtime contract: {name}")
    return value
def post_json(url,payload,headers):
    req=urllib.request.Request(url,data=json.dumps(payload).encode(),headers={**headers,"content-type":"application/json"},method="POST")
    try:
        with urllib.request.urlopen(req,timeout=15) as response:return response.status,json.loads(response.read() or b"{}")
    except urllib.error.HTTPError as exc: raise RuntimeError(f"canonical operation failed: {url} status={exc.code}") from exc
def rpc(base,name,payload,headers):
    return post_json(base.rstrip()+"/rest/v1/rpc/"+name,payload,headers)
def main():
    root=Path(required("ATLAS_RUNTIME_ROOT"));root.mkdir(parents=True,exist_ok=True)
    base=required("ATLAS_DISPOSABLE_SUPABASE_URL")
    if not base.startswith(("http://127.0.0.1:","http://localhost:")):raise RuntimeError("runtime URL must be loopback")
    anon=required("ATLAS_DISPOSABLE_ANON_KEY")
    if anon.lower().startswith("synthetic") or len(anon)<20:raise RuntimeError("anon key is not verified local service configuration")
    for forbidden in ("NOEL_CORE_DATABASE_URL","SUPABASE_SERVICE_ROLE_KEY","ATLAS_SOURCE_READ_TOKEN"):
        if os.environ.get(forbidden):raise RuntimeError(f"forbidden credential reached candidate runtime: {forbidden}")
    password=required("ATLAS_FICTIONAL_PASSWORD"); users=[]
    for suffix in ("positive","outsider"):
        email=f"atlas-fictional-{suffix}-{int(time.time())}@example.test"
        status,body=post_json(base.rstrip()+"/auth/v1/signup",{"email":email,"password":password},{"apikey":anon})
        if status not in (200,201) or not body.get("access_token"):raise RuntimeError("local GoTrue did not return a signed fictional session")
        users.append({"email":email,"email_sha256":hashlib.sha256(email.encode()).hexdigest(),"role":suffix,"access_token":body["access_token"]})
    admission=required("ATLAS_COMPLIMENTARY_ADMISSION_RPC")
    person_read=required("ATLAS_PERSON_VERIFY_RPC")
    member_upsert=required("ATLAS_HOUSEHOLD_MEMBER_UPSERT_RPC")
    invite_create=required("ATLAS_HOUSEHOLD_INVITATION_CREATE_RPC")
    preview=required("ATLAS_HOUSEHOLD_INVITATION_PREVIEW_RPC")
    accept=required("ATLAS_HOUSEHOLD_INVITATION_ACCEPT_RPC")
    sessions=[]
    for user in users:
        session={"apikey":anon,"authorization":"Bearer "+user["access_token"]}
        status,admit=rpc(base,admission,{},session)
        if status!=200 or admit.get("state")!="admitted":raise RuntimeError("complimentary admission did not return admitted")
        status,person=rpc(base,person_read,{},session)
        if status!=200 or not person.get("ok") or not person.get("hasPrincipal"):raise RuntimeError("canonical Person establishment/readback failed")
        sessions.append(session)
    status,member_result=rpc(base,member_upsert,{"p_input":{"displayName":"Fictional invited member","relationship":"household member","requestKey":str(uuid.uuid4())}},sessions[0])
    if status!=200 or member_result.get("ok") is not True or not member_result.get("member",{}).get("id"):raise RuntimeError("canonical Household member creation failed")
    status,invite=rpc(base,invite_create,{"p_member_id":member_result["member"]["id"]},sessions[0])
    invitation=invite.get("token") if status==200 and invite.get("ok") is True else None
    if not isinstance(invitation,str) or len(invitation)!=64 or any(c not in "0123456789abcdef" for c in invitation):raise RuntimeError("canonical Household invitation creation failed")
    status,preview_body=rpc(base,preview,{"p_token":invitation},sessions[1])
    if status!=200 or preview_body.get("ok") is not True or preview_body.get("state")!="pending" or preview_body.get("accessGranted") is not False:raise RuntimeError("independent Person invitation preview contract failed")
    status,accepted=rpc(base,accept,{"p_token":invitation},sessions[1])
    if status!=200 or accepted.get("ok") is not True or accepted.get("state")!="connected" or accepted.get("accessGranted") is not False or accepted.get("notebookMerged") is not False or accepted.get("householdMemberModified") is not False:raise RuntimeError("independent Person invitation acceptance contract failed")
    (root/"identity_receipt.json").write_text(json.dumps({"status":"passed","identities":[u["email_sha256"] for u in users],"signed":"local_gotrue","admission":"admitted","person_readback":"passed"},sort_keys=True))
    (root/"household_receipt.json").write_text(json.dumps({"status":"passed","member_created":"canonical","invitation_created":"canonical","preview":"independent_signed_person","accept":"connected","accessGranted":False,"token_persisted":False},sort_keys=True))
    env=os.environ.copy();env.update(NEXT_PUBLIC_SUPABASE_URL=base,NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY=anon)
    app=Path(required("ATLAS_SOURCE_DIR"));app_url=os.environ.get("ATLAS_APP_URL","http://127.0.0.1:3000")
    proc=subprocess.Popen(["npm","run","start","--","-H","127.0.0.1","-p","3000"],cwd=app,env=env,stdout=(root/"atlas.log").open("w"),stderr=subprocess.STDOUT)
    try:
        deadline=time.time()+90
        while time.time()<deadline:
            try:
                with urllib.request.urlopen(app_url,timeout=2) as response:
                    if response.status<500:break
            except Exception:time.sleep(1)
        else:raise RuntimeError("Atlas application readiness failed")
        browser_env={**env,"ATLAS_APP_URL":app_url,"ATLAS_RUNTIME_ROOT":str(root),"ATLAS_DISPOSABLE_SUPABASE_URL":base,"ATLAS_DISPOSABLE_ANON_KEY":anon,"ATLAS_FICTIONAL_EMAIL":users[0]["email"],"ATLAS_FICTIONAL_OUTSIDER_EMAIL":users[1]["email"],"ATLAS_FICTIONAL_PASSWORD":password}
        subprocess.run(["node",str(Path(__file__).with_name("atlas-fictional-browser_test.mjs"))],env=browser_env,check=True)
        (root/"runtime-receipt.json").write_text(json.dumps({"contract":"atlas_fictional_runtime_v1","status":"passed","production_credentials":"absent"},sort_keys=True))
    finally:
        proc.terminate();proc.wait(timeout=15)
if __name__=="__main__":main()
