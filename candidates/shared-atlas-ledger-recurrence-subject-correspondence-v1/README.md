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

The protected workflow parser is prepared for this exact **future** request. It has not been submitted:

**Title:** `Production schema validation request: Shared Titus scheduled Offering delivery with universal recurrence correspondence`

```text
diagnostic_scope: shared_titus_scheduled_offering_delivery_subject_correspondence_clone_only_v1
release_lane: shared
production_target: zirqkouammpwxlqfbsvf
candidate_sha: 839b36dc9dfcfb6aab47998875ceb0ba295d1bad
foundation_candidate_sha: 4e0585e1db414365db3f4fd957548cb64acf2d9b
recurrence_candidate_sha: e8377482ce37cba6f27b70fa63d97bb20f5b66aa
recurrence_source_blob: a6c87d586cd1205583ac1b430de90a0a241f1844
schedule_sql_blob: 6f530d5ad125d074a69eaf6b9dcd411bc586da2b
fixture_blob: 0b6124ee5aaba39dfce8c34e98f4af51d5b4db47
probe_blob: 0150e5bf742c85ee3a5f00e1a09ac26d8cf7b0c3
test_blob: c6550155134b135581703717dde1a1f536afc4ae
signed_runner_blob: c0009cff32cab4fc39b36964bc8a952a19b811ae
signed_setup_blob: d5d5fe944f42085a3c4d3acfd9e7f88a4d935aae
signed_participation_blob: 9f84a64023b019c85d07926b838bc730139d9333
derived_participation_blob: 4d057865ab2b66e796edfb39d00c48b5d073e91e
derived_runner_blob: 650e590489d6a5e2a7b81be654cde96b05fb486d
derived_setup_blob: a96dff6c1bb5932abbb66a89c5d6cb76be470307
class_outline_helper_blob: 795dbf7d72ac7cf9e64e047cab2bf3e4eebbb0ef
receipt_validator_blob: edcc59a84890c0708bc5617c6996503c6fbab0f9
```

Expected new composed migration hash: `d81fafd42e4165104f393226d24c3ed4825fe323`.
