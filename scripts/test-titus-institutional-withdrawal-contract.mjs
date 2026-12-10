import assert from "node:assert/strict";
import {readFile} from "node:fs/promises";
import {createHash} from "node:crypto";
import {pathToFileURL} from "node:url";

const [originalBPath,derivedBPath,originalCPath,derivedCPath]=process.argv.slice(2);
assert(originalBPath&&derivedBPath&&originalCPath&&derivedCPath,"expected original and derived B/C probe paths");
async function gitBlobSha(path){
 const data=await readFile(path);const header=Buffer.from(`blob ${data.length}\0`);
 return createHash("sha1").update(header).update(data).digest("hex");
}
assert.equal(await gitBlobSha(originalBPath),"4eba52e0ce7ac4f6396247d60992013331bad9a7","immutable B participation probe pin");
assert.equal(await gitBlobSha(derivedBPath),"91809706fbe68d9b3c2ab2ac1de56077488a0ee8","derived B participation probe pin");
assert.equal(await gitBlobSha(originalCPath),"9f84a64023b019c85d07926b838bc730139d9333","immutable C participation probe pin");
assert.equal(await gitBlobSha(derivedCPath),"4d057865ab2b66e796edfb39d00c48b5d073e91e","derived C participation probe pin");

async function load(path){ return import(pathToFileURL(path).href+"?run="+Math.random()); }
const modules={
 originalB:await load(originalBPath), derivedB:await load(derivedBPath),
 originalC:await load(originalCPath), derivedC:await load(derivedCPath),
};
const endpoint="shared_teaching_institution_participation_self_api_v1";
const sealed="shared_teaching_private_study_sealed_unit_read_self_api_v1";
const submission="shared_teaching_private_answer_submission_read_self_api_v1";
const inbox="shared_teaching_institution_review_inbox_self_api_v1";
const issueEndpoint="shared_teaching_institution_unit_issue_self_api_v1";
const exactKeys=o=>Object.keys(o).sort();
const expectKeys=(actual,keys,label)=>assert.deepEqual(exactKeys(actual),[...keys].sort(),label+" argument names");

function fixtureState(){
 const fixture={
  administrator:{id:"admin-A",personId:"person-admin"},
  teacher:{id:"teacher-A",personId:"person-teacher"},
  learner:{id:"learner-A",personId:"person-learner"},
  author:{id:"author-A",personId:"person-author"},
  outsider:{id:"outsider-A",personId:"person-outsider"},
  unadmittedRoot:{id:"root-A",personId:"person-unadmitted-root"},
  original:{unitId:"unit-exact",body:"Original Class body",activityId:"activity-exact"},
  courseId:"course-exact",courseVersionId:"version-sealed",
  async assertOriginsUnchanged(){ assert.deepEqual(this.original,originSnapshot,"sealed Original must remain unchanged");this.originChecks++; }, originChecks:0,
 };
 const originSnapshot={...fixture.original};
 return fixture;
}
function fourOriginalEvents(offering){
 return ["teacher-offer","teacher-accept","learner-offer","learner-accept"].map((x,i)=>
  ({offering_id:offering,request_id:"original-"+i,event:x}));
}
function statefulWitnesses(offering,fixture,{race=false}={}){
 let withdrawn=false,revoked=false;
 return {
  setWithdrawn(){withdrawn=true;},setRevoked(){revoked=true;},
  readScope:async(o,teacherOffer,learnerOffer)=>{
   assert.equal(o,offering);assert.equal(teacherOffer,"teacher-offer-request");
   assert.equal(learnerOffer,race?"race-learner-offer-request":"learner-offer-request");
   if(withdrawn)return null;
   return {teacher_person_id:fixture.teacher.personId,learner_person_id:fixture.learner.personId,
    course_id:fixture.courseId,course_version_id:fixture.courseVersionId};
  },
  readEvents:async(o)=>{
   assert.equal(o,offering);
   const rows=fourOriginalEvents(offering);
   if(withdrawn)rows.push({offering_id:o,request_id:"withdraw-ending",event:"withdraw"});
   if(revoked)rows.push({offering_id:o,request_id:"revoke-ending",event:"revoke"});
   return rows;
  },
 };
}

function endingContract(fixture,offering,{fault=null}={}){
 const teacherOffer={p_offering:offering,p_request:"teacher-offer-request",p_action:"offer",p_role:"teacher",
  p_person:fixture.teacher.personId,p_offer:null,p_teacher_offer:null,p_explicit_consent:false};
 const learnerOffer={p_offering:offering,p_request:"learner-offer-request",p_action:"offer",p_role:"learner",
  p_person:fixture.learner.personId,p_offer: null,p_teacher_offer:teacherOffer.p_request,p_explicit_consent:false};
 const issued={invitationId:"invitation-exact"};
 const discovered={submissionId:"submission-exact"};
 const steps=[
  {actor:fixture.teacher,name:endpoint,keys:["p_offering","p_request","p_action","p_role","p_person","p_offer","p_teacher_offer","p_explicit_consent"],check:a=>{
   assert.equal(a.p_offering,offering);assert.equal(a.p_action,"withdraw");assert.equal(a.p_role,"learner");
   assert.equal(a.p_person,fixture.learner.personId);assert.equal(a.p_offer,learnerOffer.p_request);
   assert.equal(a.p_teacher_offer,teacherOffer.p_request);assert.equal(a.p_explicit_consent,false);
  },status:403,code:"42501"},
  ...[fixture.learner,fixture.learner].map(actor=>({actor,name:endpoint,keys:["p_offering","p_request","p_action","p_role","p_person","p_offer","p_teacher_offer","p_explicit_consent"],check:a=>{
   assert.equal(a.p_offering,offering);assert.equal(a.p_action,"withdraw");assert.equal(a.p_role,"learner");
   assert.equal(a.p_person,fixture.learner.personId);assert.equal(a.p_offer,learnerOffer.p_request);
   assert.equal(a.p_teacher_offer,teacherOffer.p_request);assert.equal(a.p_explicit_consent,false);
  },status:200,data:a=>a.p_request})),
  {actor:fixture.learner,name:endpoint,keys:["p_offering","p_request","p_action","p_role","p_person","p_offer","p_teacher_offer","p_explicit_consent"],check:a=>{
   assert.equal(a.p_offering,offering);assert.equal(a.p_action,"accept");assert.equal(a.p_role,"learner");
   assert.equal(a.p_person,fixture.learner.personId);assert.equal(a.p_offer,learnerOffer.p_request);
   assert.equal(a.p_explicit_consent,true);
  },status:403,code:"42501"},
  {actor:fixture.learner,name:sealed,keys:["p_invitation_id","p_unit_id"],check:a=>{
   assert.deepEqual(a,{p_invitation_id:issued.invitationId,p_unit_id:fixture.original.unitId});
  },status:fault==="pgrst202"?404:403,code:fault==="pgrst202"?"PGRST202":"42501"},
  {actor:fixture.teacher,name:submission,keys:["p_submission_id","p_mode"],check:a=>assert.deepEqual(a,{p_submission_id:discovered.submissionId,p_mode:"reviewer"}),status:403,code:"42501"},
  {actor:fixture.teacher,name:inbox,keys:["p_offering","p_teacher_offer"],check:a=>assert.deepEqual(a,{p_offering:offering,p_teacher_offer:teacherOffer.p_request}),status:200,data:{items:[]}},
  {actor:fixture.teacher,name:endpoint,keys:["p_offering","p_request","p_action","p_role","p_person","p_offer","p_teacher_offer","p_explicit_consent"],check:a=>{
   assert.equal(a.p_offering,offering);assert.equal(a.p_action,"revoke");assert.equal(a.p_role,"teacher");
   assert.equal(a.p_person,fixture.teacher.personId);assert.equal(a.p_offer,teacherOffer.p_request);
  },status:403,code:"42501"},
  ...[fixture.administrator,fixture.administrator].map(actor=>({actor,name:endpoint,keys:["p_offering","p_request","p_action","p_role","p_person","p_offer","p_teacher_offer","p_explicit_consent"],check:a=>{
   assert.equal(a.p_offering,offering);assert.equal(a.p_action,"revoke");assert.equal(a.p_role,"teacher");
   assert.equal(a.p_person,fixture.teacher.personId);assert.equal(a.p_offer,teacherOffer.p_request);
  },status:200,data:a=>a.p_request})),
 ];
 if(fault==="wrong_sqlstate")steps[0].code="23505";
 let cursor=0,withdrawn=false,revoked=false;let rpc=(actor,name,args)=>{
  const s=steps[cursor++];assert(s,"unexpected extra RPC: "+name);
  assert.equal(name,s.name,"RPC endpoint signature");assert.equal(actor.id,s.actor.id,"RPC actor");
  expectKeys(args,s.keys,name);s.check(args);
  if(args.p_action==="withdraw"&&s.status===200)withdrawn=true;
  if(args.p_action==="revoke"&&s.status===200)revoked=true;
  return Promise.resolve({status:s.status,data:s.data instanceof Function?s.data(args):s.data??(s.code?{code:s.code}:undefined)});
 };
 const readEvents=async(o)=>{assert.equal(o,offering);const rows=fourOriginalEvents(o);if(withdrawn)rows.push({request_id:"withdraw-ending",event:"withdraw"});if(revoked)rows.push({request_id:"revoke-ending",event:"revoke"});return rows;};
 const readScope=async(o,t,l)=>{assert.equal(o,offering);assert.equal(t,teacherOffer.p_request);assert.equal(l,learnerOffer.p_request);return withdrawn?null:{teacher_person_id:fixture.teacher.personId,learner_person_id:fixture.learner.personId,course_id:fixture.courseId,course_version_id:fixture.courseVersionId};};
 return {rpc,fixture,offering,teacherOffer,learnerOffer,issued,discovered,readEvents,readScope,
  complete(expected=steps.length){assert.equal(cursor,expected,"expected ending operations consumed");if(expected===steps.length){assert.equal(withdrawn,true);assert.equal(revoked,true);}}};
}

async function exerciseEnding(mod,fixture,offering,options={}){
 const c=endingContract(fixture,offering,options);
 try{
  await mod.verifyInstitutionParticipationEnd(c);
  assert.equal(fixture.originChecks,1,"ending scenario checks sealed Originals once");
 }finally{
  c.complete();
 }
}

function raceContract(fixture,offering,issueWins){
 let teacherOfferId=null,learnerOfferId=null;
 let cursor=0,withdrawn=false,revoked=false;
 const expected=[[fixture.administrator,endpoint],[fixture.teacher,endpoint],[fixture.teacher,endpoint],[fixture.learner,endpoint],
  [fixture.teacher,issueEndpoint],[fixture.learner,endpoint],[fixture.teacher,issueEndpoint],[fixture.learner,sealed],
  [fixture.administrator,endpoint],[fixture.administrator,endpoint]];
 const rpc=async(actor,name,args)=>{
  const i=cursor++;const e=expected[i];assert(e,"unexpected race RPC "+name);
  assert.equal(name,e[1],"race RPC endpoint");assert.equal(actor.id,e[0].id,"race RPC actor");
  if(name===issueEndpoint){
   expectKeys(args,["p_offering","p_teacher_offer","p_learner_offer","p_unit","p_request"],name);
   assert.deepEqual(args,{p_offering:offering,p_teacher_offer:teacherOfferId,p_learner_offer:learnerOfferId,p_unit:fixture.original.unitId,p_request:args.p_request});
   assert.match(args.p_request,/^[0-9a-f-]{36}$/i);
   if(i===4&&issueWins)return {status:200,data:{invitationId:"race-invitation"}};
   return {status:403,data:{code:"42501"}};
  }
  if(name===sealed){expectKeys(args,["p_invitation_id","p_unit_id"],name);assert.equal(args.p_unit_id,fixture.original.unitId);if(issueWins)assert.equal(args.p_invitation_id,"race-invitation");else assert.match(args.p_invitation_id,/^[0-9a-f-]{36}$/i);return {status:403,data:{code:"42501"}};}
  expectKeys(args,["p_offering","p_request","p_action","p_role","p_person","p_offer","p_teacher_offer","p_explicit_consent"],name);
  assert.equal(args.p_offering,offering);
  if(i===0){assert.equal(args.p_role,"teacher");assert.equal(args.p_action,"offer");assert.equal(args.p_person,fixture.teacher.personId);assert.equal(args.p_offer,null);assert.equal(args.p_teacher_offer,null);teacherOfferId=args.p_request;}
  else if(i===1){assert.equal(args.p_role,"teacher");assert.equal(args.p_action,"accept");assert.equal(args.p_person,fixture.teacher.personId);assert.equal(args.p_offer,teacherOfferId);assert.equal(args.p_teacher_offer,null);}
  else if(i===2){assert.equal(args.p_role,"learner");assert.equal(args.p_action,"offer");assert.equal(args.p_person,fixture.learner.personId);assert.equal(args.p_offer,null);assert.equal(args.p_teacher_offer,teacherOfferId);learnerOfferId=args.p_request;}
  else if(i===3){assert.equal(args.p_role,"learner");assert.equal(args.p_action,"accept");assert.equal(args.p_person,fixture.learner.personId);assert.equal(args.p_offer,learnerOfferId);assert.equal(args.p_teacher_offer,teacherOfferId);}
  else if(i===5){assert.equal(args.p_role,"learner");assert.equal(args.p_action,"withdraw");assert.equal(args.p_person,fixture.learner.personId);assert.equal(args.p_offer,learnerOfferId);assert.equal(args.p_teacher_offer,teacherOfferId);}
  else {assert.equal(args.p_role,"teacher");assert.equal(args.p_action,"revoke");assert.equal(args.p_person,fixture.teacher.personId);assert.equal(args.p_offer,teacherOfferId);assert.equal(args.p_teacher_offer,null);}
  if(args.p_action==="accept")assert.equal(args.p_explicit_consent,true);else assert.equal(args.p_explicit_consent,false);
  if(args.p_action==="withdraw")withdrawn=true;if(args.p_action==="revoke")revoked=true;
  return {status:200,data:args.p_request};
 };
 const readScope=async(o,t,l)=>{assert.equal(o,offering);assert.equal(t,teacherOfferId);assert.equal(l,learnerOfferId);return withdrawn?null:{teacher_person_id:fixture.teacher.personId,learner_person_id:fixture.learner.personId,course_id:fixture.courseId,course_version_id:fixture.courseVersionId};};
 const readEvents=async(o)=>{assert.equal(o,offering);const rows=fourOriginalEvents(o);if(withdrawn)rows.push({request_id:"withdraw-race",event:"withdraw"});if(revoked)rows.push({request_id:"revoke-race",event:"revoke"});return rows;};
 return {rpc,fixture,offering,readScope,readEvents,finish(){assert.equal(cursor,expected.length);assert.equal(withdrawn,true);assert.equal(revoked,true);assert.equal(fixture.originChecks,1,"race scenario checks sealed Originals once");}};
}

for(const name of ["derivedB","derivedC"]){
 for(const fault of [null,"pgrst202","wrong_sqlstate"]){
  const fixture=fixtureState();const contract=endingContract(fixture,"offering-ending",{fault});
  if(fault===null){await modules[name].verifyInstitutionParticipationEnd(contract);contract.complete();}
  else {await assert.rejects(()=>modules[name].verifyInstitutionParticipationEnd(contract),undefined,
   name+" must fail closed for "+fault);contract.complete(fault==="pgrst202"?5:1);}
 }
}
for(const name of ["originalB","originalC"]){
 const contract=endingContract(fixtureState(),"offering-ending");
 await assert.rejects(()=>modules[name].verifyInstitutionParticipationEnd(contract),undefined,
  name+" must fail strict endpoint-signature validation");
 contract.complete(5);
}
for(const name of ["derivedB","derivedC"]){
 await exerciseEnding(modules[name],fixtureState(),"offering-ending");
 for(const issueWins of [true,false]){
  const fixture=fixtureState();const contract=raceContract(fixture,"offering-race",issueWins);
  await modules[name].verifyCompetingIssueWithdrawal(contract);contract.finish();
 }
}
console.log("PASS strict institutional withdrawal ending and both issue/withdrawal race outcomes for B and C overlays; original probes, PGRST202 and unexpected SQLSTATE rejected");
