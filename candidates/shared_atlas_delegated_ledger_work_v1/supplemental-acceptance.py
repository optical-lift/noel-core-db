#!/usr/bin/env python3
"""Supplemental coexistence and direct-write denial; completed fictional clone only.
No product source changes, no hosted access, no full fixture replay.
The SK101 source-bound Person/Course UUIDs are reused ONLY as fictional rows,
following the prior signed_extension_operations_local.py coexistence fixture.
"""
import argparse
import base64
import hashlib
import importlib.util
import json
import os
import re
import subprocess
import tomllib
import uuid
from pathlib import Path

def check(v,msg):
    if not v:
        raise AssertionError(msg)

ROOT = Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location(
    "local_auth", ROOT / "scripts/validate-atlas-c1-signed-http.py")
auth = importlib.util.module_from_spec(spec)
spec.loader.exec_module(auth)
p = argparse.ArgumentParser()
p.add_argument("db_url")
p.add_argument("--project-dir", required=True, type=Path)
p.add_argument("--project-id", required=True)
p.add_argument("--resume-sk101", action="store_true", help="Resume exact partially seeded fictional checkpoint before Ledger grants")
p.add_argument("--restore-local-sk101-literals", action="store_true", help="Apply exact 15-pin local-only Course literal restoration to the seeded checkpoint")
args = p.parse_args()
project = args.project_dir.resolve(strict=True)
check(args.project_id == "atlas-ledger-3835-acceptance","exact disposable acceptance project only")
check(re.fullmatch(r"postgresql://postgres:postgres@127[.]0[.]0[.]1:[0-9]+/postgres", args.db_url),"loopback database only")
check(not any(os.getenv(k) for k in ("NOEL_CORE_DATABASE_URL", "DATABASE_URL", "SUPABASE_DB_URL",
    "SUPABASE_ACCESS_TOKEN", "SUPABASE_SERVICE_ROLE_KEY", "SUPABASE_SECRET_KEY")),"hosted credential environment forbidden")
with (project / "supabase/config.toml").open("rb") as f:
    check(tomllib.load(f)["project_id"] == args.project_id,"exact project configuration")
result = subprocess.run(["supabase", "--workdir", str(project), "status", "-o", "env"],
                        cwd=project, capture_output=True, text=True, check=True)
env = dict(line.split("=",1) for line in result.stdout.splitlines() if "=" in line)
get = lambda k: env.get(k,"").strip().strip('"')
check(get("DB_URL") == args.db_url,"exact local database from selected project")
api = get("API_URL").rstrip("/")
anon = get("ANON_KEY") or get("SUPABASE_ANON_KEY")
service = get("SERVICE_ROLE_KEY") or get("SUPABASE_SERVICE_ROLE_KEY")
check(re.fullmatch(r"http://127[.]0[.]0[.]1:[0-9]+",api) and anon and service,"local Auth/REST only")
sql = lambda q: auth.sql(args.db_url,q)
uid = lambda: str(uuid.uuid4())
quote = lambda s: "'" + str(s).replace("'","''") + "'"
def signed(name, params, token):
    code,v = auth.rpc(api,anon,name,params,token)
    if code!=200 and name=="shared_sk101_standing_management_enroll_self_api_v1":
        message=v.get("message","") if isinstance(v,dict) else ""
        # Only print known fixed source diagnostics; never arbitrary SQL or credentials.
        known={"exact management enrollment required","signed owner required","exact carrier required",
               "current management enrollment differs","management enrollment unavailable","exact Course required"}
        print("SK101 fixed diagnostic:",message if message in known else "other source diagnostic (inspect locally)",flush=True)
    check(code==200, f"{name}: HTTP {code}, SQL {v.get('code') if isinstance(v,dict) else 'nonobject'}")
    return v
def srv(name, params):
    code,v = auth.rpc(api,service,name,params,service)
    check(code==200, f"{name}: HTTP {code}, SQL {v.get('code') if isinstance(v,dict) else 'nonobject'}")
    return v
def reject(name, params, token, service_only=False):
    code,v = auth.rpc(api,anon,name,params,token)
    check(code>=400 and isinstance(v,dict) and
          (v.get("code")=="42501" or (service_only and code==404 and v.get("code")=="PGRST202")),
          name+" must deny by source or private RPC visibility")


old_principal = "e5200000-0000-4000-8000-000000000111"
worker_person = "e5200000-0000-4000-8000-000000000102"
org, a, b = auth.ORG, auth.LEDGER_A, auth.LEDGER_B
person = "59e9fd9d-e7fd-48ca-91e0-ee271c05148e"
user = "f5b00000-0000-4000-8000-000000000001"
principal = "f5b00000-0000-4000-8000-000000000201"
course = "2763f907-fdce-47d2-8308-3cd42c2d2e35"
email = "atlas-c1-course-owner@example.invalid"
# Reject a non-disposable database, partial prior run or unrelated carrier.
check(sql("select count(*) from auth.users")==("5" if args.resume_sk101 else "4"),"exact fictional checkpoint required")
check(sql("select count(*) from auth.users where id::text like 'e5200000-0000-4000-8000-00000000000%'")=="4","fixture users required")
check(sql("select count(*) from atlas.organizations where id="+quote(org)+" and stable_key='c1-validation-organization'")=="1","fixture organization required")
check(sql("select count(*) from atlas.delegated_agent_carriers")=="1","exact fictional carrier only")
check(sql("select count(*) from atlas.delegated_agent_carriers where stable_key='chatgpt_atlas_private' and metadata->>'ownerPrincipalId'="+quote(principal if args.resume_sk101 else old_principal))=="1","exact fictional carrier required")
if args.resume_sk101:
    check(sql("select count(*) from auth.users where id="+quote(user)+" and email="+quote(email))=="1","exact supplemental user required")
    check(sql("select count(*) from atlas.principals where id="+quote(principal)+" and person_id="+quote(person)+" and user_id="+quote(user)+" and status='active'")=="1","exact supplemental principal required")
    check(sql("select count(*) from atlas.teaching_courses where id="+quote(course)+" and course_key='fixture-sk101' and created_by_person_entity_id="+quote(person))=="1","exact fictional SK101 row required")
    check(sql("select count(*) from atlas.teaching_courses")=="1","no unrelated Courses")
    check(sql("select count(*) from atlas.delegated_agent_authorizations where authorization_state='active' and (principal_id<>"+quote(principal)+" or allowed_command_keys&&ARRAY['ledger.work.create','personal.assignment.create','household.members.read','private.course.create'])")=="0","resume only before Ledger/private extension enrollment")
    check(sql("select count(*) from atlas.delegated_agent_credentials where credential_state='active'")=="2","exact two existing fictional credentials required")
else:
    check(sql("select count(*) from atlas.delegated_agent_authorizations where authorization_state='active'")=="0","completed revoked-grant state required")
    check(sql("select count(*) from atlas.delegated_agent_credentials where credential_state='active'")=="0","completed revoked-credential state required")
    check(sql("select count(*) from reality.entities where id="+quote(person))=="0","SK101 fictional identity must be absent")
    check(sql("select count(*) from atlas.teaching_courses")=="0","no pre-existing courses")
check(sql("select count(*) from atlas.task_entries")=="0","no prior supplemental Task required")
check(sql("select count(*) from atlas.agent_command_definitions where command_key like 'ledger.work.%'")=="6","held Ledger source installed")
worker, claims = auth.sign_in(api,anon,"worker")
check(claims.get("sub")==auth.WORKER and claims.get("session_id"),"genuine worker signed session")
check(sql("select count(*) from auth.sessions where id="+quote(str(uuid.UUID(claims["session_id"])))+" and user_id="+quote(auth.WORKER))=="1","worker session persisted")
# Establish only fictional source facts in this completed clone. The existing
# carrier is reused, with its old revoked grant history intact; its owner is
# changed only within this synthetic fixture so the exact SK101 guards run.
if not args.resume_sk101:
    sql(f"""
    BEGIN;
    INSERT INTO auth.users(id,aud,role,created_at,updated_at,is_anonymous,instance_id,email,
     encrypted_password,email_confirmed_at,confirmation_token,recovery_token,email_change,email_change_token_new,
     email_change_token_current,phone_change,phone_change_token,reauthentication_token,raw_app_meta_data,raw_user_meta_data)
     VALUES('{user}','authenticated','authenticated',now(),now(),false,'00000000-0000-0000-0000-000000000000','{email}',
     extensions.crypt('{auth.PASSWORD}',extensions.gen_salt('bf')),now(),'','','','','','','','','{{"provider":"email","providers":["email"]}}','{{}}');
    INSERT INTO auth.identities(id,provider_id,user_id,identity_data,provider,created_at,updated_at)
     VALUES(gen_random_uuid(),'{email}','{user}',jsonb_build_object('sub','{user}','email','{email}'),'email',now(),now());
    INSERT INTO reality.entities(id,stable_key,entity_kind,display_name,identity_state)
     VALUES('{person}','ledger-supplemental-course-owner','person','Fictional SK101 coexistence owner','canonical');
    INSERT INTO reality.auth_person_bindings(auth_user_id,person_entity_id,binding_state,binding_basis)
     VALUES('{user}','{person}','active','{{"cloneFixture":true}}');
    INSERT INTO atlas.people(id,display_name,status) VALUES('{person}','Fictional SK101 coexistence owner','active');
    INSERT INTO atlas.person_auth_credentials(person_id,credential_kind,auth_user_id,status,provenance)
     VALUES('{person}','supabase_auth_user','{user}','active','{{"cloneFixture":true}}');
    INSERT INTO atlas.principals(id,user_id,person_id,stable_key,name,status)
     VALUES('{principal}','{user}','{person}','ledger-supplemental-principal','Fictional SK101 coexistence owner','active');
    INSERT INTO personal.atlases(person_entity_id,atlas_state,native)
     SELECT '{person}','active',true WHERE NOT EXISTS(SELECT 1 FROM personal.atlases WHERE person_entity_id='{person}');
    INSERT INTO atlas.personal_atlas_access_grants(principal_id,grant_kind,basis)
     VALUES('{principal}','disposable_test','{{"cloneOnly":true}}');
    UPDATE atlas.principal_ledger_authorities SET status='ended',ended_at=now()
     WHERE principal_id='{old_principal}' AND ledger_id IN ('{a}','{b}') AND status='active';
    INSERT INTO ledger.seats(id,ledger_id,person_entity_id,seat_state,seat_basis)
     VALUES(gen_random_uuid(),'{a}','{person}','active','{{"cloneFixture":true}}'),
           (gen_random_uuid(),'{b}','{person}','active','{{"cloneFixture":true}}');
    INSERT INTO atlas.principal_ledger_authorities(id,principal_id,ledger_id,authority_kind,status,basis)
     VALUES(gen_random_uuid(),'{principal}','{a}','root_governing','active','fictional_supplemental'),
           (gen_random_uuid(),'{principal}','{b}','root_governing','active','fictional_supplemental');
    UPDATE atlas.delegated_agent_carriers SET metadata=jsonb_set(metadata,'{{ownerPrincipalId}}',to_jsonb('{principal}'::text))
     WHERE stable_key='chatgpt_atlas_private' AND metadata->>'ownerPrincipalId'='{old_principal}';
    INSERT INTO titus.course_authoring_access_grants(person_entity_id,grant_source_auth_user_id,grant_kind,grant_source_receipt,state,granted_at)
     VALUES('{person}','{user}','private_pilot','fictional-ledger-supplemental','active',now());
    INSERT INTO atlas.teaching_courses(id,course_key,name,status,created_by_person_entity_id,created_by_auth_user_id,create_request_id)
     VALUES('{course}','fixture-sk101','Fictional SK101','active','{person}','{user}',gen_random_uuid());
    INSERT INTO atlas.agent_command_definitions(command_key,command_version,label,scope_kind,execution_class,confirmation_requirement,handler_key,status,input_contract,target_contract)
     VALUES('teaching.course.authoring.save_draft',1,'Save private Course working draft','personal','commit','none','teaching.course.authoring.save_draft.v1','active','{{"contractVersion":"titus_course_authoring_proposal_v1","maxItems":12}}','{{"kind":"teaching_course"}}'),
     ('teaching.course.management.read',1,'Fixture read','personal','read','none','teaching.course.management.read.v1','active','{{}}','{{"kind":"teaching_course"}}'),
     ('teaching.course.management.write',1,'Fixture write','personal','commit','none','teaching.course.management.write.v1','active','{{}}','{{"kind":"teaching_course"}}')
     ON CONFLICT(command_key,command_version) DO NOTHING;
    INSERT INTO atlas.households(id,principal_id,stable_key,name)
     VALUES(gen_random_uuid(),'{principal}','fictional-ledger-supplemental-home','Fictional Supplemental Home');
    COMMIT;
    NOTIFY pgrst,'reload schema';
    """)
owner, owner_claims = auth.sign_in(api,anon,"course-owner")
check(owner_claims.get("sub")==user and owner_claims.get("session_id"),"genuine supplemental owner")
check(sql("select count(*) from auth.sessions where id="+quote(str(uuid.UUID(owner_claims["session_id"])))+" and user_id="+quote(user))=="1","owner session persisted")
self_rpc=lambda n,v: signed(n,v,owner)
def token_hash():
    return hashlib.sha256(base64.urlsafe_b64encode(os.urandom(32)).rstrip(b"=")).hexdigest()
if args.resume_sk101:
    # The previous execution issued these two fixture-only digests. Read only
    # in process, never print or transfer them; no replacement credential.
    def existing_credential(command):
        row=sql("select a.id::text||':'||c.token_hash from atlas.delegated_agent_authorizations a "
                "join atlas.delegated_agent_credentials c on c.authorization_id=a.id "
                "where a.principal_id="+quote(principal)+" and a.authorization_state='active' "
                "and c.credential_state='active' and "+quote(command)+"=any(a.allowed_command_keys)")
        match=re.fullmatch(r"([0-9a-f-]{36}):([0-9a-f]{64})",row)
        check(match is not None,"exact existing synthetic credential required")
        return match.group(1),match.group(2)
    anchor,digest=existing_credential("operational.context.discover")
    legacy_id,legacy=existing_credential("teaching.course.authoring.save_draft")
else:
    digest, legacy = token_hash(), token_hash()
    anchor=self_rpc("shared_atlas_operational_connection_enroll_self_v1",{})["authorizationId"]
    srv("shared_atlas_operational_connection_issue_service_v1",{"p_authorization":anchor,"p_token_hash":digest})
    legacy_id=self_rpc("shared_private_atlas_carrier_enroll_standing_self_api_v1",{"p_course_id":course})["authorizationId"]
    srv("shared_private_atlas_carrier_issue_service_v1",{"p_authorization_id":legacy_id,"p_token_hash":legacy})
if args.restore_local_sk101_literals:
    check(args.resume_sk101,"local literal restoration requires the exact resume checkpoint")
    subprocess.run(["psql",args.db_url,"-X","-v","ON_ERROR_STOP=1",
                    "-c","SET atlas.local_sk101_coexistence='ledger-3835-seeded-disposable-v1'",
                    "-f",str(Path(__file__).with_name("sk101-seeded-identity-local-only.sql"))],
                   check=True)
# This fixed source diagnostic distinguishes a sanitized local Course literal
# from actual enrollment behavior. Optional local restoration above accepts only exact pinned literal substitutions.
pin=sql("""select md5(prosrc)||'|'||
 (position('2763f907-fdce-47d2-8308-3cd42c2d2e35' in prosrc)>0)::text||'|'||
 (position('11111111-1111-1111-1111-111111111111' in prosrc)>0)::text
 from pg_proc where oid='public.shared_sk101_standing_management_enroll_self_api_v1(uuid,text)'::regprocedure""")
print("SK101 installed enrollment source MD5 | canonical literal | sanitized literal:",pin,flush=True)
check(pin=="5b08df0c1e14b4c89338c2bbd2551a58|true|false",
      "SK101 local source differs from previously reviewed installed enrollment; report pin before changing anything")
commands=["teaching.course.management.read","teaching.course.management.write"]
for command in commands:
    self_rpc("shared_sk101_standing_management_enroll_self_api_v1",{"p_course":course,"p_command":command})
for group in ("household_members","private_courses","personal_assignments"):
    self_rpc("shared_atlas_operational_extension_enroll_self_v1",{"p_group":group})
base={"p_token_hash":digest}
old={"p_token_hash":legacy}
# A real fictional Task is created once via the private service, then reread
# during both coexistence states; this is not a Ledger-to-Task duplication.
task=srv("shared_atlas_personal_task_create_service_v1",{**base,"p_sentence":"Fictional private coexistence Task",
    "p_due_date":None,"p_source_action_id":"supplemental:"+uid()})["task"]
task_id=task["id"]
def private_reads():
    status=self_rpc("shared_atlas_operational_extensions_status_self_v2",{})
    check(all(x["state"]=="authorized" for x in status["groups"]) and len(status["groups"])==3,"all private grants authorized")
    check(srv("shared_atlas_operational_connection_context_service_v1",base)["state"]=="ready","operational context")
    check(any(x["taskId"]==task_id for x in srv("shared_atlas_personal_task_search_service_v1",{**base,"p_limit":10})["items"]),"original Task actual search")
    check(isinstance(srv("shared_atlas_personal_assignment_people_service_v1",base)["items"],list),"personal assignment Person reader")
    check(isinstance(srv("shared_atlas_personal_assignment_sent_service_v1",{**base,"p_limit":10,"p_before_id":None})["items"],list),"sent personal assignments")
    h=srv("shared_atlas_household_members_read_service_v1",base)
    check(h["ok"] and h["household"]["name"]=="Fictional Supplemental Home","Household actual read")
    c=srv("shared_atlas_private_course_catalog_service_v1",base)
    check(any(x["courseId"]==course for x in c["courses"]),"private Course actual read")
    check(srv("shared_private_atlas_carrier_admit_service_v1",old) is True,"legacy carrier")
    for command in commands:
        check(srv("shared_private_atlas_carrier_admit_management_service_v1",{**old,"p_command":command,"p_course":course}) is True,"SK101 management admission")
    check(srv("shared_delegated_course_management_read_service_v1",{**old,"p_course":course,"p_operation":"course_title_read","p_unit":None})["title"]=="Fictional SK101","SK101 actual read")
private_reads()
ga=self_rpc("shared_atlas_ledger_work_enroll_self_v1",{"p_ledger_id":a})["authorizationId"]
gb=self_rpc("shared_atlas_ledger_work_enroll_self_v1",{"p_ledger_id":b})["authorizationId"]
check({x["ledgerId"] for x in srv("shared_atlas_ledger_work_ledgers_service_v1",base)["items"]}=={a,b},"two live independent Ledger grants")
private_reads()
print("PASS all five active private capability families with two exact Ledger grants",flush=True)
# Use an actual original and current allocation created by the newly admitted
# fixture owner. The worker has a genuine signed session but no governing root.
request=uid()
created=srv("shared_atlas_ledger_work_create_service_v1",{**base,"p_organization_id":org,"p_ledger_id":a,
    "p_sentence":"Fictional supplemental allocation guard proof","p_recipient_person_id":worker_person,
    "p_execution_date":None,"p_source_action_id":request,"p_details":None})
work=created["workItemId"]
allocation=created["allocationId"]
check(sql("select has_function_privilege('authenticated','public.shared_atlas_ledger_work_reassign_service_v1(text,uuid,uuid,uuid,uuid,uuid,text,uuid)','EXECUTE')")=="f","signed role cannot invoke service writer")
reject("shared_atlas_ledger_work_reassign_service_v1",{**base,"p_organization_id":org,"p_ledger_id":a,
    "p_work_item_id":work,"p_expected_allocation_id":allocation,"p_target_person_id":person,
    "p_reason":"Unauthorized signed fixture attempt","p_source_action_id":uid()},worker,service_only=True)
reject("work_focus_owner_reassign_direct_self_api_v1",{"p_organization_id":org,"p_ledger_id":a,
    "p_work_item_id":work,"p_expected_allocation_id":allocation,"p_target_person_id":person,
    "p_reason":"Unauthorized signed fixture attempt","p_source_action_id":uid()},worker)
# DB-role boundary probe, not an application auth path: use claims from the
# actual GoTrue-issued worker JWT. Try a forged transaction context even with
# the known fictional token digest. Require 42501, not a uniqueness error.
action=uid()
context={"authorizationId":ga,"command":"ledger.work.reassign","recipientPersonId":person,
         "requestId":action,"tokenHash":digest,"workItemId":work}
basis={"contractVersion":"exact_work_responsibility_establishment_v2","basisKind":"ledger_connection_direct_assignment",
       "organizationId":org,"nativeLedgerId":a,"workItemId":work,"assigneePersonId":person,
       "senderPersonId":person,"sourceActionId":action,"decisionReason":"Fictional spoof",
       "previousAllocationId":allocation,"authorizationBasis":"governor_accepted_native_intake"}
before=sql(f"select count(*) from atlas.work_allocations where work_item_id='{work}'")
for role, jwt in (("authenticated",claims),("anon",{"role":"anon"})):
    statement=f"""
BEGIN;
SET LOCAL ROLE {role};
SELECT set_config('request.jwt.claims',{quote(json.dumps(jwt))},true) IS NOT NULL;
SELECT set_config('atlas.delegated_ledger_work_context',{quote(json.dumps(context))},true) IS NOT NULL;
DO $test$
BEGIN
 BEGIN
  PERFORM atlas.operational_ledger_work_trigger_authority_v1('{org}','{a}','{work}','{person}','{person}','{action}');
  RAISE EXCEPTION 'Private authority helper was callable';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN
  INSERT INTO atlas.work_allocations(organization_id,work_item_id,assignee_canonical_person_id,allocation_role,state,
   allocated_at,establishment_basis_kind,establishment_basis,metadata)
  VALUES('{org}','{work}','{person}','responsible','active',now(),'ledger_connection_direct_assignment',
   {quote(json.dumps(basis))}::jsonb,'{{"source":"native_ledger_intake_responsibility_v1","workerAttestedAsSelf":false}}');
  RAISE EXCEPTION 'Direct allocation write unexpectedly admitted';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $test$;
ROLLBACK;
"""
    run=subprocess.run(["psql",args.db_url,"-X","-v","ON_ERROR_STOP=1","-q"],input=statement,
                       capture_output=True,text=True)
    check(run.returncode==0,role+" fabricated context/direct write probe failed; inspect private diagnostics without printing the context")
check(sql(f"select count(*) from atlas.work_allocations where work_item_id='{work}'")==before,"denied direct allocations unchanged")
print("PASS signed worker, authenticated and anon fabricated-context/direct-write denial",flush=True)
self_rpc("shared_atlas_ledger_work_revoke_self_v1",{"p_authorization_id":gb})
check([x["ledgerId"] for x in srv("shared_atlas_ledger_work_ledgers_service_v1",base)["items"]]==[a],"independent grant remains")
private_reads()
print("PASS actual private operations after independent Ledger revocation",flush=True)
# Ensure the ephemeral authority context is not persisted in original Work or
# allocation source receipts. Credential table is the only intended hash store.
check(sql(f"select count(*) from atlas.work_items where metadata::text like '%{digest}%'")=="0","digest absent from Work metadata")
check(sql(f"select count(*) from atlas.work_allocations where metadata::text like '%{digest}%' or establishment_basis::text like '%{digest}%'")=="0","digest absent from allocation source")
print("PASS supplemental acceptance; fictional clone only",flush=True)
