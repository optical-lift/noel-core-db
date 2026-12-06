// Signed-only continuation after the exact foundation returns an open Offering.
import assert from "node:assert/strict";
import {randomUUID} from "node:crypto";

export async function verifyInstitutionParticipation({rpc,fixture,offering,readEvents,readScope}){
 const {administrator,teacher,learner,author,outsider,unadmittedRoot}=fixture;
 const endpoint="shared_teaching_institution_participation_self_api_v1";
 const offer=(role,person,teacherOffer=null)=>({
  p_offering:offering,p_request:randomUUID(),p_action:"offer",p_role:role,
  p_person:person.personId,p_offer:null,p_teacher_offer:teacherOffer,p_explicit_consent:false,
 });
 const decide=(original,action)=>({...original,p_request:randomUUID(),p_action:action,
  p_offer:original.p_request,p_explicit_consent:action==="accept"});
 const ok=async(actor,request)=>{
  const r=await rpc(actor,endpoint,request);
  assert.equal(r.status,200,request.p_action+" "+request.p_role);
  assert.equal(r.data,request.p_request);
 };
 const denied=async(actor,request,code="42501")=>{
  const r=await rpc(actor,endpoint,request);
  assert.equal(r.status,code==="22023"?400:403);
  assert.equal(r.data?.code,code);
 };
 const teacherOffer=offer("teacher",teacher);
 for(const actor of [teacher,learner,author,outsider,unadmittedRoot])await denied(actor,teacherOffer);
 await ok(administrator,teacherOffer);
 const teacherAccept=decide(teacherOffer,"accept");
 const learnerOffer=offer("learner",learner,teacherOffer.p_request);
 await denied(teacher,learnerOffer);
 await denied(administrator,teacherAccept);
 await denied(teacher,{...teacherAccept,p_explicit_consent:false},"22023");
 await ok(teacher,teacherAccept);
 await ok(teacher,learnerOffer);
 const learnerAccept=decide(learnerOffer,"accept");
 for(const actor of [teacher,administrator,outsider])await denied(actor,learnerAccept);
 await denied(learner,{...learnerAccept,p_teacher_offer:randomUUID()});
 await ok(learner,learnerAccept);
 const before=await readEvents(offering);
 assert.equal(before.length,4);
 await ok(learner,learnerAccept);
 assert.deepEqual(await readEvents(offering),before);
 const result=await rpc(teacher,endpoint,{...learnerOffer,p_person:administrator.personId});
 assert.equal(result.status,409);
 assert.equal(result.data?.code,"23505");
 assert.deepEqual(await readEvents(offering),before);
 const scope=await readScope(offering,teacherOffer.p_request,learnerOffer.p_request);
 assert.deepEqual(scope,{
  teacher_person_id:teacher.personId,learner_person_id:learner.personId,
  course_id:fixture.courseId,course_version_id:fixture.courseVersionId,
 });
 assert.equal(await readScope(randomUUID(),teacherOffer.p_request,learnerOffer.p_request),null);
 assert.equal(await readScope(offering,randomUUID(),learnerOffer.p_request),null);
 assert.equal(await readScope(offering,teacherOffer.p_request,randomUUID()),null);
 // Ending authority must not erase the original acceptance evidence.
 const withdrawal=decide(learnerOffer,"withdraw");
 await denied(teacher,withdrawal);
 await ok(learner,withdrawal);
 await ok(learner,withdrawal);
 assert.equal(await readScope(offering,teacherOffer.p_request,learnerOffer.p_request),null);
 await denied(learner,decide(learnerOffer,"accept"));
 const revocation=decide(teacherOffer,"revoke");
 await denied(teacher,revocation);
 await ok(administrator,revocation);
 await ok(administrator,revocation);
 await denied(teacher,offer("learner",learner,teacherOffer.p_request));
 const ended=await readEvents(offering);
 assert.equal(ended.length,before.length+2);
 assert.deepEqual(ended.filter(row=>before.some(original=>original.request_id===row.request_id)),before);
 await fixture.assertOriginsUnchanged();
 return {teacherOffer,learnerOffer,learnerAccept};
}
