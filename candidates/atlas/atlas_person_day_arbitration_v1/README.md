# Person/day correspondence, arbitration, and fit — source candidate

Base: Noel main `b4a0c435653f514ffadc2d527a767770241ba2b6`.

`01_person_day_commitment_correspondence.sql` reads exact active Person-to-Work allocation correspondence, current date-only plans, installed Person capacity, Household events and rhythms, and Owner obligations. It retains the distinct Person, Work, allocation, and plan identities. It does not convert a date plan into a time interval or infer duration or explicit consent.

`02_person_day_arbitration_and_fit.sql` adds a second authenticated read that requires an exact open Work responsibility for the signed Person and computes contiguous windows from the existing effective capacity interval minus canonical capacity blocks and fixed Household events. It carries the existing commitments and responsibilities into the same response. A requested duration may be supplied for this comparison; when absent, duration remains unknown.

The result also returns one common attention sequence ordered by recorded timed constraints first, followed by date-only Work responsibilities. That is a chronological view of evidence, not a priority ranking; entries carry no invented priority score. Partial capacity adjustments and other date-only Work remain unresolved competition. A window derived from recorded blocks is evidence of a candidate window only. External calendar coverage is not established, and the endpoint has no placement, reservation, Clock admission, execution, Actual, or Result authority. It does not mutate canonical Work or create a second scheduling store.

These files are held under `candidates/`, not migrations. The source workflow parses both SQL files and checks the correspondence, fit and authority boundaries. Current-schema clone and signed behavioral acceptance are still required before migration admission.
