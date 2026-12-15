# Delegated Ledger Work source boundary

This is a held development audit for issue #3835. It installs no function and
changes no production database. Run `effective-source-audit.sql` on the sealed
development baseline after the installed overlays. Pin the effective bodies,
ACLs and wrapper metadata before any core extraction.

The latest authority-design comment requires an independent grant for each
exact Ledger. The personal extension shape and its overlap rules cannot be
widened. Signed enrollment must derive the current governing seat from the
native Ledger, use the existing carrier and operational anchor, and store only
the fixed six Ledger command keys. Service admission must use the existing
operational credential, lock the grant, evaluate the generic exact-Ledger
target, and then check current native root authority. A second active grant for
the same principal, carrier and Ledger is ambiguous; grants in distinct Ledgers
are independent. Peer recognition only excludes unrelated grants from legacy
negative filters and grants no positive authority.

Native entrypoints use `auth.uid()` and `auth.jwt()` and must remain signed.
`company_work_native_ledger_owner_self_v1` checks current Person/Principal,
the current active seat, exact organization participation, current governing
root for the selected Ledger, and current governing root for the organization's
unique compatibility-primary Ledger. The 20261030230921 dynamic patch adds
exact root checks to personnel discovery, direct assignment, and its allocation
trigger. The delegated service cannot call those signed functions without a
real signed session. Private actor-bound cores must preserve these checks and
the trigger's responsibility establishment provenance.

The undated native composer uses `record_ledger_work_self_api_v2`, accepts the
intake, then uses `work_focus_owner_reassign_direct_self_api_v1` for the active
allocation. The dated peer path uses
`connected_ledger_direct_assign_self_api_v1`. Both preserve one original
`atlas.work_items` ID; reassignment changes `atlas.work_allocations` history.
The delegated writer must preserve the native stable source action, reject a
retry with conflicting payload, and require the current allocation ID on
reassignment. Null execution date must remain null.

This directory is held source for review. It is deliberately outside numbered
migrations. No protected validation, hosted database install, Atlas deployment,
or connector update belongs to this development slice.

## Local source audit, 2026-12-15

The reviewed sealed baseline (manifest SHA-256
`c523dadc4cd1b6620e01d774ce0c1d5b56659d1553b9243139045a244c210970`)
was restored to an isolated local PostgreSQL 17 Supabase instance. The native
planning overlay, exact reviewed SK101 source restoration, operational anchor,
Household/Course extension, and installed personal assignment overlay applied
in order. The read-only catalog query found all 21 named functions present.
Selected effective `prosrc` MD5 values:

| Function | MD5 |
| --- | --- |
| `capability_root_authority_context_self_v1` | `7f1b64ecd0ba3c2c55622f1b52b4c42f` |
| `connected_ledger_person_choices_self_api_v1` | `3f1832e7a46348ca94788fbfec7dd031` |
| `create_contextual_ledger_work_self_api_v1` | `ab2ccf0657275a26c1751a73eb8435f7` |
| `company_work_accountability_native_ledger_self_api_v1` | `b5b1167703b6168af0c9b5126e494de1` |
| `work_focus_owner_reassign_direct_self_api_v1` | `a7bc5d132c73adc927bb09bedbfb8b8f` |
| `guard_work_allocation_responsibility_establishment_v2` | `411b87c710cee0e49ddbae84bf95e3f2` |
| `operational_connection_actor_service_v1` | `5923ad3315663cf201968b2365682e04` |

These are source-custody observations, not operation acceptance. In particular,
the effective allocation trigger hash differs from earlier source-only snapshots;
any actor-bound extraction must use this installed definition and prove wrapper
metadata/ACL parity.

## Local acceptance

All 13 held SQL files compiled in order on a clean restored clone with the
native planning, operational, Household/Course, and personal assignment
overlays. The clone used genuinely signed fictional GoTrue sessions for four
distinct actors. `local-acceptance.py` passed the six service RPCs and Atlas's
real HTTP command handler. Its checks covered exact-Ledger discovery, Person
eligibility, original Work creation and idempotency, optional execution date,
recipient-side native visibility, allocation compare-and-swap and history,
cross-Ledger denial, live seat and root revocation, grant and credential
revocation, and actor-spoofed packet rejection. No personal Task was created.

The local HTTP test uses a disposable fictional operational credential in the
isolated clone. It remaps only Atlas's fixed Supabase RPC origin to local REST.
It does not touch a hosted credential or production record.

The native dated direct assignment path does not support self placement, and
the native direct reassignment path only supports accepted intake originals.
The held service preserves those bounds. They need explicit review before a
numbered migration or release if a broader dated or reassignment contract is
desired.
