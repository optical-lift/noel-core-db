#!/usr/bin/env node
import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import {mkdtempSync,writeFileSync,rmSync} from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import {pathToFileURL} from 'node:url';

const flags=process.argv.slice(2);
assert(flags.length===4&&flags[0]==='--overlay-root'&&flags[2]==='--capacity-root',
 'overlay root and immutable capacity source root are required');
const [,overlayArg,,capacityArg]=flags;
const overlay=path.resolve(overlayArg),capacity=path.resolve(capacityArg);
const quote=value=>"'"+String(value).replaceAll("'","'\\''")+"'";
const temp=mkdtempSync(path.join(os.tmpdir(),'titus-capacity-connected-'));
const preload=path.join(temp,'preload.mjs');
writeFileSync(preload,`\
import assert from 'node:assert/strict';
import {strictFixture} from ${JSON.stringify(pathToFileURL(path.join(capacity,'signed_capacity_probe.strict.fixture.mjs')).href)};
import {verifyPersonalTeachingCompatibility} from ${JSON.stringify(pathToFileURL(path.join(overlay,'candidates/shared-titus-institution-delivery-rights-v1/signed_participation_probe.mjs')).href)};
const fixture=strictFixture(Number(process.env.RACE_WINNER));
globalThis.__CAPACITY_FIXTURE__=fixture;
globalThis.__CAPACITY_RESULTS__=[];
const uuid=n=>\`00000000-0000-4000-8000-\${String(n).padStart(12,'0')}\`;
const actors={manager:fixture.manager,administrator:fixture.administrator,teacher:fixture.teacher,
 author:fixture.author,outsider:fixture.outsider,learner:fixture.otherParticipant.actor,
 unadmittedRoot:{sub:'auth-5',accessToken:'signed-session-5',personId:uuid(5)}};
for(let i=1;i<=21;i++)actors['capacityLearner'+String(i).padStart(2,'0')]=fixture.learners[i-1].actor;
const sessions=fixture.expectedSessions;
let offeringCount=0,participationCount=0,sqlApplied=false,schemaReloaded=false,postconditions=false;
let readHistoryCalls=0,calendarMutations=0,secondInvitationByUnit=new Map(),secondIssueCount=0,secondInvitationId=null;
const readinessSeen=[];
const original={course:{id:uuid(10000)},snapshot:{id:uuid(10001)}};
const response=(status,data)=>({status,json:async()=>data});
const fetch=async(url,options={})=>{
 const name=url.split('/').at(-1),args=JSON.parse(options.body??'{}');
 if(!options.headers?.['content-profile']){
  assert(schemaReloaded,'capacity RPC readiness begins only after schema reload');
  assert.equal(options.headers?.authorization,'Bearer local-anon');
  const expected=new Set(['shared_teaching_institution_offering_capacity_set_self_api_v1',
   'shared_teaching_institution_offering_capacity_read_self_api_v1',
   'shared_teaching_institution_participant_admit_self_api_v1',
   'shared_teaching_institution_participant_release_seat_self_api_v1']);
  assert(expected.has(name),'unexpected endpoint in capacity readiness check');readinessSeen.push(name);
  return response(403,{code:'42501'}); // exact current-authority denial proves route exists
 }
 if(options.headers['content-profile']!=='public')throw new Error('wrong API profile on signed RPC '+name);
 const token=(options.headers?.Authorization??'').replace(/^Bearer /,'');
 const actor=[...Object.values(actors)].find(x=>x.accessToken===token);
 if(!actor)throw new Error('unrecognized independently signed actor token');
 const routedArgs=name==='shared_teaching_private_study_sealed_unit_read_self_api_v1'&&
   args.p_invitation_id===secondInvitationId&&actor.sub===fixture.otherParticipant.actor.sub&&secondInvitationByUnit.has(args.p_unit_id)
   ?{...args,p_invitation_id:secondInvitationByUnit.get(args.p_unit_id)}:args;
 const result=await fixture.unknown(actor,name,routedArgs);
 let data=result.data;
 if(name==='shared_teaching_scheduled_class_discovery_self_api_v1'&&result.status===200){
  const isSecond=args.p_offering_id===fixture.otherOffering;
  data={...data,sessions:data.sessions.map(row=>({...row,offeringId:isSecond?fixture.otherOffering:fixture.offering,
   offeringLedgerId:uuid(704),ledgerId:uuid(700),invitationId:isSecond?secondInvitationId:uuid(404)}))};
 }
 globalThis.__CAPACITY_RESULTS__.push({name,args: routedArgs,status:result.status,data});
 return response(result.status,data);
};
const execFileSync=(bin,args,options={})=>{
 assert.equal(process.cwd(),${JSON.stringify(overlay)},'driver must run in extracted overlay working directory');
 if(bin==='supabase'){
  assert.deepEqual(args,['status','-o','env']);
  return 'API_URL=http://127.0.0.1:54322\\nDB_URL=postgresql://postgres:postgres@127.0.0.1:54322/postgres\\nANON_KEY=local-anon\\n';
 }
 assert.equal(bin,'psql');
 const joined=args.join(' ');
 assert.match(joined,/127\\.0\\.0\\.1:54322/,'all SQL must target loopback clone');
 if(args.includes('-f')){
  const file=args.at(-1);
  if(file.endsWith('/capacity.sql')){
   assert(!sqlApplied);
   const trace=fixture.rpcTrace;
   assert(trace.filter(x=>x.name==='shared_teaching_institution_unit_issue_self_api_v1'&&x.args.p_offering===fixture.offering).length>=252,
    'all 21 learners have twelve pre-capacity Class invitations before SQL');
   assert(trace.filter(x=>x.name==='shared_teaching_private_study_sealed_unit_read_self_api_v1').length>=252,
    'positive pre-capacity sealed-Class reads precede SQL');
   assert(trace.filter(x=>x.name==='shared_teaching_scheduled_class_discovery_self_api_v1'&&x.args.p_offering_id===fixture.offering).length>=22,
    'pre-capacity schedule witnesses precede SQL');
   assert(trace.filter(x=>x.name==='shared_teaching_private_answer_submit_self_api_v1').length>=21,
    'historical submissions precede the admission boundary');
   const pages=trace.filter(x=>x.name==='shared_teaching_institution_review_inbox_self_api_v1');
   assert(pages.length>=2&&pages.some(x=>x.args.p_before)&&pages.some(x=>!x.args.p_before),
    'all 21 historical submissions were found through bounded inbox pagination');
   sqlApplied=true;
  }
  if(file.endsWith('/postconditions.sql')){assert(schemaReloaded,'postconditions follow schema reload');
   assert.deepEqual([...new Set(readinessSeen)].sort(),[
    'shared_teaching_institution_offering_capacity_read_self_api_v1',
    'shared_teaching_institution_offering_capacity_set_self_api_v1',
    'shared_teaching_institution_participant_admit_self_api_v1',
    'shared_teaching_institution_participant_release_seat_self_api_v1'].sort());postconditions=true;}
  return '';
 }
 if(joined.includes("NOTIFY pgrst, 'reload schema'")){assert(sqlApplied);schemaReloaded=true;return '';}
 if(joined.includes('SELECT p.provolatile')){assert(schemaReloaded);return 'v\\n';}
 if(/update ledger\.occurrence_calendar_bindings/i.test(joined)){
  assert(!sqlApplied,'calendar fixtures precede phase-two SQL');
  fixture.calendarActive=joined.includes("binding_state='active'");calendarMutations++;return '';
 }
 if(joined.includes("jsonb_build_object('admissions'")){readHistoryCalls++;return JSON.stringify(fixture.history());}
 if(joined.includes('select jsonb_agg(row order by id)'))return JSON.stringify(original);
 if(joined.includes('select exists(select 1 from atlas.teaching_course_offering_'))return 'true\\n';
 if(joined.includes('SET ROLE authenticated; UPDATE')){const e=new Error('permission denied');e.stderr=Buffer.from('ERROR: 42501 permission denied');throw e;}
 throw new Error('unexpected private SQL witness: '+joined);
};
const rpc=async(actor,name,args)=>{
 const result=await fixture.unknown(actor,name,args);
 return result;
};
const run=(bin,args,options={})=>{assert.equal(bin,'psql');return execFileSync(bin,args,options);};
const scheduleProbe=async({publicRpc,fixture:scenario,offering,teacherOffer,learnerOffer,setCalendarBindingState})=>{
 assert.equal(offering,fixture.offering);assert.equal(learnerOffer,fixture.baseLearnerOffer);
 const inactive=sessions[0].occurrenceId;setCalendarBindingState(scenario.canonicalLedgerId,inactive,'inactive');
 const hidden=await publicRpc(actors.learner,'shared_teaching_scheduled_class_discovery_self_api_v1',{
  p_offering_id:offering,p_teacher_offer_id:teacherOffer,p_learner_offer_id:learnerOffer});
 assert.equal(hidden.status,200,JSON.stringify({args:fixture.rpcTrace.at(-1),actor:actors.learner}));assert.equal(hidden.data.sessions.length,14,'inactive calendar association is excluded');
 setCalendarBindingState(scenario.canonicalLedgerId,inactive,'active');
 const visible=await publicRpc(actors.learner,'shared_teaching_scheduled_class_discovery_self_api_v1',{
  p_offering_id:offering,p_teacher_offer_id:teacherOffer,p_learner_offer_id:learnerOffer});
 assert.equal(visible.status,200);assert.equal(visible.data.sessions.length,15);
 const unissued=await publicRpc(actors.learner,'shared_teaching_private_study_sealed_unit_read_self_api_v1',{
  p_invitation_id:uuid(9999),p_unit_id:fixture.sealedClasses[0].unitId});
 assert.equal(unissued.status,403);assert.equal(unissued.data.code,'42501');
 return {sessions:sessions.map(x=>({...x,offeringId:offering,offeringLedgerId:uuid(704),
  ledgerId:uuid(700),invitationId:uuid(404)})),occurrenceIds:sessions.map(x=>x.occurrenceId)};
};
globalThis.__TITUS_CAPACITY_REGRESSION_DEPS__={
 inputText:JSON.stringify({api:'http://127.0.0.1:54322',key:'local-anon',db:'postgresql://postgres:postgres@127.0.0.1:54322/postgres',
  actors,canonicalLedgerId:uuid(700),atlasLedgerId:uuid(701),foreignLedgerId:uuid(702),institutionId:uuid(703)}),
 fetch,execFileSync,
 prepareInstitutionScenario:async (input) => ({...input,courseId:uuid(10000),courseVersionId:uuid(10001),
  original:{...fixture.sealedClasses[0],body:fixture.sealedClasses[0].body,scheduleUnits:fixture.sealedClasses,
   snapshotId:fixture.sealedClasses[0].snapshotId},assertOriginsUnchanged:async()=>true}),
 verifySignedEditionRights:async()=>true,
 verifyInstitutionOffering:async()=>{offeringCount++;return offeringCount===1?{offering:fixture.offering,right:uuid(508)}:{offering:fixture.otherOffering,right:uuid(509)};},
 verifyInstitutionParticipation:async({offering})=>{participationCount++;const second=offering===fixture.otherOffering;
  if(second){
   for(const unit of fixture.sealedClasses){
    const issued=await rpc(actors.teacher,'shared_teaching_institution_unit_issue_self_api_v1',{
     p_offering:fixture.otherOffering,p_teacher_offer:fixture.otherTeacherOffer,
     p_learner_offer:fixture.otherParticipant.learnerOfferId,p_unit:unit.unitId,p_request:uuid(9000+secondIssueCount)});
    assert.equal(issued.status,200,'genuine strict second Offering pre-capacity issue');
    secondInvitationByUnit.set(unit.unitId,issued.data.invitationId);
    if(secondIssueCount===0){secondInvitationId=issued.data.invitationId;}
    secondIssueCount++;
   }
   assert.equal(secondIssueCount,12,'one pre-capacity issue per sealed Class');
  }
  return {teacherOffer:{p_request:second?fixture.otherTeacherOffer:fixture.teacherOffer},
   learnerOffer:{p_request:second?fixture.otherParticipant.learnerOfferId:fixture.baseLearnerOffer},
   issued:{invitationId:second?secondInvitationId:uuid(404)}};},
 verifySignedSchedule:scheduleProbe,
 secondOfferingIssueCount:()=>secondIssueCount,
 assertSecondInvitationReused:before=>{assert.equal(before,12,'twelve strict second Offering Class issues precede phase two');
  assert.equal(secondIssueCount,before,'capacity runner reuses prior second Offering issues without duplicate events');},
 verifyPersonalTeachingCompatibility:async({rpc,fixture:scenario,institutionInvitations})=>
  verifyPersonalTeachingCompatibility({rpc,fixture:scenario,institutionInvitations}),
};
`);
try{
 const driver=path.join(overlay,'candidates/shared-titus-institution-delivery-rights-v1/run_institution_scenario.mjs');
 const originalCwd=process.cwd(),originalLog=console.log;
 for(const raceWinner of [0,1]){
  process.env.RACE_WINNER=String(raceWinner);
  process.env.RUN_SIGNED_SCHEDULE_PROBE='1';process.env.RUN_SIGNED_CAPACITY_PROBE='1';process.env.UNIVERSAL_RECURRENCE_PROOF='1';
  process.on('uncaughtException',error=>{process.stderr.write(String(error?.stack??error)+'\n');});
  await import(pathToFileURL(preload).href+'?race='+raceWinner);
  process.chdir(overlay);
  const receipts=[];console.log=(...values)=>receipts.push(values.join(' '));
  try{await import(pathToFileURL(driver).href+'?run='+raceWinner);}
  finally{console.log=originalLog;process.chdir(originalCwd);}
  assert.deepEqual(receipts,[
    'PASS capacity phase-one: 21 independently authenticated and consented learners, pre-capacity invitations, sealed Classes, active calendar bindings, Offering/Class associations, and positive Class/schedule disclosure',
    'PASS signed schedule fixture: authorized recurrence creation and materialization, exact 15-session associations, sealed-Class disclosure, cross-Offering denial, and inactive-binding denial',
    'PASS signed Offering capacity: 21 consented learners, exact 20-place serialized admission, historical custody, explicit release, independent authority termination, and personal teaching compatibility',
    'PASS signed recurrence concurrency, replay, calendar privacy, recurrence discovery, and unauthorized materialization denial'
  ],'exact four connected receipts and order required');
 }
 const receiptCases=spawnSync('python3',['-c',String.raw`
import importlib.util,json,sys
spec=importlib.util.spec_from_file_location("derived_capacity_validator",sys.argv[1])
mod=importlib.util.module_from_spec(spec);spec.loader.exec_module(mod)
phase="PASS capacity phase-one: 21 independently authenticated and consented learners, pre-capacity invitations, sealed Classes, active calendar bindings, Offering/Class associations, and positive Class/schedule disclosure"
schedule="PASS signed schedule fixture: authorized recurrence creation and materialization, exact 15-session associations, sealed-Class disclosure, cross-Offering denial, and inactive-binding denial"
capacity="PASS signed Offering capacity: 21 consented learners, exact 20-place serialized admission, historical custody, explicit release, independent authority termination, and personal teaching compatibility"
recurrence="PASS signed recurrence concurrency, replay, calendar privacy, recurrence discovery, and unauthorized materialization denial"
valid=[phase,schedule,capacity,recurrence]
cases=[("all four ordered",valid,0,True),("missing recurrence",valid[:3],0,False),
 ("missing capacity",[phase,schedule,recurrence],0,False),("duplicate",valid+[recurrence],0,False),
 ("extra output",valid+["PASS unrelated"],0,False),("wrong order",[phase,capacity,schedule,recurrence],0,False),
 ("failed execution",valid,1,False)]
for name,lines,status,accepted in cases:
 try:mod.validate_capacity_receipts(lines,phase,status)
 except AssertionError:
  if accepted:raise SystemExit("valid receipts rejected: "+name)
 else:
  if not accepted:raise SystemExit("invalid receipt set accepted: "+name)
print("PASS exact four-receipt validator: valid ordered set accepted; missing, duplicate, extra, reordered, and failed outputs rejected")
line="TITUS_SCHEDULE_DIAGNOSTIC fixture_assertion=second_offering_exact_fifteen_sessions expected_session_count=15 actual_session_count=30 distinct_occurrence_count=15 missing_expected_occurrence_count=0 unexpected_occurrence_count=0 duplicate_occurrence_count=15"
assert mod.validate_capacity_diagnostics(line)==[line],"bounded approved session diagnostic must be preserved exactly"
for invalid in [line.replace("actual_session_count=30","actual_session_count=3000"),
 line+" invitation_id=00000000-0000-4000-8000-000000000001",
 "TITUS_SCHEDULE_DIAGNOSTIC raw_response=secret"]:
 assert mod.validate_capacity_diagnostics(invalid)==[],"unbounded or non-allowlisted schedule diagnostics must be discarded"
print("PASS bounded schedule diagnostic parser: exact counts retained; identifiers and arbitrary payloads rejected")
`,path.join(overlay,'candidates/shared-titus-institution-delivery-rights-v1/validate-titus-institution-signed-local.py')],{encoding:'utf8'});
 assert.equal(receiptCases.status,0,receiptCases.stderr||receiptCases.stdout);
 console.log(receiptCases.stdout.trim());
 console.log('PASS connected capacity driver: exact extracted scenario, two-phase runner and signed probe completed for both final-place outcomes; loopback, public API profile, fixture ordering, schema reload and exact receipts enforced.');
} finally {rmSync(temp,{recursive:true,force:true});}
