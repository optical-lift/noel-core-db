#!/usr/bin/env python3
"""Fixed eight-function source/clone ACL parity gate; no DB access or writes."""
import argparse
import json
import re
from pathlib import Path

BASENAMES = (
    "personal_connected_task_choices_self_api_v1()",
    "create_connected_personal_task_self_api_v1(text,date,uuid,uuid)",
    "create_self_ledger_task_self_api_v1(uuid,text,date,uuid)",
    "create_contextual_ledger_work_self_api_v1(uuid,uuid,uuid,text,uuid,date,boolean,uuid)",
)
TARGETS = {schema + "." + name for schema in ("atlas", "public") for name in BASENAMES}
PUBLIC = {sig for sig in TARGETS if sig.startswith("public.")}
FIELDS = {"signature", "present", "owner", "security_definer", "configuration",
          "body_md5", "anon_execute", "authenticated_execute", "service_execute",
          "acl", "function_default_acl"}


def load(path, scope):
    obj = json.loads(Path(path).read_text())
    if obj.get("scope") != scope:
        raise ValueError("Unexpected catalog scope")
    rows = obj["functions"]
    records = {row["signature"]: row for row in rows}
    if len(rows) != len(TARGETS) or set(records) != TARGETS:
        raise ValueError("Missing, duplicated or unexpected function signature")
    if any(set(row) != FIELDS for row in rows):
        raise ValueError("Unexpected catalog shape")
    return records


def acl(role):
    return {"grantee": role, "grantor": "postgres", "grantable": False, "privilege": "EXECUTE"}


def comparable(record):
    # Default ACLs are diagnostic context, not the existing function ACL.
    return {key: value for key, value in record.items() if key != "function_default_acl"}


def gate(source, restored, allow_repair):
    changed = set()
    for sig in sorted(TARGETS):
        s, r = source[sig], restored[sig]
        if (s["present"] is not True or s["owner"] != "postgres"
                or s["security_definer"] is not sig.startswith("atlas.")
                or s["configuration"] != ['search_path=""']
                or not re.fullmatch(r"[0-9a-f]{32}", s["body_md5"] or "")
                or s["anon_execute"] is not False or s["service_execute"] is not False
                or s["authenticated_execute"] is not True
                or s["acl"] != [acl("authenticated"), acl("postgres")]):
            raise ValueError(f"{sig}: live source is outside original ACL/security contract; refuse parity")
        before, after = comparable(s), comparable(r)
        if before == after:
            continue
        if (not allow_repair or sig not in PUBLIC
                or after["acl"] != [acl(role) for role in ("anon", "authenticated", "postgres", "service_role")]
                or after["anon_execute"] is not True or after["service_execute"] is not True):
            raise ValueError(f"{sig}: unexpected clone delta")
        after.update(acl=[acl("authenticated"), acl("postgres")],
                     anon_execute=False, service_execute=False)
        if after != before:
            raise ValueError(f"{sig}: clone differs beyond the exact two restore grants")
        changed.add(sig)
    if changed and changed != PUBLIC:
        raise ValueError("Unexpected partial delta across four public composer wrappers")
    return "repair" if changed else "match"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source")
    parser.add_argument("restored")
    parser.add_argument("--gate", choices=("before", "after"), required=True)
    args = parser.parse_args()
    print(gate(load(args.source, "ordinary-work-source-catalog-v1"),
               load(args.restored, "disposable-clone-only"), args.gate == "before"))


if __name__ == "__main__":
    main()
