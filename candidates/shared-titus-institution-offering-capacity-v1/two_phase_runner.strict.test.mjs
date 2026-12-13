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

function harness({failOverlay=false,receipt=true,inboxMode="normal",readinessMode="normal",catalogMode="normal",signedProbeFailure=false}={}){
  const manager=actor(1),administrator=actor(2),teacher=actor(3),outsider=actor(4),author=actor(6);
  const offering=uid(500),teacherOfferId=uid(501),unit=uid(502),otherOffering=uid(503),otherTeacherOffer=uid(504);
  const otherParticipant={actor:actor(5),learnerOfferId:uid(505),teacherOfferId:otherTeacherOffer,accepted:true};
  const expectedSessions=Array.from({length:15},(_,i)=>({occurrenceId:uid(600+i)}));
  const commands=[],readiness=[],requests=[],invitationRecords=[],calendarRestores=[],stages=[],completedPhases=[],diagnostics=[],recovered=[],catalogWitnesses=[],catalogFailures=[];
  const invitationByOffer=new Map();
  let firstLearnerOffer;
  let editionReads=0;
  const rpc=async(a,name,args={})=>{
    requests.push({actor:a.sub,name,args});
    if(name.startsWith("shared_teaching_institution_offering_capacity_")||name.startsWith("shared_teaching_institution_participant_")||name==="shared_teaching_institution_offering_seat_release_self_api_v1"){
      readiness.push({actor:a.sub,name,args});
      assert.equal(a.accessToken.startsWith("real-local-session-"),true,"readiness actor must have persisted signed local session");
      if(a===outsider){
        const exact={
          shared_teaching_institution_offering_capacity_set_self_api_v1:{p_offering:offering,p_learner_capacity:20,p_request:"00000000-0000-4000-8000-000000000007"},
          shared_teaching_institution_offering_capacity_read_self_api_v1:{p_offering:offering},
          shared_teaching_institution_participant_admit_self_api_v1:{p_offering:offering,p_teacher_offer:teacherOfferId,p_learner_offer:firstLearnerOffer,p_request:"00000000-0000-4000-8000-000000000008"},
          shared_teaching_institution_offering_seat_release_self_api_v1:{p_offering:offering,p_admission_event:uid(9),p_request:"00000000-0000-4000-8000-00000000000a"}
        };
        assert.deepEqual(args,exact[name],"outsider readiness request uses exact valid fixture identities and parameter names");
        return readinessMode==="outsider-success"?{status:200,data:{}}:{status:403,data:{code:"42501"}};
      }
      assert.equal(a,administrator,"only the exact independently signed administrator may read capacity during readiness");
      assert.deepEqual(args,{p_offering:offering});
      if(readinessMode==="pgrst202-once"&&readiness.filter(x=>x.actor===administrator.sub).length===1)return {status:404,data:{code:"PGRST202"}};
      if(readinessMode==="invalid-shape")return {status:200,data:{offeringId:offering,learnerCapacity:5,occupiedLearners:0,remainingPlaces:5,occupancyStatus:"known"}};
      if(readinessMode==="invalid-token")return {status:401,data:{code:"PGRST301"}};
      if(readinessMode==="sql-error")return {status:400,data:{code:"22023"}};
      if(readinessMode==="wrong-profile")return {status:404,data:{code:"PGRST202"}};
      if(readinessMode==="persistent-pgrst202")return {status:404,data:{code:"PGRST202"}};
      if(readinessMode==="transport-failure")throw new TypeError("fictional transport unavailable");
      if(readinessMode==="timeout")return new Promise(()=>{});
      return {status:200,data:{offeringId:offering,learnerCapacity:null,occupiedLearners:0,remainingPlaces:null,occupancyStatus:"known"}};
    }
    if(name==="titus_institution_account_invite_self_api_v1"){
      const invitationId=uid(1000+invitationRecords.length);
      invitationRecords.push({person:a.personId,invitationId});
      return {status:200,data:{invitationId}};
    }
    if(name==="titus_institution_account_accept_self_api_v1")return {status:200,data:{admissionId:uid(1100)}};
    if(name==="titus_account_context_check_self_api_v1")return {status:200,data:{context:{personId:a.personId}}};
    if(name==="shared_teaching_institution_participation_self_api_v1"){
      if(args.p_action==="offer"&&a===teacher&&!firstLearnerOffer)firstLearnerOffer=args.p_request;
      return {status:200,data:{}};
    }
    if(name==="shared_teaching_institution_unit_issue_self_api_v1"){
      let invitationId=invitationByOffer.get(args.p_learner_offer);
      if(!invitationId){invitationId=uid(1200+invitationByOffer.size);invitationByOffer.set(args.p_learner_offer,invitationId);}
      return {status:200,data:{invitationId,snapshotId:uid(704),courseVersionId:uid(703),
        unitId:args.p_unit,eventSequence:requests.length}};
    }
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
      if(catalogMode==="failure"){
        const error=new Error("psql failed");
        error.stderr="psql:postconditions.sql:59: ERROR:  P0001: TITUS_CAPACITY_CATALOG_ASSERTION assertion=rpc_exact_signature operation=shared_teaching_institution_offering_capacity_set_self_api_v1 sqlstate=P0001\\n";
        throw error;
      }
      return catalogMode==="wrong-name"
        ?"PASS capacity RPC identifier catalog witness max_identifier_length=63 rpc_count=3 seat_release_name_bytes=61\n"
        :"PASS capacity RPC identifier catalog witness max_identifier_length=63 rpc_count=4 seat_release_name_bytes=61\n";
    }
    if(name==="psql"&&args.includes("NOTIFY pgrst"))return "";
    if(name==="psql")return "v\n";
    throw new Error("unexpected command " + name);
  };
  const fixture={manager,administrator,teacher,author,outsider,deliveryRightId:uid(5051),canonicalLedgerId:uid(700),offering,teacherOfferId,
    courseVersionId:uid(703),expectedSnapshotId:uid(704),
    sealedUnit:unit,sealedClass:{revisionId:uid(701),activityId:uid(702),body:"fixture"},
    otherOffering,otherTeacherOffer,otherParticipant,expectedSessions};
  const createSignedLocalLearner=async index=>actor(100+index);
  const capacityProbe=async args=>{
    assert(commands.some(x=>x.name==="psql"&&x.args.at(-1)==="/pinned/capacity.sql"),
      "capacity SQL has been applied in phase two");
    assert(commands.some(x=>x.name==="psql"&&x.args.at(-1)==="/pinned/postconditions.sql"),
      "pinned database postconditions have completed before signed acceptance");
    assert.equal(readiness.filter(x=>x.actor===outsider.sub).length,4,"all four outsider denials precede signed acceptance");
    assert.equal(requests.filter(x=>x.name==="shared_teaching_institution_unit_issue_self_api_v1").length,21,
      "pre-capacity material preparation precedes the signed capacity matrix");
    assert.equal(args.participants.length,21);
    assert.equal(typeof args.verifyPersonalTeachingCompatibility,"function",
      "personal compatibility callback must reach the signed acceptance probe");
    assert.equal(args.fixture.author,author,"independent signed author must reach delivery-right revocation proof");
    assert.equal(args.fixture.deliveryRightId,uid(5051),"exact second-Offering right must reach delivery-right revocation proof");
    if(signedProbeFailure)throw new Error("later private witness failed");
    return receipt?{offeringCapacity:20,admittedBeforeWithdrawal:20,competingFinalPlace:true,
      explicitSeatRelease:true,laterAdmissionIsSeparate:true,oldReplayDenied:true,
      samePersonOccupancy:true,unauthorizedDenied:true,offeringIsolation:true,historicalCustody:true,
      institutionAccountAdmissionTermination:true,teacherAppointmentTermination:true,deliveryRightRevocation:true,finalRowStateWitness:true}:{};
  };
  fixture.sealedClasses=[{unitId:unit,revisionId:uid(701),activityId:uid(702),body:"fixture",snapshotId:uid(704)}];
  return {fixture,commands,readiness,requests,stages,completedPhases,diagnostics,recovered,catalogWitnesses,catalogFailures,rpc,command,createSignedLocalLearner,capacityProbe,calendarRestores,get editionReads(){return editionReads;},
    async execute(){return runTwoPhaseSignedCapacityClone({projectDir:"/allocated/clone",dbUrl:db,
      capacitySqlPath:"/pinned/capacity.sql",expectedCapacitySqlSha256:digest,
      postconditionsSqlPath:"/pinned/postconditions.sql",expectedPostconditionsSqlSha256:postDigest,rpc,fixture,
      createSignedLocalLearner,assertLocalLoopback:async()=>true,
      restoreFixtureCalendarBindings:async()=>{calendarRestores.push(true);return true;},readHistory:async()=>readinessMode==="history-mutation"&&readiness.length?{admissions:[uid(999)]}:{admissions:[],capacity:[],releases:[]},
      assertHistoryMutationDenied:async()=>{},command,readBytes:p=>p.endsWith("postconditions.sql")?post:sql,
      readOriginalEditions:async()=>{editionReads++;return {course:{id:uid(901)},sealed:[{snapshotId:uid(902),unit:unit}]};},
      verifyPersonalTeachingCompatibility:async()=>{},pause:async()=>{},readinessOptions:{deadlineMs:10,requestTimeoutMs:2},
      onStage:stage=>stages.push(stage),onPhaseComplete:stage=>completedPhases.push(stage),
      onReadinessDiagnostic:diagnostic=>diagnostics.push(diagnostic),
      onReadinessRecovered:()=>recovered.push(true),
      onCatalogWitness:witness=>catalogWitnesses.push(witness),
      onCatalogFailure:failure=>catalogFailures.push(failure),capacityProbe});}};
}

test("two-phase runner applies only after pre-capacity material, readiness, and exact receipt",async()=>{
  const h=harness();
  const result=await h.execute();
  assert.equal(result.phaseOne.independentConsentedLearners,21);
  assert.equal(result.phaseOne.preCapacityInvitations,21);
  assert.equal(result.phaseTwo.offeringCapacity,20);
  assert.equal(h.editionReads,2,"original Course and sealed edition are witnessed before and after all capacity scenarios");
  assert.equal(h.commands.filter(x=>x.name==="psql"&&x.args.includes("-f")).length,2);
  assert.deepEqual(h.readiness.filter(x=>x.actor===h.fixture.outsider.sub).map(x=>x.name),[
    "shared_teaching_institution_offering_capacity_set_self_api_v1",
    "shared_teaching_institution_offering_capacity_read_self_api_v1",
    "shared_teaching_institution_participant_admit_self_api_v1",
    "shared_teaching_institution_offering_seat_release_self_api_v1"]);
  assert(h.commands.findIndex(x=>x.args.at(-1)==="/pinned/postconditions.sql")<h.commands.findIndex(x=>x.args.some(a=>String(a).includes("NOTIFY pgrst"))));
  assert.deepEqual(h.stages,["capacity-install","capacity-catalog","capacity-schema-reload","capacity-readiness","capacity-signed"]);
  assert.deepEqual(h.completedPhases,["capacity-install","capacity-catalog","capacity-schema-reload","capacity-readiness","capacity-signed"]);
  assert.deepEqual(h.catalogWitnesses,["PASS capacity RPC identifier catalog witness max_identifier_length=63 rpc_count=4 seat_release_name_bytes=61"]);
});

test("two-phase runner stops before signed acceptance after overlay failure",async()=>{
  const h=harness({failOverlay:true});
  await assert.rejects(h.execute(),/overlay application failure/);
  assert.equal(h.commands.filter(x=>x.name==="psql"&&x.args.includes("-f")).length,1);
  assert.equal(h.readiness.length,0);
  assert.deepEqual(h.completedPhases,[]);
});

test("incorrect exact-name catalog witness prevents reload and all signed readiness",async()=>{
  const h=harness({catalogMode:"wrong-name"});
  await assert.rejects(h.execute(),/exact capacity RPC catalog identifier witness required/);
  assert.deepEqual(h.completedPhases,["capacity-install"]);
  assert.equal(h.commands.some(x=>x.args.some(a=>String(a).includes("NOTIFY pgrst"))),false);
  assert.equal(h.readiness.length,0);
});

test("catalog SQLSTATE failure is allowlisted, preserved, and stops before reload",async()=>{
  const h=harness({catalogMode:"failure"});
  await assert.rejects(h.execute(),/capacity catalog postconditions failed/);
  assert.deepEqual(h.catalogFailures,[{
    assertion:"rpc_exact_signature",
    operation:"shared_teaching_institution_offering_capacity_set_self_api_v1",
    sqlstate:"P0001"
  }]);
  assert.deepEqual(h.completedPhases,["capacity-install"]);
  assert.equal(h.commands.some(x=>x.args.some(a=>String(a).includes("NOTIFY pgrst"))),false);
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

for(const mode of ["invalid-token","wrong-profile","sql-error","outsider-success","invalid-shape"]){
 test(`readiness fails closed for ${mode}`,async()=>{
  const h=harness({readinessMode:mode}); await assert.rejects(h.execute());
  assert(h.commands.some(x=>x.args.at(-1)==="/pinned/postconditions.sql"));
  assert(h.commands.some(x=>x.args.some(a=>String(a).includes("NOTIFY pgrst"))));
  assert.equal(h.requests.some(x=>x.name==="shared_teaching_institution_offering_capacity_set_self_api_v1"&&x.actor===h.fixture.administrator.sub),false);
  assert.equal(h.stages.at(-1),"capacity-readiness");
  assert.equal(h.completedPhases.includes("capacity-readiness"),false);
  const expected={"invalid-token":"authentication_failure","wrong-profile":"timeout","sql-error":"database_error",
    "outsider-success":"unexpected_success","invalid-shape":"invalid_response"}[mode];
  assert(h.diagnostics.some(x=>x.classification===expected),`sanitized diagnostic classification ${expected} is reported`);
 });
}
for(const mode of ["persistent-pgrst202","transport-failure","timeout","history-mutation"]){
 test(`readiness stops before acceptance for ${mode}`,async()=>{
  const h=harness({readinessMode:mode});await assert.rejects(h.execute());
  assert.equal(h.commands.some(x=>x.args.at(-1)==="/pinned/postconditions.sql"),true);
  assert.equal(h.commands.some(x=>x.args.some(a=>String(a).includes("NOTIFY pgrst"))),true);
  assert.equal(h.readiness.some(x=>x.actor===h.fixture.outsider.sub),mode==="history-mutation","history mutation is detected only after all four independent denials");
  if(mode!=="history-mutation")assert.equal(h.stages.at(-1),"capacity-readiness");
  const expected={"persistent-pgrst202":"timeout","transport-failure":"transport_failure","timeout":"timeout",
    "history-mutation":"invalid_response"}[mode];
  assert(h.diagnostics.some(x=>x.classification===expected),`sanitized diagnostic classification ${expected} is reported`);
 });
}
test("one exact PGRST202 schema-cache miss retries to signed readiness",async()=>{
 const h=harness({readinessMode:"pgrst202-once"});const result=await h.execute();
 assert.equal(result.phaseTwo.offeringCapacity,20);assert.equal(h.readiness.filter(x=>x.actor===h.fixture.administrator.sub).length,3);
 assert.deepEqual(h.diagnostics.map(x=>x.classification),["schema_cache_not_ready"]);
 assert.deepEqual(h.recovered,[true],"successful authenticated readiness clears transient terminal-failure state");
});
test("recovered PGRST202 remains historical when a later private signed-phase witness fails",async()=>{
 const h=harness({readinessMode:"pgrst202-once",signedProbeFailure:true});
 await assert.rejects(h.execute(),/later private witness failed/);
 assert.deepEqual(h.completedPhases,["capacity-install","capacity-catalog","capacity-schema-reload","capacity-readiness"]);
 assert.deepEqual(h.diagnostics.map(x=>x.classification),["schema_cache_not_ready"]);
 assert.deepEqual(h.recovered,[true],"the earlier cache miss is marked recovered before the signed-phase failure");
 assert.equal(h.stages.at(-1),"capacity-signed");
});
