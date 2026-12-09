// Fictional loopback fixture preparation. Every learner is an independently
// persisted auth user, Reality Person, and signed session. No JWT claims are forged.
import assert from "node:assert/strict";
import {randomUUID} from "node:crypto";

export async function prepareSignedCapacityLearners({
  rpc,manager,teacher,canonicalLedgerId,offering,teacherOfferId,
  createSignedLocalLearner,assertLocalLoopback
}){
  assert.equal(typeof assertLocalLoopback,"function","loopback-only database guard required");
  assert.equal(await assertLocalLoopback(),true,"signed fixture may run only against disposable loopback Supabase");
  assert.equal(typeof createSignedLocalLearner,"function","trusted local auth fixture factory required");
  for(const actor of [manager,teacher])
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
    learners.push({actor,learnerOfferId:offerRequest,teacherOfferId,accepted:true});
  }
  assert.equal(new Set(learners.map(x=>x.actor.sub)).size,21);
  assert.equal(new Set(learners.map(x=>x.actor.personId)).size,21);
  return learners;
}


// Run this phase against the exact institutional foundation before applying
// capacity.sql. These invitations let the post-overlay signed probe verify
// that an existing disclosure path cannot bypass capacity admission.
export async function preparePreCapacityStudyInvitations({
  rpc,teacher,offering,teacherOfferId,participants,sealedUnit,assertLocalLoopback
}) {
  assert.equal(typeof assertLocalLoopback,"function","loopback-only database guard required");
  assert.equal(await assertLocalLoopback(),true,
    "pre-capacity invitation fixture may run only against disposable loopback Supabase");
  assert(teacher?.sub&&teacher?.accessToken&&teacher?.personId,
    "actual signed teacher required");
  assert.equal(participants.length,21,"exactly 21 independently signed participants required");
  const invitations = new Map();
  for (const participant of participants) {
    assert(participant?.accepted===true&&participant?.actor?.personId&&participant?.learnerOfferId,
      "current consented learner required before creating a pre-capacity fixture invitation");
    const result=await rpc(teacher,"shared_teaching_institution_unit_issue_self_api_v1",{
      p_offering:offering,p_teacher_offer:teacherOfferId,
      p_learner_offer:participant.learnerOfferId,p_unit:sealedUnit,p_request:randomUUID()
    });
    assert.equal(result.status,200,"pre-capacity fictional Class invitation must be issued");
    assert(result.data?.invitationId,"canonical issue contract must return its invitation id");
    invitations.set(participant.actor.personId,result.data.invitationId);
  }
  return invitations;
}
