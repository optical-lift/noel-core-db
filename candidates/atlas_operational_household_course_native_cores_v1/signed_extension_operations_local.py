#!/usr/bin/env python3
"""Fictional signed proof for independent operational connection and SK101.

Derived from exact #3337 probe at 7dd1f2bd3adb6abf6020f754e196f3bcdb7a8483.
All existing behavioral assertions retained; new anchor checks at three seams.

Run only against an isolated PG17 clone of the released schema.
This probe has no hosted database credentials and creates no real grant.
"""
import argparse
import hashlib
import base64
import subprocess
import importlib.util
import json
import os
from pathlib import Path
import re
import time
import uuid

helper = Path(__file__).with_name("validate-atlas-c1-signed-http.py")
if not helper.is_file():
    helper = Path(__file__).resolve().parents[2] / "scripts" / helper.name
spec = importlib.util.spec_from_file_location("local_auth", helper)
auth = importlib.util.module_from_spec(spec)
spec.loader.exec_module(auth)


def check(value, message):
    if not value:
        raise AssertionError(message)


def person(n):
    return "59e9fd9d-e7fd-48ca-91e0-ee271c05148e" if n == 101 else f"f5b00000-0000-4000-8000-{n:012d}"


def uid():
    return str(uuid.uuid4())


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--db-url", required=True)
    parser.add_argument("--output", required=True)
    parser.add_argument("--sk101-coexistence", action="store_true", help="Separate signed coexistence run; preserve authoring access while checking both extensions")
    args = parser.parse_args()
    check(re.fullmatch(r"postgresql://postgres:postgres@127[.]0[.]0[.]1:[0-9]+/postgres", args.db_url), "isolated loopback PG required")
    check(not any(os.getenv(k) for k in ("NOEL_CORE_DATABASE_URL", "DATABASE_URL", "SUPABASE_DB_URL", "SUPABASE_ACCESS_TOKEN", "SUPABASE_SERVICE_ROLE_KEY", "SUPABASE_SECRET_KEY")), "hosted credentials forbidden")
    sql = lambda statement: auth.sql(args.db_url, statement)
    check(sql("SELECT current_setting('server_version_num')::int/10000") == "17", "PG17 required")
    check(sql("SELECT NOT EXISTS(SELECT 1 FROM auth.users) AND NOT EXISTS(SELECT 1 FROM atlas.teaching_courses) AND NOT EXISTS(SELECT 1 FROM atlas.delegated_agent_authorizations)") == "t", "schema-only fixture required")
    if args.sk101_coexistence:
        # Only the same verified local Supabase stack may receive the explicitly
        # guarded local Course-identity restoration. Never change the sealed bundle.
        local_env = subprocess.run(["supabase", "status", "-o", "env"],
                                   capture_output=True, text=True, check=True).stdout
        values = dict(line.split("=", 1) for line in local_env.splitlines() if "=" in line)
        local_db = values.get("DB_URL", "").strip().strip('"')
        check(local_db == args.db_url, "local Supabase DB_URL must equal the disposable probe destination")
        auth.local_status()
        subprocess.run(["psql", args.db_url, "-X", "-v", "ON_ERROR_STOP=1",
                        "-c", "SET atlas.local_sk101_coexistence='disposable-schema-only-v1'",
                        "-f", str(Path(__file__).with_name("sk101_course_identity_local_only.sql"))],
                       check=True)
    # A production schema dump has no command registry rows. Recreate only the
    # exact already-released command definition for this local fictional test;
    # never infer grant authority from the SQL function's mere existence.
    check(sql("SELECT count(*) FROM atlas.agent_command_definitions WHERE command_key='teaching.course.authoring.save_draft'") == "0", "no inherited command fixture")
    sql("""INSERT INTO atlas.agent_command_definitions(command_key,command_version,label,scope_kind,execution_class,
      confirmation_requirement,handler_key,status,input_contract,target_contract)
      VALUES('teaching.course.authoring.save_draft',1,'Save private Course working draft','personal','commit',
      'none','teaching.course.authoring.save_draft.v1','active',
      '{"contractVersion":"titus_course_authoring_proposal_v1","maxItems":12}'::jsonb,'{"kind":"teaching_course"}'::jsonb)""")
    # The older anchor candidate has no command registry row, so preserve its
    # historical fixture path. The combined follow-up candidate must carry the
    # exact active read definition itself; never fabricate it for that proof.
    context_count = sql("SELECT count(*) FROM atlas.agent_command_definitions WHERE command_key='operational.context.discover'")
    check(context_count in ("0", "1"), "at most one context command version")
    if context_count == "0":
        sql("""INSERT INTO atlas.agent_command_definitions(command_key,command_version,label,scope_kind,
          execution_class,confirmation_requirement,handler_key,status,input_contract,target_contract)
          VALUES('operational.context.discover',1,'Fictional connection context','personal','read',
          'none','operational.context.discover.v1','active','{}','{"kind":"principal"}')""")
    else:
        check(sql("""SELECT count(*) FROM atlas.agent_command_definitions
          WHERE command_key='operational.context.discover' AND command_version=1
          AND status='active' AND scope_kind='personal' AND execution_class='read'
          AND confirmation_requirement='none' AND handler_key='operational.context.discover.v1'
          AND capability_key IS NULL AND operation_class_key IS NULL
          AND input_contract->>'contractVersion'='atlas_delegated_command_transport_v1'
          AND input_contract->>'action'='read'
          AND target_contract=jsonb_build_object('kind','principal','required',jsonb_build_array())""") == "1",
          "exact migrated context read command definition")
    task_command_count = sql("""SELECT count(*) FROM atlas.agent_command_definitions
      WHERE command_key=ANY(ARRAY['personal.task.search','personal.task.read','personal.task.create',
       'personal.task.update','personal.task.set_completion','personal.task.remove'])""")
    check(task_command_count in ("0", "6"), "all six Task command definitions are installed together")
    if task_command_count == "6":
        check(sql("""SELECT count(*) FROM atlas.agent_command_definitions
          WHERE command_key=ANY(ARRAY['personal.task.search','personal.task.read','personal.task.create',
           'personal.task.update','personal.task.set_completion','personal.task.remove'])
          AND command_version=1 AND status='active' AND scope_kind='personal'
          AND confirmation_requirement='none' AND target_contract=
           jsonb_build_object('kind','principal','required',jsonb_build_array())
          AND input_contract->>'contractVersion'='atlas_delegated_command_transport_v1'
          AND handler_key=command_key||'.v1' AND capability_key IS NULL AND operation_class_key IS NULL
          AND input_contract->>'action'=CASE WHEN command_key IN ('personal.task.search','personal.task.read')
           THEN 'read' WHEN command_key='personal.task.create' THEN 'create'
           WHEN command_key='personal.task.update' THEN 'update'
           WHEN command_key='personal.task.set_completion' THEN 'set_completion' ELSE 'remove' END""") == "6",
          "exact migrated private Task command definitions")
    for name, n in (("course-owner", 1), ("course-outsider", 2)):
        user, entity = person(n), person(n + 100)
        email = f"atlas-c1-{name}@example.invalid"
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
          INSERT INTO atlas.people(id,display_name,status) VALUES('{entity}','Fictional {name}','active');
          INSERT INTO atlas.person_auth_credentials(person_id,credential_kind,auth_user_id,status,provenance)
          VALUES('{entity}','supabase_auth_user','{user}','active','{{"cloneFixture":true}}');
          INSERT INTO atlas.principals(id,user_id,person_id,stable_key,name,status)
          VALUES('{person(n+200)}','{user}','{entity}','{name}-principal','Fictional {name}','active');
        """)
    sql(f"""INSERT INTO titus.course_authoring_access_grants(person_entity_id,grant_source_auth_user_id,
      grant_kind,grant_source_receipt,state,granted_at) VALUES('{person(101)}','{person(1)}',
      'private_pilot','fictional-private-course-clone','active',now());
      INSERT INTO atlas.delegated_agent_carriers(stable_key,display_name,carrier_kind,provider_key,metadata)
      VALUES('chatgpt_atlas_private','Fictional private Atlas carrier','ai_agent','openai',
      jsonb_build_object('pluginId','plugin_asdk_app_sites_4c5c75d7fb808191a0f80e42ba2ce6e1',
      'ownerPrincipalId','{person(201)}'));
      NOTIFY pgrst,'reload schema';""")
    api, anon = auth.local_status()
    tokens = {}
    for name, n in (("owner", 1), ("outsider", 2)):
        token, claims = auth.sign_in(api, anon, "course-" + name)
        check(claims["sub"] == person(n), "independent signed identity")
        check(sql(f"SELECT count(*) FROM auth.sessions WHERE id='{uuid.UUID(claims['session_id'])}' AND user_id='{person(n)}'") == "1", "persisted independent GoTrue session")
        tokens[name] = token

    def rpc(name, params, role="owner", expected=200, key=anon):
        status, value = auth.rpc(api, key, name, params, tokens.get(role) if role else key)
        check(status == expected, f"{name}: expected {expected}, got {status}: {value}")
        if expected == 403:
            check(isinstance(value, dict) and value.get("code") == "42501", f"{name}: SQL authority denial required")
        return value

    for _ in range(20):
        status, _ = auth.rpc(api, anon, "shared_private_atlas_carrier_status_self_api_v2", {}, tokens["owner"])
        if status == 200:
            break
        time.sleep(.5)
    else:
        raise AssertionError("local REST schema not ready")
    check(rpc("titus_authoring_access_self_api_v1", {})["canUseTitus"] is True, "owner authoring")
    check(rpc("titus_authoring_access_self_api_v1", {}, "outsider")["canUseTitus"] is False, "outsider no authoring")
    course = "2763f907-fdce-47d2-8308-3cd42c2d2e35"
    foreign, unit, wrong_unit = uid(), uid(), uid()
    sql(f"""INSERT INTO atlas.teaching_courses(id,course_key,name,status,created_by_person_entity_id,created_by_auth_user_id,create_request_id)
      VALUES('{course}','fixture-sk101','Fictional SK101','active','{person(101)}','{person(1)}',gen_random_uuid()),
            ('{foreign}','fixture-unrelated','Fictional other Course','active','{person(101)}','{person(1)}',gen_random_uuid());
      INSERT INTO atlas.teaching_course_units(unit_id,course_id,create_request_id,kind,title,display_position,created_by_person_entity_id,created_by_auth_user_id)
      VALUES('{unit}','{course}',gen_random_uuid(),'lesson','Original',1,'{person(101)}','{person(1)}'),
            ('{wrong_unit}','{foreign}',gen_random_uuid(),'lesson','Keep this',1,'{person(101)}','{person(1)}');
      INSERT INTO atlas.agent_command_definitions(command_key,command_version,label,scope_kind,execution_class,confirmation_requirement,handler_key,status,input_contract,target_contract)
      VALUES('teaching.course.management.read',1,'Fixture read','personal','read','none','teaching.course.management.read.v1','active','{{}}','{{"kind":"teaching_course"}}'),
            ('teaching.course.management.write',1,'Fixture write','personal','commit','none','teaching.course.management.write.v1','active','{{}}','{{"kind":"teaching_course"}}');""")
    from concurrent.futures import ThreadPoolExecutor
    env = subprocess.run(["supabase", "status", "-o", "env"], capture_output=True, text=True, check=True).stdout
    local = dict(line.split("=", 1) for line in env.splitlines() if "=" in line)
    service = (local.get("SERVICE_ROLE_KEY") or local.get("SUPABASE_SERVICE_ROLE_KEY") or "").strip().strip('"')
    check(bool(service), "local service key required")
    def srv(name, params, expected=200):
        return rpc(name, params, role=None, key=service, expected=expected)
    anchor_enroll = "shared_atlas_operational_connection_enroll_self_v1"
    anchor_issue = "shared_atlas_operational_connection_issue_service_v1"
    anchor_context = "shared_atlas_operational_connection_context_service_v1"
    anchor_revoke = "shared_atlas_operational_connection_revoke_self_v1"
    def context(digest):
        return srv(anchor_context, {"p_token_hash": digest})
    def assert_context(digest):
        value = context(digest)
        check(isinstance(value, dict) and set(value) == {"contractVersion","state","principalId","carrierId"}
              and value["contractVersion"] == "atlas_operational_connection_context_v1"
              and value["principalId"] == person(201) and value["state"] == "ready",
              "minimal connection context only")
        return value
    def blocked_http(name, params, token=None, key=anon):
        status, _ = auth.rpc(api, key, name, params, token)
        check(status in (401,403,404), f"{name}: role boundary not denied")
    rpc(anchor_enroll, {}, "outsider", 403)
    blocked_http(anchor_enroll, {})
    blocked_http(anchor_enroll, {}, service, service)
    first_anchor = rpc(anchor_enroll,{})
    anchor_id = str(uuid.UUID(first_anchor["authorizationId"]))
    check(first_anchor["replayed"] is False, "first independent anchor")
    check(rpc(anchor_enroll,{})["authorizationId"] == anchor_id, "exact anchor enrollment replay")
    raw_token = base64.urlsafe_b64encode(hashlib.sha256(b"fictional-extension-http-token").digest()).decode().rstrip("=")
    anchor_hash = hashlib.sha256(raw_token.encode()).hexdigest()
    anchor_args = {"p_authorization": anchor_id, "p_token_hash": anchor_hash}
    blocked_http(anchor_issue, anchor_args, tokens["owner"])
    blocked_http(anchor_context, {"p_token_hash": anchor_hash}, tokens["owner"])
    blocked_http(anchor_context, {"p_token_hash": anchor_hash})
    check(context(anchor_hash) is None, "unissued credential denied")
    issue = srv(anchor_issue, anchor_args)
    check(issue["authorizationId"] == anchor_id and issue["replayed"] is False, "independent credential")
    check(srv(anchor_issue, anchor_args)["credentialId"] == issue["credentialId"], "exact credential retry")
    assert_context(anchor_hash)

    household_id = uid()
    principal_member = uid()
    linked_member = uid()
    foreign_household, foreign_member, foreign_course = uid(), uid(), uid()
    sql(f"""INSERT INTO atlas.households(id,principal_id,stable_key,name)
      VALUES('{household_id}','{person(201)}','fictional-http-household','Fictional HTTP Home');
      INSERT INTO atlas.household_members(id,household_id,user_id,display_name,household_role,active)
      VALUES('{principal_member}','{household_id}','{person(1)}','Owner','principal',true),
      ('{linked_member}','{household_id}','{person(2)}','Linked Fictional Person','member',true);
      INSERT INTO atlas.households(id,principal_id,stable_key,name)
      VALUES('{foreign_household}','{person(202)}','fictional-foreign-household','Foreign Fictional Home');
      INSERT INTO atlas.household_members(id,household_id,user_id,display_name,household_role,active)
      VALUES('{foreign_member}','{foreign_household}',NULL,'Foreign Member','member',true);
      INSERT INTO atlas.teaching_courses(id,course_key,name,status,created_by_person_entity_id,created_by_auth_user_id,create_request_id)
      VALUES('{foreign_course}','fictional-foreign-course','Foreign Fictional Course','active','{person(102)}','{person(2)}',gen_random_uuid())""")
    household_reader = "shared_atlas_household_members_read_service_v1"
    course_reader = "shared_atlas_private_course_catalog_service_v1"
    h_args = {"p_token_hash": anchor_hash}
    srv(household_reader, h_args, expected=403)
    srv(course_reader, h_args, expected=403)
    with ThreadPoolExecutor(max_workers=2) as pool:
        both = list(pool.map(lambda _: rpc("shared_atlas_operational_extension_enroll_self_v1", {"p_group":"household_members"}), range(2)))
    check(both[0]["authorizationId"] == both[1]["authorizationId"], "concurrent Household enrollment identity")
    h = both[0]
    c = rpc("shared_atlas_operational_extension_enroll_self_v1", {"p_group":"private_courses"})
    check(h["authorizationId"] != c["authorizationId"] and h["anchorId"] == anchor_id and c["anchorId"] == anchor_id, "independent extension enrollment")
    rpc("shared_atlas_operational_extension_enroll_self_v1", {"p_group":"household_members"}, "outsider", 403)
    household = srv(household_reader, h_args)
    courses = srv(course_reader, h_args)
    check(household.get("ok") is True and isinstance(household.get("members"), list), "Household reader")
    check(isinstance(courses.get("courses"), list), "Course reader")
    check(all(m["id"] != foreign_member for m in household["members"]), "no foreign Household member exposure")
    check(all(c["courseId"] != foreign_course for c in courses["courses"]), "no foreign Course exposure")
    status = rpc("shared_atlas_operational_extensions_status_self_v1", {})
    groups = {g["group"]:g["state"] for g in status["groups"]}
    check(groups == {"household_members":"authorized", "private_courses":"authorized"}, "signed extension status")
    check(sql("SELECT count(*) FROM atlas.delegated_agent_credentials") == "1", "same operational credential")
    if not args.sk101_coexistence:
        # Compare the genuinely signed native and delegated views and prove
        # both entrypoints act on the same underlying records.
        check(rpc("personal_household_members_self_api_v1", {}) ==
              {k:v for k,v in household.items() if k != "contractVersion"},
              "native/delegated Household roster parity")
        native_member = rpc("personal_household_upsert_member_self_api_v1",
                            {"p_input":{"displayName":"Fictional Native Member","relationship":"relative",
                                        "requestKey":"native-parity:"+uid()}})["member"]["id"]
        delegated_edit = srv("shared_atlas_household_member_upsert_service_v1",
                             {**h_args,"p_member_id":native_member,"p_request_id":None,
                              "p_display_name":"Fictional Native Member Edited","p_relationship":"housemate"})
        check(delegated_edit["member"]["id"] == native_member, "native member delegated edit identity")
        native_roster = rpc("personal_household_members_self_api_v1", {})
        check(any(m["id"] == native_member and m["displayName"] == "Fictional Native Member Edited"
                  and m["self"] is False for m in native_roster["members"]), "native member edit readback")
        check(rpc("shared_teaching_course_catalog_self_api_v1", {}) ==
              srv(course_reader, h_args), "native/delegated Course catalog parity")
        native_request = uid()
        native_course = rpc("shared_teaching_course_create_self_api_v1",
                            {"p_request_id":native_request,"p_title":"Fictional Native Course"})
        delegated_course = srv("shared_atlas_private_course_create_service_v1",
                               {**h_args,"p_request_id":native_request,"p_title":"Fictional Native Course"})
        check(delegated_course["courseId"] == native_course["courseId"] and delegated_course["alreadyExists"] is True,
              "native Course exact delegated retry")
        check(any(c["courseId"] == native_course["courseId"] for c in
                  rpc("shared_teaching_course_catalog_self_api_v1", {})["courses"]), "native Course catalog readback")

        # There is no current public native operation for switching between
        # two already-established Households. Race the exact selection source
        # row in this disposable fixture instead; do not invent an API.
        alternate = uid()
        sql(f"""INSERT INTO atlas.households(id,principal_id,stable_key,name)
          VALUES('{alternate}','{person(201)}','fictional-alternate-household','Alternate Fictional Home');
          UPDATE atlas.principals SET active_household_id='{household_id}' WHERE id='{person(201)}'""")
        selector = "atlas_local_household_selection_race"
        env = {**os.environ,"PGAPPNAME":selector}
        selector_process = subprocess.Popen(
            ["psql", args.db_url, "-X", "-v", "ON_ERROR_STOP=1", "-q",
             "-c", f"BEGIN; UPDATE atlas.principals SET active_household_id='{alternate}' WHERE id='{person(201)}'; SELECT pg_sleep(3); COMMIT;"],
            env=env, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
        try:
            for _ in range(60):
                if sql(f"SELECT count(*) FROM pg_stat_activity WHERE application_name='{selector}' AND wait_event='PgSleep'") == "1":
                    break
                time.sleep(.05)
            else:
                raise AssertionError("selection writer never acquired its source-row lock")
            status, response = auth.rpc(api, service, "shared_atlas_household_member_upsert_service_v1",
                {**h_args,"p_member_id":native_member,"p_request_id":None,
                 "p_display_name":"Must Not Change","p_relationship":None}, service)
            check(status == 403 and response.get("code") == "42501",
                  "old Household edit must fail after committed selection change")
            out, err = selector_process.communicate(timeout=15)
            check(selector_process.returncode == 0, "fixture selector failed")
            check(sql(f"SELECT display_name FROM atlas.household_members WHERE id='{native_member}'") ==
                  "Fictional Native Member Edited", "old Household member unchanged")
            check(srv(household_reader,h_args)["household"]["id"] == alternate, "new source selection visible")
            alternate_request = uid()
            new_member = srv("shared_atlas_household_member_upsert_service_v1",
                             {**h_args,"p_member_id":None,"p_request_id":alternate_request,
                              "p_display_name":"Fictional Alternate Member","p_relationship":None})["member"]["id"]
            check(sql(f"SELECT household_id FROM atlas.household_members WHERE id='{new_member}'") == alternate,
                  "new member belongs to the current selected Household")
        finally:
            if selector_process.poll() is None:
                selector_process.terminate()
                selector_process.communicate(timeout=15)
            sql(f"UPDATE atlas.principals SET active_household_id='{household_id}' WHERE id='{person(201)}'")
        check(srv(household_reader,h_args)["household"]["id"] == household_id, "fixture selection restored")
    node_env = {**os.environ, "ATLAS_LOCAL_RAW_TOKEN":raw_token,
      "ATLAS_LOCAL_DB_PORT":args.db_url.split(":")[3].split("/")[0],
      "ATLAS_LOCAL_API_URL":api,
      "ATLAS_LOCAL_PRINCIPAL_MEMBER":principal_member,
      "ATLAS_LOCAL_LINKED_MEMBER":linked_member,
      "ATLAS_LOCAL_FOREIGN_MEMBER":foreign_member,
      "ATLAS_LOCAL_FOREIGN_COURSE":foreign_course,
      "ATLAS_LOCAL_OWNER_PERSON":person(101),
      "ATLAS_LOCAL_OWNER_USER":person(1)}
    if args.sk101_coexistence:
        # Keep native Titus authoring active in this separate run. The operations
        # probe independently tests authoring revocation and must not run first.
        legacy = rpc("shared_private_atlas_carrier_enroll_standing_self_api_v1",
                     {"p_course_id": course})["authorizationId"]
        legacy_raw = base64.urlsafe_b64encode(hashlib.sha256(b"fictional-sk101-coexistence-token").digest()).decode().rstrip("=")
        legacy_hash = hashlib.sha256(legacy_raw.encode()).hexdigest()
        srv("shared_private_atlas_carrier_issue_service_v1",
            {"p_authorization_id": legacy, "p_token_hash": legacy_hash})
        read, write = "teaching.course.management.read", "teaching.course.management.write"
        enroll = "shared_sk101_standing_management_enroll_self_api_v1"
        admit = "shared_private_atlas_carrier_admit_management_service_v1"
        for command in (read, write):
            rpc(enroll, {"p_course": course, "p_command": command}, "outsider", 403)
            rpc(enroll, {"p_course": course, "p_command": command})
        check(sql("SELECT count(*) FROM atlas.delegated_agent_credentials") == "2",
              "exactly one operational and one existing independent SK101 credential")
        def sk101_available(title):
            check(srv("shared_private_atlas_carrier_admit_service_v1",
                      {"p_token_hash":legacy_hash}) is True, "legacy standing credential preserved")
            for command in (read, write):
                check(srv(admit, {"p_token_hash":legacy_hash,"p_command":command,"p_course":course}) is True,
                      "SK101 standing management remains authorized")
            result = srv("shared_delegated_course_management_read_service_v1",
                         {"p_token_hash":legacy_hash,"p_course":course,"p_operation":"course_title_read","p_unit":None})
            check(result["title"] == title, "SK101 actual title read")
        sk101_available("Fictional SK101")
        check(context(legacy_hash) is None, "SK101 credential cannot discover operational context")
        srv(household_reader, {"p_token_hash":legacy_hash}, expected=403)
        srv(course_reader, {"p_token_hash":legacy_hash}, expected=403)
        check(srv(admit, {"p_token_hash":anchor_hash,"p_command":read,"p_course":course}) is False,
              "operational credential cannot exercise SK101 management")
        packet = {"p_token_hash":legacy_hash,"p_course":course,"p_operation":"course_title_save",
                  "p_unit":None,"p_request":uid(),"p_expected_revision":0,
                  "p_payload":{"expectedTitle":"Fictional SK101","title":"Fictional SK101 coexistence draft"}}
        result = srv("shared_delegated_course_management_write_service_v1", packet)
        check(srv("shared_delegated_course_management_write_service_v1", packet) == result,
              "SK101 exact write retry")
        sk101_available("Fictional SK101 coexistence draft")
        check(sql(f"SELECT name FROM atlas.teaching_courses WHERE id='{course}'") == "Fictional SK101 coexistence draft",
              "canonical SK101 readback")
        srv(household_reader, h_args)
        srv(course_reader, h_args)
        assert_context(anchor_hash)
    else:
        probe = os.environ.get("ATLAS_LOCAL_HTTP_OPERATIONS_PROBE")
        check(bool(probe and Path(probe).is_file()), "local Atlas HTTP probe path required")
        subprocess.run(["node", probe], env=node_env, check=True)

    with ThreadPoolExecutor(max_workers=2) as pool:
        raced = list(pool.map(lambda f: f(), [
          lambda: auth.rpc(api, service, household_reader, h_args, service),
          lambda: rpc("shared_atlas_operational_extension_revoke_self_v1", {"p_authorization":h["authorizationId"]})]))
    check(raced[0][0] in (200,403) and raced[1]["state"] == "revoked", "concurrent read/revoke ordering")
    srv(household_reader, h_args, expected=403)
    srv(course_reader, h_args)
    assert_context(anchor_hash)
    if args.sk101_coexistence:
        sk101_available("Fictional SK101 coexistence draft")
    check(rpc(anchor_revoke, {"p_authorization":anchor_id})["state"] == "revoked", "signed anchor revoke")
    srv(course_reader, h_args, expected=403)
    srv(household_reader, h_args, expected=403)
    if args.sk101_coexistence:
        sk101_available("Fictional SK101 coexistence draft")
    Path(args.output).write_text("PASS signed Household and Course extension lifecycle" +
        (" with genuine SK101 read/write coexistence" if args.sk101_coexistence else "") + "\n")


if __name__ == "__main__":
    main()
