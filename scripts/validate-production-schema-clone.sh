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
native_plan_installation_probe=false
cumulative_installation_probe=false
person_day_arbitration_probe=false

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
    --native-plan-installation-probe) native_plan_installation_probe=true; shift ;;
    --cumulative-installation-probe) cumulative_installation_probe=true; shift ;;
    --person-day-arbitration-probe) person_day_arbitration_probe=true; shift ;;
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

# Preserve sanitized diagnostic summary and cleanup even for early package rejection.
finish() {
  result=$?
  if [ "$local_started" = true ]; then
    if ! (cd "$project_dir" && supabase stop --no-backup) >>"$artifacts_dir/cleanup.log" 2>&1; then
      if [ "${signed_los_domos_preparation:-false}" = true ] || [ "${signed_practice_reference:-false}" = true ]; then
        result=1
        phase="Disposable signed clone cleanup"
      fi
    fi
  fi
  if [ "$result" -ne 0 ]; then
    if [ ! -f "$artifacts_dir/summary.md" ]; then
      {
        echo '# Production schema clone validation'
        echo
        echo "**FAILED during ${phase}.**"
        echo
        echo 'Inspect the attached raw diagnostics for the exact command output.'
      } > "$artifacts_dir/summary.md"
    else
      printf '\nValidation command exited during `%s`.\n' "$phase" >> "$artifacts_dir/summary.md"
    fi
  fi
  rm -rf "$runtime_dir"
  exit "$result"
}
trap finish EXIT

# Exact held Los Domos composition, never a release or arbitrary witness.
signed_practice_reference=false
if [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_shared_practice_reference_clone_only_v1[.]sql$ ]]; then
  phase="Practice exact held source preflight"
  if [ "$lane" != shared ] || [ -n "$candidate_fixture" ] || [ -n "$candidate_validation" ] ||
     [ -n "${NOEL_CORE_DATABASE_URL:-}${DATABASE_URL:-}${SUPABASE_DB_URL:-}${SUPABASE_ACCESS_TOKEN:-}${SUPABASE_SERVICE_ROLE_KEY:-}${SUPABASE_SECRET_KEY:-}${PGHOST:-}${PGHOSTADDR:-}${PGSERVICE:-}${PGOPTIONS:-}" ]; then
    echo 'REFUSE non-exact or privileged Practice clone input' >&2; exit 2
  fi
  practice_root="$repo_root/candidate"
  test "$(git -C "$practice_root" rev-parse HEAD)" = 9d2b163cdad853ec6ff35232a05c824f0da5fa33
  test "$(git hash-object "$candidate_migration")" = 1d9c7469f38c19add9c5c5c1935ae0edf7d45beb
  test "$(git hash-object "$practice_root/architecture/candidates/shared_practice_reference_v1.sql")" = 1d9c7469f38c19add9c5c5c1935ae0edf7d45beb
  test "$(git hash-object "$practice_root/architecture/candidates/practice_reference_signed.py")" = 3acf7f1eea76ffba2e46a24b9e48f9faafbbf78d
  test "$(git hash-object "$practice_root/validation/fixtures/20261023142430_shared_existing_person_new_auth_claim_v1.sql")" = c5d55518e647ca6971680e5487ad0e0e19fb92ab
  test "$(git hash-object "$practice_root/scripts/validate-atlas-work-prerequisite-signed-http.py")" = eb3bbfb45848a7fca90cc503e153f1451d8d7471
  test "$(git hash-object "$practice_root/scripts/validate-atlas-c1-signed-http.py")" = 1b82e698705e473280f1fc55b0e762bce243effb
  signed_practice_reference=true
fi

signed_los_domos_preparation=false
if [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_shared_atlas_los_domos_clone_only_v1[.]sql$ ]]; then
  phase="Los Domos exact held source preflight"
  if [ "$lane" != shared ] || [ -n "$candidate_fixture" ] || [ -z "$candidate_validation" ] ||
     [ -n "${NOEL_CORE_DATABASE_URL:-}${DATABASE_URL:-}${SUPABASE_DB_URL:-}${SUPABASE_ACCESS_TOKEN:-}${SUPABASE_SERVICE_ROLE_KEY:-}${SUPABASE_SECRET_KEY:-}${PGHOST:-}${PGHOSTADDR:-}${PGSERVICE:-}${PGOPTIONS:-}" ]; then
    echo 'REFUSE non-exact or privileged Los Domos clone input' >&2; exit 2
  fi
  los_domos_root="$repo_root/candidate"
  python3 "$repo_root/scripts/prepare-los-domos-clone-only.py" --pilot "$los_domos_root" --identity "$repo_root/los-domos-identity" --composition "$candidate_migration" --postconditions "$candidate_validation" --verify
  signed_los_domos_preparation=true
fi

# Exact generated Neim candidate only: no arbitrary executable candidate inputs.
signed_neim_musician_probe=false
signed_neim_continuity_probe=false
signed_neim_connected_probe=false
signed_neim_standing_probe=false
if [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_shared_neim_musician_v1[.]sql$ ]]; then
  neim_source="$repo_root/candidates/shared_neim_musician_v1"
  if [ "$lane" != shared ] || [ -n "$candidate_fixture" ] || [ -z "$candidate_validation" ] ||
     [ "$(git hash-object "$candidate_migration")" != a7dd628ab886653ea3a5646cb3ae5f9f0e87ad97 ] ||
     [ "$(git hash-object "$candidate_validation")" != 80a6d4836720c36727be189a64b996bc4dfd4481 ] ||
     [ "$(git hash-object "$neim_source/candidate.sql")" != a7dd628ab886653ea3a5646cb3ae5f9f0e87ad97 ] ||
     [ "$(git hash-object "$neim_source/postconditions.sql")" != 80a6d4836720c36727be189a64b996bc4dfd4481 ] ||
     [ "$(git hash-object "$neim_source/local-oauth-proof.py")" != d536287928d955b403470fe6f08fe6e139f0df00 ] ||
     [ "$(git hash-object "$neim_source/configure-local-oauth.py")" != d91bee925b9fa7b9c60cd7226df485a9fb50b3ad ]; then
    echo 'Neim signed clone requires exact canonical candidate, postconditions and trusted local OAuth proof; no fixture input.' >&2
    exit 2
  fi
  signed_neim_musician_probe=true
elif [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_shared_neim_continuity_v2[.]sql$ ]]; then
  neim_source="$repo_root/candidates/shared_neim_musician_v1"
  neim_continuity_source="$repo_root/candidates/shared_neim_continuity_v2"
  if [ "$lane" != shared ] || [ -n "$candidate_fixture" ] || [ -z "$candidate_validation" ] ||
     [ "$(git hash-object "$candidate_migration")" != 6abaab86e1be1735bd071fb1827d0f67a0522d00 ] ||
     [ "$(git hash-object "$candidate_validation")" != 25b3d3366dd77ad723697074ffe740b3c1ee5017 ] ||
     [ "$(git hash-object "$neim_continuity_source/candidate.sql")" != 6abaab86e1be1735bd071fb1827d0f67a0522d00 ] ||
     [ "$(git hash-object "$neim_continuity_source/postconditions.sql")" != 25b3d3366dd77ad723697074ffe740b3c1ee5017 ] ||
     [ "$(git hash-object "$neim_continuity_source/local-oauth-proof.py")" != 0baa73fa5f762bf44ceea7ea24903f4a55572121 ] ||
     [ "$(git hash-object "$neim_source/candidate.sql")" != a7dd628ab886653ea3a5646cb3ae5f9f0e87ad97 ] ||
     [ "$(git hash-object "$neim_source/local-oauth-proof.py")" != d536287928d955b403470fe6f08fe6e139f0df00 ] ||
     [ "$(git hash-object "$neim_source/configure-local-oauth.py")" != d91bee925b9fa7b9c60cd7226df485a9fb50b3ad ]; then
    echo 'Neim continuity clone requires exact canonical v2 candidate and trusted v1/v2 OAuth proof; no fixture input.' >&2
    exit 2
  fi
  signed_neim_musician_probe=true
  signed_neim_continuity_probe=true
elif [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_shared_neim_connected_rehearsal_v1[.]sql$ ]]; then
  neim_source="$repo_root/candidates/shared_neim_musician_v1"
  neim_connected_source="$repo_root/candidates/shared_neim_connected_rehearsal_v1"
  if [ "$lane" != shared ] || [ -n "$candidate_fixture" ] || [ -z "$candidate_validation" ] ||
     [ "$(git hash-object "$candidate_migration")" != 730391664165c8274214b10910ab97b58fd406ae ] ||
     [ "$(git hash-object "$candidate_validation")" != 5be53699d55f358c3d5e84dcf1b45e5c9fffbc6b ] ||
     [ "$(git hash-object "$neim_connected_source/candidate.sql")" != 730391664165c8274214b10910ab97b58fd406ae ] ||
     [ "$(git hash-object "$neim_connected_source/postconditions.sql")" != 5be53699d55f358c3d5e84dcf1b45e5c9fffbc6b ] ||
     [ "$(git hash-object "$neim_connected_source/local-oauth-proof.py")" != fa151fcd510c2c47a5dd057256be1343bbf0bcb0 ] ||
     [ "$(git hash-object "$neim_source/candidate.sql")" != a7dd628ab886653ea3a5646cb3ae5f9f0e87ad97 ] ||
     [ "$(git hash-object "$neim_source/local-oauth-proof.py")" != d536287928d955b403470fe6f08fe6e139f0df00 ] ||
     [ "$(git hash-object "$neim_source/configure-local-oauth.py")" != d91bee925b9fa7b9c60cd7226df485a9fb50b3ad ]; then
    echo 'Neim connected rehearsal requires exact canonical candidate, postconditions and signed probe; no fixture input.' >&2
    exit 2
  fi
  signed_neim_musician_probe=true
  signed_neim_connected_probe=true
elif [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_shared_neim_person_presence_v1[.]sql$ ]]; then
  neim_source="$repo_root/candidates/shared_neim_musician_v1"
  neim_standing_source="$repo_root/candidates/shared_neim_person_presence_v1"
  neim_standing_receipt='PASS: genuine signed OAuth self presence (local issuer restored; canonical Person schema)'
  if [ "$lane" != shared ] || [ -n "$candidate_fixture" ] || [ -z "$candidate_validation" ] ||
     [ "$(git hash-object "$candidate_migration")" != 5cd91a9504a4fa246e70a2c175dbe0b5c6657a07 ] ||
     [ "$(git hash-object "$candidate_validation")" != 5534aa04a600c46b4619db87a0d6cd3c08fb17bc ] ||
     [ "$(git hash-object "$neim_standing_source/candidate.sql")" != 5cd91a9504a4fa246e70a2c175dbe0b5c6657a07 ] ||
     [ "$(git hash-object "$neim_standing_source/postconditions.sql")" != 5534aa04a600c46b4619db87a0d6cd3c08fb17bc ] ||
     [ "$(git hash-object "$neim_standing_source/local-oauth-proof.py")" != 0ae1f1950df58fc68fa0cdeac1775a7ee6916947 ] ||
     [ "$(git hash-object "$neim_source/candidate.sql")" != a7dd628ab886653ea3a5646cb3ae5f9f0e87ad97 ] ||
     [ "$(git hash-object "$neim_source/local-oauth-proof.py")" != d536287928d955b403470fe6f08fe6e139f0df00 ] ||
     [ "$(git hash-object "$neim_source/configure-local-oauth.py")" != d91bee925b9fa7b9c60cd7226df485a9fb50b3ad ]; then
    echo 'Neim standing release requires exact canonical candidate, postconditions and signed probe; no fixture input.' >&2
    exit 2
  fi
  signed_neim_musician_probe=true
  signed_neim_standing_probe=true
elif [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_shared_neim_band_v1[.]sql$ ]]; then
  neim_source="$repo_root/candidates/shared_neim_musician_v1"
  neim_standing_source="$repo_root/candidates/shared_neim_band_v1"
  neim_standing_receipt='PASS: genuine signed OAuth standing Band (local issuer restored; canonical Person schema)'
  if [ "$lane" != shared ] || [ -n "$candidate_fixture" ] || [ -z "$candidate_validation" ] ||
     [ "$(git hash-object "$candidate_migration")" != 07e7977aa8803143aa101d5376e149d6b205d945 ] ||
     [ "$(git hash-object "$candidate_validation")" != 6a8ce81d0e4e4d8fcc1466cbc78955efbab414a5 ] ||
     [ "$(git hash-object "$neim_standing_source/candidate.sql")" != 07e7977aa8803143aa101d5376e149d6b205d945 ] ||
     [ "$(git hash-object "$neim_standing_source/postconditions.sql")" != 6a8ce81d0e4e4d8fcc1466cbc78955efbab414a5 ] ||
     [ "$(git hash-object "$neim_standing_source/local-oauth-proof.py")" != 3735f0698e027b78dfba0000b2ab222fdb8ad47b ] ||
     [ "$(git hash-object "$neim_source/candidate.sql")" != a7dd628ab886653ea3a5646cb3ae5f9f0e87ad97 ] ||
     [ "$(git hash-object "$neim_source/local-oauth-proof.py")" != d536287928d955b403470fe6f08fe6e139f0df00 ] ||
     [ "$(git hash-object "$neim_source/configure-local-oauth.py")" != d91bee925b9fa7b9c60cd7226df485a9fb50b3ad ]; then
    echo 'Neim standing release requires exact canonical candidate, postconditions and signed probe; no fixture input.' >&2
    exit 2
  fi
  signed_neim_musician_probe=true
  signed_neim_standing_probe=true
elif [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_shared_neim_band_rehearsal_v1[.]sql$ ]]; then
  neim_source="$repo_root/candidates/shared_neim_musician_v1"
  neim_standing_source="$repo_root/candidates/shared_neim_band_rehearsal_v1"
  neim_standing_receipt='PASS: genuine signed OAuth Band rehearsal v1 (local issuer restored; canonical Person schema)'
  if [ "$lane" != shared ] || [ -n "$candidate_fixture" ] || [ -z "$candidate_validation" ] ||
     [ "$(git hash-object "$candidate_migration")" != cebef01927b1d61add0a7ceffd9cc6373e438c04 ] ||
     [ "$(git hash-object "$candidate_validation")" != 28d0cafd050e89543ed64ff92dabd11621aa7686 ] ||
     [ "$(git hash-object "$neim_standing_source/candidate.sql")" != cebef01927b1d61add0a7ceffd9cc6373e438c04 ] ||
     [ "$(git hash-object "$neim_standing_source/postconditions.sql")" != 28d0cafd050e89543ed64ff92dabd11621aa7686 ] ||
     [ "$(git hash-object "$neim_standing_source/local-oauth-proof.py")" != 9dd512a7b6515dc8e954cdf9331d9937a333ab55 ] ||
     [ "$(git hash-object "$neim_source/candidate.sql")" != a7dd628ab886653ea3a5646cb3ae5f9f0e87ad97 ] ||
     [ "$(git hash-object "$neim_source/local-oauth-proof.py")" != d536287928d955b403470fe6f08fe6e139f0df00 ] ||
     [ "$(git hash-object "$neim_source/configure-local-oauth.py")" != d91bee925b9fa7b9c60cd7226df485a9fb50b3ad ]; then
    echo 'Neim standing release requires exact canonical candidate, postconditions and signed probe; no fixture input.' >&2
    exit 2
  fi
  signed_neim_musician_probe=true
  signed_neim_standing_probe=true
elif [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_shared_neim_band_continuity_v1[.]sql$ ]]; then
  neim_source="$repo_root/candidates/shared_neim_musician_v1"
  neim_standing_source="$repo_root/candidates/shared_neim_band_continuity_v1"
  neim_standing_receipt='PASS: genuine signed OAuth Band continuity v1 (local issuer restored; canonical Person schema)'
  if [ "$lane" != shared ] || [ -n "$candidate_fixture" ] || [ -z "$candidate_validation" ] ||
     [ "$(git hash-object "$candidate_migration")" != 3fbaf8723e62ba7913188e7f9ba9fa6328cc835b ] ||
     [ "$(git hash-object "$candidate_validation")" != 952b0dc28c1cbd3b1258a321bdf93d2724723044 ] ||
     [ "$(git hash-object "$neim_standing_source/candidate.sql")" != 3fbaf8723e62ba7913188e7f9ba9fa6328cc835b ] ||
     [ "$(git hash-object "$neim_standing_source/postconditions.sql")" != 952b0dc28c1cbd3b1258a321bdf93d2724723044 ] ||
     [ "$(git hash-object "$neim_standing_source/local-oauth-proof.py")" != e80e7708405c80a7af1b70f559f884543024152b ] ||
     [ "$(git hash-object "$neim_source/candidate.sql")" != a7dd628ab886653ea3a5646cb3ae5f9f0e87ad97 ] ||
     [ "$(git hash-object "$neim_source/local-oauth-proof.py")" != d536287928d955b403470fe6f08fe6e139f0df00 ] ||
     [ "$(git hash-object "$neim_source/configure-local-oauth.py")" != d91bee925b9fa7b9c60cd7226df485a9fb50b3ad ]; then
    echo 'Neim standing release requires exact canonical candidate, postconditions and signed probe; no fixture input.' >&2
    exit 2
  fi
  signed_neim_musician_probe=true
  signed_neim_standing_probe=true
elif [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_shared_neim_band_recovery_v1[.]sql$ ]]; then
  neim_source="$repo_root/candidates/shared_neim_musician_v1"
  neim_standing_source="$repo_root/candidates/shared_neim_band_recovery_v1"
  neim_standing_receipt='PASS: genuine signed OAuth Band recovery v1 (local issuer restored; canonical Person schema)'
  if [ "$lane" != shared ] || [ -n "$candidate_fixture" ] || [ -z "$candidate_validation" ] ||
     [ "$(git hash-object "$candidate_migration")" != 078b8ad9e2d55e7b2475a9a6795f7e05a2b851a0 ] ||
     [ "$(git hash-object "$candidate_validation")" != 770c5a36e06924d00d4f5dfe7d7b6a0765082efd ] ||
     [ "$(git hash-object "$neim_standing_source/candidate.sql")" != 078b8ad9e2d55e7b2475a9a6795f7e05a2b851a0 ] ||
     [ "$(git hash-object "$neim_standing_source/postconditions.sql")" != 770c5a36e06924d00d4f5dfe7d7b6a0765082efd ] ||
     [ "$(git hash-object "$neim_standing_source/local-oauth-proof.py")" != c56a01c6557f2d7bdffb947a1595b136dc9805d5 ] ||
     [ "$(git hash-object "$neim_source/candidate.sql")" != a7dd628ab886653ea3a5646cb3ae5f9f0e87ad97 ] ||
     [ "$(git hash-object "$neim_source/local-oauth-proof.py")" != d536287928d955b403470fe6f08fe6e139f0df00 ] ||
     [ "$(git hash-object "$neim_source/configure-local-oauth.py")" != d91bee925b9fa7b9c60cd7226df485a9fb50b3ad ]; then
    echo 'Neim standing release requires exact canonical candidate, postconditions and signed probe; no fixture input.' >&2
    exit 2
  fi
  signed_neim_musician_probe=true
  signed_neim_standing_probe=true
elif [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_shared_neim_band_schedule_v1[.]sql$ ]]; then
  neim_source="$repo_root/candidates/shared_neim_musician_v1"
  neim_standing_source="$repo_root/candidates/shared_neim_band_schedule_v1"
  neim_standing_receipt='PASS: genuine signed OAuth Band schedule v1 (local issuer restored; canonical Person schema)'
  if [ "$lane" != shared ] || [ -n "$candidate_fixture" ] || [ -z "$candidate_validation" ] ||
     [ "$(git hash-object "$candidate_migration")" != b31e332213e2fe30e176dfb95a0c5093d87f4add ] ||
     [ "$(git hash-object "$candidate_validation")" != f706fd783a5b0c1f5d7e936176987c00f174e84e ] ||
     [ "$(git hash-object "$neim_standing_source/candidate.sql")" != b31e332213e2fe30e176dfb95a0c5093d87f4add ] ||
     [ "$(git hash-object "$neim_standing_source/postconditions.sql")" != f706fd783a5b0c1f5d7e936176987c00f174e84e ] ||
     [ "$(git hash-object "$neim_standing_source/local-oauth-proof.py")" != a52dc89a6c2c137dcc6d939f08eb7a71d4aaedee ] ||
     [ "$(git hash-object "$neim_source/candidate.sql")" != a7dd628ab886653ea3a5646cb3ae5f9f0e87ad97 ] ||
     [ "$(git hash-object "$neim_source/local-oauth-proof.py")" != d536287928d955b403470fe6f08fe6e139f0df00 ] ||
     [ "$(git hash-object "$neim_source/configure-local-oauth.py")" != d91bee925b9fa7b9c60cd7226df485a9fb50b3ad ]; then
    echo 'Neim standing release requires exact canonical candidate, postconditions and signed probe; no fixture input.' >&2
    exit 2
  fi
  signed_neim_musician_probe=true
  signed_neim_standing_probe=true
elif [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_shared_atlas_neim_rehearsal_time_v1[.]sql$ ]]; then
  neim_source="$repo_root/candidates/shared_neim_musician_v1"
  neim_standing_source="$repo_root/candidates/shared_atlas_neim_rehearsal_time_v1"
  neim_standing_receipt='PASS: genuine signed OAuth Atlas Neim rehearsal time v1 (local issuer restored; canonical Person schema)'
  if [ "$lane" != shared ] || [ -n "$candidate_fixture" ] || [ -z "$candidate_validation" ] ||
     [ "$(git hash-object "$candidate_migration")" != 454cc33eef221a82da0e4a34bc529a9bdb720fe5 ] ||
     [ "$(git hash-object "$candidate_validation")" != 01208ef1b5935680e9ca7e29185fcf9a6e95595e ] ||
     [ "$(git hash-object "$neim_standing_source/candidate.sql")" != 454cc33eef221a82da0e4a34bc529a9bdb720fe5 ] ||
     [ "$(git hash-object "$neim_standing_source/postconditions.sql")" != 01208ef1b5935680e9ca7e29185fcf9a6e95595e ] ||
     [ "$(git hash-object "$neim_standing_source/local-oauth-proof.py")" != 28cdf648eeaca58af5dd59ef14b5c241b79be25c ] ||
     [ "$(git hash-object "$neim_source/candidate.sql")" != a7dd628ab886653ea3a5646cb3ae5f9f0e87ad97 ] ||
     [ "$(git hash-object "$neim_source/local-oauth-proof.py")" != d536287928d955b403470fe6f08fe6e139f0df00 ] ||
     [ "$(git hash-object "$neim_source/configure-local-oauth.py")" != d91bee925b9fa7b9c60cd7226df485a9fb50b3ad ]; then
    echo 'Neim standing release requires exact canonical candidate, postconditions and signed probe; no fixture input.' >&2
    exit 2
  fi
  signed_neim_musician_probe=true
  signed_neim_standing_probe=true
fi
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
signed_person_push_test_probe=false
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
signed_radio_publication_probe=false
signed_radio_completed_intake_probe=false
signed_radio_completed_publication_probe=false
signed_titus_person_first_probe=false
signed_titus_ordinary_audio_probe=false
signed_titus_audio_attachments_probe=false
signed_titus_radio_sharing_probe=false
signed_titus_radio_identity_probe=false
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

# Corrected exact numbered Radio package; require immutable candidate and
# prior signed worker helper source before any disposable fixture execution.
if [ "$version" = 20261214034915 ] || [ "$(basename "$candidate_migration")" = 20261214034915_shared_radio_publication_circulation_v1.sql ]; then
  radio_worker_root="$repo_root/radio-worker-proof"
  if [ "$lane" != shared ] || [ "$version" != 20261214034915 ] ||
     [ "$(basename "$candidate_migration")" != 20261214034915_shared_radio_publication_circulation_v1.sql ] ||
     [ "$(git -C "$(dirname "$candidate_migration")" rev-parse HEAD)" != 24e718bf50bc67143972714b21a2e439e9805a8d ] ||
     [ "$(git -C "$radio_worker_root" rev-parse HEAD)" != 9a39d1539ce8643798396b32f81e391497bc38e9 ] ||
     [ "$(git hash-object "$candidate_migration")" != 2bd472da68b0e2f12a3c543d1c6a44d69ef5beed ] ||
     [ -z "$candidate_validation" ] ||
     [ "$(git hash-object "$candidate_validation")" != 9eb034153fd4c935959c9b329ee5ecbb53ff32a1 ] ||
     [ -n "$candidate_fixture" ] ||
     [ -n "${NOEL_CORE_DATABASE_URL:-}${DATABASE_URL:-}${SUPABASE_DB_URL:-}${SUPABASE_ACCESS_TOKEN:-}${SUPABASE_SERVICE_ROLE_KEY:-}${SUPABASE_SECRET_KEY:-}" ] ||
     [ "$(git hash-object "$repo_root/candidates/radio_publication_circulation_v1/radio_online_release_written_retry_corrected_candidate.sql")" != 2bd472da68b0e2f12a3c543d1c6a44d69ef5beed ] ||
     [ "$(git hash-object "$repo_root/scripts/prepare-radio-signed-fixture-foundation.py")" != 0203cd7f1771228a95bab0ea2943dcc21a6e84ee ] ||
     [ "$(git hash-object "$repo_root/scripts/prepare-radio-native-artifact-fixture.py")" != f9416744a57c227c6645c0a69133ba9677a2e7e9 ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-radio-publication-signed-http.py")" != 31deb85b1a6faa7e3c87b1c9f2b3c4310cce16f5 ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-c1-signed-http.py")" != 1b82e698705e473280f1fc55b0e762bce243effb ]; then
    echo 'REFUSE unpinned corrected Radio signed carrier or hosted credentials' >&2
    exit 2
  fi
  phase="corrected Radio local fictional media prerequisite"
  if ! command -v ffmpeg >/dev/null; then
    echo 'REFUSE Radio signed media fixture: ffmpeg is not installed' | tee "$artifacts_dir/radio-media-preflight.log" >&2
    exit 2
  fi
  if ! ffmpeg -hide_banner -encoders >"$artifacts_dir/radio-media-preflight.log" 2>&1 ||
     ! grep -q 'libmp3lame' "$artifacts_dir/radio-media-preflight.log"; then
    echo 'REFUSE Radio signed media fixture: libmp3lame encoder unavailable' >&2
    exit 2
  fi
  phase="corrected Radio signed fixture source preflight"
  python3 -m py_compile "$repo_root/scripts/prepare-radio-signed-fixture-foundation.py" \
    "$repo_root/scripts/prepare-radio-native-artifact-fixture.py" "$repo_root/scripts/validate-radio-publication-signed-http.py" \
    >"$artifacts_dir/radio-source-preflight.log" 2>&1
  signed_radio_publication_probe=true
  echo 'PASS exact Radio signed package and local media/source preflight'
  phase="preflight"
fi

# Exact held or numbered completed-production intake. Existing Radio is restored
# from the current schema, never reapplied. The scratch version cannot release.
if [ "$version" = 20261214185219 ] || [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_shared_radio_completed_intake(_clone_only)?_v1[.]sql$ ]]; then
  phase="completed intake exact source and media preflight"
  completed_root="$repo_root/candidate"
  radio_worker_root="$repo_root/radio-worker-proof"
  completed_expected_head=942f98523a25401b6471afba322f8ca9e22968a1
  completed_expected_name="${version}_shared_radio_completed_intake_clone_only_v1.sql"
  if [ "$version" = 20261214185219 ]; then
    completed_expected_head=4c16004c3938810699711270144dab0cdea7989f
    completed_expected_name="${version}_shared_radio_completed_intake_v1.sql"
  fi
  if [ "$lane" != shared ] ||
     [ "$(basename "$candidate_migration")" != "$completed_expected_name" ] ||
     [ "$(git -C "$completed_root" rev-parse HEAD)" != "$completed_expected_head" ] ||
     [ "$(git -C "$radio_worker_root" rev-parse HEAD)" != 9a39d1539ce8643798396b32f81e391497bc38e9 ] ||
     [ -n "$candidate_fixture" ] || [ -z "$candidate_validation" ] ||
     [ "$(git hash-object "$candidate_migration")" != dc4e30e80b3ff1868f3aa9d47a30cc4c39f8bb70 ] ||
     [ "$(git hash-object "$candidate_validation")" != cc56dabcb26e3a1f577a303bb2a3f3e5c9f7bd85 ] ||
     [ -n "${NOEL_CORE_DATABASE_URL:-}${DATABASE_URL:-}${SUPABASE_DB_URL:-}${SUPABASE_ACCESS_TOKEN:-}${SUPABASE_SERVICE_ROLE_KEY:-}${SUPABASE_SECRET_KEY:-}" ] ||
     [ "$(git hash-object "$completed_root/candidates/radio_completed_intake_v1/candidate.sql")" != dc4e30e80b3ff1868f3aa9d47a30cc4c39f8bb70 ] ||
     [ "$(git hash-object "$completed_root/candidates/radio_completed_intake_v1/postconditions.sql")" != cc56dabcb26e3a1f577a303bb2a3f3e5c9f7bd85 ] ||
     [ "$(git hash-object "$completed_root/scripts/verify-radio-completed-intake-signed.py")" != 8b284d70777faa707f8d47f0932cf53bbc6b760e ] ||
     [ "$(git hash-object "$completed_root/host/moonwell/completed_original_verifier.py")" != 4a865c191367f910ca93a37c8996a00742849a70 ] ||
     [ "$(git hash-object "$completed_root/host/moonwell/completed_media_verifier.py")" != 686df45cb1b975314e0daacc0de6abaff9883095 ] ||
     [ "$(git hash-object "$completed_root/host/moonwell/session_store.py")" != 4611afb9f0084473de984b699fb717c790a22dc7 ] ||
     [ "$(git hash-object "$completed_root/scripts/prepare-radio-signed-fixture-foundation.py")" != 0203cd7f1771228a95bab0ea2943dcc21a6e84ee ] ||
     [ "$(git hash-object "$completed_root/scripts/prepare-radio-native-artifact-fixture.py")" != f9416744a57c227c6645c0a69133ba9677a2e7e9 ] ||
     [ "$(git hash-object "$completed_root/scripts/validate-radio-publication-signed-http.py")" != 31deb85b1a6faa7e3c87b1c9f2b3c4310cce16f5 ] ||
     [ "$(git hash-object "$completed_root/scripts/validate-atlas-c1-signed-http.py")" != 1b82e698705e473280f1fc55b0e762bce243effb ] ||
     [ "$(git hash-object "$completed_root/candidates/radio_publication_circulation_v1/radio_online_release_written_retry_corrected_candidate.sql")" != 2bd472da68b0e2f12a3c543d1c6a44d69ef5beed ]; then
    echo 'REFUSE unpinned completed intake clone or hosted credentials' >&2
    exit 2
  fi
  command -v ffmpeg >/dev/null
  command -v ffprobe >/dev/null
  ffmpeg -hide_banner -encoders >"$artifacts_dir/radio-completed-codec.log" 2>&1
  grep -q libmp3lame "$artifacts_dir/radio-completed-codec.log"
  python3 -m py_compile "$completed_root/scripts/verify-radio-completed-intake-signed.py" \
    "$completed_root/host/moonwell/completed_original_verifier.py" \
    "$completed_root/host/moonwell/completed_media_verifier.py" \
    >"$artifacts_dir/radio-completed-source.log" 2>&1
  signed_radio_completed_intake_probe=true
  phase="preflight"
fi

# Exact completed-original publication candidate on installed intake and Radio.
if [ "$version" = 20261215025717 ] || [ "$version" = 20261215153947 ] || [ "$version" = 20261215180052 ] || [ "$version" = 20261216044609 ] || [ "$version" = 20261217183132 ] || [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_(shared_titus_person_first_clone_only_v1|shared_titus_ordinary_audio_clone_only_v1|shared_titus_personal_audio_attachments_clone_only_v1|shared_titus_radio_listener_sharing_clone_only_v1)[.]sql$ ]]; then
  phase="Person-first exact source and media preflight"
  completed_root="$repo_root/candidate"
  radio_worker_root="$repo_root/radio-worker-proof"
  personal_candidate_pin=9ad770c5628bfa4904da2c0bb32b3d35bf237940
  personal_post_pin=f2d4872647df558a14ed2ff75683316c9415e2a6
  if [ "$version" = 20261217183132 ]; then
    test "$(basename "$candidate_migration")" = "${version}_shared_titus_radio_collection_identity_v1.sql"
    test "$(git -C "$completed_root" rev-parse HEAD)" = b5b3bff0fab4147370abfb89b30c1adf5995711a
    test "$(git hash-object "$completed_root/candidates/titus_radio_collection_identity_v1/candidate.sql")" = 261862038b5f75ba308d31cd3997dc74b5b13235
    test "$(git hash-object "$completed_root/candidates/titus_radio_collection_identity_v1/postconditions.sql")" = e0138fe8ede12881c0f865463facd4b5277508e9
    test "$(git hash-object "$completed_root/candidates/titus_radio_collection_identity_v1/signed_identity_witness.py")" = 26fc4c28a89d17f6c769ecd79fe0b4ab743c1703
    test "$(git hash-object "$completed_root/candidates/titus_radio_listener_sharing_v1/signed_sharing_witness.py")" = 569f7862c192ffcb49195cf9b5e181807bd6be54
    test "$(git hash-object "$completed_root/scripts/verify-titus-personal-audio-attachments-signed.py")" = e031e9c0b9f5529c5606947a94a93f00d7a17d7f
    personal_candidate_pin=261862038b5f75ba308d31cd3997dc74b5b13235
    personal_post_pin=e0138fe8ede12881c0f865463facd4b5277508e9
    signed_titus_radio_sharing_probe=true
    signed_titus_radio_identity_probe=true
  elif [ "$version" = 20261216044609 ] || [ "$(basename "$candidate_migration")" = "${version}_shared_titus_radio_listener_sharing_clone_only_v1.sql" ]; then
    if [ "$version" = 20261216044609 ]; then
      test "$(basename "$candidate_migration")" = "${version}_shared_titus_radio_listener_sharing_v1.sql"
      test "$(git -C "$completed_root" rev-parse HEAD)" = cddb2d763fb01be6d1bc80c5f28179c571ee1cda
    else
      test "$(git -C "$completed_root" rev-parse HEAD)" = 6d0164014c31c0e3c669d35bf1c32fab9e41851f
    fi
    test "$(git hash-object "$completed_root/candidates/titus_radio_listener_sharing_v1/signed_sharing_witness.py")" = 3ba0b046ab003f96d0aa17eda2e84a58fd5dea9f
    test "$(git hash-object "$completed_root/scripts/verify-titus-personal-audio-attachments-signed.py")" = e28e78c85cf88fe77725a9bc289b3996b5a5077f
    personal_candidate_pin=5c8b9db6587815abb3e737d238196d0a4b8963f1
    personal_post_pin=c65e1b51504cb2d8d20988c0dd89aed5cb3e85ae
    signed_titus_radio_sharing_probe=true
  elif [ "$version" = 20261215180052 ] || [ "$(basename "$candidate_migration")" = "${version}_shared_titus_personal_audio_attachments_clone_only_v1.sql" ]; then
    if [ "$version" = 20261215180052 ]; then
      test "$(basename "$candidate_migration")" = "${version}_shared_titus_radio_personal_audio_attachments_v1.sql"
      test "$(git -C "$completed_root" rev-parse HEAD)" = 830a7a320523d3ba29455b902ab8a90a2fc5f604
    else
      test "$(git -C "$completed_root" rev-parse HEAD)" = d2bfc379d26d11b8efdc667bf1e6ca59db699368
    fi
    test "$(git hash-object "$completed_root/candidates/titus_radio_personal_audio_attachments_v1/candidate.sql")" = 8a35644b603c1140471e5568c7c82c302fcfef89
    test "$(git hash-object "$completed_root/candidates/titus_radio_personal_audio_attachments_v1/postconditions.sql")" = 96c021fd9d18cf29cdff09bcb735aa363a3eceb1
    test "$(git hash-object "$completed_root/scripts/verify-titus-personal-audio-attachments-signed.py")" = 92b983ca4b0da5cfeedccf5ceb79467cc4a8be1b
    personal_candidate_pin=8a35644b603c1140471e5568c7c82c302fcfef89
    personal_post_pin=96c021fd9d18cf29cdff09bcb735aa363a3eceb1
    signed_titus_audio_attachments_probe=true
  elif [ "$version" = 20261215153947 ] || [ "$(basename "$candidate_migration")" = "${version}_shared_titus_ordinary_audio_clone_only_v1.sql" ]; then
    if [ "$version" = 20261215153947 ]; then
      test "$(basename "$candidate_migration")" = "${version}_shared_titus_radio_ordinary_personal_audio_v1.sql"
      test "$(git -C "$completed_root" rev-parse HEAD)" = fe249efa243f441f926e0d5990722b3a112605f2
    else
      test "$(git -C "$completed_root" rev-parse HEAD)" = 3e325f878bb40e6602d2b95d553487ce0d177bcf
    fi
    test "$(git hash-object "$completed_root/candidates/titus_radio_ordinary_personal_audio_v1/candidate.sql")" = a6706db6afcd12dbeaad077a5420618bdd32b3f9
    test "$(git hash-object "$completed_root/candidates/titus_radio_ordinary_personal_audio_v1/postconditions.sql")" = d9624bd2d70cabb32c0f8ad96ea45ad8795b40a8
    test "$(git hash-object "$completed_root/scripts/verify-titus-ordinary-personal-audio-signed.py")" = e61c752cb4163523a57d35a95e20e94b77d67797
    personal_candidate_pin=a6706db6afcd12dbeaad077a5420618bdd32b3f9
    personal_post_pin=d9624bd2d70cabb32c0f8ad96ea45ad8795b40a8
    signed_titus_ordinary_audio_probe=true
  elif [ "$version" = 20261215025717 ]; then
    test "$(basename "$candidate_migration")" = "${version}_shared_titus_person_first_integrated_v1.sql"
    test "$(git -C "$completed_root" rev-parse HEAD)" = 0b5c14e3aee95315d00341d55c48fbd50cd76609
  else
    test "$(basename "$candidate_migration")" = "${version}_shared_titus_person_first_clone_only_v1.sql"
    test "$(git -C "$completed_root" rev-parse HEAD)" = 6657188ba6be652ce13ce90de9d0e1497537898c
  fi
  if [ "$lane" != shared ] ||
     [ "$(git -C "$radio_worker_root" rev-parse HEAD)" != 9a39d1539ce8643798396b32f81e391497bc38e9 ] ||
     [ -n "$candidate_fixture" ] || [ -z "$candidate_validation" ] ||
     [ "$(git hash-object "$candidate_migration")" != "$personal_candidate_pin" ] ||
     [ "$(git hash-object "$candidate_validation")" != "$personal_post_pin" ] ||
     [ "$(git hash-object "$completed_root/candidates/radio_completed_publication_v1/candidate.sql")" != a45d80771e06f31152fc2f6f910c92442962bd14 ] ||
     [ "$(git hash-object "$completed_root/candidates/radio_completed_publication_v1/postconditions.sql")" != 0c51a762d0ddbe969368f19808d39b78b2ce5bd3 ] ||
     [ "$(git hash-object "$completed_root/scripts/verify-radio-completed-publication-signed.py")" != cfa6c82b235a4b31118051a55382feec3b5cb04c ] ||
     [ "$(git hash-object "$completed_root/candidates/titus_person_first_integrated_v1/candidate.sql")" != 9ad770c5628bfa4904da2c0bb32b3d35bf237940 ] ||
     [ "$(git hash-object "$completed_root/candidates/titus_person_first_integrated_v1/postconditions.sql")" != f2d4872647df558a14ed2ff75683316c9415e2a6 ] ||
     [ "$(git hash-object "$completed_root/scripts/verify-titus-person-first-signed.py")" != 49c5a7a1cde16d9305462bf4ca2ac6b7c01832e9 ] ||
     [ -n "${NOEL_CORE_DATABASE_URL:-}${DATABASE_URL:-}${SUPABASE_DB_URL:-}${SUPABASE_ACCESS_TOKEN:-}${SUPABASE_SERVICE_ROLE_KEY:-}${SUPABASE_SECRET_KEY:-}" ] ||
     [ "$(git hash-object "$completed_root/candidates/radio_completed_intake_v1/candidate.sql")" != dc4e30e80b3ff1868f3aa9d47a30cc4c39f8bb70 ] ||
     [ "$(git hash-object "$completed_root/candidates/radio_completed_intake_v1/postconditions.sql")" != cc56dabcb26e3a1f577a303bb2a3f3e5c9f7bd85 ] ||
     [ "$(git hash-object "$completed_root/scripts/verify-radio-completed-intake-signed.py")" != 8b284d70777faa707f8d47f0932cf53bbc6b760e ] ||
     [ "$(git hash-object "$completed_root/host/moonwell/completed_original_verifier.py")" != 4a865c191367f910ca93a37c8996a00742849a70 ] ||
     [ "$(git hash-object "$completed_root/host/moonwell/completed_media_verifier.py")" != 686df45cb1b975314e0daacc0de6abaff9883095 ] ||
     [ "$(git hash-object "$completed_root/host/moonwell/session_store.py")" != 4611afb9f0084473de984b699fb717c790a22dc7 ] ||
     [ "$(git hash-object "$completed_root/scripts/prepare-radio-signed-fixture-foundation.py")" != 0203cd7f1771228a95bab0ea2943dcc21a6e84ee ] ||
     [ "$(git hash-object "$completed_root/scripts/prepare-radio-native-artifact-fixture.py")" != f9416744a57c227c6645c0a69133ba9677a2e7e9 ] ||
     [ "$(git hash-object "$completed_root/scripts/validate-radio-publication-signed-http.py")" != 31deb85b1a6faa7e3c87b1c9f2b3c4310cce16f5 ] ||
     [ "$(git hash-object "$completed_root/scripts/validate-atlas-c1-signed-http.py")" != 1b82e698705e473280f1fc55b0e762bce243effb ] ||
     [ "$(git hash-object "$completed_root/candidates/radio_publication_circulation_v1/radio_online_release_written_retry_corrected_candidate.sql")" != 2bd472da68b0e2f12a3c543d1c6a44d69ef5beed ]; then
    echo 'REFUSE unpinned Person-first clone or hosted credentials' >&2
    exit 2
  fi
  command -v ffmpeg >/dev/null
  command -v ffprobe >/dev/null
  python3 "$completed_root/scripts/check-titus-person-first-assembly.py"
  python3 -m py_compile "$completed_root/scripts/verify-titus-person-first-signed.py"
  if [ "$signed_titus_radio_identity_probe" = true ]; then
    python3 -m py_compile "$completed_root/candidates/titus_radio_collection_identity_v1/signed_identity_witness.py"
  fi
  if [ "$signed_titus_radio_sharing_probe" = true ]; then
    python3 -m py_compile "$completed_root/candidates/titus_radio_listener_sharing_v1/signed_sharing_witness.py" "$completed_root/scripts/verify-titus-personal-audio-attachments-signed.py"
  elif [ "$signed_titus_audio_attachments_probe" = true ]; then
    python3 -m py_compile "$completed_root/scripts/verify-titus-personal-audio-attachments-signed.py"
  elif [ "$signed_titus_ordinary_audio_probe" = true ]; then
    python3 -m py_compile "$completed_root/scripts/verify-titus-ordinary-personal-audio-signed.py"
  fi
  signed_radio_completed_intake_probe=true
  signed_titus_person_first_probe=true
  phase="preflight"
fi

if [ "$version" = 20261214210410 ] || [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_shared_radio_completed_publication_clone_only_v1[.]sql$ ]]; then
  phase="completed publication exact source and media preflight"
  completed_root="$repo_root/candidate"
  radio_worker_root="$repo_root/radio-worker-proof"
  completed_expected_head=b685d78171196395258e905e464bd5af0d5390d2
  completed_expected_name="${version}_shared_radio_completed_publication_clone_only_v1.sql"
  if [ "$version" = 20261214210410 ]; then
    completed_expected_head=ce0680c59b23047a79c2f4f9e4acf77fab8eb445
    completed_expected_name="${version}_shared_radio_completed_publication_v1.sql"
  fi
  if [ "$lane" != shared ] ||
     [ "$(basename "$candidate_migration")" != "$completed_expected_name" ] ||
     [ "$(git -C "$completed_root" rev-parse HEAD)" != "$completed_expected_head" ] ||
     [ "$(git -C "$radio_worker_root" rev-parse HEAD)" != 9a39d1539ce8643798396b32f81e391497bc38e9 ] ||
     [ -n "$candidate_fixture" ] || [ -z "$candidate_validation" ] ||
     [ "$(git hash-object "$candidate_migration")" != a45d80771e06f31152fc2f6f910c92442962bd14 ] ||
     [ "$(git hash-object "$candidate_validation")" != 0c51a762d0ddbe969368f19808d39b78b2ce5bd3 ] ||
     [ "$(git hash-object "$completed_root/candidates/radio_completed_publication_v1/candidate.sql")" != a45d80771e06f31152fc2f6f910c92442962bd14 ] ||
     [ "$(git hash-object "$completed_root/candidates/radio_completed_publication_v1/postconditions.sql")" != 0c51a762d0ddbe969368f19808d39b78b2ce5bd3 ] ||
     [ "$(git hash-object "$completed_root/scripts/verify-radio-completed-publication-signed.py")" != cfa6c82b235a4b31118051a55382feec3b5cb04c ] ||
     [ -n "${NOEL_CORE_DATABASE_URL:-}${DATABASE_URL:-}${SUPABASE_DB_URL:-}${SUPABASE_ACCESS_TOKEN:-}${SUPABASE_SERVICE_ROLE_KEY:-}${SUPABASE_SECRET_KEY:-}" ] ||
     [ "$(git hash-object "$completed_root/candidates/radio_completed_intake_v1/candidate.sql")" != dc4e30e80b3ff1868f3aa9d47a30cc4c39f8bb70 ] ||
     [ "$(git hash-object "$completed_root/candidates/radio_completed_intake_v1/postconditions.sql")" != cc56dabcb26e3a1f577a303bb2a3f3e5c9f7bd85 ] ||
     [ "$(git hash-object "$completed_root/scripts/verify-radio-completed-intake-signed.py")" != 8b284d70777faa707f8d47f0932cf53bbc6b760e ] ||
     [ "$(git hash-object "$completed_root/host/moonwell/completed_original_verifier.py")" != 4a865c191367f910ca93a37c8996a00742849a70 ] ||
     [ "$(git hash-object "$completed_root/host/moonwell/completed_media_verifier.py")" != 686df45cb1b975314e0daacc0de6abaff9883095 ] ||
     [ "$(git hash-object "$completed_root/host/moonwell/session_store.py")" != 4611afb9f0084473de984b699fb717c790a22dc7 ] ||
     [ "$(git hash-object "$completed_root/scripts/prepare-radio-signed-fixture-foundation.py")" != 0203cd7f1771228a95bab0ea2943dcc21a6e84ee ] ||
     [ "$(git hash-object "$completed_root/scripts/prepare-radio-native-artifact-fixture.py")" != f9416744a57c227c6645c0a69133ba9677a2e7e9 ] ||
     [ "$(git hash-object "$completed_root/scripts/validate-radio-publication-signed-http.py")" != 31deb85b1a6faa7e3c87b1c9f2b3c4310cce16f5 ] ||
     [ "$(git hash-object "$completed_root/scripts/validate-atlas-c1-signed-http.py")" != 1b82e698705e473280f1fc55b0e762bce243effb ] ||
     [ "$(git hash-object "$completed_root/candidates/radio_publication_circulation_v1/radio_online_release_written_retry_corrected_candidate.sql")" != 2bd472da68b0e2f12a3c543d1c6a44d69ef5beed ]; then
    echo 'REFUSE unpinned completed publication clone or hosted credentials' >&2
    exit 2
  fi
  command -v ffmpeg >/dev/null
  command -v ffprobe >/dev/null
  ffmpeg -hide_banner -encoders >"$artifacts_dir/radio-completed-codec.log" 2>&1
  grep -q libmp3lame "$artifacts_dir/radio-completed-codec.log"
  python3 -m py_compile "$completed_root/scripts/verify-radio-completed-publication-signed.py" \
    "$completed_root/host/moonwell/completed_original_verifier.py" \
    "$completed_root/host/moonwell/completed_media_verifier.py" \
    >"$artifacts_dir/radio-completed-source.log" 2>&1
  signed_radio_completed_intake_probe=true
  signed_radio_completed_publication_probe=true
  phase="preflight"
fi

# Refuse the superseded uninstalled generated package rather than falling through to generic validation.
if [ "$(basename "$candidate_migration")" = "20261210221106_shared_transcript_outbound_worker_v1.sql" ]; then
  echo 'Retired outbound worker migration' >&2
  exit 2
fi
# Exact generated migration plus previously isolated-tested application code.
# All candidate code is pinned, only disposable localhost credentials are used.
if [ "$(basename "$candidate_migration")" = "20261214012642_shared_transcript_outbound_worker_v1.sql" ]; then
  numbered_held="$repo_root/outbound-proof/candidates/shared-transcript-outbound-worker-v1"
  numbered_native="$repo_root/outbound-proof/candidates/shared-listening-delivery-artifact-v1"
  if [ "$lane" != shared ] || \
     [ "$version" != 20261214012642 ] || \
     [ -n "$candidate_fixture" ] || \
     [ -z "$candidate_validation" ] || \
     [ -n "${NOEL_CORE_DATABASE_URL:-}${DATABASE_URL:-}${SUPABASE_DB_URL:-}${SUPABASE_ACCESS_TOKEN:-}${SUPABASE_SERVICE_ROLE_KEY:-}${SUPABASE_SECRET_KEY:-}" ] || \
     [ "$(git -C "$repo_root/candidate" rev-parse HEAD)" != bea51069fe11a4442499016640c5a37d0f3cb252 ] || \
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
  matrix_source="$repo_root/candidate/candidates/shared-titus-institution-delivery-rights-v1"
  schedule_source="$repo_root/candidate/candidates/shared-teaching-offering-occurrence-v1"
  schedule_discovery_correction="$repo_root/candidates/shared-teaching-offering-occurrence-v1/scheduled_discovery_transaction_mode.sql"
  runtime_root="$titus_institutional_classroom_matrix_root/candidates"
  expected_composition=965dbecfcc3010e4e0c933b229fefbae25b2fee1
  expected_schedule_name=shared_titus_scheduled_offering_delivery_clone_only_v1.sql
  expected_overlay_validator=edcc59a84890c0708bc5617c6996503c6fbab0f9
  expected_overlay_runner=650e590489d6a5e2a7b81be654cde96b05fb486d
  expected_overlay_participation=4d057865ab2b66e796edfb39d00c48b5d073e91e
  expected_schedule_probe=0150e5bf742c85ee3a5f00e1a09ac26d8cf7b0c3
  if [[ "$candidate_migration_name" == *_subject_correspondence_clone_only_v1.sql ]]; then
    # Historical pre-correction composition retained for provenance: expected_composition=d81fafd42e4165104f393226d24c3ed4825fe323
    expected_composition=90a7489ff0b032db091581b473b159d32e0881f9
    expected_schedule_name=shared_titus_scheduled_offering_delivery_subject_correspondence_clone_only_v1.sql
    expected_overlay_validator=5c41e016672461f175d8383ef6570571f85fcbe0
    expected_overlay_runner=599454f91fd083275ecf2b5f8362965a3044cd12
    expected_overlay_participation=4d057865ab2b66e796edfb39d00c48b5d073e91e
    expected_schedule_probe=3b8376caccfb55d49c0809778c128a74c3674854
  fi
  if [ "$titus_offering_capacity_probe" = true ]; then
    expected_overlay_validator=a2879b470441ea0147d7e94856d460c700b84fe0
    expected_overlay_runner=c91511149058263f330cfc335cc868268514c9b1
    expected_overlay_participation=7308cf4f97d963d0c4de25538ce80049ba72e539
    expected_schedule_probe=66c919981be177f02495960ec569bd9a85aeb85c
  fi
  if [ "$lane" != shared ] ||
     [ "$candidate_migration_name" != "${version}_${expected_schedule_name}" ] ||
     [ "$(git hash-object "$candidate_migration")" != "$expected_composition" ] ||
     [ "${candidate_validation:-}" != "$matrix_source/postconditions.sql" ] ||
     [ -n "${candidate_fixture:-}" ] ||
     [ "$(git -C "$repo_root/candidate" rev-parse HEAD)" != 839b36dc9dfcfb6aab47998875ceb0ba295d1bad ] ||
     [ "$(git -C "$repo_root/candidate" merge-base --is-ancestor 4e0585e1db414365db3f4fd957548cb64acf2d9b HEAD; echo $?)" != 0 ] ||
     [ "$(git hash-object "$matrix_source/postconditions.sql")" != b5bf3a3c1c7bc19343e938e511228574a54ba6d5 ] ||
     [ "$(git hash-object "$matrix_source/run_institution_scenario.mjs")" != c0009cff32cab4fc39b36964bc8a952a19b811ae ] ||
     [ "$(git hash-object "$matrix_source/validate-titus-institution-signed-local.py")" != edcc59a84890c0708bc5617c6996503c6fbab0f9 ] ||
     [ "$(git hash-object "$matrix_source/signed_participation_probe.mjs")" != 9f84a64023b019c85d07926b838bc730139d9333 ] ||
     [ "$(git hash-object "$matrix_source/signed_institution_setup.mjs")" != d5d5fe944f42085a3c4d3acfd9e7f88a4d935aae ] ||
     [ "$(git hash-object "$matrix_source/signed_rights_probe.mjs")" != 8aa046c83718bb9aea6d1bfadb9d27a5c8b4cc38 ] ||
     [ "$(git hash-object "$repo_root/candidate/scripts/validate-atlas-c1-signed-http.py")" != 1b82e698705e473280f1fc55b0e762bce243effb ] ||
     [ "$(git hash-object "$runtime_root/shared-titus-institution-delivery-rights-v1/signed_institution_setup.mjs")" != a96dff6c1bb5932abbb66a89c5d6cb76be470307 ] ||
     [ "$(git hash-object "$runtime_root/shared-titus-institution-delivery-rights-v1/signed_rights_probe.mjs")" != 8aa046c83718bb9aea6d1bfadb9d27a5c8b4cc38 ] ||
     [ "$(git hash-object "$titus_institutional_classroom_matrix_root/scripts/validate-atlas-c1-signed-http.py")" != 1b82e698705e473280f1fc55b0e762bce243effb ] ||
     [ "$(git hash-object "$titus_institutional_classroom_matrix_root/scripts/titus-schedule-class-outline.mjs")" != 795dbf7d72ac7cf9e64e047cab2bf3e4eebbb0ef ] ||
     [ "$(git hash-object "$schedule_source/candidate.sql")" != 6f530d5ad125d074a69eaf6b9dcd411bc586da2b ] ||
     [ "$(git hash-object "$schedule_source/fixture.json")" != 0b6124ee5aaba39dfce8c34e98f4af51d5b4db47 ] ||
     [ "$(git hash-object "$schedule_source/signed_schedule_probe.mjs")" != 0150e5bf742c85ee3a5f00e1a09ac26d8cf7b0c3 ] ||
     [ "$(git hash-object "$schedule_discovery_correction")" != b3de1f95ff36cf3a46315ad276e90e4c71d5a445 ] ||
     [ "$(git hash-object "$schedule_source/schedule_contract.test.mjs")" != c6550155134b135581703717dde1a1f536afc4ae ] ||
     [ "$(git hash-object "$runtime_root/shared-titus-institution-delivery-rights-v1/run_institution_scenario.mjs")" != "$expected_overlay_runner" ] ||
     [ "$(git hash-object "$runtime_root/shared-titus-institution-delivery-rights-v1/signed_participation_probe.mjs")" != "$expected_overlay_participation" ] ||
     [ "$(git hash-object "$runtime_root/shared-titus-institution-delivery-rights-v1/validate-titus-institution-signed-local.py")" != "$expected_overlay_validator" ] ||
     [ "$(git hash-object "$runtime_root/shared-teaching-offering-occurrence-v1/candidate.sql")" != 6f530d5ad125d074a69eaf6b9dcd411bc586da2b ] ||
     [ "$(git hash-object "$runtime_root/shared-teaching-offering-occurrence-v1/fixture.json")" != 0b6124ee5aaba39dfce8c34e98f4af51d5b4db47 ] ||
     [ "$(git hash-object "$runtime_root/shared-teaching-offering-occurrence-v1/signed_schedule_probe.mjs")" != "$expected_schedule_probe" ] ||
     [ -n "${NOEL_CORE_DATABASE_URL:-}${DATABASE_URL:-}${SUPABASE_DB_URL:-}${SUPABASE_ACCESS_TOKEN:-}${SUPABASE_SERVICE_ROLE_KEY:-}${SUPABASE_SECRET_KEY:-}" ]; then
    echo 'Refuse unpinned or privileged scheduled Offering delivery proof.' >&2
    exit 2
  fi
  signed_titus_institutional_classroom_matrix=true
  titus_scheduled_offering=true
  if [ "$titus_offering_capacity_probe" = true ]; then
    capacity_source="$titus_institutional_classroom_matrix_root/candidates/shared-titus-institution-offering-capacity-v1"
    if [ "$universal_recurrence_proof" != true ] ||
       [ "$(git hash-object "$candidate_migration")" != 90a7489ff0b032db091581b473b159d32e0881f9 ] ||
       [ ! -d "$capacity_source" ] ||
       [ "$(git hash-object "$capacity_source/capacity.sql")" != 369c71ae8500b7674a9699e3fa713a54c12a1467 ] ||
       [ "$(git hash-object "$capacity_source/postconditions.sql")" != 6ef8f7bfae168e8af82f60650482570cf7334fd2 ] ||
       [ "$(git hash-object "$capacity_source/postconditions.pg17-fixture.sql")" != 4bb077de506c5581557603748ff3e3e676d5b91b ] ||
       [ "$(git hash-object "$capacity_source/postconditions.pg17.test.py")" != 470c13a5c8fa030a7113f82c9f420aa060257919 ] ||
       [ "$(sha256sum "$capacity_source/capacity.sql" | cut -d' ' -f1)" != c27dc4211395fe81c4e075d649fc99e93143a3448d91be29d55235a1ced10ad3 ] ||
       [ "$(sha256sum "$capacity_source/postconditions.sql" | cut -d' ' -f1)" != 731bd24c19fbab259020dd87fe13161de5b68b479ea698012d28407f7dca4887 ] ||
       [ "$(git hash-object "$capacity_source/signed_capacity_probe.mjs")" != 47aba2044daba6eeb481f6d0d8a36f7784ccf9c8 ] ||
       [ "$(git hash-object "$capacity_source/run_signed_capacity_clone.mjs")" != b3ad6a38c2e1bd4e15604eaf205ee7ffb6a4a854 ] ||
       [ "$(git hash-object "$capacity_source/prepare_signed_capacity_learners.mjs")" != ad9affeac0e72fedb224be5056e694376c7a7833 ] ||
       [ "$(git hash-object "$capacity_source/capacity_contract.test.mjs")" != ba1872810cf39ca51d22a3204e8c080199087a29 ] ||
       [ "$(git hash-object "$capacity_source/signed_capacity_probe.strict.test.mjs")" != 73ab8ccce4747c4b7d1faa10ac026f00b82c8693 ] ||
       [ "$(git hash-object "$capacity_source/signed_capacity_probe.strict.fixture.mjs")" != e57b7e1649a4e35eab2dd12f15ec286f0b11a979 ] ||
       [ "$(git hash-object "$repo_root/scripts/test-titus-offering-capacity-connected.mjs")" != e7861d7bb18c0b5e2490dc70811647e79e1d9d47 ] ||
       [ "$(git hash-object "$capacity_source/two_phase_runner.strict.test.mjs")" != 53ec8977ee188109fd88b0ba651bd372479f396c ] ||
       [ "$(git hash-object "$runtime_root/shared-titus-institution-delivery-rights-v1/run_institution_scenario.mjs")" != c91511149058263f330cfc335cc868268514c9b1 ] ||
       [ "$(git hash-object "$runtime_root/shared-titus-institution-delivery-rights-v1/validate-titus-institution-signed-local.py")" != a2879b470441ea0147d7e94856d460c700b84fe0 ] ||
       [ "$(git hash-object "$runtime_root/shared-titus-institution-delivery-rights-v1/signed_participation_probe.mjs")" != 7308cf4f97d963d0c4de25538ce80049ba72e539 ] ||
       [ "$(git hash-object "$runtime_root/shared-teaching-offering-occurrence-v1/signed_schedule_probe.mjs")" != 66c919981be177f02495960ec569bd9a85aeb85c ]; then
      echo 'Refuse capacity proof without exact two-phase source pins and accepted Track C composition.' >&2
      exit 2
    fi
  elif [ "$(basename "$candidate_migration")" != "${version}_shared_titus_scheduled_offering_delivery_subject_correspondence_clone_only_v1.sql" ] &&
       [ "$universal_recurrence_proof" = true ]; then
    echo 'Refuse recurrence-only scope from being relabelled as a capacity proof.' >&2
    exit 2
  fi
  if [[ "$candidate_migration_name" == *_subject_correspondence_clone_only_v1.sql ]]; then
    if [ "$universal_recurrence_proof" != true ] ||
       [ -z "${VALIDATOR_HEAD:-}" ] ||
       [ "$(git -C "$repo_root" rev-parse HEAD)" != "$VALIDATOR_HEAD" ]; then
      echo 'Refuse corrected schedule composition without the exact captured validator HEAD.' >&2
      exit 2
    fi
    python3 "$repo_root/scripts/verify-exact-git-provenance.py" \
      --source-repo "$repo_root/recurrence-correction" \
      --source-commit e8377482ce37cba6f27b70fa63d97bb20f5b66aa \
      --admitted-repo "$repo_root" \
      --admitted-commit f49b576335ec8cabc2b2371f34066b080c70ad65 \
      --validator-commit "$VALIDATOR_HEAD" \
      --source-pin candidates/shared-atlas-ledger-recurrence-subject-correspondence-v1/candidate.sql=a6c87d586cd1205583ac1b430de90a0a241f1844 \
      --pin candidates/shared-atlas-ledger-recurrence-subject-correspondence-v1/reproduction.sql=f8cb04cd4b42fde27347b559aec6777ad120c5e5 \
      --pin candidates/shared-atlas-ledger-recurrence-subject-correspondence-v1/postconditions.sql=f37480189b098a52e43533155987e34517192a29
    python3 "$repo_root/scripts/verify-exact-git-provenance.py" \
      --source-repo "$repo_root/recurrence-correction" \
      --source-commit e8377482ce37cba6f27b70fa63d97bb20f5b66aa \
      --admitted-repo "$repo_root" \
      --admitted-commit 16f9cef372fd3aad28f70a247c7331ea022167bf \
      --validator-commit "$VALIDATOR_HEAD" \
      --source-pin candidates/shared-atlas-ledger-recurrence-subject-correspondence-v1/candidate.sql=a6c87d586cd1205583ac1b430de90a0a241f1844 \
      --pin candidates/shared-atlas-ledger-recurrence-subject-correspondence-v1/reproduction_v2.sql=541874a36566e527e909ab8e0144efd5298a413f \
      --pin candidates/shared-atlas-ledger-recurrence-subject-correspondence-v1/postconditions_v2.sql=41ed2468526c71461228a7c84ddc24e910208454
  elif [ "$universal_recurrence_proof" = true ]; then
    echo 'Refuse universal recurrence proof outside the exact corrected schedule composition.' >&2
    exit 2
  fi
fi

if [ "$universal_recurrence_proof" = true ] &&
   [[ ! "$(basename "$candidate_migration")" =~ ^[0-9]{14}_shared_titus_scheduled_offering_delivery_subject_correspondence_clone_only_v1[.]sql$ ]]; then
  echo 'Refuse universal recurrence proof outside the exact corrected schedule composition.' >&2
  exit 2
fi

# Released baseline: use the production schema snapshot and no candidate DDL.
if [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_shared_sk101_released_draft_fence_clone_only_v1[.]sql$ ]]; then
  sk101_draft_fence_probe="$repo_root/candidate/candidates/shared-sk101-standing-management-v1/validate-released-draft-fence.py"
  if [ "$lane" != shared ] ||
     [ "$(git hash-object "$candidate_migration")" != e0ac49d1ecfb8f96f2418b1a87e1d20e587d9d0f ] ||
     [ "$(git hash-object "$sk101_draft_fence_probe")" != 18e5106a92441eede31c5ca911c643e1b2bc0a34 ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-c1-signed-http.py")" != 1b82e698705e473280f1fc55b0e762bce243effb ] ||
     [ -n "${NOEL_CORE_DATABASE_URL:-}${DATABASE_URL:-}${SUPABASE_DB_URL:-}${SUPABASE_ACCESS_TOKEN:-}${SUPABASE_SERVICE_ROLE_KEY:-}${SUPABASE_SECRET_KEY:-}" ]; then
    echo 'Refuse SK101 released draft-fence proof without exact isolated inputs.' >&2
    exit 2
  fi
  signed_sk101_draft_fence_probe=true
fi

# Independent operational anchor: same local Auth/REST footprint, exact held packet.
if [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_shared_atlas_operational_connection_clone_only_v1[.]sql$ ]]; then
  operational_dir="$repo_root/candidate/candidates/atlas-operational-discovery-v1"
  sk101_standing_management_probe="$operational_dir/validate-independent-connection.py"
  if [ "$lane" != shared ] || [ -n "$candidate_fixture" ] || [ -z "$candidate_validation" ] ||
     [ "$(git -C "$repo_root/candidate" rev-parse HEAD)" != d8193f866374da7ebf8ee84b1e11565cbf7e3cd2 ] ||
     [ "$(git hash-object "$operational_dir/ledger_scope_held.sql")" != ca4808ee8c3a2d434bdf455758d283f4f3537020 ] ||
     [ "$(git hash-object "$operational_dir/coexistence_held.sql")" != 391d660a37fdc0564de4a4e8854e22d9f7bb659d ] ||
     [ "$(git hash-object "$operational_dir/connection_anchor_held.sql")" != f3a1b6b767689c3456a78ddd7303b52a0263924c ] ||
     [ "$(git hash-object "$operational_dir/postconditions_held.sql")" != 3d9422cbf5e203cd46ce07024cdfba0c7a767106 ] ||
     [ "$(git hash-object "$operational_dir/coexistence_postconditions_held.sql")" != 4968272975b6f19455b54fe189387cd5ab604b5a ] ||
     [ "$(git hash-object "$operational_dir/connection_anchor_postconditions_held.sql")" != b1691d1459a2bbe71409f5f30f9c6906b043c0aa ] ||
     [ "$(git hash-object "$operational_dir/validate-independent-connection.py")" != e513235e64dbcf9ea8fe851b75c93146ebadc43f ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-c1-signed-http.py")" != 1b82e698705e473280f1fc55b0e762bce243effb ] ||
     [ -n "${NOEL_CORE_DATABASE_URL:-}${DATABASE_URL:-}${SUPABASE_DB_URL:-}${SUPABASE_ACCESS_TOKEN:-}${SUPABASE_SERVICE_ROLE_KEY:-}${SUPABASE_SECRET_KEY:-}" ]; then
    echo 'Refuse operational connection proof without exact isolated inputs.' >&2
    exit 2
  fi
  cmp "$candidate_migration" <(cat "$operational_dir/ledger_scope_held.sql" "$operational_dir/coexistence_held.sql" "$operational_dir/connection_anchor_held.sql")
  cmp "$candidate_validation" <(cat "$operational_dir/postconditions_held.sql" "$operational_dir/coexistence_postconditions_held.sql" "$operational_dir/connection_anchor_postconditions_held.sql")
  signed_sk101_standing_management_probe=true
fi

# Standing management: admit only immutable clone candidate inputs.
if [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_shared_sk101_standing_management_clone_only_v1[.]sql$ ]]; then
  sk101_standing_management_probe="$repo_root/candidate/candidates/shared-sk101-standing-management-v1/validate-standing-management.py"
  if [ "$lane" != shared ] ||
     [ "$(git -C "$repo_root/candidate" rev-parse HEAD)" != 7dd1f2bd3adb6abf6020f754e196f3bcdb7a8483 ] ||
     [ "$(git hash-object "$candidate_migration")" != 8b1d9fff57ba821a0302cc156070f0a0eb9cb2d7 ] ||
     [ "$(git hash-object "$sk101_standing_management_probe")" != dee7a1b526c195be9260b0f70bd0b13c5c05d94b ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-c1-signed-http.py")" != 1b82e698705e473280f1fc55b0e762bce243effb ] ||
     [ -n "${NOEL_CORE_DATABASE_URL:-}${DATABASE_URL:-}${SUPABASE_DB_URL:-}${SUPABASE_ACCESS_TOKEN:-}${SUPABASE_SERVICE_ROLE_KEY:-}${SUPABASE_SECRET_KEY:-}" ]; then
    echo 'Refuse SK101 standing management proof without exact isolated inputs.' >&2
    exit 2
  fi
  signed_sk101_standing_management_probe=true
fi

# Exact numbered independent connection rehearsal: same already-passed signed probe.
if [[ "$(basename "$candidate_migration")" = 20261209044356_shared_atlas_operational_connection_v1.sql ]]; then
  sk101_standing_management_probe="$repo_root/scripts/validate-atlas-operational-connection-numbered.py"
  if [ "$lane" != shared ] || [ -n "$candidate_fixture" ] || [ -z "$candidate_validation" ] ||
     [ "$(git -C "$repo_root/candidate" rev-parse HEAD)" != d6afca3377c7175d8ca090ee24877c0b0d3d4f07 ] ||
     [ "$(git hash-object "$candidate_migration")" != a08ddff9e7fbe5e68819c9e99626c4bb9b5fcf22 ] ||
     [ "$(git hash-object "$candidate_validation")" != 1ac965366168b8fe903017c3b72ffe3f750c9663 ] ||
     [ "$(git hash-object "$sk101_standing_management_probe")" != e513235e64dbcf9ea8fe851b75c93146ebadc43f ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-c1-signed-http.py")" != 1b82e698705e473280f1fc55b0e762bce243effb ] ||
     [ -n "${NOEL_CORE_DATABASE_URL:-}${DATABASE_URL:-}${SUPABASE_DB_URL:-}${SUPABASE_ACCESS_TOKEN:-}${SUPABASE_SERVICE_ROLE_KEY:-}${SUPABASE_SECRET_KEY:-}" ]; then
    echo 'Refuse numbered operational connection proof without exact isolated inputs.' >&2
    exit 2
  fi
  signed_sk101_standing_management_probe=true
fi

# Exact numbered SK101 rehearsal uses the same disposable signed probe path.
if [[ "$(basename "$candidate_migration")" = 20261203021156_shared_sk101_standing_management_v1.sql ]]; then
  sk101_standing_management_probe="$repo_root/scripts/validate-sk101-standing-numbered.py"
  if [ "$lane" != shared ] || [ -n "$candidate_fixture" ] || [ -z "$candidate_validation" ] ||
     [ "$(git -C "$repo_root/candidate" rev-parse HEAD)" != 6274e249fddcb518da9a6bf70e3d393ebf5e30ee ] ||
     [ "$(git hash-object "$candidate_migration")" != 8b1d9fff57ba821a0302cc156070f0a0eb9cb2d7 ] ||
     [ "$(git hash-object "$candidate_validation")" != 88f760093c33b3da02f4293e913c571ff77cf9eb ] ||
     [ "$(git hash-object "$sk101_standing_management_probe")" != 4ad8300b3804f85648aea2ee33c162ed1aeea073 ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-c1-signed-http.py")" != 1b82e698705e473280f1fc55b0e762bce243effb ] ||
     [ -n "${NOEL_CORE_DATABASE_URL:-}${DATABASE_URL:-}${SUPABASE_DB_URL:-}${SUPABASE_ACCESS_TOKEN:-}${SUPABASE_SERVICE_ROLE_KEY:-}${SUPABASE_SECRET_KEY:-}" ]; then
    echo 'Refuse numbered SK101 rehearsal without exact isolated inputs.' >&2
    exit 2
  fi
  signed_sk101_standing_management_probe=true
fi

# Exact admission transition. Keep the previously released management SQL in the schema snapshot.
if [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_shared_sk101_management_admission_clone_only_v1[.]sql$ ]]; then
  sk101_admission_probe="$repo_root/candidate/candidates/shared-sk101-management-admission-v1/validate-management-admission-signed-http.py"
  if [ "$lane" != shared ] ||
     [ "$(git hash-object "$candidate_migration")" != 54ae5e06377a229530807f01a4878bc52ff4a8f7 ] ||
     [ "$(git hash-object "$sk101_admission_probe")" != ab8edf9cfcc4320c4e216e37d986f71ac1dc7b17 ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-c1-signed-http.py")" != 1b82e698705e473280f1fc55b0e762bce243effb ] ||
     [ -n "${NOEL_CORE_DATABASE_URL:-}${DATABASE_URL:-}${SUPABASE_DB_URL:-}${SUPABASE_ACCESS_TOKEN:-}${SUPABASE_SERVICE_ROLE_KEY:-}${SUPABASE_SECRET_KEY:-}" ]; then
    echo 'Refuse SK101 admission proof without exact isolated inputs.' >&2
    exit 2
  fi
  signed_sk101_admission_probe=true
fi

# Exact owner-held SK101 management proof, disposable clone only. The
# protected resolver and this local guard must agree on every immutable input.
if [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_shared_sk101_course_management_clone_only_v1[.]sql$ ]] &&
   [ -f "$repo_root/candidate/candidates/shared-sk101-course-management-v1/candidate.sql" ]; then
  if [ "$lane" != shared ] || [ -z "$candidate_fixture" ] || [ -z "$candidate_validation" ] ||
     [ "$(git hash-object "$candidate_migration")" != 146caf904994e738200f5d79b981d7fdf3942f87 ] ||
     [ "$(git hash-object "$repo_root/candidate/candidates/shared-sk101-course-management-v1/candidate.sql")" != 146caf904994e738200f5d79b981d7fdf3942f87 ] ||
     [ "$(git hash-object "$candidate_fixture")" != 3f05af628dc4df7f8c483947f77c9996aa9655b3 ] ||
     [ "$(git hash-object "$candidate_validation")" != a7e5fd416d3ebb490fcfb57827adef58a1749a4f ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-sk101-course-management-signed-http.py")" != 19db2b16772539a884437801758a15ee6a16db00 ] ||
     [ -n "${NOEL_CORE_DATABASE_URL:-}${DATABASE_URL:-}${SUPABASE_DB_URL:-}${SUPABASE_ACCESS_TOKEN:-}${SUPABASE_SERVICE_ROLE_KEY:-}${SUPABASE_SECRET_KEY:-}" ]; then
    echo 'Refuse SK101 management proof without exact isolated package and signed harness.' >&2
    exit 2
  fi
  python3 - "$repo_root/scripts/validate-production-schema-clone.sh" "$repo_root/scripts/validate-sk101-course-management-signed-http.py" <<'PY'
import pathlib, sys
shell = pathlib.Path(sys.argv[1]).read_text()
harness = pathlib.Path(sys.argv[2]).read_text()
for required in (
    'signed_sk101_course_management_probe=false',
    'signed_sk101_course_management_probe=true',
    'shared-sk101-course-management-v1/candidate.sql',
    '146caf904994e738200f5d79b981d7fdf3942f87',
    '3f05af628dc4df7f8c483947f77c9996aa9655b3',
    'a7e5fd416d3ebb490fcfb57827adef58a1749a4f',
    '19db2b16772539a884437801758a15ee6a16db00',
):
    if required not in shell:
        raise SystemExit("SK101 source-contract missing: " + required)
def marker(name):
    return "phase=" + chr(34) + name + chr(34)
fixture = shell.rindex(marker("candidate validation fixture application"))
application = shell.rindex(marker("candidate migration application"))
postconditions = shell.rindex(marker("candidate migration postconditions"))
probe = shell.rindex(marker("independent signed SK101 Course-management matrix"))
if not (fixture < application < postconditions < probe):
    raise SystemExit("SK101 setup ordering must be fixture -> migration -> postconditions -> signed probe")
if 'email=f"atlas-c1-sk101-management-{label}@example.invalid"' not in harness:
    raise SystemExit("SK101 GoTrue fixture login convention is not atlas-c1 prefixed")
for login in ("sk101-management-owner", "sk101-management-outsider"):
    if f'auth.sign_in(api,anon,"{login}")' not in harness:
        raise SystemExit("SK101 signed login convention missing: " + login)
PY
  signed_sk101_course_management_probe=true
fi

# Exact signed Storage proof, never a generated production migration.
if [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_shared_generated_listening_storage_signed_clone_only_v1[.]sql$ ]]; then
  listening_dir="$repo_root/candidates/shared-listening-delivery-artifact-v1"
  listening_proof="$listening_dir/verify_generated_listening_storage_signed.py"
  listening_completion="$listening_dir/generated_production_completion_candidate.sql"
  listening_staging="$listening_dir/generated_listening_storage_candidate.sql"
  listening_original="$listening_dir/manuscript_original_registration_candidate.sql"
  if [ "$lane" != shared ] || [ -n "$candidate_fixture" ] || [ -n "$candidate_validation" ] ||
     [ -n "${NOEL_CORE_DATABASE_URL:-}${DATABASE_URL:-}${SUPABASE_DB_URL:-}${SUPABASE_ACCESS_TOKEN:-}${SUPABASE_SERVICE_ROLE_KEY:-}${SUPABASE_SECRET_KEY:-}" ] ||
     [ "$(git hash-object "$listening_completion")" != 1c7b398136b399983b1acdb2712b70958761d768 ] ||
     [ "$(git hash-object "$listening_staging")" != 106268970a69c33c5a8d30d737e5d98af807ccfa ] ||
     [ "$(git hash-object "$listening_original")" != de89478c094719912a9ac145af28e01186584c32 ] ||
     [ "$(git hash-object "$listening_proof")" != e7d3f38887ea1419940bf371f1dbb8aea7b16455 ] ||
     ! cmp -s "$candidate_migration" <(cat "$listening_completion" "$listening_original" "$listening_staging"); then
    echo 'Refuse without exact held generated listening SQL and signed proof.' >&2; exit 2
  fi
  signed_generated_listening_storage_probe=true
fi

# Exact title proof, only on the protected schema-only disposable clone.
if [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_shared_teaching_object_title_clone_only_v1[.]sql$ ]]; then
  if [ "$lane" != shared ] || [ -n "$candidate_fixture" ] || [ -n "$candidate_validation" ] ||
     [ "$(git hash-object "$candidate_migration")" != 6c7f9387c9cda8014762f8c3f7678c87e993cf1a ] ||
     [ ! -s "$repo_root/scripts/validate-titus-object-title-signed-http.py" ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-titus-object-title-signed-http.py")" != 761059e2029f7238ac619d3409d969c8b2a3f8eb ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-c1-signed-http.py")" != 1b82e698705e473280f1fc55b0e762bce243effb ]; then
    echo "Exact held title source and signed local probe required." >&2
    exit 2
  fi
  signed_titus_object_title_probe=true
fi

# ACCESS-03A: exact synthetic retirement candidate, never a release lane.
# The signed proof only accepts a synthetic postcondition and local fixture.
if [ "$lane" = "atlas" ] &&
   [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_atlas_access03_zone_direct_reader_retirement_clone_only_v1[.]sql$ ]]; then
  if [ -z "$candidate_fixture" ] || [ -z "$candidate_validation" ] ||
     [ ! -s "$repo_root/scripts/validate-atlas-access03-zone-retirement-signed-http.py" ]; then
    echo "ACCESS-03A signed clone needs a fictional fixture and trusted probe." >&2
    exit 2
  fi
  signed_access03_zone_retirement_probe=true
fi

# ACCESS-02: exact scratch-only signed My Work native relevance matrix.
# This name is NOT a versioned production release migration. No implicit
# signed acceptance is enabled for any other Atlas source.
if [ "$lane" = "atlas" ] &&
   [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_atlas_access02_my_work_relevance_signed_clone_only_v1[.]sql$ ]]; then
  if [ -z "$candidate_fixture" ] || [ -z "$candidate_validation" ] ||
     [ ! -s "$repo_root/scripts/validate-atlas-access02-my-work-signed-http.py" ]; then
    echo "ACCESS-02 signed clone requires exact synthetic fixture, postconditions and trusted test." >&2
    exit 2
  fi
  signed_access02_my_work_probe=true
fi

# ACCESS-01 single named test-only signed disposable clone, not a release lane.
if [ "$lane" = "atlas" ] &&
   [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_atlas_access01_event_choices_signed_clone_only_v1[.]sql$ ]]; then
  if [ -z "$candidate_fixture" ] || [ -z "$candidate_validation" ] ||
     [ ! -s "$repo_root/scripts/validate-atlas-access01-event-choices-signed-http.py" ]; then
    echo "ACCESS-01 signed clone requires exact fixture, postconditions and trusted signed test." >&2
    exit 2
  fi
  signed_access01_event_choices_probe=true
fi

# Exact Venue/Flower shared-use signed test. No production path: this probe
# requires the named scratch-only candidate, DML fixture and postconditions.
# Temporary public transport is permitted only within that disposable clone.
if [ "$lane" = "atlas" ] &&
   [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_atlas_venue_bed_shared_use_signed_clone_only_v1[.]sql$ ]]; then
  if [ -z "$candidate_fixture" ] || [ -z "$candidate_validation" ]; then
    echo "Venue Bed signed proof requires a fictional fixture and source postconditions." >&2
    exit 2
  fi
  if [ ! -s "scripts/validate-atlas-venue-bed-signed-http.py" ]; then
    echo "Venue Bed signed proof requires the immutable held local HTTP test source." >&2
    exit 2
  fi
  signed_venue_bed_probe=true
fi

# One exact generated mail permission candidate needs true signed Auth+REST.
if [ "$lane" = "atlas" ] &&
   [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_atlas_communication_person_mail_read_window_v2[.]sql$ ]]; then
  if [ -z "$candidate_validation" ]; then
    echo "Mail source requires postconditions plus genuine signed acceptance." >&2
    exit 2
  fi
  signed_person_mail_probe=true
fi
# A distinct disposable Person/Event/Company Work source proof.
# Never substitute SQL-only role claims or an absent HTTP endpoint for 42501.
if [ "$lane" = "atlas" ] &&
   [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_atlas_unified_today_event_disclosure_work_authority_v1[.]sql$ ]]; then
  if [ -z "$candidate_fixture" ] || [ -z "$candidate_validation" ]; then
    echo "Unified Today privacy and scheduling require disposable fixture/postconditions." >&2
    exit 2
  fi
  signed_unified_today_p0_probe=true
fi

# Signed local governor self-assignment of existing original decomposed Work.
# Only its exact generated migration can invoke this candidate-specific proof.
if [ "$lane" = "atlas" ] &&
   [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_atlas_work_self_assignment_native_v1[.]sql$ ]]; then
  if [ -z "$candidate_fixture" ] || [ -z "$candidate_validation" ]; then
    echo "Native Work self-assignment requires fictional fixture/postconditions." >&2
    exit 2
  fi
  signed_work_self_assignment_probe=true
fi

# Exact held native-intake candidate, local clone only, never a release version.
if [ "$lane" = "atlas" ] &&
   [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_atlas_native_intake_responsibility_clone_only_v1[.]sql$ ]]; then
  native_intake_proof="$repo_root/candidates/atlas/native_intake_responsibility_v1/validate_signed_intake_responsibility.py"
  if [ -z "$candidate_fixture" ] || [ -z "$candidate_validation" ] ||
     [ ! -s "$native_intake_proof" ] ||
     [ "$(git hash-object "$candidate_migration")" != 5fc59a4d3c3d24083037456bf3c488ae9318f3b6 ] ||
     [ "$(git hash-object "$candidate_validation")" != dd1eb5d643926de75c4c4242bab490f336a2cdb4 ] ||
     [ "$(git hash-object "$candidate_fixture")" != c5d72cc137dbf5c85ca6bdda1f4cf98d057de501 ] ||
     [ "$(git hash-object "$native_intake_proof")" != 57629753679565be0f7e0f5dabbc3c11d28de892 ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-c1-signed-http.py")" != 1b82e698705e473280f1fc55b0e762bce243effb ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-work-prerequisite-signed-http.py")" != eb3bbfb45848a7fca90cc503e153f1451d8d7471 ]; then
    echo "Native intake proof requires exact reviewed source and synthetic fixture." >&2
    exit 2
  fi
  signed_native_intake_responsibility_probe=true
fi

# Exact held native-work-journal candidate, local clone only, never a release version.
if [ "$lane" = "atlas" ] &&
   [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_atlas_native_work_journal_clone_only_v1[.]sql$ ]]; then
  native_work_journal_proof="$repo_root/candidates/atlas/native_work_record_and_journal_v1/validate_signed_native_work_journal.py"
  if [ -z "$candidate_fixture" ] || [ -z "$candidate_validation" ] ||
     [ ! -s "$native_work_journal_proof" ] ||
     [ "$(git hash-object "$candidate_migration")" != b3b0665e0bdbc535e523a48a0a7983bf8cb26bfe ] ||
     [ "$(git hash-object "$candidate_validation")" != 53997b95d3ae427a996c5101a2513d397ac1c002 ] ||
     [ "$(git hash-object "$candidate_fixture")" != 545fbce53ef2bafba2c83cacabea5dc6f28759ef ] ||
     [ "$(git hash-object "$native_work_journal_proof")" != 4ea6883b021cbb9e573c13281fd2ca3bd5ed461e ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-c1-signed-http.py")" != 1b82e698705e473280f1fc55b0e762bce243effb ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-work-prerequisite-signed-http.py")" != eb3bbfb45848a7fca90cc503e153f1451d8d7471 ]; then
    echo "Native intake proof requires exact reviewed source and synthetic fixture." >&2
    exit 2
  fi
  signed_native_work_journal_probe=true
fi

# W07 exact scratch-only original Work comments, never a released migration.
if [ "$lane" = "atlas" ] &&
   [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_atlas_native_original_work_comments_signed_clone_only_v1[.]sql$ ]]; then
  if [ -z "$candidate_fixture" ] || [ -z "$candidate_validation" ] ||
     [ ! -s "$repo_root/scripts/validate-atlas-native-original-work-comments-signed-http.py" ]; then
    echo "W07 requires a synthetic fixture, postconditions and signed local script." >&2
    exit 2
  fi
  signed_native_original_work_comments_probe=true
fi

# Exact signed native progress for one original personal Task, local clone only.
if [ "$lane" = "atlas" ] &&
   [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_atlas_personal_task_progress_signed_clone_only_v1[.]sql$ ]]; then
  if [ -z "$candidate_fixture" ] || [ -z "$candidate_validation" ]; then
    echo "Signed personal progress requires fictional fixture and postconditions." >&2
    exit 2
  fi
  signed_personal_task_progress_probe=true
fi

# Exact ordinary native Work repair and independent signed test. Clone only.
ordinary_native_work_proof="$repo_root/candidates/atlas/atlas_personal_connected_task_creation_v1/validate_signed_ordinary_native_work.py"
if [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_atlas_ordinary_native_work_relevance_clone_only_v1[.]sql$ ]]; then
  if [ "$lane" != atlas ] || [ -z "$candidate_fixture" ] || [ -z "$candidate_validation" ] ||
     [ ! -s "$ordinary_native_work_proof" ] ||
     [ "$(git hash-object "$candidate_migration")" != 4ab43d09987484a64b3fd88026452972dbc2f5a5 ] ||
     [ "$(git hash-object "$candidate_fixture")" != c5d72cc137dbf5c85ca6bdda1f4cf98d057de501 ] ||
     [ "$(git hash-object "$candidate_validation")" != 6d924c434f8720fa061a8d0afa4493f028f64318 ] ||
     [ "$(git hash-object "$ordinary_native_work_proof")" != 4380164e6bcec3da93b8c77c085004cbda11f0fd ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-c1-signed-http.py")" != 1b82e698705e473280f1fc55b0e762bce243effb ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-work-prerequisite-signed-http.py")" != eb3bbfb45848a7fca90cc503e153f1451d8d7471 ] ||
     [ "$(git hash-object "$repo_root/candidates/atlas/atlas_personal_connected_task_creation_v1/validate_signed_composer.py")" != 0190b3f3ef8e2761ee59a0800f4447e0afe9b9ce ] ||
     [ -n "${NOEL_CORE_DATABASE_URL:-}${DATABASE_URL:-}${SUPABASE_DB_URL:-}${SUPABASE_ACCESS_TOKEN:-}${SUPABASE_SERVICE_ROLE_KEY:-}${SUPABASE_SECRET_KEY:-}" ]; then
    echo 'REFUSE unpinned, privileged or nonlocal held ordinary native Work' >&2
    exit 2
  fi
  signed_ordinary_native_work_probe=true
fi

# Separately pinned unscheduled Result lane; same clone ACL parity gates.
if [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_atlas_ordinary_native_work_unscheduled_result_clone_only_v1[.]sql$ ]]; then
  if [ "$lane" != atlas ] || [ -z "$candidate_fixture" ] || [ -z "$candidate_validation" ] ||
     [ ! -s "$ordinary_native_work_proof" ] ||
     [ "$(git hash-object "$candidate_migration")" != 4ab43d09987484a64b3fd88026452972dbc2f5a5 ] ||
     [ "$(git hash-object "$candidate_fixture")" != c5d72cc137dbf5c85ca6bdda1f4cf98d057de501 ] ||
     [ "$(git hash-object "$candidate_validation")" != 6d924c434f8720fa061a8d0afa4493f028f64318 ] ||
     [ "$(git hash-object "$ordinary_native_work_proof")" != ee01adb02a61ea9904b0bb9e9df62c2c4d5f4aed ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-c1-signed-http.py")" != 1b82e698705e473280f1fc55b0e762bce243effb ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-work-prerequisite-signed-http.py")" != eb3bbfb45848a7fca90cc503e153f1451d8d7471 ] ||
     [ "$(git hash-object "$repo_root/candidates/atlas/atlas_personal_connected_task_creation_v1/validate_signed_composer.py")" != 0190b3f3ef8e2761ee59a0800f4447e0afe9b9ce ] ||
     [ -n "${NOEL_CORE_DATABASE_URL:-}${DATABASE_URL:-}${SUPABASE_DB_URL:-}${SUPABASE_ACCESS_TOKEN:-}${SUPABASE_SERVICE_ROLE_KEY:-}${SUPABASE_SECRET_KEY:-}" ]; then
    echo 'REFUSE unpinned, privileged or nonlocal held ordinary native Work' >&2
    exit 2
  fi
  signed_ordinary_native_work_probe=true
  ordinary_native_work_journey=unscheduled
fi

# Exact held compact composer, admitted solely by the protected
# owner request. Never execute a candidate-selected unpinned probe.
personal_connected_assignment_proof="$repo_root/candidates/atlas/atlas_personal_connected_task_creation_v1/validate_signed_composer.py"
if [ "$lane" = "atlas" ] &&
   [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_atlas_compact_composer_creation_clone_only_v1[.]sql$ ]]; then
  if [ -z "$candidate_fixture" ] || [ -z "$candidate_validation" ] ||
     [ ! -s "$personal_connected_assignment_proof" ] ||
     [ "$(git hash-object "$candidate_migration")" != 2d54e30d73c7fd2b83bd06d36f5634f51b5c573b ] ||
     [ "$(git hash-object "$candidate_fixture")" != 01d36beb7116e7fd7c27c89e9d5dfb2c9d6a3f9f ] ||
     [ "$(git hash-object "$candidate_validation")" != 6d924c434f8720fa061a8d0afa4493f028f64318 ] ||
     [ "$(git hash-object "$personal_connected_assignment_proof")" != 0190b3f3ef8e2761ee59a0800f4447e0afe9b9ce ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-c1-signed-http.py")" != 1b82e698705e473280f1fc55b0e762bce243effb ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-work-prerequisite-signed-http.py")" != eb3bbfb45848a7fca90cc503e153f1451d8d7471 ]; then
    echo "Held compact composer needs exact reviewed migration, fixture, postconditions and signed local probe." >&2
    exit 2
  fi
  signed_personal_connected_assignment_probe=true
fi

# Exact held optional date, admitted solely by the protected
# owner request. Never execute a candidate-selected unpinned probe.
personal_optional_date_proof="$repo_root/candidates/atlas/atlas_personal_optional_date_v1/validate_signed_optional_date.py"
if [ "$lane" = "atlas" ] &&
   [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_atlas_personal_optional_date_clone_only_v1[.]sql$ ]]; then
  if [ -z "$candidate_fixture" ] || [ -z "$candidate_validation" ] ||
     [ ! -s "$personal_optional_date_proof" ] ||
     [ "$(git hash-object "$candidate_migration")" != 65b34da7bc274ddd148f043ecdda9c2cc4beb6ce ] ||
     [ "$(git hash-object "$candidate_fixture")" != 01d36beb7116e7fd7c27c89e9d5dfb2c9d6a3f9f ] ||
     [ "$(git hash-object "$candidate_validation")" != 4dd0d59c1e70b5e8fe37323bd759bce2ef144e46 ] ||
     [ "$(git hash-object "$personal_optional_date_proof")" != 3b6aca3d427b62a0139d870b985ee1057ab5821d ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-c1-signed-http.py")" != 1b82e698705e473280f1fc55b0e762bce243effb ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-work-prerequisite-signed-http.py")" != eb3bbfb45848a7fca90cc503e153f1451d8d7471 ]; then
    echo "Held optional date needs exact reviewed migration, fixture, postconditions and signed local probe." >&2
    exit 2
  fi
  signed_personal_optional_date_probe=true
fi

# Exact held initial details, admitted solely by the protected
# owner request. Never execute a candidate-selected unpinned probe.
task_initial_details_proof="$repo_root/candidates/atlas/atlas_task_initial_details_v1/validate_signed_initial_details.py"
if [ "$lane" = "atlas" ] &&
   [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_atlas_task_initial_details_clone_only_v1[.]sql$ ]]; then
  if [ -z "$candidate_fixture" ] || [ -z "$candidate_validation" ] ||
     [ ! -s "$task_initial_details_proof" ] ||
     [ "$(git hash-object "$candidate_migration")" != 493836a06949401d067f444d2729366239292588 ] ||
     [ "$(git hash-object "$candidate_fixture")" != 01d36beb7116e7fd7c27c89e9d5dfb2c9d6a3f9f ] ||
     [ "$(git hash-object "$candidate_validation")" != a6cd2160b7a14832c3390921d2e9aeced5d58f43 ] ||
     [ "$(git hash-object "$task_initial_details_proof")" != 1f60014949cd290a3e517a954fb5291634f711e4 ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-c1-signed-http.py")" != 1b82e698705e473280f1fc55b0e762bce243effb ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-work-prerequisite-signed-http.py")" != eb3bbfb45848a7fca90cc503e153f1451d8d7471 ]; then
    echo "Held initial details needs exact reviewed migration, fixture, postconditions and signed local probe." >&2
    exit 2
  fi
  signed_task_initial_details_probe=true
fi

# Exact signed personal task amendment requires a fictional disposable clone.
if [ "$lane" = "atlas" ] &&
   [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_atlas_personal_task_amendment_signed_clone_only_v1[.]sql$ ]]; then
  if [ -z "$candidate_fixture" ] || [ -z "$candidate_validation" ]; then
    echo "Signed personal amendment requires fixture and postconditions." >&2
    exit 2
  fi
  signed_personal_task_amendment_probe=true
fi

# Independently admitted cumulative evidence; exact ordered source bytes only.
cumulative_dir="$repo_root/candidates/atlas/atlas_personal_connected_task_creation_v1"
cumulative_foundation="$cumulative_dir/native_plan_transition_consolidation_held.sql"
cumulative_evidence="$cumulative_dir/personal_cumulative_planning_evidence_held.sql"
cumulative_proof="$cumulative_dir/validate_private_cumulative_planning_evidence.py"
if [ "$cumulative_installation_probe" = true ]; then
  if [ "$version" != 20261213153253 ] || [ "$lane" != atlas ] ||
     [ "$(git -C candidate rev-parse HEAD)" != f8cd8c4c4a49101dc6eb7444b45ea998af1f5310 ] ||
     [ "$(basename "$candidate_migration")" != 20261213153253_atlas_native_person_planning_v1.sql ] ||
     [ "$(git hash-object "$candidate_migration")" != f209b55931dd3ab90573bb62d15054c36f4d0180 ] ||
     [ -z "$candidate_fixture" ] ||
     [ "$(git hash-object "$candidate_fixture")" != 78a163e06573a85fbdaf7c4e62dfbd0dfe4ccd5d ] ||
     [ "$(git hash-object "$cumulative_proof")" != 64b5329e4c546d1a79c84401018139b080f539c0 ] ||
     [ "$(git hash-object "$native_plan_transition_proof")" != b20dbb75ab4453fd1f5d374c07d66bdbba880956 ] ||
     [ -n "${NOEL_CORE_DATABASE_URL:-}${DATABASE_URL:-}${SUPABASE_DB_URL:-}${SUPABASE_ACCESS_TOKEN:-}${SUPABASE_SERVICE_ROLE_KEY:-}${SUPABASE_SECRET_KEY:-}" ]; then
    echo 'REFUSE unpinned or privileged native Person planning cumulative installation-candidate clone proof' >&2
    exit 2
  fi
  cmp -s "$candidate_migration" <(cat "$repo_root/candidates/atlas/atlas_personal_operating_journey_v1/01_native_plan_transition_consolidation.sql" "$repo_root/candidates/atlas/atlas_personal_operating_journey_v1/02_cumulative_nominal_planning_evidence.sql") || {
    echo 'REFUSE generated planning migration order or component mismatch' >&2; exit 2;
  }
  private_cumulative_planning_probe=true
fi

if [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_atlas_personal_cumulative_planning_evidence_clone_only_v1[.]sql$ ]]; then
  if [ "$lane" != atlas ] || [ -z "$candidate_fixture" ] || [ -n "$candidate_validation" ] ||
     [ ! -s "$cumulative_foundation" ] || [ ! -s "$cumulative_evidence" ] || [ ! -s "$cumulative_proof" ] ||
     [ "$(git hash-object "$cumulative_foundation")" != 2554236737e7dba3c6b6167745ce89c338cdcaec ] ||
     [ "$(git hash-object "$cumulative_evidence")" != 619bd89edf7a3535b68f32f9fea33c05519910c1 ] ||
     [ "$(git hash-object "$cumulative_proof")" != 64b5329e4c546d1a79c84401018139b080f539c0 ] ||
     [ "$(git hash-object "$candidate_fixture")" != 78a163e06573a85fbdaf7c4e62dfbd0dfe4ccd5d ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-c1-signed-http.py")" != 1b82e698705e473280f1fc55b0e762bce243effb ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-work-prerequisite-signed-http.py")" != eb3bbfb45848a7fca90cc503e153f1451d8d7471 ] ||
     [ -n "${NOEL_CORE_DATABASE_URL:-}${DATABASE_URL:-}${SUPABASE_DB_URL:-}${SUPABASE_ACCESS_TOKEN:-}${SUPABASE_SERVICE_ROLE_KEY:-}${SUPABASE_SECRET_KEY:-}" ] ||
     ! cmp -s "$candidate_migration" <(cat "$cumulative_foundation" "$cumulative_evidence"); then
    echo 'REFUSE unpinned or privileged cumulative Person planning evidence clone proof' >&2
    exit 2
  fi
  private_cumulative_planning_probe=true
fi

# Exact independent private Person capacity calculation variants.
# Each capacity mode is a separate fresh clone. Compare complete normalized traces externally.
private_capacity_proof="$repo_root/candidates/atlas/atlas_personal_connected_task_creation_v1/validate_private_capacity_calculation_parity.py"
capacity_dir="$repo_root/candidates/atlas/atlas_personal_connected_task_creation_v1"
if [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_atlas_private_person_capacity_(baseline|extracted)_clone_only_v1[.]sql$ ]]; then
  private_capacity_variant="${BASH_REMATCH[1]}"
  if [ "$private_capacity_variant" = baseline ]; then
    expected_capacity_sql=5bc0f80426baba3dcc2d33d0e346d8f4efcc8884
  else
    expected_capacity_sql=095f3849ad2f4134bc94279942e9440d533cc75a
  fi
  if [ "$lane" != atlas ] || [ -z "$candidate_fixture" ] || [ -n "$candidate_validation" ] ||
     [ ! -s "$private_capacity_proof" ] ||
     [ "$(git hash-object "$capacity_dir/native_plan_transition_consolidation_held.sql")" != 2554236737e7dba3c6b6167745ce89c338cdcaec ] ||
     [ "$(git hash-object "$capacity_dir/personal_cumulative_planning_evidence_held.sql")" != 619bd89edf7a3535b68f32f9fea33c05519910c1 ] ||
     [ "$(git hash-object "$capacity_dir/validate_private_cumulative_planning_evidence.py")" != 64b5329e4c546d1a79c84401018139b080f539c0 ] ||
     [ "$(git hash-object "$capacity_dir/validate_signed_native_plan_transition.py")" != b20dbb75ab4453fd1f5d374c07d66bdbba880956 ] ||
     [ "$(git hash-object "$capacity_dir/private_capacity_calculation_baseline_held.sql")" != 5bc0f80426baba3dcc2d33d0e346d8f4efcc8884 ] ||
     [ "$(git hash-object "$capacity_dir/private_capacity_calculation_extracted_held.sql")" != 095f3849ad2f4134bc94279942e9440d533cc75a ] ||
     [ "$(git hash-object "$private_capacity_proof")" != 5fe379f7404a99170e6c1d068c63c0a9440acbfe ] ||
     [ "$(git hash-object "$candidate_fixture")" != 78a163e06573a85fbdaf7c4e62dfbd0dfe4ccd5d ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-c1-signed-http.py")" != 1b82e698705e473280f1fc55b0e762bce243effb ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-work-prerequisite-signed-http.py")" != eb3bbfb45848a7fca90cc503e153f1451d8d7471 ] ||
     [ -n "${NOEL_CORE_DATABASE_URL:-}${DATABASE_URL:-}${SUPABASE_DB_URL:-}${SUPABASE_ACCESS_TOKEN:-}${SUPABASE_SERVICE_ROLE_KEY:-}${SUPABASE_SECRET_KEY:-}" ]; then
    echo 'REFUSE unpinned or privileged private Person capacity clone proof' >&2
    exit 2
  fi
  if [ "$private_capacity_variant" = baseline ]; then
    cmp -s "$candidate_migration" <(cat "$capacity_dir/native_plan_transition_consolidation_held.sql" "$capacity_dir/personal_cumulative_planning_evidence_held.sql" "$capacity_dir/private_capacity_calculation_baseline_held.sql") || {
      echo 'REFUSE modified baseline private Person capacity migration bytes' >&2; exit 2;
    }
  else
    cmp -s "$candidate_migration" <(cat "$capacity_dir/native_plan_transition_consolidation_held.sql" "$capacity_dir/personal_cumulative_planning_evidence_held.sql" "$capacity_dir/private_capacity_calculation_extracted_held.sql") || {
      echo 'REFUSE modified extracted private Person capacity migration bytes' >&2; exit 2;
    }
  fi
fi

if [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_atlas_existing_person_capacity_lifecycle_clone_only_v1[.]sql$ ]]; then
  lifecycle_proof="$capacity_dir/validate_existing_person_capacity_lifecycle.py"
  expected_migration="$(printf '%s\n' '-- HELD clone-only lifecycle witness; no schema mutation.' 'SELECT 1;')"
  if [ "$lane" != atlas ] || [ -z "$candidate_fixture" ] || [ -n "$candidate_validation" ] ||
     [ ! -s "$lifecycle_proof" ] ||
     [ "$(git hash-object "$lifecycle_proof")" != 14d27bce0c7f850a03640252e0382a4e6066e822 ] ||
     [ "$(git hash-object "$candidate_fixture")" != 78a163e06573a85fbdaf7c4e62dfbd0dfe4ccd5d ] ||
     [ "$(cat "$candidate_migration")" != "$expected_migration" ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-work-prerequisite-signed-http.py")" != eb3bbfb45848a7fca90cc503e153f1451d8d7471 ] ||
     [ -n "${NOEL_CORE_DATABASE_URL:-}${DATABASE_URL:-}${SUPABASE_DB_URL:-}${SUPABASE_ACCESS_TOKEN:-}${SUPABASE_SERVICE_ROLE_KEY:-}${SUPABASE_SECRET_KEY:-}" ]; then
    echo 'REFUSE unpinned or privileged existing Person capacity lifecycle clone proof' >&2
    exit 2
  fi
  existing_person_capacity_lifecycle_probe=true
fi

# Exact revised Person capacity lifecycle correction, clone-only.
guard_correction_proof="$capacity_dir/validate_existing_person_capacity_lifecycle_guard_correction.py"
if [[ "$(basename "$candidate_migration")" = "20261210214500_atlas_existing_person_capacity_lifecycle_guard_correction_clone_only_v1.sql" ]]; then
  if [ "$lane" != atlas ] || [ -z "$candidate_fixture" ] || [ -n "$candidate_validation" ] ||
     [ "$(git -C candidate rev-parse HEAD)" != 588256e9d8cc16f17dd8836624458e86b646f2f4 ] ||
     [ "$(git hash-object "$candidate_migration")" != 7852bf8ec02c8d9f444a918977a3e608904c1589 ] ||
     [ "$(git hash-object "$guard_correction_proof")" != 823887cd2002aeca839dced7070d94a49f13e708 ] ||
     [ "$(git hash-object "$candidate_fixture")" != 78a163e06573a85fbdaf7c4e62dfbd0dfe4ccd5d ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-work-prerequisite-signed-http.py")" != eb3bbfb45848a7fca90cc503e153f1451d8d7471 ] ||
     [ -n "${NOEL_CORE_DATABASE_URL:-}${DATABASE_URL:-}${SUPABASE_DB_URL:-}${SUPABASE_ACCESS_TOKEN:-}${SUPABASE_SERVICE_ROLE_KEY:-}${SUPABASE_SECRET_KEY:-}" ]; then
    echo 'REFUSE unpinned or privileged Person capacity guard correction clone proof' >&2
    exit 2
  fi
  existing_person_capacity_guard_correction_probe=true
fi

# Exact extraction-aware Person capacity lifecycle composition, clone only.
if [[ "$(basename "$candidate_migration")" = "20261210220000_atlas_person_capacity_extraction_lifecycle_composed_clone_only_v1.sql" ]]; then
  if [ "$lane" != atlas ] || [ -z "$candidate_fixture" ] || [ -n "$candidate_validation" ] ||
     [ "$(git -C candidate rev-parse HEAD)" != fa399c5b38b4f249ba4406e6168e96134fcec9d9 ] ||
     [ "$(git hash-object "$candidate_migration")" != 0452024669b2630ecf77bc2be8293fc7e15a2646 ] ||
     [ "$(git hash-object "$candidate_fixture")" != 78a163e06573a85fbdaf7c4e62dfbd0dfe4ccd5d ] ||
     [ "$(git hash-object "$guard_correction_proof")" != 823887cd2002aeca839dced7070d94a49f13e708 ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-c1-signed-http.py")" != 1b82e698705e473280f1fc55b0e762bce243effb ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-work-prerequisite-signed-http.py")" != eb3bbfb45848a7fca90cc503e153f1451d8d7471 ] ||
     [ -n "${NOEL_CORE_DATABASE_URL:-}${DATABASE_URL:-}${SUPABASE_DB_URL:-}${SUPABASE_ACCESS_TOKEN:-}${SUPABASE_SERVICE_ROLE_KEY:-}${SUPABASE_SECRET_KEY:-}" ]; then
    echo 'REFUSE unpinned or privileged composed Person capacity lifecycle clone proof' >&2
    exit 2
  fi
  existing_person_capacity_guard_composed_probe=true
fi


# Exact held production-installation candidate for the previously accepted composed Person capacity source.
if [[ "$(basename "$candidate_migration")" = "20261212162000_atlas_person_capacity_extraction_lifecycle_v1.sql" ]]; then
  if [ "$lane" != atlas ] || [ -z "$candidate_fixture" ] || [ -n "$candidate_validation" ] ||
     [ "$(git -C candidate rev-parse HEAD)" != "bc4cfa9251b0df4dcec4ef08c37f40a7dabe093c" ] ||
     [ "$(git hash-object "$candidate_migration")" != "7ac152da410c650fc4b30d73fb1620ff921d004f" ] ||
     [ "$(git hash-object "$candidate_fixture")" != "78a163e06573a85fbdaf7c4e62dfbd0dfe4ccd5d" ] ||
     [ "$(git hash-object "$guard_correction_proof")" != "823887cd2002aeca839dced7070d94a49f13e708" ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-c1-signed-http.py")" != "1b82e698705e473280f1fc55b0e762bce243effb" ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-work-prerequisite-signed-http.py")" != "eb3bbfb45848a7fca90cc503e153f1451d8d7471" ] ||
     [ -n "${NOEL_CORE_DATABASE_URL:-}${DATABASE_URL:-}${SUPABASE_DB_URL:-}${SUPABASE_ACCESS_TOKEN:-}${SUPABASE_SERVICE_ROLE_KEY:-}${SUPABASE_SECRET_KEY:-}" ]; then
    echo 'REFUSE unpinned or privileged composed Person capacity installation-candidate clone proof' >&2
    exit 2
  fi
  existing_person_capacity_guard_composed_probe=true
fi


# Exact generated current-schema installation candidate; only the consolidated mode runs.
if [ "$native_plan_installation_probe" = true ]; then
  if [ "$version" != 20261213153253 ] || [ "$lane" != atlas ] ||
     [ "$(git -C candidate rev-parse HEAD)" != f8cd8c4c4a49101dc6eb7444b45ea998af1f5310 ] ||
     [ "$(basename "$candidate_migration")" != 20261213153253_atlas_native_person_planning_v1.sql ] ||
     [ "$(git hash-object "$candidate_migration")" != f209b55931dd3ab90573bb62d15054c36f4d0180 ] ||
     [ -z "$candidate_fixture" ] ||
     [ "$(git hash-object "$candidate_fixture")" != 78a163e06573a85fbdaf7c4e62dfbd0dfe4ccd5d ] ||
     [ "$(git hash-object "$native_plan_transition_proof")" != b20dbb75ab4453fd1f5d374c07d66bdbba880956 ] ||
     [ "$(git hash-object "$cumulative_proof")" != 64b5329e4c546d1a79c84401018139b080f539c0 ] ||
     [ -n "${NOEL_CORE_DATABASE_URL:-}${DATABASE_URL:-}${SUPABASE_DB_URL:-}${SUPABASE_ACCESS_TOKEN:-}${SUPABASE_SERVICE_ROLE_KEY:-}${SUPABASE_SECRET_KEY:-}" ]; then
    echo 'REFUSE unpinned or privileged native Person planning installation-candidate clone proof' >&2
    exit 2
  fi
  cmp -s "$candidate_migration" <(cat "$repo_root/candidates/atlas/atlas_personal_operating_journey_v1/01_native_plan_transition_consolidation.sql" "$repo_root/candidates/atlas/atlas_personal_operating_journey_v1/02_cumulative_nominal_planning_evidence.sql") || {
    echo 'REFUSE generated planning migration order or component mismatch' >&2; exit 2;
  }
  native_plan_transition_variant=consolidated
fi

# Exact merged Person/day migration candidates; signed witness only.
if [ "$version" = 20261214024316 ] && [ "$person_day_arbitration_probe" != true ]; then
  echo 'REFUSE nominal planning clone without exact signed witness' >&2; exit 2
fi
if [ "$person_day_arbitration_probe" = true ]; then
  case "$version" in
    20261213205001)
      person_day_proof="$repo_root/candidates/atlas/atlas_person_day_arbitration_v1/validate_signed_person_day_arbitration.py"
      person_day_head=f99f970a3b25191f06ad764c599e4e646c25e021
      person_day_migration=20261213205001_atlas_person_day_arbitration_v1.sql
      person_day_sql_blob=e8796142cd9856dd01b4a07346d789c044f23011
      person_day_proof_blob=78e2dcccd75d9634a4b736eac9b6de7b8ae0c7ed
      ;;
    20261214024316)
      person_day_proof="$repo_root/candidates/atlas/atlas_person_day_arbitration_v1/validate_signed_nominal_planning_connection.py"
      person_day_head=cc2796388bc92542702672a80e82caab54efd306
      person_day_migration=20261214024316_atlas_person_day_nominal_planning_connection_v1.sql
      person_day_sql_blob=8dc3f681dc0e137412afe06eef5f22cbeff51ff2
      person_day_proof_blob=3b7bd03953080605fd4dd5e165e8cee25c81533c
      ;;
    *) echo 'REFUSE unrecognized Person/day signed clone version' >&2; exit 2 ;;
  esac
  if [ "$lane" != atlas ] ||
     [ "$(git -C candidate rev-parse HEAD)" != "$person_day_head" ] ||
     [ "$(basename "$candidate_migration")" != "$person_day_migration" ] ||
     [ "$(git hash-object "$candidate_migration")" != "$person_day_sql_blob" ] ||
     [ -z "$candidate_fixture" ] ||
     [ "$(git hash-object "$candidate_fixture")" != d20e7ae2e3180f65bba3986659b35953a0192d16 ] ||
     [ "$(git hash-object "$person_day_proof")" != "$person_day_proof_blob" ] ||
     [ -n "$candidate_validation" ] ||
     [ -n "${NOEL_CORE_DATABASE_URL:-}${DATABASE_URL:-}${SUPABASE_DB_URL:-}${SUPABASE_ACCESS_TOKEN:-}${SUPABASE_SERVICE_ROLE_KEY:-}${SUPABASE_SECRET_KEY:-}" ]; then
    echo 'REFUSE unpinned or privileged Person/day signed clone proof' >&2
    exit 2
  fi
fi

# Exact native plan transition, held scratch candidate only.
native_plan_transition_proof="$repo_root/candidates/atlas/atlas_personal_connected_task_creation_v1/validate_signed_native_plan_transition.py"
if [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_atlas_native_plan_transition_(baseline|consolidated)_clone_only_v1[.]sql$ ]]; then
  native_plan_transition_variant="${BASH_REMATCH[1]}"
  if [ "$native_plan_transition_variant" = baseline ]; then
    expected_native_plan_sql=0d8fc9ed844d5d8caff39a0fca9fb5d5c7228ecd
  else
    expected_native_plan_sql=2554236737e7dba3c6b6167745ce89c338cdcaec
  fi
  if [ "$lane" != atlas ] || [ -z "$candidate_fixture" ] || [ -n "$candidate_validation" ] ||
     [ ! -s "$native_plan_transition_proof" ] ||
     [ "$(git hash-object "$candidate_migration")" != "$expected_native_plan_sql" ] ||
     [ "$(git hash-object "$candidate_fixture")" != 78a163e06573a85fbdaf7c4e62dfbd0dfe4ccd5d ] ||
     [ "$(git hash-object "$native_plan_transition_proof")" != b20dbb75ab4453fd1f5d374c07d66bdbba880956 ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-c1-signed-http.py")" != 1b82e698705e473280f1fc55b0e762bce243effb ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-work-prerequisite-signed-http.py")" != eb3bbfb45848a7fca90cc503e153f1451d8d7471 ] ||
     [ -n "${NOEL_CORE_DATABASE_URL:-}${DATABASE_URL:-}${SUPABASE_DB_URL:-}${SUPABASE_ACCESS_TOKEN:-}${SUPABASE_SERVICE_ROLE_KEY:-}${SUPABASE_SECRET_KEY:-}" ]; then
    echo 'REFUSE unpinned or privileged native plan transition clone proof' >&2
    exit 2
  fi
fi

# Owner-gated source-only editor/date/Result status proof. This is
# disposable scratch source, not a releasable migration or a permission grant.
if [ "$lane" = "atlas" ] &&
   [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_atlas_native_work_edit_schedule_signed_clone_only_v1[.]sql$ ]]; then
  if [ -z "$candidate_fixture" ] || [ -z "$candidate_validation" ]; then
    echo "Native Work clone requires fictional fixture and postconditions." >&2
    exit 2
  fi
  signed_native_work_release_probe=true
fi

# Exact owner-initiated source-only Ledger security/reciprocal Person proof.
# No SQL reaches production; new candidate file exists only in local scratch.
if [ "$lane" = "atlas" ] &&
   [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_atlas_ledger_reciprocal_signed_clone_only_v1[.]sql$ ]]; then
  if [ -z "$candidate_fixture" ] || [ -z "$candidate_validation" ]; then
    echo "Reciprocal Ledger root proof requires fictional fixture/postconditions." >&2
    exit 2
  fi
  signed_ledger_reciprocal_probe=true
fi

# Exact named Ledger intake v2: genuine signed localhost GoTrue/REST, only
# when fictional fixture and source postconditions are provided.
if [ "$lane" = "atlas" ] &&
   [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_atlas_ledger_intake_root_disposition_v2[.]sql$ ]] &&
   [ -n "$candidate_fixture" ]; then
  if [ -z "$candidate_validation" ]; then
    echo "Ledger disposition v2 signed proof requires postconditions." >&2
    exit 2
  fi
  signed_ledger_disposition_v2_probe=true
fi

# Exactly one TEST-ONLY owner queue-to-original-Work source package.
# All source/fixture/proof blobs are immutable and scoped to the owner's
# disposable issue request. Never admit this as a production migration.
if [ "$lane" = atlas ] && [ "$version" = 20261120235959 ] &&
   [ "$(basename "$candidate_migration")" = "20261120235959_atlas_legacy_queue_owner_canonical_work_clone_only_v1.sql" ]; then
  queue_signed_proof="$repo_root/candidate/candidates/atlas/atlas_legacy_queue_owner_canonical_work_cutover_v1/validate_signed_queue_owner.py"
  if [ -z "$candidate_fixture" ] || [ -z "$candidate_validation" ] ||
     [ ! -s "$queue_signed_proof" ] ||
     [ "$(git hash-object "$candidate_migration")" != 0a47afde4f84b5d08baa025e2bc3f5b1db15df8a ] ||
     [ "$(git hash-object "$candidate_validation")" != c563231ca64bf07c5bdccc805e09997496e3a00b ] ||
     [ "$(git hash-object "$candidate_fixture")" != f24b3f40ecaa32df2f88cf9d9718f0011d240222 ] ||
     [ "$(git hash-object "$queue_signed_proof")" != 7b07b29b1968af6ae0140871413eff62be8a0cd3 ] ||
     [ "$(git hash-object "$repo_root/candidate/scripts/validate-atlas-c1-signed-http.py")" != 1b82e698705e473280f1fc55b0e762bce243effb ] ||
     [ "$(git hash-object "$repo_root/candidate/scripts/validate-atlas-work-prerequisite-signed-http.py")" != eb3bbfb45848a7fca90cc503e153f1451d8d7471 ] ||
     [ "$(git hash-object "$repo_root/candidate/scripts/validate-atlas-ledger-reciprocal-signed-http.py")" != ba2be33fa479e7d24523c10eaee3bbcf12918b3b ]; then
    echo "Refuse legacy queue owner signed proof without exact disposable source, fixture and GoTrue harness." >&2
    exit 2
  fi
  signed_legacy_queue_owner_probe=true
fi

# An exact named source-only physical care validation, not a release.
if [ "$lane" = "atlas" ] &&
   [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_atlas_care_single_done_signed_proof_v1[.]sql$ ]]; then
  if [ -z "$candidate_fixture" ] || [ -z "$candidate_validation" ]; then
    echo "Signed care Done proof requires DML-only fictional fixture and postconditions." >&2
    exit 2
  fi
  signed_care_single_done_probe=true
fi

# Exact held repair: a CLI-created scratch identity with pinned SQL, fixture,
# postconditions and signed probe. No generic candidate-selected executable.
if [ "$lane" = "atlas" ] &&
   [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_atlas_household_work_subject_pair_repair_clone_only_v1[.]sql$ ]]; then
  household_proof="$repo_root/candidates/atlas/household_work_subject_pair_repair_v1/validate_signed_household_work.py"
  if [ -z "$candidate_fixture" ] || [ -z "$candidate_validation" ] ||
     [ ! -s "$household_proof" ] ||
     [ "$(git hash-object "$candidate_migration")" != de88e16dc36ac052f2fb0e90b708c30253db06d1 ] ||
     [ "$(git hash-object "$candidate_fixture")" != 737c8f98e4c0dcd4e9371a3bc99e123b05aae6c7 ] ||
     [ "$(git hash-object "$candidate_validation")" != 742f436f96149186a0c5c9d3b9d6d598b885667f ] ||
     [ "$(git hash-object "$household_proof")" != a561ee3d34bad17837d02eed3908db3a7be6d61c ]; then
    echo "Exact held Household repair and local-only proof bytes required." >&2
    exit 2
  fi
  signed_household_original_repair_probe=true
fi

# Exact held lifecycle: a CLI-created scratch identity with pinned SQL, fixture,
# postconditions and signed probe. No generic candidate-selected executable.
if [ "$lane" = "atlas" ] &&
   [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_atlas_household_laundry_lifecycle_clone_only_v1[.]sql$ ]]; then
  lifecycle_proof="$repo_root/candidates/atlas/household_laundry_process_reassessment_v1/validate_signed_process_reassessment.py"
  if [ -z "$candidate_fixture" ] || [ -z "$candidate_validation" ] ||
     [ ! -s "$lifecycle_proof" ] ||
     [ "$(git hash-object "$candidate_migration")" != 058c6627e5c369ed9b83b0f972abc949739095e7 ] ||
     [ "$(git hash-object "$candidate_fixture")" != 737c8f98e4c0dcd4e9371a3bc99e123b05aae6c7 ] ||
     [ "$(git hash-object "$candidate_validation")" != ce747e365321526757e2302f32572dfd45ca91e9 ] ||
     [ "$(git hash-object "$lifecycle_proof")" != 9f1ae62612df98ae0a8b2d73482ebbf58f11fa19 ]; then
    echo "Exact held Laundry lifecycle repair and local-only proof bytes required." >&2
    exit 2
  fi
  signed_household_lifecycle_probe=true
fi

# Exact held lifecycle: a CLI-created scratch identity with pinned SQL, fixture,
# postconditions and signed probe. No generic candidate-selected executable.
if [ "$lane" = "atlas" ] &&
   [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_atlas_household_laundry_renewal_initial_clone_only_v1[.]sql$ ]]; then
  renewal_initial_proof="$repo_root/candidates/atlas/household_laundry_renewal_attention_v1/validate_signed_renewal_initial.py"
  if [ -z "$candidate_fixture" ] || [ -z "$candidate_validation" ] ||
     [ ! -s "$renewal_initial_proof" ] ||
     [ "$(git hash-object "$candidate_migration")" != 9cb29da5dfd9042224fcc1e1e08414a537c72fa0 ] ||
     [ "$(git hash-object "$candidate_fixture")" != 0a6225004cdd8d693d2f243b770d1b8b7412f5cf ] ||
     [ "$(git hash-object "$candidate_validation")" != 76728974daa1622c11f0c4a9d08e6b26b8c1af11 ] ||
     [ "$(git hash-object "$renewal_initial_proof")" != 09af135127887ca34ed428ec7c4531ab6dc8dc9d ] ||
     [ "$(git hash-object "$(dirname "$renewal_initial_proof")/validate_signed_renewal_attention.py")" != 69426f1df315dafe528981b69dd50a84100ec78c ]; then
    echo "Exact held Laundry renewal initial repair and local-only proof bytes required." >&2
    exit 2
  fi
  signed_household_renewal_initial_probe=true
fi

# Exact held lifecycle: a CLI-created scratch identity with pinned SQL, fixture,
# postconditions and signed probe. No generic candidate-selected executable.
if [ "$lane" = "atlas" ] &&
   [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_atlas_household_need_renewal_clean_initial_clone_only_v1[.]sql$ ]]; then
  clean_initial_proof="$repo_root/candidates/atlas/household_need_renewal_clean_cutover_v1/validate_signed_renewal_initial.py"
  if [ -z "$candidate_fixture" ] || [ -z "$candidate_validation" ] ||
     [ ! -s "$clean_initial_proof" ] ||
     [ "$(git hash-object "$candidate_migration")" != 27561382cbc33be1da2b1128481702b2d511001f ] ||
     [ "$(git hash-object "$candidate_fixture")" != d0c82b47f242b3ef4fe077f86fd1d20f378e359f ] ||
     [ "$(git hash-object "$candidate_validation")" != 23eaa37cd92a4e72ba954d5892e6b2bae0466aee ] ||
     [ "$(git hash-object "$clean_initial_proof")" != 1251c8971f26518220f8e8851ce9b220b10e60af ] ||
     [ "$(git hash-object "$(dirname "$clean_initial_proof")/validate_signed_renewal_attention.py")" != 9440ffcedd817b33e2736a969e40c523f75e18a3 ]; then
    echo "Exact held clean Need renewal initial repair and local-only proof bytes required." >&2
    exit 2
  fi
  signed_clean_renewal_initial_probe=true
fi

# Exact held lifecycle: a CLI-created scratch identity with pinned SQL, fixture,
# postconditions and signed probe. No generic candidate-selected executable.
if [ "$lane" = "atlas" ] &&
   [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_atlas_household_laundry_renewal_due_clone_only_v1[.]sql$ ]]; then
  renewal_due_proof="$repo_root/candidates/atlas/household_laundry_renewal_attention_v1/validate_signed_renewal_historical.py"
  if [ -z "$candidate_fixture" ] || [ -z "$candidate_validation" ] ||
     [ ! -s "$renewal_due_proof" ] ||
     [ "$(git hash-object "$candidate_migration")" != 9cb29da5dfd9042224fcc1e1e08414a537c72fa0 ] ||
     [ "$(git hash-object "$candidate_fixture")" != 0a6225004cdd8d693d2f243b770d1b8b7412f5cf ] ||
     [ "$(git hash-object "$candidate_validation")" != 76728974daa1622c11f0c4a9d08e6b26b8c1af11 ] ||
     [ "$(git hash-object "$renewal_due_proof")" != cd244d0f961187bd022309c50790fe5334e92afc ] ||
     [ "$(git hash-object "$(dirname "$renewal_due_proof")/validate_signed_renewal_due.py")" != dde6d83550b892ada267d68a99bde3d493860faa ]; then
    echo "Exact held Laundry renewal due repair and local-only proof bytes required." >&2
    exit 2
  fi
  signed_household_renewal_due_probe=true
fi

# Exact held lifecycle: a CLI-created scratch identity with pinned SQL, fixture,
# postconditions and signed probe. No generic candidate-selected executable.
if [ "$lane" = "atlas" ] &&
   [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_atlas_household_need_renewal_clean_due_clone_only_v1[.]sql$ ]]; then
  clean_due_proof="$repo_root/candidates/atlas/household_need_renewal_clean_cutover_v1/validate_signed_renewal_historical.py"
  if [ -z "$candidate_fixture" ] || [ -z "$candidate_validation" ] ||
     [ ! -s "$clean_due_proof" ] ||
     [ "$(git hash-object "$candidate_migration")" != 27561382cbc33be1da2b1128481702b2d511001f ] ||
     [ "$(git hash-object "$candidate_fixture")" != d0c82b47f242b3ef4fe077f86fd1d20f378e359f ] ||
     [ "$(git hash-object "$candidate_validation")" != 23eaa37cd92a4e72ba954d5892e6b2bae0466aee ] ||
     [ "$(git hash-object "$clean_due_proof")" != 6be4632c95c076e3a962a7b8e10967063cc14984 ] ||
     [ "$(git hash-object "$(dirname "$clean_due_proof")/validate_signed_renewal_due.py")" != cbb87cb6cd0feadb459007bc6938f0f566454598 ]; then
    echo "Exact held clean Need renewal due repair and local-only proof bytes required." >&2
    exit 2
  fi
  signed_clean_renewal_due_probe=true
fi

# Only the exact Atlas original Work candidate may trigger this signed local
# GoTrue/REST probe. It requires an admitted DML-only synthetic fixture and
# original source postconditions on the disposable production-shaped clone.
if [ "$lane" = "atlas" ] &&
   [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_atlas_universal_original_work_integrated_v1[.]sql$ ]]; then
  if [ -z "$candidate_fixture" ] || [ -z "$candidate_validation" ]; then
    echo "Universal original Work requires synthetic fixture and source postconditions." >&2
    exit 2
  fi
  signed_universal_original_work_probe=true
fi

if [ "$lane" = "atlas" ] && [ "$version" = "20261019201528" ]; then
  if [ -z "$candidate_fixture" ] || [ -z "$candidate_validation" ]; then
    echo "C1 signed HTTP test requires its disposable fixture and postconditions." >&2
    exit 2
  fi
  signed_http_probe=true
fi
# Only run the source-specific signed proof when the corresponding immutable
# candidate and disposable fixture have been admitted. No remote HTTP.
if [ "$lane" = "atlas" ] &&
   [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_atlas_ledger_occurrence_date_evidence_v1[.]sql$ ]]; then
  if [ -z "$candidate_fixture" ] || [ -z "$candidate_validation" ]; then
    echo "Ledger date signed HTTP proof requires disposable fixture and postconditions." >&2
    exit 2
  fi
  signed_date_http_probe=true
fi
# Require full Auth+REST for this specific source-owned schedule preflight.
if [ "$lane" = "atlas" ] &&
   [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_atlas_ledger_occurrence_schedule_preflight_v1[.]sql$ ]]; then
  if [ -z "$candidate_fixture" ] || [ -z "$candidate_validation" ]; then
    echo "Schedule preflight signed HTTP proof requires synthetic fixture and postconditions." >&2
    exit 2
  fi
  signed_schedule_preflight_probe=true
fi
# One source-owned Event schedule writer, never production: genuine signed
# root/member/outsider calls on synthetic disposable clone only.
if [ "$lane" = "atlas" ] &&
   [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_atlas_one_event_schedule_writer_v1[.]sql$ ]]; then
  if [ -z "$candidate_fixture" ] || [ -z "$candidate_validation" ]; then
    echo "One Event writer signed HTTP proof requires source fixture and postconditions." >&2
    exit 2
  fi
  signed_event_writer_probe=true
fi
# Calendar reader requires genuine GoTrue sessions in the isolated clone.
if [ "$lane" = "atlas" ] &&
   [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_atlas_one_calendar_source_read_membrane_v1[.]sql$ ]]; then
  if [ -z "$candidate_fixture" ] || [ -z "$candidate_validation" ]; then
    echo "ONE Calendar signed read requires fixture and postconditions." >&2
    exit 2
  fi
  signed_calendar_reader_probe=true
fi

# Exact Atlas Work prerequisites: genuine Auth + PostgREST and concurrent
# signed root sessions, all synthetic and only on the disposable local clone.
if [ "$lane" = "atlas" ] &&
   [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_atlas_work_item_prerequisites_v1[.]sql$ ]]; then
  if [ -z "$candidate_fixture" ] || [ -z "$candidate_validation" ]; then
    echo "Signed Work prerequisite proof requires disposable fixture and postconditions." >&2
    exit 2
  fi
  signed_work_prerequisite_probe=true
fi

# Worker prerequisites require a source-confirmed, signed Person assignment;
# never substitute employee seats, JWT metadata or a bare synthetic allocation.
if [ "$lane" = "atlas" ] &&
   [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_atlas_connected_person_work_prerequisites_v1[.]sql$ ]]; then
  if [ -z "$candidate_fixture" ] || [ -z "$candidate_validation" ]; then
    echo "Signed connected-Person prerequisite read requires fixture/postconditions." >&2
    exit 2
  fi
  signed_connected_work_prerequisite_probe=true
fi

# Build 1 verified account binding requires real disposable signed claimant and
# independent source-steward sessions, never merely a structural clone.
if [ "$lane" = "shared" ] &&
  [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_shared_existing_person_new_auth_claim_v1[.]sql$ ]]; then
  if [ -z "$candidate_fixture" ] || [ -z "$candidate_validation" ]; then
    echo "Person claim signed HTTP proof requires synthetic fixture and postconditions." >&2
    exit 2
  fi
  signed_existing_person_auth_claim_probe=true
fi

# Specific Person measurement rule: source-owned first approval, actual separate
# GoTrue sessions, and PostgREST authorization on the disposable clone only.
if [ "$lane" = "atlas" ] &&
   [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_atlas_person_deterministic_weight_v1[.]sql$ ]]; then
  if [ -z "$candidate_fixture" ] || [ -z "$candidate_validation" ]; then
    echo "Signed Person weight proof requires a disposable fixture and postconditions." >&2
    exit 2
  fi
  signed_person_weight_probe=true
fi

# Genuine separate signed sessions for owner-only Person Collection filing.
if [ "$lane" = "atlas" ] &&
   [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_atlas_person_health_collections_filing_v1[.]sql$ ]]; then
  if [ -z "$candidate_fixture" ] || [ -z "$candidate_validation" ]; then
    echo "Signed Person Collection proof requires fixture and postconditions." >&2
    exit 2
  fi
  signed_person_collections_probe=true
fi

# Period history reader: independent source-qualified Person read through real signed local GoTrue.
if [ "$lane" = "atlas" ] &&
   [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_atlas_person_period_source_history_v1[.]sql$ ]]; then
  if [ -z "$candidate_fixture" ] || [ -z "$candidate_validation" ]; then
    echo "Signed Person period reader requires fictional fixture/postconditions." >&2
    exit 2
  fi
  signed_person_period_probe=true
fi

# Source-exact Foundry workspace and native Person reviewer signed proof. This is the
# approved local GoTrue/PostgREST route, never a production HTTP request.
if [ "$lane" = "shared" ] &&
   { [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_shared_foundry_connected_workspace_gate1_signed_v1[.]sql$ ]] ||
     [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_shared_foundry_native_person_ledger_reviewer_v1[.]sql$ ]] ||
     [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_shared_foundry_typed_reality_evidence_v1[.]sql$ ]] ||
     [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_shared_foundry_source_recurrence_v1[.]sql$ ]]; }; then
  if [ -z "$candidate_fixture" ] || [ -z "$candidate_validation" ]; then
    echo "Foundry signed session proof requires fictional fixture/postconditions." >&2
    exit 2
  fi
  signed_foundry_workspace_probe=true
fi

# Source-specific signed historical Foundry recovery on a fictional archive.
if [ "$lane" = "shared" ] &&
   [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_shared_foundry_historical_continuity_v1[.]sql$ ]]; then
  if [ -z "$candidate_fixture" ] || [ -z "$candidate_validation" ]; then
    echo "Historical Foundry signed proof requires fictional fixture and postconditions." >&2
    exit 2
  fi
  signed_foundry_historical_probe=true
fi

# Exact signed Atlas Proper metadata inventory: full local GoTrue/PostgREST only.
if [ "$lane" = "shared" ] &&
   [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_shared_atlas_proper_foundry_inventory_v1[.]sql$ ]]; then
  if [ -z "$candidate_fixture" ] || [ -z "$candidate_validation" ]; then
    echo "Atlas Proper discovery requires fictional fixture/postconditions." >&2
    exit 2
  fi
  signed_atlas_proper_inventory_probe=true
fi

# Exact Atlas Proper signed operator work-journal test for the generated shared migration.
if [ "$lane" = "shared" ] &&
   [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_shared_atlas_proper_developer_needs_v1[.]sql$ ]]; then
  if [ -z "$candidate_fixture" ] || [ -z "$candidate_validation" ]; then
    echo "Atlas Proper developer work needs fictional fixture and signed test." >&2
    exit 2
  fi
  signed_atlas_proper_needs_probe=true
fi

# Exact source-owned signed native Ledger standing-work candidate only.
# Never pretend structural postconditions prove Person authorization.
if [ "$lane" = "shared" ] &&
   [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_shared_native_ledger_standing_work_person_only_v1[.]sql$ ]]; then
  if [ -z "$candidate_fixture" ] || [ -z "$candidate_validation" ]; then
    echo "Native Person standing Work requires synthetic fixture and postconditions." >&2
    exit 2
  fi
  signed_native_standing_work_probe=true
fi

# Author-only Program versions require real local GoTrue/REST sessions, not role-switched SQL.
if [ "$lane" = "atlas" ] &&
   [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_atlas_personal_training_author_v1[.]sql$ ]]; then
  if [ -z "$candidate_fixture" ] || [ -z "$candidate_validation" ]; then
    echo "Program author signed-proof requires fictional fixture and postconditions." >&2
    exit 2
  fi
  signed_program_author_probe=true
fi
if [ "$lane" = "atlas" ] &&
   [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_atlas_universal_program_author_v2[.]sql$ ]]; then
  if [ -z "$candidate_fixture" ] || [ -z "$candidate_validation" ]; then
    echo "Universal Program v2 signed proof requires fictional fixture and postconditions." >&2
    exit 2
  fi
  signed_universal_program_probe=true
fi

# Signed author-private notes: exact generated migration, genuine local GoTrue
# sessions, unchanged approved source and immediate entitlement revocation.
if [ "$lane" = "atlas" ] &&
   [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_atlas_personal_program_author_annotations_v1[.]sql$ ]]; then
  if [ -z "$candidate_fixture" ] || [ -z "$candidate_validation" ]; then
    echo "Program author notes signed proof requires data-only fixture and postconditions." >&2
    exit 2
  fi
  signed_program_author_notes_probe=true
fi

# Signed Person-owned push diagnostic: exact Atlas migration only.
if [ "$lane" = "atlas" ] &&
   [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_atlas_person_push_test_transport_v1[.]sql$ ]]; then
  if [ -z "$candidate_fixture" ] || [ -z "$candidate_validation" ]; then
    echo "Person push diagnostic signed proof requires fictional fixture and postconditions." >&2
    exit 2
  fi
  signed_person_push_test_probe=true
fi

# Signed source identity proof on an isolated clone; never against production.
if [ "$lane" = "atlas" ] &&
   [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_atlas_universal_program_source_identity_v1[.]sql$ ]]; then
  if [ -z "$candidate_fixture" ] || [ -z "$candidate_validation" ]; then
    echo "Source identity proof requires fictional fixture and postconditions." >&2
    exit 2
  fi
  signed_program_source_identity_probe=true
fi


cd "$repo_root"
phase="release-lane custody check"
bash scripts/check-migration-release-lane.sh "$version" "$lane" "$candidate_migration"

if [ -n "$candidate_fixture" ]; then
  phase="validation fixture safety check"
  python3 - "$candidate_fixture" <<'PY'
import re
import sys
from pathlib import Path

text = Path(sys.argv[1]).read_text(encoding='utf-8')
text = re.sub(r'/\*.*?\*/', ' ', text, flags=re.S)
text = re.sub(r'--[^\n]*', ' ', text)
normalized = re.sub(r'\s+', ' ', text).strip()
# ON CONFLICT ... DO NOTHING is data-only idempotent setup; remove only
# that exact clause before the procedural-keyword scan. Standalone DO blocks
# and every other procedural or privilege statement remain forbidden.
scan_text = re.sub(r'\bon\s+conflict\s*\([^;]*?\)\s+do\s+nothing\b', ' ', normalized, flags=re.I)
forbidden = re.compile(
    r'\b(create|alter|drop|truncate|grant|revoke|comment|vacuum|analyze|reindex|cluster|refresh|copy|do|call|execute|prepare|deallocate|listen|notify|security)\b',
    re.I,
)
if forbidden.search(scan_text):
    raise SystemExit('validation fixture may contain data setup only; schema/privilege/procedural statements are forbidden')
statements = [s.strip() for s in normalized.split(';') if s.strip()]
allowed = re.compile(r'^(insert\s+into|update\s+|delete\s+from|select\s+)', re.I)
if not statements or any(not allowed.match(s) for s in statements):
    raise SystemExit('validation fixture statements must begin with INSERT, UPDATE, DELETE, or SELECT')
print(f'validation fixture safety check passed ({len(statements)} statement(s))')
PY
fi

phase="schema dump sanitation"
python3 - "$schema_dump" "$schema_clone" <<'PY'
import re
import sys
from pathlib import Path

source = Path(sys.argv[1])
target = Path(sys.argv[2])
lines = source.read_text(encoding='utf-8').splitlines(keepends=True)
pattern = re.compile(r'^\s*ALTER TABLE .+ (DISABLE|ENABLE) TRIGGER ALL;\s*$')
kept = []
disabled = 0
enabled = 0
for line in lines:
    match = pattern.match(line)
    if not match:
        kept.append(line)
    elif match.group(1) == 'DISABLE':
        disabled += 1
    else:
        enabled += 1
if disabled != enabled:
    raise SystemExit(
        f'unbalanced restore-only trigger toggles: {disabled} disable vs {enabled} enable'
    )
target.write_text(''.join(kept), encoding='utf-8')
print(f'removed {disabled + enabled} restore-only trigger toggle statement(s)')
PY

# Institutional Presence V1: only the generated, byte-pinned shared migration
# invokes the approved signed local witness. Never execute candidate-supplied
# Python, access a hosted database, change an ACL, or read production rows.
signed_titus_presence_probe=false
if [ "$version" = 20261230145738 ]; then
  presence_root="$repo_root/candidates/shared_titus_institutional_presence_v1"
  if [ "$lane" != shared ] ||
     [ "$(basename "$candidate_migration")" != "20261230145738_shared_titus_institutional_presence_v1.sql" ] ||
     [ -n "$candidate_fixture" ] || [ -z "$candidate_validation" ] ||
     [ "$(git hash-object "$candidate_migration")" != fc589ddc63340a9c4c3dca3402ebcdb4e34678e0 ] ||
     [ "$(git hash-object "$candidate_validation")" != aedf6be56a7b24fce474e68c4c34cc5f96a0a10e ] ||
     [ "$(git hash-object "$presence_root/signed_witness.py")" != 1e9511130c540aaf01780176d0bd4199ee434098 ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-atlas-c1-signed-http.py")" != 1b82e698705e473280f1fc55b0e762bce243effb ] ||
     [ "$(git hash-object "$repo_root/scripts/prepare-radio-signed-fixture-foundation.py")" != 0203cd7f1771228a95bab0ea2943dcc21a6e84ee ] ||
     [ "$(git hash-object "$repo_root/scripts/validate-radio-publication-signed-http.py")" != 31deb85b1a6faa7e3c87b1c9f2b3c4310cce16f5 ] ||
     [ -n "${NOEL_CORE_DATABASE_URL:-}${DATABASE_URL:-}${SUPABASE_DB_URL:-}${SUPABASE_ACCESS_TOKEN:-}${SUPABASE_SERVICE_ROLE_KEY:-}${SUPABASE_SECRET_KEY:-}" ]; then
    echo 'Institutional Presence requires exact reviewed source, postconditions and trusted local witness; no fixture or hosted credential.' >&2
    exit 2
  fi
  signed_titus_presence_probe=true
fi

phase="disposable database startup"
mkdir -p "$project_dir"
cd "$project_dir"
supabase init --force

# Choose an isolated local database port and project identity. This matters
# on persistent/self-hosted runners where another Supabase project may already
# own the CLI default port 54322. No production URL is used beyond the prior
# schema-only snapshot step.
local_database_port="$(python3 - <<'PY'
import secrets
import socket
# A successful connect_ex is not a reliable host-port reservation: another
# Docker bridge can bind 0.0.0.0 while no local listener answers 127.0.0.1.
# Randomized candidates reduce cross-job races; try a real wildcard bind.
ports=list(range(38000, 61000))
# Reserve the reviewed completed-intake API port; keep the canonical range.
ports.remove(55321)
secrets.SystemRandom().shuffle(ports)
for port in ports[:256]:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as sock:
        try:
            sock.bind(("0.0.0.0", port))
        except OSError:
            continue
        print(port)
        break
else:
    raise SystemExit("No bindable disposable database port found")
PY
)"
python3 - "$project_dir/supabase/config.toml" "$local_database_port" "$version" "$signed_radio_completed_intake_probe" <<'PY'
from pathlib import Path
import re
import sys
import uuid

config_path = Path(sys.argv[1])
port = int(sys.argv[2])
version = sys.argv[3]
completed_intake = sys.argv[4] == "true"
if completed_intake and port == 55321:
    raise SystemExit("Disposable DB port conflicts with fixed completed intake API port")
text = config_path.read_text(encoding="utf-8")
section = ""
found_port = False
found_identity = False
found_completed_api_port = False
out = []
for line in text.splitlines(keepends=True):
    stripped = line.strip()
    if stripped.startswith("[") and stripped.endswith("]"):
        section = stripped
    if section == "" and re.match(r'^project_id\s*=', stripped):
        line = f'project_id = "validation_{version}_{uuid.uuid4().hex[:8]}"\n'
        found_identity = True
    elif section == "[db]" and re.match(r'^port\s*=', stripped):
        line = f'port = {port}\n'
        found_port = True
    elif completed_intake and section == "[api]" and re.match(r'^port\s*=', stripped):
        line = 'port = 55321\n'
        found_completed_api_port = True
    out.append(line)
if completed_intake and not found_completed_api_port:
    raise SystemExit("Exact reviewed completed intake API port not configured")
if not found_port or not found_identity:
    raise SystemExit("Could not establish isolated local project ID and database port")
config_path.write_text("".join(out), encoding="utf-8")
print(f"Disposable local validation DB port: {port}")
PY
database_url="postgresql://postgres:postgres@127.0.0.1:${local_database_port}/postgres"
if [ "$signed_neim_musician_probe" = true ]; then
  python3 "$neim_source/configure-local-oauth.py" "$project_dir/supabase/config.toml"
fi
# ACCESS-03A: startup must use the default exposed schemas. The production-
# shaped atlas schema does not exist until the later schema restore. Exposing
# atlas before startup makes PostgREST health check fail (PGRST002 / 3F000).
# Only after restoration and local SQL postconditions are complete will this
# one disposable clone enable atlas through database-local PostgREST config.
local_started=true
startup_attempt=1
startup_max_attempts=4
startup_delays=(0 15 30 60)
while [ "$startup_attempt" -le "$startup_max_attempts" ]; do
  startup_log="$artifacts_dir/disposable-database-startup-attempt-${startup_attempt}.log"
  if [ "${startup_delays[$((startup_attempt - 1))]}" -gt 0 ]; then
    sleep "${startup_delays[$((startup_attempt - 1))]}"
  fi

  set +e
  if [ "$t5_signed_study" = true ] || [ "$person_day_arbitration_probe" = true ] || [ "$signed_titus_institution_foundation" = true ] || [ "$signed_titus_institutional_classroom_matrix" = true ] || [ "${signed_neim_musician_probe:-false}" = true ] || [ "${signed_los_domos_preparation:-false}" = true ] || [ "${signed_practice_reference:-false}" = true ]; then
    supabase start -x realtime,storage-api,imgproxy,mailpit,postgres-meta,studio,edge-runtime,logflare,vector,supavisor >"$startup_log" 2>&1
  elif [ "${signed_titus_presence_probe:-false}" = true ]; then
    # Institutional Presence uses the same local Auth/REST service footprint.
    supabase start -x realtime,storage-api,imgproxy,mailpit,postgres-meta,studio,edge-runtime,logflare,vector,supavisor >"$startup_log" 2>&1
  elif [ "$signed_sk101_course_management_probe" = true ] || [ "$signed_sk101_admission_probe" = true ] || [ "$signed_sk101_draft_fence_probe" = true ] || [ "$signed_sk101_standing_management_probe" = true ]; then
    # Same disposable PostgreSQL/Auth/REST footprint as the existing signed Course proof.
    supabase start -x realtime,storage-api,imgproxy,mailpit,postgres-meta,studio,edge-runtime,logflare,vector,supavisor >"$startup_log" 2>&1
  elif [ "$signed_radio_completed_intake_probe" = true ]; then
    # The held completed intake uses the same service footprint, on its
    # reviewed local API origin; never execute the prior publication journey.
    supabase start -x realtime,imgproxy,mailpit,postgres-meta,studio,edge-runtime,logflare,vector,supavisor >"$startup_log" 2>&1
  elif [ "$signed_radio_publication_probe" = true ]; then
    # Real local Auth, PostgREST, Storage and native worker/callback LOGIN only.
    supabase start -x realtime,imgproxy,mailpit,postgres-meta,studio,edge-runtime,logflare,vector,supavisor >"$startup_log" 2>&1
  elif [ "$signed_private_callback_executor_probe" = true ] || [ "$signed_private_callback_runtime_probe" = true ]; then
    # Genuine loopback GoTrue, Storage, REST and DB on the ORIGINAL protected clone.
    supabase start -x realtime,imgproxy,mailpit,postgres-meta,studio,edge-runtime,logflare,vector,supavisor >"$startup_log" 2>&1
  elif [ "$signed_generated_listening_storage_probe" = true ]; then
    # Storage, Auth, REST and Kong must all run; no unrelated services.
    supabase start -x realtime,imgproxy,mailpit,postgres-meta,studio,edge-runtime,logflare,vector,supavisor >"$startup_log" 2>&1
  elif [ "$signed_private_mp3_profile_probe" = true ]; then
    # Only local GoTrue, REST and PostgreSQL for signed profile proof.
    # Storage is not used; this remains profile-only, no byte transfer.
    supabase start -x realtime,storage-api,imgproxy,mailpit,postgres-meta,studio,edge-runtime,logflare,vector,supavisor >"$startup_log" 2>&1
  elif [ "$signed_private_course_working_loop_probe" = true ]; then
    # Same local GoTrue, REST and PostgreSQL footprint, on the pinned Course package.
    supabase start -x realtime,storage-api,imgproxy,mailpit,postgres-meta,studio,edge-runtime,logflare,vector,supavisor >"$startup_log" 2>&1
  elif [ "$signed_legacy_farm_invite_probe" = true ]; then
    # Existing local Auth/PostgREST footprint; preserve all older predicates.
    supabase start -x realtime,storage-api,imgproxy,mailpit,postgres-meta,studio,edge-runtime,logflare,vector,supavisor >"$startup_log" 2>&1
  elif [ "$signed_http_probe" = true ] || [ "$signed_date_http_probe" = true ] ||
     [ "$signed_schedule_preflight_probe" = true ] ||
      [ "$signed_event_writer_probe" = true ] ||
      [ "$signed_calendar_reader_probe" = true ] ||
      [ "$signed_work_prerequisite_probe" = true ] ||
      [ "$signed_connected_work_prerequisite_probe" = true ] ||
      [ "$signed_existing_person_auth_claim_probe" = true ] ||
       [ "$signed_person_weight_probe" = true ] ||
       [ "$signed_person_collections_probe" = true ] ||
       [ "$signed_person_period_probe" = true ] ||
       [ "$signed_foundry_workspace_probe" = true ] ||
       [ "$signed_foundry_historical_probe" = true ] ||
       [ "$signed_atlas_proper_inventory_probe" = true ] ||
       [ "$signed_atlas_proper_needs_probe" = true ] ||
       [ "$signed_native_standing_work_probe" = true ] ||
       [ "$signed_program_author_probe" = true ] ||
       [ "$signed_universal_program_probe" = true ] ||
       [ "$signed_program_author_notes_probe" = true ] ||
       [ "$signed_person_push_test_probe" = true ] ||
       [ "$signed_program_source_identity_probe" = true ] ||
       [ "$signed_household_lifecycle_probe" = true ] ||
       [ "$signed_household_renewal_initial_probe" = true ] ||
       [ "$signed_clean_renewal_initial_probe" = true ] ||
       [ "$signed_household_renewal_due_probe" = true ] ||
       [ "$signed_clean_renewal_due_probe" = true ] ||
       [ "$signed_household_original_repair_probe" = true ] ||
       [ "$signed_universal_original_work_probe" = true ] ||
       [ "$signed_work_self_assignment_probe" = true ] ||
       [ "$signed_native_intake_responsibility_probe" = true ] ||
       [ "$signed_native_work_journal_probe" = true ] ||
       [ "$signed_native_original_work_comments_probe" = true ] ||
       [ "$signed_care_single_done_probe" = true ] ||
       [ "$private_cumulative_planning_probe" = true ] ||
       [ -n "$private_capacity_variant" ] ||
       [ "$existing_person_capacity_lifecycle_probe" = true ] ||
       [ "$existing_person_capacity_guard_correction_probe" = true ] ||
       [ "$existing_person_capacity_guard_composed_probe" = true ] ||
       [ -n "$native_plan_transition_variant" ] ||
       [ "$signed_native_work_release_probe" = true ] ||
       [ "$signed_personal_task_amendment_probe" = true ] ||
       [ "$signed_personal_task_progress_probe" = true ] ||
       [ "$signed_ordinary_native_work_probe" = true ] ||
       [ "$signed_personal_connected_assignment_probe" = true ] ||
       [ "$signed_personal_optional_date_probe" = true ] ||
       [ "$signed_task_initial_details_probe" = true ] ||
       [ "$signed_titus_object_title_probe" = true ] ||
       [ "$signed_ledger_reciprocal_probe" = true ] ||
       [ "$signed_ledger_disposition_v2_probe" = true ] ||
       [ "$signed_legacy_queue_owner_probe" = true ] ||
       [ "$signed_unified_today_p0_probe" = true ] ||
       [ "$signed_person_mail_probe" = true ] ||
       [ "$signed_venue_bed_probe" = true ] ||
       [ "$signed_access01_event_choices_probe" = true ] ||
       [ "$signed_access02_my_work_probe" = true ] ||
       [ "$signed_access03_zone_retirement_probe" = true ]; then
    # The source-governed signed care/Done test requires only PostgreSQL,
    # local GoTrue, PostgREST and the Kong API gateway. Pulling Studio,
    # analytics, Realtime, storage and auxiliary containers consumed the
    # public ECR quota before signed tests could start (two protected runs).
    # Limit this to the existing care probe; no change to other clone lanes,
    # image registries, pinned CLI, health checks, JWT verification or SQL.
    if [ "$orphan_queue_retirement_proof" = true ] || [ "$obsolete_unfinished_retirement_proof" = true ]; then
      supabase start -x realtime,storage-api,imgproxy,mailpit,postgres-meta,studio,edge-runtime,logflare,vector,supavisor >"$startup_log" 2>&1
    elif [ "$private_cumulative_planning_probe" = true ]; then
      supabase start -x realtime,storage-api,imgproxy,mailpit,postgres-meta,studio,edge-runtime,logflare,vector,supavisor >"$startup_log" 2>&1
    elif [ "$signed_care_single_done_probe" = true ] ||
       [ -n "$native_plan_transition_variant" ] ||
       [ "$signed_native_work_release_probe" = true ] ||
       [ "$signed_personal_task_amendment_probe" = true ] ||
       [ "$signed_personal_task_progress_probe" = true ] ||
       [ "$signed_ordinary_native_work_probe" = true ] ||
       [ "$signed_personal_connected_assignment_probe" = true ] ||
       [ "$signed_personal_optional_date_probe" = true ] ||
       [ "$signed_task_initial_details_probe" = true ] ||
       [ "$signed_titus_object_title_probe" = true ] ||
       [ "$signed_native_intake_responsibility_probe" = true ] ||
       [ "$signed_native_work_journal_probe" = true ] ||
       [ "$signed_native_original_work_comments_probe" = true ] ||
       [ "$signed_ledger_reciprocal_probe" = true ] ||
       [ "$signed_ledger_disposition_v2_probe" = true ] ||
       [ "$signed_legacy_queue_owner_probe" = true ] ||
       [ "$signed_venue_bed_probe" = true ] ||
       [ "$signed_access01_event_choices_probe" = true ] ||
       [ "$signed_access02_my_work_probe" = true ] ||
       [ "$signed_access03_zone_retirement_probe" = true ]; then
      supabase start -x realtime,storage-api,imgproxy,mailpit,postgres-meta,studio,edge-runtime,logflare,vector,supavisor >"$startup_log" 2>&1
    else
      supabase start >"$startup_log" 2>&1
    fi
  else
    supabase db start >"$startup_log" 2>&1
  fi
  startup_status=$?
  set -e

  if [ "$startup_status" -eq 0 ]; then
    cat "$startup_log"
    break
  fi

  cat "$startup_log" >&2
  # An occupied local port is not a registry rate limit. Isolated port
  # selection above avoids that failure rather than blindly retrying it.
  if ! grep -Eiq '(toomanyrequests|too many requests|rate[ -]?limit|rate exceeded|429)' "$startup_log"; then
    echo "Disposable database startup failed for a non-registry-throttling reason on attempt ${startup_attempt}." >&2
    exit "$startup_status"
  fi

  if [ "$startup_attempt" -eq "$startup_max_attempts" ]; then
    echo "Disposable database startup remained registry-throttled after ${startup_max_attempts} attempts." >&2
    exit "$startup_status"
  fi

  echo "Registry throttling detected during disposable database startup; cleaning partial state before retry $((startup_attempt + 1))/${startup_max_attempts}." >&2
  supabase stop --no-backup >>"$artifacts_dir/cleanup.log" 2>&1 || true
  startup_attempt=$((startup_attempt + 1))
done

phase="production custom-role restore"
psql "$database_url" -X -v ON_ERROR_STOP=1 -f "$roles_dump" \
  >"$artifacts_dir/restore-roles.log" 2>&1

# Preserve the installed worker-owned functions during disposable restore.
# PostgreSQL ALTER ... OWNER requires SET authority even if pg_dump emits
# no standalone SET ROLE. Reuse the installed worker migration's temporary
# self-grant pattern, not broad persistent membership grants.
phase="prepare disposable worker-owner restore membership"
worker_restore_grant=false
restore_schema_input="$schema_clone"
if grep -Eq '(OWNER TO|SET ROLE)[[:space:]]+"?transcript_core_outbound_job_writer_v1"?[[:space:]]*;' "$schema_clone"; then
  [[ "$database_url" == "postgresql://postgres:postgres@127.0.0.1:${local_database_port}/postgres" ]]
  [[ "$local_database_port" =~ ^[0-9]+$ ]]
  (( local_database_port >= 38000 && local_database_port <= 60999 ))
  psql "$database_url" -X -v ON_ERROR_STOP=1 >"$artifacts_dir/restore-role-memberships.log" 2>&1 <<'SQL'
DO $worker_owner_restore$
BEGIN
 IF session_user <> 'postgres' OR current_user <> 'postgres' THEN
  RAISE EXCEPTION 'Unexpected disposable restore identity'; END IF;
 IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='transcript_core_outbound_job_writer_v1'
    AND NOT rolcanlogin AND NOT rolsuper AND NOT rolbypassrls)
 OR NOT EXISTS (SELECT 1 FROM pg_auth_members
    WHERE roleid='transcript_core_outbound_job_writer_v1'::regrole AND member='postgres'::regrole
      AND admin_option AND NOT inherit_option AND NOT set_option)
 OR EXISTS (SELECT 1 FROM pg_auth_members
    WHERE roleid='transcript_core_outbound_job_writer_v1'::regrole AND member='postgres'::regrole
      AND (grantor='postgres'::regrole OR inherit_option OR set_option))
 THEN RAISE EXCEPTION 'Refuse unexpected restored worker owner membership'; END IF;
 EXECUTE 'GRANT transcript_core_outbound_job_writer_v1 TO postgres WITH SET TRUE, INHERIT TRUE GRANTED BY postgres';
 IF NOT EXISTS (SELECT 1 FROM pg_auth_members
    WHERE roleid='transcript_core_outbound_job_writer_v1'::regrole AND member='postgres'::regrole
      AND grantor='postgres'::regrole AND set_option AND inherit_option)
 THEN RAISE EXCEPTION 'Disposable worker ownership restore grant missing'; END IF;
END
$worker_owner_restore$;
SQL
  worker_restore_grant=true
  phase="prepare disposable worker-owner schema creation grants"
  restore_schema_input="$runtime_dir/production-user-schema-worker-restore.sql"
  python3 "$repo_root/scripts/prepare-worker-owner-schema-restore.py" "$schema_clone" "$restore_schema_input"
fi

phase="production user-schema restore"
psql "$database_url" -X -v ON_ERROR_STOP=1 -f "$restore_schema_input" \
  >"$artifacts_dir/restore-schema.log" 2>&1

if [ "$worker_restore_grant" = true ]; then
  phase="restore original worker-owner membership boundary"
  psql "$database_url" -X -v ON_ERROR_STOP=1 >>"$artifacts_dir/restore-role-memberships.log" 2>&1 <<'SQL'
DO $worker_owner_cleanup$
BEGIN
 -- Restore only the two schema CREATE permissions used for ownership transfer.
 REVOKE CREATE ON SCHEMA transcript_core,transcript_core_worker_v1 FROM transcript_core_outbound_job_writer_v1;
 IF has_schema_privilege('transcript_core_outbound_job_writer_v1','transcript_core','CREATE')
 OR has_schema_privilege('transcript_core_outbound_job_writer_v1','transcript_core_worker_v1','CREATE')
 THEN RAISE EXCEPTION 'Worker owner schema CREATE boundary not restored'; END IF;
 EXECUTE 'REVOKE transcript_core_outbound_job_writer_v1 FROM postgres GRANTED BY postgres';
 IF NOT EXISTS (SELECT 1 FROM pg_auth_members
    WHERE roleid='transcript_core_outbound_job_writer_v1'::regrole AND member='postgres'::regrole
      AND admin_option AND NOT inherit_option AND NOT set_option)
 OR EXISTS (SELECT 1 FROM pg_auth_members
    WHERE roleid='transcript_core_outbound_job_writer_v1'::regrole AND member='postgres'::regrole
      AND (grantor='postgres'::regrole OR inherit_option OR set_option))
 THEN RAISE EXCEPTION 'Worker owner membership parity not restored'; END IF;
 RAISE NOTICE 'PASS disposable worker-owned schema restored; original membership boundary restored before validation';
END
$worker_owner_cleanup$;
SQL
fi

# Exact v2 package: establish parity for the already-installed v1 RPCs only.
# No candidate ACLs are adjusted; the unchanged v2 postconditions and signed
# acceptance still have to pass. Production ACL metadata is read-only.
if [ "$signed_neim_continuity_probe" = true ]; then
  phase="Neim v1 restored ACL parity"
  [[ "$version" == 20261213190836 ]]
  [[ "$database_url" == "postgresql://postgres:postgres@127.0.0.1:${local_database_port}/postgres" ]]
  [[ "$local_database_port" =~ ^[0-9]+$ ]]
  (( local_database_port >= 38000 && local_database_port <= 60999 ))
  neim_acl_snapshot="$repo_root/scripts/neim-v1-acl-snapshot.sql"
  neim_acl_compare="$repo_root/scripts/compare-neim-v1-acl.py"
  neim_acl_parity="$repo_root/scripts/neim-v1-disposable-acl-parity.sql"
  test "$(git hash-object "$neim_acl_snapshot")" = b2e08837ae20f03e43068e7ca72d67714153371b
  test "$(git hash-object "$neim_acl_compare")" = 0b3563324f4878d8409e5fbed9115a8a592d978a
  test "$(git hash-object "$neim_acl_parity")" = e9271335e36da745aa4ff4751756aa44773daba9
  source_acl="$artifacts_dir/neim-v1-source-acl-before.json"
  cmp "$source_acl" "$artifacts_dir/neim-v1-source-acl-after.json"
  psql "$database_url" -X -qAt -v ON_ERROR_STOP=1 -f "$neim_acl_snapshot" >"$artifacts_dir/neim-v1-restored-acl.json"
  action="$(python3 "$neim_acl_compare" "$source_acl" "$artifacts_dir/neim-v1-restored-acl.json" --gate before 2>"$artifacts_dir/neim-v1-acl-gate.log")"
  case "$action" in
    repair)
      PGOPTIONS="-c neim.disposable_acl_parity=true" \
        psql "$database_url" -X -v ON_ERROR_STOP=1 -f "$neim_acl_parity" >"$artifacts_dir/neim-v1-local-acl-repair.log" 2>&1
      ;;
    match) ;;
    *) exit 2 ;;
  esac
  psql "$database_url" -X -qAt -v ON_ERROR_STOP=1 -f "$neim_acl_snapshot" >"$artifacts_dir/neim-v1-parity-acl.json"
  test "$(python3 "$neim_acl_compare" "$source_acl" "$artifacts_dir/neim-v1-parity-acl.json" --gate after 2>>"$artifacts_dir/neim-v1-acl-gate.log")" = match
  printf 'PASS exact restored Neim v1 function ACL parity (%s)\n' "$action" >>"$artifacts_dir/neim-v1-acl-gate.log"
fi

# Ordinary Work diagnostic only: report narrow catalog state on this disposable
# clone and direct target ACL statements actually present in the authorized
# schema dump. Never query the hosted DB or change grants to make a test pass.
if [ "$signed_ordinary_native_work_probe" = true ]; then
  phase="ordinary native Work restored adapter ACL diagnosis"
  [[ "$database_url" == "postgresql://postgres:postgres@127.0.0.1:${local_database_port}/postgres" ]]
  ordinary_work_acl_catalog() {
    local stage="$1"
    psql "$database_url" -X -qAt -v ON_ERROR_STOP=1 >"$artifacts_dir/ordinary-work-acl-$stage.json" 2>"$artifacts_dir/ordinary-work-acl-$stage.log" <<'SQL'
BEGIN TRANSACTION ISOLATION LEVEL REPEATABLE READ READ ONLY;
SET LOCAL search_path=pg_catalog;
WITH targets(signature) AS (VALUES
 ('atlas.personal_connected_task_choices_self_api_v1()'),
 ('public.personal_connected_task_choices_self_api_v1()'),
 ('atlas.create_connected_personal_task_self_api_v1(text,date,uuid,uuid)'),
 ('public.create_connected_personal_task_self_api_v1(text,date,uuid,uuid)'),
 ('atlas.create_self_ledger_task_self_api_v1(uuid,text,date,uuid)'),
 ('public.create_self_ledger_task_self_api_v1(uuid,text,date,uuid)'),
 ('atlas.create_contextual_ledger_work_self_api_v1(uuid,uuid,uuid,text,uuid,date,boolean,uuid)'),
 ('public.create_contextual_ledger_work_self_api_v1(uuid,uuid,uuid,text,uuid,date,boolean,uuid)')
), catalog AS (
 SELECT t.signature, p.oid, p.proowner, p.pronamespace, p.prosecdef,
        p.proconfig, p.proacl, md5(p.prosrc) AS body_md5
 FROM targets t LEFT JOIN pg_proc p ON p.oid=to_regprocedure(t.signature)
), details AS (
 SELECT signature, oid IS NOT NULL AS present, pg_get_userbyid(proowner) AS owner,
        prosecdef AS security_definer, proconfig AS configuration, body_md5,
        has_function_privilege('anon',oid,'EXECUTE') AS anon_execute,
        has_function_privilege('authenticated',oid,'EXECUTE') AS authenticated_execute,
        has_function_privilege('service_role',oid,'EXECUTE') AS service_execute,
        coalesce((SELECT jsonb_agg(jsonb_build_object(
          'grantee',CASE WHEN a.grantee=0 THEN 'PUBLIC' ELSE pg_get_userbyid(a.grantee) END,
          'grantor',pg_get_userbyid(a.grantor),'privilege',a.privilege_type,
          'grantable',a.is_grantable) ORDER BY a.grantee=0 DESC,pg_get_userbyid(a.grantee),pg_get_userbyid(a.grantor),a.privilege_type,a.is_grantable)
          FROM aclexplode(coalesce(proacl,acldefault('f',proowner))) a),'[]'::jsonb) AS acl,
        coalesce((SELECT jsonb_agg(jsonb_build_object(
          'scope',CASE WHEN d.defaclnamespace=0 THEN 'global' ELSE n.nspname END,
          'grantee',CASE WHEN a.grantee=0 THEN 'PUBLIC' ELSE pg_get_userbyid(a.grantee) END,
          'privilege',a.privilege_type,'grantable',a.is_grantable)
          ORDER BY d.defaclnamespace=0 DESC,n.nspname,pg_get_userbyid(a.grantee),a.privilege_type,a.is_grantable)
          FROM pg_default_acl d LEFT JOIN pg_namespace n ON n.oid=d.defaclnamespace
          CROSS JOIN LATERAL aclexplode(d.defaclacl) a
          WHERE d.defaclobjtype='f' AND d.defaclrole=catalog.proowner
            AND d.defaclnamespace IN (0,catalog.pronamespace)),'[]'::jsonb) AS function_default_acl
 FROM catalog
)
SELECT jsonb_build_object('scope','disposable-clone-only','functions',jsonb_agg(to_jsonb(details) ORDER BY signature)) FROM details;
ROLLBACK;
SQL
  }
  ordinary_work_acl_catalog restored
  # Export only explicitly bounded GRANT/REVOKE statements about the eight
  # functions, never function bodies, the raw dump, role dumps or credentials.
  python3 - "$schema_dump" "$artifacts_dir/ordinary-work-dump-acl.json" <<'PY'
import json,re,sys
from pathlib import Path
names=("personal_connected_task_choices_self_api_v1","create_connected_personal_task_self_api_v1",
       "create_self_ledger_task_self_api_v1","create_contextual_ledger_work_self_api_v1")
pattern=re.compile(r'^\s*(?:--\s*)?(GRANT|REVOKE)\s+(ALL(?: PRIVILEGES)?|EXECUTE)\s+ON FUNCTION\s+("?(?:atlas|public)"?\."?(?:'+ '|'.join(names)+r')"?)\s*(\([a-zA-Z0-9_", .]*\))\s+(TO|FROM)\s+([a-zA-Z0-9_", ]+?)(?:\s+WITH GRANT OPTION|\s+RESTRICT|\s+CASCADE)?;\s*$',re.I)
found=[]
for line in Path(sys.argv[1]).read_text(encoding="utf-8").splitlines():
    m=pattern.fullmatch(line)
    if m:
        found.append({"operation":m[1],"privilege":m[2],"function":m[3],"arguments":m[4],
                      "direction":m[5],"roles":m[6],"commented":line.lstrip().startswith("--")})
Path(sys.argv[2]).write_text(json.dumps({"scope":"already-authorized schema dump text; absence of a statement is not live ACL evidence",
                                       "statements":found},indent=2)+"\n")
PY
fi



if [ "$signed_sk101_standing_management_probe" = true ] &&
   [[ "$(basename "$candidate_migration")" = 20261203021156_shared_sk101_standing_management_v1.sql ]]; then
  phase="numbered SK101 disposable clone ACL parity"
  sk101_snapshot="$repo_root/scripts/sk101-acl-snapshot.sql"
  sk101_compare="$repo_root/scripts/compare-sk101-acl.py"
  sk101_parity="$repo_root/scripts/sk101-disposable-acl-parity.sql"
  test "$(git hash-object "$sk101_snapshot")" = 357914667832c238d6eb76d79ffd293a2d121ecd
  test "$(git hash-object "$sk101_compare")" = dc3c831f5c1ae36ef63385cd0fad5f632cfbc187
  test "$(git hash-object "$sk101_parity")" = b41f053caf09a00a5d73d58bf593a131a817378f
  [[ "$database_url" == "postgresql://postgres:postgres@127.0.0.1:${local_database_port}/postgres" ]]
  source_acl="$artifacts_dir/sk101-source-acl-before.json"
  cmp "$source_acl" "$artifacts_dir/sk101-source-acl-after.json"
  restored_acl="$artifacts_dir/sk101-restored-acl.json"
  parity_acl="$artifacts_dir/sk101-parity-acl.json"
  psql "$database_url" -X -qAt -v ON_ERROR_STOP=1 -f "$sk101_snapshot" >"$restored_acl"
  python3 "$sk101_compare" "$source_acl" "$restored_acl" >"$artifacts_dir/sk101-source-vs-restore.json"
  action="$(python3 "$sk101_compare" "$source_acl" "$restored_acl" --gate before 2>"$artifacts_dir/sk101-acl-gate.log")"
  case "$action" in
    repair)
      PGOPTIONS="-c sk101.disposable_clone=true" \
        psql "$database_url" -X -v ON_ERROR_STOP=1 -f "$sk101_parity" >"$artifacts_dir/sk101-local-acl-repair.log" 2>&1
      ;;
    match) ;;
    *) exit 2 ;;
  esac
  psql "$database_url" -X -qAt -v ON_ERROR_STOP=1 -f "$sk101_snapshot" >"$parity_acl"
  test "$(python3 "$sk101_compare" "$source_acl" "$parity_acl" --gate after 2>>"$artifacts_dir/sk101-acl-gate.log")" = match
  printf 'PASS exact source function ACL parity (%s)\n' "$action" >>"$artifacts_dir/sk101-acl-gate.log"
fi

# T5 only: use the job-created local database container's Unix socket.
# Assertions run in the candidate transaction and it must roll back.
# Do not enter migration application, persistent validation or release lint.
if [ "$t5_rollback_shape" = true ]; then
  phase="T5 disposable rollback-only shape"
  local_project_id="$(python3 - "$project_dir/supabase/config.toml" <<'PY'
import re,sys,tomllib
with open(sys.argv[1],"rb") as f:
    value=tomllib.load(f)["project_id"]
assert re.fullmatch(r"validation_20261119100000_[0-9a-f]{8}",value)
print(value)
PY
)"
  local_container="supabase_db_$local_project_id"
  test "$(docker inspect --format '{{.State.Running}}' "$local_container")" = true
  docker port "$local_container" 5432/tcp | grep -Eq ":$local_database_port$"
  test "$(docker exec "$local_container" psql -X -U postgres -d postgres -Atqc "SELECT current_setting('server_version_num')::int/10000,inet_server_addr() IS NULL,current_user")" = '17|t|postgres'
  docker exec -i "$local_container" psql -X -U postgres -d postgres -v ON_ERROR_STOP=1 \
    <"$candidate_migration" >"$artifacts_dir/t5-rollback-only.log" 2>&1
  test "$(docker exec "$local_container" psql -X -U postgres -d postgres -Atqc "SELECT to_regclass('atlas.teaching_course_composition_revisions') IS NULL AND to_regclass('atlas.teaching_course_private_answer_submissions') IS NULL AND NOT EXISTS (SELECT 1 FROM pg_attribute WHERE attrelid='atlas.teaching_course_versions'::regclass AND attname='publication_request_id' AND NOT attisdropped)")" = t
  echo 'PASS T5 restored schema compilation and private ACL postconditions; rollback confirmed.'
  if [ "$t5_signed_study" = true ]; then
    phase="T5 signed fictional HTTP proof"
    # Only on this job-owned disposable clone: retain the just-proved source
    # to exercise independent GoTrue transactions. No production migration.
    python3 - "$candidate_migration" "$runtime_dir/t5-signed-local-only.sql" <<'PY'
from pathlib import Path
import sys
s=Path(sys.argv[1]).read_text()
assert s.rstrip().endswith("ROLLBACK;")
Path(sys.argv[2]).write_text(s.rstrip()[:-len("ROLLBACK;")]+"COMMIT;\n")
PY
    docker exec -i "$local_container" psql -X -U postgres -d postgres -v ON_ERROR_STOP=1 \
      <"$runtime_dir/t5-signed-local-only.sql" >"$artifacts_dir/t5-local-install.log" 2>&1
    psql "$database_url" -X -v ON_ERROR_STOP=1 -c "NOTIFY pgrst, 'reload schema'" >"$artifacts_dir/t5-local-reload.log" 2>&1
    python3 "$repo_root/scripts/validate-titus-t5-signed-study-http.py" --db-url "$database_url" --output "$artifacts_dir/t5-signed-receipt.txt" >"$artifacts_dir/t5-signed-local.log" 2>&1
    test "$(cat "$artifacts_dir/t5-signed-receipt.txt")" = 'PASS T5 independent local signed study journey'
    echo 'PASS T5 independent local signed study journey; disposable clone only.'
  fi
  exit 0
fi

run_lint() {
  lint_name="$1"
  lint_output="$artifacts_dir/schema-lint-${lint_name}.raw.log"
  set +e
  if [[ "$lane" == "noel" ]]; then
    # Noel owns draft Reality Pools and core/intelligence evidence infrastructure.
    # Compare *changes* to the inherited lint baseline, not existing lint debt.
    supabase db lint --local --schema draft,core,intelligence --level error --fail-on error >"$lint_output" 2>&1
  elif [[ "$lane" == "titus" ]]; then
    # Titus's structural release must lint Titus, not accidentally pass on Atlas.
    # Do not widen this to private Noel research or unrelated application schemas.
    supabase db lint --local --schema titus --level error --fail-on error >"$lint_output" 2>&1
  else
    supabase db lint --local --schema atlas --level error --fail-on error >"$lint_output" 2>&1
  fi
  lint_status=$?
  set -e
  printf '%s\n' "$lint_status" > "$artifacts_dir/schema-lint-${lint_name}.exit-code.txt"
}

# W07 direct-original only: re-establish the verified released REST ACL
# baseline for the exact held correction or its byte-identical generated
# migration package. Signed tests confirmed the local restore creates 16
# extra direct grants; the same correction is required in the release clone.
# No production credentials, arbitrary package, or release-script path.
w07_generated_parity=false
if [ "$version" = 20261119230336 ] &&
   [ "$(basename "$candidate_migration")" = 20261119230336_atlas_native_shared_work_direct_original_v1.sql ]; then
  w07_generated_parity=true
fi
if { [ "$signed_native_original_work_comments_probe" = true ] &&
     [[ "${REQUEST_SCOPE:-}" == w07_direct_original_* ]]; } ||
   [ "$w07_generated_parity" = true ]; then
  phase="W07 disposable direct-original REST ACL parity"
  if { [ "$w07_generated_parity" = false ] &&
       [[ "${REQUEST_SCOPE:-}" != w07_direct_original_signed_clone_test_only &&
          "${REQUEST_SCOPE:-}" != w07_direct_original_privacy_clone_test_only ]]; } ||
     { [ "$w07_generated_parity" = true ] &&
       { [ -n "${REQUEST_SCOPE:-}" ] ||
         [ -z "$candidate_fixture" ] ||
         [ "$(git hash-object "$candidate_fixture")" != 5689af4e122c358261ea5f43b67c80098b6d5edf ]; }; } ||
     [ "$lane" != atlas ] ||
     [ "$(git hash-object "$candidate_migration")" != e590441c4c10a75c15f811227b9f62a15f0be107 ] ||
     [ "$(git hash-object "$candidate_validation")" != 1a21fffea419280775ae532fa351d2a1e1b94d02 ] ||
     [ -n "${NOEL_CORE_DATABASE_URL:-}${DATABASE_URL:-}${SUPABASE_DB_URL:-}${SUPABASE_ACCESS_TOKEN:-}${SUPABASE_SERVICE_ROLE_KEY:-}${SUPABASE_SECRET_KEY:-}" ] ||
     [[ ! "$database_url" =~ ^postgresql://postgres:postgres@127[.]0[.]0[.]1:[0-9]+/postgres$ ]]; then
    echo 'REFUSE W07 parity without exact direct-original local package' >&2; exit 2
  fi
  PGOPTIONS="-c w07.direct_disposable_clone=true" \
    psql "$database_url" -X -v ON_ERROR_STOP=1 \
      -f "$repo_root/scripts/atlas-w07-direct-disposable-rest-acl-parity-held.sql" \
      >"$artifacts_dir/w07-direct-rest-acl-parity.log" 2>&1
fi

# Managed Storage is not part of the production user-schema snapshot.
# Restore only the exact installed intake bucket and seven policies; the
# predicate and all user-schema machinery are already restored by pg_dump.
restore_radio_completed_intake_storage_parity() {
  phase="restore exact installed completed intake Storage parity"
  local source="$repo_root/supabase/migrations/20261214185219_shared_radio_completed_intake_v1.sql"
  if [ "$(git hash-object "$source")" != dc4e30e80b3ff1868f3aa9d47a30cc4c39f8bb70 ] ||
     [ -n "${NOEL_CORE_DATABASE_URL:-}${DATABASE_URL:-}${SUPABASE_DB_URL:-}${SUPABASE_ACCESS_TOKEN:-}${SUPABASE_SERVICE_ROLE_KEY:-}${SUPABASE_SECRET_KEY:-}" ] ||
     [[ "$database_url" != "postgresql://postgres:postgres@127.0.0.1:${local_database_port}/postgres" ]] ||
     [[ ! "$local_database_port" =~ ^[0-9]{5}$ ]] ||
     [ "$local_database_port" -lt 38000 ] || [ "$local_database_port" -ge 61000 ]; then
    echo 'REFUSE completed intake Storage parity without exact released source and local clone' >&2
    exit 2
  fi
  python3 - "$source" "$database_url" >"$artifacts_dir/radio-completed-storage-parity.log" 2>&1 <<'PY_RADIO_COMPLETED_STORAGE'
from pathlib import Path
import subprocess, sys
source, db = sys.argv[1:]
s = Path(source).read_text()
bucket = s[s.index("INSERT INTO storage.buckets(id,name,public,file_size_limit,allowed_mime_types)"):s.index("CREATE FUNCTION public.titus_radio_completed_intake_storage_allowed_self_v1")]
policies = s[s.index("CREATE POLICY radio_completed_intake_insert_v1"):s.index("REVOKE ALL ON FUNCTION titus.validate_radio_completed_intake_manifest_v1")]
names = ("insert_v1","insert_guard_v1","read_v1","read_guard_v1","update_guard_v1","delete_guard_v1","anon_guard_v1")
assert bucket.count("INSERT INTO storage.buckets")==1 and bucket.count("DO $bucket$")==1
assert policies.count("CREATE POLICY ")==7 and all("CREATE POLICY radio_completed_intake_"+n+" ON storage.objects" in policies for n in names)
assert "CREATE FUNCTION" not in bucket+policies and "DROP " not in bucket+policies
subprocess.run(["psql",db,"-X","-v","ON_ERROR_STOP=1"],input="BEGIN;\n"+bucket+policies+"\nCOMMIT;\n",text=True,check=True)
PY_RADIO_COMPLETED_STORAGE
}

# Same released Storage-policy restoration used by the signed callback proofs.
# Radio alters the installed restrictive listening policy, so its clone needs
# the exact released baseline BEFORE candidate DDL, not after installation.
restore_radio_released_base_storage_policies() {
  # The original two permissive workspace policies are separate from the
  # eight later listening/manuscript guard policies. Restore them using the
  # immutable native witness, BEFORE the numbered Radio candidate is applied.
  phase="restore exact released base Storage policy parity for Radio"
  local base_helper="$radio_worker_root/candidates/shared-listening-delivery-artifact-v1/verify_generated_listening_storage_signed.py"
  if [ "$(git -C "$radio_worker_root" rev-parse HEAD)" != 9a39d1539ce8643798396b32f81e391497bc38e9 ] ||
     [ "$(git hash-object "$base_helper")" != e7d3f38887ea1419940bf371f1dbb8aea7b16455 ] ||
     [ -n "${NOEL_CORE_DATABASE_URL:-}${DATABASE_URL:-}${SUPABASE_DB_URL:-}${SUPABASE_ACCESS_TOKEN:-}${SUPABASE_SERVICE_ROLE_KEY:-}${SUPABASE_SECRET_KEY:-}" ] ||
     [[ "$database_url" != "postgresql://postgres:postgres@127.0.0.1:${local_database_port}/postgres" ]] ||
     [[ ! "$local_database_port" =~ ^[0-9]{5}$ ]] ||
     (( local_database_port < 38000 || local_database_port > 60999 )); then
    echo 'REFUSE Radio base Storage parity without pinned helper and local clone' >&2
    return 2
  fi
  python3 - "$base_helper" "$database_url" >"$artifacts_dir/radio-base-storage-policy-parity.log" 2>&1 <<'PY_RADIO_BASE_STORAGE'
import importlib.util
import sys

helper, db = sys.argv[1:]
spec = importlib.util.spec_from_file_location("native_base_storage", helper)
native = importlib.util.module_from_spec(spec)
spec.loader.exec_module(native)
native.restore_native_storage_policy_parity(db)
PY_RADIO_BASE_STORAGE
}

restore_released_native_storage_policies() {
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
}

if [ "$version" = 20261214020139 ] || [ "$(basename "$candidate_migration")" = 20261214020139_shared_radio_publication_circulation_v1.sql ]; then
  phase="verify exact Radio Storage baseline restore package"
  if [ "$version" != 20261214020139 ] || [ "$lane" != shared ] ||
     [ "$(basename "$candidate_migration")" != 20261214020139_shared_radio_publication_circulation_v1.sql ] ||
     [ "$(git -C "$(dirname "$candidate_migration")" rev-parse HEAD)" != 920cc97aa3fb28bf1af159352838722ba79af332 ] ||
     [ "$(git hash-object "$candidate_migration")" != a998a24b2063e4fccc1c6c1c6f534402c3c74ba7 ] ||
     [ -z "$candidate_validation" ] ||
     [ "$(git hash-object "$candidate_validation")" != 9eb034153fd4c935959c9b329ee5ecbb53ff32a1 ] ||
     [ -n "$candidate_fixture" ] ||
     [ -n "${NOEL_CORE_DATABASE_URL:-}${DATABASE_URL:-}${SUPABASE_DB_URL:-}${SUPABASE_ACCESS_TOKEN:-}${SUPABASE_SERVICE_ROLE_KEY:-}${SUPABASE_SECRET_KEY:-}" ] ||
     [[ "$database_url" != "postgresql://postgres:postgres@127.0.0.1:${local_database_port}/postgres" ]] ||
     [[ ! "$local_database_port" =~ ^[0-9]{5}$ ]] ||
     [ "$local_database_port" -lt 38000 ] || [ "$local_database_port" -ge 61000 ]; then
    echo 'REFUSE Radio Storage parity without exact local numbered package' >&2; exit 2
  fi
  restore_released_native_storage_policies
fi

# The old exact gate above remains historical evidence for the original run.
# Corrected package uses the SAME restoration function, before DDL.
if [ "${signed_radio_publication_probe:-false}" = true ]; then
  phase="verify corrected Radio local Storage baseline restoration"
  [[ "$database_url" == "postgresql://postgres:postgres@127.0.0.1:${local_database_port}/postgres" ]]
  [[ "$local_database_port" =~ ^[0-9]{5}$ ]]
  (( local_database_port >= 38000 && local_database_port <= 60999 ))
  restore_radio_released_base_storage_policies
  restore_released_native_storage_policies
fi

phase="baseline domain schema lint"
run_lint baseline

if [ "$signed_titus_person_first_probe" = true ]; then
  phase="Titus exact installed Course and Radio authority source versus clone parity"
  [[ "$database_url" == "postgresql://postgres:postgres@127.0.0.1:${local_database_port}/postgres" ]]
  test -z "${NOEL_CORE_DATABASE_URL:-}${DATABASE_URL:-}${SUPABASE_DB_URL:-}${SUPABASE_ACCESS_TOKEN:-}${SUPABASE_SERVICE_ROLE_KEY:-}${SUPABASE_SECRET_KEY:-}"
  test "$(git hash-object "$repo_root/scripts/titus-person-first-authority-snapshot.sql")" = ac37d77b03716fa10328ee6551f412ede10dadaa
  test "$(git hash-object "$repo_root/scripts/compare-titus-person-first-authority.py")" = 16c4830381291c197ec102d81baaafb6e917814f
  titus_authority_source="$artifacts_dir/titus-authority-source-before.json"
  cmp "$titus_authority_source" "$artifacts_dir/titus-authority-source-after.json"
  titus_authority_snapshot() {
    psql "$database_url" -X -qAt -v ON_ERROR_STOP=1 \
      -f "$repo_root/scripts/titus-person-first-authority-snapshot.sql" >"$artifacts_dir/titus-authority-$1.json"
  }
  titus_authority_snapshot restored
  python3 "$repo_root/scripts/compare-titus-person-first-authority.py" "$titus_authority_source" \
    "$artifacts_dir/titus-authority-restored.json" before >"$artifacts_dir/titus-authority-local-repair.sql" 2>"$artifacts_dir/titus-authority-compare.log"
  psql "$database_url" -X -v ON_ERROR_STOP=1 -f "$artifacts_dir/titus-authority-local-repair.sql" >"$artifacts_dir/titus-authority-local-repair.log" 2>&1
  titus_authority_snapshot parity
  python3 "$repo_root/scripts/compare-titus-person-first-authority.py" "$titus_authority_source" \
    "$artifacts_dir/titus-authority-parity.json" parity >>"$artifacts_dir/titus-authority-compare.log" 2>&1
  if [ "$version" = 20261217183132 ]; then
    phase="Radio exact installed relay ACL source versus clone parity"
    [[ "$database_url" == "postgresql://postgres:postgres@127.0.0.1:${local_database_port}/postgres" ]]
    (( local_database_port >= 38000 && local_database_port <= 60999 ))
    test -z "${NOEL_CORE_DATABASE_URL:-}${DATABASE_URL:-}${SUPABASE_DB_URL:-}${SUPABASE_ACCESS_TOKEN:-}${SUPABASE_SERVICE_ROLE_KEY:-}${SUPABASE_SECRET_KEY:-}"
    relay_snapshot="$repo_root/scripts/radio-relay-acl-snapshot.sql"
    relay_compare="$repo_root/scripts/compare-radio-relay-acl.py"
    test "$(git hash-object "$relay_snapshot")" = eb6dfa38aca66b9b489fb05b982cbac61619b4c4
    test "$(git hash-object "$relay_compare")" = 4fe40db7abd132062ae10cbc68634e668d15e727
    python3 "$relay_compare" --self-test
    relay_source="$artifacts_dir/radio-relay-source-before.json"
    cmp "$relay_source" "$artifacts_dir/radio-relay-source-after.json"
    radio_relay_local_acl() {
      psql "$database_url" -X -qAt -v ON_ERROR_STOP=1 -f "$relay_snapshot" >"$artifacts_dir/radio-relay-local-$1.json"
    }
    radio_relay_local_acl restored
    python3 "$relay_compare" "$relay_source" "$artifacts_dir/radio-relay-local-restored.json" before >"$artifacts_dir/radio-relay-local-repair.sql"
    psql "$database_url" -X -v ON_ERROR_STOP=1 -f "$artifacts_dir/radio-relay-local-repair.sql" >"$artifacts_dir/radio-relay-local-repair.log" 2>&1
    radio_relay_local_acl parity
    python3 "$relay_compare" "$relay_source" "$artifacts_dir/radio-relay-local-parity.json" parity
  fi
  restore_radio_completed_intake_storage_parity
  phase="restore exact released completed publication Storage read policies"
  released_publication="$repo_root/supabase/migrations/20261214210410_shared_radio_completed_publication_v1.sql"
  test "$(git hash-object "$released_publication")" = a45d80771e06f31152fc2f6f910c92442962bd14
  [[ "$database_url" == "postgresql://postgres:postgres@127.0.0.1:${local_database_port}/postgres" ]]
  python3 - "$released_publication" "$database_url" >"$artifacts_dir/titus-person-first-storage-parity.log" 2>&1 <<'PY_PERSONAL_STORAGE'
from pathlib import Path
import subprocess,sys,re
source,db=sys.argv[1:]
s=Path(source).read_text()
policies=re.findall(r"^ALTER POLICY radio_completed_intake_read(?:_guard)?_v1 ON storage[.]objects USING [(][\s\S]*?;",s,re.M)
assert len(policies)==2 and all("titus_radio_completed_publication_storage_read_self_v1" in p for p in policies)
subprocess.run(["psql",db,"-X","-v","ON_ERROR_STOP=1"],input="BEGIN;\n"+"\n".join(policies)+"\nCOMMIT;\n",text=True,check=True)
PY_PERSONAL_STORAGE
fi

if [ "$signed_radio_completed_publication_probe" = true ]; then
  restore_radio_completed_intake_storage_parity
fi

if [ "$obsolete_unfinished_retirement_proof" = true ]; then
  phase="trusted original C1 Work fixture before bounded old-queue synthetic data"
  psql "$database_url" -X -v ON_ERROR_STOP=1 \
    -f "$repo_root/validation/fixtures/20261022182439_atlas_work_item_prerequisites_v1.sql" \
    >"$artifacts_dir/obsolete-retirement-original-c1-fixture.log" 2>&1
fi

# P0 orphan owner-completion disposable proof ONLY: the independent signed
# original C1 Work fixture must establish its fictional owner/Organization first.
# The bounded 97-row historical queue fixture refers to that exact identity.
# Do not widen admission, clone production data, or bypass real actor checks.
if [ "$orphan_queue_retirement_proof" = true ] &&
   [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_atlas_owner_completion_queue_orphan_branch_clone_only_v1[.]sql$ || "$(basename "$candidate_migration")" == "20261121225626_atlas_owner_completion_queue_dead_branch_retirement_v1.sql" ]]; then
  phase="trusted original C1 Work fixture before historical owner queue data"
  trusted_c1="$repo_root/validation/fixtures/20261022182439_atlas_work_item_prerequisites_v1.sql"
  if [ "$lane" != atlas ] || [ -z "$candidate_fixture" ] || [ -z "$candidate_validation" ] ||
     [ "$(git hash-object "$trusted_c1")" != 766ab2b69c53796ca6aa892d57a1188fab799bc8 ] ||
     [ "$(git hash-object "$candidate_fixture")" != 19981823e3d6e7da8a82b5d609fb1558e38c4251 ] ||
     [ "$(git hash-object "$candidate_migration")" != a5a23c42557bf6913321689fb9853afb57ff2c0e ] ||
     [ -n "${NOEL_CORE_DATABASE_URL:-}${DATABASE_URL:-}${SUPABASE_DB_URL:-}${SUPABASE_ACCESS_TOKEN:-}${SUPABASE_SERVICE_ROLE_KEY:-}${SUPABASE_SECRET_KEY:-}" ] ||
     [[ ! "$database_url" =~ ^postgres(ql)?://[^@]+@127[.]0[.]0[.]1:[0-9]+/postgres$ ]]; then
    echo "Refuse C1 pre-load without exact original Work fixture, immutable candidate, and local-only database" >&2
    exit 2
  fi
  psql "$database_url" -X -v ON_ERROR_STOP=1 -f "$trusted_c1" \
    >"$artifacts_dir/owner-queue-original-signed-c1-fixture.log" 2>&1
fi


# Separately locked admission of the NEW Anna orphan fixture, preserving the
# original older owner-completion branch's exact test admission unchanged.
if [ "$orphan_queue_retirement_proof" = true ] &&
   [[ "$(basename "$candidate_migration")" == "20261121235035_atlas_anna_orphaned_serial_effect_retirement_v1.sql" ]]; then
  phase="trusted original C1 Work fixture before synthetic Anna terminal queue"
  trusted_c1="$repo_root/validation/fixtures/20261022182439_atlas_work_item_prerequisites_v1.sql"
  if [ "$lane" != atlas ] || [ -z "$candidate_fixture" ] || [ -z "$candidate_validation" ] ||
     [ "$(git hash-object "$trusted_c1")" != 766ab2b69c53796ca6aa892d57a1188fab799bc8 ] ||
     [ "$(git hash-object "$candidate_fixture")" != 5ddc096700e726fd9681df0067f23576b848f124 ] ||
     [ "$(git hash-object "$candidate_migration")" != 7fb7c4bdefc735484448fa3845e0125a2ffaa4eb ] ||
     [ -n "${NOEL_CORE_DATABASE_URL:-}${DATABASE_URL:-}${SUPABASE_DB_URL:-}${SUPABASE_ACCESS_TOKEN:-}${SUPABASE_SERVICE_ROLE_KEY:-}${SUPABASE_SECRET_KEY:-}" ] ||
     [[ ! "$database_url" =~ ^postgres(ql)?://[^@]+@127[.]0[.]0[.]1:[0-9]+/postgres$ ]]; then
    echo 'Refuse new Anna orphan C1 preload without immutable source, synthetic fixture and local-only PostgreSQL' >&2
    exit 2
  fi
  psql "$database_url" -X -v ON_ERROR_STOP=1 -f "$trusted_c1" \
    >"$artifacts_dir/anna-orphan-original-signed-c1-fixture.log" 2>&1
fi


# New exact-version C1 identity pre-load. Original protected C1 fixture is
# immutable, non-production, and installed before synthetic fixture and
# before ALL local Atlas row fingerprints; no historical rows copied.
if [ "$orphan_queue_retirement_proof" = true ] &&
   [[ "$(basename "$candidate_migration")" == "20261122003235_atlas_legacy_person_specific_task_trigger_retirement_v1.sql" ]]; then
  phase="trusted original C1 Work fixture before legacy Task trigger retirement"
  trusted_c1="$repo_root/validation/fixtures/20261022182439_atlas_work_item_prerequisites_v1.sql"
  if [ "$lane" != atlas ] || [ -z "$candidate_fixture" ] || [ -z "$candidate_validation" ] ||
     [ "$(git hash-object "$trusted_c1")" != 766ab2b69c53796ca6aa892d57a1188fab799bc8 ] ||
     [ "$(git hash-object "$candidate_fixture")" != 60ac062da84b34be539ede296dda5434aa58d061 ] ||
     [ "$(git hash-object "$candidate_migration")" != fade2e58598e4e32e49f9e84f481c54b3611ad9f ] ||
     [ -n "${NOEL_CORE_DATABASE_URL:-}${DATABASE_URL:-}${SUPABASE_DB_URL:-}${SUPABASE_ACCESS_TOKEN:-}${SUPABASE_SERVICE_ROLE_KEY:-}${SUPABASE_SECRET_KEY:-}" ] ||
     [[ ! "$database_url" =~ ^postgres(ql)?://[^@]+@127[.]0[.]0[.]1:[0-9]+/postgres$ ]]; then
    echo 'Refuse exact Task trigger C1 pre-load without fixed source and local-only PostgreSQL.' >&2
    exit 2
  fi
  psql "$database_url" -X -v ON_ERROR_STOP=1 -f "$trusted_c1" \
    >"$artifacts_dir/person-task-original-signed-c1-fixture.log" 2>&1
fi

if [ "$signed_legacy_farm_invite_probe" = true ]; then
  phase="held farm original fictional identities and member fixture"
  psql "$database_url" -X -v ON_ERROR_STOP=1 \
    -f "$repo_root/validation/fixtures/20261022182439_atlas_work_item_prerequisites_v1.sql" \
    >"$artifacts_dir/legacy-farm-original-c1-fixture.log" 2>&1
  psql "$database_url" -X -v ON_ERROR_STOP=1 \
    -f "$repo_root/scripts/atlas-legacy-farm-member-disposable-fixture.sql" \
    >"$artifacts_dir/legacy-farm-member-fixture.log" 2>&1
fi

# The original orphan-cancellation fixture expects the trusted original C1
# fictional Organization to exist BEFORE its own 97 synthetic queue rows.
# This isolated preload was missing from test run #45060597787, which failed
# at the fictional fixture preflight before candidate SQL was attempted.
if [ "$signed_orphan_cancelled_trigger_fn_probe" = true ]; then
  phase="held orphan-cancelled-trigger original signed C1 Work/Organization fixture"
  trusted_c1="$repo_root/validation/fixtures/20261022182439_atlas_work_item_prerequisites_v1.sql"
  if [ "$lane" != atlas ] ||
     [ "$(git hash-object "$trusted_c1")" != 766ab2b69c53796ca6aa892d57a1188fab799bc8 ] ||
     [[ ! "$database_url" =~ ^postgres(ql)?://[^@]+@127[.]0[.]0[.]1:[0-9]+/postgres$ ]]; then
    echo 'REFUSE orphan cancelled-trigger preflight without original trusted C1 and local PG17' >&2
    exit 2
  fi
  psql "$database_url" -X -v ON_ERROR_STOP=1 -f "$trusted_c1" \
    >"$artifacts_dir/orphan-cancelled-trigger-original-c1-fixture.log" 2>&1
fi

if [ "$signed_anna_two_service_roots_probe" = true ]; then
  phase="held anna-two-service-roots original signed C1 fictional Person/Work fixture"
  psql "$database_url" -X -v ON_ERROR_STOP=1 \
    -f "$repo_root/validation/fixtures/20261022182439_atlas_work_item_prerequisites_v1.sql" \
    >"$artifacts_dir/anna-two-service-roots-original-c1-fixture.log" 2>&1
fi

if [ "$signed_pot_up_retirement_probe" = true ]; then
  phase="held pot-up original signed C1 fictional Person/Work fixture"
  psql "$database_url" -X -v ON_ERROR_STOP=1 \
    -f "$repo_root/validation/fixtures/20261022182439_atlas_work_item_prerequisites_v1.sql" \
    >"$artifacts_dir/pot-up-original-c1-fixture.log" 2>&1
fi

if [ "$signed_pressure_wash_retirement_probe" = true ]; then
  phase="held pressure-wash original signed C1 fictional Person/Work fixture"
  psql "$database_url" -X -v ON_ERROR_STOP=1 \
    -f "$repo_root/validation/fixtures/20261022182439_atlas_work_item_prerequisites_v1.sql" \
    >"$artifacts_dir/pressure-wash-original-c1-fixture.log" 2>&1
fi

if [ "$worker_day_queue_projection_proof" = true ]; then
  phase="trusted original C1 Work/Person fixture before synthetic Farm Worker Day"
  if [[ ! "$database_url" =~ ^postgres(ql)?://[^@]+@127[.]0[.]0[.]1:[0-9]+/postgres$ ]]; then
    echo 'REFUSE nonlocal Worker Day C1 fixture' >&2; exit 2
  fi
  psql "$database_url" -X -v ON_ERROR_STOP=1 \
    -f "$repo_root/validation/fixtures/20261022182439_atlas_work_item_prerequisites_v1.sql" \
    >"$artifacts_dir/worker-day-projection-trusted-c1.log" 2>&1
fi

if [ -n "$candidate_fixture" ]; then
  phase="candidate validation fixture application"
  psql "$database_url" -X -v ON_ERROR_STOP=1 -f "$candidate_fixture" \
    >"$artifacts_dir/candidate-fixture.log" 2>&1
else
  echo 'No candidate validation fixture is defined.' >"$artifacts_dir/candidate-fixture.log"
fi

if [ "$worker_day_queue_projection_proof" = true ]; then
  phase="held Worker Day original all-Atlas-row baseline"
  worker_day_projection_snapshot="$runtime_dir/worker-day-projection-all-atlas-fingerprints.json"
  python3 "$repo_root/scripts/validate-atlas-access03c-pre1-local-row-integrity.py" \
    --db-url "$database_url" --snapshot "$worker_day_projection_snapshot" --mode capture \
    >"$artifacts_dir/worker-day-projection-all-atlas-row-baseline.log" 2>&1
fi

# Exact nominal planning candidate: read-only catalog diagnostics on the same
# disposable database, after fixture application and before candidate SQL.
# Never normalize ACLs or change the held migration based on assumed parity.
if [ "$version" = 20261214024316 ] && [ "$person_day_arbitration_probe" = true ]; then
  phase="nominal planning restored read-boundary catalog"
  [[ "$database_url" == "postgresql://postgres:postgres@127.0.0.1:${local_database_port}/postgres" ]]
  psql "$database_url" -X -v ON_ERROR_STOP=1 -qAt <<'SQL' >"$artifacts_dir/nominal-planning-restored-read-boundary.json"
BEGIN READ ONLY;
WITH signatures(signature) AS (VALUES
  ('atlas.personal_day_arbitration_and_fit_self_api_v1(date,uuid,integer)'),
  ('public.personal_day_arbitration_and_fit_self_api_v1(date,uuid,integer)'),
  ('atlas.personal_cumulative_planning_evidence_internal_v1(date,uuid)'),
  ('public.personal_day_commitment_correspondence_self_api_v1(date)')
)
SELECT jsonb_build_object('scope','disposable-clone-only','functions',
  jsonb_agg(jsonb_build_object(
    'signature',s.signature,'present',p.oid IS NOT NULL,
    'owner',p.proowner::regrole::text,'security_definer',p.prosecdef,
    'anon_execute',has_function_privilege('anon',p.oid,'EXECUTE'),
    'authenticated_execute',has_function_privilege('authenticated',p.oid,'EXECUTE'),
    'service_role_execute',has_function_privilege('service_role',p.oid,'EXECUTE'),
    'explicit_acl',p.proacl::text) ORDER BY s.signature))
FROM signatures s LEFT JOIN pg_proc p ON p.oid=to_regprocedure(s.signature);
COMMIT;
SQL
fi

# Exact nominal planning clone parity: the live read-only catalog and the
# restored catalog (run 49203581096, artifact 16713851831) differ only by
# direct anon/service_role EXECUTE on these two existing public wrappers.
# Preserve the raw diagnostic above. Fail closed on any other source or ACL.
if [ "$version" = 20261214024316 ] && [ "$person_day_arbitration_probe" = true ]; then
  phase="nominal planning disposable exact wrapper ACL parity"
  [[ "$database_url" == "postgresql://postgres:postgres@127.0.0.1:${local_database_port}/postgres" ]]
  PGOPTIONS="-c nominal_planning.disposable_clone=true" \
    psql "$database_url" -X -v ON_ERROR_STOP=1 \
      -f "$repo_root/scripts/atlas-nominal-planning-disposable-acl-parity.sql" \
      >"$artifacts_dir/nominal-planning-disposable-acl-parity.log" 2>&1
fi

# PRE1 TEST ONLY: inspect ALL local Atlas base table rows, including original
# Work IDs, physical history, and associated metadata, before function-only DROP.
# Snapshot is kept in the disposable runtime directory and never uploaded.
if [ "$pre1_rest_proof" = true ]; then
  phase="PRE1 local all-Atlas-table identity/content baseline"
  pre1_row_snapshot="$runtime_dir/pre1-all-atlas-row-fingerprints.json"
  python3 "$repo_root/scripts/validate-atlas-access03c-pre1-local-row-integrity.py" \
    --db-url "$database_url" --snapshot "$pre1_row_snapshot" --mode capture \
    >"$artifacts_dir/pre1-local-row-integrity-baseline.log" 2>&1
fi

# No production rows are cloned. Capture every local Atlas base relation
# after the trusted fictional Work fixture and before the exact deletion.
if [ "$orphan_queue_retirement_proof" = true ]; then
  phase="orphan backfill local all-Atlas-row baseline"
  [[ "$database_url" =~ ^postgres(ql)?://[^@]+@127[.]0[.]0[.]1:[0-9]+/postgres$ ]]
  test "$(psql "$database_url" -X -v ON_ERROR_STOP=1 -Atqc "select current_setting('server_version_num')::int/10000")" = 17
  test "$(psql "$database_url" -X -v ON_ERROR_STOP=1 -Atqc "select count(*) from atlas.work_items")" -gt 0
  orphan_row_snapshot="$runtime_dir/orphan-all-atlas-row-fingerprints.json"
  python3 "$repo_root/scripts/validate-atlas-access03c-pre1-local-row-integrity.py" \
    --db-url "$database_url" --snapshot "$orphan_row_snapshot" --mode capture \
    >"$artifacts_dir/orphan-local-row-integrity-baseline.log" 2>&1
fi

if [ "$obsolete_unfinished_retirement_proof" = true ]; then
  phase="held obsolete queue full-Atlas pre-retirement row baseline"
  obsolete_row_snapshot="$runtime_dir/obsolete-queue-all-atlas-row-fingerprints.json"
  python3 "$repo_root/scripts/validate-atlas-obsolete-queue-retirement-row-change.py" \
    --db-url "$database_url" --snapshot "$obsolete_row_snapshot" --mode capture \
    >"$artifacts_dir/obsolete-queue-row-baseline.log" 2>&1
fi

if [ "$signed_legacy_farm_invite_probe" = true ]; then
  phase="held farm genuine signed original member reader BEFORE SQL candidate"
  if [[ ! "$database_url" =~ ^postgres(ql)?://[^@]+@127[.]0[.]0[.]1:[0-9]+/postgres$ ]]; then
    echo 'REFUSE nonlocal signed farm member proof' >&2; exit 2
  fi
  psql "$database_url" -X -v ON_ERROR_STOP=1 -c \
    "ALTER ROLE authenticator IN DATABASE postgres SET pgrst.db_schemas = 'public,graphql_public,atlas';" \
    >"$artifacts_dir/legacy-farm-local-exposure.log" 2>&1
  psql "$database_url" -X -v ON_ERROR_STOP=1 -c \
    "NOTIFY pgrst, 'reload config'; NOTIFY pgrst, 'reload schema';" \
    >>"$artifacts_dir/legacy-farm-local-exposure.log" 2>&1
  python3 "$repo_root/scripts/validate-atlas-legacy-farm-invite-signed-http.py" \
    --db-url "$database_url" --phase before \
    --state-file "$runtime_dir/legacy-farm-member-original.json" \
    --receipt "$artifacts_dir/legacy-farm-member-signed-summary.txt" \
    >"$artifacts_dir/legacy-farm-member-before.log" 2>&1
fi

if [ "$signed_orphan_cancelled_trigger_fn_probe" = true ]; then
  phase="held orphan cancellation trigger function: all Atlas base rows BEFORE SQL"
  [[ "$database_url" =~ ^postgres(ql)?://[^@]+@127[.]0[.]0[.]1:[0-9]+/postgres$ ]]
  test "$(psql "$database_url" -X -v ON_ERROR_STOP=1 -Atqc "select current_setting('server_version_num')::int/10000")" = 17
  test "$(psql "$database_url" -X -v ON_ERROR_STOP=1 -Atqc "select count(*) from atlas.work_items")" -gt 0
  orphan_cancel_trigger_snapshot="$runtime_dir/held-orphan-cancelled-trigger-fn-all-atlas-row-fingerprints.json"
  python3 "$repo_root/scripts/validate-atlas-access03c-pre1-local-row-integrity.py" \
    --db-url "$database_url" --snapshot "$orphan_cancel_trigger_snapshot" --mode capture \
    >"$artifacts_dir/orphan-cancelled-trigger-all-atlas-row-baseline.log" 2>&1
fi

if [ "$signed_anna_two_service_roots_probe" = true ]; then
  phase="held anna-two-service-roots all Atlas base rows BEFORE original SQL"
  [[ "$database_url" =~ ^postgres(ql)?://[^@]+@127[.]0[.]0[.]1:[0-9]+/postgres$ ]]
  test "$(psql "$database_url" -X -v ON_ERROR_STOP=1 -Atqc "select current_setting('server_version_num')::int/10000")" = 17
  test "$(psql "$database_url" -X -v ON_ERROR_STOP=1 -Atqc "select count(*) from atlas.work_items")" -gt 0
  anna_two_roots_snapshot="$runtime_dir/held-anna-two-service-roots-all-atlas-row-fingerprints.json"
  python3 "$repo_root/scripts/validate-atlas-access03c-pre1-local-row-integrity.py" \
    --db-url "$database_url" --snapshot "$anna_two_roots_snapshot" --mode capture \
    >"$artifacts_dir/anna-two-service-roots-all-atlas-row-baseline.log" 2>&1
fi

if [ "$signed_pot_up_retirement_probe" = true ]; then
  phase="held pot-up all Atlas base rows BEFORE original SQL"
  [[ "$database_url" =~ ^postgres(ql)?://[^@]+@127[.]0[.]0[.]1:[0-9]+/postgres$ ]]
  test "$(psql "$database_url" -X -v ON_ERROR_STOP=1 -Atqc "select current_setting('server_version_num')::int/10000")" = 17
  test "$(psql "$database_url" -X -v ON_ERROR_STOP=1 -Atqc "select count(*) from atlas.work_items")" -gt 0
  pot_up_snapshot="$runtime_dir/held-pot-up-all-atlas-row-fingerprints.json"
  python3 "$repo_root/scripts/validate-atlas-access03c-pre1-local-row-integrity.py" \
    --db-url "$database_url" --snapshot "$pot_up_snapshot" --mode capture \
    >"$artifacts_dir/pot-up-all-atlas-row-baseline.log" 2>&1
fi

if [ "$signed_pressure_wash_retirement_probe" = true ]; then
  phase="held pressure-wash all Atlas base rows BEFORE exact original SQL"
  [[ "$database_url" =~ ^postgres(ql)?://[^@]+@127[.]0[.]0[.]1:[0-9]+/postgres$ ]]
  test "$(psql "$database_url" -X -v ON_ERROR_STOP=1 -Atqc "select current_setting('server_version_num')::int/10000")" = 17
  test "$(psql "$database_url" -X -v ON_ERROR_STOP=1 -Atqc "select count(*) from atlas.work_items")" -gt 0
  pressure_wash_snapshot="$runtime_dir/held-pressure-wash-all-atlas-row-fingerprints.json"
  python3 "$repo_root/scripts/validate-atlas-access03c-pre1-local-row-integrity.py" \
    --db-url "$database_url" --snapshot "$pressure_wash_snapshot" --mode capture \
    >"$artifacts_dir/pressure-wash-all-atlas-row-baseline.log" 2>&1
fi

# Record only local catalog privileges for the exact numbered rehearsal.
if [ "$signed_sk101_standing_management_probe" = true ] &&
   [[ "$(basename "$candidate_migration")" = 20261203021156_shared_sk101_standing_management_v1.sql ]]; then
  sk101_log_rehearsal_acl() {
    psql "$database_url" -X -v ON_ERROR_STOP=1 -P pager=off >"$artifacts_dir/sk101-numbered-acl-$1.log" <<'SQL'
WITH targets(signature) AS (VALUES
 ('public.shared_private_atlas_carrier_admit_management_service_v1(text,text,uuid)'),
 ('public.shared_delegated_course_management_write_service_v1(text,uuid,text,uuid,uuid,integer,jsonb)'),
 ('atlas.require_private_course_management_v1(text,uuid,text,boolean)')
)
SELECT t.signature, p.oid IS NOT NULL AS present,
       p.prosecdef AS security_definer, p.proconfig AS configuration,
       EXISTS (SELECT 1 FROM aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) a
               WHERE a.grantee=0 AND a.privilege_type='EXECUTE') AS public_execute,
       has_function_privilege('anon', p.oid, 'EXECUTE') AS anon_execute,
       has_function_privilege('authenticated', p.oid, 'EXECUTE') AS authenticated_execute,
       has_function_privilege('service_role', p.oid, 'EXECUTE') AS service_execute,
       p.proacl AS explicit_acl
FROM targets t LEFT JOIN pg_proc p ON p.oid=to_regprocedure(t.signature)
ORDER BY t.signature;
SQL
  }
  sk101_log_rehearsal_acl before
fi

if [ "$universal_recurrence_proof" = true ]; then
  phase="universal recurrence expected baseline failure reproduction"
  [[ "$database_url" == "postgresql://postgres:postgres@127.0.0.1:${local_database_port}/postgres" ]]
  [[ "$local_database_port" =~ ^[0-9]+$ ]]
  (( local_database_port >= 38000 && local_database_port <= 60999 ))
  recurrence_source="$repo_root/candidates/shared-atlas-ledger-recurrence-subject-correspondence-v1"
  test "$(git hash-object "$recurrence_source/candidate.sql")" = a6c87d586cd1205583ac1b430de90a0a241f1844
  test "$(git hash-object "$recurrence_source/reproduction_v2.sql")" = 541874a36566e527e909ab8e0144efd5298a413f
  test "$(git hash-object "$recurrence_source/postconditions_v2.sql")" = 41ed2468526c71461228a7c84ddc24e910208454
  psql "$database_url" -X -v ON_ERROR_STOP=1 -f "$recurrence_source/reproduction_v2.sql" \
    >"$artifacts_dir/recurrence-baseline-reproduction.log" 2>&1
  baseline_receipt='PASS baseline failure SQLSTATE=23503 constraint=occurrences_entity_id_fkey relation=local_intel.occurrences phase=occurrence_insert; no partial materialization'
  grep -Fq "$baseline_receipt" "$artifacts_dir/recurrence-baseline-reproduction.log"
  printf '%s\n' "$baseline_receipt" >"$artifacts_dir/recurrence-baseline-reproduction-receipt.txt"
fi

phase="candidate migration application"
# Test the NEW exact-version live row guard with the ORIGINAL canonical
# migration through the EXISTING releaser on this disposable local clone.
# This is not the protected production release. Remote URLs are never used.
if [ "$lane" = atlas ] && [ "$version" = 20261120211526 ] &&
   [ "$(basename "$candidate_migration")" = "20261120211526_atlas_access03c_pre1_tending_v1_pair_retirement_v1.sql" ]; then
  # Bind the releaser to THIS disposable clone's assigned local port.
  # The canonical startup selected and configured 38000..60999 above; a
  # different host, endpoint, or port must fail closed, never fall back.
  if [[ ! "$local_database_port" =~ ^[0-9]{5}$ ]] ||
     [ "$local_database_port" -lt 38000 ] ||
     [ "$local_database_port" -ge 61000 ] ||
     [ "$database_url" != "postgresql://postgres:postgres@127.0.0.1:${local_database_port}/postgres" ] ||
     [ "$(git hash-object "$candidate_migration")" != ac8552f35e4de14f1ae337c29cfc1c2971af1c9b ] ||
     [ -z "$candidate_validation" ] ||
     [ "$(git hash-object "$candidate_validation")" != aff86ae537a7dfbffefa4320e6d21328c32c78d7 ]; then
    echo 'Refusing PRE1 guarded release proof without exact local clone and source.' >&2
    exit 2
  fi
  # This clone restores only production USER schemas; Supabase's managed
  # migration-history table is intentionally not part of that schema dump.
  # Verify the job-owned database container before provisioning ONLY its
  # scratch history table. No remote session, production rows, or real history.
  pre1_project_id="$(python3 - "$project_dir/supabase/config.toml" <<'PY'
import re, sys, tomllib
with open(sys.argv[1], "rb") as f:
    project = tomllib.load(f)["project_id"]
assert re.fullmatch(r"validation_20261120211526_[0-9a-f]{8}", project)
print(project)
PY
)"
  pre1_container="supabase_db_$pre1_project_id"
  test "$(docker inspect --format '{{.State.Running}}' "$pre1_container")" = true
  docker port "$pre1_container" 5432/tcp | grep -Eq ":$local_database_port$"
  # Pinned Supabase CLI v2.116.0 native history columns are version text PK,
  # statements text[] and name text (pkg/migration/history.go). Noel's own
  # existing releaser additionally records created_by text. An empty local
  # table with those columns is needed for an authentic release-wrapper test.
  # The command refuses a pre-existing history table instead of overriding it.
  phase="PRE1 disposable native migration-history compatibility"
  psql "$database_url" -X -v ON_ERROR_STOP=1 -q \
    >"$artifacts_dir/pre1-local-history-bootstrap.log" 2>&1 <<'SQL'
BEGIN;
DO $pre1_missing_local_history$
BEGIN
  IF to_regclass('supabase_migrations.schema_migrations') IS NOT NULL THEN
    RAISE EXCEPTION 'PRE1 disposable migration history already exists';
  END IF;
END
$pre1_missing_local_history$;
CREATE SCHEMA IF NOT EXISTS supabase_migrations;
CREATE TABLE supabase_migrations.schema_migrations (
  version text NOT NULL PRIMARY KEY,
  statements text[],
  name text,
  created_by text
);
REVOKE ALL ON TABLE supabase_migrations.schema_migrations FROM PUBLIC;
COMMIT;
SQL
  if [ "$(psql "$database_url" -X -v ON_ERROR_STOP=1 -Atqc       "SELECT string_agg(column_name || ':' || udt_name, ',' ORDER BY ordinal_position)
       FROM information_schema.columns
       WHERE table_schema='supabase_migrations' AND table_name='schema_migrations'")" \
      != 'version:text,statements:_text,name:text,created_by:text' ] ||
     [ "$(psql "$database_url" -X -v ON_ERROR_STOP=1 -Atqc       'SELECT count(*) FROM supabase_migrations.schema_migrations')" != 0 ]; then
    echo 'Refusing PRE1 proof: disposable history table has unexpected shape or rows.' >&2
    exit 2
  fi
  phase="PRE1 guarded candidate migration application"
  (
    cd "$repo_root"
    NOEL_CORE_DATABASE_URL="$database_url" \
      GITHUB_RELEASE_SHA=0000000000000000000000000000000000000000 \
      bash scripts/release-production-migration.sh "$version"
  ) >"$artifacts_dir/candidate-migration.log" 2>&1
  grep -q 'PASS PRE1 same-transaction original-row conservation: 730 Atlas base relations' \
    "$artifacts_dir/candidate-migration.log"
else
  psql "$database_url" -X -v ON_ERROR_STOP=1 -f "$candidate_migration" \
    >"$artifacts_dir/candidate-migration.log" 2>&1
fi

# ACCESS-02 TEST ONLY: exact My Work wrapper clone-only anonymous ACL
# parity, never a migration or permission change on a linked database.
if [ "$signed_access02_my_work_probe" = true ]; then
  phase="ACCESS-02 disposable anonymous REST ACL parity"
  PGOPTIONS="-c access02.disposable_clone=true" \
    psql "$database_url" -X -v ON_ERROR_STOP=1 \
      -f "$repo_root/scripts/atlas-access02-disposable-anon-parity-held.sql" \
      >"$artifacts_dir/access02-anon-parity.log" 2>&1
fi

# ACCESS-01 only: restore the *exact* expected anonymous-denial baseline
# after a production-shaped user-schema restore, if the two PUBLIC REST wrapper
# grants differ only by the known clone-specific extra anon grant.
# The helper refuses any unexpected shape; it changes only the local clone.
if [ "$signed_access01_event_choices_probe" = true ] || {
     [ "$lane" = "atlas" ] &&
     [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_atlas_access01_event_choices_root_boundary_v1[.]sql$ ]];
   }; then
  phase="ACCESS-01 disposable anonymous REST ACL parity"
  PGOPTIONS="-c access01.disposable_clone=true" \
    psql "$database_url" -X -v ON_ERROR_STOP=1 \
      -f "$repo_root/scripts/atlas-access01-disposable-anon-parity-held.sql" \
      >"$artifacts_dir/access01-anon-parity.log" 2>&1
fi

if declare -F sk101_log_rehearsal_acl >/dev/null; then
  sk101_log_rehearsal_acl after
fi

# Retain the original postcondition, including anon/service-role denial.
# Record the precise local pre/post state even if that postcondition fails.
if [ "$signed_ordinary_native_work_probe" = true ]; then
  phase="ordinary native Work post-repair adapter ACL diagnosis"
  ordinary_work_acl_catalog after_candidate
  python3 - "$artifacts_dir/ordinary-work-acl-restored.json" "$artifacts_dir/ordinary-work-acl-after_candidate.json" "$artifacts_dir/ordinary-work-acl-comparison.json" <<'PY'
import json,sys
from pathlib import Path
def load(p):
    data=json.loads(Path(p).read_text())
    rows=data["functions"]
    assert data["scope"]=="disposable-clone-only" and len(rows)==8
    result={r["signature"]:r for r in rows}
    assert len(result)==8
    return result
def violations(r):
    return [key for key,expected in (("present",True),("anon_execute",False),
            ("authenticated_execute",True),("service_execute",False),
            ("security_definer",r["signature"].startswith("atlas.")))
            if r.get(key) is not expected]
before,after=load(sys.argv[1]),load(sys.argv[2])
assert before.keys()==after.keys()
report=[{"signature":k,"restored_violations":violations(before[k]),
         "after_candidate_violations":violations(after[k]),"unchanged":before[k]==after[k]}
        for k in sorted(before)]
Path(sys.argv[3]).write_text(json.dumps(report,indent=2)+"\n")
assert all(r["unchanged"] for r in report),"Work relevance repair altered unrelated composer catalog"
PY
fi

# Source-vs-restore ACL parity for the one immutable ordinary Work test.
# Only after unchanged raw pre/post candidate catalog is established above.
if [ "$signed_ordinary_native_work_probe" = true ]; then
  phase="ordinary native Work exact source ACL parity"
  [[ "$database_url" == "postgresql://postgres:postgres@127.0.0.1:${local_database_port}/postgres" ]]
  test -z "${NOEL_CORE_DATABASE_URL:-}${DATABASE_URL:-}${SUPABASE_DB_URL:-}${SUPABASE_ACCESS_TOKEN:-}${SUPABASE_SERVICE_ROLE_KEY:-}${SUPABASE_SECRET_KEY:-}"
  ordinary_acl_source="$artifacts_dir/ordinary-work-source-acl-before.json"
  ordinary_acl_compare="$repo_root/scripts/compare-ordinary-work-acl.py"
  ordinary_acl_parity="$repo_root/scripts/ordinary-work-disposable-acl-parity.sql"
  test "$(git hash-object "$ordinary_acl_compare")" = 846b2860df55f87c7a5784a3fe422659e088deb3
  test "$(git hash-object "$ordinary_acl_parity")" = 86744590a5687ff07060d972417898455dcb78e5
  test "$(git hash-object "$repo_root/scripts/ordinary-work-source-acl-snapshot.sql")" = 5ef3617fbda9142a9eea87d8f1e2c6b5d660ff8c
  test -s "$ordinary_acl_source"
  cmp "$ordinary_acl_source" "$artifacts_dir/ordinary-work-source-acl-after.json"
  ordinary_acl_action="$(python3 "$ordinary_acl_compare" "$ordinary_acl_source" "$artifacts_dir/ordinary-work-acl-after_candidate.json" --gate before 2>"$artifacts_dir/ordinary-work-acl-gate.log")"
  printf '%s\n' "$ordinary_acl_action" >"$artifacts_dir/ordinary-work-acl-parity-action.txt"
  case "$ordinary_acl_action" in
    match) ;;
    repair)
      PGOPTIONS="-c atlas.ordinary_work_disposable_clone=true" \
        psql "$database_url" -X -v ON_ERROR_STOP=1 -f "$ordinary_acl_parity" >"$artifacts_dir/ordinary-work-clone-acl-parity.log" 2>&1
      ;;
    *) echo 'Unexpected ordinary Work ACL parity decision' >&2; exit 2 ;;
  esac
  ordinary_work_acl_catalog parity
  test "$(python3 "$ordinary_acl_compare" "$ordinary_acl_source" "$artifacts_dir/ordinary-work-acl-parity.json" --gate after 2>>"$artifacts_dir/ordinary-work-acl-gate.log")" = match
fi

# Read-only catalog witness for the four RPCs; retain exact failing role/signature
# if candidate postconditions fail. Never normalize newly created v2 functions.
if [ "$signed_neim_continuity_probe" = true ]; then
  phase="Neim v2 post-application ACL diagnostics"
  psql "$database_url" -X -qAt -v ON_ERROR_STOP=1 >"$artifacts_dir/neim-v2-post-application-acl.json" <<'SQL'
BEGIN READ ONLY;
SET LOCAL search_path=pg_catalog;
SELECT jsonb_agg(jsonb_build_object('function',p.oid::regprocedure::text,
  'role',r.rolname,'execute',has_function_privilege(r.oid,p.oid,'EXECUTE'),
  'acl',p.proacl::text) ORDER BY p.oid::regprocedure::text,r.rolname)
FROM pg_proc p CROSS JOIN pg_roles r
WHERE p.oid IN ('public.neim_musician_self_read_v1()'::regprocedure,
  'public.neim_musician_self_compare_and_set_v1(uuid,jsonb)'::regprocedure,
  'public.neim_musician_self_read_v2()'::regprocedure,
  'public.neim_musician_self_compare_and_set_v2(uuid,uuid,jsonb)'::regprocedure)
AND r.rolname IN ('anon','authenticated','service_role');
ROLLBACK;
SQL
fi

# Keep the exact integrated postconditions. Record the fixed installed operation authority facts before them.
if [ "$signed_titus_person_first_probe" = true ]; then
  phase="Titus post-candidate authority readback"
  titus_authority_snapshot after-candidate
  python3 "$repo_root/scripts/compare-titus-person-first-authority.py" "$titus_authority_source" \
    "$artifacts_dir/titus-authority-after-candidate.json" post >"$artifacts_dir/titus-authority-post-check.log" 2>&1
  if [ "$signed_titus_radio_sharing_probe" = true ]; then
    cmp "$titus_authority_source" "$artifacts_dir/titus-authority-after-candidate.json"
    if [ "$version" = 20261217183132 ]; then
      phase="Radio post-candidate relay ACL readback"
      radio_relay_local_acl after-candidate
      python3 "$relay_compare" "$relay_source" "$artifacts_dir/radio-relay-local-after-candidate.json" parity
    fi
  elif [ "$signed_titus_audio_attachments_probe" = true ]; then
    python3 - "$titus_authority_source" "$artifacts_dir/titus-authority-after-candidate.json" <<'PY_COMBINED_RADIO_AUTHORITY'
import json,sys
before,after=(json.load(open(p)) for p in sys.argv[1:])
changed={"public.titus_radio_prepare_completed_intake_self_api_v1(uuid,uuid,text,jsonb)",
         "public.titus_radio_catalog_self_api_v1(uuid)"}
assert {n for n in before if before[n]["body_hash"]!=after[n]["body_hash"]}==changed
PY_COMBINED_RADIO_AUTHORITY
  elif [ "$signed_titus_ordinary_audio_probe" = true ]; then
    python3 - "$titus_authority_source" "$artifacts_dir/titus-authority-after-candidate.json" <<'PY_ORDINARY_AUDIO_AUTHORITY'
import json,sys
before,after=(json.load(open(p)) for p in sys.argv[1:])
changed={"public.titus_radio_prepare_completed_intake_self_api_v1(uuid,uuid,text,jsonb)",
         "public.titus_radio_publication_workspace_self_api_v1(uuid)",
         "titus.radio_publication_entitled_self_v1(uuid,text)",
         "public.titus_radio_catalog_self_api_v1(uuid)"}
assert {n for n in before if before[n]["body_hash"]!=after[n]["body_hash"]}==changed
PY_ORDINARY_AUDIO_AUTHORITY
  fi
fi

phase="candidate migration postconditions"
if [ -n "$candidate_validation" ]; then
  [[ "$database_url" == "postgresql://postgres:postgres@127.0.0.1:${local_database_port}/postgres" ]]
  [[ "$local_database_port" =~ ^[0-9]+$ ]]
  (( local_database_port >= 38000 && local_database_port <= 60999 ))
  psql "$database_url" -X -v ON_ERROR_STOP=1 \
    -v HOST=127.0.0.1 -v PORT="$local_database_port" -v DBNAME=postgres \
    -f "$candidate_validation" >"$artifacts_dir/postconditions.log" 2>&1
else
  echo "No candidate migration-specific postcondition file is defined for ${version}." \
    >"$artifacts_dir/postconditions.log"
fi

if [ "$universal_recurrence_proof" = true ]; then
  phase="universal recurrence correspondence PostgreSQL postconditions"
  [[ "$database_url" == "postgresql://postgres:postgres@127.0.0.1:${local_database_port}/postgres" ]]
  [[ "$local_database_port" =~ ^[0-9]+$ ]]
  (( local_database_port >= 38000 && local_database_port <= 60999 ))
  recurrence_source="$repo_root/candidates/shared-atlas-ledger-recurrence-subject-correspondence-v1"
  test "$(git hash-object "$recurrence_source/candidate.sql")" = a6c87d586cd1205583ac1b430de90a0a241f1844
  test "$(git hash-object "$recurrence_source/reproduction_v2.sql")" = 541874a36566e527e909ab8e0144efd5298a413f
  test "$(git hash-object "$recurrence_source/postconditions_v2.sql")" = 41ed2468526c71461228a7c84ddc24e910208454
  psql "$database_url" -X -v ON_ERROR_STOP=1 -f "$recurrence_source/postconditions_v2.sql" \
    >"$artifacts_dir/recurrence-postconditions.log" 2>&1
  recurrence_receipt='PASS optional Subject correspondence, malformed mapping denial, denial atomicity, replay/history, canonical bindings, and private public-calendar projection'
  grep -Fq "$recurrence_receipt" "$artifacts_dir/recurrence-postconditions.log"
  printf '%s\n' "$recurrence_receipt" >"$artifacts_dir/recurrence-postconditions-receipt.txt"
fi

# The newer institutional matrix uses Atlas-schema RPCs. Expose that schema
# only after the production-shaped schema restore, candidate migration, and its
# postconditions have completed on this disposable loopback clone.
if [ "$signed_titus_institutional_classroom_matrix" = true ]; then
  phase="Titus local API exposure on disposable clone"
  [[ "$database_url" =~ ^postgresql://postgres:postgres@127[.]0[.]0[.]1:[0-9]+/postgres$ ]]
  test -z "${NOEL_CORE_DATABASE_URL:-}${DATABASE_URL:-}${SUPABASE_DB_URL:-}${SUPABASE_ACCESS_TOKEN:-}${SUPABASE_SERVICE_ROLE_KEY:-}${SUPABASE_SECRET_KEY:-}"
  psql "$database_url" -X -v ON_ERROR_STOP=1 -c \
    "ALTER ROLE authenticator IN DATABASE postgres SET pgrst.db_schemas = 'public,graphql_public,atlas';" \
    >"$artifacts_dir/titus-institutional-local-exposure.log" 2>&1
  psql "$database_url" -X -v ON_ERROR_STOP=1 -c \
    "NOTIFY pgrst, 'reload config'; NOTIFY pgrst, 'reload schema';" \
    >>"$artifacts_dir/titus-institutional-local-exposure.log" 2>&1
  python3 "$repo_root/scripts/validate-titus-local-service-preflight.py" \
    --db-url "$database_url" --expected-port "$local_database_port" \
    >"$artifacts_dir/titus-local-service-preflight.log" 2>&1
fi

if [ "$signed_titus_institution_foundation" = true ]; then
  phase="signed Titus institutional foundation on disposable clone"
  [[ "$database_url" =~ ^postgresql://postgres:postgres@127[.]0[.]0[.]1:[0-9]+/postgres$ ]]
  psql "$database_url" -X -v ON_ERROR_STOP=1 -c \
    "ALTER ROLE authenticator IN DATABASE postgres SET pgrst.db_schemas = 'public,graphql_public,atlas';" \
    >"$artifacts_dir/titus-foundation-local-exposure.log" 2>&1
  psql "$database_url" -X -v ON_ERROR_STOP=1 -c \
    "NOTIFY pgrst, 'reload config'; NOTIFY pgrst, 'reload schema';" \
    >>"$artifacts_dir/titus-foundation-local-exposure.log" 2>&1
  node --check "$foundation/run_institution_scenario.mjs"
  python3 "$foundation/validate-titus-institution-signed-local.py" --db-url "$database_url" \
    --candidate-dir "$foundation" --output "$artifacts_dir/titus-institution-foundation-receipt.txt" \
    >"$artifacts_dir/titus-institution-foundation-local.log" 2>&1
  test "$(cat "$artifacts_dir/titus-institution-foundation-receipt.txt")" = 'PASS signed institutional edition rights and Offering lifecycle'
fi

if [ "$signed_titus_institutional_classroom_matrix" = true ]; then
  capacity_local_log="$artifacts_dir/titus-offering-capacity-local.log"
  if [ "$titus_offering_capacity_probe" = true ]; then
    phase="signed Titus Offering capacity two-phase acceptance on disposable clone"
    export RUN_SIGNED_CAPACITY_PROBE=1
  elif [ "$titus_scheduled_offering" = true ]; then
    phase="signed Titus scheduled Offering delivery on disposable clone"
    export RUN_SIGNED_CAPACITY_PROBE=0
  else
    phase="signed Titus institutional classroom matrix on disposable clone"
  fi
  [[ "$database_url" =~ ^postgresql://postgres:postgres@127[.]0[.]0[.]1:[0-9]+/postgres$ ]]
  matrix_candidate_dir="$titus_institutional_classroom_matrix_root/candidates/shared-titus-institution-delivery-rights-v1"
  node --check "$matrix_candidate_dir/run_institution_scenario.mjs"
  if [ "$titus_scheduled_offering" = true ]; then
    if [ "$universal_recurrence_proof" = true ]; then
      (cd "$project_dir"; UNIVERSAL_RECURRENCE_PROOF=1 RUN_SIGNED_SCHEDULE_PROBE=1 python3 "$matrix_candidate_dir/validate-titus-institution-signed-local.py" --db-url "$database_url" \
        --candidate-dir "$matrix_candidate_dir" --output "$artifacts_dir/titus-scheduled-offering-receipt.txt" \
        >"$([[ "$titus_offering_capacity_probe" == true ]] && echo "$capacity_local_log" || echo "$artifacts_dir/titus-scheduled-offering-local.log")" 2>&1)
    else
      (cd "$project_dir"; RUN_SIGNED_SCHEDULE_PROBE=1 python3 "$matrix_candidate_dir/validate-titus-institution-signed-local.py" --db-url "$database_url" \
      --candidate-dir "$matrix_candidate_dir" --output "$artifacts_dir/titus-scheduled-offering-receipt.txt" \
      >"$artifacts_dir/titus-scheduled-offering-local.log" 2>&1)
    fi
    if [ "$titus_offering_capacity_probe" = true ]; then
      python3 - "$artifacts_dir/titus-offering-capacity-catalog-witness.txt" <<'PY'
import re,sys
line=open(sys.argv[1],encoding="utf-8").read().strip()
match=re.fullmatch(r"TITUS_CAPACITY_CATALOG_WITNESS max_identifier_length=([1-9][0-9]{0,2}) rpc_count=4 seat_release_name_bytes=61",line)
if not match or int(match.group(1))<61: raise SystemExit("exact bounded runtime capacity RPC catalog witness missing")
print("PASS exact runtime capacity RPC identifier catalog witness")
PY
      test "$(cat "$artifacts_dir/titus-signed-schedule-fixture-receipt.txt")" = 'PASS signed schedule fixture: authorized recurrence creation and materialization, exact 15-session associations, sealed-Class disclosure, cross-Offering denial, and inactive-binding denial'
      test "$(cat "$artifacts_dir/titus-signed-recurrence-concurrency-receipt.txt")" = 'PASS signed recurrence concurrency, replay, calendar privacy, recurrence discovery, and unauthorized materialization denial'
      test "$(cat "$artifacts_dir/titus-scheduled-offering-receipt.txt")" = 'PASS capacity phase-one: 21 independently authenticated and consented learners, pre-capacity invitations, sealed Classes, active calendar bindings, Offering/Class associations, and positive Class/schedule disclosure'
      test "$(cat "$artifacts_dir/titus-offering-capacity-receipt.txt")" = 'PASS signed Offering capacity: 21 consented learners, exact 20-place serialized admission, historical custody, explicit release, independent authority termination, and personal teaching compatibility'
      echo 'PASS exact distinct capacity diagnostic scope and separate Track C and capacity receipts'
    else
      if [ "$universal_recurrence_proof" = true ]; then
        test "$(cat "$artifacts_dir/titus-signed-recurrence-receipt.txt")" = 'PASS signed recurrence concurrency, replay, calendar privacy, recurrence discovery, and unauthorized materialization denial'
      fi
      test "$(cat "$artifacts_dir/titus-scheduled-offering-receipt.txt")" = 'PASS signed institutional rights, personal compatibility, two-Offering isolation, issuance, private writing, submission discovery, feedback, withdrawal and competing issue/withdrawal; signed scheduling acceptance passed'
    fi
  else
    (cd "$project_dir"; python3 "$matrix_candidate_dir/validate-titus-institution-signed-local.py" --db-url "$database_url" \
      --candidate-dir "$matrix_candidate_dir" --output "$artifacts_dir/titus-institutional-classroom-matrix-receipt.txt" \
      >"$artifacts_dir/titus-institutional-classroom-matrix-local.log" 2>&1)
    test "$(cat "$artifacts_dir/titus-institutional-classroom-matrix-receipt.txt")" = 'PASS signed institutional rights, personal compatibility, two-Offering isolation, issuance, private writing, submission discovery, feedback, withdrawal and competing issue/withdrawal'
  fi
fi

if [ "$signed_sk101_standing_management_probe" = true ]; then
  phase="signed SK101 standing management"
  sk101_probe_dir="$(mktemp -d)"
  cp "$repo_root/scripts/validate-atlas-c1-signed-http.py" "$sk101_standing_management_probe" "$sk101_probe_dir/"
  python3 "$sk101_probe_dir/$(basename "$sk101_standing_management_probe")" --db-url "$database_url" \
    --output "$artifacts_dir/sk101-standing-management-signed-receipt.txt" \
    >"$artifacts_dir/sk101-standing-management-signed-local.log" 2>&1
  if [[ "$(basename "$candidate_migration")" = 20261203021156_shared_sk101_standing_management_v1.sql ]]; then
    test "$(cat "$artifacts_dir/sk101-standing-management-signed-receipt.txt")" = 'PASS numbered SK101 standing management, ordering history, private ACLs and reviewed subsequent edition'
  elif [[ "$(basename "$candidate_migration")" = 20261209044356_shared_atlas_operational_connection_v1.sql ]] ||
       [[ "$(basename "$candidate_migration")" =~ ^[0-9]{14}_shared_atlas_operational_connection_clone_only_v1[.]sql$ ]]; then
    test "$(cat "$artifacts_dir/sk101-standing-management-signed-receipt.txt")" = 'PASS signed independent operational anchor and unchanged SK101 baseline, reviewed edition and revocation isolation'
  else
    test "$(cat "$artifacts_dir/sk101-standing-management-signed-receipt.txt")" = 'PASS signed SK101 standing management and reviewed subsequent edition'
  fi
fi

if [ "$signed_sk101_draft_fence_probe" = true ]; then
  phase="signed SK101 released draft fence"
  sk101_probe_dir="$(mktemp -d)"
  cp "$repo_root/scripts/validate-atlas-c1-signed-http.py" "$sk101_draft_fence_probe" "$sk101_probe_dir/"
  python3 "$sk101_probe_dir/validate-released-draft-fence.py" --db-url "$database_url" \
    --output "$artifacts_dir/sk101-draft-fence-signed-receipt.txt" \
    >"$artifacts_dir/sk101-draft-fence-signed-local.log" 2>&1
  test "$(cat "$artifacts_dir/sk101-draft-fence-signed-receipt.txt")" = 'PASS signed baseline: versioned Course denies timed management; sealed curriculum retained'
  test "$(psql "$database_url" -XAt -v ON_ERROR_STOP=1 -c "
    SELECT count(*) = 1
      AND coalesce(bool_and(c.name = 'Fictional other Course' AND u.title = 'Keep this' AND u.display_position = 1), false)
    FROM atlas.teaching_courses c JOIN atlas.teaching_course_units u ON u.course_id = c.id
    WHERE c.course_key = 'fixture-unrelated'
      AND NOT EXISTS (SELECT 1 FROM atlas.teaching_course_unit_revisions r WHERE r.unit_id = u.unit_id)
      AND NOT EXISTS (SELECT 1 FROM atlas.teaching_course_manuscript_revisions r WHERE r.course_id = c.id);
  ")" = t
  printf '%s\n' 'PASS unrelated fictional Course and Unit preserved' >> "$artifacts_dir/sk101-draft-fence-signed-receipt.txt"
fi

if [ "$signed_sk101_admission_probe" = true ]; then
  phase="signed SK101 carrier admission transition"
  sk101_probe_dir="$(mktemp -d)"
  cp "$repo_root/scripts/validate-atlas-c1-signed-http.py" "$sk101_admission_probe" "$sk101_probe_dir/"
  python3 "$sk101_probe_dir/validate-management-admission-signed-http.py" --db-url "$database_url" \
    --output "$artifacts_dir/sk101-admission-signed-receipt.txt" \
    >"$artifacts_dir/sk101-admission-signed-local.log" 2>&1
  test -s "$artifacts_dir/sk101-admission-signed-receipt.txt"
fi

if [ "$signed_sk101_course_management_probe" = true ]; then
  phase="independent signed SK101 Course-management matrix"
  psql "$database_url" -X -v ON_ERROR_STOP=1 -c "NOTIFY pgrst, 'reload schema'" >"$artifacts_dir/sk101-management-reload.log" 2>&1
  python3 "$repo_root/scripts/validate-sk101-course-management-signed-http.py" \
    --db-url "$database_url" --output "$artifacts_dir/sk101-management-signed-receipt.txt" \
    >"$artifacts_dir/sk101-management-signed-local.log" 2>&1
  test "$(cat "$artifacts_dir/sk101-management-signed-receipt.txt")" = 'PASS signed SK101 management clone'
fi

if [ "$signed_orphan_cancelled_trigger_fn_probe" = true ]; then
  phase="held orphan cancellation trigger function: all Atlas rows AFTER DROP RESTRICT"
  python3 "$repo_root/scripts/validate-atlas-access03c-pre1-local-row-integrity.py" \
    --db-url "$database_url" --snapshot "$orphan_cancel_trigger_snapshot" --mode verify \
    >"$artifacts_dir/orphan-cancelled-trigger-all-atlas-row-after-candidate.log" 2>&1
  grep -q '^PASS ACCESS03C-PRE1 local all-base-row identity/content conservation:' \
    "$artifacts_dir/orphan-cancelled-trigger-all-atlas-row-after-candidate.log"
fi

if [ "$signed_anna_two_service_roots_probe" = true ]; then
  phase="held anna-two-service-roots all Atlas rows AFTER two function-only DROP RESTRICT"
  python3 "$repo_root/scripts/validate-atlas-access03c-pre1-local-row-integrity.py" \
    --db-url "$database_url" --snapshot "$anna_two_roots_snapshot" --mode verify \
    >"$artifacts_dir/anna-two-service-roots-all-atlas-row-after-candidate.log" 2>&1
  grep -q '^PASS ACCESS03C-PRE1 local all-base-row identity/content conservation:' \
    "$artifacts_dir/anna-two-service-roots-all-atlas-row-after-candidate.log"
fi

if [ "$signed_pot_up_retirement_probe" = true ]; then
  phase="held pot-up all Atlas rows AFTER three function-only DROP RESTRICT"
  python3 "$repo_root/scripts/validate-atlas-access03c-pre1-local-row-integrity.py" \
    --db-url "$database_url" --snapshot "$pot_up_snapshot" --mode verify \
    >"$artifacts_dir/pot-up-all-atlas-row-after-candidate.log" 2>&1
  grep -q '^PASS ACCESS03C-PRE1 local all-base-row identity/content conservation:' \
    "$artifacts_dir/pot-up-all-atlas-row-after-candidate.log"
fi

if [ "$signed_pressure_wash_retirement_probe" = true ]; then
  phase="held pressure-wash exact original source all Atlas rows AFTER DROP RESTRICT"
  python3 "$repo_root/scripts/validate-atlas-access03c-pre1-local-row-integrity.py" \
    --db-url "$database_url" --snapshot "$pressure_wash_snapshot" --mode verify \
    >"$artifacts_dir/pressure-wash-all-atlas-row-after-candidate.log" 2>&1
  grep -q '^PASS ACCESS03C-PRE1 local all-base-row identity/content conservation:' \
    "$artifacts_dir/pressure-wash-all-atlas-row-after-candidate.log"
fi

if [ "$signed_legacy_farm_invite_probe" = true ]; then
  phase="held farm genuine signed member no-loss AFTER SQL candidate"
  psql "$database_url" -X -v ON_ERROR_STOP=1 -c \
    "NOTIFY pgrst, 'reload schema';" \
    >"$artifacts_dir/legacy-farm-reload-post.log" 2>&1
  python3 "$repo_root/scripts/validate-atlas-legacy-farm-invite-signed-http.py" \
    --db-url "$database_url" --phase after \
    --state-file "$runtime_dir/legacy-farm-member-original.json" \
    --receipt "$artifacts_dir/legacy-farm-member-signed-summary.txt" \
    >"$artifacts_dir/legacy-farm-member-after.log" 2>&1
  grep -q '^PASS HELD farm invitation source retirement signed owner/nonowner ' \
    "$artifacts_dir/legacy-farm-member-signed-summary.txt"
fi

if [ "$obsolete_unfinished_retirement_proof" = true ]; then
  phase="held obsolete queue exact four source-capacity tables and all-other-Atlas-row conservation"
  python3 "$repo_root/scripts/validate-atlas-obsolete-queue-retirement-row-change.py" \
    --db-url "$database_url" --snapshot "$obsolete_row_snapshot" --mode verify \
    >"$artifacts_dir/obsolete-queue-row-after-candidate.log" 2>&1
  grep -q "^PASS historical retirement: exactly four source-owned Atlas relations changed" \
    "$artifacts_dir/obsolete-queue-row-after-candidate.log"
fi

if [ "$worker_day_queue_projection_proof" = true ]; then
  phase="held Worker Day all-Atlas base-row identity/content unchanged"
  python3 "$repo_root/scripts/validate-atlas-access03c-pre1-local-row-integrity.py" \
    --db-url "$database_url" --snapshot "$worker_day_projection_snapshot" --mode verify \
    >"$artifacts_dir/worker-day-projection-all-atlas-row-after-candidate.log" 2>&1
  grep -q '^PASS ACCESS03C-PRE1 local all-base-row identity/content conservation:' \
    "$artifacts_dir/worker-day-projection-all-atlas-row-after-candidate.log"
fi

if [ "$orphan_queue_retirement_proof" = true ]; then
  phase="orphan backfill local all-Atlas-row unchanged after exact deletion"
  python3 "$repo_root/scripts/validate-atlas-access03c-pre1-local-row-integrity.py" \
    --db-url "$database_url" --snapshot "$orphan_row_snapshot" --mode verify \
    >"$artifacts_dir/orphan-local-row-integrity-after-candidate.log" 2>&1
  grep -q '^PASS ACCESS03C-PRE1 local all-base-row identity/content conservation:' \
    "$artifacts_dir/orphan-local-row-integrity-after-candidate.log"
fi

# PRE1: verify that the exact two-function DROP and its postconditions
# changed ZERO row identities/values in ANY Atlas base relation.
if [ "$pre1_rest_proof" = true ]; then
  phase="PRE1 local all-Atlas-row unchanged after function retirement"
  python3 "$repo_root/scripts/validate-atlas-access03c-pre1-local-row-integrity.py" \
    --db-url "$database_url" --snapshot "$pre1_row_snapshot" --mode verify \
    >"$artifacts_dir/pre1-local-row-integrity-after-candidate.log" 2>&1
  grep -q '^PASS ACCESS03C-PRE1 local all-base-row identity/content conservation:' \
    "$artifacts_dir/pre1-local-row-integrity-after-candidate.log"
fi

if [ "$signed_legacy_queue_owner_probe" = true ]; then
  phase="genuinely signed local Ledger-owner queue evidence and original Work denial matrix"
  if [[ ! "$database_url" =~ ^postgres(ql)?://[^@]+@127[.]0[.]0[.]1:[0-9]+/postgres$ ]]; then
    echo 'Queue owner signed proof refuses nonlocal database' >&2
    exit 2
  fi
  python3 "$queue_signed_proof" --db-url "$database_url" \
    --output "$artifacts_dir/signed-legacy-queue-owner-summary.txt" \
    >"$artifacts_dir/signed-legacy-queue-owner.log" 2>&1
  test -s "$artifacts_dir/signed-legacy-queue-owner-summary.txt"
  grep -q '^PASS signed original queue owner, wrong Ledger' \
    "$artifacts_dir/signed-legacy-queue-owner-summary.txt"
fi

if [ "$signed_access02_my_work_probe" = true ]; then
  phase="genuinely signed local ACCESS-02 My Work relevance grant-withdraw-restore"
  python3 "$repo_root/scripts/validate-atlas-access02-my-work-signed-http.py" \
    --db-url "$database_url" \
    --output "$artifacts_dir/signed-access02-my-work-summary.txt" \
    >"$artifacts_dir/signed-access02-my-work.log" 2>&1
  test -s "$artifacts_dir/signed-access02-my-work-summary.txt"
  grep -q '^PASS ACCESS-02 signed ' "$artifacts_dir/signed-access02-my-work-summary.txt"
fi

if [ "$signed_access03_zone_retirement_probe" = true ]; then
  phase="ACCESS-03A disposable PostgREST schema exposure AFTER schema restoration"
  # This explicit local-only URL guard also protects the helper if the
  # shared controller's earlier local-database guard changes in future.
  if [[ ! "$database_url" =~ ^postgres(ql)?://[^@]+@127[.]0[.]0[.]1:[0-9]+/postgres$ ]]; then
    echo "ACCESS03 PostgREST schema exposure refuses nonlocal database" >&2
    exit 2
  fi
  psql "$database_url" -X -v ON_ERROR_STOP=1 -c \
    "ALTER ROLE authenticator IN DATABASE postgres SET pgrst.db_schemas = 'public,graphql_public,atlas';" \
    >"$artifacts_dir/access03-local-pgrst-exposure.log" 2>&1
  psql "$database_url" -X -v ON_ERROR_STOP=1 -c \
    "NOTIFY pgrst, 'reload config'; NOTIFY pgrst, 'reload schema';" \
    >>"$artifacts_dir/access03-local-pgrst-exposure.log" 2>&1
  # Database-specific settings override default container environment only
  # on this disposable local instance; no production settings are touched.
fi

if [ "$signed_access03_zone_retirement_probe" = true ]; then
  phase="genuine signed local ACCESS-03A legacy zone and crop direct read retirement"
  python3 "$repo_root/scripts/validate-atlas-access03-zone-retirement-signed-http.py" \
    --db-url "$database_url" \
    --output "$artifacts_dir/signed-access03-zone-retirement-summary.txt" \
    >"$artifacts_dir/signed-access03-zone-retirement.log" 2>&1
  test -s "$artifacts_dir/signed-access03-zone-retirement-summary.txt"
  grep -q '^PASS ACCESS03 signed ' "$artifacts_dir/signed-access03-zone-retirement-summary.txt"
fi

# PRE1 TEST ONLY: the existing signed ACCESS03A/B test intentionally flips a
# farm manager role, revokes/restores native authority, and toggles a
# synthetic retired-object marker. Its final full-row fingerprint differs
# in THREE named relations. The PRE1 task-link trigger creates a separate
# object_state row which its own synthetic probe must clean. Prove this is the
# exact known fixture transition and that ALL OTHER Atlas relations stayed
# byte-for-byte unchanged. This is not a PRE1 candidate exemption.
if [ "$pre1_rest_proof" = true ]; then
  phase="PRE1 verify exact existing ACCESS03 signed fixture transition"
  python3 "$repo_root/scripts/validate-atlas-access03c-pre1-local-row-integrity.py" \
    --db-url "$database_url" --snapshot "$pre1_row_snapshot" --mode audit-access03 \
    >"$artifacts_dir/pre1-local-access03-fixture-transition.log" 2>&1
  grep -q '^PASS ACCESS03 signed fixture transition confined to three reviewed Atlas relations;' \
    "$artifacts_dir/pre1-local-access03-fixture-transition.log"

  # A distinct SECOND baseline begins PRE1's own signed REST probe.
  # The PRE1 RPC must restore every Atlas row exactly relative to this state.
  phase="PRE1 local full-row baseline after ACCESS03 actor fixture transitions"
  pre1_post_access03_snapshot="$runtime_dir/pre1-post-access03-fingerprints.json"
  python3 "$repo_root/scripts/validate-atlas-access03c-pre1-local-row-integrity.py" \
    --db-url "$database_url" --snapshot "$pre1_post_access03_snapshot" --mode capture \
    >"$artifacts_dir/pre1-local-after-access03-baseline.log" 2>&1
  grep -q '^PRE1 LOCAL row-integrity baseline captured:' \
    "$artifacts_dir/pre1-local-after-access03-baseline.log"
fi

if [ "$pre1_rest_proof" = true ]; then
  if [ "$signed_access03_zone_retirement_probe" != true ]; then
    echo "PRE1 REST proof requires the existing signed ACCESS03 zone/RLS gate." >&2
    exit 2
  fi
  phase="signed local PRE1 v1 REST RPC absence and retained v2 owner-positive"
  python3 "$repo_root/scripts/validate-atlas-access03c-pre1-tending-rpc-signed-http.py" \
    --db-url "$database_url" \
    --output "$artifacts_dir/signed-access03c-pre1-rpc-summary.txt" \
    >"$artifacts_dir/signed-access03c-pre1-rpc.log" 2>&1
  test -s "$artifacts_dir/signed-access03c-pre1-rpc-summary.txt"
  grep -q '^PASS ACCESS03C-PRE1 signed ' "$artifacts_dir/signed-access03c-pre1-rpc-summary.txt"
fi

# Exact full-row equality after PRE1's own signed RPC and scoped cleanup,
# against a separate post-ACCESS03 fixture baseline. Earlier expected ACCESS03
# transitions were independently reviewed and checked in the exact four
# named relations, rather than being silently ignored.
# This still does NOT prove Production historical row survival: the clone
# imported Production SCHEMA and ROLES, not private data rows.
if [ "$pre1_rest_proof" = true ]; then
  phase="PRE1 local all-Atlas-row unchanged after PRE1 signed HTTP cleanup"
  python3 "$repo_root/scripts/validate-atlas-access03c-pre1-local-row-integrity.py" \
    --db-url "$database_url" --snapshot "$pre1_post_access03_snapshot" --mode verify \
    >"$artifacts_dir/pre1-local-row-integrity-after-signed.log" 2>&1
  grep -q '^PASS ACCESS03C-PRE1 local all-base-row identity/content conservation:' \
    "$artifacts_dir/pre1-local-row-integrity-after-signed.log"
fi

if [ "$signed_access01_event_choices_probe" = true ]; then
  phase="genuinely signed local ACCESS-01 Event identity versus wider Ledger disclosure"
  python3 "$repo_root/scripts/validate-atlas-access01-event-choices-signed-http.py" \
    --db-url "$database_url" \
    --output "$artifacts_dir/signed-access01-event-choices-summary.txt" \
    >"$artifacts_dir/signed-access01-event-choices.log" 2>&1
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

if [ "$signed_titus_presence_probe" = true ]; then
  phase="Titus Institutional Presence disposable signed authorization"
  [[ "$database_url" == "postgresql://postgres:postgres@127.0.0.1:${local_database_port}/postgres" ]]
  (cd "$project_dir"; python3 "$presence_root/signed_witness.py" --db-url "$database_url" \
    --output "$artifacts_dir/titus-institutional-presence-signed.json") \
    >"$artifacts_dir/titus-institutional-presence-signed.log" 2>&1
  python3 - "$artifacts_dir/titus-institutional-presence-signed.json" <<'PY_PRESENCE'
import json,sys
r=json.load(open(sys.argv[1]))
assert r["contract"]=="titus_institutional_presence_signed_witness_v1"
assert r["result"]=="pass" and r["signedActors"]==4
assert all(r[k] is True for k in ("localOnly","publicProjection","editorRevocation","concurrentSave","withdrawal"))
assert r["productionPublication"] is False
PY_PRESENCE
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

if [ "$existing_person_capacity_guard_correction_probe" = true ] || [ "$existing_person_capacity_guard_composed_probe" = true ]; then
  phase="existing Person capacity lifecycle guard correction"
  proof_args=()
  if [ "$existing_person_capacity_guard_composed_probe" = true ]; then proof_args+=(--expect-extracted); fi
  [[ "$database_url" =~ ^postgresql://postgres:postgres@127[.]0[.]0[.]1:[0-9]+/postgres$ ]]
  psql "$database_url" -X -v ON_ERROR_STOP=1 -c "NOTIFY pgrst, 'reload schema'" \
    >"$artifacts_dir/existing-person-capacity-guard-correction-reload.log" 2>&1
  python3 "$capacity_dir/validate_existing_person_capacity_lifecycle_guard_correction.py" \
    --db-url "$database_url" --output "$artifacts_dir/existing-person-capacity-guard-correction-receipt.txt" \
    --trace-output "$artifacts_dir/existing-person-capacity-guard-correction-trace.json" \
    "${proof_args[@]}" \
    >"$artifacts_dir/existing-person-capacity-guard-correction-local.log" 2>&1
  grep -Fxq 'PASS existing Person capacity lifecycle under genuine local session claims and authenticated SQL role; no Work mutations' \
    "$artifacts_dir/existing-person-capacity-guard-correction-receipt.txt"
  test -s "$artifacts_dir/existing-person-capacity-guard-correction-trace.json"
  python3 -m json.tool "$artifacts_dir/existing-person-capacity-guard-correction-trace.json" >/dev/null
  sha256sum "$artifacts_dir/existing-person-capacity-guard-correction-trace.json" \
    >"$artifacts_dir/existing-person-capacity-guard-correction-trace.sha256"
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

if [ "$signed_person_push_test_probe" = true ]; then
  phase="genuine signed Person push diagnostic owner, outsider and receipt matrix"
  python3 "$repo_root/scripts/validate-atlas-person-push-test-signed-http.py" \
    --db-url "$database_url" \
    --output "$artifacts_dir/signed-person-push-test-summary.txt" \
    >"$artifacts_dir/signed-person-push-test.log" 2>&1
  test "$(cat "$artifacts_dir/signed-person-push-test-summary.txt")" = 'PASS local signed Person push diagnostic authorization, replay, exclusive claim, receipt, revoke and legacy isolation; no actual push sent.'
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
  restore_released_native_storage_policies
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

if [ "$signed_neim_musician_probe" = true ]; then
  phase="genuine signed Neim local OAuth and canonical Person isolation"
  [[ "$database_url" == "postgresql://postgres:postgres@127.0.0.1:${local_database_port}/postgres" ]]
  [[ "$local_database_port" =~ ^[0-9]+$ ]]
  (( local_database_port >= 38000 && local_database_port <= 60999 ))
  if [ "$signed_neim_standing_probe" = true ]; then
    (cd "$project_dir"; python3 "$neim_standing_source/local-oauth-proof.py" --clone-db-url "$database_url") \
      >"$artifacts_dir/neim-standing-signed-oauth.log" 2>&1
    grep -Fxq "$neim_standing_receipt" "$artifacts_dir/neim-standing-signed-oauth.log"
  elif [ "$signed_neim_connected_probe" = true ]; then
    (cd "$project_dir"; python3 "$neim_connected_source/local-oauth-proof.py" --clone-db-url "$database_url") \
      >"$artifacts_dir/neim-connected-signed-oauth.log" 2>&1
    grep -Fxq 'PASS: genuine signed OAuth connected rehearsal v1 (local issuer restored; canonical Person schema)' "$artifacts_dir/neim-connected-signed-oauth.log"
  elif [ "$signed_neim_continuity_probe" = true ]; then
    (cd "$project_dir"; python3 "$neim_continuity_source/local-oauth-proof.py" --clone-db-url "$database_url") \
      >"$artifacts_dir/neim-signed-oauth.log" 2>&1
    grep -Fxq 'PASS: genuine signed OAuth grant continuity v2 (local issuer restored; canonical Person schema)' "$artifacts_dir/neim-signed-oauth.log"
  else
    (cd "$project_dir"; python3 "$neim_source/local-oauth-proof.py" --clone-db-url "$database_url") \
      >"$artifacts_dir/neim-signed-oauth.log" 2>&1
    grep -Fxq 'PASS: actual local OAuth PKCE, genuine Auth JWT and PostgREST self-only CAS (local issuer overlay restored; canonical Person schema)' "$artifacts_dir/neim-signed-oauth.log"
  fi
fi

if [ "$signed_radio_publication_probe" = true ]; then
  phase="corrected Radio signed canonical fixture foundation"
  [[ "$database_url" == "postgresql://postgres:postgres@127.0.0.1:${local_database_port}/postgres" ]]
  [[ "$local_database_port" =~ ^[0-9]{5}$ ]]
  (( local_database_port >= 38000 && local_database_port <= 60999 ))
  psql "$database_url" -X -v ON_ERROR_STOP=1 -c "NOTIFY pgrst, 'reload schema'" >"$artifacts_dir/radio-local-reload.log" 2>&1
  # Fixture packets remain in job-owned temporary runtime, not uploaded.
  (cd "$project_dir"; python3 "$repo_root/scripts/prepare-radio-signed-fixture-foundation.py" \
    --db-url "$database_url" --output "$runtime_dir/radio-foundation.json") \
    >"$artifacts_dir/radio-signed-foundation.log" 2>&1
  grep -Fxq 'PASS signed fictional Person/institution foundation; native artifact admissions NOT executed' "$artifacts_dir/radio-signed-foundation.log"
  phase="corrected Radio signed native worker and written artifact admissions"
  (cd "$project_dir"; python3 "$repo_root/scripts/prepare-radio-native-artifact-fixture.py" \
    --db-url "$database_url" --foundation "$runtime_dir/radio-foundation.json" \
    --worker-source-root "$radio_worker_root" --output "$runtime_dir/radio-fixture.json") \
    >"$artifacts_dir/radio-signed-native-artifacts.log" 2>&1
  grep -Fxq 'PASS native fictional audio and PDF admission, signed callback, worker claim and exact byte readback; NOT publication' "$artifacts_dir/radio-signed-native-artifacts.log"
  phase="corrected Radio signed publication, listening, written and revocation journey"
  (cd "$project_dir"; python3 "$repo_root/scripts/validate-radio-publication-signed-http.py" \
    --db-url "$database_url" --fixture "$runtime_dir/radio-fixture.json" \
    --output "$artifacts_dir/radio-signed-circulation-receipt.json") \
    >"$artifacts_dir/radio-signed-circulation.log" 2>&1
  python3 - "$artifacts_dir/radio-signed-circulation-receipt.json" <<'PY_RADIO_RECEIPT'
import json,sys
with open(sys.argv[1]) as stream:
    data=json.load(stream)
assert data["migrationVersion"]=="20261214034915"
assert data["migrationBlob"]=="2bd472da68b0e2f12a3c543d1c6a44d69ef5beed"
assert data["signedCirculationJourney"]=="PASS"
assert data["livePublication"] is False and data["playbackEvidence"] is False
PY_RADIO_RECEIPT
  echo 'PASS corrected Radio native signed admission and circulation witness; disposable only'
fi

if [ "$signed_radio_completed_intake_probe" = true ]; then
  phase="completed intake signed fictional institution foundation"
  [[ "$database_url" == "postgresql://postgres:postgres@127.0.0.1:${local_database_port}/postgres" ]]
  [[ "$local_database_port" =~ ^[0-9]{5}$ ]]
  (( local_database_port >= 38000 && local_database_port <= 60999 ))
  psql "$database_url" -X -v ON_ERROR_STOP=1 -c "NOTIFY pgrst, 'reload schema'" >"$artifacts_dir/radio-completed-reload.log" 2>&1
  (cd "$project_dir"; python3 "$completed_root/scripts/prepare-radio-signed-fixture-foundation.py" \
    --db-url "$database_url" --output "$runtime_dir/radio-completed-foundation.json") \
    >"$artifacts_dir/radio-completed-foundation.log" 2>&1
  grep -Fxq 'PASS signed fictional Person/institution foundation; native artifact admissions NOT executed' "$artifacts_dir/radio-completed-foundation.log"
  if [ "$signed_titus_radio_sharing_probe" = true ]; then
    phase="Radio signed sharing settings and relay lifecycle"
    identity_args=()
    if [ "$signed_titus_radio_identity_probe" = true ]; then
      phase="Radio signed collection identity and sharing lifecycle"
      identity_args=(--identity)
    fi
    (cd "$project_dir"; python3 "$completed_root/scripts/verify-titus-personal-audio-attachments-signed.py" \
      --db-url "$database_url" --foundation "$runtime_dir/radio-completed-foundation.json" \
      --worker-source-root "$radio_worker_root" --attachments both --sharing "${identity_args[@]}" --output "$artifacts_dir/titus-combined-radio-signed-receipt.json") \
      >"$artifacts_dir/titus-combined-radio-signed.log" 2>&1
    grep -Fxq 'PASS signed Radio listener sharing lifecycle' "$artifacts_dir/titus-combined-radio-signed.log"
    grep -Fxq 'PASS publication withdrawal also revokes active shared delivery' "$artifacts_dir/titus-combined-radio-signed.log"
    if [ "$signed_titus_radio_identity_probe" = true ]; then
      grep -Fxq 'PASS signed Radio collection identity lifecycle' "$artifacts_dir/titus-combined-radio-signed.log"
    fi
    python3 - "$artifacts_dir/titus-combined-radio-signed-receipt.json" "$signed_titus_radio_identity_probe" <<'PY_SHARING_RADIO_RECEIPT'
import json,sys
with open(sys.argv[1]) as stream:
    data=json.load(stream)
expected=dict(signedPersonalRadioAttachments="PASS",attachments=["both","pdf","none","cover"],
    verifiedOriginals=4,mediaRevisions=3,producerPreviewAssets=4,listenerPresentationAssets=4,
    unifiedPlace=True,personalCourse=True,subscriptionEnding=True,rightRevocation=True,
    livePublication=False,browserAcceptance=False,offlineAuthorization=False,playbackEvidence=False)
assert sys.argv[2] in ("true","false")
if sys.argv[2]=="true": expected["signedCollectionIdentity"]="PASS"
assert data==expected
PY_SHARING_RADIO_RECEIPT
    echo 'PASS signed Radio sharing and combined lifecycle; disposable only'
  elif [ "$signed_titus_audio_attachments_probe" = true ]; then
    phase="Combined personal Radio signed upload, settings, revision and subscriber lifecycle"
    (cd "$project_dir"; python3 "$completed_root/scripts/verify-titus-personal-audio-attachments-signed.py" \
      --db-url "$database_url" --foundation "$runtime_dir/radio-completed-foundation.json" \
      --worker-source-root "$radio_worker_root" --attachments both --output "$artifacts_dir/titus-combined-radio-signed-receipt.json") \
      >"$artifacts_dir/titus-combined-radio-signed.log" 2>&1
    python3 - "$artifacts_dir/titus-combined-radio-signed-receipt.json" <<'PY_COMBINED_RADIO_RECEIPT'
import json,sys
with open(sys.argv[1]) as stream:
    data=json.load(stream)
assert data==dict(signedPersonalRadioAttachments="PASS",attachments=["both","pdf","none","cover"],
    verifiedOriginals=4,mediaRevisions=3,producerPreviewAssets=4,listenerPresentationAssets=4,
    unifiedPlace=True,personalCourse=True,subscriptionEnding=True,rightRevocation=True,
    livePublication=False,browserAcceptance=False,offlineAuthorization=False,playbackEvidence=False)
PY_COMBINED_RADIO_RECEIPT
    echo 'PASS combined personal Radio signed lifecycle; disposable only'
  elif [ "$signed_titus_ordinary_audio_probe" = true ]; then
    phase="Ordinary personal MP3 signed upload, preview, publication and subscriber lifecycle"
    (cd "$project_dir"; python3 "$completed_root/scripts/verify-titus-ordinary-personal-audio-signed.py" \
      --db-url "$database_url" --foundation "$runtime_dir/radio-completed-foundation.json" \
      --worker-source-root "$radio_worker_root" --output "$artifacts_dir/titus-ordinary-audio-signed-receipt.json") \
      >"$artifacts_dir/titus-ordinary-audio-signed.log" 2>&1
    python3 - "$artifacts_dir/titus-ordinary-audio-signed-receipt.json" <<'PY_ORDINARY_AUDIO_RECEIPT'
import json,sys
with open(sys.argv[1]) as stream:
    data=json.load(stream)
assert data==dict(signedOrdinaryPersonalRadio="PASS",verifiedOriginals=2,
    producerPreviewAssets=2,listenerPresentationAssets=2,unifiedPlace=True,personalCourse=True,
    subscriptionEnding=True,rightRevocation=True,livePublication=False,browserAcceptance=False,
    offlineAuthorization=False,playbackEvidence=False)
PY_ORDINARY_AUDIO_RECEIPT
    echo 'PASS ordinary personal MP3 signed lifecycle; disposable only'
  elif [ "$signed_titus_person_first_probe" = true ]; then
    phase="Person-first signed Course, Place, original production and subscriber lifecycle"
    (cd "$project_dir"; python3 "$completed_root/scripts/verify-titus-person-first-signed.py" \
      --db-url "$database_url" --foundation "$runtime_dir/radio-completed-foundation.json" \
      --worker-source-root "$radio_worker_root" --output "$artifacts_dir/titus-person-first-signed-receipt.json") \
      >"$artifacts_dir/titus-person-first-signed.log" 2>&1
    python3 - "$artifacts_dir/titus-person-first-signed-receipt.json" <<'PY_PERSONAL_RECEIPT'
import json,sys
with open(sys.argv[1]) as stream:
    data=json.load(stream)
assert data==dict(signedPersonalTitus="PASS",verifiedOriginals=13,
    producerPreviewAssets=10,listenerPresentationAssets=10,unifiedPlace=True,personalCourse=True,
    subscriptionEnding=True,rightRevocation=True,livePublication=False,browserAcceptance=False,
    offlineAuthorization=False,playbackEvidence=False)
PY_PERSONAL_RECEIPT
    echo 'PASS Person-first signed integrated lifecycle; disposable only'
  elif [ "$signed_radio_completed_publication_probe" = true ]; then
    phase="completed publication signed original circulation and revocation"
    (cd "$project_dir"; python3 "$completed_root/scripts/verify-radio-completed-publication-signed.py" \
      --db-url "$database_url" --foundation "$runtime_dir/radio-completed-foundation.json" \
      --worker-source-root "$radio_worker_root" --output "$artifacts_dir/radio-completed-signed-receipt.json") \
      >"$artifacts_dir/radio-completed-signed.log" 2>&1
    python3 - "$artifacts_dir/radio-completed-signed-receipt.json" <<'PY_COMPLETED_PUBLICATION_RECEIPT'
import json,sys
with open(sys.argv[1]) as stream:
    data=json.load(stream)
assert data==dict(signedCompletedCirculation="PASS",verifiedOriginals=13,chapterCount=43,classCount=6,
    producerPreviewAssets=10,listenerPresentationAssets=10,subscriptionEnding=True,rightRevocation=True,
    livePublication=False,browserAcceptance=False,offlineAuthorization=False,playbackEvidence=False)
PY_COMPLETED_PUBLICATION_RECEIPT
    echo 'PASS completed original signed publication and revocation; disposable only'
  else
  phase="completed intake signed originals, private preview and media structure"
  (cd "$project_dir"; python3 "$completed_root/scripts/verify-radio-completed-intake-signed.py" \
    --db-url "$database_url" --foundation "$runtime_dir/radio-completed-foundation.json" \
    --worker-source-root "$radio_worker_root" --output "$artifacts_dir/radio-completed-signed-receipt.json") \
    >"$artifacts_dir/radio-completed-signed.log" 2>&1
  python3 - "$artifacts_dir/radio-completed-signed-receipt.json" <<'PY_COMPLETED_RECEIPT'
import json,sys
with open(sys.argv[1]) as stream:
    data=json.load(stream)
assert data==dict(signedIntake="PASS",verifiedOriginals=13,chapterCount=43,classCount=6,
    producerPreviewAssets=10,externalAdmission=False,browserAcceptance=False,livePublication=False)
PY_COMPLETED_RECEIPT
  echo 'PASS completed production signed intake and producer preview; disposable only'
  fi
fi

# Same exact current-schema disposable DB. Only prior fictional admission
# and activation prerequisites, then the changed carrier/human decision path.
# Do not replay the previously accepted contractor Work/browser journey.
if [ "$signed_practice_reference" = true ]; then
  phase="Practice signed clone fixture"
  [[ "$database_url" =~ ^postgresql://postgres:postgres@127[.]0[.]0[.]1:[0-9]+/postgres$ ]]
  test "$(psql "$database_url" -X -Atqc 'select count(*) from auth.users')" = 0
  psql "$database_url" -X -v ON_ERROR_STOP=1 -f "$practice_root/validation/fixtures/20261023142430_shared_existing_person_new_auth_claim_v1.sql" >"$artifacts_dir/practice-fixture.log" 2>&1
  psql "$database_url" -X -v ON_ERROR_STOP=1 -c "NOTIFY pgrst, 'reload schema'" >"$artifacts_dir/practice-local-reload.log" 2>&1
  sleep 2
  phase="Practice signed access and revocation"
  (cd "$project_dir"; python3 -I "$practice_root/architecture/candidates/practice_reference_signed.py" --db-url "$database_url" --output "$artifacts_dir/practice-proof.txt") >"$artifacts_dir/practice-proof.log" 2>&1
  grep -Fxq 'PASS Practice signed clone checks only. No runtime admission.' "$artifacts_dir/practice-proof.txt"
fi

if [ "$signed_los_domos_preparation" = true ]; then
  phase="Los Domos focused signed preparation prerequisite fixture"
  [[ "$database_url" =~ ^postgresql://postgres:postgres@127[.]0[.]0[.]1:[0-9]+/postgres$ ]]
  test "$(psql "$database_url" -X -Atqc 'select count(*) from auth.users')" = 0
  python3 "$repo_root/scripts/prepare-los-domos-clone-only.py" --pilot "$los_domos_root" --identity "$repo_root/los-domos-identity" --composition "$candidate_migration" --postconditions "$candidate_validation" --verify
  # The schema-only snapshot omits installed command registry data. Rebuild only exact source-owned configuration, not user data.
  phase="Los Domos exact installed command catalog fixture"
  python3 "$repo_root/scripts/prepare-los-domos-clone-only.py" --pilot "$los_domos_root" --identity "$repo_root/los-domos-identity" --composition "$candidate_migration" --postconditions "$candidate_validation" --verify --catalog-fixture "$artifacts_dir/los-domos-command-catalog.sql"
  psql "$database_url" -X -v ON_ERROR_STOP=1 -f "$artifacts_dir/los-domos-command-catalog.sql" >"$artifacts_dir/los-domos-command-catalog.log" 2>&1
  phase="Los Domos focused signed preparation prerequisite fixture"
  psql "$database_url" -X -v ON_ERROR_STOP=1 -f "$los_domos_root/validation/fixtures/20261023142430_shared_existing_person_new_auth_claim_v1.sql" >"$artifacts_dir/los-domos-fixture.log" 2>&1
  phase="Los Domos fictional signed admission prerequisite"
  (cd "$project_dir"; python3 "$los_domos_root/candidates/shared_atlas_pilot_integrated_acceptance_v1/signed_probe.py" --principal-practitioner --db-url "$database_url" --output "$artifacts_dir/los-domos-admission.txt") >"$artifacts_dir/los-domos-admission.log" 2>&1
  grep -q '^PASS' "$artifacts_dir/los-domos-admission.txt"
  phase="Los Domos fictional signed native activation prerequisite"
  (cd "$project_dir"; python3 "$los_domos_root/candidates/atlas_pilot_signed_evidence_review_v1/activation_probe.py" --db-url "$database_url" --output "$artifacts_dir/los-domos-activation.txt") >"$artifacts_dir/los-domos-activation.log" 2>&1
  grep -q '^PASS' "$artifacts_dir/los-domos-activation.txt"
  phase="Los Domos exact delegated preparation and human decision"
  (cd "$project_dir"; python3 "$los_domos_root/candidates/atlas_pilot_delegated_evidence_preparation_v1/signed_probe.py" --db-url "$database_url" --output "$artifacts_dir/los-domos-preparation.txt") >"$artifacts_dir/los-domos-preparation.log" 2>&1
  grep -q '^PASS focused fictional delegated preparation' "$artifacts_dir/los-domos-preparation.txt"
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
if [ "$signed_titus_presence_probe" = true ]; then
  printf '\nSIGNED Titus Institutional Presence: four distinct local GoTrue sessions, exact public projection, scoped institutional editors, concurrent save, withdrawal and revocation. Disposable clone only; no production publication or deployment.\n' >> "$artifacts_dir/summary.md"
fi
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
if [ "$signed_los_domos_preparation" = true ]; then
  printf '\nLos Domos: five held packages on current schema; genuine fictional admission/activation prerequisite and focused signed preparation, denial, replay, revocation and human judgment. Prior contractor/browser journey not repeated; no real custody, deployment or production authorization.\n' >> "$artifacts_dir/summary.md"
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
if [ "$person_day_arbitration_probe" = true ]; then
  phase="signed Person/day correspondence and fit"
  [[ "$database_url" =~ ^postgresql://postgres:postgres@127[.]0[.]0[.]1:[0-9]+/postgres$ ]]
  psql "$database_url" -X -v ON_ERROR_STOP=1 -c "NOTIFY pgrst, 'reload schema'" \
    >"$artifacts_dir/person-day-reload.log" 2>&1
  python3 "$person_day_proof" --db-url "$database_url" \
    --output "$artifacts_dir/person-day-signed-receipt.json" \
    >"$artifacts_dir/person-day-signed-local.log" 2>&1
  test -s "$artifacts_dir/person-day-signed-receipt.json"
  python3 -m json.tool "$artifacts_dir/person-day-signed-receipt.json" >/dev/null
  test "$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))["status"])' "$artifacts_dir/person-day-signed-receipt.json")" = passed
  echo 'PASS signed Person/day correspondence and fit; disposable clone only'
fi
if [ "$person_day_arbitration_probe" = true ]; then
  if [ "$version" = 20261214024316 ]; then
    printf '\nSIGNED nominal planning: genuine GoTrue reads, exact recorded estimate, competing nominal load, governed date-only placement and own-plan exclusion, independent-Person denial; no reservation or production release.\n' >> "$artifacts_dir/summary.md"
  else
    printf '\nSIGNED Person/day current-schema: genuine GoTrue sessions read exact active responsibility, preserve unknown duration, return known contiguous windows, enforce independent-Person isolation, and leave plan/Actual state unchanged.\n' >> "$artifacts_dir/summary.md"
  fi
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
if [ "$signed_person_push_test_probe" = true ]; then
  printf '\nSIGNED Person push diagnostic: separate genuine local GoTrue sessions, recipient isolation, exclusive claim, receipt, revoke and legacy invariance passed; no actual push sent.\n' >> "$artifacts_dir/summary.md"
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
