# Held Teaching Offering capacity and admission candidate

**Source candidate only; do not merge, release, enroll a live learner, or run a protected database validation from this package.** It is composed after the exact held foundation source at Noel #3398 head `4e0585e1db414365db3f4fd957548cb64acf2d9b` and the held schedule source at #3427 head `839b36dc9dfcfb6aab47998875ceb0ba295d1bad`. It does not alter either candidate's source files or pins.

## Scope

The candidate adds nullable, per-Offering `learner_capacity`; null means admission is blocked until an authorized administrator configures that Offering. The Founding Cohort fixture sets its value to 20; no universal Teaching default is encoded.

The authorized admission API revalidates the current institutional delivery right and exact accepted teacher/learner participation, requires the existing Ledger-root institutional authority, locks the Offering row, checks occupancy while no admitted participant has withdrawn, and appends one immutable admission receipt. The same row lock serializes capacity changes and admissions. Exact request replay returns the same event; changed replay payload fails. Current admission events are Offering-scoped, so another Offering has an independent count.

Invitation and learner consent do not consume a place. An admitted learner does. Existing account admission remains identity eligibility, distinct from the new Offering admission. An authorized institutional administrator can append one seat-release event against an exact historical admission after its learner withdraws. Release preserves admission and withdrawal history and serializes with admission and capacity changes on the Offering row.

## Deliberate policy boundary

A learner's withdrawal ends current teaching access but does not automatically free the place. Until an authorized institutional administrator explicitly releases that exact historical admission, the place remains occupied and capacity reads and changes continue to work. Duplicate, conflicting, unauthorized, and cross-Offering releases are denied. A released learner cannot regain access by replaying the original admission request; a later admission is a separate operation with a new receipt. No waitlist, payment, or destructive enrollment behavior is introduced.

## Signed fictional test preparation

`run_signed_capacity_clone.mjs` is the two-phase runner for the existing PG17/Supabase disposable-clone harness. It requires the harness's existing loopback/auth/PostgREST preflight, verifies that the CLI and database URL identify the same loopback database, pins the candidate SQL digest, prepares independently signed fictional learners and their pre-capacity material before the overlay, applies the overlay locally, reloads PostgREST, waits for each new RPC to resolve, verifies the Track C discovery function remains VOLATILE, and then runs the exact signed behavior probe. The caller supplies existing signed identities and private-history witnesses.

`prepare_signed_capacity_learners.mjs` provisions 21 independent fictional learners only after the caller's loopback guard passes. It uses the existing institutional account invitation/acceptance and Offering participation/consent APIs. Each learner has a distinct persisted auth user, canonical Person, and local signed session. It does not manufacture JWTs or seed admission rows. Before the capacity overlay, each learner receives an exact Class invitation, saves a private answer, and submits it through the existing signed APIs. The probe exercises a cap of 20, the 19th/20th/21st admission boundary, the final-place race, exact replay and conflict behavior, prior invitation and submission denials, admitted Class/schedule/answer/review access, withdrawal, explicit seat release, and immutable history.

`signed_capacity_probe.strict.test.mjs` executes the actual probe against strict fictional RPC doubles, checks exact endpoint/actor/parameter scopes, and exercises both possible final-place winners. `two_phase_runner.strict.test.mjs` executes the actual orchestrator with command and RPC doubles to verify phase ordering, readiness, failure stopping, and exact receipt requirements. These are executable source regressions only; neither mock execution nor contract checks establish PostgreSQL behavior or protected signed acceptance.

After the race, the probe retries the losing request unchanged, withdraws the winner through the signed participation API, confirms the seat remains occupied, and changes capacity. It rejects release before withdrawal, by the teacher, and across Offerings; records and replays one exact administrator release; rejects a conflicting release and the withdrawn learner's original admission replay; and makes a separate admission operation for the still-consented losing learner. Event history remains append-only. The source/fixture test is a static executable contract/model check only. The signed probe needs a disposable PG17/Supabase loopback clone and a trusted fixture adapter that provisions 21 separate fictional identities and their exact accepted participation events. Neither signed database behavior nor any live enrollment is claimed here. The existing Atlas booking quantity model is intentionally not used: it represents interval-scoped Resource claims/holds, not durable learner admission to an Offering.

## Existing authorities reused

- Atlas personal capacity represents a Person's own time, not institutional Offering seats.
- Atlas `reality.resources.capacity_mode='quantity'` and `ledger.occurrence_resource_claims` govern capacity claims over overlapping occurrence intervals.
- Booking request holds are provisional/expiring Resource holds; bookings and claims are not learner consent/admission.
- Noel #3398 `participation.sql` supplies current institutional account admission, exact appointment, learner offer, consent, withdrawal, and revocation checks.
- The new operation uses `atlas.require_titus_delivery_ledger_self_v1` for existing institutional root authority and `atlas.require_titus_offering_participation_v1` for current accepted participation.

## Verification

Run `node --test candidates/shared-titus-institution-offering-capacity-v1/capacity_contract.test.mjs candidates/shared-titus-institution-offering-capacity-v1/signed_capacity_probe.strict.test.mjs candidates/shared-titus-institution-offering-capacity-v1/two_phase_runner.strict.test.mjs`. This does not execute SQL. Protected validation and database release remain separate authorities.


## Capacity entitlement boundary

The candidate defines a distinct current-admission guard and applies it to institutional Class issuance, the common invitation disclosure guard, and schedule discovery. The first admission operation intentionally retains the consent/appointment guard so it can create the initial receipt. The signed probe supplies one exact sealed Class Unit and asserts that a consented, non-admitted learner cannot cause that Class to be issued. Future schedule, media and meeting retrieval must call the same admitted-participation guard.
