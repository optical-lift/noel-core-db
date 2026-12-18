#!/usr/bin/env python3
"""Reconcile only extra default REST EXECUTE grants on two installed Radio relay
functions in a disposable clone. Never invoke this output against production."""
import copy
import json
import re
import sys
from pathlib import Path

TARGETS = (
    "public.titus_radio_shared_listener_page_api_v1(uuid)",
    "public.titus_radio_shared_listener_asset_api_v1(uuid,uuid,uuid)",
)
DENIED = ("anon", "authenticated")
ROLES = DENIED + ("service_role",)

def require(ok, label):
    if not ok:
        raise ValueError(label)

def acl(role):
    return (role, "postgres", "EXECUTE", False)

EXPECTED = {acl("postgres"), acl("service_role")}
ALLOWED_EXTRAS = {acl(role) for role in DENIED}

def validate(data):
    require(set(data) == set(TARGETS), "exact Radio relay function set required")
    for name, row in data.items():
        require(row["owner"] == "postgres" and row["security_definer"] is True
                and isinstance(row["body_hash"], str)
                and re.fullmatch("[0-9a-f]{32}", row["body_hash"]),
                "unexpected owner or definition: " + name)
        entries = set(map(tuple, row["acl"]))
        require(len(entries) == len(row["acl"]), "duplicate ACL entry: " + name)
        require(EXPECTED <= entries <= EXPECTED | ALLOWED_EXTRAS,
                "unrecognized/missing relay ACL: " + name)
        for role in ROLES:
            require(row[role + "_execute"] is (acl(role) in entries),
                    "inherited/unexpected execute: " + name + " " + role)

def compare(source, clone, stage):
    require(stage in ("before", "parity"), "invalid relay comparison stage")
    validate(source)
    validate(clone)
    commands = []
    for name in TARGETS:
        original, restored = source[name], clone[name]
        require(set(map(tuple, original["acl"])) == EXPECTED, "source relay ACL not exact: " + name)
        require(original["body_hash"] == restored["body_hash"], "restored relay definition differs: " + name)
        extras = set(map(tuple, restored["acl"])) - EXPECTED
        if stage == "parity":
            require(not extras and original == restored, "relay parity differs: " + name)
        for role in DENIED:
            if acl(role) in extras:
                commands.append(f"REVOKE EXECUTE ON FUNCTION {name} FROM {role};")
    return commands

def self_test():
    source = {name: {"owner": "postgres", "security_definer": True,
                    "body_hash": "a"*32, "acl": [list(acl("postgres")), list(acl("service_role"))],
                    "anon_execute": False, "authenticated_execute": False, "service_role_execute": True}
              for name in TARGETS}
    require(compare(source, source, "parity") == [], "exact parity")
    restored = copy.deepcopy(source)
    for role in DENIED:
        restored[TARGETS[0]]["acl"].append(list(acl(role)))
        restored[TARGETS[0]][role+"_execute"] = True
    require(compare(source, restored, "before") == [
        f"REVOKE EXECUTE ON FUNCTION {TARGETS[0]} FROM {role};" for role in DENIED], "bounded revocations")
    def rejects(a,b,stage):
        try:
            compare(a,b,stage)
        except ValueError:
            return
        raise AssertionError("unexpected acceptance")
    rejects(source,restored,"parity")
    rejects(restored,restored,"before")
    for mutate in (
        lambda r:r["acl"].append(["PUBLIC","postgres","EXECUTE",False]),
        lambda r:r["acl"].append(["anon","postgres","EXECUTE",True]),
        lambda r:r.update(body_hash="b"*32),
        lambda r:r.update(anon_execute=True),
        lambda r:r.update(service_role_execute=False),
        lambda r:r.update(owner="other"),
        lambda r:r.update(security_definer=False),
        lambda r:r["acl"].remove(list(acl("service_role"))),
    ):
        bad=copy.deepcopy(source)
        mutate(bad[TARGETS[0]])
        rejects(source,bad,"before")
    print("PASS Radio relay source/restore parity: exact + confined repair + 10 negative cases")

if __name__ == "__main__":
    if sys.argv[1:] == ["--self-test"]:
        self_test()
    else:
        source, clone, stage = sys.argv[1:]
        commands = compare(json.loads(Path(source).read_text()), json.loads(Path(clone).read_text()), stage)
        print("BEGIN;\n" + "\n".join(commands) + "\nCOMMIT;" if commands else "-- exact Radio relay ACL parity; no repair")
