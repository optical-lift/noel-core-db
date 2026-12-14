#!/usr/bin/env python3
"""Actual local OAuth standing Band proof using the admitted v1 Auth harness.
Fresh local stack or exact canonical disposable clone only. Never a hosted database.
"""
import argparse, concurrent.futures, hashlib, importlib.util, uuid
from pathlib import Path
BASE=Path(__file__).resolve().parent
V1=BASE.parent/"shared_neim_musician_v1"
spec=importlib.util.spec_from_file_location("admitted_neim_oauth",V1/"local-oauth-proof.py")
v1=importlib.util.module_from_spec(spec)
spec.loader.exec_module(v1)
READ="neim_musician_self_read_v2"
WRITE="neim_musician_self_compare_and_set_v2"
check,sql,rpc,deny,expect=v1.check,v1.sql,v1.rpc,v1.deny,v1.expect
CLIENT=v1.CLIENT
EMPTY=v1.EMPTY
PAYLOAD={"version":1,"instrument":"Piano","instruments":{"Piano":{"part":"both","guide":True,"speed":0.8}},"practiceMarks":["silent:2:0"]}

def mutate(token,scope,revision,snapshot=PAYLOAD):
    return rpc(WRITE,{"p_expected_scope":scope,"p_expected_revision":revision,"p_snapshot":snapshot},token)

def scope_denial(reply,label):
    obj=expect(reply,409,label)
    check(obj.get("code")=="PT409" and obj.get("message")=="Musician scope changed",label+": wrong denial")
    print("PASS",label,flush=True)

BAND="neim_band_v1"
def band(bearer,op,**kwargs):
    return rpc(BAND,{"p_request":{"op":op,**kwargs}},bearer)

def exercise(people,first,c1):
    second,_=v1.oauth(people[1][2],CLIENT)
    ungranted,_=v1.oauth(people[2][2],CLIENT)
    wrong,_=v1.oauth(people[0][2],v1.OTHER)
    expect(band(first,"list"),200,"own empty list")
    deny(band(None,"list"),"anonymous")
    deny(band(wrong,"list"),"wrong signed OAuth client")
    deny(band(ungranted,"list"),"ungranted Person")
    x=expect(band(first,"create",name="Fictional Band"),200,"create standing association")
    b=x["id"]
    deny(band(second,"read",band=b),"nonmember cannot read roster")
    inv=expect(band(first,"invite",band=b),200,"initial membership invitation")
    check(len(inv["token"])==64,"Incorrect membership secret")
    deny(band(ungranted,"accept",token=inv["token"]),"ungranted Person cannot redeem")
    check("token" not in expect(band(first,"read",band=b),200,"owner read")["invitations"][0],"Raw token leaked")
    second_device,_=v1.oauth(people[1][2],CLIENT)
    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
        statuses=sorted(f.result()[0] for f in [pool.submit(band,t,"accept",token=inv["token"]) for t in [second,second_device]])
    check(statuses==[200,403],"One-use accept race")
    roster=expect(band(second,"read",band=b),200,"standing membership on verified Person")
    check(len(roster["members"])==2 and "invitations" not in roster and all("person_entity_id" not in m for m in roster["members"]),"Roster projection")
    check(expect(band(second_device,"list"),200,"second OAuth session")["bands"][0]["id"]==b,"Membership not durable across sessions")
    deny(band(second,"invite",band=b),"member cannot administer")
    deny(band(second,"archive",band=b),"member cannot archive")
    check(expect(band(first,"revoke_invite",band=b,invitation=expect(band(first,"invite",band=b),200,"second invite")["id"]),200,"owner revocation")["revoked"],"Revoke")
    expired=expect(band(first,"invite",band=b),200,"expired invitation fixture")
    sql(f"update neim.band_invitations set created_at=now()-interval '8 days',expires_at=now()-interval '1 day' where id='{uuid.UUID(expired['id'])}'")
    member=next(m["id"] for m in roster["members"] if m["self"])
    expect(band(first,"remove",band=b,member=member),200,"remove membership")
    deny(band(second,"read",band=b),"removed member cannot read")
    deny(band(second,"accept",token=expired["token"]),"expired standing invitation")
    again=expect(band(first,"invite",band=b),200,"fresh invitation")
    expect(band(second,"accept",token=again["token"]),200,"explicit rejoin")
    expect(band(second,"leave",band=b),200,"member may leave")
    deny(band(second,"read",band=b),"former member denied")
    expect(band(first,"archive",band=b),200,"owner archive")
    deny(band(first,"read",band=b),"archived Band unavailable")
    check(expect(band(first,"list"),200,"no active bands")["bands"]==[],"Archived band listed")
    check(sql("select count(*) from neim.band_memberships where ended_at is null")=="0","Active membership residue")
    print("PASS: genuine signed standing Band create/invite/accept/leave/remove/archive and isolation",flush=True)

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
        sql((BASE/"postconditions.sql").read_text())
    else:
        check(sql("select count(*) from reality.auth_person_bindings")=="0","Require schema-only canonical binding store")
    check(sql("select count(*) from neim.musician_self_grants")=="0" and sql("select count(*) from neim.musician_snapshots")=="0","Require empty fictional grant/snapshot store")
    for client,name in [(CLIENT,"Neim scope fixture"),(v1.OTHER,"Wrong scope client")]:
        sql(f"""insert into auth.oauth_clients(id,registration_type,client_type,token_endpoint_auth_method,redirect_uris,grant_types,client_name,client_secret_hash)
        values('{client}','manual','public','none','{v1.CALLBACK}','authorization_code,refresh_token','{name}','');""")
    people=[]
    for name in ["one","two","three"]:
        uid,pw=v1.password("scope-"+name);person=str(uuid.uuid4())
        sql(f"""insert into reality.entities(id,stable_key,display_name,entity_kind,identity_state) values('{person}','neim-scope-{name}','Fictional scope {name}','person','canonical');
        insert into reality.auth_person_bindings(auth_user_id,person_entity_id,binding_state,binding_basis) values('{uid}','{person}','active','{{"cloneFixture":true}}');""")
        if clone:check(sql(f"select count(*) from personal.atlases where person_entity_id='{person}'")=="1","Native Atlas binding trigger missing")
        people.append((person,uid,pw))
    for person,_,_ in people[:2]:sql(f"insert into neim.musician_self_grants(person_entity_id) values('{person}');")
    sql("notify pgrst, 'reload schema';")
    first,c1=v1.oauth(people[0][2],CLIENT)
    deny(band(first,"list"),"exact installed production issuer denies local token")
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
    print("PASS: genuine signed OAuth standing Band (local issuer restored; "+("canonical Person schema" if clone else "synthetic Person schema")+")",flush=True)
if __name__=="__main__":main()
