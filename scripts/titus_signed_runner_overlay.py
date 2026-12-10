"""Exact, deterministic source transformations for temporary Titus validation overlays."""
from __future__ import annotations
import hashlib
from pathlib import Path

def git_blob_sha(path: Path) -> str:
    data=path.read_bytes()
    return hashlib.sha1(b"blob "+str(len(data)).encode()+b"\0"+data).hexdigest()

def replace_once(source: str, old: str, new: str, label: str) -> str:
    if source.count(old)!=1:
        raise SystemExit("REFUSE unexpected "+label+" source anchor")
    return source.replace(old,new,1)

PARTICIPATION_DENIED_OLD=''' const denied=async(actor,request)=>{
  const r=await rpc(actor,endpoint,request);assert.equal(r.status,403);
 };'''
PARTICIPATION_DENIED_NEW=''' const denied=async(actor,request)=>{
  const r=await rpc(actor,endpoint,request);
  assert.equal(r.status,403,"institutional participation denial must be HTTP 403");
  assert.equal(r.data?.code,"42501","institutional participation denial must be authorization SQLSTATE 42501");
 };'''
SEALED_READ_OLD=''' await denied(learner,{p_invitation_id:issued.invitationId,p_unit_id:fixture.original.unitId});'''
SEALED_READ_NEW=''' const withdrawnRead=await rpc(learner,"shared_teaching_private_study_sealed_unit_read_self_api_v1",{
  p_invitation_id:issued.invitationId,p_unit_id:fixture.original.unitId});
 assert.equal(withdrawnRead.status,403,"withdrawn learner cannot retrieve issued sealed Class");
 assert.equal(withdrawnRead.data?.code,"42501","withdrawn Class access must fail through canonical authority");'''
ANSWER_DENIAL_OLD=''' assert.equal(hidden.status,403,"withdrawn Offering teacher cannot read the submission");'''
ANSWER_DENIAL_NEW=''' assert.equal(hidden.status,403,"withdrawn Offering teacher cannot read the submission");
 assert.equal(hidden.data?.code,"42501","withdrawn submission read must fail through canonical authority");'''
RACE_ISSUE_DENIAL_OLD=''' assert([200,403].includes(issueResult.status),"competing issue must either serialize before or deny after withdrawal");'''
RACE_ISSUE_DENIAL_NEW=''' assert([200,403].includes(issueResult.status),"competing issue must either serialize before or deny after withdrawal");
 if(issueResult.status===403)assert.equal(issueResult.data?.code,"42501","post-withdrawal issue denial must be canonical authorization");'''
RACE_RETRY_DENIAL_OLD=''' assert.equal(retry.status,403,"no issue replay may authorize after withdrawal");'''
RACE_RETRY_DENIAL_NEW=''' assert.equal(retry.status,403,"no issue replay may authorize after withdrawal");
 assert.equal(retry.data?.code,"42501","post-withdrawal issue replay must fail through canonical authority");'''
RACE_READ_DENIAL_OLD=''' assert.equal(read.status,403,"withdrawn learner cannot read even if issue won the race");'''
RACE_READ_DENIAL_NEW=''' assert.equal(read.status,403,"withdrawn learner cannot read even if issue won the race");
 assert.equal(read.data?.code,"42501","withdrawn learner read must fail through canonical authority");'''

def patch_participation_probe(source: str) -> str:
    source=replace_once(source,PARTICIPATION_DENIED_OLD,PARTICIPATION_DENIED_NEW,
                        "participation authorization denial helper")
    source=replace_once(source,SEALED_READ_OLD,SEALED_READ_NEW,
                        "withdrawn sealed-Class read endpoint")
    source=replace_once(source,ANSWER_DENIAL_OLD,ANSWER_DENIAL_NEW,
                        "withdrawn submission authorization code")
    source=replace_once(source,RACE_ISSUE_DENIAL_OLD,RACE_ISSUE_DENIAL_NEW,
                        "race issue denial SQLSTATE")
    source=replace_once(source,RACE_RETRY_DENIAL_OLD,RACE_RETRY_DENIAL_NEW,
                        "race replay denial SQLSTATE")
    source=replace_once(source,RACE_READ_DENIAL_OLD,RACE_READ_DENIAL_NEW,
                        "race read denial SQLSTATE")
    return source

WITNESS_OLD='''const witness=sql=>JSON.parse(execFileSync("psql",[db,"-X","-At","-v","ON_ERROR_STOP=1","-c",sql],{
 encoding:"utf8",env:{...process.env,PGOPTIONS:"-c default_transaction_read_only=on"}
}).trim());'''
WITNESS_NEW='''const witness=(sql,name)=>{
 operation=name; status=0; code="none";
 return JSON.parse(execFileSync("psql",[db,"-X","-At","-v","ON_ERROR_STOP=1","-c",sql],{
  encoding:"utf8",env:{...process.env,PGOPTIONS:"-c default_transaction_read_only=on"}
 }).trim());
};'''
READ_SCOPE_NEW=r'''const readScope=(offeringId,teacherOffer,learnerOffer)=>{
  stage="participation";
  operation="participation_scope_witness"; status=0; code="none";
  const sql="select to_jsonb(s) from atlas.require_titus_offering_participation_v1('"+
   uuid(offeringId)+"','"+uuid(teacherOffer)+"','"+uuid(learnerOffer)+"') s";
  let result;
  try {
   result=execFileSync("psql",[db,"-X","-At","-v","ON_ERROR_STOP=1","-c","\\set VERBOSITY verbose","-c",sql],
    {encoding:"utf8",stdio:["ignore","pipe","pipe"]});
  } catch(error) {
   const match=String(error.stderr??"").match(/^ERROR:[ \t]+([A-Z0-9]{5}):/m);
   code=match?.[1]??"none";
   if(code==="42501")return null;
   throw new Error("unexpected exact participation scope witness failure");
  }
  try {
   return JSON.parse(result.trim());
  } catch {
   throw new Error("invalid exact participation scope witness output");
  }
 };'''

def patch_participation_witness(source: str) -> str:
    source=replace_once(source,WITNESS_OLD,WITNESS_NEW,"generic SQL witness")
    source=replace_once(source,
      'const readOffering=id=>witness("select to_jsonb(o) from atlas.teaching_course_offerings o where id=\'"+uuid(id)+"\'");',
      'const readOffering=id=>witness("select to_jsonb(o) from atlas.teaching_course_offerings o where id=\'"+uuid(id)+"\'","offering_witness");',
      "Offering witness diagnostic")
    source=replace_once(source,
      'const captureOriginal=(a,b)=>witness("select jsonb_agg(row order by id) from (select c.id,jsonb_build_object(\'course\',to_jsonb(c),\'sealed\',to_jsonb(s)) row from atlas.teaching_courses c join atlas.teaching_course_version_curriculum_snapshots s on s.course_id=c.id where c.id in (\'"+uuid(a.courseId)+"\',\'"+uuid(b.courseId)+"\')) q");',
      'const captureOriginal=(a,b)=>witness("select jsonb_agg(row order by id) from (select c.id,jsonb_build_object(\'course\',to_jsonb(c),\'sealed\',to_jsonb(s)) row from atlas.teaching_courses c join atlas.teaching_course_version_curriculum_snapshots s on s.course_id=c.id where c.id in (\'"+uuid(a.courseId)+"\',\'"+uuid(b.courseId)+"\')) q","course_seal_witness");',
      "Course seal witness diagnostic")
    source=replace_once(source,
      'const readEvents=id=>witness("select coalesce(jsonb_agg(to_jsonb(e) order by e.recorded_at,e.request_id),\'[]\') from atlas.teaching_institution_participation_events_v1 e where e.offering_id=\'"+uuid(id)+"\'");',
      'const readEvents=id=>witness("select coalesce(jsonb_agg(to_jsonb(e) order by e.recorded_at,e.request_id),\'[]\') from atlas.teaching_institution_participation_events_v1 e where e.offering_id=\'"+uuid(id)+"\'","participation_events_witness");',
      "participation events witness diagnostic")
    start=source.index("const readScope=")
    end=source.index("\nstage=",start)
    block=source[start:end]
    if block.count("require_titus_offering_participation_v1")!=1:
        raise SystemExit("REFUSE unexpected participation witness block")
    source=source[:start]+READ_SCOPE_NEW+source[end:]
    return source

def patch_matrix_runner(source: str) -> str:
    source=patch_participation_witness(source)
    anchor='stage="isolation";\nconst denyCross=async(actor,name,params)=>{'
    addition='''stage="isolation";
assert.notEqual(first.submissionId,second.submissionId,"each live Offering must have a distinct valid submission cursor");
for (const [target, teacherOffer, foreignCursor] of [
 [offering,first.teacherOffer,second.submissionId],
 [secondOffering.offering,second.teacherOffer,first.submissionId],
]) {
 const crossCursor=await rpc(actors.teacher,"shared_teaching_institution_review_inbox_self_api_v1",
  {p_offering:target,p_teacher_offer:teacherOffer.p_request,p_before:foreignCursor});
 assert.equal(crossCursor.status,403,"foreign Offering submission cursor must be denied");
 assert.equal(crossCursor.data?.code,"42501","foreign Offering cursor must fail closed");
}
const denyCross=async(actor,name,params)=>{'''
    return replace_once(source,anchor,addition,"matrix cursor-denial overlay")

def patch_schedule_runner(source: str) -> str:
    source=patch_participation_witness(source)
    anchor='  execFileSync("psql",[db,"-X","-v","ON_ERROR_STOP=1","-c",\n   "update ledger.occurrence_calendar_bindings'
    addition='  operation="calendar_binding_fixture_mutator"; status=0; code="none";\n'+anchor
    return replace_once(source,anchor,addition,"schedule mutator diagnostic reset")

def patch_schedule_probe(source: str) -> str:
    old=''' const materialized=await request(scheduler,materialize,{
  p_ledger_id:fixture.canonicalLedgerId,p_recurrence_series_id:created.data.seriesId,
  p_start_date:plan.startDate,p_end_date:plan.endDate
 },"atlas");
 assertOk(materialized,"signed occurrence materialization");
 const occurrences=materialized.data.materialized;'''
    new=''' const materializeArgs={p_ledger_id:fixture.canonicalLedgerId,p_recurrence_series_id:created.data.seriesId,
  p_start_date:plan.startDate,p_end_date:plan.endDate};
 const [materialized,competingMaterialized]=await Promise.all([
  request(scheduler,materialize,materializeArgs,"atlas"),
  request(scheduler,materialize,materializeArgs,"atlas")
 ]);
 assertOk(materialized,"first competing signed occurrence materialization");
 assertOk(competingMaterialized,"second competing signed occurrence materialization");
 const occurrences=materialized.data.materialized;
 assert.deepEqual(competingMaterialized.data.materialized.map(x=>x.occurrenceId),
  occurrences.map(x=>x.occurrenceId),"competing recurrence materializations resolve identical occurrence identities");'''
    source=replace_once(source,old,new,"concurrent signed range materialization")
    anchor=''' assert.equal(occurrences.length,15,"five-week fixture materializes 15 occurrences");
 assertQnaFixtureAnchors(scheduleFixture);'''
    addition=''' assert.equal(occurrences.length,15,"five-week fixture materializes 15 occurrences");
 const outsiderMaterialize=await request(actors.outsider,materialize,materializeArgs,"atlas");
 assert.equal(outsiderMaterialize.status,403,"unrelated signed actor cannot materialize the recurrence");
 assert.equal(outsiderMaterialize.data?.code,"42501","unrelated materialization is denied by schedule authority");
 const dateStart=plan.startDate,dateEnd=plan.endDate;
 const windowStart=dateStart+"T00:00:00.000Z",windowEnd=(new Date(Date.parse(dateEnd+"T00:00:00.000Z")+86400000)).toISOString();
 const calendarArgs={p_ledger_id:fixture.canonicalLedgerId,p_window_start:windowStart,p_window_end:windowEnd};
 const recurrenceReadArgs={p_ledger_id:fixture.canonicalLedgerId,p_start_date:dateStart,p_end_date:dateEnd};
 const calendarRead=await request(scheduler,"ledger_resource_calendar_self_api_v1",calendarArgs,"atlas");
 assertOk(calendarRead,"authorized schedule responsibility reads the active Ledger calendar");
 const calendarIds=calendarRead.data.items.map(x=>x.occurrenceId).sort();
 assert.deepEqual(calendarIds,occurrences.map(x=>x.occurrenceId).sort(),"calendar reader sees the exact fifteen materialized occurrences");
 const recurrenceRead=await request(scheduler,"ledger_recurrence_schedule_self_api_v1",recurrenceReadArgs,"atlas");
 assertOk(recurrenceRead,"authorized recurrence responsibility reads the established schedule");
 const recurrenceRows=recurrenceRead.data.instances.filter(x=>x.seriesId===created.data.seriesId);
 assert.equal(recurrenceRows.length,15,"recurrence reader sees the exact fifteen established instances");
 assert.deepEqual(recurrenceRows.map(x=>x.occurrenceId).sort(),occurrences.map(x=>x.occurrenceId).sort(),
  "recurrence reader sees the exact materialized occurrence identities");
 const exactReplay=await request(scheduler,materialize,materializeArgs,"atlas");
 assertOk(exactReplay,"exact signed recurrence materialization replay");
 assert.deepEqual(exactReplay.data.materialized.map(x=>x.occurrenceId),
  occurrences.map(x=>x.occurrenceId),"exact replay preserves every canonical occurrence identity");
 const recurrenceReplay=await request(scheduler,"ledger_recurrence_schedule_self_api_v1",recurrenceReadArgs,"atlas");
 assertOk(recurrenceReplay,"recurrence history read after replay");
 assert.deepEqual(recurrenceReplay.data.instances.filter(x=>x.seriesId===created.data.seriesId),recurrenceRows,
  "exact replay preserves persisted recurrence instance history");
 for(const actor of [actors.outsider,actors.administrator]){
  for(const [endpoint,args] of [["ledger_resource_calendar_self_api_v1",calendarArgs],
   ["ledger_recurrence_schedule_self_api_v1",recurrenceReadArgs]]){
   const denied=await request(actor,endpoint,args,"atlas");
   assert.equal(denied.status,403,"unauthorized signed calendar or recurrence read is HTTP 403");
   assert.equal(denied.data?.code,"42501","unauthorized signed schedule read is denied by responsibility");
  }
 }
 assertQnaFixtureAnchors(scheduleFixture);'''
    return replace_once(source,anchor,addition,"signed calendar and recurrence privacy witnesses")
