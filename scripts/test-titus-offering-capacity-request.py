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
'schedule_discovery_correction_blob':'b3de1f95ff36cf3a46315ad276e90e4c71d5a445','capacity_candidate_sha':'b4c90dd5c2b87083aa97cf860345eba20cbdac8e',
'capacity_sql_blob':'aa81cda8c550892041f566b8caecf58bcaf75d7a','capacity_sql_sha256':'76520bb8643985c76d0ba32ddd5c552b467dea3a975d1d8b818baba03d60b867',
'capacity_postconditions_blob':'e7cb76810d1f84fecaa1163bc785429196f0f5ee','capacity_postconditions_sha256':'31cde623796e4350deffd078b3892760316cd6ce9587373cdab8da145be9339f',
'capacity_probe_blob':'5d4b8f2a2fe253151f20f10cb74190b3bea92d4d','capacity_preparer_blob':'5e38d6dec68bf4bf8546eadcd6c338045db52707',
'capacity_runner_blob':'938018a0b64a1278e5509e101425c31fc1112a4b','capacity_contract_blob':'ddc6ad7f1893eea41675f1fed25bd5e90c7cceb6',
'capacity_strict_probe_blob':'3ba3ae6791bb680bf1c31b4bd4ba0f489fcad407','capacity_strict_fixture_blob':'995e0a0cb98d464cef19b7822624ae2eea0a6cab',
'capacity_connected_regression_blob':'d944edf4faaea70cc7d71b41f58075f889af3971',
'capacity_strict_runner_blob':'38854b4f3531b5ea200da6be1013a857ce12ae90',
'derived_validator_blob':'16924e7aad4069c2a3c3e442134600c7c3adf1f2','derived_runner_blob':'9d8cc228654440c47957a4aae013502ddd0bdcca',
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
