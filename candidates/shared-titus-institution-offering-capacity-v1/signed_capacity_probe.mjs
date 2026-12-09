// Fictional signed acceptance preparation for the held Offering capacity candidate.
// Requires genuine local Supabase sessions for the administrator and 22 distinct learners.
// No synthetic JWT claims or simulated actor identity is permitted.
import assert from "node:assert/strict";
import {randomUUID} from "node:crypto";

const setCapacity="shared_teaching_institution_offering_capacity_set_self_api_v1";
const readCapacity="shared_teaching_institution_offering_capacity_read_self_api_v1";
const admit="shared_teaching_institution_participant_admit_self_api_v1";
const releaseSeat="shared_teaching_institution_participant_release_seat_self_api_v1";

function assertDistinctSignedActors(actors,label){
  assert(actors.length>0,label+" required");
  assert(actors.every(a=>a?.sub&&a?.accessToken&&a?.personId),label+" must be genuinely signed in");
  assert.equal(new Set(actors.map(a=>a.sub)).size,actors.length,label+" auth users must be distinct");
  assert.equal(new Set(actors.map(a=>a.personId)).size,actors.length,label+" canonical People must be distinct");
}
function denied(result,label){
  assert.notEqual(result.status,200,label+" must fail closed");
  assert(["42501","23514","23505"].includes(result.data?.code),label+" must return a governed denial/conflict");
}

export async function verifyOfferingCapacity({
  rpc,fixture,offering,teacherOffer,participants,otherOffering,otherTeacherOffer,
  otherParticipant,sealedUnit,existingInvitationForLearner,readHistory,assertHistoryMutationDenied
}){
  const {administrator,teacher}=fixture;
  assert(administrator?.accessToken&&administrator?.personId,"actual signed administrator required");
  assert(teacher?.accessToken&&teacher?.personId,"actual signed teacher required");
  assertDistinctSignedActors(participants.map(x=>x.actor),"21 independently signed learner actors required");
  assert.equal(participants.length,21,"exactly 21 fixture learners exercise the cap boundary");
  assert(participants.every(x=>x.accepted===true&&x.learnerOfferId&&x.teacherOfferId===teacherOffer),
    "each Offering learner offer must be currently accepted by that named learner");
  assert(sealedUnit,"exact fictional sealed Class Unit required for entitlement denial");
  assert.equal(typeof existingInvitationForLearner,"function",
    "pre-capacity issued invitation lookup required to test the disclosure path");
  assert.equal(typeof readHistory,"function","private disposable-clone event witness required");
  assert.equal(typeof assertHistoryMutationDenied,"function","append-only history negative required");

  const call=(actor,name,args)=>rpc(actor,name,args);
  const capacityRequest=randomUUID();
  const configured=await call(administrator,setCapacity,{
    p_offering:offering,p_learner_capacity:20,p_request:capacityRequest
  });
  assert.equal(configured.status,200,"Offering capacity set to fixture value 20");
  assert.equal(configured.data.learnerCapacity,20);
  const capacityReplay=await call(administrator,setCapacity,{
    p_offering:offering,p_learner_capacity:20,p_request:capacityRequest
  });
  assert.equal(capacityReplay.status,200);
  assert.equal(capacityReplay.data.capacityEventId,configured.data.capacityEventId);
  denied(await call(administrator,setCapacity,{
    p_offering:offering,p_learner_capacity:0,p_request:randomUUID()
  }),"zero capacity");

  for(let i=0;i<19;i++){
    const r=await call(administrator,admit,{
      p_offering:offering,p_teacher_offer:teacherOffer,
      p_learner_offer:participants[i].learnerOfferId,p_request:randomUUID()
    });
    assert.equal(r.status,200,"admit fictional learner "+(i+1));
    assert.equal(r.data.occupiedLearners,i+1);
  }

  const requestA=randomUUID(),requestB=randomUUID();
  const contenders=[participants[19],participants[20]];
  const raced=await Promise.all(contenders.map((p,i)=>call(administrator,admit,{
    p_offering:offering,p_teacher_offer:teacherOffer,
    p_learner_offer:p.learnerOfferId,p_request:i===0?requestA:requestB
  })));
  assert.equal(raced.filter(r=>r.status===200).length,1,
    "the Offering row lock admits exactly one competitor for the final place");
  assert.equal(raced.filter(r=>r.status!==200).length,1,
    "the other final-place request is denied");
  const winnerIndex=raced.findIndex(r=>r.status===200);
  const loserIndex=1-winnerIndex;
  assert.equal(raced[winnerIndex].data.occupiedLearners,20);
  denied(raced[loserIndex],"competing twenty-first learner");

  const winner=contenders[winnerIndex];
  const winnerRequest=winnerIndex===0?requestA:requestB;
  const replay=await call(administrator,admit,{
    p_offering:offering,p_teacher_offer:teacherOffer,
    p_learner_offer:winner.learnerOfferId,p_request:winnerRequest
  });
  assert.equal(replay.status,200,"exact admission replay is idempotent");
  assert.equal(replay.data.admissionEventId,raced[winnerIndex].data.admissionEventId);
  assert.equal(replay.data.alreadyExists,true);
  const loser=contenders[loserIndex];
  const loserRequest=loserIndex===0?requestA:requestB;
  const alteredReplay=await call(administrator,admit,{
    p_offering:offering,p_teacher_offer:teacherOffer,
    p_learner_offer:loser.learnerOfferId,p_request:winnerRequest
  });
  denied(alteredReplay,"same request with changed learner");
  // Consent remains available before a seat is admitted; it cannot authorize
  // the teacher to issue a sealed Class to the losing, non-admitted learner.
  const unadmittedIssue=await call(teacher,"shared_teaching_institution_unit_issue_self_api_v1",{
    p_offering:offering,p_teacher_offer:teacherOffer,
    p_learner_offer:loser.learnerOfferId,p_unit:sealedUnit,p_request:randomUUID()
  });
  denied(unadmittedIssue,"consented but non-admitted learner Class issuance");
  denied(await call(loser.actor,"shared_teaching_scheduled_class_discovery_self_api_v1",{
    p_offering_id:offering,p_teacher_offer_id:teacherOffer,p_learner_offer_id:loser.learnerOfferId
  }),"consented but non-admitted learner schedule discovery");
  const priorInvitationId=await existingInvitationForLearner(loser.actor.personId);
  assert(priorInvitationId,"fixture must carry this learner's pre-capacity invitation");
  denied(await call(loser.actor,"shared_teaching_private_study_sealed_unit_read_self_api_v1",{
    p_invitation_id:priorInvitationId,p_unit_id:sealedUnit
  }),"consented but non-admitted learner retrieval through an existing invitation");
  const exactLoserRetry=await call(administrator,admit,{
    p_offering:offering,p_teacher_offer:teacherOffer,
    p_learner_offer:loser.learnerOfferId,p_request:loserRequest
  });
  denied(exactLoserRetry,"losing final-place request remains denied on exact retry");
  const overCapacity=await call(administrator,admit,{
    p_offering:offering,p_teacher_offer:teacherOffer,
    p_learner_offer:loser.learnerOfferId,p_request:randomUUID()
  });
  denied(overCapacity,"twenty-first learner after final-place race");

  denied(await call(teacher,admit,{
    p_offering:offering,p_teacher_offer:teacherOffer,
    p_learner_offer:participants[0].learnerOfferId,p_request:randomUUID()
  }),"teacher without institutional admission authority");

  denied(await call(administrator,admit,{
    p_offering:offering,p_teacher_offer:teacherOffer,
    p_learner_offer:otherParticipant.learnerOfferId,p_request:randomUUID()
  }),"foreign Offering learner offer");

  const otherCapacity=await call(administrator,setCapacity,{
    p_offering:otherOffering,p_learner_capacity:1,p_request:randomUUID()
  });
  assert.equal(otherCapacity.status,200,"separate Offering capacity can be configured independently");
  const otherAdmission=await call(administrator,admit,{
    p_offering:otherOffering,p_teacher_offer:otherTeacherOffer,
    p_learner_offer:otherParticipant.learnerOfferId,p_request:randomUUID()
  });
  assert.equal(otherAdmission.status,200,"other Offering capacity is isolated");
  assert.equal(otherAdmission.data.occupiedLearners,1);
  const statusA=await call(administrator,readCapacity,{p_offering:offering});
  const statusB=await call(administrator,readCapacity,{p_offering:otherOffering});
  assert.equal(statusA.status,200);assert.equal(statusA.data.occupiedLearners,20);
  assert.equal(statusB.status,200);assert.equal(statusB.data.occupiedLearners,1);
  const historyBeforeWithdrawal=await readHistory([offering,otherOffering]);
  const admittedIdsBefore=historyBeforeWithdrawal.admissions.filter(e=>e.offering_id===offering)
    .map(e=>e.admission_event_id).sort();
  assert.equal(admittedIdsBefore.length,20);

  const winnerAdmissionId=raced[winnerIndex].data.admissionEventId;
  denied(await call(administrator,releaseSeat,{
    p_offering:offering,p_admission_event:winnerAdmissionId,p_request:randomUUID()
  }),"seat cannot be released before the learner withdraws");

  // Learner withdrawal is a separate signed participation event. Its history
  // does not itself add or erase admission or release events.
  const withdrawal=await call(winner.actor,"shared_teaching_institution_participation_self_api_v1",{
    p_offering:offering,p_request:randomUUID(),p_action:"withdraw",p_role:"learner",
    p_person:winner.actor.personId,p_offer:winner.learnerOfferId,
    p_teacher_offer:winner.teacherOfferId,p_explicit_consent:false
  });
  assert.equal(withdrawal.status,200,"participant withdraws through existing signed consent contract");
  const winnerInvitationId=await existingInvitationForLearner(winner.actor.personId);
  assert(winnerInvitationId,"withdrawn learner retains an exact historical invitation for the denial check");
  denied(await call(winner.actor,"shared_teaching_private_study_sealed_unit_read_self_api_v1",{
    p_invitation_id:winnerInvitationId,p_unit_id:sealedUnit
  }),"withdrawal immediately ends current Class access");
  denied(await call(winner.actor,"shared_teaching_scheduled_class_discovery_self_api_v1",{
    p_offering_id:offering,p_teacher_offer_id:teacherOffer,p_learner_offer_id:winner.learnerOfferId
  }),"withdrawal immediately ends current schedule access");
  const historyAfterWithdrawal=await readHistory([offering,otherOffering]);
  const admittedIdsAfter=historyAfterWithdrawal.admissions.filter(e=>e.offering_id===offering)
    .map(e=>e.admission_event_id).sort();
  assert.deepEqual(admittedIdsAfter,admittedIdsBefore,
    "withdrawal alone creates neither another admission nor a release event");
  const afterWithdrawalCapacity=await call(administrator,readCapacity,{p_offering:offering});
  assert.equal(afterWithdrawalCapacity.status,200);
  assert.equal(afterWithdrawalCapacity.data.occupancyStatus,"known");
  assert.equal(afterWithdrawalCapacity.data.occupiedLearners,20,"withdrawal keeps its seat occupied");
  assert.equal(afterWithdrawalCapacity.data.remainingPlaces,0);
  const capacityAfterWithdrawal=await call(administrator,setCapacity,{
    p_offering:offering,p_learner_capacity:21,p_request:randomUUID()
  });
  assert.equal(capacityAfterWithdrawal.status,200,"capacity operations remain usable after withdrawal");
  assert.equal(capacityAfterWithdrawal.data.occupiedLearners,20);
  const capacityRestored=await call(administrator,setCapacity,{
    p_offering:offering,p_learner_capacity:20,p_request:randomUUID()
  });
  assert.equal(capacityRestored.status,200);

  denied(await call(teacher,releaseSeat,{p_offering:offering,p_admission_event:winnerAdmissionId,p_request:randomUUID()}),
    "teacher cannot release an Offering seat");
  denied(await call(administrator,releaseSeat,{
    p_offering:offering,p_admission_event:otherAdmission.data.admissionEventId,p_request:randomUUID()
  }),"cross-Offering seat release");
  const releaseRequest=randomUUID();
  const released=await call(administrator,releaseSeat,{
    p_offering:offering,p_admission_event:winnerAdmissionId,p_request:releaseRequest
  });
  assert.equal(released.status,200);
  assert.equal(released.data.occupiedLearners,19);
  const releaseReplay=await call(administrator,releaseSeat,{
    p_offering:offering,p_admission_event:winnerAdmissionId,p_request:releaseRequest
  });
  assert.equal(releaseReplay.status,200);
  assert.equal(releaseReplay.data.seatReleaseEventId,released.data.seatReleaseEventId);
  assert.equal(releaseReplay.data.alreadyExists,true);
  denied(await call(administrator,releaseSeat,{
    p_offering:offering,p_admission_event:winnerAdmissionId,p_request:randomUUID()
  }),"conflicting duplicate release");
  denied(await call(administrator,admit,{
    p_offering:offering,p_teacher_offer:teacherOffer,
    p_learner_offer:winner.learnerOfferId,p_request:winnerRequest
  }),"original admission replay cannot restore withdrawn access");
  const deliberateAdmission=await call(administrator,admit,{
    p_offering:offering,p_teacher_offer:teacherOffer,
    p_learner_offer:loser.learnerOfferId,p_request:randomUUID()
  });
  assert.equal(deliberateAdmission.status,200,"later admission is a separate deliberate operation");
  const finalCapacity=await call(administrator,readCapacity,{p_offering:offering});
  assert.equal(finalCapacity.status,200);
  assert.equal(finalCapacity.data.occupancyStatus,"known");
  assert.equal(finalCapacity.data.occupiedLearners,20);
  assert.equal(finalCapacity.data.remainingPlaces,0);

  const events=await readHistory([offering,otherOffering]);
  const admittedIdsFinal=events.admissions.filter(e=>e.offering_id===offering)
    .map(e=>e.admission_event_id).sort();
  assert.deepEqual(admittedIdsFinal,[...admittedIdsBefore,deliberateAdmission.data.admissionEventId].sort());
  assert.equal(events.admissions.filter(e=>e.offering_id===offering).length,21);
  assert.equal(events.admissions.filter(e=>e.offering_id===otherOffering).length,1);
  assert.equal(events.capacity.filter(e=>e.offering_id===offering).length,3);
  assert.equal(events.capacity.filter(e=>e.offering_id===otherOffering).length,1);
  assert.equal(events.releases.filter(e=>e.offering_id===offering).length,1);
  await assertHistoryMutationDenied(events.admissions[0].admission_event_id);
  await assertHistoryMutationDenied(events.capacity[0].capacity_event_id);
  await assertHistoryMutationDenied(events.releases[0].seat_release_event_id);
  return {offeringCapacity:20,admittedBeforeWithdrawal:20,competingFinalPlace:true,
    explicitSeatRelease:true,laterAdmissionIsSeparate:true,oldReplayDenied:true,
    unauthorizedDenied:true,offeringIsolation:true,historicalCustody:true};
}
