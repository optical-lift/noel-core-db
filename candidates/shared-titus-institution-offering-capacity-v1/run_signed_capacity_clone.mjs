// Two-phase signed Offering-capacity validation on the existing disposable clone.
// Phase 1 establishes real fictional identities, consent, and pre-capacity invitations.
// Phase 2 applies the held capacity overlay and exercises the signed authority APIs.
import assert from "node:assert/strict";
import {execFileSync} from "node:child_process";
import {createHash} from "node:crypto";
import {readFileSync} from "node:fs";
import path from "node:path";
import {prepareSignedCapacityLearners,preparePreCapacityStudyInvitations} from "./prepare_signed_capacity_learners.mjs";
import {verifyOfferingCapacity} from "./signed_capacity_probe.mjs";

function parseCliEnv(text){
  const values={};
  for(const line of text.split(/\r?\n/)){
    const i=line.indexOf("=");
    if(i>0) values[line.slice(0,i).trim()]=line.slice(i+1).trim().replace(/^["']|["']$/g,"");
  }
  return values;
}
function assertLoopbackDatabase(dbUrl){
  assert.match(dbUrl,/^postgres(?:ql)?:\/\/[^@]+@127\.0\.0\.1:[0-9]+\/postgres$/,
    "capacity clone must use loopback Postgres only");
}
const CAPACITY_ENDPOINTS={
  set:"shared_teaching_institution_offering_capacity_set_self_api_v1",
  read:"shared_teaching_institution_offering_capacity_read_self_api_v1",
  admit:"shared_teaching_institution_participant_admit_self_api_v1",
  release:"shared_teaching_institution_offering_seat_release_self_api_v1"
};
const CATALOG_ASSERTION_OPERATIONS={
  capacity_column:["none"],capacity_constraint:["none"],
  rpc_identifier_length:[
    "shared_teaching_institution_offering_capacity_set_self_api_v1",
    "shared_teaching_institution_offering_capacity_read_self_api_v1",
    "shared_teaching_institution_participant_admit_self_api_v1",
    "shared_teaching_institution_offering_seat_release_self_api_v1"
  ],
  rpc_exact_signature:[
    "shared_teaching_institution_offering_capacity_set_self_api_v1",
    "shared_teaching_institution_offering_capacity_read_self_api_v1",
    "shared_teaching_institution_participant_admit_self_api_v1",
    "shared_teaching_institution_offering_seat_release_self_api_v1"
  ],
  obsolete_release_identifier:["shared_teaching_institution_offering_seat_release_self_api_v1"],
  authenticated_execute:[
    "shared_teaching_institution_offering_capacity_set_self_api_v1(uuid,integer,uuid)",
    "shared_teaching_institution_offering_capacity_read_self_api_v1(uuid)",
    "shared_teaching_institution_participant_admit_self_api_v1(uuid,uuid,uuid,uuid)",
    "shared_teaching_institution_offering_seat_release_self_api_v1(uuid,uuid,uuid)"
  ],
  anonymous_nonexecution:[
    "shared_teaching_institution_offering_capacity_set_self_api_v1(uuid,integer,uuid)",
    "shared_teaching_institution_offering_capacity_read_self_api_v1(uuid)",
    "shared_teaching_institution_participant_admit_self_api_v1(uuid,uuid,uuid,uuid)",
    "shared_teaching_institution_offering_seat_release_self_api_v1(uuid,uuid,uuid)"
  ],
  function_volatility:[
    "shared_teaching_scheduled_class_discovery_self_api_v1",
    "shared_teaching_institution_offering_capacity_read_self_api_v1"
  ],
  history_rls:[
    "atlas.teaching_course_offering_capacity_events_v1",
    "atlas.teaching_course_offering_admission_events_v1",
    "atlas.teaching_course_offering_seat_release_events_v1"
  ],
  history_acl:[
    "atlas.teaching_course_offering_capacity_events_v1",
    "atlas.teaching_course_offering_admission_events_v1",
    "atlas.teaching_course_offering_seat_release_events_v1"
  ],
  append_only_trigger:[
    "atlas.teaching_course_offering_capacity_events_v1",
    "atlas.teaching_course_offering_admission_events_v1",
    "atlas.teaching_course_offering_seat_release_events_v1"
  ],
  foreign_key_integrity:["seat_release_admission","admission_learner_offer"],
  occupancy_index:["offering_learner_person"],
  historical_person_re_admission:["occupancy_index"]
};
function parseCapacityCatalogFailure(stderr){
  const matches=[...String(stderr??"").matchAll(/ERROR:\s+([0-9A-Z]{5}):\s+TITUS_CAPACITY_CATALOG_ASSERTION assertion=([a-z_]+) operation=([a-z0-9_.(),]+) sqlstate=([0-9A-Z]{5})/g)];
  if(matches.length!==1)return null;
  const [,actualSqlstate,assertion,operation,messageSqlstate]=matches[0];
  if(actualSqlstate!==messageSqlstate||!CATALOG_ASSERTION_OPERATIONS[assertion]?.includes(operation))return null;
  return {assertion,operation,sqlstate:actualSqlstate};
}
const readinessClass=(status,body)=>{
  const code=typeof body?.code==="string"&&/^(?:[A-Z0-9]{5,8}|PGRST[0-9]{3})$/.test(body.code)?body.code:"none";
  if(code==="PGRST202")return {code,classification:"schema_cache_not_ready"};
  if(status===401||code==="JWT"||code==="PGRST301")return {code,classification:"authentication_failure"};
  if(status===403&&code==="42501")return {code,classification:"unexpected_authority_response"};
  if(status>=200&&status<300)return {code,classification:"unexpected_success"};
  if(status===0)return {code,classification:"transport_failure"};
  return {code,classification:"database_error"};
};
async function authenticatedCapacityReadiness({rpc,fixture,readHistory,report=()=>{},deadlineMs=30000,
  requestTimeoutMs=2000,now=()=>Date.now(),pause=ms=>new Promise(resolve=>setTimeout(resolve,ms))}={}){
  const admin=fixture.administrator,outsider=fixture.outsider;
  assert(admin?.accessToken&&outsider?.accessToken,"signed administrator and outsider sessions required for readiness");
  const historyBefore=await readHistory([fixture.offering,fixture.otherOffering]);
  const releaseProbe="00000000-0000-4000-8000-000000000009";
  const endpoints=[
    ["set",CAPACITY_ENDPOINTS.set,{p_offering:fixture.offering,p_learner_capacity:20,p_request:"00000000-0000-4000-8000-000000000007"}],
    ["read",CAPACITY_ENDPOINTS.read,{p_offering:fixture.offering}],
    ["admit",CAPACITY_ENDPOINTS.admit,{p_offering:fixture.offering,p_teacher_offer:fixture.teacherOfferId,
      p_learner_offer:fixture.learnerOfferId,p_request:"00000000-0000-4000-8000-000000000008"}],
    ["release",CAPACITY_ENDPOINTS.release,{p_offering:fixture.offering,p_admission_event:releaseProbe,
      p_request:"00000000-0000-4000-8000-00000000000a"}]
  ];
  assert(!JSON.stringify(historyBefore).includes(releaseProbe),"readiness release probe UUID must be absent from fictional history");
  let attempt=0,ready=false,last={endpoint:CAPACITY_ENDPOINTS.read,actor_role:"administrator",http_status:0,code:"none",classification:"timeout"};
  const boundedCall=async(actor,name,args)=>Promise.race([
    rpc(actor,name,args),new Promise((_,reject)=>setTimeout(()=>reject(Object.assign(new Error("timeout"),{readinessTimeout:true})),requestTimeoutMs))
  ]);
  const until=now()+deadlineMs;
  while(now()<until){
    attempt++;
    try{
      const res=await boundedCall(admin,CAPACITY_ENDPOINTS.read,{p_offering:fixture.offering});
      if(res?.status===200){
        const d=res.data;
        if(!(d&&d.offeringId===fixture.offering&&d.learnerCapacity===null&&d.occupiedLearners===0&&
          d.remainingPlaces===null&&d.occupancyStatus==="known")){
          last={endpoint:CAPACITY_ENDPOINTS.read,actor_role:"administrator",http_status:200,code:"none",classification:"invalid_response"};report(last,attempt);
          throw Object.assign(new Error("capacity read returned an invalid readiness shape"),{readiness:last});
        }
        ready=true;break;
      }
      const c=readinessClass(res?.status??0,res?.data);
      last={endpoint:CAPACITY_ENDPOINTS.read,actor_role:"administrator",http_status:res?.status??0,...c};
      report(last,attempt);
      if(c.classification!=="schema_cache_not_ready")throw Object.assign(new Error("capacity RPC readiness rejected"),{readiness:last});
    }catch(error){
      if(error?.readiness)throw error;
      if(error?.readinessTimeout){last={endpoint:CAPACITY_ENDPOINTS.read,actor_role:"administrator",http_status:0,code:"none",classification:"timeout"};report(last,attempt);}
      else {last={endpoint:CAPACITY_ENDPOINTS.read,actor_role:"administrator",http_status:0,code:"none",classification:"transport_failure"};report(last,attempt);}
    }
    if(now()<until)await pause(Math.min(250,Math.max(0,until-now())));
  }
  if(!ready){
    const diagnostic={...last,classification:last.classification==="schema_cache_not_ready"?"timeout":last.classification};
    if(diagnostic.classification==="timeout")report(diagnostic,attempt);
    throw Object.assign(new Error("capacity signed readiness timed out"),{readiness:diagnostic});
  }
  for(const [role,name,args] of endpoints){
    attempt++;
    let res;
    try{res=await boundedCall(outsider,name,args);}catch(error){
      const diagnostic={endpoint:name,actor_role:"outsider",attempt,http_status:0,code:"none",classification:error?.readinessTimeout?"timeout":"transport_failure"};
      report(diagnostic,attempt);throw Object.assign(new Error("capacity outsider readiness transport failed"),{readiness:diagnostic});
    }
    const code=typeof res?.data?.code==="string"&&/^[A-Z0-9]{5,8}$/.test(res.data.code)?res.data.code:"none";
    if(res?.status!==403||code!=="42501"){
      const c=readinessClass(res?.status??0,res?.data);
      const diagnostic={endpoint:name,actor_role:"outsider",attempt,http_status:res?.status??0,code,
        classification:res?.status>=200&&res.status<300?"unexpected_success":c.classification};
      report(diagnostic,attempt);throw Object.assign(new Error("capacity outsider denial readiness failed"),{readiness:diagnostic});
    }
  }
  const final=await boundedCall(admin,CAPACITY_ENDPOINTS.read,{p_offering:fixture.offering});
  if(final?.status!==200){
    const c=readinessClass(final?.status??0,final?.data),diagnostic={endpoint:CAPACITY_ENDPOINTS.read,actor_role:"administrator",attempt:attempt+1,
      http_status:final?.status??0,code:c.code,classification:c.classification};report(diagnostic,diagnostic.attempt);
    throw Object.assign(new Error("administrator capacity read failed after outsider denials"),{readiness:diagnostic});
  }
  const d=final.data;
  if(!(d&&d.offeringId===fixture.offering&&d.learnerCapacity===null&&d.occupiedLearners===0&&
    d.remainingPlaces===null&&d.occupancyStatus==="known")){
    const diagnostic={endpoint:CAPACITY_ENDPOINTS.read,actor_role:"administrator",attempt:attempt+1,
      http_status:200,code:"none",classification:"invalid_response"};report(diagnostic,diagnostic.attempt);
    throw Object.assign(new Error("administrator capacity state changed during readiness"),{readiness:diagnostic});
  }
  const historyAfter=await readHistory([fixture.offering,fixture.otherOffering]);
  if(JSON.stringify(historyAfter)!==JSON.stringify(historyBefore)){
    const diagnostic={endpoint:CAPACITY_ENDPOINTS.read,actor_role:"administrator",attempt:attempt+2,
      http_status:200,code:"none",classification:"invalid_response"};report(diagnostic,diagnostic.attempt);
    throw Object.assign(new Error("capacity readiness changed fictional event history"),{readiness:diagnostic});
  }
}

export async function runTwoPhaseSignedCapacityClone({
  projectDir,dbUrl,capacitySqlPath,expectedCapacitySqlSha256,
  postconditionsSqlPath,expectedPostconditionsSqlSha256,
  rpc,fixture,createSignedLocalLearner,assertLocalLoopback,restoreFixtureCalendarBindings,
  readHistory,readOriginalEditions,assertHistoryMutationDenied,verifyPersonalTeachingCompatibility,command=execFileSync,readBytes=readFileSync,
  fetchImpl=fetch,pause,capacityProbe=verifyOfferingCapacity,onStage=()=>{},onPhaseComplete=()=>{},onCatalogWitness=()=>{},
  onCatalogFailure=()=>{},onReadinessDiagnostic=()=>{},onReadinessRecovered=()=>{},readinessOptions={}
}){
  assertLoopbackDatabase(dbUrl);
  assert.equal(typeof assertLocalLoopback,"function","harness loopback assertion is required");
  assert.equal(await assertLocalLoopback(),true,"signed capacity proof is disposable-clone only");
  const statusText=command("supabase",["status","-o","env"],{
    cwd:projectDir,encoding:"utf8",stdio:["ignore","pipe","pipe"]
  });
  const status=parseCliEnv(statusText);
  const api=status.API_URL;
  const cliDb=status.DB_URL;
  assert(api&&/^http:\/\/(127\.0\.0\.1|localhost):[0-9]+$/.test(api),
    "running local Supabase Auth/PostgREST services must be available on loopback");
  assertLoopbackDatabase(cliDb);
  assert.equal(cliDb,dbUrl,"CLI project and supplied clone database must be identical");

  const sqlPath=path.resolve(capacitySqlPath);
  const sqlBytes=readBytes(sqlPath);
  const actualSqlSha256=createHash("sha256").update(sqlBytes).digest("hex");
  assert.match(expectedCapacitySqlSha256,/^[0-9a-f]{64}$/,"exact reviewed capacity SQL digest required");
  assert.equal(actualSqlSha256,expectedCapacitySqlSha256,"held capacity SQL bytes must match their admitted pin");
  const postPath=path.resolve(postconditionsSqlPath);
  const postBytes=readBytes(postPath);
  const actualPostconditionsSha256=createHash("sha256").update(postBytes).digest("hex");
  assert.match(expectedPostconditionsSqlSha256,/^[0-9a-f]{64}$/,"exact reviewed capacity postcondition digest required");
  assert.equal(actualPostconditionsSha256,expectedPostconditionsSqlSha256,
    "capacity postconditions bytes must match their admitted pin");

  const {manager,teacher,administrator,outsider,author,deliveryRightId,canonicalLedgerId,offering,teacherOfferId,sealedUnit,sealedClass,sealedClasses,
    otherOffering,otherTeacherOffer,otherParticipant,expectedSessions}=fixture;
  assert.equal(typeof readOriginalEditions,"function","fictional Course and sealed Class edition witness required");
  const originalEditions=await readOriginalEditions();
  assert(originalEditions,"exact fictional Course and sealed edition rows must exist before fixture writes");
  for(const actor of [manager,teacher,administrator,outsider,author])
    assert(actor?.sub&&actor?.accessToken&&actor?.personId,"independent signed manager, teacher, administrator, author and outsider required");
  assert(deliveryRightId,"exact second-Offering delivery-right identity is required");
  assert.equal(new Set([manager,teacher,administrator,author,outsider].map(x=>x.sub)).size,5,
    "manager, administrator, teacher, author and outsider must have independent persisted auth users");
  assert.equal(new Set([manager,teacher,administrator,author,outsider].map(x=>x.personId)).size,5,
    "manager, administrator, teacher, author and outsider must have distinct canonical Persons");

  // Phase 1: consent and Class invitations are established before the admission gate exists.
  const participants=await prepareSignedCapacityLearners({
    rpc,manager,teacher,canonicalLedgerId,offering,teacherOfferId,
    createSignedLocalLearner,assertLocalLoopback,reservedActors:[administrator,outsider]
  });
  const invitations=await preparePreCapacityStudyInvitations({
    rpc,teacher,offering,teacherOfferId,participants,sealedUnit,sealedClass,sealedClasses,assertLocalLoopback
  });
  const existingInvitationForLearner=async personId=>{
    const invitation=invitations.get(personId);
    assert(invitation,"pre-capacity fixture must have an exact stored invitation");
    return invitation;
  };

  // Prove the fixture is usable before installing the new entitlement gate.
  // These are genuine learner sessions against the phase-one database state.
  assert.equal(typeof restoreFixtureCalendarBindings,"function","guarded fictional calendar restoration adapter required");
  assert.equal(await restoreFixtureCalendarBindings(),true,"fixture calendar restoration must affect only the disposable local clone");
  for(const participant of participants){
    const prepared=await existingInvitationForLearner(participant.actor.personId);
    for(const unit of prepared.classes){
      const sealed=await rpc(participant.actor,"shared_teaching_private_study_sealed_unit_read_self_api_v1",{
        p_invitation_id:unit.invitationId,p_unit_id:unit.unitId
      });
      assert.equal(sealed.status,200,"pre-capacity learner can retrieve each exact previously issued sealed Class");
      assert.equal(sealed.data?.unit?.text,unit.body,"pre-capacity Class body matches the exact sealed source text");
    }
    const scheduled=await rpc(participant.actor,"shared_teaching_scheduled_class_discovery_self_api_v1",{
      p_offering_id:offering,p_teacher_offer_id:teacherOfferId,p_learner_offer_id:participant.learnerOfferId
    });
    assert.equal(scheduled.status,200,"pre-capacity learner can discover the current scheduled Offering");
    assert.equal(scheduled.data?.sessions?.length,15,"pre-capacity schedule contains exactly fifteen active occurrences");
    assert.deepEqual(scheduled.data.sessions.map(x=>x.occurrenceId).sort(),
      expectedSessions.map(x=>x.occurrenceId).sort(),"pre-capacity schedule matches the exact expected occurrence identities");
  }

  // Phase 2: apply only the exact candidate bytes to the guarded clone.
  assert.equal(await assertLocalLoopback(),true,"clone identity is rechecked before capacity DDL");
  onStage("capacity-install");
  command("psql",[dbUrl,"-X","-v","ON_ERROR_STOP=1","-f",sqlPath],{
    cwd:projectDir,encoding:"utf8",stdio:["ignore","pipe","pipe"]
  });
  onPhaseComplete("capacity-install");
  onStage("capacity-catalog");
  let catalogOutput;
  try{
    catalogOutput=command("psql",[dbUrl,"-X","-qAt","-v","ON_ERROR_STOP=1","-f",postPath],{
      cwd:projectDir,encoding:"utf8",stdio:["ignore","pipe","pipe"]
    });
  }catch(error){
    const failure=parseCapacityCatalogFailure(error?.stderr);
    if(failure)onCatalogFailure(failure);
    throw new Error("capacity catalog postconditions failed");
  }
  const catalogWitness=String(catalogOutput).trim();
  const catalogMatch=/^PASS capacity RPC identifier catalog witness max_identifier_length=([1-9][0-9]{0,2}) rpc_count=4 seat_release_name_bytes=61$/.exec(catalogWitness);
  assert(catalogMatch&&Number(catalogMatch[1])>=61,
    "exact capacity RPC catalog identifier witness required before PostgREST reload");
  onCatalogWitness(catalogWitness);
  onPhaseComplete("capacity-catalog");
  onStage("capacity-schema-reload");
  command("psql",[dbUrl,"-X","-v","ON_ERROR_STOP=1","-c","NOTIFY pgrst, 'reload schema'"],{
    cwd:projectDir,encoding:"utf8",stdio:["ignore","pipe","pipe"]
  });
  onPhaseComplete("capacity-schema-reload");
  const volatility=command("psql",[dbUrl,"-X","-At","-v","ON_ERROR_STOP=1","-c",
    "SELECT p.provolatile FROM pg_proc p WHERE p.oid = 'public.shared_teaching_scheduled_class_discovery_self_api_v1(uuid,uuid,uuid)'::regprocedure"],
    {cwd:projectDir,encoding:"utf8",stdio:["ignore","pipe","pipe"]}).trim();
  assert.equal(volatility,"v","capacity overlay must preserve Track C scheduled discovery as VOLATILE");
  assert.equal(typeof rpc,"function","genuine signed public RPC transport required for readiness");
  assert.equal(typeof readHistory,"function","private fictional history witness required for readiness");
  onStage("capacity-readiness");
  await authenticatedCapacityReadiness({rpc,fixture:{...fixture,learnerOfferId:participants[0]?.learnerOfferId},readHistory,
    report:(diagnostic,attempt)=>onReadinessDiagnostic({...diagnostic,attempt}),...(pause?{pause}:{}),...readinessOptions});
  onReadinessRecovered();
  onPhaseComplete("capacity-readiness");
  assert.equal(await assertLocalLoopback(),true,"clone identity is rechecked before signed behavior");

  onStage("capacity-signed");
  const result=await capacityProbe({
    rpc,fixture:{manager,administrator,teacher,author,outsider,deliveryRightId},offering,teacherOffer:teacherOfferId,participants,
    otherOffering,otherTeacherOffer,otherParticipant,sealedUnit,
    sealedClass,sealedClasses,courseVersionId:fixture.courseVersionId,
    expectedSnapshotId:fixture.expectedSnapshotId??sealedClasses?.[0]?.snapshotId,
    expectedSessions,existingInvitationForLearner,readHistory,assertHistoryMutationDenied,
    verifyPersonalTeachingCompatibility
  });
  assert.deepEqual(await readOriginalEditions(),originalEditions,
    "capacity acceptance preserves the original fictional Course and sealed Class edition rows");
  for(const [key,value] of Object.entries({offeringCapacity:20,admittedBeforeWithdrawal:20,
      competingFinalPlace:true,explicitSeatRelease:true,laterAdmissionIsSeparate:true,
      samePersonOccupancy:true,oldReplayDenied:true,unauthorizedDenied:true,offeringIsolation:true,historicalCustody:true,
      institutionAccountAdmissionTermination:true,teacherAppointmentTermination:true,deliveryRightRevocation:true,
      finalRowStateWitness:true}))
    assert.equal(result?.[key],value,`exact signed capacity acceptance receipt missing ${key}`);
  onPhaseComplete("capacity-signed");
  return {
    contractVersion:"shared_titus_offering_capacity_two_phase_clone_v1",
    sourceSha256:actualSqlSha256,
    postconditionsSha256:actualPostconditionsSha256,
    phaseOne:{independentConsentedLearners:participants.length,preCapacityInvitations:invitations.size,
      preCapacityPositiveMaterial:true,preCapacityPositiveSchedules:participants.length},
    phaseTwo:result
  };
}
