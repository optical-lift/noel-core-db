#!/usr/bin/env python3
"""Fictional signed proof for independent operational connection and SK101.

Derived from exact #3337 probe at 7dd1f2bd3adb6abf6020f754e196f3bcdb7a8483.
All existing behavioral assertions retained; new anchor checks at three seams.

Run only against an isolated PG17 clone of the released schema.
This probe has no hosted database credentials and creates no real grant.
"""
import argparse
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
    args = parser.parse_args()
    check(re.fullmatch(r"postgresql://postgres:postgres@127[.]0[.]0[.]1:[0-9]+/postgres", args.db_url), "isolated loopback PG required")
    check(not any(os.getenv(k) for k in ("NOEL_CORE_DATABASE_URL", "DATABASE_URL", "SUPABASE_DB_URL", "SUPABASE_ACCESS_TOKEN", "SUPABASE_SERVICE_ROLE_KEY", "SUPABASE_SECRET_KEY")), "hosted credentials forbidden")
    sql = lambda statement: auth.sql(args.db_url, statement)
    check(sql("SELECT current_setting('server_version_num')::int/10000") == "17", "PG17 required")
    check(sql("SELECT NOT EXISTS(SELECT 1 FROM auth.users) AND NOT EXISTS(SELECT 1 FROM atlas.teaching_courses) AND NOT EXISTS(SELECT 1 FROM atlas.delegated_agent_authorizations)") == "t", "schema-only fixture required")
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
    import subprocess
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
    anchor_hash = "b"*64
    anchor_args = {"p_authorization": anchor_id, "p_token_hash": anchor_hash}
    blocked_http(anchor_issue, anchor_args, tokens["owner"])
    blocked_http(anchor_context, {"p_token_hash": anchor_hash}, tokens["owner"])
    blocked_http(anchor_context, {"p_token_hash": anchor_hash})
    check(context(anchor_hash) is None, "unissued credential denied")
    issue = srv(anchor_issue, anchor_args)
    check(issue["authorizationId"] == anchor_id and issue["replayed"] is False, "independent credential")
    check(srv(anchor_issue, anchor_args)["credentialId"] == issue["credentialId"], "exact credential retry")
    assert_context(anchor_hash)

    if task_command_count == "6":
        task_search = "shared_atlas_personal_task_search_service_v1"
        task_read = "shared_atlas_personal_task_read_service_v1"
        task_create = "shared_atlas_personal_task_create_service_v1"
        task_update = "shared_atlas_personal_task_update_service_v1"
        task_completion = "shared_atlas_personal_task_completion_service_v1"
        task_remove = "shared_atlas_personal_task_remove_service_v1"
        wrong_hash = "c"*64
        srv(task_read, {"p_token_hash":wrong_hash,"p_task_id":uid()}, expected=403)
        blocked_http(task_read, {"p_token_hash":anchor_hash,"p_task_id":uid()}, tokens["owner"])
        source_action = uid()
        original_sentence = "Fictional owner Task lifecycle " + source_action[:8]
        created = srv(task_create, {"p_token_hash":anchor_hash,"p_sentence":original_sentence,
            "p_due_date":"2099-04-05","p_source_action_id":source_action})
        check(created.get("ok") is True and created.get("contractVersion")=="atlas_task_create_v1",
            "native Task creation receipt")
        task_id = str(uuid.UUID(created["task"]["id"]))
        check(created["task"]["sentence"]==original_sentence and created["task"]["dueDate"]=="2099-04-05"
            and created["task"]["status"]=="open", "Task created with exact native values")
        owned = srv(task_read, {"p_token_hash":anchor_hash,"p_task_id":task_id})
        check(owned.get("contractVersion")=="personal_task_text_date_read_v1"
            and owned["taskId"]==task_id and owned["sentence"]==original_sentence
            and owned["dueDate"]=="2099-04-05" and owned["status"]=="open" and owned["canEdit"] is True,
            "independent canonical Task retrieval")
        rpc("read_personal_task_text_date_self_api_v1", {"p_task_id":task_id}, "outsider", 403)
        found = srv(task_search, {"p_token_hash":anchor_hash,"p_query":source_action[:8],
            "p_status":"open","p_include_archived":False,"p_limit":20,"p_offset":0})
        check(found.get("contractVersion")=="atlas_personal_task_search_v1"
            and len(found["items"])==1 and found["items"][0]["taskId"]==task_id,
            "canonical Task search returns exactly the owner record")
        changed_sentence = original_sentence + " updated"
        changed = srv(task_update, {"p_token_hash":anchor_hash,"p_task_id":task_id,
            "p_expected_revision":0,"p_change_sentence":True,"p_new_sentence":changed_sentence,
            "p_change_due_date":True,"p_new_due_date":"2099-04-07"})
        check(changed.get("contractVersion")=="personal_task_text_date_amend_v1"
            and changed["taskId"]==task_id and changed["sentence"]==changed_sentence
            and changed["dueDate"]=="2099-04-07" and changed["amendmentRevision"]==1,
            "native Task edit and reschedule")
        reread = srv(task_read, {"p_token_hash":anchor_hash,"p_task_id":task_id})
        check(reread["sentence"]==changed_sentence and reread["dueDate"]=="2099-04-07"
            and reread["amendmentRevision"]==1, "Task changes independently retrieved")
        completed = srv(task_completion, {"p_token_hash":anchor_hash,"p_task_id":task_id,"p_done":True})
        check(completed.get("contractVersion")=="atlas_task_completion_v1"
            and completed["task"]["id"]==task_id and completed["task"]["status"]=="done",
            "native Task completion")
        reopened = srv(task_completion, {"p_token_hash":anchor_hash,"p_task_id":task_id,"p_done":False})
        check(reopened["task"]["id"]==task_id and reopened["task"]["status"]=="open",
            "native Task reopen")
        removed = srv(task_remove, {"p_token_hash":anchor_hash,"p_task_id":task_id})
        check(removed.get("contractVersion")=="personal_task_permanent_delete_v1"
            and removed["deletedTaskId"]==task_id and removed["permanentlyDeleted"] is True,
            "eligible original Task permanently removed")
        srv(task_read, {"p_token_hash":anchor_hash,"p_task_id":task_id}, expected=403)
        absent = srv(task_search, {"p_token_hash":anchor_hash,"p_query":source_action[:8],
            "p_status":None,"p_include_archived":True,"p_limit":20,"p_offset":0})
        check(all(item["taskId"]!=task_id for item in absent["items"]),
            "removed Task absent from independent search")
        check(sql(f"SELECT count(*) FROM atlas.task_entries WHERE id='{task_id}'")=="0",
            "canonical Task row removed")
    check(context("z"*64) is None and context("f"*64) is None, "malformed and unknown digest denied")
    legacy = rpc("shared_private_atlas_carrier_enroll_standing_self_api_v1", {"p_course_id":course})["authorizationId"]
    legacy_hash = "a"*64
    srv("shared_private_atlas_carrier_issue_service_v1", {"p_authorization_id":legacy,"p_token_hash":legacy_hash})
    enroll = "shared_sk101_standing_management_enroll_self_api_v1"
    revoke = "shared_sk101_standing_management_revoke_self_api_v1"
    read, write = "teaching.course.management.read", "teaching.course.management.write"
    legacy_admit = "shared_private_atlas_carrier_admit_service_v1"
    management_admit = "shared_private_atlas_carrier_admit_management_service_v1"
    read_rpc = "shared_delegated_course_management_read_service_v1"
    write_rpc = "shared_delegated_course_management_write_service_v1"

    def admitted(command, target=course):
        return srv(management_admit, {"p_token_hash": legacy_hash, "p_command": command, "p_course": target})

    def draft(operation, target_unit=None):
        return srv(read_rpc, {"p_token_hash": legacy_hash, "p_course": course,
                              "p_operation": operation, "p_unit": target_unit})

    def packet(operation, revision, payload, target_unit=None):
        return {"p_token_hash": legacy_hash, "p_course": course, "p_operation": operation,
                "p_unit": target_unit, "p_request": uid(), "p_expected_revision": revision,
                "p_payload": payload}

    check(context(legacy_hash) is None, "Course bearer cannot discover operational context")
    check(not srv(legacy_admit, {"p_token_hash": anchor_hash}), "operational bearer cannot use legacy admission")
    check(not srv(management_admit, {"p_token_hash": anchor_hash,"p_command": read,"p_course": course}),
          "operational bearer cannot use Course management")
    srv(anchor_issue, {"p_authorization": anchor_id,"p_token_hash": legacy_hash}, 403)
    srv(anchor_issue, {"p_authorization": legacy,"p_token_hash": "e"*64}, 403)
    rpc(anchor_revoke, {"p_authorization": anchor_id}, "outsider", 403)
    rpc(anchor_revoke, {"p_authorization": legacy}, expected=403)
    rpc("shared_private_atlas_carrier_revoke_self_api_v2", {"p_authorization_id": anchor_id}, expected=403)
    check(rpc(anchor_revoke, {"p_authorization": anchor_id})["state"] == "revoked", "signed anchor revoke")
    check(context(anchor_hash) is None, "revoked anchor denied")
    check(rpc(anchor_revoke, {"p_authorization": anchor_id})["replayed"] is True, "exact anchor revoke retry")
    replacement = rpc(anchor_enroll,{})
    anchor_id = str(uuid.UUID(replacement["authorizationId"]))
    anchor_hash = "c"*64
    srv(anchor_issue, {"p_authorization": anchor_id,"p_token_hash": anchor_hash})
    assert_context(anchor_hash)
    check(context("b"*64) is None, "old credential stays revoked after enrollment")
    check(srv(legacy_admit, {"p_token_hash": legacy_hash}) is True, "legacy admitted")
    check(not admitted(read) and not admitted(write), "credential alone has no management authority")
    rpc(enroll, {"p_course": course, "p_command": read}, "outsider", 403)
    rpc(enroll, {"p_course": foreign, "p_command": read}, expected=400)
    rpc(enroll, {"p_course": course, "p_command": "teaching.course.authoring.save_draft"}, expected=400)
    with ThreadPoolExecutor(max_workers=2) as pool:
        access = list(pool.map(lambda _: rpc(enroll, {"p_course": course, "p_command": read}), range(2)))
    check(access[0]["authorizationId"] == access[1]["authorizationId"], "serialized enrollment")
    check(admitted(read) and not admitted(write) and not admitted(read, foreign), "independent exact read grant")
    write_id = rpc(enroll, {"p_course": course, "p_command": write})["authorizationId"]
    check(srv(legacy_admit, {"p_token_hash": legacy_hash}) is True, "legacy survives standing enrollment")

    rpc(revoke, {"p_authorization": write_id, "p_command": write})
    check(not admitted(write) and admitted(read), "pre-seal write revocation preserves read")
    check(srv(legacy_admit, {"p_token_hash": legacy_hash}) is True, "legacy survives pre-seal revocation")
    write_id = rpc(enroll, {"p_course": course, "p_command": write})["authorizationId"]
    check(not srv(management_admit, {"p_token_hash": "d"*64, "p_command": write,
                                     "p_course": course}), "unknown credential denied")

    unit2 = uid()
    sql(f"""INSERT INTO atlas.teaching_course_units(unit_id,course_id,create_request_id,kind,title,display_position,
      created_by_person_entity_id,created_by_auth_user_id)
      VALUES('{unit2}','{course}',gen_random_uuid(),'lesson','Second',2,'{person(101)}','{person(1)}')""")
    activity = uid()
    first_body = f"## Question {{#titus-activity:{activity}}}\n\nWhat belongs to the first edition?"
    seed = srv(write_rpc, packet("unit_subsection_save", 0, {
        "baseText": "", "selectionStart": 0, "selectionEnd": 0, "replacement": first_body}, unit))
    srv(write_rpc, packet("unit_subsection_save", 0, {
        "baseText": "", "selectionStart": 0, "selectionEnd": 0, "replacement": "Second sealed Unit."}, unit2))
    srv(write_rpc, packet("course_material_save", 0, {"text": "First edition manuscript"}))
    publish = "shared_teaching_course_definition_publish_self_api_v1"
    seal = "shared_teaching_course_curriculum_seal_self_api_v1"
    publication = {"p_course_id": course, "p_request_id": uid(), "p_title": "Fictional edition one",
                   "p_summary": "Disposable clone.", "p_outcomes": ["Verify published edition isolation."]}
    version = str(uuid.UUID(rpc(publish, publication)["courseVersionId"]))
    sealed = rpc(seal, {"p_course_id": course, "p_course_version_id": version, "p_request_id": uid()})
    snapshot = str(uuid.UUID(sealed["snapshotId"]))

    invitation = rpc("shared_teaching_private_study_invite_self_api_v1", {
        "p_course_id": course, "p_learner_person_entity_id": person(102),
        "p_request_id": uid(), "p_expires_at": None})["invitationId"]
    rpc("shared_teaching_private_study_respond_self_api_v1", {
        "p_invitation_id": invitation, "p_request_id": uid(), "p_decision": "accept"}, "outsider")
    rpc("shared_teaching_private_study_unit_decide_self_api_v1", {
        "p_invitation_id": invitation, "p_unit_id": unit, "p_request_id": uid(),
        "p_decision": "allow", "p_course_version_id": version})
    answer = {"p_invitation": invitation, "p_unit": unit, "p_snapshot": snapshot,
              "p_unit_revision": seed["revisionId"], "p_activity": activity}
    saved = rpc("shared_teaching_private_study_answer_save_self_api_v1", {
        **answer, "p_request": uid(), "p_expected_revision": 0,
        "p_text": "A fictional answer to the sealed question."}, "outsider")
    submission = rpc("shared_teaching_private_answer_submit_self_api_v1", {
        "p_answer_revision_id": saved["answerRevisionId"], "p_reviewer_person_id": person(101),
        "p_request_id": uid()}, "outsider")["submissionId"]

    def published_state():
        return {
            "snapshot": sql(f"SELECT curriculum_payload::text FROM atlas.teaching_course_version_curriculum_snapshots WHERE snapshot_id='{snapshot}'"),
            "delivery": rpc("shared_teaching_private_study_delivery_self_api_v1", {"p_course_id": course}),
            "index": rpc("shared_teaching_private_study_index_self_api_v1", {"p_invitation_id": invitation}, "outsider"),
            "unit": rpc("shared_teaching_private_study_sealed_unit_read_self_api_v1", {
                "p_invitation_id": invitation, "p_unit_id": unit}, "outsider"),
            "answer": rpc("shared_teaching_private_study_answer_read_self_api_v1", answer, "outsider"),
            "context": rpc("shared_teaching_private_answer_question_context_self_api_v1", {
                "p_submission_id": submission, "p_mode": "learner"}, "outsider"),
        }

    before = published_state()
    check("What belongs to the first edition?" in before["snapshot"], "first edition has substantive material")
    check(srv(legacy_admit, {"p_token_hash": legacy_hash}) is False, "released legacy write fence after seal")
    check(admitted(read) and admitted(write), "standing read and write after seal")

    assert_context(anchor_hash)
    check(published_state() == before, "independent context does not mutate published state")
    check(not srv(management_admit, {"p_token_hash": anchor_hash,"p_command": read,"p_course": course}),
          "operational credential denied even with Course read grant present")
    check(not srv(management_admit, {"p_token_hash": anchor_hash,"p_command": write,"p_course": course}),
          "operational credential denied even with Course write grant present")

    def mutate(request):
        result = srv(write_rpc, request)
        check(srv(write_rpc, request) == result, "exact request replay")
        check(published_state() == before, f"sealed edition changed after {request['p_operation']}")
        return result

    mutate(packet("course_title_save", 0, {"expectedTitle": "Fictional SK101", "title": "Draft title"}))
    check(draft("course_title_read")["title"] == "Draft title", "Course title readback")
    mutate(packet("unit_title_save", 0, {"expectedTitle": "Original", "title": "Draft Unit"}, unit))
    check(draft("unit_title_read", unit)["title"] == "Draft Unit", "Unit title readback")
    mutate(packet("course_material_save", 1, {"text": "Second draft manuscript"}))
    check(draft("course_material_read")["material"]["text"] == "Second draft manuscript", "manuscript readback")
    mutate(packet("unit_move", 0, {"position": 1}, unit2))
    check(draft("unit_outline_read")["units"][0]["unitId"] == unit2, "ordering readback")
    members = [{"unitId": unit2, "classUnitId": unit, "depth": "foundational"}]
    mutate(packet("composition_save", 0, {"members": members}))
    check(draft("composition_read")["members"] == members, "composition readback")
    removal = packet("composition_save", 1, {"members": []})
    srv(write_rpc, removal, 403)
    confirmation = {"p_course": course, "p_request": removal["p_request"], "p_base_revision": 1,
                    "p_members": []}
    confirm = "shared_sk101_confirm_composition_removal_self_api_v1"
    rpc(confirm, confirmation, "outsider", 403)
    rpc(confirm, {**confirmation, "p_members": members}, expected=400)
    status, error = auth.rpc(api, anon, confirm, {**confirmation, "p_base_revision": 2}, tokens["owner"])
    check(status == 500 and error.get("code") == "40001", "stale confirmation")
    rpc(confirm, confirmation, expected=204)
    rpc(confirm, confirmation, expected=204)
    srv(write_rpc, {**removal, "p_request": uid()}, 403)
    changed_members = [{**members[0], "depth": "advanced"}]
    srv(write_rpc, {**removal, "p_payload": {"members": changed_members}}, 403)
    mutate(removal)
    srv(write_rpc, {**removal, "p_payload": {"members": members}}, 409)
    check(draft("composition_read")["members"] == [], "confirmed removal readback")

    mutate(packet("unit_subsection_save", 1, {"baseText": first_body, "selectionStart": 0,
                 "selectionEnd": len(first_body), "replacement": "Draft-only Unit text"}, unit))
    recovered = mutate(packet("revision_recover", 2, {"revisionId": seed["revisionId"]}, unit))
    check(recovered["sourceRevisionId"] == seed["revisionId"], "historical revision recovery")

    review = "shared_sk101_review_edition_self_api_v1"
    reviewed = "shared_sk101_publish_reviewed_edition_self_api_v1"
    stale = rpc(review, {"p_course_id": course})
    competitors = [packet("course_material_save", 2, {"text": title}) for title in ("Winner A", "Winner B")]
    with ThreadPoolExecutor(max_workers=2) as pool:
        outcomes = list(pool.map(lambda args: auth.rpc(api, service, write_rpc, args, service), competitors))
    check(sorted(status for status, _ in outcomes) == [200, 500] and
          any(value.get("code") == "40001" for status, value in outcomes if status == 500),
          "concurrent stale revision rejected")
    check(published_state() == before, "concurrent draft writes preserve edition one")

    rpc(revoke, {"p_authorization": write_id, "p_command": write})
    check(not admitted(write) and admitted(read), "write revocation preserves standing read")
    rpc(revoke, {"p_authorization": access[0]["authorizationId"], "p_command": read})
    check(not admitted(read) and not admitted(write), "both standing grants revoked")
    check(srv(legacy_admit, {"p_token_hash": legacy_hash}) is False, "revocation does not reopen legacy write")
    check(published_state() == before, "revocation preserves edition one")
    check(sql(f"""SELECT count(*) FROM atlas.teaching_courses c
        JOIN atlas.teaching_course_units u ON u.course_id=c.id
        WHERE c.id='{foreign}' AND c.name='Fictional other Course'
          AND u.unit_id='{wrong_unit}' AND u.title='Keep this' AND u.display_position=1
          AND NOT EXISTS (SELECT 1 FROM atlas.teaching_course_unit_revisions r WHERE r.unit_id=u.unit_id)
          AND NOT EXISTS (SELECT 1 FROM atlas.teaching_course_manuscript_revisions r WHERE r.course_id=c.id)""")
        == "1", "unrelated Course and Unit unchanged")

    reviewed_args = {"p_course_id": course, "p_request_id": uid(), "p_reviewed_revision": stale}
    status, error = auth.rpc(api, anon, reviewed, reviewed_args, tokens["owner"])
    check(status == 500 and error.get("code") == "40001", "stale reviewed draft denied")
    reviewed_args["p_reviewed_revision"] = rpc(review, {"p_course_id": course})
    rpc(reviewed, reviewed_args, "outsider", 403)
    status, _ = auth.rpc(api, service, reviewed, reviewed_args, service)
    check(status in (401, 403, 404), "carrier service cannot publish")
    edition = rpc(reviewed, reviewed_args)
    check(edition["courseId"] == course and edition["courseVersionId"] != version, "same Course, new edition")
    check(rpc(reviewed, reviewed_args)["snapshotId"] == edition["snapshotId"], "exact publication replay")
    new_snapshot = str(uuid.UUID(edition["snapshotId"]))
    payload = json.loads(sql(f"SELECT curriculum_payload::text FROM atlas.teaching_course_version_curriculum_snapshots WHERE snapshot_id='{new_snapshot}'"))
    approved = reviewed_args["p_reviewed_revision"]
    check(payload["versionNo"] == 2 and payload["definition"]["title"] == approved["title"] and
          all(payload[key] == approved[key] for key in ("manuscript", "units", "composition")), "approved draft sealed exactly")
    after = published_state()
    check(all(after[key] == before[key] for key in before if key != "delivery"),
          "new publication preserves first snapshot and learner results")
    check(all(item in after["delivery"]["editions"] for item in before["delivery"]["editions"]),
          "delivery retains original sealed edition")
    # Revoke the original authorization after the baseline has finished. Its
    # post-seal write fence is expected; independent context must still work.
    check(rpc("shared_private_atlas_carrier_revoke_self_api_v2",
          {"p_authorization_id":legacy})["state"] == "revoked", "signed legacy revoke")
    assert_context(anchor_hash)
    check(published_state() == after, "legacy revocation/context preserve editions and learner state")
    check(rpc(anchor_revoke, {"p_authorization":anchor_id})["state"] == "revoked", "final signed anchor revoke")
    check(context(anchor_hash) is None, "both anchors independently revoked")
    check(published_state() == after, "final revocation preserves editions and learner state")
    Path(args.output).write_text("PASS signed independent operational anchor and unchanged SK101 baseline, reviewed edition and revocation isolation\n")


if __name__ == "__main__":
    main()
