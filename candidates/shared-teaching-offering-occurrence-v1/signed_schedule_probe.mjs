// Disposable-loopback signed schedule acceptance. Requires independently signed actors,
// a prepared sealed 12-Class edition, an open Offering, current teacher/learner consent,
// and a scoped institutional_schedule_operations responsibility for the scheduler.
// The caller supplies only the local fixture-state mutator used for the inactive-binding
// negative; production or hosted database URLs are rejected by the outer runner.
import assert from "node:assert/strict";
import {randomUUID} from "node:crypto";

const recurrence="upsert_ledger_recurrence_series_self_api_v1";
const materialize="materialize_ledger_recurrence_range_self_api_v1";
const calendarBind="bind_occurrence_to_ledger_calendar_self_api_v1";
const classBind="shared_teaching_offering_class_occurrence_bind_self_api_v1";
const discover="shared_teaching_scheduled_class_discovery_self_api_v1";
const readClass="shared_teaching_private_study_sealed_unit_read_self_api_v1";
const assertOk=(r,label)=>assert.equal(r.status,200,label);
const assertDenied=(r,label)=>assert([400,403,409].includes(r.status),label+" must fail closed");
const scheduleArgs=(fixture,plan,seriesStableKey)=>({
 p_ledger_id:fixture.canonicalLedgerId,p_stable_key:seriesStableKey,
 p_title:"Fictional scheduled teaching fixture",p_occurrence_type:"teaching_session",
 p_frequency:plan.frequency,p_interval_count:plan.intervalCount,p_timezone_name:plan.timezoneName,
 p_effective_start_date:plan.startDate,p_effective_end_date:plan.endDate,
 p_weekdays:plan.weekdayNumbers,p_month_ordinals:[],p_all_day:false,
 p_local_start_time:plan.localStartTime,p_local_end_time:plan.localEndTime,
 p_series_state:"active",p_external_uid:null,p_rrule_text:null,
 p_template_payload:{fixtureOnly:true,delivery:"teaching"},
 p_metadata:{fixtureOnly:true,weekdaysAndClockTimeAreNotProgrammeSelections:true}
});
export function assertQnaFixtureAnchors(scheduleFixture){
 const {sessions,qnaAnchorSessionNumbers}=scheduleFixture;
 assert(qnaAnchorSessionNumbers&&typeof qnaAnchorSessionNumbers==="object",
  "single fixture-level Q&A anchor map required");
 const byNumber=new Map(sessions.map(session=>[session.sessionNumber,session]));
 const qas=sessions.filter(session=>session.deliveryKind==="live_qa");
 const configured=Object.keys(qnaAnchorSessionNumbers).map(Number).sort((a,b)=>a-b);
 assert.equal(qas.length,3,"three configured live Q&A sessions required");
 assert.deepEqual(configured,qas.map(qa=>qa.sessionNumber).sort((a,b)=>a-b),
  "fixture Q&A anchor map covers each and only each Q&A");
 for(const qa of qas){
  const anchorSessionNumber=qnaAnchorSessionNumbers[String(qa.sessionNumber)];
  assert(Number.isInteger(anchorSessionNumber)&&anchorSessionNumber<qa.sessionNumber,
   "Q&A anchor map must identify an earlier lecture");
  const anchor=byNumber.get(anchorSessionNumber);
  assert(anchor,"configured Q&A anchor session exists");
  assert.equal(anchor.deliveryKind,"recorded_lecture","Q&A anchor must be a lecture");
  for(const field of ["classIndex","unitId","unitRevisionId","snapshotId"])
   assert.equal(qa[field],anchor[field],field+" must reuse configured anchor session "+anchorSessionNumber);
 }
}

const idsForSessions=(sessions,units,snapshotId)=>{
 assert.equal(units.length,12,"exactly 12 independently sealed lecture Classes required");
 return sessions.map(session=>{
  const index=session.classIndex-1;
  assert(Number.isInteger(index)&&index>=0&&index<units.length,"fixture Class mapping exists");
  const unit=units[index];
  return {...session,unitId:unit.unitId,unitRevisionId:unit.revisionId,snapshotId};
 });
};

export function verifyReturnedScheduleAssociation({expectedSessions,materialized,bindingReceipts,discovered}){
 assert.equal(materialized.length,expectedSessions.length,"materialized occurrence count");
 assert.equal(bindingReceipts.length,expectedSessions.length,"Class binding receipt count");
 assert.equal(discovered.length,expectedSessions.length,"learner discovery count");
 const bySession=(rows,n,label)=>{
  const hits=rows.filter(row=>row.sessionNumber===n);
  assert.equal(hits.length,1,label+" session "+n);
  return hits[0];
 };
 for(let i=0;i<expectedSessions.length;i++){
  const expected=expectedSessions[i];
  const occurrence=materialized[i];
  assert.equal(occurrence.occurrenceId,expected.occurrenceId,"materialized occurrence");
  assert.equal(Date.parse(occurrence.startAt),Date.parse(expected.startsAt),"materialized start");
  assert.equal(Date.parse(occurrence.endAt),Date.parse(expected.endsAt),"materialized end");
  const receipt=bySession(bindingReceipts,expected.sessionNumber,"binding receipt");
  const discoveredRow=bySession(discovered,expected.sessionNumber,"discovery row");
  for(const row of [receipt,discoveredRow]){
   for(const field of ["offeringId","offeringLedgerId","ledgerId","sessionNumber","deliveryKind",
     "unitId","unitRevisionId","snapshotId","occurrenceId"])
    assert.equal(row[field],expected[field],field+" mismatch for session "+expected.sessionNumber);
  }
  assert.equal(Date.parse(discoveredRow.startsAt),Date.parse(expected.startsAt),"discovered start");
  assert.equal(Date.parse(discoveredRow.endsAt),Date.parse(expected.endsAt),"discovered end");
 }
};

export async function verifySignedSchedule({
 request,publicRpc,fixture,offering,teacherOffer,learnerOffer,otherOffering,
 otherTeacherOffer,otherLearnerOffer,scheduleFixture,readClassText,setCalendarBindingState
}){
 const actors=fixture;
 const scheduler=actors.scheduler??actors.manager??actors.administrator;
 assert(scheduler?.accessToken&&actors.teacher?.accessToken&&actors.learner?.accessToken,
  "genuine distinct signed actors required");
 assert.equal(typeof setCalendarBindingState,"function","loopback disposable fixture mutator required");
 assert.equal(typeof readClassText,"function","sealed source text witness required");
 const seriesStableKey="fixture:"+randomUUID();
 const plan=scheduleFixture.recurrenceFixture;
 const recurrenceArgs=scheduleArgs(fixture,plan,seriesStableKey);
 const unauthorized=await request(actors.teacher,recurrence,recurrenceArgs,"atlas");
 assertDenied(unauthorized,"non-administrator cannot create the schedule");
 const unrelatedAdmin=await request(actors.administrator,recurrence,recurrenceArgs,"atlas");
 assertDenied(unrelatedAdmin,"Titus administrator without scoped Atlas schedule responsibility is denied");
 const created=await request(scheduler,recurrence,recurrenceArgs,"atlas");
 assertOk(created,"signed administrator recurrence creation");
 assert(created.data.seriesId,"exact recurrence series receipt");
 const materialized=await request(scheduler,materialize,{
  p_ledger_id:fixture.canonicalLedgerId,p_recurrence_series_id:created.data.seriesId,
  p_start_date:plan.startDate,p_end_date:plan.endDate
 },"atlas");
 assertOk(materialized,"signed occurrence materialization");
 const occurrences=materialized.data.materialized;
 assert.equal(occurrences.length,15,"five-week fixture materializes 15 occurrences");
 assertQnaFixtureAnchors(scheduleFixture);
 const mapped=idsForSessions(scheduleFixture.sessions,fixture.original.scheduleUnits,fixture.original.snapshotId);
 const scheduled=mapped.map((session,index)=>({...session,occurrenceId:occurrences[index].occurrenceId,
  offeringId:offering,offeringLedgerId:fixture.ledgerId,ledgerId:fixture.canonicalLedgerId}));
 assert.equal(new Set(scheduled.map(x=>x.occurrenceId)).size,15);
 // Recurrence materialization binds the Ledger calendar; the explicit signed bind
 // records the required schedule role/metadata through the canonical operation.
 for(const occurrence of occurrences){
  const bound=await request(scheduler,calendarBind,{
   p_ledger_id:fixture.canonicalLedgerId,p_occurrence_id:occurrence.occurrenceId,
   p_role_keys:[],p_metadata:{fixtureOnly:true},p_provenance:{source:"signed_schedule_probe"}
  },"atlas");
  assertOk(bound,"signed Ledger calendar binding");
 }
 let replayReceipt;
 const bindingReceipts=[];
 let firstBindArgs=null;
 let revokeBindArgs=null;
 for(const session of scheduled){
  const args={p_ledger_id:fixture.canonicalLedgerId,p_offering_id:offering,
   p_session_number:session.sessionNumber,p_delivery_kind:session.deliveryKind,
   p_unit_id:session.unitId,p_unit_revision_id:session.unitRevisionId,
   p_snapshot_id:fixture.original.snapshotId,p_occurrence_id:session.occurrenceId,
   p_request_id:randomUUID()};
  if(session.sessionNumber===1)firstBindArgs=args;
  if(session.sessionNumber===2)revokeBindArgs={...args,p_session_number:98,p_request_id:randomUUID()};
  const result=await publicRpc(scheduler,classBind,args);
  assertOk(result,"exact Offering/Class occurrence association");
  bindingReceipts.push(result.data);
  if(session.sessionNumber===1){
   replayReceipt=result.data;
   assert.deepEqual((await publicRpc(scheduler,classBind,args)).data,replayReceipt,
    "identical Class binding replay is idempotent");
   const conflict=await publicRpc(scheduler,classBind,{...args,p_request_id:args.p_request_id,
    p_session_number:99,p_occurrence_id:occurrences[1].occurrenceId});
   assertDenied(conflict,"conflicting replay must be denied");
   const wrongRevision=await publicRpc(scheduler,classBind,{...args,p_request_id:randomUUID(),
    p_unit_revision_id:randomUUID()});
   assertDenied(wrongRevision,"incorrect sealed revision must be denied");
  }
 }
 const crossOffer=await publicRpc(actors.learner,discover,{
  p_offering_id:otherOffering,p_teacher_offer_id:teacherOffer,p_learner_offer_id:learnerOffer
 });
 assertDenied(crossOffer,"cross-Offering schedule discovery must be denied");
 const crossLedger=await publicRpc(scheduler,classBind,{
  p_ledger_id:fixture.foreignLedgerId,p_offering_id:offering,p_session_number:98,
  p_delivery_kind:"recorded_lecture",p_unit_id:scheduled[0].unitId,
  p_unit_revision_id:scheduled[0].unitRevisionId,p_snapshot_id:fixture.original.snapshotId,
  p_occurrence_id:occurrences[0].occurrenceId,p_request_id:randomUUID()
 });
 assertDenied(crossLedger,"cross-Ledger Class binding must be denied");
 const discovered=await publicRpc(actors.learner,discover,{
  p_offering_id:offering,p_teacher_offer_id:teacherOffer,p_learner_offer_id:learnerOffer
 });
 assertOk(discovered,"authorized learner schedule discovery");
 assert.equal(discovered.data.sessions.length,15);
 assert.equal(discovered.data.mediaDeliveryState,"unavailable");
 assert.equal(discovered.data.recordingCarrier,null);
 assert.equal(discovered.data.liveDeliveryCarrier,null);
 verifyReturnedScheduleAssociation({expectedSessions:scheduled,materialized:occurrences,
  bindingReceipts,discovered:discovered.data.sessions});
 for(const session of scheduled){
  const discoveredSession=discovered.data.sessions.find(x=>x.sessionNumber===session.sessionNumber);
  const sealed=await publicRpc(actors.learner,readClass,{
   p_invitation_id:discoveredSession.invitationId,p_unit_id:session.unitId
  });
  assertOk(sealed,"exact sealed Class retrieval");
  assert.equal(sealed.data.unit.text,await readClassText(session.unitId),
   "learner receives the exact original sealed Class text");
 }
 for(const session of scheduled.filter(x=>x.deliveryKind==="live_qa")){
  const prior=scheduled.find(x=>x.deliveryKind==="recorded_lecture"&&x.classIndex===session.classIndex);
  assert(prior,"Q&A reuses an earlier scheduled Class");
  assert.equal(session.unitId,prior.unitId);
  assert.equal(session.unitRevisionId,prior.unitRevisionId);
 }
 const inactive=occurrences[0].occurrenceId;
 await setCalendarBindingState(fixture.canonicalLedgerId,inactive,"inactive");
 const inactiveBind=await publicRpc(scheduler,classBind,{
  p_ledger_id:fixture.canonicalLedgerId,p_offering_id:offering,p_session_number:97,
  p_delivery_kind:"recorded_lecture",p_unit_id:scheduled[0].unitId,
  p_unit_revision_id:scheduled[0].unitRevisionId,p_snapshot_id:fixture.original.snapshotId,
  p_occurrence_id:inactive,p_request_id:randomUUID()
 });
 assertDenied(inactiveBind,"inactive calendar binding cannot be associated with a Class");
 const afterInactive=await publicRpc(actors.learner,discover,{
  p_offering_id:offering,p_teacher_offer_id:teacherOffer,p_learner_offer_id:learnerOffer
 });
 assertOk(afterInactive,"schedule read after inactive binding");
 assert.equal(afterInactive.data.sessions.length,14,"inactive occurrence is removed from disclosure");
 return {seriesId:created.data.seriesId,occurrenceIds:occurrences.map(x=>x.occurrenceId),
  firstBindArgs,revokeBindArgs,sessionCount:scheduled.length,mediaDelivery:"unavailable"};
}

export async function verifyWithdrawnSchedule({publicRpc,fixture,offering,teacherOffer,learnerOffer}){
 const result=await publicRpc(fixture.learner,discover,{
  p_offering_id:offering,p_teacher_offer_id:teacherOffer,p_learner_offer_id:learnerOffer
 });
 assertDenied(result,"withdrawn learner schedule disclosure must be denied");
 return {withdrawnLearnerDenied:true};
}

export async function verifyRevokedDeliveryRightSchedule({
 request,publicRpc,fixture,deliveryRightId,offering,teacherOffer,learnerOffer,bindArgs
}){
 const revoked=await publicRpc(fixture.author,"shared_teaching_institution_delivery_right_decide_self_api_v1",{
  p_agreement_id:deliveryRightId,p_decision:"revoke"
 });
 assertOk(revoked,"signed delivery-right revocation");
 const bind=await publicRpc(fixture.scheduler??fixture.manager??fixture.administrator,classBind,bindArgs);
 assertDenied(bind,"revoked institutional delivery right blocks Class association");
 const discovery=await publicRpc(fixture.learner,discover,{
  p_offering_id:offering,p_teacher_offer_id:teacherOffer,p_learner_offer_id:learnerOffer
 });
 assertDenied(discovery,"revoked institutional delivery right blocks learner disclosure");
 return {revokedDeliveryRightDenied:true};
}
