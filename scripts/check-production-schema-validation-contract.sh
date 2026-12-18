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
    'Production schema validation request: Atlas Person/day correspondence and fit signed current-schema',
    'atlas_person_day_correspondence_and_fit_signed_clone_only_v1',
    'f99f970a3b25191f06ad764c599e4e646c25e021',
    'e8796142cd9856dd01b4a07346d789c044f23011',
    'd20e7ae2e3180f65bba3986659b35953a0192d16',
    '78e2dcccd75d9634a4b736eac9b6de7b8ae0c7ed',
    'PERSON_DAY_ARBITRATION_PROBE',
    'person_day_arbitration_probe',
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
    'restore_schema_input="$schema_clone"',
    'psql "$database_url" -X -v ON_ERROR_STOP=1 -f "$restore_schema_input"',
    'python3 "$repo_root/scripts/prepare-worker-owner-schema-restore.py" "$schema_clone" "$restore_schema_input"',
    'Worker owner schema CREATE boundary not restored',
    'signed_work_prerequisite_probe',
    'validate-atlas-work-prerequisite-signed-http.py',
    'signed-work-prerequisite.log',
    'signed_connected_work_prerequisite_probe',
    'validate-atlas-connected-work-prerequisite-signed-http.py',
    'signed-connected-work-prerequisite.log',
    '--person-day-arbitration-probe',
    'validate_signed_person_day_arbitration.py',
    'person-day-signed-receipt.json',
    'person_day_arbitration_probe',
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
# Only the exact numbered Neim v2 package may capture the two installed v1 RPCs.
# The independent literal below extends the previous preimage, not the live workflow.
neim_before_anchor = "          supabase db dump \\\n            --db-url \"$NOEL_CORE_DATABASE_URL\" \\\n            --role-only"
neim_before = "          # Exact held Neim v2 package only: compare narrow v1 function ACL metadata across the restore.\n          if [[ \"$SK101_VERSION\" == 20261213190836 ]]; then\n            [[ \"$SK101_CANDIDATE\" == 5a0baebebd986d18ff0dff548aa34c5ce1eb7394 ]]\n            [[ \"$(git hash-object scripts/neim-v1-acl-snapshot.sql)\" == b2e08837ae20f03e43068e7ca72d67714153371b ]]\n            neim_acl_artifacts=\"$RUNNER_TEMP/production-schema-validation-artifacts\"\n            mkdir -p \"$neim_acl_artifacts\"\n            neim_source_acl() {\n              PGOPTIONS=\"-c default_transaction_read_only=on\" \\\n                psql \"$NOEL_CORE_DATABASE_URL\" -X -qAt -v ON_ERROR_STOP=1 \\\n                -f scripts/neim-v1-acl-snapshot.sql >\"$neim_acl_artifacts/neim-v1-source-acl-$1.json\" 2>\"$neim_acl_artifacts/neim-v1-source-acl-$1.log\"\n            }\n            neim_source_acl before\n          fi\n"
neim_after_anchor = "          sha256sum \"$RUNNER_TEMP/production-user-schema.sql\""
neim_after = "\n          if [[ \"$SK101_VERSION\" == 20261213190836 ]]; then\n            neim_source_acl after\n            cmp \"$neim_acl_artifacts/neim-v1-source-acl-before.json\" \"$neim_acl_artifacts/neim-v1-source-acl-after.json\"\n          fi"
if exact_snapshot_step.count(neim_before_anchor) != 1 or exact_snapshot_step.count(neim_after_anchor) != 1:
    errors.append('Prior protected catalog snapshot preimage changed.')
exact_snapshot_step = exact_snapshot_step.replace(neim_before_anchor, neim_before + neim_before_anchor, 1).replace(neim_after_anchor, neim_after_anchor + neim_after, 1)
# Only this held Titus package adds a fixed read-only catalog query for four installed Course functions.
titus_before_anchor = "          # Exact ordinary Work source ACL catalog only; read-only and owner-gated.\n"
titus_before = "          # Exact held Titus source authority, catalog metadata only.\n          if [[ \"$SK101_VERSION\" == held-titus-person-first || \"$SK101_VERSION\" == 20261215025717 || \"$SK101_VERSION\" == held-titus-ordinary-audio || \"$SK101_VERSION\" == 20261215153947 || \"$SK101_VERSION\" == held-titus-personal-audio-attachments || \"$SK101_VERSION\" == 20261215180052 || \"$SK101_VERSION\" == held-titus-radio-sharing || \"$SK101_VERSION\" == 20261216044609 || \"$SK101_VERSION\" == 20261217183132 ]]; then\n            if [[ \"$SK101_VERSION\" == 20261217183132 ]]; then\n              [[ \"$SK101_CANDIDATE\" == b5b3bff0fab4147370abfb89b30c1adf5995711a ]]\n            elif [[ \"$SK101_VERSION\" == 20261216044609 ]]; then\n              [[ \"$SK101_CANDIDATE\" == cddb2d763fb01be6d1bc80c5f28179c571ee1cda ]]\n            elif [[ \"$SK101_VERSION\" == held-titus-radio-sharing ]]; then\n              [[ \"$SK101_CANDIDATE\" == 6d0164014c31c0e3c669d35bf1c32fab9e41851f ]]\n            elif [[ \"$SK101_VERSION\" == 20261215180052 ]]; then\n              [[ \"$SK101_CANDIDATE\" == 830a7a320523d3ba29455b902ab8a90a2fc5f604 ]]\n            elif [[ \"$SK101_VERSION\" == held-titus-personal-audio-attachments ]]; then\n              [[ \"$SK101_CANDIDATE\" == d2bfc379d26d11b8efdc667bf1e6ca59db699368 ]]\n            elif [[ \"$SK101_VERSION\" == 20261215153947 ]]; then\n              [[ \"$SK101_CANDIDATE\" == fe249efa243f441f926e0d5990722b3a112605f2 ]]\n            elif [[ \"$SK101_VERSION\" == held-titus-ordinary-audio ]]; then\n              [[ \"$SK101_CANDIDATE\" == 3e325f878bb40e6602d2b95d553487ce0d177bcf ]]\n            elif [[ \"$SK101_VERSION\" == 20261215025717 ]]; then\n              [[ \"$SK101_CANDIDATE\" == 0b5c14e3aee95315d00341d55c48fbd50cd76609 ]]\n            else\n              [[ \"$SK101_CANDIDATE\" == 6657188ba6be652ce13ce90de9d0e1497537898c ]]\n            fi\n            [[ \"$(git hash-object scripts/titus-person-first-authority-snapshot.sql)\" == ac37d77b03716fa10328ee6551f412ede10dadaa ]]\n            titus_acl_artifacts=\"$RUNNER_TEMP/production-schema-validation-artifacts\"\n            mkdir -p \"$titus_acl_artifacts\"\n            titus_source_acl() {\n              PGOPTIONS=\"-c default_transaction_read_only=on\" \\\n                psql \"$NOEL_CORE_DATABASE_URL\" -X -qAt -v ON_ERROR_STOP=1 \\\n                -f scripts/titus-person-first-authority-snapshot.sql >\"$titus_acl_artifacts/titus-authority-source-$1.json\"\n            }\n            titus_source_acl before\n          fi\n"
titus_after = "\n          if [[ \"$SK101_VERSION\" == held-titus-person-first || \"$SK101_VERSION\" == 20261215025717 || \"$SK101_VERSION\" == held-titus-ordinary-audio || \"$SK101_VERSION\" == 20261215153947 || \"$SK101_VERSION\" == held-titus-personal-audio-attachments || \"$SK101_VERSION\" == 20261215180052 || \"$SK101_VERSION\" == held-titus-radio-sharing || \"$SK101_VERSION\" == 20261216044609 || \"$SK101_VERSION\" == 20261217183132 ]]; then\n            titus_source_acl after\n            cmp \"$titus_acl_artifacts/titus-authority-source-before.json\" \"$titus_acl_artifacts/titus-authority-source-after.json\"\n          fi"
if exact_snapshot_step.count(titus_before_anchor) != 1 or exact_snapshot_step.count(neim_after_anchor) != 1:
    errors.append('Prior protected Titus catalog snapshot preimage changed.')
exact_snapshot_step = exact_snapshot_step.replace(titus_before_anchor, titus_before + titus_before_anchor, 1).replace(neim_after_anchor, neim_after_anchor + titus_after, 1)
# Extend the exact snapshot exception only for the two installed Radio relay RPCs.
radio_before_anchor = "            titus_source_acl before\n          fi"
radio_before = "            titus_source_acl before\n            if [[ \"$SK101_VERSION\" == 20261217183132 ]]; then\n              [[ \"$(git hash-object scripts/radio-relay-acl-snapshot.sql)\" == eb6dfa38aca66b9b489fb05b982cbac61619b4c4 ]]\n              radio_relay_source_acl() {\n                PGOPTIONS=\"-c default_transaction_read_only=on\" \\\n                  psql \"$NOEL_CORE_DATABASE_URL\" -X -qAt -v ON_ERROR_STOP=1 \\\n                  -f scripts/radio-relay-acl-snapshot.sql >\"$titus_acl_artifacts/radio-relay-source-$1.json\"\n              }\n              radio_relay_source_acl before\n            fi\n          fi"
radio_after_anchor = "            cmp \"$titus_acl_artifacts/titus-authority-source-before.json\" \"$titus_acl_artifacts/titus-authority-source-after.json\"\n          fi"
radio_after = "            cmp \"$titus_acl_artifacts/titus-authority-source-before.json\" \"$titus_acl_artifacts/titus-authority-source-after.json\"\n            if [[ \"$SK101_VERSION\" == 20261217183132 ]]; then\n              radio_relay_source_acl after\n              cmp \"$titus_acl_artifacts/radio-relay-source-before.json\" \"$titus_acl_artifacts/radio-relay-source-after.json\"\n            fi\n          fi"
if exact_snapshot_step.count(radio_before_anchor) != 1 or exact_snapshot_step.count(radio_after_anchor) != 1:
    errors.append('Prior exact protected Radio relay ACL snapshot preimage changed.')
exact_snapshot_step = exact_snapshot_step.replace(radio_before_anchor, radio_before, 1).replace(radio_after_anchor, radio_after, 1)
if workflow.count(exact_snapshot_step) != 1:
    errors.append('Exact combined protected SK101/ordinary Work/unscheduled Result/Neim/Titus read-only catalog snapshot step missing or changed.')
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


# Collection identity must retain the exact numbered package and full sharing journey.
for fragment in ("20261217183132","b5b3bff0fab4147370abfb89b30c1adf5995711a","261862038b5f75ba308d31cd3997dc74b5b13235","e0138fe8ede12881c0f865463facd4b5277508e9","26fc4c28a89d17f6c769ecd79fe0b4ab743c1703","e031e9c0b9f5529c5606947a94a93f00d7a17d7f","569f7862c192ffcb49195cf9b5e181807bd6be54","Exact owner-numbered Radio collection identity validation required"):
    if fragment not in workflow:
        errors.append('Missing numbered Radio identity workflow gate: '+fragment)
for fragment in ("20261217183132","b5b3bff0fab4147370abfb89b30c1adf5995711a","261862038b5f75ba308d31cd3997dc74b5b13235","e0138fe8ede12881c0f865463facd4b5277508e9","26fc4c28a89d17f6c769ecd79fe0b4ab743c1703","e031e9c0b9f5529c5606947a94a93f00d7a17d7f","569f7862c192ffcb49195cf9b5e181807bd6be54","identity_args=(--identity)","PASS signed Radio collection identity lifecycle",'expected["signedCollectionIdentity"]="PASS"'):
    if fragment not in harness:
        errors.append('Missing numbered Radio identity local gate: '+fragment)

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
        errors.append('Missing exact private Person capacity local gate: ' + fragment)

# Exact independent native plan transition clone variants, no new snapshot exception.
for fragment in ["77b2ecb2e4635fe5ebb8f02d198bcf1a2794956e","0d8fc9ed844d5d8caff39a0fca9fb5d5c7228ecd","2554236737e7dba3c6b6167745ce89c338cdcaec","b20dbb75ab4453fd1f5d374c07d66bdbba880956","78a163e06573a85fbdaf7c4e62dfbd0dfe4ccd5d","atlas_native_plan_transition_baseline_clone_only_v1","atlas_native_plan_transition_consolidated_clone_only_v1","held-native-plan-transition-baseline","held-native-plan-transition-consolidated","Exact owner-held native plan transition baseline authorization required","Exact owner-held native plan transition consolidated authorization required"]:
    if fragment not in workflow:
        errors.append('Missing exact native plan transition workflow gate: '+fragment)
for fragment in ["0d8fc9ed844d5d8caff39a0fca9fb5d5c7228ecd","2554236737e7dba3c6b6167745ce89c338cdcaec","b20dbb75ab4453fd1f5d374c07d66bdbba880956","78a163e06573a85fbdaf7c4e62dfbd0dfe4ccd5d","atlas_native_plan_transition_(baseline|consolidated)_clone_only_v1","--variant \"$native_plan_transition_variant\"","--trace-output \"$artifacts_dir/native-plan-transition-trace.json\"","PASS native five-entrance mechanical compatibility: signed actor, exact allocation, place/move/withdraw, dated and undated assignment, creation/retry, consent, deadline, root revocation, plan history and legacy row invariance","Compare exact normalized trace to the other independently authorized variant"]:
    if fragment not in harness:
        errors.append('Missing exact native plan transition local gate: '+fragment)

# Exact held generated listening scope: no new protected workflow or hosted writer.
for fragment in (
    '66422d71e46daa14a2693043d6059c6ea35ca04d', '1c7b398136b399983b1acdb2712b70958761d768', '106268970a69c33c5a8d30d737e5d98af807ccfa', 'de89478c094719912a9ac145af28e01186584c32', 'e7d3f38887ea1419940bf371f1dbb8aea7b16455',
    'shared_generated_listening_storage_signed_clone_only_v1',
    'held-generated-listening-storage', 'verify_generated_listening_storage_signed.py',
):
    if fragment not in workflow:
        errors.append('Missing held generated listening scope: '+fragment)
for fragment in (
    '1c7b398136b399983b1acdb2712b70958761d768', '106268970a69c33c5a8d30d737e5d98af807ccfa', 'de89478c094719912a9ac145af28e01186584c32', 'e7d3f38887ea1419940bf371f1dbb8aea7b16455', 'signed_generated_listening_storage_probe=true',
    'cat "$listening_completion" "$listening_original" "$listening_staging"',
    'signed-generated-listening-storage-summary.txt',
    'PASS signed local Storage and manuscript-original proof; bounded private native completion, replay and revocation denials; no publication.',
):
    if fragment not in harness:
        errors.append('Missing exact signed generated listening harness gate: '+fragment)
storage_start = harness.split('elif [ "$signed_generated_listening_storage_probe" = true ]; then',1)[-1].split('elif ',1)[0]
if 'supabase start -x ' not in storage_start or 'storage-api' in storage_start or 'supabase db start' in storage_start:
    errors.append('Signed generated listening must start actual local Storage API, Auth and REST.')

snapshot_marker = '- name: Snapshot production user schemas read-only'
candidate_marker = '- name: Checkout immutable candidate'
resolve_marker = '- name: Resolve exact candidate migration package'
validate_marker = '- name: Validate candidate through canonical local harness'
markers = [snapshot_marker, candidate_marker, resolve_marker, validate_marker]
if any(marker not in workflow for marker in markers):
    errors.append('Schema validation step ordering markers are incomplete.')
else:
    snapshot_pos = workflow.index(snapshot_marker)
    candidate_pos = workflow.index(candidate_marker)
    resolve_pos = workflow.index(resolve_marker)
    validate_pos = workflow.index(validate_marker)
    if not snapshot_pos < candidate_pos < resolve_pos < validate_pos:
        errors.append('Production custom roles and user schemas must be snapshotted before immutable candidate resolution and canonical local validation.')
    snapshot_block = workflow[snapshot_pos:candidate_pos]
    if '--schema ' in snapshot_block:
        errors.append('Production schema clone must not filter to one user schema; cross-schema dependencies require the complete user-schema graph.')
    if '--role-only' not in snapshot_block or 'production-custom-roles.sql' not in snapshot_block:
        errors.append('Production clone must snapshot custom roles so schema ACL targets exist in the disposable database.')

if snapshot_marker in workflow and candidate_marker in workflow:
    snapshot_pos = workflow.index(snapshot_marker)
    candidate_pos = workflow.index(candidate_marker)
    if 'NOEL_CORE_DATABASE_URL' in workflow[:snapshot_pos] or 'NOEL_CORE_DATABASE_URL' in workflow[candidate_pos:]:
        errors.append('The protected production DB secret may only appear inside the read-only snapshot step.')

# A source-only check for the exact signed prerequisite proof. Any
# production host or user-impersonation shortcut would violate its boundaries.
prereq = Path('scripts/validate-atlas-work-prerequisite-signed-http.py')
fixture = Path('validation/fixtures/20261022182439_atlas_work_item_prerequisites_v1.sql')
if not prereq.is_file() or not fixture.is_file():
    errors.append('Signed prerequisite probe and synthetic fixture are required')
else:
    proof=prereq.read_text()
    synthetic=fixture.read_text()
    import ast
    try:
        ast.parse(proof,filename=str(prereq))
    except SyntaxError as exc:
        errors.append(f'Signed prerequisite Python source is invalid: {exc}')
    for fragment in ('c1.local_status()', 'c1.sign_in(', 'ThreadPoolExecutor',
                     'signed session', 'sourceActionId', '42501',
                     'work_item_prerequisite_events_v1'):
        if fragment not in proof:
            errors.append(f'Missing signed prerequisite proof: {fragment}')
    for fragment in ('insert into auth.users', 'insert into atlas.work_items',
                     'insert into atlas.company_work_native_ledger_relevance'):
        if fragment not in synthetic:
            errors.append(f'Missing synthetic fixture setup: {fragment}')
    if 'https://zirqkouammpwxlqfbsvf.supabase.co' in proof:
        errors.append('Signed proof must not hardcode production Supabase endpoint')
    # Mirror the disposable harness's exact DML-only fixture safety guard.
    import re
    normalized = re.sub(r'/\*.*?\*/', ' ', synthetic, flags=re.S)
    normalized = re.sub(r'--[^\n]*', ' ', normalized)
    normalized = re.sub(r'\s+', ' ', normalized).strip()
    forbidden = re.compile(
        r'\b(create|alter|drop|truncate|grant|revoke|comment|vacuum|analyze|'
        r'reindex|cluster|refresh|copy|do|call|execute|prepare|deallocate|'
        r'listen|notify|security)\b', re.I)
    found = forbidden.search(normalized)
    if found:
        errors.append(f'Prerequisite fixture has forbidden token: {found.group(0)}')
    statements = [item.strip() for item in normalized.split(';') if item.strip()]
    if not statements or any(
        not re.match(r'^(insert\s+into|update\s+|delete\s+from|select\s+)', item, re.I)
        for item in statements
    ):
        errors.append('Prerequisite fixture has non-DML statements')


# Governed worker source: neither a Ledger seat nor editable JWT metadata
# is a substitute for a current, source-confirmed responsible Work allocation.
worker_sql=Path('candidates/atlas/atlas_connected_person_work_prerequisites_v1.sql')
worker_fixture=Path('candidates/atlas/atlas_connected_person_work_prerequisites_v1_fixture.sql')
worker_validation=Path('candidates/atlas/atlas_connected_person_work_prerequisites_v1_postconditions.sql')
worker_test=Path('scripts/validate-atlas-connected-work-prerequisite-signed-http.py')
worker_review=Path('proposals/atlas_connected_person_work_prerequisites_v1_REVIEW_ONLY.sql')
if not all(p.is_file() for p in (worker_sql,worker_fixture,worker_validation,worker_test,worker_review)):
    errors.append('Exact worker prerequisite generator, local fixture, validation and signed source proof are required')
else:
    source=worker_review.read_text()
    candidate=worker_sql.read_text()
    proof=worker_test.read_text()
    generated_fixture=worker_fixture.read_text()
    import ast
    try:
        ast.parse(proof,filename=str(worker_test))
    except SyntaxError as exc:
        errors.append(f'Signed connected Work reader source invalid: {exc}')
    if not candidate.startswith('BEGIN;\n') or not candidate.rstrip().endswith('COMMIT;'):
        errors.append('Worker prerequisite candidate missing atomic transaction boundaries')
    if source.strip() not in candidate:
        errors.append('Worker candidate differs from reviewed source SQL')
    for fragment in ('reality_access_self_api_v1','current_person_id_v1',
                     'person_has_native_ledger_connection_v1',
                     'work_prerequisite_ledger_scope_v1',
                     'assignee_canonical_person_id=v_person',
                     'a.assignee_membership_id is null',
                     "a.allocation_role='responsible'",
                     'doesNotAuthorizeRelationChanges'):
        if fragment not in source:
            errors.append(f'Worker prerequisite source authority missing: {fragment}')
    for fragment in ('c1.sign_in(', 'original.setup_auth(', 'connected_ledger_direct_assign_self_api_v1',
                     'atlas_set_work_prerequisite_self_api_v1', 'original.deny(',
                     'auth.sessions', 'ledger.seats'):
        if fragment not in proof:
            errors.append(f'Worker signed proof missing: {fragment}')
    if 'https://zirqkouammpwxlqfbsvf.supabase.co' in proof:
        errors.append('Worker signed proof must never hardcode production')
    # Exact disposable-clone fixture sanitizer, including SQL keywords in
    # literal titles; catches mistakes before a protected schema snapshot.
    scrub=re.sub(r'/\*.*?\*/',' ',generated_fixture,flags=re.S)
    scrub=re.sub(r'--[^\n]*',' ',scrub)
    normalized=re.sub(r'\s+',' ',scrub).strip()
    blocked=re.compile(
        r'\b(create|alter|drop|truncate|grant|revoke|comment|vacuum|analyze|'
        r'reindex|cluster|refresh|copy|do|call|execute|prepare|deallocate|'
        r'listen|notify|security)\b',re.I)
    match=blocked.search(normalized)
    if match: errors.append(f'Worker prerequisite fixture contains forbidden token: {match.group(0)}')
    operations=[t.strip() for t in normalized.split(';') if t.strip()]
    if not operations or any(
        not re.match(r'^(insert\s+into|update\s+|delete\s+from|select\s+)',t,re.I)
        for t in operations):
        errors.append('Worker prerequisite fixture is not DML-only')

# Foundry's new signed proof runs through the **same** protected
# schema-clone harness, and must never substitute unsigned SQL GUC identity.
foundry_probe = Path('scripts/validate-shared-foundry-workspace-signed-http.py')
if not foundry_probe.is_file():
    errors.append('Missing genuine local signed Foundry workspace proof')
else:
    probe_text = foundry_probe.read_text()
    try:
        ast.parse(probe_text,filename=str(foundry_probe))
    except SyntaxError as exc:
        errors.append(f'Foundry signed proof Python syntax invalid: {exc}')
    for fragment in ("127[.]0[.]0[.]1", "c1.sign_in(", "auth.sessions",
                     "get_foundry_workspace_preparation_self_api_v1",
                     "prepare_foundry_workspace_self_api_v1",
                     "deleted GoTrue session", "cross-Principal",
                     "custody_review_state='pending'"):
        if fragment not in probe_text:
            errors.append(f'Missing Foundry signed-auth boundary: {fragment}')
    if 'https://zirqkouammpwxlqfbsvf.supabase.co' in probe_text:
        errors.append('Foundry signed test cannot contact production Supabase')
for fragment in ('signed_foundry_workspace_probe=true',
                 'validate-shared-foundry-workspace-signed-http.py',
                 'shared_foundry_connected_workspace_gate1_signed_v1'):
    if fragment not in harness:
        errors.append(f'Foundry signed local harness dispatch missing: {fragment}')

# Independent-human Foundry source-custody review is a signed LOCAL-only
# extension of the existing Foundry workspace probe, not a new paid service.
custody_probe = Path('scripts/validate-shared-foundry-custody-signed-http.py')
if not custody_probe.is_file():
    errors.append('Missing local signed two-human Foundry custody probe')
else:
    custody_source = custody_probe.read_text()
    try:
        ast.parse(custody_source,filename=str(custody_probe))
    except SyntaxError as exc:
        errors.append(f'Foundry human custody signed proof syntax invalid: {exc}')
    for fragment in ('source_refs', 'foundry-other', 'foundry-owner',
                     'independent', 'request_foundry_source_custody_review_self_api_v1',
                     'decide_foundry_source_custody_review_self_api_v1',
                     'revoke_foundry_source_custody_review_self_api_v1',
                     'aiCarrierAccess', 'auth.sessions', 'signed'):
        if fragment not in custody_source:
            errors.append(f'Foundry custody proof missing boundary: {fragment}')
for fragment in ('validate-shared-foundry-custody-signed-http.py',
                 'to_regprocedure('):
    if fragment not in Path('scripts/validate-shared-foundry-workspace-signed-http.py').read_text():
        errors.append(f'Foundry signed workspace runner missing human custody hook: {fragment}')


# Universal Work is the same canonical Work engine across Bed and Household
# Subjects. This checker authorizes only the pre-existing protected clone,
# fictional DML fixtures and genuine local GoTrue/REST source assertions.
signed_universal = Path('scripts/validate-atlas-universal-original-work-signed-http.py')
if not signed_universal.is_file():
    errors.append('Universal original Work signed proof missing')
else:
    proof = signed_universal.read_text()
    try:
        ast.parse(proof, filename=str(signed_universal))
    except SyntaxError as exc:
        errors.append(f'Universal original Work signed proof syntax invalid: {exc}')
    for fragment in ('127[.]0[.]0[.]1', 'c1.sign_in(', 'auth.sessions',
                     'split_original_canonical_work_owner_self_api_v1',
                     'owner_direct_assign_existing_original_work_self_api_v1',
                     'connected_person_original_work_subject_self_api_v1',
                     'record_household_laundry_wash_started_self_api_v1',
                     'household_laundry_explicit_rhythm_decide_self_api_v1',
                     'farm_memberships', 'zone_registry_source_v1',
                     'object_crop_bed_map_v1', 'farm_care_zone_v1',
                     'farm_snapshot_for_member_v1',
                     'bed_components_state_v1'):
        if fragment not in proof:
            errors.append(f'Universal Work signed proof missing boundary: {fragment}')
    if 'https://zirqkouammpwxlqfbsvf.supabase.co' in proof:
        errors.append('Universal Work signed proof may not reach production')
for fragment in ('signed_universal_original_work_probe=true',
                 'atlas_universal_original_work_integrated_v1',
                 'validate-atlas-universal-original-work-signed-http.py',
                 'signed-universal-original-work-summary.txt',
                 'signed-universal-original-work.log',
                 'validate-atlas-one-event-schedule-writer-signed-http.py',
                 'signed-universal-original-work-event-regression.txt',
                 'signed-universal-original-work-event-regression.log'):
    if fragment not in harness:
        errors.append(f'Protected local clone missing universal signed gate: {fragment}')


# Executing signed original Work requires LOCAL Auth and PostgREST, not only
# the local PostgreSQL container. Guard against silently falling back to
# `supabase db start` while a signed probe appears to have been selected.
startup = harness.split('if [ "$signed_http_probe" = true ] ||',1)[-1]
startup = startup.split('supabase start >"$startup_log" 2>&1',1)[0]
if '[ "$signed_universal_original_work_probe" = true ]' not in startup:
    errors.append('Universal signed probe accidentally starts PostgreSQL-only')

# Exact held Household repair: preserve the one canonical protected carrier;
# owner request and immutable SQL/fixture/proof bytes, local-only execution.
for fragment in ("Production schema validation request: Atlas held Household Work",
                 "fdbd73772b4760c9a97d743571705cfe29822a2f", "os.environ['REQUEST_ACTOR'] != os.environ['REPO_OWNER']",
                 "supabase migration new atlas_household_work_subject_pair_repair_clone_only_v1",
                 "actual_version=$version", "held_proof"):
    if fragment not in workflow:
        errors.append("Held Household request boundary missing: "+fragment)
for fragment in ("de88e16dc36ac052f2fb0e90b708c30253db06d1",
                 "742f436f96149186a0c5c9d3b9d6d598b885667f",
                 "737c8f98e4c0dcd4e9371a3bc99e123b05aae6c7",
                 "a561ee3d34bad17837d02eed3908db3a7be6d61c"):
    if fragment not in workflow or fragment not in harness:
        errors.append("Held Household immutable package pin missing: "+fragment)
if '[ "$signed_household_original_repair_probe" = true ]' not in startup:
    errors.append("Household signed probe accidentally starts PostgreSQL-only")
if 'signed-household-original-repair-summary.txt' not in harness:
    errors.append("Household signed proof cannot be omitted from successful clone")

# Exact held Laundry lifecycle repair: preserve the one canonical protected carrier;
# owner request and immutable SQL/fixture/proof bytes, local-only execution.
for fragment in ("Production schema validation request: Atlas held Laundry lifecycle",
                 "d865a4e510e26fdd9a154466ad9deb0af71a243f", "os.environ['REQUEST_ACTOR'] != os.environ['REPO_OWNER']",
                 "supabase migration new atlas_household_laundry_lifecycle_clone_only_v1",
                 "actual_version=$version", "held_proof"):
    if fragment not in workflow:
        errors.append("Held Laundry lifecycle request boundary missing: "+fragment)
for fragment in ("058c6627e5c369ed9b83b0f972abc949739095e7",
                 "ce747e365321526757e2302f32572dfd45ca91e9",
                 "737c8f98e4c0dcd4e9371a3bc99e123b05aae6c7",
                 "9f1ae62612df98ae0a8b2d73482ebbf58f11fa19"):
    if fragment not in workflow or fragment not in harness:
        errors.append("Held Laundry lifecycle immutable package pin missing: "+fragment)
if '[ "$signed_household_lifecycle_probe" = true ]' not in startup:
    errors.append("Household signed probe accidentally starts PostgreSQL-only")
if 'signed-household-lifecycle-summary.txt' not in harness:
    errors.append("Household signed proof cannot be omitted from successful clone")

# Exact held Laundry renewal initial repair: preserve the one canonical protected carrier;
# owner request and immutable SQL/fixture/proof bytes, local-only execution.
for fragment in ("Production schema validation request: Atlas held Laundry renewal initial",
                 "862e54018648341d1d4ddd8b55c559984b3f8f7c", "os.environ['REQUEST_ACTOR'] != os.environ['REPO_OWNER']",
                 "supabase migration new atlas_household_laundry_renewal_initial_clone_only_v1",
                 "actual_version=$version", "held_proof"):
    if fragment not in workflow:
        errors.append("Held Laundry renewal initial request boundary missing: "+fragment)
for fragment in ("9cb29da5dfd9042224fcc1e1e08414a537c72fa0",
                 "76728974daa1622c11f0c4a9d08e6b26b8c1af11",
                 "0a6225004cdd8d693d2f243b770d1b8b7412f5cf",
                 "09af135127887ca34ed428ec7c4531ab6dc8dc9d", "69426f1df315dafe528981b69dd50a84100ec78c"):
    if fragment not in workflow or fragment not in harness:
        errors.append("Held Laundry renewal initial immutable package pin missing: "+fragment)
if '[ "$signed_household_renewal_initial_probe" = true ]' not in startup:
    errors.append("Household signed probe accidentally starts PostgreSQL-only")
if 'signed-household-renewal-initial-summary.txt' not in harness:
    errors.append("Household signed proof cannot be omitted from successful clone")

# Exact held Laundry renewal due repair: preserve the one canonical protected carrier;
# owner request and immutable SQL/fixture/proof bytes, local-only execution.
for fragment in ("Production schema validation request: Atlas held Laundry renewal due",
                 "e3290c01631f9d28d16fbecd3085c904eaab5a6c", "os.environ['REQUEST_ACTOR'] != os.environ['REPO_OWNER']",
                 "supabase migration new atlas_household_laundry_renewal_due_clone_only_v1",
                 "actual_version=$version", "held_proof"):
    if fragment not in workflow:
        errors.append("Held Laundry renewal due request boundary missing: "+fragment)
for fragment in ("9cb29da5dfd9042224fcc1e1e08414a537c72fa0",
                 "76728974daa1622c11f0c4a9d08e6b26b8c1af11",
                 "0a6225004cdd8d693d2f243b770d1b8b7412f5cf",
                 "cd244d0f961187bd022309c50790fe5334e92afc", "dde6d83550b892ada267d68a99bde3d493860faa"):
    if fragment not in workflow or fragment not in harness:
        errors.append("Held Laundry renewal due immutable package pin missing: "+fragment)
if '[ "$signed_household_renewal_due_probe" = true ]' not in startup:
    errors.append("Household signed probe accidentally starts PostgreSQL-only")
if "grep -q '^PASS signed due renewal:'" not in harness:
    errors.append("Due renewal exact signed receipt matcher changed")
if 'signed-household-renewal-due-summary.txt' not in harness:
    errors.append("Household signed proof cannot be omitted from successful clone")

# Exact held clean Need renewal initial repair: preserve the one canonical protected carrier;
# owner request and immutable SQL/fixture/proof bytes, local-only execution.
for fragment in ("Production schema validation request: Atlas held clean Need renewal initial",
                 "b5a64691e1e5f96741bde81469f636b8356198b4", "os.environ['REQUEST_ACTOR'] != os.environ['REPO_OWNER']",
                 "supabase migration new atlas_household_need_renewal_clean_initial_clone_only_v1",
                 "actual_version=$version", "held_proof"):
    if fragment not in workflow:
        errors.append("Held clean Need renewal initial request boundary missing: "+fragment)
for fragment in ("27561382cbc33be1da2b1128481702b2d511001f",
                 "23eaa37cd92a4e72ba954d5892e6b2bae0466aee",
                 "d0c82b47f242b3ef4fe077f86fd1d20f378e359f",
                 "1251c8971f26518220f8e8851ce9b220b10e60af", "9440ffcedd817b33e2736a969e40c523f75e18a3"):
    if fragment not in workflow or fragment not in harness:
        errors.append("Held clean Need renewal initial immutable package pin missing: "+fragment)
if '[ "$signed_clean_renewal_initial_probe" = true ]' not in startup:
    errors.append("Household signed probe accidentally starts PostgreSQL-only")
if 'signed-clean-renewal-initial-summary.txt' not in harness:
    errors.append("Household signed proof cannot be omitted from successful clone")

# Exact held clean Need renewal due repair: preserve the one canonical protected carrier;
# owner request and immutable SQL/fixture/proof bytes, local-only execution.
for fragment in ("Production schema validation request: Atlas held clean Need renewal due",
                 "b5a64691e1e5f96741bde81469f636b8356198b4", "os.environ['REQUEST_ACTOR'] != os.environ['REPO_OWNER']",
                 "supabase migration new atlas_household_need_renewal_clean_due_clone_only_v1",
                 "actual_version=$version", "held_proof"):
    if fragment not in workflow:
        errors.append("Held clean Need renewal due request boundary missing: "+fragment)
for fragment in ("27561382cbc33be1da2b1128481702b2d511001f",
                 "23eaa37cd92a4e72ba954d5892e6b2bae0466aee",
                 "d0c82b47f242b3ef4fe077f86fd1d20f378e359f",
                 "6be4632c95c076e3a962a7b8e10967063cc14984", "cbb87cb6cd0feadb459007bc6938f0f566454598"):
    if fragment not in workflow or fragment not in harness:
        errors.append("Held clean Need renewal due immutable package pin missing: "+fragment)
if '[ "$signed_clean_renewal_due_probe" = true ]' not in startup:
    errors.append("Household signed probe accidentally starts PostgreSQL-only")
if "grep -q '^PASS signed due renewal:'" not in harness:
    errors.append("Due renewal exact signed receipt matcher changed")
if 'signed-clean-renewal-due-summary.txt' not in harness:
    errors.append("Household signed proof cannot be omitted from successful clone")

# Signed care proof must reuse local native Work/Person infrastructure and
# must never become an arbitrary candidate-triggered or production call.
care_script=Path('scripts/validate-atlas-care-single-done-signed-http.py')
if not care_script.is_file():
    errors.append('Canonical signed care proof script missing')
else:
    import ast
    care=care_script.read_text()
    try: ast.parse(care,filename=str(care_script))
    except SyntaxError as exc:
        errors.append(f'Signed care proof invalid Python: {exc}')
    for part in ('c1.sign_in(', 'auth.sessions',
                 'owner_establish_observed_continuing_care_work_self_api_v1',
                 'record_continuing_care_actual_self_api_v1',
                 'work_transition_applied', 'rhythm_satisfactions',
                 'connected_person_original_work_subject_self_api_v1',
                 'weeded_partial','weeded_full'):
        if part not in care: errors.append('Signed care proof missing '+part)
    # This gate must use REAL bearer HTTP through the public reporter,
    # never only privileged SQL with copied JWT claims as previous private
    # source coverage did.
    for part in ("CARE_RPC=\"record_continuing_care_actual_self_api_v1\"",
                 "partial=allow(api,key,worker,CARE_RPC",
                 "full=allow(api,key,worker,CARE_RPC",
                 "replay=allow(api,key,worker,CARE_RPC",
                 "refused_care(api,key,outsider",
                 "refused_care(api,key,owner",
                 "has_function_privilege('anon'",
                 "has_function_privilege('authenticated'"):
        if part not in care:
            errors.append('Real signed HTTP care proof missing: '+part)
    # The chosen standing method, projected eligibility, and physical
    # observation must use real independent signed HTTP identity, not local
    # privileged SQL or a second Work/Clock generator.
    for part in ('owner_decide_continuing_source_governance_self_api_v1',
                 'continuing_work_source_eligibility_self_api_v1',
                 'record_standing_care_observation_self_api_v1',
                 'assigned_work_only', 'eligible_disclosed',
                 'standing_source_observed',
                 'fresh_physical_observation_required',
                 'physical_condition_or_strategy_not_eligible',
                 'rhythm_window_not_reached',
                 'Governor hold immediately revokes',
                 'sourceObservationId', 'noWorkCreated'):
        if part not in care:
            errors.append('Signed standing source proof missing '+part)
    # The final Work gate must be the SAME native canonical Person/Today
    # source, with real signed HTTP and source_verified governor authority.
    for part in ('standing_admission(', 'reject_admission(',
                 'admit_standing_continuing_source_work_self_api_v1',
                 'company_work_native_ledger_relevance',
                 'source_verified','connected_person_my_work_self_api_v1',
                 'workRelevanceVerified', 'scheduleState',
                 'newOriginalWorkCreated',
                 'Another action cannot duplicate open standing Need',
                 'Owner hold also revokes further standing Work admission'):
        if part not in care:
            errors.append('Native signed standing admission proof missing '+part)
    if 'zirqkouammpwxlqfbsvf' in care:
        errors.append('Signed care proof must not refer to production project')
for part in ('signed_care_single_done_probe=true',
             'atlas_care_single_done_signed_proof_v1',
             'validate-atlas-care-single-done-signed-http.py',
             'signed-care-single-done.log',
             'signed-care-single-done-summary.txt'):
    if part not in harness:
        errors.append('Canonical clone care proof admission missing: '+part)
startup=harness.split('if [ "$signed_http_probe" = true ] ||',1)[-1]
startup=startup.split('supabase start >"$startup_log" 2>&1',1)[0]
if '[ "$signed_care_single_done_probe" = true ]' not in startup:
    errors.append('Signed care probe accidentally starts PostgreSQL-only')

# ACCESS-01: only the exact generated Atlas migration inherits the proven
# fail-closed disposable anonymous REST ACL parity recovery. All other names
# and domains retain the original untouched validator behavior.
access01_route = (
    'if [ "$signed_access01_event_choices_probe" = true ] || {' in harness
    and '[ "$lane" = "atlas" ] &&' in harness
    and '^[0-9]{14}_atlas_access01_event_choices_root_boundary_v1[.]sql$' in harness
    and 'phase="ACCESS-01 disposable anonymous REST ACL parity"' in harness
    and 'PGOPTIONS="-c access01.disposable_clone=true"' in harness
    and 'scripts/atlas-access01-disposable-anon-parity-held.sql' in harness
)
if not access01_route:
    errors.append('ACCESS-01 exact generated Atlas clone ACL fidelity route missing')

# Held orphan retirement: exact package admission and unchanged trusted proof.
for fragment in (
    'Production schema validation request: Atlas held orphan queue backfill retirement', '833cbd7dbe2674fb747bc055878344b94be12c2b', 'held-orphan-queue-backfill-retirement',
    '5956b80d02ff5e7d80553270b57d238e6fd2afd1', 'd771e05ef86b08997b4d7a4b78d143a58547738c', '766ab2b69c53796ca6aa892d57a1188fab799bc8', 'a6dbf950b689505babe33811f421add9db2a742d', 'eb3bbfb45848a7fca90cc503e153f1451d8d7471', '1b82e698705e473280f1fc55b0e762bce243effb',
    "Exact owner-held orphan backfill validation authorization required",
):
    if fragment not in workflow:
        errors.append('Orphan backfill exact owner/source admission missing: '+fragment)
for fragment in (
    'atlas_legacy_queue_orphan_backfill_retirement_clone_only_v1', '5956b80d02ff5e7d80553270b57d238e6fd2afd1', 'd771e05ef86b08997b4d7a4b78d143a58547738c', '766ab2b69c53796ca6aa892d57a1188fab799bc8', 'a6dbf950b689505babe33811f421add9db2a742d', 'eb3bbfb45848a7fca90cc503e153f1451d8d7471', '1b82e698705e473280f1fc55b0e762bce243effb',
    'orphan_queue_retirement_proof=true', 'orphan-all-atlas-row-fingerprints.json',
    '--snapshot "$orphan_row_snapshot" --mode capture',
    '--snapshot "$orphan_row_snapshot" --mode verify',
    'orphan-local-row-integrity-after-candidate.log',
    'signed_work_prerequisite_probe=true',
    'Refuse orphan backfill proof without exact isolated package and trusted regressions.',
):
    if fragment not in harness:
        errors.append('Orphan backfill protected clone proof missing: '+fragment)
if not (harness.index('orphan-local-row-integrity-baseline.log') <
        harness.index('phase="candidate migration application"') <
        harness.index('orphan-local-row-integrity-after-candidate.log') <
        harness.index('phase="signed local prerequisite owner/worker authority')):
    errors.append('Orphan backfill proof must compare all rows around deletion before signed fixture mutation.')

# Queue owner reconciliation: exactly one immutable test-only candidate,
# never an arbitrary migration, mutable fixture, remote DB, or missing signer.
for fragment in (
  'signed_legacy_queue_owner_probe=false',
  '[ "$version" = 20261120235959 ]',
  '20261120235959_atlas_legacy_queue_owner_canonical_work_clone_only_v1.sql',
  '0a47afde4f84b5d08baa025e2bc3f5b1db15df8a',
  'f24b3f40ecaa32df2f88cf9d9718f0011d240222',
  'c563231ca64bf07c5bdccc805e09997496e3a00b',
  '7b07b29b1968af6ae0140871413eff62be8a0cd3',
  'ba2be33fa479e7d24523c10eaee3bbcf12918b3b',
  'eb3bbfb45848a7fca90cc503e153f1451d8d7471',
  '1b82e698705e473280f1fc55b0e762bce243effb',
  'signed_legacy_queue_owner_probe=true',
  'phase="genuinely signed local Ledger-owner queue evidence and original Work denial matrix"',
  'signed-legacy-queue-owner-summary.txt',
  'signed-legacy-queue-owner.log',
  'Queue owner signed proof refuses nonlocal database'
):
    if fragment not in harness:
        errors.append('Exact signed queue owner disposable source protection missing: '+fragment)
if not (harness.index('phase="candidate migration postconditions"') <
        harness.index('phase="genuinely signed local Ledger-owner queue evidence')):
    errors.append('Queue owner signed probe must run only after candidate postconditions')
if harness.count('signed_legacy_queue_owner_probe=true') != 1:
    errors.append('Queue owner proof admission must have one exact source gate')

# Exactly two owner-completion serial queue functions: original immutable held
# source and disposable original PG17/full-730-table/signed C1 custody path.
for fragment in (
    'Production schema validation request: Atlas held owner-completion serial orphan branch',
    'atlas_owner_completion_queue_orphan_branch_clone_only_v1',
    'held-owner-completion-serial-orphan',
    'ae73258185a6d9840ec9528c6f498ef620fb1fee',
    'a5a23c42557bf6913321689fb9853afb57ff2c0e',
    'a3dbc4fe6f5db230ed3dbf071e514ff06487e807',
    '19981823e3d6e7da8a82b5d609fb1558e38c4251',
    '766ab2b69c53796ca6aa892d57a1188fab799bc8',
    'a6dbf950b689505babe33811f421add9db2a742d',
    'eb3bbfb45848a7fca90cc503e153f1451d8d7471',
    '1b82e698705e473280f1fc55b0e762bce243effb',
    'Exact owner-held two-function serial orphan branch test approval required',
):
    if fragment not in workflow:
        errors.append('Original held owner-completion serial orphan source admission missing: '+fragment)
for fragment in (
    'atlas_owner_completion_queue_orphan_branch_clone_only_v1',
    'a5a23c42557bf6913321689fb9853afb57ff2c0e',
    'a3dbc4fe6f5db230ed3dbf071e514ff06487e807',
    '19981823e3d6e7da8a82b5d609fb1558e38c4251',
    '766ab2b69c53796ca6aa892d57a1188fab799bc8',
    'a6dbf950b689505babe33811f421add9db2a742d',
    'eb3bbfb45848a7fca90cc503e153f1451d8d7471',
    '1b82e698705e473280f1fc55b0e762bce243effb',
    'orphan_queue_retirement_proof=true',
    'signed_work_prerequisite_probe=true',
    'orphan-all-atlas-row-fingerprints.json',
):
    if fragment not in harness:
        errors.append('Original protected owner-completion serial orphan signed/no-loss machinery missing: '+fragment)
if not (
    "if title == 'Production schema validation request: Atlas held owner-completion serial orphan branch':" in workflow
    and 'test "$(git -C candidate rev-parse HEAD)" = "ae73258185a6d9840ec9528c6f498ef620fb1fee"' in workflow
    and 'if [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_atlas_owner_completion_queue_orphan_branch_clone_only_v1[.]sql$ || "$(basename "$candidate_migration")" == "20261121225626_atlas_owner_completion_queue_dead_branch_retirement_v1.sql" ]]' in harness
):
    errors.append('Two-function orphan branch must be source-pinned in SAME existing protected workflow')
if not (harness.index('phase="orphan backfill local all-Atlas-row baseline"') <
        harness.index('phase="candidate migration application"') <
        harness.index('orphan-local-row-integrity-after-candidate.log') <
        harness.index('phase="signed local prerequisite owner/worker authority')):
    errors.append('Two-function orphan must use original full-Atlas-row proof before signed C1 regression')

# Six-trigger Package B subtraction: exact held SHA/source/postcondition,
# existing production-shaped disposable clone and trusted signer, never release.
for fragment in (
    'Production schema validation request: Atlas held queue progression trigger retirement',
    'atlas_historical_queue_progression_trigger_retirement_clone_only_v1',
    'held-queue-progression-retirement',
    '849fb0eb5123545ddc10fb67e4c0bd9efe798c0e',
    'a34107ba634c558af40fa437c29a013d6a7adc29',
    '999201b8a73dfb04bbd680241a7fafab6028a218',
    '766ab2b69c53796ca6aa892d57a1188fab799bc8',
    'a6dbf950b689505babe33811f421add9db2a742d',
    'eb3bbfb45848a7fca90cc503e153f1451d8d7471',
    '1b82e698705e473280f1fc55b0e762bce243effb',
    'Exact owner-held progression trigger retirement validation authorization required',
):
    if fragment not in workflow:
        errors.append('Queue trigger retirement source admission missing: '+fragment)
for fragment in (
    'atlas_historical_queue_progression_trigger_retirement_clone_only_v1',
    'a34107ba634c558af40fa437c29a013d6a7adc29',
    '999201b8a73dfb04bbd680241a7fafab6028a218',
    '766ab2b69c53796ca6aa892d57a1188fab799bc8',
    'a6dbf950b689505babe33811f421add9db2a742d',
    'eb3bbfb45848a7fca90cc503e153f1451d8d7471',
    '1b82e698705e473280f1fc55b0e762bce243effb',
    'orphan_queue_retirement_proof=true',
    'signed_work_prerequisite_probe=true',
):
    if fragment not in harness:
        errors.append('Queue trigger retirement protected clone or signer missing: '+fragment)
if not ('if title == \'Production schema validation request: Atlas held queue progression trigger retirement\':' in workflow
        and 'test "$(git -C candidate rev-parse HEAD)" = "849fb0eb5123545ddc10fb67e4c0bd9efe798c0e"' in workflow
        and 'if [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_atlas_historical_queue_progression_trigger_retirement_clone_only_v1[.]sql$ ]]' in harness):
    errors.append('Queue trigger retirement package must be independently pinned to owner request, SHA and local harness.')
if not (harness.index('phase="orphan backfill local all-Atlas-row baseline"') <
        harness.index('phase="candidate migration application"') <
        harness.index('phase="orphan backfill local all-Atlas-row unchanged after exact deletion"') <
        harness.index('phase="signed local prerequisite owner/worker authority')):
    errors.append('Queue trigger retirement must use existing before/after ALL-row fingerprint and signed actor regression.')

# Five-function queue consumer subtraction: pinned immutable source,
# original Work/source-row preservation, no special SQL execution carrier.
for fragment in (
    'Production schema validation request: Atlas held five live queue consumer decoupling',
    'atlas_legacy_queue_live_consumer_decoupling_clone_only_v1',
    'held-queue-consumer-decoupling',
    'eeded0cd1d3d26977c2f499af5288b59858195d2',
    'd62d42837f4a36e7ba0ded4bf4b8c29f948488fa',
    '7d3b3ff7c7951405b823b3a2a25f3ef4c087832c',
    '766ab2b69c53796ca6aa892d57a1188fab799bc8',
    'a6dbf950b689505babe33811f421add9db2a742d',
    'eb3bbfb45848a7fca90cc503e153f1451d8d7471',
    '1b82e698705e473280f1fc55b0e762bce243effb',
    'Exact owner-held five live queue consumer validation authorization required',
):
    if fragment not in workflow:
        errors.append('Five live consumer held source workflow admission missing: '+fragment)
for fragment in (
    'atlas_legacy_queue_live_consumer_decoupling_clone_only_v1',
    'd62d42837f4a36e7ba0ded4bf4b8c29f948488fa',
    '7d3b3ff7c7951405b823b3a2a25f3ef4c087832c',
    '766ab2b69c53796ca6aa892d57a1188fab799bc8',
    'a6dbf950b689505babe33811f421add9db2a742d',
    'eb3bbfb45848a7fca90cc503e153f1451d8d7471',
    '1b82e698705e473280f1fc55b0e762bce243effb',
    'orphan_queue_retirement_proof=true',
    'signed_work_prerequisite_probe=true',
):
    if fragment not in harness:
        errors.append('Five live consumer held signed harness admission missing: '+fragment)
if not ('if title == \'Production schema validation request: Atlas held five live queue consumer decoupling\':' in workflow
        and 'test "$(git -C candidate rev-parse HEAD)" = "eeded0cd1d3d26977c2f499af5288b59858195d2"' in workflow
        and 'if [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_atlas_legacy_queue_live_consumer_decoupling_clone_only_v1[.]sql$ || "$(basename "$candidate_migration")" == "20261121211411_atlas_legacy_queue_five_live_consumer_decoupling_v1.sql" ]]' in harness):
    errors.append('Five live consumer candidate not pinned to exact owner request/immutable source')
if not (harness.index('phase="orphan backfill local all-Atlas-row baseline"') <
        harness.index('phase="candidate migration application"') <
        harness.index('phase="orphan backfill local all-Atlas-row unchanged after exact deletion"') <
        harness.index('phase="signed local prerequisite owner/worker authority')):
    errors.append('Five live consumer source cutover must retain all-row preservation and signed actor regression')

# One exact owner-adjudicated 2026 unfinished retirement. The original
# C1 signed actor, all-Atlas row fingerprint, protected issue admission,
# immutable SQL/fixture/postcondition and separate local-only DML are required.
for fragment in (
    'Production schema validation request: Atlas held obsolete 2026 unfinished retirement',
    'atlas_obsolete_2026_unfinished_retirement_clone_only_v1',
    'held-obsolete-unfinished-retirement',
    'a6c1522ea5cc154ae13dd4f872bc7251337f69e9',
    '55f7f92430cea0beeef79f9c4705a8a7f2afe9a0',
    'd06aa20d0c0694160cb32126abf3ffa49b2d3822',
    '722d802f517b99e34fbe284e2e20b71daa99c6a6',
    'bed62188f2e6ab3d8540c317e562c631b0f5bd0f',
    '766ab2b69c53796ca6aa892d57a1188fab799bc8',
    'eb3bbfb45848a7fca90cc503e153f1451d8d7471',
    '1b82e698705e473280f1fc55b0e762bce243effb',
    'Exact owner-held obsolete 2026 unfinished retirement proof required',
):
    if fragment not in workflow:
        errors.append('2026 unfinished source-only protected owner admission missing: '+fragment)
for fragment in (
    'atlas_obsolete_2026_unfinished_retirement_clone_only_v1',
    '20261121184327_atlas_obsolete_2026_unfinished_retirement_v1.sql',
    '55f7f92430cea0beeef79f9c4705a8a7f2afe9a0',
    'd06aa20d0c0694160cb32126abf3ffa49b2d3822',
    '722d802f517b99e34fbe284e2e20b71daa99c6a6',
    'bed62188f2e6ab3d8540c317e562c631b0f5bd0f',
    'a6dbf950b689505babe33811f421add9db2a742d',
    '766ab2b69c53796ca6aa892d57a1188fab799bc8',
    'eb3bbfb45848a7fca90cc503e153f1451d8d7471',
    '1b82e698705e473280f1fc55b0e762bce243effb',
    'obsolete_unfinished_retirement_proof=true',
    'signed_work_prerequisite_probe=true',
    'held obsolete queue exact four source-capacity tables and all-other-Atlas-row conservation',
):
    if fragment not in harness:
        errors.append('2026 unfinished held DML guard, row no-loss, or genuine signer missing: '+fragment)
if not ('if title == \'Production schema validation request: Atlas held obsolete 2026 unfinished retirement\':' in workflow
        and 'test "$(git -C candidate rev-parse HEAD)" = "a6c1522ea5cc154ae13dd4f872bc7251337f69e9"' in workflow
        and 'if [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_atlas_obsolete_2026_unfinished_retirement_clone_only_v1[.]sql$ || "$(basename "$candidate_migration")" == "20261121184327_atlas_obsolete_2026_unfinished_retirement_v1.sql" ]]' in harness):
    errors.append('Unfinished retirement requires exact owner request, candidate SHA and local DML identity')
if not (harness.index('phase="trusted original C1 Work fixture before bounded old-queue synthetic data"') <
        harness.index('phase="candidate validation fixture application"') <
        harness.index('phase="held obsolete queue full-Atlas pre-retirement row baseline"') <
        harness.index('phase="candidate migration application"') <
        harness.index('phase="held obsolete queue exact four source-capacity tables and all-other-Atlas-row conservation"') <
        harness.index('phase="signed local prerequisite owner/worker authority, history and concurrent cycle proof"')):
    errors.append('Unfinished retirement must be fixture->730-table before->exact DML->730-table bounded compare->signed Work')


# Independent TEST-ONLY admission of the source-positive V2 prerequisite fix.
# The V1 versioned release stays immutable and is not authorized for retry.
for fragment in (
    'Production schema validation request: Atlas held obsolete 2026 prerequisite-safe retirement V2',
    'atlas_obsolete_2026_unfinished_retirement_prereq_guard_clone_only_v2',
    'held-obsolete-unfinished-prereq-v2',
    '6ed2978f7b79da1ffdb5dff096375c016f0a987d',
    'candidates/atlas/atlas_obsolete_2026_unfinished_retirement_prereq_guard_v2/',
    '7d8d56797f553618b1b6fff73feddf464f394878',
    '26ec0ece68dccb5d9d966a20ecf30dcbf2fc7f32',
    '1a539dae9781ca6524abbbfd3f45ce96951e4141',
    'bed62188f2e6ab3d8540c317e562c631b0f5bd0f',
    '766ab2b69c53796ca6aa892d57a1188fab799bc8',
    'a6dbf950b689505babe33811f421add9db2a742d',
    'eb3bbfb45848a7fca90cc503e153f1451d8d7471',
    '1b82e698705e473280f1fc55b0e762bce243effb',
    'Exact owner-held obsolete 2026 unfinished retirement proof required',
):
    if fragment not in workflow:
        errors.append('V2 source-positive protected owner/custody admission missing: '+fragment)
for fragment in (
    'atlas_obsolete_2026_unfinished_retirement_prereq_guard_clone_only_v2',
    '7d8d56797f553618b1b6fff73feddf464f394878',
    '26ec0ece68dccb5d9d966a20ecf30dcbf2fc7f32',
    '1a539dae9781ca6524abbbfd3f45ce96951e4141',
    'bed62188f2e6ab3d8540c317e562c631b0f5bd0f',
    'a6dbf950b689505babe33811f421add9db2a742d',
    '766ab2b69c53796ca6aa892d57a1188fab799bc8',
    'eb3bbfb45848a7fca90cc503e153f1451d8d7471',
    '1b82e698705e473280f1fc55b0e762bce243effb',
    'obsolete_unfinished_retirement_proof=true',
    'signed_work_prerequisite_probe=true',
):
    if fragment not in harness:
        errors.append('V2 original 730-table/canonical Work/signed C1 proof missing: '+fragment)
if not ("if title == 'Production schema validation request: Atlas held obsolete 2026 prerequisite-safe retirement V2':" in workflow
       and 'test "$(git -C candidate rev-parse HEAD)" = "6ed2978f7b79da1ffdb5dff096375c016f0a987d"' in workflow
       and 'atlas_obsolete_2026_unfinished_retirement_prereq_guard_clone_only_v2[.]sql$' in harness):
    errors.append('V2 must preserve exact owner, immutable source SHA and local disposable admission')


# Independent TEST-ONLY admission of the actual internal/external chain V3.
# The V1 versioned release stays immutable and is not authorized for retry.
for fragment in (
    'Production schema validation request: Atlas held obsolete 2026 prerequisite-chain retirement V3',
    'atlas_obsolete_2026_unfinished_retirement_prereq_chain_clone_only_v3',
    'held-obsolete-unfinished-chain-v3',
    '1b966a47d3cbb3672a0deb47c93c1a6aab9d0460',
    'candidates/atlas/atlas_obsolete_2026_unfinished_retirement_prereq_chain_v3/',
    '12bc33affcd9a57eba4d19e332a010588f2b22cb',
    '8e4ed1f4e10b178bdd9afdf25a5b42445e22f1d0',
    '1a96988eef4bffd515e03be9d5c918ed08641faf',
    'bed62188f2e6ab3d8540c317e562c631b0f5bd0f',
    '766ab2b69c53796ca6aa892d57a1188fab799bc8',
    'a6dbf950b689505babe33811f421add9db2a742d',
    'eb3bbfb45848a7fca90cc503e153f1451d8d7471',
    '1b82e698705e473280f1fc55b0e762bce243effb',
    'Exact owner-held obsolete 2026 unfinished retirement proof required',
):
    if fragment not in workflow:
        errors.append('V3 source-positive chain protected owner/custody admission missing: '+fragment)
for fragment in (
    'atlas_obsolete_2026_unfinished_retirement_prereq_chain_clone_only_v3',
    '12bc33affcd9a57eba4d19e332a010588f2b22cb',
    '8e4ed1f4e10b178bdd9afdf25a5b42445e22f1d0',
    '1a96988eef4bffd515e03be9d5c918ed08641faf',
    'bed62188f2e6ab3d8540c317e562c631b0f5bd0f',
    'a6dbf950b689505babe33811f421add9db2a742d',
    '766ab2b69c53796ca6aa892d57a1188fab799bc8',
    'eb3bbfb45848a7fca90cc503e153f1451d8d7471',
    '1b82e698705e473280f1fc55b0e762bce243effb',
    'obsolete_unfinished_retirement_proof=true',
    'signed_work_prerequisite_probe=true',
):
    if fragment not in harness:
        errors.append('V3 original 730-table/canonical Work/signed C1 proof missing: '+fragment)
if not ("if title == 'Production schema validation request: Atlas held obsolete 2026 prerequisite-chain retirement V3':" in workflow
       and 'test "$(git -C candidate rev-parse HEAD)" = "1b966a47d3cbb3672a0deb47c93c1a6aab9d0460"' in workflow
       and 'atlas_obsolete_2026_unfinished_retirement_prereq_chain_clone_only_v3[.]sql$' in harness):
    errors.append('V3 must preserve exact owner, immutable source SHA and local disposable admission')


# New canonical Atlas V2 must take precisely the same source-positive,
# full 730-table PRE1 conservation, and genuine C1 signed proof as the held
# clone-only V2. An unpinned version must not silently take generic checks.
if not (
    '20261121194446_atlas_obsolete_2026_unfinished_retirement_prereq_guard_v2.sql' in harness
    and 'if [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_atlas_obsolete_2026_unfinished_retirement_prereq_guard_clone_only_v2[.]sql$ || "$(basename "$candidate_migration")" == "20261121194446_atlas_obsolete_2026_unfinished_retirement_prereq_guard_v2.sql" ]]' in harness
    and '7d8d56797f553618b1b6fff73feddf464f394878' in harness
    and '26ec0ece68dccb5d9d966a20ecf30dcbf2fc7f32' in harness
    and '1a539dae9781ca6524abbbfd3f45ce96951e4141' in harness
    and 'bed62188f2e6ab3d8540c317e562c631b0f5bd0f' in harness
    and 'obsolete_unfinished_retirement_proof=true' in harness
    and 'signed_work_prerequisite_probe=true' in harness
):
    errors.append('Canonical 20261121194446 V2 must use original hash-pinned source-positive 730-table/signed proof')



# Generated canonical V3 is explicitly bound to the SAME original
# source-positive 730-table full-row proof and genuine signed actor acceptance.
# A different/new migration basename must NEVER inherit generic weaker checks.
if not (
    '20261121204646_atlas_obsolete_2026_unfinished_retirement_prereq_chain_v3.sql' in harness
    and 'if [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_atlas_obsolete_2026_unfinished_retirement_prereq_chain_clone_only_v3[.]sql$ || "$(basename "$candidate_migration")" == "20261121204646_atlas_obsolete_2026_unfinished_retirement_prereq_chain_v3.sql" ]]' in harness
    and '12bc33affcd9a57eba4d19e332a010588f2b22cb' in harness
    and '8e4ed1f4e10b178bdd9afdf25a5b42445e22f1d0' in harness
    and '1a96988eef4bffd515e03be9d5c918ed08641faf' in harness
    and 'bed62188f2e6ab3d8540c317e562c631b0f5bd0f' in harness
    and 'obsolete_unfinished_retirement_proof=true' in harness
    and 'signed_work_prerequisite_probe=true' in harness
):
    errors.append('Canonical 20261121204646 V3 must use original exact source-positive 730-table/signed proof')



# NEW exact governed five-live-consumer canonical version uses the ORIGINAL
# signed owner/worker/outsider/concurrency and all-730-Atlas-row proof.
# No version outside this exact allowlist may silently receive generic checks.
if not (
    '20261121211411_atlas_legacy_queue_five_live_consumer_decoupling_v1.sql' in harness
    and 'if [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_atlas_legacy_queue_live_consumer_decoupling_clone_only_v1[.]sql$ || "$(basename "$candidate_migration")" == "20261121211411_atlas_legacy_queue_five_live_consumer_decoupling_v1.sql" ]]' in harness
    and 'd62d42837f4a36e7ba0ded4bf4b8c29f948488fa' in harness
    and '7d3b3ff7c7951405b823b3a2a25f3ef4c087832c' in harness
    and '766ab2b69c53796ca6aa892d57a1188fab799bc8' in harness
    and 'a6dbf950b689505babe33811f421add9db2a742d' in harness
    and 'eb3bbfb45848a7fca90cc503e153f1451d8d7471' in harness
    and '1b82e698705e473280f1fc55b0e762bce243effb' in harness
    and 'orphan_queue_retirement_proof=true' in harness
    and 'signed_work_prerequisite_probe=true' in harness
):
    errors.append('Canonical 20261121211411 must use original hash-pinned signed 730-table five-consumer proof')



# Generated exact Atlas five-consumer package intentionally has no duplicated
# fixture file. Main's ORIGINAL frozen signed Work fixture is the only
# permitted input to the immutable signed 730-table clone, after SHA pinning.
for fragment in (
    'if [[ "$RELEASE_LANE" == "atlas" && "$MIGRATION_VERSION" == "20261121211411" ]]; then',
    '694bb5e6b7f9a452cffa5343ffd1c0e1063cc52a',
    'd62d42837f4a36e7ba0ded4bf4b8c29f948488fa',
    '7d3b3ff7c7951405b823b3a2a25f3ef4c087832c',
    'validation/fixtures/20261022182439_atlas_work_item_prerequisites_v1.sql',
    '766ab2b69c53796ca6aa892d57a1188fab799bc8',
    'fixtures=("$trusted_fixture")',
):
    if fragment not in workflow:
        errors.append('Exact five-consumer canonical immutable trusted fixture admission missing: '+fragment)



# HELD two-function serial orphan requires the original frozen signed C1
# source before the fictional 97-row queue data; no second identity system.
# This is a strict local-only test-phase ordering fix, not migration authority.
for fragment in (
    'phase="trusted original C1 Work fixture before historical owner queue data"',
    'owner-queue-original-signed-c1-fixture.log',
    '766ab2b69c53796ca6aa892d57a1188fab799bc8',
    '19981823e3d6e7da8a82b5d609fb1558e38c4251',
    'a5a23c42557bf6913321689fb9853afb57ff2c0e',
    'orphan_queue_retirement_proof',
    'Refuse C1 pre-load without exact original Work fixture, immutable candidate, and local-only database',
):
    if fragment not in harness:
        errors.append('Original immutable C1 preload source gate absent for held owner-completion orphan: '+fragment)
if not (
    harness.index('phase="trusted original C1 Work fixture before historical owner queue data"')
    < harness.index('phase="candidate validation fixture application"')
    < harness.index('phase="orphan backfill local all-Atlas-row baseline"')
    < harness.index('phase="candidate migration application"')
):
    errors.append('Original C1 must precede historical test data and full-row baseline before candidate')


# One NEW generated two-function canonical version, exact source / fixture /
# postconditions hashes, same frozen C1 signed and full 730-table proof.
# This is only test admission. It does not weaken old held source gates or
# grant approval to release any generated migration to production.
if not (
    'if [[ "$RELEASE_LANE" == "atlas" && "$MIGRATION_VERSION" == "20261121225626" ]]; then' in workflow
    and 'efedc90e4186349f7c7b904fc14344bdc86e7206' in workflow
    and '20261121225626_atlas_owner_completion_queue_dead_branch_retirement_v1.sql' in workflow
    and 'a5a23c42557bf6913321689fb9853afb57ff2c0e' in workflow
    and '19981823e3d6e7da8a82b5d609fb1558e38c4251' in workflow
    and 'a3dbc4fe6f5db230ed3dbf071e514ff06487e807' in workflow
    and '766ab2b69c53796ca6aa892d57a1188fab799bc8' in workflow
    and 'a6dbf950b689505babe33811f421add9db2a742d' in workflow
    and 'eb3bbfb45848a7fca90cc503e153f1451d8d7471' in workflow
    and '1b82e698705e473280f1fc55b0e762bce243effb' in workflow
    and '[[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_atlas_owner_completion_queue_orphan_branch_clone_only_v1[.]sql$ || "$(basename "$candidate_migration")" == "20261121225626_atlas_owner_completion_queue_dead_branch_retirement_v1.sql" ]]' in harness
    and harness.count('[[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_atlas_owner_completion_queue_orphan_branch_clone_only_v1[.]sql$ || "$(basename "$candidate_migration")" == "20261121225626_atlas_owner_completion_queue_dead_branch_retirement_v1.sql" ]]') == 2
    and 'orphan_queue_retirement_proof=true' in harness
    and 'signed_work_prerequisite_probe=true' in harness
    and 'owner-queue-original-signed-c1-fixture.log' in harness
    and 'orphan-local-row-integrity-after-candidate.log' in harness
):
    errors.append('Exact 20261121225626 must retain original frozen C1 signer, 730-table full-row proof and hash-pinned two-function retirement')

# Exact new 20261121235035 Anna serial orphan source only. This does not
# broaden the previous immutable owner-completion / original C1 proof.
new_anna_name = '20261121235035_atlas_anna_orphaned_serial_effect_retirement_v1.sql'
new_anna_sha = '8c181e8190bba385392f3679554fc83228d9f6f3'
new_anna_blobs = (
    '7fb7c4bdefc735484448fa3845e0125a2ffaa4eb',
    '5ddc096700e726fd9681df0067f23576b848f124',
    '5de235c8b83d3bfa4504aa9f3c28948cbd5848c9',
)
for fragment in (new_anna_name, new_anna_sha, *new_anna_blobs,
                 'if [[ "$RELEASE_LANE" == "atlas" && "$MIGRATION_VERSION" == "20261121235035" ]]; then',
                 'test "${#fixtures[@]}" = 1',
                 'test "${#validations[@]}" = 1'):
    if fragment not in workflow:
        errors.append('Exact immutable Anna orphan package workflow gate absent: ' + fragment)
for fragment in (new_anna_name, *new_anna_blobs,
                 'orphan_queue_retirement_proof=true',
                 'signed_work_prerequisite_probe=true',
                 'anna-orphan-original-signed-c1-fixture.log',
                 "Refuse Anna orphan clone without exact generated source, original signed fixture and all-row no-loss tests.",
                 "Refuse new Anna orphan C1 preload without immutable source, synthetic fixture and local-only PostgreSQL"):
    if fragment not in harness:
        errors.append('Exact Anna orphan protected clone proof absent: ' + fragment)
if not (
    workflow.count('if [[ "$RELEASE_LANE" == "atlas" && "$MIGRATION_VERSION" == "20261121235035" ]]; then') == 1
    and harness.count('if [[ "$(basename "$candidate_migration")" == "' + new_anna_name + '" ]]; then') == 1
    and harness.count('[[ "$(basename "$candidate_migration")" == "' + new_anna_name + '" ]]') == 2
    and harness.index('anna-orphan-original-signed-c1-fixture.log')
        < harness.index('phase="candidate validation fixture application"')
        < harness.index('phase="orphan backfill local all-Atlas-row baseline"')
        < harness.index('phase="orphan backfill local all-Atlas-row unchanged after exact deletion"')
    and 'scripts/validate-atlas-access03c-pre1-local-row-integrity.py' in harness
    and 'scripts/validate-atlas-work-prerequisite-signed-http.py' in harness
):
    errors.append('Anna orphan must reuse exact protected C1, signed Work and full Atlas base-row conservation proof')

# One immutable new legacy Task hardcoded policy removal candidate only.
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

# Exercise exact generated Atlas planning request fields and GitHub output newlines.
python3 scripts/test_native_person_planning_installation_requests.py

# Execute the actual numbered outbound request parser with positive/negative requests.
python3 tests/test_numbered_outbound_worker_request.py
