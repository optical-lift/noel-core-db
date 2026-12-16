#!/usr/bin/env python3
"""Fictional signed proof for full Course authoring on the existing operational connection.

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
                        "-f", str(Path(__file__).resolve().parents[1] / "atlas_operational_household_course_native_cores_v1" / "sk101_course_identity_local_only.sql")],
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


    # The production-independent schema fixture now has an original Course
    # and a second same-owner Course. Establish the full standing authoring
    # group once, then create another original through that same authorization.
    foreign_course = uid()
    sql(f"""INSERT INTO atlas.teaching_courses(id,course_key,name,status,created_by_person_entity_id,created_by_auth_user_id,create_request_id)
      VALUES('{foreign_course}','fictional-other-person-course','Other Person Course','active','{person(102)}','{person(2)}',gen_random_uuid())""")
    reader = "shared_atlas_private_course_authoring_read_service_v1"
    writer = "shared_atlas_private_course_authoring_write_service_v1"
    enroll = "shared_atlas_operational_extension_enroll_self_v1"
    group = {"p_group":"private_course_authoring"}
    def read(operation, course_id=None, unit_id=None, revision_id=None, reference=None, expected=200, digest=None):
        return srv(reader, {"p_token_hash":digest or anchor_hash,"p_operation":operation,"p_course":course_id,
            "p_unit":unit_id,"p_revision":revision_id,"p_reference":reference},expected)
    def packet(operation,payload,course_id=None,unit_id=None,expected_revision=None,request_id=None):
        return {"p_token_hash":anchor_hash,"p_operation":operation,"p_course":course_id,"p_unit":unit_id,
            "p_request":request_id or uid(),"p_expected_revision":expected_revision,"p_payload":payload}
    def write(operation,payload,course_id=None,unit_id=None,expected_revision=None,request_id=None,expected=200):
        return srv(writer,packet(operation,payload,course_id,unit_id,expected_revision,request_id),expected)
    def deny_write(p, code):
        status,value = auth.rpc(api,service,writer,p,service)
        check(status != 200 and isinstance(value,dict) and value.get("code")==code, "exact source rejection: "+code)
    read("catalog",expected=403)
    rpc(enroll,group,"outsider",403)
    blocked_http(enroll,group)
    grant = rpc(enroll,group)
    grant_id = grant["authorizationId"]
    check(grant["anchorId"]==anchor_id and rpc(enroll,group)["authorizationId"]==grant_id,"one standing authoring authorization")
    check(sql("SELECT count(*) FROM atlas.delegated_agent_credentials")=="1","same existing credential")
    check(any(g["group"]=="private_course_authoring" and g["state"]=="authorized" for g in rpc("shared_atlas_operational_extensions_status_self_v3",{})["groups"]),"signed standing status")
    read("catalog",digest="f"*64,expected=403)
    blocked_http(reader,{"p_token_hash":anchor_hash,"p_operation":"catalog","p_course":None,"p_unit":None,"p_revision":None,"p_reference":None},tokens["owner"])
    catalog=read("catalog")
    check(catalog==rpc("shared_teaching_course_catalog_self_api_v1",{}),"native/delegated catalog parity")
    check({course,foreign}.issubset({x["courseId"] for x in catalog["courses"]}),"all owned Courses visible")
    check(foreign_course not in {x["courseId"] for x in catalog["courses"]},"other Person Course invisible")
    read("unit_outline_read",foreign_course,expected=403)
    deny_write(packet("unit_create",{"kind":"lesson","title":"Must not write"},foreign_course),"42501")
    read("unit_material_read",course,wrong_unit,expected=403)

    p=packet("course_create",{"title":"Fictional complete authoring Course"})
    created=srv(writer,p);new_course=created["courseId"]
    check(srv(writer,p)==created,"same exact source receipt on retry")
    deny_write({**p,"p_payload":{"title":"Changed retry"}},"23505")
    check(new_course not in (course,foreign,foreign_course),"new original identity")
    check(read("course_title_read",new_course)["title"]=="Fictional complete authoring Course","new Course immediately manageable")
    check(read("unit_outline_read",foreign)["units"][0]["unitId"]==wrong_unit,"other existing Course manageable")
    other_unit=write("unit_create",{"kind":"lesson","title":"Another existing Course lesson"},foreign)["unitId"]
    check(read("unit_material_read",foreign,other_unit)["unit"]["unitId"]==other_unit,"same grant across existing and new Courses")
    read("unit_material_read",new_course,other_unit,expected=403)

    u1=write("unit_create",{"kind":"lesson","title":"Class one"},new_course)["unitId"]
    u2=write("unit_create",{"kind":"assignment","title":"Assignment"},new_course)["unitId"]
    check(write("course_title_save",{"title":"Fictional edited Course","expectedTitle":"Fictional complete authoring Course"},new_course,expected_revision=0)["receipt"]["revisionNumber"]==1,"Course title save")
    check(write("unit_title_save",{"title":"Class one revised","expectedTitle":"Class one"},new_course,u1,0)["receipt"]["revisionNumber"]==1,"Unit title save")
    deny_write(packet("unit_title_save",{"title":"Stale edit","expectedTitle":"Class one revised"},new_course,u1,0),"40001")
    check(read("unit_title_read",new_course,u1)["title"]=="Class one revised","title readback")
    write("course_material_save",{"text":"Fictional Course manuscript"},new_course,expected_revision=0)
    check(read("course_material_read",new_course)["material"]["text"]=="Fictional Course manuscript","Course manuscript readback")
    first=write("unit_material_save",{"text":"A😀B"},new_course,u1,0)["receipt"]
    second=write("unit_subsection_save",{"baseText":"A😀B","selectionStart":1,"selectionEnd":2,"replacement":"X"},new_course,u1,1)["receipt"]
    check(read("unit_material_read",new_course,u1)["material"]["text"]=="AXB","Unicode subsection readback")
    check(rpc("shared_teaching_course_unit_read_self_api_v1",{"p_unit_id":u1})==read("unit_material_read",new_course,u1),"native/delegated Unit parity")
    history=read("revision_history_read",new_course,u1)["revisions"]
    check([x["revisionNumber"] for x in history]==[1,2],"revision history")
    comparison=read("revision_compare",new_course,u1,first["revisionId"],second["revisionId"])
    check(comparison["same"] is False,"exact historical comparison")
    write("revision_recover",{"revisionId":first["revisionId"]},new_course,u1,2)
    check(read("unit_material_read",new_course,u1)["material"]["text"]=="A😀B","history recovery appends original text")
    write("unit_move",{"position":1},new_course,u2,0)
    check(read("unit_outline_read",new_course)["units"][0]["unitId"]==u2,"Unit order readback")
    members=[{"unitId":u2,"classUnitId":u1,"depth":"foundational"}]
    write("composition_save",{"members":members},new_course,expected_revision=0)
    check(read("composition_read",new_course)["members"]==members,"composition readback")
    removal=packet("composition_save",{"members":[]},new_course,expected_revision=1)
    deny_write(removal,"42501")
    signed={"p_course":new_course,"p_request":removal["p_request"],"p_base_revision":1,"p_members":[]}
    rpc("shared_teaching_confirm_composition_removal_self_v1",signed,"outsider",403)
    rpc("shared_teaching_confirm_composition_removal_self_v1",signed,expected=204)
    check(srv(writer,removal)["receipt"]["members"]==[],"exact removal approval works for new Course")
    check(len(read("unit_outline_read",new_course)["units"])==2,"removal does not delete original Units")
    check(read("pending_proposals_read",new_course)["proposals"]==[],"pending proposal read")
    check(int(sql(f"SELECT count(*) FROM atlas.agent_command_invocations WHERE authorization_id='{grant_id}' AND command_key='teaching.private.course.authoring.write' AND invocation_state='succeeded'"))>=10,"source invocation provenance")
    check(sql(f"SELECT count(*) FROM atlas.teaching_course_unit_revisions WHERE unit_id='{u1}' AND recorded_by_person_entity_id='{person(101)}' AND recorded_by_auth_user_id='{person(1)}'")=="3","actual native actor and revision history")
    # A signed extension revocation must leave the existing connection intact.
    check(rpc("shared_atlas_operational_extension_revoke_self_v1",{"p_authorization":grant_id})["state"]=="revoked","independent revocation")
    read("catalog",expected=403)
    assert_context(anchor_hash)
    check(rpc("shared_teaching_course_unit_read_self_api_v1",{"p_unit_id":u1})["material"]["text"]=="A😀B","native access and original material preserved")
    Path(args.output).write_text("PASS signed full private Course authoring across existing and newly created originals; exact revision, provenance, isolation and revocation\n")

if __name__=="__main__":
    main()
