#!/usr/bin/env python3
"""Restore only proved extra default REST grants on two existing functions, locally."""
import json,sys
from pathlib import Path

CORE='atlas.private_course_create_operation_core_v1(uuid,uuid,uuid,text)'
SERVICE='public.shared_atlas_private_course_create_service_v1(text,uuid,text)'
HUMAN='public.shared_teaching_course_create_self_api_v1(uuid,text)'
PILOT='titus.require_authoring_access_v1()'
ROLES=('anon','authenticated','service_role')
EXPECTED={CORE:set(),SERVICE:{'service_role'},HUMAN:{'authenticated'},PILOT:set()}

def require(ok,message):
    if not ok:
        raise ValueError(message)

def acl(role):
    return (role,'postgres','EXECUTE',False)

def entries(row):
    return set(map(tuple,row['acl']))

def validate_keys(data):
    require(set(data)==set(EXPECTED),'exact function set required')
    for name,row in data.items():
        require(row['owner']=='postgres' and row['security_definer']==(name!=CORE)
                and isinstance(row['body_hash'],str) and len(row['body_hash'])==32,
                f'unexpected owner, security mode or missing function: {name}')
        for role in ROLES:
            require(isinstance(row[role+'_execute'],bool),f'missing privilege evidence: {name} {role}')

def expected_acl(name):
    return {acl('postgres')} | {acl(r) for r in EXPECTED[name]}

def exact_authority(data):
    validate_keys(data)
    for name,row in data.items():
        require(entries(row)==expected_acl(name),f'exact ACL mismatch: {name}')
        for role in ROLES:
            require(row[role+'_execute']==(role in EXPECTED[name]),f'effective execute mismatch: {name} {role}')
    require(data[PILOT]['pilot_guard'] is True,'existing pilot guard missing')

def compare(source,local,stage):
    exact_authority(source)
    validate_keys(local)
    if stage=='post':
        exact_authority(local)
        require(local[HUMAN]['human_guard'] is True,'native human guard missing')
        require(local[SERVICE]['pilot_guard'] is True,'delegated pilot guard missing')
        require(source[PILOT]['body_hash']==local[PILOT]['body_hash'],'existing pilot function changed')
        return []
    commands=[]
    for name,row in local.items():
        require(row['body_hash']==source[name]['body_hash'],'restored function body differs: '+name)
        expected=expected_acl(name)
        current=entries(row)
        extra=current-expected
        require(not (expected-current),'restored ACL missing expected grant: '+name)
        allowed={acl(r) for r in ROLES if r not in EXPECTED[name]} if name in (HUMAN,SERVICE) else set()
        require(extra<=allowed,'unrecognized restored grant: '+name)
        for role in ROLES:
            require(row[role+'_execute']==(acl(role) in current),'inherited/unexpected execute: '+name+' '+role)
        if stage=='parity':
            require(not extra,'local parity still differs: '+name)
        for role in ROLES:
            if acl(role) in extra:
                commands.append(f'REVOKE EXECUTE ON FUNCTION {name} FROM {role};')
    return commands

if __name__=='__main__':
    source,local,stage= sys.argv[1:]
    require(stage in ('before','parity','post'),'invalid comparison stage')
    commands=compare(json.loads(Path(source).read_text()),json.loads(Path(local).read_text()),stage)
    if commands:
        print('BEGIN;')
        print('\n'.join(commands))
        print('COMMIT;')
    else:
        print('-- exact ACL parity; no repair')
