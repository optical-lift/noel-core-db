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
