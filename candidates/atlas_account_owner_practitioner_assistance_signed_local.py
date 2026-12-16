#!/usr/bin/env python3
"""Signed account-owner practitioner consent and first canonical operation witness.
Fresh disposable local Supabase only; no real account, credentials or production."""
import argparse, base64, hashlib, importlib.util, json, os, re, subprocess, time, uuid
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
helper=Path(__file__).resolve().parents[1]/"scripts/validate-atlas-c1-signed-http.py"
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
      jsonb_build_object('pluginId','plugin_asdk_app_sites_4c5c75d7fb808191a0f80e42ba2ce6e1','ownerPrincipalId','{person(201)}'));""")
    sql("NOTIFY pgrst,'reload schema';")
    check(sql("SELECT count(*) FROM unnest(atlas.practitioner_assistance_profile_v1()) k JOIN atlas.agent_command_definitions d ON d.command_key=k AND d.command_version=1 WHERE d.status='active'")=="16","All explicit profile commands installed")
    tokens={}
    for who,n in (("owner",1),("peer",2),("outsider",3)):
        token,claims=auth.sign_in(api,anon,"course-"+who)
        check(claims["sub"]==person(n),"Distinct actual signed Person")
        check(sql(f"SELECT count(*) FROM auth.sessions WHERE id='{uuid.UUID(claims['session_id'])}' AND user_id='{person(n)}'")=="1","Actual GoTrue session")
        tokens[who]=token
    def raw(name,payload,role="owner"):
        key=service if role=="service" else anon
        return auth.rpc(api,key,name,payload,service if role=="service" else tokens.get(role))
    def ok(name,payload,role="owner"):
        code,v=raw(name,payload,role)
        check(code==200 and isinstance(v,dict),f"{name} unexpected HTTP {code}; SQL code {v.get('code') if isinstance(v,dict) else 'non-object'}")
        return v
    def deny(name,payload,role="owner",codes=("42501","22023","P0002","23505","PGRST202")):
        code,v=raw(name,payload,role)
        check(code>=400 and isinstance(v,dict) and v.get("code") in codes,f"{name} expected denial; HTTP {code}, code {v.get('code') if isinstance(v,dict) else 'non-object'}")
    for _ in range(20):
        code,_=raw("list_practitioner_assistance_self_api_v1",{},"peer")
        if code==200:break
        time.sleep(.5)
    else:raise AssertionError("Local REST schema not ready")
    anchor=ok("shared_atlas_operational_connection_enroll_self_v1",{})["authorizationId"]
    digest=hashlib.sha256(os.urandom(32)).hexdigest()
    ok("shared_atlas_operational_connection_issue_service_v1",{"p_authorization":anchor,"p_token_hash":digest},"service")
    carrier=sql("SELECT carrier_id FROM atlas.delegated_agent_authorizations WHERE id='"+anchor+"'")
    discovery="list_practitioner_assisted_accounts_service_v1"
    inspect="inspect_practitioner_assistance_self_api_v1"
    grant="grant_practitioner_assistance_self_api_v1"
    revoke="revoke_practitioner_assistance_self_api_v1"
    execute="execute_practitioner_assistance_service_v1"
    def discover():return ok(discovery,{"p_token_hash":digest},"service")["items"]
    expected_accounts={}
    def run(g,c,inp,rid=None):
        return ok(execute,{"p_token_hash":digest,"p_grant":g,"p_expected_account_person":expected_accounts.get(g,person(102)),"p_command":c,"p_request_id":rid or uid(),"p_input":inp},"service")
    def blocked(g,c,inp,role="service"):
        deny(execute,{"p_token_hash":digest,"p_grant":g,"p_expected_account_person":expected_accounts.get(g,person(102)),"p_command":c,"p_request_id":uid(),"p_input":inp},role)
    day="2030-11-04"
    inp={"sentence":"Fictional prepared responsibility","dueDate":day,"details":"Prepared for the account owner"}
    check(discover()==[],"No account listed without consent")
    deny(inspect,{"p_carrier":carrier},"owner")
    deny(inspect,{"p_carrier":carrier},"anon")
    view=ok(inspect,{"p_carrier":carrier},"peer")
    check(view["practitionerPersonId"]==person(101) and view["accountOwnerPrincipalId"]==person(202),"Exact signed recipient and practitioner")
    check(not view["grantsAccess"] and view["fullProfileImplemented"] and len(view["consentableCommands"])==16,"Consent review is not execution")
    args={"p_carrier":carrier,"p_practitioner_person":person(101),"p_profile":"account_onboarding_v1","p_confirmed_commands":view["consentableCommands"],"p_request_id":uid()}
    deny(grant,{**args,"p_practitioner_person":person(103)},"peer")
    deny(grant,{**args,"p_confirmed_commands":["operational.context.discover"]},"peer")
    check(discover()==[],"Rejected consent did not enlarge access")
    blocked(uid(),"personal.task.create",inp)
    receipt=ok(grant,args,"peer")
    g=receipt["grantId"]
    expected_accounts[g]=person(102)
    check(receipt["state"]=="active" and not receipt["replayed"],"Explicit standing grant")
    check(ok(grant,args,"peer")["grantId"]==g,"Consent replay same grant")
    deny(grant,{**args,"p_confirmed_commands":["personal.task.read"]},"peer")
    check(len(discover())==1 and discover()[0]["accountPersonId"]==person(102),"Exact granted account discovery")
    check(set(discover()[0]["implementedCommands"])=={"personal.task.create","personal.task.read","personal.task.search","personal.task.update","personal.task.set_completion","personal.task.remove","personal.household.members.read","personal.household.member.upsert","teaching.private.course.catalog","personal.onboarding.evidence.prepare","personal.assignment.people.read","personal.assignment.read","personal.assignment.sent.read","teaching.private.course.authoring.read","teaching.private.course.create","teaching.private.course.authoring.write"},"All sixteen command families implemented")
    check(sql("SELECT count(*) FROM atlas.delegated_agent_credentials")=="1","Same one practitioner credential")
    deny(revoke,{"p_grant":g},"owner")
    deny(revoke,{"p_grant":g},"outsider")
    blocked(g,"personal.task.create",inp,"peer")
    blocked(g,"personal.task.create",{**inp,"accountPersonId":person(103)})
    blocked(g,"personal.household.member.upsert",{})
    rid=uid()
    with ThreadPoolExecutor(max_workers=2) as pool:
        pair=list(pool.map(lambda _:run(g,"personal.task.create",inp,rid),range(2)))
    first=pair[0]; tid=first["result"]["task"]["id"]
    check(pair[1]["result"]["task"]["id"]==tid and pair[1]["invocationId"]==first["invocationId"],"Concurrent replay same canonical Task and invocation")
    check(first["accountPersonId"]==person(102) and first["practitionerPersonId"]==person(101),"Distinct actor and account in receipt")
    deny(execute,{"p_token_hash":digest,"p_grant":g,"p_expected_account_person":person(102),"p_command":"personal.task.create","p_request_id":rid,"p_input":{**inp,"sentence":"Changed"}},"service")
    def ids(role):return {x["id"] for x in ok("atlas_task_day_self_api_v1",{"p_date":day},role)["items"]}
    check(tid in ids("peer") and tid not in ids("owner") and tid not in ids("outsider"),"Actual client notebook only")
    check(sql(f"SELECT count(*) FROM atlas.agent_command_invocation_events WHERE invocation_id='{first['invocationId']}' AND event_kind='command_requested' AND evidence->'practitionerAssistance'->>'practitionerPersonId'='{person(101)}' AND evidence->'practitionerAssistance'->>'accountPersonId'='{person(102)}'")=="1","Actual delegated provenance")
    read=run(g,"personal.task.read",{"taskId":tid})
    check(read["result"]["taskId"]==tid,"Exact original readback")
    query={"query":None,"status":None,"includeArchived":False,"limit":50,"offset":0}
    found=run(g,"personal.task.search",query)["result"]
    check(found["ownedOriginalsOnly"] and {t["taskId"] for t in found["items"]}=={tid},"Native search with owned-only projection")
    edit={"taskId":tid,"expectedRevision":read["result"]["amendmentRevision"],"expectedStatus":"open","sentence":"Revised fictional responsibility","dueDate":day}
    changed=run(g,"personal.task.update",edit)["result"]
    check(changed["sentence"]==edit["sentence"] and changed["amendmentRevision"]==edit["expectedRevision"]+1,"Native Task edit revision")
    deny(execute,{"p_token_hash":digest,"p_grant":g,"p_expected_account_person":person(102),"p_command":"personal.task.update","p_request_id":uid(),"p_input":edit},"service",("PT409",))
    state={"taskId":tid,"expectedRevision":changed["amendmentRevision"],"expectedStatus":"open","done":True}
    check(run(g,"personal.task.set_completion",state)["result"]["task"]["status"]=="done","Exact recorded completion")
    check(run(g,"personal.task.set_completion",{**state,"expectedStatus":"done","done":False})["result"]["task"]["status"]=="open","Native reopen")
    temporary=run(g,"personal.task.create",{**inp,"sentence":"Temporary fictional Task"})["result"]["task"]["id"]
    remove={"taskId":temporary,"expectedRevision":0,"expectedStatus":"open"}
    check(run(g,"personal.task.remove",remove)["result"]["deletedTaskId"]==temporary and temporary not in ids("peer"),"Original eligible deletion")
    house=uid()
    sql(f"INSERT INTO atlas.households(id,principal_id,stable_key,name,timezone,status) VALUES('{house}','{person(202)}','fictional-practitioner-home','Fictional Household','America/Chicago','active')")
    check(run(g,"personal.household.members.read",{})["result"]["household"]["id"]==house,"Account-local Household")
    member=run(g,"personal.household.member.upsert",{"householdId":house,"memberId":None,"displayName":"Fictional display member","relationship":"Friend"})["result"]["member"]
    check(member["displayName"]=="Fictional display member" and not member["self"],"Display member only")
    check(member["id"] in {m["id"] for m in run(g,"personal.household.members.read",{})["result"]["members"]},"Household readback")
    check(isinstance(run(g,"teaching.private.course.catalog",{})["result"]["courses"],list),"Account-local private Course catalog")
    choices=run(g,"personal.assignment.people.read",{})["result"]
    check(choices["actorPersonId"]==person(102) and isinstance(choices["items"],list),"Account-side native connection choices")
    owned_assignment=run(g,"personal.assignment.read",{"taskId":tid})["result"]
    check(owned_assignment["taskId"]==tid and owned_assignment["ownerPersonId"]==person(102) and owned_assignment["isOriginalOwner"],"Only account-owned original assignment")
    check(run(g,"personal.assignment.sent.read",{"limit":50,"beforeId":None})["result"]["items"]==[],"No sent originals manufactured")
    # Fixture Course creation is signed by each actual account owner, never by
    # the practitioner pretending to be the account owner.
    sql(f"""INSERT INTO titus.course_authoring_access_grants(person_entity_id,grant_source_auth_user_id,grant_kind,grant_source_receipt,state,granted_at)
    VALUES('{person(102)}','{person(2)}','private_pilot','fictional-practitioner-course-peer','active',now()),
    ('{person(103)}','{person(3)}','private_pilot','fictional-practitioner-course-outsider','active',now());""")
    course=ok("shared_teaching_course_create_self_api_v1",{"p_request_id":uid(),"p_title":"Fictional client course"},"peer")["courseId"]
    other_course=ok("shared_teaching_course_create_self_api_v1",{"p_request_id":uid(),"p_title":"Fictional unrelated course"},"outsider")["courseId"]
    def course_input(op,c=None,u=None,r=None,reference=None):
        return {"operation":op,"courseId":c,"unitId":u,"revisionId":r,"reference":reference}
    catalog=run(g,"teaching.private.course.authoring.read",course_input("catalog"))["result"]
    check({c["courseId"] for c in catalog["courses"]}=={course},"Only entrusted private Course catalog")
    title=run(g,"teaching.private.course.authoring.read",course_input("course_title_read",course))["result"]
    check(title["title"]=="Fictional client course" and title["courseId"]==course,"Native Course title read")
    outline=run(g,"teaching.private.course.authoring.read",course_input("unit_outline_read",course))["result"]
    check(outline["units"]==[],"Native empty Course outline")
    check(run(g,"teaching.private.course.authoring.read",course_input("course_material_read",course))["result"]["material"] is None,"Native material read")
    blocked(g,"teaching.private.course.authoring.read",course_input("course_title_read",other_course))
    blocked(g,"teaching.private.course.authoring.read",course_input("unit_material_read",course,uid()))
    made=run(g,"teaching.private.course.create",{"title":"Practitioner prepared private draft"})
    new_course=made["result"]["courseId"]
    check(made["result"]["requestId"]==made["invocationId"],"Founding identity linked to canonical delegated invocation")
    check(sql(f"SELECT count(*) FROM atlas.teaching_courses WHERE id='{new_course}' AND created_by_person_entity_id='{person(102)}' AND create_request_id='{made['invocationId']}'")=="1","Client founding custody")
    def write_input(op,c=None,u=None,revision=None,payload=None):
        return {"operation":op,"courseId":c,"unitId":u,"expectedRevision":revision,"payload":payload or {}}
    def course_write(op,c=None,u=None,revision=None,payload=None,rid=None):
        return run(g,"teaching.private.course.authoring.write",write_input(op,c,u,revision,payload),rid)
    unit=course_write("unit_create",new_course,payload={"kind":"lesson","title":"Prepared lesson"})["result"]["unitId"]
    check(sql(f"SELECT count(*) FROM atlas.teaching_course_units WHERE unit_id='{unit}' AND created_by_person_entity_id='{person(101)}' AND created_by_auth_user_id='{person(1)}'")=="1","Actual practitioner Unit author")
    manuscript=course_write("course_material_save",new_course,revision=0,payload={"text":"Prepared manuscript"})
    check(manuscript["result"]["receipt"]["revisionNumber"]==1,"Native manuscript revision")
    check(sql(f"SELECT count(*) FROM atlas.teaching_course_manuscript_revisions WHERE course_id='{new_course}' AND recorded_by_person_entity_id='{person(101)}' AND recorded_by_auth_user_id='{person(1)}'")=="1","Actual practitioner manuscript author")
    revision_request=uid()
    saved=course_write("unit_material_save",new_course,unit,0,{"text":"Prepared original lesson."},revision_request)
    revision=saved["result"]["receipt"]["revisionId"]
    check(course_write("unit_material_save",new_course,unit,0,{"text":"Prepared original lesson."},revision_request)["invocationId"]==saved["invocationId"],"Exact Course write replay")
    check(sql(f"SELECT count(*) FROM atlas.teaching_course_unit_revisions WHERE revision_id='{revision}' AND recorded_by_person_entity_id='{person(101)}' AND recorded_by_auth_user_id='{person(1)}'")=="1","Actual practitioner revision author")
    check(run(g,"teaching.private.course.authoring.read",course_input("unit_material_read",new_course,unit))["result"]["material"]["text"]=="Prepared original lesson.","Native material readback")
    deny(execute,{"p_token_hash":digest,"p_grant":g,"p_expected_account_person":person(102),"p_command":"teaching.private.course.authoring.write","p_request_id":uid(),"p_input":write_input("unit_material_save",new_course,unit,0,{"text":"Stale edit"})},"service",("40001",))
    blocked(g,"teaching.private.course.authoring.write",write_input("course_material_save",other_course,revision=0,payload={"text":"Foreign write"}))
    blocked(g,"teaching.private.course.authoring.write",{"operation":"course_create"})
    revised=course_write("unit_subsection_save",new_course,unit,1,{"baseText":"Prepared original lesson.","selectionStart":9,"selectionEnd":17,"replacement":"revised"})
    check(revised["result"]["receipt"]["revisionNumber"]==2,"Native exact subsection revision")
    recovered=course_write("revision_recover",new_course,unit,2,{"revisionId":revision})
    check(recovered["result"]["receipt"]["sourceRevisionId"]==revision,"Native historical recovery")
    check(run(g,"teaching.private.course.authoring.read",course_input("unit_material_read",new_course,unit))["result"]["material"]["text"]=="Prepared original lesson.","Restored source readback")
    renamed=course_write("course_title_save",new_course,revision=0,payload={"title":"Revised draft","expectedTitle":"Practitioner prepared private draft"})
    check(renamed["result"]["receipt"]["title"]=="Revised draft","Native title revision")
    check(sql(f"SELECT count(*) FROM atlas.teaching_object_title_revisions WHERE course_id='{new_course}' AND recorded_by_person_entity_id='{person(101)}'")=="1","Actual title author")
    child=course_write("unit_create",new_course,payload={"kind":"assignment","title":"Prepared assignment"})["result"]["unitId"]
    check(course_write("unit_title_save",new_course,child,0,{"title":"Revised assignment","expectedTitle":"Prepared assignment"})["result"]["receipt"]["title"]=="Revised assignment","Native assignment title revision")
    moved=course_write("unit_move",new_course,child,0,{"position":1})["result"]["receipt"]
    check(moved["position"]==1 and moved["revisionNumber"]==1,"Native Unit ordering")
    members=[{"unitId":child,"classUnitId":unit,"depth":"foundational"}]
    composition=course_write("composition_save",new_course,revision=0,payload={"members":members})["result"]["receipt"]
    check(composition["members"]==members and composition["revisionNumber"]==1,"Native composition addition")
    blocked(g,"teaching.private.course.authoring.write",write_input("composition_save",new_course,revision=1,payload={"members":[]}))
    check(run(g,"teaching.private.course.authoring.read",course_input("composition_read",new_course))["result"]["members"]==members,"No implicit signed removal")
    check(sql(f"SELECT count(*) FROM atlas.teaching_course_composition_revisions WHERE course_id='{new_course}' AND recorded_by_person_entity_id='{person(101)}'")=="1","Actual practitioner composition author")
    check(new_course in {c["courseId"] for c in run(g,"teaching.private.course.authoring.read",course_input("catalog"))["result"]["courses"]},"New Course in owner's catalog")
    check(new_course not in {c["courseId"] for c in ok("shared_teaching_course_catalog_self_api_v1",{},"outsider")["courses"]},"Foreign native catalog excludes new Course")
    proposal_input={"title":"Fictional preserved intake","sourceRef":"fixture:original-document","originalAuthor":"Fictional source author","originalText":"Water the courtyard plants. Record the actual condition.","segments":[{"text":"Water the courtyard plants.","kind":"operating_instruction"},{"text":"Record the actual condition.","kind":"observation"}]}
    proposal_request=uid()
    prepared=run(g,"personal.onboarding.evidence.prepare",proposal_input,proposal_request)
    proposal=prepared["result"]["proposalId"]
    check(proposal==prepared["invocationId"] and prepared["result"]["state"]=="prepared_for_owner_review" and not prepared["result"]["foundryAccess"],"Only recipient preparation")
    check(run(g,"personal.onboarding.evidence.prepare",proposal_input,proposal_request)["result"]["proposalId"]==proposal,"Exact source replay")
    blocked(g,"personal.onboarding.evidence.prepare",{**proposal_input,"segments":[{"text":"Fabricated quote","kind":"observation"}]})
    listing="list_practitioner_evidence_proposals_self_api_v1"
    adopt="adopt_practitioner_evidence_proposal_self_api_v1"
    check(sql("SELECT count(*) FROM foundry.events")=="0","Proposal did not create Foundry history")
    check(not ok(listing,{},"owner")["items"] and not ok(listing,{},"outsider")["items"],"Proposal disclosed to account owner only")
    review=ok(listing,{},"peer")["items"]
    check(len(review)==1 and review[0]["proposalId"]==proposal and review[0]["source"]==proposal_input and review[0]["practitionerPersonId"]==person(101),"Original attribution and text preserved")
    def workspace(role,label):
        return ok("prepare_foundry_workspace_self_api_v1",{"p_request_id":uid(),"p_subject_label":label,"p_provisional_field":"Fictional existing source preparation","p_custody_scope_kind":"documented_external"},role)["workspaceId"]
    target=workspace("peer","Fictional client source")
    foreign=workspace("outsider","Fictional foreign subject")
    deny(adopt,{"p_proposal":proposal,"p_workspace":foreign},"peer")
    deny(adopt,{"p_proposal":proposal,"p_workspace":foreign},"outsider")
    deny(adopt,{"p_proposal":proposal,"p_workspace":target},"owner")
    accepted=ok(adopt,{"p_proposal":proposal,"p_workspace":target},"peer")
    check(accepted["entryId"]=="foundry-reality-intake-"+proposal and not accepted["canonicalMutation"] and not accepted["foundryAccess"],"Actual signed native evidence capture")
    check(ok(adopt,{"p_proposal":proposal,"p_workspace":target},"peer")["replayed"],"One original evidence entry on retry")
    check(sql(f"SELECT count(*) FROM foundry.events WHERE event_id='foundry-reality-intake-{proposal}' AND workspace_id='{target}' AND envelope->'payload'->>'author_principal_id'='{person(202)}' AND envelope->'payload'->>'source_kind'='authorized_source_reference' AND strpos(envelope->'payload'->>'original_text','Fictional source author')>0 AND strpos(envelope->'payload'->>'original_text','{person(101)}')>0 AND right(envelope->'payload'->>'original_text',length('Water the courtyard plants. Record the actual condition.'))='Water the courtyard plants. Record the actual condition.'")=="1","Preserved original evidence and actual accepting owner")
    check(ok(listing,{},"peer")["items"][0]["adoptedEntryId"]==accepted["entryId"],"Recipient native readback")
    # Second unrelated client approves the same practitioner; no new carrier
    # or credential and no client identities supplied to execution.
    args2={**args,"p_request_id":uid(),"p_confirmed_commands":["personal.task.create","personal.task.read"]}
    g2=ok(grant,args2,"outsider")["grantId"]
    expected_accounts[g2]=person(103)
    check(len(discover())==2,"Two unrelated standing grants on one carrier")
    deny(execute,{"p_token_hash":digest,"p_grant":g,"p_expected_account_person":person(103),"p_command":"personal.task.create","p_request_id":uid(),"p_input":inp},"service")
    second=run(g2,"personal.task.create",{**inp,"sentence":"Fictional second account"})["result"]["task"]["id"]
    check(second in ids("outsider") and second not in ids("peer"),"Second account isolated")
    blocked(g,"personal.task.read",{"taskId":second})
    blocked(g,"personal.assignment.read",{"taskId":second})
    blocked(g2,"personal.task.search",query)
    blocked(g2,"personal.task.read",{"taskId":tid})
    code,revoked=raw("revoke_personal_atlas_access_v1",{"p_principal_id":person(202),"p_basis":{"cloneOnly":True}},"service")
    check(code==200 and revoked==1,"Canonical account access revocation")
    check({x["grantId"] for x in discover()}=={g2},"Locked account removed even with standing consent")
    blocked(g,"personal.task.create",inp)
    code,new_grant=raw("grant_personal_atlas_access_v1",{"p_principal_id":person(202),"p_grant_kind":"disposable_test","p_basis":{"cloneOnly":True}},"service")
    check(code==200 and isinstance(new_grant,str),"Canonical account access restoration")
    check(ok(revoke,{"p_grant":g},"peer")["state"]=="revoked","Owner revocation")
    check(ok(listing,{},"peer")["items"][0]["adoptedEntryId"]==accepted["entryId"],"Owner retains previously received evidence after revocation")
    blocked(g,"personal.onboarding.evidence.prepare",proposal_input)
    check({x["grantId"] for x in discover()}=={g2},"Independent client grant survives")
    blocked(g,"personal.task.create",inp)
    check(ok(grant,args,"peer")["state"]=="revoked","Old consent retry cannot reactivate")
    check(ok("shared_atlas_operational_connection_context_service_v1",{"p_token_hash":digest},"service")["state"]=="ready","Practitioner own connection preserved")
    check(sql("SELECT count(*) FROM atlas.task_entries")=="2","Only two accepted originals")
    check(sql("SELECT count(*) FROM atlas.work_items")=="0","No institutional copies")
    ok("shared_atlas_operational_connection_revoke_self_v1",{"p_authorization":anchor})
    deny(discovery,{"p_token_hash":digest},"service")
    blocked(g2,"personal.task.create",inp)
    Path(args.output).write_text("PASS signed practitioner consent, two-account isolation, exact native task and provenance, replay and independent revocation.\n")
    print("PASS signed practitioner assistance")
if __name__=="__main__":main()
