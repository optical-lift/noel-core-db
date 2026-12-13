Warning: truncated output (original token count: 68404)
Total output lines: 4125

#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat >&2 <<'EOF'
Usage: scripts/validate-production-schema-clone.sh \
  --migration-version <14 digits> \
  --release-lane <atlas|wnph|titus|noel|shared> \
  --candidate-migration <path> \
  [--candidate-fixture <path>] \
  [--candidate-validation <path>] \
  --roles-dump <path> \
  --schema-dump <path> \
  --artifacts-dir <path>

Runs the same disposable production-schema-clone validation used by CI.
Both dump inputs are read-only snapshots; fixture data, candidate DDL/DML, and
postconditions are applied to the local disposable database only.
EOF
  exit 2
}

version=""
lane=""
candidate_migration=""
candidate_fixture=""
candidate_validation=""
roles_dump=""
schema_dump=""
artifacts_dir=""
pre1_rest_proof=false
t5_rollback_shape=false
t5_signed_study=false
titus_institutional_classroom_matrix_root=""
titus_scheduled_offering=false
titus_offering_capacity_probe=false
universal_recurrence_proof=false

while [ "$#" -gt 0 ]; do
  case "$1" in
    --migration-version) version="${2:-}"; shift 2 ;;
    --release-lane) lane="${2:-}"; shift 2 ;;
    --candidate-migration) candidate_migration="${2:-}"; shift 2 ;;
    --candidate-fixture) candidate_fixture="${2:-}"; shift 2 ;;
    --candidate-validation) candidate_validation="${2:-}"; shift 2 ;;
    --roles-dump) roles_dump="${2:-}"; shift 2 ;;
    --schema-dump) schema_dump="${2:-}"; shift 2 ;;
    --artifacts-dir) artifacts_dir="${2:-}"; shift 2 ;;
    --pre1-rest-proof) pre1_rest_proof=true; shift ;;
    --t5-rollback-shape) t5_rollback_shape=true; shift ;;
    --t5-signed-study) t5_signed_study=true; shift ;;
    --titus-institutional-classroom-matrix-root) titus_institutional_classroom_matrix_root="${2:-}"; shift 2 ;;
    --titus-scheduled-offering-root) titus_institutional_classroom_matrix_root="${2:-}"; shift 2 ;;
    --universal-recurrence-proof) universal_recurrence_proof=true; shift ;;
    --titus-offering-capacity-probe) titus_offering_capacity_probe=true; shift ;;
    *) usage ;;
  esac
done

if [[ ! "$version" =~ ^[0-9]{14}$ ]]; then
  usage
fi
if [[ "$lane" != "atlas" && "$lane" != "wnph" && "$lane" != "titus" && "$lane" != "noel" && "$lane" != "shared" ]]; then
  usage
fi
for required_path in "$candidate_migration" "$roles_dump" "$schema_dump"; do
  if [ ! -s "$required_path" ]; then
    echo "Required validation input is missing or empty: $required_path" >&2
    exit 2
  fi
done
for optional_path in "$candidate_fixture" "$candidate_validation"; do
  if [ -n "$optional_path" ] && [ ! -s "$optional_path" ]; then
    echo "Optional validation input was supplied but is missing or empty: $optional_path" >&2
    exit 2
  fi
done
if [ -z "$artifacts_dir" ]; then
  usage
fi

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
candidate_migration="$(realpath "$candidate_migration")"
if [ -n "$candidate_fixture" ]; then candidate_fixture="$(realpath "$candidate_fixture")"; fi
if [ -n "$candidate_validation" ]; then candidate_validation="$(realpath "$candidate_validation")"; fi
roles_dump="$(realpath "$roles_dump")"
schema_dump="$(realpath "$schema_dump")"

if [ "$t5_signed_study" = true ] && [ "$t5_rollback_shape" != true ]; then
  echo 'Signed T5 requires exact reviewed rollback-only base proof.' >&2; exit 2
fi
# T5 is a distinct rollback-only schema-shape proof, not migration validation.
# The existing paths retain all their ordinary candidate/lint/signed checks.
if [ "$t5_rollback_shape" = true ]; then
  if [ "$lane" != shared ] || [ "$version" != 20261119100000 ] ||
     [ "$(basename "$candidate_migration")" != "20261119100000_shared_titus_t5_teaching_TEST_ONLY.sql" ] ||
     [ -n "$candidate_fixture" ] || [ -n "$candidate_validation" ] || [ "$pre1_rest_proof" = true ] ||
     [ -n "${NOEL_CORE_DATABASE_URL:-}${DATABASE_URL:-}${SUPABASE_DB_URL:-}${SUPABASE_ACCESS_TOKEN:-}${SUPABASE_SERVICE_ROLE_KEY:-}${SUPABASE_SECRET_KEY:-}" ]; then
    echo 'T5 requires the exact rollback-only scratch scope and no hosted credentials or fixture.' >&2
    exit 2
  fi
  python3 - "$candidate_migration" <<'PY'
from pathlib import Path
import re,sys
p = Path(sys.argv[1])
s = p.read_text(encoding="utf-8")
assert s.startswith("-- T5 PROTECTED SOURCE-SHAPE TEST ONLY; NOT A RELEASABLE MIGRATION.\nBEGIN;\n")
assert re.findall(r"(?im)^\s*(BEGIN|COMMIT|ROLLBACK)\s*;", s) == ["BEGIN","ROLLBACK"]
assert s.rstrip().endswith("ROLLBACK;")
assert s.count("-- SOURCE SEGMENT START ") == 7
assert s.count("-- SOURCE SEGMENT END ") == 7
PY
fi

# The additional PRE1 PostgREST proof is opt-in ONLY for exactly reviewed
# dropped-v1 source under a generated disposable scratch migration basename.
# Never allow this option to validate unrelated SQL with a false "route gone".
if [ "$pre1_rest_proof" = true ]; then
  if [ "$lane" != atlas ] ||
     [[ "$(basename "$candidate_migration")" != *"_atlas_access03_zone_direct_reader_retirement_clone_only_v1.sql" ]] ||
     [ "$(git hash-object "$candidate_migration")" != "ac8552f35e4de14f1ae337c29cfc1c2971af1c9b" ] ||
     [ -z "$candidate_fixture" ] || [ -z "$candidate_validation" ]; then
    echo "PRE1 REST proof requires exact reviewed local candidate, fixture and postconditions." >&2
    exit 2
  fi
fi
mkdir -p "$artifacts_dir"
artifacts_dir="$(cd "$artifacts_dir" && pwd)"

for command_name in supabase psql python3 realpath; do
  if ! command -v "$command_name" >/dev/null 2>&1; then
    echo "$command_name is required for production-schema-clone validation." >&2
    exit 2
  fi
done
supabase_version="$(supabase --version | tail -n 1)"
if [ "$supabase_version" != "2.116.0" ]; then
  echo "Supabase CLI 2.116.0 is required; found $supabase_version." >&2
  exit 2
fi

runtime_dir="$(mktemp -d)"
project_dir="$runtime_dir/project"
schema_clone="$runtime_dir/production-user-schema.sql"
database_url='postgresql://postgres:postgres@127.0.0.1:54322/postgres'
phase="preflight"
local_started=false
signed_http_probe=false
signed_date_http_probe=false
signed_schedule_preflight_probe=false
signed_event_writer_probe=false
signed_calendar_reader_probe=false
signed_work_prerequisite_probe=false
signed_connected_work_prerequisite_probe=false
signed_existing_person_auth_claim_probe=false
signed_person_weight_probe=false
signed_person_collections_probe=false
signed_person_period_probe=false
signed_foundry_workspace_probe=false
signed_foundry_historical_probe=false
signed_atlas_proper_inventory_probe=false
signed_atlas_proper_needs_probe=false
signed_native_standing_work_probe=false
signed_program_author_probe=false
signed_universal_program_probe=false
signed_program_author_notes_probe=false
signed_program_source_identity_probe=false
signed_universal_original_work_probe=false
signed_household_original_repair_probe=false
signed_household_lifecycle_probe=false
signed_household_renewal_initial_probe=false
signed_clean_renewal_initial_probe=false
signed_household_renewal_due_probe=false
signed_clean_renewal_due_probe=false
signed_work_self_assignment_probe=false
signed_native_intake_responsibility_probe=false
signed_native_work_journal_probe=false
signed_native_original_work_comments_probe=false
signed_care_single_done_probe=false
private_cumulative_planning_probe=false
private_capacity_variant=''
existing_person_capacity_lifecycle_probe=false
existing_person_capacity_guard_correction_probe=false
existing_person_capacity_guard_composed_probe=false
native_plan_transition_variant=''
signed_native_work_release_probe=false
signed_personal_task_amendment_probe=false
signed_personal_task_progress_probe=false
signed_ordinary_native_work_probe=false
ordinary_native_work_journey=scheduled
signed_personal_connected_assignment_probe=false
signed_personal_optional_date_probe=false
signed_task_initial_details_probe=false
signed_titus_object_title_probe=false
signed_ledger_reciprocal_probe=false
signed_ledger_disposition_v2_probe=false
signed_legacy_queue_owner_probe=false
signed_unified_today_p0_probe=false
signed_person_mail_probe=false
signed_venue_bed_probe=false
signed_access01_event_choices_probe=false
signed_access02_my_work_probe=false
signed_access03_zone_retirement_probe=false
signed_legacy_farm_invite_probe=false
signed_anna_two_service_roots_probe=false
signed_orphan_cancelled_trigger_fn_probe=false
signed_pot_up_retirement_probe=false
signed_pressure_wash_retirement_probe=false
signed_generated_listening_storage_probe=false
signed_private_mp3_profile_probe=false
signed_private_callback_executor_probe=false
signed_private_callback_runtime_probe=false
signed_managed_completion_probe=false
signed_worker_acquisition_probe=false
signed_numbered_outbound_application_probe=false
signed_moonwell_application_probe=false
signed_private_course_working_loop_probe=false
signed_sk101_course_management_probe=false
signed_sk101_admission_probe=false
signed_titus_institution_foundation=false
signed_titus_institutional_classroom_matrix=false
signed_sk101_draft_fence_probe=false
signed_sk101_standing_management_probe=false
worker_day_queue_projection_proof=false
orphan_queue_retirement_proof=false
obsolete_unfinished_retirement_proof=false
# HELD exact TWO Anna/field-weeding service-only queue roots;
# immutable original candidate, source/caller/ACL guards, real signed local
# GoTrue owner/worker/outsider/no-seat and full Atlas base row fingerprints.
# Disposable local PostgreSQL17 ONLY; explicitly no production credentials.
if [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_atlas_historical_anna_two_service_roots_clone_only_v1[.]sql$ ]] || [ "$(basename "$candidate_migration")" = "20261122175225_atlas_historical_anna_two_service_roots_retirement_v1.sql" ]; then
  if [ "$lane" != atlas ] || [ -z "$candidate_fixture" ] || [ -z "$candidate_validation" ] ||
     [ "$(git hash-object "$candidate_migration")" != cb4f5cf649663ca9d18e7e77133fc03cd754685a ] ||
     [ "$(git hash-object "$candidate_fixture")" != 76667bafa100414423367b109b3ee04ad21bbd12 ] ||
     [ "$(git hash-object "$candidate_validation")" != 411b0a9ee497969752bde4aa7c39bcbc0654dec1 ] ||
     [ "$(git hash-object "$repo_root/validation/fixtures/20261022182439_atlas_work_item_prerequisites_v1.sql")" != 766ab2b69c53796ca6aa892d57a1188fab799bc8 ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-c1-signed-http.py")" != 1b82e698705e473280f1fc55b0e762bce243effb ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-work-prerequisite-signed-http.py")" != eb3bbfb45848a7fca90cc503e153f1451d8d7471 ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-access03c-pre1-local-row-integrity.py")" != a6dbf950b689505babe33811f421add9db2a742d ] ||
     [ -n "${NOEL_CORE_DATABASE_URL:-}${DATABASE_URL:-}${SUPABASE_DB_URL:-}${SUPABASE_ACCESS_TOKEN:-}${SUPABASE_SERVICE_ROLE_KEY:-}${SUPABASE_SECRET_KEY:-}" ]; then
    echo 'REFUSE unpinned, privileged or nonlocal held Anna two service roots' >&2
    exit 2
  fi
  signed_anna_two_service_roots_probe=true
  signed_work_prerequisite_probe=true
fi

# One immutable owner-approved private caller cutoff, signed clone ONLY.
# The removed original progression trigger had already been retired on main;
# deny all live credentials; keep all five current source-linked functions.
if [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_atlas_orphan_cancelled_occurrence_queue_trigger_function_clone_only_v1[.]sql$ ]] ||
   [ "$(basename "$candidate_migration")" = "20261123203746_atlas_orphan_cancelled_occurrence_queue_trigger_function_retirement_v1.sql" ]; then
  if [ "$lane" != atlas ] || [ -z "$candidate_fixture" ] || [ -z "$candidate_validation" ] ||
     [ "$(git hash-object "$candidate_migration")" != 3033f34ea33af750028ac51df9a307c6d2cd4975 ] ||
     [ "$(git hash-object "$candidate_fixture")" != 6401f4cf44f2c172c156fcc9729c87836988c252 ] ||
     [ "$(git hash-object "$candidate_validation")" != 9b8fdd20c8ea65e0bae98d7b905b4b98967ff24d ] ||
     [ "$(git hash-object "$repo_root/validation/fixtures/20261022182439_atlas_work_item_prerequisites_v1.sql")" != 766ab2b69c53796ca6aa892d57a1188fab799bc8 ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-c1-signed-http.py")" != 1b82e698705e473280f1fc55b0e762bce243effb ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-work-prerequisite-signed-http.py")" != eb3bbfb45848a7fca90cc503e153f1451d8d7471 ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-access03c-pre1-local-row-integrity.py")" != a6dbf950b689505babe33811f421add9db2a742d ] ||
     [ -n "${NOEL_CORE_DATABASE_URL:-}${DATABASE_URL:-}${SUPABASE_DB_URL:-}${SUPABASE_ACCESS_TOKEN:-}${SUPABASE_SERVICE_ROLE_KEY:-}${SUPABASE_SECRET_KEY:-}" ]; then
    echo 'REFUSE unpinned or privileged orphan cancelled-trigger-function source' >&2
    exit 2
  fi
  signed_orphan_cancelled_trigger_fn_probe=true
  signed_work_prerequisite_probe=true
fi

# TEST ONLY: immutable one-function Worker Day future projection cutover.
# Preserve exact signed C1, synthetic farm worker, all-Atlas row witness,
# and local-only source/ACL safeguards; no release or production credential.
if [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_atlas_worker_day_legacy_queue_projection_clone_only_v1[.]sql$ ]]; then
  if [ "$lane" != atlas ] || [ -z "$candidate_fixture" ] || [ -z "$candidate_validation" ] ||
     [ "$(git hash-object "$candidate_migration")" != 0156d850400d4a949f630625dbb504c5fd18f5f2 ] ||
     [ "$(git hash-object "$candidate_validation")" != fa7a4462ab6729093c4df575e9efe1db9f240da9 ] ||
     [ "$(git hash-object "$candidate_fixture")" != 27d1505aa28a5cb5ada61a6489fc8c1178b5c080 ] ||
     [ "$(git hash-object "$repo_root/validation/fixtures/20261022182439_atlas_work_item_prerequisites_v1.sql")" != 766ab2b69c53796ca6aa892d57a1188fab799bc8 ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-access03c-pre1-local-row-integrity.py")" != a6dbf950b689505babe33811f421add9db2a742d ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-work-prerequisite-signed-http.py")" != eb3bbfb45848a7fca90cc503e153f1451d8d7471 ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-c1-signed-http.py")" != 1b82e698705e473280f1fc55b0e762bce243effb ] ||
     [ -n "${NOEL_CORE_DATABASE_URL:-}${DATABASE_URL:-}${SUPABASE_DB_URL:-}${SUPABASE_ACCESS_TOKEN:-}${SUPABASE_SERVICE_ROLE_KEY:-}${SUPABASE_SECRET_KEY:-}" ]; then
    echo 'REFUSE unpinned or privileged Worker Day projection cutover source' >&2
    exit 2
  fi
  worker_day_queue_projection_proof=true
  signed_work_prerequisite_probe=true
fi

# HELD original pot-up serial THREE-function source; only pinned original
# package, original genuinely signed C1 actor/proof and full-Atlas row witness.
# Disposable local PG17 ONLY. Separate owner cutoff does NOT grant live release.
if [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_atlas_historical_pot_up_serial_branch_clone_only_v1[.]sql$ ]] || [ "$(basename "$candidate_migration")" = "20261122162537_atlas_historical_pot_up_serial_branch_retirement_v1.sql" ]; then
  if [ "$lane" != atlas ] || [ -z "$candidate_fixture" ] || [ -z "$candidate_validation" ] ||
     [ "$(git hash-object "$candidate_migration")" != eb06b31b273f010549e4a39678f2c6a44b39ba13 ] ||
     [ "$(git hash-object "$candidate_fixture")" != 4d22ffe6cf1c59e2c11d89dc717f399032b18f59 ] ||
     [ "$(git hash-object "$candidate_validation")" != eb37d62f184e26185fe567f2471cc4eb80f9eb03 ] ||
     [ "$(git hash-object "$repo_root/validation/fixtures/20261022182439_atlas_work_item_prerequisites_v1.sql")" != 766ab2b69c53796ca6aa892d57a1188fab799bc8 ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-c1-signed-http.py")" != 1b82e698705e473280f1fc55b0e762bce243effb ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-work-prerequisite-signed-http.py")" != eb3bbfb45848a7fca90cc503e153f1451d8d7471 ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-access03c-pre1-local-row-integrity.py")" != a6dbf950b689505babe33811f421add9db2a742d ] ||
     [ -n "${NOEL_CORE_DATABASE_URL:-}${DATABASE_URL:-}${SUPABASE_DB_URL:-}${SUPABASE_ACCESS_TOKEN:-}${SUPABASE_SERVICE_ROLE_KEY:-}${SUPABASE_SECRET_KEY:-}" ]; then
    echo 'REFUSE unpinned, privileged or nonlocal held pot-up Task serial source' >&2
    exit 2
  fi
  signed_pot_up_retirement_probe=true
  signed_work_prerequisite_probe=true
fi

# HELD original pressure-wash branch: exact SQL + authentic C1 signed
# actor and full-Atlas original-row no-loss test, disposable clone ONLY.
if [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_atlas_historical_pressure_wash_serial_branch_clone_only_v1[.]sql$ ]] || [ "$(basename "$candidate_migration")" = "20261122143231_atlas_historical_pressure_wash_serial_branch_retirement_v1.sql" ]; then
  if [ "$lane" != atlas ] || [ -z "$candidate_fixture" ] || [ -z "$candidate_validation" ] ||
     [ "$(git hash-object "$candidate_migration")" != 25e2791bd2da2477015260017eb2e982ec5b083d ] ||
     [ "$(git hash-object "$candidate_fixture")" != 18b25f7902786e2a1697fb6ac35dbff74328ae69 ] ||
     [ "$(git hash-object "$candidate_validation")" != 2397e06f23bfdce901400fcbc68c7c6b56900b96 ] ||
     [ "$(git hash-object "$repo_root/validation/fixtures/20261022182439_atlas_work_item_prerequisites_v1.sql")" != 766ab2b69c53796ca6aa892d57a1188fab799bc8 ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-c1-signed-http.py")" != 1b82e698705e473280f1fc55b0e762bce243effb ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-work-prerequisite-signed-http.py")" != eb3bbfb45848a7fca90cc503e153f1451d8d7471 ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-access03c-pre1-local-row-integrity.py")" != a6dbf950b689505babe33811f421add9db2a742d ] ||
     [ -n "${NOEL_CORE_DATABASE_URL:-}${DATABASE_URL:-}${SUPABASE_DB_URL:-}${SUPABASE_ACCESS_TOKEN:-}${SUPABASE_SERVICE_ROLE_KEY:-}${SUPABASE_SECRET_KEY:-}" ]; then
    echo 'REFUSE unsigned or nonlocal held historical pressure-wash source' >&2
    exit 2
  fi
  signed_pressure_wash_retirement_probe=true
  signed_work_prerequisite_probe=true
fi


# One immutable legacy farm invitation SQL packet, clone only.
if [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_atlas_legacy_farm_invitation_retirement_clone_only_v1[.]sql$ ]]; then
  if [ "$lane" != atlas ] || [ -z "$candidate_fixture" ] || [ -z "$candidate_validation" ] ||
     [ "$(git hash-object "$candidate_migration")" != 080ba4d73e4340cba0211c6b804bcea46231e016 ] ||
     [ "$(git hash-object "$candidate_fixture")" != 83fd7f693be14f5b36cd4f135346f637ef49c45c ] ||
     [ "$(git hash-object "$candidate_validation")" != 45152d53023ee4ca68a5b6188584edf9c08786bc ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-c1-signed-http.py")" != 1b82e698705e473280f1fc55b0e762bce243effb ] ||
     [ "$(git hash-object "$repo_root/validation/fixtures/20261022182439_atlas_work_item_prerequisites_v1.sql")" != 766ab2b69c53796ca6aa892d57a1188fab799bc8 ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-legacy-farm-invite-signed-http.py")" != a8cb9318d48e85ac61cc81d5ad063fdc8989d9e9 ] ||
     [ "$(git hash-object "$repo_root/scripts/atlas-legacy-farm-member-disposable-fixture.sql")" != db6a08e231fa5fbee0efb37fd798a938a8fd79af ] ||
     [ -n "${NOEL_CORE_DATABASE_URL:-}${DATABASE_URL:-}${SUPABASE_DB_URL:-}${SUPABASE_ACCESS_TOKEN:-}${SUPABASE_SERVICE_ROLE_KEY:-}" ]; then
    echo 'REFUSE held legacy farm signed test without exact source and local clone' >&2
    exit 2
  fi
  signed_legacy_farm_invite_probe=true
fi


# Exact held deletion only; preserve every existing signed proof admission.
if [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_atlas_legacy_queue_orphan_backfill_retirement_clone_only_v1[.]sql$ ]]; then
  if [ "$lane" != atlas ] || [ -z "$candidate_fixture" ] || [ -z "$candidate_validation" ] ||
     [ "$(git hash-object "$candidate_migration")" != 5956b80d02ff5e7d80553270b57d238e6fd2afd1 ] ||
     [ "$(git hash-object "$candidate_validation")" != d771e05ef86b08997b4d7a4b78d143a58547738c ] ||
     [ "$(git hash-object "$candidate_fixture")" != 766ab2b69c53796ca6aa892d57a1188fab799bc8 ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-access03c-pre1-local-row-integrity.py")" != a6dbf950b689505babe33811f421add9db2a742d ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-work-prerequisite-signed-http.py")" != eb3bbfb45848a7fca90cc503e153f1451d8d7471 ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-c1-signed-http.py")" != 1b82e698705e473280f1fc55b0e762bce243effb ] ||
     [ -n "${NOEL_CORE_DATABASE_URL:-}${DATABASE_URL:-}${SUPABASE_DB_URL:-}${SUPABASE_ACCESS_TOKEN:-}${SUPABASE_SERVICE_ROLE_KEY:-}${SUPABASE_SECRET_KEY:-}" ]; then
    echo 'Refuse orphan backfill proof without exact isolated package and trusted regressions.' >&2; exit 2
  fi
  orphan_queue_retirement_proof=true
  signed_work_prerequisite_probe=true
fi
# TEST ONLY: exactly two original deprecated owner-completion queue functions.
# Their former progression trigger was previously separately released.
# Source-positive fictional 97-row terminal historical queue, original C1
# signed Work fixture, 730-base-table no-loss proof; NEVER use live credentials.
if [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_atlas_owner_completion_queue_orphan_branch_clone_only_v1[.]sql$ || "$(basename "$candidate_migration")" == "20261121225626_atlas_owner_completion_queue_dead_branch_retirement_v1.sql" ]]; then
  if [ "$lane" != atlas ] || [ -z "$candidate_fixture" ] || [ -z "$candidate_validation" ] ||
     [ "$(git hash-object "$candidate_migration")" != a5a23c42557bf6913321689fb9853afb57ff2c0e ] ||
     [ "$(git hash-object "$candidate_validation")" != a3dbc4fe6f5db230ed3dbf071e514ff06487e807 ] ||
     [ "$(git hash-object "$candidate_fixture")" != 19981823e3d6e7da8a82b5d609fb1558e38c4251 ] ||
     [ "$(git hash-object "$repo_root/validation/fixtures/20261022182439_atlas_work_item_prerequisites_v1.sql")" != 766ab2b69c53796ca6aa892d57a1188fab799bc8 ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-access03c-pre1-local-row-integrity.py")" != a6dbf950b689505babe33811f421add9db2a742d ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-work-prerequisite-signed-http.py")" != eb3bbfb45848a7fca90cc503e153f1451d8d7471 ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-c1-signed-http.py")" != 1b82e698705e473280f1fc55b0e762bce243effb ] ||
     [ -n "${NOEL_CORE_DATABASE_URL:-}${DATABASE_URL:-}${SUPABASE_DB_URL:-}${SUPABASE_ACCESS_TOKEN:-}${SUPABASE_SERVICE_ROLE_KEY:-}${SUPABASE_SECRET_KEY:-}" ]; then
    echo 'Refuse owner-completion serial orphan clone without exact source, fictional historical fixture and original signed no-loss proofs.' >&2
    exit 2
  fi
  orphan_queue_retirement_proof=true
  signed_work_prerequisite_probe=true
fi


# TEST-ONLY exact generated Anna orphan trigger/effect two-function package.
# Independent from the previous owner-completion pair; use identical ORIGINAL
# signed C1, prerequisite and all-Atlas base-row fingerprint machinery.
if [[ "$(basename "$candidate_migration")" == "20261121235035_atlas_anna_orphaned_serial_effect_retirement_v1.sql" ]]; then
  if [ "$lane" != atlas ] || [ -z "$candidate_fixture" ] || [ -z "$candidate_validation" ] ||
     [ "$(git hash-object "$candidate_migration")" != 7fb7c4bdefc735484448fa3845e0125a2ffaa4eb ] ||
     [ "$(git hash-object "$candidate_validation")" != 5de235c8b83d3bfa4504aa9f3c28948cbd5848c9 ] ||
     [ "$(git hash-object "$candidate_fixture")" != 5ddc096700e726fd9681df0067f23576b848f124 ] ||
     [ "$(git hash-object "$repo_root/validation/fixtures/20261022182439_atlas_work_item_prerequisites_v1.sql")" != 766ab2b69c53796ca6aa892d57a1188fab799bc8 ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-access03c-pre1-local-row-integrity.py")" != a6dbf950b689505babe33811f421add9db2a742d ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-work-prerequisite-signed-http.py")" != eb3bbfb45848a7fca90cc503e153f14…56404 tokens truncated…pplication-summary.txt") \
        >"$artifacts_dir/signed-moonwell-application.log" 2>&1
      test "$(cat "$artifacts_dir/signed-moonwell-application-summary.txt")" = 'PASS exact held application driver and signed native Storage metadata, first-master/profile selection, private callbacks/replay/denial and disposable credential cleanup; loopback only, no production TLS or host activation.'
    else
    (cd "$project_dir"; python3 "$runtime_signed_proof" --db-url "$database_url" \
      --output "$artifacts_dir/signed-private-callback-runtime-summary.txt") \
      >"$artifacts_dir/signed-private-callback-runtime.log" 2>&1
    test "$(cat "$artifacts_dir/signed-private-callback-runtime-summary.txt")" = 'PASS genuine disposable runtime login, fixed SET LOCAL callbacks, signed native GoTrue/Storage, transaction reset and denial; no publication or hosted credentials.'
    fi
    # Repeat exact passwordless ACL proof after temporary credential cleanup.
    psql "$database_url" -X -v ON_ERROR_STOP=1 -f "$candidate_validation" \
      >"$artifacts_dir/runtime-post-cleanup-postconditions.log" 2>&1
  else
  # PostgreSQL 17 CREATEROLE automatically returns ADMIN but SET FALSE to
  # the non-superuser creator. The protected localhost clone's trusted psql
  # fixture cannot SET LOCAL ROLE without SET TRUE membership. Simulate only
  # the future delegated host's SET boundary on this disposable clone;
  # do NOT modify candidate SQL, real membership, login or credentials.
  phase="local-only role SET membership for signed private callback simulation"
  if [[ ! "$database_url" =~ ^postgresql://postgres:postgres@127[.]0[.]0[.]1:[0-9]+/postgres$ ]]; then
    echo 'REFUSE private callback role fixture outside disposable loopback clone' >&2
    exit 2
  fi
  psql "$database_url" -X -v ON_ERROR_STOP=1 \
    >"$artifacts_dir/private-callback-local-role-set.log" 2>&1 <<'SQL_LOCAL_PRIVATE_CALLBACK_SET'
BEGIN;
DO $local_caller_preflight$
BEGIN
 IF session_user IS DISTINCT FROM 'postgres' OR current_user IS DISTINCT FROM 'postgres'
   OR NOT EXISTS (
     SELECT 1 FROM pg_roles
     WHERE rolname='transcript_core_private_callback_executor_v1'
       AND NOT rolcanlogin AND NOT rolsuper AND NOT rolbypassrls
       AND NOT rolcreaterole AND NOT rolcreatedb
   )
 THEN RAISE EXCEPTION 'Refuse non-local or overpowered private callback role fixture'; END IF;
END $local_caller_preflight$;
GRANT transcript_core_private_callback_executor_v1 TO postgres
  WITH SET TRUE, INHERIT FALSE;
DO $local_caller_postcondition$
BEGIN
 IF NOT pg_has_role('postgres','transcript_core_private_callback_executor_v1','SET')
    OR NOT EXISTS (
      SELECT 1 FROM pg_auth_members m
      JOIN pg_roles r ON r.oid=m.roleid
      JOIN pg_roles u ON u.oid=m.member
      WHERE r.rolname='transcript_core_private_callback_executor_v1'
        AND u.rolname='postgres' AND m.set_option AND NOT m.inherit_option
    )
 THEN RAISE EXCEPTION 'Exact non-inherited localhost role SET membership missing'; END IF;
END $local_caller_postcondition$;
COMMIT;
SQL_LOCAL_PRIVATE_CALLBACK_SET
  phase="signed local private NOLOGIN callback executor and native Storage proof"
  psql "$database_url" -X -v ON_ERROR_STOP=1 -c "NOTIFY pgrst, 'reload schema'" >"$artifacts_dir/private-callback-local-reload.log" 2>&1
  (cd "$project_dir"; python3 "$private_callback_signed_proof" --db-url "$database_url" \
    --output "$artifacts_dir/signed-private-callback-executor-summary.txt") \
    >"$artifacts_dir/signed-private-callback-executor.log" 2>&1
  test "$(cat "$artifacts_dir/signed-private-callback-executor-summary.txt")" = 'PASS signed local private callback executor: genuine GoTrue and Storage, private NOLOGIN wrapper, exact original/completion replay, viewer/outsider/anonymous/service and revoked-session denial; unpublished, clone only.'
  fi
fi

if [ "$signed_generated_listening_storage_probe" = true ]; then
  phase="signed local generated listening Storage upload and readback"
  psql "$database_url" -X -v ON_ERROR_STOP=1 -c "NOTIFY pgrst, 'reload schema'" >"$artifacts_dir/listening-local-reload.log" 2>&1
  (cd "$project_dir"; python3 "$listening_proof" --db-url "$database_url" \
    --output "$artifacts_dir/signed-generated-listening-storage-summary.txt") \
    >"$artifacts_dir/signed-generated-listening-storage.log" 2>&1
  test "$(cat "$artifacts_dir/signed-generated-listening-storage-summary.txt")" = 'PASS signed local Storage and manuscript-original proof; bounded private native completion, replay and revocation denials; no publication.'
fi

if [ "$signed_private_mp3_profile_probe" = true ]; then
  phase="signed local private MP3 profile GoTrue identities and source authorization"
  psql "$database_url" -X -v ON_ERROR_STOP=1 -c "NOTIFY pgrst, 'reload schema'" >"$artifacts_dir/private-mp3-profile-local-reload.log" 2>&1
  (cd "$project_dir"; python3 "$profile_signed_proof" --db-url "$database_url" \
    --output "$artifacts_dir/signed-private-mp3-profile-summary.txt") \
    >"$artifacts_dir/signed-private-mp3-profile.log" 2>&1
  test "$(cat "$artifacts_dir/signed-private-mp3-profile-summary.txt")" = 'PASS signed local native private MP3 profile: exact owner/editor, viewer/outsider/anonymous/service denial, idempotence, source conflict, revoked role/session; no media or publication.'
fi

phase="candidate domain schema lint"
cd "$project_dir"
run_lint candidate

phase="candidate lint delta comparison"
python3 "$repo_root/scripts/compare-schema-lint.py" \
  "$artifacts_dir/schema-lint-baseline.raw.log" \
  "$artifacts_dir/schema-lint-candidate.raw.log" \
  --artifacts-dir "$artifacts_dir"

phase="local database advisors"
help="$(supabase db advisors --help 2>&1 || true)"
printf '%s\n' "$help" > "$artifacts_dir/advisors.log"
if printf '%s\n' "$help" | grep -q -- '--local'; then
  supabase db advisors --local >> "$artifacts_dir/advisors.log" 2>&1
else
  echo 'Pinned Supabase CLI does not expose local db advisors.' >> "$artifacts_dir/advisors.log"
fi

if [ "$pre1_rest_proof" = true ]; then
  # Print no row bodies, IDs, notes, metadata or row digests into artifact.
  printf '\nPRE1 TEST ONLY: all Atlas base tables unchanged before/after held SQL; exactly three known ACCESS03 fixture relations changed during its signed actor probe; all Atlas base tables unchanged before/after PRE1 signed REST cleanup. No Production data cloned.\n' \
    >> "$artifacts_dir/summary.md"
fi


if [ "$signed_numbered_outbound_application_probe" = true ]; then
  printf '\nSIGNED numbered outbound application: exact generated migration, pinned Transcript Core driver, actual worker and callback LOGIN, signed local producer and Storage, selected claim/heartbeat, atomic completion, receipt recovery and credential/permission cleanup. TEST ONLY; no production TLS, real media, host activation or publication.\n' >> "$artifacts_dir/summary.md"
elif [ "$signed_worker_acquisition_probe" = true ]; then
  printf '\nSIGNED outbound authenticated acquisition: genuine disposable worker and callback LOGIN, signed selected submission, local Storage, actual claim/heartbeat, managed completion and exact recovery, denied replay and credential/enrollment/grant cleanup. TEST ONLY; no production TLS, actual media, host activation or publication.\n' >> "$artifacts_dir/summary.md"
elif [ "$signed_managed_completion_probe" = true ]; then
  printf '\nSIGNED outbound managed completion: genuine existing callback LOGIN; exact source, signed producer, real local Storage, managed lease/receipt, denied replay and credential/grant cleanup. Lease is fixture-issued; no Moonwell LOGIN, actual media, hosted authority or publication. TEST ONLY.\n' >> "$artifacts_dir/summary.md"
elif [ "$signed_moonwell_application_probe" = true ]; then
  printf '\nSIGNED Moonwell application: exact held source, real psycopg, genuine local GoTrue/Storage metadata and byte parity, canonical first-master/profile, private callbacks/replay/denial, cleanup. TEST ONLY; no production TLS, host activation or publication.\n' >> "$artifacts_dir/summary.md"
elif [ "$signed_private_callback_runtime_probe" = true ]; then
  printf '\nSIGNED private callback runtime: genuine dedicated password-authenticated loopback LOGIN, exact SET LOCAL two-wrapper transactions, native GoTrue/Storage, direct/unrelated-role denial, transaction reset, temporary password revoked and passwordless ACL postconditions rechecked. TEST ONLY; no production login, media, host or publication.\n' >> "$artifacts_dir/summary.md"
fi
if [ "$signed_private_callback_executor_probe" = true ]; then
  printf '\\nSIGNED private callback executor: exact NOLOGIN two-function wrapper, genuine local GoTrue identities, original and render Storage byte readback, source/role/replay/revocation denials, no published media or live execution. TEST-ONLY.\\n' >> "$artifacts_dir/summary.md"
fi
if [ "$signed_private_mp3_profile_probe" = true ]; then
  printf '\nSIGNED private MP3 profile: independent real GoTrue owner/editor/viewer/outsider; exact native source version, idempotence, cross-workspace denial, revoked membership/session and private table ACL all pass only on disposable clone. No media, publication or production release.\n' >> "$artifacts_dir/summary.md"
fi
if [ "$signed_generated_listening_storage_probe" = true ]; then
  printf '\nSIGNED generated listening: genuine local GoTrue owner/editor/viewer/outsider, Storage upload and byte readback, exact object version, denial of replacement and revoked access. No canonical admission or release.\n' >> "$artifacts_dir/summary.md"
fi
if [ "$worker_day_queue_projection_proof" = true ]; then
  test -s "$artifacts_dir/signed-work-prerequisite-summary.txt"
  test -s "$artifacts_dir/worker-day-projection-all-atlas-row-after-candidate.log"
  printf '\nHELD Worker Day projection: one exact existing function source replacement; synthetically verified future automatic queue exclusion and nonqueue preservation; all Atlas original base-table identities/content unchanged; genuine signed GoTrue owner/worker/outsider/no-seat, replay/concurrency/revocation prerequisite regression PASS. No due-bed writer cutover, live release, historical deletion or outside client closure.\n' >> "$artifacts_dir/summary.md"
fi

if [ "$orphan_queue_retirement_proof" = true ]; then
  test -s "$artifacts_dir/signed-work-prerequisite-summary.txt"
  printf '\nOrphan backfill TEST ONLY: exact function DROP RESTRICT, all local Atlas base-table rows unchanged immediately around deletion and postconditions; existing signed Work prerequisite regression passed afterwards. Synthetic Work fixture only; no historical Production row data or external caller closure.\n' >> "$artifacts_dir/summary.md"
fi
if [ "$signed_orphan_cancelled_trigger_fn_probe" = true ]; then
  test -s "$artifacts_dir/signed-work-prerequisite-summary.txt"
  test -s "$artifacts_dir/orphan-cancelled-trigger-all-atlas-row-after-candidate.log"
  printf '\nHELD orphan cancelled-occurrence trigger-function TEST ONLY: one exact original DROP FUNCTION RESTRICT in disposable local PG17, all Atlas base-table identities and content conserved, genuine signed GoTrue owner/worker/outsider/no-seat and replay/concurrency/revocation prerequisite proof passed. Does not prove external caller absence and does not authorize production SQL, release or historical row deletion.\n' >> "$artifacts_dir/summary.md"
fi

if [ "$signed_anna_two_service_roots_probe" = true ]; then
  test -s "$artifacts_dir/signed-work-prerequisite-summary.txt"
  test -s "$artifacts_dir/anna-two-service-roots-all-atlas-row-after-candidate.log"
  printf '\nHELD anna-two-service-roots branch TEST ONLY: exact 2 original DROP FUNCTION RESTRICT, all local Atlas base-relation identities and content unchanged, original genuinely signed GoTrue root/worker/outsider/no-seat prerequisite/revocation/concurrency proof passed. Independent private callers retired only by separate owner decision; no production SQL, release or history deletion.\n' >> "$artifacts_dir/summary.md"
fi

if [ "$signed_pot_up_retirement_probe" = true ]; then
  test -s "$artifacts_dir/signed-work-prerequisite-summary.txt"
  test -s "$artifacts_dir/pot-up-all-atlas-row-after-candidate.log"
  printf '\nHELD pot-up branch TEST ONLY: exact 3 original DROP FUNCTION RESTRICT, all local Atlas base-relation identities and content unchanged, original genuinely signed GoTrue root/worker/outsider/no-seat prerequisite/revocation/concurrency proof passed. Independent private callers retired only by separate owner decision; no production SQL, release or history deletion.\n' >> "$artifacts_dir/summary.md"
fi
if [ "$signed_pressure_wash_retirement_probe" = true ]; then
  test -s "$artifacts_dir/signed-work-prerequisite-summary.txt"
  test -s "$artifacts_dir/pressure-wash-all-atlas-row-after-candidate.log"
  printf '\nHELD pressure-wash branch TEST ONLY: exact three original DROP FUNCTION RESTRICT, all local Atlas base relation row identities and content unchanged, genuine local GoTrue root/worker/outsider/no-seat prerequisite/revocation/concurrency proof passed. Does NOT prove absence of external privileged service callers. No live SQL or production release.\n' >> "$artifacts_dir/summary.md"
fi

phase="complete"
if [ "$signed_household_original_repair_probe" = true ]; then
  printf '\nSIGNED Household repair test only: genuine independent local sessions, same original Need/Work/allocation, native Person read, physical Actual, member and session revocation. No production write or release.\n' >> "$artifacts_dir/summary.md"
fi
printf '\nMigration postconditions and local database advisors also completed successfully.\n' \
  >> "$artifacts_dir/summary.md"
if [ "$signed_http_probe" = true ]; then
  printf '\nDisposable signed GoTrue + PostgREST HTTP authorization matrix also passed.\n' \
    >> "$artifacts_dir/summary.md"
fi
if [ "$signed_access01_event_choices_probe" = true ]; then
  printf '\nSIGNED ACCESS-01: exact Event identity without extra Work/roster; genuine separate local root, participant, outsider, other-root, withheld and revoked cases passed.\n' >> "$artifacts_dir/summary.md"
fi
if [ "$signed_person_mail_probe" = true ]; then
  printf '\nSIGNED Person shared mail: true separate signed governor, recipient, outsider, cutoff, fallback, legacy-route and revocation tests.\n' >> "$artifacts_dir/summary.md"
fi
if [ "$signed_ledger_reciprocal_probe" = true ]; then
  printf '\nSIGNED reciprocal native Ledger Work: independent GoTrue owner/worker/outsider, root scoping, non-disclosure, unassigned original, revocation, no shadow People/Principals passed.\n' >> "$artifacts_dir/summary.md"
fi
if [ "$signed_legacy_queue_owner_probe" = true ]; then
  printf '\nSIGNED queue-owner reconciliation: independent local GoTrue owner/worker/outsider, wrong Ledger, stale original, replay, no Task fabrication or automatic Work and governing root cutoff passed.\n' >> "$artifacts_dir/summary.md"
fi
if [ "$signed_ledger_disposition_v2_probe" = true ]; then
  printf '\nSIGNED Ledger disposition v2: independent GoTrue worker/governor/outsider, follow-up recovery, edited/rejected same original, idempotent retry, root cutoff and true 42501 denials.\n' >> "$artifacts_dir/summary.md"
fi
if [ "$signed_personal_task_progress_probe" = true ]; then
  printf '\nSIGNED personal original progress: independent local GoTrue actors, cursor pagination, idempotency, transfer/completion/revocation denial and cleanup.\n' >> "$artifacts_dir/summary.md"
fi
if [ "$signed_ordinary_native_work_probe" = true ]; then
  if [ "$ordinary_native_work_journey" = unscheduled ]; then
    printf '\nSIGNED unscheduled ordinary native Work: exact consent, concurrent allocation, same Result, zero plan/history, counted carrier invariance; positive placement not proven.\n' >> "$artifacts_dir/summary.md"
  else
    printf '\nSIGNED ordinary native Work: newly authored original, exact consent, concurrent allocation, personal placement, same Result and counted carrier invariance on disposable clone only.\n' >> "$artifacts_dir/summary.md"
  fi
fi
if [ "$signed_personal_connected_assignment_probe" = true ]; then
  printf '\nSIGNED reciprocal Personal assignment: independent local GoTrue original send/share, day/backlog, authorship, one completion, privacy and revoke/reconnect.\n' >> "$artifacts_dir/summary.md"
fi
if [ "$signed_personal_task_amendment_probe" = true ]; then
  printf '\nSIGNED personal original task: local GoTrue separation, revision edits, conflicts, replays, revocation, private text cleanup.\n' >> "$artifacts_dir/summary.md"
fi
if [ "$private_cumulative_planning_probe" = true ]; then
  printf '\nPRIVATE cumulative Person planning evidence: independent fresh fictional clone; signed local authoring and client denial, private reader evaluated as clone owner using verified fictional session claims. Second-institution and Household plan rows are fixtures; no signed public read, universal placement, complete coverage, fit, or release proven.\n' >> "$artifacts_dir/summary.md"
fi
if [ -n "$native_plan_transition_variant" ]; then
  printf '\nSIGNED native plan transition %s: independent fresh clone passed its five-entrance witness. Compare exact normalized trace to the other independently authorized variant before claiming compatibility. No production release, ordinary recipient authority or universal fit proven.\n' "$native_plan_transition_variant" >> "$artifacts_dir/summary.md"
fi
if [ "$signed_native_work_release_probe" = true ]; then
  printf '\nSIGNED native Work editing/date/status: local independent GoTrue actors, original identity, stale edit, Result privacy, current plan and revoked seat all passed.\n' >> "$artifacts_dir/summary.md"
fi
if [ "$signed_native_intake_responsibility_probe" = true ]; then
  printf '\nSIGNED native Ledger intake: fixed source, same original, self assignment, unscheduled transfer, replay, signed own Result and revocation on disposable clone only.\n' >> "$artifacts_dir/summary.md"
fi
if [ "$signed_native_work_journal_probe" = true ]; then
  printf '\nSIGNED native Work journal: governor recording, participant review, actual/recorded civil day, self vs other and revoked authority on disposable clone only.\n' >> "$artifacts_dir/summary.md"
fi
if [ "$signed_native_original_work_comments_probe" = true ]; then
  if [ "${W07_PROOF_SCOPE:-w07_signed_clone_test_only}" = "w07_shared_native_signed_clone_test_only" ]; then
    printf '\nSIGNED native shared Work: three independent People, two assigned, governor not carrying, notes, terminal and one rescheduled plan; no Production writes.\n' >> "$artifacts_dir/summary.md"
  else
    printf '\nSIGNED W07 original Work comments: four distinct local GoTrue sessions, scoped source read/write, denial, replay, paging and revocation. No Production writes.\n' >> "$artifacts_dir/summary.md"
  fi
fi
if [ "$signed_work_self_assignment_probe" = true ]; then
  printf '\\nSIGNED original Work: own-Person and other Person responsibility, exact idempotent replay, no forced plan/new Work, cross-Ledger denials and root/seat/session revocation passed on local clone.\\n' >> "$artifacts_dir/summary.md"
fi
if [ "$signed_unified_today_p0_probe" = true ]; then
  printf '\nSIGNED unified Today P0: private Event title/detail/count isolation, exact governor grant/withhold, unrelated Work history denial, and signed worker Company date denial passed.\n' >> "$artifacts_dir/summary.md"
fi
if [ "$signed_calendar_reader_probe" = true ]; then
  printf '\nSIGNED ONE Calendar read: governor, member, outsider, anonymous and revoked-permission checks passed locally.\n' \
    >> "$artifacts_dir/summary.md"
fi
if [ "$signed_event_writer_probe" = true ]; then
  printf '\nSIGNED One Event writer: root can correct one canonical Event; ordinary and outsider denied; stale sources, replay and revoked sessions passed.\n' \
    >> "$artifacts_dir/summary.md"
fi

if [ "$signed_work_prerequisite_probe" = true ]; then
  printf '\nSIGNED Work prerequisites: real GoTrue root, worker, outsider, no-seat denials; immutable history and concurrent cycle protection verified on disposable clone.\n' \
    >> "$artifacts_dir/summary.md"
fi

if [ "$signed_connected_work_prerequisite_probe" = true ]; then
  printf '\nSIGNED connected-Person prerequisite read: authentic direct Ledger Work assignment, original source, cross-Work denial and revoked sessions verified locally.\n' \
    >> "$artifacts_dir/summary.md"
fi
if [ "$signed_foundry_workspace_probe" = true ]; then
  printf '\nSIGNED Foundry workspace: real local GoTrue sessions, owner/outsider/unbound denial, idempotence, unreviewed subject custody, and revoked JWT session checks passed.\n' >> "$artifacts_dir/summary.md"
fi

if [ "$signed_foundry_historical_probe" = true ]; then
  printf '\nSIGNED historical Foundry: independent real GoTrue owner/nonowner/unbound/anonymous, exact source history, source-only Implementation case registration and session revocation all passed in local clone.\n' >> "$artifacts_dir/summary.md"
fi
if [ "$signed_program_source_identity_probe" = true ]; then
  printf '\nSIGNED author source identity: genuine local A/B/unbound sessions, duplicate/fork custody, private source lookup and active grant revocation passed.\n' >> "$artifacts_dir/summary.md"
fi
if [ "$signed_universal_program_probe" = true ]; then
  printf '\nSIGNED universal Program v2: genuine GoTrue sessions, budget/goal/window source intent, immutable versions, foreign/unbound/anonymous denials and revocation passed.\n' >> "$artifacts_dir/summary.md"
fi
if [ "$signed_program_author_notes_probe" = true ]; then
  printf '\nSIGNED author Program margin notes: independent genuine GoTrue sessions, private source anchors, append-only note history, denied cross-owner/anonymous/unbound access and revoked entitlement verified in disposable clone.\n' >> "$artifacts_dir/summary.md"
fi
if [ "$signed_atlas_proper_inventory_probe" = true ]; then
  printf '\nSIGNED Atlas Proper discovery: real local operator, ordinary Principal, outsider, anonymous and revoked GoTrue sessions; no original source material or canonical mutation.\n' >> "$artifacts_dir/summary.md"
fi
if [ "$signed_atlas_proper_needs_probe" = true ]; then
  printf '\nSIGNED Atlas Proper needs: independent practitioner creates and updates dated work; anonymous, ordinary and revoked sessions denied; no original source mutation.\n' >> "$artifacts_dir/summary.md"
fi
if [ "$signed_program_author_probe" = true ]; then
  printf '\nSIGNED Program author: genuine separate GoTrue sessions, approved immutable versions, foreign/unbound/anonymous denial, replay defense, and entitlement revocation verified in disposable clone.\n' >> "$artifacts_dir/summary.md"
fi
if [ "$signed_native_standing_work_probe" = true ]; then
  printf '\nSIGNED native standing Work: real independent owner/worker/outsider GoTrue sessions, zero memberships, recipient acceptance, exact responsibility, denied impersonation and revocation passed.\n' >> "$artifacts_dir/summary.md"
fi
if [ "$signed_person_collections_probe" = true ]; then
  printf '\nSIGNED Person Collections: independent GoTrue sessions, original filing/readback, privacy, move and retry verified only in isolated clone.\n' \
    >> "$artifacts_dir/summary.md"
fi
if [ "$signed_person_period_probe" = true ]; then
  printf '\nSIGNED Person period history: real local GoTrue sessions, original source standing, exact cursor and cross-Person denial passed.\n' \
    >> "$artifacts_dir/summary.md"
fi
if [ "$signed_person_weight_probe" = true ]; then
  printf '\nSIGNED Person weight history: separate genuine local GoTrue sessions, first pattern approval, repeat approval, cross-person denial, subsequent source and revocation verified.\n' \
    >> "$artifacts_dir/summary.md"
fi
if [ "$signed_existing_person_auth_claim_probe" = true ]; then
  printf '\nSIGNED existing Person new Auth binding: actual local GoTrue recipient, native Ledger steward, wrong-email, repeated claim and revoked-session checks passed.\n' \
    >> "$artifacts_dir/summary.md"
fi
