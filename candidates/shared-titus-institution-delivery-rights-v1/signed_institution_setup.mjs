// Held, loopback-only signed scenario setup; no hosted credentials or SQL.
// Run in the protected schema-only clone with actual installed released
// source and pinned held U1/U1.1 + #3394. Fixture owner establishes only
// fictional founding identities, exact Ledger correspondence, manager
// responsibility and root authority. All subsequent decisions below use
// actual signed RPCs. No pre-created admissions, Course, rights or Offering.
// Reuse scripts/validate-titus-t5-signed-study-http.py for protected signer
// provisioning, not synthetic JWT claims or application authority stubs.
import assert from "node:assert/strict";
import {randomUUID} from "node:crypto";

export async function prepareInstitutionScenario({
  rpc, manager, author, administrator, teacher, learner, outsider,
  unadmittedRoot, canonicalLedgerId, atlasLedgerId, foreignLedgerId, institutionId,
  activateTeaching, captureOriginal, assertOriginal
}){
  const actors=[manager,author,administrator,teacher,learner,outsider,unadmittedRoot];
  assert(actors.every(a=>a?.sub&&a?.accessToken&&a?.personId),"actual signed actors and canonical Person IDs required");
  assert.equal(new Set(actors.map(a=>a.sub)).size,actors.length);
  assert.equal(new Set(actors.map(a=>a.personId)).size,actors.length);
  assert.notEqual(canonicalLedgerId,atlasLedgerId,"exercise different Ledger IDs");
  assert.equal(typeof activateTeaching,"function","signed existing Atlas Teaching activation adapter required");
  assert.equal(typeof captureOriginal,"function");
  assert.equal(typeof assertOriginal,"function");
  const ok=async(a,n,p={})=>{
    const r=await rpc(a,n,p);
    assert.equal(r.status,200,n+" failed");
    return r.data;
  };
  const deny=async(a,n,p)=>{
    const r=await rpc(a,n,p);
    assert.equal(r.status,403,n+" expected source denial");
    assert.equal(r.data?.code,"42501",n+" expected authorization denial");
  };
  const checkContext=(actor)=>ok(actor,"titus_account_context_check_self_api_v1",{
    p_kind:"institution",p_ledger_id:canonicalLedgerId
  });
  // The manager has an exact fictional Reality responsibility, not the power
  // to accept on behalf of the independent administrator or learner.
  for(const recipient of [administrator,teacher,learner]){
    const issued=await ok(manager,"titus_institution_account_invite_self_api_v1",{
      p_ledger_id:canonicalLedgerId,p_recipient_person_id:recipient.personId,p_request_id:randomUUID()
    });
    const decision={p_invitation_id:issued.invitationId,p_request_id:randomUUID()};
    await deny(manager,"titus_institution_account_accept_self_api_v1",decision);
    await deny(outsider,"titus_institution_account_accept_self_api_v1",decision);
    const accepted=await ok(recipient,"titus_institution_account_accept_self_api_v1",decision);
    assert(accepted.admissionId);
    const context=(await checkContext(recipient)).context;
    assert.equal(context.kind,"institution");
    assert.equal(context.personId,recipient.personId);
    assert.equal(context.ledgerId,canonicalLedgerId);
    assert.equal(context.institutionId,institutionId);
  }
  await deny(unadmittedRoot,"titus_account_context_check_self_api_v1",{p_kind:"institution",p_ledger_id:canonicalLedgerId});
  await deny(administrator,"titus_account_context_check_self_api_v1",{p_kind:"institution",p_ledger_id:atlasLedgerId});
  await activateTeaching(administrator,atlasLedgerId);
  // Exact source calls from the existing protected signed T5 runner.
  const create=async(title,unitCount=1)=>{
    const c=await ok(author,"shared_teaching_course_create_self_api_v1",{p_request_id:randomUUID(),p_title:title});
    const courseId=c.courseId;
    await ok(author,"shared_teaching_course_material_save_self_api_v1",{
      p_course_id:courseId,p_request_id:randomUUID(),p_expected_revision:0,p_text:"Fictional botanical observation Course."
    });
    const scheduleUnits=[];
    for(let index=0;index<unitCount;index++){
      const unit=await ok(author,"shared_teaching_course_unit_create_self_api_v1",{
        p_course_id:courseId,p_request_id:randomUUID(),p_kind:"lesson",p_title:"Observe a leaf "+(index+1)
      });
      const unitId=unit.units[0].unitId,activityId=randomUUID();
      const body="## Question {#titus-activity:"+activityId+"}\\n\\nWhat did you observe?";
      const saved=await ok(author,"shared_teaching_course_unit_save_self_api_v1",{
        p_unit_id:unitId,p_request_id:randomUUID(),p_expected_revision:0,p_text:body
      });
      scheduleUnits.push({unitId,activityId,revisionId:saved.material.revisionId,body});
    }
    const sealed=await ok(author,"shared_teaching_private_study_prepare_edition_self_api_v1",{
      p_course_id:courseId,p_request_id:randomUUID(),p_title:"Fictional exact teaching edition"
    });
    assert(sealed.courseVersionId&&sealed.snapshotId);
    const first=scheduleUnits[0];
    return {courseId,courseVersionId:sealed.courseVersionId,snapshotId:sealed.snapshotId,
      unitId:first.unitId,activityId:first.activityId,revisionId:first.revisionId,body:first.body,scheduleUnits};
  };
  const original=await create("Fictional plant observation",12),foreign=await create("Fictional different Course");
  const originalWitness=await captureOriginal(original,foreign);
  const assertOriginsUnchanged=()=>assertOriginal(originalWitness,original,foreign);
  return {manager,author,administrator,teacher,learner,outsider,unadmittedRoot,
    courseId:original.courseId,courseVersionId:original.courseVersionId,
    foreignVersionId:foreign.courseVersionId,ledgerId:atlasLedgerId,
    canonicalLedgerId,atlasLedgerId,foreignLedgerId,institutionId,original,foreign,assertOriginsUnchanged};
}

export async function verifyInstitutionOffering({rpc,fixture,readOffering}){
  const {author,administrator,teacher,learner,outsider,unadmittedRoot,courseId,courseVersionId,ledgerId}=fixture;
  assert.equal(typeof readOffering,"function","disposable read-only source witness required");
  const right=randomUUID(),offering=randomUUID();
  const ok=async(a,n,p)=>{const r=await rpc(a,n,p);assert.equal(r.status,200,n);return r.data;};
  const deny=async(a,n,p)=>{const r=await rpc(a,n,p);assert.equal(r.status,403,n);assert.equal(r.data?.code,"42501");};
  const offer="shared_teaching_institution_delivery_right_offer_self_api_v1";
  const decide="shared_teaching_institution_delivery_right_decide_self_api_v1";
  const create="shared_teaching_institution_offering_create_self_api_v1";
  const transition="shared_teaching_institution_offering_decide_self_api_v1";
  const creation={p_offering_id:offering,p_delivery_right_id:right};
  assert.equal(await ok(author,offer,{p_agreement_id:right,p_course_id:courseId,p_course_version_id:courseVersionId,p_ledger_id:ledgerId}),right);
  await deny(administrator,create,creation);
  assert.equal(await ok(administrator,decide,{p_agreement_id:right,p_decision:"accept"}),right);
  for(const actor of [author,teacher,learner,outsider,unadmittedRoot])await deny(actor,create,creation);
  assert.equal(await ok(administrator,create,creation),offering);
  const draft=await readOffering(offering);
  assert.equal(draft.state,"draft");
  assert.equal(draft.course_id,courseId);
  assert.equal(draft.course_version_id,courseVersionId);
  assert.equal(draft.ledger_id,ledgerId);
  assert.equal(draft.institution_delivery_right_id,right);
  assert.equal(await ok(administrator,create,creation),offering);
  assert.deepEqual(await readOffering(offering),draft);
  await deny(teacher,transition,{p_offering_id:offering,p_state:"open"});
  assert.equal(await ok(administrator,transition,{p_offering_id:offering,p_state:"open"}),offering);
  const opened=await readOffering(offering);
  assert.equal(opened.state,"open");assert(opened.opened_at);
  assert.equal(await ok(administrator,transition,{p_offering_id:offering,p_state:"open"}),offering);
  assert.deepEqual(await readOffering(offering),opened);
  // Keep this right/Offering for the downstream appointment/consent/teaching
  // proof. Test revocation + closure after that journey, not prematurely.
  await fixture.assertOriginsUnchanged();
  return {right,offering,opened};
}
