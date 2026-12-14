"""Prepare a private local pg_dump restore stream; never edit the source snapshot."""
import re
import sys
from pathlib import Path

OWNER = "transcript_core_outbound_job_writer_v1"
SCHEMAS = {"transcript_core", "transcript_core_worker_v1"}
OWNER_SUFFIX = re.compile(r'\bOWNER TO\s+"?'+OWNER+r'"?\s*;\s*$', re.I)
TRANSFER = re.compile(r'^\s*ALTER FUNCTION\s+(?:"(transcript_core(?:_worker_v1)?)"|(transcript_core(?:_worker_v1)?))\..*\bOWNER TO\s+"?'+OWNER+r'"?\s*;\s*$', re.I)
SET_ROLE = re.compile(r'^\s*SET ROLE\s+"?'+OWNER+r'"?\s*;\s*$', re.I)

def prepare(source: str) -> str:
    seen = set()
    output = []
    for line in source.splitlines(keepends=True):
        # Only pg_dump's schema-qualified one-line function owner statements.
        # Fail closed for a new ownership shape; never grant on another schema.
        if SET_ROLE.match(line):
            raise ValueError("unexpected SET ROLE dump shape for worker owner")
        if OWNER_SUFFIX.search(line):
            match = TRANSFER.match(line)
            if not match:
                raise ValueError("unexpected worker owner transfer in schema dump")
            schema = match.group(1) or match.group(2)
            if schema not in seen:
                seen.add(schema)
                output.append(
                    "DO $worker_restore_schema_create$\n"
                    "BEGIN\n"
                    " IF session_user <> 'postgres' OR current_user <> 'postgres'\n"
                    f" OR NOT EXISTS (SELECT 1 FROM pg_namespace WHERE nspname='{schema}' AND nspowner='postgres'::regrole)\n"
                    f" OR has_schema_privilege('{OWNER}','{schema}','CREATE')\n"
                    " THEN RAISE EXCEPTION 'Unexpected disposable worker schema ownership or CREATE privilege'; END IF;\n"
                    f" GRANT CREATE ON SCHEMA {schema} TO {OWNER};\n"
                    "END\n$worker_restore_schema_create$;\n"
                )
        output.append(line)
    if seen != SCHEMAS:
        raise ValueError("expected both installed worker-owned schema function groups")
    return "".join(output)

if __name__ == "__main__":
    source, destination = map(Path,sys.argv[1:])
    if source.resolve() == destination.resolve():
        raise SystemExit("refuse in-place source snapshot changes")
    destination.write_text(prepare(source.read_text(encoding="utf-8")),encoding="utf-8")
