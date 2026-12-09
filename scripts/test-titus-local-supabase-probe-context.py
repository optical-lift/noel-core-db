#!/usr/bin/env python3
"""Ensure signed Titus probes run from the active local Supabase project."""
from pathlib import Path

source = Path("scripts/validate-production-schema-clone.sh").read_text(encoding="utf-8")
needle = '(cd "$project_dir"; python3 "$matrix_candidate_dir/validate-titus-institution-signed-local.py"'
if source.count(needle) != 2:
    raise SystemExit("both classroom and scheduling probes must use the active Supabase project directory")
if 'python3 "$matrix_candidate_dir/validate-titus-institution-signed-local.py"' in source.replace(needle, ""):
    raise SystemExit("found a Titus probe invocation without the local Supabase project context")
print("PASS both signed Titus probes resolve Supabase CLI state from the isolated local project")
