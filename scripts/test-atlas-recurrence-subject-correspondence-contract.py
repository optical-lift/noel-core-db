#!/usr/bin/env python3
"""Static custody checks for the held universal recurrence correction.

Runtime semantics are exercised by the disposable PostgreSQL SQL packets next
to the candidate; this test makes sure those packets and key boundaries remain
present in ordinary source CI.
"""
from pathlib import Path
import re
import subprocess

ROOT = Path(__file__).resolve().parents[1]
BASE = ROOT / "supabase/migrations/20260925225300_atlas_universal_ledger_recurrence_v1.sql"
CANDIDATE_DIR = ROOT / "candidates/shared-atlas-ledger-recurrence-subject-correspondence-v1"
CANDIDATE = CANDIDATE_DIR / "candidate.sql"
REPRODUCTION = CANDIDATE_DIR / "reproduction.sql"
POSTCONDITIONS = CANDIDATE_DIR / "postconditions.sql"
REPRODUCTION_V2 = CANDIDATE_DIR / "reproduction_v2.sql"
POSTCONDITIONS_V2 = CANDIDATE_DIR / "postconditions_v2.sql"
SCHEDULE_CANDIDATE_DIR = ROOT / "candidates/shared-teaching-offering-occurrence-v1"
SCHEDULE_CANDIDATE = SCHEDULE_CANDIDATE_DIR / "candidate.sql"
SCHEDULE_CORRECTION = SCHEDULE_CANDIDATE_DIR / "scheduled_discovery_transaction_mode.sql"
WORKFLOW = ROOT / ".github/workflows/production-schema-clone-validation.yml"

base = BASE.read_text(encoding="utf-8")
candidate = CANDIDATE.read_text(encoding="utf-8")
reproduction = REPRODUCTION.read_text(encoding="utf-8")
post = POSTCONDITIONS.read_text(encoding="utf-8")
reproduction_v2 = REPRODUCTION_V2.read_text(encoding="utf-8")
post_v2 = POSTCONDITIONS_V2.read_text(encoding="utf-8")
workflow = WORKFLOW.read_text(encoding="utf-8")

schedule_source = subprocess.check_output([
    "git", "show", "839b36dc9dfcfb6aab47998875ceb0ba295d1bad:candidates/shared-teaching-offering-occurrence-v1/candidate.sql"
], cwd=ROOT, text=True)
assert "shared_teaching_scheduled_class_discovery_self_api_v1(" in schedule_source
discovery_start = schedule_source.index("CREATE FUNCTION public.shared_teaching_scheduled_class_discovery_self_api_v1(")
discovery_header = schedule_source[discovery_start:schedule_source.index("AS $read$", discovery_start)]
assert "LANGUAGE plpgsql STABLE SECURITY DEFINER" in discovery_header, "original schedule discovery must remain STABLE"
assert SCHEDULE_CORRECTION.read_text(encoding="utf-8") == (
    "ALTER FUNCTION public.shared_teaching_scheduled_class_discovery_self_api_v1(uuid, uuid, uuid) VOLATILE;\n"
), "transaction-mode correction must be exactly one approved statement"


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
    "when others then",
    "returned_sqlstate",
    "constraint_name",
    "occurrences_entity_id_fkey",
    "schema_name",
    "local_intel",
    "partial occurrence or calendar binding",
):
    assert fragment in reproduction_v2, f"versioned baseline SQL reproduction incomplete: {fragment}"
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
    assert fragment in post_v2, f"versioned disposable PostgreSQL acceptance matrix incomplete: {fragment}"

def fixture_constructor(source: str) -> str:
    start = source.index("create function pg_temp.recurrence_fixture_v1(")
    end = source.index("\n$$;", start) + len("\n$$;")
    return source[start:end]


def blob(path: Path) -> str:
    return subprocess.check_output(["git", "hash-object", str(path)], cwd=ROOT, text=True).strip()


# Historical proof packets remain byte-exact; v2 is the only execution path.
assert blob(REPRODUCTION) == "f8cb04cd4b42fde27347b559aec6777ad120c5e5"
assert blob(POSTCONDITIONS) == "f37480189b098a52e43533155987e34517192a29"
assert blob(SCHEDULE_CORRECTION) == "b3de1f95ff36cf3a46315ad276e90e4c71d5a445"
assert fixture_constructor(reproduction_v2) == fixture_constructor(post_v2), \
    "baseline and postcondition SQL must share the corrected native Ledger constructor"
constructor = fixture_constructor(reproduction_v2)
for fragment in (
    "v_practitioner uuid:=gen_random_uuid()",
    "'validation-recurrence-practitioner-'||v_case",
    "practitioner_person_entity_id",
    "'ready_to_activate','practitioner_onboarding'",
    "phase=fictional_practitioner_preparation",
    "phase=onboarding_preparation",
    "phase=ledger_activation",
    "phase=canonical_context_verification",
    "oc.onboarding_state='completed'",
    "oc.ready_at is not null",
    "oc.completed_at is not null",
    "context.entity_kind='ledger_context'",
    "context.stable_key='ledger_context:'||ledger_id::text",
    "context.id<>subject_id",
    "phase=recurrence_series_creation",
    "phase=recurrence_instance_creation",
):
    assert fragment in constructor, f"corrected native Ledger constructor invariant missing: {fragment}"
for fragment in (
    "PASS original invalid onboarding rejected SQLSTATE=23514 phase=ledger_activation scenario=original_requested_case",
    "phase=baseline_materialization scenario=baseline_no_local_intel",
    "PASS baseline failure SQLSTATE=23503 constraint=occurrences_entity_id_fkey relation=local_intel.occurrences phase=occurrence_insert; no partial materialization",
    "case when v_state in ('23503','23514','23505','23502','42601','42703','42P01','42883','22023','40001','40P01') then v_state else 'other' end",
):
    assert fragment in reproduction_v2, f"versioned baseline diagnostic missing: {fragment}"
for scenario in (
    "no_local_intel", "same_id_map", "different_id_map", "equal_id_unmapped",
    "ambiguous_map", "malformed_map", "dangling_map", "contradictory_map",
    "inactive_ledger", "replay_history",
):
    assert f"phase=correspondence_{scenario}" in post_v2, f"missing fixed scenario phase: {scenario}"

# Pin the released native onboarding/activation implementation unchanged.
released_guards = {
    "supabase/migrations/20260925014915_atlas_reality_ledger_core_v1.sql": "35fa966f60ba72987a167882ad7007c811306073",
    "supabase/migrations/20260925132140_atlas_reality_ledger_legacy_migration_case_v1.sql": "13969df2b0831ffb82255c925b0ac3a4cd63de2c",
    "supabase/migrations/20261023030213_shared_ledger_context_identity_binding_v1.sql": "0f8e412014f0d6f27f16e647bf44419a1399e4a0",
    "supabase/migrations/20261023143542_shared_ledger_context_atomic_activation_v1.sql": "6191b138c2acecdd394caccdef28978f1680095b",
}
for relative, expected in released_guards.items():
    assert blob(ROOT / relative) == expected, f"released activation source changed: {relative}"

for relative, expected in (
    ("candidates/shared-atlas-ledger-recurrence-subject-correspondence-v1/reproduction_v2.sql", "541874a36566e527e909ab8e0144efd5298a413f"),
    ("candidates/shared-atlas-ledger-recurrence-subject-correspondence-v1/postconditions_v2.sql", "41ed2468526c71461228a7c84ddc24e910208454"),
):
    committed = subprocess.check_output(["git", "rev-parse", f"HEAD:{relative}"], cwd=ROOT, text=True).strip()
    assert committed == expected and blob(ROOT / relative) == expected, \
        f"new proof must be committed and exact in the executing checkout: {relative}"

for fragment in (
    "shared_titus_scheduled_offering_delivery_subject_correspondence_clone_only_v1",
    "e8377482ce37cba6f27b70fa63d97bb20f5b66aa",
    "a6c87d586cd1205583ac1b430de90a0a241f1844",
    "90a7489ff0b032db091581b473b159d32e0881f9",
    "90a7489ff0b032db091581b473b159d32e0881f9",
    "b3de1f95ff36cf3a46315ad276e90e4c71d5a445",
    '"*_${migration_name}.sql"',
    "verify-exact-git-provenance.py",
    "--admitted-commit f49b576335ec8cabc2b2371f34066b080c70ad65",
    "--admitted-commit 16f9cef372fd3aad28f70a247c7331ea022167bf",
    "--validator-commit \"$validator_head\"",
    "--source-pin candidates/shared-atlas-ledger-recurrence-subject-correspondence-v1/candidate.sql=a6c87d586cd1205583ac1b430de90a0a241f1844",
    "--pin candidates/shared-atlas-ledger-recurrence-subject-correspondence-v1/reproduction.sql=f8cb04cd4b42fde27347b559aec6777ad120c5e5",
    "--pin candidates/shared-atlas-ledger-recurrence-subject-correspondence-v1/postconditions.sql=f37480189b098a52e43533155987e34517192a29",
    "--pin candidates/shared-atlas-ledger-recurrence-subject-correspondence-v1/reproduction_v2.sql=541874a36566e527e909ab8e0144efd5298a413f",
    "--pin candidates/shared-atlas-ledger-recurrence-subject-correspondence-v1/postconditions_v2.sql=41ed2468526c71461228a7c84ddc24e910208454",
):
    assert fragment in workflow, f"dependent protected package provenance missing: {fragment}"


def provenance_commands(text: str) -> list[list[str]]:
    lines = text.splitlines()
    commands = []
    for index, line in enumerate(lines):
        if "verify-exact-git-provenance.py" not in line:
            continue
        chunk = [line]
        cursor = index
        while chunk[-1].rstrip().endswith("\\") and cursor + 1 < len(lines):
            cursor += 1
            chunk.append(lines[cursor])
        commands.append(chunk)
    return commands


def check_split_admissions(text: str, source_label: str) -> None:
    commands = provenance_commands(text)
    assert len(commands) == 2, f"{source_label} must invoke both exact provenance admissions"
    old, revised = commands
    old_text, revised_text = "\n".join(old), "\n".join(revised)
    assert "--admitted-commit f49b576335ec8cabc2b2371f34066b080c70ad65" in old_text
    assert "--admitted-commit 16f9cef372fd3aad28f70a247c7331ea022167bf" in revised_text
    old_pins = re.findall(r"--pin (\S+)", old_text)
    revised_pins = re.findall(r"--pin (\S+)", revised_text)
    assert old_pins == [
        "candidates/shared-atlas-ledger-recurrence-subject-correspondence-v1/reproduction.sql=f8cb04cd4b42fde27347b559aec6777ad120c5e5",
        "candidates/shared-atlas-ledger-recurrence-subject-correspondence-v1/postconditions.sql=f37480189b098a52e43533155987e34517192a29",
    ], f"{source_label} original admission contains the wrong proof group"
    assert revised_pins == [
        "candidates/shared-atlas-ledger-recurrence-subject-correspondence-v1/reproduction_v2.sql=541874a36566e527e909ab8e0144efd5298a413f",
        "candidates/shared-atlas-ledger-recurrence-subject-correspondence-v1/postconditions_v2.sql=41ed2468526c71461228a7c84ddc24e910208454",
    ], f"{source_label} revised admission contains the wrong proof group"
    source_commit = ("--source-commit \"$recurrence_head\"" if "$recurrence_head" in old_text
                     else "--source-commit e8377482ce37cba6f27b70fa63d97bb20f5b66aa")
    validator_commit = ("--validator-commit \"$validator_head\"" if "$validator_head" in old_text
                        else "--validator-commit \"$VALIDATOR_HEAD\"")
    shared = (
        source_commit,
        validator_commit,
        "--source-pin candidates/shared-atlas-ledger-recurrence-subject-correspondence-v1/candidate.sql=a6c87d586cd1205583ac1b430de90a0a241f1844",
    )
    for fragment in shared:
        assert fragment in old_text and fragment in revised_text, \
            f"{source_label} provenance invocations diverged: {fragment}"


check_split_admissions(workflow, "protected workflow")
check_split_admissions((ROOT / "scripts/validate-production-schema-clone.sh").read_text(), "local harness")
schedule_branch = workflow.index("# Exact scheduled Offering acceptance package")
if workflow.index("cat recurrence-correction/candidates/shared-atlas-ledger-recurrence-subject-correspondence-v1/candidate.sql", schedule_branch) > workflow.index('cat "$u1/titus_account_context_candidate.sql"', schedule_branch):
    raise AssertionError("recurrence correction must precede Titus SQL in the dependent composition")

print("PASS held universal recurrence Subject correspondence and dependent Titus package source contract")

