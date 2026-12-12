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
'schedule_discovery_correction_blob':'b3de1f95ff36cf3a46315ad276e90e4c71d5a445','capacity_candidate_sha':'34479c7d467162634f8e1bcd46924ae2f4ab8bfc',
'capacity_sql_blob':'369c71ae8500b7674a9699e3fa713a54c12a1467','capacity_sql_sha256':'c27dc4211395fe81c4e075d649fc99e93143a3448d91be29d55235a1ced10ad3',
'capacity_postconditions_blob':'48a173fb05ba337637ac51f1bd3c4ed01fac0e8e','capacity_postconditions_sha256':'a426fc9f8a050dcfb78f54e8eddf32ce0b4294ebb24cd9104070c5ea75fbab58',
'capacity_probe_blob':'53b68a43f529eddd977564805995a098810d34e8','capacity_preparer_blob':'5e38d6dec68bf4bf8546eadcd6c338045db52707',
'capacity_runner_blob':'dc7766b68fba18a0d3d1e99749e6871ae730dcee','capacity_contract_blob':'98e098d24385021ec5facf8de28f157bd831d7da',
'capacity_strict_probe_blob':'1354b6f109a2d73d4e12e64568ff61931850b5e6','capacity_strict_fixture_blob':'dc2de903d9f62bcb5f5536008deb96f47198ec4e',
'capacity_connected_regression_blob':'3f92219467f48378dc64b8bb84a279141a9a1286',
'capacity_strict_runner_blob':'bf58cd14a8c738aa0202ca5b81c8632c15e2ad85',
'derived_validator_blob':'de96288e1d322ac0a1ef3d1140989251d0d60178','derived_runner_blob':'f692ec903b67d9e2d5ee1f7ca4f086148e1ad204',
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
