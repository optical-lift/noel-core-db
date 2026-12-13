# Person/day commitment correspondence — source candidate

Base: Noel main `b4a0c435653f514ffadc2d527a767770241ba2b6`.

`01_person_day_commitment_correspondence.sql` adds a source-only signed read surface over the existing Principal capacity reader, active canonical Person responsibility allocations, current plan dates, Household events/rhythms, and Owner obligations. The exact Work item and active responsibility allocation remain distinct identifiers in the result. The active allocation is reported as an existing responsibility relation; the reader does not claim that every relation was established by an explicit recipient-acceptance event.

The Work header does not supply an accepted duration in this contract, so the result marks duration as unasserted. Existing planned service dates are date-level; they are not converted into time intervals. Capacity may remain unknown when no effective policy exists. The reader performs no fit, ranking, placement, schedule write, Clock admission, execution, Actual, or Result operation.

The candidate is not under `supabase/migrations`, has not been applied, and has not received a current-schema clone run. The SQL source contract parses the exact candidate and checks the boundary markers. Database Custody CI will run against the candidate branch. The protected signed clone test remains a later admission step.

## Next operating increment

Use the exact correspondence to implement common Person/day arbitration and contiguous-window fit against actual interval sources. Then add governed placement with Person/day serialization and idempotent replay, followed by execution, Actual, Result, and recalculation. Keep these operations separate from the read-only correspondence surface.
