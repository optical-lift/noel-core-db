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


def verify_ledger_work_regression(db,sql,api,key,yes,no,rpc,digest,principal,person,context_before):
    """Same disposable clone and anchor; exact fictional legacy Ledger only."""
    org,ledger=auth.ORG,auth.LEDGER_A
    owner_principal="e5200000-0000-4000-8000-000000000111"
    applicant="e5200000-0000-4000-8000-000000000009"
    check(sql(f"select count(*) from atlas.organizations where id='{org}' and stable_key='c1-validation-organization'")=="1","Exact fictional nonpilot organization")
    check(sql(f"select count(*) from atlas.ledgers where id='{ledger}' and stable_key='c1-validation-legacy-a'")=="1","Exact fictional nonpilot Ledger")
    check(sql(f"select count(*) from atlas.principal_ledger_authorities where principal_id='{owner_principal}' and ledger_id='{ledger}' and authority_kind='root_governing' and status='active'")=="1","Exact prior fictional Ledger root")
    check(sql(f"select count(*) from atlas.principal_ledger_authorities where principal_id='{principal}' and status='active'")=="0","No prior governing authority for pilot practitioner")
    recipient=str(uuid.UUID(sql(f"select person_entity_id from reality.auth_person_bindings where auth_user_id='{applicant}' and binding_state='active' and retired_at is null")))
    check(sql(f"select atlas.person_has_native_ledger_connection_v1('{org}','{ledger}','{recipient}')")=="t","Previously signed fictional recipient connection")
    # This is the established supplemental Ledger Work fixture pattern, not a
    # product admission mechanism. Replace ONLY the exact synthetic C1 root,
    # after pilot preparation/judgment is complete, and reuse the same carrier.
    sql(f"""begin;
    update atlas.principal_ledger_authorities set status='ended',ended_at=now()
    where principal_id='{owner_principal}' and ledger_id='{ledger}' and authority_kind='root_governing' and status='active';
    insert into ledger.seats(id,ledger_id,person_entity_id,seat_state,seat_basis)
    values(gen_random_uuid(),'{ledger}','{person}','active','{{"cloneFixture":true}}');
    insert into atlas.principal_ledger_authorities(id,principal_id,ledger_id,authority_kind,status,basis)
    values(gen_random_uuid(),'{principal}','{ledger}','root_governing','active','fictional_guard_regression');
    insert into atlas.work_result_contract_policies(contract_key,source_domain,acceptance_mode,active,description)
    select 'ordinary_company_work_worker_attestation_v1','organization','worker_attestation',true,'Fictional responsible Person attests completion'
    where not exists(select 1 from atlas.work_result_contract_policies where contract_key='ordinary_company_work_worker_attestation_v1');
    commit;""")
    counts={t:sql("select count(*) from "+t) for t in ("atlas.task_entries","atlas.pilot_evidence_review_packets_v1","reality.responsibility_relations","atlas.delegated_agent_credentials","atlas.delegated_agent_carriers")}
    base={"p_token_hash":digest,"p_organization_id":org,"p_ledger_id":ledger}
    create_rpc="shared_atlas_ledger_work_create_service_v1"
    change_rpc="shared_atlas_ledger_work_reassign_service_v1"
    request={**base,"p_sentence":"Fictional guard regression original","p_recipient_person_id":recipient,
             "p_execution_date":None,"p_source_action_id":uid(),"p_details":None}
    no(create_rpc,request,"service")
    grant=yes("shared_atlas_ledger_work_enroll_self_v1",{"p_ledger_id":ledger})["authorizationId"]
    first=yes(create_rpc,request,"service")
    work=str(uuid.UUID(first["workItemId"]));allocation=str(uuid.UUID(first["allocationId"]))
    check(first["oneCanonicalWorkIdentity"] is True and first["responsiblePersonId"]==recipient and first["planId"] is None,"Undated delegated original")
    check(yes(create_rpc,request,"service")["workItemId"]==work,"Exact original replay")
    dated_request=dict(request,p_sentence="Fictional dated guard regression original",p_execution_date="2030-11-04",p_source_action_id=uid())
    dated=yes(create_rpc,dated_request,"service")
    check(dated["workItemId"]!=work and dated["planId"] and dated["executionDate"]=="2030-11-04" and dated["responsiblePersonId"]==recipient,"Dated delegated original")
    worker,claims=auth.sign_in(api,key,"pilot-new")
    check(claims.get("sub")==applicant and claims.get("session_id"),"Genuine signed non-governing worker")
    check(sql(f"select count(*) from auth.sessions where id='{str(uuid.UUID(claims['session_id']))}' and user_id='{applicant}'")=="1","Persisted worker provider session")
    change={**base,"p_work_item_id":work,"p_expected_allocation_id":allocation,"p_target_person_id":person,
            "p_reason":"Fictional allocation guard reassignment","p_source_action_id":uid()}
    status,value=auth.rpc(api,key,change_rpc,change,worker)
    check(status>=400 and isinstance(value,dict) and (value.get("code")=="42501" or (status==404 and value.get("code")=="PGRST202")),"Signed worker cannot invoke service writer")
    signed_change={k:v for k,v in change.items() if k!="p_token_hash"}
    status,value=auth.rpc(api,key,"work_focus_owner_reassign_direct_self_api_v1",signed_change,worker)
    check(status>=400 and isinstance(value,dict) and value.get("code")=="42501","Signed worker cannot exercise root reassignment")
    # Exact established DB ACL negative witness: genuine claims, forged local
    # transaction context. No JWT fabrication in any application RPC.
    action=uid()
    context={"authorizationId":grant,"command":"ledger.work.reassign","recipientPersonId":person,
             "requestId":action,"tokenHash":digest,"workItemId":work}
    basis={"contractVersion":"exact_work_responsibility_establishment_v2","basisKind":"ledger_connection_direct_assignment",
           "organizationId":org,"nativeLedgerId":ledger,"workItemId":work,"assigneePersonId":person,
           "senderPersonId":person,"sourceActionId":action,"decisionReason":"Fictional spoof",
           "previousAllocationId":allocation,"authorizationBasis":"governor_accepted_native_intake"}
    quote=lambda value:"'"+json.dumps(value).replace("'","''")+"'"
    allocation_count=sql(f"select count(*) from atlas.work_allocations where work_item_id='{work}'")
    for role,jwt in (("authenticated",claims),("anon",{"role":"anon"})):
        statement=f"""
BEGIN;
SET LOCAL ROLE {role};
SELECT set_config('request.jwt.claims',{quote(jwt)},true) IS NOT NULL;
SELECT set_config('atlas.delegated_ledger_work_context',{quote(context)},true) IS NOT NULL;
DO $test$
BEGIN
 BEGIN
  PERFORM atlas.operational_ledger_work_trigger_authority_v1('{org}','{ledger}','{work}','{person}','{person}','{action}');
  RAISE EXCEPTION 'Private authority helper was callable';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN
  INSERT INTO atlas.work_allocations(organization_id,work_item_id,assignee_canonical_person_id,allocation_role,state,
   allocated_at,establishment_basis_kind,establishment_basis,metadata)
  VALUES('{org}','{work}','{person}','responsible','active',now(),'ledger_connection_direct_assignment',
   {quote(basis)}::jsonb,'{{"source":"native_ledger_intake_responsibility_v1","workerAttestedAsSelf":false}}');
  RAISE EXCEPTION 'Direct allocation write unexpectedly admitted';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $test$;
ROLLBACK;
"""
        run=subprocess.run(["psql",db,"-X","-v","ON_ERROR_STOP=1","-q"],input=statement,capture_output=True,text=True)
        check(run.returncode==0,role+" fabricated context/direct write denial failed")
    check(sql(f"select count(*) from atlas.work_allocations where work_item_id='{work}'")==allocation_count,"Denied direct writes preserved allocations")
    revised=yes(change_rpc,change,"service")
    check(revised["workItemId"]==work and revised["previousAllocationId"]==allocation
          and revised["newAllocationId"]!=allocation and revised["originalWorkPreserved"] is True,"Delegated reassignment preserves original and history")
    check(yes(change_rpc,change,"service")["newAllocationId"]==revised["newAllocationId"],"Reassignment replay")
    no(change_rpc,dict(change,p_source_action_id=uid()),"service","40001")
    check(sql(f"select count(*) from atlas.work_allocations where work_item_id='{work}'")=="2","Exactly two historical allocations")
    check(sql(f"select count(*) from atlas.work_items where id='{work}'")=="1","One original Work identity")
    yes("shared_atlas_ledger_work_revoke_self_v1",{"p_authorization_id":grant})
    no(create_rpc,dict(request,p_source_action_id=uid()),"service")
    check(all(sql("select count(*) from "+t)==n for t,n in counts.items()),"Ledger Work regression preserves personal Tasks, pilot custody and carrier")
    check(yes("shared_atlas_operational_connection_context_service_v1",{"p_token_hash":digest},"service")==context_before,"Independent Ledger grant revocation preserves operational anchor")
    check(sql(f"select count(*) from atlas.work_items where metadata::text like '%{digest}%'")=="0","No credential digest in Work source")
    check(sql(f"select count(*) from atlas.work_allocations where metadata::text like '%{digest}%' or establishment_basis::text like '%{digest}%'")=="0","No credential digest in allocation source")
    print("PASS focused delegated Ledger Work undated/dated creation, reassignment, replay, stale allocation, signed/anonymous spoof denial and independent revocation",flush=True)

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
    verify_ledger_work_regression(db,sql,api,key,yes,no,rpc,digest,principal,person,context_before)
    Path(args.output).write_text("PASS focused fictional delegated preparation, exact case/phase, denial, provenance, signed human decision after revocation, replay and anchor/account context. PASS focused delegated Ledger Work create/reassign and spoof denial regression. No actual institutional custody, browser, production or exhaustive compatibility claim.\n")
    print("PASS focused fictional delegated preparation and signed human decision")
if __name__=="__main__":
    import sys
    if sys.argv[1:]==["--check-fixture-guard"]:fixture_guard_selftest()
    else:main()
