#!/usr/bin/env python3
"""Fictional, independent GoTrue/PostgREST T5 proof on a schema-only local clone.
Exact held source must be installed on the job-owned disposable DB first.
No real account, course, data dump, public release, or external mailbox.
"""
import argparse
import json
import subprocess
import importlib.util
import os
from pathlib import Path
import re
import time
import uuid

spec = importlib.util.spec_from_file_location("local_auth", Path(__file__).resolve().parents[2] / "scripts/validate-atlas-c1-signed-http.py")
auth = importlib.util.module_from_spec(spec)
spec.loader.exec_module(auth)
def check(v, m):
    if not v:
        raise AssertionError(m)
def uid():
    return str(uuid.uuid4())
def person(n):
    return f"f5a00000-0000-4000-8000-{n:012d}"
def main():
    p=argparse.ArgumentParser()
    p.add_argument("--db-url", required=True)
    p.add_argument("--output", required=True)
    p.add_argument('--candidate-dir', required=True)
    a=p.parse_args()
    check(re.fullmatch(r"postgresql://postgres:postgres@127[.]0[.]0[.]1:[0-9]+/postgres",a.db_url), "disposable loopback DB required")
    check(not any(os.getenv(k) for k in ("NOEL_CORE_DATABASE_URL","DATABASE_URL","SUPABASE_DB_URL","SUPABASE_ACCESS_TOKEN","SUPABASE_SERVICE_ROLE_KEY","SUPABASE_SECRET_KEY")), "hosted credentials forbidden")
    def sql(statement):
        try:
            return auth.sql(a.db_url, statement)
        except subprocess.CalledProcessError as err:
            # Only fixture SQL enters this helper. Preserve the first database
            # diagnostic without dumping commands, URLs or subsequent details.
            diagnostic = next((line.strip() for line in (err.stderr or "").splitlines()
                               if line.lstrip().startswith("ERROR:")), "database diagnostic unavailable")
            raise RuntimeError(diagnostic) from None
    check(sql("SELECT current_setting('server_version_num')::int/10000")=="17","PG17 required")
    check(sql("SELECT (NOT EXISTS(SELECT 1 FROM auth.users) AND NOT EXISTS(SELECT 1 FROM atlas.teaching_courses) AND NOT EXISTS(SELECT 1 FROM atlas.teaching_course_private_study_invitations))")=="t","schema-only empty clone required")
    # Restore the exact migration-owned definition omitted by a schema-only clone.
    # Precedent: validation/fixtures/20260913232856_atlas_teaching_academic_kernel_v1.sql.
    # A definition is not a Teaching activation or an institutional grant.
    sql("""INSERT INTO atlas.capability_definitions(capability_key,capability_version,status,eligible_subject_kinds)
      VALUES ('teaching',1,'active',array['ledger']::text[])
      ON CONFLICT (capability_key,capability_version) DO NOTHING;""")
    check(sql("""SELECT count(*)=1 FROM atlas.capability_definitions
      WHERE capability_key='teaching' AND capability_version=1 AND status='active'
        AND eligible_subject_kinds=array['ledger']::text[]""")=="t","exact released Teaching definition required")
    # Same real schema columns as existing protected canonical Person fixtures.
    # Fake names/credentials are confined to this job. No JWT claim injection.
    roles = ('author','learner','outsider','administrator','manager','teacher','unadmittedRoot')
    for n, role in enumerate(roles,1):
        name='t5-'+role.lower()
        user,entity=person(n),person(n+100)
        # Released signed Person resolution and Principal carrier share the canonical
        # Person ID; preserve independent auth user and Principal IDs (T5 precedent).
        atlas_person=entity
        email=f"atlas-c1-{name}@example.invalid"
        sql(f"""
          INSERT INTO auth.users(id,aud,role,created_at,updated_at,is_anonymous,instance_id,email,
          encrypted_password,email_confirmed_at,confirmation_token,recovery_token,email_change,email_change_token_new,
          email_change_token_current,phone_change,phone_change_token,reauthentication_token,raw_app_meta_data,raw_user_meta_data)
          VALUES('{user}','authenticated','authenticated',now(),now(),false,'00000000-0000-0000-0000-000000000000','{email}',
          extensions.crypt('{auth.PASSWORD}',extensions.gen_salt('bf')),now(),'','','','','','','','','{{"provider":"email","providers":["email"]}}','{{}}');
          INSERT INTO auth.identities(id,provider_id,user_id,identity_data,provider,created_at,updated_at)
          VALUES(gen_random_uuid(),'{email}','{user}',jsonb_build_object('sub','{user}','email','{email}'),'email',now(),now());
          INSERT INTO reality.entities(id,stable_key,entity_kind,display_name,identity_state)
          VALUES('{entity}','{name}','person','Fictional {name}','canonical');
          INSERT INTO reality.auth_person_bindings(auth_user_id,person_entity_id,binding_state,binding_basis)
          VALUES('{user}','{entity}','active','{{"cloneFixture":true}}');
          INSERT INTO atlas.people(id,display_name,status) VALUES('{atlas_person}','Fictional {name}','active');
          INSERT INTO atlas.person_auth_credentials(person_id,credential_kind,auth_user_id,status,provenance)
          VALUES('{atlas_person}','supabase_auth_user','{user}','active','{{"cloneFixture":true}}');
          INSERT INTO atlas.principals(id,user_id,person_id,stable_key,name,status)
          VALUES('{person(n+200)}','{user}','{atlas_person}','{name}-principal','Fictional {name}','active');
        """)
    # Explicit synthetic owner responsibility, not new production standing.
    sql(f"""INSERT INTO reality.responsibility_relations(carrier_person_entity_id,responsibility_key,title,relation_state,
        jurisdiction_kind,jurisdiction_domain,permitted_operations,establishment_kind,establishment_basis)
        VALUES('{person(101)}','titus_private_pilot_issuance','Fictional owner','active','domain','titus',
        ARRAY['author_course_as_owner'],'clone_validation_fixture','{{"cloneFixture":true}}');
        NOTIFY pgrst,'reload schema';""")
    api,key=auth.local_status()
    tokens={}
    for n,role in enumerate(roles,1):
        token,claims=auth.sign_in(api,key,"t5-"+role.lower())
        check(claims["sub"]==person(n),"signed user mismatch")
        session=str(uuid.UUID(claims["session_id"]))
        check(sql(f"SELECT count(*) FROM auth.sessions WHERE id='{session}' AND user_id='{person(n)}'")=="1","persisted separate session required")
        tokens[role]={'sub':person(n),'accessToken':token,'personId':person(n+100)}

    canonical,atlas,org,entity=(person(n) for n in (301,302,303,304))
    sql(f"""
      BEGIN;
      INSERT INTO reality.entities(id,stable_key,entity_kind,display_name,identity_state)
      VALUES('{entity}','t5-fictional-institution','organization','Fictional botanical school','canonical');
      INSERT INTO atlas.organizations(id,stable_key,name,status,onboarding_state)
      VALUES('{org}','t5-fictional-institution','Fictional botanical school','active','ready');
      INSERT INTO atlas.ledgers(id,stable_key,name,organization_id,ledger_kind,status)
      VALUES('{atlas}','t5-fictional-atlas-ledger','Fictional Teaching Ledger','{org}','governed_reality','active');
      INSERT INTO ledger.onboarding_cases(id,subject_entity_id,requested_by_person_entity_id,desired_ledger_name,onboarding_state,case_kind,onboarding_basis)
      VALUES('{person(305)}','{entity}','{person(104)}','Fictional U1 Ledger','ready_to_activate','legacy_adjudicated_migration',
        jsonb_build_object('cloneFixture',true,'legacyLedgerId','{atlas}'::uuid,'migrationAdjudicated',true));
      INSERT INTO ledger.ledgers(id,subject_entity_id,onboarding_case_id,stable_key,name,ledger_state,activated_at)
      VALUES('{canonical}','{entity}','{person(305)}','t5-fictional-u1-ledger','Fictional U1 Ledger','active',now());
      INSERT INTO reality.entities(id,stable_key,entity_kind,display_name,identity_state)
      VALUES('{person(307)}','t5-foreign-ledger-subject','organization','Fictional separate school','canonical');
      INSERT INTO ledger.onboarding_cases(id,subject_entity_id,requested_by_person_entity_id,desired_ledger_name,onboarding_state,case_kind,onboarding_basis)
      VALUES('{person(308)}','{person(307)}','{person(104)}','Fictional separate Ledger','ready_to_activate','legacy_adjudicated_migration',
        jsonb_build_object('cloneFixture',true,'legacyLedgerId','{person(306)}'::uuid,'migrationAdjudicated',true));
      INSERT INTO ledger.ledgers(id,subject_entity_id,onboarding_case_id,stable_key,name,ledger_state,activated_at)
      VALUES('{person(306)}','{person(307)}','{person(308)}','t5-fictional-separate-ledger','Fictional separate Ledger','active',now());
      INSERT INTO compatibility.legacy_bindings(legacy_schema,legacy_table,legacy_key,disposition,new_schema,new_table,new_id,basis)
      VALUES('atlas','organizations','{org}','maps_to','reality','entities','{entity}','{{"cloneFixture":true}}'),
            ('atlas','ledgers','{atlas}','maps_to','ledger','ledgers','{canonical}','{{"cloneFixture":true}}');
      INSERT INTO atlas.principal_ledger_authorities(principal_id,ledger_id,authority_kind,status,basis)
      VALUES('{person(204)}','{atlas}','root_governing','active','protected_titus_clone_fixture'),
            ('{person(207)}','{atlas}','root_governing','active','protected_titus_clone_fixture');
      INSERT INTO compatibility.legacy_bindings(legacy_schema,legacy_table,legacy_key,disposition,new_schema,new_table,new_id,basis)
      VALUES('atlas','people','{person(104)}','maps_to','reality','entities','{person(104)}','{{"cloneFixture":true}}'),
            ('atlas','people','{person(107)}','maps_to','reality','entities','{person(107)}','{{"cloneFixture":true}}');
      -- A historical distinct-ID correspondence is a separate unsigned test
      -- witness, not a second credential, Principal, admission or root grant.
      INSERT INTO atlas.people(id,display_name,status)
      VALUES('{person(404)}','Fictional legacy correspondence witness','active');
      INSERT INTO compatibility.legacy_bindings(legacy_schema,legacy_table,legacy_key,disposition,new_schema,new_table,new_id,basis)
      VALUES('atlas','people','{person(404)}','maps_to','reality','entities','{person(104)}','{{"cloneFixture":true}}');
      INSERT INTO reality.responsibility_relations(carrier_person_entity_id,responsibility_key,title,relation_state,
        jurisdiction_kind,jurisdiction_entity_id,scope,permitted_operations,establishment_kind,establishment_basis)
      VALUES('{person(105)}','titus_institution_account_management','Fictional account manager','active',
        'entity','{entity}',jsonb_build_object('ledgerId','{canonical}'),ARRAY['invite','withdraw','cancel'],
        'clone_validation_fixture','{{"cloneFixture":true}}');
      INSERT INTO ledger.seats(ledger_id,person_entity_id,seat_state,seat_basis)
      VALUES('{canonical}','{person(105)}','active',
        jsonb_build_object('cloneFixture',true,'fixtureRole','fictional schedule administrator'));
      INSERT INTO reality.responsibility_relations(carrier_person_entity_id,responsibility_key,title,relation_state,
        jurisdiction_kind,jurisdiction_entity_id,scope,permitted_operations,establishment_kind,establishment_basis)
      VALUES('{person(105)}','institutional_schedule_operations','Fictional schedule administrator','active',
        'entity','{entity}',jsonb_build_object('ledgerIds',jsonb_build_array('{canonical}'::text)),
        ARRAY['recurrence.write','calendar.write'],'clone_validation_fixture',
        jsonb_build_object('cloneFixture',true,'fixture','signed_titus_scheduling_acceptance','ledgerId','{canonical}'));
      COMMIT;
    """)
    assert_person_correspondence(sql)
    # Tokens flow once over private stdin to a loopback-only process. No stdout or file.
    payload=dict(api=api,key=key,db=a.db_url,actors=tokens,canonicalLedgerId=canonical,atlasLedgerId=atlas,foreignLedgerId=person(306),institutionId=entity)
    child=Path(a.candidate_dir).resolve() / "run_institution_scenario.mjs"
    run=subprocess.run(["node",str(child)],input=json.dumps(payload),text=True,capture_output=True,timeout=180)
    if run.returncode != 0:
        pattern=r"TITUS_DIAGNOSTIC stage=(startup|setup|rights|offering|participation|offering2|participation2|scheduled-teaching|isolation|personal|ending|offering3|race|withdrawn-schedule|revoked-schedule-right) operation=[a-z0-9_]{1,100} status=[0-9]{1,3} code=(none|[A-Z0-9]{5,8}) site=(none|[A-Za-z0-9_.-]+\.mjs:[0-9]+)"
        diagnostic=next((line for line in reversed(run.stderr.splitlines()) if re.fullmatch(pattern,line)),None)
        raise RuntimeError(diagnostic or "signed child failed without a sanitized diagnostic")
    expected="PASS signed institutional rights, personal compatibility, two-Offering isolation, issuance, private writing, submission discovery, feedback, withdrawal and competing issue/withdrawal"
    if os.getenv("RUN_SIGNED_SCHEDULE_PROBE")=="1":
        expected += "; signed scheduling acceptance passed"
    check(run.stdout.strip()==expected,"missing signed institutional acceptance receipt")
    Path(a.output).write_text(expected+"\n",encoding="utf-8")

def assert_person_correspondence(sql):
    def matches(atlas_id, reality_id):
        return f"atlas.titus_atlas_person_corresponds_v1('{person(atlas_id)}','{person(reality_id)}')"
    check(sql("SELECT "+matches(104,104))=="t","signed canonical Principal Person correspondence required")
    check(sql("SELECT "+matches(107,107))=="t","unadmitted root Person correspondence required")
    check(sql("SELECT "+matches(101,101))=="f","equal UUIDs without correspondence must deny")
    check(sql("SELECT "+matches(404,104))=="t","distinct mapped historical Person IDs required")
    check(sql("SELECT "+matches(401,101))=="f","missing mapping must deny")
    check(sql("SELECT "+matches(404,101))=="f","incorrect mapping must deny")
    # Exercise a contradictory mapping without affecting the signed scenario.
    check(sql(f"""BEGIN;
      INSERT INTO compatibility.legacy_bindings
        (legacy_schema,legacy_table,legacy_key,disposition,new_schema,new_table,new_id,basis)
      VALUES('atlas','people','{person(404)}','maps_to','reality','entities','{person(101)}',
             '{{"cloneFixture":true}}');
      SELECT {matches(404,104)};
      ROLLBACK;""").splitlines().count("f")==1,"conflicting mapping must deny")
    check(sql("SELECT "+matches(404,104))=="t","conflict fixture must roll back")

if __name__=="__main__": main()
