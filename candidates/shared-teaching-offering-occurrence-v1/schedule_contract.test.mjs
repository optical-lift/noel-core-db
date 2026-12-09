import test from "node:test";
import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import {assertQnaFixtureAnchors,verifyReturnedScheduleAssociation} from "./signed_schedule_probe.mjs";
const dir=new URL(".",import.meta.url);
const fixture=JSON.parse(readFileSync(new URL("./fixture.json",dir),"utf8"));
const sql=readFileSync(new URL("./candidate.sql",dir),"utf8");
const ids=a=>a.slice().sort((x,y)=>x-y);
test("fictional five-week schedule has ordered dates and exact session shape",()=>{
 assert.equal(fixture.fixtureOnly,true);
 assert.equal(fixture.recurrenceFixture.timingFixtureOnly,true);
 const sessions=fixture.sessions;
 assert.equal(sessions.length,15);
 assert.deepEqual(sessions.map(x=>x.sessionNumber),Array.from({length:15},(_,i)=>i+1));
 assert.equal(sessions.filter(x=>x.deliveryKind==="recorded_lecture").length,12);
 assert.equal(sessions.filter(x=>x.deliveryKind==="live_qa").length,3);
 assert.equal(new Set(sessions.map(x=>x.occurrenceId)).size,15);
 const plan=fixture.recurrenceFixture;
 const days=[];
 for(let day=new Date(plan.startDate+"T00:00:00Z");day<=new Date(plan.endDate+"T00:00:00Z");day.setUTCDate(day.getUTCDate()+1)){
  if(plan.weekdayNumbers.includes(day.getUTCDay()))days.push(day.toISOString().slice(0,10));
 }
 assert.equal(days.length,15,"fictional recurrence fixture materializes the expected 15 dates");
 assert.deepEqual(sessions.map(x=>x.startsAt.slice(0,10)),days);
 assert.deepEqual(sessions.map(x=>x.startsAt).map(Date.parse),sessions.map(x=>Date.parse(x.startsAt)).sort((a,b)=>a-b));
 for(const session of sessions){
  assert(Date.parse(session.endsAt)>Date.parse(session.startsAt));
  assert.equal(Date.parse(session.endsAt)-Date.parse(session.startsAt),90*60*1000);
  assert(session.startsAt.slice(0,10)>=fixture.programmeStart);
  assert(session.startsAt.slice(0,10)<=fixture.programmeEnd);
 }
 assert.equal(fixture.cohortCapacity.learners,20);
 assert.equal(fixture.cohortCapacity.source,"fictional_fixture_only");
 assert.equal(fixture.cohortCapacity.enforcedByCurrentOfferingContract,false);
});
test("Q&A rows match their configured lecture anchor session",()=>{
 const sessions=fixture.sessions;
 const anchors=fixture.qnaAnchorSessionNumbers;
 assert.deepEqual(Object.keys(anchors).map(Number).sort((a,b)=>a-b),
  sessions.filter(x=>x.deliveryKind==="live_qa").map(x=>x.sessionNumber).sort((a,b)=>a-b));
 for(const qa of sessions.filter(x=>x.deliveryKind==="live_qa")){
  const anchorSessionNumber=anchors[String(qa.sessionNumber)];
  const anchor=sessions.find(x=>x.sessionNumber===anchorSessionNumber);
  assert(anchor,"fixture anchor session exists");
  assert.equal(anchor.deliveryKind,"recorded_lecture");
  assert.equal(qa.classIndex,anchor.classIndex);
  assert.equal(qa.unitId,anchor.unitId);
  assert.equal(qa.unitRevisionId,anchor.unitRevisionId);
  assert.equal(qa.snapshotId,anchor.snapshotId);
 }
 assert.doesNotThrow(()=>assertQnaFixtureAnchors(fixture));
 const wrongAnchor={...fixture,sessions:fixture.sessions.map(x=>({...x})),
  qnaAnchorSessionNumbers:{...anchors,"12":9}};
 assert.throws(()=>assertQnaFixtureAnchors(wrongAnchor),/classIndex/);
});
test("lecture reuse across sessions preserves exact sealed revisions",()=>{
 const sessions=fixture.sessions;
 const lectureClasses=new Map();
 for(const s of sessions.filter(x=>x.deliveryKind==="recorded_lecture")){
  assert(s.classIndex>=1&&s.classIndex<=12);
  const previous=lectureClasses.get(s.classIndex);
  const identity={unitId:s.unitId,unitRevisionId:s.unitRevisionId,snapshotId:s.snapshotId};
  if(previous)assert.deepEqual(identity,previous);
  lectureClasses.set(s.classIndex,identity);
 }
 assert.deepEqual(ids([...lectureClasses.keys()]),Array.from({length:12},(_,i)=>i+1));
 const seen=new Map();
 for(const s of sessions){
  const identity={unitId:s.unitId,unitRevisionId:s.unitRevisionId,snapshotId:s.snapshotId};
  if(seen.has(s.classIndex))assert.deepEqual(identity,seen.get(s.classIndex));
  seen.set(s.classIndex,identity);
 }
 for(const qa of sessions.filter(x=>x.deliveryKind==="live_qa")){
  const prior=sessions.find(x=>x.deliveryKind==="recorded_lecture"&&x.classIndex===qa.classIndex);
  assert(prior,"every Q&A revisits a previously scheduled lecture Class");
  assert.deepEqual(
   {unitId:qa.unitId,unitRevisionId:qa.unitRevisionId,snapshotId:qa.snapshotId},
   {unitId:prior.unitId,unitRevisionId:prior.unitRevisionId,snapshotId:prior.snapshotId}
  );
 }
});
test("returned occurrence-to-Class associations reject a changed Q&A Class",()=>{
 const expected=fixture.sessions.map(s=>({...s,offeringId:"offering",offeringLedgerId:"atlas-ledger",ledgerId:"canonical-ledger"}));
 const materialized=expected.map(s=>({occurrenceId:s.occurrenceId,startAt:s.startsAt,endAt:s.endsAt}));
 const bindingReceipts=expected.map(s=>({
  offeringId:s.offeringId,offeringLedgerId:s.offeringLedgerId,ledgerId:s.ledgerId,
  sessionNumber:s.sessionNumber,deliveryKind:s.deliveryKind,unitId:s.unitId,
  unitRevisionId:s.unitRevisionId,snapshotId:s.snapshotId,occurrenceId:s.occurrenceId
 }));
 const discovery=expected.map(s=>({
  offeringId:s.offeringId,offeringLedgerId:s.offeringLedgerId,ledgerId:s.ledgerId,
  sessionNumber:s.sessionNumber,deliveryKind:s.deliveryKind,unitId:s.unitId,
  unitRevisionId:s.unitRevisionId,snapshotId:s.snapshotId,occurrenceId:s.occurrenceId,
  startsAt:s.startsAt,endsAt:s.endsAt
 }));
 assert.doesNotThrow(()=>verifyReturnedScheduleAssociation({
  expectedSessions:expected,materialized,bindingReceipts,discovered:discovery
 }));
 const broken=discovery.map(x=>({...x}));
 broken[11]={...broken[11],unitRevisionId:fixture.sessions[10].unitRevisionId};
 assert.throws(()=>verifyReturnedScheduleAssociation({
  expectedSessions:expected,materialized,bindingReceipts,discovered:broken
 }),/unitRevisionId/);
});
test("schedule reuses existing canonical recurrence, calendar, Offering and sealed-Class contracts",()=>{
 for(const name of [
  "atlas.require_ledger_schedule_responsibility_v1",
  "atlas.require_current_titus_delivery_right_v1",
  "ledger.occurrence_calendar_bindings",
  "atlas.teaching_course_version_curriculum_snapshots",
  "atlas.require_titus_offering_participation_v1",
  "atlas.teaching_course_private_study_unit_decisions",
  "shared_teaching_private_study_sealed_unit_read_self_api_v1"
 ])assert.ok(sql.includes(name),name);
 assert.ok(sql.includes("atlas.resolve_titus_delivery_ledger_v1(o.ledger_id)"));
 assert.ok(sql.includes("FOREIGN KEY (atlas_ledger_id, offering_id)"));
 assert.ok(sql.includes("FOREIGN KEY (ledger_id, occurrence_id)"));
 assert.ok(sql.includes("delivery_scope.canonical_ledger_id IS DISTINCT FROM p_ledger_id"));
 assert.ok(sql.includes("classTextReturned',false"));
 assert.ok(sql.includes("'classAuthority','exact issued sealed Class'"));
 assert.ok(sql.includes("'mediaDeliveryState','unavailable'"));
 assert.ok(sql.includes("'recordingCarrier',NULL"));
 assert.ok(sql.includes("'liveDeliveryCarrier',NULL"));
 assert.ok(!sql.includes("'recordingSource','exact issued sealed Class'"));
 assert.ok(sql.includes("FROM ledger.occurrence_calendar_bindings"));
 assert.ok(sql.includes("d.decision='allow'"));
 assert.ok(sql.includes("i.institution_learner_offer_id=p_learner_offer_id"));
 assert.ok(!sql.includes("i.institution_learner_offer_id=p_learner_offer "));
 assert.ok(sql.includes("cb.binding_state='active'"));
 assert.ok(!sql.includes("UNIQUE (offering_id, unit_id)"));
 assert.ok(!sql.includes("OR (offering_id=p_offering_id AND unit_id=p_unit_id)"));
 assert.ok(sql.includes("UNIQUE (offering_id, occurrence_id)"));
 assert.ok(!sql.includes("CREATE TABLE atlas.people"));
 assert.ok(!sql.includes("CREATE TABLE atlas.teaching_courses"));
 assert.ok(!sql.includes("CREATE TABLE local_intel.occurrences"));
});
