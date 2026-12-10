# Held universal recurrence Subject correspondence correction

This candidate replaces the released recurrence materializer without changing its public signature, caller authority, recurrence keys, occurrence provenance, serialization, or calendar binding behavior.

The canonical Ledger Subject remains the source of truth. `local_intel.occurrences.entity_id` is set only when `compatibility.legacy_bindings` contains one valid, noncontradictory `local_intel.entities` to `reality.entities` correspondence. Missing correspondence yields SQL `NULL`; UUID equality alone is ignored. Ambiguous, malformed, dangling, or competing records fail closed. Existing materialized occurrence rows are never reattributed.

## Clone-only execution

1. Run `reproduction.sql` against a disposable schema clone **before** applying `candidate.sql`. It must identify SQLSTATE `23503`, constraint `occurrences_entity_id_fkey`, and relation `local_intel.occurrences`, then prove the failed transaction left no occurrence or calendar binding.
2. Apply `candidate.sql` to the same disposable clone.
3. Run `postconditions.sql`. It uses fictional rows in a transaction and rolls them all back. It exercises optional/no correspondence, exact same-ID and different-ID correspondence, UUID-equality-without-correspondence, ambiguity, dangling and contradictory correspondence, inactive Ledger, replay/history preservation, calendar binding, and private projection/access assertions.

The normal source regression checks that both executable SQL packets and the corrected function retain these contract clauses. This workspace has no PostgreSQL or container runtime, so the SQL packets still require execution by an authorized disposable PostgreSQL runner. No hosted database is used by this candidate.

## Dependent Titus composition

The next scheduled Offering clone package must compose, in order:

1. The existing canonical main baseline.
2. This exact recurrence correction.
3. The already pinned Titus U1 account-context and admission-issuer sources.
4. The admitted institutional foundation.
5. The unchanged classroom participation, issuance/discovery, and scheduled Offering sources.

The existing Titus candidate and foundation bytes remain immutable. Adding this correction changes the dependent composed migration identity; the old composition `965dbecfcc3010e4e0c933b229fefbae25b2fee1` must not be reused or described as validating this candidate. The updated protected request must remain unsubmitted until the correction is independently admitted and its disposable PostgreSQL matrix passes.
