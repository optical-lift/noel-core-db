#!/usr/bin/env python3
"""Build exact temporary signed-runner and 12-Class setup overlays for Track C."""
from __future__ import annotations
import argparse,shutil
from pathlib import Path
from titus_signed_runner_overlay import git_blob_sha,patch_schedule_runner,patch_participation_probe,patch_schedule_probe,replace_once

MATRIX_PINS={
 "run_institution_scenario.mjs":"c0009cff32cab4fc39b36964bc8a952a19b811ae",
 "signed_participation_probe.mjs":"9f84a64023b019c85d07926b838bc730139d9333",
 "signed_institution_setup.mjs":"d5d5fe944f42085a3c4d3acfd9e7f88a4d935aae",
 "validate-titus-institution-signed-local.py":"edcc59a84890c0708bc5617c6996503c6fbab0f9",
 "signed_rights_probe.mjs":"8aa046c83718bb9aea6d1bfadb9d27a5c8b4cc38",
 "postconditions.sql":"b5bf3a3c1c7bc19343e938e511228574a54ba6d5",
}
SCHEDULE_PINS={
 "candidate.sql":"6f530d5ad125d074a69eaf6b9dcd411bc586da2b",
 "fixture.json":"0b6124ee5aaba39dfce8c34e98f4af51d5b4db47",
 "signed_schedule_probe.mjs":"0150e5bf742c85ee3a5f00e1a09ac26d8cf7b0c3",
 "schedule_contract.test.mjs":"c6550155134b135581703717dde1a1f536afc4ae",
}
DERIVED_RUNNER="650e590489d6a5e2a7b81be654cde96b05fb486d"
DERIVED_UNIVERSAL_RUNNER="599454f91fd083275ecf2b5f8362965a3044cd12"
DERIVED_PARTICIPATION="4d057865ab2b66e796edfb39d00c48b5d073e91e"
DERIVED_SETUP="a96dff6c1bb5932abbb66a89c5d6cb76be470307"
DERIVED_SCHEDULE_PROBE="3b8376caccfb55d49c0809778c128a74c3674854"
DERIVED_VALIDATOR="5c41e016672461f175d8383ef6570571f85fcbe0"
DERIVED_UNIVERSAL_VALIDATOR="5c41e016672461f175d8383ef6570571f85fcbe0"
CLASS_HELPER="795dbf7d72ac7cf9e64e047cab2bf3e4eebbb0ef"
C1_HELPER="1b82e698705e473280f1fc55b0e762bce243effb"

def once(s,old,new,label):
 if s.count(old)!=1: raise SystemExit("REFUSE unexpected "+label+" source anchor")
 return s.replace(old,new,1)

def patch_setup(s):
 s=once(s,'import {randomUUID} from "node:crypto";',
  'import {randomUUID} from "node:crypto";\nimport {selectNewlyCreatedClass,assertPreparedClassSet,assertSealedClassSet} from "../../scripts/titus-schedule-class-outline.mjs";',"setup helper import")
 s=once(s,'    const scheduleUnits=[];\n    for(let index=0;index<unitCount;index++){\n      const unit=await ok(author,"shared_teaching_course_unit_create_self_api_v1",{',
  '    const scheduleUnits=[];\n    const knownUnitIds=new Set();\n    for(let index=0;index<unitCount;index++){\n      const requestedTitle="Observe a leaf "+(index+1);\n      const unit=await ok(author,"shared_teaching_course_unit_create_self_api_v1",{',"cumulative unit creation")
 s=once(s,'p_course_id:courseId,p_request_id:randomUUID(),p_kind:"lesson",p_title:"Observe a leaf "+(index+1)\n      });\n      const unitId=unit.units[0].unitId,activityId=randomUUID();\n      const body="## Question {#titus-activity:"+activityId+"}\\\\n\\\\nWhat did you observe?";',
  'p_course_id:courseId,p_request_id:randomUUID(),p_kind:"lesson",p_title:requestedTitle\n      });\n      const createdUnit=selectNewlyCreatedClass({outline:unit,previousUnitIds:knownUnitIds,requestedTitle});\n      for(const item of unit.units)knownUnitIds.add(item.unitId);\n      const unitId=createdUnit.unitId,activityId=randomUUID();\n      const body="## Question {#titus-activity:"+activityId+"}\\n\\nWhat did you observe?";',"exact new Class and question text")
 s=once(s,'      scheduleUnits.push({unitId,activityId,revisionId:saved.material.revisionId,body});\n    }\n    const sealed=await ok(author,"shared_teaching_private_study_prepare_edition_self_api_v1",{\n      p_course_id:courseId,p_request_id:randomUUID(),p_title:"Fictional exact teaching edition"\n    });\n    assert(sealed.courseVersionId&&sealed.snapshotId);',
  '      assert(saved.material?.revisionId,"saved Class must return its exact revision identity");\n      scheduleUnits.push({unitId,activityId,revisionId:saved.material.revisionId,basedOnRevision:0,\n        title:requestedTitle,body});\n    }\n    assertPreparedClassSet(scheduleUnits,unitCount);\n    const sealed=await ok(author,"shared_teaching_private_study_prepare_edition_self_api_v1",{\n      p_course_id:courseId,p_request_id:randomUUID(),p_title:"Fictional exact teaching edition"\n    });\n    assert(sealed.courseVersionId&&sealed.snapshotId);\n    const snapshot=await ok(author,"shared_teaching_course_curriculum_snapshot_self_api_v1",{\n      p_course_version_id:sealed.courseVersionId\n    });\n    assert.equal(snapshot.snapshotId,sealed.snapshotId,"author snapshot must match the sealed edition receipt");\n    assertSealedClassSet({sealed,snapshot,classes:scheduleUnits,expectedCount:unitCount});',"sealed 12-Class verification")
 return s

def main():
 p=argparse.ArgumentParser()
 p.add_argument("--candidate-matrix-dir",required=True,type=Path)
 p.add_argument("--candidate-schedule-dir",required=True,type=Path)
 p.add_argument("--candidate-root",required=True,type=Path)
 p.add_argument("--output-root",required=True,type=Path)
 p.add_argument("--universal-recurrence-proof",action="store_true")
 a=p.parse_args(); matrix=a.candidate_matrix_dir.resolve();schedule=a.candidate_schedule_dir.resolve();candidate_root=a.candidate_root.resolve();out=a.output_root.resolve()
 if not matrix.is_dir() or not schedule.is_dir() or out.exists():
  raise SystemExit("REFUSE missing source or pre-existing output")
 for name,expected in MATRIX_PINS.items():
  if git_blob_sha(matrix/name)!=expected: raise SystemExit("REFUSE scheduling matrix source pin mismatch: "+name)
 for name,expected in SCHEDULE_PINS.items():
  if git_blob_sha(schedule/name)!=expected: raise SystemExit("REFUSE scheduling fixture source pin mismatch: "+name)
 (out/"candidates").mkdir(parents=True)
 (out/"scripts").mkdir()
 matrix_out=out/"candidates/shared-titus-institution-delivery-rights-v1"
 schedule_out=out/"candidates/shared-teaching-offering-occurrence-v1"
 shutil.copytree(matrix,matrix_out);shutil.copytree(schedule,schedule_out)
 participation=matrix_out/"signed_participation_probe.mjs"
 participation.write_text(patch_participation_probe(participation.read_text()))
 if git_blob_sha(participation)!=DERIVED_PARTICIPATION: raise SystemExit("REFUSE derived scheduled participation probe hash mismatch")
 helper=Path(__file__).parent/"titus-schedule-class-outline.mjs"
 if git_blob_sha(helper)!=CLASS_HELPER: raise SystemExit("REFUSE class-outline helper hash mismatch")
 shutil.copy2(helper,out/"scripts"/helper.name)
 c1=candidate_root/"scripts/validate-atlas-c1-signed-http.py"
 if git_blob_sha(c1)!=C1_HELPER: raise SystemExit("REFUSE signed HTTP helper hash mismatch")
 shutil.copy2(c1,out/"scripts"/c1.name)
 runner=matrix_out/"run_institution_scenario.mjs"
 runner.write_text(patch_schedule_runner(runner.read_text()))
 setup=matrix_out/"signed_institution_setup.mjs"
 setup.write_text(patch_setup(setup.read_text()))
 expected_runner=DERIVED_RUNNER
 if a.universal_recurrence_proof:
  runner.write_text(replace_once(runner.read_text(),
   'console.log(process.env.RUN_SIGNED_SCHEDULE_PROBE==="1"?baseReceipt+"; signed scheduling acceptance passed":baseReceipt);',
   'console.log(process.env.RUN_SIGNED_SCHEDULE_PROBE==="1"?baseReceipt+"; signed scheduling acceptance passed":baseReceipt);\nif(process.env.UNIVERSAL_RECURRENCE_PROOF==="1")console.log("PASS signed recurrence concurrency, replay, calendar privacy, recurrence discovery, and unauthorized materialization denial");',
   "separate signed recurrence proof receipt"))
  expected_runner=DERIVED_UNIVERSAL_RUNNER
 if git_blob_sha(runner)!=expected_runner: raise SystemExit("REFUSE derived scheduled runner hash mismatch")
 if git_blob_sha(setup)!=DERIVED_SETUP: raise SystemExit("REFUSE derived 12-Class setup hash mismatch")
 if a.universal_recurrence_proof:
  schedule_probe=schedule_out/"signed_schedule_probe.mjs"
  schedule_probe.write_text(patch_schedule_probe(schedule_probe.read_text()))
  if git_blob_sha(schedule_probe)!=DERIVED_SCHEDULE_PROBE: raise SystemExit("REFUSE derived schedule privacy/concurrency probe hash mismatch")
  validator=matrix_out/"validate-titus-institution-signed-local.py"
  validator.write_text(replace_once(validator.read_text(),
   "ARRAY['recurrence.write','calendar.write']",
   "ARRAY['recurrence.write','calendar.write','recurrence.read','calendar.read']",
   "fixture-only scheduler read responsibilities"))
  validator.write_text(replace_once(validator.read_text(),
   '    check(run.stdout.strip()==expected,"missing signed institutional acceptance receipt")\n    Path(a.output).write_text(expected+"\\n",encoding="utf-8")',
   '    output_lines=run.stdout.strip().splitlines()\n    check(len(output_lines)==2 and output_lines[0]==expected and output_lines[1]=="PASS signed recurrence concurrency, replay, calendar privacy, recurrence discovery, and unauthorized materialization denial","missing separate signed recurrence/privacy receipt")\n    Path(a.output).write_text(expected+"\\n",encoding="utf-8")\n    Path(a.output).with_name("titus-signed-recurrence-receipt.txt").write_text(output_lines[1]+"\\n",encoding="utf-8")',
   "separate signed recurrence receipt capture"))
  validator.write_text(validator.read_text().replace('input=json.dumps(payload),text=True,capture_output=True,timeout=180)',
   'input=json.dumps(payload),text=True,capture_output=True,timeout=180,env={**os.environ,"UNIVERSAL_RECURRENCE_PROOF":"1"})'))
  if git_blob_sha(validator)!=DERIVED_UNIVERSAL_VALIDATOR: raise SystemExit("REFUSE derived signed fixture validator hash mismatch")
 if git_blob_sha(matrix/"run_institution_scenario.mjs")!=MATRIX_PINS["run_institution_scenario.mjs"] or git_blob_sha(matrix/"signed_institution_setup.mjs")!=MATRIX_PINS["signed_institution_setup.mjs"]:
  raise SystemExit("REFUSE candidate source was modified")
 print("PASS scheduling source pins, signed witness and participation overlays, exact 12-Class sealed snapshot, and immutable candidate sources")
if __name__=="__main__": main()
