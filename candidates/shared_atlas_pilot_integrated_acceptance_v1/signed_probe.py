#!/usr/bin/env python3
"""Local-only actual signed admission/connection diagnostic, not native activation proof.

Requires an independently approved current-schema clone; apply integration.sql and
postconditions.sql, then the existing fictional claim fixture. No fake JWTs.
Never run against production, remote API, or a nonempty user-data clone.
"""
import argparse,importlib.util,json,re,subprocess,uuid,os,sys
from pathlib import Path
HERE=Path(__file__).resolve().parent
ROOT=HERE.parents[1]
spec=importlib.util.spec_from_file_location("local_claim",ROOT/"scripts/validate-atlas-work-prerequisite-signed-http.py")
w=importlib.util.module_from_spec(spec);spec.loader.exec_module(w)
c1=w.c1
def check(ok,why):
 if not ok:raise AssertionError(why)
def sql(db,q):
 result=subprocess.run(["psql",db,"-X","-A","-t","-v","ON_ERROR_STOP=1","-v","VERBOSITY=verbose","-c",q],capture_output=True,text=True)
 if result.returncode:
  # Keep server diagnostics local; never echo the connection string or SQL text.
  detail=result.stderr.strip()
  detail=re.sub(r"postgres(?:ql)?://[^\s'\"]+","[local-db-url-redacted]",detail)
  print("psql failed; exit="+str(result.returncode)+"\n"+detail,file=sys.stderr,flush=True)
  raise RuntimeError("Local SQL failed; see private diagnostic log")
 return result.stdout.strip()
def count(db,t):return sql(db,"select count(*) from "+t)
def yes(api,key,token,name,args):
 status,out=w.rpc(api,key,token,name,args)
 check(status==200 and isinstance(out,dict) and out.get("ok") is True,f"{name}: HTTP {status}, code {out.get('code') if isinstance(out,dict) else '?'}")
 return out
def deny(api,key,token,name,args):
 status,out=w.rpc(api,key,token,name,args)
 check(status in (401,403) and isinstance(out,dict) and (not token or out.get("code")=="42501"),f"{name}: source denial not proved: HTTP {status}")
def expect_db_denial(db,q,code):
 result=subprocess.run(["psql",db,"-X","-A","-t","-v","ON_ERROR_STOP=1","-v","VERBOSITY=verbose","-c",q],capture_output=True,text=True)
 check(result.returncode!=0 and re.search(r"\b"+code+r"\b",result.stderr) is not None,"Expected database denial "+code)
def expect_rpc_denial(api,key,token,name,args,code):
 status,out=w.rpc(api,key,token,name,args)
 check(status>=400 and isinstance(out,dict) and out.get("code")==code,name+" expected "+code+"; status "+str(status))
def run_institutional_pilot(db,api,key,signed,reviewer,reviewer_person,principal_practitioner=False):
 # Same actual signed sessions and restored schema as the passing connection test.
 # Owner is a fixture sponsor, not the new Ledger governor. Practitioner is
 # independent. The distinct existing no-seat fictional Person may practice
 # but is not assigned to this implementation case.
 root_person="e5200000-0000-4000-8000-000000000101"
 foreign_person="e5200000-0000-4000-8000-000000000104"
 practitioner_token,practitioner_claims=c1.sign_in(api,key,"pilot-reviewer")
 check(practitioner_claims["sub"]==reviewer and practitioner_claims.get("session_id"),"Genuine assigned practitioner session required")
 check(sql(db,f"select count(*) from auth.sessions where id='{practitioner_claims['session_id']}'::uuid and user_id='{reviewer}'::uuid")=="1","Practitioner provider session absent")
 if not principal_practitioner:
  sql(db,f"""insert into atlas.implementation_practitioners(human_user_id,authorization_basis)
  values('{c1.NO_SEAT}','{{"fixture":"independent unassigned practitioner"}}');""")
 sponsor=signed["owner"];foreign=signed["no-seat"];outsider=signed["outsider"]
 check(sql(db,f"select count(*) from reality.auth_person_bindings where auth_user_id='{c1.NO_SEAT}' and person_entity_id='{foreign_person}' and binding_state='active'")=="1","Unassigned practitioner fixture binding")
 subject=str(uuid.uuid4());claim=str(uuid.uuid4())
 other_subject=str(uuid.uuid4());other_claim=str(uuid.uuid4())
 sql(db,f"""
 insert into reality.entities(id,stable_key,entity_kind,display_name,identity_state) values
 ('{subject}','pilot-fixture:{subject}','business','Fictional Pilot Institution','canonical'),
 ('{other_subject}','pilot-fixture:{other_subject}','business','Other Fictional Institution','canonical');
 insert into reality.entity_claims(id,claimant_person_entity_id,claimed_entity_id,claim_kind,claim_state,claim_basis,verified_at) values
 ('{claim}','{root_person}','{subject}','institutional_standing','verified','{{"fixture":true}}',now()),
 ('{other_claim}','{root_person}','{other_subject}','institutional_standing','verified','{{"fixture":true}}',now());
 """)
 invariant=("ledger.ledgers","ledger.seats","atlas.ledgers","atlas.organizations","atlas.organization_memberships","atlas.principal_ledger_authorities","atlas.implementation_purchases","atlas.ledger_entitlements","atlas.work_items","atlas.people","atlas.principals","reality.entities")
 before={t:count(db,t) for t in invariant}
 native_before=int(count(db,"ledger.onboarding_cases"))
 expiry=sql(db,"select (now()+interval '1 day')::text")
 approval=str(uuid.uuid4())
 boundary="Initial fictional operations boundary"
 def proposal(approval_id,subject_id,scope):
  return f"""select atlas.admit_institutional_pilot_case_internal_v1(
 '{approval_id}','clone-only:fictional-pilot-approval','{subject_id}','{scope}',
 '{boundary}','{root_person}','{c1.OWNER}','{reviewer_person}','{reviewer}','{expiry}'::timestamptz)"""
 stmt=proposal(approval,subject,"initial-operations")
 created=json.loads(sql(db,stmt));case=created["implementationCaseId"]
 check(created.get("state")=="awaiting_setup_human" and created.get("purchaseCreated") is False and created.get("ledgerCreated") is False,"Incorrect pending institutional case")
 check(json.loads(sql(db,stmt)).get("idempotent") is True,"Institutional approval replay failed")
 if principal_practitioner:
  check(sql(db,f"select atlas.institutional_pilot_case_practitioner_current_internal_v1('{case}','{reviewer}','{reviewer_person}')")=="t","Exact assigned Principal role")
  check(sql(db,f"select atlas.institutional_pilot_case_practitioner_current_internal_v1('{uuid.uuid4()}','{reviewer}','{reviewer_person}')")=="f","No unrelated case role")
  check(sql(db,f"select atlas.institutional_pilot_case_practitioner_current_internal_v1('{case}','{c1.NO_SEAT}','{foreign_person}')")=="f","Unassigned legacy practitioner has no case role")
  check(sql(db,f"select count(*) from atlas.implementation_practitioners where human_user_id='{reviewer}' and status='active'")=="0","No global vendor authority for case Principal")
  st,out=w.rpc(api,key,practitioner_token,"implementation_workbench_self_api_v2",{})
  check(st==200 and isinstance(out,dict) and out.get("ok") is False,"Principal cannot enter legacy vendor workbench")
  sql(db,f"""begin;
  update atlas.implementation_case_participants set active=false,ended_at=now()
  where implementation_case_id='{case}' and relationship_kind='practitioner';
  do $test$ begin
   if atlas.institutional_pilot_case_practitioner_current_internal_v1('{case}','{reviewer}','{reviewer_person}') then
    raise exception 'Ended exact assignment unexpectedly current';
   end if;
  end; $test$; rollback;""")
  print("PASS exact Principal case assignment, unrelated actor/case denial, legacy isolation and assignment withdrawal")
 expect_db_denial(db,proposal(approval,subject,"different-operations"),"23505")
 expect_db_denial(db,proposal(str(uuid.uuid4()),subject,"initial-operations"),"23505")
 read="read_institutional_pilot_sponsor_self_api_v1"
 respond="respond_institutional_pilot_sponsor_self_api_v1"
 admit="admit_institutional_pilot_native_onboarding_self_api_v1"
 args={"p_case_id":case}
 admit_args={"p_case":case,"p_claim":claim}
 # No information or operation by ordinary outsider, other practitioner, or anon.
 for token in (foreign,outsider,None):
  deny(api,key,token,read,args)
  deny(api,key,token,respond,dict(args,p_decision="accept"))
  deny(api,key,token,admit,admit_args)
 view=yes(api,key,sponsor,read,args)
 check(view.get("subjectName")=="Fictional Pilot Institution" and view.get("boundary")==boundary and view.get("purchaseRequired") is False and view.get("ledgerActivated") is False,"Sponsor projection mismatch")
 # Assigned practitioner cannot advance until sponsor accepts.
 deny(api,key,practitioner_token,admit,admit_args)
 # Earlier general case paths must treat pilot cases as unavailable even
 # to an otherwise authorized practitioner. Compare with nonexistent case.
 missing=str(uuid.uuid4())
 for rpc in ("implementation_case_self_api_v2","implementation_case_workspace_self_api_v1","implementation_operating_knowledge_self_api_v1","implementation_reality_candidates_self_api_v2"):
  st,out=w.rpc(api,key,foreign,rpc,{"p_implementation_case_id":case})
  ms,empty=w.rpc(api,key,foreign,rpc,{"p_implementation_case_id":missing})
  check(st==ms and out==empty and isinstance(out,dict) and out.get("ok") is False,"Legacy case disclosure via "+rpc)
 expect_rpc_denial(api,key,foreign,"claim_implementation_case_self_api_v1",{"p_implementation_case_id":case},"23503")
 expect_rpc_denial(api,key,foreign,"create_implementation_thread_self_api_v1",{"p_implementation_case_id":case,"p_work_area":"work","p_title":"Forbidden fictional thread"},"23503")
 workbench=yes(api,key,foreign,"implementation_workbench_self_api_v2",{})
 check(all(i.get("implementationCaseId")!=case for i in workbench.get("items",[])),"Legacy workbench disclosed held pilot")
 # Explicit sponsor consent does not confer operational authority.
 accepted=yes(api,key,sponsor,respond,dict(args,p_decision="accept"))
 check(accepted.get("decision")=="accepted" and accepted.get("state")=="in_implementation" and accepted.get("governingAuthorityGranted") is False,"Wrong sponsor acceptance receipt")
 check(yes(api,key,sponsor,respond,dict(args,p_decision="accept")).get("idempotent") is True,"Sponsor consent replay failed")
 deny(api,key,sponsor,respond,dict(args,p_decision="decline"))
 check(sql(db,f"select count(*) from atlas.implementation_case_participants where implementation_case_id='{case}' and relationship_kind='setup_sponsor' and active and verified_at is not null")=="1","No exact sponsor participation")
 deny(api,key,sponsor,admit,admit_args)
 deny(api,key,foreign,admit,admit_args)
 deny(api,key,practitioner_token,admit,{"p_case":case,"p_claim":other_claim})
 # Same real signed actor, correct subject claim and exact native onboarding.
 receipt=yes(api,key,practitioner_token,admit,admit_args)
 native_id=receipt["nativeOnboardingId"]
 check(receipt.get("state")=="in_progress" and receipt.get("canActivate") is False and receipt.get("ledgerCreated") is False,"Admission improperly activated")
 check(yes(api,key,practitioner_token,admit,admit_args).get("nativeOnboardingId")==native_id,"Replay generated another native case")
 check(yes(api,key,practitioner_token,admit,admit_args).get("idempotent") is True,"Native admission replay failed")
 check(sql(db,f"select count(*) from atlas.implementation_cases c join ledger.onboarding_cases n on n.id=c.pilot_native_onboarding_id where c.id='{case}' and n.id='{native_id}' and n.subject_entity_id='{subject}' and n.verified_claim_id='{claim}' and n.onboarding_state='in_progress'")=="1","Exact typed source correspondence absent")
 expect_db_denial(db,f"update ledger.onboarding_cases set onboarding_state='ready_to_activate' where id='{native_id}'","23514")
 expect_db_denial(db,f"update ledger.onboarding_cases set desired_ledger_name='Changed fictional identity' where id='{native_id}'","23514")
 # Decline is terminal and produces no sponsor participation or native case.
 declined_case=json.loads(sql(db,proposal(str(uuid.uuid4()),other_subject,"decline-operations")))["implementationCaseId"]
 declined=yes(api,key,sponsor,respond,{"p_case_id":declined_case,"p_decision":"decline"})
 check(declined.get("state")=="cancelled" and declined.get("decision")=="declined","Declined proposal not cancelled")
 check(yes(api,key,sponsor,respond,{"p_case_id":declined_case,"p_decision":"decline"}).get("idempotent") is True,"Decline replay failed")
 deny(api,key,sponsor,respond,{"p_case_id":declined_case,"p_decision":"accept"})
 deny(api,key,practitioner_token,admit,{"p_case":declined_case,"p_claim":other_claim})
 check(sql(db,f"select count(*) from atlas.implementation_case_participants where implementation_case_id='{declined_case}' and relationship_kind='setup_sponsor'")=="0","Decline created sponsor participation")
 # Revoked genuine sessions must no longer admit or respond.
 sql(db,f"delete from auth.sessions where id='{practitioner_claims['session_id']}'::uuid")
 deny(api,key,practitioner_token,admit,admit_args)
 sponsor_claims=c1.jwt_payload(sponsor) if hasattr(c1,"jwt_payload") else None
 check(sponsor_claims and sponsor_claims.get("session_id"),"Sponsor signed session absent")
 sql(db,f"delete from auth.sessions where id='{sponsor_claims['session_id']}'::uuid")
 deny(api,key,sponsor,respond,dict(args,p_decision="accept"))
 check(int(count(db,"ledger.onboarding_cases"))==native_before+1,"Unexpected native onboarding count")
 for t,n in before.items():check(count(db,t)==n,"Institutional admission mutated "+t)
 print("PASS signed institutional sponsor consent and exact held native onboarding; denial, replay, decline, legacy isolation, revocation and no authority grant")

def main():
 p=argparse.ArgumentParser();p.add_argument("--db-url",required=True);p.add_argument("--output",required=True);p.add_argument("--principal-practitioner",action="store_true");a=p.parse_args()
 db=a.db_url
 check(bool(re.fullmatch(r"postgres(ql)?://[^@]+@127[.]0[.]0[.]1:[0-9]+/postgres",db)),"Local DB only")
 env={}
 for line in subprocess.check_output(["supabase","status","-o","env"],text=True).splitlines():
  if "=" in line:
   k,v=line.split("=",1);env[k.strip()]=v.strip().strip('"')
 check(env.get("DB_URL")==db,"DB URI must exactly match the running local Supabase CLI stack")
 api,key=c1.local_status()
 check(count(db,"auth.users")=="5","Expected exact five-user synthetic fixture, not real users")
 check(sql(db,"select count(*) from auth.users where id::text like 'e5200000-0000-4000-8000-00000000000%'")=="5","Fixture identity mismatch")
 check(sql(db,"select count(*) from atlas.first_time_person_admission_cases")=="0","Fresh integration clone required")
 check(sql(db,"select count(*) from atlas.native_ledger_person_connection_invites")=="0","Fresh connection clone required")
 identities=w.setup_auth(db)
 signed={}
 for name,uid in identities:
  token,claims=c1.sign_in(api,key,name)
  check(claims.get("sub")==uid and claims.get("session_id"),"Local signed actor mismatch")
  signed[name]=token
 # A distinct fifth active applicant, not any existing Person in the fixture.
 applicant="e5200000-0000-4000-8000-000000000009"
 address="atlas-c1-pilot-new@example.invalid"
 reviewer="e5200000-0000-4000-8000-000000000006"
 reviewer_person="e5200000-0000-4000-8000-000000000107"
 sql(db,f"""
 insert into auth.users(id,aud,role,instance_id,email,encrypted_password,email_confirmed_at,created_at,updated_at,
 confirmation_token,recovery_token,email_change,email_change_token_new,email_change_token_current,phone_change,phone_change_token,reauthentication_token,
 raw_app_meta_data,raw_user_meta_data)
 values('{reviewer}','authenticated','authenticated','00000000-0000-0000-0000-000000000000',
 'atlas-c1-pilot-reviewer@example.invalid',extensions.crypt('{c1.PASSWORD}',extensions.gen_salt('bf')),now(),now(),now(),
 '','','','','','','','','{{"provider":"email","providers":["email"]}}','{{}}');
 insert into auth.identities(id,provider_id,user_id,identity_data,provider,created_at,updated_at)
 values(gen_random_uuid(),'atlas-c1-pilot-reviewer@example.invalid','{reviewer}',
 jsonb_build_object('sub','{reviewer}','email','atlas-c1-pilot-reviewer@example.invalid'),'email',now(),now());
 insert into reality.entities(id,stable_key,entity_kind,display_name,identity_state)
 values('{reviewer_person}','atlas-c1-pilot-reviewer','person','Fictional Pilot Reviewer','canonical');
 insert into atlas.people(id,display_name,status) values('{reviewer_person}','Fictional Pilot Reviewer','active');
 insert into reality.auth_person_bindings(auth_user_id,person_entity_id,binding_state,binding_basis)
 values('{reviewer}','{reviewer_person}','active','{{"cloneFixture":true}}');
 insert into auth.users(id,aud,role,instance_id,email,encrypted_password,email_confirmed_at,created_at,updated_at,
 confirmation_token,recovery_token,email_change,email_change_token_new,email_change_token_current,phone_change,phone_change_token,reauthentication_token,
 raw_app_meta_data,raw_user_meta_data)
 values('{applicant}','authenticated','authenticated','00000000-0000-0000-0000-000000000000',
 '{address}',extensions.crypt('{c1.PASSWORD}',extensions.gen_salt('bf')),now(),now(),now(),
 '','','','','','','','','{{"provider":"email","providers":["email"]}}','{{}}');
 insert into auth.identities(id,provider_id,user_id,identity_data,provider,created_at,updated_at)
 values(gen_random_uuid(),'{address}','{applicant}',jsonb_build_object('sub','{applicant}','email','{address}'),'email',now(),now());
 notify pgrst,'reload schema';
 """)
 if a.principal_practitioner:
  check(sql(db,"select to_regprocedure('atlas.institutional_pilot_case_practitioner_current_internal_v1(uuid,uuid,uuid)') is not null")=="t","Exact case role correction required")
  reviewer_principal="e5200000-0000-4000-8000-000000000117"
  # Fictional Principal established before case admission; independent vendor
  # reviews first-time identity under the original unchanged admission path.
  sql(db,f"""
  insert into atlas.person_auth_credentials(person_id,credential_kind,auth_user_id,status,provenance)
  values('{reviewer_person}','supabase_auth_user','{reviewer}','active','{{"cloneFixture":true}}');
  insert into atlas.principals(id,user_id,person_id,stable_key,name,status)
  values('{reviewer_principal}','{reviewer}','{reviewer_person}','fictional-pilot-preparation-principal','Fictional pilot practitioner','active');
  insert into atlas.personal_atlas_access_grants(principal_id,grant_kind,basis)
  select '{reviewer_principal}','disposable_test','{{"cloneOnly":true}}'
  where not exists(select 1 from atlas.personal_atlas_access_grants where principal_id='{reviewer_principal}');
  insert into personal.atlases(person_entity_id,atlas_state,native)
  select '{reviewer_person}','active',true where not exists(select 1 from personal.atlases where person_entity_id='{reviewer_person}');
  insert into atlas.implementation_practitioners(human_user_id,authorization_basis)
  values('{c1.NO_SEAT}','{{"fixture":"independent identity reviewer and unassigned institutional practitioner"}}');
  """)
  expect_db_denial(db,f"insert into atlas.implementation_practitioners(human_user_id,authorization_basis) values('{reviewer}','{{}}')","23514")
  identity_reviewer,identity_reviewer_person=c1.NO_SEAT,"e5200000-0000-4000-8000-000000000104"
 else:
  sql(db,f"""insert into atlas.implementation_practitioners(human_user_id,authorization_basis)
  values('{reviewer}','{{"fixture":"canonical fictional practitioner"}}');""")
  identity_reviewer,identity_reviewer_person=reviewer,reviewer_person
 recipient,claims=c1.sign_in(api,key,"pilot-new")
 check(claims["sub"]==applicant and claims.get("session_id"),"Actual recipient token required")
 check(sql(db,f"select count(*) from auth.sessions where id='{claims['session_id']}'::uuid and user_id='{applicant}'::uuid")=="1","Actual provider session missing")
 tables=("ledger.ledgers","ledger.seats","atlas.organization_memberships","atlas.principal_ledger_authorities","atlas.personal_atlas_access_grants","atlas.personal_atlas_purchases","atlas.households","atlas.work_items")
 before={t:count(db,t) for t in tables}
 initial={t:count(db,t) for t in ("reality.entities","reality.auth_person_bindings","personal.atlases","atlas.principals","atlas.people","atlas.person_auth_credentials","atlas.person_sign_in_emails")}
 discover="next_first_time_person_admission_self_api_v1"
 decision="respond_first_time_person_admission_self_api_v1"
 check(yes(api,key,recipient,discover,{}).get("state")=="none","Unapproved recipient should have no case")
 approval=str(uuid.uuid4())
 case=json.loads(sql(db,f"""select atlas.prepare_first_time_person_admission_internal_v1(
 '{approval}','clone-only:fictional-approval','clone-only:separate fictional identity',
 '{applicant}','Fictional Pilot Contractor','{identity_reviewer}','{identity_reviewer_person}',
 'verified_video_call',now()+interval '1 day')"""))["caseId"]
 check(yes(api,key,recipient,discover,{}).get("admission",{}).get("caseId")==case,"Ordinary sign-in did not discover own case")
 check(yes(api,key,signed["outsider"],discover,{}).get("state")=="none","Foreign case disclosed")
 args={"p_case":case,"p_decision":"accept","p_timezone":"America/Mexico_City"}
 deny(api,key,signed["outsider"],decision,args);deny(api,key,None,decision,args)
 admitted=yes(api,key,recipient,decision,args)
 person=admitted["personId"]
 check(yes(api,key,recipient,decision,args).get("idempotent") is True,"Duplicate admission")
 check(yes(api,key,recipient,discover,{}).get("state")=="none","Resolved identity still appears")
 for t,n in initial.items():check(int(count(db,t))==int(n)+1,"Wrong identity delta "+t)
 for t,n in before.items():check(count(db,t)==n,"Identity admission mutated "+t)
 print("PASS genuine signed first-time admission, exact discovery, denial, replay and no operational authority")
 # Existing fixture Ledger only: this does not prove a newly activated pilot Ledger.
 next_conn="next_native_ledger_person_connection_self_api_v1"
 respond="respond_native_ledger_person_connection_self_api_v1"
 check(yes(api,key,recipient,next_conn,{}).get("state")=="none","Uninvited Person has no pending connection")
 invite=str(uuid.uuid4())
 expiry=sql(db,"select (now()+interval '1 day')::text")
 proposal={"p_organization_id":c1.ORG,"p_ledger_id":c1.LEDGER_A,"p_recipient_person_id":person,
 "p_invite_id":invite,"p_terms":"Fictional contractor connection; no work accepted.","p_expires_at":expiry}
 yes(api,key,signed["owner"],"propose_native_ledger_person_connection_self_api_v1",proposal)
 shown=yes(api,key,recipient,next_conn,{})
 check(shown.get("invitation",{}).get("inviteId")==invite,"Ordinary entry missed own invitation")
 check(yes(api,key,signed["owner"],next_conn,{}).get("state")=="none","Proposer received recipient-only disclosure")
 deny(api,key,signed["owner"],respond,{"p_invite_id":invite,"p_decision":"accept"})
 result=yes(api,key,recipient,respond,{"p_invite_id":invite,"p_decision":"accept"})
 check(result.get("seatId"),"No actual consent seat")
 check(yes(api,key,recipient,respond,{"p_invite_id":invite,"p_decision":"accept"}).get("idempotent") is True,"Duplicate connection")
 check(yes(api,key,recipient,next_conn,{}).get("state")=="none","Resolved invitation still appears")
 for t,n in before.items():check(int(count(db,t))==int(n)+(1 if t=="ledger.seats" else 0),"Connection mutated "+t)
 sql(db,f"delete from auth.sessions where id='{claims['session_id']}'::uuid")
 deny(api,key,recipient,next_conn,{})
 print("PASS genuine signed connection discovery, consent, replay, source denial and revoked session")
 run_institutional_pilot(db,api,key,signed,reviewer,reviewer_person,a.principal_practitioner)
 Path(a.output).write_text("PASS first-time identity and connection against EXISTING fictional Ledger; signed institutional consent and exact held native onboarding. NOT PROVEN: new Ledger activation, full indirect legacy privacy, browser, Work, production.\n")
if __name__=="__main__":main()
