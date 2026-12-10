#!/usr/bin/env python3
"""Source contract for the held Person capacity lifecycle guard correction."""
from pathlib import Path

candidate = Path("candidates/atlas/atlas_personal_connected_task_creation_v1/existing_person_capacity_guards_held.sql").read_text()
witness = Path("candidates/atlas/atlas_personal_connected_task_creation_v1/validate_existing_person_capacity_lifecycle_guard_correction.py").read_text()

required_sql = (
    "atlas.require_current_auth_session_v1",
    "from auth.sessions s where s.id=v_session_id and s.user_id=p_user_id",
    "revoke all on function atlas.require_current_auth_session_v1(uuid) from public,anon,authenticated,service_role",
    "perform atlas.require_current_auth_session_v1(v_user_id)",
    "perform atlas.require_current_auth_session_v1(auth.uid())",
    "v_metadata:=coalesce(case when jsonb_typeof(p_input->'metadata')='object' then p_input->'metadata' end,'{}'::jsonb)-'sourceEvidenceId'",
    "if not isfinite(v_starts_at) or not isfinite(v_ends_at)",
    "e.scope_kind='person' and e.scope_id=v_person_id",
    "b.metadata->>'sourceEvidenceId' ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'",
    "where e.id=(b.metadata->>'sourceEvidenceId')::uuid",
    "e.scope_kind='person' and e.scope_id=v_person_id",
)
for fragment in required_sql:
    if fragment not in candidate:
        raise SystemExit("Missing held capacity guard SQL: " + fragment)

for signature in (
    'RECORD + "(jsonb)"',
    'TRANSITION + "(uuid,text,text)"',
    'LIST + "(timestamptz,timestamptz,boolean)"',
    'READ + "(uuid,date)"',
):
    if signature not in witness:
        raise SystemExit("Missing corrected runtime guard fence: " + signature)

for fragment in (
    "sourceEvidenceId",
    "foreignEvidenceInMetadata",
    "nonfiniteInterval",
    "revokedRead",
    "revokedCapacityDayRead",
    "revokedRecord",
    "revokedTransition",
    '("work_items", "work_allocations", "work_execution_plans", "work_time_contracts")',
    "Diagnostic negative tests: rollback even if the installed guard admits the request.",
    "check(before == snapshot(),",
):
    if fragment not in witness:
        raise SystemExit("Missing lifecycle correction witness: " + fragment)

workflow = Path(".github/workflows/production-schema-clone-validation.yml").read_text()
harness = Path("scripts/validate-production-schema-clone.sh").read_text()
for fragment in (
    "Atlas existing Person capacity lifecycle guard correction",
    "atlas_existing_person_capacity_lifecycle_guard_correction_clone_only_v1",
    "'candidate_sha':'badfb760b9ae3e5fb40e49dceac1cee47724f3ff'",
    "'migration_blob':'1e44eb0d715467f92f2f33470a33f910dc364560'",
    "'fixture_blob':'78a163e06573a85fbdaf7c4e62dfbd0dfe4ccd5d'",
    "'proof_blob':'006b3c5cf0cf7021c4df98ca68873447e809cd00'",
    "REQUEST_ACTOR'] != os.environ['REPO_OWNER']",
):
    if fragment not in workflow:
        raise SystemExit("Missing exact owner-only protected scope admission: " + fragment)
for fragment in (
    "existing_person_capacity_guard_correction_probe=true",
    "badfb760b9ae3e5fb40e49dceac1cee47724f3ff",
    "1e44eb0d715467f92f2f33470a33f910dc364560",
    "006b3c5cf0cf7021c4df98ca68873447e809cd00",
    "existing-person-capacity-guard-correction-trace.json",
    "validate_existing_person_capacity_lifecycle_guard_correction.py",
):
    if fragment not in harness:
        raise SystemExit("Missing exact held clone executor binding: " + fragment)

print("PASS held Person capacity metadata, finite interval, live-session source contract and rolled-back lifecycle witness.")

