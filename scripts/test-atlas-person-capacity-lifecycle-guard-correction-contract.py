#!/usr/bin/env python3
"""Source contract for the held Person capacity lifecycle guard correction."""
from pathlib import Path

candidate = Path("candidates/atlas/atlas_personal_connected_task_creation_v1/existing_person_capacity_guards_held.sql").read_text()
witness = Path("candidates/atlas/atlas_personal_connected_task_creation_v1/validate_existing_person_capacity_lifecycle_guard_correction.py").read_text()

required_sql = (
    "atlas.require_current_auth_session_v1",
    "to_regprocedure('atlas.principal_capacity_day_calculation_internal_v1(uuid,date)') is not null",
    "execute 'select atlas.principal_capacity_day_calculation_internal_v1($1,$2)'",
    "from auth.sessions s where s.id=v_session_id and s.user_id=p_user_id",
    "revoke all on function atlas.require_current_auth_session_v1(uuid) from public,anon,authenticated,service_role",
    "perform atlas.require_current_auth_session_v1(v_user_id)",
    "perform atlas.require_current_auth_session_v1(auth.uid())",
    "v_metadata:=coalesce(case when jsonb_typeof(p_input->'metadata')='object' then p_input->'metadata' end,'{}'::jsonb)-'sourceEvidenceId'",
    "if not isfinite(v_starts_at) or not isfinite(v_ends_at)",
    "e.scope_kind='person' and e.scope_id=v_person_id",
    "b.metadata->>'sourceEvidenceId' ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'",
    "when b.metadata->>'sourceEvidenceId' ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' then (",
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
    "--expect-extracted",
    "trace_extracted = has_extracted",
    "foreignEvidenceInMetadata",
    "malformedSourceEvidenceMetadata",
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

print("PASS held Person capacity metadata, finite interval, live-session source contract and rolled-back lifecycle witness.")

