#!/usr/bin/env python3
"""Real GoTrue/PostgREST witness for a freshly restored disposable PG17 clone.

Uses existing canonical Person binding and Titus account/university RPCs. No
mock claims, remote connections, production data, or fabricated memberships.
Run only after candidate SQL and postconditions in the approved local clone.
"""
import argparse
import concurrent.futures
import importlib.util
import json
import os
from pathlib import Path
import re
import sys
import uuid

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
spec = importlib.util.spec_from_file_location("local_auth", ROOT / "scripts/validate-atlas-c1-signed-http.py")
auth = importlib.util.module_from_spec(spec)
spec.loader.exec_module(auth)
spec = importlib.util.spec_from_file_location("foundation", ROOT / "scripts/prepare-radio-signed-fixture-foundation.py")
foundation = importlib.util.module_from_spec(spec)
spec.loader.exec_module(foundation)
check = auth.check
PREFIX = "titus_institutional_presence_"
ROLES = ("founder", "editor", "outsider", "unestablished")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--db-url", required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    check(not any(os.getenv(k) for k in foundation.probe.HOSTED), "hosted credentials forbidden")
    check(re.fullmatch(r"postgresql://postgres:postgres@127[.]0[.]0[.]1:[0-9]+/postgres", args.db_url),
          "disposable loopback database required")
    sql = lambda q: foundation.local_sql(args.db_url, q)
    check(sql("select current_setting('server_version_num')::int/10000") == "17", "PG17 required")
    # This also prevents reusing a populated clone or stale signed fixtures.
    check(sql("select not exists(select 1 from auth.users) and not exists(select 1 from reality.entities) and "
              "not exists(select 1 from titus.personal_places_v1) and not exists(select 1 from titus.institutional_presence_v1)") == "t",
          "fresh empty disposable clone required")
    api, key = auth.local_status()
    check(re.fullmatch(r"http://(?:127[.]0[.]0[.]1|localhost):[0-9]+", api), "loopback API required")
    actors = {}
    statements = ["BEGIN;"]
    for n, role in enumerate(ROLES, 1):
        user, person, principal = (f"f9b00000-0000-4000-8000-{i:012d}" for i in (n, n+100, n+200))
        actors[role] = dict(user=user, person=person)
        name = "presence-" + role
        email = "atlas-c1-" + name + "@example.invalid"
        statements.append(f"""
INSERT INTO auth.users(id,aud,role,created_at,updated_at,is_anonymous,instance_id,email,
 encrypted_password,email_confirmed_at,confirmation_token,recovery_token,email_change,email_change_token_new,
 email_change_token_current,phone_change,phone_change_token,reauthentication_token,raw_app_meta_data,raw_user_meta_data)
 VALUES('{user}','authenticated','authenticated',now(),now(),false,'00000000-0000-0000-0000-000000000000',
 '{email}',extensions.crypt('{auth.PASSWORD}',extensions.gen_salt('bf')),now(),'','','','','','','','',
 '{{"provider":"email","providers":["email"]}}','{{}}');
INSERT INTO auth.identities(id,provider_id,user_id,identity_data,provider,created_at,updated_at)
 VALUES(gen_random_uuid(),'{email}','{user}',jsonb_build_object('sub','{user}','email','{email}'),'email',now(),now());
INSERT INTO reality.entities(id,stable_key,entity_kind,display_name,identity_state)
 VALUES('{person}','{name}','person','Fictional {name}','canonical');
INSERT INTO reality.auth_person_bindings(auth_user_id,person_entity_id,binding_state,binding_basis)
 VALUES('{user}','{person}','active','{{"cloneFixture":true}}');
INSERT INTO atlas.people(id,display_name,status) VALUES('{person}','Fictional {name}','active');
INSERT INTO atlas.person_auth_credentials(person_id,credential_kind,auth_user_id,status,provenance)
 VALUES('{person}','supabase_auth_user','{user}','active','{{"cloneFixture":true}}');
INSERT INTO atlas.principals(id,user_id,person_id,stable_key,name,status)
 VALUES('{principal}','{user}','{person}','{name}-principal','Fictional {name}','active');
""")
    sql("\n".join(statements + ["NOTIFY pgrst,'reload schema';", "COMMIT;"]))
    sessions, tokens = set(), {}
    for role in ROLES:
        token, claims = auth.sign_in(api, key, "presence-" + role)
        session = str(uuid.UUID(claims["session_id"]))
        user = actors[role]["user"]
        check(claims["sub"] == user and session not in sessions, "distinct native signed session")
        check(sql(f"select count(*) from auth.sessions where id='{session}' and user_id='{user}'") == "1",
              "native session not persisted")
        sessions.add(session)
        tokens[role] = token

    def rpc(role, name, body=None, denial=None, anonymous_denial=False):
        status, result = auth.rpc(api, key, name, body or {}, tokens.get(role))
        if denial:
            check(status >= 400 and isinstance(result, dict) and result.get("code") == denial,
                  f"{name} expected {denial}; got HTTP {status}")
        elif anonymous_denial:
            check(status in (401, 403, 404) and isinstance(result, dict) and
                  result.get("code") in ("42501", "PGRST202"), f"{name}: anonymous denial not established")
        else:
            check(status == 200, f"{name} failed HTTP {status}")
        return result

    def presence(role, name, body, **kwargs):
        return rpc(role, PREFIX + name + "_api_v1", body, **kwargs)

    for role in ROLES[:3]:
        account = rpc(role, "titus_establish_personal_account_self_api_v1")
        check(account["personId"] == actors[role]["person"] and account["established"] is True,
              "wrong canonical account")
    def new_place(role):
        return str(uuid.UUID(rpc(role, "titus_establish_university_self_api_v1",
            {"p_title":"Fictional University", "p_request_id":str(uuid.uuid4())})["placeId"]))
    place, foreign = new_place("founder"), new_place("outsider")
    slug = "fictional-signed-presence"
    target = {"p_place_id": place}
    public = {"p_slug": slug}
    content = {"intro":"Approved fictional intro","contact":"","study":"Fictional workload","prospectusUrl":"",
               "modules":[{"title":"First module","description":"Approved fictional overview"}]}
    def save_args(revision, operation="save", body=content, pid=place, address=slug):
        return dict(p_place_id=pid,p_slug=address,p_expected_revision=revision,p_content=body,p_operation=operation)
    def grant(role, recipient, allowed=True, **kwargs):
        return presence(role,"editor_self",{**target,"p_editor_person_id":actors[recipient]["person"],"p_allowed":allowed},**kwargs)
    def read():
        return presence(None,"public",public)
    check(presence("founder","self",target)["revision"] == 0 and read() is None, "blank institution must not publicize")
    check(presence("founder","save_self",save_args(0))["visible"] is False and read() is None, "private save")
    check(presence("outsider","self",target) is None, "outsider draft read")
    presence("outsider","save_self",save_args(1),denial="42501")
    grant("founder","unestablished",denial="42501")
    check(grant("founder","editor") is True, "scoped grant")
    check(presence("editor","self",public)["role"] == "editor", "same signed slug")
    presence("editor","save_self",save_args(1,"activate"),denial="42501")
    grant("editor","outsider",denial="42501")
    presence("editor","save_self",save_args(0,pid=foreign,address="foreign-place"),denial="42501")
    check(presence("founder","save_self",save_args(1,"activate"))["visible"] is True, "explicit activation")
    projected = read()
    check(set(projected) == {"contractVersion","slug","title","revision","visible","content"} and
          projected["content"] == content and projected["revision"] == 2, "public allowlist")
    edited = {**content, "intro":"Approved fictional editor revision"}
    check(presence("editor","save_self",save_args(2,body=edited))["revision"] == 3 and read()["content"] == edited,
          "public save immediately visible")
    # Two independent signed actors contend on the same expected revision.
    def contend(role):
        status, result = auth.rpc(api,key,PREFIX+"save_self_api_v1",
                                 save_args(3,body={**edited,"intro":"Fictional concurrent "+role}),tokens[role])
        return status, result
    with concurrent.futures.ThreadPoolExecutor(max_workers=2) as pool:
        results = list(pool.map(contend, ("founder","editor")))
    check(sorted(status for status,_ in results) == [200,409] and
          all(result.get("code") == "23505" for status,result in results if status == 409) and
          read()["revision"] == 4, "one concurrent save must succeed")
    presence("editor","save_self",save_args(4,"withdraw"),denial="42501")
    presence("editor","save_self",save_args(4,body={**content,"studentRecords":[]}),denial="22023")
    check(grant("founder","editor",False) is True, "revocation")
    check(presence("editor","self",target) is None, "revoked self reader")
    presence("editor","save_self",save_args(4),denial="42501")
    presence(None,"self",target,anonymous_denial=True)
    presence(None,"save_self",save_args(4),anonymous_denial=True)
    check(presence("founder","save_self",save_args(4,"withdraw"))["visible"] is False and read() is None,
          "withdrawal hides public source")
    check(sql(f"select count(*) from titus.institutional_presence_revisions_v1 where place_id='{place}'") == "5",
          "append-only history")
    args.output.write_text(json.dumps({"contract":"titus_institutional_presence_signed_witness_v1",
        "result":"pass","signedActors":4,"localOnly":True,"publicProjection":True,"editorRevocation":True,
        "concurrentSave":True,"withdrawal":True,"productionPublication":False},indent=2)+"\n")
    print("PASS: independent signed GoTrue/PostgREST institutional publication, scope, concurrent saves and revocation")

if __name__ == "__main__":
    main()
