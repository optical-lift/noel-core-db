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
def schedule(bearer,op,b,expected=200,**kwargs):
    return expect(rpc("neim_band_schedule_v1",{"p_request":{"op":op,"band":b,**kwargs}},bearer),expected,op)

def exercise(people,first,c1):
    from datetime import datetime, timedelta, timezone
    second,_=v1.oauth(people[1][2],CLIENT)
    outsider,_=v1.oauth(people[2][2],CLIENT)
    wrong,_=v1.oauth(people[1][2],v1.OTHER)
    b=band(first,"create",name="Fictional Band")["id"]
    band(second,"accept",token=band(first,"invite",band=b)["token"])
    roster=band(first,"read",band=b)["members"]
    second_id=next(m["id"] for m in roster if not m["self"])
    start=(datetime.now(timezone.utc)+timedelta(days=2)).isoformat(timespec="seconds")
    request=dict(startsAt=start,durationMinutes=30,zone="America/Chicago",requestId=str(uuid.uuid4()))
    schedule(outsider,"list",b,403)
    schedule(wrong,"list",b,403)
    schedule(second,"schedule",b,403,**request)
    schedule(first,"schedule",b,400,**{**request,"startsAt":"2027-01-01T10:00:00"})
    made=schedule(first,"schedule",b,**request)
    sid=made["id"]
    lower=(datetime.now(timezone.utc)-timedelta(days=1)).isoformat(timespec="seconds")
    upper=(datetime.now(timezone.utc)+timedelta(days=7)).isoformat(timespec="seconds")
    def read(token,status=200,**override):
        return expect(rpc("atlas_neim_rehearsal_time_self_api_v1",{"p_from":lower,"p_to":upper,**override},token),status,"Atlas native reader")
    native_host=people[0][2];native_member=people[1][2];native_outside=people[2][2]
    read(first,403);read(second,403);read(wrong,403)
    check(read(native_outside)["items"]==[],"Outsider learns no occurrence")
    check(read(native_host)["items"][0]["response"]=="accepted","Organizer native projection")
    projected=read(native_member)["items"][0]
    check(projected["id"]==sid and projected["bandId"]==b and projected["response"]=="pending" and projected["hostAvailable"],"Member native projection")
    check(set(projected)=={"id","bandId","bandName","startsAt","endsAt","response","canceled","hostAvailable"},"Excess projection")
    read(native_member,400,p_to=lower)

    check(schedule(first,"schedule",b,**request)["id"]==sid,"Idempotent creation")
    schedule(first,"schedule",b,400,**{**request,"durationMinutes":40})
    check(sql("select count(*) from neim.rehearsal_rooms")=="0","Scheduling created playback room")
    host_list=schedule(first,"list",b)
    member_list=schedule(second,"list",b)
    check(host_list["canSchedule"] and not member_list["canSchedule"],"Scheduling authority projection")
    a=host_list["occurrences"][0]
    z=member_list["occurrences"][0]
    check(len(a["participants"])==2 and z["participants"] is None,"Organizer-only responses")
    check(a["id"]==sid and a["host"] and a["response"]=="accepted" and z["response"]=="pending" and not z["host"],"Invitation semantics")
    check(z["hostAvailable"] and z["zone"]=="America/Chicago","Source time projection")
    schedule(second,"cancel",b,403,occurrence=sid)
    schedule(second,"respond",b,occurrence=sid,response="accepted")
    check(read(native_member)["items"][0]["response"]=="accepted","Atlas reflects source response")
    check(schedule(second,"list",b)["occurrences"][0]["response"]=="accepted","Own response")
    check(all(q["response"]=="accepted" for q in schedule(first,"list",b)["occurrences"][0]["participants"]),"Organizer sees response")
    schedule(second,"respond",b,occurrence=sid,response="declined")
    check(schedule(second,"list",b)["occurrences"][0]["response"]=="declined","Own response change")
    band(first,"remove",band=b,member=second_id)
    check(read(native_member)["items"]==[],"Removed member loses native projection")
    schedule(second,"list",b,403)
    check(len(schedule(first,"list",b)["occurrences"][0]["participants"])==1,"Removed membership excluded")
    band(second,"accept",token=band(first,"invite",band=b)["token"])
    check(schedule(second,"list",b)["occurrences"]==[],"New membership inherits old invitation")
    schedule(second,"respond",b,403,occurrence=sid,response="accepted")
    check(schedule(first,"cancel",b,occurrence=sid)["canceled"],"Cancel exact occurrence")
    check(schedule(first,"list",b)["occurrences"][0]["canceled"],"Cancellation visible")
    check(read(native_host)["items"][0]["canceled"],"Native cancellation visible")
    check(schedule(first,"schedule",b,**request)["canceled"],"Retry resurrected canceled invitation")
    band(first,"archive",band=b)
    schedule(first,"list",b,403)
    print("PASS signed Band schedule, invitation isolation, cancellation and no playback",flush=True)

def main():
    parser=argparse.ArgumentParser();parser.add_argument("--clone-db-url")
    args=parser.parse_args();clone=args.clone_db_url is not None
    v1.API,v1.DB,v1.ANON,v1.SERVICE=v1.local_status(args.clone_db_url)
    check(sql("select count(*) from auth.users")=="0","Require fresh isolated Auth store")
    if not clone:
        sql("""create schema reality;
        create table reality.entities(id uuid primary key,stable_key text unique,display_name text,entity_kind text,identity_state text);
        create table reality.auth_person_bindings(id uuid primary key default gen_random_uuid(),auth_user_id uuid,person_entity_id uuid,binding_state text,retired_at timestamptz,binding_basis jsonb);
        create schema personal;create table personal.atlases(person_entity_id uuid,native boolean,atlas_state text);""")
        sql((V1/"candidate.sql").read_text())
        sql((BASE.parent/"shared_neim_connected_rehearsal_v1"/"candidate.sql").read_text())
        sql((BASE.parent/"shared_neim_band_v1"/"candidate.sql").read_text())
        sql((BASE.parent/"shared_neim_band_rehearsal_v1"/"candidate.sql").read_text())
        sql((BASE.parent/"shared_neim_band_schedule_v1"/"candidate.sql").read_text())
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
        if not clone:sql(f"insert into personal.atlases values('{person}',true,'active')")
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
    print("PASS: genuine signed OAuth Atlas Neim rehearsal time v1 (local issuer restored; "+("canonical Person schema" if clone else "synthetic Person schema")+")",flush=True)
if __name__=="__main__":main()
