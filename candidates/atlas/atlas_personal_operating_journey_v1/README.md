# Current-capacity native planning candidate

This candidate stages the existing held native plan transition and cumulative nominal planning evidence on top of current Noel main `b4a0c435653f514ffadc2d527a767770241ba2b6`.

## Ordered SQL

1. `01_native_plan_transition_consolidation.sql` is copied byte-for-byte from Noel #3420 source `0ce3e4248010a100162a1f8c689f049aab911b79`, SQL blob `909c28747ca71c7f3820b61f34ffe1ace6a489bb`.
2. `02_cumulative_nominal_planning_evidence.sql` is copied byte-for-byte from Noel #3434 source `c28c90e249c2ec902c7b1fbe9552188a9f8e9cd4`, SQL blob `619bd89edf7a3535b68f32f9fea33c05519910c1`.

The first step consolidates the five institutional native plan entrances behind the private transition helper. The second adds a private signed-session nominal evidence reader that reuses installed Person capacity and existing plan custody. It reports exclusion, unknown-duration, and overlap evidence. It does not assert fit or grant placement authority.

## Proof and limits

The two validator scripts are also copied from the held sources unchanged. They require the existing signed fictional clone setup and exact fixture. Historical fresh-clone runs #48186844262, #48188640808 and #48215763881 predate installed capacity on Dec 12; they do not prove this candidate against current main. No current-schema clone run has been requested or executed for this source.

This is candidate source only. It is not in `supabase/migrations`, does not change public grants or protected state, and has not been installed or released. A current-schema clone proof must precede migration admission. Shared Person/day arbitration, contiguous-window fit, governed placement, execution, Actual, Result, and recalculation remain later operational work.
