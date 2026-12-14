#!/usr/bin/env python3
"""Disposable-only Radio fixture foundation; no artifact admissions or publication.
The subsequent native media builder consumes this packet and adds actual
callback receipts. Never pass this incomplete packet to the circulation test.
"""
import argparse
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import re
import subprocess

ROOT = Path(__file__).resolve().parents[1]
PROBE = ROOT / "scripts/validate-radio-publication-signed-http.py"
spec = importlib.util.spec_from_file_location("radio_probe", PROBE)
probe = importlib.util.module_from_spec(spec)
spec.loader.exec_module(probe)
require = probe.require

def fid(n):
    return f"f9a00000-0000-4000-8000-{n:012d}"

def local_sql(db, statement):
    require(re.fullmatch(r"postgresql://postgres:postgres@127[.]0[.]0[.]1:[0-9]+/postgres", db),
            "job-owned disposable loopback only")
    env = {k:v for k,v in os.environ.items() if not k.startswith("PG")}
    env.update(PGSSLMODE="disable", PGGSSENCMODE="disable", PGPASSFILE="/dev/null")
    result = subprocess.run(["psql", db, "-XAtq", "-v", "ON_ERROR_STOP=1",
                             "-v", "VERBOSITY=sqlstate", "-f", "-"],
                             input=statement, text=True, capture_output=True, env=env, timeout=60)
    if result.returncode:
        error = re.search(r"psql:<stdin>:(\d+): ERROR:\s*([A-Z0-9]{5})", result.stderr)
        raise RuntimeError("Radio fixture SQL failed" + (" line=" + error[1] + " state=" + error[2] if error else ""))
    return result.stdout.strip()

def build_sql(password):
    # SQL inputs here are fixed fictional fixture literals only.
    require(re.fullmatch(r"[A-Za-z0-9!-]{20,100}", password), "fixed local fixture password shape")
    statements = ["BEGIN;", """
DO $guard$
BEGIN
 IF current_setting('server_version_num')::int/10000 <> 17
 OR EXISTS(SELECT 1 FROM auth.users)
 OR EXISTS(SELECT 1 FROM reality.entities)
 OR EXISTS(SELECT 1 FROM ledger.ledgers)
 OR EXISTS(SELECT 1 FROM wnph.historical_works)
 OR EXISTS(SELECT 1 FROM transcript_core.productions)
 OR EXISTS(SELECT 1 FROM titus.institution_account_invitations_v1)
 OR EXISTS(SELECT 1 FROM titus.institution_account_admissions_v1)
 OR EXISTS(SELECT 1 FROM titus.radio_stations_v1)
 OR EXISTS(SELECT 1 FROM titus.library_memberships_v1)
 OR EXISTS(SELECT 1 FROM titus.radio_subscriptions_v1)
 OR EXISTS(SELECT 1 FROM titus.radio_distribution_rights_v1)
 OR EXISTS(SELECT 1 FROM titus.radio_verified_artifact_admissions_v1)
 OR EXISTS(SELECT 1 FROM titus.radio_publication_staging_v1)
 OR EXISTS(SELECT 1 FROM titus.radio_publication_receipts_v1)
 THEN RAISE EXCEPTION 'fresh disposable Radio schema clone required'; END IF;
END $guard$;
"""]
    actors = {}
    for n, role in enumerate(probe.ROLES, 1):
        user, person, principal = fid(n), fid(n+100), fid(n+200)
        name = "radio-" + role
        email = "atlas-c1-" + name + "@example.invalid"
        actors[role] = dict(authUserId=user, personId=person)
        statements.append(f"""
INSERT INTO auth.users(id,aud,role,created_at,updated_at,is_anonymous,instance_id,email,
 encrypted_password,email_confirmed_at,confirmation_token,recovery_token,email_change,email_change_token_new,
 email_change_token_current,phone_change,phone_change_token,reauthentication_token,raw_app_meta_data,raw_user_meta_data)
 VALUES('{user}','authenticated','authenticated',now(),now(),false,'00000000-0000-0000-0000-000000000000',
 '{email}',extensions.crypt('{password}',extensions.gen_salt('bf')),now(),'','','','','','','','',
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
    ledgers = {}
    for n, role in enumerate(probe.ROLES[:2], 1):
        entity, ledger, case = fid(300+n), fid(400+n), fid(500+n)
        person = actors[role]["personId"]
        ledgers[role] = ledger
        statements.append(f"""
INSERT INTO reality.entities(id,stable_key,entity_kind,display_name,identity_state)
 VALUES('{entity}','radio-institution-{n}','organization','Fictional Radio institution {n}','canonical');
INSERT INTO ledger.onboarding_cases(id,subject_entity_id,requested_by_person_entity_id,practitioner_person_entity_id,
 desired_ledger_name,onboarding_state,onboarding_basis)
 VALUES('{case}','{entity}','{person}','{person}','Fictional Radio Ledger {n}','ready_to_activate','{{"cloneFixture":true}}');
INSERT INTO ledger.ledgers(id,subject_entity_id,onboarding_case_id,stable_key,name,ledger_state)
 VALUES('{ledger}','{entity}','{case}','radio-ledger-{n}','Fictional Radio Ledger {n}','active');
-- Only a fictional manager responsibility is seeded. Native signed invitation
-- and acceptance below create the institution admission original.
INSERT INTO reality.responsibility_relations(carrier_person_entity_id,responsibility_key,title,relation_state,
 jurisdiction_kind,jurisdiction_entity_id,scope,permitted_operations,establishment_kind,establishment_basis)
 VALUES('{actors[probe.ROLES[2-n]]["personId"]}','titus_institution_account_management',
 'Fictional invitation-only manager','active','entity','{entity}',
 jsonb_build_object('ledgerId','{ledger}'),ARRAY['invite'],'clone_validation_fixture','{{"cloneFixture":true}}');
INSERT INTO reality.responsibility_relations(carrier_person_entity_id,responsibility_key,title,relation_state,
 jurisdiction_kind,jurisdiction_entity_id,scope,permitted_operations,establishment_kind,establishment_basis)
 VALUES
 ('{person}','institution_publication_management','Fictional publication operator','active','entity','{entity}',
 jsonb_build_object('ledgerId','{ledger}'),ARRAY['establish_station','establish_program','offer_subscription',
 'stage_edition','publish_edition','bind_production_source'],'clone_validation_fixture','{{"cloneFixture":true}}'),
 ('{person}','institution_distribution_rights_management','Fictional rights operator','active','entity','{entity}',
 jsonb_build_object('ledgerId','{ledger}'),ARRAY['admit_distribution_rights','supersede_distribution_rights',
 'revoke_distribution_rights'],'clone_validation_fixture','{{"cloneFixture":true}}');
""")
    membership = fid(601)
    statements.append(f"""
INSERT INTO titus.library_memberships_v1(membership_id,ledger_id,person_id,issuer_person_id,source_receipt,accepted_at)
 VALUES('{membership}','{ledgers["publisher-a"]}','{actors["listener"]["personId"]}',
 '{actors["publisher-a"]["personId"]}','fictional-radio-library-membership',now());
""")
    editions = {}
    for n, name in enumerate(("audio-first","audio-second","written"), 1):
        work, expression, manifest, recovery, determination, component = (fid(1000*n+i) for i in range(1,7))
        editions[name] = dict(workId=work,expressionId=expression,manifestationId=manifest,rightsComponentId=component)
        statements.append(f"""
INSERT INTO wnph.historical_works(id,canonical_key,canonical_label)
 VALUES('{work}','fictional-radio-{name}','Fictional Radio {name}');
INSERT INTO wnph.expressions(id,canonical_key,work_id,expression_type)
 VALUES('{expression}','fictional-radio-{name}-expression','{work}','original');
INSERT INTO wnph.manifestations(id,canonical_key,status)
 VALUES('{manifest}','fictional-radio-{name}-edition','established');
INSERT INTO wnph.expression_manifestations(expression_id,manifestation_id)
 VALUES('{expression}','{manifest}');
INSERT INTO wnph.recovery_cases(id,canonical_key,work_id,initial_scope)
 VALUES('{recovery}','fictional-radio-{name}-recovery','{work}','Fictional test scope, not a real rights claim');
INSERT INTO wnph.rights_determinations(id,recovery_case_id,jurisdiction,overall_status,rationale)
 VALUES('{determination}','{recovery}','Fictional local fixture','cleared','Fictional source evidence only');
INSERT INTO wnph.rights_components(id,determination_id,component_type,component_status,work_id,rationale)
 VALUES('{component}','{determination}','underlying_work','licensed','{work}','Fictional source license only');
""")
    statements.extend(["NOTIFY pgrst,'reload schema';","COMMIT;"])
    return "\n".join(statements), dict(contract="fictional_radio_fixture_foundation_v1",
        actors=actors,ledgers=ledgers,listenerMembershipId=membership,editions=editions)

def main():
    parser=argparse.ArgumentParser()
    parser.add_argument("--db-url", required=True)
    parser.add_argument("--output", required=True,type=Path)
    args=parser.parse_args()
    require(not any(os.getenv(k) for k in probe.HOSTED), "hosted credentials forbidden")
    data = probe.MIGRATION.read_bytes()
    require(hashlib.sha1(b"blob "+str(len(data)).encode()+bytes([0])+data).hexdigest()==probe.BLOB,
            "exact validated migration required")
    spec=importlib.util.spec_from_file_location("local_auth",ROOT/"scripts/validate-atlas-c1-signed-http.py")
    auth=importlib.util.module_from_spec(spec)
    spec.loader.exec_module(auth)
    statements, packet=build_sql(auth.PASSWORD)
    local_sql(args.db_url,statements)
    # No fabricated JWTs: all four identities must now authenticate through local GoTrue.
    api,key=auth.local_status()
    http=probe.LocalHTTP(api,key)
    sessions=set()
    tokens={}
    for role,actor in packet["actors"].items():
        status,raw=http.call("/auth/v1/token?grant_type=password",
            {"email":"atlas-c1-radio-"+role+"@example.invalid","password":auth.PASSWORD})
        require(status==200,"independent fixture GoTrue sign-in failed: "+role)
        token=json.loads(raw)["access_token"]
        claims=auth.jwt_payload(token)
        session=probe.exact_uuid(claims["session_id"])
        user=actor["authUserId"]
        require(claims.get("sub")==user and claims.get("role")=="authenticated" and session not in sessions,
                "distinct signed actor required")
        require(local_sql(args.db_url,f"select count(*) from auth.sessions where id='{session}' and user_id='{user}'")=="1",
                "persisted native session required")
        sessions.add(session)
        tokens[role]=token
    # Independent signed actors issue and accept actual invitation originals.
    # Each cross-institution manager has only 'invite', never publication rights
    # or admission to the other publisher's institution.
    for n,role in enumerate(probe.ROLES[:2],1):
        issuer=probe.ROLES[2-n]
        status,raw=http.call("/rest/v1/rpc/titus_institution_account_invite_self_api_v1",
            {"p_ledger_id":packet["ledgers"][role],"p_recipient_person_id":packet["actors"][role]["personId"],
             "p_request_id":fid(700+n)},tokens[issuer])
        require(status==200,"signed fictional institution invitation failed: "+role)
        invitation=json.loads(raw)
        require(invitation["contractVersion"]=="titus_institution_invite_v1" and invitation["alreadyExists"] is False,
                "new signed institution invitation required")
        invitation_id=probe.exact_uuid(invitation["invitationId"])
        status,raw=http.call("/rest/v1/rpc/titus_institution_account_accept_self_api_v1",
            {"p_invitation_id":invitation_id,"p_request_id":fid(710+n)},tokens[issuer])
        require(status in (401,403,404),"issuer cannot accept addressed invitation")
        status,raw=http.call("/rest/v1/rpc/titus_institution_account_accept_self_api_v1",
            {"p_invitation_id":invitation_id,"p_request_id":fid(710+n)},tokens[role])
        require(status==200,"signed fictional institution acceptance failed: "+role)
        accepted=json.loads(raw)
        require(accepted["contractVersion"]=="titus_institution_accept_v1" and accepted["alreadyExists"] is False,
                "new native institution admission required")
        admission_id=probe.exact_uuid(accepted["admissionId"])
        require(local_sql(args.db_url,f"select count(*) from titus.institution_account_admissions_v1 "
                f"where admission_id='{admission_id}' and source_invitation_id='{invitation_id}'")=="1",
                "native linked institution admission original required")
    for role,actor in packet["actors"].items():
        token=tokens[role]
        status,raw=http.call("/rest/v1/rpc/titus_account_contexts_self_api_v1",{},token)
        require(status==200,"signed account context unavailable")
        context=json.loads(raw)
        require(context["personal"]["personId"]==actor["personId"],"canonical current Person mismatch")
        expected={packet["ledgers"][role]} if role in packet["ledgers"] else set()
        require({row["ledgerId"] for row in context["institutions"]}==expected,"independent institution scope mismatch")
    # Only fixture identity references, never passwords, session tokens or admission claims.
    args.output.parent.mkdir(parents=True,exist_ok=True)
    args.output.write_text(json.dumps(packet,indent=2)+"\n")
    print("PASS signed fictional Person/institution foundation; native artifact admissions NOT executed")

if __name__ == "__main__":
    main()
