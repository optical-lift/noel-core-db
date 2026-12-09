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

export async function runTwoPhaseSignedCapacityClone({
  projectDir,dbUrl,capacitySqlPath,expectedCapacitySqlSha256,
  rpc,fixture,createSignedLocalLearner,assertLocalLoopback,
  readHistory,assertHistoryMutationDenied
}){
  assertLoopbackDatabase(dbUrl);
  assert.equal(typeof assertLocalLoopback,"function","harness loopback assertion is required");
  assert.equal(await assertLocalLoopback(),true,"signed capacity proof is disposable-clone only");
  const statusText=execFileSync("supabase",["status","-o","env"],{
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
  const sqlBytes=readFileSync(sqlPath);
  const actualSqlSha256=createHash("sha256").update(sqlBytes).digest("hex");
  assert.match(expectedCapacitySqlSha256,/^[0-9a-f]{64}$/,"exact reviewed capacity SQL digest required");
  assert.equal(actualSqlSha256,expectedCapacitySqlSha256,"held capacity SQL bytes must match their admitted pin");

  const manager=fixture.manager??fixture.administrator;
  const {teacher,administrator,canonicalLedgerId,offering,teacherOfferId,sealedUnit,
    otherOffering,otherTeacherOffer,otherParticipant}=fixture;
  for(const actor of [manager,teacher,administrator])
    assert(actor?.sub&&actor?.accessToken&&actor?.personId,"independent signed manager, teacher, and administrator required");

  // Phase 1: consent and Class invitations are established before the admission gate exists.
  const participants=await prepareSignedCapacityLearners({
    rpc,manager,teacher,canonicalLedgerId,offering,teacherOfferId,
    createSignedLocalLearner,assertLocalLoopback
  });
  const invitations=await preparePreCapacityStudyInvitations({
    rpc,teacher,offering,teacherOfferId,participants,sealedUnit,assertLocalLoopback
  });
  const existingInvitationForLearner=async personId=>{
    const invitation=invitations.get(personId);
    assert(invitation,"pre-capacity fixture must have an exact stored invitation");
    return invitation;
  };

  // Phase 2: apply only the exact candidate bytes to the guarded clone.
  assert.equal(await assertLocalLoopback(),true,"clone identity is rechecked before capacity DDL");
  execFileSync("psql",[dbUrl,"-X","-v","ON_ERROR_STOP=1","-f",sqlPath],{
    cwd:projectDir,encoding:"utf8",stdio:["ignore","pipe","pipe"]
  });
  execFileSync("psql",[dbUrl,"-X","-v","ON_ERROR_STOP=1","-c","NOTIFY pgrst, 'reload schema'"],{
    cwd:projectDir,encoding:"utf8",stdio:["ignore","pipe","pipe"]
  });
  assert.equal(await assertLocalLoopback(),true,"clone identity is rechecked before signed behavior");

  const result=await verifyOfferingCapacity({
    rpc,fixture:{administrator,teacher},offering,teacherOffer:teacherOfferId,participants,
    otherOffering,otherTeacherOffer,otherParticipant,sealedUnit,
    existingInvitationForLearner,readHistory,assertHistoryMutationDenied
  });
  return {
    contractVersion:"shared_titus_offering_capacity_two_phase_clone_v1",
    sourceSha256:actualSqlSha256,
    phaseOne:{independentConsentedLearners:participants.length,preCapacityInvitations:invitations.size},
    phaseTwo:result
  };
}
