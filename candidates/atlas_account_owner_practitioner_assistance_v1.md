# Account-owner practitioner assistance — held source candidate

Goal: one explicit signed consent relationship per account owner and practitioner, reusable across authorized ordinary account operations. No account-specific carrier, token, deployment, database, or identity impersonation.

## Source ownership

- Existing canonical `atlas.delegated_agent_authorizations` owns the client consent and scope. Existing carrier and credential remain attached to the practitioner's owner anchor. Existing canonical invocation and append-only event custody record actual delegated operations.
- A signed account owner inspects a shared opaque carrier reference (never a credential); verified current carrier ownership supplies the practitioner name and canonical Person. The owner approves the displayed broad account-local command profile or selects a subset. The server derives the granting account from the live signed session.
- Each invocation uses the selected grant ID, stable request ID, exact command and typed input. It revalidates the practitioner anchor, account grant, canonical Person identities, explicit command allowlist, exact account target and registry authorization. It does not accept a caller-supplied acting Person or fabricate Auth claims. Grant revocation serializes with execution, and one owner's revocation leaves the practitioner's own account and other clients unchanged.
- The standing profile is account-wide, not per document/task/record. Explicitly consented commands include private Task lifecycle, household member information, assignment discovery/read/sent, private Course authoring/catalog. No external dispatch, shared-account rights, payments, credential management, grant creation, or ownership transfer. The exact versioned snapshot remains visible. Future account-local adapters can reuse the SAME grant and transport where already covered; material new operation classes require transparent owner consent and a globally reviewed profile expansion, not a new client integration.
- Foundry custody is independent of Personal Atlas admission. Do not use a signed-human Foundry API under a fabricated Auth context; adapt the existing source-owned capture/review operations with separate author/owner provenance and preserve explicit source/workspace custody gates. No new duplicate Foundry storage.

## Actual source in this branch

`atlas_account_owner_practitioner_assistance_v1.sql`: signed inspect, grant, list, revoke; credential-bound account discovery and internal grant/command resolver; one generic operation endpoint with nine implemented adapters: owned Task create/read/search/update/completion/removal, Household member read/upsert, and private Course catalog; exact request replay and existing invocation audit. Search retains the native source page cursor and filters to account-owned originals. Task mutations reject shared/archived originals; display-member maintenance cannot edit a linked identity. Both parties must retain active Personal Atlas access. Other consentable operations are not represented as executable. The first native operations are evidence of the reusable path, not a Task-only permission system. No shared Task completion or private Course provenance is fabricated.

`atlas_account_owner_practitioner_assistance_signed_local.py`: synthetic independent practitioner and two account owners, real local GoTrue sessions. Verifies consent and scope, same single credential, no account discovery before grant, changed/replayed/concurrent requests, exact native notebook readback, revision conflicts, reopen/delete, Household readback, cross-account denial, audit attribution, account access-lock denial, one-owner revocation, anchor revocation, preserved practitioner account. Reuses existing local HTTP helper and fixture patterns, no new workflow or development stack.

## Acceptance / release boundary

Source only. No numbered migration, production change, real account records, live permission, connector publication or test pass. Run on a fresh disposable current-schema PG17/GoTrue clone using the existing reviewed local baseline + compatible overlays; never apply to the shared persistent runtime or production for ordinary verification. Use existing Noel generation, release validation and separate owner production authorization. UI and connector transport must be integrated and genuinely accepted before the profile is presented as usable. Other domain adapters require exact source contract/provenance review and tests. No legacy Work engine is introduced.

Use the existing Moonwell terminal and local receipt per the portfolio method. From the canonical Noel checkout at this candidate revision, after confirming the fresh disposable local stack and current source overlays, use its local DB URL only:
```sh
psql "$LOCAL_DISPOSABLE_DB_URL" -v ON_ERROR_STOP=1 -f candidates/atlas_account_owner_practitioner_assistance_v1.sql
python3 candidates/atlas_account_owner_practitioner_assistance_signed_local.py --db-url "$LOCAL_DISPOSABLE_DB_URL" --output "$PRIVATE_RECEIPT_PATH"
```
The signed runner checks localhost-only address, exact Supabase project runtime, empty identity/task/credential fixture state, forbidden hosted credentials and PG17. The application step uses the existing settings/notebook consent encounter and connector; no new host, secrets, separate provider or public launch.

## Current source checkpoint

Existing held-source CI now includes the candidate in its PostgreSQL grammar parser and Python compile step. No new workflow or runtime. Companion Atlas #800 extends its existing HTTP suite. The previous custody-only success did not exercise SQL bodies; malformed dollar delimiters in the earlier candidate were discovered and corrected on readback. Treat all earlier successes as evidence only for their exact revisions. Signed current-schema execution and browser/connector acceptance remain outstanding.
