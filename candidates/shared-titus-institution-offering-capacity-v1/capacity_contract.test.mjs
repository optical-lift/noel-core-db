import test from "node:test";
import assert from "node:assert/strict";
import {readFileSync} from "node:fs";

const sql=readFileSync(new URL("./capacity.sql",import.meta.url),"utf8");
const probe=readFileSync(new URL("./signed_capacity_probe.mjs",import.meta.url),"utf8");
const setup=readFileSync(new URL("./prepare_signed_capacity_learners.mjs",import.meta.url),"utf8");
const runner=readFileSync(new URL("./run_signed_capacity_clone.mjs",import.meta.url),"utf8");

test("capacity belongs to each Teaching Offering and is not a universal default",()=>{
  assert.match(sql,/ADD COLUMN learner_capacity integer NULL/);
  assert.match(sql,/learner_capacity IS NULL OR learner_capacity > 0/);
  assert.doesNotMatch(sql,/DEFAULT\s+20/i);
  assert.match(sql,/p_learner_capacity integer/);
});

test("admission revalidates exact consent/appointment and serializes on Offering row",()=>{
  assert.match(sql,/SELECT \* INTO o FROM atlas\.teaching_course_offerings WHERE id=p_offering FOR UPDATE/);
  assert.match(sql,/atlas\.require_titus_delivery_ledger_self_v1/);
  assert.match(sql,/atlas\.require_current_titus_delivery_right_v1/);
  assert.match(sql,/atlas\.require_titus_offering_participation_v1\(p_offering,p_teacher_offer,p_learner_offer\)/);
  assert.match(sql,/o\.learner_capacity IS NULL/);
  assert.match(sql,/occupied>=o\.learner_capacity/);
});

test("history is append-only and request replay cannot change its subject",()=>{
  assert.match(sql,/teaching_course_offering_capacity_events_append_only/);
  assert.match(sql,/teaching_course_offering_admission_events_append_only/);
  assert.match(sql,/UNIQUE \(offering_id,request_id\)/);
  assert.match(sql,/UNIQUE \(offering_id,learner_offer_id\)/);
  assert.doesNotMatch(sql,/UNIQUE \(offering_id,learner_person_id\)/);
  assert.match(sql,/Admission request changed on replay/);
  assert.match(probe,/twenty-first learner after final-place race/);
  assert.match(probe,/losing final-place request remains denied on exact retry/);
  assert.match(probe,/withdrawal alone creates neither another admission nor a release event/);
  assert.doesNotMatch(probe,/unresolved_after_withdrawal/);
  assert.match(sql,/teaching_course_offering_seat_release_events_v1/);
  assert.match(sql,/Historical admission already has an explicit seat release/);
  assert.ok(sql.includes("UNIQUE (admission_event_id)"));
  assert.match(probe,/withdrawal keeps its seat occupied/);
  assert.match(probe,/later admission is a separate deliberate operation/);
  assert.match(probe,/original admission replay cannot restore withdrawn access/);
  assert.match(probe,/assertHistoryMutationDenied/);
  assert.doesNotMatch(sql,/resource_claim|booking_request_holds/);
});

test("consented non-admitted learner cannot retrieve a previously issued sealed Class",()=>{
  assert.match(setup,/preparePreCapacityStudyInvitations/);
  assert.match(setup,/shared_teaching_institution_unit_issue_self_api_v1/);
  assert.match(probe,/existingInvitationForLearner/);
  assert.match(probe,/shared_teaching_private_study_sealed_unit_read_self_api_v1/);
  assert.match(probe,/consented but non-admitted learner retrieval through an existing invitation/);\n  assert.match(probe,/consented but non-admitted learner schedule discovery/);\n  assert.match(probe,/withdrawal immediately ends current Class access/);\n  assert.match(probe,/withdrawal immediately ends current schedule access/);
});

test("signed fixture prepares separate self-consented learners only on loopback",()=>{
  assert.match(setup,/assertLocalLoopback/);
  assert.match(setup,/index<=21/);
  assert.match(setup,/titus_institution_account_invite_self_api_v1/);
  assert.match(setup,/titus_institution_account_accept_self_api_v1/);
  assert.match(setup,/p_action:"accept"/);
  assert.match(setup,/p_explicit_consent:true/);
  assert.match(setup,/shared_teaching_institution_participation_self_api_v1/);
});


test("every SQL function has balanced dollar-quoted body delimiters",()=>{
  const functionCount=(sql.match(/\bCREATE (?:OR REPLACE )?FUNCTION\b/g)||[]).length;
  const openings=[...sql.matchAll(/\bAS\s+(\$[A-Za-z0-9_]*\$)/g)].map(m=>m[1]);
  const closings=[...sql.matchAll(/\bEND\s+(\$[A-Za-z0-9_]*\$);/g)].map(m=>m[1]);
  assert.equal(openings.length,functionCount);
  assert.deepEqual([...openings].sort(),[...closings].sort());
  assert.doesNotMatch(sql,/\bAS \$\s*\n/);
});

test("two-phase disposable clone runner guards identity, pins bytes, and orders setup before overlay",()=>{
  assert.match(runner,/assertLoopbackDatabase\(dbUrl\)/);
  assert.match(runner,/supabase",\["status","-o","env"\]/);
  assert.match(runner,/assert\.equal\(cliDb,dbUrl/);
  assert.match(runner,/actualSqlSha256,expectedCapacitySqlSha256/);
  const phaseOne=runner.indexOf("prepareSignedCapacityLearners");
  const preInvite=runner.indexOf("preparePreCapacityStudyInvitations");
  const apply=runner.indexOf('"psql",[dbUrl,"-X","-v","ON_ERROR_STOP=1","-f",sqlPath]');
  const probe=runner.indexOf("verifyOfferingCapacity({");
  assert(phaseOne>0&&preInvite>phaseOne&&apply>preInvite&&probe>apply,
    "signed fixture/invitations precede the capacity overlay, and signed proof follows it");
  assert.match(runner,/NOTIFY pgrst, 'reload schema'/);
  assert.match(runner,/capacity SQL bytes must match their admitted pin/);
});

test("fictional fixture model admits one competitor for the last place",async()=>{
  let occupied=19,capacity=20,tail=Promise.resolve();
  const admit=()=>{const next=tail.then(()=>{if(occupied>=capacity)return false;occupied++;return true;});tail=next.catch(()=>{});return next;};
  const results=await Promise.all([admit(),admit()]);
  assert.equal(results.filter(Boolean).length,1);
  assert.equal(occupied,20);
});


test("schedule discovery also requires current capacity admission",()=>{
  assert.match(sql,/CREATE OR REPLACE FUNCTION public\\.shared_teaching_scheduled_class_discovery_self_api_v1/);
  const start=sql.indexOf("CREATE OR REPLACE FUNCTION public.shared_teaching_scheduled_class_discovery_self_api_v1");
  const end=sql.indexOf("$capacity_schedule$;",start);
  const body=sql.slice(start,end);
  assert.match(body,/require_titus_offering_admitted_participation_v1/);
  assert.doesNotMatch(body,/require_titus_offering_participation_v1/);
  assert.match(body,/Exact admitted Offering learner required/);
});

test("institutional Class issuance and learner disclosure require current capacity admission",()=>{
  assert.match(sql,/CREATE FUNCTION atlas\.require_titus_offering_admitted_participation_v1/);
  assert.match(sql,/a\.learner_offer_id=p_learner_offer/);
  assert.match(sql,/a\.institutional_account_admission_id=account_admission/);
  assert.ok(sql.includes("WHERE r.admission_event_id=a.admission_event_id"),"released admission receipts cannot grant current access");
  assert.match(sql,/Current capacity-governed Offering admission required/);
  assert.match(sql,/CREATE OR REPLACE FUNCTION public\.shared_teaching_institution_unit_issue_self_api_v1/);
  assert.match(sql,/CREATE OR REPLACE FUNCTION atlas\.require_institution_study_invitation_v1/);
  assert.match(sql,/require_titus_offering_admitted_participation_v1/);
  const admissionStart=sql.indexOf("CREATE FUNCTION public.shared_teaching_institution_participant_admit_self_api_v1");
  const admissionEnd=sql.indexOf("CREATE FUNCTION atlas.require_titus_offering_admitted_participation_v1",admissionStart);
  const admission=sql.slice(admissionStart,admissionEnd);
  assert.match(admission,/require_titus_offering_participation_v1/);
  assert.doesNotMatch(admission,/require_titus_offering_admitted_participation_v1/);
});
