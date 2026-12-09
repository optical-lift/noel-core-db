import test from "node:test";
import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import {fileURLToPath} from "node:url";
const dir=new URL(".",import.meta.url);
const fixture=JSON.parse(readFileSync(new URL("./fixture.json",dir),"utf8"));
const sql=readFileSync(new URL("./candidate.sql",dir),"utf8");
test("fictional five-week Offering has 15 scheduled Class sessions",()=>{
 assert.equal(fixture.fixtureOnly,true);
 assert.equal(fixture.sessions.length,15);
 assert.deepEqual(fixture.sessions.map(x=>x.sessionNumber),Array.from({length:15},(_,i)=>i+1));
 assert.equal(fixture.sessions.filter(x=>x.deliveryKind==="recorded_lecture").length,12);
 assert.equal(fixture.sessions.filter(x=>x.deliveryKind==="live_qa").length,3);
 assert.deepEqual(fixture.sessions.filter(x=>x.deliveryKind==="live_qa").map(x=>x.sessionNumber),[6,12,15]);
 assert.equal(new Set(fixture.sessions.map(x=>x.occurrenceId)).size,15);
 const lectureUnits=new Set(fixture.sessions.filter(x=>x.deliveryKind==="recorded_lecture").map(x=>x.unitId));
 assert.equal(lectureUnits.size,12);
 assert.equal(new Set(fixture.sessions.map(x=>x.unitId)).size,12);
 for(const qa of fixture.sessions.filter(x=>x.deliveryKind==="live_qa"))
  assert(lectureUnits.has(qa.unitId),"Q&A revisits an exact previously issued Class");
 for(const s of fixture.sessions)
  assert.equal(Date.parse(s.endsAt)-Date.parse(s.startsAt),90*60*1000);
 assert.equal(fixture.cohortCapacity.learners,20);
 assert.equal(fixture.cohortCapacity.source,"fictional_fixture_only");
 assert.equal(fixture.cohortCapacity.enforcedByCurrentOfferingContract,false);
});
test("schedule reuses signed recurrence, calendar, Offering and sealed-Class contracts",()=>{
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
 assert.ok(!sql.includes("UNIQUE (offering_id, unit_id)"),"a sealed Class may be encountered in multiple sessions");
 assert.ok(!sql.includes("OR (offering_id=p_offering_id AND unit_id=p_unit_id)"),"Class reuse must not be treated as a conflicting replay");
 assert.ok(sql.includes("UNIQUE (offering_id, occurrence_id)"),"one scheduled occurrence binds at most one Class");
 assert.ok(!sql.includes("CREATE TABLE atlas.people"));
 assert.ok(!sql.includes("CREATE TABLE atlas.teaching_courses"));
 assert.ok(!sql.includes("CREATE TABLE local_intel.occurrences"));
});
