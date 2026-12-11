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
async function waitForCapacityRpcs(apiUrl,apiKey,fixture,{attempts=24,delayMs=500,fetchImpl=fetch,pause=ms=>new Promise(resolve=>setTimeout(resolve,ms))}={}){
  const endpoints=[
    ["shared_teaching_institution_offering_capacity_set_self_api_v1",{
      p_offering:fixture.offering,p_learner_capacity:20,p_request:"00000000-0000-4000-8000-000000000001"}],
    ["shared_teaching_institution_offering_capacity_read_self_api_v1",{p_offering:fixture.offering}],
    ["shared_teaching_institution_participant_admit_self_api_v1",{
      p_offering:fixture.offering,p_teacher_offer:fixture.teacherOfferId,
      p_learner_offer:fixture.learnerOfferId,p_request:"00000000-0000-4000-8000-000000000002"}],
    ["shared_teaching_institution_participant_release_seat_self_api_v1",{
      p_offering:fixture.offering,p_admission_event:fixture.admissionEventId,
      p_request:"00000000-0000-4000-8000-000000000003"}]
  ];
  let last="not attempted";
  for(let attempt=0;attempt<attempts;attempt++){
    let ready=true;
    for(const [name,args] of endpoints){
      try{
        const response=await fetchImpl(`${apiUrl}/rest/v1/rpc/${name}`,{
          method:"POST",headers:{apikey:apiKey,authorization:`Bearer ${apiKey}`,
            "content-type":"application/json",accept:"application/json"},body:JSON.stringify(args)
        });
        const body=await response.json().catch(()=>({}));
        if(response.status===404||body.code==="PGRST202"){
          ready=false;last=`${name}: schema cache not ready`;
        }else if(!([401,403].includes(response.status)&&body.code==="42501")){
          ready=false;last=`${name}: endpoint has not produced the exact expected unauthenticated authority response`;
        }
      }catch(error){ready=false;last=`${name}: ${error.message}`;}
    }
    if(ready)return;
    await pause(delayMs);
  }
  throw new Error(`capacity RPC schema readiness failed after bounded retries: ${last}`);
}

export async function runTwoPhaseSignedCapacityClone({
  projectDir,dbUrl,capacitySqlPath,expectedCapacitySqlSha256,
  postconditionsSqlPath,expectedPostconditionsSqlSha256,
  rpc,fixture,createSignedLocalLearner,assertLocalLoopback,restoreFixtureCalendarBindings,
  readHistory,readOriginalEditions,assertHistoryMutationDenied,verifyPersonalTeachingCompatibility,command=execFileSync,readBytes=readFileSync,
  fetchImpl=fetch,pause,capacityProbe=verifyOfferingCapacity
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
  command("psql",[dbUrl,"-X","-v","ON_ERROR_STOP=1","-f",sqlPath],{
    cwd:projectDir,encoding:"utf8",stdio:["ignore","pipe","pipe"]
  });
  command("psql",[dbUrl,"-X","-v","ON_ERROR_STOP=1","-c","NOTIFY pgrst, 'reload schema'"],{
    cwd:projectDir,encoding:"utf8",stdio:["ignore","pipe","pipe"]
  });
  const volatility=command("psql",[dbUrl,"-X","-At","-v","ON_ERROR_STOP=1","-c",
    "SELECT p.provolatile FROM pg_proc p WHERE p.oid = 'public.shared_teaching_scheduled_class_discovery_self_api_v1(uuid,uuid,uuid)'::regprocedure"],
    {cwd:projectDir,encoding:"utf8",stdio:["ignore","pipe","pipe"]}).trim();
  assert.equal(volatility,"v","capacity overlay must preserve Track C scheduled discovery as VOLATILE");
  assert(status.ANON_KEY,"local Supabase status must expose its local anon key for bounded schema readiness");
  await waitForCapacityRpcs(api,status.ANON_KEY,{offering,teacherOfferId,
    learnerOfferId:fixture.learnerOfferId??"00000000-0000-4000-8000-000000000004",
    admissionEventId:"00000000-0000-4000-8000-000000000005"},{fetchImpl,...(pause?{pause}:{})});
  command("psql",[dbUrl,"-X","-v","ON_ERROR_STOP=1","-f",postPath],{
    cwd:projectDir,encoding:"utf8",stdio:["ignore","pipe","pipe"]
  });
  assert.equal(await assertLocalLoopback(),true,"clone identity is rechecked before signed behavior");

  const result=await capacityProbe({
    rpc,fixture:{manager,administrator,teacher,author,outsider,deliveryRightId},offering,teacherOffer:teacherOfferId,participants,
    otherOffering,otherTeacherOffer,otherParticipant,sealedUnit,
    sealedClass,sealedClasses,expectedSessions,existingInvitationForLearner,readHistory,assertHistoryMutationDenied,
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
  return {
    contractVersion:"shared_titus_offering_capacity_two_phase_clone_v1",
    sourceSha256:actualSqlSha256,
    postconditionsSha256:actualPostconditionsSha256,
    phaseOne:{independentConsentedLearners:participants.length,preCapacityInvitations:invitations.size,
      preCapacityPositiveMaterial:true,preCapacityPositiveSchedules:participants.length},
    phaseTwo:result
  };
}
