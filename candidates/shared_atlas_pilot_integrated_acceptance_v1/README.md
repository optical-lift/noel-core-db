# Integrated held Atlas pilot — acceptance package

One immutable acceptance package, not a new migration or parallel implementation. The three exact candidate files and their postconditions are snapshotted in dependency order (Person identity, institutional pilot/native case, connection consent). Their original Git blobs and commits are in source-pins.json. Their own transaction boundaries are preserved intentionally. Dispose of the entire clone on any failure; never resume a partially applied clone. Do not copy these files to supabase/migrations or run against production.

## Actual verification frontier

The source verifier compares exact bytes with the pinned Git objects and optionally parses the outer SQL grammar. This does not compile the PL/pgSQL against the current schema. The signed probe reuses the canonical local GoTrue/PostgREST helper and an existing fictional fixture. It proves first-time admission/discovery, signed identity/connection accept and replay, wrong-account denial and revocation, and checks exact deltas/no operational grants. The existing fictional Ledger is a prerequisite fixture, NOT evidence of new native pilot activation. Private institutional admission, native signed onboarding/readiness/activation, actual root governance evidence, standing agreement/Work/result/browser acceptance are still not proved. No test grants, invented JWT or fake production evidence.

## Execution (ONLY fresh approved disposable current-schema local stack)

1. Acquire and independently review the existing governed development baseline per docs/DEVELOPMENT_BASELINE_V1.md; seal and restore it. The hosted preview branch lacks required canonical tables; Moonwell's recovered sealed-baseline-v3 has independently verified prerequisite tables and a previously successful restore. Reuse that approved baseline, never production SQL.
2. Verify exact sources: fetch the three immutable SHA objects in source-pins.json, then run `python candidates/shared_atlas_pilot_integrated_acceptance_v1/verify_sources.py --parse` (pglast==8.7). The local runner also installs the exact pinned canonical native Person planning source as a prerequisite because the operational candidate uses its private transition helper. Its preimage assertions must pass on the approved baseline. Before running the SQL, independently inspect all held candidates, verify schema compatibility and privacy, and approve this exact disposable test package.
3. From the fresh local Supabase project with no real Auth users or production rows, use the CLI local DB_URL, check it names only the running disposable stack, then apply integration.sql and postconditions.sql with psql ON_ERROR_STOP. Load the existing fictional `validation/fixtures/20261023142430_shared_existing_person_new_auth_claim_v1.sql` into that clone only. The signed probe independently verifies exact fixture Auth IDs and fresh case tables before mutating.
4. Run `python /path/to/candidates/shared_atlas_pilot_integrated_acceptance_v1/signed_probe.py --db-url "$LOCAL_DB_URL" --output /private/diagnostics/pilot-signed.txt` from the disposable Supabase CLI project. Never run against a persistent development database or a hosted target. Destroy clone afterward. The output explicitly lists unproved behaviors.

No production acquisition request or protected approval requested here. Moonwell's sealed-baseline-v3 has been recovered and verified; this ordinary source CI has no access to production. If a protected current-schema clone is necessary, admit an exact test-only source selection under existing canonical protected review. Do not repurpose an unrelated pinned workflow, weaken a signed test or fabricate approval.

## Dedicated unnumbered local entrypoint

The ordinary numbered migration harness is unchanged. Run this test-only package in its own worktree, with the already approved Moonwell baseline and an existing mode-0700 private diagnostic parent:

    export PATH="$HOME/Development/TitusRadio/tools/py312/bin:$PATH"
    bash candidates/shared_atlas_pilot_integrated_acceptance_v1/run-local-only.sh \
      /Volumes/NoelDevelopment/private-review/sealed-baseline-v3 \
      c523dadc4cd1b6620e01d774ce0c1d5b56659d1553b9243139045a244c210970 \
      /path/to/approved/private-diagnostics-parent

This entrypoint reuses the canonical schema sanitization and worker-owner restore blocks from the pinned clone harness. It starts a unique isolated Supabase project with separate database, API and shadow ports, checks the actual CLI endpoint and container before restore, applies the original unnumbered integration.sql and postconditions.sql, loads only the existing fictional fixture, and runs the real local signed probe. It destroys the disposable stack on exit. It does not generate or rename a migration, call a release lane, modify persistent projects, or request production access. Private diagnostics retain the failed phase; do not upload their contents indiscriminately. Runtime execution remains outstanding.

## Institutional signed acceptance extension (separate held revision)

This revision is stacked on the already passing Moonwell fixture correction (#3777, exact commit 14fb65df80665545c6200d7632e51c77ff617636). The Person and connection candidate pins are unchanged; the institutional candidate pin is revised to 9cf2b92ab80e4c0603bca453dcd747e67dd57eda. The same unnumbered local-only runner now executes the earlier verified identity and connection checks followed by actual signed sponsor consent, exact subject/claim and assigned practitioner native onboarding, negative wrong actor/legacy-path checks, replay, decline and revoked-session denials, and invariants preventing any native Ledger or root creation. The actual new native case must remain in_progress, and forced readiness and source mutation must fail. The institutional candidate checks original legacy function body hashes against the actual restored schema before replacement. If those hashes drift, stop and reconcile source/baseline; never disable the gate. No new Ledger activation, browser or Work acceptance, complete indirect legacy privacy, or production behavior is claimed. No release or protected request.
