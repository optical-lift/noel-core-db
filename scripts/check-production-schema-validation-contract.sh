Warning: truncated output (original token count: 26648)
Total output lines: 1606

#!/usr/bin/env bash
set -euo pipefail

workflow=".github/workflows/production-schema-clone-validation.yml"
repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

if [ ! -f "$workflow" ]; then
  echo "Missing $workflow"
  exit 1
fi

python3 - <<'PY'
from pathlib import Path
import re

workflow = Path('.github/workflows/production-schema-clone-validation.yml').read_text()
harness = Path('scripts/validate-production-schema-clone.sh').read_text()
comparator = Path('scripts/compare-schema-lint.py').read_text()
errors = []

def provenance_commands(source):
    lines = source.splitlines()
    commands = []
    for index, line in enumerate(lines):
        if 'verify-exact-git-provenance.py' not in line:
            continue
        command = [line]
        cursor = index
        while command[-1].rstrip().endswith('\\') and cursor + 1 < len(lines):
            cursor += 1
            command.append(lines[cursor])
        commands.append('\n'.join(command))
    return commands

def check_split_provenance(source, label):
    commands = provenance_commands(source)
    if len(commands) != 2:
        errors.append(f'{label} must run both original and revised provenance admissions')
        return
    original, revised = commands
    expected_original = [
        'candidates/shared-atlas-ledger-recurrence-subject-correspondence-v1/reproduction.sql=f8cb04cd4b42fde27347b559aec6777ad120c5e5',
        'candidates/shared-atlas-ledger-recurrence-subject-correspondence-v1/postconditions.sql=f37480189b098a52e43533155987e34517192a29',
    ]
    expected_revised = [
        'candidates/shared-atlas-ledger-recurrence-subject-correspondence-v1/reproduction_v2.sql=541874a36566e527e909ab8e0144efd5298a413f',
        'candidates/shared-atlas-ledger-recurrence-subject-correspondence-v1/postconditions_v2.sql=41ed2468526c71461228a7c84ddc24e910208454',
    ]
    if '--admitted-commit f49b576335ec8cabc2b2371f34066b080c70ad65' not in original:
        errors.append(f'{label} original proofs must use their original admission')
    if '--admitted-commit 16f9cef372fd3aad28f70a247c7331ea022167bf' not in revised:
        errors.append(f'{label} revised proofs must use the revised admission')
    if re.findall(r'--pin (\S+)', original) != expected_original:
        errors.append(f'{label} original admission has an incorrect proof-pin group')
    if re.findall(r'--pin (\S+)', revised) != expected_revised:
        errors.append(f'{label} revised admission has an incorrect proof-pin group')
    source_commit = '--source-commit "$recurrence_head"' if '$recurrence_head' in original else '--source-commit e8377482ce37cba6f27b70fa63d97bb20f5b66aa'
    validator_commit = '--validator-commit "$validator_head"' if '$validator_head' in original else '--validator-commit "$VALIDATOR_HEAD"'
    source_pin = '--source-pin candidates/shared-atlas-ledger-recurrence-subject-correspondence-v1/candidate.sql=a6c87d586cd1205583ac1b430de90a0a241f1844'
    for fragment in (source_commit, validator_commit, source_pin):
        if fragment not in original or fragment not in revised:
            errors.append(f'{label} provenance invocations diverge at {fragment}')

check_split_provenance(workflow, 'Protected workflow')
check_split_provenance(harness, 'Local harness')

on_block = workflow.split('on:', 1)[1].split('\npermissions:', 1)[0] if 'on:' in workflow and '\npermissions:' in workflow else ''
if 'issues:' not in on_block:
    errors.append('Production schema validation must be requested through an issue on canonical main.')
if 'push:' in on_block or 'pull_request:' in on_block or 'schedule:' in on_block or 'workflow_dispatch:' in on_block:
    errors.append('Production schema validation must not run automatically or from an arbitrary branch dispatch.')

required = [
    "github.event.issue.author_association == 'OWNER'",
    "startsWith(github.event.issue.title, 'Production schema validation request:')",
    'environment: production',
    'ref: main',
    'persist-credentials: false',
    'candidate_sha',
    "re.fullmatch(r'[0-9a-f]{40}', candidate_sha)",
    'NOEL_CORE_DATABASE_URL: ${{ secrets.NOEL_CORE_DATABASE_URL }}',
    'supabase db dump',
    '--db-url "$NOEL_CORE_DATABASE_URL"',
    '--role-only',
    '--file "$RUNNER_TEMP/production-custom-roles.sql"',
    '--file "$RUNNER_TEMP/production-user-schema.sql"',
    'ref: ${{ steps.request.outputs.candidate_sha }}',
    'Resolve exact candidate migration package',
    'candidate/validation/fixtures',
    'candidate/validation/migrations',
    'fixture_path=',
    'validation_path=',
    'bash scripts/check-migration-release-lane.sh',
    'bash scripts/validate-production-schema-clone.sh',
    '--candidate-fixture "$CANDIDATE_FIXTURE"',
    '--candidate-validation "$CANDIDATE_VALIDATION"',
    '--roles-dump "$RUNNER_TEMP/production-custom-roles.sql"',
    '--schema-dump "$RUNNER_TEMP/production-user-schema.sql"',
    'Publish validation summary',
    'actions/upload-artifact@v4',
    'if-no-files-found: error',
    'Production schema validation request: Shared Titus scheduled Offering delivery with universal recurrence correspondence',
    'recurrence_candidate_sha',
    'recurrence_source_blob',
    'schedule_discovery_correction_blob',
    'held-titus-scheduled-offering-delivery-subject-correspondence',
    'Checkout held canonical recurrence correction',
    'path: recurrence-correction',
    'candidates/shared-atlas-ledger-recurrence-subject-correspondence-v1/candidate.sql',
    'd81fafd42e4165104f393226d24c3ed4825fe323',
    '90a7489ff0b032db091581b473b159d32e0881f9',
]
for fragment in required:
    if fragment not in workflow:
        errors.append(f'Missing governed schema-validation requirement: {fragment}')

harness_required = [
    "postgresql://postgres:postgres@127.0.0.1:54322/postgres",
    '--candidate-fixture',
    '--candidate-validation',
    'validation fixture safety check',
    'validation fixture may contain data setup only',
    'candidate validation fixture application',
    'candidate migration postconditions',
    'psql "$database_url" -X -v ON_ERROR_STOP=1 -f "$candidate_fixture"',
    'psql "$database_url" -X -v ON_ERROR_STOP=1 -f "$candidate_validation"',
    'supabase db lint --local --schema atlas --level error --fail-on error',
    'run_lint baseline',
    'run_lint candidate',
    'scripts/compare-schema-lint.py',
    'supabase stop --no-backup',
    'psql "$database_url" -X -v ON_ERROR_STOP=1 -f "$roles_dump"',
    'psql "$database_url" -X -v ON_ERROR_STOP=1 -f "$schema_clone"',
    'signed_work_prerequisite_probe',
    'validate-atlas-work-prerequisite-signed-http.py',
    'signed-work-prerequisite.log',
    'signed_connected_work_prerequisite_probe',
    'validate-atlas-connected-work-prerequisite-signed-http.py',
    'signed-connected-work-prerequisite.log',
]
for fragment in harness_required:
    if fragment not in harness:
        errors.append(f'Missing canonical local-harness requirement: {fragment}')

# Disposable Docker host-port isolation must test wildcard bindability,
# not infer availability from a failed localhost connect() or a fixed port.
for fragment in ('secrets.SystemRandom().shuffle(ports)',
                 'sock.bind(("0.0.0.0", port))',
                 'No bindable disposable database port found'):
    if fragment not in harness:
        errors.append('Disposable clone host-port guard missing: '+fragment)

comparator_required = [
    'candidate_by_key.keys() - baseline_by_key.keys()',
    'schema-lint-delta.json',
    'summary.md',
    'return 1 if introduced else 0',
]
for fragment in comparator_required:
    if fragment not in comparator:
        errors.append(f'Missing lint-delta requirement: {fragment}')

# The sole production psql exception is this byte-exact, owner-gated
# SK101 catalog snapshot step. Continue scanning every other workflow byte.
sk101_snapshot_step = '      - name: Snapshot production user schemas read-only\n        shell: bash\n        env:\n          NOEL_CORE_DATABASE_URL: ${{ secrets.NOEL_CORE_DATABASE_URL }}\n          SK101_VERSION: ${{ steps.request.outputs.migration_version }}\n          SK101_CANDIDATE: ${{ steps.request.outputs.candidate_sha }}\n        run: |\n          set -euo pipefail\n          if [[ -z "${NOEL_CORE_DATABASE_URL:-}" ]]; then\n            echo \'::error::The protected production environment is missing NOEL_CORE_DATABASE_URL.\'\n            exit 1\n          fi\n          if [[ "$SK101_VERSION" == 20261203021156 ]]; then\n            [[ "$SK101_CANDIDATE" == 6274e249fddcb518da9a6bf70e3d393ebf5e30ee ]]\n            [[ "$(git hash-object scripts/sk101-acl-snapshot.sql)" == 357914667832c238d6eb76d79ffd293a2d121ecd ]]\n            acl_artifacts="$RUNNER_TEMP/production-schema-validation-artifacts"\n            mkdir -p "$acl_artifacts"\n            sk101_source_acl() {\n              PGOPTIONS="-c default_transaction_read_only=on" \\\n                psql "$NOEL_CORE_DATABASE_URL" -X -qAt -v ON_ERROR_STOP=1 \\\n                -f scripts/sk101-acl-snapshot.sql >"$acl_artifacts/sk101-source-acl-$1.json" 2>"$acl_artifacts/sk101-source-acl-$1.log"\n            }\n            sk101_source_acl before\n          fi\n          supabase db dump \\\n            --db-url "$NOEL_CORE_DATABASE_URL" \\\n            --role-only \\\n            --file "$RUNNER_TEMP/production-custom-roles.sql"\n          supabase db dump \\\n            --db-url "$NOEL_CORE_DATABASE_URL" \\\n            --file "$RUNNER_TEMP/production-user-schema.sql"\n          test -s "$RUNNER_TEMP/production-custom-roles.sql"\n          test -s "$RUNNER_TEMP/production-user-schema.sql"\n          sha256sum "$RUNNER_TEMP/production-custom-roles.sql"\n          sha256sum "$RUNNER_TEMP/production-user-schema.sql"\n          if [[ "$SK101_VERSION" == 20261203021156 ]]; then\n            sk101_source_acl after\n            cmp "$acl_artifacts/sk101-source-acl-before.json" "$acl_artifacts/sk101-source-acl-after.json"\n          fi\n\n'
# The ordinary Work scope adds only these fixed read-only catalog calls to
# the already pinned snapshot step; compare every other byte as before.
ordinary_snapshot_step = "      - name: Snapshot production user schemas read-only\n        shell: bash\n        env:\n          NOEL_CORE_DATABASE_URL: ${{ secrets.NOEL_CORE_DATABASE_URL }}\n          SK101_VERSION: ${{ steps.request.outputs.migration_version }}\n          SK101_CANDIDATE: ${{ steps.request.outputs.candidate_sha }}\n        run: |\n          set -euo pipefail\n          if [[ -z \"${NOEL_CORE_DATABASE_URL:-}\" ]]; then\n            echo '::error::The protected production environment is missing NOEL_CORE_DATABASE_URL.'\n            exit 1\n          fi\n          if [[ \"$SK101_VERSION\" == 20261203021156 ]]; then\n            [[ \"$SK101_CANDIDATE\" == 6274e249fddcb518da9a6bf70e3d393ebf5e30ee ]]\n            [[ \"$(git hash-object scripts/sk101-acl-snapshot.sql)\" == 357914667832c238d6eb76d79ffd293a2d121ecd ]]\n            acl_artifacts=\"$RUNNER_TEMP/production-schema-validation-artifacts\"\n            mkdir -p \"$acl_artifacts\"\n            sk101_source_acl() {\n              PGOPTIONS=\"-c default_transaction_read_only=on\" \\\n                psql \"$NOEL_CORE_DATABASE_URL\" -X -qAt -v ON_ERROR_STOP=1 \\\n                -f scripts/sk101-acl-snapshot.sql >\"$acl_artifacts/sk101-source-acl-$1.json\" 2>\"$acl_artifacts/sk101-source-acl-$1.log\"\n            }\n            sk101_source_acl before\n          fi\n          # Exact ordinary Work source ACL catalog only; read-only and owner-gated.\n          if [[ \"$SK101_VERSION\" == held-ordinary-native-work ]]; then\n            [[ \"$SK101_CANDIDATE\" == fbd834560eada546f3566fe8f6d4b0bc529189db ]]\n            [[ \"$(git hash-object scripts/ordinary-work-source-acl-snapshot.sql)\" == 5ef3617fbda9142a9eea87d8f1e2c6b5d660ff8c ]]\n            ordinary_acl_artifacts=\"$RUNNER_TEMP/production-schema-validation-artifacts\"\n            mkdir -p \"$ordinary_acl_artifacts\"\n            ordinary_source_acl() {\n              PGOPTIONS=\"-c default_transaction_read_only=on\" \\\n                psql \"$NOEL_CORE_DATABASE_URL\" -X -qAt -v ON_ERROR_STOP=1 \\\n                -f scripts/ordinary-work-source-acl-snapshot.sql >\"$ordinary_acl_artifacts/ordinary-work-source-acl-$1.json\" 2>\"$ordinary_acl_artifacts/ordinary-work-source-acl-$1.log\"\n            }\n            ordinary_source_acl before\n          fi\n          supabase db dump \\\n            --db-url \"$NOEL_CORE_DATABASE_URL\" \\\n            --role-only \\\n            --file \"$RUNNER_TEMP/production-custom-roles.sql\"\n          supabase db dump \\\n            --db-url \"$NOEL_CORE_DATABASE_URL\" \\\n            --file \"$RUNNER_TEMP/production-user-schema.sql\"\n          test -s \"$RUNNER_TEMP/production-custom-roles.sql\"\n          test -s \"$RUNNER_TEMP/production-user-schema.sql\"\n          sha256sum \"$RUNNER_TEMP/production-custom-roles.sql\"\n          sha256sum \"$RUNNER_TEMP/production-user-schema.sql\"\n          if [[ \"$SK101_VERSION\" == 20261203021156 ]]; then\n            sk101_source_acl after\n            cmp \"$acl_artifacts/sk101-source-acl-before.json\" \"$acl_artifacts/sk101-source-acl-after.json\"\n          fi\n          if [[ \"$SK101_VERSION\" == held-ordinary-native-work ]]; then\n            ordinary_source_acl after\n            cmp \"$ordinary_acl_artifacts/ordinary-work-source-acl-before.json\" \"$ordinary_acl_artifacts/ordinary-work-source-acl-after.json\"\n          fi\n\n"
old_snapshot = "      - name: Snapshot production user schemas read-only\n        shell: bash\n        env:\n          NOEL_CORE_DATABASE_URL: ${{ secrets.NOEL_CORE_DATABASE_URL }}\n          SK101_VERSION: ${{ steps.request.outputs.migration_version }}\n          SK101_CANDIDATE: ${{ steps.request.outputs.candidate_sha }}\n        run: |\n          set -euo pipefail\n          if [[ -z \"${NOEL_CORE_DATABASE_URL:-}\" ]]; then\n            echo '::error::The protected production environment is missing NOEL_CORE_DATABASE_URL.'\n            exit 1\n          fi\n          if [[ \"$SK101_VERSION\" == 20261203021156 ]]; then\n            [[ \"$SK101_CANDIDATE\" == 6274e249fddcb518da9a6bf70e3d393ebf5e30ee ]]\n            [[ \"$(git hash-object scripts/sk101-acl-snapshot.sql)\" == 357914667832c238d6eb76d79ffd293a2d121ecd ]]\n            acl_artifacts=\"$RUNNER_TEMP/production-schema-validation-artifacts\"\n            mkdir -p \"$acl_artifacts\"\n            sk101_source_acl() {\n              PGOPTIONS=\"-c default_transaction_read_only=on\" \\\n                psql \"$NOEL_CORE_DATABASE_URL\" -X -qAt -v ON_ERROR_STOP=1 \\\n                -f scripts/sk101-acl-snapshot.sql >\"$acl_artifacts/sk101-source-acl-$1.json\" 2>\"$acl_artifacts/sk101-source-acl-$1.log\"\n            }\n            sk101_source_acl before\n          fi\n          supabase db dump \\\n            --db-url \"$NOEL_CORE_DATABASE_URL\" \\\n            --role-only \\\n            --file \"$RUNNER_TEMP/production-custom-roles.sql\"\n          supabase db dump \\\n            --db-url \"$NOEL_CORE_DATABASE_URL\" \\\n            --file \"$RUNNER_TEMP/production-user-schema.sql\"\n          test -s \"$RUNNER_TEMP/production-custom-roles.sql\"\n          test -s \"$RUNNER_TEMP/production-user-schema.sql\"\n          sha256sum \"$RUNNER_TEMP/production-custom-roles.sql\"\n          sha256sum \"$RUNNER_TEMP/production-user-schema.sql\"\n          if [[ \"$SK101_VERSION\" == 20261203021156 ]]; then\n            sk101_source_acl after\n            cmp \"$acl_artifacts/sk101-source-acl-before.json\" \"$acl_artifacts/sk101-source-acl-after.json\"\n          fi\n\n"
if sk101_snapshot_step != old_snapshot:
    errors.append('Prior exact protected SK101 snapshot contract changed.')
# Extend the byte-exact snapshot contract for exactly one separately pinned
# unscheduled Result witness. The old literal remains the independent preimage.
# Do not derive the exception from workflow contents or allow a wildcard SHA.
ordinary_before = "          if [[ \"$SK101_VERSION\" == held-ordinary-native-work ]]; then\n            [[ \"$SK101_CANDIDATE\" == fbd834560eada546f3566fe8f6d4b0bc529189db ]]\n"
unscheduled_before = "          if [[ \"$SK101_VERSION\" == held-ordinary-native-work || \"$SK101_VERSION\" == held-ordinary-native-work-unscheduled ]]; then\n            if [[ \"$SK101_VERSION\" == held-ordinary-native-work ]]; then\n              [[ \"$SK101_CANDIDATE\" == fbd834560eada546f3566fe8f6d4b0bc529189db ]]\n            else\n              [[ \"$SK101_CANDIDATE\" == 3aac85030bc8f830c4935910aabfd44aebaab2b3 ]]\n            fi\n"
ordinary_after = "          if [[ \"$SK101_VERSION\" == held-ordinary-native-work ]]; then\n            ordinary_source_acl after\n"
unscheduled_after = "          if [[ \"$SK101_VERSION\" == held-ordinary-native-work || \"$SK101_VERSION\" == held-ordinary-native-work-unscheduled ]]; then\n            ordinary_source_acl after\n"
if ordinary_snapshot_step.count(ordinary_before) != 1 or ordinary_snapshot_step.count(ordinary_after) != 1:
    errors.append('Prior ordinary Work protected snapshot contract changed.')
exact_snapshot_step = ordinary_snapshot_step.replace(ordinary_before, unscheduled_before, 1).replace(ordinary_after, unscheduled_after, 1)
if workflow.count(exact_snapshot_step) != 1:
    errors.append('Exact combined protected SK101/ordinary Work/unscheduled Result read-only catalog snapshot step missing or changed.')
workflow_without_sk101_snapshot = workflow.replace(exact_snapshot_step, '', 1)

for forbidden in [
    'psql "$NOEL_CORE_DATABASE_URL"',
    "psql '$NOEL_CORE_DATABASE_URL'",
    'supabase db push --linked',
    'supabase migration up --linked',
    'supabase db reset --linked',
    'supabase db reset --db-url',
    'supabase migration up --db-url',
    'supabase db push --db-url',
    'service_role',
]:
    scan = workflow_without_sk101_snapshot if forbidden.startswith('psql ') else workflow
    if forbidden.lower() in scan.lower():
        errors.append(f'Forbidden production-schema-validation behavior: {forbidden}')


# Independent unscheduled Result admission must retain the exact owner request,
# candidate/probe identity, and explicit unscheduled-only receipt boundary.
for fragment in ["3aac85030bc8f830c4935910aabfd44aebaab2b3","ee01adb02a61ea9904b0bb9e9df62c2c4d5f4aed","atlas_ordinary_native_work_unscheduled_result_clone_only_v1","held-ordinary-native-work-unscheduled","Exact owner-held unscheduled ordinary Work Result validation authorization required"]:
    if fragment not in workflow:
        errors.append('Missing held unscheduled Result workflow gate: '+fragment)
for fragment in ["atlas_ordinary_native_work_unscheduled_result_clone_only_v1","ee01adb02a61ea9904b0bb9e9df62c2c4d5f4aed","--journey unscheduled","signed-unscheduled-ordinary-native-work-receipt.txt","PASS independent unscheduled ordinary original exact consent, allocation, same Result and counted carrier invariance; positive recipient placement not exercised or proven"]:
    if fragment not in harness:
        errors.append('Missing held unscheduled Result local gate: '+fragment)

# Exact cumulative Person planning evidence, independent of the mutating transition probe.
for fragment in (
    'c28c90e249c2ec902c7b1fbe9552188a9f8e9cd4',
    '2554236737e7dba3c6b6167745ce89c338cdcaec',
    '619bd89edf7a3535b68f32f9fea33c05519910c1',
    '64b5329e4c546d1a79c84401018139b080f539c0',
    '78a163e06573a85fbdaf7c4e62dfbd0dfe4ccd5d',
    '1b82e698705e473280f1fc55b0e762bce243effb',
    'eb3bbfb45848a7fca90cc503e153f1451d8d7471',
    'atlas_personal_cumulative_planning_evidence_clone_only_v1',
    'held-personal-cumulative-planning-evidence',
    'Exact owner-held cumulative Person planning evidence authorization required',
    'cat "$foundation" "$evidence" > "$candidate_migration"',
    'validate_private_cumulative_planning_evidence.py',
):
    if fragment not in workflow:
        errors.append('Missing exact cumulative Person evidence workflow gate: '+fragment)
for fragment in (
    '2554236737e7dba3c6b6167745ce89c338cdcaec',
    '619bd89edf7a3535b68f32f9fea33c05519910c1',
    '64b5329e4c546d1a79c84401018139b080f539c0',
    '78a163e06573a85fbdaf7c4e62dfbd0dfe4ccd5d',
    '1b82e698705e473280f1fc55b0e762bce243effb',
    'eb3bbfb45848a7fca90cc503e153f1451d8d7471',
    'atlas_personal_cumulative_planning_evidence_clone_only_v1',
    'private_cumulative_planning_probe=true',
    'cmp -s "$candidate_migration" <(cat "$cumulative_foundation" "$cumulative_evidence")',
    'REFUSE unpinned or privileged cumulative Person planning evidence clone proof',
    'test -z "$native_plan_transition_variant"',
    'private-cumulative-planning-receipt.txt',
    'PASS private cumulative nominal evidence: two institutions, Household, exact exclusion, unknown duration, overlapping capacity math, no fit or placement authority, revoked session denial. Second-institution and Household plan rows are clone fixture evidence, not signed plan authoring or universal fit proof.',
):
    if fragment not in harness:
        errors.append('Missing exact cumulative Person evidence local gate: '+fragment)

# Exact private Person capacity extraction and lifecycle clone admissions.
for fragment in (
    'atlas_private_person_capacity_parity_baseline_clone_only_v1',
    'atlas_private_person_capacity_parity_extracted_clone_only_v1',
    'atlas_existing_person_capacity_lifecycle_clone_only_v1',
    'atlas_person_capacity_extraction_lifecycle_composed_clone_only_v1',
    '113a33b054cea82dc6cc96a34f093472aa4fe17b',
    '1a85315598f7da9852f74a059b130811266f3e35',
    '5bc0f80426baba3dcc2d33d0e346d8f4efcc8884',
    '095f3849ad2f4134bc94279942e9440d533cc75a',
    '5fe379f7404a99170e6c1d068c63c0a9440acbfe',
    '14d27bce0c7f850a03640252e0382a4e6066e822',
    '78a163e06573a85fbdaf7c4e62dfbd0dfe4ccd5d',
    'Exact owner-held Person private capacity baseline clone authorization required',
    'Exact owner-held Person private capacity extracted clone authorization required',
    'Exact owner-held existing Person capacity lifecycle clone authorization required',
    '20261210214500',
    '20261210220000',
    'fa399c5b38b4f249ba4406e6168e96134fcec9d9',
    '0452024669b2630ecf77bc2be8293fc7e15a2646',
    'Atlas composed Person capacity extraction and lifecycle guard correction',
    'atlas_existing_person_capacity_lifecycle_guard_correction_clone_only_v1.sql',
    'atlas_person_capacity_extraction_lifecycle_composed_clone_only_v1.sql',
    '823887cd2002aeca839dced7070d94a49f13e708',
    'held-private-person-capacity-baseline',
    'held-private-person-capacity-extracted',
    'held-existing-person-capacity-lifecycle',
    'native_plan_transition_consolidation_held.sql',
    'personal_cumulative_planning_evidence_held.sql',
    'private_capacity_calculation_baseline_held.sql',
    'private_capacity_calculation_extracted_held.sql',
    'validate_private_capacity_calculation_parity.py',
    'validate_existing_person_capacity_lifecycle.py',
):
    if fragment not in workflow:
        errors.append('Missing exact private Person capacity admission: ' + fragment)
for fragment in (
    'REFUSE unpinned or privileged private Person capacity clone proof',
    'REFUSE unpinned or privileged existing Person capacity lifecycle clone proof',
    'REFUSE unpinned or privileged composed Person capacity lifecycle clone proof',
    'private_capacity_variant',
    'existing_person_capacity_lifecycle_probe',
    'existing_person_capacity_guard_composed_probe',
    '--expect-extracted',
    'private_person_capacity_(baseline|extracted)_clone_only_v1',
    'atlas_existing_person_capacity_lifecycle_clone_only_v1',
    'PASS existing Person capacity lifecycle under genuine local session claims and authenticated SQL role; no Work mutations',
    'complete normalized traces externally',
    'No signed public read API acceptance',
):
    if fragment not in harness:
        errors.append('Missing exact pr…14648 tokens truncated…candidate only.
# Retain the original signed C1 and all-Atlas-row/negative test contract.
legacy_task_version = '20261122003235'
legacy_task_name = '20261122003235_atlas_legacy_person_specific_task_trigger_retirement_v1.sql'
legacy_task_sha = '4406fd7e9a6179fa225b33ba663d50ec812a3201'
legacy_task_blobs = (
    'fade2e58598e4e32e49f9e84f481c54b3611ad9f',
    '60ac062da84b34be539ede296dda5434aa58d061',
    'b720cc35fa78f3626a4a0f2c8d3138c7557cdea6',
)
for fragment in (legacy_task_version, legacy_task_name, legacy_task_sha, *legacy_task_blobs,
                 'if [[ "$RELEASE_LANE" == "atlas" && "$MIGRATION_VERSION" == "20261122003235" ]]; then',
                 'test "${#fixtures[@]}" = 1',
                 'test "${#validations[@]}" = 1'):
    if fragment not in workflow:
        errors.append('Exact legacy Task immutable workflow gate missing: ' + fragment)
for fragment in (legacy_task_name, *legacy_task_blobs,
                 'orphan_queue_retirement_proof=true',
                 'signed_work_prerequisite_probe=true',
                 'person-task-original-signed-c1-fixture.log',
                 'Refuse person-specific legacy Task trigger clone unless exact source, original signer, fictional C1 source and full-row proof.',
                 'Refuse exact Task trigger C1 pre-load without fixed source and local-only PostgreSQL.'):
    if fragment not in harness:
        errors.append('Exact legacy Task protected C1/full-row signer missing: ' + fragment)
if not (
    workflow.count('if [[ "$RELEASE_LANE" == "atlas" && "$MIGRATION_VERSION" == "20261122003235" ]]; then') == 1
    and harness.count('if [[ "$(basename "$candidate_migration")" == "' + legacy_task_name + '" ]]; then') == 1
    and harness.count('[[ "$(basename "$candidate_migration")" == "' + legacy_task_name + '" ]]') == 2
    and harness.index('person-task-original-signed-c1-fixture.log')
        < harness.index('phase="candidate validation fixture application"')
        < harness.index('phase="orphan backfill local all-Atlas-row baseline"')
        < harness.index('phase="orphan backfill local all-Atlas-row unchanged after exact deletion"')
    and 'scripts/validate-atlas-access03c-pre1-local-row-integrity.py' in harness
    and 'scripts/validate-atlas-work-prerequisite-signed-http.py' in harness
    and 'scripts/validate-atlas-c1-signed-http.py' in harness
):
    errors.append('Legacy Task trigger deletion must use original protected C1, signed and all-Atlas-row no-loss machinery')

# Exact held Titus classroom matrix amendment and temp-only valid-cursor overlay.
overlay = Path('scripts/prepare-titus-classroom-matrix-overlay.py').read_text()
runner_overlay = Path('scripts/titus_signed_runner_overlay.py').read_text()
preflight_regression = Path('scripts/test-titus-local-service-preflight.py').read_text()
matrix_pins = (
    '4e0585e1db414365db3f4fd957548cb64acf2d9b',
    'ab14549bd82b87e909357095ca79010194cea3d2',
    '262b0cf721c7a8ef4f4fac36d9f0e4392c200ad5',
    '4eba52e0ce7ac4f6396247d60992013331bad9a7',
    'fb101b49d921251a875661de8c585ad8adf47a0b',
    'shared_titus_institutional_classroom_matrix_clone_only_v1',
    'Production schema validation request: Shared Titus institutional classroom matrix',
)
for fragment in matrix_pins:
    if fragment not in workflow and fragment not in overlay:
        errors.append('Exact Titus classroom matrix carrier pin missing: ' + fragment)
for fragment in (
    'FIXTURE_PROVENANCE',
    'cat-file',
    'previous.replace(prior_stage,current_stage,1).replace(prior_receipt,current_receipt,1)!=validator',
    'DERIVED_RUNNER="db8368b29966cc6d8251925b2522e8daa52de4a6"',
    'DERIVED_PARTICIPATION="91809706fbe68d9b3c2ab2ac1de56077488a0ee8"',
    'shutil.copytree(source',
    'runner.write_text',
    'out.exists()',
    'for x in ("print(payload)"',
    'if x not in validator:',
):
    if fragment not in overlay:
        errors.append('Titus temp-only overlay contract missing: ' + fragment)
for fragment in ('crossCursor.status,403','crossCursor.data?.code,"42501"','second.submissionId','first.submissionId'):
    if fragment not in runner_overlay:
        errors.append('Titus signed runner isolation overlay missing: ' + fragment)
withdrawal_contract = Path('scripts/test-titus-institutional-withdrawal-contract.mjs').read_text()
for fragment in (
    '91809706fbe68d9b3c2ab2ac1de56077488a0ee8',
    '4d057865ab2b66e796edfb39d00c48b5d073e91e',
    'PGRST202',
    'wrong_sqlstate',
    'verifyInstitutionParticipationEnd',
    'verifyCompetingIssueWithdrawal',
    'originalB',
    'originalC',
):
    if fragment not in withdrawal_contract:
        errors.append('Titus institutional withdrawal strict regression missing: ' + fragment)
for fragment in ('91809706fbe68d9b3c2ab2ac1de56077488a0ee8',):
    if fragment not in harness or fragment not in workflow:
        errors.append('Titus institutional derived participation pin missing from clone admission: ' + fragment)
for fragment in ('4d057865ab2b66e796edfb39d00c48b5d073e91e',):
    if fragment not in harness or fragment not in workflow:
        errors.append('Titus scheduled derived participation pin missing from clone admission: ' + fragment)
# Cleanup authority is allocated before any fallible matrix source checks,
# and its always-step is constrained to the exact mktemp child of RUNNER_TEMP.
for fragment in (
    'matrix_run_root="$(mktemp -d "$RUNNER_TEMP/titus-institutional-classroom-matrix.XXXXXX")"',
    'echo "matrix_run_root=$matrix_run_root"',
    'echo "matrix_overlay_root=$overlay"',
    'scratch="$matrix_run_root/scratch"',
    'if: always()',
    'MATRIX_RUN_ROOT: ${{ steps.migration.outputs.matrix_run_root }}',
    'runner_temp_real="$(realpath -e -- "$RUNNER_TEMP")"',
    '[[ ! -L "$MATRIX_RUN_ROOT" ]]',
    '[[ "$(dirname "$matrix_run_real")" == "$runner_temp_real" ]]',
    '[[ "$(basename "$matrix_run_real")" =~ ^titus-(institutional-classroom-matrix|scheduled-offering)[.][A-Za-z0-9]{6}$ ]]',
    'rm -rf -- "$matrix_run_real"',
):
    if fragment not in workflow:
        errors.append('Titus matrix run-root cleanup guarantee missing: ' + fragment)
if workflow.index('echo "matrix_run_root=$matrix_run_root"') > workflow.index('expected_head="4e0585e1db414365db3f4fd957548cb64acf2d9b"'):
    errors.append('Titus matrix cleanup path must be published before fallible pin checks')
if 'rm -rf -- "$MATRIX_OVERLAY_ROOT"' in workflow or 'rm -rf -- "$MATRIX_SCRATCH_ROOT"' in workflow:
    errors.append('Titus matrix cleanup must remove only the validated run-owned root')

# Verify the pinned receipt validator enforces a private-stdin / sanitized-output
# boundary before the disposable signed scenario runs.
for fragment in (
    '"input=json.dumps(payload)"',
    '"capture_output=True"',
    'pattern=r"TITUS_DIAGNOSTIC stage=',
    'raise RuntimeError(diagnostic or "signed child failed without a sanitized diagnostic")',
    'check(run.stdout.strip()==expected',
):
    if fragment not in overlay:
        errors.append('Titus matrix diagnostic sanitization pin missing: ' + fragment)
for fragment in ('for x in ("print(payload)"', 'if x in validator:',
                 'REFUSE validator contains an unsanitized payload output path'):
    if fragment not in overlay:
        errors.append('Titus matrix output leak guard missing: ' + fragment)

for fragment in (
    '83fb741a4f15f9f95d4e573738e91ce04975a831',
):
    if fragment in harness:
        errors.append('Obsolete matrix assembly/receipt value remains in harness: ' + fragment)
for fragment in (
    '7c7752a723decaf870ae56350f6fa8aa75aa39e7',
    'matrix_run_root=$matrix_run_root',
    'echo "matrix_overlay_root=$overlay"',
    'scratch="$matrix_run_root/scratch"',
    'MATRIX_RUN_ROOT',
    'realpath -e -- "$RUNNER_TEMP"',
    '[[ ! -L "$MATRIX_RUN_ROOT" ]]',
    '[[ "$(dirname "$matrix_run_real")" == "$runner_temp_real" ]]',
    'titus-(institutional-classroom-matrix|scheduled-offering)[.][A-Za-z0-9]{6}',
    'rm -rf -- "$matrix_run_real"',
    'Clean Titus matrix temporary overlay',
    '--titus-institutional-classroom-matrix-root "$MATRIX_OVERLAY_ROOT"',
):
    if fragment not in workflow:
        errors.append('Titus matrix workflow/cleanup contract missing: ' + fragment)
for fragment in (
    '7c7752a723decaf870ae56350f6fa8aa75aa39e7',
    'db8368b29966cc6d8251925b2522e8daa52de4a6',
    'signed_titus_institutional_classroom_matrix=true',
    'titus-institutional-classroom-matrix-local.log',
    'validate-titus-institution-signed-local.py',
):
    if fragment not in harness:
        errors.append('Titus matrix harness execution contract missing: ' + fragment)

if 'db8368b29966cc6d8251925b2522e8daa52de4a6' not in preflight_regression:
    errors.append('Titus preflight regression must pin the corrected derived runner')

# Exact held scheduled Offering delivery extension of the existing carrier.
schedule_pins = (
    '839b36dc9dfcfb6aab47998875ceb0ba295d1bad',
    '4e0585e1db414365db3f4fd957548cb64acf2d9b',
    '6f530d5ad125d074a69eaf6b9dcd411bc586da2b',
    '0b6124ee5aaba39dfce8c34e98f4af51d5b4db47',
    '0150e5bf742c85ee3a5f00e1a09ac26d8cf7b0c3',
    'c6550155134b135581703717dde1a1f536afc4ae',
    'c0009cff32cab4fc39b36964bc8a952a19b811ae',
    'd5d5fe944f42085a3c4d3acfd9e7f88a4d935aae',
    '9f84a64023b019c85d07926b838bc730139d9333',
    '650e590489d6a5e2a7b81be654cde96b05fb486d',
    'a96dff6c1bb5932abbb66a89c5d6cb76be470307',
    '795dbf7d72ac7cf9e64e047cab2bf3e4eebbb0ef',
    'edcc59a84890c0708bc5617c6996503c6fbab0f9',
    '965dbecfcc3010e4e0c933b229fefbae25b2fee1',
    'shared_titus_scheduled_offering_delivery_clone_only_v1',
    'Production schema validation request: Shared Titus scheduled Offering delivery',
    'RUN_SIGNED_SCHEDULE_PROBE=1',
    'titus-scheduled-offering.XXXXXX',
)
for fragment in schedule_pins:
    if fragment not in workflow and fragment not in harness:
        errors.append('Exact scheduled Offering carrier pin missing: ' + fragment)

# The schedule-only package must bind its actual multi-Class source pins and
# the separate derived runner/setup identities; candidate checkout stays immutable.
schedule_overlay = Path('scripts/prepare-titus-scheduled-offering-overlay.py').read_text()
schedule_class_helper = Path('scripts/titus-schedule-class-outline.mjs').read_text()
for fragment in (
    'c0009cff32cab4fc39b36964bc8a952a19b811ae',
    '9f84a64023b019c85d07926b838bc730139d9333',
    'd5d5fe944f42085a3c4d3acfd9e7f88a4d935aae',
    '650e590489d6a5e2a7b81be654cde96b05fb486d',
    'a96dff6c1bb5932abbb66a89c5d6cb76be470307',
    '795dbf7d72ac7cf9e64e047cab2bf3e4eebbb0ef',
    '0b6124ee5aaba39dfce8c34e98f4af51d5b4db47',
):
    if fragment not in schedule_overlay and fragment not in workflow and fragment not in harness:
        errors.append('Scheduled test-package source pin missing: ' + fragment)
for fragment in (
    'selectNewlyCreatedClass',
    'unit.units[0].unitId',
    'shared_teaching_course_curriculum_snapshot_self_api_v1',
    'assertSealedClassSet',
):
    if fragment not in schedule_overlay:
        errors.append('Scheduled overlay must identify and verify the exact sealed Class set: ' + fragment)
for fragment in (
    'selectNewlyCreatedClass',
    'assertPreparedClassSet',
    'assertSealedClassSet',
    'revisionNumber, 1',
    'item.body',
):
    if fragment not in schedule_class_helper:
        errors.append('Twelve-Class snapshot fixture guard missing: ' + fragment)
for fragment in (
    'signed_runner_blob',
    'derived_runner_blob',
    'signed_setup_blob',
    'signed_participation_blob',
    'derived_participation_blob',
):
    if fragment not in workflow:
        errors.append('Scheduled request admission does not bind the reviewed overlay: ' + fragment)

# The corrected scope must enter the exact recurrence proof and stop before
# later stages whenever either pinned SQL proof fails.
for fragment in (
    'shared_titus_scheduled_offering_delivery_subject_correspondence_clone_only_v1',
    "'reproduction_blob':'541874a36566e527e909ab8e0144efd5298a413f'",
    "'postconditions_blob':'41ed2468526c71461228a7c84ddc24e910208454'",
    "'schedule_discovery_correction_blob':'b3de1f95ff36cf3a46315ad276e90e4c71d5a445'",
    'reproduction_v2.sql=541874a36566e527e909ab8e0144efd5298a413f',
    'postconditions_v2.sql=41ed2468526c71461228a7c84ddc24e910208454',
    "'derived_schedule_probe_blob':'3b8376caccfb55d49c0809778c128a74c3674854'",
    "'derived_validator_blob':'5c41e016672461f175d8383ef6570571f85fcbe0'",
    "'derived_runner_blob':'599454f91fd083275ecf2b5f8362965a3044cd12'",
):
    if fragment not in workflow:
        errors.append('Corrected schedule request pin missing: ' + fragment)
for fragment in (
    'universal_recurrence_proof=false',
    'expected_composition=d81fafd42e4165104f393226d24c3ed4825fe323',
    'expected_composition=90a7489ff0b032db091581b473b159d32e0881f9',
    'expected_composition=965dbecfcc3010e4e0c933b229fefbae25b2fee1',
    'recurrence-baseline-reproduction-receipt.txt',
    'reproduction_v2.sql',
    'postconditions_v2.sql',
    'recurrence-postconditions-receipt.txt',
    'titus-signed-recurrence-receipt.txt',
    'PASS signed recurrence concurrency, replay, calendar privacy, recurrence discovery, and unauthorized materialization denial',
):
    if fragment not in harness:
        errors.append('Corrected schedule orchestration evidence missing: ' + fragment)
if not (harness.index('universal recurrence expected baseline failure reproduction') <
        harness.index('phase="candidate migration application"') <
        harness.index('universal recurrence correspondence PostgreSQL postconditions') <
        harness.index('phase="signed Titus scheduled Offering delivery on disposable clone"')):
    errors.append('Corrected schedule proof stages are not sequential and fail-closed')

# Track D is a separate request scope which composes only accepted Track C in
# phase one and loads the held capacity package only after positive pre-cap checks.
capacity_overlay = Path('scripts/prepare-titus-offering-capacity-overlay.py').read_text()
if 'shared_titus_offering_capacity_clone_only_v1' not in workflow or \
   '--titus-offering-capacity-probe' not in harness:
    errors.append('Distinct Track D request scope or local capacity-probe admission flag missing')
for fragment in (
    'CAPACITY_PINS', 'DERIVED_PINS', '--overlay-ready',
    'prepareSignedCapacityLearners', 'runTwoPhaseSignedCapacityClone',
    'RUN_SIGNED_CAPACITY_PROBE', 'restoreFixtureCalendarBindings',
    'verifyPersonalTeachingCompatibility', 'assertHistoryMutationDenied',
    'pre-capacity learner can retrieve each exact previously issued sealed Class',
    'pre-capacity learner can discover the current scheduled Offering',
    'phaseOne:{independentConsentedLearners:participants.length',
):
    if fragment not in capacity_overlay and fragment not in harness:
        errors.append('Two-phase capacity overlay source/precondition wiring missing: ' + fragment)
if errors:
    print('Production schema validation contract FAILED:')
    for error in errors:
        print(f'- {error}')
    raise SystemExit(1)

print('Production schema validation contract passed: owner-only main workflow, immutable candidate SHA, dependency-complete schema plus custom-role production reads, immutable candidate fixtures/postconditions, DML-only local fixture setup, one local/CI harness, baseline-aware Atlas lint deltas, durable failure artifacts, local-only candidate execution, and no production DDL path.')
PY

# Execute the exact fixture contract test from its immutable candidate commit.
# This is ordinary source CI only: the node test is deterministic and uses no database.
matrix_candidate_sha="4e0585e1db414365db3f4fd957548cb64acf2d9b"
schedule_candidate_sha="839b36dc9dfcfb6aab47998875ceb0ba295d1bad"
schedule_test_root="$(mktemp -d "${RUNNER_TEMP:-/tmp}/titus-schedule-source-test.XXXXXX")"
matrix_source_root="$schedule_test_root/matrix-source"
mkdir -p "$matrix_source_root"
trap 'rm -rf -- "$schedule_test_root"' EXIT
git fetch --no-tags --depth=20 origin "$matrix_candidate_sha"
git fetch --no-tags --depth=1 origin "$schedule_candidate_sha"
test "$(git rev-parse "$matrix_candidate_sha:candidates/shared-titus-institution-delivery-rights-v1/run_institution_scenario.mjs")" = 262b0cf721c7a8ef4f4fac36d9f0e4392c200ad5
test "$(git rev-parse "$schedule_candidate_sha:candidates/shared-titus-institution-delivery-rights-v1/run_institution_scenario.mjs")" = c0009cff32cab4fc39b36964bc8a952a19b811ae
test "$(git rev-parse "$schedule_candidate_sha:candidates/shared-titus-institution-delivery-rights-v1/signed_institution_setup.mjs")" = d5d5fe944f42085a3c4d3acfd9e7f88a4d935aae
test "$(git rev-parse "$schedule_candidate_sha:candidates/shared-titus-institution-delivery-rights-v1/signed_participation_probe.mjs")" = 9f84a64023b019c85d07926b838bc730139d9333
test "$(git rev-parse "$schedule_candidate_sha:candidates/shared-teaching-offering-occurrence-v1/fixture.json")" = 0b6124ee5aaba39dfce8c34e98f4af51d5b4db47
test "$(git rev-parse "$schedule_candidate_sha:candidates/shared-teaching-offering-occurrence-v1/signed_schedule_probe.mjs")" = 0150e5bf742c85ee3a5f00e1a09ac26d8cf7b0c3
test "$(git rev-parse "$schedule_candidate_sha:candidates/shared-teaching-offering-occurrence-v1/schedule_contract.test.mjs")" = c6550155134b135581703717dde1a1f536afc4ae
git archive "$matrix_candidate_sha" candidates/shared-titus-institution-delivery-rights-v1 | tar -x -C "$matrix_source_root"
git archive "$schedule_candidate_sha" candidates/shared-titus-institution-delivery-rights-v1 candidates/shared-teaching-offering-occurrence-v1 scripts/validate-atlas-c1-signed-http.py | tar -x -C "$schedule_test_root"
node --check "$schedule_test_root/candidates/shared-teaching-offering-occurrence-v1/signed_schedule_probe.mjs"
node --test "$schedule_test_root/candidates/shared-teaching-offering-occurrence-v1/schedule_contract.test.mjs"

# Execute deterministic temp-only Track B and Track C overlays, including the
# actual extracted PostgreSQL witness implementations and cumulative 12-Class snapshot fixture.
matrix_candidate_dir="$matrix_source_root/candidates/shared-titus-institution-delivery-rights-v1"
schedule_matrix_candidate_dir="$schedule_test_root/candidates/shared-titus-institution-delivery-rights-v1"
schedule_candidate_dir="$schedule_test_root/candidates/shared-teaching-offering-occurrence-v1"
matrix_overlay="$schedule_test_root/matrix-overlay"
schedule_overlay="$schedule_test_root/schedule-overlay"
schedule_universal_overlay="$schedule_test_root/schedule-universal-overlay"
python3 scripts/prepare-titus-classroom-matrix-overlay.py \
  --candidate-dir "$matrix_candidate_dir" --candidate-root "$repo_root" --output-root "$matrix_overlay"
python3 scripts/prepare-titus-scheduled-offering-overlay.py \
  --candidate-matrix-dir "$schedule_matrix_candidate_dir" \
  --candidate-schedule-dir "$schedule_candidate_dir" \
  --candidate-root "$schedule_test_root" --output-root "$schedule_overlay"
python3 scripts/prepare-titus-scheduled-offering-overlay.py \
  --candidate-matrix-dir "$schedule_matrix_candidate_dir" \
  --candidate-schedule-dir "$schedule_candidate_dir" \
  --candidate-root "$schedule_test_root" --output-root "$schedule_universal_overlay" \
  --universal-recurrence-proof
test "$(git hash-object "$schedule_universal_overlay/candidates/shared-teaching-offering-occurrence-v1/signed_schedule_probe.mjs")" = 3b8376caccfb55d49c0809778c128a74c3674854
test "$(git hash-object "$schedule_universal_overlay/candidates/shared-titus-institution-delivery-rights-v1/run_institution_scenario.mjs")" = 599454f91fd083275ecf2b5f8362965a3044cd12
test "$(git hash-object "$schedule_universal_overlay/candidates/shared-titus-institution-delivery-rights-v1/validate-titus-institution-signed-local.py")" = 5c41e016672461f175d8383ef6570571f85fcbe0
node --check "$schedule_universal_overlay/candidates/shared-teaching-offering-occurrence-v1/signed_schedule_probe.mjs"
node --check "$schedule_universal_overlay/candidates/shared-titus-institution-delivery-rights-v1/run_institution_scenario.mjs"
python3 -m py_compile "$schedule_universal_overlay/candidates/shared-titus-institution-delivery-rights-v1/validate-titus-institution-signed-local.py"
node scripts/test-titus-institutional-withdrawal-contract.mjs \
  "$matrix_candidate_dir/signed_participation_probe.mjs" \
  "$matrix_overlay/candidates/shared-titus-institution-delivery-rights-v1/signed_participation_probe.mjs" \
  "$schedule_matrix_candidate_dir/signed_participation_probe.mjs" \
  "$schedule_overlay/candidates/shared-titus-institution-delivery-rights-v1/signed_participation_probe.mjs"
node scripts/test-titus-participation-witness.mjs \
  "$matrix_candidate_dir/run_institution_scenario.mjs" \
  "$matrix_overlay/candidates/shared-titus-institution-delivery-rights-v1/run_institution_scenario.mjs" \
  "$schedule_test_root/candidates/shared-titus-institution-delivery-rights-v1/run_institution_scenario.mjs" \
  "$schedule_overlay/candidates/shared-titus-institution-delivery-rights-v1/run_institution_scenario.mjs"
node --check "$matrix_overlay/candidates/shared-titus-institution-delivery-rights-v1/run_institution_scenario.mjs"
node --check "$schedule_overlay/candidates/shared-titus-institution-delivery-rights-v1/run_institution_scenario.mjs"
node --check "$schedule_overlay/candidates/shared-titus-institution-delivery-rights-v1/signed_institution_setup.mjs"
node --test scripts/test-titus-schedule-class-outline.mjs
node --test "$schedule_overlay/candidates/shared-teaching-offering-occurrence-v1/schedule_contract.test.mjs"

# Execute the exact schedule migration assembly block using harmless SQL fixtures.
python3 scripts/test-titus-schedule-migration-assembly.py
python3 scripts/test-titus-recurrence-request-parser.py
python3 scripts/test-titus-offering-capacity-request.py
# Rehearse exact held Track D source resolution and run the actual generated
# scenario + two-phase runner under strict local command/RPC doubles.
capacity_candidate_sha="89b23552492c4a2903c8bc83d82f654e9919d3e1"
git fetch --no-tags --depth=1 origin "$capacity_candidate_sha"
capacity_source_root="$schedule_test_root/capacity-source"
mkdir -p "$capacity_source_root"
git archive "$capacity_candidate_sha" candidates/shared-titus-institution-offering-capacity-v1 | tar -x -C "$capacity_source_root"
capacity_source_dir="$capacity_source_root/candidates/shared-titus-institution-offering-capacity-v1"
python3 scripts/test-titus-capacity-pin-consistency.py --capacity-root "$capacity_source_dir"
capacity_overlay="$schedule_test_root/capacity-overlay"
python3 scripts/prepare-titus-offering-capacity-overlay.py \
  --matrix-root "$schedule_matrix_candidate_dir" --schedule-root "$schedule_candidate_dir" \
  --capacity-root "$capacity_source_dir" --candidate-root "$repo_root" \
  --output-root "$capacity_overlay"
node scripts/test-titus-offering-capacity-connected.mjs \
  --overlay-root "$capacity_overlay" --capacity-root "$capacity_source_dir"

# Execute exact classroom and schedule assembly blocks from the protected workflow.
python3 scripts/test-titus-classroom-dependency-order.py
python3 scripts/test-titus-local-supabase-probe-context.py

# Execute Titus signed-service selection, exposure ordering, and sanitized preflight regressions.
python3 scripts/test-titus-local-service-preflight.py

# Execute the actual scheduled Offering checkout, allocation, cleanup, and
# early-failure workflow fragments against isolated Git and filesystem fixtures.
python3 scripts/test-titus-scheduled-offering-execution-guards.py
python3 scripts/test-exact-git-provenance.py

# Keep the held Atlas recurrence identity correction and its PostgreSQL-only
# reproduction/acceptance packet visible in ordinary source and custody CI.
python3 scripts/test-atlas-recurrence-subject-correspondence-contract.py

# Capacity lifecycle correction contracts, including extraction-aware delegation.
python3 scripts/test-atlas-person-capacity-lifecycle-guard-correction-contract.py
