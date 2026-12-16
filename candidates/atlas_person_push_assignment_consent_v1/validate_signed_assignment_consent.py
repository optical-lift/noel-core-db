#!/usr/bin/env python3
"""Consent acceptance extends exact accepted notification-source driver ff82a78a3963e50a3ffa565823f1f75449728006.
Genuine independent GoTrue sessions + delegated assignment service.
Only a fresh local schema clone with Task, Household/Course, assignment migrations
and exact command registry installed. Never use live credentials or fabricate JWTs.
"""
import argparse, base64, hashlib, importlib.util, json, os, re, subprocess, time, uuid
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
helper=Path(__file__).resolve().parents[2]/"scripts/validate-atlas-c1-signed-http.py"
spec=importlib.util.spec_from_file_location("local_auth",helper)
auth=importlib.util.module_from_spec(spec)
spec.loader.exec_module(auth)
def check(ok,label):
    if not ok: raise AssertionError(label)
def uid(): return str(uuid.uuid4())
def person(n): return f"f6b00000-0000-4000-8000-{n:012d}"
def main():
    p=argparse.ArgumentParser()
    p.add_argument("--db-url",required=True)
    p.add_argument("--output",required=True)
    args=p.parse_args()
    check(re.fullmatch(r"postgresql://postgres:postgres@127[.]0[.]0[.]1:[0-9]+/postgres",args.db_url),"Local PG only")
    check(not any(os.getenv(k) for k in ("NOEL_CORE_DATABASE_URL","DATABASE_URL","SUPABASE_DB_URL","SUPABASE_ACCESS_TOKEN","SUPABASE_SERVICE_ROLE_KEY","SUPABASE_SECRET_KEY")),"Hosted credentials forbidden")
    local=dict(line.split("=",1) for line in subprocess.run(["supabase","status","-o","env"],capture_output=True,text=True,check=True).stdout.splitlines() if "=" in line)
    check(local.get("DB_URL","").strip().strip('"')==args.db_url,"Exact same local Supabase stack required")
    api,anon=auth.local_status()
    service=(local.get("SERVICE_ROLE_KEY") or local.get("SUPABASE_SERVICE_ROLE_KEY") or "").strip().strip('"')
    check(bool(service),"Local service key required")
    sql=lambda q:auth.sql(args.db_url,q)
    check(sql("SELECT current_setting('server_version_num')::int/10000")=="17","PG17 required")
    check(sql("SELECT NOT EXISTS(SELECT 1 FROM auth.users) AND NOT EXISTS(SELECT 1 FROM atlas.task_entries) AND NOT EXISTS(SELECT 1 FROM atlas.delegated_agent_authorizations) AND NOT EXISTS(SELECT 1 FROM atlas.delegated_agent_credentials)")=="t","Fresh fictional database required")
    check(sql("SELECT to_regprocedure('atlas.person_push_assignment_source_internal_v1(uuid)') IS NOT NULL")=="t","Exact notification admission candidate required")
    for role in ("anon","authenticated","service_role"):
        check(sql(f"SELECT has_function_privilege('{role}','atlas.person_push_assignment_source_internal_v1(uuid)','EXECUTE')")=="f","Private source ACL")
    def source(event):
        event=str(uuid.UUID(event))
        return json.loads(sql(f"SELECT coalesce(atlas.person_push_assignment_source_internal_v1('{event}'::uuid)::text,'null')"))
    def admitted(event,task,initial,current):
        r=source(event)
        check(isinstance(r,dict) and set(r)=={"contractVersion","assignmentEventId","taskId","assignmentRevision","currentRevision","recipientPersonId","recipientAuthUserId","recordedAt","amendmentRevision","deliveryAuthorized"},"Exact minimal admission receipt")
        check(r["contractVersion"]=="atlas_person_push_assignment_source_v1" and r["assignmentEventId"]==event and r["taskId"]==task and r["assignmentRevision"]==initial and r["currentRevision"]==current and r["recipientPersonId"]==person(102) and r["recipientAuthUserId"]==person(2) and r["deliveryAuthorized"] is False,"Current source evidence only, no send authority")
        return r
    check(sql("SELECT count(*) FROM atlas.agent_command_definitions WHERE command_key LIKE 'personal.assignment.%'")=="5","Exact candidate registry required")
    check(sql("SELECT count(*) FROM atlas.agent_command_definitions WHERE command_key='operational.context.discover' OR command_key LIKE 'personal.task.%' OR command_key IN ('personal.household.members.read','personal.household.member.upsert','teaching.private.course.catalog','teaching.private.course.create')")=="11","Released prerequisite registry required")
    for name, n in (("course-owner", 1), ("course-peer", 2), ("course-outsider", 3)):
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
    sql(f"""INSERT INTO atlas.personal_atlas_access_grants(principal_id,grant_kind,basis)
      SELECT id,'disposable_test','{{"cloneOnly":true}}' FROM atlas.principals WHERE id IN ('{person(201)}','{person(202)}','{person(203)}');
      INSERT INTO personal.atlases(person_entity_id,atlas_state,native)
      SELECT e.id,'active',true FROM reality.entities e WHERE e.id IN ('{person(101)}','{person(102)}','{person(103)}')
      AND NOT EXISTS(SELECT 1 FROM personal.atlases a WHERE a.person_entity_id=e.id);
      INSERT INTO atlas.delegated_agent_carriers(stable_key,display_name,carrier_kind,provider_key,metadata)
      VALUES('chatgpt_atlas_private','Fictional private Atlas carrier','ai_agent','openai',
      jsonb_build_object('pluginId','plugin_asdk_app_sites_4c5c75d7fb808191a0f80e42ba2ce6e1','ownerPrincipalId','{person(201)}'));
      INSERT INTO titus.course_authoring_access_grants(person_entity_id,grant_source_auth_user_id,grant_kind,grant_source_receipt,state,granted_at)
      VALUES('{person(101)}','{person(1)}','private_pilot','fictional-assignment-proof','active',now());""")
    home,member=uid(),uid()
    sql(f"""INSERT INTO atlas.households(id,principal_id,stable_key,name,timezone,status)
      VALUES('{home}','{person(201)}','fictional-assignment-home','Fictional assignment Home','America/Chicago','active');
      INSERT INTO atlas.household_members(id,household_id,display_name,active)
      VALUES('{member}','{home}','Fictional recipient',true);
      NOTIFY pgrst,'reload schema';""")
    tokens={}
    for who,n in (("owner",1),("peer",2),("outsider",3)):
        token,claims=auth.sign_in(api,anon,"course-"+who)
        check(claims["sub"]==person(n),"Distinct actual signed Person")
        check(sql(f"SELECT count(*) FROM auth.sessions WHERE id='{uuid.UUID(claims['session_id'])}' AND user_id='{person(n)}'")=="1","Persisted actual GoTrue session")
        tokens[who]=token
    def raw(name,payload,role="owner"):
        key=service if role=="service" else anon
        return auth.rpc(api,key,name,payload,service if role=="service" else tokens.get(role))
    def ok(name,payload,role="owner"):
        code,v=raw(name,payload,role)
        check(code==200 and isinstance(v,dict),f"{name} unexpected HTTP {code}; SQL code {v.get('code') if isinstance(v,dict) else 'non-object'}")
        return v
    def deny(name,payload,role="owner",codes=("42501",)):
        code,v=raw(name,payload,role)
        check(code>=400 and isinstance(v,dict) and v.get("code") in codes,f"{name} expected denial {codes}; HTTP {code}, code {v.get('code') if isinstance(v,dict) else 'non-object'}")
    for _ in range(20):
        code,_=raw("shared_atlas_operational_extensions_status_self_v2",{})
        if code==200:break
        time.sleep(.5)
    else:raise AssertionError("Local REST schema not ready")
    anchor=ok("shared_atlas_operational_connection_enroll_self_v1",{})["authorizationId"]
    raw_token=base64.urlsafe_b64encode(os.urandom(32)).decode().rstrip("=")
    digest=hashlib.sha256(raw_token.encode()).hexdigest()
    ok("shared_atlas_operational_connection_issue_service_v1",{"p_authorization":anchor,"p_token_hash":digest},"service")
    def srv(method,payload=None):
        return ok("shared_atlas_personal_assignment_"+method+"_service_v1",{"p_token_hash":digest,**(payload or {})},"service")
    def srvdeny(method,payload=None,codes=("42501",)):
        return deny("shared_atlas_personal_assignment_"+method+"_service_v1",{"p_token_hash":digest,**(payload or {})},"service",codes)
    srvdeny("people")
    groups={}
    for group in ("household_members","private_courses","personal_assignments"):
        receipt=ok("shared_atlas_operational_extension_enroll_self_v1",{"p_group":group})
        check(receipt["anchorId"]==anchor and receipt["group"]==group,"Signed independent group")
        groups[group]=receipt["authorizationId"]
    check(len(set(groups.values()))==3,"Distinct grant identities")
    check(sql("SELECT count(*) FROM atlas.delegated_agent_credentials")=="1","Existing single credential")
    check({g["group"]:g["state"] for g in ok("shared_atlas_operational_extensions_status_self_v2",{})["groups"]}=={g:"authorized" for g in groups},"Signed group readback")
    choices="personal_connected_task_choices_self_api_v1"
    native_create="create_connected_personal_task_initial_details_self_api_v1"
    read="read_personal_task_assignment_self_api_v1"
    change="change_personal_task_assignment_self_api_v1"
    day={"p_date":"2030-11-04"}
    sent={"p_limit":100,"p_before_id":None}
    check(srv("people")==ok(choices,{}) and not srv("people")["items"],"No unaccepted relationship disclosed")
    def payload(target):return {"p_sentence":"Fictional assigned original","p_due_date":day["p_date"],"p_recipient_person_id":target,"p_source_action_id":uid(),"p_details":"Fictional initial details"}
    def count():return sql("SELECT count(*) FROM atlas.task_entries")
    before=count()
    srvdeny("create",payload(person(102)))
    check(count()==before,"Unconnected target rollback")
    invite=ok("household_identity_invite_create_self_api_v1",{"p_member_id":member})
    ok("household_identity_invite_accept_self_api_v1",{"p_token":invite["token"]},"peer")
    check(srv("people")==ok(choices,{}) and [p["personId"] for p in srv("people")["items"]]==[person(102)],"Exact connected recipient parity")
    check(not ok(choices,{},"outsider")["items"],"Outsider has no peers")
    srvdeny("create",payload(person(103)))
    check(count()==before,"Foreign target rollback")
    first_args=payload(person(102))
    first=srv("create",first_args)
    tid=first["task"]["id"]
    first_event=first["assignment"]["assignmentEventId"]
    initial_source=admitted(first_event,tid,1,1)
    consent_read="atlas_person_push_assignment_consent_self_v1"
    consent_change="atlas_person_push_assignment_consent_change_self_v1"
    def consented(event):
        event=str(uuid.UUID(event))
        return json.loads(sql(f"SELECT coalesce(atlas.person_push_assignment_consented_source_internal_v1('{event}'::uuid)::text,'null')"))
    def consent(value,rev,request=None,who="peer"):
        return ok(consent_change,{"p_enabled":value,"p_expected_revision":rev,"p_request_id":request or uid()},who)
    default={"contractVersion":"atlas_person_push_assignment_consent_v1","enabled":False,"revision":0,"enabledSince":None}
    check(ok(consent_read,{},"peer")==default,"Explicit consent initially off")
    check(ok(consent_read,{},"owner")==default and ok(consent_read,{},"outsider")==default,"Independent signed consent")
    check(consented(first_event) is None,"Existing assignment not admitted without consent")
    for role in ("anon","authenticated","service_role"):
        check(sql(f"SELECT has_function_privilege('{role}','atlas.person_push_assignment_consented_source_internal_v1(uuid)','EXECUTE')")=="f","Private composed reader ACL")
    check(raw(consent_read,{},"service")[0] in (401,403),"Service cannot read Person consent")
    check(raw(consent_read,{},"anonymous")[0] in (401,403),"Anonymous cannot read consent")
    request=uid()
    enabled=consent(True,0,request)
    check(set(enabled)==set(default) and enabled["enabled"] is True and enabled["revision"]==1 and enabled["enabledSince"],"Exact signed enable receipt")
    check(consent(True,0,request)==enabled,"Signed request replay")
    check(consent(True,1)==enabled,"Same choice preserves cutoff")
    deny(consent_change,{"p_enabled":False,"p_expected_revision":0,"p_request_id":uid()},"peer",("40001",))
    deny(consent_change,{"p_enabled":True,"p_expected_revision":0,"p_request_id":request},"owner")
    check(ok(consent_read,{},"owner")==default,"Sender cannot inherit recipient consent")
    check(consented(first_event) is None,"No historical backfill after opt-in")
    retry=ok(native_create,first_args)
    check(retry["task"]["id"]==tid and retry["assignment"]["assignmentEventId"]==first["assignment"]["assignmentEventId"],"Native/delegated same original and replay")
    check(admitted(first_event,tid,1,1)==initial_source,"Same native/delegated replay preserves source admission")
    srvdeny("create",{**first_args,"p_details":"Changed fictional instructions"},("23505",))
    check(count()==str(int(before)+1),"No changed retry duplicate")
    second_args=payload(person(102))
    with ThreadPoolExecutor(max_workers=2) as pool:
        pair=list(pool.map(lambda _:srv("create",second_args),range(2)))
    sid=pair[0]["task"]["id"]
    check(sid!=tid and pair[1]["task"]["id"]==sid and pair[0]["assignment"]["assignmentEventId"]==pair[1]["assignment"]["assignmentEventId"],"Concurrent retry one original")
    check(count()==str(int(before)+2),"Two distinct originals only")
    second_event=pair[0]["assignment"]["assignmentEventId"]
    admitted(second_event,sid,1,1)
    evidence=consented(second_event)
    check(isinstance(evidence,dict) and evidence["assignmentEventId"]==second_event and evidence["consentRevision"]==1 and evidence["deliveryAuthorized"] is False and evidence["consentRecordedAt"]==enabled["enabledSince"],"New event joins exact consent, no delivery authority")
    check(consented(first_event) is None,"Old event remains held")
    def ids(name,p,role="owner"):return {x["id"] for x in ok(name,p,role)["items"]}
    check({tid,sid}<=ids("atlas_task_day_self_api_v1",day,"peer"),"Both delegated originals in actual recipient's day")
    check(not ({tid,sid}&ids("atlas_task_day_self_api_v1",day)),"Sent originals not sender active work")
    check({tid,sid}=={x["id"] for x in srv("sent",sent)["items"]},"Sender oversight exact originals")
    check(srv("sent",sent)==ok("personal_sent_original_tasks_self_api_v1",sent),"Native/delegated sent history parity")
    check(srv("read",{"p_task_id":tid})==ok(read,{"p_task_id":tid}),"Owner exact assignment readback")
    check(ok(read,{"p_task_id":tid},"peer")["primaryPersonId"]==person(102),"Recipient same responsible identity")
    deny(read,{"p_task_id":tid},"outsider")
    foreign=ok("create_atlas_task_self_api_v1",{"p_sentence":"Fictional independent peer Task","p_due_date":day["p_date"],"p_source_action_id":uid()},"peer")["task"]["id"]
    srvdeny("read",{"p_task_id":foreign})
    def revision(task,rev,primary):return {"p_task_id":task,"p_expected_revision":rev,"p_primary_person_id":primary,"p_participant_person_ids":[],"p_source_action_id":uid()}
    deny(change,revision(tid,1,person(102)),"peer")
    deny(change,revision(tid,1,person(103)),"outsider")
    revise=revision(tid,1,person(101))
    changed=srv("change",revise)
    check(changed["revision"]==2 and changed["taskId"]==tid,"Reassign same original")
    check(ok(change,revise)["assignmentEventId"]==changed["assignmentEventId"],"Native replay after delegated reassignment")
    srvdeny("change",revision(tid,1,person(102)),("PT409",))
    check(tid in ids("atlas_task_day_self_api_v1",day) and tid not in ids("atlas_task_day_self_api_v1",day,"peer"),"Reassigned native notebook projection")
    deny(read,{"p_task_id":tid},"peer")
    check(source(first_event) is None and source(changed["assignmentEventId"]) is None,"Returned responsibility invalidates old event and no self-notification")
    reassign=srv("change",revision(tid,2,person(102)))
    reassign_event=reassign["assignmentEventId"]
    admitted(reassign_event,tid,3,3)
    participant_edit={**revision(tid,3,person(102)),"p_participant_person_ids":[person(101)]}
    participant_event=ok(change,participant_edit)["assignmentEventId"]
    check(source(participant_event) is None,"Participant-only edit is not a new notification")
    admitted(reassign_event,tid,3,4)
    check(consented(reassign_event)["consentRevision"]==1,"New reassignment and participant continuity preserve consent")
    disabled=consent(False,1)
    check(disabled["enabled"] is False and disabled["revision"]==2 and disabled["enabledSince"] is None,"Signed revocation")
    check(consented(second_event) is None and consented(reassign_event) is None,"Revocation immediately denies pending sources")
    deny(consent_change,{"p_enabled":True,"p_expected_revision":0,"p_request_id":request},"peer",("40001",))
    renewed=consent(True,2)
    check(renewed["revision"]==3 and renewed["enabled"] is True,"Explicit renewed consent")
    check(consented(second_event) is None and consented(reassign_event) is None,"Renewal never resurrects earlier events")
    new_task=srv("create",payload(person(102)))
    new_event=new_task["assignment"]["assignmentEventId"]
    check(consented(new_event)["consentRevision"]==3,"New post-renewal source admitted")
    ok("set_atlas_task_done_self_api_v1",{"p_task_id":sid,"p_done":True},"peer")
    check(srv("read",{"p_task_id":sid})["task"]["status"]=="done","Recipient actual completion visible to sender")
    check(source(second_event) is None,"Completed original invalidates source")
    ok("set_atlas_task_done_self_api_v1",{"p_task_id":sid,"p_done":False},"peer")
    check(source(second_event) is None,"Reopen must not resurrect old notification")
    admitted(reassign_event,tid,3,4)
    ok("household_identity_link_disconnect_self_api_v1",{"p_member_id":member},"peer")
    check(source(reassign_event) is None,"Revoked connection invalidates pending source")
    check(consented(new_event) is None,"Revoked connection also denies consented source")
    check(ok(consent_read,{},"peer")==renewed,"Relationship revocation is distinct from private consent")
    check(sql("SELECT count(*) FROM atlas.person_push_assignment_consent_events_v1")=="3","Exact append-only consent history")
    print("PASS notification source identity, continuity, completion/reopen and revocation")
    before=count()
    srvdeny("create",payload(person(102)))
    check(count()==before,"Disconnected recipient leaves no original")
    deny(read,{"p_task_id":sid},"peer")
    check(srv("people")["items"]==[],"Disconnected peer removed from choices")
    # Revocation of access eligibility is distinct from connection revocation.
    revoke_args={"p_principal_id":person(201),"p_basis":{"cloneOnly":True}}
    code,revoked=raw("revoke_personal_atlas_access_v1",revoke_args,"service")
    check(code==200 and revoked==1,"Canonical service revocation of exactly one fictional access grant")
    srvdeny("people")
    code,new_grant=raw("grant_personal_atlas_access_v1",{"p_principal_id":person(201),"p_grant_kind":"disposable_test","p_basis":{"cloneOnly":True}},"service")
    check(code==200 and isinstance(new_grant,str) and str(uuid.UUID(new_grant))==new_grant,"Canonical service restoration of fictional access")
    check(sql(f"SELECT count(*) FROM atlas.personal_atlas_access_grants WHERE principal_id='{person(201)}' AND state='revoked' AND revoked_at IS NOT NULL")=="1","Revocation history preserved")
    check(srv("people")["items"]==[],"Access restoration is not reconnection")
    ok("shared_atlas_operational_extension_revoke_self_v1",{"p_authorization":groups["personal_assignments"]})
    srvdeny("people")
    check(ok("shared_atlas_operational_connection_context_service_v1",{"p_token_hash":digest},"service")["state"]=="ready","Task anchor survived assignment revocation")
    check(ok("shared_atlas_household_members_read_service_v1",{"p_token_hash":digest},"service")["ok"],"Household survived assignment revocation")
    check(isinstance(ok("shared_atlas_private_course_catalog_service_v1",{"p_token_hash":digest},"service")["courses"],list),"Course survived assignment revocation")
    check(sql("SELECT count(*) FROM atlas.work_items")=="0","No institutional copies")
    Path(args.output).write_text("PASS signed assignment notification consent lifecycle; default off, own-scope, replay, cutoff, revoke, renewal and source invalidation; no delivery authority.\n")
    print("PASS signed assignment notification consent lifecycle")
if __name__=="__main__":main()
