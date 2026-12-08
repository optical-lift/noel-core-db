# Noel Condition-First Observatory — live nonhuman observation v1

Status: **source-only candidate; not an authorized production release**.

This candidate extends the inherited Observatory in `draft`, preserving its fixture studies while allowing a **separately admitted, revocable, observation-only** nonhuman study. It is deliberately usable for bovine and caprine subjects, later animals, plants, and nonhuman living domains without species-specific database logic.

## Governing boundaries

- Original `condition_first_observatory_*` subjects, observations, marker and operation structures remain canonical; this is not another state-change engine.
- Permanent living-subject identity is separate from study, display name, location, custody and functional designation. Scoped study subjects link to that identity.
- Retrospective records remain distinguishable from contemporaneous records; original evidence remains in private custody with an explicit locator and optional hash.
- Documented maternal, paternal and other relationships are evidence-bearing assertions, **not** automatic certifications or inferred genetics.
- Admission is limited to observation. Live intervention episodes remain denied. Historical handling can be recorded as **retrospective observation with provenance**, never as an approved operation merely because it happened.
- Existing `real_human_data_authorized = false` and `live_human_use_authorized = false` checks remain untouched. No human research permission is created.
- The existing anonymous/authenticated grants and unsecured owner-context view are closed for this Observatory before any live animal records are admitted. The live extension creates no browser or public API. Server/principal authorization for a future Atlas mobile intake requires **separate review**.
- Existing fixture-only rows remain intact; no real animal records or founder decisions appear in any file in this public repository.

## Release path

1. Owner reviews this source-only candidate and its synthetic test and postcondition files.
2. Merge **reviewed candidate only** under existing repository governance.
3. Owner submits the exact `Migration generation request: Noel noel_condition_first_living_subjects_v1` with the canonical candidate SHA and three paths.
4. Generated migration is separately reviewed and admitted; owner triggers the protected disposable production-schema clone validator.
5. After passing evidence and exact approval, release using existing protected `noel_` production machinery. Do **not** call Supabase's direct production `apply_migration` for this release.
6. Only then create private bovine/caprine study and subject records under source-verified credentials and explicit study admission. Actual owner responses and animal histories are private research data, not GitHub fixtures.

## Important scope note

This v1 **does not** implement a live intervention authorization system, reproductive eligibility certification, animal husbandry protocol, or Atlas/mobile intake. Those need independent evidence and scoped authorization. It establishes the reusable safe observation, identity, provenance and genealogy foundation they will require.
