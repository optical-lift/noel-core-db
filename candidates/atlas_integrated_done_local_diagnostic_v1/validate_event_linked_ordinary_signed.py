#!/usr/bin/env python3
"""Signed Event-linked ordinary Work state; disposable synthetic fixture only."""
import argparse
import importlib.util
import re
import uuid
from pathlib import Path
ROOT=Path(__file__).resolve().parents[2]
spec=importlib.util.spec_from_file_location("schedule_base",ROOT/"scripts/validate-atlas-one-event-schedule-writer-signed-http.py")
s=importlib.util.module_from_spec(spec)
spec.loader.exec_module(s)
ORG,LEDGER,OCC=s.ORG,s.LEDGER,s.CANONICAL_A

def check(c,m):
    if not c: raise AssertionError(m)
def ident(v):
    check(isinstance(v,str) and str(uuid.UUID(v))==v,"Exact original UUID required")
    return v

def main():
    p=argparse.ArgumentParser()
    p.add_argument("--db-url",required=True)
    p.add_argument("--output",required=True)
    args=p.parse_args()
    check(bool(re.fullmatch(r"postgres(ql)?://[^@]+@127[.]0[.]0[.]1:[0-9]+/postgres",args.db_url)),
          "Refuse any nonlocal database")
    def sql(q): return s.sql(args.db_url,q)
    check(sql(f"SELECT count(*) FROM atlas.organizations WHERE id='{ORG}'::uuid AND stable_key='atlas-date-proof-organization-f521'")=="1","Exact fictional Event organization required")
    check(sql(f"SELECT count(*) FROM atlas.ledger_organization_participations WHERE ledger_id='{LEDGER}'::uuid AND organization_id='{ORG}'::uuid AND status='active' AND ended_at IS NULL AND participation_kind='operating'")=="1",
          "Fresh canonical Event fixture required")
    check(sql(f"SELECT count(*) FROM atlas.principal_ledger_authorities a JOIN atlas.principals p ON p.id=a.principal_id WHERE a.ledger_id='{LEDGER}'::uuid AND p.person_id='{s.ROOT_PERSON}'::uuid AND a.authority_kind='root_governing' AND a.status='active'")=="1",
          "Existing exact fictional root required")
    # In this separately labelled synthetic case, the Event ledger is also
    # the institution's primary governing Ledger, unlike the older scheduler
    # fixture. Establish that explicit test scenario only AFTER its tests.
    # No grant, disclosure or authority DDL. Same already-authorized root.
    sql(f"""UPDATE atlas.ledger_organization_participations
         SET participation_kind='governing',is_compatibility_primary=true
         WHERE ledger_id='{LEDGER}'::uuid AND organization_id='{ORG}'::uuid
           AND status='active' AND ended_at IS NULL AND participation_kind='operating'""")
    # The prior shared Event test ends this exact synthetic seat to prove
    # revocation. Restore that pre-existing fixture seat, never create one.
    sql(f"""UPDATE ledger.seats SET seat_state='active',ended_at=NULL
         WHERE ledger_id='{LEDGER}'::uuid AND person_entity_id='{s.ROOT_PERSON}'::uuid
           AND seat_state='ended'""")
    check(sql(f"SELECT count(*) FROM ledger.seats WHERE ledger_id='{LEDGER}'::uuid AND person_entity_id='{s.ROOT_PERSON}'::uuid AND seat_state='active' AND ended_at IS NULL")=="1","Exact existing synthetic seat required")
    api,key=s.local_endpoint()
    def login(suffix,uid):
        token,claims=s.signed_session(api,key,f"atlas-write-{suffix}@example.invalid")
        sid=ident(claims.get("session_id"))
        check(claims.get("sub")==uid and sql(f"SELECT count(*) FROM auth.sessions WHERE id='{sid}'::uuid AND user_id='{uid}'::uuid")=="1",
              "Independent genuine signed local session required")
        return token
    owner=login("root",s.ROOT)
    member=login("member",s.MEMBER)
    outsider=login("outsider",s.OUTSIDER)
    def call(token,name,body): return s.request(api,key,"/rest/v1/rpc/"+name,body,token)
    def ok(token,name,body):
        status,result=call(token,name,body)
        check(status==200 and isinstance(result,dict) and result.get("ok") is True,
              f"{name} expected receipt: {status} {str(result)[:250]}")
        return result
    def deny(token,name,body):
        status,result=call(token,name,body)
        check(status in (401,403) and isinstance(result,dict) and result.get("code")=="42501",
              f"{name} expected exact denial: {status} {str(result)[:250]}")
    creation=ok(owner,"create_contextual_ledger_work_self_api_v1",
        dict(p_organization_id=ORG,p_ledger_id=LEDGER,p_occurrence_id=OCC,
             p_sentence="Fictional Event ordinary assigned Work: prepare materials",
             p_recipient_person_id=s.MEMBER_PERSON,p_execution_date=None,p_unassigned=False,
             p_source_action_id=str(uuid.uuid4())))
    work,allocation=ident(creation.get("workItemId")),ident(creation.get("allocationId"))
    check(creation.get("occurrenceId")==OCC and creation.get("responsiblePersonId")==s.MEMBER_PERSON
          and creation.get("oneCanonicalWorkIdentity") is True and creation.get("planId") is None
          and creation.get("newPersonalTaskCreated") is False,"One original Event-linked assigned Work required")
    check(sql(f"SELECT count(*) FROM atlas.work_item_context_links WHERE work_item_id='{work}'::uuid AND subject_domain='temporal' AND subject_kind='occurrence' AND subject_id='{OCC}'::uuid AND relation_kind='for'")=="1","Exact existing Event link required")
    action=dict(p_organization_id=ORG,p_ledger_id=LEDGER,p_occurrence_id=OCC,
        p_work_item_id=work,p_expected_allocation_id=allocation,p_source_action_id=str(uuid.uuid4()),p_note=None)
    rpc="record_native_original_work_done_owner_self_api_v1"
    def counts():
        return tuple(sql(f"SELECT count(*) FROM atlas.{t}") for t in ("work_items","work_allocations","work_execution_plans","tasks"))
    before=counts()
    deny(member,rpc,action)
    deny(outsider,rpc,action)
    deny(owner,rpc,{**action,"p_occurrence_id":s.CANONICAL_B})
    check(sql(f"SELECT count(*) FROM atlas.work_execution_results WHERE work_item_id='{work}'::uuid")=="0",
          "Denied action produced evidence")
    result=ok(owner,rpc,action)
    rid=ident(result.get("resultId"))
    check(result.get("workItemId")==work and result.get("responsibleAllocationId")==allocation
          and result.get("recordedByPersonId")==s.ROOT_PERSON and result.get("responsiblePersonId")==s.MEMBER_PERSON
          and result.get("personalPerformanceNotClaimed") is True and result.get("workerAttested") is False,
          "Original Event-linked state-only Done receipt required")
    check(sql(f"SELECT count(*) FROM atlas.work_execution_results WHERE id='{rid}'::uuid AND work_item_id='{work}'::uuid AND payload->>'occurrenceId'='{OCC}' AND payload->'performedByPersonId'='null'::jsonb")=="1",
          "Event link or no-performer evidence lost")
    replay=ok(owner,rpc,action)
    check(replay.get("idempotent") is True and replay.get("resultId")==rid,"Exact action replay required")
    for table,where in (("work_execution_results","result_kind='completed'"),("work_result_acceptances","decision='accepted'"),("work_lifecycle_events_v1","event_kind='work_transition_applied' AND to_state='completed'")):
        check(sql(f"SELECT count(*) FROM atlas.{table} WHERE work_item_id='{work}'::uuid AND {where}")=="1","One original accepted completion required")
    check(counts()==before,"Done manufactured an original, allocation, Task or plan")
    Path(args.output).write_text("PASS signed Event-linked ordinary owner state-only Done, wrong Event/member/outsider denied, genuine canonical link, replay and one original Result/acceptance/transition. Synthetic primary governing Ledger case; no shared Event-create ACL change.\n")
    print("PASS separate signed Event-linked ordinary completion")

if __name__=="__main__": main()
