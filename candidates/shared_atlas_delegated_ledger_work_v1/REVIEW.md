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


## Final local admission and release composition

Principal-supplied Moonwell receipts: on the reviewed sealed baseline, isolated
`atlas-ledger-3835-acceptance` restored roles/schema and all 19 saved
overlay/held/source-fixture steps. Main signed fixture passed at Noel
`bf1933341ab34bc201c9d93affdb0d584bbb467e`, Atlas
`6d26796222fdddfd3b33f766a8c431fa04350261`; previously accepted Atlas
21/21 tests and build apply to unchanged product source. Supplemental
acceptance passed at Noel `03dd1716805b826bd791604ba9b78dab882b366d`.
Exact pinned local-only SK101 restoration repaired 11 functions and found
4 already exact; standing enrollment body MD5
`5b08df0c1e14b4c89338c2bbd2551a58`. All five active private capability
families remained available with two independent exact Ledger grants and
after one was revoked. Signed worker, authenticated and anon fabricated
transaction-context/direct allocation writes were denied. Main fixture
created no personal Task; supplemental fixture used separate fictional
private records only. No production changes.

Independent GitHub verification: database custody CI 49454805303;
Atlas source regressions 49452759594, P0 universal Work 49452759519,
production preflight 49452759687 all passed on those exact reviewed heads.
Atlas PR #791 subsequently reported a merge conflict with main; reconcile
without broadening scope, and verify the integrated result before release.

`release_candidate_held.sql` composes the thirteen exact product SQL
blobs at the supplemental accepted head in one outer transaction, removing
only constituent top-level transaction markers and adding custody comments.
Composition is newly prepared, not yet executed atomically or admitted as
a numbered migration. The audit SQL, both Python fixtures and
`sk101-seeded-identity-local-only.sql` are excluded. Never ship the local
SK101 literal restoration in a migration. Protected release fixture and
behavioral postconditions must be admitted separately before a generation
request. No hosted install, deployment, real Work or grant authorization
requested by this source-only composition.

The principal directed a proportionate release process after both local
acceptance tracks passed. Use the canonical generator with fixture_path: none
and the read-only release_postconditions.sql installation smoke. The signed
local tests are the functional acceptance; do not duplicate those tests in the
protected clone. Retain the existing protected validation and production approval.

## Ordinary release correction
Generated version 20261215040045 failed the existing universal Person authority gate because the new accountability projection copied historical membership lookups. Both new Ledger Work readers now resolve original allocation Persons through canonical Person or the exact institutional Person record only. A legacy-only allocation retains its allocation identity and has unresolved Person evidence. The signed native readers, authority, writers and other product source are unchanged. The corrected composition requires a newly generated version and ordinary protected validation. The completed local results describe the pre-correction reader; this limited change has not been locally executed. No repeat of the full local acceptance is requested.
