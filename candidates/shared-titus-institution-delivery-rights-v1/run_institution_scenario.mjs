import assert from "node:assert/strict";
import {randomUUID} from "node:crypto";
import {readFileSync} from "node:fs";
import {execFileSync} from "node:child_process";
import {prepareInstitutionScenario,verifyInstitutionOffering} from "./signed_institution_setup.mjs";
import {verifyInstitutionParticipation,verifyInstitutionParticipationEnd,verifyPersonalTeachingCompatibility,verifyCompetingIssueWithdrawal} from "./signed_participation_probe.mjs";
import {verifySignedEditionRights} from "./signed_rights_probe.mjs";
import {verifySignedSchedule,verifyWithdrawnSchedule,verifyRevokedDeliveryRightSchedule} from "../shared-teaching-offering-occurrence-v1/signed_schedule_probe.mjs";
let stage="startup", operation="none", status=0, code="none";
process.on("uncaughtException", error => {
 const site=String(error?.stack??"").split("\n").find(line=>/^\s+at .*\.mjs:\d+:\d+\)?$/.test(line));
 const frame=site?.match(/([a-z0-9_.-]+\.mjs):(\d+):\d+/i);
 console.error(`TITUS_DIAGNOSTIC stage=${stage} operation=${operation} status=${status} code=${code} site=${frame?frame[1]+":"+frame[2]:"none"}`);
 process.exitCode=1;
});
const {api,key,db,actors,canonicalLedgerId,atlasLedgerId,foreignLedgerId,institutionId}=JSON.parse(readFileSync(0,"utf8"));
assert.match(api,/^http:\/\/127\.0\.0\.1:[0-9]+$/);
assert.match(db,/^postgresql:\/\/postgres:postgres@127\.0\.0\.1:[0-9]+\/postgres$/);
const uuid=s=>{assert.match(s,/^[0-9a-f-]{36}$/);return s};
async function request(actor,name,params,profile){
 assert.match(name,/^[a-z0-9_]+$/);
 operation=name; status=0; code="none";
 const r=await fetch(api+"/rest/v1/rpc/"+name,{method:"POST",redirect:"error",headers:{
  apikey:key,Authorization:"Bearer "+actor.accessToken,"content-type":"application/json","content-profile":profile
 },body:JSON.stringify(params)});
 status=r.status;
 const data=await r.json();
 if(typeof data?.code==="string" && /^[A-Z0-9]{5,8}$/.test(data.code))code=data.code;
 return {status,data};
}
const rpc=(actor,name,params)=>request(actor,name,params,"public");
const witness=sql=>JSON.parse(execFileSync("psql",[db,"-X","-At","-v","ON_ERROR_STOP=1","-c",sql],{
 encoding:"utf8",env:{...process.env,PGOPTIONS:"-c default_transaction_read_only=on"}
}).trim());
const readOffering=id=>witness("select to_jsonb(o) from atlas.teaching_course_offerings o where id='"+uuid(id)+"'");
const captureOriginal=(a,b)=>witness("select jsonb_agg(row order by id) from (select c.id,jsonb_build_object('course',to_jsonb(c),'sealed',to_jsonb(s)) row from atlas.teaching_courses c join atlas.teaching_course_version_curriculum_snapshots s on s.course_id=c.id where c.id in ('"+uuid(a.courseId)+"','"+uuid(b.courseId)+"')) q");
stage="setup";
const fixture=await prepareInstitutionScenario({rpc,...actors,canonicalLedgerId,atlasLedgerId,foreignLedgerId,institutionId,
 captureOriginal,assertOriginal:(before,a,b)=>assert.deepEqual(captureOriginal(a,b),before),
 async activateTeaching(actor,id){
  const create=await request(actor,"create_capability_activation_self_api_v1",{p_ledger_id:id,p_capability_key:"teaching",
   p_capability_version:1,p_subject_ledger_id:id,p_subject_kind:"ledger",p_subject_id:id,p_subject_key:null,p_subject_path:null},"atlas");
  assert.equal(create.status,200,"signed Teaching activation create");
  const activationId=create.data.capabilityActivationId??create.data.activationId;
  assert(activationId,"exact activation receipt required");
  const active=await request(actor,"transition_capability_activation_self_api_v1",{p_capability_activation_id:activationId,p_to_state:"active",p_reason:"Protected fictional institutional fixture"},"atlas");
  assert.equal(active.status,200,"signed Teaching activation transition");
 }});
stage="rights";
await verifySignedEditionRights({...fixture,rpc});
stage="offering";
const firstOfferingResult=await verifyInstitutionOffering({rpc,fixture,readOffering});
const {offering}=firstOfferingResult;
const readEvents=id=>witness("select coalesce(jsonb_agg(to_jsonb(e) order by e.recorded_at,e.request_id),'[]') from atlas.teaching_institution_participation_events_v1 e where e.offering_id='"+uuid(id)+"'");
// This private probe checks only the saved relation. Public command assertions above
// use independent signed actors; this witness makes no data changes.
const readScope=(offeringId,teacherOffer,learnerOffer)=>{
 const sql="select to_jsonb(s) from atlas.require_titus_offering_participation_v1('"+
  uuid(offeringId)+"','"+uuid(teacherOffer)+"','"+uuid(learnerOffer)+"') s";
 try {
  const result=execFileSync("psql",[db,"-X","-At","-v","ON_ERROR_STOP=1","-c","\\set VERBOSITY verbose","-c",sql],
   {encoding:"utf8",stdio:["ignore","pipe","pipe"]});
  return JSON.parse(result.trim());
 } catch(error) {
  if(/ERROR:\\s+42501:/.test(error.stderr??""))return null;
  throw new Error("unexpected exact participation scope witness failure");
 }
};
stage="participation";
const first=await verifyInstitutionParticipation({rpc,fixture,offering,readEvents,readScope,deferEnding:true});
stage="offering2";
const secondOffering=await verifyInstitutionOffering({rpc,fixture,readOffering});
stage="participation2";
const second=await verifyInstitutionParticipation({rpc,fixture,offering:secondOffering.offering,readEvents,readScope,deferEnding:true});

assert.notEqual(first.issued.invitationId,second.issued.invitationId,"same learner and Course receive distinct Offering invitations");
let scheduleProbeResult=null;
if(process.env.RUN_SIGNED_SCHEDULE_PROBE==="1"){
 stage="scheduled-teaching";
 const scheduleFixture=JSON.parse(readFileSync(new URL("../shared-teaching-offering-occurrence-v1/fixture.json",import.meta.url),"utf8"));
 const setCalendarBindingState=(ledgerId,occurrenceId,state)=>{
  assert(db.startsWith("postgresql://postgres:postgres@127.0.0.1:")&&db.endsWith("/postgres"),"fixture mutation is local-loopback only");
  assert(["active","inactive"].includes(state));
  execFileSync("psql",[db,"-X","-v","ON_ERROR_STOP=1","-c",
   "update ledger.occurrence_calendar_bindings set binding_state='"+state+"' where ledger_id='"+uuid(ledgerId)+"' and occurrence_id='"+uuid(occurrenceId)+"'"],
   {encoding:"utf8",stdio:"pipe"});
 };
 scheduleProbeResult=await verifySignedSchedule({request,publicRpc:rpc,fixture,offering,
  teacherOffer:first.teacherOffer.p_request,learnerOffer:first.learnerOffer.p_request,
  otherOffering:secondOffering.offering,otherTeacherOffer:second.teacherOffer.p_request,
  otherLearnerOffer:second.learnerOffer.p_request,sessions:scheduleFixture.sessions,
  readClassText:async unitId=>{
   const item=fixture.original.scheduleUnits.find(x=>x.unitId===unitId);
   assert(item,"sealed Class source fixture exists");
   return item.body;
  },setCalendarBindingState});
}
stage="isolation";
const denyCross=async(actor,name,params)=>{
 const result=await rpc(actor,name,params);
 assert.equal(result.status,403,"cross-Offering "+name);
 assert.equal(result.data?.code,"42501");
};
const delivery="shared_teaching_institution_delivery_self_api_v1";
await denyCross(actors.teacher,delivery,{p_offering:offering,p_teacher_offer:second.teacherOffer.p_request});
await denyCross(actors.teacher,delivery,{p_offering:secondOffering.offering,p_teacher_offer:first.teacherOffer.p_request});
const issue="shared_teaching_institution_unit_issue_self_api_v1";
const issueArgs=(offeringId,part)=>({p_offering:offeringId,p_teacher_offer:part.teacherOffer.p_request,
 p_learner_offer:part.learnerOffer.p_request,p_unit:fixture.original.unitId,p_request:randomUUID()});
await denyCross(actors.teacher,issue,issueArgs(offering,second));
await denyCross(actors.teacher,issue,issueArgs(secondOffering.offering,first));
stage="personal";
await verifyPersonalTeachingCompatibility({rpc,fixture,institutionInvitations:[first.issued.invitationId,second.issued.invitationId]});
stage="ending";
await verifyInstitutionParticipationEnd({rpc,fixture,offering,teacherOffer:first.teacherOffer,learnerOffer:first.learnerOffer,
 issued:first.issued,discovered:{submissionId:first.submissionId},readEvents,readScope});
await verifyInstitutionParticipationEnd({rpc,fixture,offering:secondOffering.offering,teacherOffer:second.teacherOffer,
 learnerOffer:second.learnerOffer,issued:second.issued,discovered:{submissionId:second.submissionId},readEvents,readScope});
stage="offering3";
const raceOffering=await verifyInstitutionOffering({rpc,fixture,readOffering});
stage="race";
await verifyCompetingIssueWithdrawal({rpc,fixture,offering:raceOffering.offering,readEvents,readScope});
if(process.env.RUN_SIGNED_SCHEDULE_PROBE==="1"){
 stage="withdrawn-schedule";
 await verifyWithdrawnSchedule({publicRpc:rpc,fixture,offering,
  teacherOffer:first.teacherOffer.p_request,learnerOffer:first.learnerOffer.p_request});
 stage="revoked-schedule-right";
 const firstBind=scheduleProbeResult?.revokeBindArgs;
 assert(firstBind,"signed schedule probe returns a candidate bind request for revoked-right check");
 await verifyRevokedDeliveryRightSchedule({request,publicRpc:rpc,fixture,
  deliveryRightId:firstOfferingResult.right,offering,
  teacherOffer:first.teacherOffer.p_request,learnerOffer:first.learnerOffer.p_request,
  bindArgs:{...firstBind,p_request_id:randomUUID()}});
}
const baseReceipt="PASS signed institutional rights, personal compatibility, two-Offering isolation, issuance, private writing, submission discovery, feedback, withdrawal and competing issue/withdrawal";
console.log(process.env.RUN_SIGNED_SCHEDULE_PROBE==="1"?baseReceipt+"; signed scheduling acceptance passed":baseReceipt);