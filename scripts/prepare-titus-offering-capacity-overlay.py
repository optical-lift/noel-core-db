#!/usr/bin/env python3
"""Derive the signed Track D runtime from the exact accepted Track C package."""
from __future__ import annotations
import argparse, hashlib, shutil
from pathlib import Path

CAPACITY_PINS={
 'capacity.sql':'369c71ae8500b7674a9699e3fa713a54c12a1467',
 'capacity_contract.test.mjs':'ba1872810cf39ca51d22a3204e8c080199087a29',
 'postconditions.sql':'6ef8f7bfae168e8af82f60650482570cf7334fd2',
 'postconditions.pg17-fixture.sql':'4bb077de506c5581557603748ff3e3e676d5b91b',
 'postconditions.pg17.test.py':'470c13a5c8fa030a7113f82c9f420aa060257919',
 'prepare_signed_capacity_learners.mjs':'ad9affeac0e72fedb224be5056e694376c7a7833',
 'run_signed_capacity_clone.mjs':'b3ad6a38c2e1bd4e15604eaf205ee7ffb6a4a854',
 'signed_capacity_probe.mjs':'47aba2044daba6eeb481f6d0d8a36f7784ccf9c8',
 'signed_capacity_probe.strict.test.mjs':'73ab8ccce4747c4b7d1faa10ac026f00b82c8693',
 'signed_capacity_probe.strict.fixture.mjs':'e57b7e1649a4e35eab2dd12f15ec286f0b11a979',
 'two_phase_runner.strict.test.mjs':'53ec8977ee188109fd88b0ba651bd372479f396c',
}
DERIVED_PINS={
 'signed_participation_probe.mjs':'7308cf4f97d963d0c4de25538ce80049ba72e539',
 'run_institution_scenario.mjs':'c91511149058263f330cfc335cc868268514c9b1',
 'validate-titus-institution-signed-local.py':'a2879b470441ea0147d7e94856d460c700b84fe0',
 'signed_schedule_probe.mjs':'66c919981be177f02495960ec569bd9a85aeb85c',
}
PHASE_ONE_TOKENS=(
 'prepareSignedCapacityLearners',
 'pre-capacity learner can retrieve each exact previously issued sealed Class',
 'pre-capacity learner can discover the current scheduled Offering',
 'phaseOne:{independentConsentedLearners:participants.length',
)

def once(s,old,new,label):
 if s.count(old)!=1: raise SystemExit('REFUSE unexpected '+label+' source anchor')
 return s.replace(old,new,1)

def blob(p):
 import subprocess
 return subprocess.check_output(['git','hash-object',str(p)],text=True).strip()

def main():
 p=argparse.ArgumentParser();p.add_argument('--matrix-root',type=Path,required=True);p.add_argument('--schedule-root',type=Path,required=True);p.add_argument('--capacity-root',type=Path,required=True);p.add_argument('--output-root',type=Path,required=True);p.add_argument('--candidate-root',type=Path,required=True);p.add_argument('--overlay-ready',action='store_true');a=p.parse_args()
 matrix=a.matrix_root.resolve();schedule=a.schedule_root.resolve();capacity=a.capacity_root.resolve();out=a.output_root.resolve();candidate=a.candidate_root.resolve()
 if out.exists()!=a.overlay_ready:raise SystemExit('REFUSE overlay existence does not match explicit phase-one state')
 for n,h in CAPACITY_PINS.items():
  if blob(capacity/n)!=h:raise SystemExit('REFUSE capacity file pin mismatch: '+n)
 capacity_runner=(capacity/'run_signed_capacity_clone.mjs').read_text()
 if any(token not in capacity_runner for token in PHASE_ONE_TOKENS):
  raise SystemExit('REFUSE phase-one positive fixture proof is incomplete')
 if not a.overlay_ready:
  shutil.copytree(capacity,out/'candidates/shared-titus-institution-offering-capacity-v1')
  # Reuse admitted Track C overlay builder and its exact sealed-class / auth helpers.
  import subprocess
  subprocess.run(['python3',str(candidate/'scripts/prepare-titus-scheduled-offering-overlay.py'),
   '--candidate-matrix-dir',str(matrix),'--candidate-schedule-dir',str(schedule),
   '--candidate-root',str(candidate),'--output-root',str(out/'base'),
   '--universal-recurrence-proof'],check=True)
  base=out/'base';shutil.copytree(base/'candidates',out/'candidates',dirs_exist_ok=True);shutil.copytree(base/'scripts',out/'scripts',dirs_exist_ok=True);shutil.rmtree(base)
 else:
  shutil.copytree(capacity,out/'candidates/shared-titus-institution-offering-capacity-v1',dirs_exist_ok=True)
 matrix_out=out/'candidates/shared-titus-institution-delivery-rights-v1'
 schedule_out=out/'candidates/shared-teaching-offering-occurrence-v1'
 participation=matrix_out/'signed_participation_probe.mjs'
 personal=participation.read_text()
 personal_anchor=' assert.equal(read.data.unit.text,fixture.original.body);\n const register=await rpc(author,"shared_teaching_private_study_delivery_self_api_v1",{p_course_id:fixture.courseId});'
 if personal.count(personal_anchor)==1:
  personal=once(personal,
  personal_anchor,
  ''' assert.equal(read.data.unit.text,fixture.original.body);
 const personalAnswerArgs={p_invitation:invitationId,p_unit:fixture.original.unitId,
  p_snapshot:fixture.original.snapshotId,p_unit_revision:fixture.original.revisionId,p_activity:fixture.original.activityId};
 const personalText="Personal classroom answer remains independent of Offering capacity.";
 const personalSaved=await rpc(learner,"shared_teaching_private_study_answer_save_self_api_v1",{
  ...personalAnswerArgs,p_request:randomUUID(),p_expected_revision:0,p_text:personalText});
 assert.equal(personalSaved.status,200,"personal invitation still permits private answer writing after capacity overlay");
 assert.equal((await rpc(learner,"shared_teaching_private_study_answer_read_self_api_v1",personalAnswerArgs)).data.text,personalText);
 const personalSubmission=await rpc(learner,"shared_teaching_private_answer_submit_self_api_v1",{
  p_answer_revision_id:personalSaved.data.answerRevisionId,p_reviewer_person_id:author.personId,p_request_id:randomUUID()});
 assert.equal(personalSubmission.status,200,"personal answer submission remains available");
 const personalReadArgs={p_submission_id:personalSubmission.data.submissionId,p_mode:"reviewer"};
 const personalReviewArgs={p_submission_id:personalSubmission.data.submissionId,p_request_id:randomUUID(),p_action:"accept_review",p_feedback:null};
 assert.equal((await rpc(author,"shared_teaching_private_answer_submission_read_self_api_v1",personalReadArgs)).data.text,null,
  "personal reviewer answer remains undisclosed until review acceptance");
 assert.equal((await rpc(author,"shared_teaching_private_answer_question_context_self_api_v1",personalReadArgs)).data.prompt,null);
 assert.equal((await rpc(author,"shared_teaching_private_answer_review_event_self_api_v1",personalReviewArgs)).status,200,
  "personal reviewer can accept the submitted answer after capacity overlay");
 assert.equal((await rpc(author,"shared_teaching_private_answer_submission_read_self_api_v1",personalReadArgs)).data.text,personalText);
 const personalFeedback="Personal review remains independent of institutional capacity.";
 assert.equal((await rpc(author,"shared_teaching_private_answer_review_event_self_api_v1",{
  ...personalReviewArgs,p_request_id:randomUUID(),p_action:"feedback",p_feedback:personalFeedback})).status,200);
 assert.equal((await rpc(learner,"shared_teaching_private_answer_submission_read_self_api_v1",{
  ...personalReadArgs,p_mode:"learner"})).data.feedback.text,personalFeedback);
 const register=await rpc(author,"shared_teaching_private_study_delivery_self_api_v1",{p_course_id:fixture.courseId});''',
  'personal post-overlay writing, submission and review compatibility')
 elif 'Personal classroom answer remains independent of Offering capacity.' not in personal:
  raise SystemExit('REFUSE personal compatibility overlay is neither original nor exact corrected source')
 participation.write_text(personal)
 probe=schedule_out/'signed_schedule_probe.mjs'
 probe_source=probe.read_text()
 schedule_anchor='firstBindArgs,revokeBindArgs,sessionCount:scheduled.length,mediaDelivery:"unavailable"};'
 if probe_source.count(schedule_anchor)==1:
  probe_source=once(probe_source,
  schedule_anchor,
  'firstBindArgs,revokeBindArgs,sessionCount:scheduled.length,sessions:scheduled,mediaDelivery:"unavailable"};',
  'return exact schedule occurrences for phase-two fixture preparation')
 elif 'sessions:scheduled' not in probe_source:
  raise SystemExit('REFUSE scheduled occurrence adapter is neither original nor exact corrected source')
 probe.write_text(probe_source)
 scenario=matrix_out/'run_institution_scenario.mjs';s=scenario.read_text()
 s=once(s,'let stage="startup", operation="none", status=0, code="none";',
  'let stage="startup", operation="none", status=0, code="none";\nconst regressionDeps=globalThis.__TITUS_CAPACITY_REGRESSION_DEPS__??{};\nconst transport=regressionDeps.fetch??fetch;\nconst command=regressionDeps.execFileSync??execFileSync;\nconst setupScenario=regressionDeps.prepareInstitutionScenario??prepareInstitutionScenario;\nconst offeringProbe=regressionDeps.verifyInstitutionOffering??verifyInstitutionOffering;\nconst participationProbe=regressionDeps.verifyInstitutionParticipation??verifyInstitutionParticipation;\nconst editionRightsProbe=regressionDeps.verifySignedEditionRights??verifySignedEditionRights;\nconst scheduleProbe=regressionDeps.verifySignedSchedule??verifySignedSchedule;\nconst personalCompatibilityProbe=regressionDeps.verifyPersonalTeachingCompatibility??verifyPersonalTeachingCompatibility;\nconst capacityRunner=regressionDeps.runTwoPhaseSignedCapacityClone??runTwoPhaseSignedCapacityClone;',
  'inject deterministic connected-regression dependencies while preserving production defaults')
 s=once(s,'console.error(`TITUS_DIAGNOSTIC stage=${stage} operation=${operation} status=${status} code=${code} site=${frame?frame[1]+":"+frame[2]:"none"}`);',
  'console.error(`TITUS_DIAGNOSTIC stage=${stage} operation=${operation} status=${status} code=${code} site=${frame?frame[1]+":"+frame[2]:"none"}`);\n if(globalThis.__TITUS_CAPACITY_PRIVATE_WITNESS_DIAGNOSTIC__)console.error(globalThis.__TITUS_CAPACITY_PRIVATE_WITNESS_DIAGNOSTIC__);\n if(globalThis.__TITUS_CAPACITY_READINESS_RECOVERED__)console.error(globalThis.__TITUS_CAPACITY_READINESS_RECOVERED__);\n if(globalThis.__TITUS_CAPACITY_READINESS_DIAGNOSTIC__)console.error(globalThis.__TITUS_CAPACITY_READINESS_DIAGNOSTIC__);\n if(globalThis.__TITUS_CAPACITY_SCHEDULE_DIAGNOSTIC__)console.error(globalThis.__TITUS_CAPACITY_SCHEDULE_DIAGNOSTIC__);',
  'emit bounded exact second Offering schedule diagnostic')
 s=once(s,'JSON.parse(readFileSync(0,"utf8"))','JSON.parse(regressionDeps.inputText??readFileSync(0,"utf8"))',
  'allow connected regression to provide a fictional stdin payload')
 s=once(s,'const r=await fetch(api+"/rest/v1/rpc/"+name,',
  'const r=await transport(api+"/rest/v1/rpc/"+name,', 'route RPC transport through optional strict regression double')
 s=once(s,'status=r.status;\n const data=await r.json();',
  'const responseStatus=r.status;\n status=responseStatus;\n const data=await r.json();',
  'capture request-local HTTP status for concurrent signed RPCs')
 s=once(s,'return {status,data};\n}', 'return {status:responseStatus,data};\n}',
  'return request-local status rather than shared diagnostic status')
 s=once(s,'const witness=(sql,name)=>{\n operation=name; status=0; code="none";\n return JSON.parse(execFileSync("psql",[db,"-X","-At","-v","ON_ERROR_STOP=1","-c",sql],{\n  encoding:"utf8",env:{...process.env,PGOPTIONS:"-c default_transaction_read_only=on"}\n }).trim());\n};',
  '''const witness=(sql,name="private_json_witness")=>{
 operation=name;status=0;code="none";
 let raw;
 try{raw=command("psql",[db,"-X","-At","-v","ON_ERROR_STOP=1","-v","VERBOSITY=verbose","-c",sql],{
  encoding:"utf8",stdio:["ignore","pipe","pipe"],env:{...process.env,PGOPTIONS:"-c default_transaction_read_only=on"}
 }).trim();}catch(error){
  const m=String(error?.stderr??"").match(/ERROR:\\s+([0-9A-Z]{5}):/);code=m?.[1]??"none";
  capacityWitnessFailure(name,"sql_command_failure",code);
 }
 try{return JSON.parse(raw);}catch{
  capacityWitnessFailure(name,"invalid_json_serialization","none");
 }
};
const capacityWitnessFailure=(name,classification,sqlstate="none")=>{
 operation=name;code=sqlstate;
 const allowedOperations=new Set(["capacity_history_witness","capacity_original_editions_witness","capacity_event_existence_witness","capacity_history_mutation_denial"]);
 const allowedClasses=new Set(["sql_command_failure","invalid_json_serialization","unexpected_result_type","missing_event","ambiguous_event","incorrect_mutation_denial_sqlstate","unexpected_successful_mutation"]);
 if(!allowedOperations.has(name)||!allowedClasses.has(classification)||! /^(?:none|[0-9A-Z]{5})$/.test(sqlstate))throw new Error("invalid private witness diagnostic");
 globalThis.__TITUS_CAPACITY_PRIVATE_WITNESS_DIAGNOSTIC__=`TITUS_CAPACITY_PRIVATE_WITNESS_DIAGNOSTIC operation=${name} classification=${classification} sqlstate=${sqlstate}`;
 throw new Error("capacity private witness rejected");
};''',
  'name and sanitize capacity private SQL witnesses')
 s=s.replace('globalThis.__TITUS_CAPACITY_PHASES__.push(`TITUS_CAPACITY_PHASE stage=${done} result=passed`);},',
  'const line=`TITUS_CAPACITY_PHASE stage=${done} result=passed`;globalThis.__TITUS_CAPACITY_PHASES__.push(line);console.error(line);},')
 s=s.replace('globalThis.__TITUS_CAPACITY_PHASES__=[];globalThis.__TITUS_CAPACITY_READINESS_DIAGNOSTIC__=undefined;',
  'globalThis.__TITUS_CAPACITY_PHASES__=[];globalThis.__TITUS_CAPACITY_READINESS_DIAGNOSTIC__=undefined;globalThis.__TITUS_CAPACITY_READINESS_RECOVERED__=undefined;globalThis.__TITUS_CAPACITY_PRIVATE_WITNESS_DIAGNOSTIC__=undefined;')
 s=s.replace('capacitySqlPath:capPath,expectedCapacitySqlSha256:',
  'onReadinessRecovered:()=>{const previous=globalThis.__TITUS_CAPACITY_READINESS_DIAGNOSTIC__;if(previous){globalThis.__TITUS_CAPACITY_READINESS_RECOVERED__=previous.replace("TITUS_CAPACITY_READINESS_DIAGNOSTIC ","TITUS_CAPACITY_READINESS_RECOVERED ");console.error(globalThis.__TITUS_CAPACITY_READINESS_RECOVERED__);}globalThis.__TITUS_CAPACITY_READINESS_DIAGNOSTIC__=undefined;},\n   capacitySqlPath:capPath,expectedCapacitySqlSha256:')
 s=s.replace('const fixture=await prepareInstitutionScenario({rpc,...actors,canonicalLedgerId,atlasLedgerId,foreignLedgerId,institutionId,',
  'const fixture=await setupScenario({rpc,...actors,canonicalLedgerId,atlasLedgerId,foreignLedgerId,institutionId,')
 s=s.replace('await verifySignedEditionRights({...fixture,rpc});','await editionRightsProbe({...fixture,rpc});')
 s=s.replace('await verifyInstitutionOffering({rpc,fixture,readOffering})','await offeringProbe({rpc,fixture,readOffering})')
 s=s.replace('await verifyInstitutionParticipation({rpc,fixture,offering,readEvents,readScope,deferEnding:true})',
  'await participationProbe({rpc,fixture,offering,readEvents,readScope,deferEnding:true})')
 s=s.replace('await verifySignedSchedule({request,publicRpc:rpc,fixture,offering,',
  'await scheduleProbe({request,publicRpc:rpc,fixture,offering,')
 s=s.replace('await runTwoPhaseSignedCapacityClone({projectDir:process.cwd(),dbUrl:db,',
  'await capacityRunner({projectDir:process.cwd(),dbUrl:db,command,fetchImpl:transport,onStage:next=>{stage=next;operation="none";status=0;code="none";},onPhaseComplete:done=>{if(!["capacity-install","capacity-catalog","capacity-schema-reload","capacity-readiness","capacity-signed"].includes(done))throw new Error("invalid capacity phase");globalThis.__TITUS_CAPACITY_PHASES__??=[];globalThis.__TITUS_CAPACITY_PHASES__.push(`TITUS_CAPACITY_PHASE stage=${done} result=passed`);},onCatalogWitness:w=>{const m=/^PASS capacity RPC identifier catalog witness max_identifier_length=([1-9][0-9]{0,2}) rpc_count=4 seat_release_name_bytes=61$/.exec(w);if(!m||Number(m[1])<61)throw new Error("invalid capacity catalog identifier witness");const line=`TITUS_CAPACITY_CATALOG_WITNESS max_identifier_length=${m[1]} rpc_count=4 seat_release_name_bytes=61`;globalThis.__TITUS_CAPACITY_CATALOG_WITNESS__=line;console.error(line);},onCatalogFailure:d=>{const allowed={capacity_column:["none"],capacity_constraint:["none"],rpc_identifier_length:["shared_teaching_institution_offering_capacity_set_self_api_v1","shared_teaching_institution_offering_capacity_read_self_api_v1","shared_teaching_institution_participant_admit_self_api_v1","shared_teaching_institution_offering_seat_release_self_api_v1"],rpc_exact_signature:["shared_teaching_institution_offering_capacity_set_self_api_v1","shared_teaching_institution_offering_capacity_read_self_api_v1","shared_teaching_institution_participant_admit_self_api_v1","shared_teaching_institution_offering_seat_release_self_api_v1"],obsolete_release_identifier:["shared_teaching_institution_offering_seat_release_self_api_v1"],authenticated_execute:["shared_teaching_institution_offering_capacity_set_self_api_v1(uuid,integer,uuid)","shared_teaching_institution_offering_capacity_read_self_api_v1(uuid)","shared_teaching_institution_participant_admit_self_api_v1(uuid,uuid,uuid,uuid)","shared_teaching_institution_offering_seat_release_self_api_v1(uuid,uuid,uuid)"],anonymous_nonexecution:["shared_teaching_institution_offering_capacity_set_self_api_v1(uuid,integer,uuid)","shared_teaching_institution_offering_capacity_read_self_api_v1(uuid)","shared_teaching_institution_participant_admit_self_api_v1(uuid,uuid,uuid,uuid)","shared_teaching_institution_offering_seat_release_self_api_v1(uuid,uuid,uuid)"],function_volatility:["shared_teaching_scheduled_class_discovery_self_api_v1","shared_teaching_institution_offering_capacity_read_self_api_v1"],history_rls:["atlas.teaching_course_offering_capacity_events_v1","atlas.teaching_course_offering_admission_events_v1","atlas.teaching_course_offering_seat_release_events_v1"],history_acl:["atlas.teaching_course_offering_capacity_events_v1","atlas.teaching_course_offering_admission_events_v1","atlas.teaching_course_offering_seat_release_events_v1"],append_only_trigger:["atlas.teaching_course_offering_capacity_events_v1","atlas.teaching_course_offering_admission_events_v1","atlas.teaching_course_offering_seat_release_events_v1"],foreign_key_integrity:["seat_release_admission","admission_learner_offer"],occupancy_index:["offering_learner_person"],historical_person_re_admission:["occupancy_index"]};if(d.sqlstate!=="P0001"||!allowed[d.assertion]?.includes(d.operation))return;globalThis.__TITUS_CAPACITY_CATALOG_FAILURE__=`TITUS_CAPACITY_CATALOG_FAILURE assertion=${d.assertion} operation=${d.operation} sqlstate=${d.sqlstate}`;console.error(globalThis.__TITUS_CAPACITY_CATALOG_FAILURE__);},onReadinessDiagnostic:d=>{const endpoints=new Set(["shared_teaching_institution_offering_capacity_set_self_api_v1","shared_teaching_institution_offering_capacity_read_self_api_v1","shared_teaching_institution_participant_admit_self_api_v1","shared_teaching_institution_offering_seat_release_self_api_v1"]),classes=new Set(["schema_cache_not_ready","authentication_failure","unexpected_authority_response","unexpected_success","database_error","invalid_response","transport_failure","timeout"]);if(!endpoints.has(d.endpoint)||!["administrator","outsider"].includes(d.actor_role)||!classes.has(d.classification)||!Number.isInteger(d.http_status)||d.http_status<0||d.http_status>599||!Number.isInteger(d.attempt)||d.attempt<1||d.attempt>100||!(/^(?:none|[A-Z0-9]{5,8}|PGRST[0-9]{3})$/.test(d.code)))return;globalThis.__TITUS_CAPACITY_READINESS_DIAGNOSTIC__=`TITUS_CAPACITY_READINESS_DIAGNOSTIC endpoint=${d.endpoint} actor_role=${d.actor_role} attempt=${d.attempt} http_status=${d.http_status} code=${d.code} classification=${d.classification}`;},')
 s=s.replace('verifyPersonalTeachingCompatibility:async()=>personalCompatibilityProbe({rpc,fixture,',
  'verifyPersonalTeachingCompatibility:async()=>personalCompatibilityProbe({rpc,fixture,')
 s=s.replace('try{command("psql",[db,"-X","-v","ON_ERROR_STOP=1","-c","SET ROLE authenticated; UPDATE "',
  'try{command("psql",[db,"-X","-v","ON_ERROR_STOP=1","-c","SET ROLE authenticated; UPDATE "')
 s=once(s,'import {verifySignedSchedule,verifyWithdrawnSchedule,verifyRevokedDeliveryRightSchedule} from "../shared-teaching-offering-occurrence-v1/signed_schedule_probe.mjs";',
  'import {verifySignedSchedule,verifyWithdrawnSchedule,verifyRevokedDeliveryRightSchedule} from "../shared-teaching-offering-occurrence-v1/signed_schedule_probe.mjs";\nimport {runTwoPhaseSignedCapacityClone} from "../shared-titus-institution-offering-capacity-v1/run_signed_capacity_clone.mjs";', 'capacity runner import')
 s=once(s,'let scheduleProbeResult=null;', 'let setCalendarBindingState;\nlet scheduleProbeResult=null;', 'expose guarded calendar state fixture helper')
 s=once(s,' const setCalendarBindingState=(ledgerId,occurrenceId,state)=>{', ' setCalendarBindingState=(ledgerId,occurrenceId,state)=>{', 'share guarded calendar helper with capacity preparation')
 s=s.replace('await verifyInstitutionParticipation({rpc,fixture,offering:secondOffering.offering,readEvents,readScope,deferEnding:true})',
  'await participationProbe({rpc,fixture,offering:secondOffering.offering,readEvents,readScope,deferEnding:true})')
 s=s.replace('execFileSync("psql",','command("psql",')
 s=s.replace('await runTwoPhaseSignedCapacityClone({projectDir:process.cwd(),dbUrl:db,',
  'await capacityRunner({projectDir:process.cwd(),dbUrl:db,command,fetchImpl:transport,onStage:next=>{stage=next;operation="none";status=0;code="none";},onPhaseComplete:done=>{if(!["capacity-install","capacity-catalog","capacity-schema-reload","capacity-readiness","capacity-signed"].includes(done))throw new Error("invalid capacity phase");globalThis.__TITUS_CAPACITY_PHASES__??=[];globalThis.__TITUS_CAPACITY_PHASES__.push(`TITUS_CAPACITY_PHASE stage=${done} result=passed`);},onCatalogWitness:w=>{const m=/^PASS capacity RPC identifier catalog witness max_identifier_length=([1-9][0-9]{0,2}) rpc_count=4 seat_release_name_bytes=61$/.exec(w);if(!m||Number(m[1])<61)throw new Error("invalid capacity catalog identifier witness");const line=`TITUS_CAPACITY_CATALOG_WITNESS max_identifier_length=${m[1]} rpc_count=4 seat_release_name_bytes=61`;globalThis.__TITUS_CAPACITY_CATALOG_WITNESS__=line;console.error(line);},onCatalogFailure:d=>{const allowed={capacity_column:["none"],capacity_constraint:["none"],rpc_identifier_length:["shared_teaching_institution_offering_capacity_set_self_api_v1","shared_teaching_institution_offering_capacity_read_self_api_v1","shared_teaching_institution_participant_admit_self_api_v1","shared_teaching_institution_offering_seat_release_self_api_v1"],rpc_exact_signature:["shared_teaching_institution_offering_capacity_set_self_api_v1","shared_teaching_institution_offering_capacity_read_self_api_v1","shared_teaching_institution_participant_admit_self_api_v1","shared_teaching_institution_offering_seat_release_self_api_v1"],obsolete_release_identifier:["shared_teaching_institution_offering_seat_release_self_api_v1"],authenticated_execute:["shared_teaching_institution_offering_capacity_set_self_api_v1(uuid,integer,uuid)","shared_teaching_institution_offering_capacity_read_self_api_v1(uuid)","shared_teaching_institution_participant_admit_self_api_v1(uuid,uuid,uuid,uuid)","shared_teaching_institution_offering_seat_release_self_api_v1(uuid,uuid,uuid)"],anonymous_nonexecution:["shared_teaching_institution_offering_capacity_set_self_api_v1(uuid,integer,uuid)","shared_teaching_institution_offering_capacity_read_self_api_v1(uuid)","shared_teaching_institution_participant_admit_self_api_v1(uuid,uuid,uuid,uuid)","shared_teaching_institution_offering_seat_release_self_api_v1(uuid,uuid,uuid)"],function_volatility:["shared_teaching_scheduled_class_discovery_self_api_v1","shared_teaching_institution_offering_capacity_read_self_api_v1"],history_rls:["atlas.teaching_course_offering_capacity_events_v1","atlas.teaching_course_offering_admission_events_v1","atlas.teaching_course_offering_seat_release_events_v1"],history_acl:["atlas.teaching_course_offering_capacity_events_v1","atlas.teaching_course_offering_admission_events_v1","atlas.teaching_course_offering_seat_release_events_v1"],append_only_trigger:["atlas.teaching_course_offering_capacity_events_v1","atlas.teaching_course_offering_admission_events_v1","atlas.teaching_course_offering_seat_release_events_v1"],foreign_key_integrity:["seat_release_admission","admission_learner_offer"],occupancy_index:["offering_learner_person"],historical_person_re_admission:["occupancy_index"]};if(d.sqlstate!=="P0001"||!allowed[d.assertion]?.includes(d.operation))return;globalThis.__TITUS_CAPACITY_CATALOG_FAILURE__=`TITUS_CAPACITY_CATALOG_FAILURE assertion=${d.assertion} operation=${d.operation} sqlstate=${d.sqlstate}`;console.error(globalThis.__TITUS_CAPACITY_CATALOG_FAILURE__);},onReadinessDiagnostic:d=>{const endpoints=new Set(["shared_teaching_institution_offering_capacity_set_self_api_v1","shared_teaching_institution_offering_capacity_read_self_api_v1","shared_teaching_institution_participant_admit_self_api_v1","shared_teaching_institution_offering_seat_release_self_api_v1"]),classes=new Set(["schema_cache_not_ready","authentication_failure","unexpected_authority_response","unexpected_success","database_error","invalid_response","transport_failure","timeout"]);if(!endpoints.has(d.endpoint)||!["administrator","outsider"].includes(d.actor_role)||!classes.has(d.classification)||!Number.isInteger(d.http_status)||d.http_status<0||d.http_status>599||!Number.isInteger(d.attempt)||d.attempt<1||d.attempt>100||!(/^(?:none|[A-Z0-9]{5,8}|PGRST[0-9]{3})$/.test(d.code)))return;globalThis.__TITUS_CAPACITY_READINESS_DIAGNOSTIC__=`TITUS_CAPACITY_READINESS_DIAGNOSTIC endpoint=${d.endpoint} actor_role=${d.actor_role} attempt=${d.attempt} http_status=${d.http_status} code=${d.code} classification=${d.classification}`;},')
 s=s.replace('verifyPersonalTeachingCompatibility:async()=>personalCompatibilityProbe({rpc,fixture,',
  'verifyPersonalTeachingCompatibility:async()=>personalCompatibilityProbe({rpc,fixture,')
 s=once(s,'scheduleProbeResult=await scheduleProbe({request,publicRpc:rpc,fixture,offering,', 'scheduleProbeResult=await scheduleProbe({request,publicRpc:rpc,fixture,offering,', 'schedule probe capture')
 # Insert capacity execution after Track C exercise and before inherited baseline ending sequence.
 anchor='''stage="isolation";
const denyCross=async(actor,name,params)=>{'''
 insert='''if(process.env.RUN_SIGNED_CAPACITY_PROBE==="1"){
  stage="capacity-fixture";
  assert(scheduleProbeResult?.sessions?.length===15,"exact Track C occurrences required");
  const capacityDir=new URL("../shared-titus-institution-offering-capacity-v1/",import.meta.url);
  const capPath=new URL("capacity.sql",capacityDir).pathname,postPath=new URL("postconditions.sql",capacityDir).pathname;
  const bindClass="shared_teaching_offering_class_occurrence_bind_self_api_v1";
  const inactiveOccurrence=scheduleProbeResult.occurrenceIds[0];
  setCalendarBindingState(fixture.canonicalLedgerId,inactiveOccurrence,"active");
  const restoredMain=await rpc(actors.learner,"shared_teaching_scheduled_class_discovery_self_api_v1",{
   p_offering_id:offering,p_teacher_offer_id:first.teacherOffer.p_request,p_learner_offer_id:first.learnerOffer.p_request});
  assert.equal(restoredMain.status,200);assert.equal(restoredMain.data.sessions.length,15,"restored main Offering discloses all exact occurrences");
  const secondInvitationId=second.issued.invitationId;
  assert.match(secondInvitationId,/^[0-9a-f-]{36}$/,"second Offering uses its already issued invitation");
  assert.notEqual(secondInvitationId,first.issued.invitationId,"Offerings retain distinct exact invitation identities");
  for(const unit of fixture.original.scheduleUnits){
   const read=await rpc(actors.learner,"shared_teaching_private_study_sealed_unit_read_self_api_v1",{
    p_invitation_id:secondInvitationId,p_unit_id:unit.unitId});
   assert.equal(read.status,200,"pre-capacity second Offering invitation already grants exact sealed Class access");
   assert.equal(read.data.unit.text,unit.body,"second Offering reuses exact sealed Class text");
  }
  for(const session of scheduleProbeResult.sessions){
   const args={p_ledger_id:fixture.canonicalLedgerId,p_offering_id:secondOffering.offering,
    p_session_number:session.sessionNumber,p_delivery_kind:session.deliveryKind,p_unit_id:session.unitId,
    p_unit_revision_id:session.unitRevisionId,p_snapshot_id:fixture.original.snapshotId,
    p_occurrence_id:session.occurrenceId,p_request_id:randomUUID()};
   const bound=await rpc(actors.manager,bindClass,args);
   assert.equal(bound.status,200,"second Offering actual Class/occurrence association");
  }
  const secondSchedule=await rpc(actors.learner,"shared_teaching_scheduled_class_discovery_self_api_v1",{
   p_offering_id:secondOffering.offering,p_teacher_offer_id:second.teacherOffer.p_request,
   p_learner_offer_id:second.learnerOffer.p_request});
  assert.equal(secondSchedule.status,200,"second Offering independently discloses its active schedule");
  const expectedSecond=scheduleProbeResult.sessions.map(session=>({...session,offeringId:secondOffering.offering,
   invitationId:secondInvitationId}));
  const actualSecond=secondSchedule.data.sessions;
  const occurrenceKey=x=>[x.offeringId,x.offeringLedgerId,x.ledgerId,x.occurrenceId,x.sessionNumber,
   x.deliveryKind,x.unitId,x.unitRevisionId,x.snapshotId,x.invitationId].join("|");
  const expectedKeys=expectedSecond.map(occurrenceKey),actualKeys=actualSecond.map(occurrenceKey);
  const expectedSet=new Set(expectedKeys),actualSet=new Set(actualKeys);
  const duplicateCount=actualKeys.length-actualSet.size;
  const missingCount=[...expectedSet].filter(key=>!actualSet.has(key)).length;
  const unexpectedCount=[...actualSet].filter(key=>!expectedSet.has(key)).length;
  if(actualSecond.length!==15||actualSet.size!==15||duplicateCount||missingCount||unexpectedCount){
   globalThis.__TITUS_CAPACITY_SCHEDULE_DIAGNOSTIC__=`TITUS_SCHEDULE_DIAGNOSTIC fixture_assertion=second_offering_exact_fifteen_sessions expected_session_count=15 actual_session_count=${Math.min(actualSecond.length,999)} distinct_occurrence_count=${Math.min(actualSet.size,999)} missing_expected_occurrence_count=${Math.min(missingCount,999)} unexpected_occurrence_count=${Math.min(unexpectedCount,999)} duplicate_occurrence_count=${Math.min(duplicateCount,999)}`;
   throw new Error("second Offering exact fifteen-session association assertion failed");
  }
  for(const expected of expectedSecond){
   const match=actualSecond.find(row=>row.sessionNumber===expected.sessionNumber);
   assert(match,"second Offering expected session exists");
   for(const field of ["offeringId","offeringLedgerId","ledgerId","occurrenceId","sessionNumber",
    "deliveryKind","unitId","unitRevisionId","snapshotId","invitationId"])
    assert.equal(match[field],expected[field],"second Offering exact association field "+field);
  }
  const mainScheduled=scheduleProbeResult.sessions.map(x=>({...x,offeringId:offering}));
  const restoreFixtureCalendarBindings=async()=>{
   setCalendarBindingState(fixture.canonicalLedgerId,inactiveOccurrence,"active");
   const probe=await rpc(actors.learner,"shared_teaching_scheduled_class_discovery_self_api_v1",{
    p_offering_id:offering,p_teacher_offer_id:first.teacherOffer.p_request,p_learner_offer_id:first.learnerOffer.p_request});
   assert.equal(probe.status,200);assert.equal(probe.data.sessions.length,15,"restored baseline calendar yields 15 exact sessions");
   return true;
  };
  const secondIssueCountBeforeCapacity=regressionDeps.secondOfferingIssueCount?.();
  globalThis.__TITUS_CAPACITY_PHASES__=[];globalThis.__TITUS_CAPACITY_READINESS_DIAGNOSTIC__=undefined;
  const capacityResult=await capacityRunner({projectDir:process.cwd(),dbUrl:db,command,fetchImpl:transport,
   onStage:next=>{stage=next;operation="none";status=0;code="none";},
   onPhaseComplete:done=>{if(!["capacity-install","capacity-catalog","capacity-schema-reload","capacity-readiness","capacity-signed"].includes(done))throw new Error("invalid capacity phase");globalThis.__TITUS_CAPACITY_PHASES__??=[];globalThis.__TITUS_CAPACITY_PHASES__.push(`TITUS_CAPACITY_PHASE stage=${done} result=passed`);},
   onCatalogWitness:w=>{const m=/^PASS capacity RPC identifier catalog witness max_identifier_length=([1-9][0-9]{0,2}) rpc_count=4 seat_release_name_bytes=61$/.exec(w);if(!m||Number(m[1])<61)throw new Error("invalid capacity catalog identifier witness");const line=`TITUS_CAPACITY_CATALOG_WITNESS max_identifier_length=${m[1]} rpc_count=4 seat_release_name_bytes=61`;globalThis.__TITUS_CAPACITY_CATALOG_WITNESS__=line;console.error(line);},onCatalogFailure:d=>{const allowed={capacity_column:["none"],capacity_constraint:["none"],rpc_identifier_length:["shared_teaching_institution_offering_capacity_set_self_api_v1","shared_teaching_institution_offering_capacity_read_self_api_v1","shared_teaching_institution_participant_admit_self_api_v1","shared_teaching_institution_offering_seat_release_self_api_v1"],rpc_exact_signature:["shared_teaching_institution_offering_capacity_set_self_api_v1","shared_teaching_institution_offering_capacity_read_self_api_v1","shared_teaching_institution_participant_admit_self_api_v1","shared_teaching_institution_offering_seat_release_self_api_v1"],obsolete_release_identifier:["shared_teaching_institution_offering_seat_release_self_api_v1"],authenticated_execute:["shared_teaching_institution_offering_capacity_set_self_api_v1(uuid,integer,uuid)","shared_teaching_institution_offering_capacity_read_self_api_v1(uuid)","shared_teaching_institution_participant_admit_self_api_v1(uuid,uuid,uuid,uuid)","shared_teaching_institution_offering_seat_release_self_api_v1(uuid,uuid,uuid)"],anonymous_nonexecution:["shared_teaching_institution_offering_capacity_set_self_api_v1(uuid,integer,uuid)","shared_teaching_institution_offering_capacity_read_self_api_v1(uuid)","shared_teaching_institution_participant_admit_self_api_v1(uuid,uuid,uuid,uuid)","shared_teaching_institution_offering_seat_release_self_api_v1(uuid,uuid,uuid)"],function_volatility:["shared_teaching_scheduled_class_discovery_self_api_v1","shared_teaching_institution_offering_capacity_read_self_api_v1"],history_rls:["atlas.teaching_course_offering_capacity_events_v1","atlas.teaching_course_offering_admission_events_v1","atlas.teaching_course_offering_seat_release_events_v1"],history_acl:["atlas.teaching_course_offering_capacity_events_v1","atlas.teaching_course_offering_admission_events_v1","atlas.teaching_course_offering_seat_release_events_v1"],append_only_trigger:["atlas.teaching_course_offering_capacity_events_v1","atlas.teaching_course_offering_admission_events_v1","atlas.teaching_course_offering_seat_release_events_v1"],foreign_key_integrity:["seat_release_admission","admission_learner_offer"],occupancy_index:["offering_learner_person"],historical_person_re_admission:["occupancy_index"]};if(d.sqlstate!=="P0001"||!allowed[d.assertion]?.includes(d.operation))return;globalThis.__TITUS_CAPACITY_CATALOG_FAILURE__=`TITUS_CAPACITY_CATALOG_FAILURE assertion=${d.assertion} operation=${d.operation} sqlstate=${d.sqlstate}`;console.error(globalThis.__TITUS_CAPACITY_CATALOG_FAILURE__);},onReadinessDiagnostic:d=>{const endpoints=new Set(["shared_teaching_institution_offering_capacity_set_self_api_v1","shared_teaching_institution_offering_capacity_read_self_api_v1","shared_teaching_institution_participant_admit_self_api_v1","shared_teaching_institution_offering_seat_release_self_api_v1"]),classes=new Set(["schema_cache_not_ready","authentication_failure","unexpected_authority_response","unexpected_success","database_error","invalid_response","transport_failure","timeout"]);if(!endpoints.has(d.endpoint)||!["administrator","outsider"].includes(d.actor_role)||!classes.has(d.classification)||!Number.isInteger(d.http_status)||d.http_status<0||d.http_status>599||!Number.isInteger(d.attempt)||d.attempt<1||d.attempt>100||!(/^(?:none|[A-Z0-9]{5,8}|PGRST[0-9]{3})$/.test(d.code)))return;globalThis.__TITUS_CAPACITY_READINESS_DIAGNOSTIC__=`TITUS_CAPACITY_READINESS_DIAGNOSTIC endpoint=${d.endpoint} actor_role=${d.actor_role} attempt=${d.attempt} http_status=${d.http_status} code=${d.code} classification=${d.classification}`;},
   capacitySqlPath:capPath,expectedCapacitySqlSha256:"c27dc4211395fe81c4e075d649fc99e93143a3448d91be29d55235a1ced10ad3",
   postconditionsSqlPath:postPath,expectedPostconditionsSqlSha256:"731bd24c19fbab259020dd87fe13161de5b68b479ea698012d28407f7dca4887",
   rpc,fixture:{...actors,canonicalLedgerId,offering,teacherOfferId:first.teacherOffer.p_request,
    author:actors.author,deliveryRightId:secondOffering.right,sealedUnit:fixture.original.scheduleUnits[0].unitId,
    sealedClass:{...fixture.original.scheduleUnits[0],body:fixture.original.scheduleUnits[0].body},
   sealedClasses:fixture.original.scheduleUnits.map(x=>({...x,body:x.body,
    courseVersionId:fixture.courseVersionId??fixture.original.courseVersionId,
    snapshotId:fixture.original.snapshotId})),
   courseVersionId:fixture.courseVersionId??fixture.original.courseVersionId,
   expectedSnapshotId:fixture.original.snapshotId,otherOffering:secondOffering.offering,
    otherTeacherOffer:second.teacherOffer.p_request,
    otherParticipant:{actor:actors.learner,learnerOfferId:second.learnerOffer.p_request,
     invitationId:secondInvitationId},expectedSessions:mainScheduled},
   createSignedLocalLearner:async i=>actors["capacityLearner"+String(i).padStart(2,"0")],
   assertLocalLoopback:async()=>db.includes("@127.0.0.1:")&&api.startsWith("http://127.0.0.1:")&&
    !["NOEL_CORE_DATABASE_URL","DATABASE_URL","SUPABASE_DB_URL","SUPABASE_ACCESS_TOKEN","SUPABASE_SERVICE_ROLE_KEY","SUPABASE_SECRET_KEY"].some(k=>process.env[k]),
  verifyPersonalTeachingCompatibility:async()=>personalCompatibilityProbe({rpc,fixture,
   institutionInvitations:[first.issued.invitationId,second.issued.invitationId]}),
   restoreFixtureCalendarBindings,
   readHistory:async ids=>witness("select jsonb_build_object('admissions',(select coalesce(jsonb_agg(to_jsonb(x) order by x.admission_event_id),'[]') from atlas.teaching_course_offering_admission_events_v1 x where offering_id=any(array['"+ids.map(uuid).join("','")+"']::uuid[])),'capacity',(select coalesce(jsonb_agg(to_jsonb(x) order by x.capacity_event_id),'[]') from atlas.teaching_course_offering_capacity_events_v1 x where offering_id=any(array['"+ids.map(uuid).join("','")+"']::uuid[])),'releases',(select coalesce(jsonb_agg(to_jsonb(x) order by x.seat_release_event_id),'[]') from atlas.teaching_course_offering_seat_release_events_v1 x where offering_id=any(array['"+ids.map(uuid).join("','")+"']::uuid[])))"),
  readOriginalEditions:async()=>witness("select jsonb_agg(row order by id) from (select c.id,jsonb_build_object('course',to_jsonb(c),'sealed',to_jsonb(s)) row from atlas.teaching_courses c join atlas.teaching_course_version_curriculum_snapshots s on s.course_id=c.id where c.id='"+uuid(fixture.courseId)+"') q"),
  assertHistoryMutationDenied:async eventId=>{const targets=[
   ["atlas.teaching_course_offering_admission_events_v1","admission_event_id"],
   ["atlas.teaching_course_offering_capacity_events_v1","capacity_event_id"],
   ["atlas.teaching_course_offering_seat_release_events_v1","seat_release_event_id"]];
   for(const [table,key] of targets){if(witness("select exists(select 1 from "+table+" where "+key+"='"+uuid(eventId)+"')")!==true)continue;
    try{command("psql",[db,"-X","-v","ON_ERROR_STOP=1","-c","SET ROLE authenticated; UPDATE "+table+" SET request_id=request_id WHERE "+key+"='"+uuid(eventId)+"'"],{encoding:"utf8",stdio:["ignore","pipe","pipe"]});}
    catch(error){assert.match(String(error.stderr??""),/42501|permission denied/i,"exact application-role history mutation denial required");return;}
    throw new Error("authenticated role unexpectedly mutated append-only capacity history");
   }
   throw new Error("private fictional history witness did not resolve exact event identity");
  }
  });
  for(const line of globalThis.__TITUS_CAPACITY_PHASES__??[])console.error(line);
  regressionDeps.assertSecondInvitationReused?.(secondIssueCountBeforeCapacity);
  console.log("PASS capacity phase-one: 21 independently authenticated and consented learners, pre-capacity invitations, sealed Classes, active calendar bindings, Offering/Class associations, and positive Class/schedule disclosure");
  console.log("PASS signed schedule fixture: authorized recurrence creation and materialization, exact 15-session associations, sealed-Class disclosure, cross-Offering denial, and inactive-binding denial");
  console.log("PASS signed Offering capacity: 21 consented learners, exact 20-place serialized admission, historical custody, explicit release, independent authority termination, and personal teaching compatibility");
 } else {
 stage="isolation";
 const denyCross=async(actor,name,params)=>{'''
 s=once(s,anchor,insert,'capacity integration before baseline ending')
 s=once(s,'console.log(process.env.RUN_SIGNED_SCHEDULE_PROBE==="1"?baseReceipt+"; signed scheduling acceptance passed":baseReceipt);',
  'console.log(process.env.RUN_SIGNED_SCHEDULE_PROBE==="1"?baseReceipt+"; signed scheduling acceptance passed":baseReceipt);\n }',
  'close capacity-specific scenario branch without an early success exit')
 s=s.replace('globalThis.__TITUS_CAPACITY_PHASES__.push(`TITUS_CAPACITY_PHASE stage=${done} result=passed`);},',
  'const line=`TITUS_CAPACITY_PHASE stage=${done} result=passed`;globalThis.__TITUS_CAPACITY_PHASES__.push(line);console.error(line);},')
 s=s.replace('globalThis.__TITUS_CAPACITY_PHASES__=[];globalThis.__TITUS_CAPACITY_READINESS_DIAGNOSTIC__=undefined;',
  'globalThis.__TITUS_CAPACITY_PHASES__=[];globalThis.__TITUS_CAPACITY_READINESS_DIAGNOSTIC__=undefined;globalThis.__TITUS_CAPACITY_READINESS_RECOVERED__=undefined;globalThis.__TITUS_CAPACITY_PRIVATE_WITNESS_DIAGNOSTIC__=undefined;')
 if s.count(')))"),\n  readOriginalEditions:async()=>witness')==1:
  s=s.replace(')))"),\n  readOriginalEditions:async()=>witness', ')))","capacity_history_witness"),\n  readOriginalEditions:async()=>witness',1)
 elif 'readHistory:async ids=>witness(' not in s or '"capacity_history_witness"' not in s:
  raise SystemExit('REFUSE capacity history witness anchor mismatch')
 if s.count(' q"),\n  assertHistoryMutationDenied:async')==1:
  s=s.replace(' q"),\n  assertHistoryMutationDenied:async',' q","capacity_original_editions_witness"),\n  assertHistoryMutationDenied:async',1)
 elif 'readOriginalEditions:async()=>witness(' not in s or '"capacity_original_editions_witness"' not in s:
  raise SystemExit('REFUSE original edition witness anchor mismatch')
 start=s.index('  assertHistoryMutationDenied:async eventId=>{')
 end=s.index('\n  }\n  });',start)+len('\n  }')
 mutation_witness='''  assertHistoryMutationDenied:async eventId=>{
   const targets=[
    ["atlas.teaching_course_offering_admission_events_v1","admission_event_id"],
    ["atlas.teaching_course_offering_capacity_events_v1","capacity_event_id"],
    ["atlas.teaching_course_offering_seat_release_events_v1","seat_release_event_id"]];
   const id=uuid(eventId),matches=[];
   for(const [table,key] of targets){
    const exists=witness("SELECT to_jsonb(EXISTS(SELECT 1 FROM "+table+" WHERE "+key+"='"+id+"'::uuid))","capacity_event_existence_witness");
    if(typeof exists!=="boolean")capacityWitnessFailure("capacity_event_existence_witness","unexpected_result_type");
    if(exists)matches.push([table,key]);
   }
   if(matches.length===0)capacityWitnessFailure("capacity_event_existence_witness","missing_event");
   if(matches.length!==1)capacityWitnessFailure("capacity_event_existence_witness","ambiguous_event");
   const [table,key]=matches[0];
   const before=witness("SELECT to_jsonb(h) FROM "+table+" h WHERE "+key+"='"+id+"'::uuid","capacity_history_witness");
   if(!before||typeof before!=="object"||Array.isArray(before))capacityWitnessFailure("capacity_history_witness","unexpected_result_type");
   operation="capacity_history_mutation_denial";status=0;code="none";
   const mutation="BEGIN; CREATE TEMP TABLE titus_capacity_mutation_witness(sqlstate text); GRANT INSERT ON pg_temp.titus_capacity_mutation_witness TO authenticated; SET LOCAL ROLE authenticated; DO $w$ DECLARE denied_sqlstate text; BEGIN BEGIN UPDATE "+table+" SET "+key+"="+key+" WHERE "+key+"='"+id+"'::uuid; EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS denied_sqlstate=RETURNED_SQLSTATE; END; INSERT INTO pg_temp.titus_capacity_mutation_witness VALUES (coalesce(denied_sqlstate,'none')); END $w$; SELECT sqlstate FROM pg_temp.titus_capacity_mutation_witness; ROLLBACK;";
   let deniedSqlstate;
   try{deniedSqlstate=command("psql",[db,"-X","-qAt","-v","ON_ERROR_STOP=1","-v","VERBOSITY=verbose","-c",mutation],{encoding:"utf8",stdio:["ignore","pipe","pipe"]}).trim();}
   catch(error){const m=String(error?.stderr??"").match(/ERROR:\\s+([0-9A-Z]{5}):/);const actual=m?.[1]??"none";capacityWitnessFailure("capacity_history_mutation_denial","sql_command_failure",actual);}
   if(deniedSqlstate!=="42501")capacityWitnessFailure("capacity_history_mutation_denial",deniedSqlstate==="none"?"unexpected_successful_mutation":"incorrect_mutation_denial_sqlstate",/^[0-9A-Z]{5}$/.test(deniedSqlstate??"")?deniedSqlstate:"none");
   const after=witness("SELECT to_jsonb(h) FROM "+table+" h WHERE "+key+"='"+id+"'::uuid","capacity_history_witness");
   if(JSON.stringify(after)!==JSON.stringify(before))capacityWitnessFailure("capacity_history_mutation_denial","unexpected_successful_mutation");
  }'''
 s=s[:start]+mutation_witness+s[end:]
 s=s.replace('  for(const line of globalThis.__TITUS_CAPACITY_PHASES__??[])console.error(line);\n','')
 s=s.replace('onReadinessDiagnostic:d=>{const endpoints=', 'onReadinessRecovered:()=>{const previous=globalThis.__TITUS_CAPACITY_READINESS_DIAGNOSTIC__;if(previous){globalThis.__TITUS_CAPACITY_READINESS_RECOVERED__=previous.replace("TITUS_CAPACITY_READINESS_DIAGNOSTIC ","TITUS_CAPACITY_READINESS_RECOVERED ");console.error(globalThis.__TITUS_CAPACITY_READINESS_RECOVERED__);}globalThis.__TITUS_CAPACITY_READINESS_DIAGNOSTIC__=undefined;},onReadinessDiagnostic:d=>{const endpoints=',1)
 scenario.write_text(s)
 # Return full class session list for exact second-Offering association in the derived source.
 # Extend signed local identity fixture with 21 isolated local auth sessions.
 validator=matrix_out/'validate-titus-institution-signed-local.py';v=validator.read_text()
 v=once(v,'def main():','''def validate_capacity_receipts(output_lines, expected_phase_one, returncode):
    exact=[expected_phase_one,
      "PASS signed schedule fixture: authorized recurrence creation and materialization, exact 15-session associations, sealed-Class disclosure, cross-Offering denial, and inactive-binding denial",
      "PASS signed Offering capacity: 21 consented learners, exact 20-place serialized admission, historical custody, explicit release, independent authority termination, and personal teaching compatibility",
      "PASS signed recurrence concurrency, replay, calendar privacy, recurrence discovery, and unauthorized materialization denial"]
    check(returncode==0 and output_lines==exact,"missing exact four ordered capacity acceptance receipts: missing, duplicated, reordered, failed, or unexpected output")
    return exact
def validate_capacity_diagnostics(stderr):
    import re
    pattern=r"TITUS_SCHEDULE_DIAGNOSTIC fixture_assertion=second_offering_exact_fifteen_sessions expected_session_count=15 actual_session_count=([0-9]{1,3}) distinct_occurrence_count=([0-9]{1,3}) missing_expected_occurrence_count=([0-9]{1,3}) unexpected_occurrence_count=([0-9]{1,3}) duplicate_occurrence_count=([0-9]{1,3})"
    return [line for line in stderr.splitlines() if re.fullmatch(pattern,line)]
def validate_capacity_catalog_witness(stderr):
    import re
    pattern=r"TITUS_CAPACITY_CATALOG_WITNESS max_identifier_length=([1-9][0-9]{0,2}) rpc_count=4 seat_release_name_bytes=61"
    witnesses=[]
    for line in stderr.splitlines():
        match=re.fullmatch(pattern,line)
        if match and int(match.group(1))>=61:
            witnesses.append(line)
    return witnesses
def validate_capacity_catalog_failures(stderr):
    import re
    allowed={"capacity_column":{"none"},"capacity_constraint":{"none"},
      "rpc_identifier_length":{"shared_teaching_institution_offering_capacity_set_self_api_v1","shared_teaching_institution_offering_capacity_read_self_api_v1","shared_teaching_institution_participant_admit_self_api_v1","shared_teaching_institution_offering_seat_release_self_api_v1"},
      "rpc_exact_signature":{"shared_teaching_institution_offering_capacity_set_self_api_v1","shared_teaching_institution_offering_capacity_read_self_api_v1","shared_teaching_institution_participant_admit_self_api_v1","shared_teaching_institution_offering_seat_release_self_api_v1"},
      "obsolete_release_identifier":{"shared_teaching_institution_offering_seat_release_self_api_v1"},
      "authenticated_execute":{"shared_teaching_institution_offering_capacity_set_self_api_v1(uuid,integer,uuid)","shared_teaching_institution_offering_capacity_read_self_api_v1(uuid)","shared_teaching_institution_participant_admit_self_api_v1(uuid,uuid,uuid,uuid)","shared_teaching_institution_offering_seat_release_self_api_v1(uuid,uuid,uuid)"},
      "anonymous_nonexecution":{"shared_teaching_institution_offering_capacity_set_self_api_v1(uuid,integer,uuid)","shared_teaching_institution_offering_capacity_read_self_api_v1(uuid)","shared_teaching_institution_participant_admit_self_api_v1(uuid,uuid,uuid,uuid)","shared_teaching_institution_offering_seat_release_self_api_v1(uuid,uuid,uuid)"},
      "function_volatility":{"shared_teaching_scheduled_class_discovery_self_api_v1","shared_teaching_institution_offering_capacity_read_self_api_v1"},
      "history_rls":{"atlas.teaching_course_offering_capacity_events_v1","atlas.teaching_course_offering_admission_events_v1","atlas.teaching_course_offering_seat_release_events_v1"},
      "history_acl":{"atlas.teaching_course_offering_capacity_events_v1","atlas.teaching_course_offering_admission_events_v1","atlas.teaching_course_offering_seat_release_events_v1"},
      "append_only_trigger":{"atlas.teaching_course_offering_capacity_events_v1","atlas.teaching_course_offering_admission_events_v1","atlas.teaching_course_offering_seat_release_events_v1"},
      "foreign_key_integrity":{"seat_release_admission","admission_learner_offer"},"occupancy_index":{"offering_learner_person"},"historical_person_re_admission":{"occupancy_index"}}
    lines=[line for line in stderr.splitlines() if "TITUS_CAPACITY_CATALOG_FAILURE" in line]
    if len(lines)>1: raise AssertionError("duplicate catalog failure diagnostic")
    for line in lines:
        match=re.fullmatch(r"TITUS_CAPACITY_CATALOG_FAILURE assertion=([a-z_]+) operation=([a-z0-9_.(),]+) sqlstate=([0-9A-Z]{5})",line)
        if not match or match.group(3)!="P0001" or match.group(2) not in allowed.get(match.group(1),set()): raise AssertionError("unrecognized catalog failure diagnostic")
    return lines
def validate_capacity_readiness_diagnostics(stderr):
    import re
    pattern=r"TITUS_CAPACITY_READINESS_DIAGNOSTIC endpoint=(shared_teaching_institution_offering_capacity_set_self_api_v1|shared_teaching_institution_offering_capacity_read_self_api_v1|shared_teaching_institution_participant_admit_self_api_v1|shared_teaching_institution_offering_seat_release_self_api_v1) actor_role=(administrator|outsider) attempt=(100|[1-9][0-9]?) http_status=([0-9]{1,3}) code=(none|[A-Z0-9]{5,8}|PGRST[0-9]{3}) classification=(schema_cache_not_ready|authentication_failure|unexpected_authority_response|unexpected_success|database_error|invalid_response|transport_failure|timeout)"
    accepted=[]
    for line in stderr.splitlines():
        match=re.fullmatch(pattern,line)
        if match and int(match.group(3))<=100 and int(match.group(4))<=599:
            accepted.append(line)
    return accepted
def validate_capacity_private_witness_diagnostics(stderr):
    import re
    pattern=r"TITUS_CAPACITY_PRIVATE_WITNESS_DIAGNOSTIC operation=(capacity_history_witness|capacity_original_editions_witness|capacity_event_existence_witness|capacity_history_mutation_denial) classification=(sql_command_failure|invalid_json_serialization|unexpected_result_type|missing_event|ambiguous_event|incorrect_mutation_denial_sqlstate|unexpected_successful_mutation) sqlstate=(none|[0-9A-Z]{5})"
    lines=[line for line in stderr.splitlines() if "TITUS_CAPACITY_PRIVATE_WITNESS_DIAGNOSTIC" in line]
    if len(lines)>1 or any(not re.fullmatch(pattern,line) for line in lines):
        raise AssertionError("unrecognized or duplicate capacity private witness diagnostic")
    return lines
def validate_capacity_recovered_readiness(stderr):
    import re
    pattern=r"TITUS_CAPACITY_READINESS_RECOVERED endpoint=(shared_teaching_institution_offering_capacity_set_self_api_v1|shared_teaching_institution_offering_capacity_read_self_api_v1|shared_teaching_institution_participant_admit_self_api_v1|shared_teaching_institution_offering_seat_release_self_api_v1) actor_role=(administrator|outsider) attempt=(100|[1-9][0-9]?) http_status=([0-9]{1,3}) code=(none|[A-Z0-9]{5,8}|PGRST[0-9]{3}) classification=(schema_cache_not_ready|authentication_failure|unexpected_authority_response|unexpected_success|database_error|invalid_response|transport_failure|timeout)"
    return [line for line in stderr.splitlines() if re.fullmatch(pattern,line)]
def validate_capacity_phases(stderr):
    phases=["capacity-install","capacity-catalog","capacity-schema-reload","capacity-readiness","capacity-signed"]
    expected=["TITUS_CAPACITY_PHASE stage="+phase+" result=passed" for phase in phases]
    actual=[line for line in stderr.splitlines() if line.startswith("TITUS_CAPACITY_PHASE ")]
    if actual!=expected[:len(actual)]:raise AssertionError("capacity phase receipts are duplicated, reordered, or unexpected")
    return actual
def main():''','share exact receipt validation with the connected regression')
 v=once(v,"roles = ('author','learner','outsider','administrator','manager','teacher','unadmittedRoot')",
  "roles = ('author','learner','outsider','administrator','manager','teacher','unadmittedRoot') + tuple('capacityLearner'+str(i).zfill(2) for i in range(1,22))",
  'separate authenticated capacity learners')
 v=once(v,'scheduled-teaching|isolation|personal','scheduled-teaching|capacity-fixture|capacity-install|capacity-catalog|capacity-schema-reload|capacity-readiness|capacity-signed|isolation|personal',
  'allow sanitized capacity execution stage diagnostics')
 v=once(v,'expected="PASS signed institutional rights, personal compatibility, two-Offering isolation, issuance, private writing, submission discovery, feedback, withdrawal and competing issue/withdrawal"\n    if os.getenv("RUN_SIGNED_SCHEDULE_PROBE")=="1":\n        expected += "; signed scheduling acceptance passed"',
  'expected="PASS signed institutional rights, personal compatibility, two-Offering isolation, issuance, private writing, submission discovery, feedback, withdrawal and competing issue/withdrawal"\n    if os.getenv("RUN_SIGNED_CAPACITY_PROBE")=="1":\n        expected="PASS capacity phase-one: 21 independently authenticated and consented learners, pre-capacity invitations, sealed Classes, active calendar bindings, Offering/Class associations, and positive Class/schedule disclosure"\n    elif os.getenv("RUN_SIGNED_SCHEDULE_PROBE")=="1":\n        expected += "; signed scheduling acceptance passed"',
  'scope receipt to capacity operations actually executed')
 v=once(v,'        diagnostic=next((line for line in reversed(run.stderr.splitlines()) if re.fullmatch(pattern,line)),None)\n        raise RuntimeError(diagnostic or "signed child failed without a sanitized diagnostic")',
  '        diagnostic=next((line for line in reversed(run.stderr.splitlines()) if re.fullmatch(pattern,line)),None)\n        schedule_diagnostics=validate_capacity_diagnostics(run.stderr)\n        readiness_diagnostics=validate_capacity_readiness_diagnostics(run.stderr)\n        catalog_failures=validate_capacity_catalog_failures(run.stderr)\n        if catalog_failures:\n            Path(a.output).with_name("titus-offering-capacity-catalog-failure.txt").write_text(catalog_failures[0]+"\\n",encoding="utf-8")\n        catalog_witnesses=validate_capacity_catalog_witness(run.stderr)\n        if catalog_witnesses:\n            Path(a.output).with_name("titus-offering-capacity-catalog-witness.txt").write_text(catalog_witnesses[0]+"\\n",encoding="utf-8")\n        private_witness=validate_capacity_private_witness_diagnostics(run.stderr)\n        if private_witness:\n            Path(a.output).with_name("titus-offering-capacity-private-witness-diagnostic.txt").write_text(private_witness[0]+"\\n",encoding="utf-8")\n        recovered_readiness=validate_capacity_recovered_readiness(run.stderr)\n        if recovered_readiness:\n            Path(a.output).with_name("titus-offering-capacity-readiness-recovered.txt").write_text("\\n".join(recovered_readiness)+"\\n",encoding="utf-8")\n        phase_diagnostics=validate_capacity_phases(run.stderr)\n        raise RuntimeError("\\n".join(x for x in (diagnostic,*readiness_diagnostics,*catalog_failures,*catalog_witnesses,*private_witness,*recovered_readiness,*phase_diagnostics,*schedule_diagnostics) if x) or "signed child failed without a sanitized diagnostic")',
  'parse bounded exact second Offering schedule diagnostic')
 v=once(v,'    output_lines=run.stdout.strip().splitlines()\n    check(len(output_lines)==2 and output_lines[0]==expected and output_lines[1]=="PASS signed recurrence concurrency, replay, calendar privacy, recurrence discovery, and unauthorized materialization denial","missing separate signed recurrence/privacy receipt")\n    Path(a.output).write_text(expected+"\\n",encoding="utf-8")\n    Path(a.output).with_name("titus-signed-recurrence-receipt.txt").write_text(output_lines[1]+"\\n",encoding="utf-8")',
  '    output_lines=run.stdout.strip().splitlines()\n    schedule_receipt="PASS signed schedule fixture: authorized recurrence creation and materialization, exact 15-session associations, sealed-Class disclosure, cross-Offering denial, and inactive-binding denial"\n    recurrence_receipt="PASS signed recurrence concurrency, replay, calendar privacy, recurrence discovery, and unauthorized materialization denial"\n    if os.getenv("RUN_SIGNED_CAPACITY_PROBE")=="1":\n        capacity_receipt="PASS signed Offering capacity: 21 consented learners, exact 20-place serialized admission, historical custody, explicit release, independent authority termination, and personal teaching compatibility"\n        validate_capacity_receipts(output_lines,expected,run.returncode)\n        catalog_failures=validate_capacity_catalog_failures(run.stderr)\n        check(not catalog_failures,"catalog failure diagnostic cannot accompany success")\n        catalog_witnesses=validate_capacity_catalog_witness(run.stderr)\n        check(len(catalog_witnesses)==1,"exact runtime capacity RPC identifier catalog witness required")\n        Path(a.output).with_name("titus-offering-capacity-catalog-witness.txt").write_text(catalog_witnesses[0]+"\\n",encoding="utf-8")\n        phase_lines=validate_capacity_phases(run.stderr)\n        check(len(phase_lines)==5,"capacity installation, catalog, schema reload, signed readiness, and signed proof phase receipts required")\n        for line in phase_lines:\n            phase=line.split("stage=",1)[1].split(" ",1)[0]\n            Path(a.output).with_name("titus-offering-capacity-"+phase+"-receipt.txt").write_text(line+"\\n",encoding="utf-8")\n        readiness_diagnostics=validate_capacity_readiness_diagnostics(run.stderr)\n        if readiness_diagnostics:\n            Path(a.output).with_name("titus-offering-capacity-readiness-diagnostics.txt").write_text("\\n".join(readiness_diagnostics)+"\\n",encoding="utf-8")\n        Path(a.output).with_name("titus-signed-schedule-fixture-receipt.txt").write_text(output_lines[1]+"\\n",encoding="utf-8")\n        Path(a.output).with_name("titus-offering-capacity-receipt.txt").write_text(output_lines[2]+"\\n",encoding="utf-8")\n        Path(a.output).with_name("titus-signed-recurrence-concurrency-receipt.txt").write_text(output_lines[3]+"\\n",encoding="utf-8")\n    else:\n        check(run.returncode==0 and len(output_lines)==2 and output_lines==[expected,recurrence_receipt],"missing separate signed recurrence/privacy receipt")\n        Path(a.output).with_name("titus-signed-recurrence-receipt.txt").write_text(output_lines[1]+"\\n",encoding="utf-8")\n    Path(a.output).write_text(expected+"\\n",encoding="utf-8")',
  'separate exact capacity acceptance receipts and scoped proof artifacts')
 # Pass parent's capacity flag through the validator child process.
 v=once(v,'run=subprocess.run(["node",str(child)],input=json.dumps(payload),text=True,capture_output=True,timeout=180,env={**os.environ,"UNIVERSAL_RECURRENCE_PROOF":"1"})',
  'run=subprocess.run(["node",str(child)],input=json.dumps(payload),text=True,capture_output=True,timeout=300,env={**os.environ,"UNIVERSAL_RECURRENCE_PROOF":"1"})',
  'forward exact capacity proof scope to signed fixture')
 validator.write_text(v)
 for name in ('run_institution_scenario.mjs','validate-titus-institution-signed-local.py','signed_schedule_probe.mjs','signed_participation_probe.mjs'):
  actual=blob((schedule_out/name) if name=='signed_schedule_probe.mjs' else (matrix_out/name))
  print('DERIVED',name,actual)
  if DERIVED_PINS[name] and actual!=DERIVED_PINS[name]:raise SystemExit('REFUSE derived capacity executable pin mismatch: '+name)
if __name__=='__main__':main()
