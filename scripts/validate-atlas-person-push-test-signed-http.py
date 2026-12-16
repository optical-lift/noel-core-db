#!/usr/bin/env python3
"""Genuine local GoTrue/PostgREST test of Atlas #789. Never sends Web Push."""
import argparse
import importlib.util
import json
import re
import uuid
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

spec = importlib.util.spec_from_file_location("auth", Path(__file__).with_name("validate-atlas-c1-signed-http.py"))
auth = importlib.util.module_from_spec(spec)
spec.loader.exec_module(auth)
OWNER = "a7890000-0000-4000-8000-000000000001"
OTHER = "a7890000-0000-4000-8000-000000000002"
UNBOUND = "a7890000-0000-4000-8000-000000000003"
SETUP = "atlas_person_push_setup_self_v1"
REG = "atlas_person_push_register_self_v1"
REVOKE = "atlas_person_push_revoke_self_v1"
TEST = "atlas_person_push_test_self_v1"
STATUS = "atlas_person_push_test_status_self_v1"
CLAIM = "atlas_person_push_test_claim_service_v1"
FINISH = "atlas_person_push_test_finish_service_v1"
VERSION = "atlas_person_push_test_v1"

def check(value, label):
    auth.check(value, label)

def main():
    p = argparse.ArgumentParser()
    p.add_argument("--db-url", required=True)
    p.add_argument("--output", required=True)
    args = p.parse_args()
    db = args.db_url
    check(bool(re.fullmatch(r"postgres(ql)?://[^@]+@127[.]0[.]0[.]1:[0-9]+/postgres",db)), "Refuse non-loopback database")
    api,key = auth.local_status()
    check(auth.sql(db, f"select count(*) from auth.users where id in ('{OWNER}','{OTHER}','{UNBOUND}')") == "3", "Fictional Auth fixture required")
    check(auth.sql(db, "select count(*) from atlas.web_push_settings") == "0", "Require empty configuration in schema-only disposable clone")
    # Deliberately invalid keys and inert URL: never execute the actual sender in this test.
    auth.sql(db, """insert into atlas.web_push_settings(singleton,vapid_subject,vapid_public_key,vapid_private_key,dispatch_token,dispatcher_url)
      values(true,'mailto:fixture@example.invalid','synthetic-public','synthetic-private','synthetic-token','https://example.invalid/no-delivery')""")
    for name,uid in (("push-owner",OWNER),("push-other",OTHER),("push-unbound",UNBOUND)):
        email=f"atlas-c1-{name}@example.invalid"
        metadata=json.dumps({"is_owner":True} if uid==OTHER else {})
        auth.sql(db,f"""update auth.users set instance_id='00000000-0000-0000-0000-000000000000',
          email='{email}',encrypted_password=extensions.crypt('{auth.PASSWORD}',extensions.gen_salt('bf')),
          email_confirmed_at=now(),confirmation_token='',recovery_token='',email_change='',
          email_change_token_new='',email_change_token_current='',phone_change='',phone_change_token='',
          reauthentication_token='',raw_app_meta_data='{{"provider":"email","providers":["email"]}}'::jsonb,
          raw_user_meta_data='{metadata}'::jsonb where id='{uid}'""")
        auth.sql(db,f"""insert into auth.identities(id,provider_id,user_id,identity_data,provider,created_at,updated_at)
          values(gen_random_uuid(),'{email}','{uid}',jsonb_build_object('sub','{uid}','email','{email}'),'email',now(),now())""")
    auth.sql(db,"notify pgrst, 'reload schema'")
    sessions={}
    for name,uid in (("push-owner",OWNER),("push-other",OTHER),("push-unbound",UNBOUND)):
        token,claims=auth.sign_in(api,key,name)
        check(claims.get("sub")==uid and claims.get("session_id"),"Wrong genuine session identity")
        check(auth.sql(db,f"select count(*) from auth.sessions where id='{uuid.UUID(claims['session_id'])}' and user_id='{uid}'")=="1","No local Auth session")
        sessions[name]=token
    owner,other,unbound=(sessions[x] for x in ("push-owner","push-other","push-unbound"))

    def call(token,method,params,expected=None):
        code,v=auth.rpc(api,key,method,params,token)
        if expected:
            check(code>=400 and isinstance(v,dict) and v.get("code")==expected,f"{method}: expected {expected}, got HTTP {code}")
        else:
            check(code==200 and isinstance(v,dict) and v.get("contractVersion")==VERSION,f"{method}: invalid receipt HTTP {code}")
        return v
    def service(fn,args_sql):
        # Explicit trusted SQL transport role, no fabricated authenticated-person claims.
        out=auth.sql(db,f"set role service_role; select coalesce(to_jsonb(public.{fn}({args_sql}))::text,'null');")
        return json.loads(out.splitlines()[-1])
    def old_counts():
        return auth.sql(db,"select jsonb_build_array((select count(*) from atlas.push_subscriptions),(select count(*) from atlas.notification_outbox),(select count(*) from atlas.notification_deliveries),(select count(*) from atlas.task_notification_moments))")
    baseline=old_counts()
    check(call(owner,SETUP,{})["devices"]==[],"Unexpected existing test device")
    call(unbound,SETUP,{},"42501")
    code,_=auth.rpc(api,key,SETUP,{},None)
    check(code in (401,403),"Anonymous setup did not deny")
    endpoint="https://web.push.apple.com/fictional-fixture"
    params={"p_endpoint":endpoint,"p_p256dh":"A"*87,"p_auth_key":"B"*22}
    for invalid in ("https://web.push.apple.com.evil.invalid/x","https://127.0.0.1/x","https://web.push.apple.com:444/x","https://web.push.apple.com@evil.invalid/x"):
        call(owner,REG,{**params,"p_endpoint":invalid},"22023")
    call(owner,REG,{**params,"p_auth_key":"short"},"22023")
    device=str(uuid.UUID(call(owner,REG,params)["deviceId"]))
    check(call(owner,REG,params)["deviceId"]==device,"Registration replay changed device")
    call(other,REG,params,"42501")
    check(call(other,SETUP,{})["devices"]==[],"Other Person can discover device")
    req=str(uuid.uuid4())
    request={"p_device_id":device,"p_request_id":req}
    call(other,TEST,request,"42501")
    call(unbound,TEST,request,"42501")
    check(call(owner,TEST,request)["state"]=="queued","Test not queued")
    check(call(owner,TEST,request)["state"]=="queued","Replay changed queue")
    call(owner,TEST,{**request,"p_request_id":str(uuid.uuid4())},"54000")
    call(other,STATUS,{"p_request_id":req},"42501")
    call(other,REVOKE,{"p_device_id":device},"42501")
    call(owner,CLAIM,{"p_request_id":req,"p_verified_user_id":OWNER},"42501")
    check(service(CLAIM,f"'{req}','{OTHER}'") is None,"Other account claim accepted")
    with ThreadPoolExecutor(max_workers=2) as pool:
        claims=list(pool.map(lambda _:service(CLAIM,f"'{req}','{OWNER}'"),range(2)))
    actual=[c for c in claims if c is not None]
    check(len(actual)==1 and actual[0]["requestId"]==req,"Claim not exclusive")
    lease=str(uuid.UUID(actual[0]["leaseId"]))
    check(service(FINISH,f"'{req}','{uuid.uuid4()}',201") is False,"Wrong lease accepted")
    check(service(FINISH,f"'{req}','{lease}',201") is True,"Provider receipt not recorded")
    check(service(FINISH,f"'{req}','{lease}',201") is False,"Receipt replay accepted")
    check(call(owner,STATUS,{"p_request_id":req})["state"]=="accepted","Acceptance status missing")
    # Age only the fictional receipt to exercise second explicit diagnostic.
    auth.sql(db,f"update atlas.person_push_test_requests_v1 set created_at=now()-interval '2 minutes' where id='{req}'")
    req2=str(uuid.uuid4())
    call(owner,TEST,{**request,"p_request_id":req2})
    check(call(owner,REVOKE,{"p_device_id":device})["active"] is False,"Revoke failed")
    check(call(owner,STATUS,{"p_request_id":req2})["state"]=="cancelled","Queued diagnostic not cancelled")
    check(service(CLAIM,f"'{req2}','{OWNER}'") is None,"Revoked device claim accepted")
    call(owner,REG,params,"42501")
    call(owner,TEST,{**request,"p_request_id":str(uuid.uuid4())},"42501")
    check(old_counts()==baseline,"Legacy notification storage changed")
    Path(args.output).parent.mkdir(parents=True,exist_ok=True)
    Path(args.output).write_text("PASS local signed Person push diagnostic authorization, replay, exclusive claim, receipt, revoke and legacy isolation; no actual push sent.\n")
    print("PASS signed local Person push diagnostic authorization and lifecycle")

if __name__=="__main__":
    main()
