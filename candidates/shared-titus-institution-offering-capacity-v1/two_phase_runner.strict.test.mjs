import test from "node:test";
import assert from "node:assert/strict";
import {createHash} from "node:crypto";
import {runTwoPhaseSignedCapacityClone} from "./run_signed_capacity_clone.mjs";

const db="postgresql://postgres:postgres@127.0.0.1:55432/postgres";
const api="http://127.0.0.1:54321";
const sql=Buffer.from("BEGIN; -- exact fictional capacity overlay\nCOMMIT;\n");
const digest=createHash("sha256").update(sql).digest("hex");
const post=Buffer.from("DO $p$ BEGIN PERFORM 1; END $p$;\n");
const postDigest=createHash("sha256").update(post).digest("hex");
const uid=n=>`00000000-0000-4000-8000-${String(n).padStart(12,"0")}`;
const actor=n=>({sub:`persisted-auth-${n}`,accessToken:`real-local-session-${n}`,personId:uid(n)});

function harness({failOverlay=false,receipt=true,inboxMode="normal"}={}){
  const manager=actor(1),administrator=actor(2),teacher=actor(3),outsider=actor(4),author=actor(6);
  const offering=uid(500),teacherOfferId=uid(501),unit=uid(502),otherOffering=uid(503),otherTeacherOffer=uid(504);
  const otherParticipant={actor:actor(5),learnerOfferId:uid(505),teacherOfferId:otherTeacherOffer,accepted:true};
  const expectedSessions=Array.from({length:15},(_,i)=>({occurrenceId:uid(600+i)}));
  const commands=[],readiness=[],requests=[],invitationRecords=[],calendarRestores=[];
  let editionReads=0;
  const rpc=async(a,name,args={})=>{
    requests.push({actor:a.sub,name,args});
    if(name==="titus_institution_account_invite_self_api_v1"){
      const invitationId=uid(1000+invitationRecords.length);
      invitationRecords.push({person:a.personId,invitationId});
      return {status:200,data:{invitationId}};
    }
    if(name==="titus_institution_account_accept_self_api_v1")return {status:200,data:{admissionId:uid(1100)}};
    if(name==="titus_account_context_check_self_api_v1")return {status:200,data:{context:{personId:a.personId}}};
    if(name==="shared_teaching_institution_participation_self_api_v1")return {status:200,data:{}};
    if(name==="shared_teaching_institution_unit_issue_self_api_v1")return {status:200,data:{
      invitationId:uid(1200+requests.length),snapshotId:uid(1300),eventSequence:requests.length
    }};
    if(name==="shared_teaching_private_study_answer_save_self_api_v1")return {status:200,data:{answerRevisionId:uid(1400+requests.length)}};
    if(name==="shared_teaching_private_answer_submit_self_api_v1")return {status:200,data:{}};
    if(name==="shared_teaching_private_study_sealed_unit_read_self_api_v1")return {status:200,data:{unit:{text:"fixture"}}};
    if(name==="shared_teaching_scheduled_class_discovery_self_api_v1")return {status:200,data:{sessions:expectedSessions}};
    if(name==="shared_teaching_institution_review_inbox_self_api_v1"){
      assert.equal(args.p_offering,offering,"inbox remains exact-Offering scoped");
      assert.equal(args.p_teacher_offer,teacherOfferId,"inbox remains exact-appointment scoped");
      const created=requests.filter(x=>x.name==="shared_teaching_private_study_answer_save_self_api_v1")
        .map((x,i)=>({answerRevisionId:uid(1401+requests.indexOf(x)),submissionId:uid(1500+i)}));
      // inherited baseline submission is allowed outside the 21 requested revisions
      const baseline={answerRevisionId:uid(1998),submissionId:uid(1999)};
      const all=[baseline,...created];
      if(inboxMode==="oversized")return {status:200,data:{items:all,more:false}};
      if(args.p_before===undefined||args.p_before===null)return {status:200,data:{items:all.slice(0,20),more:true}};
      if(inboxMode==="repeated-cursor"){
        const cursor=all[19].submissionId;
        return {status:200,data:{items:[...all.slice(20),...Array.from({length:17},(_,i)=>({answerRevisionId:uid(3000+i),submissionId:uid(3100+i)})),{answerRevisionId:uid(1998),submissionId:cursor}],more:true}};
      }
      const index=all.findIndex(x=>x.submissionId===args.p_before);
      assert.notEqual(index,-1,"cursor is the final submission ID from the previous page");
      return {status:200,data:{items:all.slice(index+1,index+21),more:index+21<all.length}};
    }
    assert.fail(`unexpected phase-one RPC ${name}`);
  };
  const command=(name,args,opts)=>{
    commands.push({name,args});
    if(name==="supabase")return `API_URL=${api}\nDB_URL=${db}\nANON_KEY=local-anon-key\n`;
    if(name==="psql"&&args.at(-1)==="/pinned/capacity.sql"){
      assert.equal(invitationRecords.length,21,"all 21 independent account identities exist before overlay application");
      assert.equal(requests.filter(x=>x.name==="shared_teaching_institution_unit_issue_self_api_v1").length,21,
        "all pre-capacity invitations exist before overlay application");
      assert.equal(calendarRestores.length,1,"calendar fixture must be restored before phase-two SQL");
      assert.equal(requests.filter(x=>x.name==="shared_teaching_private_study_sealed_unit_read_self_api_v1").length,21,
        "positive sealed-Class reads happen before phase-two SQL");
      if(failOverlay)throw new Error("overlay application failure");
      return "";
    }
    if(name==="psql"&&args.at(-1)==="/pinned/postconditions.sql"){
      assert.equal(readiness.length,4,"postconditions run only after the new RPC schema is ready");
      return "";
    }
    if(name==="psql"&&args.includes("NOTIFY pgrst"))return "";
    if(name==="psql")return "v\n";
    throw new Error("unexpected command " + name);
  };
  const fetchImpl=async(url,init)=>{
    readiness.push({url,init});
    return {status:403,json:async()=>({code:"42501"})};
  };
  const fixture={manager,administrator,teacher,author,outsider,deliveryRightId:uid(5051),canonicalLedgerId:uid(700),offering,teacherOfferId,
    sealedUnit:unit,sealedClass:{revisionId:uid(701),activityId:uid(702),body:"fixture"},
    otherOffering,otherTeacherOffer,otherParticipant,expectedSessions};
  const createSignedLocalLearner=async index=>actor(100+index);
  const capacityProbe=async args=>{
    assert(commands.some(x=>x.name==="psql"&&x.args.at(-1)==="/pinned/capacity.sql"),
      "capacity SQL has been applied in phase two");
    assert(commands.some(x=>x.name==="psql"&&x.args.at(-1)==="/pinned/postconditions.sql"),
      "pinned database postconditions have completed before signed acceptance");
    assert.equal(readiness.length,4,"all capacity RPCs resolved through PostgREST before signed acceptance");
    assert.equal(requests.filter(x=>x.name==="shared_teaching_institution_unit_issue_self_api_v1").length,21,
      "pre-capacity material preparation precedes the signed capacity matrix");
    assert.equal(args.participants.length,21);
    assert.equal(typeof args.verifyPersonalTeachingCompatibility,"function",
      "personal compatibility callback must reach the signed acceptance probe");
    assert.equal(args.fixture.author,author,"independent signed author must reach delivery-right revocation proof");
    assert.equal(args.fixture.deliveryRightId,uid(5051),"exact second-Offering right must reach delivery-right revocation proof");
    return receipt?{offeringCapacity:20,admittedBeforeWithdrawal:20,competingFinalPlace:true,
      explicitSeatRelease:true,laterAdmissionIsSeparate:true,oldReplayDenied:true,
      samePersonOccupancy:true,unauthorizedDenied:true,offeringIsolation:true,historicalCustody:true,
      institutionAccountAdmissionTermination:true,teacherAppointmentTermination:true,deliveryRightRevocation:true,finalRowStateWitness:true}:{};
  };
  fixture.sealedClasses=[{unitId:unit,revisionId:uid(701),activityId:uid(702),body:"fixture"}];
  return {fixture,commands,readiness,requests,rpc,command,fetchImpl,createSignedLocalLearner,capacityProbe,calendarRestores,get editionReads(){return editionReads;},
    async execute(){return runTwoPhaseSignedCapacityClone({projectDir:"/allocated/clone",dbUrl:db,
      capacitySqlPath:"/pinned/capacity.sql",expectedCapacitySqlSha256:digest,
      postconditionsSqlPath:"/pinned/postconditions.sql",expectedPostconditionsSqlSha256:postDigest,rpc,fixture,
      createSignedLocalLearner,assertLocalLoopback:async()=>true,
      restoreFixtureCalendarBindings:async()=>{calendarRestores.push(true);return true;},readHistory:async()=>({}),
      assertHistoryMutationDenied:async()=>{},command,readBytes:p=>p.endsWith("postconditions.sql")?post:sql,
      readOriginalEditions:async()=>{editionReads++;return {course:{id:uid(901)},sealed:[{snapshotId:uid(902),unit:unit}]};},
      verifyPersonalTeachingCompatibility:async()=>{},fetchImpl,pause:async()=>{},capacityProbe});}};
}

test("two-phase runner applies only after pre-capacity material, readiness, and exact receipt",async()=>{
  const h=harness();
  const result=await h.execute();
  assert.equal(result.phaseOne.independentConsentedLearners,21);
  assert.equal(result.phaseOne.preCapacityInvitations,21);
  assert.equal(result.phaseTwo.offeringCapacity,20);
  assert.equal(h.editionReads,2,"original Course and sealed edition are witnessed before and after all capacity scenarios");
  assert.equal(h.commands.filter(x=>x.name==="psql"&&x.args.includes("-f")).length,2);
  assert.deepEqual(h.readiness.map(x=>x.url.split("/rpc/")[1]),[
    "shared_teaching_institution_offering_capacity_set_self_api_v1",
    "shared_teaching_institution_offering_capacity_read_self_api_v1",
    "shared_teaching_institution_participant_admit_self_api_v1",
    "shared_teaching_institution_participant_release_seat_self_api_v1"]);
});

test("two-phase runner stops before signed acceptance after overlay failure",async()=>{
  const h=harness({failOverlay:true});
  await assert.rejects(h.execute(),/overlay application failure/);
  assert.equal(h.commands.filter(x=>x.name==="psql"&&x.args.includes("-f")).length,1);
  assert.equal(h.readiness.length,0);
});

test("missing exact acceptance receipt cannot be reported as success",async()=>{
  const h=harness({receipt:false});
  await assert.rejects(h.execute(),/exact signed capacity acceptance receipt missing offeringCapacity/);
});

test("institution inbox rejects pages over twenty items",async()=>{
  const h=harness({inboxMode:"oversized"});
  await assert.rejects(h.execute(),/canonical twenty-item limit/);
  assert.equal(h.commands.filter(x=>x.name==="psql"&&x.args.at(-1)==="/pinned/capacity.sql").length,0);
});

test("institution inbox rejects repeated continuation cursors",async()=>{
  const h=harness({inboxMode:"repeated-cursor"});
  await assert.rejects(h.execute(),/cursor must not repeat/);
  assert.equal(h.commands.filter(x=>x.name==="psql"&&x.args.at(-1)==="/pinned/capacity.sql").length,0);
});
