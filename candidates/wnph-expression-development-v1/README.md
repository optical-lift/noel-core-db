# WNPH Expression Development v1 candidate

This candidate adds private, versioned Expression Development custody in the existing `wnph` schema. It keeps developing manuscript blocks outside `publication_expression_blocks`, source verification, semantic source claims, render snapshots, and releases. It does not contain owner manuscript or Noel research data.

The kernel reuses existing Work, Expression, Recovery Case, source package/block/asset, media, and release records. Separate Works remain separate unless an explicit composition event includes a member Expression. New records are append-only and are written as atomic, revisioned operations with exact replay detection, workspace-row serialization, and stale-revision rejection. All new tables have RLS enabled and no application-role table grants; private RPC execution stays service-role-only. The candidate does not grant application roles `wnph` or `wnph_api` schema access.

## Public publication boundary

The five mutable publication/render input views are revoked from `PUBLIC`, `anon`, and `authenticated`, as is the mutable snapshot RPC. The two selected-raster quality views were already service-role-only and remain so. Service-role rendering and release writers remain available. The chapter-scoped public title, chapter, and library readers use one internal resolver that selects exactly one current release, rejects withdrawn or ambiguous identity, verifies its frozen payload SHA-256, and checks its Expression-to-Work identity. The complete-payload `wnph_publication_release_v1` remains service-role-only as established by the chapter-scope migration. A later editorial change therefore remains private until a new release is separately authorized.

This candidate does not change the existing schema/table grants on the 13 disabled-RLS WNPH tables and does not add an RLS retrofit solely to clear the advisory.

## Development and continuation

- Workspace and operation replays preserve exact identity; conflicting recovery-case/language or operation requests, missing/NULL expected revisions, and stale revisions are rejected. Failed event batches roll back atomically.
- Manuscript records require an explicit provenance category (`verbatim_recovered`, `recovered_summary`, `newly_reconstructed`, or `owner_provided`) and an epistemic state. Source references must resolve or carry a nonempty named locator; verbatim-recovered blocks require a source reference.
- Continuation packet v2 retrieves manuscript blocks, supporting history, and reconsideration work with independent stable cursors. Applicable global/development-mode profiles, adopted methodologies, Expression/passage profiles, and global editorial constraints are included on every page. Packet fields make incomplete and final pages explicit without calling a last page a complete assembled context, and require every page to use the same workspace revision; empty selected context differs from a manuscript that is absent.
- Cross-domain Noel packet references remain unverified locators until an existing governed bridge resolves them. A key/version/hash string alone never proves that a frozen packet exists.
- Owner-approved artwork binds to an exact owner decision and asset key/version/hash plus its private URI; historical art binds to the exact source asset identity.
- Reconsideration events preserve completion history and allow the queue to reopen when the dependent target changes.

## Validation boundary

This is still an unreleased candidate. The synthetic postconditions cover replay conflict, NULL/stale revisions, rollback, workspace identity/replay, duplicate-dependency rejection and operation lock ordering, context and paginated-history completeness, provenance/source-reference validation, exact visual approval, research-reference non-verification, reconsideration completion/reopening across a revised target, and chapter-scoped title/chapter/library reads against frozen releases. They exercise the real Wish Fairy reader paths around a rollback-only synthetic media placement, as well as synthetic private revisions, a non-admitted block, an unreleased private visual reference, unreleased Expressions, separately authorized successors, withdrawals, ambiguity, digest mismatch, Work/Expression identity mismatch, and client privilege boundaries. The fixture creates no synthetic Recovery Decision or source package; its previous direct inserts violated installed recovery guards and were removed. They are source-only test coverage and have **not** been compiled or executed. The lock ordering makes concurrent operations serialize and then replay or fail stale/conflicting checks; true concurrent-session behavior still needs runtime validation.

The current Database Custody CI establishes source/membrane custody only. It is not runtime acceptance. After owner review and source admission, canonical migration generation and the protected production-schema clone validator are separate governed operations. Production migration release is a third, separately authorized step. No production DDL or permission change is performed by this candidate branch.
