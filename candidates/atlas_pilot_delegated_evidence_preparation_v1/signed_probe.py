#!/usr/bin/env python3
"""Focused fictional local witness after the accepted native activation probe.
No production access. The caller must supply the existing disposable current-
schema stack, prior signed review and this companion installed, before Work.
This is not a new database restoration, release path or authority bootstrap.
"""
import argparse,hashlib,importlib.util,json,os,re,subprocess,uuid
from pathlib import Path
helper=Path(__file__).resolve().parents[2]/"scripts/validate-atlas-c1-signed-http.py"
spec=importlib.util.spec_from_file_location("local_auth",helper)
auth=importlib.util.module_from_spec(spec);spec.loader.exec_module(auth)
def check(ok,label):
    if not ok: raise AssertionError(label)
def uid():return str(uuid.uuid4())

# The pinned claim fixture retains 005 solely as retired historical provenance.
# It has no email, no active binding or credential, and a long future ban.
# Four signed C1 actors plus two pilot actors are the only sign-in identities.
RETIRED="e5200000-0000-4000-8000-000000000005"
RETIRED_PERSON="e5200000-0000-4000-8000-000000000105"
EXPECTED_USERS={
    auth.OWNER:"atlas-c1-owner@example.invalid",
    auth.WORKER:"atlas-c1-worker@example.invalid",
    auth.OUTSIDER:"atlas-c1-outsider@example.invalid",
    auth.NO_SEAT:"atlas-c1-no-seat@example.invalid",
    "e5200000-0000-4000-8000-000000000006":"atlas-c1-pilot-reviewer@example.invalid",
    "e5200000-0000-4000-8000-000000000009":"atlas-c1-pilot-new@example.invalid",
    RETIRED:None,
}
def exact_fixture_users(rows):
    return (isinstance(rows,list) and len(rows)==len(EXPECTED_USERS)
        and all(isinstance(row,dict) and set(row)=={"id","email","banned"}
                and row["id"] in EXPECTED_USERS
                and row["email"]==EXPECTED_USERS[row["id"]]
                and row["banned"] is (row["id"]==RETIRED) for row in rows)
        and {row["id"] for row in rows}==set(EXPECTED_USERS))

def fixture_guard_selftest():
    rows=[{"id":user,"email":email,"banned":user==RETIRED}
          for user,email in EXPECTED_USERS.items()]
    check(exact_fixture_users(rows),"Exact fictional fixture should pass")
    check(not exact_fixture_users(rows[:-1]),"Missing historical user must fail")
    check(not exact_fixture_users(rows+[rows[0]]),"Unexpected extra user must fail")
    for user,field,value in (
        (RETIRED,"banned",False),(RETIRED,"email","retired@example.invalid"),
        (auth.OWNER,"email",None),(auth.OWNER,"email","unrelated@example.invalid"),
        (auth.OWNER,"email","real@example.com"),(auth.OWNER,"banned",True),
        (RETIRED,"id","00000000-0000-4000-8000-000000000001"),
        (auth.OWNER,"id",auth.WORKER)):
        altered=[dict(row,**{field:value}) if row["id"]==user else dict(row) for row in rows]
        check(not exact_fixture_users(altered),"Altered fictional fixture must fail: "+field)
    print("PASS exact fictional identity fixture guard; rejects missing, extra, substituted, active retired and unexpected email identities")

def verify_fixture_users(sql):
    rows=json.loads(sql("""select coalesce(json_agg(json_build_object(
        'id',id,'email',email,'banned',coalesce(banned_until>now(),false)) order by id),'[]'::json)
        from auth.users"""))
    check(exact_fixture_users(rows),"Only exact six fictional sign-in identities and one banned retired identity")
    check(sql(f"""select (
      (select count(*) from reality.auth_person_bindings
         where auth_user_id='{RETIRED}' and person_entity_id='{RETIRED_PERSON}'
           and binding_state='retired' and retired_at is not null)=1
      and not exists(select 1 from reality.auth_person_bindings
         where auth_user_id='{RETIRED}' and binding_state='active')
      and (select count(*) from atlas.person_auth_credentials
         where auth_user_id='{RETIRED}' and person_id='{RETIRED_PERSON}'
           and status='retired' and retired_at is not null)=1
      and not exists(select 1 from atlas.person_auth_credentials
         where auth_user_id='{RETIRED}' and status='active')
      and not exists(select 1 from auth.identities where user_id='{RETIRED}')
      and not exists(select 1 from auth.sessions where user_id='{RETIRED}')
      )""")=="t","Exact retired identity must have no active authentication or session")

def main():
    parser=argparse.ArgumentParser()
    parser.add_argument("--db-url",required=True)
    parser.add_argument("--output",required=True)
    args=parser.parse_args()
    db=args.db_url
    check(re.fullmatch(r"postgresql://postgres:postgres@127[.]0[.]0[.]1:[0-9]+/postgres",db),"Disposable loopback only")
    check(not any(os.getenv(k) for k in ("NOEL_CORE_DATABASE_URL","DATABASE_URL","SUPABASE_DB_URL","SUPABASE_ACCESS_TOKEN","SUPABASE_SERVICE_ROLE_KEY","SUPABASE_SECRET_KEY","PGHOST","PGSERVICE","PGOPTIONS")),"Hosted or inherited runtime settings refused")
    local=dict(line.split("=",1) for line in subprocess.check_output(["supabase","status","-o","env"],text=True).splitlines() if "=" in line)
    check(local.get("DB_URL","").strip().strip('"')==db,"Exact local CLI stack required")
    api,key=auth.local_status()
    service=(local.get("SERVICE_ROLE_KEY") or local.get("SUPABASE_SERVICE_ROLE_KEY") or "").strip().strip('"')
    check(bool(service),"Local service role required")
    def sql(q):
        result=subprocess.run(["psql",db,"-X","-A","-t","-v","ON_ERROR_STOP=1","-v","VERBOSITY=verbose","-c",q],capture_output=True,text=True)
        if result.returncode:
            match=re.search(r"\b(?:ERROR|FATAL):\s+([A-Z0-9]{5}):",result.stderr)
            raise RuntimeError("Disposable SQL failed, SQLSTATE "+(match.group(1) if match else "unavailable"))
        return result.stdout.strip()
    verify_fixture_users(sql)
    check(sql("select count(*) from atlas.delegated_agent_authorizations")=="0" and sql("select count(*) from atlas.delegated_agent_credentials")=="0" and sql("select count(*) from atlas.delegated_agent_carriers")=="0","Fresh disposable carrier custody required")
    check(sql("select count(*) from atlas.institutional_pilot_activation_reviews where activated_ledger_id is not null")=="1","Exact prior fictional activation required")
    check(sql("select count(*) from atlas.pilot_evidence_review_packets_v1 where phase='operations'")=="0","Operations phase not yet exercised")
    check(sql("select to_regprocedure('public.prepare_pilot_evidence_service_v1(text,uuid,uuid,text,uuid,jsonb)') is not null and to_regprocedure('public.shared_atlas_operational_connection_context_service_v1(text)') is not null and to_regprocedure('public.list_practitioner_assisted_accounts_service_v1(text)') is not null")=="t","Current installed connector and held companion required")
    case=json.loads(sql("""select row_to_json(x) from (select c.id,c.pilot_subject_entity_id,c.pilot_boundary_key,c.pilot_practitioner_auth_id,c.pilot_practitioner_person_id,c.pilot_sponsor_auth_id,r.activated_ledger_id
    from atlas.institutional_pilot_activation_reviews r join atlas.implementation_cases c on c.id=r.implementation_case_id where r.activated_ledger_id is not null and c.state='partially_active') x"""))
    cid,subject,person,user=[str(uuid.UUID(case[k])) for k in ("id","pilot_subject_entity_id","pilot_practitioner_person_id","pilot_practitioner_auth_id")]
    check(case["pilot_sponsor_auth_id"]!=user,"Separate sponsor required")
    tokens={}
    for name in ("pilot-reviewer","owner","no-seat","outsider"):
        token,claims=auth.sign_in(api,key,name)
        tokens[name]=token
        if name=="pilot-reviewer":check(claims["sub"]==user,"Exact signed practitioner")
        if name=="owner":check(claims["sub"]==case["pilot_sponsor_auth_id"],"Exact signed sponsor")
    def rpc(name,params,role):
        return auth.rpc(api,service if role=="service" else key,name,params,service if role=="service" else tokens.get(role))
    def yes(name,params,role="pilot-reviewer"):
        status,v=rpc(name,params,role)
        check(status==200 and isinstance(v,dict),f"{name} expected success, HTTP {status}, SQL code {v.get('code') if isinstance(v,dict) else 'nonobject'}")
        return v
    def no(name,params,role,code="42501"):
        status,v=rpc(name,params,role)
        check(status>=400 and isinstance(v,dict) and v.get("code")==code,f"{name} expected {code}, HTTP {status}, SQL code {v.get('code') if isinstance(v,dict) else 'nonobject'}")
    # The earlier witness assigned this already-existing Principal by exact
    # case admission; do not create a new Principal or a second credential here.
    check(sql(f"select atlas.institutional_pilot_case_practitioner_current_internal_v1('{cid}','{user}','{person}')")=="t","Exact current principal case role")
    check(sql(f"select count(*) from atlas.implementation_practitioners where human_user_id='{user}' and status='active'")=="0","No legacy vendor credential")
    principal=str(uuid.UUID(sql(f"select id from atlas.principals where user_id='{user}' and person_id='{person}' and status='active'")))
    check(sql(f"select count(*) from atlas.personal_atlas_access_grants where principal_id='{principal}' and state='active'")=="1","Existing active Personal Atlas fixture")
    sql(f"""insert into atlas.delegated_agent_carriers(stable_key,display_name,carrier_kind,provider_key,metadata)
      values('chatgpt_atlas_private','Fictional private Atlas carrier','ai_agent','openai',
        jsonb_build_object('pluginId','plugin_asdk_app_sites_4c5c75d7fb808191a0f80e42ba2ce6e1','ownerPrincipalId','{principal}'));""")
    anchor=yes("shared_atlas_operational_connection_enroll_self_v1",{})["authorizationId"]
    digest=hashlib.sha256(os.urandom(32)).hexdigest()
    yes("shared_atlas_operational_connection_issue_service_v1",{"p_authorization":anchor,"p_token_hash":digest},"service")
    ctx_rpc="shared_atlas_operational_connection_context_service_v1"
    context_before=yes(ctx_rpc,{"p_token_hash":digest},"service")
    accounts="list_practitioner_assisted_accounts_service_v1"
    check(yes(accounts,{"p_token_hash":digest},"service")["items"]==[],"No unrelated personal account consent")
    case_args={"p_case":cid,"p_phase":"operations"}
    enroll="enroll_pilot_preparation_self_api_v1";read="read_pilot_preparation_self_api_v1";revoke="revoke_pilot_preparation_self_api_v1"
    expires=sql("select (now()+interval '1 day')::text")
    params=dict(case_args,p_expires=expires)
    check(yes(read,case_args)["eligible"] is False,"Practitioner alone cannot enroll dual-role preparation")
    no(enroll,params,"pilot-reviewer");no(enroll,params,"owner");no(enroll,params,"no-seat")
    custody=uid()
    # Exact fictional custody adjudication copied from prior tested fixture
    # shape. No private evidence is generated or claimed authentic.
    boundary=case["pilot_boundary_key"].replace("'","''")
    sql(f"""insert into reality.responsibility_relations(id,carrier_person_entity_id,responsibility_key,title,jurisdiction_kind,jurisdiction_entity_id,permitted_operations,scope,establishment_kind,establishment_basis)
    values('{custody}','{person}','institutional_pilot_evidence_custody','Fictional dual-role custody','entity','{subject}',
      array['pilot.operations.review.admit'],jsonb_build_object('implementationCaseId','{cid}','boundaryKey','{boundary}'),'clone_fixture','{{"fictional":true}}')""")
    check(yes(read,case_args)["eligible"] is True,"Exact case custody and practitioner required")
    grant=yes(enroll,params)["grantId"]
    check(yes(enroll,params)["grantId"]==grant,"Exact enrollment replay")
    check(yes(ctx_rpc,{"p_token_hash":digest},"service")==context_before,"Existing operational context unchanged")
    check(yes(accounts,{"p_token_hash":digest},"service")["items"]==[],"Account discovery unaffected")
    no(read,case_args,"outsider")
    missing=yes(read,dict(case_args,p_case=uid()))
    check(missing["grants"]==[] and missing["eligible"] is False,"No unrelated grant or case disclosure")
    check(yes(read,case_args)["grants"][0]["grantId"]==grant,"Signed exact grant readback")
    no(revoke,{"p_grant":grant},"owner");no(revoke,{"p_grant":grant},"outsider")
    prepare="prepare_pilot_evidence_service_v1";decide="decide_pilot_evidence_review_self_api_v1";submit="submit_pilot_evidence_review_self_api_v1"
    payload={"reviewSource":"fictional clone reviewed operations","validUntil":expires,"operations":["work.read"]}
    request={"p_token_hash":digest,"p_grant":grant,**case_args,"p_request":uid(),"p_payload":payload}
    no(submit,dict(case_args,p_request=uid(),p_payload=payload),"pilot-reviewer")
    no(prepare,dict(request,p_case=uid()),"service");no(prepare,dict(request,p_phase="activation"),"service");no(prepare,dict(request,p_grant=uid()),"service")
    no(prepare,dict(request,p_payload=dict(payload,operations=["finance.purchase"])),"service","22023")
    before={t:sql("select count(*) from "+t) for t in ("reality.responsibility_relations","atlas.work_items","ledger.seats","atlas.principal_ledger_authorities")}
    receipt=yes(prepare,request,"service")
    check(receipt["state"]=="pending_human_review" and receipt["authorityGranted"] is False,"Preparation cannot grant authority")
    check(yes(prepare,request,"service")["packetId"]==receipt["packetId"],"Exact request replay")
    no(prepare,dict(request,p_payload=dict(payload,reviewSource="changed")),"service","23505")
    check(all(sql("select count(*) from "+t)==n for t,n in before.items()),"Preparation changed authority or operational rows")
    packet=receipt["packetId"]
    review=yes("read_pilot_evidence_review_self_api_v1",case_args)
    check(review["role"]=="custodian" and any(x["id"]==packet and x.get("submissionKind")=="delegated_carrier" for x in review["packets"]),"Signed human sees actual carrier packet")
    decision=dict(case_args,p_packet=packet,p_decision="admit",p_basis="Fictional human judgment of exact carrier proposal")
    no(decide,decision,"owner");no(decide,decision,"outsider")
    # Carrier cannot invoke the signed decision RPC, not even through service.
    status,v=rpc(decide,decision,"service");check(status in (401,403,404) and isinstance(v,dict),"Carrier decision denied")
    sql(f"update reality.responsibility_relations set relation_state='paused' where id='{custody}'")
    no(decide,decision,"pilot-reviewer")
    sql(f"update reality.responsibility_relations set relation_state='active' where id='{custody}'")
    check(yes(revoke,{"p_grant":grant})["state"]=="revoked","Signed revoke")
    no(prepare,dict(request,p_request=uid()),"service")
    accepted=yes(decide,decision)
    check(accepted["state"]=="admit" and accepted["receipt"]["ok"] is True,"Same human personally admits exact prior delegated proposal")
    check(yes(decide,decision)["idempotent"] is True,"Exact signed decision replay")
    check(int(sql("select count(*) from reality.responsibility_relations"))==int(before["reality.responsibility_relations"])+1,"Only signed decision establishes reviewed authority")
    check(all(sql("select count(*) from "+t)==n for t,n in before.items() if t!="reality.responsibility_relations"),"Decision created unrelated operational rows")
    check(yes(ctx_rpc,{"p_token_hash":digest},"service")==context_before,"Existing anchor after enrollment and revocation")
    Path(args.output).write_text("PASS focused fictional delegated preparation, exact case/phase, denial, provenance, signed human decision after revocation, replay and anchor/account context. No actual institutional custody, browser, production or exhaustive compatibility claim.\n")
    print("PASS focused fictional delegated preparation and signed human decision")
if __name__=="__main__":
    import sys
    if sys.argv[1:]==["--check-fixture-guard"]:fixture_guard_selftest()
    else:main()
