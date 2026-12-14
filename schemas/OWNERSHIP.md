# Shared Supabase Schema Ownership

Physical project: `noel-core`

This repository owns the executable migration history for the physical Supabase project after the inherited-history fence defined in `custody/production-baseline-v1.json`. Product schemas remain logically separate even though they share one project.

## Current schema owners

| Schema | Logical owner | Purpose |
| --- | --- | --- |
| `core` | Noel | canonical textual/manuscript evidence engine and related research infrastructure |
| `mark` | Noel | private culture-agnostic physical mark evidence custody: source objects, surfaces, captures, regions, components, topology/junctions, anonymous sequence position and source-truth freeze state |
| `titus` | Titus | person-specific teacher/worldview recovery, curriculum, canon-adjudication bridges, formation state, learner response, transfer proof, matured articulation, and governed formation projections; reusable Song/Noel truth remains referenced rather than copied |
| `atlas` | Atlas | universal Principal/Person/Ledger/Subject/Need/Work/Actual operational management system; [P0 prelaunch legacy-table deletion](https://github.com/optical-lift/atlas/issues/532) |

**Atlas-specific owner launch gate (November 16, 2026):** All identified **legacy Atlas operational tables** and competing execution/Task/recurrence stores must be physically retired before unrestricted Atlas public/outsider launch, not retained as temporary-to-permanent adapters. Noel owns their separately reviewed/approved `atlas_` `DROP ... RESTRICT` migration and live no-loss/denial verification. Valid canonical Atlas tables survive on source/function merit, even if pre-fence; this directive does not target other products or Auth, rewrite frozen migration history, erase actual evidence or authorize direct production DDL. See [Atlas launch P0 #532](https://github.com/optical-lift/atlas/issues/532) and [read-only structural census and disposition](https://github.com/optical-lift/atlas/blob/main/docs/integration/ATLAS_PRELAUNCH_LEGACY_TABLE_RETIREMENT_20261116.md).
| `local_intel` | Shared Intelligence | canonical external-world entities, public-source contacts and relationships, identity evidence, discovery, resolution, enrichment, and contextual relevance without contextual identity ownership |
| `wnph` | Write Now Publishing House | private canonical publication custody, creator/corpus/work/recovery/publication state |
| `wnph_api` | Write Now Publishing House | deliberately exposed views/RPCs for application access; closed until individual surfaces are explicitly granted |
| `reporting` | Reporting | private source-custodied newsroom memory for sources, passages, entities, claims, events, money, actions, votes, quotes and continuing story topics |
| `neim` | Neim (owner-adopted scope; installation pending governed release) | private per-Person musical preferences, revision-pinned practice records and independent revocable self-access grants; no raw audio or MIDI event custody |
| `public` | legacy/shared compatibility | older project surfaces requiring explicit adjudication before reuse |

`titus` is an inherited schema whose post-fence logical ownership is explicitly adjudicated by `architecture/TITUS_FORMATION_CUSTODY_V1.md`. Existing pre-fence/public-course objects remain inherited history and are not retroactively rewritten. New Formation Workspace objects in `titus` are private by default, preserve person-specific formation custody, and may reference reusable Noel/Song truth only through explicit governed relations. The Titus application repository does not become a competing migration authority for this schema.

`mark` is Noel-owned physical evidence custody, introduced post-cutover by `core_mark_physical_evidence_kernel_v1`. It is deliberately more general than `core.manuscript_registry`: a sign-bearing object may be a manuscript leaf, tablet, bone, seal, textile, tally, diagram or another durable physical carrier without requiring a language, Unicode identity, canonical passage, or inherited character boundary. `mark` is private by default; `public`, `anon`, `authenticated`, and `service_role` receive no direct schema access in v1. Analytical engines may reference frozen `mark` evidence through explicit cross-schema contracts, but their predictions and interpretations never mutate physical source truth.

`local_intel` is Shared Intelligence custody. Its external-world entity graph is shared infrastructure rather than an Atlas tenant directory: a real-world person, organization/business, place, or other supported referent is represented canonically and may be relevant to many product or organizational contexts without being cloned for each context. Context-specific commentary, transactions, correspondence, preferences, work, and other private operational reality remain in the owning product/domain and reference Shared Intelligence only through explicit governed bridges. The inherited `local_intel.entities.local_context_id` column remains temporarily as a compatibility/discovery-origin pointer; it is not canonical identity ownership. See `architecture/SHARED_INTELLIGENCE_IDENTITY_CUSTODY.md`.

`wnph` and `wnph_api` were absent at the production cutover and were first created post-fence by `wnph_product_schema_membrane_v1`. Both schemas are owned by `postgres`; `anon`, `authenticated`, and `service_role` have no schema `USAGE` or `CREATE` privilege by default. Future application access must be granted deliberately through `wnph_api`; canonical `wnph` custody is not an application query surface.

`reporting` was established post-cutover as a private newsroom schema. The frozen cutover baseline is not rewritten to pretend Reporting existed then; current custody explicitly recognizes the `reporting` migration-owner prefix. `public`, `anon`, and `authenticated` receive no Reporting schema access in v1, and unpublished interviews, transcripts, notes or other reporter-private source material must never be committed to this public repository.

## Research-data and structural-release separation (2026-10-10)

Noel Reality Pools data already lives in private `draft.noel_reality_*` tables. A word definition, source token, proposed evidence edge, verse composition, or appended research decision is **a data transaction**, not a new `supabase_migrations` record. Private founder definitions and source interpretation never travel inside public migration SQL or tests. See `docs/NOEL_RESEARCH_OPERATIONS.md`.

Reviewed Noel machinery changes (tables, functions, indexes, permissions) use `noel_` through the dedicated release lane; Atlas uses `atlas_`, Titus `titus_`, WNPH `wnph_`, and cross-domain contracts `shared_`. These are ownership prefixes and release scopes; they do not silently reassign inherited physical schemas. An unclassified migration remains blocking and cannot acquire a product identity from a filename alone. A real shared dependency or security issue always overrides nominal lane independence.

Global live custody is monitored and enforced on canonical main/schedule/manual runs. Pull requests retain the global report without making an unrelated legacy Noel source problem a veto over Atlas/Titus application changes. Before an actual release, the target's live custody and local production-shaped schema-clone tests still apply. Private source custody requirements remain open under #1435; scoping is not an exemption. See `docs/DOMAIN_WORK_ISOLATION_V1.md` and `docs/PRIVATE_RESEARCH_SOURCE_CUSTODY.md`.

## Inherited namespaces

The production database also contains older specialized schemas such as `backup`, `draft`, `fundraising`, `instrument`, `intelligence`, `lab`, `practice`, `reader`, `registry`, `snail`, `snail_read`, and `staging`. They are inherited database history at the fence; this document does not silently reassign their semantics to a new product. Reuse, retirement, or cross-product dependency requires explicit adjudication in a post-fence migration.

`cron` and `net` are extension-managed namespaces observed at the fence and are not product ownership targets.

## Hard rules

1. One physical Supabase project has one post-fence executable migration authority: this repository.
2. Product repositories may propose database requirements and retain pre-fence migration provenance, but must not independently become authoritative post-fence migration ledgers.
3. Cross-schema dependencies must be explicit, minimal, and documented.
4. Titus person-specific teacher/worldview claims, source adjudications, formation units, learner responses, transfer attempts, and matured articulations remain Titus custody; they must not be mirrored into Noel merely to simplify a product query.
5. Reusable canon/Song/Noel truth may be referenced by Titus through governed links; a person-specific recurrence or matured articulation does not become reusable truth merely because it is persuasive or repeated.
6. Shared Intelligence canonical entities are not owned by a Local/product/organization context. Contexts may establish relevance, discovery, curation, or operational relationships to a canonical entity but must not fork that external-world identity for contextual use.
7. Private or organization-specific observations do not become universal merely because they refer to a Shared Intelligence entity; their original product/domain retains custody.
8. `wnph` must not require Noel-specific manuscript structures for ordinary publishing records.
9. Write Now may reference governed/frozen Noel evidence through stable bridges; it must not consume provisional research as publication truth.
10. Production migration history through `20260825203448` is inherited and frozen. It is not recopied here, renamed, or invalidated by the cutover.
11. The `public` schema is not a default shared namespace. New product tables belong in their owning schema.
12. `wnph` remains private canonical custody. Application roles do not receive direct schema access.
13. `wnph_api` is deny-by-default. Each future view/function and role grant requires an explicit migration.
14. A Write Now application surface may read or mutate `wnph` only through a governed `wnph_api` object or an explicitly documented server-side bridge; direct product-app coupling to canonical tables is forbidden.
15. `reporting` remains private newsroom custody. Public application access, if ever needed, must be introduced through a separately governed surface rather than direct grants to canonical Reporting tables.
16. `mark` physical source truth is downstream-immutable after freeze. Corrections create new physical records plus explicit supersession lineage; recurrence engines, recovery predictions, linguistic readings, and scholarship may reference but must never rewrite frozen observations.

## Neim private musician custody (2026-12-13 owner decision)

The owner approved independent, revocable Neim self-access for initial family/musician admission. Neim owns its private musician setup/practice records, not canonical Person identity or Atlas/Titus entitlements. The first structural candidate is [PR #3639](https://github.com/optical-lift/noel-core-db/pull/3639), classified under the existing `shared_` lane because it crosses Auth/canonical Person authorization. No new migration prefix or authority ledger is created. The schema remains closed to application roles; only explicitly reviewed self RPCs may access it through the exact verified Neim OAuth client, active session/user, unambiguous canonical binding and active Neim grant. No self-provisioned grants, no cross-account access, no recording/audio/MIDI event upload, no implied Atlas/Titus permission. Initial grant provisioning, revocation/regrant lifecycle and signed OAuth acceptance must be proven before activation. The owner decision approves the architecture, not the installation or a particular grant.

## Future splitability

Logical ownership must remain strong enough that any product schema can later move to its own physical project without untangling unrelated tables. Shared physical hosting is a cost decision, not permission to merge product semantics.
