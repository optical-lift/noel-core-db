#!/usr/bin/env python3
"""Disposable Supabase genuine OAuth/PostgREST connected rehearsal proof.
No production access, fabricated claims, or permanent grant. Same admitted v1 helper overlay only.
"""
import argparse, concurrent.futures, hashlib, importlib.util, json, uuid
from pathlib import Path
BASE=Path(__file__).resolve().parent
V1=BASE.parent/"shared_neim_musician_v1"
spec=importlib.util.spec_from_file_location("admitted_neim_oauth",V1/"local-oauth-proof.py")
v1=importlib.util.module_from_spec(spec)
spec.loader.exec_module(v1)
check,sql,rpc,expect=v1.check,v1.sql,v1.rpc,v1.expect
CLIENT=v1.CLIENT
RPC="neim_rehearsal_v1"
PLAN={"id":"silent","revision":2,"tempo":1,"countIn":False,"beat":True,"members":[{"id":"m1","name":"Fixture trumpet","instrument":"B♭ trumpet","part":"melody","guide":True},{"id":"m2","name":"Fixture piano","instrument":"Piano","part":"both","guide":True}],"displays":["m1"],"overrides":{"melody":25}}
def call(op,cap=None,token=None,**data):
    obj=expect(rpc(RPC,{"p_request":{"op":op,**data},"p_token":cap},token),200,op)
    check(isinstance(obj,dict) and isinstance(obj.get("status"),int),"Missing domain status")
    return obj
def assert_status(obj,status,label):
    check(obj["status"]==status,label+": expected domain status "+str(status)+", got "+str(obj["status"]))
    print("PASS",label,flush=True)
    return obj
def exercise(people,first,c1):
    p0=people[0][0]
    second,_=v1.oauth(people[1][2],CLIENT)
    wrong,_=v1.oauth(people[0][2],v1.OTHER)
    device,cd=v1.oauth(people[0][2],CLIENT)
    check(cd["session_id"]!=c1["session_id"],"Distinct real session required")
    assert_status(call("create",plan=PLAN),401,"anonymous cannot host")
    assert_status(call("create",token=wrong,plan=PLAN),401,"wrong signed OAuth client denied")
    assert_status(call("create",token=people[0][2],plan=PLAN),401,"password session denied")
    assert_status(call("create",token=second,plan=PLAN),403,"ungranted canonical Person denied")
    assert_status(call("create",token=first,plan={**PLAN,"revision":1}),400,"obsolete score rejected")
    made=assert_status(call("create",token=first,plan=PLAN),200,"verified host creates pinned room")
    cap=made["token"]
    room=str(uuid.UUID(made["view"]["room"]))
    assert_status(call("read",cap,device),401,"same Person different signed session denied")
    assert_status(call("read",cap,second),401,"different Person denied")
    assert_status(call("read",cap),401,"anonymous leader capability denied")
    invitation=assert_status(call("invite",cap,first,member="m2"),200,"scoped guest invitation")["code"]
    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
        jobs=[pool.submit(call,"join",code=invitation) for _ in range(2)]
        joined=[j.result() for j in jobs]
    check(sorted(r["status"] for r in joined)==[200,401],"Exactly one simultaneous invitation claim must win")
    guest=next(r for r in joined if r["status"]==200)
    g=guest["token"]
    check(guest["view"]["member"]["id"]=="m2" and "plan" not in guest["view"] and "slots" not in guest["view"],"Guest projection leaked roster")
    print("PASS concurrent anonymous one-use admission and scoped guest projection",flush=True)
    assert_status(call("transport",g,seq=0,action="play"),403,"guest cannot control clock")
    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
        jobs=[pool.submit(call,"transport",cap,first,seq=0,action="seek",position=x) for x in [1,2]]
        results=[j.result() for j in jobs]
    check(sorted(r["status"] for r in results)==[200,409],"Exactly one simultaneous transport command must win")
    print("PASS concurrent leader CAS admits one command",flush=True)
    v=assert_status(call("read",cap,first),200,"leader reads winning revision")["view"]
    check(v["transport"]["seq"]==1 and v["transport"]["position"] in (1,2),"Winning transport receipt invalid")
    assert_status(call("transport",cap,first,seq=1,action="play"),200,"shared prepared transport starts")
    # Actual signed session invalidation; guest transport freezes at last successful heartbeat.
    sql(f"delete from auth.sessions where id='{uuid.UUID(c1['session_id'])}'")
    assert_status(call("read",cap,first),401,"deleted signed host session cannot renew")
    sql(f"update neim.rehearsal_rooms set last_leader_ms=extract(epoch from clock_timestamp())*1000-3000 where id='{room}'")
    held=assert_status(call("read",g),200,"guest receives settled lease")["view"]
    check(not held["transport"]["running"],"Expired leader lease still running")
    sql(f"update neim.rehearsal_host_grants set revoked_at=now() where person_entity_id='{p0}'")
    assert_status(call("read",g),401,"host grant revocation ends guest admission")
    sql(f"update neim.rehearsal_host_grants set revoked_at=null,granted_at=now() where person_entity_id='{p0}'")
    assert_status(call("read",g),401,"old scope cannot reactivate after regrant")
    fresh=assert_status(call("create",token=device,plan=PLAN),200,"new verified host scope reclaims stale room")
    fresh_room=str(uuid.UUID(fresh["view"]["room"]))
    code=assert_status(call("invite",fresh["token"],device,member="m1"),200,"fresh invitation")["code"]
    sql(f"update neim.rehearsal_slots set invite_expiry_ms=0 where room_id='{fresh_room}' and slot_id='m1'")
    assert_status(call("join",code=code),401,"expired invitation denied")
    sql(f"update neim.rehearsal_rooms set expires_ms=0 where id='{fresh_room}'")
    check(sql("select neim.rehearsal_purge_expired_v1()")=="1","Expected one expired room cleaned")
    check(sql("select count(*) from neim.rehearsal_rooms")=="0" and sql("select count(*) from neim.rehearsal_slots")=="0","Expired room/slot residue")
    print("PASS private expiry cleanup and cascade",flush=True)

def main():
    parser=argparse.ArgumentParser();parser.add_argument("--clone-db-url")
    args=parser.parse_args();clone=args.clone_db_url is not None
    v1.API,v1.DB,v1.ANON,v1.SERVICE=v1.local_status(args.clone_db_url)
    check(sql("select count(*) from auth.users")=="0","Require fresh isolated Auth store")
    if not clone:
        sql("""create schema reality;
        create table reality.entities(id uuid primary key,stable_key text unique,display_name text,entity_kind text,identity_state text);
        create table reality.auth_person_bindings(id uuid primary key default gen_random_uuid(),auth_user_id uuid,person_entity_id uuid,binding_state text,retired_at timestamptz,binding_basis jsonb);""")
        sql((V1/"candidate.sql").read_text())
        sql((BASE/"candidate.sql").read_text())
    else:
        check(sql("select count(*) from reality.auth_person_bindings")=="0","Require schema-only canonical binding store")
    check(sql("select count(*) from neim.rehearsal_host_grants")=="0" and sql("select count(*) from neim.rehearsal_rooms")=="0","Require empty connected rehearsal store")
    for client,name in [(CLIENT,"Neim rehearsal fixture"),(v1.OTHER,"Wrong rehearsal client")]:
        sql(f"""insert into auth.oauth_clients(id,registration_type,client_type,token_endpoint_auth_method,redirect_uris,grant_types,client_name,client_secret_hash)
        values('{client}','manual','public','none','{v1.CALLBACK}','authorization_code,refresh_token','{name}','');""")
    people=[]
    for name in ["one","two"]:
        uid,pw=v1.password("rehearsal-"+name);person=str(uuid.uuid4())
        sql(f"""insert into reality.entities(id,stable_key,display_name,entity_kind,identity_state) values('{person}','neim-rehearsal-{name}','Fictional rehearsal {name}','person','canonical');
        insert into reality.auth_person_bindings(auth_user_id,person_entity_id,binding_state,binding_basis) values('{uid}','{person}','active','{{"cloneFixture":true}}');""")
        if clone:check(sql(f"select count(*) from personal.atlases where person_entity_id='{person}'")=="1","Native Atlas binding trigger missing")
        people.append((person,uid,pw))
    sql(f"insert into neim.rehearsal_host_grants(person_entity_id) values('{people[0][0]}')")
    sql("notify pgrst, 'reload schema';")
    first,c1=v1.oauth(people[0][2],CLIENT)
    assert_status(call("create",token=first,plan=PLAN),401,"exact production issuer rejects local signed token")
    source=(V1/"candidate.sql").read_text()
    helper=source[source.index("create function neim.current_person_v1()"):source.index("create function neim.normalize_snapshot_v1")]
    check(helper.count(v1.PRODUCTION_ISSUER)==1,"Unexpected issuer overlay")
    exact=helper.replace("create function ","create or replace function ",1)
    before=sql("select md5(prosrc) from pg_proc where oid='neim.current_person_v1()'::regprocedure")
    check(before==hashlib.md5(helper.split("as $fn$",1)[1].rsplit("$fn$",1)[0].encode()).hexdigest(),"Exact installed issuer helper mismatch")
    try:
        sql(exact.replace(v1.PRODUCTION_ISSUER,v1.API+"/auth/v1"))
        exercise(people,first,c1)
    finally:
        sql(exact)
        check(sql("select md5(prosrc) from pg_proc where oid='neim.current_person_v1()'::regprocedure")==before,"Production issuer helper not restored")
    print("PASS: genuine signed OAuth connected rehearsal v1 (local issuer restored; "+("canonical Person schema" if clone else "synthetic Person schema")+")",flush=True)
if __name__=="__main__":main()
