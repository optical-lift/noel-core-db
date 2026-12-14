#!/usr/bin/env python3
"""Actual local OAuth scope continuity proof using the admitted v1 Auth harness.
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

def exercise(people,first,c1):
    second,c2=v1.oauth(people[1][2],CLIENT)
    ungranted,_=v1.oauth(people[2][2],CLIENT)
    wrong,_=v1.oauth(people[0][2],v1.OTHER)
    a=expect(rpc(READ,{},first),200,"initial scope")
    b=expect(rpc(READ,{},second),200,"other Person scope")
    check(a["scope"]!=b["scope"] and a["snapshot"]==b["snapshot"]==EMPTY,"Person isolation")
    check({k:v for k,v in a.items() if k!="scope"}==expect(rpc(v1.READ,{},first),200,"v1 compatibility"),"v1 read changed")
    saved=expect(mutate(first,a["scope"],a["revision"]),200,"scope-bound save")
    check(saved["scope"]==a["scope"] and saved["revision"]!=a["revision"] and saved["snapshot"]==PAYLOAD,"Stable grant / new revision")
    scope_denial(mutate(second,a["scope"],b["revision"]),"wrong Person scope even with current target revision")
    expect(mutate(first,a["scope"],a["revision"]),409,"stale revision")
    check(expect(rpc(READ,{},second),200,"other record unchanged")==b,"Other Person record changed")
    deny(rpc(READ,{},ungranted),"ungranted signed OAuth Person")
    deny(rpc(READ,{},wrong),"wrong signed OAuth client")
    deny(rpc(READ,{},people[0][2]),"signed password session")
    deny(rpc(READ,{},None),"anonymous")
    device,cd=v1.oauth(people[0][2],CLIENT)
    check(cd["session_id"]!=c1["session_id"],"Distinct actual OAuth session")
    check(expect(rpc(READ,{},device),200,"same grant new OAuth session")==saved,"Scope changed on reauthentication")
    print("PASS stable opaque grant across genuine OAuth sessions",flush=True)
    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
        jobs=[pool.submit(mutate,t,a["scope"],saved["revision"]) for t in [first,device]]
        codes=sorted(j.result()[0] for j in jobs)
    check(codes==[200,409],"Two concurrent CAS writes did not produce one conflict")
    sql(f"delete from auth.sessions where id='{uuid.UUID(cd['session_id'])}'")
    deny(rpc(READ,{},device),"revoked genuine session")
    # Revoke/regrant on the original Person. The trigger must rotate scope without changing saved snapshot.
    p0=people[0][0]
    sql(f"update neim.musician_self_grants set revoked_at=now() where person_entity_id='{p0}'")
    deny(rpc(READ,{},first),"revoked musician grant")
    sql(f"update neim.musician_self_grants set revoked_at=null,granted_at=now() where person_entity_id='{p0}'")
    regrant=expect(rpc(READ,{},first),200,"regrant")
    check(regrant["scope"]!=a["scope"] and regrant["snapshot"]==PAYLOAD,"Regrant scope not rotated or saved data lost")
    scope_denial(mutate(first,a["scope"],regrant["revision"]),"old scope after regrant with current revision")
    # Rebind exactly the SAME verified OAuth user/session to a different canonical Person.
    # Use real binding retirement/insert and native trigger in canonical clone; no JWT fabrication.
    p2=people[2][0];uid0=people[0][1]
    sql(f"""update reality.auth_person_bindings set binding_state='retired',retired_at=now() where auth_user_id='{uid0}' and binding_state='active';
    update reality.auth_person_bindings set binding_state='retired',retired_at=now() where person_entity_id='{p2}' and binding_state='active';
    insert into reality.auth_person_bindings(auth_user_id,person_entity_id,binding_state,binding_basis) values('{uid0}','{p2}','active','{{"cloneFixture":true}}');
    insert into neim.musician_self_grants(person_entity_id) values('{p2}');""")
    rebound=expect(rpc(READ,{},first),200,"same session rebound")
    check(rebound["scope"]!=regrant["scope"] and rebound["snapshot"]==EMPTY,"Canonical rebind inherited former Person data")
    scope_denial(mutate(first,regrant["scope"],rebound["revision"]),"old scope after same-session canonical rebind")
    check(expect(rpc(READ,{},first),200,"rebound unchanged")==rebound,"Rebound draft was overwritten")
    deny(rpc(READ,{},ungranted),"retired prior canonical binding")
    check(sql(f"select snapshot::text from neim.musician_snapshots where person_entity_id='{p0}'")!="","Former Person snapshot lost")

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
    deny(rpc(READ,{},first),"exact installed production issuer denies local token")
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
    print("PASS: genuine signed OAuth grant continuity v2 (local issuer restored; "+("canonical Person schema" if clone else "synthetic Person schema")+")",flush=True)
if __name__=="__main__":main()
