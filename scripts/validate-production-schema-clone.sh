Warning: truncated output (original token count: 66735)
Total output lines: 4041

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
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-work-prerequisite-signed-http.py")" != eb3bbfb45848a7fca90cc503e153f1451d8d7471 ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-c1-signed-http.py")" != 1b82e698705e473280f1fc55b0e762bce243effb ] ||
     [ -n "${NOEL_CORE_DATABASE_URL:-}${DATABASE_URL:-}${SUPABASE_DB_URL:-}${SUPABASE_ACCESS_TOKEN:-}${SUPABASE_SERVICE_ROLE_KEY:-}${SUPABASE_SECRET_KEY:-}" ]; then
    echo 'Refuse Anna orphan clone without exact generated source, original signed fixture and all-row no-loss tests.' >&2
    exit 2
  fi
  orphan_queue_retirement_proof=true
  signed_work_prerequisite_probe=true
fi


# TEST ONLY: the original legacy Task automatic assignment/Sunday policy
# two triggers + two functions; reuse the original C1 signed Work fixture and
# exact full-Atlas-table row fingerprints. NOT live authorization.
if [[ "$(basename "$candidate_migration")" == "20261122003235_atlas_legacy_person_specific_task_trigger_retirement_v1.sql" ]]; then
  if [ "$lane" != atlas ] || [ -z "$candidate_fixture" ] || [ -z "$candidate_validation" ] ||
     [ "$(git hash-object "$candidate_migration")" != fade2e58598e4e32e49f9e84f481c54b3611ad9f ] ||
     [ "$(git hash-object "$candidate_validation")" != b720cc35fa78f3626a4a0f2c8d3138c7557cdea6 ] ||
     [ "$(git hash-object "$candidate_fixture")" != 60ac062da84b34be539ede296dda5434aa58d061 ] ||
     [ "$(git hash-object "$repo_root/validation/fixtures/20261022182439_atlas_work_item_prerequisites_v1.sql")" != 766ab2b69c53796ca6aa892d57a1188fab799bc8 ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-access03c-pre1-local-row-integrity.py")" != a6dbf950b689505babe33811f421add9db2a742d ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-work-prerequisite-signed-http.py")" != eb3bbfb45848a7fca90cc503e153f1451d8d7471 ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-c1-signed-http.py")" != 1b82e698705e473280f1fc55b0e762bce243effb ] ||
     [ -n "${NOEL_CORE_DATABASE_URL:-}${DATABASE_URL:-}${SUPABASE_DB_URL:-}${SUPABASE_ACCESS_TOKEN:-}${SUPABASE_SERVICE_ROLE_KEY:-}${SUPABASE_SECRET_KEY:-}" ]; then
    echo 'Refuse person-specific legacy Task trigger clone unless exact source, original signer, fictional C1 source and full-row proof.' >&2
    exit 2
  fi
  orphan_queue_retirement_proof=true
  signed_work_prerequisite_probe=true
fi

# Six-trigger retirement uses the EXISTING all-Atlas original-row fingerprint
# and genuinely signed owner/worker prerequisites, never a new validator.
if [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_atlas_historical_queue_progression_trigger_retirement_clone_only_v1[.]sql$ ]]; then
  if [ "$lane" != atlas ] || [ -z "$candidate_fixture" ] || [ -z "$candidate_validation" ] ||
     [ "$(git hash-object "$candidate_migration")" != a34107ba634c558af40fa437c29a013d6a7adc29 ] ||
     [ "$(git hash-object "$candidate_validation")" != 999201b8a73dfb04bbd680241a7fafab6028a218 ] ||
     [ "$(git hash-object "$candidate_fixture")" != 766ab2b69c53796ca6aa892d57a1188fab799bc8 ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-access03c-pre1-local-row-integrity.py")" != a6dbf950b689505babe33811f421add9db2a742d ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-work-prerequisite-signed-http.py")" != eb3bbfb45848a7fca90cc503e153f1451d8d7471 ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-c1-signed-http.py")" != 1b82e698705e473280f1fc55b0e762bce243effb ] ||
     [ -n "${NOEL_CORE_DATABASE_URL:-}${DATABASE_URL:-}${SUPABASE_DB_URL:-}${SUPABASE_ACCESS_TOKEN:-}${SUPABASE_SERVICE_ROLE_KEY:-}${SUPABASE_SECRET_KEY:-}" ]; then
    echo 'Refuse progression trigger retirement unless exact isolated SQL, postcondition, fixture and trusted signer are pinned.' >&2
    exit 2
  fi
  orphan_queue_retirement_proof=true
  signed_work_prerequisite_probe=true
fi

# TEST ONLY: source-exact retirement of obsolete historical unfinished rows.
# This is DML on a disposable schema clone ONLY; no production credentials.
# Use the original signed C1 fixture/proof, plus an exact scoped 97-row
# synthetic queue fixture. No arbitrary data/role/source admission.
if [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_atlas_obsolete_2026_unfinished_retirement_clone_only_v1[.]sql$ || "$(basename "$candidate_migration")" == "20261121184327_atlas_obsolete_2026_unfinished_retirement_v1.sql" ]]; then
  if [ "$lane" != atlas ] || [ -z "$candidate_fixture" ] || [ -z "$candidate_validation" ] ||
     [ "$(git hash-object "$candidate_migration")" != 55f7f92430cea0beeef79f9c4705a8a7f2afe9a0 ] ||
     [ "$(git hash-object "$candidate_fixture")" != d06aa20d0c0694160cb32126abf3ffa49b2d3822 ] ||
     [ "$(git hash-object "$candidate_validation")" != 722d802f517b99e34fbe284e2e20b71daa99c6a6 ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-obsolete-queue-retirement-row-change.py")" != bed62188f2e6ab3d8540c317e562c631b0f5bd0f ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-access03c-pre1-local-row-integrity.py")" != a6dbf950b689505babe33811f421add9db2a742d ] ||
     [ "$(git hash-object "$repo_root/validation/fixtures/20261022182439_atlas_work_item_prerequisites_v1.sql")" != 766ab2b69c53796ca6aa892d57a1188fab799bc8 ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-work-prerequisite-signed-http.py")" != eb3bbfb45848a7fca90cc503e153f1451d8d7471 ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-c1-signed-http.py")" != 1b82e698705e473280f1fc55b0e762bce243effb ] ||
     [ -n "${NOEL_CORE_DATABASE_URL:-}${DATABASE_URL:-}${SUPABASE_DB_URL:-}${SUPABASE_ACCESS_TOKEN:-}${SUPABASE_SERVICE_ROLE_KEY:-}${SUPABASE_SECRET_KEY:-}" ]; then
    echo 'Refuse obsolete unfinished queue DML clone without pinned candidate, data fixture, trusted all-row and signed tests.' >&2
    exit 2
  fi
  obsolete_unfinished_retirement_proof=true
  signed_work_prerequisite_probe=true
fi

# TEST ONLY: source-positive prerequisite-safe V2 of the same exact obsolete queue.
# This is DML on a disposable schema clone ONLY; no production credentials.
# Use the original signed C1 fixture/proof, plus an exact scoped 97-row
# synthetic queue fixture. No arbitrary data/role/source admission.
if [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_atlas_obsolete_2026_unfinished_retirement_prereq_guard_clone_only_v2[.]sql$ || "$(basename "$candidate_migration")" == "20261121194446_atlas_obsolete_2026_unfinished_retirement_prereq_guard_v2.sql" ]]; then
  if [ "$lane" != atlas ] || [ -z "$candidate_fixture" ] || [ -z "$candidate_validation" ] ||
     [ "$(git hash-object "$candidate_migration")" != 7d8d56797f553618b1b6fff73feddf464f394878 ] ||
     [ "$(git hash-object "$candidate_fixture")" != 26ec0ece68dccb5d9d966a20ecf30dcbf2fc7f32 ] ||
     [ "$(git hash-object "$candidate_validation")" != 1a539dae9781ca6524abbbfd3f45ce96951e4141 ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-obsolete-queue-retirement-row-change.py")" != bed62188f2e6ab3d8540c317e562c631b0f5bd0f ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-access03c-pre1-local-row-integrity.py")" != a6dbf950b689505babe33811f421add9db2a742d ] ||
     [ "$(git hash-object "$repo_root/validation/fixtures/20261022182439_atlas_work_item_prerequisites_v1.sql")" != 766ab2b69c53796ca6aa892d57a1188fab799bc8 ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-work-prerequisite-signed-http.py")" != eb3bbfb45848a7fca90cc503e153f1451d8d7471 ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-c1-signed-http.py")" != 1b82e698705e473280f1fc55b0e762bce243effb ] ||
     [ -n "${NOEL_CORE_DATABASE_URL:-}${DATABASE_URL:-}${SUPABASE_DB_URL:-}${SUPABASE_ACCESS_TOKEN:-}${SUPABASE_SERVICE_ROLE_KEY:-}${SUPABASE_SECRET_KEY:-}" ]; then
    echo 'Refuse obsolete unfinished queue DML clone without pinned candidate, data fixture, trusted all-row and signed tests.' >&2
    exit 2
  fi
  obsolete_unfinished_retirement_proof=true
  signed_work_prerequisite_probe=true
fi

# TEST ONLY: source-positive INTERNAL/EXTERNAL prerequisite-chain V3.
# This is DML on a disposable schema clone ONLY; no production credentials.
# Use the original signed C1 fixture/proof, plus an exact scoped 97-row
# synthetic queue fixture. No arbitrary data/role/source admission.
if [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_atlas_obsolete_2026_unfinished_retirement_prereq_chain_clone_only_v3[.]sql$ || "$(basename "$candidate_migration")" == "20261121204646_atlas_obsolete_2026_unfinished_retirement_prereq_chain_v3.sql" ]]; then
  if [ "$lane" != atlas ] || [ -z "$candidate_fixture" ] || [ -z "$candidate_validation" ] ||
     [ "$(git hash-object "$candidate_migration")" != 12bc33affcd9a57eba4d19e332a010588f2b22cb ] ||
     [ "$(git hash-object "$candidate_fixture")" != 8e4ed1f4e10b178bdd9afdf25a5b42445e22f1d0 ] ||
     [ "$(git hash-object "$candidate_validation")" != 1a96988eef4bffd515e03be9d5c918ed08641faf ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-obsolete-queue-retirement-row-change.py")" != bed62188f2e6ab3d8540c317e562c631b0f5bd0f ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-access03c-pre1-local-row-integrity.py")" != a6dbf950b689505babe33811f421add9db2a742d ] ||
     [ "$(git hash-object "$repo_root/validation/fixtures/20261022182439_atlas_work_item_prerequisites_v1.sql")" != 766ab2b69c53796ca6aa892d57a1188fab799bc8 ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-work-prerequisite-signed-http.py")" != eb3bbfb45848a7fca90cc503e153f1451d8d7471 ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-c1-signed-http.py")" != 1b82e698705e473280f1fc55b0e762bce243effb ] ||
     [ -n "${NOEL_CORE_DATABASE_URL:-}${DATABASE_URL:-}${SUPABASE_DB_URL:-}${SUPABASE_ACCESS_TOKEN:-}${SUPABASE_SERVICE_ROLE_KEY:-}${SUPABASE_SECRET_KEY:-}" ]; then
    echo 'Refuse obsolete unfinished queue DML clone without pinned candidate, data fixture, trusted all-row and signed tests.' >&2
    exit 2
  fi
  obsolete_unfinished_retirement_proof=true
  signed_work_prerequisite_probe=true
fi

# Held Package B: remove only five exact live queue table dependencies.
# Existing all-row fingerprints and genuine signed Work regressions remain mandatory.
if [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_atlas_legacy_queue_live_consumer_decoupling_clone_only_v1[.]sql$ || "$(basename "$candidate_migration")" == "20261121211411_atlas_legacy_queue_five_live_consumer_decoupling_v1.sql" ]]; then
  if [ "$lane" != atlas ] || [ -z "$candidate_fixture" ] || [ -z "$candidate_validation" ] ||
     [ "$(git hash-object "$candidate_migration")" != d62d42837f4a36e7ba0ded4bf4b8c29f948488fa ] ||
     [ "$(git hash-object "$candidate_validation")" != 7d3b3ff7c7951405b823b3a2a25f3ef4c087832c ] ||
     [ "$(git hash-object "$candidate_fixture")" != 766ab2b69c53796ca6aa892d57a1188fab799bc8 ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-access03c-pre1-local-row-integrity.py")" != a6dbf950b689505babe33811f421add9db2a742d ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-work-prerequisite-signed-http.py")" != eb3bbfb45848a7fca90cc503e153f1451d8d7471 ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-c1-signed-http.py")" != 1b82e698705e473280f1fc55b0e762bce243effb ] ||
     [ -n "${NOEL_CORE_DATABASE_URL:-}${DATABASE_URL:-}${SUPABASE_DB_URL:-}${SUPABASE_ACCESS_TOKEN:-}${SUPABASE_SERVICE_ROLE_KEY:-}${SUPABASE_SECRET_KEY:-}" ]; then
    echo 'Refuse historical queue live consumer cutover without exact immutable source, fixture, and signed actor proof.' >&2
    exit 2
  fi
  orphan_queue_retirement_proof=true
  signed_work_prerequisite_probe=true
fi

# Exact owner-admitted immutable package; never infer proof from a filename.
if [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_shared_private_course_working_loop_clone_only_v1[.]sql$ ]]; then
  if [ "$lane" != shared ] || [ -n "$candidate_fixture" ] || [ -z "$candidate_validation" ] ||
     [ "$(git hash-object "$candidate_migration")" != 33aa73e850a22eeecabcb456dc67523c7d351370 ] ||
     [ "$(git hash-object "$candidate_validation")" != 43820e70118372c2974a747c4b86a149107e895d ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-private-course-working-loop-signed-http.py")" != 5ee0d666be7bddacb91a4a362e1cb24823c4f5f8 ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-c1-signed-http.py")" != 1b82e698705e473280f1fc55b0e762bce243effb ] ||
     [ -n "${NOEL_CORE_DATABASE_URL:-}${DATABASE_URL:-}${SUPABASE_DB_URL:-}${SUPABASE_ACCESS_TOKEN:-}${SUPABASE_SERVICE_ROLE_KEY:-}${SUPABASE_SECRET_KEY:-}" ]; then
    echo 'Refuse private Course proof without exact isolated package and signed harness.' >&2; exit 2
  fi
  signed_private_course_working_loop_probe=true
fi

# HELD signed runtime login: same protected local clone and native fixtures.
# SQL and ACL postconditions are identical to the earlier successful clone.
# Exact held application proof: same native fixture, no role recreation.
if [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_shared_moonwell_application_signed_clone_only_v1[.]sql$ ]]; then
  app_dir="$repo_root/candidate/candidates/shared-listening-delivery-artifact-v1/moonwell-application-proof"
  native_dir="$repo_root/candidates/shared-listening-delivery-artifact-v1"
  if [ "$lane" != shared ] || [ -n "$candidate_fixture" ] || [ -z "$candidate_validation" ] ||
     [ -n "${NOEL_CORE_DATABASE_URL:-}${DATABASE_URL:-}${SUPABASE_DB_URL:-}${SUPABASE_ACCESS_TOKEN:-}${SUPABASE_SERVICE_ROLE_KEY:-}${SUPABASE_SECRET_KEY:-}" ] ||
     [ "$(git -C "$repo_root/candidate" rev-parse HEAD)" != 420ded1cfbe5b9a5fa218fddb590068bd12674cf ] ||
     [ "$(git hash-object "$candidate_migration")" != 1ca3f91bd69efb065ff8b38a3fa52fbcf30130f6 ] ||
     [ "$(git hash-object "$candidate_validation")" != 341d8b255033407dd87a9fe0b05d46e0d105caa8 ] ||
     [ "$(git hash-object "$native_dir/verify_private_callback_runtime_signed.py")" != 944c6d2bef403abf899f92ce3fa8343bb3860c11 ] ||
     [ "$(git hash-object "$native_dir/verify_private_callback_executor_signed.py")" != 2431a312b1002bc05241bafad1c81da002dfa7df ] ||
     [ "$(git hash-object "$native_dir/verify_generated_listening_storage_signed.py")" != e7d3f38887ea1419940bf371f1dbb8aea7b16455 ] ||
     [ "$(git hash-object "$app_dir/clone_only.sql")" != 1ca3f91bd69efb065ff8b38a3fa52fbcf30130f6 ] ||
     [ "$(git hash-object "$app_dir/verify_private_callback_application_signed.py")" != 87686a932ce804a12357f1b3e7fffdc17ed46b3d ] ||
     [ "$(git hash-object "$app_dir/source/native_listening_source_evidence.py")" != af71252767796172d282ef00ea093e835bdbfc18 ] ||
     [ "$(git hash-object "$app_dir/source/private_native_callback_host.py")" != 586c6f6cd1df098bdd8e8e48a8baaf354b23d707 ] ||
     [ "$(git hash-object "$app_dir/source/private_native_callback_executor.py")" != 8965b7aaedcd7ecf8b21d735b4d6e3acd0f8b7ca ] ||
     [ "$(git hash-object "$app_dir/source/private_native_callback_transaction.py")" != a8bf3b4aa8175b97243c1c11342989b85c205ad7 ] ||
     [ "$(git hash-object "$app_dir/source/requirements-private-callback.lock")" != f67223728d8d87f2c38d9890725b46594dcd5e57 ]; then
    echo 'Refuse unpinned Moonwell application proof or noncanonical native fixture.' >&2
    exit 2
  fi
  # Copy only pinned candidate test inputs alongside the existing native fixture.
  # Candidate remains a held snapshot; no new canonical application implementation.
  app_runtime="$runtime_dir/moonwell-proof"
  mkdir -p "$app_runtime/moonwell-application-proof/source"
  cp "$native_dir/verify_private_callback_runtime_signed.py" "$native_dir/verify_private_callback_executor_signed.py" \
     "$native_dir/verify_generated_listening_storage_signed.py" "$app_runtime/"
  cp "$app_dir/verify_private_callback_application_signed.py" "$app_runtime/moonwell-application-proof/"
  cp "$app_dir/source/"{native_listening_source_evidence.py,private_native_callback_host.py,private_native_callback_executor.py,private_native_callback_transaction.py,requirements-private-callback.lock} "$app_runtime/moonwell-application-proof/source/"
  python3 -m venv "$runtime_dir/moonwell-venv"
  app_python="$runtime_dir/moonwell-venv/bin/python"
  "$app_python" -m pip install --require-hashes --only-binary=:all: -r "$app_runtime/moonwell-application-proof/source/requirements-private-callback.lock"
  "$app_python" -m py_compile "$app_runtime/moonwell-application-proof/"*.py "$app_runtime/moonwell-application-proof/source/"*.py
  signed_moonwell_application_probe=true
  signed_private_callback_runtime_probe=true
fi

# Exact generated migration plus previously isolated-tested application code.
# All candidate code is pinned, only disposable localhost credentials are used.
if [ "$(basename "$candidate_migration")" = "20261210221106_shared_transcript_outbound_worker_v1.sql" ]; then
  numbered_held="$repo_root/outbound-proof/candidates/shared-transcript-outbound-worker-v1"
  numbered_native="$repo_root/outbound-proof/candidates/shared-listening-delivery-artifact-v1"
  if [ "$lane" != shared ] || \
     [ "$version" != 20261210221106 ] || \
     [ -n "$candidate_fixture" ] || \
     [ -z "$candidate_validation" ] || \
     [ -n "${NOEL_CORE_DATABASE_URL:-}${DATABASE_URL:-}${SUPABASE_DB_URL:-}${SUPABASE_ACCESS_TOKEN:-}${SUPABASE_SERVICE_ROLE_KEY:-}${SUPABASE_SECRET_KEY:-}" ] || \
     [ "$(git -C "$repo_root/candidate" rev-parse HEAD)" != aee4ade1025b1528cbd6a1141b5bbf7754199614 ] || \
     [ "$(git -C "$repo_root/outbound-proof" rev-parse HEAD)" != 299de22df6ae4a713c5f89d9cc93f865d83c583c ] || \
     [ "$(git hash-object "$candidate_migration")" != 3d80118077933fcd5d4e3a34a13c61dcaaa3c732 ] || \
     [ "$(git hash-object "$candidate_validation")" != 8042a323cc17588e1837f2f65eb7bd1ece0aace5 ] || \
     [ "$(git hash-object "$numbered_held/canonical_outbound_worker_candidate.sql")" != 3d80118077933fcd5d4e3a34a13c61dcaaa3c732 ] || \
     [ "$(git hash-object "$numbered_held/canonical_outbound_worker_postconditions.sql")" != 8042a323cc17588e1837f2f65eb7bd1ece0aace5 ] || \
     [ "$(git hash-object "$numbered_held/verify_canonical_outbound_worker_package.py")" != 2379fb638cbd7f818a7aa114338d0bb90e3099a4 ] || \
     [ "$(git hash-object "$numbered_held/verify_managed_completion_signed.py")" != 4fa19b2c84d3b944f2e9410199315839e932e42a ] || \
     [ "$(git hash-object "$numbered_held/verify_worker_login.py")" != de15e41cbf69b7c424997f61cd6408a917ba8220 ] || \
     [ "$(git hash-object "$numbered_held/application-proof/source-pins.json")" != 389151638b34ce87a26b34ae24ea3cd87491876d ] || \
     [ "$(git hash-object "$numbered_held/application-proof/verify_source_pins.py")" != 6b7a032d7e5266dd904fe9258a8a6766a7d3d068 ] || \
     [ "$(git hash-object "$numbered_held/application-proof/verify_selected_application.py")" != 4e9c183c58c070d786c9666bcc82197af673dbe3 ] || \
     [ "$(git hash-object "$numbered_held/application-proof/verify_private_callback_application_signed.py")" != 87686a932ce804a12357f1b3e7fffdc17ed46b3d ] || \
     [ "$(git hash-object "$numbered_held/application-proof/source/native_listening_source_evidence.py")" != a9b7d149c61d0dc5275cf33fc310493063d7fce6 ] || \
     [ "$(git hash-object "$numbered_held/application-proof/source/outbound_job_transport.py")" != be56074241b475fb388b7c41f705b0acd8a93db9 ] || \
     [ "$(git hash-object "$numbered_held/application-proof/source/outbound_worker.py")" != 7fc4210112d4866fd4ca9d6e2b8927759b72af0e ] || \
     [ "$(git hash-object "$numbered_held/application-proof/source/private_native_callback_executor.py")" != 07fed6d6cd996cc9070d93216a4da61573fe010c ] || \
     [ "$(git hash-object "$numbered_held/application-proof/source/private_native_callback_host.py")" != 586c6f6cd1df098bdd8e8e48a8baaf354b23d707 ] || \
     [ "$(git hash-object "$numbered_held/application-proof/source/private_native_callback_transaction.py")" != a8bf3b4aa8175b97243c1c11342989b85c205ad7 ] || \
     [ "$(git hash-object "$numbered_held/application-proof/source/requirements-private-callback.lock")" != f67223728d8d87f2c38d9890725b46594dcd5e57 ] || \
     [ "$(git hash-object "$repo_root/candidates/shared-listening-delivery-artifact-v1/verify_private_callback_runtime_signed.py")" != 944c6d2bef403abf899f92ce3fa8343bb3860c11 ] || \
     [ "$(git hash-object "$numbered_native/verify_private_callback_runtime_signed.py")" != 944c6d2bef403abf899f92ce3fa8343bb3860c11 ] || \
     [ "$(git hash-object "$repo_root/candidates/shared-listening-delivery-artifact-v1/verify_private_callback_executor_signed.py")" != 2431a312b1002bc05241bafad1c81da002dfa7df ] || \
     [ "$(git hash-object "$numbered_native/verify_private_callback_executor_signed.py")" != 2431a312b1002bc05241bafad1c81da002dfa7df ] || \
     [ "$(git hash-object "$repo_root/candidates/shared-listening-delivery-artifact-v1/verify_generated_listening_storage_signed.py")" != e7d3f38887ea1419940bf371f1dbb8aea7b16455 ] || \
     [ "$(git hash-object "$numbered_native/verify_generated_listening_storage_signed.py")" != e7d3f38887ea1419940bf371f1dbb8aea7b16455 ]; then
    echo 'Refuse unpinned numbered outbound application proof or nonlocal credentials.' >&2
    exit 2
  fi
  python3 "$numbered_held/verify_canonical_outbound_worker_package.py"
  python3 "$numbered_held/application-proof/verify_source_pins.py"
  python3 -m venv "$runtime_dir/numbered-outbound-venv"
  numbered_outbound_python="$runtime_dir/numbered-outbound-venv/bin/python"
  "$numbered_outbound_python" -m pip install --require-hashes --only-binary=:all: -r "$numbered_held/application-proof/source/requirements-private-callback.lock"
  "$numbered_outbound_python" -m py_compile "$numbered_held/application-proof/verify_selected_application.py" "$numbered_held/verify_worker_login.py" "$numbered_held/verify_managed_completion_signed.py"
  signed_numbered_outbound_application_probe=true
  signed_private_callback_runtime_probe=true
fi

# Exact held outbound completion proof; only the existing protected local clone.
if [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_shared_outbound_worker_managed_completion_signed_clone_only_v1[.]sql$ ]] ||
   [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_shared_outbound_worker_authenticated_acquisition_signed_clone_only_v1[.]sql$ ]]; then
  managed_dir="$repo_root/candidate/candidates/shared-transcript-outbound-worker-v1"
  managed_native_dir="$repo_root/candidate/candidates/shared-listening-delivery-artifact-v1"
  managed_signed_proof="$managed_dir/verify_managed_completion_signed.py"
  if [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_shared_outbound_worker_authenticated_acquisition_signed_clone_only_v1[.]sql$ ]]; then
    managed_candidate=9a39d1539ce8643798396b32f81e391497bc38e9
    managed_helper_pin=4fa19b2c84d3b944f2e9410199315839e932e42a
    managed_signed_proof="$managed_dir/verify_worker_login.py"
    if [ "$(git hash-object "$managed_signed_proof")" != 8a0db3259ab0d4fb7e0f5c82a191b961029e3090 ]; then
      echo 'Refuse unpinned authenticated worker proof.' >&2
      exit 2
    fi
    signed_worker_acquisition_probe=true
  else
    managed_candidate=1164761d4a995377c2344be516ae547f7856da81
    managed_helper_pin=75b23fa3dcd94101d213a5eb15b21867ea0cdf05
  fi
  if [ "$lane" != shared ] || [ -n "$candidate_fixture" ] || [ -z "$candidate_validation" ] ||
     [ -n "${NOEL_CORE_DATABASE_URL:-}${DATABASE_URL:-}${SUPABASE_DB_URL:-}${SUPABASE_ACCESS_TOKEN:-}${SUPABASE_SERVICE_ROLE_KEY:-}${SUPABASE_SECRET_KEY:-}" ] ||
     [ "$(git -C "$repo_root/candidate" rev-parse HEAD)" != "$managed_candidate" ] ||
     [ "$(git hash-object "$candidate_migration")" != 3d80118077933fcd5d4e3a34a13c61dcaaa3c732 ] ||
     [ "$(git hash-object "$candidate_validation")" != 8042a323cc17588e1837f2f65eb7bd1ece0aace5 ] ||
     [ "$(git hash-object "$managed_dir/canonical_outbound_worker_candidate.sql")" != 3d80118077933fcd5d4e3a34a13c61dcaaa3c732 ] ||
     [ "$(git hash-object "$managed_dir/canonical_outbound_worker_postconditions.sql")" != 8042a323cc17588e1837f2f65eb7bd1ece0aace5 ] ||
     [ "$(git hash-object "$managed_dir/verify_canonical_outbound_worker_package.py")" != 2379fb638cbd7f818a7aa114338d0bb90e3099a4 ] ||
     [ "$(git hash-object "$managed_dir/verify_managed_completion_signed.py")" != "$managed_helper_pin" ] ||
     [ "$(git hash-object "$managed_native_dir/verify_private_callback_runtime_signed.py")" != 944c6d2bef403abf899f92ce3fa8343bb3860c11 ] ||
     [ "$(git hash-object "$repo_root/candidates/shared-listening-delivery-artifact-v1/verify_private_callback_runtime_signed.py")" != 944c6d2bef403abf899f92ce3fa8343bb3860c11 ] ||
     [ "$(git hash-object "$managed_native_dir/verify_private_callback_executor_signed.py")" != 2431a312b1002bc05241bafad1c81da002dfa7df ] ||
     [ "$(git hash-object "$repo_root/candidates/shared-listening-delivery-artifact-v1/verify_private_callback_executor_signed.py")" != 2431a312b1002bc05241bafad1c81da002dfa7df ] ||
     [ "$(git hash-object "$managed_native_dir/verify_generated_listening_storage_signed.py")" != e7d3f38887ea1419940bf371f1dbb8aea7b16455 ] ||
     [ "$(git hash-object "$repo_root/candidates/shared-listening-delivery-artifact-v1/verify_generated_listening_storage_signed.py")" != e7d3f38887ea1419940bf371f1dbb8aea7b16455 ]; then
    echo 'Refuse unpinned or nonlocal held managed completion proof.' >&2
    exit 2
  fi
  python3 "$managed_dir/verify_canonical_outbound_worker_package.py"
  python3 -m py_compile "$managed_signed_proof"
  signed_managed_completion_probe=true
  signed_private_callback_runtime_probe=true
fi

if [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_shared_private_callback_runtime_signed_login_clone_only_v1[.]sql$ ]] || [ "$(basename "$candidate_migration")" = "20261203001156_shared_private_callback_runtime_login_v1.sql" ]; then
  native_dir="$repo_root/candidates/shared-listening-delivery-artifact-v1"
  runtime_signed_proof="$native_dir/verify_private_callback_runtime_signed.py"
  if [ "$lane" != shared ] || [ -n "$candidate_fixture" ] || [ -z "$candidate_validation" ] ||
     [ -n "${NOEL_CORE_DATABASE_URL:-}${DATABASE_URL:-}${SUPABASE_DB_URL:-}${SUPABASE_ACCESS_TOKEN:-}${SUPABASE_SERVICE_ROLE_KEY:-}${SUPABASE_SECRET_KEY:-}" ] ||
     [ "$(git hash-object "$candidate_migration")" != e57786e357c82354e78d178fb7e680cc70308f59 ] ||
     [ "$(git hash-object "$candidate_validation")" != 341d8b255033407dd87a9fe0b05d46e0d105caa8 ] ||
     [ "$(git hash-object "$native_dir/verify_generated_listening_storage_signed.py")" != e7d3f38887ea1419940bf371f1dbb8aea7b16455 ] ||
     [ "$(git hash-object "$native_dir/verify_private_callback_executor_signed.py")" != 2431a312b1002bc05241bafad1c81da002dfa7df ] ||
     [ "$(git hash-object "$runtime_signed_proof")" != 944c6d2bef403abf899f92ce3fa8343bb3860c11 ]; then
    echo 'Refuse unpinned genuine runtime login or noncanonical signed proof.' >&2
    exit 2
  fi
  python3 -m py_compile "$runtime_signed_proof"
  signed_private_callback_runtime_probe=true
fi

# HELD fixed private callback executor: immutable reviewed two-wrapper
# candidate, original local signed source, no new runner or credential source.
if [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_shared_private_listening_callback_executor_clone_only_v1[.]sql$ ]]; then
  native_dir="$repo_root/candidates/shared-listening-delivery-artifact-v1"
  private_callback_signed_proof="$native_dir/verify_private_callback_executor_signed.py"
  native_signed_helper="$native_dir/verify_generated_listening_storage_signed.py"
  if [ "$lane" != shared ] || [ -n "$candidate_fixture" ] || [ -z "$candidate_validation" ] ||
     [ -n "${NOEL_CORE_DATABASE_URL:-}${DATABASE_URL:-}${SUPABASE_DB_URL:-}${SUPABASE_ACCESS_TOKEN:-}${SUPABASE_SERVICE_ROLE_KEY:-}${SUPABASE_SECRET_KEY:-}" ] ||
     [ "$(git hash-object "$candidate_migration")" != b5aa4105e9816d194f740ac365113263f67d8086 ] ||
     [ "$(git hash-object "$candidate_validation")" != a749d7ef221ad82fd19a76e1f565612037c997fb ] ||
     [ "$(git hash-object "$native_signed_helper")" != e7d3f38887ea1419940bf371f1dbb8aea7b16455 ] ||
     [ "$(git hash-object "$private_callback_signed_proof")" != 2431a312b1002bc05241bafad1c81da002dfa7df ]; then
    echo 'Refuse unpinned private callback role or noncanonical GoTrue proof.' >&2
    exit 2
  fi
  python3 -m py_compile "$private_callback_signed_proof"
  signed_private_callback_executor_probe=true
fi

# HELD fixed private MP3 profile: exact source-pinned owner-signed GoTrue
# proof on the ORIGINAL production-schema disposable clone and harness.
# This is not a migration or live media-admission authorization.
if [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_shared_native_private_mp3_profile_clone_only_v1[.]sql$ ]]; then
  profile_dir="$repo_root/candidates/shared-listening-delivery-artifact-v1"
  profile_signed_proof="$profile_dir/verify_private_mp3_profile_signed.py"
  native_signed_helper="$profile_dir/verify_generated_listening_storage_signed.py"
  if [ "$lane" != shared ] || [ -n "$candidate_fixture" ] || [ -z "$candidate_validation" ] ||
     [ -n "${NOEL_CORE_DATABASE_URL:-}${DATABASE_URL:-}${SUPABASE_DB_URL:-}${SUPABASE_ACCESS_TOKEN:-}${SUPABASE_SERVICE_ROLE_KEY:-}${SUPABASE_SECRET_KEY:-}" ] ||
     [ "$(git hash-object "$candidate_migration")" != 861a34074818d33ff2f260bfbecfb1fe9738a7dd ] ||
     [ "$(git hash-object "$candidate_validation")" != 724c57e6b3cc224351480d636a417e9408a2798d ] ||
     [ "$(git hash-object "$native_signed_helper")" != e7d3f38887ea1419940bf371f1dbb8aea7b16455 ] ||
     [ "$(git hash-object "$profile_signed_proof")" != fbb3632c5ce4dc22c31ffd2a2938ee570c14ba2d ]; then
    echo 'Refuse unpinned native private MP3 signed source/clone candidate.' >&2; exit 2
  fi
  python3 -m py_compile "$profile_signed_proof"
  signed_private_mp3_profile_probe=true
fi

if [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_shared_titus_institution_foundation_clone_only_v1[.]sql$ ]]; then
  foundation="$repo_root/candidate/candidates/shared-titus-institution-delivery-rights-v1"
  if [ "$lane" != shared ] ||
     [ "$(git hash-object "$candidate_migration")" != a2bb2bb0d694f09858f0e4ec27437ba2abaa9139 ] ||
     [ "${candidate_validation:-}" != "$foundation/postconditions.sql" ] ||
     [ -n "${candidate_fixture:-}" ] ||
     [ "$(git -C "$repo_root/candidate" rev-parse HEAD)" != 0f608e824199cce9f02f324d883b194fa9b37684 ] ||
     [ "$(git hash-object "$foundation/ledger_correspondence.sql")" != 1539c9c88ab02adce39dcf702a7bdda8ab043a7c ] ||
     [ "$(git hash-object "$foundation/candidate.sql")" != ae82efb2b34b382fcfb1f42d995cdd404c495ad1 ] ||
     [ "$(git hash-object "$foundation/receipt_discovery.sql")" != 048ea570782ad8d36b3d8f380eb2534101c9f335 ] ||
     [ "$(git hash-object "$foundation/offering_binding.sql")" != 102268602de91b1ce21596702fde0a61d079d770 ] ||
     [ "$(git hash-object "$foundation/offering_lifecycle.sql")" != edee197604a0ebd77a8b1960a7f1888c1fb35b90 ] ||
     [ "$(git hash-object "$foundation/postconditions.sql")" != b5bf3a3c1c7bc19343e938e511228574a54ba6d5 ] ||
     [ "$(git hash-object "$foundation/validate-titus-institution-signed-local.py")" != 3a67df3c533bd7d4c6c3d6d7ff1720e7564d22e2 ] ||
     [ "$(git hash-object "$foundation/run_institution_scenario.mjs")" != 9b7bc0611b118f20cc26305d04ac4540bafcdae9 ] ||
     [ "$(git hash-object "$foundation/signed_institution_setup.mjs")" != 3c9d2af1aee30a0d428cae5eeb78bc6d389c14ed ] ||
     [ "$(git hash-object "$foundation/signed_rights_probe.mjs")" != 8aa046c83718bb9aea6d1bfadb9d27a5c8b4cc38 ] ||
     [ "$(git hash-object "$repo_root/candidate/scripts/validate-atlas-c1-signed-http.py")" != 1b82e698705e473280f1fc55b0e762bce243effb ] ||
     [ -n "${NOEL_CORE_DATABASE_URL:-}${DATABASE_URL:-}${SUPABASE_DB_URL:-}${SUPABASE_ACCESS_TOKEN:-}${SUPABASE_SERVICE_ROLE_KEY:-}${SUPABASE_SECRET_KEY:-}" ]; then
    echo 'Refuse institutional foundation proof without exact isolated inputs.' >&2
    exit 2
  fi
  signed_titus_institution_foundation=true
fi

if [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_shared_titus_institutional_classroom_matrix_clone_only_v1[.]sql$ ]]; then
  matrix_source="$repo_root/candidate/candidates/shared-titus-institution-delivery-rights-v1"
  if [ "$lane" != shared ] ||
     [ "$(git hash-object "$candidate_migration")" != 7c7752a723decaf870ae56350f6fa8aa75aa39e7 ] ||
     [ "${candidate_validation:-}" != "$matrix_source/postconditions.sql" ] ||
     [ -n "${candidate_fixture:-}" ] ||
     [ "$(git -C "$repo_root/candidate" rev-parse HEAD)" != 4e0585e1db414365db3f4fd957548cb64acf2d9b ] ||
     [ "$(git hash-object "$matrix_source/validate-titus-institution-signed-local.py")" != fb101b49d921251a875661de8c585ad8adf47a0b ] ||
     [ "$(git hash-object "$matrix_source/run_institution_scenario.mjs")" != 262b0cf721c7a8ef4f4fac36d9f0e4392c200ad5 ] ||
     [ "$(git hash-object "$matrix_source/signed_participation_probe.mjs")" != 4eba52e0ce7ac4f6396247d60992013331bad9a7 ] ||
     [ "$(git hash-object "$matrix_source/signed_institution_setup.mjs")" != 3c9d2af1aee30a0d428cae5eeb78bc6d389c14ed ] ||
     [ "$(git hash-object "$matrix_source/signed_rights_probe.mjs")" != 8aa046c83718bb9aea6d1bfadb9d27a5c8b4cc38 ] ||
     [ "$(git hash-object "$matrix_source/ledger_correspondence.sql")" != 1539c9c88ab02adce39dcf702a7bdda8ab043a7c ] ||
     [ "$(git hash-object "$matrix_source/candidate.sql")" != ae82efb2b34b382fcfb1f42d995cdd404c495ad1 ] ||
     [ "$(git hash-object "$matrix_source/receipt_discovery.sql")" != 048ea570782ad8d36b3d8f380eb2534101c9f335 ] ||
     [ "$(git hash-object "$matrix_source/offering_binding.sql")" != 102268602de91b1ce21596702fde0a61d079d770 ] ||
     [ "$(git hash-object "$matrix_source/offering_lifecycle.sql")" != edee197604a0ebd77a8b1960a7f1888c1fb35b90 ] ||
     [ "$(git hash-object "$matrix_source/classroom_discovery.sql")" != 16c31a5674c5c54ebed87bf217e7858d8dd66c88 ] ||
     [ "$(git hash-object "$matrix_source/classroom_issuance.sql")" != 4a9648b0983b929e5123a7b3e56b6c5276f26c25 ] ||
     [ "$(git hash-object "$matrix_source/participation.sql")" != 670fdec6730f469580f7abef2fdbc9ecd4af1da6 ] ||
     [ "$(git hash-object "$matrix_source/postconditions.sql")" != b5bf3a3c1c7bc19343e938e511228574a54ba6d5 ] ||
     [ "$(git hash-object "$matrix_source/validate-titus-institution-signed-local.py")" != fb101b49d921251a875661de8c585ad8adf47a0b ] ||
     [ "$(git hash-object "$matrix_source/run_institution_scenario.mjs")" != 262b0cf721c7a8ef4f4fac36d9f0e4392c200ad5 ] ||
     [ "$(git hash-object "$matrix_source/signed_participation_probe.mjs")" != 4eba52e0ce7ac4f6396247d60992013331bad9a7 ] ||
     [ "$(git hash-object "$matrix_source/signed_institution_setup.mjs")" != 3c9d2af1aee30a0d428cae5eeb78bc6d389c14ed ] ||
     [ "$(git hash-object "$matrix_source/signed_rights_probe.mjs")" != 8aa046c83718bb9aea6d1bfadb9d27a5c8b4cc38 ] ||
     [ -z "$titus_institutional_classroom_matrix_root" ] ||
     [ "$(git hash-object "$titus_institutional_classroom_matrix_root/candidates/shared-titus-institution-delivery-rights-v1/run_institution_scenario.mjs")" != db8368b29966cc6d8251925b2522e8daa52de4a6 ] ||
     [ "$(git hash-object "$titus_institutional_classroom_matrix_root/candidates/shared-titus-institution-delivery-rights-v1/signed_participation_probe.mjs")" != 91809706fbe68d9b3c2ab2ac1de56077488a0ee8 ] ||
     [ "$(git hash-object "$titus_institutional_classroom_matrix_root/candidates/shared-titus-institution-delivery-rights-v1/validate-titus-institution-signed-local.py")" != fb101b49d921251a875661de8c585ad8adf47a0b ] ||
     [ -n "${NOEL_CORE_DATABASE_URL:-}${DATABASE_URL:-}${SUPABASE_DB_URL:-}${SUPABASE_ACCESS_TOKEN:-}${SUPABASE_SERVICE_ROLE_KEY:-}${SUPABASE_SECRET_KEY:-}" ]; then
    echo 'Refuse unpinned or privileged institutional classroom matrix proof.' >&2
    exit 2
  fi
  signed_titus_institutional_classroom_matrix=true
fi

candidate_migration_name="$(basename "$candidate_migration")"
if [[ "$candidate_migration_name" =~ ^[0-9]{14}_shared_titus_scheduled_offering_delivery(_subject_correspondence)?_clone_only_v1[.]sql$ ]]; then
  matrix_source="$repo_root/candidate/candidates/shared-titus-institution-delivery-rights-v…36735 tokens truncated…ccess01-event-choices.log" 2>&1
  test -s "$artifacts_dir/signed-access01-event-choices-summary.txt"
  grep -q '^PASS ACCESS-01' "$artifacts_dir/signed-access01-event-choices-summary.txt"
fi

if [ "$signed_venue_bed_probe" = true ]; then
  phase="signed local Flower/Venue Bed source, replay, withdrawal and revoked-session matrix"
  python3 "$repo_root/scripts/validate-atlas-venue-bed-signed-http.py" \
    --db-url "$database_url" \
    --output "$artifacts_dir/signed-venue-bed-summary.txt" \
    >"$artifacts_dir/signed-venue-bed.log" 2>&1
  test -s "$artifacts_dir/signed-venue-bed-summary.txt"
  grep -q '^PASS' "$artifacts_dir/signed-venue-bed-summary.txt"
fi

if [ "$signed_http_probe" = true ]; then
  phase="signed local HTTP API authorization matrix"
  python3 "$repo_root/scripts/validate-atlas-c1-signed-http.py" \
    --db-url "$database_url" \
    --output "$artifacts_dir/signed-http-summary.txt" \
    >"$artifacts_dir/signed-http.log" 2>&1
fi
if [ "$signed_date_http_probe" = true ]; then
  phase="signed local Ledger date evidence HTTP authorization matrix"
  python3 "$repo_root/scripts/validate-atlas-date-evidence-signed-http.py" \
    --db-url "$database_url" \
    --output "$artifacts_dir/signed-date-http-summary.txt" \
    >"$artifacts_dir/signed-date-http.log" 2>&1
fi
if [ "$signed_schedule_preflight_probe" = true ]; then
  phase="signed local source-scoped schedule preflight authorization matrix"
  python3 "$repo_root/scripts/validate-atlas-schedule-preflight-signed-http.py" \
    --db-url "$database_url" \
    --output "$artifacts_dir/signed-schedule-preflight-summary.txt" \
    >"$artifacts_dir/signed-schedule-preflight.log" 2>&1
fi
if [ "$signed_calendar_reader_probe" = true ]; then
  phase="signed local ONE Calendar source-read authority matrix"
  python3 "$repo_root/scripts/validate-atlas-one-calendar-signed-http.py" \
    --db-url "$database_url" \
    --output "$artifacts_dir/signed-one-calendar-summary.txt" \
    >"$artifacts_dir/signed-one-calendar.log" 2>&1
fi
if [ "$signed_event_writer_probe" = true ]; then
  phase="signed local canonical Event schedule writer and authority matrix"
  python3 "$repo_root/scripts/validate-atlas-one-event-schedule-writer-signed-http.py" \
    --db-url "$database_url" \
    --output "$artifacts_dir/signed-one-event-writer-summary.txt" \
    >"$artifacts_dir/signed-one-event-writer.log" 2>&1
fi

if [ "$signed_work_prerequisite_probe" = true ]; then
  phase="signed local prerequisite owner/worker authority, history and concurrent cycle proof"
  python3 "$repo_root/scripts/validate-atlas-work-prerequisite-signed-http.py" \
    --db-url "$database_url" \
    --output "$artifacts_dir/signed-work-prerequisite-summary.txt" \
    >"$artifacts_dir/signed-work-prerequisite.log" 2>&1
fi

if [ "$signed_person_mail_probe" = true ]; then
  phase="genuine signed local Person mailbox read, cutoff and revoke matrix"
  python3 "$repo_root/scripts/validate-atlas-person-mail-signed-http.py" \
    --db-url "$database_url" \
    --output "$artifacts_dir/signed-person-mail-summary.txt" \
    >"$artifacts_dir/signed-person-mail.log" 2>&1
  test -s "$artifacts_dir/signed-person-mail-summary.txt"
  grep -q '^PASS' "$artifacts_dir/signed-person-mail-summary.txt"
fi

if [ "$signed_unified_today_p0_probe" = true ]; then
  phase="signed local Event privacy and Company date authority matrix"
  python3 "$repo_root/scripts/validate-atlas-unified-today-p0-signed-http.py" \
    --db-url "$database_url" \
    --output "$artifacts_dir/signed-unified-today-p0-summary.txt" \
    >"$artifacts_dir/signed-unified-today-p0.log" 2>&1
  test -s "$artifacts_dir/signed-unified-today-p0-summary.txt"
  grep -q '^PASS' "$artifacts_dir/signed-unified-today-p0-summary.txt"
fi

if [ "$signed_work_self_assignment_probe" = true ]; then
  phase="signed native Ledger governor self-assignment and revocation matrix"
  python3 "$repo_root/scripts/validate-atlas-work-self-assignment-signed-http.py" \
    --db-url "$database_url" \
    --output "$artifacts_dir/signed-work-self-assignment-summary.txt" \
    >"$artifacts_dir/signed-work-self-assignment.log" 2>&1
  test -s "$artifacts_dir/signed-work-self-assignment-summary.txt"
  grep -q '^PASS' "$artifacts_dir/signed-work-self-assignment-summary.txt"
fi

if [ "$signed_native_intake_responsibility_probe" = true ]; then
  phase="signed exact native Ledger intake responsibility and Result matrix"
  python3 "$native_intake_proof" --db-url "$database_url" \
    --output "$artifacts_dir/signed-native-intake-responsibility-summary.txt" \
    >"$artifacts_dir/signed-native-intake-responsibility.log" 2>&1
  test -s "$artifacts_dir/signed-native-intake-responsibility-summary.txt"
  grep -q '^PASS native intake signed self-assignment' "$artifacts_dir/signed-native-intake-responsibility-summary.txt"
fi

if [ "$signed_native_work_journal_probe" = true ]; then
  phase="signed governor recording and actual-day Work journal"
  python3 "$native_work_journal_proof" --db-url "$database_url" \
    --output "$artifacts_dir/signed-native-work-journal-summary.txt" \
    >"$artifacts_dir/signed-native-work-journal.log" 2>&1
  test -s "$artifacts_dir/signed-native-work-journal-summary.txt"
  grep -q '^PASS signed governor recording' "$artifacts_dir/signed-native-work-journal-summary.txt"
fi

if [ "$signed_native_original_work_comments_probe" = true ]; then
  phase="genuine local signed W07 original Work comments and revocation"
  if [ "${W07_PROOF_SCOPE:-w07_signed_clone_test_only}" = "w07_shared_native_signed_clone_test_only" ]; then
    phase="genuine local three-Person shared original Work"
    python3 "$repo_root/candidates/atlas/atlas_native_original_work_comments_v1/native_self_participation/validate_signed_shared_work.py" \
      --db-url "$database_url" \
      --output "$artifacts_dir/signed-native-shared-work-summary.txt" \
      >"$artifacts_dir/signed-native-shared-work.log" 2>&1
    grep -q '^PASS three signed People' "$artifacts_dir/signed-native-shared-work-summary.txt"
  elif [ "${W07_PROOF_SCOPE:-w07_signed_clone_test_only}" = "w07_signed_clone_test_only" ]; then
    python3 "$repo_root/scripts/validate-atlas-native-original-work-comments-signed-http.py" \
      --db-url "$database_url" \
      --output "$artifacts_dir/signed-native-original-work-comments-summary.txt" \
      >"$artifacts_dir/signed-native-original-work-comments.log" 2>&1
    test -s "$artifacts_dir/signed-native-original-work-comments-summary.txt"
    grep -q '^PASS W07 signed local GoTrue' "$artifacts_dir/signed-native-original-work-comments-summary.txt"
  else
    echo "Unrecognized W07 proof scope; refuse." >&2; exit 2
  fi
fi

if [ "$signed_household_original_repair_probe" = true ]; then
  phase="signed original Household Work repair and native Person projection"
  python3 "$household_proof" --db-url "$database_url" \
    --output "$artifacts_dir/signed-household-original-repair-summary.txt" \
    >"$artifacts_dir/signed-household-original-repair.log" 2>&1
  test -s "$artifacts_dir/signed-household-original-repair-summary.txt"
  grep -q '^PASS signed original Household subject-pair seam:' "$artifacts_dir/signed-household-original-repair-summary.txt"
fi

if [ "$signed_household_lifecycle_probe" = true ]; then
  phase="signed complete Laundry lifecycle and native Person projection"
  python3 "$lifecycle_proof" --db-url "$database_url" \
    --output "$artifacts_dir/signed-household-lifecycle-summary.txt" \
    >"$artifacts_dir/signed-household-lifecycle.log" 2>&1
  test -s "$artifacts_dir/signed-household-lifecycle-summary.txt"
  grep -q '^PASS signed Laundry lifecycle:' "$artifacts_dir/signed-household-lifecycle-summary.txt"
fi

if [ "$signed_household_renewal_initial_probe" = true ]; then
  phase="signed initial Laundry renewal and preserved lifecycle"
  python3 "$renewal_initial_proof" --db-url "$database_url" \
    --output "$artifacts_dir/signed-household-renewal-initial-summary.txt" \
    >"$artifacts_dir/signed-household-renewal-initial.log" 2>&1
  test -s "$artifacts_dir/signed-household-renewal-initial-summary.txt"
  grep -q '^PASS signed Laundry renewal initial:' "$artifacts_dir/signed-household-renewal-initial-summary.txt"
fi

if [ "$signed_clean_renewal_initial_probe" = true ]; then
  phase="signed initial Laundry renewal and preserved lifecycle"
  python3 "$clean_initial_proof" --db-url "$database_url" \
    --output "$artifacts_dir/signed-clean-renewal-initial-summary.txt" \
    >"$artifacts_dir/signed-clean-renewal-initial.log" 2>&1
  test -s "$artifacts_dir/signed-clean-renewal-initial-summary.txt"
  grep -q '^PASS signed Laundry renewal initial:' "$artifacts_dir/signed-clean-renewal-initial-summary.txt"
fi

if [ "$signed_household_renewal_due_probe" = true ]; then
  phase="signed due Laundry renewal and historical conservation"
  python3 "$renewal_due_proof" --db-url "$database_url" \
    --output "$artifacts_dir/signed-household-renewal-due-summary.txt" \
    >"$artifacts_dir/signed-household-renewal-due.log" 2>&1
  test -s "$artifacts_dir/signed-household-renewal-due-summary.txt"
  grep -q '^PASS signed due renewal:' "$artifacts_dir/signed-household-renewal-due-summary.txt"
fi

if [ "$signed_clean_renewal_due_probe" = true ]; then
  phase="signed due Laundry renewal and historical conservation"
  python3 "$clean_due_proof" --db-url "$database_url" \
    --output "$artifacts_dir/signed-clean-renewal-due-summary.txt" \
    >"$artifacts_dir/signed-clean-renewal-due.log" 2>&1
  test -s "$artifacts_dir/signed-clean-renewal-due-summary.txt"
  grep -q '^PASS signed due renewal:' "$artifacts_dir/signed-clean-renewal-due-summary.txt"
fi

if [ "$signed_universal_original_work_probe" = true ]; then
  phase="signed original Bed3/Bed4, worker disclosure denial and Household Laundry Actual"
  python3 "$repo_root/scripts/validate-atlas-universal-original-work-signed-http.py" \
    --db-url "$database_url" \
    --output "$artifacts_dir/signed-universal-original-work-summary.txt" \
    >"$artifacts_dir/signed-universal-original-work.log" 2>&1
  test -s "$artifacts_dir/signed-universal-original-work-summary.txt"
  grep -q '^PASS' "$artifacts_dir/signed-universal-original-work-summary.txt"
  # Regression: original Event schedule authority must remain independent of
  # newly admitted Household and per-Bed Work. Reuse its existing signed
  # local C1 fixture/proof, never synthesize a second Event scheduler.
  phase="signed original Event source and schedule-writer regression"
  python3 "$repo_root/scripts/validate-atlas-one-event-schedule-writer-signed-http.py" \
    --db-url "$database_url" \
    --output "$artifacts_dir/signed-universal-original-work-event-regression.txt" \
    >"$artifacts_dir/signed-universal-original-work-event-regression.log" 2>&1
  test -s "$artifacts_dir/signed-universal-original-work-event-regression.txt"
  grep -q '^PASS' "$artifacts_dir/signed-universal-original-work-event-regression.txt"
fi

if [ "$signed_ledger_reciprocal_probe" = true ]; then
  phase="signed reciprocal Ledger roots, private intake and Person identity"
  python3 "$repo_root/scripts/validate-atlas-ledger-reciprocal-signed-http.py" \
    --db-url "$database_url" \
    --output "$artifacts_dir/signed-ledger-reciprocal-summary.txt" \
    >"$artifacts_dir/signed-ledger-reciprocal.log" 2>&1
  test -s "$artifacts_dir/signed-ledger-reciprocal-summary.txt"
  grep -q '^PASS' "$artifacts_dir/signed-ledger-reciprocal-summary.txt"
fi

if [ "$signed_ledger_disposition_v2_probe" = true ]; then
  phase="signed root, worker, outsider Ledger intake disposition v2"
  python3 "$repo_root/scripts/validate-atlas-ledger-intake-disposition-v2-signed-http.py" \
    --db-url "$database_url" \
    --output "$artifacts_dir/signed-ledger-disposition-v2-summary.txt" \
    >"$artifacts_dir/signed-ledger-disposition-v2.log" 2>&1
  test -s "$artifacts_dir/signed-ledger-disposition-v2-summary.txt"
  grep -q '^PASS' "$artifacts_dir/signed-ledger-disposition-v2-summary.txt"
fi

if [ "$signed_personal_task_progress_probe" = true ]; then
  phase="signed personal original progress, private paginated history and revocation"
  python3 "$repo_root/scripts/validate-atlas-personal-task-progress-signed-http.py" \
    --db-url "$database_url" \
    --output "$artifacts_dir/signed-personal-task-progress-summary.txt" \
    >"$artifacts_dir/signed-personal-task-progress.log" 2>&1
  test -s "$artifacts_dir/signed-personal-task-progress-summary.txt"
  grep -q '^PASS' "$artifacts_dir/signed-personal-task-progress-summary.txt"
fi

if [ "$signed_titus_object_title_probe" = true ]; then
  phase="signed local original title changes and sealed edition custody"
  psql "$database_url" -X -v ON_ERROR_STOP=1 -c "NOTIFY pgrst, 'reload schema'" >"$artifacts_dir/title-local-reload.log" 2>&1
  python3 "$repo_root/scripts/validate-titus-object-title-signed-http.py" \
    --db-url "$database_url" --output "$artifacts_dir/title-signed-receipt.txt" \
    >"$artifacts_dir/title-signed-local.log" 2>&1
  test "$(cat "$artifacts_dir/title-signed-receipt.txt")" = 'PASS independent local signed title proof'
fi

if [ "$signed_private_course_working_loop_probe" = true ]; then
  phase="independent signed private Course working loop and revocation"
  psql "$database_url" -X -v ON_ERROR_STOP=1 -c "NOTIFY pgrst, 'reload schema'" >"$artifacts_dir/private-course-reload.log" 2>&1
  python3 "$repo_root/scripts/validate-private-course-working-loop-signed-http.py" \
    --db-url "$database_url" --output "$artifacts_dir/private-course-signed-receipt.txt" \
    >"$artifacts_dir/private-course-signed-local.log" 2>&1
  test "$(cat "$artifacts_dir/private-course-signed-receipt.txt")" = 'PASS independent signed standing Course read and revocation proof'
fi

if [ "$signed_ordinary_native_work_probe" = true ]; then
  if [ "$ordinary_native_work_journey" = unscheduled ]; then
    phase="signed ordinary native Work original, lawful consent, allocation and unscheduled Result"
    [[ "$database_url" =~ ^postgresql://postgres:postgres@127[.]0[.]0[.]1:[0-9]+/postgres$ ]]
    psql "$database_url" -X -v ON_ERROR_STOP=1 -c "NOTIFY pgrst, 'reload schema'" \
      >"$artifacts_dir/ordinary-native-work-reload.log" 2>&1
    python3 "$ordinary_native_work_proof" --journey unscheduled --db-url "$database_url" \
      --output "$artifacts_dir/signed-unscheduled-ordinary-native-work-receipt.txt" \
      >"$artifacts_dir/signed-unscheduled-ordinary-native-work-local.log" 2>&1
    test "$(cat "$artifacts_dir/signed-unscheduled-ordinary-native-work-receipt.txt")" = 'PASS independent unscheduled ordinary original exact consent, allocation, same Result and counted carrier invariance; positive recipient placement not exercised or proven'
  else
    phase="signed ordinary native Work original, lawful consent, allocation, plan and Result"
    [[ "$database_url" =~ ^postgresql://postgres:postgres@127[.]0[.]0[.]1:[0-9]+/postgres$ ]]
    psql "$database_url" -X -v ON_ERROR_STOP=1 -c "NOTIFY pgrst, 'reload schema'" \
      >"$artifacts_dir/ordinary-native-work-reload.log" 2>&1
    python3 "$ordinary_native_work_proof" --db-url "$database_url" \
      --output "$artifacts_dir/signed-ordinary-native-work-receipt.txt" \
      >"$artifacts_dir/signed-ordinary-native-work-local.log" 2>&1
    test "$(cat "$artifacts_dir/signed-ordinary-native-work-receipt.txt")" = 'PASS newly authored native ordinary original exact consent, allocation, personal placement, same Result and counted carrier invariance'
  fi
fi

if [ "$signed_personal_connected_assignment_probe" = true ]; then
  phase="signed atomic Personal and Ledger self creation on exact originals"
  python3 "$personal_connected_assignment_proof" \
    --db-url "$database_url" \
    --output "$artifacts_dir/signed-compact-composer-creation-summary.txt" \
    >"$artifacts_dir/signed-compact-composer-creation.log" 2>&1
  test -s "$artifacts_dir/signed-compact-composer-creation-summary.txt"
  grep -q '^PASS' "$artifacts_dir/signed-compact-composer-creation-summary.txt"
fi

if [ "$signed_personal_optional_date_probe" = true ]; then
  phase="signed optional date on exact Personal originals"
  python3 "$personal_optional_date_proof" \
    --db-url "$database_url" \
    --output "$artifacts_dir/signed-personal-optional-date-summary.txt" \
    >"$artifacts_dir/signed-personal-optional-date.log" 2>&1
  test -s "$artifacts_dir/signed-personal-optional-date-summary.txt"
  grep -q '^PASS' "$artifacts_dir/signed-personal-optional-date-summary.txt"
fi

if [ "$signed_task_initial_details_probe" = true ]; then
  phase="signed initial details on exact Personal originals"
  python3 "$task_initial_details_proof" \
    --db-url "$database_url" \
    --output "$artifacts_dir/signed-task-initial-details-summary.txt" \
    >"$artifacts_dir/signed-task-initial-details.log" 2>&1
  test -s "$artifacts_dir/signed-task-initial-details-summary.txt"
  grep -q '^PASS' "$artifacts_dir/signed-task-initial-details-summary.txt"
fi

if [ "$signed_personal_task_amendment_probe" = true ]; then
  phase="signed personal task text/date amendment on disposable original"
  python3 "$repo_root/scripts/validate-atlas-personal-task-amendment-signed-http.py" \
    --db-url "$database_url" \
    --output "$artifacts_dir/signed-personal-task-amendment-summary.txt" \
    >"$artifacts_dir/signed-personal-task-amendment.log" 2>&1
  test -s "$artifacts_dir/signed-personal-task-amendment-summary.txt"
  grep -q '^PASS' "$artifacts_dir/signed-personal-task-amendment-summary.txt"
fi

if [ "$private_cumulative_planning_probe" = true ]; then
  phase="private cumulative Person planning evidence"
  [[ "$database_url" =~ ^postgresql://postgres:postgres@127[.]0[.]0[.]1:[0-9]+/postgres$ ]]
  test -z "$native_plan_transition_variant"
  psql "$database_url" -X -v ON_ERROR_STOP=1 -c "NOTIFY pgrst, 'reload schema'" \
    >"$artifacts_dir/private-cumulative-planning-reload.log" 2>&1
  python3 "$cumulative_proof" --db-url "$database_url" \
    --output "$artifacts_dir/private-cumulative-planning-receipt.txt" \
    >"$artifacts_dir/private-cumulative-planning-local.log" 2>&1
  test "$(cat "$artifacts_dir/private-cumulative-planning-receipt.txt")" = 'PASS private cumulative nominal evidence: two institutions, Household, exact exclusion, unknown duration, overlapping capacity math, no fit or placement authority, revoked session denial. Second-institution and Household plan rows are clone fixture evidence, not signed plan authoring or universal fit proof.'
fi

if [ -n "$private_capacity_variant" ]; then
  phase="private Person capacity calculation $private_capacity_variant parity"
  [[ "$database_url" =~ ^postgresql://postgres:postgres@127[.]0[.]0[.]1:[0-9]+/postgres$ ]]
  psql "$database_url" -X -v ON_ERROR_STOP=1 -c "NOTIFY pgrst, 'reload schema'" \
    >"$artifacts_dir/private-person-capacity-reload.log" 2>&1
  python3 "$private_capacity_proof" --variant "$private_capacity_variant" \
    --db-url "$database_url" --output "$artifacts_dir/private-person-capacity-receipt.txt" \
    --trace-output "$artifacts_dir/private-person-capacity-trace.json" \
    >"$artifacts_dir/private-person-capacity-local.log" 2>&1
  test "$(cat "$artifacts_dir/private-person-capacity-receipt.txt")" = 'PASS private cumulative nominal evidence: two institutions, Household, exact exclusion, unknown duration, overlapping capacity math, no fit or placement authority, revoked session denial. Second-institution and Household plan rows are clone fixture evidence, not signed plan authoring or universal fit proof.'
  test -s "$artifacts_dir/private-person-capacity-trace.json"
  python3 -m json.tool "$artifacts_dir/private-person-capacity-trace.json" >/dev/null
  sha256sum "$artifacts_dir/private-person-capacity-trace.json" >"$artifacts_dir/private-person-capacity-trace.sha256"
fi

if [ "$existing_person_capacity_lifecycle_probe" = true ]; then
  # No signed public read API acceptance; this is a local SQL-role lifecycle witness.
  phase="existing Person capacity lifecycle and guard diagnostics"
  [[ "$database_url" =~ ^postgresql://postgres:postgres@127[.]0[.]0[.]1:[0-9]+/postgres$ ]]
  psql "$database_url" -X -v ON_ERROR_STOP=1 -c "NOTIFY pgrst, 'reload schema'" \
    >"$artifacts_dir/existing-person-capacity-reload.log" 2>&1
  python3 "$capacity_dir/validate_existing_person_capacity_lifecycle.py" \
    --db-url "$database_url" --output "$artifacts_dir/existing-person-capacity-receipt.txt" \
    --trace-output "$artifacts_dir/existing-person-capacity-trace.json" \
    >"$artifacts_dir/existing-person-capacity-local.log" 2>&1
  grep -Fxq 'PASS existing Person capacity lifecycle under genuine local session claims and authenticated SQL role; no Work mutations' "$artifacts_dir/existing-person-capacity-receipt.txt"
  test -s "$artifacts_dir/existing-person-capacity-trace.json"
  python3 -m json.tool "$artifacts_dir/existing-person-capacity-trace.json" >/dev/null
  sha256sum "$artifacts_dir/existing-person-capacity-trace.json" >"$artifacts_dir/existing-person-capacity-trace.sha256"
fi

if [ -n "$native_plan_transition_variant" ]; then
  phase="signed native plan transition $native_plan_transition_variant compatibility"
  [[ "$database_url" =~ ^postgresql://postgres:postgres@127[.]0[.]0[.]1:[0-9]+/postgres$ ]]
  psql "$database_url" -X -v ON_ERROR_STOP=1 -c "NOTIFY pgrst, 'reload schema'" \
    >"$artifacts_dir/native-plan-transition-reload.log" 2>&1
  python3 "$native_plan_transition_proof" --variant "$native_plan_transition_variant" \
    --db-url "$database_url" --output "$artifacts_dir/native-plan-transition-receipt.txt" \
    --trace-output "$artifacts_dir/native-plan-transition-trace.json" \
    >"$artifacts_dir/native-plan-transition-local.log" 2>&1
  test "$(cat "$artifacts_dir/native-plan-transition-receipt.txt")" = 'PASS native five-entrance mechanical compatibility: signed actor, exact allocation, place/move/withdraw, dated and undated assignment, creation/retry, consent, deadline, root revocation, plan history and legacy row invariance'
  test -s "$artifacts_dir/native-plan-transition-trace.json"
  python3 -m json.tool "$artifacts_dir/native-plan-transition-trace.json" >/dev/null
  sha256sum "$artifacts_dir/native-plan-transition-trace.json" >"$artifacts_dir/native-plan-transition-trace.sha256"
fi

if [ "$signed_native_work_release_probe" = true ]; then
  phase="signed native original Work edit, date, own Results and revocation"
  python3 "$repo_root/scripts/validate-atlas-native-work-release-signed-http.py" \
    --db-url "$database_url" \
    --output "$artifacts_dir/signed-native-work-release-summary.txt" \
    >"$artifacts_dir/signed-native-work-release.log" 2>&1
  test -s "$artifacts_dir/signed-native-work-release-summary.txt"
  grep -q '^PASS' "$artifacts_dir/signed-native-work-release-summary.txt"
fi

if [ "$signed_care_single_done_probe" = true ]; then
  phase="signed care physical Actual, source permission and universal Done"
  python3 "$repo_root/scripts/validate-atlas-care-single-done-signed-http.py" \
    --db-url "$database_url" \
    --output "$artifacts_dir/signed-care-single-done-summary.txt" \
    >"$artifacts_dir/signed-care-single-done.log" 2>&1
  test -s "$artifacts_dir/signed-care-single-done-summary.txt"
  grep -q '^PASS' "$artifacts_dir/signed-care-single-done-summary.txt"
fi

if [ "$signed_connected_work_prerequisite_probe" = true ]; then
  phase="signed local person-native exact Work prerequisite projection"
  python3 "$repo_root/scripts/validate-atlas-connected-work-prerequisite-signed-http.py" \
    --db-url "$database_url" \
    --output "$artifacts_dir/signed-connected-work-prerequisite-summary.txt" \
    >"$artifacts_dir/signed-connected-work-prerequisite.log" 2>&1
fi

if [ "$signed_existing_person_auth_claim_probe" = true ]; then
  phase="signed local canonical Person new-Auth claim, wrong recipient, retired credential and session revocation"
  python3 "$repo_root/scripts/validate-shared-existing-person-auth-claim-signed-http.py" \
    --db-url "$database_url" \
    --output "$artifacts_dir/signed-person-auth-claim-summary.txt" \
    >"$artifacts_dir/signed-person-auth-claim.log" 2>&1
fi

if [ "$signed_person_weight_probe" = true ]; then
  phase="signed local Person weight recognition, first approval, future history and revocation"
  python3 "$repo_root/scripts/validate-atlas-person-weight-signed-http.py" \
    --db-url "$database_url" \
    --output "$artifacts_dir/signed-person-weight-summary.txt" \
    >"$artifacts_dir/signed-person-weight.log" 2>&1
fi

if [ "$signed_person_collections_probe" = true ]; then
  phase="synthetic signed Person Collection fixture on disposable clone"
  psql "$database_url" -X -v ON_ERROR_STOP=1 \
    -f "$repo_root/validation/fixtures/20261023201945_atlas_person_deterministic_weight_v1.sql" \
    >"$artifacts_dir/signed-person-collections-fixture.log" 2>&1
  phase="genuine signed private Person Collection filing and privacy proof"
  python3 "$repo_root/scripts/validate-atlas-person-collections-signed-http.py" \
    --db-url "$database_url" \
    --output "$artifacts_dir/signed-person-collections-summary.txt" \
    >"$artifacts_dir/signed-person-collections.log" 2>&1
fi

if [ "$signed_person_period_probe" = true ]; then
  phase="signed local source-qualified Person period history, exact cursor and privacy"
  python3 "$repo_root/scripts/validate-atlas-person-period-signed-http.py" \
    --db-url "$database_url" \
    --output "$artifacts_dir/signed-person-period-summary.txt" \
    >"$artifacts_dir/signed-person-period.log" 2>&1
fi

if [ "$signed_foundry_workspace_probe" = true ]; then
  phase="genuine signed local Foundry workspace isolation, session revocation and pending-only subject scope"
  python3 "$repo_root/scripts/validate-shared-foundry-workspace-signed-http.py" \
    --db-url "$database_url" \
    --output "$artifacts_dir/signed-foundry-workspace-summary.txt" \
    >"$artifacts_dir/signed-foundry-workspace.log" 2>&1
fi

if [ "$signed_foundry_historical_probe" = true ]; then
  phase="genuine signed local historical Foundry owner/nonowner/revocation matrix"
  python3 "$repo_root/scripts/validate-shared-foundry-historical-continuity-signed-http.py" \
    --db-url "$database_url" \
    --output "$artifacts_dir/signed-foundry-historical-summary.txt" \
    >"$artifacts_dir/signed-foundry-historical.log" 2>&1
fi

if [ "$signed_atlas_proper_inventory_probe" = true ]; then
  phase="signed local Atlas Proper metadata-only inventory and revocation"
  python3 "$repo_root/scripts/validate-atlas-proper-discovery-signed-http.py" \
    --db-url "$database_url" \
    --output "$artifacts_dir/signed-atlas-proper-inventory-summary.txt" \
    >"$artifacts_dir/signed-atlas-proper-inventory.log" 2>&1
fi

if [ "$signed_atlas_proper_needs_probe" = true ]; then
  phase="signed Atlas Proper developer journal, actual writes, idempotence and revocation"
  python3 "$repo_root/scripts/validate-atlas-proper-developer-needs-signed-http.py" \
    --db-url "$database_url" \
    --output "$artifacts_dir/signed-atlas-proper-needs-summary.txt" \
    >"$artifacts_dir/signed-atlas-proper-needs.log" 2>&1
fi

if [ "$signed_native_standing_work_probe" = true ]; then
  phase="genuine signed native Ledger standing-Work Person authorization, acceptance and revocation"
  python3 "$repo_root/scripts/validate-shared-native-standing-work-signed-http.py" \
    --db-url "$database_url" \
    --output "$artifacts_dir/signed-native-standing-work-summary.txt" \
    >"$artifacts_dir/signed-native-standing-work.log" 2>&1
fi

if [ "$signed_universal_program_probe" = true ]; then
  phase="real signed local universal Program v2 author and revocation authorization"
  python3 "$repo_root/scripts/validate-atlas-universal-program-v2-signed-http.py" \
    --db-url "$database_url" \
    --output "$artifacts_dir/signed-universal-program-v2-summary.txt" \
    >"$artifacts_dir/signed-universal-program-v2.log" 2>&1
fi

if [ "$signed_program_author_notes_probe" = true ]; then
  phase="genuine signed Program author note owner, outsider and revocation matrix"
  python3 "$repo_root/scripts/validate-atlas-program-author-notes-signed-http.py" \
    --db-url "$database_url" \
    --output "$artifacts_dir/signed-program-author-notes-summary.txt" \
    >"$artifacts_dir/signed-program-author-notes.log" 2>&1
fi

if [ "$signed_program_source_identity_probe" = true ]; then
  phase="signed local Program source identity/duplicate/fork/revocation matrix"
  python3 "$repo_root/scripts/validate-atlas-program-source-identity-signed-http.py" \
    --db-url "$database_url" \
    --output "$artifacts_dir/signed-source-identity-summary.txt" \
    >"$artifacts_dir/signed-source-identity.log" 2>&1
fi

if [ "$signed_program_author_probe" = true ]; then
  phase="real signed local Program author, outsider, unbound, and revocation authorization"
  python3 "$repo_root/scripts/validate-atlas-program-author-signed-http.py" \
    --db-url "$database_url" \
    --output "$artifacts_dir/signed-program-author-summary.txt" \
    >"$artifacts_dir/signed-program-author.log" 2>&1
fi


if [ "$signed_private_callback_executor_probe" = true ] || [ "$signed_private_callback_runtime_probe" = true ]; then
  # Supabase-managed storage.objects policies are intentionally absent from the
  # production USER-schema-only dump. These eight existing released policies
  # must be restored from their ORIGINAL immutable Noel SQL SOURCE, into this
  # disposable local PostgreSQL clone ONLY, before invoking the unchanged
  # canonical signed Storage/GoTrue fixture. Do not forge permissions or
  # weaken the signed precondition. Refuse any altered source/shape.
  phase="restore exact released native Storage policy parity in disposable clone only"
  listening_generated_source="$repo_root/candidates/shared-listening-delivery-artifact-v1/generated_listening_storage_candidate.sql"
  listening_original_source="$repo_root/candidates/shared-listening-delivery-artifact-v1/manuscript_original_registration_candidate.sql"
  if [ "$(git hash-object "$listening_generated_source")" != 106268970a69c33c5a8d30d737e5d98af807ccfa ] ||
     [ "$(git hash-object "$listening_original_source")" != de89478c094719912a9ac145af28e01186584c32 ]; then
    echo 'REFUSE noncanonical native Storage policy source on callback clone.' >&2
    exit 2
  fi
  python3 - "$listening_generated_source" "$listening_original_source" \
    "$artifacts_dir/private-callback-existing-storage-policy-parity.sql" <<'PY_CALLBACK_EXISTING_STORAGE_POLICIES'
import pathlib
import re
import sys

generated, original, output = map(pathlib.Path, sys.argv[1:])
names = (
  "transcript_core_listening_render_insert_v1",
  "transcript_core_listening_render_read_guard_v1",
  "transcript_core_listening_render_update_guard_v1",
  "transcript_core_listening_render_delete_guard_v1",
  "transcript_core_manuscript_original_insert_guard_v1",
  "transcript_core_manuscript_original_read_guard_v1",
  "transcript_core_manuscript_original_update_guard_v1",
  "transcript_core_manuscript_original_delete_guard_v1",
)
statements = []
found = []
for source in (generated, original):
    content = source.read_text()
    matches = list(re.finditer(
        r"^CREATE POLICY ([a-z][a-z0-9_]*) ON storage[.]objects\s+([\s\S]*?);",
        content, re.MULTILINE))
    if len(matches) != 4 or content.count("CREATE POLICY ") != 4:
        raise SystemExit("REFUSE changed original native Storage policy statement count")
    for match in matches:
        found.append(match.group(1))
        statements.append(match.group(0))
if tuple(found) != names or len(set(found)) != 8:
    raise SystemExit("REFUSE altered original native Storage policy identity/order")

escaped_names = ",".join("'" + name + "'" for name in names)
# The source copy has NO DROP, no broad grant and no synthetic substitute.
# Production's original eight policies are checked below by exact pg_policies
# structural fingerprint, not merely by counting their names.
sql = (
    "BEGIN;\n"
    "DO $policy_preflight$\nBEGIN\n"
    " IF (SELECT count(*) FROM pg_policies WHERE schemaname='storage' "
    "AND tablename='objects' AND (policyname LIKE "
    "'transcript_core_listening_render_%_v1' OR policyname LIKE "
    "'transcript_core_manuscript_original_%_v1')) <> 0 THEN\n"
    "  RAISE EXCEPTION 'Existing clone Storage policies require reconciliation';\n"
    " END IF;\n"
    " IF (SELECT relrowsecurity FROM pg_class WHERE oid='storage.objects'::regclass) "
    "IS DISTINCT FROM true THEN\n"
    "  RAISE EXCEPTION 'Storage objects RLS must already be enabled';\n"
    " END IF;\n"
    "END $policy_preflight$;\n"
    + "\n".join(statements) + "\n"
    "DO $policy_postcondition$\nDECLARE actual text;\nBEGIN\n"
    " IF (SELECT count(*) FROM pg_policies WHERE schemaname='storage' "
    "AND tablename='objects' AND policyname IN (" + escaped_names +
    ")) <> 8 THEN\n"
    "  RAISE EXCEPTION 'Exact released native Storage policies missing';\n"
    " END IF;\n"
    " SELECT md5(string_agg(jsonb_build_object("
    "'name',policyname,'cmd',cmd,'roles',roles,'permissive',permissive,"
    "'qual',qual,'with_check',with_check)::text, E'\\n' ORDER BY policyname)) "
    "INTO actual FROM pg_policies WHERE schemaname='storage' "
    "AND tablename='objects' AND policyname IN (" + escaped_names + ");\n"
    " IF actual IS DISTINCT FROM 'd3ba560a91e6c042fc1c8601d6df08c1' THEN\n"
    "  RAISE EXCEPTION 'Clone Storage policy structure differs from read-only "
    "production eight-policy fingerprint';\n"
    " END IF;\n"
    "END $policy_postcondition$;\n"
    "COMMIT;\n"
)
output.write_text(sql)
PY_CALLBACK_EXISTING_STORAGE_POLICIES
  psql "$database_url" -X -v ON_ERROR_STOP=1 \
    -f "$artifacts_dir/private-callback-existing-storage-policy-parity.sql" \
    >"$artifacts_dir/private-callback-storage-policy-parity.log" 2>&1
  if [ "$signed_private_callback_runtime_probe" = true ]; then
    # No postgres-to-executor SET fixture: authenticate as the actual runtime
    # role using the helper's in-memory, loopback-only disposable credential.
    phase="genuine signed runtime login and native Storage proof"
    psql "$database_url" -X -v ON_ERROR_STOP=1 -c "NOTIFY pgrst, 'reload schema'" >"$artifacts_dir/private-callback-local-reload.log" 2>&1
    if [ "$signed_numbered_outbound_application_probe" = true ]; then
      (cd "$project_dir"; "$numbered_outbound_python" "$numbered_held/application-proof/verify_selected_application.py" --db-url "$database_url" \
        --output "$artifacts_dir/signed-numbered-outbound-application-summary.txt") \
        >"$artifacts_dir/signed-numbered-outbound-application.log" 2>&1
      test "$(cat "$artifacts_dir/signed-numbered-outbound-application-summary.txt")" = 'PASS exact Transcript Core selected worker transport and managed callback driver, signed local producer/Storage, receipt validation and recovery; clone only.'
    elif [ "$signed_managed_completion_probe" = true ]; then
      (cd "$project_dir"; python3 "$managed_signed_proof" --db-url "$database_url" \
        --output "$artifacts_dir/signed-managed-completion-summary.txt") \
        >"$artifacts_dir/signed-managed-completion.log" 2>&1
      if [ "$signed_worker_acquisition_probe" = true ]; then
        test "$(cat "$artifacts_dir/signed-managed-completion-summary.txt")" = 'PASS genuine disposable worker and callback LOGIN, signed selected submission, actual claim/heartbeat, atomic managed completion, exact recovery and cleanup; clone only.'
      else
        test "$(cat "$artifacts_dir/signed-managed-completion-summary.txt")" = 'PASS existing genuine disposable callback LOGIN, signed managed selected completion, exact lease/source/bytes and denied replay, unchanged original callback boundary after cleanup; clone only.'
      fi
    elif [ "$signed_moonwell_application_probe" = true ]; then
      (cd "$project_dir"; "$app_python" "$app_runtime/moonwell-application-proof/verify_private_callback_application_signed.py" \
        --db-url "$database_url" --output "$artifacts_dir/signed-moonwell-application-summary.txt") \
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
