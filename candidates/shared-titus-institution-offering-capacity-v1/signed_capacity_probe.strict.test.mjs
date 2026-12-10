import test from "node:test";
import assert from "node:assert/strict";
import {verifyOfferingCapacity} from "./signed_capacity_probe.mjs";

const uuid=n=>`00000000-0000-4000-8000-${String(n).padStart(12,"0")}`;
const actor=(n)=>({sub:`auth-${n}`,accessToken:`signed-session-${n}`,personId:uuid(n)});

function strictFixture(raceWinner){
  const manager=actor(1),administrator=actor(2),teacher=actor(3),outsider=actor(4),author=actor(6);
  const learners=Array.from({length:21},(_,i)=>({actor:actor(10+i),learnerOfferId:uuid(100+i),teacherOfferId:uuid(300),institutionAdmissionId:uuid(1100+i),accepted:true}));
  const otherParticipant={actor:actor(40),learnerOfferId:uuid(401),teacherOfferId:uuid(402),accepted:true,invitationId:uuid(403)};
  const offering=uuid(500),otherOffering=uuid(501),teacherOffer=uuid(300),otherTeacherOffer=uuid(402);
  const unit=uuid(600),revision=uuid(601),activity=uuid(602),snapshot=uuid(603);
  const expectedSessions=Array.from({length:15},(_,i)=>({occurrenceId:uuid(700+i),sessionNumber:i+1}));
  const invitationByPerson=new Map();
  for(const p of learners){
    const i=learners.indexOf(p);
    invitationByPerson.set(p.actor.personId,{invitationId:uuid(800+i),snapshotId:snapshot,
      answerRevisionId:uuid(900+i),submissionId:uuid(1000+i),p_invitation:uuid(800+i),
      p_unit:unit,p_snapshot:snapshot,p_unit_revision:revision,p_activity:activity,learnerOfferId:p.learnerOfferId});
  }
  const submissionOwners=new Map(learners.map(p=>[invitationByPerson.get(p.actor.personId).submissionId,p]));
  const admissions=[],releases=[],capacityEvents=[],requestEvents=new Map(),releaseRequests=new Map();
  const capacityByOffering=new Map([[offering,null],[otherOffering,null]]);
  const capacityRequestByOffering=new Map();
  const current=new Map(learners.map(p=>[p.learnerOfferId,true]));current.set(otherParticipant.learnerOfferId,true);
  const participationByOffer=new Map(learners.map(p=>[p.learnerOfferId,p]));
  const submissions=new Map();
  const reviewed=new Set();
  const rpcTrace=[];
  const accountCurrent=new Map([...learners.map(p=>[p.actor.sub,true]),[otherParticipant.actor.sub,true]]);
  const appointmentCurrent=new Map([[offering,true],[otherOffering,true]]);
  let deliveryRightCurrent=true;
  let occupiedOther=0,answerSequence=0,issueSequence=0;
  const matchingAdmission=(offer,offeringId)=>admissions.find(a=>a.offering===offeringId&&a.offer===offer&&!a.released);
  const forbidden=(code)=>({status:code==="42501"?403:code==="23505"?409:400,data:{code}});
  const ok=data=>({status:200,data});
  const unknown=async(actor,name,args)=>{
    assert(actor?.sub&&actor?.accessToken&&actor?.personId,"actual signed actor object required");
    rpcTrace.push({actor:actor.sub,name,args});
    const main=participationByOffer.get(args.p_learner_offer);
    const other=args.p_learner_offer===otherParticipant.learnerOfferId;
    if(name==="shared_teaching_institution_offering_capacity_read_self_api_v1"){
      const cap=capacityByOffering.get(args.p_offering);
      const count=args.p_offering===offering?admissions.filter(a=>a.offering===offering&&!a.released).length:occupiedOther;
      return ok({learnerCapacity:cap,occupiedLearners:count,remainingPlaces:cap===null?null:cap-count,occupancyStatus:"known"});
    }
    if(name==="shared_teaching_institution_offering_capacity_set_self_api_v1"){
      if(actor.sub!==administrator.sub)return forbidden("42501");
      if(args.p_learner_capacity===null||args.p_learner_capacity<1)return forbidden("22023");
      const events=capacityRequestByOffering.get(args.p_offering)??new Map();
      const prior=events.get(args.p_request);
      if(prior){if(prior.value!==args.p_learner_capacity)return forbidden("23505");return ok({...prior.result,alreadyExists:true});}
      const count=args.p_offering===offering?admissions.filter(a=>a.offering===offering&&!a.released).length:occupiedOther;
      if(args.p_learner_capacity<count)return forbidden("23514");
      capacityByOffering.set(args.p_offering,args.p_learner_capacity);
      const event={capacityEventId:uuid(1200+capacityEvents.length),offering_id:args.p_offering};
      capacityEvents.push(event);
      const result={offeringId:args.p_offering,capacityEventId:event.capacityEventId,
        learnerCapacity:args.p_learner_capacity,occupiedLearners:count,alreadyExists:false};
      events.set(args.p_request,{value:args.p_learner_capacity,result});capacityRequestByOffering.set(args.p_offering,events);
      return ok(result);
    }
    if(name==="shared_teaching_institution_participant_admit_self_api_v1"){
      if(actor.sub!==administrator.sub)return forbidden("42501");
      const targetOffering=args.p_offering===offering?offering:args.p_offering===otherOffering?otherOffering:null;
      const relation=main??(other?otherParticipant:null);
      if(!targetOffering||!relation||(targetOffering===offering&&!main)||(targetOffering===otherOffering&&!other)||
         args.p_teacher_offer!==(targetOffering===offering?teacherOffer:otherTeacherOffer))return forbidden("42501");
      if(!current.get(args.p_learner_offer))return forbidden("42501");
      if(targetOffering===offering&&admissions.filter(a=>a.offering===offering&&!a.released).length===19){
        const contenderIndex=learners.findIndex(p=>p.learnerOfferId===args.p_learner_offer)-19;
        if(contenderIndex>=0&&contenderIndex!==raceWinner)await new Promise(resolve=>setTimeout(resolve,3));
      }
      const replay=requestEvents.get(args.p_request);
      if(replay){if(replay.offer!==args.p_learner_offer||replay.offering!==targetOffering)return forbidden("23505");return ok({...replay.result,alreadyExists:true});}
      if(targetOffering===offering&&admissions.some(a=>a.offering===offering&&a.learner_person_id===relation.actor.personId&&!a.released))return forbidden("23505");
      const cap=capacityByOffering.get(targetOffering);
      if(cap===null)return forbidden("23514");
      const occupied=targetOffering===offering?admissions.filter(a=>a.offering===offering&&!a.released).length:occupiedOther;
      if(occupied>=cap)return forbidden("23514");
      const event={admission_event_id:uuid(1300+admissions.length),offering:targetOffering,
        learner_person_id:relation.actor.personId,offer:args.p_learner_offer,released:false};
      admissions.push(event);if(targetOffering===otherOffering)occupiedOther++;
      const result={admissionEventId:event.admission_event_id,learnerPersonId:event.learner_person_id,
        learnerCapacity:cap,occupiedLearners:occupied+1,alreadyExists:false};
      requestEvents.set(args.p_request,{...event,result});return ok(result);
    }
    if(name==="shared_teaching_institution_unit_issue_self_api_v1"){
      if(actor.sub!==teacher.sub||!main||args.p_offering!==offering||args.p_teacher_offer!==teacherOffer||
         !current.get(args.p_learner_offer)||!matchingAdmission(args.p_learner_offer,offering))return forbidden("42501");
      issueSequence++;
      const item={...invitationByPerson.get(main.actor.personId),invitationId:uuid(1700+issueSequence),learnerOfferId:args.p_learner_offer};
      invitationByPerson.set(main.actor.personId,item);
      return ok({...item,eventSequence:issueSequence,unitId:unit});
    }
    if(name==="shared_teaching_scheduled_class_discovery_self_api_v1"){
      if(!deliveryRightCurrent||!accountCurrent.get(actor.sub))return forbidden("42501");
      if(actor.sub===otherParticipant.actor.sub&&args.p_offering_id===otherOffering){
        if(!appointmentCurrent.get(otherOffering)||!current.get(otherParticipant.learnerOfferId)||
           !matchingAdmission(otherParticipant.learnerOfferId,otherOffering))return forbidden("42501");
        return ok({sessions:expectedSessions});
      }
      const learner=participationByOffer.get(args.p_learner_offer_id);
      if(!learner||args.p_offering_id!==offering||args.p_teacher_offer_id!==teacherOffer||
         actor.sub!==learner.actor.sub||!current.get(learner.learnerOfferId)||
         !matchingAdmission(learner.learnerOfferId,offering)||!appointmentCurrent.get(offering))return forbidden("42501");
      return ok({sessions:expectedSessions});
    }
    if(name==="shared_teaching_private_study_sealed_unit_read_self_api_v1"){
      if(!deliveryRightCurrent||!accountCurrent.get(actor.sub))return forbidden("42501");
      if(actor.sub===otherParticipant.actor.sub&&args.p_invitation_id===otherParticipant.invitationId){
        if(args.p_unit_id!==unit)return forbidden("42501");
        return appointmentCurrent.get(otherOffering)&&current.get(otherParticipant.learnerOfferId)&&
          matchingAdmission(otherParticipant.learnerOfferId,otherOffering)?
          ok({unit:{text:"## Question {#titus-activity:00000000-0000-4000-8000-000000000602}\n\nWhat did you observe?"}}):forbidden("42501");
      }
      const found=[...invitationByPerson.entries()].find(([,v])=>v.invitationId===args.p_invitation_id);
      const person=found&&learners.find(x=>x.actor.personId===found[0]);
      if(!person||actor.sub!==person.actor.sub||args.p_unit_id!==unit||
         !current.get(found[1].learnerOfferId)||!matchingAdmission(found[1].learnerOfferId,offering)||
         !appointmentCurrent.get(offering))return forbidden("42501");
      return ok({unit:{text:"## Question {#titus-activity:00000000-0000-4000-8000-000000000602}\n\nWhat did you observe?"}});
    }
    if(name==="shared_teaching_private_study_answer_save_self_api_v1"){
      const learner=learners.find(x=>x.actor.sub===actor.sub);
      if(!learner||args.p_unit!==unit||args.p_activity!==activity||
         !current.get(learner.learnerOfferId)||!matchingAdmission(learner.learnerOfferId,offering))return forbidden("42501");
      answerSequence++;const id=uuid(1400+answerSequence);submissions.set(id,{actor,revision:id,text:args.p_text,person:actor.personId});
      return ok({answerRevisionId:id,revisionNumber:args.p_expected_revision+1});
    }
    if(name==="shared_teaching_private_study_answer_read_self_api_v1"){
      const learner=learners.find(x=>x.actor.sub===actor.sub);
      if(!learner||!current.get(learner.learnerOfferId)||!matchingAdmission(learner.learnerOfferId,offering))return forbidden("42501");
      const answer=[...submissions.values()].find(x=>x.actor.sub===actor.sub);
      return ok({text:answer?.text??null});
    }
    if(name==="shared_teaching_private_answer_submit_self_api_v1"){
      const learner=learners.find(x=>x.actor.sub===actor.sub);
      if(!learner||!current.get(learner.learnerOfferId)||!matchingAdmission(learner.learnerOfferId,offering))return forbidden("42501");
      return ok({});
    }
    if(name==="shared_teaching_institution_review_inbox_self_api_v1"){
      if(actor.sub!==teacher.sub||args.p_offering!==offering||args.p_teacher_offer!==teacherOffer)return forbidden("42501");
      const revision=[...submissions.values()].find(s=>{
        const participant=learners.find(p=>p.actor.personId===s.person);
        return participant&&matchingAdmission(participant.learnerOfferId,offering)&&current.get(participant.learnerOfferId);
      })?.revision;
      if(revision){
        const submissionId=uuid(1500);
        const owner=[...submissions.values()].find(s=>s.revision===revision);
        submissionOwners.set(submissionId,learners.find(p=>p.actor.personId===owner.person));
        return ok({items:[{answerRevisionId:revision,submissionId}]});
      }
      return ok({items:[]});
    }
    if(name==="shared_teaching_private_answer_submission_read_self_api_v1"||
       name==="shared_teaching_private_answer_question_context_self_api_v1"){
      if(name==="shared_teaching_private_answer_submission_read_self_api_v1"&&args.p_mode==="learner")
        return ok({feedback:{text:"Your observation is now attached to the exact issued Class."}});
      const owner=submissionOwners.get(args.p_submission_id);
      if(!owner||!current.get(owner.learnerOfferId)||!matchingAdmission(owner.learnerOfferId,offering))return forbidden("42501");
      if(args.p_mode==="learner"&&actor.sub===owner.actor.sub)return ok({feedback:{text:"Your observation is now attached to the exact issued Class."}});
      if(actor.sub!==teacher.sub)return forbidden("42501");
      if(name.endsWith("question_context_self_api_v1"))return ok({activityId:activity,prompt:reviewed.has(args.p_submission_id)?"What did you observe?":null});
      return ok({text:reviewed.has(args.p_submission_id)?"Admitted learner's post-capacity answer.":null});
    }
    if(name==="shared_teaching_private_answer_review_event_self_api_v1"){
      const owner=submissionOwners.get(args.p_submission_id);
      if(actor.sub!==teacher.sub||!owner||!current.get(owner.learnerOfferId)||!matchingAdmission(owner.learnerOfferId,offering))return forbidden("42501");
      if(args.p_action==="accept_review")reviewed.add(args.p_submission_id);
      return ok({});
    }
    if(name==="shared_teaching_institution_participation_self_api_v1"){
      if(args.p_action==="offer"){
        if(actor.sub!==teacher.sub)return forbidden("42501");
        const participant=learners.find(p=>p.actor.personId===args.p_person);
        if(!participant)return forbidden("42501");
        participationByOffer.set(args.p_request,{...participant,learnerOfferId:args.p_request});
        current.set(args.p_request,false);return ok({});
      }
      if(args.p_action==="withdraw"&&args.p_role==="teacher"&&actor.sub===teacher.sub&&args.p_offer===teacherOffer){
        appointmentCurrent.set(offering,false);return ok({});
      }
      const participant=learners.find(p=>p.actor.sub===actor.sub);
      if(!participant)return forbidden("42501");
      if(args.p_action==="accept"&&participationByOffer.has(args.p_offer)){
        current.set(args.p_offer,true);return ok({});
      }
      if(args.p_offer!==participant.learnerOfferId||args.p_action!=="withdraw")return forbidden("42501");
      current.set(participant.learnerOfferId,false);return ok({});
    }
    if(name==="titus_institution_account_withdraw_self_api_v1"){
      const participant=learners.find(p=>p.actor.sub===actor.sub);
      if(!participant||participant.institutionAdmissionId!==args.p_admission_id)return forbidden("42501");
      accountCurrent.set(actor.sub,false);return ok({ended:true});
    }
    if(name==="shared_teaching_institution_delivery_right_decide_self_api_v1"){
      if(actor.sub!==author.sub||args.p_agreement_id!==uuid(508)||args.p_decision!=="revoke")return forbidden("42501");
      deliveryRightCurrent=false;return ok({});
    }
    if(name==="shared_teaching_institution_participant_release_seat_self_api_v1"){
      if(actor.sub!==administrator.sub)return forbidden("42501");
      const prior=releaseRequests.get(args.p_request);
      if(prior){if(prior.admission!==args.p_admission_event)return forbidden("23505");return ok({...prior.result,alreadyExists:true});}
      const event=admissions.find(a=>a.admission_event_id===args.p_admission_event&&a.offering===args.p_offering);
      if(!event)return forbidden("42501");
      if(event.released)return forbidden("23505");
      if(!current.get(event.offer)){event.released=true;const item={seatReleaseEventId:uuid(1600+releases.length),admission_event_id:event.admission_event_id,offering_id:event.offering};releases.push(item);const result={seatReleaseEventId:item.seatReleaseEventId,occupiedLearners:admissions.filter(a=>a.offering===offering&&!a.released).length,alreadyExists:false};releaseRequests.set(args.p_request,{admission:args.p_admission_event,result});return ok(result);}
      return forbidden("42501");
    }
    assert.fail(`unexpected RPC endpoint ${name}`);
  };

  // Complete the exact signed probe flow with strict endpoint and actor checks.
  const fixture={manager,administrator,teacher,author,outsider,deliveryRightId:uuid(508)};
  const history=()=>({
    admissions:admissions.map(a=>({admission_event_id:a.admission_event_id,offering_id:a.offering,learner_person_id:a.learner_person_id})),
    capacity:capacityEvents.map(e=>({capacity_event_id:e.capacityEventId,offering_id:e.offering_id})),
    releases:releases.map(e=>({seat_release_event_id:e.seatReleaseEventId,admission_event_id:e.admission_event_id,offering_id:e.offering_id}))
  });
  const verify=()=>verifyOfferingCapacity({rpc:unknown,fixture,offering,teacherOffer,participants:learners,
    otherOffering,otherTeacherOffer,otherParticipant,sealedUnit:unit,
    sealedClass:{revisionId:revision,activityId:activity,body:"## Question {#titus-activity:00000000-0000-4000-8000-000000000602}\n\nWhat did you observe?"},
    expectedSessions,existingInvitationForLearner:async person=>invitationByPerson.get(person),
    readHistory:async()=>history(),assertHistoryMutationDenied:async()=>{},
    verifyPersonalTeachingCompatibility:async()=>{}});
  return {verify,unknown,raceWinner,admissions,learners,rpcTrace};
}

for(const raceWinner of [0,1]){
  test(`strict signed RPC doubles exercise final-place winner ${raceWinner+1}`,async()=>{
    const scenario=strictFixture(raceWinner);
    await scenario.verify();
    const acceptedIndex=scenario.rpcTrace.findIndex(x=>x.name==="shared_teaching_private_answer_review_event_self_api_v1"&&x.args.p_action==="accept_review");
    const answerReadAfter=scenario.rpcTrace.findIndex((x,i)=>i>acceptedIndex&&x.name==="shared_teaching_private_answer_submission_read_self_api_v1"&&x.args.p_mode==="reviewer");
    const feedbackIndex=scenario.rpcTrace.findIndex((x,i)=>i>acceptedIndex&&x.name==="shared_teaching_private_answer_review_event_self_api_v1"&&x.args.p_action==="feedback");
    assert(acceptedIndex>0&&answerReadAfter>acceptedIndex&&feedbackIndex>answerReadAfter,
      "answer disclosure follows accept_review and precedes feedback recording");
    const nullContextIndex=scenario.rpcTrace.findIndex(x=>x.name==="shared_teaching_private_answer_question_context_self_api_v1");
    assert(nullContextIndex>=0&&nullContextIndex<acceptedIndex,"question context is checked before review acceptance");
    assert.equal(scenario.admissions[19].offer,scenario.learners[19+raceWinner].learnerOfferId,
      "strict double persisted the configured competing learner as the final-place winner");
  });
}
