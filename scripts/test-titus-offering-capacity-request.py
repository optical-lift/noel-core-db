#!/usr/bin/env python3
"""Execute the exact protected workflow request parser for Track D."""
from __future__ import annotations
import os, subprocess, tempfile, textwrap
from pathlib import Path
import yaml

workflow=yaml.safe_load(Path('.github/workflows/production-schema-clone-validation.yml').read_text())
step=next(s for s in workflow['jobs']['validate']['steps'] if s.get('name')=='Resolve governed validation request')
run_block=textwrap.dedent(step['run'])
start=run_block.index("python3 - <<'PY'\n")+len("python3 - <<'PY'\n")
end=run_block.index("\nPY",start)
script=run_block[start:end]
fields={
'diagnostic_scope':'shared_titus_offering_capacity_clone_only_v1','release_lane':'shared','production_target':'zirqkouammpwxlqfbsvf',
'phase_one_composition':'90a7489ff0b032db091581b473b159d32e0881f9','candidate_sha':'839b36dc9dfcfb6aab47998875ceb0ba295d1bad',
'foundation_candidate_sha':'4e0585e1db414365db3f4fd957548cb64acf2d9b','recurrence_candidate_sha':'e8377482ce37cba6f27b70fa63d97bb20f5b66aa',
'schedule_discovery_correction_blob':'b3de1f95ff36cf3a46315ad276e90e4c71d5a445','capacity_candidate_sha':'b461e0262f4a2ff3b129db3dd0b1c0bbab56d3e9',
'capacity_sql_blob':'369c71ae8500b7674a9699e3fa713a54c12a1467','capacity_sql_sha256':'c27dc4211395fe81c4e075d649fc99e93143a3448d91be29d55235a1ced10ad3',
'capacity_postconditions_blob':'6ef8f7bfae168e8af82f60650482570cf7334fd2','capacity_postconditions_sha256':'731bd24c19fbab259020dd87fe13161de5b68b479ea698012d28407f7dca4887',
'capacity_pg17_fixture_blob':'5baba177774a8cb3b47c26baec3cda2c16a06042','capacity_pg17_test_blob':'2f754b0cdc70496739036c87f07f2d97758ba9a3',
'capacity_probe_blob':'53b68a43f529eddd977564805995a098810d34e8','capacity_preparer_blob':'5e38d6dec68bf4bf8546eadcd6c338045db52707',
'capacity_runner_blob':'35f66933276409192f18a8894b32c9c9f6507396','capacity_contract_blob':'9b31bb4485a1f2bae02ea0cf15dcca534304889d',
'capacity_strict_probe_blob':'1354b6f109a2d73d4e12e64568ff61931850b5e6','capacity_strict_fixture_blob':'dc2de903d9f62bcb5f5536008deb96f47198ec4e',
'capacity_connected_regression_blob':'f70ab5f0b60eb8ed42c2b3984e59c54784d44d77',
'capacity_strict_runner_blob':'19834cb81c8900a93f387a8428ba10d78fa2072f',
'derived_validator_blob':'8282a0884190968b2d53332dc871c93129e900a4','derived_runner_blob':'cb16818a14e3afc66b9d7a8d89fa8a097b8af03c',
'derived_schedule_probe_blob':'66c919981be177f02495960ec569bd9a85aeb85c','capacity_derived_participation_blob':'7308cf4f97d963d0c4de25538ce80049ba72e539','class_outline_helper_blob':'795dbf7d72ac7cf9e64e047cab2bf3e4eebbb0ef',
'receipt_validator_blob':'edcc59a84890c0708bc5617c6996503c6fbab0f9','fixture_blob':'0b6124ee5aaba39dfce8c34e98f4af51d5b4db47',
'schedule_sql_blob':'6f530d5ad125d074a69eaf6b9dcd411bc586da2b','schedule_test_blob':'c6550155134b135581703717dde1a1f536afc4ae',
'recurrence_sql_blob':'a6c87d586cd1205583ac1b430de90a0a241f1844'}

def run(body,actor='optical-lift'):
 with tempfile.TemporaryDirectory() as td:
  out=Path(td)/'outputs';env={**os.environ,'ISSUE_TITLE':'Production schema validation request: Shared Titus held Offering capacity',
    'ISSUE_BODY':body,'REQUEST_ACTOR':actor,'REPO_OWNER':'optical-lift','GITHUB_OUTPUT':str(out)}
  r=subprocess.run(['python3','-c',script],env=env,text=True,capture_output=True)
  return r, out.read_text() if out.exists() else ''
body='\n'.join(f'{k}: {v}' for k,v in fields.items())
r,out=run(body)
assert r.returncode==0,(r.stdout,r.stderr)
for line in ('migration_version=held-titus-offering-capacity','release_lane=shared',
             'candidate_sha='+fields['candidate_sha'],'capacity_candidate_sha='+fields['capacity_candidate_sha'],
             'recurrence_candidate_sha='+fields['recurrence_candidate_sha'],'universal_recurrence_proof=1','run_signed_capacity_probe=1'):
 assert line in out,line
r,_=run(body+'\nunreviewed_field: reject')
assert r.returncode!=0,'unexpected request field must fail closed'
r,_=run(body,actor='untrusted-actor')
assert r.returncode!=0,'non-owner protected request must fail closed'
print('PASS exact capacity request, separate candidate pins, owner gate, and unknown-field rejection')
