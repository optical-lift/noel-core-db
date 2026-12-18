#!/usr/bin/env python3
"""Fictional signed intake acceptance on the existing exact disposable pilot stack.
Run ONLY after the installed five-package composition and prior fictional
Principal pilot journey have been proved. Never use a persistent or hosted DB.
The new candidate and clone-only postconditions must already be installed.
"""
import argparse, importlib.util, json, os, re, subprocess, uuid
from pathlib import Path
from concurrent.futures import ThreadPoolExecutor
from threading import Barrier

HERE=Path(__file__).resolve().parent
spec=importlib.util.spec_from_file_location("prior",HERE.parent/"atlas_pilot_delegated_evidence_preparation_v1"/"signed_probe.py")
prior=importlib.util.module_from_spec(spec);spec.loader.exec_module(prior)
auth=prior.auth
check=prior.check
def uid():return str(uuid.uuid4())
def main():
    parser=argparse.ArgumentParser()
    parser.add_argument("--db-url",required=True)
    parser.add_argument("--output",required=True)
    a=parser.parse_args();db=a.db_url
    check(bool(re.fullmatch(r"postgresql://postgres:postgres@127[.]0[.]0[.]1:[0-9]+/postgres",db)),"Exact disposable loopback URL required")
    check(not any(os.getenv(k) for k in ("NOEL_CORE_DATABASE_URL","DATABASE_URL","SUPABASE_DB_URL","SUPABASE_ACCESS_TOKEN","SUPABASE_SERVICE_ROLE_KEY","SUPABASE_SECRET_KEY","PGHOST","PGSERVICE","PGOPTIONS")),"Hosted or inherited settings refused")
    env=dict(line.split("=",1) for line in subprocess.check_output(["supabase","status","-o","env"],text=True).splitlines() if "=" in line)
    check(env.get("DB_URL","").strip().strip('"')==db,"Exact local CLI stack required")
    api,key=auth.local_status()
    def sql(q):
        r=subprocess.run(["psql",db,"-X","-A","-t","-v","ON_ERROR_STOP=1","-v","VERBOSITY=verbose","-c",q],capture_output=True,text=True)
        if r.returncode:
            m=re.search(r"\\b(?:ERROR|FATAL):\\s+([A-Z0-9]{5}):",r.stderr)
            raise RuntimeError("Local SQL failed: "+(m.group(1) if m else "unknown"))
        return r.stdout.strip()
    prior.verify_fixture_users(sql)
    check(sql("select count(*) from atlas.implementation_cases where case_origin='institutional_pilot' and state not in ('closed','cancelled')")=="1","Expected one prior fictional pilot")
    check(sql("select count(*) from reality.responsibility_relations where responsibility_key='institutional_pilot_intake'")=="0","Fresh fictional intake fixture required")
    check(sql("select to_regprocedure('public.admit_institutional_pilot_case_self_api_v1(uuid)') is not null")=="t","Install exact held candidate first")
    sql("notify pgrst,'reload schema'")
    tokens={}; persons={}; users={}
    for name in ("owner","pilot-reviewer","no-seat","outsider"):
        token,claims=auth.sign_in(api,key,name)
        users[name]=str(uuid.UUID(claims["sub"]))
        session=str(uuid.UUID(claims["session_id"]))
        check(sql(f"select count(*) from auth.sessions where id='{session}' and user_id='{users[name]}'")=="1","Actual GoTrue session required")
        persons[name]=str(uuid.UUID(sql(f"select person_entity_id from reality.auth_person_bindings where auth_user_id='{users[name]}' and binding_state='active' and retired_at is null")))
        tokens[name]=token
    check(len(set(persons.values()))==4,"Four distinct fictional signed Persons")
    check(sql(f"select atlas.institutional_pilot_practitioner_credential_mode_internal_v1('{users['pilot-reviewer']}','{persons['pilot-reviewer']}')")=="principal","Existing Principal practitioner, not legacy vendor")
    def rpc(name,args,role):
        return auth.rpc(api,key,name,args,tokens.get(role))
    def yes(name,args,role):
        status,out=rpc(name,args,role)
        check(status==200 and isinstance(out,dict) and out.get("ok") is True,name+" failed HTTP "+str(status))
        return out
    def deny(name,args,role):
        status,out=rpc(name,args,role)
        check(status>=400 and isinstance(out,dict) and out.get("code") in ("42501","PGRST202"),name+" denial not proved")
    intake="read_institutional_pilot_intake_self_api_v1"
    admit="admit_institutional_pilot_case_self_api_v1"
    cases="read_institutional_pilot_cases_self_api_v1"
    subject,rel,claim=uid(),uid(),uid()
    sponsor=persons["owner"]; practitioner=persons["pilot-reviewer"]; approver=persons["no-seat"]
    sql(f"""insert into reality.entities(id,stable_key,entity_kind,display_name,identity_state)
      values('{subject}','pilot-fixture:{subject}','business','Fictional Signed Intake Institution','canonical')""")
    sql(f"""insert into reality.responsibility_relations(id,carrier_person_entity_id,responsibility_key,title,jurisdiction_kind,jurisdiction_entity_id,
      permitted_operations,scope,establishment_kind,source_person_entity_id,establishment_basis)
      values('{rel}','{approver}','institutional_pilot_intake','Fictional exact intake responsibility','entity','{subject}',
      array['pilot.case.admit'],jsonb_build_object('sponsorPersonId','{sponsor}','practitionerPersonId','{practitioner}',
      'boundaryKey','fictional-intake','boundaryDescription','Fictional bounded operations','consentExpiresAt',now()+interval '1 day'),
      'owner_approved_institutional_intake_v1','{approver}','{{"fictional":true}}')""")
    protected=("ledger.ledgers","ledger.seats","atlas.organizations","atlas.ledgers","atlas.implementation_purchases","atlas.ledger_entitlements","atlas.principal_ledger_authorities","atlas.work_items","atlas.pilot_evidence_review_packets_v1","reality.responsibility_relations")
    before={t:sql("select count(*) from "+t) for t in protected}
    def assert_protected():
        for t,n in before.items():check(sql("select count(*) from "+t)==n,"Unrelated mutation "+t)
    args={"p_relation":rel}
    view=yes(intake,{},"no-seat")
    check(view.get("contractVersion")=="atlas_signed_pilot_intake_v1" and len(view["items"])==1,"Exact intake projection")
    item=view["items"][0]
    check(item["relationId"]==rel and item["caseId"] is None and item["boundaryDescription"]=="Fictional bounded operations","Exact approved scope")
    check(set(item)=={"relationId","subjectName","sponsorName","practitionerName","boundaryDescription","consentExpiresAt","caseId"},"No private identifiers in intake projection")
    for role in ("owner","pilot-reviewer","outsider"):
        check(yes(intake,{},role)["items"]==[],"Foreign intake disclosure")
        deny(admit,args,role)
    deny(admit,args,"anon");deny(admit,{"p_relation":uid()},"no-seat")
    sql(f"update reality.responsibility_relations set relation_state='paused' where id='{rel}'")
    check(yes(intake,{},"no-seat")["items"]==[],"Paused intake discovery")
    deny(admit,args,"no-seat")
    sql(f"update reality.responsibility_relations set relation_state='active' where id='{rel}'")
    first=yes(admit,args,"no-seat");cid=str(uuid.UUID(first["implementationCaseId"]))
    check(first.get("contractVersion")=="atlas_signed_pilot_admission_v1" and first["relationId"]==rel and first["authorityGranted"] is False and first["ledgerCreated"] is False and first["purchaseCreated"] is False and first["state"]=="awaiting_setup_human","Exact pending intake receipt")
    retry=yes(admit,args,"no-seat")
    check(retry["idempotent"] is True and retry["implementationCaseId"]==cid,"Exactly one original case on retry")
    check(sql(f"select count(*) from atlas.implementation_cases where pilot_approval_id='{rel}'")=="1","Duplicate admission")
    check(sql(f"select atlas.institutional_pilot_case_practitioner_current_internal_v1('{cid}','{users['pilot-reviewer']}','{practitioner}')")=="t","Exact assigned Principal case role")
    assert_protected()
    def row(role):
        matches=[x for x in yes(cases,{},role)["items"] if x["caseId"]==cid]
        check(len(matches)<=1,"Duplicate projection")
        return matches[0] if matches else None
    check(row("no-seat") is None and row("outsider") is None,"Intake authority is not case or custody authority")
    check(row("owner")["role"]=="sponsor" and row("pilot-reviewer")["role"]=="practitioner","Exact case participants")
    check(row("pilot-reviewer")["nativeClaimId"] is None and row("pilot-reviewer")["activation"] is None,"No premature handoff")
    check(yes(intake,{},"no-seat")["items"][0]["caseId"]==cid,"Admission readback")
    sql(f"update reality.responsibility_relations set relation_state='paused' where id='{rel}'")
    deny(admit,args,"no-seat")
    respond="respond_institutional_pilot_sponsor_self_api_v1"
    decision={"p_case_id":cid,"p_decision":"accept"}
    deny(respond,decision,"pilot-reviewer");deny(respond,decision,"no-seat")
    accepted=yes(respond,decision,"owner")
    check(accepted["governingAuthorityGranted"] is False and accepted["ledgerCreated"] is False,"Sponsor consent is not authority")
    check(row("pilot-reviewer")["nativeClaimState"]=="verified_claim_required","Missing verified claim shown")
    sql(f"""insert into reality.entity_claims(id,claimant_person_entity_id,claimed_entity_id,claim_kind,claim_state,claim_basis,verified_at)
      values('{claim}','{sponsor}','{subject}','institutional_standing','verified','{{"fixture":true}}',now())""")
    r=row("pilot-reviewer")
    check(r["nativeClaimState"]=="ready" and r["nativeClaimId"]==claim,"Exact verified claim selected")
    check(row("owner")["nativeClaimId"] is None,"Claim reference not disclosed to other roles")
    native="admit_institutional_pilot_native_onboarding_self_api_v1"
    native_args={"p_case":cid,"p_claim":claim}
    deny(native,native_args,"owner");deny(native,native_args,"no-seat")
    n=yes(native,native_args,"pilot-reviewer")
    check(n["canActivate"] is False and n["ledgerCreated"] is False,"Native onboarding cannot activate")
    check(yes(native,native_args,"pilot-reviewer")["nativeOnboardingId"]==n["nativeOnboardingId"],"Native replay")
    r=row("pilot-reviewer")
    check(r["nativeOnboardingAdmitted"] is True and "activation" in r["reviewPhases"] and r["activation"] is None,"Case-bound evidence review, no fabricated activation")
    # Real simultaneous signed HTTP reads of overlapping case lists.
    # No automatic retry: a deadlock/500 is a test failure.
    roles=("owner","pilot-reviewer","owner","pilot-reviewer")
    for iteration in range(4):
        gate=Barrier(len(roles),timeout=15)
        def concurrent_read(role):
            gate.wait()
            actual=row(role)
            check(actual is not None and actual["role"]==("sponsor" if role=="owner" else "practitioner"),
                  "Concurrent case projection mismatch")
        with ThreadPoolExecutor(max_workers=len(roles)) as pool:
            pending=[pool.submit(concurrent_read,role) for role in roles]
            for result in pending:result.result(timeout=40)
    print("PASS concurrent signed case projections without deadlock or retry")
    sql(f"update atlas.implementation_case_participants set active=false,ended_at=now() where implementation_case_id='{cid}' and relationship_kind='practitioner'")
    check(row("pilot-reviewer") is None and row("owner") is None,"Ended assignment blocks discovery")
    assert_protected()
    Path(a.output).write_text("PASS signed exact intake, foreign/paused denial, replay, separate sponsor consent, claim discovery, native onboarding, concurrent signed projections, ended assignment, no unrelated mutation\\n")
    print("PASS signed institutional intake and native onboarding fixture")
if __name__=="__main__":main()
