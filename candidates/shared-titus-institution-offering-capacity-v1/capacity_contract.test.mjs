import test from "node:test";
import assert from "node:assert/strict";
import {readFileSync} from "node:fs";

const sql=readFileSync(new URL("./capacity.sql",import.meta.url),"utf8");
const probe=readFileSync(new URL("./signed_capacity_probe.mjs",import.meta.url),"utf8");
const setup=readFileSync(new URL("./prepare_signed_capacity_learners.mjs",import.meta.url),"utf8");
const runner=readFileSync(new URL("./run_signed_capacity_clone.mjs",import.meta.url),"utf8");
const strictProbeTest=readFileSync(new URL("./signed_capacity_probe.strict.test.mjs",import.meta.url),"utf8");
const strictProbeFixture=readFileSync(new URL("./signed_capacity_probe.strict.fixture.mjs",import.meta.url),"utf8");
const strictRunnerTest=readFileSync(new URL("./two_phase_runner.strict.test.mjs",import.meta.url),"utf8");
const pgFixture=readFileSync(new URL("./postconditions.pg17-fixture.sql",import.meta.url),"utf8");

test("capacity belongs to each Teaching Offering and is not a universal default",()=>{
  assert.match(sql,/ADD COLUMN learner_capacity integer NULL/);
  assert.match(sql,/learner_capacity IS NULL OR learner_capacity > 0/);
  assert.doesNotMatch(sql,/DEFAULT\s+20/i);
  assert.match(sql,/p_learner_capacity integer/);
});

test("public capacity RPC identifiers fit PostgreSQL storage and match every HTTP consumer",()=>{
  const rpcNames=[
    "shared_teaching_institution_offering_capacity_set_self_api_v1",
    "shared_teaching_institution_offering_capacity_read_self_api_v1",
    "shared_teaching_institution_participant_admit_self_api_v1",
    "shared_teaching_institution_offering_seat_release_self_api_v1"
  ];
  const declarations=[...sql.matchAll(/CREATE FUNCTION public\.([a-z0-9_]+)\s*\(([\s\S]*?)\) RETURNS/g)];
  const introduced=declarations.map(m=>[m[1],m[2]]).filter(([name])=>rpcNames.includes(name));
  assert.equal(introduced.length,4,"all four exact public capacity RPC declarations must be present");
  for(const [name,args] of introduced){
    assert(Buffer.byteLength(name,"utf8")<=63,`${name} exceeds PostgreSQL's identifier limit`);
    const actual=[...args.matchAll(/\b(p_[a-z0-9_]+)\s+(?:uuid|integer)\b/g)].map(m=>m[1]);
    assert.deepEqual(actual,{
      shared_teaching_institution_offering_capacity_set_self_api_v1:["p_offering","p_learner_capacity","p_request"],
      shared_teaching_institution_offering_capacity_read_self_api_v1:["p_offering"],
      shared_teaching_institution_participant_admit_self_api_v1:["p_offering","p_teacher_offer","p_learner_offer","p_request"],
      shared_teaching_institution_offering_seat_release_self_api_v1:["p_offering","p_admission_event","p_request"]
    }[name]);
  }
  const declaredNames=[...sql.matchAll(/^CREATE (?:OR REPLACE )?(?:FUNCTION|TABLE|INDEX|TRIGGER)\s+(?:public|atlas)?\.?([a-z0-9_]+)/gmi)].map(m=>m[1]);
  const truncated=new Map();
  for(const name of declaredNames){
    assert(Buffer.byteLength(name,"utf8")<=63,`introduced SQL identifier exceeds PostgreSQL's limit: ${name}`);
    const key=Buffer.from(name,"utf8").subarray(0,63).toString("utf8");
    const previous=truncated.get(key);
    assert(!previous||previous===name,`PostgreSQL truncation collision: ${previous} / ${name}`);
    truncated.set(key,name);
  }
  const oldName="shared_teaching_institution_participant_release_seat_self_api_v1";
  assert.equal(Buffer.byteLength(oldName,"utf8"),64,"negative fixture must be the original 64-byte identifier");
  assert.equal(oldName.slice(0,63),"shared_teaching_institution_participant_release_seat_self_api_v");
  assert.throws(()=>{if(Buffer.byteLength(oldName,"utf8")>63)throw new Error("identifier exceeds PostgreSQL max_identifier_length");},/max_identifier_length/);
  for(const source of [probe,runner,strictProbeFixture,strictRunnerTest]){
    assert.match(source,/shared_teaching_institution_offering_seat_release_self_api_v1/);
    assert.doesNotMatch(source,new RegExp(oldName));
  }
  const post=readFileSync(new URL("./postconditions.sql",import.meta.url),"utf8");
  assert.match(post,/current_setting\('max_identifier_length'\)::integer/);
  assert.match(post,/octet_length\(convert_to\(expected\.rpc_name,'UTF8'\)\)>max_identifier_length/);
  assert.match(post,/p\.proname::text=expected\.rpc_name/);
  assert.match(post,/p\.proargnames\[1:cardinality\(expected\.arg_names\)\]=expected\.arg_names/);
  assert.match(post,/assertion=obsolete_release_identifier/);
  assert.match(post,/SELECT 'PASS capacity RPC identifier catalog witness/);
});

test("catalog signatures normalize oidvector order and failures expose bounded SQLSTATE diagnostics",()=>{
  const post=readFileSync(new URL("./postconditions.sql",import.meta.url),"utf8");
  assert.equal(post.split("ARRAY(SELECT a.type_oid FROM unnest(p.proargtypes::oid[])").length-1,3,
    "both exact public signature checks and obsolete-name check use ordered oidvector normalization");
  assert.equal((post.match(/WITH ORDINALITY/g)||[]).length,3);
  assert.doesNotMatch(post,/p\\.proargtypes::oid\\[\\]\\s*=/,
    "zero-based oidvector is never compared directly with a one-based expected array");
  for(const assertion of ["capacity_column","capacity_constraint","rpc_identifier_length","rpc_exact_signature",
    "obsolete_release_identifier","authenticated_execute","anonymous_nonexecution","function_volatility",
    "history_rls","history_acl","append_only_trigger","foreign_key_integrity","occupancy_index"])
    assert(post.includes("assertion="+assertion),"stable allowlisted catalog diagnostic "+assertion);
  assert.match(post,/ERRCODE='P0001'/);
  assert.match(post,/sqlstate=P0001/);
  const pgTest=readFileSync(new URL("./postconditions.pg17.test.py",import.meta.url),"utf8");
  assert(pgTest.includes("array_lower(p.proargtypes::oid[],1)"));
  assert(pgTest.includes("row==['0','1','f','t']"));
  assert.match(pgTest,/missing expected function/);
  assert.match(pgTest,/incorrect argument type/);
  assert.match(pgTest,/incorrect argument order/);
  assert.match(pgTest,/incorrect argument name/);
  assert.match(pgTest,/obsolete truncated release identifier/);
  assert.match(pgTest,/missing authenticated grant/);
  assert.match(pgTest,/unauthorized anonymous grant/);
  assert.match(pgTest,/SELECT true/);
  assert.match(pgTest,/to_jsonb\(true\)/);
  assert.match(pgTest,/to_jsonb\(EXISTS\(SELECT 1 FROM/);
  assert.match(pgTest,/ambiguous_event/);
  assert.match(pgTest,/SET LOCAL ROLE authenticated/);
  assert.match(pgTest,/TITUS_CAPACITY_MUTATION_SQLSTATE=42501/);
  assert.match(pgTest,/history-preserved=true/);
  assert.match(pgFixture,/admission_event_id uuid PRIMARY KEY/);
  assert.match(pgFixture,/capacity_event_id uuid PRIMARY KEY/);
  assert.match(pgFixture,/seat_release_event_id uuid PRIMARY KEY/);
  assert.match(runner,/onReadinessRecovered/);
  assert.match(runner,/function parseCapacityCatalogFailure/);
  assert.match(runner,/onCatalogFailure\(failure\)/);
  assert.match(runner,/capacity catalog postconditions failed/);
  assert.match(strictRunnerTest,/catalog SQLSTATE failure is allowlisted/);
  assert.match(strictRunnerTest,/before reload/);
});
test("admission revalidates exact consent/appointment and serializes on Offering row",()=>{
  assert.match(sql,/SELECT \* INTO o FROM atlas\.teaching_course_offerings WHERE id=p_offering FOR UPDATE/);
  assert.match(sql,/atlas\.require_titus_delivery_ledger_self_v1/);
  assert.match(sql,/atlas\.require_current_titus_delivery_right_v1/);
  assert.match(sql,/atlas\.require_titus_offering_participation_v1\(p_offering,p_teacher_offer,p_learner_offer\)/);
  assert.match(sql,/o\.learner_capacity IS NULL/);
  assert.match(sql,/occupied>=o\.learner_capacity/);
  const start=sql.indexOf("CREATE FUNCTION public.shared_teaching_institution_participant_admit_self_api_v1");
  const end=sql.indexOf("CREATE FUNCTION public.shared_teaching_institution_offering_seat_release_self_api_v1",start);
  const admit=sql.slice(start,end);
  assert.match(admit,/learner_person_id=scope\.learner_person_id[\s\S]*?NOT EXISTS \([\s\S]*?teaching_course_offering_seat_release_events_v1/);
  assert.match(admit,/Learner Person already occupies an unreleased place[\s\S]*?ERRCODE='23505'/);
  assert(admit.indexOf("SELECT * INTO prior_event")<admit.indexOf("Learner Person already occupies"),
    "exact successful-request replay is resolved before same-Person occupancy check");
  assert(admit.indexOf("FOR UPDATE")<admit.indexOf("Learner Person already occupies"),
    "same-Person occupancy check is serialized by the Offering row lock");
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
  assert.match(probe,/consented but non-admitted learner retrieval through an existing invitation/);
  assert.match(probe,/consented but non-admitted learner schedule discovery/);
  assert.match(probe,/withdrawal immediately ends current Class access/);
  assert.match(probe,/withdrawal immediately ends current schedule access/);
  assert.match(runner,/Prove the fixture is usable before installing the new entitlement gate/);
  assert.match(runner,/pre-capacity learner can retrieve each exact previously issued sealed Class/);
  assert.match(runner,/pre-capacity learner can discover the current scheduled Offering/);
  assert.match(probe,/institution account termination ends sealed-Class access/);
  assert.match(probe,/teacher appointment termination/);
  assert.match(probe,/delivery-right revocation/);
  assert.match(probe,/reviewer answer remains hidden until review is accepted/);
  assert.match(probe,/appointed teacher accepts review before answer disclosure/);
  const accept=probe.indexOf('const acceptedReview=await call');
  const answer=probe.indexOf('const disclosedReview=await call',accept);
  const feedback=probe.indexOf('p_action:"feedback"',answer);
  assert(accept>0&&answer>accept&&feedback>answer,
    "teacher accepts the exact review before answer disclosure and records feedback afterward");
});

test("signed probe treats exact operation-specific status and SQLSTATE as the only denials",()=>{
  assert.match(probe,/function denied\(result,label,\{status,code\}\)/);
  assert.match(probe,/null capacity prevents admission[\s\S]*?status:400,code:"23514"/);
  assert.match(probe,/zero capacity[\s\S]*?status:400,code:"22023"/);
  assert.match(probe,/consented but non-admitted learner schedule discovery[\s\S]*?status:403,code:"42501"/);
  assert.match(probe,/changed capacity-setting replay[\s\S]*?status:409,code:"23505"/);
  assert.doesNotMatch(probe,/PGRST202|status===404/);
});

test("strict fictional doubles exercise the actual signed probe and two final-place outcomes",()=>{
  assert.match(strictProbeTest,/strictFixture\(/);
  assert.match(strictProbeFixture,/unexpected RPC endpoint/);
  assert.match(strictProbeTest,/for\(const raceWinner of \[0,1\]\)/);
  assert.match(strictProbeFixture,/actual signed actor object required/);
  assert.match(strictRunnerTest,/runTwoPhaseSignedCapacityClone\(/);
  assert.match(strictRunnerTest,/overlay failure/);
  assert.match(strictRunnerTest,/missing exact acceptance receipt/);
  assert.match(strictRunnerTest,/all pre-capacity invitations exist before overlay application/);
});

test("signed fixture prepares separate self-consented learners only on loopback",()=>{
  assert.match(setup,/assertLocalLoopback/);
  assert.match(setup,/index<=21/);
  assert.match(setup,/titus_institution_account_invite_self_api_v1/);
  assert.match(setup,/titus_institution_account_accept_self_api_v1/);
  assert.match(setup,/p_action:"accept"/);
  assert.match(setup,/p_explicit_consent:true/);
  assert.match(setup,/shared_teaching_institution_participation_self_api_v1/);
  assert.match(setup,/p_before:before/);
  assert.match(setup,/inbox\.data\.more===false/);
  assert.match(setup,/items\.length<=20/);
  assert.match(setup,/seenCursors\.has\(next\)/);
  assert.match(setup,/matches\.size,participants\.length/);
  assert.match(strictRunnerTest,/baseline submission is allowed/);
  assert.match(strictRunnerTest,/items:all\.slice\(0,20\),more:true/);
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
  const probe=runner.indexOf("const result=await capacityProbe({");
  assert(phaseOne>0&&preInvite>phaseOne&&apply>preInvite&&probe>apply,
    "signed fixture/invitations precede the capacity overlay, and signed proof follows it");
  assert.match(runner,/NOTIFY pgrst, 'reload schema'/);
  assert.match(runner,/authenticatedCapacityReadiness\(/);
  assert.match(runner,/boundedCall\(admin,CAPACITY_ENDPOINTS\.read/);
  assert.match(runner,/boundedCall\(outsider,name,args\)/);
  assert.match(runner,/learnerCapacity===null&&d\.occupiedLearners===0/);
  assert.match(runner,/status!==403\|\|code!=="42501"/);
  assert.doesNotMatch(runner,/authorization:`Bearer \$\{apiKey\}`/);
  assert(runner.indexOf('"-f",postPath')<runner.indexOf("NOTIFY pgrst, 'reload schema'"),
    "pinned catalog postconditions follow SQL application and precede PostgREST schema reload");
  assert.match(runner,/onStage\("capacity-catalog"\)/);
  assert.match(runner,/onStage\("capacity-readiness"\)/);
  assert.match(runner,/capacity acceptance receipt missing/);
  assert.match(runner,/capacity SQL bytes must match their admitted pin/);
  assert.match(runner,/readOriginalEditions/);
  assert.match(runner,/preserves the original fictional Course and sealed Class edition rows/);
});

test("signed readiness uses exact capacity endpoints, statuses, actors, and bounded classifications",()=>{
  for(const endpoint of ["set","read","admit","release"])assert.match(runner,new RegExp(`${endpoint}:"shared_teaching_`));
  for(const classification of ["schema_cache_not_ready","authentication_failure","unexpected_authority_response",
    "unexpected_success","database_error","invalid_response","transport_failure","timeout"])
    assert.match(runner,new RegExp(classification));
  assert.match(runner,/requestTimeoutMs=2000/);
  assert.match(runner,/deadlineMs=30000/);
  assert.match(runner,/readiness changed fictional event history/);
});

test("schedule discovery also requires current capacity admission",()=>{
  assert.match(sql,/CREATE OR REPLACE FUNCTION public\.shared_teaching_scheduled_class_discovery_self_api_v1/);
  const start=sql.indexOf("CREATE OR REPLACE FUNCTION public.shared_teaching_scheduled_class_discovery_self_api_v1");
  const end=sql.indexOf("$capacity_schedule$;",start);
  const body=sql.slice(start,end);
  assert.match(body,/require_titus_offering_admitted_participation_v1/);
  assert.doesNotMatch(body,/require_titus_offering_participation_v1/);
  assert.match(body,/Exact admitted Offering learner required/);
  assert.match(body,/LANGUAGE plpgsql VOLATILE SECURITY DEFINER/);
  assert.match(body,/JOIN LATERAL \([\s\S]*?ORDER BY current_decision\.event_seq DESC\s+LIMIT 1\s+\) d ON d\.decision='allow'/);
  assert(body.indexOf("LIMIT 1")<body.indexOf("d ON d.decision='allow'"),
    "latest issue decision is selected before allow filtering");
  assert.match(body,/d\.course_version_id=b\.course_version_id/);
  assert.match(body,/d\.snapshot_id=b\.snapshot_id/);
});

test("capacity reads lock the exact Offering row while deriving occupancy",()=>{
  const start=sql.indexOf("CREATE FUNCTION public.shared_teaching_institution_offering_capacity_read_self_api_v1");
  const end=sql.indexOf("CREATE FUNCTION public.shared_teaching_institution_participant_admit_self_api_v1",start);
  const body=sql.slice(start,end);
  assert.match(body,/LANGUAGE plpgsql VOLATILE SECURITY DEFINER/);
  assert.match(body,/WHERE id=p_offering FOR SHARE/);
  assert.match(body,/count\(\*\)::integer INTO occupied/);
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

test("fresh readmission reissues every sealed Class and delivery-right revocation preserves private occupancy evidence",()=>{
  const probe=readFileSync(new URL("./signed_capacity_probe.mjs",import.meta.url),"utf8");
  const strict=readFileSync(new URL("./signed_capacity_probe.strict.test.mjs",import.meta.url),"utf8");
  const strictFixture=readFileSync(new URL("./signed_capacity_probe.strict.fixture.mjs",import.meta.url),"utf8");
  assert.match(probe,/sealedClasses\.length===12/);
  assert.match(probe,/for\(const item of sealedClasses\)/);
  assert.match(probe,/fresh readmission must not inherit the historical invitation identity/);
  assert.match(probe,/one renewed learner offer has one exact institutional invitation/);
  assert.match(probe,/twelve distinct Unit decisions/);
  assert.match(probe,/each newly issued Unit decision has a distinct event sequence/);
  assert.match(probe,/exact current sealed snapshot/);
  assert.match(probe,/exact current Course version/);
  assert.match(probe,/valid invitation cannot disclose an unissued Unit/);
  assert.match(probe,/every fresh scheduled occurrence uses the one exact renewed invitation/);
  assert.match(probe,/fresh readmission discloses all fifteen occurrences/);
  assert.match(probe,/const exactDenied=\(result,label\)=>denied/,
    "authority assertion throws synchronously and cannot be lost as an unobserved promise");
  assert.match(probe,/revoked delivery right ends public capacity-read entitlement/);
  assert.match(probe,/private history witness confirms the second Offering still has one unreleased occupied place/);
  assert.match(probe,/authority termination changes neither admission/);
  assert.match(strict,/incorrect post-revocation capacity denial prevents receipt emission/);
  assert.match(strict,/freshly admitted learner receives every sealed Class again/);
  assert.match(strict,/one exact institutional invitation/);
  assert.match(strict,/before acceptance receipt/);
  assert.doesNotMatch(strict,/secondInvitationByUnit/);
  assert.match(strictFixture,/issueRequests/);
  assert.match(strictFixture,/decisions:new Map/);
});
