// Signed-only continuation after the exact foundation returns an open Offering.
import assert from "node:assert/strict";
import {randomUUID} from "node:crypto";

export async function verifyInstitutionParticipation({rpc,fixture,offering,readEvents,readScope,deferEnding=false}){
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
 const issue="shared_teaching_institution_unit_issue_self_api_v1";
 const exact={p_offering:offering,p_teacher_offer:teacherOffer.p_request,p_learner_offer:learnerOffer.p_request,
  p_unit:fixture.original.unitId,p_request:randomUUID()};
 const rpcOk=async(actor,name,params)=>{
  const result=await rpc(actor,name,params);
  assert.equal(result.status,200,name);
  return result.data;
 };
 const rpcDenied=async(actor,name,params)=>{
  const result=await rpc(actor,name,params);
  assert.equal(result.status,403,name);
 };
 await rpcDenied(author,issue,exact);
 await rpcDenied(teacher,issue,{...exact,p_unit:fixture.foreign.unitId});
 const issued=await rpcOk(teacher,issue,exact);
 assert.equal(issued.snapshotId,fixture.original.snapshotId);
 assert.deepEqual(await rpcOk(teacher,issue,exact),issued);
 const scheduledIssues=[];
 for(const classFixture of fixture.original.scheduleUnits??[fixture.original]){
  const exactIssue=classFixture.unitId===fixture.original.unitId?exact:{
   ...exact,p_unit:classFixture.unitId,p_request:randomUUID()
  };
  const exactIssued=classFixture.unitId===fixture.original.unitId?issued:await rpcOk(teacher,issue,exactIssue);
  assert.equal(exactIssued.invitationId,issued.invitationId,"one exact Offering invitation authorizes each separately issued Class");
  assert.equal(exactIssued.snapshotId,issued.snapshotId,"all scheduled Classes retain the sealed Offering edition");
  scheduledIssues.push({classFixture,issued:exactIssued});
 }
 const delivery="shared_teaching_institution_delivery_self_api_v1";
 const inbox="shared_teaching_institution_review_inbox_self_api_v1";
 const offeringArgs={p_offering:offering,p_teacher_offer:teacherOffer.p_request};
 const register=await rpcOk(teacher,delivery,offeringArgs);
 assert.equal(register.offeringId,offering);
 assert.equal(register.invitations.length,1);
 assert.equal(register.invitations[0].invitationId,issued.invitationId);
 assert.equal(register.invitations[0].learnerPersonId,learner.personId);
 assert.deepEqual((await rpcOk(teacher,inbox,offeringArgs)).items,[]);
 await rpcDenied(administrator,inbox,offeringArgs);
 await rpcDenied(teacher,inbox,{...offeringArgs,p_offering:randomUUID()});
 const readUnit="shared_teaching_private_study_sealed_unit_read_self_api_v1";
 const unitArgs={p_invitation_id:issued.invitationId,p_unit_id:fixture.original.unitId};
 assert.equal((await rpcOk(learner,readUnit,unitArgs)).unit.text,fixture.original.body);
 for(const {classFixture} of scheduledIssues){
  const read=await rpcOk(learner,readUnit,{p_invitation_id:issued.invitationId,p_unit_id:classFixture.unitId});
  assert.equal(read.unit.text,classFixture.body,"each issued scheduled Class is retrievable at its exact sealed revision");
 }
 await rpcDenied(teacher,readUnit,unitArgs);
 const answerArgs={p_invitation:issued.invitationId,p_unit:fixture.original.unitId,p_snapshot:issued.snapshotId,
  p_unit_revision:fixture.original.revisionId,p_activity:fixture.original.activityId};
 const readAnswer="shared_teaching_private_study_answer_read_self_api_v1";
 const response="Fictional classroom observation";
 const saved=await rpcOk(learner,"shared_teaching_private_study_answer_save_self_api_v1",
  {...answerArgs,p_request:randomUUID(),p_expected_revision:0,p_text:response});
 assert.equal((await rpcOk(learner,readAnswer,answerArgs)).text,response);
 await rpcDenied(teacher,readAnswer,answerArgs);
 assert.deepEqual((await rpcOk(teacher,inbox,offeringArgs)).items,[]);
 await rpcOk(learner,"shared_teaching_private_answer_submit_self_api_v1",
  {p_answer_revision_id:saved.answerRevisionId,p_reviewer_person_id:teacher.personId,p_request_id:randomUUID()});
 const review="shared_teaching_private_answer_review_event_self_api_v1";
 const readSubmission="shared_teaching_private_answer_submission_read_self_api_v1";
 const inboxPage=await rpcOk(teacher,inbox,offeringArgs);
 assert.equal(inboxPage.items.length,1);
 const [discovered]=inboxPage.items;
 assert.equal(discovered.answerRevisionId,saved.answerRevisionId);
 assert.equal(discovered.activityId,fixture.original.activityId);
 assert.deepEqual(Object.keys(discovered).sort(),["activityId","answerRevisionId","recordedAt","revisionNumber","state","submissionId","unitId"].sort());
 assert.deepEqual((await rpcOk(teacher,inbox,{...offeringArgs,p_before:discovered.submissionId})).items,[]);
 await rpcDenied(teacher,inbox,{...offeringArgs,p_before:randomUUID()});
 const readReview={p_submission_id:discovered.submissionId,p_mode:"reviewer"};
 const questionContext="shared_teaching_private_answer_question_context_self_api_v1";
 assert.equal((await rpcOk(teacher,questionContext,readReview)).prompt,null);
 assert.equal((await rpcOk(teacher,readSubmission,readReview)).text,null);
 await rpcDenied(administrator,readSubmission,readReview);
 const reviewArgs={p_submission_id:discovered.submissionId,p_request_id:randomUUID(),p_action:"accept_review",p_feedback:null};
 await rpcOk(teacher,review,reviewArgs);
 assert.equal((await rpcOk(teacher,readSubmission,readReview)).text,response);
 const context=await rpcOk(teacher,questionContext,readReview);
 assert.equal(context.activityId,fixture.original.activityId);
 assert.equal(context.prompt,"What did you observe?");
 assert.equal(context.notebookDisclosed,false);
 const feedback="Distinguish observation from inference.";
 await rpcOk(teacher,review,{...reviewArgs,p_request_id:randomUUID(),p_action:"feedback",p_feedback:feedback});
 assert.equal((await rpcOk(learner,readSubmission,{...readReview,p_mode:"learner"})).feedback.text,feedback);
 if(!deferEnding) await verifyInstitutionParticipationEnd({rpc,fixture,offering,teacherOffer,learnerOffer,issued,discovered,readEvents,readScope});
 await fixture.assertOriginsUnchanged();
 return {teacherOffer,learnerOffer,learnerAccept,issued,submissionId:discovered.submissionId};
}

export async function verifyInstitutionParticipationEnd({rpc,fixture,offering,teacherOffer,learnerOffer,issued,discovered,readEvents,readScope}){
 const {administrator,teacher,learner}=fixture;
 const endpoint="shared_teaching_institution_participation_self_api_v1";
 const decide=(original,action)=>({...original,p_request:randomUUID(),p_action:action,
  p_offer:original.p_request,p_explicit_consent:action==="accept"});
 const denied=async(actor,request)=>{
  const r=await rpc(actor,endpoint,request);assert.equal(r.status,403);
 };
 const ok=async(actor,request)=>{
  const r=await rpc(actor,endpoint,request);assert.equal(r.status,200);return r;
 };
 const before=await readEvents(offering);
 const withdrawal=decide(learnerOffer,"withdraw");
 await denied(teacher,withdrawal);
 await ok(learner,withdrawal);
 await ok(learner,withdrawal);
 assert.equal(await readScope(offering,teacherOffer.p_request,learnerOffer.p_request),null);
 await denied(learner,decide(learnerOffer,"accept"));
 await denied(learner,{p_invitation_id:issued.invitationId,p_unit_id:fixture.original.unitId});
 const hidden=await rpc(teacher,"shared_teaching_private_answer_submission_read_self_api_v1",
  {p_submission_id:discovered.submissionId,p_mode:"reviewer"});
 assert.equal(hidden.status,403,"withdrawn Offering teacher cannot read the submission");
 assert.deepEqual((await rpc(teacher,"shared_teaching_institution_review_inbox_self_api_v1",
  {p_offering:offering,p_teacher_offer:teacherOffer.p_request})).data.items,[]);
 const revoke=decide(teacherOffer,"revoke");
 await denied(teacher,revoke);
 await ok(administrator,revoke);
 await ok(administrator,revoke);
 const ended=await readEvents(offering);
 assert.equal(ended.length,before.length+2);
 assert.deepEqual(ended.filter(row=>before.some(original=>original.request_id===row.request_id)),before);
 await fixture.assertOriginsUnchanged();
 return {withdrawal:true,revocation:true};
}

export async function verifyPersonalTeachingCompatibility({rpc,fixture,institutionInvitations=[]}){
 const {author,learner}=fixture;
 const inviteName="shared_teaching_private_study_invite_self_api_v1";
 const invitation=await rpc(author,inviteName,{
  p_course_id:fixture.courseId,p_learner_person_entity_id:learner.personId,
  p_request_id:randomUUID(),p_expires_at:null
 });
 assert.equal(invitation.status,200,inviteName);
 const invitationId=invitation.data.invitationId;
 const offer=await rpc(learner,"shared_teaching_private_study_offer_read_self_api_v1",{p_invitation_id:invitationId});
 assert.equal(offer.status,200);
 assert.equal(offer.data.state,"offered");
 const consent=await rpc(learner,"shared_teaching_private_study_respond_self_api_v1",{
  p_invitation_id:invitationId,p_request_id:randomUUID(),p_decision:"accept"
 });
 assert.equal(consent.status,200);
 assert.equal(consent.data.decision,"accept");
 const issue=await rpc(author,"shared_teaching_private_study_unit_decide_self_api_v1",{
  p_invitation_id:invitationId,p_unit_id:fixture.original.unitId,p_request_id:randomUUID(),
  p_decision:"allow",p_course_version_id:fixture.courseVersionId
 });
 assert.equal(issue.status,200);
 const index=await rpc(learner,"shared_teaching_private_study_index_self_api_v1",{p_invitation_id:invitationId});
 assert.equal(index.status,200);
 assert(index.data.units.some(item=>item.unitId===fixture.original.unitId));
 const read=await rpc(learner,"shared_teaching_private_study_sealed_unit_read_self_api_v1",{
  p_invitation_id:invitationId,p_unit_id:fixture.original.unitId
 });
 assert.equal(read.status,200);
 assert.equal(read.data.unit.text,fixture.original.body);
 const register=await rpc(author,"shared_teaching_private_study_delivery_self_api_v1",{p_course_id:fixture.courseId});
 assert.equal(register.status,200);
 assert(register.data.invitations.some(item=>item.invitationId===invitationId));
 for(const id of institutionInvitations)
  assert(!register.data.invitations.some(item=>item.invitationId===id),
   "personal register must exclude institutional invitation "+id);
 await fixture.assertOriginsUnchanged();
 return {invitationId};
}

export async function verifyCompetingIssueWithdrawal({rpc,fixture,offering,readEvents,readScope}){
 const {administrator,teacher,learner}=fixture;
 const endpoint="shared_teaching_institution_participation_self_api_v1";
 const makeOffer=(role,person,teacherOffer=null)=>({
  p_offering:offering,p_request:randomUUID(),p_action:"offer",p_role:role,
  p_person:person.personId,p_offer:null,p_teacher_offer:teacherOffer,p_explicit_consent:false
 });
 const decide=(original,action)=>({...original,p_request:randomUUID(),p_action:action,
  p_offer:original.p_request,p_explicit_consent:action==="accept"});
 const ok=async(actor,request)=>{
  const r=await rpc(actor,endpoint,request);
  assert.equal(r.status,200,request.p_action+" "+request.p_role);
  return r;
 };
 const offerRequest=makeOffer("teacher",teacher);
 const teacherCreated=await ok(administrator,offerRequest);
 const teacherAccepted=await ok(teacher,decide(offerRequest,"accept"));
 const learnerRequest=makeOffer("learner",learner,offerRequest.p_request);
 await ok(teacher,learnerRequest);
 const learnerAccepted=await ok(learner,decide(learnerRequest,"accept"));
 assert.equal((await readEvents(offering)).length,4);
 assert.deepEqual(await readScope(offering,offerRequest.p_request,learnerRequest.p_request),{
  teacher_person_id:teacher.personId,learner_person_id:learner.personId,
  course_id:fixture.courseId,course_version_id:fixture.courseVersionId
 });
 const issueArgs={p_offering:offering,p_teacher_offer:offerRequest.p_request,
  p_learner_offer:learnerRequest.p_request,p_unit:fixture.original.unitId,p_request:randomUUID()};
 const withdrawal=decide(learnerRequest,"withdraw");
 const [issueResult,withdrawResult]=await Promise.all([
  rpc(teacher,"shared_teaching_institution_unit_issue_self_api_v1",issueArgs),
  rpc(learner,endpoint,withdrawal)
 ]);
 assert.equal(withdrawResult.status,200,"named learner withdrawal must complete");
 assert([200,403].includes(issueResult.status),"competing issue must either serialize before or deny after withdrawal");
 assert.equal(await readScope(offering,offerRequest.p_request,learnerRequest.p_request),null);
 const retry=await rpc(teacher,"shared_teaching_institution_unit_issue_self_api_v1",issueArgs);
 assert.equal(retry.status,403,"no issue replay may authorize after withdrawal");
 const invitationId=issueResult.status===200?issueResult.data.invitationId:randomUUID();
 const read=await rpc(learner,"shared_teaching_private_study_sealed_unit_read_self_api_v1",{
  p_invitation_id:invitationId,p_unit_id:fixture.original.unitId
 });
 assert.equal(read.status,403,"withdrawn learner cannot read even if issue won the race");
 assert.equal((await readEvents(offering)).length,5);
 const revoke=decide(offerRequest,"revoke");
 await ok(administrator,revoke);
 await ok(administrator,revoke);
 assert.equal((await readEvents(offering)).length,6);
 await fixture.assertOriginsUnchanged();
 return {issueSerializedBeforeWithdrawal:issueResult.status===200,teacherCreated:teacherCreated.status,
  teacherAccepted:teacherAccepted.status,learnerAccepted:learnerAccepted.status};
}
