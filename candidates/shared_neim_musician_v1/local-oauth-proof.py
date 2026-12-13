#!/usr/bin/env python3
"""Fresh, disposable LOCAL Supabase OAuth + PostgREST rehearsal, never hosted.
No fabricated JWTs, no modifying Auth sessions to grant OAuth client identity.
The sole local overlay changes the issuer literal, only after exact-source denial.
"""
import argparse, base64, concurrent.futures, hashlib, json, os, re, secrets, subprocess, sys, urllib.error, urllib.parse, urllib.request, uuid
from pathlib import Path

CLIENT = "46736096-d646-4936-85c6-d42319de4589"
OTHER = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa"
PRODUCTION_ISSUER = "https://zirqkouammpwxlqfbsvf.supabase.co/auth/v1"
CALLBACK = "http://127.0.0.1:3000/neim-callback"
READ = "neim_musician_self_read_v1"
WRITE = "neim_musician_self_compare_and_set_v1"
EMPTY = {"version":1,"instrument":None,"instruments":{},"practiceMarks":[]}
PASSWORD = secrets.token_urlsafe(30)+"!aA1"
BASE = Path(__file__).resolve().parent

def check(v, message):
    if not v: raise AssertionError(message)

def local_status(expected_db=None):
    result = subprocess.run(["supabase","status","-o","env"],capture_output=True,text=True,check=True)
    values = dict((k.strip(),v.strip().strip('"')) for line in result.stdout.splitlines() if "=" in line for k,v in [line.split("=",1)])
    api, db = values["API_URL"], values["DB_URL"]
    u = urllib.parse.urlparse(api)
    check(u.scheme=="http" and u.hostname=="127.0.0.1" and u.port==54321,"Not isolated local API")
    check(re.fullmatch(r"postgres(?:ql)?://[^@]+@127\.0\.0\.1:[0-9]+/postgres",db),"Not isolated local database")
    if expected_db is None:
        check(urllib.parse.urlparse(db).port==54322,"Unexpected ordinary rehearsal database port")
    else:
        check(db.replace("postgresql://","postgres://",1)==expected_db.replace("postgresql://","postgres://",1) and 38000<=urllib.parse.urlparse(db).port<=60999,"Not the exact canonical disposable clone DB")
    return api.rstrip("/"),db,values["ANON_KEY"],values["SERVICE_ROLE_KEY"]

class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self,*args,**kwargs): return None
OPENER=urllib.request.build_opener(NoRedirect())

def request(path,method="GET",body=None,token=None,form=False,admin=False):
    check(path.startswith("/") and not path.startswith("//"),"Relative local API path required")
    headers={"apikey": SERVICE if admin else ANON, "Accept":"application/json"}
    if admin: headers["Authorization"]="Bearer "+SERVICE
    elif token: headers["Authorization"]="Bearer "+token
    data=None
    if body is not None:
        headers["Content-Type"]="application/x-www-form-urlencoded" if form else "application/json"
        data=(urllib.parse.urlencode(body) if form else json.dumps(body)).encode()
    req=urllib.request.Request(API+path,data=data,headers=headers,method=method)
    try: response=OPENER.open(req,timeout=25)
    except urllib.error.HTTPError as exc: response=exc
    with response as r:
        raw=r.read()
        try: obj=json.loads(raw)
        except (ValueError,UnicodeDecodeError): obj=None
        return r.code,obj,r.headers.get("Location")

def expect(reply,status,label):
    code,obj,_=reply
    check(code==status,f"{label}: expected {status}, got {code} ({obj.get('code',obj.get('error','')) if isinstance(obj,dict) else 'non-json'})")
    return obj

def sql(stmt):
    p=subprocess.run(["psql",DB,"-X","-Atq","-v","ON_ERROR_STOP=1"],input=stmt,text=True,capture_output=True)
    check(p.returncode==0,"Local SQL failed: "+p.stderr[:1000])
    return p.stdout.strip()

def claim(token):
    b=token.split(".")[1]
    return json.loads(base64.urlsafe_b64decode(b+"="*(-len(b)%4)))

def password(name):
    email=f"neim-{name}@example.invalid"
    user=expect(request("/auth/v1/admin/users","POST",{"email":email,"password":PASSWORD,"email_confirm":True},admin=True),200,"fixture account")
    uid=str(uuid.UUID(user["id"]))
    signed=expect(request("/auth/v1/token?grant_type=password","POST",{"email":email,"password":PASSWORD}),200,"password sign-in")
    token=signed["access_token"]; c=claim(token)
    check(c["sub"]==uid and c.get("session_id"),"Fixture signed session absent")
    return uid,token

def authorization_path(values):
    check(isinstance(values,list) and len(values)==1,"Exactly one authorization identifier required")
    value=values[0]
    check(isinstance(value,str) and 1<=len(value)<=512 and re.fullmatch(r"[A-Za-z0-9_-]+",value),"Invalid opaque authorization identifier")
    return urllib.parse.quote(value,safe="")

def oauth(user_token,client):
    verifier=secrets.token_urlsafe(48)
    state=secrets.token_urlsafe(32)
    challenge=base64.urlsafe_b64encode(hashlib.sha256(verifier.encode()).digest()).decode().rstrip("=")
    query=urllib.parse.urlencode({"response_type":"code","client_id":client,"redirect_uri":CALLBACK,"scope":"openid","state":state,"code_challenge":challenge,"code_challenge_method":"S256"})
    code,obj,location=request("/auth/v1/oauth/authorize?"+query)
    check(code in (302,303) and bool(location),f"OAuth authorize HTTP {code}")
    loc=urllib.parse.urlparse(location)
    check(loc.scheme=="http" and loc.hostname=="127.0.0.1" and loc.port==3000,"Consent redirect not local")
    args=urllib.parse.parse_qs(loc.query)
    if "authorization_id" in args:
        # Auth authorization_id is an opaque string, not the UUID of a session or user.
        authorization_id=authorization_path(args["authorization_id"])
        detail=expect(request("/auth/v1/oauth/authorizations/"+authorization_id,token=user_token),200,"consent details")
        # Previously granted consent can return a redirect immediately.
        redirect=detail.get("redirect_url")
        if not redirect:
            check(detail.get("client",{}).get("id")==client,"Consent client mismatch")
            redirect=expect(request("/auth/v1/oauth/authorizations/"+authorization_id+"/consent","POST",{"action":"approve"},token=user_token),200,"fictional consent")["redirect_url"]
    else:
        redirect=location
    target=urllib.parse.urlparse(redirect)
    check(target._replace(query="",fragment="").geturl()==CALLBACK,"Wrong callback")
    q=urllib.parse.parse_qs(target.query)
    check(q.get("state")==[state] and len(q.get("code",[]))==1,"Invalid callback state/code")
    form={"grant_type":"authorization_code","client_id":client,"redirect_uri":CALLBACK,"code":q["code"][0],"code_verifier":verifier}
    tokens=expect(request("/auth/v1/oauth/token","POST",form,form=True),200,"PKCE exchange")
    token=tokens["access_token"]; c=claim(token)
    check(c["sub"]==claim(user_token)["sub"] and c.get("client_id")==client and c.get("session_id"),"Issuer-minted OAuth claims missing")
    uid=str(uuid.UUID(c["sub"])); sid=str(uuid.UUID(c["session_id"]))
    check(sql(f"select count(*) from auth.sessions where id='{sid}' and user_id='{uid}' and oauth_client_id='{client}'")=="1","Actual OAuth session not bound to registered client")
    return token,c

def rpc(name,body,token=None):
    return request("/rest/v1/rpc/"+name,"POST",body,token=token)
def deny(reply,label):
    code,obj,_=reply
    check(code in (401,403) and isinstance(obj,dict) and obj.get("code")=="42501",f"{label}: expected SQL denial, HTTP {code}")
    print("PASS",label,flush=True)

def main():
    global API,DB,ANON,SERVICE
    parser=argparse.ArgumentParser()
    parser.add_argument("--clone-db-url")
    args=parser.parse_args()
    clone=args.clone_db_url is not None
    API,DB,ANON,SERVICE=local_status(args.clone_db_url)
    check(sql("select count(*) from auth.users")=="0","Require fresh isolated Auth store")
    # The ordinary rehearsal uses a minimal production-shaped Person fixture.
    # The canonical clone uses real reality tables and their native triggers.
    if not clone:
        sql("""create schema reality;
        create table reality.entities(id uuid primary key,stable_key text unique,display_name text,entity_kind text,identity_state text);
        create table reality.auth_person_bindings(id uuid primary key default gen_random_uuid(),auth_user_id uuid,person_entity_id uuid,binding_state text,retired_at timestamptz,binding_basis jsonb);
        """)
    else:
        check(sql("select count(*) from reality.auth_person_bindings")=="0","Require schema-only Person binding clone")
        check(sql("select count(*) from neim.musician_self_grants")=="0" and sql("select count(*) from neim.musician_snapshots")=="0","Require freshly installed empty Neim clone")
    for client,name in [(CLIENT,"Neim fixture"),(OTHER,"Wrong client fixture")]:
        sql(f"""insert into auth.oauth_clients(id,registration_type,client_type,token_endpoint_auth_method,redirect_uris,grant_types,client_name,client_secret_hash)
        values('{client}','manual','public','none','{CALLBACK}','authorization_code,refresh_token','{name}','');""")
    people=[]
    for name in ["one","two","ungranted"]:
        uid,pw=password(name); person=str(uuid.uuid4())
        sql(f"""insert into reality.entities(id,stable_key,display_name,entity_kind,identity_state) values('{person}','neim-clone-{name}','Fictional Neim {name}','person','canonical');
        insert into reality.auth_person_bindings(auth_user_id,person_entity_id,binding_state,binding_basis) values('{uid}','{person}','active','{{"cloneFixture":true}}');""")
        if clone:
            check(sql(f"select count(*) from personal.atlases where person_entity_id='{person}'")=="1","Native personal Atlas binding trigger did not run")
        people.append((person,pw))
    # First apply the exact production candidate, with no overlay.
    source=(BASE/"candidate.sql").read_text()
    check(source.count(PRODUCTION_ISSUER)==1,"Unexpected issuer source shape")
    if not clone: sql(source)
    sql("notify pgrst, 'reload schema';")
    for person,_ in people[:2]:
        sql(f"insert into neim.musician_self_grants(person_entity_id) values('{person}');")
    first,c1=oauth(people[0][1],CLIENT)
    check(c1.get("iss")==API+"/auth/v1","Unexpected local signed issuer")
    deny(rpc(READ,{},first),"exact production candidate refuses local issuer")
    # Strict one-literal substitution on local helper ONLY; preserve exact production file.
    # Replacing the function in the disposable DB is explicit test adaptation, not release source.
    start=source.index("create function neim.current_person_v1()")
    end=source.index("create function neim.normalize_snapshot_v1",start)
    helper=source[start:end]
    check(helper.count(PRODUCTION_ISSUER)==1,"Issuer overlay must change exactly one literal")
    exact=helper.replace("create function ","create or replace function ",1)
    before=sql("select md5(prosrc) from pg_proc where oid='neim.current_person_v1()'::regprocedure;")
    body=helper.split("as $fn$",1)[1].rsplit("$fn$",1)[0]
    check(before==hashlib.md5(body.encode()).hexdigest(),"Installed helper differs from exact candidate")
    local=exact.replace(PRODUCTION_ISSUER,API+"/auth/v1")
    sql(local)
    try:
        exercise(people,first,c1)
    finally:
        sql(exact)
        check(sql("select md5(prosrc) from pg_proc where oid='neim.current_person_v1()'::regprocedure;")==before,"Exact issuer helper not restored")
    print("PASS: actual local OAuth PKCE, genuine Auth JWT and PostgREST self-only CAS (local issuer overlay restored; "+("canonical Person schema" if clone else "synthetic Person schema")+")",flush=True)

def exercise(people,first,c1):
    second,c2=oauth(people[1][1],CLIENT)
    ungranted,_=oauth(people[2][1],CLIENT)
    wrong,_=oauth(people[0][1],OTHER)
    a=expect(rpc(READ,{},first),200,"first OAuth musician read")
    b=expect(rpc(READ,{},second),200,"second OAuth musician read")
    check(a["snapshot"]==b["snapshot"]==EMPTY and a["revision"]!=b["revision"],"Initial records not separate")
    payload={"version":1,"instrument":"Piano","instruments":{"Piano":{"part":"both","guide":True,"speed":0.7}},"practiceMarks":["silent:2:0"]}
    saved=expect(rpc(WRITE,{"p_expected_revision":a["revision"],"p_snapshot":payload},first),200,"first OAuth musician write")
    check(saved["snapshot"]==payload and saved["revision"]!=a["revision"],"Saved state incorrect")
    check(expect(rpc(READ,{},second),200,"other read")==b,"Cross-person record leak")
    expect(rpc(WRITE,{"p_expected_revision":saved["revision"],"p_snapshot":payload},second),409,"cross-person revision")
    expect(rpc(WRITE,{"p_expected_revision":a["revision"],"p_snapshot":payload},first),409,"stale replay")
    deny(rpc(READ,{},ungranted),"ungranted OAuth musician")
    deny(rpc(READ,{},wrong),"genuinely signed other OAuth client")
    deny(rpc(READ,{},people[0][1]),"genuinely signed password session")
    deny(rpc(READ,{},None),"anonymous")
    # Genuine second OAuth session for same Person; race using one revision.
    other_device,cd=oauth(people[0][1],CLIENT)
    check(cd["session_id"]!=c1["session_id"],"Distinct OAuth session required")
    body={"p_expected_revision":saved["revision"],"p_snapshot":payload}
    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
        jobs=[pool.submit(rpc,WRITE,body,t) for t in [first,other_device]]
        codes=sorted(j.result()[0] for j in jobs)
    check(codes==[200,409],f"Competing HTTP writes: {codes}")
    # Retire the actual canonical binding, not a JWT claim. Both identities remain separate.
    retired,_=oauth(people[1][1],CLIENT)
    sql(f"update reality.auth_person_bindings set binding_state='retired', retired_at=now() where person_entity_id='{people[1][0]}'")
    deny(rpc(READ,{},retired),"retired canonical Person binding")
    # Denial after grant revocation and real local session deletion.
    sql(f"delete from auth.sessions where id='{uuid.UUID(cd['session_id'])}'")
    deny(rpc(READ,{},other_device),"revoked signed session")
    check(expect(rpc(READ,{},first),200,"other session remains active")["snapshot"]==payload,"Session revocation leaked across active sessions")
    sql(f"update neim.musician_self_grants set revoked_at=now() where person_entity_id='{people[0][0]}'")
    deny(rpc(READ,{},first),"revoked self-access grant")

if __name__=="__main__": main()
