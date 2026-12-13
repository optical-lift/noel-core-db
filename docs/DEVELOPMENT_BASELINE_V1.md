# Noel development baseline v1 — held foundation

The migration-authority fence is not an executable development baseline.
This increment is not a migration, release, or permission to read production.

## Custody states

1. **Encrypted quarantine**: separately owner-approved schema-only and role-only
   acquisition, using the existing Supabase CLI 2.116.0 dump seam. No table data,
   Auth users, Storage objects or credential copies. Schema SQL may itself
   contain private literals, comments, embedded data, external connections and
   executable code. Treat it as sensitive until reviewed. The proposed workflow
   emits only age-encrypted ciphertext for short-lived transfer to an owner-
   approved recipient; never raw SQL or diagnostic logs.
2. **Reviewed development baseline**: inspect every definition, function body,
   default, policy, role setting, comment, external integration and data-bearing
   literal privately. Remove sensitive content; record each transformation and
   its behavioral effect. Do not weaken authority to make a clone work.
   The scanner is a conservative first filter, not a secret detector or SQL
   execution sandbox. Never execute raw quarantine.

Store in an owner-approved encrypted private volume outside Git, accessible only
to authorized developers. Retain versioned review records and encrypted backups
under approved custody. No plaintext in Git, chat, shared CI artifacts or
Dropbox. Never put the private age key in GitHub or chat. The recipient and
destination must be confirmed before acquisition.

## Offline review and seal

Install pglast==8.7. Decrypt and extract in a trusted offline workspace, validate
SHA256SUMS, review and prepare private copies named roles.sql and schema.sql.
Use 0700 directories and 0600 files. The scanner rejects unfamiliar statements,
meta commands, password options, data statements and obvious credential patterns.
Investigate refusals; do not bypass review.

    python scripts/noel_dev_baseline.py inspect /private/reviewed
    python scripts/noel_dev_baseline.py seal /private/reviewed /private/baselines/v1 --source-commit <acquisition-controller-commit> --acquisition-sha256 <encrypted-quarantine-sha256> --review-ref <review-record-id>

Sealing is not approval. Record the reviewed manifest SHA256 independently.
Never trust a digest supplied by a candidate alongside the bundle.

    python scripts/noel_dev_baseline.py verify /private/baselines/v1 --approved-manifest-sha256 <independently-approved-digest>

The structural scanner accepts local ALTER PUBLICATION (including Supabase Realtime membership), not CREATE or ALTER SUBSCRIPTION. Publication membership still requires private review. The separate review-inventory command writes only category/line locators to a new private file and prints counts and hashes; it does not declare any definition safe. Inspect all relevant definitions and external integrations locally, including false negatives outside the locator patterns. Do not share matched source text.

    python scripts/noel_dev_baseline.py review-inventory /private/quarantine --private-report /private/review-locators.json

## First executable restore

On an isolated host with Docker, psql, Python/pglast and the pinned Supabase CLI:

    bash scripts/noel-dev-baseline-smoke.sh /private/baselines/v1 <independently-approved-digest> /private/diagnostics

Diagnostics directory must already exist and be mode 0700. This wrapper reuses
the canonical clone harness with a scratch structural probe, checks the
canonical prerequisites and cleans up. It accepts no hosted database URL.
The first actual baseline restore remains outstanding. The standard user-schema dump excludes platform-managed Auth and Storage schemas. Inventory any canonical policies, triggers, grants and other user customizations on managed objects separately; restore only reviewed schema definitions, never their real rows. Require catalog/ACL correspondence and signed positive/negative behavior before accepting the baseline as production-shaped. A structural smoke is not a substitute for those checks. The ordinary PR workflow tests fictional sealing, rejection, PostgreSQL 17 restoration and RLS, plus the actual Supabase clone harness with a minimal fictional schema. These do not prove full-schema Supabase compatibility.

Next increment: persistent local development stack, fictional signed actor
setup and application connectivity, after successful reviewed restore.

## Separate acquisition authorization — NOT submitted

After review and admission of the narrow acquisition workflow to main, the
repository owner may open a new issue titled:

    Noel development baseline acquisition request: v1

Body, substituting the actual reviewed main commit and approved public age
recipient:

    contract: noel_development_baseline_quarantine_v1
    controller_sha: <exact-canonical-main-commit>
    production_target: zirqkouammpwxlqfbsvf
    age_recipient: <approved-age-public-recipient>

The parser requires exact owner, title, fields and main commit. Ordinary CI exercises the actual embedded parser and encrypted packaging commands with a fictional dump executable and an ephemeral test age key; no production environment or credentials are available to that test. Existing
protected environment approval still applies. Opening a new issue triggers
acquisition; edits/reopens do not. Ciphertext expires after one day.
Do not submit until recipient ownership, private storage, controller review
and protected read scope are confirmed. No release, migration generation,
credential issuance, grant or production write is authorized.

## Ordinary candidate iteration (local only)

After private review, explicit approval of the manifest and a successful baseline smoke, run a reviewed candidate against the exact same baseline without another production acquisition:

    bash scripts/noel-dev-baseline-test.sh BUNDLE MANIFEST_SHA256 PRIVATE_ARTIFACT_PARENT LANE VERSION CANDIDATE SQL_SHA256 [FIXTURE SHA256 [POSTCONDITIONS SHA256]]

The candidate basename must start with VERSION followed by an underscore, as required by the canonical harness. Preserve its exact reviewed basename; do not rename special signed candidates to bypass their dedicated checks. This uses the existing disposable Supabase clone harness, checks all exact input digests, rejects inherited hosted credentials and non-local Docker endpoints, and keeps its scratch inputs and diagnostics under the private artifact parent. It does not create a persistent app server, authorize executing quarantine, or grant production release. Candidate SQL and fixtures must be independently reviewed, fictional, and safe for local execution; this is not a network sandbox. Docker storage may be unencrypted. Keep the baseline and diagnostic directory on approved encrypted storage; do not execute anything containing private literals or real records. The retained receipt identifies inputs and local pass/fail only.
