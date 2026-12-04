// Held acceptance helper for the existing local GoTrue/PostgREST runner.
// This file does not create accounts, grant rights, run SQL or contact a host.
// Caller supplies genuine independent disposable signed actors and a local-only
// rpc(actor,name,params) returning {status,data}. Never use live business data.
// Provision the Course, sealed edition, Ledger and U1 admissions through the
// actual source path in the governed fixture before calling this helper.
import assert from "node:assert/strict";
import {randomUUID} from "node:crypto";

export async function verifySignedEditionRights({
 rpc, author, administrator, teacher, learner, outsider,
 courseId, courseVersionId, foreignVersionId, ledgerId,
 unadmittedRoot, assertOriginsUnchanged
}){
 const actors=[author,administrator,teacher,learner,outsider];
 assert(actors.every(a=>a&&a.sub&&a.accessToken),"independent signed actors required");
 assert.equal(new Set(actors.map(a=>a.sub)).size,5,"distinct disposable identities required");
 assert(unadmittedRoot?.sub&&unadmittedRoot?.accessToken,"root without U1 admission required");
 assert.notEqual(unadmittedRoot.sub,administrator.sub);
 assert.equal(typeof assertOriginsUnchanged,"function","exact original custody readback required");
 assert.notEqual(courseVersionId,foreignVersionId);
 const offer="shared_teaching_institution_delivery_right_offer_self_api_v1";
 const decide="shared_teaching_institution_delivery_right_decide_self_api_v1";
 const receipts="shared_teaching_institution_delivery_right_receipts_self_api_v1";
 const id=randomUUID(), wrong=randomUUID();
 const params={p_agreement_id:id,p_course_id:courseId,p_course_version_id:courseVersionId,p_ledger_id:ledgerId};
 const decision=(p_decision)=>({p_agreement_id:id,p_decision});
 const scope={p_course_id:courseId,p_ledger_id:ledgerId};
 const ok=async(actor,name,p,label)=>{
   const r=await rpc(actor,name,p);
   assert.equal(r.status,200,label);
   return r.data;
 };
 const denied=async(actor,name,p,label)=>{
   const r=await rpc(actor,name,p);
   assert([401,403].includes(r.status),label+" (authorization denial required)");
 };
 const state=async(actor,want)=>{
   const r=await ok(actor,receipts,scope,"receipt read");
   assert.equal(r.contractVersion,"institution_delivery_right_receipts_v1");
   assert.equal(r.courseId,courseId);assert.equal(r.ledgerId,ledgerId);
   const rows=r.items.filter(x=>x.agreementId===id);
   assert.equal(rows.length,1);
   assert.equal(rows[0].courseVersionId,courseVersionId);
   assert.equal(rows[0].recordedState,want);
   return rows[0];
 };

 await denied(outsider,offer,params,"outsider cannot offer");
 await denied(author,offer,{...params,p_agreement_id:wrong,p_course_version_id:foreignVersionId},"foreign edition rejected");
 assert.equal(await ok(author,offer,params,"author offers sealed edition"),id);
 assert.equal(await ok(author,offer,params,"exact offer replay"),id);
 const initial=await state(author,"offered");
 await denied(author,decide,decision("accept"),"author cannot self-accept as independent institution");
 for(const actor of [teacher,learner,outsider]){
   await denied(actor,decide,decision("accept"),"unappointed actor cannot accept");
   await denied(actor,receipts,scope,"unscoped actor cannot browse agreements");
 }
 // Expected to fail until the decision RPC, not just discovery, requires
 // independent current institutional account admission in addition to root.
 await denied(unadmittedRoot,decide,decision("accept"),"Ledger root without current U1 admission cannot accept");
 await denied(unadmittedRoot,receipts,scope,"Ledger root without current U1 admission cannot browse");
 await state(author,"offered");
 assert.equal(await ok(administrator,decide,decision("accept"),"independent institutional acceptance"),id);
 const accepted=await state(administrator,"accepted");
 assert(accepted.acceptedAt);
 assert.equal(accepted.offeredAt,initial.offeredAt);
 assert.equal(await ok(administrator,decide,decision("accept"),"exact acceptance replay"),id);
 assert.deepEqual(await state(author,"accepted"),accepted,"replay must not rewrite receipt");
 await denied(outsider,decide,decision("revoke"),"outsider cannot revoke");
 assert.equal(await ok(author,decide,decision("revoke"),"author revokes agreement"),id);
 const revoked=await state(administrator,"revoked");
 assert(revoked.revokedAt);
 assert.equal(await ok(author,decide,decision("revoke"),"exact revoke replay"),id);
 assert.deepEqual(await state(author,"revoked"),revoked,"terminal revoke receipt immutable");
 await denied(administrator,decide,decision("accept"),"revoked agreement cannot reactivate");
 assert.deepEqual(await state(author,"revoked"),revoked);
 await assertOriginsUnchanged();
 return {contract:"signed_edition_rights_probe_v1",passed:true,
   scope:"edition-rights only; not Offering, appointment, issue, review or publication"};
}
