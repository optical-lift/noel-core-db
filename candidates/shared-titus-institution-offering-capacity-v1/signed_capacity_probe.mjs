// Fictional signed acceptance preparation for the held Offering capacity candidate.
// Requires genuine local Supabase sessions for the administrator and 22 distinct learners.
// No synthetic JWT claims or simulated actor identity is permitted.
import assert from "node:assert/strict";
import {randomUUID} from "node:crypto";

const setCapacity="shared_teaching_institution_offering_capacity_set_self_api_v1";
const readCapacity="shared_teaching_institution_offering_capacity_read_self_api_v1";
const admit="shared_teaching_institution_participant_admit_self_api_v1";
const releaseSeat="shared_teaching_institution_offering_seat_release_self_api_v1";

function assertDistinctSignedActors(actors,label){
  assert(actors.length>0,label+" required");
  assert(actors.every(a=>a?.sub&&a?.accessToken&&a?.personId),label+" must be genuinely signed in");
  assert.equal(new Set(actors.map(a=>a.sub)).size,actors.length,label+" auth users must be distinct");
  assert.equal(new Set(actors.map(a=>a.personId)).size,actors.length,label+" canonical People must be distinct");
}
function denied(result,label,{status,code}){
  assert.equal(result.status,status,label+" must return the operation-specific PostgREST status");
  assert.equal(result.data?.code,code,label+" must return the exact PostgreSQL SQLSTATE");
}

export async function verifyOfferingCapacity({
  rpc,fixture,offering,teacherOffer,participants,otherOffering,otherTeacherOffer,
  otherParticipant,sealedUnit,sealedClass,sealedClasses,courseVersionId,expectedSnapshotId,expectedSessions,existingInvitationForLearner,
  readHistory,assertHistoryMutationDenied,verifyPersonalTeachingCompatibility
}){
  const {manager,administrator,teacher,outsider}=fixture;
  assertDistinctSignedActors([manager,administrator,teacher,fixture.author,outsider,otherParticipant.actor,
    ...participants.map(x=>x.actor)],"all privileged and learner fixture actors");
  assert(administrator?.accessToken&&administrator?.personId,"actual signed administrator required");
  assert(teacher?.accessToken&&teacher?.personId,"actual signed teacher required");
  assertDistinctSignedActors(participants.map(x=>x.actor),"21 independently signed learner actors required");
  assert.equal(participants.length,21,"exactly 21 fixture learners exercise the cap boundary");
  assert(participants.every(x=>x.accepted===true&&x.learnerOfferId&&x.teacherOfferId===teacherOffer),
    "each Offering learner offer must be currently accepted by that named learner");
  assert(sealedUnit&&sealedClass?.revisionId&&sealedClass?.activityId&&sealedClass?.body,
    "exact fictional sealed Class and answer activity required for entitlement checks");
  assert(Array.isArray(sealedClasses)&&sealedClasses.length===12&&sealedClasses.every(x=>
    x?.unitId&&x?.revisionId&&x?.activityId&&x?.body),
    "all twelve exact sealed Classes are required for fresh readmission issuance");
  assert(courseVersionId&&expectedSnapshotId,"exact immutable Course version and sealed snapshot identities are required");
  assert(Array.isArray(expectedSessions)&&expectedSessions.length===15,
    "exact fifteen-occurrence scheduled Offering fixture required");
  assert.equal(new Set(expectedSessions.map(x=>x.occurrenceId)).size,15,
    "scheduled occurrence fixture must use fifteen distinct occurrence identities");
  assert.equal(typeof existingInvitationForLearner,"function",
    "pre-capacity issued invitation lookup required to test the disclosure path");
  assert.equal(typeof readHistory,"function","private disposable-clone event witness required");
  assert.equal(typeof assertHistoryMutationDenied,"function","append-only history negative required");
  assert(fixture.author?.accessToken&&fixture.deliveryRightId,"current author and exact delivery-right fixture required");

  const call=(actor,name,args)=>rpc(actor,name,args);
  const unconfigured=await call(administrator,readCapacity,{p_offering:offering});
  assert.equal(unconfigured.status,200,"unconfigured capacity remains readable");
  assert.equal(unconfigured.data.learnerCapacity,null);
  assert.equal(unconfigured.data.occupiedLearners,0);
  denied(await call(administrator,admit,{
    p_offering:offering,p_teacher_offer:teacherOffer,
    p_learner_offer:participants[0].learnerOfferId,p_request:randomUUID()
  }),"null capacity prevents admission",{status:400,code:"23514"});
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
  assert.equal(capacityReplay.data.alreadyExists,true);
  denied(await call(administrator,setCapacity,{
    p_offering:offering,p_learner_capacity:19,p_request:capacityRequest
  }),"changed capacity-setting replay",{status:409,code:"23505"});
  denied(await call(administrator,setCapacity,{
    p_offering:offering,p_learner_capacity:0,p_request:randomUUID()
  }),"zero capacity",{status:400,code:"22023"});
  denied(await call(administrator,setCapacity,{
    p_offering:offering,p_learner_capacity:-1,p_request:randomUUID()
  }),"negative capacity",{status:400,code:"22023"});
  denied(await call(teacher,setCapacity,{
    p_offering:offering,p_learner_capacity:20,p_request:randomUUID()
  }),"unauthorized capacity setting",{status:403,code:"42501"});
  denied(await call(outsider,setCapacity,{
    p_offering:offering,p_learner_capacity:20,p_request:randomUUID()
  }),"unrelated outsider cannot set Offering capacity",{status:403,code:"42501"});

  for(let i=0;i<19;i++){
    const r=await call(administrator,admit,{
      p_offering:offering,p_teacher_offer:teacherOffer,
      p_learner_offer:participants[i].learnerOfferId,p_request:randomUUID()
    });
    assert.equal(r.status,200,"admit fictional learner "+(i+1));
    assert.equal(r.data.occupiedLearners,i+1);
  }
  denied(await call(administrator,setCapacity,{
    p_offering:offering,p_learner_capacity:18,p_request:randomUUID()
  }),"capacity cannot fall below occupied places",{status:400,code:"23514"});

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
  denied(raced[loserIndex],"competing twenty-first learner",{status:400,code:"23514"});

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
  denied(alteredReplay,"same request with changed learner",{status:409,code:"23505"});
  // Consent remains available before a seat is admitted; it cannot authorize
  // the teacher to issue a sealed Class to the losing, non-admitted learner.
  const unadmittedIssue=await call(teacher,"shared_teaching_institution_unit_issue_self_api_v1",{
    p_offering:offering,p_teacher_offer:teacherOffer,
    p_learner_offer:loser.learnerOfferId,p_unit:sealedUnit,p_request:randomUUID()
  });
  denied(unadmittedIssue,"consented but non-admitted learner Class issuance",{status:403,code:"42501"});
  denied(await call(loser.actor,"shared_teaching_scheduled_class_discovery_self_api_v1",{
    p_offering_id:offering,p_teacher_offer_id:teacherOffer,p_learner_offer_id:loser.learnerOfferId
  }),"consented but non-admitted learner schedule discovery",{status:403,code:"42501"});
  const priorInvitation=await existingInvitationForLearner(loser.actor.personId);
  assert(priorInvitation?.invitationId&&priorInvitation.submissionId&&priorInvitation.answerRevisionId,
    "fixture must carry valid pre-capacity invitation, answer, and submission identities");
  denied(await call(loser.actor,"shared_teaching_private_study_sealed_unit_read_self_api_v1",{
    p_invitation_id:priorInvitation.invitationId,p_unit_id:sealedUnit
  }),"consented but non-admitted learner retrieval through an existing invitation",{status:403,code:"42501"});
  denied(await call(loser.actor,"shared_teaching_private_study_answer_save_self_api_v1",{
    p_invitation:priorInvitation.invitationId,p_unit:sealedUnit,p_snapshot:priorInvitation.snapshotId,
    p_unit_revision:sealedClass.revisionId,p_activity:sealedClass.activityId,
    p_request:randomUUID(),p_expected_revision:1,p_text:"Attempted unadmitted answer write."
  }),"consented but non-admitted learner private answer writing",{status:403,code:"42501"});
  denied(await call(loser.actor,"shared_teaching_private_answer_submit_self_api_v1",{
    p_answer_revision_id:priorInvitation.answerRevisionId,
    p_reviewer_person_id:teacher.personId,p_request_id:randomUUID()
  }),"consented but non-admitted learner answer submission",{status:403,code:"42501"});
  denied(await call(teacher,"shared_teaching_private_answer_submission_read_self_api_v1",{
    p_submission_id:priorInvitation.submissionId,p_mode:"reviewer"
  }),"teacher review cannot bypass a learner's missing Offering admission",{status:403,code:"42501"});
  denied(await call(teacher,"shared_teaching_private_answer_question_context_self_api_v1",{
    p_submission_id:priorInvitation.submissionId,p_mode:"reviewer"
  }),"question context cannot bypass a learner's missing Offering admission",{status:403,code:"42501"});
  const exactLoserRetry=await call(administrator,admit,{
    p_offering:offering,p_teacher_offer:teacherOffer,
    p_learner_offer:loser.learnerOfferId,p_request:loserRequest
  });
  denied(exactLoserRetry,"losing final-place request remains denied on exact retry",{status:400,code:"23514"});
  const overCapacity=await call(administrator,admit,{
    p_offering:offering,p_teacher_offer:teacherOffer,
    p_learner_offer:loser.learnerOfferId,p_request:randomUUID()
  });
  denied(overCapacity,"twenty-first learner after final-place race",{status:400,code:"23514"});

  const repeatIssueRequest=randomUUID();
  const repeatIssue=await call(teacher,"shared_teaching_institution_unit_issue_self_api_v1",{
    p_offering:offering,p_teacher_offer:teacherOffer,p_learner_offer:winner.learnerOfferId,
    p_unit:sealedUnit,p_request:repeatIssueRequest
  });
  assert.equal(repeatIssue.status,200,"an admitted learner's Class may be issued again through a new valid issue event");
  assert(repeatIssue.data.eventSequence>0&&repeatIssue.data.unitId===sealedUnit&&
    repeatIssue.data.courseVersionId&&repeatIssue.data.snapshotId,
    "repeat issue has exact Unit, edition, and persisted decision identities");
  const repeatedIssue=await call(teacher,"shared_teaching_institution_unit_issue_self_api_v1",{
    p_offering:offering,p_teacher_offer:teacherOffer,p_learner_offer:winner.learnerOfferId,
    p_unit:sealedUnit,p_request:repeatIssueRequest
  });
  assert.equal(repeatedIssue.status,200,"exact successful issue replay is accepted");
  assert.equal(repeatedIssue.data.invitationId,repeatIssue.data.invitationId);
  assert.equal(repeatedIssue.data.eventSequence,repeatIssue.data.eventSequence,
    "exact issuance replay returns the original decision identity");
  denied(await call(teacher,"shared_teaching_institution_unit_issue_self_api_v1",{
    p_offering:offering,p_teacher_offer:teacherOffer,p_learner_offer:winner.learnerOfferId,
    p_unit:sealedClasses[1].unitId,p_request:repeatIssueRequest
  }),"changed successful issue replay payload",{status:409,code:"23505"});
  const classRead=await call(winner.actor,"shared_teaching_private_study_sealed_unit_read_self_api_v1",{
    p_invitation_id:repeatIssue.data.invitationId,p_unit_id:sealedUnit
  });
  assert.equal(classRead.status,200,"admitted learner retrieves the exact sealed Class");
  assert.equal(classRead.data.unit.text,sealedClass.body,"Class text is the exact sealed fictional text");
  const schedule=await call(winner.actor,"shared_teaching_scheduled_class_discovery_self_api_v1",{
    p_offering_id:offering,p_teacher_offer_id:teacherOffer,p_learner_offer_id:winner.learnerOfferId
  });
  assert.equal(schedule.status,200,"admitted learner retrieves the scheduled Offering");
  const actualOccurrenceIds=schedule.data.sessions.map(x=>x.occurrenceId);
  assert.equal(actualOccurrenceIds.length,15,"schedule discovery returns fifteen sessions");
  assert.equal(new Set(actualOccurrenceIds).size,15,"schedule discovery does not duplicate a scheduled occurrence");
  assert.deepEqual([...actualOccurrenceIds].sort(),expectedSessions.map(x=>x.occurrenceId).sort(),
    "schedule discovery returns the exact expected occurrence set");
  denied(await call(winner.actor,"shared_teaching_private_study_sealed_unit_read_self_api_v1",{
    p_invitation_id:repeatIssue.data.invitationId,p_unit_id:"00000000-0000-4000-8000-000000009999"
  }),"valid invitation cannot disclose an unissued Unit",{status:403,code:"42501"});
  const answerArgs={p_invitation:repeatIssue.data.invitationId,p_unit:sealedUnit,
    p_snapshot:repeatIssue.data.snapshotId,p_unit_revision:sealedClass.revisionId,
    p_activity:sealedClass.activityId};
  const saved=await call(winner.actor,"shared_teaching_private_study_answer_save_self_api_v1",{
    ...answerArgs,p_request:randomUUID(),p_expected_revision:1,p_text:"Admitted learner's post-capacity answer."
  });
  assert.equal(saved.status,200,"admitted learner can privately save an answer");
  const answerRead=await call(winner.actor,"shared_teaching_private_study_answer_read_self_api_v1",answerArgs);
  assert.equal(answerRead.status,200);
  assert.equal(answerRead.data.text,"Admitted learner's post-capacity answer.");
  const submission=await call(winner.actor,"shared_teaching_private_answer_submit_self_api_v1",{
    p_answer_revision_id:saved.data.answerRevisionId,p_reviewer_person_id:teacher.personId,p_request_id:randomUUID()
  });
  assert.equal(submission.status,200,"admitted learner can submit the saved answer");
  const inbox=await call(teacher,"shared_teaching_institution_review_inbox_self_api_v1",{
    p_offering:offering,p_teacher_offer:teacherOffer
  });
  assert.equal(inbox.status,200,"appointed teacher can discover the admitted learner submission");
  const reviewItem=inbox.data.items.find(x=>x.answerRevisionId===saved.data.answerRevisionId);
  assert(reviewItem?.submissionId,"teacher inbox exposes the exact new submission identity");
  const reviewArgs={p_submission_id:reviewItem.submissionId,p_mode:"reviewer"};
  const reviewRead=await call(teacher,"shared_teaching_private_answer_submission_read_self_api_v1",reviewArgs);
  assert.equal(reviewRead.status,200,"appointed teacher can read the admitted submission");
  const reviewRequest={p_submission_id:reviewItem.submissionId,p_request_id:randomUUID(),p_action:"accept_review",p_feedback:null};
  assert.equal(reviewRead.data.text,null,"reviewer answer remains hidden until review is accepted");
  const pendingQuestion=await call(teacher,"shared_teaching_private_answer_question_context_self_api_v1",reviewArgs);
  assert.equal(pendingQuestion.status,200);
  assert.equal(pendingQuestion.data.prompt,null,"question prompt remains hidden until review is accepted");
  const acceptedReview=await call(teacher,"shared_teaching_private_answer_review_event_self_api_v1",reviewRequest);
  assert.equal(acceptedReview.status,200,"appointed teacher accepts review before answer disclosure");
  const disclosedReview=await call(teacher,"shared_teaching_private_answer_submission_read_self_api_v1",reviewArgs);
  assert.equal(disclosedReview.status,200);
  assert.equal(disclosedReview.data.text,"Admitted learner's post-capacity answer.");
  const question=await call(teacher,"shared_teaching_private_answer_question_context_self_api_v1",reviewArgs);
  assert.equal(question.status,200);
  assert.equal(question.data.prompt,"What did you observe?");
  const feedback="Your observation is now attached to the exact issued Class.";
  assert.equal((await call(teacher,"shared_teaching_private_answer_review_event_self_api_v1",{
    ...reviewRequest,p_request_id:randomUUID(),p_action:"feedback",p_feedback:feedback
  })).status,200,"appointed teacher records feedback");
  const learnerReview=await call(winner.actor,"shared_teaching_private_answer_submission_read_self_api_v1",{
    p_submission_id:reviewItem.submissionId,p_mode:"learner"
  });
  assert.equal(learnerReview.status,200,"admitted learner can read teacher feedback");
  assert.equal(learnerReview.data.feedback.text,feedback);

  denied(await call(teacher,admit,{
    p_offering:offering,p_teacher_offer:teacherOffer,
    p_learner_offer:participants[0].learnerOfferId,p_request:randomUUID()
  }),"teacher without institutional admission authority",{status:403,code:"42501"});

  denied(await call(administrator,admit,{
    p_offering:offering,p_teacher_offer:teacherOffer,
    p_learner_offer:otherParticipant.learnerOfferId,p_request:randomUUID()
  }),"foreign Offering learner offer",{status:403,code:"42501"});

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
  }),"seat cannot be released before the learner withdraws",{status:403,code:"42501"});

  // Learner withdrawal is a separate signed participation event. Its history
  // does not itself add or erase admission or release events.
  const withdrawal=await call(winner.actor,"shared_teaching_institution_participation_self_api_v1",{
    p_offering:offering,p_request:randomUUID(),p_action:"withdraw",p_role:"learner",
    p_person:winner.actor.personId,p_offer:winner.learnerOfferId,
    p_teacher_offer:winner.teacherOfferId,p_explicit_consent:false
  });
  assert.equal(withdrawal.status,200,"participant withdraws through existing signed consent contract");
  // Re-consent is a new relationship. It must not create a second occupied
  // place while the exact first admission remains unreleased.
  const renewedTeacherOfferId=randomUUID();
  await call(teacher,"shared_teaching_institution_participation_self_api_v1",{
    p_offering:offering,p_request:renewedTeacherOfferId,p_action:"offer",p_role:"learner",
    p_person:winner.actor.personId,p_offer:null,p_teacher_offer:teacherOffer,p_explicit_consent:false
  });
  const renewedLearnerOfferId=renewedTeacherOfferId;
  const renewedConsent=await call(winner.actor,"shared_teaching_institution_participation_self_api_v1",{
    p_offering:offering,p_request:randomUUID(),p_action:"accept",p_role:"learner",
    p_person:winner.actor.personId,p_offer:renewedTeacherOfferId,p_teacher_offer:teacherOffer,p_explicit_consent:true
  });
  assert.equal(renewedConsent.status,200,"withdrawn Person can accept a fresh exact participation offer");
  denied(await call(administrator,admit,{
    p_offering:offering,p_teacher_offer:teacherOffer,p_learner_offer:renewedLearnerOfferId,p_request:randomUUID()
  }),"same canonical Person cannot occupy a second unreleased place after fresh consent",{status:409,code:"23505"});
  const winnerPrior=await existingInvitationForLearner(winner.actor.personId);
  assert(winnerPrior?.invitationId,"withdrawn learner retains an exact historical invitation for the denial check");
  denied(await call(winner.actor,"shared_teaching_private_study_sealed_unit_read_self_api_v1",{
    p_invitation_id:winnerPrior.invitationId,p_unit_id:sealedUnit
  }),"withdrawal immediately ends current Class access",{status:403,code:"42501"});
  denied(await call(winner.actor,"shared_teaching_scheduled_class_discovery_self_api_v1",{
    p_offering_id:offering,p_teacher_offer_id:teacherOffer,p_learner_offer_id:winner.learnerOfferId
  }),"withdrawal immediately ends current schedule access",{status:403,code:"42501"});
  denied(await call(winner.actor,"shared_teaching_private_study_answer_save_self_api_v1",{
    p_invitation:winnerPrior.invitationId,p_unit:sealedUnit,p_snapshot:winnerPrior.snapshotId,
    p_unit_revision:sealedClass.revisionId,p_activity:sealedClass.activityId,
    p_request:randomUUID(),p_expected_revision:1,p_text:"Attempted post-withdrawal answer write."
  }),"withdrawal immediately ends private answer writing",{status:403,code:"42501"});
  denied(await call(winner.actor,"shared_teaching_private_answer_submit_self_api_v1",{
    p_answer_revision_id:winnerPrior.answerRevisionId,
    p_reviewer_person_id:teacher.personId,p_request_id:randomUUID()
  }),"withdrawal immediately ends answer submission",{status:403,code:"42501"});
  denied(await call(teacher,"shared_teaching_private_answer_submission_read_self_api_v1",{
    p_submission_id:winnerPrior.submissionId,p_mode:"reviewer"
  }),"withdrawal immediately ends teacher review",{status:403,code:"42501"});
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
    "teacher cannot release an Offering seat",{status:403,code:"42501"});
  denied(await call(outsider,releaseSeat,{p_offering:offering,p_admission_event:winnerAdmissionId,p_request:randomUUID()}),
    "unrelated outsider cannot release an Offering seat",{status:403,code:"42501"});
  denied(await call(administrator,releaseSeat,{
    p_offering:offering,p_admission_event:otherAdmission.data.admissionEventId,p_request:randomUUID()
  }),"cross-Offering seat release",{status:403,code:"42501"});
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
  }),"conflicting duplicate release",{status:409,code:"23505"});
  denied(await call(administrator,admit,{
    p_offering:offering,p_teacher_offer:teacherOffer,
    p_learner_offer:winner.learnerOfferId,p_request:winnerRequest
  }),"original admission replay cannot restore withdrawn access",{status:403,code:"42501"});
  const deliberateAdmission=await call(administrator,admit,{
    p_offering:offering,p_teacher_offer:teacherOffer,
    p_learner_offer:loser.learnerOfferId,p_request:randomUUID()
  });
  assert.equal(deliberateAdmission.status,200,"later admission is a separate deliberate operation");
  const capacityForReadmission=await call(administrator,setCapacity,{
    p_offering:offering,p_learner_capacity:21,p_request:randomUUID()
  });
  assert.equal(capacityForReadmission.status,200,"administrator may deliberately increase capacity for a distinct historical readmission proof");
  const readmission=await call(administrator,admit,{
    p_offering:offering,p_teacher_offer:teacherOffer,p_learner_offer:renewedLearnerOfferId,p_request:randomUUID()
  });
  assert.equal(readmission.status,200,"explicit release permits later deliberate readmission through fresh consent");
  const historicalInvitation=await existingInvitationForLearner(winner.actor.personId);
  const readmittedIssues=[];
  for(const item of sealedClasses){
    const issued=await call(teacher,"shared_teaching_institution_unit_issue_self_api_v1",{
      p_offering:offering,p_teacher_offer:teacherOffer,p_learner_offer:renewedLearnerOfferId,
      p_unit:item.unitId,p_request:randomUUID()
    });
    assert.equal(issued.status,200,"fresh readmission can receive each exact sealed Class invitation");
    assert(issued.data?.invitationId&&issued.data?.snapshotId&&issued.data?.unitId&&
      issued.data?.courseVersionId&&Number.isInteger(issued.data?.eventSequence),
      "fresh readmission issue returns exact invitation, Unit, edition and decision identities");
    assert.notEqual(issued.data.invitationId,historicalInvitation.invitationId,
      "fresh readmission must not inherit the historical invitation identity");
    assert.equal(issued.data.unitId,item.unitId,
      "fresh issue receipt identifies the exact sealed Class");
    assert.equal(issued.data.snapshotId,expectedSnapshotId,
      "fresh issue receipt retains the exact current sealed snapshot");
    assert.equal(issued.data.courseVersionId,courseVersionId,
      "fresh issue receipt retains the exact current Course version");
    readmittedIssues.push({...item,...issued.data});
  }
  assert.equal(new Set(readmittedIssues.map(x=>x.invitationId)).size,1,
    "one renewed learner offer has one exact institutional invitation");
  assert.equal(new Set(readmittedIssues.map(x=>x.unitId)).size,12,
    "the renewed invitation has twelve distinct Unit decisions");
  assert.equal(new Set(readmittedIssues.map(x=>x.eventSequence)).size,12,
    "each newly issued Unit decision has a distinct event sequence");
  const finalCapacity=await call(administrator,readCapacity,{p_offering:offering});
  assert.equal(finalCapacity.status,200);
  assert.equal(finalCapacity.data.occupancyStatus,"known");
  assert.equal(finalCapacity.data.occupiedLearners,21);
  assert.equal(finalCapacity.data.remainingPlaces,0);

  const events=await readHistory([offering,otherOffering]);
  const admittedIdsFinal=events.admissions.filter(e=>e.offering_id===offering)
    .map(e=>e.admission_event_id).sort();
  assert.deepEqual(admittedIdsFinal,[...admittedIdsBefore,deliberateAdmission.data.admissionEventId,
    readmission.data.admissionEventId].sort());
  assert.equal(events.admissions.filter(e=>e.offering_id===offering).length,22);
  assert.equal(new Set(events.admissions.filter(e=>e.offering_id===offering)
    .map(e=>e.learner_person_id)).size,21,"historical re-admission retains the same canonical Person identity");
  assert.equal(events.admissions.filter(e=>e.offering_id===otherOffering).length,1);
  assert.equal(events.capacity.filter(e=>e.offering_id===offering).length,4);
  assert.equal(events.capacity.filter(e=>e.offering_id===otherOffering).length,1);
  assert.equal(events.releases.filter(e=>e.offering_id===offering).length,1);
  await assertHistoryMutationDenied(events.admissions[0].admission_event_id);
  await assertHistoryMutationDenied(events.capacity[0].capacity_event_id);
  await assertHistoryMutationDenied(events.releases[0].seat_release_event_id);
  const positiveAuthority=async(actor,invitationId,targetOffering,targetTeacherOffer,targetLearnerOffer,label,targetClasses)=>{
    const sealed=await call(actor,"shared_teaching_private_study_sealed_unit_read_self_api_v1",{
      p_invitation_id:invitationId,p_unit_id:targetClasses?.[0]?.unitId??sealedUnit
    });
    assert.equal(sealed.status,200,label+" positive sealed-Class access");
    assert.equal(sealed.data.unit.text,sealedClass.body);
    const scheduled=await call(actor,"shared_teaching_scheduled_class_discovery_self_api_v1",{
      p_offering_id:targetOffering,p_teacher_offer_id:targetTeacherOffer,p_learner_offer_id:targetLearnerOffer
    });
    assert.equal(scheduled.status,200,label+" positive schedule access");
    assert.equal(scheduled.data.sessions.length,15);
    assert.deepEqual(scheduled.data.sessions.map(x=>x.occurrenceId).sort(),
      expectedSessions.map(x=>x.occurrenceId).sort());
  };
  const exactDenied=(result,label)=>denied(result,label,{status:403,code:"42501"});
  // Terminate institutional account admission while the renewed participation,
  // teacher appointment, delivery right and Offering admission are otherwise current.
  assert(winner.institutionAdmissionId,"exact persisted U1 admission identity required");
  for(let i=0;i<readmittedIssues.length;i++){
    const current=readmittedIssues[i];
    const sealed=await call(winner.actor,"shared_teaching_private_study_sealed_unit_read_self_api_v1",{
      p_invitation_id:current.invitationId,p_unit_id:current.unitId
    });
    assert.equal(sealed.status,200,"freshly reissued sealed Class is readable through the new invitation");
    assert.equal(sealed.data.unit.text,current.body,"freshly reissued Class returns its exact sealed text");
  }
  const renewedSchedule=await call(winner.actor,"shared_teaching_scheduled_class_discovery_self_api_v1",{
    p_offering_id:offering,p_teacher_offer_id:teacherOffer,p_learner_offer_id:renewedLearnerOfferId
  });
  assert.equal(renewedSchedule.status,200,"fresh readmission exposes the schedule after all Classes are newly issued");
  assert.equal(renewedSchedule.data.sessions.length,15,"fresh readmission discloses all fifteen occurrences");
  assert.equal(new Set(renewedSchedule.data.sessions.map(x=>x.occurrenceId)).size,15,
    "fresh schedule returns each occurrence exactly once");
  assert(renewedSchedule.data.sessions.every(x=>x.invitationId===readmittedIssues[0].invitationId),
    "every fresh scheduled occurrence uses the one exact renewed invitation");
  for(const session of renewedSchedule.data.sessions){
    const item=readmittedIssues.find(x=>x.unitId===session.unitId);
    assert(item,"each scheduled session references one of the twelve newly issued Units");
    assert.equal(session.unitRevisionId,item.revisionId,"scheduled Unit revision matches the sealed Class");
    assert.equal(session.snapshotId,expectedSnapshotId,"scheduled session uses the exact sealed snapshot");
  }
  assert.deepEqual(renewedSchedule.data.sessions.map(x=>x.occurrenceId).sort(),
    expectedSessions.map(x=>x.occurrenceId).sort());
  const accountEnd=await call(winner.actor,"titus_institution_account_withdraw_self_api_v1",{
    p_admission_id:winner.institutionAdmissionId,p_request_id:randomUUID()
  });
  assert.equal(accountEnd.status,200,"learner terminates their exact institutional account admission");
  exactDenied(await call(winner.actor,"shared_teaching_private_study_sealed_unit_read_self_api_v1",{
    p_invitation_id:readmittedIssues[0].invitationId,p_unit_id:readmittedIssues[0].unitId
  }),"institution account termination ends sealed-Class access");
  exactDenied(await call(winner.actor,"shared_teaching_scheduled_class_discovery_self_api_v1",{
    p_offering_id:offering,p_teacher_offer_id:teacherOffer,p_learner_offer_id:renewedLearnerOfferId
  }),"institution account termination ends schedule access");
  assert.equal((await call(administrator,readCapacity,{p_offering:offering})).data.occupiedLearners,21,
    "institution account termination alone does not release an Offering place");

  // End the teacher appointment only after account termination has been tested;
  // the unrelated learner's institutional account and participation stay current.
  const loserInvitationId=(await existingInvitationForLearner(loser.actor.personId)).invitationId;
  await positiveAuthority(loser.actor,loserInvitationId,offering,teacherOffer,loser.learnerOfferId,
    "teacher-appointment termination");
  const appointmentEnd=await call(teacher,"shared_teaching_institution_participation_self_api_v1",{
    p_offering:offering,p_request:randomUUID(),p_action:"withdraw",p_role:"teacher",
    p_person:teacher.personId,p_offer:teacherOffer,p_teacher_offer:null,p_explicit_consent:false
  });
  assert.equal(appointmentEnd.status,200,"teacher ends their exact current appointment");
  exactDenied(await call(loser.actor,"shared_teaching_private_study_sealed_unit_read_self_api_v1",{
    p_invitation_id:loserInvitationId,p_unit_id:sealedUnit
  }),"teacher appointment termination ends sealed-Class access");
  exactDenied(await call(loser.actor,"shared_teaching_scheduled_class_discovery_self_api_v1",{
    p_offering_id:offering,p_teacher_offer_id:teacherOffer,p_learner_offer_id:loser.learnerOfferId
  }),"teacher appointment termination ends schedule access");

  assert.equal(typeof verifyPersonalTeachingCompatibility,"function",
    "personal classroom compatibility must be exercised after capacity DDL and before right revocation");
  await verifyPersonalTeachingCompatibility();

  // The second Offering retains its own current account, consent, appointment,
  // and capacity admission while the shared delivery right is revoked last.
  assert(otherParticipant.invitationId,"exact second-Offering Class invitation required");
  await positiveAuthority(otherParticipant.actor,otherParticipant.invitationId,otherOffering,
    otherTeacherOffer,otherParticipant.learnerOfferId,"delivery-right revocation");
  const otherCapacityBeforeRevocation=await call(administrator,readCapacity,{p_offering:otherOffering});
  assert.equal(otherCapacityBeforeRevocation.status,200,"second Offering occupancy is readable before right revocation");
  assert.equal(otherCapacityBeforeRevocation.data.occupiedLearners,1,
    "second Offering has exactly one independently admitted learner before revocation");
  const eventsBeforeRightRevocation=await readHistory([offering,otherOffering]);
  const rightEnd=await call(fixture.author,"shared_teaching_institution_delivery_right_decide_self_api_v1",{
    p_agreement_id:fixture.deliveryRightId,p_decision:"revoke"
  });
  assert.equal(rightEnd.status,200,"current author revokes the exact accepted Offering delivery right");
  exactDenied(await call(otherParticipant.actor,"shared_teaching_private_study_sealed_unit_read_self_api_v1",{
    p_invitation_id:otherParticipant.invitationId,p_unit_id:sealedUnit
  }),"delivery-right revocation ends sealed-Class access with other authority current");
  exactDenied(await call(otherParticipant.actor,"shared_teaching_scheduled_class_discovery_self_api_v1",{
    p_offering_id:otherOffering,p_teacher_offer_id:otherTeacherOffer,p_learner_offer_id:otherParticipant.learnerOfferId
  }),"delivery-right revocation ends schedule access with other authority current");
  exactDenied(await call(administrator,readCapacity,{p_offering:otherOffering}),
    "revoked delivery right ends public capacity-read entitlement");
  const finalEvents=await readHistory([offering,otherOffering]);
  const orderedHistory=value=>({
    admissions:[...value.admissions].sort((a,b)=>a.admission_event_id.localeCompare(b.admission_event_id)),
    capacity:[...value.capacity].sort((a,b)=>a.capacity_event_id.localeCompare(b.capacity_event_id)),
    releases:[...value.releases].sort((a,b)=>a.seat_release_event_id.localeCompare(b.seat_release_event_id))
  });
  assert.deepEqual(orderedHistory(eventsBeforeRightRevocation),orderedHistory(events),
    "delivery-right termination begins with the exact preserved capacity history");
  assert.deepEqual(orderedHistory(finalEvents),orderedHistory(events),
    "authority termination changes neither admission, capacity nor release history");
  const unreleasedCount=(history,offeringId)=>history.admissions.filter(e=>e.offering_id===offeringId&&
    !history.releases.some(r=>r.admission_event_id===e.admission_event_id)).length;
  assert.equal(unreleasedCount(finalEvents,otherOffering),1,
    "private history witness confirms the second Offering still has one unreleased occupied place");
  assert.equal(unreleasedCount(finalEvents,offering),21,
    "private history witness confirms the main Offering still has twenty-one unreleased admissions");
  const finalMainCapacity=await call(administrator,readCapacity,{p_offering:offering});
  assert.equal(finalMainCapacity.status,200);assert.equal(finalMainCapacity.data.occupancyStatus,"known");
  assert.equal(finalMainCapacity.data.occupiedLearners,21,"final fictional Offering witness retains its exact occupied count");
  return {offeringCapacity:20,admittedBeforeWithdrawal:20,competingFinalPlace:true,
    explicitSeatRelease:true,laterAdmissionIsSeparate:true,samePersonOccupancy:true,oldReplayDenied:true,
    unauthorizedDenied:true,offeringIsolation:true,historicalCustody:true,
    institutionAccountAdmissionTermination:true,teacherAppointmentTermination:true,deliveryRightRevocation:true,
    finalRowStateWitness:true};
}
