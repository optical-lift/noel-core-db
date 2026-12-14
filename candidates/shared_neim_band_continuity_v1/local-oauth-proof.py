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
BAND="neim_band_v1"
SIGNED="neim_band_rehearsal_v1"
def band(bearer,op,**kwargs):
    return expect(rpc(BAND,{"p_request":{"op":op,**kwargs}},bearer),200,op)
def signed(bearer,op,band_id,cap=None,**kwargs):
    return expect(rpc(SIGNED,{"p_request":{"op":op,"band":band_id,**kwargs},"p_token":cap},bearer),200,op)
def continuity(bearer,b):
    return expect(rpc("neim_band_continuity_v1",{"p_band":b},bearer),200,"Band continuity")
def exercise(people,first,c1):
    second,_=v1.oauth(people[1][2],CLIENT)
    outsider,_=v1.oauth(people[2][2],CLIENT)
    wrong,_=v1.oauth(people[1][2],v1.OTHER)
    second_device,_=v1.oauth(people[1][2],CLIENT)
    b=band(first,"create",name="Fictional Band")["id"]
    band(second,"accept",token=band(first,"invite",band=b)["token"])
    roster=band(first,"read",band=b)["members"]
    first_id=next(m["id"] for m in roster if m["self"])
    second_id=next(m["id"] for m in roster if not m["self"])
    assignments={"m1":first_id,"m2":second_id}
    empty=continuity(second,b)
    check(empty=={"band":b,"lastSetup":None,"parts":[],"repertoire":[]},"New band invented prior preparation")
    v1.deny(rpc("neim_band_continuity_v1",{"p_band":b},outsider),"outsider continuity")
    v1.deny(rpc("neim_band_continuity_v1",{"p_band":b},wrong),"wrong client continuity")
    v1.deny(rpc("neim_band_continuity_v1",{"p_band":b},None),"anonymous continuity")
    assert_status(signed(outsider,"discover",b),403,"nonmember denied")
    assert_status(signed(wrong,"discover",b),401,"wrong OAuth client denied")
    assert_status(signed(second,"create",b,plan=PLAN,assignments=assignments),403,"membership does not grant hosting")
    assert_status(signed(first,"create",b,plan=PLAN,assignments={"m1":first_id,"m2":first_id}),400,"duplicate assignment denied")
    made=assert_status(signed(first,"create",b,plan=PLAN,assignments=assignments),200,"host creates Band rehearsal")
    cap=made["token"]
    saved=continuity(second,b)
    check(saved["lastSetup"]["id"]=="silent" and saved["lastSetup"]["revision"]==2 and saved["lastSetup"]["overrides"]=={"melody":25},"Last preparation not preserved")
    check({p["membership"]:p["part"] for p in saved["parts"]}=={first_id:"melody",second_id:"both"},"Part defaults missing")
    check(len(saved["repertoire"])==1 and saved["repertoire"][0]["id"]=="silent","Prepared repertoire missing")
    check(set(saved)=={"band","lastSetup","parts","repertoire"} and all(set(p)=={"membership","instrument","part"} for p in saved["parts"]),"Private state or token leak")
    check(made["view"]["plan"]["members"][1]["name"]=="Fictional rehearsal two","Canonical name missing")
    assert_status(call("read",cap,first),401,"legacy leader bypass denied")
    assert_status(call("invite",cap,first,member="m2"),401,"legacy guest invitation bypass denied")
    discovered=assert_status(signed(second,"discover",b),200,"discover assigned part")
    check(discovered["active"] and discovered["member"]["id"]=="m2" and "plan" not in discovered,"Discovery projection")
    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
        results=[f.result() for f in [pool.submit(signed,t,"join",b) for t in [second,second_device]]]
    check(sorted(x["status"] for x in results)==[200,409],"Exactly one signed admission")
    winner=second if results[0]["status"]==200 else second_device
    loser=second_device if winner==second else second
    joined=next(x for x in results if x["status"]==200)
    g=joined["token"]
    check(joined["view"]["member"]["id"]=="m2" and "plan" not in joined["view"],"Assigned projection")
    assert_status(call("read",g),401,"anonymous bypass denied")
    assert_status(call("read",g,winner),401,"legacy signed bypass denied")
    assert_status(signed(loser,"read",b,g),401,"other session denied")
    assert_status(signed(outsider,"read",b,g),403,"other Person denied")
    assert_status(signed(winner,"transport",b,g,seq=0,action="play"),403,"member cannot control")
    assert_status(signed(first,"transport",b,cap,seq=0,action="play"),200,"leader starts")
    check(assert_status(signed(winner,"read",b,g),200,"member follows start")["view"]["transport"]["running"],"Running state missing")
    assert_status(signed(first,"transport",b,cap,seq=1,action="pause"),200,"leader pauses")
    check(not assert_status(signed(winner,"read",b,g),200,"member follows pause")["view"]["transport"]["running"],"Pause missing")
    band(first,"remove",band=b,member=second_id)
    v1.deny(rpc("neim_band_continuity_v1",{"p_band":b},second),"removed member continuity denied")
    check(len(continuity(first,b)["parts"])==1,"Ended member defaults leaked")
    assert_status(signed(winner,"read",b,g),403,"removed membership loses access")
    band(second,"accept",token=band(first,"invite",band=b)["token"])
    assert_status(signed(second,"join",b),403,"new membership cannot inherit old assignment")
    check(len(continuity(second,b)["parts"])==1,"New membership inherited old defaults")
    assert_status(signed(first,"end",b,cap),200,"host ends Band room")
    check(sql("select count(*) from neim.band_rehearsals")=="0" and sql("select count(*) from neim.band_rehearsal_assignments")=="0","Cascade failed")
    check(continuity(first,b)["lastSetup"]["id"]=="silent","Room end erased defaults")
    regular=assert_status(call("create",token=first,plan=PLAN),200,"ordinary room preserved")
    code=assert_status(call("invite",regular["token"],first,member="m2"),200,"ordinary code preserved")["code"]
    guest=assert_status(call("join",code=code),200,"ordinary guest join preserved")
    assert_status(call("read",guest["token"]),200,"ordinary guest read preserved")
    assert_status(call("end",regular["token"],first),200,"ordinary end preserved")
    check(continuity(first,b)["repertoire"]==saved["repertoire"],"Ordinary room changed Band repertoire")
    band(first,"archive",band=b)
    v1.deny(rpc("neim_band_continuity_v1",{"p_band":b},first),"archived band continuity denied")
    print("PASS signed Band continuity and legacy guest compatibility",flush=True)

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
        sql((BASE.parent/"shared_neim_connected_rehearsal_v1"/"candidate.sql").read_text())
        sql((BASE.parent/"shared_neim_band_v1"/"candidate.sql").read_text())
        sql((BASE.parent/"shared_neim_band_rehearsal_v1"/"candidate.sql").read_text())
        sql((BASE/"candidate.sql").read_text())
        sql((BASE/"postconditions.sql").read_text())
    else:
        check(sql("select count(*) from reality.auth_person_bindings")=="0","Require schema-only canonical binding store")
    check(sql("select count(*) from neim.rehearsal_host_grants")=="0" and sql("select count(*) from neim.rehearsal_rooms")=="0","Require empty connected rehearsal store")
    for client,name in [(CLIENT,"Neim rehearsal fixture"),(v1.OTHER,"Wrong rehearsal client")]:
        sql(f"""insert into auth.oauth_clients(id,registration_type,client_type,token_endpoint_auth_method,redirect_uris,grant_types,client_name,client_secret_hash)
        values('{client}','manual','public','none','{v1.CALLBACK}','authorization_code,refresh_token','{name}','');""")
    people=[]
    for name in ["one","two","three"]:
        uid,pw=v1.password("rehearsal-"+name);person=str(uuid.uuid4())
        sql(f"""insert into reality.entities(id,stable_key,display_name,entity_kind,identity_state) values('{person}','neim-rehearsal-{name}','Fictional rehearsal {name}','person','canonical');
        insert into reality.auth_person_bindings(auth_user_id,person_entity_id,binding_state,binding_basis) values('{uid}','{person}','active','{{"cloneFixture":true}}');""")
        if clone:check(sql(f"select count(*) from personal.atlases where person_entity_id='{person}'")=="1","Native Atlas binding trigger missing")
        people.append((person,uid,pw))
    for p,_,_ in people:sql(f"insert into neim.musician_self_grants(person_entity_id) values('{p}')")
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
    print("PASS: genuine signed OAuth Band continuity v1 (local issuer restored; "+("canonical Person schema" if clone else "synthetic Person schema")+")",flush=True)
if __name__=="__main__":main()
