#!/usr/bin/env python3
"""Ensure signed Titus probes run from the active local Supabase project."""
from pathlib import Path

source = Path("scripts/validate-production-schema-clone.sh").read_text(encoding="utf-8")
schedule = '(cd "$project_dir"; RUN_SIGNED_SCHEDULE_PROBE=1 python3 "$matrix_candidate_dir/validate-titus-institution-signed-local.py"'
universal_schedule = '(cd "$project_dir"; UNIVERSAL_RECURRENCE_PROOF=1 RUN_SIGNED_SCHEDULE_PROBE=1 python3 "$matrix_candidate_dir/validate-titus-institution-signed-local.py"'
classroom = '(cd "$project_dir"; python3 "$matrix_candidate_dir/validate-titus-institution-signed-local.py"'
invocation = 'python3 "$matrix_candidate_dir/validate-titus-institution-signed-local.py"'
if source.count(schedule) != 1 or source.count(universal_schedule) != 1 or source.count(classroom) != 1:
    raise SystemExit("classroom and scheduling probes must run inside the active Supabase project directory")
if source.count(invocation) != 3:
    raise SystemExit("expected exactly two signed Titus probe invocations")
print("PASS both signed Titus probes resolve Supabase CLI state from the isolated local project")
