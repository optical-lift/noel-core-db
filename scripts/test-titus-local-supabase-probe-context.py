#!/usr/bin/env python3
"""Ensure signed Titus probes run from the active local Supabase project."""
from pathlib import Path
import re

source = Path("scripts/validate-production-schema-clone.sh").read_text(encoding="utf-8")
pattern = re.compile(
    r'\(cd "\\$project_dir";(?: RUN_SIGNED_SCHEDULE_PROBE=1)? '
    r'python3 "\\$matrix_candidate_dir/validate-titus-institution-signed-local[.]py"'
)
if len(pattern.findall(source)) != 2:
    raise SystemExit("classroom and scheduling probes must run inside the active Supabase project directory")
invocations = re.findall(
    r'python3 "\\$matrix_candidate_dir/validate-titus-institution-signed-local[.]py"',
    source,
)
if len(invocations) != 2:
    raise SystemExit("expected exactly two signed Titus probe invocations")
for invocation in invocations:
    if not re.search(r'\(cd "\\$project_dir";(?: RUN_SIGNED_SCHEDULE_PROBE=1)? '
                     r'python3 "\\$matrix_candidate_dir/validate-titus-institution-signed-local[.]py"',
                     source):
        raise SystemExit("found a Titus probe invocation without the local Supabase project context")
print("PASS both signed Titus probes resolve Supabase CLI state from the isolated local project")
