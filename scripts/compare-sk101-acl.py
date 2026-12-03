#!/usr/bin/env python3
"""Compare narrow catalog snapshots offline; no DB connection or writes."""
import argparse
import json
from pathlib import Path

TARGETS = {
    'public.shared_private_atlas_carrier_admit_management_service_v1(text,text,uuid)': True,
    'public.shared_delegated_course_management_write_service_v1(text,uuid,text,uuid,uuid,integer,jsonb)': True,
    'atlas.require_private_course_management_v1(text,uuid,text,boolean)': False,
}

def load(path):
    data = json.loads(Path(path).read_text())
    if data.get('format') != 'sk101-acl-catalog-v1':
        raise ValueError(f'{path}: unexpected format')
    records = data['functions']
    found = {x['signature']: x for x in records}
    if len(records) != len(TARGETS) or set(found) != set(TARGETS):
        raise ValueError(f'{path}: unexpected, duplicated or missing signature')
    return found

def violations(r, service):
    issues = []
    if r.get('present') is not True:
        return ['function missing']
    if r.get('security_definer') is not True:
        issues.append('not SECURITY DEFINER')
    if 'search_path=pg_catalog' not in (r.get('configuration') or []):
        issues.append('search_path not pinned to pg_catalog')
    for key, expected in [('anon_execute', False), ('authenticated_execute', False), ('service_execute', service)]:
        if r.get(key) is not expected:
            issues.append(f'{key}: expected {expected}, got {r.get(key)}')
    allowed = {r.get('owner')} | ({'service_role'} if service else set())
    for a in r['acl']:
        if a['privilege'] == 'EXECUTE' and a['grantee'] not in allowed:
            issues.append(f"unexpected explicit EXECUTE: {a['grantee']} (grantor {a['grantor']})")
    return issues

def compare(source, restored):
    results = []
    for sig, service in TARGETS.items():
        s, r = source[sig], restored[sig]
        sv, rv = violations(s, service), violations(r, service)
        same = all(s.get(k) == r.get(k) for k in ('present', 'owner', 'security_definer', 'configuration', 'uses_builtin_default_acl', 'anon_execute', 'authenticated_execute', 'service_execute', 'acl'))
        if not sv and not rv and same:
            verdict = 'matches_contract_and_source'
        elif not sv and rv:
            verdict = 'clone_discrepancy_source_contract_matches'
        elif sv and rv and same:
            verdict = 'source_discrepancy_reproduced_in_clone'
        elif sv:
            verdict = 'source_discrepancy_with_different_clone_state'
        else:
            verdict = 'unexpected_clone_difference'
        results.append({'signature': sig, 'verdict': verdict, 'source_violations': sv,
                        'restored_violations': rv, 'same_function_state': same,
                        'same_function_default_acl': s.get('function_default_acl') == r.get('function_default_acl')})
    return results

def parity_action(source, restored, allow_repair):
    # Default ACLs are diagnostic metadata, not current function ACLs.
    # Every other captured field must match exactly after removing only
    # the four observed direct, non-grantable EXECUTE entries.
    changed = []
    for sig, service in TARGETS.items():
        s, r = source[sig], restored[sig]
        if violations(s, service) or s.get('owner') != 'postgres' or s.get('uses_builtin_default_acl') is not False:
            raise ValueError(f'{sig}: source ACL outside contract')
        expected_acl = [
            {'grantee': role, 'grantor': 'postgres', 'privilege': 'EXECUTE', 'grantable': False}
            for role in (['postgres', 'service_role'] if service else ['postgres'])
        ]
        if s['acl'] != expected_acl:
            raise ValueError(f'{sig}: unexpected source ACL grantor or grant option')
        before = {k: v for k, v in s.items() if k != 'function_default_acl'}
        after = {k: v for k, v in r.items() if k != 'function_default_acl'}
        if before == after:
            continue
        extras = [
            {'grantee': role, 'grantor': 'postgres', 'privilege': 'EXECUTE', 'grantable': False}
            for role in ('anon', 'authenticated')
        ]
        if not allow_repair or not service or not all(after.get(role + '_execute') is True for role in ('anon', 'authenticated')):
            raise ValueError(f'{sig}: unexpected restored ACL difference')
        try:
            after['acl'] = list(after['acl'])
            for entry in extras:
                after['acl'].remove(entry)
        except ValueError as exc:
            raise ValueError(f'{sig}: missing exact direct restore grants') from exc
        after.update(anon_execute=False, authenticated_execute=False)
        if after != before:
            raise ValueError(f'{sig}: restored state exceeds the repair envelope')
        changed.append(sig)
    if changed and set(changed) != {sig for sig, service in TARGETS.items() if service}:
        raise ValueError('unexpected partial drift across public RPCs')
    return 'repair' if changed else 'match'


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('source')
    p.add_argument('restored')
    p.add_argument("--gate", choices=("before", "after"))
    args = p.parse_args()
    if args.gate:
        print(parity_action(load(args.source), load(args.restored), args.gate == "before"))
        return
    print(json.dumps(compare(load(args.source), load(args.restored)), indent=2))

if __name__ == '__main__':
    main()
