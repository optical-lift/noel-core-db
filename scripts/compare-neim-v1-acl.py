#!/usr/bin/env python3
"""Fail-closed comparison of two exact v1 RPC ACL snapshots. No DB access."""
import argparse
import json
import re
from pathlib import Path

TARGETS = {"public.neim_musician_self_read_v1()", "public.neim_musician_self_compare_and_set_v1(uuid,jsonb)"}
EXTRA = {"PUBLIC", "anon", "service_role"}

def entry(role):
    return {"grantee": role, "grantor": "postgres", "privilege": "EXECUTE", "grantable": False}

def load(path):
    obj = json.loads(Path(path).read_text())
    assert set(obj) == {"format","functions"} and obj["format"] == "neim-v1-acl-parity", "invalid snapshot format"
    rows = obj["functions"]
    found = {r["signature"]: r for r in rows}
    assert len(rows) == len(TARGETS) and set(found) == TARGETS, "unexpected signatures"
    return found

def action(source, clone, repair):
    changes = []
    for sig in sorted(TARGETS):
        s, c = source[sig], clone[sig]
        assert s["present"] is True and s["owner"] == "postgres" and s["security_definer"] is True and s["configuration"] == ['search_path=""'], f"{sig}: invalid source function"
        assert re.fullmatch("[0-9a-f]{32}", s["body_md5"]), f"{sig}: invalid source body hash"
        assert s["anon_execute"] is False and s["authenticated_execute"] is True and s["service_execute"] is False, f"{sig}: unsafe production effective ACL"
        assert s["acl"] == [entry("authenticated"),entry("postgres")], f"{sig}: unexpected production direct ACL"
        if s == c:
            continue
        assert repair, f"{sig}: final clone differs"
        # Only extra direct non-grantable EXECUTE from the function owner is repairable.
        # No missing grants, body/owner/config differences, role drift, or unknown ACLs.
        extras = [a for a in c["acl"] if a not in s["acl"]]
        assert extras and len(extras) <= len(EXTRA) and all(a == entry(a["grantee"]) and a["grantee"] in EXTRA for a in extras), f"{sig}: unexpected restored ACL"
        assert len({a["grantee"] for a in extras}) == len(extras), f"{sig}: duplicate restored ACL"
        after = dict(c)
        after["acl"] = [a for a in c["acl"] if a not in extras]
        after["anon_execute"] = s["anon_execute"]
        after["service_execute"] = s["service_execute"]
        assert after == s, f"{sig}: restore difference exceeds exact ACL envelope"
        roles = {a["grantee"] for a in extras}
        assert c["anon_execute"] is ("PUBLIC" in roles or "anon" in roles), f"{sig}: unexplained anon effective privilege"
        assert c["service_execute"] is ("PUBLIC" in roles or "service_role" in roles), f"{sig}: unexplained service effective privilege"
        changes.append(sig)
    return "repair" if changes else "match"

def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument("source")
    p.add_argument("clone")
    p.add_argument("--gate",choices=("before","after"),required=True)
    a=p.parse_args()
    print(action(load(a.source),load(a.clone),a.gate=="before"))
if __name__=="__main__":
    main()
