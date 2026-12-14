#!/usr/bin/env python3
"""Actual local OAuth self presence proof using the admitted v1 Auth harness.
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

PRESENCE="neim_musician_self_presence_v1"
def exercise(people,first,c1):
    second,_=v1.oauth(people[1][2],CLIENT)
    ungranted,_=v1.oauth(people[2][2],CLIENT)
    wrong,_=v1.oauth(people[0][2],v1.OTHER)
    for token,name in [(first,"one"),(second,"two")]:
        p=expect(rpc(PRESENCE,{},token),200,"verified self presence")
        scope=expect(rpc(READ,{},token),200,"self continuity")["scope"]
        check(p=={"scope":scope,"displayName":"Fictional scope "+name},"Wrong canonical name/scope or extra fields")
    deny(rpc(PRESENCE,{},None),"anonymous")
    deny(rpc(PRESENCE,{},ungranted),"ungranted signed Person")
    deny(rpc(PRESENCE,{},wrong),"wrong signed client")
    deny(rpc(PRESENCE,{},people[0][2]),"signed password session")
    expect(rpc(PRESENCE,{"p_person_id":people[1][0]},first),404,"no caller-selected Person")
    p0=people[0][0]
    sql(f"update neim.musician_self_grants set revoked_at=now() where person_entity_id='{p0}'")
    deny(rpc(PRESENCE,{},first),"revoked grant")
    sql(f"update neim.musician_self_grants set revoked_at=null,granted_at=now() where person_entity_id='{p0}'")
    check(expect(rpc(PRESENCE,{},first),200,"regrant")["scope"]==expect(rpc(READ,{},first),200,"regrant scope")["scope"],"Presence not bound to current grant")
    sql(f"delete from auth.sessions where id='{uuid.UUID(c1['session_id'])}'")
    deny(rpc(PRESENCE,{},first),"revoked genuine session")
    print("PASS canonical self presence and negative authority",flush=True)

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
        sql((BASE.parent/"shared_neim_continuity_v2"/"candidate.sql").read_text())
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
    deny(rpc(PRESENCE,{},first),"exact installed production issuer denies local token")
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
    print("PASS: genuine signed OAuth self presence (local issuer restored; "+("canonical Person schema" if clone else "synthetic Person schema")+")",flush=True)
if __name__=="__main__":main()
