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
def main():
 p=argparse.ArgumentParser();p.add_argument("--db-url",required=True);p.add_argument("--output",required=True);a=p.parse_args()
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
 insert into atlas.implementation_practitioners(human_user_id,authorization_basis)
 values('{reviewer}','{{"fixture":"canonical fictional practitioner"}}');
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
 '{applicant}','Fictional Pilot Contractor','{reviewer}','{reviewer_person}',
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
 Path(a.output).write_text("PASS first-time identity and connection against EXISTING fictional Ledger. NOT PROVEN: new Ledger activation, institutional admission signed lifecycle, browser, Work, production.\n")
if __name__=="__main__":main()
