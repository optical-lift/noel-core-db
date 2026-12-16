#!/usr/bin/env python3
"""Signed evidence-review operation variant; fictional evidence only."""
import argparse,importlib.util,json,re,subprocess,uuid
from pathlib import Path
HERE=Path(__file__).resolve().parent
spec=importlib.util.spec_from_file_location("prior_pilot",HERE.parent/"shared_atlas_pilot_integrated_acceptance_v1"/"signed_probe.py")
p=importlib.util.module_from_spec(spec);spec.loader.exec_module(p)
check,sql,count,deny=p.check,p.sql,p.count,p.deny
c1=p.c1
def yes(api,key,token,name,args):
 status,out=p.w.rpc(api,key,token,name,args)
 check(status==200 and isinstance(out,dict) and out.get("ok") is True,
       f"{name}: HTTP {status}, code {out.get('code') if isinstance(out,dict) else '?'}, message {out.get('message','') if isinstance(out,dict) else ''}")
 return out
def main():
 parser=argparse.ArgumentParser();parser.add_argument("--db-url",required=True);parser.add_argument("--output",required=True);a=parser.parse_args()
 db=a.db_url
 check(bool(re.fullmatch(r"postgres(ql)?://[^@]+@127[.]0[.]0[.]1:[0-9]+/postgres",db)),"Loopback only")
 env={}
 for line in subprocess.check_output(["supabase","status","-o","env"],text=True).splitlines():
  if "=" in line:
   k,v=line.split("=",1);env[k.strip()]=v.strip().strip('"')
 check(env.get("DB_URL")==db,"Exact local CLI endpoint required")
 api,key=c1.local_status()
 check(count(db,"auth.users")=="7","Exact previous fictional journey required")
 check(sql(db,"select count(*) from auth.users where email not like '%@example.invalid'")=="0","Nonfictional user refused")
 check(sql(db,"select count(*) from atlas.institutional_pilot_activation_reviews where activated_ledger_id is not null")=="1","Expected exact newly activated pilot Ledger")
 case=json.loads(sql(db,"select row_to_json(x) from (select r.activated_ledger_id,r.routing_organization_id,c.id,c.pilot_subject_entity_id,c.pilot_boundary_key,c.pilot_sponsor_person_id,c.pilot_sponsor_auth_id from atlas.institutional_pilot_activation_reviews r join atlas.implementation_cases c on c.id=r.implementation_case_id where r.activated_ledger_id is not null) x"))
 lid,org,cid,subject,person=[case[k] for k in ("activated_ledger_id","routing_organization_id","id","pilot_subject_entity_id","pilot_sponsor_person_id")]
 # Preserve the shared C1 fixture's deliberately unbound worker. Establish a
 # second contractor only in this operational clone, using its existing
 # canonical Person, active credential link, and Principal container.
 sql(db,"""insert into reality.auth_person_bindings(auth_user_id,person_entity_id,binding_state,binding_basis)
 select 'e5200000-0000-4000-8000-000000000002','e5200000-0000-4000-8000-000000000102','active','{"cloneFixture":true,"contractorJourney":true}'
 where not exists(select 1 from reality.auth_person_bindings where auth_user_id='e5200000-0000-4000-8000-000000000002' and binding_state='active' and retired_at is null);
 insert into atlas.person_auth_credentials(person_id,credential_kind,auth_user_id,status,provenance)
 select 'e5200000-0000-4000-8000-000000000102','supabase_auth_user','e5200000-0000-4000-8000-000000000002','active','{"cloneFixture":true,"contractorJourney":true}'
 where not exists(select 1 from atlas.person_auth_credentials where auth_user_id='e5200000-0000-4000-8000-000000000002' and status='active');
 insert into atlas.principals(id,user_id,person_id,stable_key,name,status)
 select 'e5200000-0000-4000-8000-000000000112','e5200000-0000-4000-8000-000000000002','e5200000-0000-4000-8000-000000000102','c1-validation-contractor-principal','Fictional Contractor','active'
 where not exists(select 1 from atlas.principals where user_id='e5200000-0000-4000-8000-000000000002' and status='active');""")
 manager,mc=c1.sign_in(api,key,"owner");worker,wc=c1.sign_in(api,key,"pilot-new");second,sc=c1.sign_in(api,key,"worker");outsider,oc=c1.sign_in(api,key,"outsider")
 check(mc["sub"]==case["pilot_sponsor_auth_id"] and all(x.get("session_id") for x in (mc,wc,sc,oc)),"Exact live actors required")
 def person_for(claim):
  return sql(db,f"select person_entity_id from reality.auth_person_bindings where auth_user_id='{claim['sub']}' and binding_state='active' and retired_at is null")
 wp,sp=person_for(wc),person_for(sc)
 check(bool(wp) and bool(sp) and wp!=sp and wp!=person and sp!=person,"Distinct contractor identities")
 check(sql(db,"select count(*) from atlas.person_auth_credentials where auth_user_id in ('e5200000-0000-4000-8000-000000000002','e5200000-0000-4000-8000-000000000009') and status='active'")=="2","Both contractors require active canonical credentials")
 check(sql(db,"select count(*) from atlas.principals where user_id in ('e5200000-0000-4000-8000-000000000002','e5200000-0000-4000-8000-000000000009') and status='active'")=="2","Both contractors require active Principal containers")
 # Production-schema snapshots omit governed policy rows. Seed the already
 # released ordinary worker-attestation contract as disposable fixture data.
 sql(db,"""insert into atlas.work_result_contract_policies(contract_key,source_domain,acceptance_mode,active,description)
 select 'ordinary_company_work_worker_attestation_v1','organization','worker_attestation',true,
        'Fictional responsible Person attests physical completion'
 where not exists(select 1 from atlas.work_result_contract_policies where contract_key='ordinary_company_work_worker_attestation_v1' and active and source_domain='organization' and acceptance_mode='worker_attestation');""")
 root={"p_organization_id":org,"p_ledger_id":lid}
 expiry=sql(db,"select (now()+interval '1 day')::text")
 proposal=dict(root,p_recipient_person_id=wp,p_invite_id=str(uuid.uuid4()),p_terms="Participacion de contratista en operaciones ficticias; no es empleo.",p_expires_at=expiry)
 propose="propose_native_ledger_person_connection_self_api_v1";respond="respond_native_ledger_person_connection_self_api_v1";discover="next_native_ledger_person_connection_self_api_v1"
 # Ledger activation and sponsor Seat alone grant no management operation.
 deny(api,key,manager,propose,proposal);deny(api,key,outsider,propose,proposal)
 invariant=("atlas.principal_ledger_authorities","atlas.organization_memberships","atlas.implementation_purchases","atlas.ledger_entitlements","atlas.people","atlas.principals")
 before={t:count(db,t) for t in invariant}
 seats=int(count(db,"ledger.seats"))
 relation=str(uuid.uuid4())
 operations=["ledger.connection.propose","ledger.connection.withdraw","work.standing.propose","work.standing.revoke","work.create","work.assign","work.read","work.comment.read","work.comment.write","work.result.read"]
 op_sql="array["+",".join("'"+x+"'" for x in operations)+"]"
 # The same independently authorized fictional custodian now decides an
 # exact new operational proposal after the Ledger has been activated.
 practitioner,pc=c1.sign_in(api,key,"pilot-reviewer");custodian,cc=c1.sign_in(api,key,"no-seat")
 read_packet="read_pilot_evidence_review_self_api_v1";submit_packet="submit_pilot_evidence_review_self_api_v1";decide_packet="decide_pilot_evidence_review_self_api_v1"
 review_args={"p_case":cid,"p_phase":"operations"}
 payload={"reviewSource":"clone-only:fictional reviewed operations","validUntil":expiry,"operations":operations}
 submit=dict(review_args,p_request=str(uuid.uuid4()),p_payload=payload)
 nrelations=int(count(db,"reality.responsibility_relations"))
 for token in (manager,worker,second,outsider,None):
  deny(api,key,token,read_packet,review_args);deny(api,key,token,submit_packet,submit)
 p.expect_rpc_denial(api,key,practitioner,submit_packet,dict(submit,p_payload=dict(payload,operations=operations+["financial.purchase"])),"22023")
 p.expect_rpc_denial(api,key,practitioner,submit_packet,dict(submit,p_case=str(uuid.uuid4())),"42501")
 deny(api,key,practitioner,submit_packet,dict(submit,p_payload=dict(payload,validUntil="2000-01-01T00:00:00Z")))
 check(int(count(db,"reality.responsibility_relations"))==nrelations,"Denied preparation mutated authority")
 yes(api,key,practitioner,submit_packet,submit)
 check(yes(api,key,practitioner,submit_packet,submit).get("idempotent") is True,"Exact operation proposal replay failed")
 deny(api,key,manager,propose,proposal)
 check(int(count(db,"reality.responsibility_relations"))==nrelations,"Operational proposal granted authority")
 args_dec=dict(review_args,p_packet=submit["p_request"],p_decision="admit",p_basis="Fictional exact independent operational review")
 for token in (manager,worker,second,outsider,practitioner,None):deny(api,key,token,decide_packet,args_dec)
 custody=sql(db,f"select id from reality.responsibility_relations where responsibility_key='institutional_pilot_evidence_custody' and jurisdiction_entity_id='{subject}' and scope->>'implementationCaseId'='{cid}'")
 check(bool(re.fullmatch(r"[0-9a-f-]{36}",custody)),"Exact prior fictional custody relation")
 sql(db,f"update reality.responsibility_relations set permitted_operations=array_remove(permitted_operations,'pilot.operations.review.admit') where id='{custody}'")
 deny(api,key,custodian,decide_packet,args_dec)
 sql(db,f"update reality.responsibility_relations set permitted_operations=array_append(permitted_operations,'pilot.operations.review.admit') where id='{custody}'")
 admitted=yes(api,key,custodian,decide_packet,args_dec)["receipt"];relation=admitted["relationId"]
 check(admitted.get("ok") is True and admitted.get("ledgerId")==lid and admitted.get("organizationId")==org,"Reviewed admission lost actual route")
 check(int(count(db,"reality.responsibility_relations"))==nrelations+1,"Exact operational relation birth")
 check(yes(api,key,custodian,decide_packet,args_dec).get("idempotent") is True,"Signed operation decision replay failed")
 p.expect_rpc_denial(api,key,custodian,decide_packet,dict(args_dec,p_basis="Changed decision"),"23505")
 # Test expiry via a disposable-only preimage/restoration. No real time travel.
 sql(db,f"""update reality.responsibility_relations set establishment_basis=establishment_basis||jsonb_build_object('validUntilEpoch',0)
 where id='{relation}'""")
 deny(api,key,manager,propose,proposal)
 sql(db,f"""update reality.responsibility_relations set establishment_basis=establishment_basis||jsonb_build_object('validUntilEpoch',extract(epoch from '{expiry}'::timestamptz))
 where id='{relation}'""")
 check(yes(api,key,custodian,decide_packet,args_dec).get("idempotent") is True,"Exact signed decision retained")
 # Test operation-specific denial, not merely an all-powerful responsibility.
 sql(db,f"update reality.responsibility_relations set permitted_operations=array_remove(permitted_operations,'ledger.connection.propose') where id='{relation}'")
 deny(api,key,manager,propose,proposal)
 sql(db,f"update reality.responsibility_relations set permitted_operations={op_sql} where id='{relation}'")
 shown=yes(api,key,manager,propose,proposal)
 check(shown.get("state")=="pending","Invitation not established")
 check(yes(api,key,manager,propose,proposal).get("idempotent") is True,"Invitation replay")
 check(yes(api,key,worker,discover,{}).get("invitation",{}).get("inviteId")==proposal["p_invite_id"],"Actual sign-in missed own invitation")
 deny(api,key,second,respond,{"p_invite_id":proposal["p_invite_id"],"p_decision":"accept"})
 sql(db,f"update reality.responsibility_relations set relation_state='paused' where id='{relation}'")
 deny(api,key,worker,respond,{"p_invite_id":proposal["p_invite_id"],"p_decision":"accept"})
 check(yes(api,key,worker,discover,{}).get("state")=="none","Paused inviter remained actionable")
 sql(db,f"update reality.responsibility_relations set relation_state='active' where id='{relation}'")
 receipt=yes(api,key,worker,respond,{"p_invite_id":proposal["p_invite_id"],"p_decision":"accept"})
 check(receipt.get("seatId") and receipt.get("employmentCreated") is False,"Contractor consent did not establish exact Seat")
 # Withdraw and replace a distinct invitation; no permission flows to wrong actor.
 p2=dict(proposal,p_recipient_person_id=sp,p_invite_id=str(uuid.uuid4()))
 yes(api,key,manager,propose,p2)
 withdrawn=yes(api,key,manager,"withdraw_native_ledger_person_connection_self_api_v1",dict(root,p_invite_id=p2["p_invite_id"]))
 check(withdrawn.get("state")=="withdrawn","Exact withdrawal failed")
 deny(api,key,second,respond,{"p_invite_id":p2["p_invite_id"],"p_decision":"accept"})
 p2=dict(p2,p_invite_id=str(uuid.uuid4()))
 yes(api,key,manager,propose,p2)
 yes(api,key,second,respond,{"p_invite_id":p2["p_invite_id"],"p_decision":"accept"})
 check(int(count(db,"ledger.seats"))==seats+2,"Exactly two contractor Seats required")
 # Standing agreement consent is distinct from connection and Work assignment.
 standing="propose_native_ledger_standing_scope_owner_self_api_v1";accept_scope="respond_native_ledger_standing_scope_self_api_v1"
 scope_args=dict(root,p_worker_person_id=wp,p_organization_unit_id=None,p_coverage_mode="ledger_all_work",p_operation_class=None,
 p_terms="Acuerdo ficticio para tareas ordinarias dentro del limite operativo; sin autoridad financiera.",p_valid_until=expiry)
 scope=yes(api,key,manager,standing,scope_args);sid=scope["scopeId"]
 check(scope.get("state")=="proposed" and scope.get("workAssigned") is False,"Standing proposal cannot assign Work")
 deny(api,key,second,accept_scope,{"p_scope_id":sid,"p_decision":"accept"})
 inbox=yes(api,key,worker,"native_ledger_standing_scopes_self_api_v1",{})
 check(any(x.get("scopeId")==sid for x in inbox.get("incoming",[])),"Standing agreement not visible to recipient")
 sql(db,f"update reality.responsibility_relations set relation_state='paused' where id='{relation}'")
 deny(api,key,worker,accept_scope,{"p_scope_id":sid,"p_decision":"accept"})
 sql(db,f"update reality.responsibility_relations set relation_state='active' where id='{relation}'")
 check(yes(api,key,worker,accept_scope,{"p_scope_id":sid,"p_decision":"accept"}).get("state")=="active","Signed scope acceptance failed")
 check(yes(api,key,worker,accept_scope,{"p_scope_id":sid,"p_decision":"accept"}).get("idempotent") is True,"Standing consent replay")
 # Second contractor's acceptance is independent.
 sid2=yes(api,key,manager,standing,dict(scope_args,p_worker_person_id=sp))["scopeId"]
 yes(api,key,second,accept_scope,{"p_scope_id":sid2,"p_decision":"accept"})
 # Create original Work once through the existing canonical Today operation.
 date=sql(db,"select (now() at time zone 'America/Mexico_City')::date")
 create="owner_create_native_ledger_today_work_self_api_v1"
 args=dict(root,p_scope_id=sid,p_sentence="Revisar la bomba de agua",p_execution_date=date,p_due_date=None,p_source_action_id=str(uuid.uuid4()),p_atlas_verification=False)
 sql(db,f"update reality.responsibility_relations set permitted_operations=array_remove(permitted_operations,'work.assign') where id='{relation}'")
 deny(api,key,manager,create,args)
 sql(db,f"update reality.responsibility_relations set permitted_operations={op_sql} where id='{relation}'")
 works=int(count(db,"atlas.work_items"));allocs=int(count(db,"atlas.work_allocations"))
 issued=yes(api,key,manager,create,args);wid=issued["workItemId"]
 check(issued.get("responsiblePersonId")==wp and issued.get("individualAcceptanceRequired") is False,"Standing scope did not establish original responsibility")
 replay=yes(api,key,manager,create,args)
 check(replay.get("workItemId")==wid and replay.get("createdNow") is False,"Creation retry duplicated Work")
 check(int(count(db,"atlas.work_items"))==works+1 and int(count(db,"atlas.work_allocations"))==allocs+1,"Duplicate Work or allocation")
 # The canonical allocation guard itself records the actual governing
 # responsibility, rather than trusting a client-supplied authority claim.
 check(sql(db,f"""select count(*) from atlas.work_allocations
 where work_item_id='{wid}' and assignee_canonical_person_id='{wp}'
 and establishment_basis->>'scopeId'='{sid}'
 and establishment_basis->>'governingResponsibilityId'='{relation}'
 and establishment_basis->>'governingPersonId'='{person}'
 and establishment_basis->>'governingOperation'='work.assign'""")=="1","Allocation lacks exact database-established governing provenance")
 p.expect_db_denial(db,f"""update atlas.work_allocations
 set establishment_basis=establishment_basis||jsonb_build_object('governingResponsibilityId','{uuid.uuid4()}')
 where work_item_id='{wid}' and assignee_canonical_person_id='{wp}'""","23514")
 # Even an otherwise exact copied allocation cannot be established by
 # an unsigned database caller; the existing guard requires live authority.
 p.expect_db_denial(db,f"""insert into atlas.work_allocations(organization_id,work_item_id,assignee_membership_id,
 assignee_canonical_person_id,assigned_by_membership_id,allocation_role,state,allocated_at,establishment_basis_kind,establishment_basis,metadata)
 select organization_id,work_item_id,NULL,assignee_canonical_person_id,NULL,'responsible','active',now(),establishment_basis_kind,
 establishment_basis-'governingResponsibilityId'-'governingPersonId'-'governingOperation',metadata
 from atlas.work_allocations where work_item_id='{wid}' and assignee_canonical_person_id='{wp}'""","42501")
 day_args={"p_date":date,"p_timezone":"America/Mexico_City"}
 day=yes(api,key,worker,"connected_person_company_work_day_self_api_v2",day_args)
 check(any(x.get("workItemId")==wid and x.get("title")==args["p_sentence"] for x in day.get("items",[])),"Worker did not receive same Spanish original")
 for token in (second,outsider):
  day=yes(api,key,token,"connected_person_company_work_day_self_api_v2",day_args)
  check(not any(x.get("workItemId")==wid for x in day.get("items",[])),"Other Person received private original Work")
 work_args=dict(root,p_work_item_id=wid)
 append="append_native_original_work_comment_self_api_v1";read_comments="read_native_original_work_comments_self_api_v1"
 comment=dict(work_args,p_source_action_id=str(uuid.uuid4()),p_body="La bomba necesita una pieza.")
 first=yes(api,key,worker,append,comment)
 check(yes(api,key,worker,append,comment).get("commentId")==first["commentId"],"Comment retry duplicated")
 rargs={"p_work_item_id":wid,"p_result_kind":"blocked","p_idempotency_key":str(uuid.uuid4()),"p_payload":{"note":"Falta una pieza."}}
 report="report_connected_person_company_work_self_api_v1"
 result=yes(api,key,worker,report,rargs)
 check(result.get("workState")=="open","Blocked report incorrectly completed Work")
 check(yes(api,key,worker,report,rargs).get("idempotent") is True,"Result retry not idempotent")
 deny(api,key,second,report,rargs)
 reader="read_institutional_pilot_original_work_results_self_api_v1"
 found=yes(api,key,manager,reader,dict(work_args,p_limit=50))
 check(any(x.get("resultId")==result["resultId"] and x.get("note")=="Falta una pieza." for x in found["items"]),"Manager did not receive actual original Result")
 deny(api,key,second,reader,dict(work_args,p_limit=50))
 reply=dict(work_args,p_source_action_id=str(uuid.uuid4()),p_body="Gracias. Revisa la pieza de repuesto.")
 yes(api,key,manager,append,reply)
 comments=yes(api,key,worker,read_comments,dict(work_args,p_limit=50,p_after_recorded_at=None,p_after_comment_id=None))
 check(any(x.get("body")==reply["p_body"] for x in comments["items"]),"Worker did not receive manager response on original")
 deny(api,key,second,read_comments,dict(work_args,p_limit=50,p_after_recorded_at=None,p_after_comment_id=None))
 # Paused authority denies additional Work and result/comment reading; historical
 # worker responsibility survives manager pause. Explicit agreement revocation
 # prevents further assignments without changing the outstanding original.
 sql(db,f"update reality.responsibility_relations set relation_state='paused' where id='{relation}'")
 deny(api,key,manager,create,dict(args,p_source_action_id=str(uuid.uuid4())))
 deny(api,key,manager,reader,dict(work_args,p_limit=50))
 sql(db,f"update reality.responsibility_relations set relation_state='active' where id='{relation}'")
 revoke="revoke_institutional_pilot_standing_scope_self_api_v1"
 reason={"p_scope_id":sid,"p_reason":"Fictional standing agreement ended."}
 deny(api,key,second,revoke,reason)
 check(yes(api,key,manager,revoke,reason).get("state")=="revoked","Standing revocation failed")
 check(yes(api,key,manager,revoke,reason).get("idempotent") is True,"Standing revocation replay")
 p.expect_rpc_denial(api,key,manager,create,dict(args,p_source_action_id=str(uuid.uuid4())),"23514")
 check(sql(db,f"select work_state from atlas.work_items where id='{wid}'")=="open","Standing revocation erased original Work")
 done=dict(rargs,p_result_kind="completed",p_idempotency_key=str(uuid.uuid4()),p_payload={"note":"Pieza instalada."})
 complete=yes(api,key,worker,report,done)
 check(complete.get("workState")=="completed" and complete.get("workItemId")==wid,"Existing responsibility could not complete original")
 check(yes(api,key,worker,report,done).get("idempotent") is True,"Completion retry failed")
 sql(db,f"delete from auth.sessions where id='{mc['session_id']}'::uuid")
 deny(api,key,manager,reader,dict(work_args,p_limit=50))
 sql(db,f"delete from auth.sessions where id='{wc['session_id']}'::uuid")
 deny(api,key,worker,report,done)
 check(int(count(db,"atlas.work_items"))==works+1 and int(count(db,"atlas.work_allocations"))==allocs+1,"Original identity count changed")
 for t,n in before.items():check(count(db,t)==n,"Operational journey mutated "+t)
 print("PASS fictional signed operational authority, two contractors, standing consent, original Work, Result, two-way comments, replay, withdrawal and revocation")
 Path(a.output).write_text("PASS fictional database contractor journey. NOT PROVEN: real authority custody, browser or offline draft recovery, full indirect privacy, production.\n")
if __name__=="__main__":main()
