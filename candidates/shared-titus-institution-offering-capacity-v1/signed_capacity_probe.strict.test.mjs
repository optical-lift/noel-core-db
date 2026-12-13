import test from "node:test";
import assert from "node:assert/strict";
import {strictFixture} from "./signed_capacity_probe.strict.fixture.mjs";

const uuid=n=>`00000000-0000-4000-8000-${String(n).padStart(12,"0")}`;
const actor=(n)=>({sub:`auth-${n}`,accessToken:`signed-session-${n}`,personId:uuid(n)});


for(const raceWinner of [0,1]){
  test(`strict signed RPC doubles exercise final-place winner ${raceWinner+1}`,async()=>{
    const scenario=strictFixture(raceWinner);
    await scenario.verify();
    assert.equal(scenario.deliveryRightCurrent.get(uuid(508)),true,
      "revoking the exact second Offering right leaves the first Offering right current");
    assert.equal(scenario.deliveryRightCurrent.get(uuid(509)),false,
      "the second Offering right alone is revoked");
    const revocation=scenario.rpcTrace.find(x=>x.name==="shared_teaching_institution_delivery_right_decide_self_api_v1");
    assert.equal(revocation.args.p_agreement_id,uuid(509),"second Offering revocation uses its exact distinct right identity");
    const acceptedIndex=scenario.rpcTrace.findIndex(x=>x.name==="shared_teaching_private_answer_review_event_self_api_v1"&&x.args.p_action==="accept_review");
    const answerReadAfter=scenario.rpcTrace.findIndex((x,i)=>i>acceptedIndex&&x.name==="shared_teaching_private_answer_submission_read_self_api_v1"&&x.args.p_mode==="reviewer");
    const feedbackIndex=scenario.rpcTrace.findIndex((x,i)=>i>acceptedIndex&&x.name==="shared_teaching_private_answer_review_event_self_api_v1"&&x.args.p_action==="feedback");
    assert(acceptedIndex>0&&answerReadAfter>acceptedIndex&&feedbackIndex>answerReadAfter,
      "answer disclosure follows accept_review and precedes feedback recording");
    const nullContextIndex=scenario.rpcTrace.findIndex(x=>x.name==="shared_teaching_private_answer_question_context_self_api_v1");
    assert(nullContextIndex>=0&&nullContextIndex<acceptedIndex,"question context is checked before review acceptance");
    assert.equal(scenario.admissions[19].offer,scenario.learners[19+raceWinner].learnerOfferId,
      "strict double persisted the configured competing learner as the final-place winner");
    const renewed= scenario.freshParticipationOfferId;
    assert(renewed,"freshly consented participation identity is captured");
    const renewedIssues=scenario.rpcTrace.filter(x=>x.name==="shared_teaching_institution_unit_issue_self_api_v1"&&
      x.args.p_learner_offer===renewed);
    assert.equal(renewedIssues.length,12,"freshly admitted learner receives every sealed Class again");
    assert.equal(new Set(renewedIssues.map(x=>x.args.p_unit)).size,12,"fresh readmission issues twelve distinct Classes");
    const renewedEvents=scenario.issueEvents.filter(x=>x.learnerOfferId===renewed);
    assert.equal(renewedEvents.length,12,"twelve new Unit decisions are persisted under the renewed offer");
    assert.equal(new Set(renewedEvents.map(x=>x.invitationId)).size,1,
      "twelve Unit decisions share one exact institutional invitation");
    assert.equal(new Set(renewedEvents.map(x=>x.unitId)).size,12);
    assert.equal(new Set(renewedEvents.map(x=>x.eventSequence)).size,12);
    const oldInvitation=scenario.invitationByOffer.get(scenario.learners[19+raceWinner].learnerOfferId);
    assert.notEqual(renewedEvents[0].invitationId,oldInvitation.invitationId,
      "renewed consent creates a distinct invitation while retaining the historical one");
    assert.equal(scenario.invitationById.has(oldInvitation.invitationId),true);
    assert.equal(scenario.invitationById.get(renewedEvents[0].invitationId).decisions.size,12);
    const lastIssueIndex=Math.max(...scenario.rpcTrace.map((x,i)=>x.name==="shared_teaching_institution_unit_issue_self_api_v1"&&
      x.args.p_learner_offer===renewed?i:-1));
    const renewedScheduleIndex=scenario.rpcTrace.findIndex((x,i)=>i>lastIssueIndex&&
      x.name==="shared_teaching_scheduled_class_discovery_self_api_v1"&&x.args.p_learner_offer_id===renewed);
    assert(renewedScheduleIndex>lastIssueIndex,"fresh schedule disclosure follows all twelve exact renewed issue events");
  });
}

test("an incorrect post-revocation capacity denial prevents receipt emission",async()=>{
  const scenario=strictFixture(0);
  const badRead=async(actor,name,args)=>{
    if(name==="shared_teaching_institution_offering_capacity_read_self_api_v1"&&
       args.p_offering===uuid(501)&&scenario.rpcTrace.some(x=>
         x.name==="shared_teaching_institution_delivery_right_decide_self_api_v1"))
      return {status:200,data:{learnerCapacity:1,occupiedLearners:1,remainingPlaces:0,occupancyStatus:"known"}};
    return scenario.unknown(actor,name,args);
  };
  await assert.rejects(scenario.verify(badRead),/must return the operation-specific PostgREST status/);
});

for(const fault of ["per-class-invitations","renewed-inherits-old","missing-unit-identity",
  "duplicate-event-sequence","incorrect-snapshot","incorrect-course-version",
  "unissued-unit-readable","wrong-schedule-invitation"]){
  test(`strict proof rejects ${fault} before acceptance receipt`,async()=>{
    const scenario=strictFixture(0,fault);
    await assert.rejects(scenario.verify(),undefined,
      `faulty ${fault} fixture must fail the signed assertion matrix`);
  });
}
