# WNPH Expression Development v1 candidate

This candidate adds private, versioned Expression Development custody in the existing `wnph` schema. It keeps developing manuscript blocks outside `publication_expression_blocks`, source verification, semantic source claims, render snapshots, and releases. It does not contain user manuscript or Noel research data.

The candidate reuses existing Work, Expression, Recovery Case, source package/block/asset, media, and release records. It preserves same-Work source lineage and requires explicit composition membership to reference another Work. All new storage is RLS-enabled with no direct role grants; RPC execution is limited to `service_role`, matching existing server-side WNPH write boundaries. This does not grant `wnph` or `wnph_api` schema access to application roles.

## Validation boundary

This is an unreleased migration candidate. The workspace has no local PostgreSQL/Supabase CLI, so SQL execution has not been performed here. The protected production-schema clone validator must run only after the owner reviews and merges the candidate to canonical `main`, then opens the exact owner-authored validation request. The source-generation workflow is separate and requires its own owner-authored request after candidate review/merge. No production DDL is applied by this candidate or this workspace.

`postconditions.sql` uses synthetic data inside a transaction and rolls back. It contains no private manuscript text, founder research, or fixed production IDs.
