#!/usr/bin/env python3
"""Run a disposable signed Atlas Home journey with local-only admission."""
from __future__ import annotations
import hashlib,json,os,secrets,subprocess,time,uuid,urllib.request
from pathlib import Path

def required(name):
    value=os.environ.get(name,"").strip()
    if not value: raise RuntimeError(f"missing required runtime contract: {name}")
    return value

def verify_local_admission_contract(database_url):
    query="""
    SELECT jsonb_build_object(
      'table_present',
        to_regclass('atlas.personal_atlas_complimentary_test_invitations') IS NOT NULL,
      'required_columns',
        (SELECT count(*)=7 FROM information_schema.columns
         WHERE table_schema='atlas' AND table_name='personal_atlas_complimentary_test_invitations'
           AND column_name IN ('id','email','code_digest','state','expires_at','claimed_by_user_id','claimed_at')),
      'anon_cannot_read_table',
        NOT has_table_privilege('anon','atlas.personal_atlas_complimentary_test_invitations','SELECT'),
      'authenticated_cannot_read_table',
        NOT has_table_privilege('authenticated','atlas.personal_atlas_complimentary_test_invitations','SELECT'),
      'redemption_function_present',
        EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
                WHERE n.nspname='public' AND p.proname='redeem_personal_atlas_complimentary_test_self_api_v1'),
      'exact_signature',
        EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
                WHERE n.nspname='public' AND p.proname='redeem_personal_atlas_complimentary_test_self_api_v1'
                  AND pg_get_function_identity_arguments(p.oid)='p_code text'),
      'security_definer',
        EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
                WHERE n.nspname='public' AND p.proname='redeem_personal_atlas_complimentary_test_self_api_v1'
                  AND pg_get_function_identity_arguments(p.oid)='p_code text' AND p.prosecdef),
      'authenticated_can_execute',
        EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
                WHERE n.nspname='public' AND p.proname='redeem_personal_atlas_complimentary_test_self_api_v1'
                  AND pg_get_function_identity_arguments(p.oid)='p_code text'
                  AND has_function_privilege('authenticated',p.oid,'EXECUTE')),
      'anon_cannot_execute',
        NOT EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
                    WHERE n.nspname='public' AND p.proname='redeem_personal_atlas_complimentary_test_self_api_v1'
                      AND pg_get_function_identity_arguments(p.oid)='p_code text'
                      AND has_function_privilege('anon',p.oid,'EXECUTE')),
      'auth_uid_guard',
        EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
                WHERE n.nspname='public' AND p.proname='redeem_personal_atlas_complimentary_test_self_api_v1'
                  AND pg_get_function_identity_arguments(p.oid)='p_code text' AND p.prosrc ILIKE '%auth.uid()%'),
      'verified_email_guard',
        EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
                WHERE n.nspname='public' AND p.proname='redeem_personal_atlas_complimentary_test_self_api_v1'
                  AND pg_get_function_identity_arguments(p.oid)='p_code text' AND p.prosrc ILIKE '%email_confirmed_at%'),
      'digest_match',
        EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
                WHERE n.nspname='public' AND p.proname='redeem_personal_atlas_complimentary_test_self_api_v1'
                  AND pg_get_function_identity_arguments(p.oid)='p_code text'
                  AND p.prosrc ILIKE $m$%extensions.digest(v_code,'sha256')%$m$),
      'issued_and_unexpired',
        EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
                WHERE n.nspname='public' AND p.proname='redeem_personal_atlas_complimentary_test_self_api_v1'
                  AND pg_get_function_identity_arguments(p.oid)='p_code text'
                  AND p.prosrc ILIKE $m$%i.state='issued'%$m$
                  AND p.prosrc ILIKE $m$%i.expires_at>now()%$m$),
      'serialized_claim',
        EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
                WHERE n.nspname='public' AND p.proname='redeem_personal_atlas_complimentary_test_self_api_v1'
                  AND pg_get_function_identity_arguments(p.oid)='p_code text'
                  AND p.prosrc ILIKE '%for update%'
                  AND p.prosrc ILIKE '%claimed_by_user_id=v_user_id%'),
      'no_stripe_obligation',
        EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
                WHERE n.nspname='public' AND p.proname='redeem_personal_atlas_complimentary_test_self_api_v1'
                  AND pg_get_function_identity_arguments(p.oid)='p_code text'
                  AND p.prosrc ILIKE $m$%createsstripeobligation',false%$m$)
    )::text;
    """
    result=subprocess.run(["psql","--no-psqlrc","--tuples-only","--no-align","--set","ON_ERROR_STOP=1",
        database_url,"--command",query],check=True,capture_output=True,text=True)
    try:
        checks=json.loads(result.stdout.strip())
    except json.JSONDecodeError as exc:
        raise RuntimeError("local complimentary invitation preflight returned a malformed bounded result") from exc
    failures=sorted(name for name,value in checks.items() if value is not True)
    if failures:
        raise RuntimeError("local complimentary invitation contract failed checks: "+",".join(failures))
    return True

def verify_evidence(root):
    allowed={"identity_receipt.json","household_receipt.json","browser-receipt.json",
        "runtime-receipt.json","home-desktop.png","home-mobile.png"}
    actual={path.name for path in root.iterdir() if path.is_file()}
    if actual!=allowed or any(not path.is_file() or path.is_symlink() for path in root.iterdir()):
        raise RuntimeError("fictional evidence contains an unexpected file or symlink")
    forbidden=("NOEL_CORE_DATABASE_URL","SUPABASE_SERVICE_ROLE_KEY","ATLAS_SOURCE_READ_TOKEN",
        "Bearer ","@example.test","sb_publishable_","sb_secret_")
    for path in root.glob("*.json"):
        content=path.read_text(encoding="utf-8")
        if any(marker in content for marker in forbidden):
            raise RuntimeError("fictional evidence failed credential and identity sanitation")
    return True

def issue_local_code(database_url,email):
    code=secrets.token_urlsafe(32)
    digest=hashlib.sha256(code.encode()).hexdigest()
    sql=("insert into atlas.personal_atlas_complimentary_test_invitations "
         "(email,code_digest,expires_at) values ('"+email+"','"+digest+"',now()+interval '30 minutes')")
    subprocess.run(["psql","--no-psqlrc","--set","ON_ERROR_STOP=1",database_url,"--command",sql],
        check=True,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
    return code

def main():
    root=Path(required("ATLAS_RUNTIME_ROOT"));root.mkdir(parents=True,exist_ok=True)
    base=required("ATLAS_DISPOSABLE_SUPABASE_URL")
    if not base.startswith(("http://127.0.0.1:","http://localhost:")):raise RuntimeError("runtime URL must be loopback")
    anon=required("ATLAS_DISPOSABLE_ANON_KEY")
    if anon.lower().startswith("synthetic") or len(anon)<20:raise RuntimeError("anon key is not verified local service configuration")
    for forbidden in ("NOEL_CORE_DATABASE_URL","SUPABASE_SERVICE_ROLE_KEY","ATLAS_SOURCE_READ_TOKEN"):
        if os.environ.get(forbidden):raise RuntimeError(f"forbidden credential reached candidate runtime: {forbidden}")
    database_url=required("ATLAS_DISPOSABLE_DATABASE_URL")
    if database_url!="postgresql://postgres:postgres@127.0.0.1:54322/postgres":raise RuntimeError("fictional admission seed target must be the exact loopback clone")
    verify_local_admission_contract(database_url)
    users=[]
    for suffix in ("positive","outsider"):
        email="atlas-fictional-"+suffix+"-"+uuid.uuid4().hex+"@example.test"
        code=issue_local_code(database_url,email)
        users.append({"email":email,"email_sha256":hashlib.sha256(email.encode()).hexdigest(),"access_code":code})
    # The disposable database credential is confined to local fixture issuance.
    os.environ.pop("ATLAS_DISPOSABLE_DATABASE_URL",None)
    env=os.environ.copy()
    for name in ("ATLAS_DISPOSABLE_DATABASE_URL","ATLAS_SOURCE_READ_TOKEN","SUPABASE_SERVICE_ROLE_KEY","NOEL_CORE_DATABASE_URL"):
        env.pop(name,None)
    env.update(NEXT_PUBLIC_SUPABASE_URL=base,NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY=anon,
        NEXT_PUBLIC_ATLAS_COMPLIMENTARY_TESTING_ENABLED="true")
    app=Path(required("ATLAS_SOURCE_DIR"));app_url=os.environ.get("ATLAS_APP_URL","http://127.0.0.1:3000")
    app_log=Path(os.environ.get("RUNNER_TEMP",str(root.parent)))/"atlas-fictional-app.log"
    proc=subprocess.Popen(["npm","run","start","--","-H","127.0.0.1","-p","3000"],cwd=app,env=env,
        stdout=app_log.open("w"),stderr=subprocess.STDOUT)
    try:
        deadline=time.time()+90
        while time.time()<deadline:
            try:
                with urllib.request.urlopen(app_url,timeout=2) as response:
                    if response.status<500:break
            except Exception:time.sleep(1)
        else:raise RuntimeError("Atlas application readiness failed")
        browser_env={**env,"ATLAS_APP_URL":app_url,"ATLAS_RUNTIME_ROOT":str(root),
            "ATLAS_DISPOSABLE_SUPABASE_URL":base,"ATLAS_DISPOSABLE_ANON_KEY":anon,
            "ATLAS_FICTIONAL_EMAIL":users[0]["email"],"ATLAS_FICTIONAL_ACCESS_CODE":users[0]["access_code"],
            "ATLAS_FICTIONAL_OUTSIDER_EMAIL":users[1]["email"],
            "ATLAS_FICTIONAL_OUTSIDER_ACCESS_CODE":users[1]["access_code"],
            "ATLAS_MAILPIT_URL":"http://127.0.0.1:54324"}
        subprocess.run(["node",str(Path(__file__).with_name("atlas-fictional-browser_test.mjs"))],env=browser_env,check=True)
        (root/"runtime-receipt.json").write_text(json.dumps({
            "contract":"atlas_fictional_runtime_v1","status":"passed","production_credentials":"absent",
            "admission":"Atlas email OTP and local disposable invitation","bookplate":"captured through Atlas UI",
            "mailpit_otp_persisted":False
        },sort_keys=True))
        verify_evidence(root)
    finally:
        proc.terminate();proc.wait(timeout=15)
        app_log.unlink(missing_ok=True)
if __name__=="__main__":main()
