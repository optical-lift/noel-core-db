#!/usr/bin/env python3
"""Parse only the local Supabase public endpoint and anon key from CLI env output."""
import shlex
import sys
from pathlib import Path

EXPECTED_API_URL = "http://127.0.0.1:54321"
REQUIRED = {"API_URL", "ANON_KEY"}


def read_config(path: Path) -> tuple[str, str]:
    found: dict[str, str] = {}
    for raw in path.read_text().splitlines():
        key, separator, value = raw.partition("=")
        if not separator or key not in REQUIRED:
            continue
        if key in found:
            raise ValueError(f"duplicate {key}")
        parsed = shlex.split(value, comments=False, posix=True)
        if len(parsed) != 1:
            raise ValueError(f"invalid {key}")
        found[key] = parsed[0]
    if set(found) != REQUIRED:
        raise ValueError("required local configuration is missing")
    if found["API_URL"] != EXPECTED_API_URL:
        raise ValueError("local API URL is not the expected loopback endpoint")
    if not found["ANON_KEY"]:
        raise ValueError("local anonymous key is empty")
    return found["API_URL"], found["ANON_KEY"]


def main() -> int:
    try:
        api_url, anon_key = read_config(Path(sys.argv[1]))
    except (IndexError, OSError, ValueError) as exc:
        print(f"invalid local Supabase public configuration: {exc}", file=sys.stderr)
        return 2
    print(api_url)
    print(anon_key)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
