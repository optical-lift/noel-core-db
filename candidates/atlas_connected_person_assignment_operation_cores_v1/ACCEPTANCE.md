# Connected Person and institutional assignment — operational connector increment

Status: held source only. No migration identity, service admission, deployment or production records changed.

## Personal track — first native-core increment

The live installed native functions and source pins are recorded in native-source-witness.json and candidate.sql. Four private SECURITY INVOKER cores preserve the existing actor/owner, eligibility, assignment revision, connection evidence and replay logic. Their signed entrypoints retain original signatures, metadata and the native signed Principal requirement. No API-role EXECUTE grants for the cores. The candidate adds an explicit actor/Principal consistency check. The atomic create-and-assign path reuses the already-installed task creation operation core. Existing original Task identity and the recipient's native read projection are retained; this is not a recipient account write.

The actual connected Person reader uses accepted active Household identity links, not arbitrary household member names, employee seats, or caller-supplied identities. A display-only household member must not be treated as a connected Person.

Next, admit a separately signed standing assignment group via the existing operational connection. Expose only source-derived connected choices, atomic create/assign (sentence, optional due date, details, exact target Person, action UUID), read assignment, revise assignment (expected revision, stable action UUID), and owner-scoped sent-original oversight. The service entrypoints must derive actor from verified existing operational credential + current group, never supplied actor IDs. Preserve original Task operations and SK101/Household/Course grants. Native recipient access is independently tested with actual signed sessions, not inferred from sender receipt.

## Institutional track — parallel source frontier

Live source inspection found:
- atlas.create_contextual_ledger_work_self_api_v1 — MD5 ab2ccf0657275a26c1751a73eb8435f7
- atlas.create_contextual_ledger_work_initial_details_self_api_v1 — MD5 368f6cf5eca3277f31b819418d2ff3be
- atlas.owner_direct_assign_existing_original_work_self_api_v1 — MD5 6e781b95fb2a8843c6ecdae942c724fb
- atlas.work_focus_owner_reassign_direct_self_api_v1 — MD5 a7bc5d132c73adc927bb09bedbfb8b8f
- connected_ledger_person_choices_self_api_v1, work_focus_owner_reassignment_preflight_self_api_v1, connected_person_my_work_self_api_v2.
- offer_connected_person_company_work_owner_self_api_v1 and recipient response remain separate from already-governed direct assignment.

Contextual creation is the general composer seam; the original direct writer specifically admits still-open decomposed Work with exact Work/Subject Ledger provenance. Do not present the latter as universal creation or bypass the contextual writer. Reassignment retains original Work and historical allocation rows, checks expected allocation and governing context. Trace the full authority dependency graph (current Person, exact Ledger governor, intake, placement and allocation operations) and share native internal cores before admitting any delegated institutional action. Direct allocation must preserve a truthful existing responsibility basis; optional new undertakings require offer/uptake rather than imposed obligation. Use separate scoped group authority; do not widen personal assignment into Ledger governance.

## Acceptance frontier

1. Source comparison and PostgreSQL grammar checks (node --test source-contract.test.mjs, pinned parser).
2. Fresh disposable current-schema clone. Two connected signed Persons plus unrelated third Person; verify native/delegated exact parity, recipient sees same original, retry and changed-retry conflict, invalid target rollback, stale revision, disconnected link/assignment race, outsider denial, no recipient account impersonation, existing native access and API-role ACL unchanged.
3. Multiple assignments with stable per-item action IDs; clear partial success and no duplicate originals. No production writes in acceptance until separately authorized.
4. Institutional actual creation, assignment, optional date vs due date, existing Work assignment/reassignment, current governor and recipient Ledger connection denial, offer/uptake where required, signed recipient My Work and owner oversight; no duplicates and truthful provenance.
5. Protected release and live read-only acceptance through existing governed workflow. Recurrence is subsequent work; do not infer new duties from a membership or display-only record.

No production service or grant is included in this candidate. Source tests are prepared; database execution is still required. No additional credentials are intended.
