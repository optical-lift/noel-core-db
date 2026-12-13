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
'schedule_discovery_correction_blob':'b3de1f95ff36cf3a46315ad276e90e4c71d5a445','capacity_candidate_sha':'89b23552492c4a2903c8bc83d82f654e9919d3e1',
'capacity_sql_blob':'369c71ae8500b7674a9699e3fa713a54c12a1467','capacity_sql_sha256':'c27dc4211395fe81c4e075d649fc99e93143a3448d91be29d55235a1ced10ad3',
'capacity_postconditions_blob':'6ef8f7bfae168e8af82f60650482570cf7334fd2','capacity_postconditions_sha256':'731bd24c19fbab259020dd87fe13161de5b68b479ea698012d28407f7dca4887',
'capacity_pg17_fixture_blob':'4bb077de506c5581557603748ff3e3e676d5b91b','capacity_pg17_test_blob':'470c13a5c8fa030a7113f82c9f420aa060257919',
'capacity_probe_blob':'47aba2044daba6eeb481f6d0d8a36f7784ccf9c8','capacity_preparer_blob':'ad9affeac0e72fedb224be5056e694376c7a7833',
'capacity_runner_blob':'b3ad6a38c2e1bd4e15604eaf205ee7ffb6a4a854','capacity_contract_blob':'ba1872810cf39ca51d22a3204e8c080199087a29',
'capacity_strict_probe_blob':'73ab8ccce4747c4b7d1faa10ac026f00b82c8693','capacity_strict_fixture_blob':'e57b7e1649a4e35eab2dd12f15ec286f0b11a979',
'capacity_connected_regression_blob':'e7861d7bb18c0b5e2490dc70811647e79e1d9d47',
'capacity_strict_runner_blob':'53ec8977ee188109fd88b0ba651bd372479f396c',
'derived_validator_blob':'a2879b470441ea0147d7e94856d460c700b84fe0','derived_runner_blob':'c91511149058263f330cfc335cc868268514c9b1',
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
