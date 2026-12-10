#!/usr/bin/env python3
"""Static custody checks for the held universal recurrence correction.

Runtime semantics are exercised by the disposable PostgreSQL SQL packets next
to the candidate; this test makes sure those packets and key boundaries remain
present in ordinary source CI.
"""
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
BASE = ROOT / "supabase/migrations/20260925225300_atlas_universal_ledger_recurrence_v1.sql"
CANDIDATE_DIR = ROOT / "candidates/shared-atlas-ledger-recurrence-subject-correspondence-v1"
CANDIDATE = CANDIDATE_DIR / "candidate.sql"
REPRODUCTION = CANDIDATE_DIR / "reproduction.sql"
POSTCONDITIONS = CANDIDATE_DIR / "postconditions.sql"
WORKFLOW = ROOT / ".github/workflows/production-schema-clone-validation.yml"

base = BASE.read_text(encoding="utf-8")
candidate = CANDIDATE.read_text(encoding="utf-8")
reproduction = REPRODUCTION.read_text(encoding="utf-8")
post = POSTCONDITIONS.read_text(encoding="utf-8")
workflow = WORKFLOW.read_text(encoding="utf-8")


def function_body(source: str, name: str) -> str:
    start = source.index(f"create or replace function {name}(")
    end = source.index("\n$$;", start) + len("\n$$;")
    return source[start:end]


old = function_body(base, "ledger.materialize_recurrence_instance_service_v1")
new = function_body(candidate, "ledger.materialize_recurrence_instance_service_v1")
for fragment in (
    "p_recurrence_instance_id uuid",
    "returns jsonb",
    "language plpgsql security definer set search_path=''",
    "for update",
    "v_instance.expected_start_at",
    "v_instance.expected_end_at",
    "'recurrenceSeriesId',v_series.id",
    "'recurrenceInstanceId',v_instance.id",
    "ledger-recurrence:'||v_series.id::text||':'||v_instance.source_local_date::text",
    "ledger.bind_occurrence_to_calendar_service_v1(",
    "'contractVersion','ledger_recurrence_materialization_v1'",
):
    assert fragment in old and fragment in new, f"recurrence invariant missing: {fragment}"

for fragment in (
    "and l.ledger_state='active'",
    "and l.retired_at is null",
    "e.identity_state='canonical'",
    "lb.legacy_schema='local_intel'",
    "lb.legacy_table='entities'",
    "lb.disposition='maps_to'",
    "lb.new_schema='reality'",
    "lb.new_table='entities'",
    "lb.new_id=v_subject",
    "Ambiguous Local Intel correspondence",
    "Malformed Local Intel correspondence key",
    "Dangling Local Intel correspondence",
    "Contradictory Local Intel correspondence",
    "v_local_intel_entity:=null",
    "stable_key,entity_id,title,occurrence_type,start_at,end_at,status,metadata,last_verified_at",
):
    assert fragment in new, f"candidate resolver invariant missing: {fragment}"

assert "v_subject,v_series.title" not in new, "canonical Subject UUID must not flow into Local Intel FK"
assert not any(token in new.lower() for token in ("grant ", "revoke ", "create table", "alter table", "drop "))
assert "CREATE OR REPLACE FUNCTION atlas.materialize_ledger_recurrence_range_self_api_v1" not in candidate

for fragment in (
    "foreign_key_violation",
    "returned_sqlstate",
    "constraint_name",
    "occurrences_entity_id_fkey",
    "schema_name",
    "local_intel",
    "partial occurrence or calendar binding",
):
    assert fragment in reproduction, f"baseline SQL reproduction incomplete: {fragment}"
for fragment in (
    "No-Local-Intel recurrence",
    "same-id-map",
    "different-id-map",
    "equal-id-unmapped",
    "ambiguous-map",
    "dangling-map",
    "contradictory-map",
    "inactive-ledger",
    "replay-history",
    "occurrence_calendar_bindings",
    "elm_local_calendar_events_v1",
    "has_table_privilege",
    "has_function_privilege",
    "rollback;",
):
    assert fragment in post, f"disposable PostgreSQL acceptance matrix incomplete: {fragment}"

for fragment in (
    "shared_titus_scheduled_offering_delivery_subject_correspondence_clone_only_v1",
    "e8377482ce37cba6f27b70fa63d97bb20f5b66aa",
    "a6c87d586cd1205583ac1b430de90a0a241f1844",
    "d81fafd42e4165104f393226d24c3ed4825fe323",
    '"*_${migration_name}.sql"',
    "verify-exact-git-provenance.py",
    "--admitted-commit f49b576335ec8cabc2b2371f34066b080c70ad65",
    "--validator-commit \"$validator_head\"",
    "--source-pin candidates/shared-atlas-ledger-recurrence-subject-correspondence-v1/candidate.sql=a6c87d586cd1205583ac1b430de90a0a241f1844",
    "--pin candidates/shared-atlas-ledger-recurrence-subject-correspondence-v1/reproduction.sql=f8cb04cd4b42fde27347b559aec6777ad120c5e5",
    "--pin candidates/shared-atlas-ledger-recurrence-subject-correspondence-v1/postconditions.sql=f37480189b098a52e43533155987e34517192a29",
):
    assert fragment in workflow, f"dependent protected package provenance missing: {fragment}"
schedule_branch = workflow.index("# Exact scheduled Offering acceptance package")
if workflow.index("cat recurrence-correction/candidates/shared-atlas-ledger-recurrence-subject-correspondence-v1/candidate.sql", schedule_branch) > workflow.index('cat "$u1/titus_account_context_candidate.sql"', schedule_branch):
    raise AssertionError("recurrence correction must precede Titus SQL in the dependent composition")

print("PASS held universal recurrence Subject correspondence and dependent Titus package source contract")
