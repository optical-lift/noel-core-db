import assert from "node:assert/strict";
import {verifyOfferingCapacity} from "./signed_capacity_probe.mjs";

const uuid=n=>`00000000-0000-4000-8000-${String(n).padStart(12,"0")}`;
const actor=n=>({sub:`auth-${n}`,accessToken:`signed-session-${n}`,personId:uuid(n)});

export function strictFixture(raceWinner, fault=null, edition={}){
  const manager=actor(1),administrator=actor(2),teacher=actor(3),outsider=actor(4),author=actor(6);
  const learners=Array.from({length:21},(_,i)=>({actor:actor(10+i),learnerOfferId:uuid(100+i),teacherOfferId:uuid(300),institutionAdmissionId:uuid(1100+i),accepted:true}));
  const otherParticipant={actor:actor(40),learnerOfferId:uuid(401),teacherOfferId:uuid(402),accepted:true,invitationId:uuid(403)};
  const offering=uuid(500),otherOffering=uuid(501),teacherOffer=uuid(300),otherTeacherOffer=uuid(402);
  const baseLearnerOffer=uuid(405);
  const snapshot=edition.snapshotId??uuid(603);
  const sealedBody="## Question {#titus-activity:00000000-0000-4000-8000-000000000602}\n\nWhat did you observe?";
  const sealedClasses=Array.from({length:12},(_,i)=>({unitId:uuid(600+i),revisionId:uuid(620+i),
    activityId:uuid(640+i),snapshotId:snapshot,body:i===0?sealedBody:sealedBody.replace("What did you observe?",`What did you observe in Class ${i+1}?`)}));
  const courseVersionId=edition.courseVersionId??uuid(604);
  const {unitId:unit,revisionId:revision,activityId:activity}=sealedClasses[0];
  const expectedSessions=Array.from({length:15},(_,i)=>{
    const item=sealedClasses[i%sealedClasses.length];
    return {occurrenceId:uuid(700+i),sessionNumber:i+1,deliveryKind:"recorded",
      unitId:item.unitId,unitRevisionId:item.revisionId,snapshotId:snapshot};
  });
  const invitationByPerson=new Map();
  const invitationById=new Map();
  const invitationByOffer=new Map();
  const issuedByOffer=new Map();
  for(const p of learners){
    const i=learners.indexOf(p);
    const historical={invitationId:uuid(800+i),snapshotId:snapshot,courseVersionId,
      answerRevisionId:uuid(900+i),submissionId:uuid(1000+i),p_invitation:uuid(800+i),
      p_unit:unit,p_snapshot:snapshot,p_unit_revision:revision,p_activity:activity,learnerOfferId:p.learnerOfferId,
      personId:p.actor.personId,decisions:new Map(sealedClasses.map(x=>[x.unitId,{unitId:x.unitId,snapshotId:snapshot,
        courseVersionId,eventSequence:100+i*12+sealedClasses.indexOf(x)}]))};
    invitationByPerson.set(p.actor.personId,historical);
    invitationById.set(historical.invitationId,historical);
    invitationByOffer.set(p.learnerOfferId,historical);
    issuedByOffer.set(p.learnerOfferId,new Set(sealedClasses.map(x=>x.unitId)));
  }
  otherParticipant.invitationId=uuid(403);
  const otherInvitation={invitationId:otherParticipant.invitationId,personId:otherParticipant.actor.personId,
    learnerOfferId:otherParticipant.learnerOfferId,snapshotId:snapshot,courseVersionId,
    decisions:new Map(sealedClasses.map((x,i)=>[x.unitId,{unitId:x.unitId,snapshotId:snapshot,courseVersionId,eventSequence:500+i}]))};
  invitationById.set(otherParticipant.invitationId,otherInvitation);
  invitationByOffer.set(otherParticipant.learnerOfferId,otherInvitation);
  const baseInvitation={invitationId:uuid(404),personId:otherParticipant.actor.personId,
    learnerOfferId:baseLearnerOffer,snapshotId:snapshot,courseVersionId,
    decisions:new Map(sealedClasses.map((x,i)=>[x.unitId,{unitId:x.unitId,snapshotId:snapshot,
      courseVersionId,eventSequence:700+i}]))};
  invitationByOffer.set(baseLearnerOffer,baseInvitation);
  invitationById.set(baseInvitation.invitationId,baseInvitation);
  issuedByOffer.set(otherParticipant.learnerOfferId,new Set(sealedClasses.map(x=>x.unitId)));
  issuedByOffer.set(baseLearnerOffer,new Set(sealedClasses.map(x=>x.unitId)));
  const submissionOwners=new Map(learners.map(p=>[invitationByPerson.get(p.actor.personId).submissionId,p]));
  const admissions=[],releases=[],capacityEvents=[],requestEvents=new Map(),releaseRequests=new Map();
  const capacityByOffering=new Map([[offering,null],[otherOffering,null]]);
  const capacityRequestByOffering=new Map();
  const current=new Map(learners.map(p=>[p.learnerOfferId,true]));current.set(otherParticipant.learnerOfferId,true);
  const participationByOffer=new Map(learners.map(p=>[p.learnerOfferId,{...p,offering}]));
  participationByOffer.set(otherParticipant.learnerOfferId,{...otherParticipant,offering:otherOffering});
  participationByOffer.set(baseLearnerOffer,{...otherParticipant,learnerOfferId:baseLearnerOffer,offering});
  current.set(baseLearnerOffer,true);
  const submissions=new Map();
  const reviewed=new Set();
  const personalInvitations=new Map(),personalAnswers=new Map(),personalSubmissions=new Map();
  const rpcTrace=[];
  let freshParticipationOfferId=null;
  const accountCurrent=new Map([...learners.map(p=>[p.actor.sub,true]),[otherParticipant.actor.sub,true]]);
  const appointmentCurrent=new Map([[offering,true],[otherOffering,true]]);
  const deliveryRightCurrent=new Map([[uuid(508),true],[uuid(509),true]]);
  let calendarActive=true;
  const boundOccurrences=new Set();
  let accountSequence=0,submissionSequence=0;
  const accountInvites=new Map();
  let occupiedOther=0,answerSequence=0,issueSequence=0;
  const issueRequests=new Map();
  const issueEvents=[];
  const matchingAdmission=(offer,offeringId)=>admissions.find(a=>a.offering===offeringId&&a.offer===offer&&!a.released);
  const forbidden=(code)=>({status:code==="42501"?403:code==="23505"?409:400,data:{code}});
  const ok=data=>({status:200,data});
  const unknown=async(actor,name,args)=>{
    assert(actor?.sub&&actor?.accessToken&&actor?.personId,"actual signed actor object required");
    rpcTrace.push({actor:actor.sub,name,args});
    const main=participationByOffer.get(args.p_learner_offer??args.p_learner_offer_id);
    const other=args.p_learner_offer===otherParticipant.learnerOfferId;
    if(name==="shared_teaching_institution_offering_capacity_read_self_api_v1"){
      if(actor.sub!==administrator.sub)return forbidden("42501");
      const rightId=args.p_offering===otherOffering?uuid(509):uuid(508);
      if(!deliveryRightCurrent.get(rightId))return forbidden("42501");
      const cap=capacityByOffering.get(args.p_offering);
      const count=args.p_offering===offering?admissions.filter(a=>a.offering===offering&&!a.released).length:occupiedOther;
      return ok({offeringId:args.p_offering,learnerCapacity:cap,occupiedLearners:count,
        remainingPlaces:cap===null?null:cap-count,occupancyStatus:"known"});
    }
    if(name==="titus_institution_account_invite_self_api_v1"){
      if(actor.sub!==manager.sub)return forbidden("42501");
      const recipient=[...learners,otherParticipant].find(x=>x.actor.personId===args.p_recipient_person_id);
      if(!recipient)return forbidden("42501");
      const invitationId=uuid(1800+(++accountSequence));accountInvites.set(invitationId,recipient);
      return ok({invitationId});
    }
    if(name==="titus_institution_account_accept_self_api_v1"){
      const invitation=accountInvites.get(args.p_invitation_id);
      if(!invitation||invitation.actor.sub!==actor.sub)return forbidden("42501");
      accountCurrent.set(actor.sub,true);return ok({admissionId:invitation.institutionAdmissionId??uuid(1900+accountSequence)});
    }
    if(name==="titus_account_context_check_self_api_v1"){
      return ok({context:{personId:actor.personId}});
    }
    if(name==="shared_teaching_private_study_invite_self_api_v1"){
      if(actor.sub!==author.sub||args.p_learner_person_entity_id!==otherParticipant.actor.personId)return forbidden("42501");
      const invitationId=uuid(2200+personalInvitations.size);
      const item={invitationId,personId:otherParticipant.actor.personId,unitId:unit,personal:true,body:sealedBody};
      personalInvitations.set(invitationId,{...item,accepted:false,allowed:false});invitationById.set(invitationId,item);
      return ok({invitationId});
    }
    if(name==="shared_teaching_private_study_offer_read_self_api_v1"){
      const item=personalInvitations.get(args.p_invitation_id);
      if(!item||actor.sub!==otherParticipant.actor.sub)return forbidden("42501");
      return ok({state:"offered"});
    }
    if(name==="shared_teaching_private_study_respond_self_api_v1"){
      const item=personalInvitations.get(args.p_invitation_id);
      if(!item||actor.sub!==otherParticipant.actor.sub||args.p_decision!=="accept")return forbidden("42501");
      item.accepted=true;return ok({decision:"accept"});
    }
    if(name==="shared_teaching_private_study_unit_decide_self_api_v1"){
      const item=personalInvitations.get(args.p_invitation_id);
      if(!item||actor.sub!==author.sub||args.p_unit_id!==unit||args.p_decision!=="allow")return forbidden("42501");
      item.allowed=true;return ok({});
    }
    if(name==="shared_teaching_private_study_index_self_api_v1"){
      const item=personalInvitations.get(args.p_invitation_id);
      if(!item||actor.sub!==otherParticipant.actor.sub||!item.accepted||!item.allowed)return forbidden("42501");
      return ok({units:[{unitId:unit}]});
    }
    if(name==="shared_teaching_institution_participation_self_api_v1"&&args.p_action==="offer"){
      if(actor.sub!==teacher.sub)return forbidden("42501");
      const participant=learners.find(p=>p.actor.personId===args.p_person);
      if(!participant)return forbidden("42501");
      participationByOffer.set(args.p_request,{...participant,learnerOfferId:args.p_request,offering});
      if(participant.actor.personId===learners[19+raceWinner].actor.personId)freshParticipationOfferId=args.p_request;
      current.set(args.p_request,false);issuedByOffer.set(args.p_request,new Set());
      return ok({});
    }
    if(name==="shared_teaching_institution_participation_self_api_v1"&&args.p_action==="accept"){
      const participant=participationByOffer.get(args.p_offer);
      if(!participant||participant.actor.sub!==actor.sub||args.p_explicit_consent!==true)return forbidden("42501");
      current.set(args.p_offer,true);accountCurrent.set(actor.sub,true);return ok({});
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
      if(!targetOffering||!relation||relation.offering!==targetOffering||
         args.p_teacher_offer!==(targetOffering===offering?teacherOffer:otherTeacherOffer))return forbidden("42501");
      if(!current.get(args.p_learner_offer))return forbidden("42501");
      if(targetOffering===offering&&admissions.filter(a=>a.offering===offering&&!a.released).length===19){
        const contenderIndex=learners.findIndex(p=>p.actor.personId===relation.actor.personId)-19;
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
      const targetOffering=args.p_offering===offering?offering:args.p_offering===otherOffering?otherOffering:null;
      const expectedTeacher=targetOffering===offering?teacherOffer:otherTeacherOffer;
      if(actor.sub!==teacher.sub||!targetOffering||!main||main.offering!==targetOffering||
         args.p_teacher_offer!==expectedTeacher||!current.get(args.p_learner_offer)||
         (capacityByOffering.get(targetOffering)!==null&&!matchingAdmission(args.p_learner_offer,targetOffering)))return forbidden("42501");
      const sealed=sealedClasses.find(x=>x.unitId===args.p_unit);
      if(!sealed)return forbidden("42501");
      const prior=issueRequests.get(args.p_request);
      if(prior){
        if(prior.offer!==args.p_learner_offer||prior.unit!==args.p_unit)return forbidden("23505");
        return ok({...prior.result});
      }
      issueSequence++;
      let invitation=invitationByOffer.get(args.p_learner_offer);
      if(!invitation||fault==="per-class-invitations"&&args.p_learner_offer===freshParticipationOfferId){
        const invitationId=fault==="renewed-inherits-old"&&main.actor.personId===learners[19+raceWinner].actor.personId
          ?invitationByPerson.get(main.actor.personId).invitationId:uuid(1700+issueSequence);
        invitation={invitationId,snapshotId:sealed.snapshotId,courseVersionId,learnerOfferId:args.p_learner_offer,
          personId:main.actor.personId,decisions:new Map()};
        invitationByOffer.set(args.p_learner_offer,invitation);
        invitationById.set(invitationId,invitation);
      }
      const eventSequence=fault==="duplicate-event-sequence"&&args.p_learner_offer===freshParticipationOfferId
        ?77:issueSequence;
      const unitId=fault==="missing-unit-identity"&&args.p_unit===sealedClasses[1].unitId?undefined:sealed.unitId;
      const result={invitationId:invitation.invitationId,snapshotId:fault==="incorrect-snapshot"?uuid(9991):sealed.snapshotId,
        courseVersionId:fault==="incorrect-course-version"?uuid(9992):courseVersionId,unitId,
        eventSequence};
      invitation.decisions.set(sealed.unitId,{unitId:sealed.unitId,snapshotId:sealed.snapshotId,courseVersionId,eventSequence});
      issueEvents.push({requestId:args.p_request,learnerOfferId:args.p_learner_offer,
        invitationId:invitation.invitationId,unitId:sealed.unitId,eventSequence});
      if(targetOffering===otherOffering&&args.p_unit===unit)otherParticipant.invitationId=invitation.invitationId;
      if(!issuedByOffer.has(args.p_learner_offer))issuedByOffer.set(args.p_learner_offer,new Set());
      issuedByOffer.get(args.p_learner_offer).add(sealed.unitId);
      issueRequests.set(args.p_request,{offer:args.p_learner_offer,unit:args.p_unit,result});
      return ok({...result});
    }
    if(name==="shared_teaching_scheduled_class_discovery_self_api_v1"){
      const rightId=args.p_offering_id===otherOffering?uuid(509):uuid(508);
      if(!deliveryRightCurrent.get(rightId)||!accountCurrent.get(actor.sub))return forbidden("42501");
      if(actor.sub===otherParticipant.actor.sub&&args.p_offering_id===otherOffering){
        if(!appointmentCurrent.get(otherOffering)||!current.get(otherParticipant.learnerOfferId)||
           (capacityByOffering.get(otherOffering)!==null&&!matchingAdmission(otherParticipant.learnerOfferId,otherOffering))||
           (issuedByOffer.get(otherParticipant.learnerOfferId)?.size??0)!==12)return forbidden("42501");
        const invitationId=invitationByOffer.get(otherParticipant.learnerOfferId)?.invitationId;
        const sessions=(calendarActive?expectedSessions:expectedSessions.slice(1)).map(x=>({...x,invitationId}));
        if(fault==="wrong-schedule-invitation")sessions[0].invitationId=uuid(9993);
        return ok({sessions});
      }
      const learner=participationByOffer.get(args.p_learner_offer_id);
      if(!learner||args.p_offering_id!==offering||args.p_teacher_offer_id!==teacherOffer||
         actor.sub!==learner.actor.sub||!current.get(learner.learnerOfferId)||
         (issuedByOffer.get(learner.learnerOfferId)?.size??0)!==12||
         (capacityByOffering.get(offering)!==null&&!matchingAdmission(learner.learnerOfferId,offering))||!appointmentCurrent.get(offering))return forbidden("42501");
      const invitationId=invitationByOffer.get(learner.learnerOfferId)?.invitationId;
      const sessions=(calendarActive?expectedSessions:expectedSessions.slice(1)).map(x=>({...x,invitationId}));
      if(fault==="wrong-schedule-invitation"&&learner.learnerOfferId===freshParticipationOfferId)sessions[0].invitationId=uuid(9993);
      return ok({sessions});
    }
    if(name==="shared_teaching_private_study_sealed_unit_read_self_api_v1"){
      const rightId=participationByOffer.get(invitationById.get(args.p_invitation_id)?.learnerOfferId)?.offering===otherOffering?uuid(509):uuid(508);
      if(!deliveryRightCurrent.get(rightId)||!accountCurrent.get(actor.sub))return forbidden("42501");
      const found=invitationById.get(args.p_invitation_id);
      const person=found&&[...learners,otherParticipant].find(x=>x.actor.personId===found.personId);
      if(found?.personal&&person&&actor.sub===person.actor.sub&&args.p_unit_id===found.unitId&&
         personalInvitations.get(found.invitationId)?.accepted&&personalInvitations.get(found.invitationId)?.allowed)
        return ok({unit:{text:found.body}});
      const targetOffering=found?.learnerOfferId===otherParticipant.learnerOfferId?otherOffering:offering;
      const decision=found?.decisions?.get(args.p_unit_id);
      const sealed=sealedClasses.find(x=>x.unitId===args.p_unit_id);
      if(fault==="unissued-unit-readable"&&found&&person&&actor.sub===person.actor.sub&&sealed)
        return ok({unit:{text:sealed.body}});
      if(!person||actor.sub!==person.actor.sub||!decision||!sealed||
         !current.get(found.learnerOfferId)||
         (capacityByOffering.get(targetOffering)!==null&&!matchingAdmission(found.learnerOfferId,targetOffering))||
         !appointmentCurrent.get(targetOffering))return forbidden("42501");
      return ok({unit:{text:sealed.body}});
    }
    if(name==="shared_teaching_private_study_answer_save_self_api_v1"){
      const personal=personalInvitations.get(args.p_invitation);
      if(personal&&actor.sub===otherParticipant.actor.sub&&personal.accepted&&personal.allowed&&
         args.p_unit===unit&&args.p_activity===activity){
        const revisionId=uuid(2300+personalAnswers.size);personalAnswers.set(revisionId,{actor,text:args.p_text,invitation:args.p_invitation});
        return ok({answerRevisionId:revisionId,revisionNumber:args.p_expected_revision+1});
      }
      const learner=[...participationByOffer.values()].find(x=>x.actor.sub===actor.sub&&x.offering===offering&&
        current.get(x.learnerOfferId)&&(capacityByOffering.get(offering)===null||matchingAdmission(x.learnerOfferId,offering)));
      if(!learner||args.p_unit!==unit||args.p_activity!==activity||
         !current.get(learner.learnerOfferId)||
         (capacityByOffering.get(offering)!==null&&!matchingAdmission(learner.learnerOfferId,offering)))return forbidden("42501");
      answerSequence++;const id=uuid(1400+answerSequence);submissions.set(id,{actor,revision:id,text:args.p_text,person:actor.personId,submitted:false});
      return ok({answerRevisionId:id,revisionNumber:args.p_expected_revision+1});
    }
    if(name==="shared_teaching_private_study_answer_read_self_api_v1"){
      const personal=personalInvitations.get(args.p_invitation);
      if(personal&&actor.sub===otherParticipant.actor.sub&&personal.accepted&&personal.allowed){
        const answer=[...personalAnswers.values()].reverse().find(x=>x.actor.sub===actor.sub);
        return ok({text:answer?.text??null});
      }
      const learner=[...participationByOffer.values()].find(x=>x.actor.sub===actor.sub&&x.offering===offering&&
        current.get(x.learnerOfferId)&&matchingAdmission(x.learnerOfferId,offering));
      if(!learner||!current.get(learner.learnerOfferId)||!matchingAdmission(learner.learnerOfferId,offering))return forbidden("42501");
      const answer=[...submissions.values()].reverse().find(x=>x.actor.sub===actor.sub);
      return ok({text:answer?.text??null});
    }
    if(name==="shared_teaching_private_answer_submit_self_api_v1"){
      const personal=personalAnswers.get(args.p_answer_revision_id);
      if(personal&&actor.sub===otherParticipant.actor.sub){
        const submissionId=uuid(2400+personalSubmissions.size);personalSubmissions.set(submissionId,{...personal,submissionId,reviewed:false,feedback:null});
        return ok({submissionId});
      }
      const learner=[...participationByOffer.values()].find(x=>x.actor.sub===actor.sub&&x.offering===offering&&
        current.get(x.learnerOfferId)&&(capacityByOffering.get(offering)===null||matchingAdmission(x.learnerOfferId,offering)));
      if(!learner||!current.get(learner.learnerOfferId)||
         (capacityByOffering.get(offering)!==null&&!matchingAdmission(learner.learnerOfferId,offering)))return forbidden("42501");
      const submission=[...submissions.values()].find(x=>x.revision===args.p_answer_revision_id);
      if(!submission)return forbidden("42501");
      submission.submitted=true;submission.submissionId=uuid(2000+(++submissionSequence));
      submissionOwners.set(submission.submissionId,learner);
      return ok({submissionId:submission.submissionId});
    }
    if(name==="shared_teaching_institution_review_inbox_self_api_v1"){
      if(actor.sub!==teacher.sub||args.p_offering!==offering||args.p_teacher_offer!==teacherOffer)return forbidden("42501");
      const rows=[...submissions.values()].filter(s=>s.submitted).sort((a,b)=>b.submissionId.localeCompare(a.submissionId))
        .map(s=>({answerRevisionId:s.revision,submissionId:s.submissionId}));
      rows.push({answerRevisionId:uuid(1998),submissionId:uuid(1999)}); // inherited baseline fixture row
      let start=0;
      if(args.p_before){const index=rows.findIndex(x=>x.submissionId===args.p_before);if(index<0)return forbidden("42501");start=index+1;}
      const items=rows.slice(start,start+20);
      return ok({items,more:start+20<rows.length});
    }
    if(name==="shared_teaching_offering_class_occurrence_bind_self_api_v1"){
      if(actor.sub!==manager.sub||args.p_offering_id!==otherOffering||!calendarActive||
         args.p_ledger_id!==uuid(700)||args.p_snapshot_id!==snapshot)return forbidden("42501");
      const session=expectedSessions.find(x=>x.occurrenceId===args.p_occurrence_id);
      if(!session||args.p_session_number!==session.sessionNumber||args.p_delivery_kind!==session.deliveryKind||
         args.p_unit_id!==session.unitId||args.p_unit_revision_id!==session.unitRevisionId)return forbidden("42501");
      boundOccurrences.add(args.p_occurrence_id);
      return ok({offeringId:otherOffering,occurrenceId:args.p_occurrence_id});
    }
    if(name==="shared_teaching_private_answer_submission_read_self_api_v1"||
       name==="shared_teaching_private_answer_question_context_self_api_v1"){
      const personal=personalSubmissions.get(args.p_submission_id);
      if(personal){
        if(args.p_mode==="learner"&&actor.sub===otherParticipant.actor.sub)
          return ok({feedback:{text:personal.feedback}});
        if(actor.sub!==author.sub)return forbidden("42501");
        if(name.endsWith("question_context_self_api_v1"))return ok({activityId:activity,prompt:personal.reviewed?"What did you observe?":null});
        return ok({text:personal.reviewed?personal.text:null});
      }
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
      const personal=personalSubmissions.get(args.p_submission_id);
      if(personal){
        if(actor.sub!==author.sub)return forbidden("42501");
        if(args.p_action==="accept_review")personal.reviewed=true;
        if(args.p_action==="feedback")personal.feedback=args.p_feedback;
        return ok({});
      }
      const owner=submissionOwners.get(args.p_submission_id);
      if(actor.sub!==teacher.sub||!owner||!current.get(owner.learnerOfferId)||!matchingAdmission(owner.learnerOfferId,offering))return forbidden("42501");
      if(args.p_action==="accept_review")reviewed.add(args.p_submission_id);
      return ok({});
    }
    if(name==="shared_teaching_private_study_delivery_self_api_v1"){
      if(actor.sub!==author.sub)return forbidden("42501");
      return ok({invitations:[...personalInvitations.values()].map(x=>({invitationId:x.invitationId}))});
    }
    if(name==="shared_teaching_institution_participation_self_api_v1"){
      if(args.p_action==="offer"){
        if(actor.sub!==teacher.sub)return forbidden("42501");
        const participant=learners.find(p=>p.actor.personId===args.p_person);
        if(!participant)return forbidden("42501");
        participationByOffer.set(args.p_request,{...participant,learnerOfferId:args.p_request,offering});
        if(participant.actor.personId===learners[19+raceWinner].actor.personId)freshParticipationOfferId=args.p_request;
        current.set(args.p_request,false);issuedByOffer.set(args.p_request,new Set());return ok({});
      }
      if(args.p_action==="withdraw"&&args.p_role==="teacher"&&actor.sub===teacher.sub&&args.p_offer===teacherOffer){
        appointmentCurrent.set(offering,false);return ok({});
      }
      const participant=learners.find(p=>p.actor.sub===actor.sub);
      if(!participant)return forbidden("42501");
      if(args.p_action==="accept"&&participationByOffer.has(args.p_offer)){
        current.set(args.p_offer,true);return ok({});
      }
      const relationship=participationByOffer.get(args.p_offer);
      if(!relationship||relationship.actor.sub!==actor.sub||args.p_action!=="withdraw")return forbidden("42501");
      current.set(args.p_offer,false);return ok({});
    }
    if(name==="titus_institution_account_withdraw_self_api_v1"){
      const participant=learners.find(p=>p.actor.sub===actor.sub);
      if(!participant||participant.institutionAdmissionId!==args.p_admission_id)return forbidden("42501");
      accountCurrent.set(actor.sub,false);return ok({ended:true});
    }
    if(name==="shared_teaching_institution_delivery_right_decide_self_api_v1"){
      if(actor.sub!==author.sub||args.p_agreement_id!==uuid(509)||args.p_decision!=="revoke")return forbidden("42501");
      deliveryRightCurrent.set(args.p_agreement_id,false);return ok({});
    }
    if(name==="shared_teaching_institution_offering_seat_release_self_api_v1"){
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
  const fixture={manager,administrator,teacher,author,outsider,deliveryRightId:uuid(509)};
  const history=()=>({
    admissions:admissions.map(a=>({admission_event_id:a.admission_event_id,offering_id:a.offering,learner_person_id:a.learner_person_id})),
    capacity:capacityEvents.map(e=>({capacity_event_id:e.capacityEventId,offering_id:e.offering_id})),
    releases:releases.map(e=>({seat_release_event_id:e.seatReleaseEventId,admission_event_id:e.admission_event_id,offering_id:e.offering_id}))
  });
  const verify=(rpc=unknown)=>verifyOfferingCapacity({rpc,fixture,offering,teacherOffer,participants:learners,
    otherOffering,otherTeacherOffer,otherParticipant,sealedUnit:unit,sealedClasses,
    courseVersionId,expectedSnapshotId:snapshot,
    sealedClass:{revisionId:revision,activityId:activity,body:sealedBody},
    expectedSessions,existingInvitationForLearner:async person=>invitationByPerson.get(person),
    readHistory:async()=>history(),assertHistoryMutationDenied:async()=>{},
    verifyPersonalTeachingCompatibility:async()=>{}});
  return {verify,unknown,raceWinner,admissions,learners,rpcTrace,manager,administrator,teacher,author,outsider,
    otherParticipant,offering,otherOffering,teacherOffer,otherTeacherOffer,baseLearnerOffer,sealedClasses,
    expectedSessions,history,accountCurrent,appointmentCurrent,issuedByOffer,invitationById,invitationByOffer,
    participationByOffer,issueEvents,boundOccurrences,
    get calendarActive(){return calendarActive;},set calendarActive(value){calendarActive=value;},
    deliveryRightCurrent,
    get freshParticipationOfferId(){return freshParticipationOfferId;}};
}

