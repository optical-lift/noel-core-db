#!/usr/bin/env python3
"""Reviewed-admission test variant of the pinned fictional native activation witness. Never use for real evidence."""
import argparse,importlib.util,json,re,subprocess,uuid,hashlib
from pathlib import Path
HERE=Path(__file__).resolve().parent
spec=importlib.util.spec_from_file_location("prior_pilot",HERE.parent/"shared_atlas_pilot_integrated_acceptance_v1"/"signed_probe.py")
p=importlib.util.module_from_spec(spec);spec.loader.exec_module(p)
check,sql,count,yes,deny,db_deny=p.check,p.sql,p.count,p.yes,p.deny,p.expect_db_denial
c1=p.c1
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
 check(count(db,"auth.users")=="7","Expected completed seven-user fictional journey")
 check(sql(db,"select count(*) from auth.users where email not like '%@example.invalid'")=="0","Nonfictional user refused")
 check(count(db,"atlas.institutional_pilot_activation_reviews")=="0","Fresh activation extension required")
 check(sql(db,"select count(*) from atlas.implementation_cases where case_origin='institutional_pilot' and pilot_sponsor_decision='accepted' and pilot_native_onboarding_id is not null")=="1","Expected exact prior accepted pilot case")
 case=json.loads(sql(db,"select row_to_json(c) from atlas.implementation_cases c where case_origin='institutional_pilot' and pilot_sponsor_decision='accepted' and pilot_native_onboarding_id is not null"))
 cid,nid,subject,person=map(lambda k:case[k],("id","pilot_native_onboarding_id","pilot_subject_entity_id","pilot_sponsor_person_id"))
 sponsor,sc=c1.sign_in(api,key,"owner");practitioner,pc=c1.sign_in(api,key,"pilot-reviewer");other,oc=c1.sign_in(api,key,"no-seat");outsider,xc=c1.sign_in(api,key,"outsider")
 check(sc["sub"]==case["pilot_sponsor_auth_id"] and pc["sub"]==case["pilot_practitioner_auth_id"] and sc.get("session_id") and pc.get("session_id"),"Exact fresh actors required")
 # An explicit separate canonical responsibility is required. The three
 # hashes below identify fictional evidence only, not a real release receipt.
 relation=str(uuid.uuid4());ids=[str(uuid.uuid4()) for _ in range(3)]
 hashes=[hashlib.sha256(("fictional local activation "+x).encode()).hexdigest() for x in ids]
 expiry=sql(db,"select (now()+interval '1 day')::text")
 model="Fictional initial operations only; sponsor participates; no commercial authority or owner membership established."
 stmt=f"""select atlas.prepare_institutional_pilot_activation_review_internal_v1(
 '{cid}','{relation}','{ids[0]}','{hashes[0]}','{ids[1]}','{hashes[1]}','{ids[2]}','{hashes[2]}',
 'clone-only:fictional independent custody','{model}','{expiry}'::timestamptz)"""
 invariant=("atlas.principal_ledger_authorities","atlas.organization_memberships","atlas.implementation_purchases","atlas.ledger_entitlements","atlas.work_items","atlas.people","atlas.principals","reality.auth_person_bindings","reality.responsibility_relations")
 db_deny(db,stmt,"42501")
 # Existing claim and sponsor consent alone cannot create a Ledger.
 db_deny(db,f"update ledger.onboarding_cases set onboarding_state='ready_to_activate' where id='{nid}'","23514")
 # Exercise the new private custodian command, not a raw fixture relation insert.
 decision_id=str(uuid.uuid4()); reviewer=case["pilot_practitioner_person_id"]
 reviewed_stmt=f"""select atlas.prepare_reviewed_pilot_activation_internal_v1(
 '{cid}','{decision_id}','{reviewer}','clone-only:fictional independent custody',
 '{ids[0]}','{hashes[0]}','{ids[1]}','{hashes[1]}','{ids[2]}','{hashes[2]}','{model}','{expiry}'::timestamptz)"""
 unchanged={t:count(db,t) for t in invariant}
 db_deny(db,reviewed_stmt.replace("'"+reviewer+"'","'"+person+"'",1),"42501")
 db_deny(db,reviewed_stmt.replace("'"+cid+"'","'"+str(uuid.uuid4())+"'",1),"42501")
 db_deny(db,reviewed_stmt.replace("'"+hashes[1]+"'","'"+hashes[0]+"'",1),"22023")
 db_deny(db,f"select atlas.admit_reviewed_pilot_operations_internal_v1('{cid}','{str(uuid.uuid4())}','{reviewer}','clone-only:premature',array['work.read'],'{expiry}'::timestamptz)","42501")
 for t,n in unchanged.items():check(count(db,t)==n,"Denied reviewed preparation mutated "+t)
 review_created=json.loads(sql(db,reviewed_stmt));relation=review_created["governingRelationId"]
 check(review_created.get("ok") is True and review_created.get("operationalAuthorityGranted") is False,"Reviewed preparation improperly granted operations")
 check(int(count(db,"reality.responsibility_relations"))==int(unchanged["reality.responsibility_relations"])+1,"Expected one reviewed governing relation")
 check(json.loads(sql(db,reviewed_stmt)).get("idempotent") is True,"Exact reviewed preparation replay failed")
 db_deny(db,reviewed_stmt.replace("clone-only:fictional independent custody","clone-only:changed custody",1),"23505")
 check(int(count(db,"reality.responsibility_relations"))==int(unchanged["reality.responsibility_relations"])+1,"Changed decision created another relation")
 before={t:count(db,t) for t in invariant}
 increases=("ledger.ledgers","ledger.seats","atlas.organizations","atlas.ledgers","atlas.ledger_organization_participations","reality.entities")
 prior={t:int(count(db,t)) for t in increases}
 created=review_created;rid=created["reviewId"]
 check(json.loads(sql(db,reviewed_stmt)).get("idempotent") is True,"Exact review replay failed")
 read="read_institutional_pilot_activation_self_api_v1";respond="respond_institutional_pilot_activation_self_api_v1";activate="activate_institutional_pilot_native_ledger_self_api_v1"
 sql(db,"notify pgrst,'reload schema'")
 args={"p_review":rid}
 # Authenticated outsiders and unrelated practitioners must be denied.
 for token in (other,outsider,None):
  deny(api,key,token,read,args);deny(api,key,token,respond,dict(args,p_decision="accept"));deny(api,key,token,activate,args)
 deny(api,key,practitioner,respond,dict(args,p_decision="accept"))
 deny(api,key,practitioner,activate,args)
 view=yes(api,key,sponsor,read,args)
 check(view.get("boundary")==case["pilot_boundary_description"] and view.get("operatingModel")==model and view.get("ledgerCreated") is False,"Wrong exact sponsor activation model")
 decision=yes(api,key,sponsor,respond,dict(args,p_decision="accept"))
 check(decision.get("decision")=="accepted" and decision.get("ledgerCreated") is False,"Sponsor decision not established")
 check(yes(api,key,sponsor,respond,dict(args,p_decision="accept")).get("idempotent") is True,"Sponsor replay failed")
 deny(api,key,sponsor,respond,dict(args,p_decision="decline"))
 deny(api,key,sponsor,activate,args)
 # Live canonical responsibility revocation must stop the signed practitioner.
 sql(db,f"update reality.responsibility_relations set relation_state='paused' where id='{relation}'")
 deny(api,key,practitioner,activate,args)
 sql(db,f"update reality.responsibility_relations set relation_state='active' where id='{relation}'")
 # An administrator without the genuine assigned session also cannot advance.
 db_deny(db,f"update ledger.onboarding_cases set onboarding_state='ready_to_activate' where id='{nid}'","42501")
 for t,n in prior.items():check(int(count(db,t))==n,"Premature activation mutated "+t)
 result=yes(api,key,practitioner,activate,args);lid,org,ctx=result["ledgerId"],result["organizationId"],result["contextEntityId"]
 check(result.get("legacyRootGranted") is False and ctx!=subject,"Activation granted legacy authority or confused context")
 retry=yes(api,key,practitioner,activate,args)
 check(retry.get("idempotent") is True and retry.get("ledgerId")==lid and retry.get("contextEntityId")==ctx and retry.get("organizationId")==org,"Activation replay generated different identities")
 check(sql(db,f"""select count(*) from ledger.ledgers l join ledger.onboarding_cases n on n.id=l.onboarding_case_id
 join reality.entities e on e.id=l.canonical_context_entity_id join atlas.ledgers al on al.id=l.id
 join atlas.ledger_organization_participations lop on lop.ledger_id=l.id and lop.organization_id='{org}'
 join compatibility.legacy_bindings lb on lb.legacy_schema='atlas' and lb.legacy_table='organizations' and lb.legacy_key='{org}'
 where l.id='{lid}' and l.subject_entity_id='{subject}' and n.id='{nid}' and n.onboarding_state='completed'
 and e.id='{ctx}' and e.entity_kind='ledger_context' and e.identity_state='canonical'
 and lop.status='active' and lop.is_compatibility_primary and lb.new_id=l.subject_entity_id""")=="1","Atomic native/context/routing correspondence missing")
 access=yes(api,key,sponsor,"native_connected_ledger_access_self_api_v1",{})
 check(any(x.get("ledgerId")==lid and x.get("organizationId")==org for x in access.get("connections",[])),"Sponsor cannot discover newly activated Ledger")
 access2=yes(api,key,outsider,"native_connected_ledger_access_self_api_v1",{})
 check(not any(x.get("ledgerId")==lid for x in access2.get("connections",[])),"New Ledger leaked to outsider")
 for t,n in prior.items():check(int(count(db,t))==n+1,"Wrong atomic delta "+t)
 for t,n in before.items():check(count(db,t)==n,"Activation improperly mutated "+t)
 sql(db,f"delete from auth.sessions where id='{pc['session_id']}'::uuid")
 deny(api,key,practitioner,activate,args)
 print("PASS private reviewed preparation and fictional signed native Ledger activation, atomic context and routing, participation, replay, denial and no legacy root grant")
 Path(a.output).write_text("PASS native activation against fictional reviewed evidence only. NOT PROVEN: real authority custody, legacy root management, Work, browser, production.\n")
if __name__=="__main__":main()
