// Fictional loopback fixture preparation. Every learner is an independently
// persisted auth user, Reality Person, and signed session. No JWT claims are forged.
import assert from "node:assert/strict";
import {randomUUID} from "node:crypto";

export async function prepareSignedCapacityLearners({
  rpc,manager,teacher,canonicalLedgerId,offering,teacherOfferId,
  createSignedLocalLearner,assertLocalLoopback,reservedActors=[]
}){
  assert.equal(typeof assertLocalLoopback,"function","loopback-only database guard required");
  assert.equal(await assertLocalLoopback(),true,"signed fixture may run only against disposable loopback Supabase");
  assert.equal(typeof createSignedLocalLearner,"function","trusted local auth fixture factory required");
  for(const actor of [manager,teacher,...reservedActors])
    assert(actor?.sub&&actor?.accessToken&&actor?.personId,"actual signed manager and teacher required");

  const call=async(actor,name,args)=>{
    const result=await rpc(actor,name,args);
    assert.equal(result.status,200,name+" failed for fictional signed fixture");
    return result.data;
  };
  const learners=[];
  for(let index=1;index<=21;index++){
    const actor=await createSignedLocalLearner(index);
    assert(actor?.sub&&actor?.accessToken&&actor?.personId,"fixture factory must return a genuine signed learner");
    assert.notEqual(actor.sub,manager.sub);
    assert.notEqual(actor.sub,teacher.sub);
    assert.notEqual(actor.personId,manager.personId);
    assert.notEqual(actor.personId,teacher.personId);
    for(const reserved of reservedActors){
      assert.notEqual(actor.sub,reserved.sub,"learner auth user must not alias a privileged or outsider fixture");
      assert.notEqual(actor.personId,reserved.personId,"learner Person must not alias a privileged or outsider fixture");
    }

    const invitation=await call(manager,"titus_institution_account_invite_self_api_v1",{
      p_ledger_id:canonicalLedgerId,p_recipient_person_id:actor.personId,p_request_id:randomUUID()
    });
    const account=await call(actor,"titus_institution_account_accept_self_api_v1",{
      p_invitation_id:invitation.invitationId,p_request_id:randomUUID()
    });
    assert(account.admissionId,"learner independently accepts current institutional account admission");
    const context=await call(actor,"titus_account_context_check_self_api_v1",{
      p_kind:"institution",p_ledger_id:canonicalLedgerId
    });
    assert.equal(context.context.personId,actor.personId);

    const offerRequest=randomUUID();
    await call(teacher,"shared_teaching_institution_participation_self_api_v1",{
      p_offering:offering,p_request:offerRequest,p_action:"offer",p_role:"learner",
      p_person:actor.personId,p_offer:null,p_teacher_offer:teacherOfferId,p_explicit_consent:false
    });
    await call(actor,"shared_teaching_institution_participation_self_api_v1",{
      p_offering:offering,p_request:randomUUID(),p_action:"accept",p_role:"learner",
      p_person:actor.personId,p_offer:offerRequest,p_teacher_offer:teacherOfferId,p_explicit_consent:true
    });
    learners.push({actor,learnerOfferId:offerRequest,teacherOfferId,
      institutionAdmissionId:account.admissionId,accepted:true});
  }
  assert.equal(new Set(learners.map(x=>x.actor.sub)).size,21);
  assert.equal(new Set(learners.map(x=>x.actor.personId)).size,21);
  return learners;
}


// Run this phase against the exact institutional foundation before applying
// capacity.sql. These invitations let the post-overlay signed probe verify
// that an existing disclosure path cannot bypass capacity admission.
export async function preparePreCapacityStudyInvitations({
  rpc,teacher,offering,teacherOfferId,participants,sealedUnit,sealedClass,sealedClasses,assertLocalLoopback
}) {
  assert.equal(typeof assertLocalLoopback,"function","loopback-only database guard required");
  assert.equal(await assertLocalLoopback(),true,
    "pre-capacity invitation fixture may run only against disposable loopback Supabase");
  assert(teacher?.sub&&teacher?.accessToken&&teacher?.personId,
    "actual signed teacher required");
  assert.equal(participants.length,21,"exactly 21 independently signed participants required");
  const classes=sealedClasses??[{unitId:sealedUnit,...sealedClass}];
  assert(classes.length>0&&classes.every(c=>c?.unitId&&c?.revisionId&&c?.activityId&&c?.body),
    "exact sealed Class revision, activity, and text are required for historical answer preparation");
  const invitations = new Map();
  for (const participant of participants) {
    assert(participant?.accepted===true&&participant?.actor?.personId&&participant?.learnerOfferId,
      "current consented learner required before creating a pre-capacity fixture invitation");
    const issued=[];
    for(const unit of classes){
      const result=await rpc(teacher,"shared_teaching_institution_unit_issue_self_api_v1",{
        p_offering:offering,p_teacher_offer:teacherOfferId,
        p_learner_offer:participant.learnerOfferId,p_unit:unit.unitId,p_request:randomUUID()
      });
      assert.equal(result.status,200,"pre-capacity fictional Class invitation must be issued");
      assert(result.data?.invitationId,"canonical issue contract must return its invitation id");
      assert(result.data?.snapshotId,"pre-capacity issue must return the exact sealed snapshot id");
      assert(result.data?.unitId===unit.unitId&&result.data?.courseVersionId&&
        Number.isInteger(result.data?.eventSequence),
        "pre-capacity issuance must identify the exact Unit decision and immutable edition");
      issued.push({...unit,...result.data});
    }
    assert.equal(new Set(issued.map(x=>x.invitationId)).size,1,
      "one exact learner offer has one institutional invitation across its Classes");
    assert.equal(new Set(issued.map(x=>x.unitId)).size,classes.length,
      "the invitation carries a separate decision for every exact Unit");
    assert.equal(new Set(issued.map(x=>x.eventSequence)).size,classes.length,
      "each Unit decision has a distinct issuance event sequence");
    const answerClass=issued[0];
    const answerArgs={p_invitation:answerClass.invitationId,p_unit:answerClass.unitId,
      p_snapshot:answerClass.snapshotId,p_unit_revision:answerClass.revisionId,
      p_activity:answerClass.activityId};
    const saved=await rpc(participant.actor,"shared_teaching_private_study_answer_save_self_api_v1",{
      ...answerArgs,p_request:randomUUID(),p_expected_revision:0,
      p_text:"Pre-capacity fictional answer for entitlement boundary verification."
    });
    assert.equal(saved.status,200,"valid learner answer is prepared before the admission boundary is applied");
    const submitted=await rpc(participant.actor,"shared_teaching_private_answer_submit_self_api_v1",{
      p_answer_revision_id:saved.data?.answerRevisionId,
      p_reviewer_person_id:teacher.personId,p_request_id:randomUUID()
    });
    assert.equal(submitted.status,200,"valid historical submission is prepared before capacity DDL");
    invitations.set(participant.actor.personId,{...answerClass,...answerArgs,classes:issued,
      answerRevisionId:saved.data.answerRevisionId});
  }
  const expectedByRevision=new Map([...invitations.entries()].map(([personId,item])=>[item.answerRevisionId,personId]));
  const matches=new Map();
  const seenCursors=new Set();
  let before=null;
  for(let pageNumber=0;pageNumber<10;pageNumber++){
    const inbox=await rpc(teacher,"shared_teaching_institution_review_inbox_self_api_v1",{
      p_offering:offering,p_teacher_offer:teacherOfferId,p_before:before
    });
    assert.equal(inbox.status,200,"teacher's pre-capacity submission inbox page is readable for exact fixture mapping");
    const items=inbox.data?.items;
    assert(Array.isArray(items)&&items.length<=20,"institutional inbox page obeys the canonical twenty-item limit");
    for(const item of items){
      if(!expectedByRevision.has(item.answerRevisionId))continue; // The inherited baseline submission is allowed.
      assert(!matches.has(item.answerRevisionId),"each new answer-revision identity appears exactly once across inbox pages");
      assert(item.submissionId,"matching pre-capacity answer has an exact persisted submission identity");
      matches.set(item.answerRevisionId,item.submissionId);
    }
    if(inbox.data.more===false)break;
    assert.equal(inbox.data.more,true,"inbox continuation uses the canonical more boolean");
    assert.equal(items.length,20,"a continued institutional inbox page must be full");
    const next=items.at(-1)?.submissionId;
    assert(next,"inbox page provides its final submission ID as the next cursor");
    assert(!seenCursors.has(next),"institutional inbox cursor must not repeat");
    seenCursors.add(next);
    before=next;
    assert(pageNumber<9,"institutional inbox pagination remains bounded");
  }
  assert.equal(matches.size,participants.length,"all 21 exact newly prepared submissions are found once; unrelated baseline submissions are permitted");
  for(const [revision,personId] of expectedByRevision){
    const invitation=invitations.get(personId);
    invitation.submissionId=matches.get(revision);
    assert(invitation.submissionId,"pre-capacity answer has an exact persisted submission identity");
    invitations.set(personId,invitation);
  }
  return invitations;
}
