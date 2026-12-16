#!/usr/bin/env python3
"""Restore only proved extra default REST grants on the exact installed Titus operation surface, locally."""
import json,sys
from pathlib import Path

CORE='atlas.private_course_create_operation_core_v1(uuid,uuid,uuid,text)'
SERVICE='public.shared_atlas_private_course_create_service_v1(text,uuid,text)'
HUMAN='public.shared_teaching_course_create_self_api_v1(uuid,text)'
PILOT='titus.require_authoring_access_v1()'
ROLES=('anon','authenticated','service_role')
CALLBACK_ROLE='transcript_core_private_callback_executor_v1'
AUTH_ONLY=(
    "public.titus_authoring_access_self_api_v1()",
    "public.shared_private_atlas_carrier_enroll_self_api_v1(uuid,timestamp with time zone)",
    "public.shared_private_atlas_carrier_enroll_working_self_api_v1(uuid,timestamp with time zone)",
    "public.shared_private_atlas_carrier_enroll_standing_self_api_v1(uuid)",
    "public.shared_private_atlas_carrier_enroll_management_self_api_v1(uuid,text,timestamp with time zone)",
    "public.titus_radio_accept_subscription_self_api_v1(uuid,uuid)",
    "public.titus_radio_admit_completed_production_self_api_v1(uuid)",
    "public.titus_radio_authorize_playback_self_api_v1(uuid)",
    "public.titus_radio_authorize_written_read_self_api_v1(uuid)",
    "public.titus_radio_bind_completed_production_self_api_v1(uuid,uuid,uuid,uuid,uuid)",
    "public.titus_radio_bind_transcript_source_self_api_v1(uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid)",
    "public.titus_radio_cancel_subscription_offer_self_api_v1(uuid,uuid)",
    "public.titus_radio_catalog_self_api_v1(uuid)",
    "public.titus_radio_completed_intake_slot_self_api_v1(uuid,uuid)",
    "public.titus_radio_completed_intake_storage_allowed_self_v1(text,text)",
    "public.titus_radio_completed_intake_verification_snapshot_self_api_v1(uuid,uuid)",
    "public.titus_radio_completed_intake_verified_self_api_v1(uuid)",
    "public.titus_radio_completed_preview_asset_self_api_v1(uuid,uuid)",
    "public.titus_radio_completed_publication_asset_self_api_v1(uuid,uuid)",
    "public.titus_radio_completed_publication_members_self_api_v1(uuid)",
    "public.titus_radio_completed_publication_storage_read_self_v1(text,text)",
    "public.titus_radio_distribution_rights_self_api_v1(text,uuid,uuid,uuid,uuid,uuid,text,text,text[],timestamp with time zone,timestamp with time zone,uuid,text,uuid)",
    "public.titus_radio_end_subscription_self_api_v1(uuid,uuid)",
    "public.titus_radio_establish_self_api_v1(uuid,uuid,text,uuid)",
    "public.titus_radio_listening_cursor_self_api_v1(uuid,numeric)",
    "public.titus_radio_offer_subscription_self_api_v1(uuid,uuid,uuid,uuid,uuid,uuid)",
    "public.titus_radio_operator_workspace_self_api_v1(uuid)",
    "public.titus_radio_prepare_completed_intake_self_api_v1(uuid,uuid,text,jsonb)",
    "public.titus_radio_private_artifact_storage_access_self_v1(text,text)",
    "public.titus_radio_publication_workspace_self_api_v1(uuid)",
    "public.titus_radio_publish_edition_self_api_v1(uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid)",
    "public.titus_radio_read_completed_intake_self_api_v1(uuid)",
    "public.titus_radio_stage_edition_self_api_v1(uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid)",
    "public.titus_radio_subscribed_stations_self_api_v1()",
    "public.titus_radio_subscription_inbox_self_api_v1()",
)
DUAL=(
    "public.shared_teaching_private_study_invite_self_api_v1(uuid,uuid,uuid,timestamp with time zone)",
    "public.shared_teaching_private_study_respond_self_api_v1(uuid,uuid,text)",
)
INTERNAL_DEFINER=(
    "atlas.require_private_course_author_self_v1(uuid,boolean)",
    "titus.radio_publication_entitled_self_v1(uuid,text)",
)
INTERNAL_INVOKER=(
    "titus.require_radio_completed_intake_self_v1(uuid)",
    "titus.radio_completed_intake_current_self_v1(uuid)",
    "titus.radio_completed_intake_receipt_v1(uuid)",
    "titus.radio_completed_publication_members_self_v1(uuid)",
)
CALLBACK=(
    "transcript_core_callback_v1.private_verify_completed_intake_asset_v1(uuid,uuid,uuid,text,text,bigint)",
    "transcript_core_callback_v1.private_verify_completed_media_structure_v1(uuid,jsonb)",
)
MUTATED_EXTRA=(
    "public.titus_authoring_access_self_api_v1()",
    "public.shared_private_atlas_carrier_enroll_self_api_v1(uuid,timestamp with time zone)",
    "public.shared_private_atlas_carrier_enroll_working_self_api_v1(uuid,timestamp with time zone)",
    "public.shared_private_atlas_carrier_enroll_standing_self_api_v1(uuid)",
    "public.shared_private_atlas_carrier_enroll_management_self_api_v1(uuid,text,timestamp with time zone)",
    "atlas.require_private_course_author_self_v1(uuid,boolean)",
    "titus.radio_publication_entitled_self_v1(uuid,text)",
    "titus.require_radio_completed_intake_self_v1(uuid)",
    "titus.radio_completed_intake_current_self_v1(uuid)",
    "titus.radio_completed_intake_receipt_v1(uuid)",
    "titus.radio_completed_publication_members_self_v1(uuid)",
    "public.titus_radio_accept_subscription_self_api_v1(uuid,uuid)",
    "public.titus_radio_bind_completed_production_self_api_v1(uuid,uuid,uuid,uuid,uuid)",
    "public.titus_radio_cancel_subscription_offer_self_api_v1(uuid,uuid)",
    "public.titus_radio_catalog_self_api_v1(uuid)",
    "public.titus_radio_offer_subscription_self_api_v1(uuid,uuid,uuid,uuid,uuid,uuid)",
    "public.titus_radio_prepare_completed_intake_self_api_v1(uuid,uuid,text,jsonb)",
    "public.titus_radio_publication_workspace_self_api_v1(uuid)",
    "public.titus_radio_publish_edition_self_api_v1(uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid)",
    "public.titus_radio_stage_edition_self_api_v1(uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid)",
    "public.titus_radio_subscribed_stations_self_api_v1()",
    "public.titus_radio_subscription_inbox_self_api_v1()",
)
EXPECTED={CORE:set(),SERVICE:{'service_role'},HUMAN:{'authenticated'},PILOT:set()}
EXPECTED.update({n:{'authenticated'} for n in AUTH_ONLY})
EXPECTED.update({n:{'authenticated','service_role'} for n in DUAL})
EXPECTED.update({n:set() for n in INTERNAL_DEFINER+INTERNAL_INVOKER})
EXPECTED.update({n:{CALLBACK_ROLE} for n in CALLBACK})
PUBLIC_REPAIR=frozenset((HUMAN,SERVICE)+AUTH_ONLY+DUAL)
INVOKER=frozenset((CORE,)+INTERNAL_INVOKER)
# Fixed exact list of existing functions whose bodies may be replaced by the candidate.
MUTATED=frozenset((CORE,SERVICE,HUMAN)+MUTATED_EXTRA)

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
        require(row['owner']=='postgres' and row['security_definer']==(name not in INVOKER)
                and isinstance(row['body_hash'],str) and len(row['body_hash'])==32,
                f'unexpected owner, security mode or missing function: {name}')
        for role in ROLES:
            require(isinstance(row[role+'_execute'],bool),f'missing privilege evidence: {name} {role}')
        require(row['callback_executor_execute']==(name in CALLBACK),f'callback executor effective privilege differs: {name}')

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
        for name in EXPECTED.keys()-MUTATED:
            require(source[name]['body_hash']==local[name]['body_hash'],'untouched installed function changed: '+name)
        return []
    commands=[]
    for name,row in local.items():
        require(row['body_hash']==source[name]['body_hash'],'restored function body differs: '+name)
        expected=expected_acl(name)
        current=entries(row)
        extra=current-expected
        require(not (expected-current),'restored ACL missing expected grant: '+name)
        allowed={acl(r) for r in ROLES if r not in EXPECTED[name]} if name in PUBLIC_REPAIR else set()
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
