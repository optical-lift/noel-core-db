#!/usr/bin/env python3
"""Apply the proven clone-runner restore-only trigger sanitation to schema dumps."""
from __future__ import annotations
import re
import sys
from pathlib import Path

PATTERN = re.compile(r"^\\s*ALTER TABLE .+ (DISABLE|ENABLE) TRIGGER ALL;\\s*$")

def sanitize(source: Path, target: Path) -> tuple[int, int]:
    lines = source.read_text(encoding="utf-8").splitlines(keepends=True)
    kept = []
    disabled = enabled = 0
    for line in lines:
        match = PATTERN.match(line)
        if not match:
            kept.append(line)
        elif match.group(1) == "DISABLE":
            disabled += 1
        else:
            enabled += 1
    if disabled != enabled:
        raise ValueError(f"unbalanced restore-only trigger toggles: {disabled} disable vs {enabled} enable")
    target.write_text("".join(kept), encoding="utf-8")
    return disabled, enabled

def main() -> None:
    if len(sys.argv) != 3:
        raise SystemExit("usage: atlas-fictional-schema-sanitize.py SOURCE.sql SANITIZED.sql")
    disabled, enabled = sanitize(Path(sys.argv[1]), Path(sys.argv[2]))
    print(f"removed {disabled + enabled} restore-only trigger toggle statement(s)")

if __name__ == "__main__":
    main()
