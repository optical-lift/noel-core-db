#!/usr/bin/env python3
"""Static preflight for held universal Atlas Work SQL candidates.

This is deliberately NOT a PostgreSQL compile, signed-user proof or production
migration. Run on exact draft SHA before guarded production-shaped clone.
"""
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[1]
BASE = ROOT / "candidates" / "atlas"

CANDIDATES = (
    "governed_legacy_farm_reader_disclosure_v1",
    "governed_legacy_farm_reader_disclosure_gate0_extension_v1",
    "governed_legacy_farm_reader_disclosure_gate0_context_v1",
    "governed_legacy_farm_reader_disclosure_gate0_deep_v1",
    "governed_legacy_farm_reader_disclosure_gate0_residual_v1",
    "governor_effective_subject_disclosure_review_v1",
    "universal_subject_bounded_disclosure_v1",
    "original_subject_choices_for_work_decomposition_v1",
    "universal_original_work_decomposition_v1",
    "universal_household_canonical_work_custody_v1",
    "universal_household_canonical_work_guards_v1",
    "universal_household_rhythm_explicit_decision_v1",
    "household_laundry_original_work_actual_v1",
    "household_laundry_original_work_read_v1",
    "original_subject_work_existing_direct_responsibility_v1",
)

def require(condition: bool, label: str) -> None:
    if not condition:
        raise AssertionError(label)

if not BASE.is_dir():
    print("SKIP no Atlas universal Work candidates in this branch")
    raise SystemExit(0)

texts = {}
for name in CANDIDATES:
    p = BASE / name / "candidate.sql"
    require(p.is_file(), f"missing candidate: {p}")
    s = p.read_text()
    texts[name] = s
    require(s.lstrip().startswith("BEGIN;"), f"{name}: missing transaction start")
    require(s.rstrip().endswith("COMMIT;"), f"{name}: missing transaction end")
    require(len(re.findall(r"(?m)^COMMIT;\s*$", s)) == 1,
            f"{name}: extra or absent top-level commit")
    for dollar_label in set(re.findall(r"\$[a-z][a-z0-9_]*\$", s)):
        require(s.count(dollar_label) % 2 == 0,
                f"{name}: unmatched function or DO dollar quote {dollar_label}")
    print(f"PASS transaction boundary {name}")

guard = texts["universal_household_canonical_work_guards_v1"]
actual = texts["household_laundry_original_work_actual_v1"]
read = texts["household_laundry_original_work_read_v1"]
rhythm = texts["universal_household_rhythm_explicit_decision_v1"]
custody = texts["universal_household_canonical_work_custody_v1"]
decomp = texts["universal_original_work_decomposition_v1"]
assignment = texts["original_subject_work_existing_direct_responsibility_v1"]

# An idempotent receipt can expose its original Work, Need, actual result and
# acceptance IDs. Authorization must precede ALL receipt readback paths.
writer = actual.split(
    "CREATE OR REPLACE FUNCTION atlas.record_household_laundry_wash_started_self_api_v1(", 1
)[1].split("\n$function$;", 1)[0]
who = writer.index("v_person:=atlas.household_work_actor_v1")
carrier = writer.index("Physical Work Actual requires authorized original carrier")
replay = writer.index("IF v_result IS NOT NULL THEN")
receipt = writer.index("SELECT id INTO v_result FROM atlas.care_result_events")
require(who < carrier < receipt < replay,
        "Laundry signed governor/exact carrier authority must PRECEDE all replay receipts")
require(writer.count("Physical Work Actual requires authorized original carrier") == 1,
        "exact owner/carrier access guard missing or duplicated")
require("v_work.work_state<>'open' OR v_need.state<>'open'" in writer,
        "new physical Actual must require current original Work/Need")
require("'laundryCompletelyDone',false" in writer,
        "wash-started cannot assert complete whole-Laundry state")
require("household_rhythm_explicit_decisions_v1" in writer
        and "'explicitDecisionId',v_decision.decision_id" in writer,
        "conditional satisfaction must derive from latest immutable Rhythm decision")
require("h.metadata->>'establishedByExplicitDecision'" not in writer,
        "editable metadata cannot authorize Rhythm satisfaction")
print("PASS signed original Laundry physical-Actual replay boundary")

require("AND state='open'" in read
        and "'lastCompletedWorkItemId',v_last_completed_work_id" in read,
        "current Laundry reader must separate open Need from completed original history")
require("household_rhythm_explicit_decisions_v1" in rhythm
        and "BEFORE UPDATE OR DELETE" in rhythm
        and "atlas.require_household_governor_self_v1" in rhythm,
        "Rhythm decisions must be append-only and explicitly governor-authorized")
require("household_rhythm_explicit_decisions_v1" in read,
        "Rhythm read must use original decision, not mutable cadence metadata")
print("PASS separate original Need, Work, Rhythm and physical history")

require("work_items_one_native_custody_v1" in custody
        and "guard_canonical_work_custody_immutability_v1" in custody
        and "work_allocations_exact_assignee_carrier_v1" in custody,
        "shared original Work table must keep immutable exclusive custody")
require("confirmWorkerAttestationAuthority" in decomp
        and "ordinary_company_work_worker_attestation_v1" in decomp,
        "each split Bed Work child must independently govern completion")
require("INSERT INTO atlas.work_items(" not in assignment
        and "INSERT INTO atlas.work_allocations(" in assignment
        and "INSERT INTO atlas.work_execution_plans(" in assignment,
        "assigning existing Bed Work must not create a separate task")
print("PASS single canonical Work and independently governed Bed split")
# Reject a same-Organization shortcut for either spatial Subject selection
# or decomposition. This is source shape, not signed actor proof.
for name in ("original_subject_choices_for_work_decomposition_v1",
             "universal_original_work_decomposition_v1"):
    subject_source = texts[name]
    for token in ("atlas.work_prerequisite_ledger_scope_v1(",
                  "atlas.farm_crop_ledger_custody_v1 cu",
                  "cu.ledger_id=p_ledger_id",
                  "cu.custody_state='active'",
                  "cu.ended_at IS NULL",
                  "lp.ledger_id=cu.ledger_id",
                  "lp.status='active'",
                  "lp.ended_at IS NULL",
                  "nl.ledger_state='active'",
                  "nl.retired_at IS NULL",
                  "f.organization_unit_id"):
        require(token in subject_source, f"{name}: missing exact custody check: {token}")
    require("atlas.tasks" not in subject_source,
            f"{name}: original Subject choices must not require legacy Task")
print("PASS same exact native Ledger custody in spatial Subject choice and decomposition source")
# Current-schema native Subject admission is a separate held guard correction,
# not a replay of the historical integrated CREATE TABLE bundle.
native_guard_path = BASE / "universal_original_work_decomposition_v1" / "native_subject_context_guard_held.sql"
if native_guard_path.is_file():
    guard_source = native_guard_path.read_text()
    historical = (ROOT / "supabase/migrations/20261026010327_atlas_farm_crop_custody_and_work_growing_object_link_v1.sql").read_text()
    legacy_start = "  IF NOT EXISTS (\n    SELECT 1\n    FROM atlas.work_items w\n    JOIN atlas.tasks t"
    original_guard = historical.split("CREATE FUNCTION atlas.guard_work_growing_object_context_v1()",1)[1].split("\nCREATE TRIGGER work_growing_object_context_guard_v1",1)[0]
    require(legacy_start in original_guard and legacy_start in guard_source, "legacy guard source missing")
    require(guard_source.split(legacy_start,1)[1].split("$body$;",1)[0] ==
            original_guard.split(legacy_start,1)[1].split("$body$;",1)[0],
            "legacy Task admission predicate changed")
    native_branch = guard_source.split("IF NEW.provenance->>'source'='original_work_decomposition' THEN",1)[1].split(legacy_start,1)[0]
    for token in ("work_decomposition_members", "work_decomposition_groups",
                  "d.authorized_ledger_id=v_ledger", "m.subject_id=NEW.subject_id",
                  "parent.organization_unit_id=w.organization_unit_id",
                  "company_work_native_ledger_owner_self_v1(",
                  "work_prerequisite_ledger_scope_v1(",
                  "r.established_by_person_id=d.decided_by_person_id",
                  "custody.ended_at IS NULL", "nl.retired_at IS NULL",
                  "TG_OP<>'INSERT'", "NEW.relation_kind<>'acts_on'",
                  "NEW.metadata->>'confersAccess' IS DISTINCT FROM 'false'",
                  "NEW.metadata->>'createsWork' IS DISTINCT FROM 'false'"):
        require(token in native_branch, "missing native context source boundary: " + token)
    require("atlas.tasks" not in native_branch and "atlas.work_allocations" not in native_branch,
            "native Subject context must precede assignment and not require a Task")
    require("0278360920a2d26a301ceda4591b9994" in guard_source,
            "held current-schema guard must be source pinned")
    require("GRANT " not in guard_source and "REVOKE " not in guard_source,
            "no privilege changes in native context source")
    require(decomp.index("INSERT INTO atlas.work_decomposition_members(")
            < decomp.index("INSERT INTO atlas.company_work_native_ledger_relevance(")
            < decomp.index("INSERT INTO atlas.work_item_context_links("),
            "native child/member/Ledger evidence must precede context admission")
    for token in ("'signed_original_work_decomposition_subject_v1'",
                  "'reviewedByPrincipalId',atlas.current_principal_id_v1()",
                  "'reviewedObjectKey',v_subject_stable_key",
                  "'reviewedWorkStableKey',v_child_stable_key",
                  "v_group.authorized_ledger_id IS DISTINCT FROM p_ledger_id"):
        require(token in decomp, "missing native split provenance: " + token)
    print("PASS held native Subject-before-allocation source contract; legacy predicate unchanged")
    current_schema_path = native_guard_path.with_name("current_schema_subject_functions_held.sql")
    require(current_schema_path.is_file(), "missing narrow current-schema Subject bundle")
    current_schema = current_schema_path.read_text()
    exact_functions = (
        ("owner_original_subject_choices_for_work_self_api_v1",
         texts["original_subject_choices_for_work_decomposition_v1"], "$function$;",
         "0a966d596481d1bc58bf9f63fcc1b639"),
        ("split_original_canonical_work_owner_self_api_v1",
         decomp, "$function$;", "fe2d6c24c997b3f462c6eda5fae5a2bf"),
        ("guard_work_growing_object_context_v1",
         guard_source, "$body$;", "0278360920a2d26a301ceda4591b9994"),
    )
    for name, source, end, fingerprint in exact_functions:
        marker = "CREATE OR REPLACE FUNCTION atlas." + name + "("
        exact = marker + source.split(marker, 1)[1].split(end, 1)[0] + end
        require(current_schema.count(exact) == 1,
                "current-schema bundle does not preserve exact " + name)
        require(current_schema.count(fingerprint) >= 1,
                "missing current installed source fingerprint for " + name)
    require(re.findall(r"(?m)^CREATE OR REPLACE FUNCTION atlas\.([a-z_0-9]+)\(", current_schema)
            == [x[0] for x in exact_functions],
            "current-schema package must contain exactly the three reviewed functions")
    require(not re.search(r"(?mi)^\s*(CREATE TABLE|ALTER TABLE|DROP\s|GRANT\s|REVOKE\s|CREATE TRIGGER)", current_schema),
            "current-schema function bundle must preserve tables, triggers and privileges")
    require(current_schema.startswith("BEGIN;") and current_schema.rstrip().endswith("COMMIT;"),
            "current-schema package transaction boundary")
    print("PASS three exact current-schema replacements; no historical table/ACL replay")




# All old full-farm routes must be source-guarded, not hidden only in React.
source_names = []
for name in ("governed_legacy_farm_reader_disclosure_v1",
             "governed_legacy_farm_reader_disclosure_gate0_extension_v1",
             "governed_legacy_farm_reader_disclosure_gate0_context_v1",
             "governed_legacy_farm_reader_disclosure_gate0_deep_v1",
             "governed_legacy_farm_reader_disclosure_gate0_residual_v1"):
    sql = texts[name]
    names = re.findall(r"CREATE OR REPLACE FUNCTION atlas\.([a-z_0-9]+)\(", sql)
    for found in names:
        if found != "require_governed_farm_full_disclosure_self_v1":
            require("PERFORM atlas.require_governed_farm_full_disclosure_self_v1(" in sql,
                    f"{name}: no signed native governor source check")
            source_names.append(found)
require(len(source_names) == 47 and len(set(source_names)) == 47,
        "Gate 0 must enumerate 47 unique guarded historical readers")
review = texts["governor_effective_subject_disclosure_review_v1"]
missing = [name for name in source_names if f"'{name}'" not in review]
require(not missing, f"effective disclosure review missing historical paths: {missing}")
# PostgreSQL has no built-in MAX(uuid). The page cursor must be the exact
# ordered row at p_limit, not a text cast or an unsupported UUID aggregate.
for slug, old, boundary in (
    ("universal_subject_bounded_disclosure_v1",
      "max(q.subject_id)",
      "(array_agg(q.subject_id ORDER BY q.rn) FILTER(WHERE q.rn=p_limit))[1]"),
    ("governor_effective_subject_disclosure_review_v1",
      "max(b.id)",
      "(array_agg(b.id ORDER BY b.rn) FILTER(WHERE b.rn=p_limit))[1]"),
    ("original_subject_choices_for_work_decomposition_v1",
      "max(q.id)",
      "(array_agg(q.id ORDER BY q.rn) FILTER(WHERE q.rn=p_limit))[1]"),
):
    candidate = texts[slug]
    require(old not in candidate and boundary in candidate,
            slug + ": UUID cursor must be the last visible ordered page item")
print("PASS genuine PostgreSQL UUID pagination boundary")

print("PASS 47 source-guarded legacy reader inventory")

# A guessed object ID must not reveal whether a withheld original Bed/Task
# exists. Nonexistence and lack of full disclosure have the same 42501 source
# denial; old P0002 vs 42501 would be an existence oracle.
opaque = texts["governed_legacy_farm_reader_disclosure_gate0_extension_v1"]
for function_name, missing_check in (
    ("bed_components_state_v1", "if v_bed.id is null"),
    ("real_operation_explanation_v1", "if v_transition.id is null"),
    ("weed_card_task_focus_v1", "if v_task.id is null"),
):
    source = opaque.split(
        "CREATE OR REPLACE FUNCTION atlas." + function_name + "(", 1
    )[1].split("$function$;", 1)[0]
    require(missing_check in source,
            function_name + ": missing original-ID existence handling")
    before_gate = source.split(
        "PERFORM atlas.require_governed_farm_full_disclosure_self_v1(", 1
    )[0]
    require("raise exception 'Source unavailable to this Person.'" in before_gate
            and "errcode='42501'" in before_gate
            and "errcode='P0002'" not in before_gate.lower(),
            function_name + ": original-ID existence oracle before governor gate")
print("PASS original Bed/Task opaque ID non-discovery")


# This legacy organization-wide query returns unlinked Work titles/payloads.
# A growing-object link exclusion cannot protect older Work without links.
legacy_source = (BASE / "original_subject_work_existing_direct_responsibility_v1"
                 / "guarded_native_reader_extensions.sql").read_text()
legacy_start = legacy_source.index(
    "CREATE OR REPLACE FUNCTION atlas.organization_management_company_work_planning_queue_api_v1(")
legacy_end = legacy_source.index("$function$;", legacy_start)
legacy_section = legacy_source[legacy_start:legacy_end]
governor_gate = legacy_section.find("company_work_native_ledger_owner_self_v1(")
require(governor_gate >= 0 and
        "is_compatibility_primary" in legacy_section and
        0 < governor_gate < legacy_section.lower().index("return query"),
        "Unlinked historical Company Work planning needs a pre-read native governor gate")
print("PASS unlinked legacy organization planning guarded at source")

# The signed original split-Work writer must admit a durable responsibility
# without implicitly creating a plan. The legacy dated invocation remains
# executable for existing signed regression scenarios.
direct_candidate = texts["original_subject_work_existing_direct_responsibility_v1"]
direct_source = direct_candidate[
    direct_candidate.index("CREATE OR REPLACE FUNCTION atlas.owner_direct_assign_existing_original_work_self_api_v1("):
    direct_candidate.index("REVOKE ALL ON FUNCTION atlas.owner_direct_assign_existing_original_work_self_api_v1(")]
require("IF p_service_date IS NOT NULL THEN" in direct_source and
        "'requestedServiceDate',p_service_date" in direct_source and
        "'scheduleState',CASE WHEN v_plan.id IS NULL THEN 'unscheduled'" in direct_source and
        "OR p_service_date IS NULL OR p_action_id IS NULL" not in direct_source,
        "Original Work direct assignment still requires or invents a work-on day")
print("PASS original Work direct responsibility independent from day placement")

print("PASS held SQL source-contract preflight ONLY")

# A real signed acceptance runner is staged for disposable local GoTrue/REST.
# Protect its explicitly non-production harness fixture from DDL, arbitrary
# SQL, accidental recipient identities and drift from its source.
import ast
fixture_source = BASE / "atlas_universal_original_work_integrated_v1" / "fixture.sql"
fixture_clone = ROOT / "validation/fixtures/20261026215011_atlas_universal_original_work_integrated_v1.sql"
require(fixture_source.is_file() and fixture_clone.is_file()
        and fixture_source.read_bytes() == fixture_clone.read_bytes(),
        "Clone-only fixture must be exact original synthetic source")
synthetic = fixture_source.read_text()
clean = re.sub(r"/\*.*?\*/", " ", synthetic, flags=re.S)
clean = re.sub(r"--[^\n]*", " ", clean)
clean = re.sub(r"\s+", " ", clean).strip()
forbidden = re.search(
    r"\b(create|alter|drop|truncate|grant|revoke|comment|vacuum|analyze|"
    r"reindex|cluster|refresh|copy|do|call|execute|prepare|deallocate|"
    r"listen|notify|security)\b", clean, re.I
)
require(forbidden is None,
        "Clone synthetic fixture has forbidden non-DML token")
require(all(re.match(r"^(insert\s+into|update\s+|delete\s+from|select\s+)",
                     item.strip(), re.I)
            for item in clean.split(";") if item.strip()),
        "Clone synthetic fixture must use bounded DML statements only")
require("Synthetic U-Pick Bed 3" in synthetic and
        "Synthetic withheld Bed 5" in synthetic and
        "clone-household-laundry" in synthetic and
        "insert into auth.users" in synthetic,
        "Required fictional identity, Bed and Laundry fixtures missing")
signed = ROOT / "scripts/validate-atlas-universal-original-work-signed-http.py"
require(signed.is_file(), "Missing signed local universal Work acceptance")
proof = signed.read_text()
ast.parse(proof, filename=str(signed))
require("127[.]0[.]0[.]1" in proof and "c1.sign_in" in proof
        and "production" in proof.lower(),
        "Signed acceptance must require genuine local GoTrue and reject production")
print("PASS synthetic fixture DML-only and signed local acceptance source")

# Reuse this EXISTING custody preflight for the held queue-to-Work group.
# The file is source-only; no SQL is executed against any database here.
queue_source=BASE / "atlas_legacy_queue_owner_canonical_work_cutover_v1" / "candidate.sql"
if queue_source.exists():
    import runpy
    runpy.run_path(str(ROOT / "scripts/check-atlas-legacy-queue-owner-cutover.py"),run_name="__main__")
print("PENDING full schema-clone compilation + signed Household/Anna/outsider/Event proof")
