# B3a — Held lease transition kernel

Not a migration, not an activation, not a new job ledger. These two files are deliberately outside numbered migrations. No source rows, new job kinds, new credentials, runtime grants, or queues are created.

Live read-only census (2026-12-03): processing_jobs has 17 columns, 5 allowed job types, four rows (all ready transcribe_recording), RLS enabled, no noninternal triggers, postgres ownership, default relation ACL. Twenty-two function bodies reference the canonical table or its enqueue/claim operations, including newsroom, long transcription chunks, usage and resume. GitHub organization code searches returned no matches despite known SQL source; that search is not a complete application consumer inventory. Existing job APIs remain untouched.

The kernel is a pure, internal, security-invoker transition calculation. It is not authorization and not safe as a caller-controlled RPC. The eventual private facade must obtain its fields under a canonical row lock, authenticate the worker and producer, sample server time after lock, generate fresh lease UUIDs, authorize cancellation independently, and persist only valid transitions in one transaction. Recheck lease and source authorization in the actual native callback transaction. Cancelled is a proposed semantic state, not yet an enum alteration. Three attempts, 120-second lease, and 30/60-second retry delays are provisional clone-test parameters. The real transport and policy may be revised during source review.

`lease_transition_kernel.sql` + `lease_transition_kernel_proof.sql` require an isolated PostgreSQL execution. No test results claimed until executed. The proof uses synthetic records without touching job rows. Source-only tests do not prove real row locks, race safety, producer authorization, ACLs on existing APIs, callback atomicity or compatibility. Those require the full canonical disposable clone and actual caller/consumer inventory.

Next: complete consumer discovery; propose exact canonical row extension and source-bound submission, authenticated worker identity and fenced lifecycle facade with no legacy bypass. Do not grant direct kernel execution to the runtime. Preserve existing callback role's exact two-function boundary; no completion op in this kernel until the atomic native receipt/fence is designed. Follow existing Noel Shared source and protected release process. Titus #102 remains recovery authority.

## Confirmed deployed consumer

Read-only Supabase Edge Function inventory (33 functions) identifies active `newsroom-transcript-worker` v3, JWT verification enabled. Inspected deployed source uses server-held service_role and calls existing job claim, load, fail, queue-delete, transcription completion, chunk claim/completion/failure, usage recording, and utterance-analysis RPCs; verifies user workspace edit separately. Preserve this deployed transcription carrier and its existing behavior. Do not copy its service-role secret or broad authority to Moonwell. No dedicated outbound narration worker identified by the relevant deployed function names; this is not proof of absence from other deployment carriers. Existing live function definitions for job claim/heartbeat/fail/load/enqueue independently match the legacy boundary, including load's extended metadata fields. Further app repository/deployment consumer discovery is required before changing any existing function or job table.

## B3c-1 — canonical row persistence (held)

Source formation order confirmed from immutable Transcript Core ExplicitNativeAudiobookFormation: original registration, document, revision, production, then source receipt. For this first admission, queue only an already-formed production; source formation remains its existing separately authorized operations, not automatic retry. The new proposed job kind is admit_private_audiobook. Extend processing_jobs itself; no queue table or alternate job ledger. Unique first production binding, immutable source IDs and input digest, existing enum retained (cancelled represented by failed_terminal + OWNER_CANCELLED and timestamp). No ready state until native completion fence exists. Internal nonlogin writer has scoped row grants/RLS and row trigger denies legacy definer identity mutations and deletion. Internal apply locks row before sampling clock and generates claim token in DB. The role has no runtime membership; full effective ACL and hosted role-creation behavior still need clone proof. The internal fixture insert and arbitrary trusted identity inputs are NOT an authenticated submission interface. No production use, no real source authority, no native completion fencing yet. Existing callback wrappers remain unchanged; a direct callback can still bypass job lease until next tranche. Legacy mutation compatibility and atomic callback fence require full clone and real multi-connection/signed proof. The existing isolated workflow now runs three new synthetic persistence files.

## B3c-2a — first-admission source authority (held)

The internal source check reuses the released private MP3 profile self-read (no establishment), current producer/session/member lock and canonical production row lock, checks exact workspace/revision/asset and hash-addressed original lineage, excludes archived/non-audiobook/already-mastered productions, and returns a non-publishing identity receipt. It is not granted to any runtime, writer or client role. It does not authenticate a bearer independently of the future trusted transport, insert a job, check remote bytes, or delegate producer authority. The synthetic proof uses the existing fictional Auth fixture. The next facade must consume the check in the SAME transaction as submission and obtain a server-approved workspace/worker assignment; exact duplicate receipt reconciliation and cancellation/session reauthorization need design. Concurrent claim proof still outstanding. Native completion remains held; direct existing callback is not yet fenced. No production actions.

## B3c-2b — internal workspace assignment and exact submission (held)

One private assignment row per workspace, disabled by default, no client/runtime grants. This is an assignment relation, not physical worker authentication or an alternate job store. The source-authority check, assignment lock and exact insertion/replay occur in one transaction. The selected export_id from the existing native receiver is the outbound_input_sha256 commitment, not proof of actual media bytes or a separate source snapshot hash. The source IDs are immutable in the job; later completion must revalidate the source and selected export evidence, including any changed source fields. A separate nonlogin-writer-owned bridge inserts only the canonical job and returns the same ID for exact producer/session/assignment/source/export retries. No silent reassignment or session substitution; post-completion recovery and source snapshot integrity remain separate gates. Source function stays owner-only, no exposed authenticated RPC or runtime admission until the atomic completion boundary and worker identity are proved. The writer bridge requires exact ownership/ACL proof under hosted PostgreSQL; isolated superuser setup is not proof of hosted role DDL. Synthetic fixture claims are not real signed authentication. No production enrollment, credentials, migration or job. Concurrent claim proof still outstanding; do not bypass the earlier blocked tool submission. Existing callback wrappers remain unchanged.

## B3c-2c-1 — assignment revision fence (held)

The assignment relation now precedes managed jobs. Each new assignment and material worker/enabled change generates a server-owned UUID revision; no-op updates retain it, deletion is denied. Canonical jobs store the exact immutable revision. Submission rechecks the revision and exact duplicate detection includes it. Internal worker lease operations lock and check the current enabled assignment before sampling server time; internal cancellation/reaping remain available after revocation. Re-enabling the same worker never restores the old assignment. Old jobs remain blocked, not silently rebound; explicit reauthorization/recovery is a required later lifecycle decision. The persistence fixture now rolls back its synthetic job/assignment to preserve the no-assignment submission test. This does not authenticate a physical worker or expose an entry point. Review lock ordering, hosted effective ACLs, genuine signed transport and concurrent transactions in the protected clone. Existing native callback remains unfenced.

## B3c-2c-2a — fixed worker session principal (held)

A dedicated NOLOGIN principal, separate from the callback role, maps the authenticated session_user and actual role OID to an owner-enrolled worker UUID. No enrollment rows or credential in candidate. The two fixed private operations claim_next and heartbeat have no caller worker-ID field, no direct table grants, no role membership, no completion, cancellation or generic SQL operation. Assignment revision is checked and locked; claim uses canonical row selection with SKIP LOCKED, heartbeat requires exact scoped job/attempt/lease. Both check current persisted producer user/session/membership, not a substitute for cryptographically verified producer JWT at completion. A revoked oldest eligible producer job can block a claim until owner handling; reaper, failure reporting, explicit reauthorization/recovery, full lock-order and concurrent proof remain required. Role binding is administratively controlled; credential issuance and role reuse/revocation policy must be reviewed before activation. Fictional test uses fixture-superuser SET SESSION AUTHORIZATION, not actual network authentication. No existing callback change, live role, assignment or production mutation.

## B3c-2c-2b — bounded failure and recovery (held)

Fixed worker failure report requires scoped current assignment, persisted producer eligibility, exact job/attempt/lease and a boolean retryable classification; no arbitrary error content or operation. Scoped reaper can only close an expired third-attempt lease in the current assignment; owner-only exact reaper supports revoked assignments. No new login or role membership. Acquisition scans eligible candidates and releases each skipped candidate row lock via a subtransaction on the exact producer denial, so revoked older work does not obstruct later eligible work. Skipped rows stay unchanged; this is NOT durable producer-revocation history. If the same producer/session becomes eligible again the row could be claimed, so explicit reauthorization policy and durable producer revocation fencing are still needed before activation. Assignment revocation remains revision-fenced. The fixture advances stored deadlines directly as the internal writer rather than waiting; no real restart, signed session, concurrency or media completion proof. Native completion still unfenced. Owner-maintenance operation not exposed to ordinary producers; explicit cancellation/reauthorization interface and recovery after ambiguous commit remain open.

## B3c-2c-3a — canonical producer membership revision (held)

Add a server-owned UUID revision to existing workspace_memberships and rotate it on INSERT or changes to workspace, user or role; no-op updates cannot overwrite it. No new membership store or mutation of shared Auth schema. Job intent immutably binds the producer's exact membership revision, derived from the existing authorized submission transaction. Exact duplicate detection includes this revision. Worker claim/heartbeat/failure check current persisted user/session, role and exact revision. A downgrade followed by restoration, or deletion followed by reinsertion, cannot restore the original job's authorization. A change between owner/editor also invalidates the old job conservatively. Existing jobs of other types retain NULL outbound fields. Source-only candidate adds a column to canonical membership; complete consumer/schema compatibility and hosted clone review required. Does not yet establish durable revocation for Auth user ban/unban or changed session deadlines; current user/session validity checks remain. No new worker login, publication, source admission, or reauthorization operation. Actual simultaneous transactions, atomic native completion, signed transport and physical worker custody remain separate gates. Prior fictional tests adjusted for exact revision; identity proof exercises restoration, reinsertion and caller revision tampering.

## B3c-2c-3b — concurrent worker operations (held)

Real independent PostgreSQL sessions in the existing disposable PG17 service, with fictional committed job and assignment fixture only. The proof observes actual transaction blocking through pg_stat_activity/pg_blocking_pids, confirms SKIP LOCKED excludes a competing claim, rollback permits a fresh lease, committed claim denies duplicate, and tests both ordering directions for authorization withdrawal: active heartbeat holds producer authorization until commit; assignment disable takes precedence over a waiting heartbeat. Restoring the prior role or worker assignment does not revive old authorization. The fixture admin models the NOLOGIN session identity; this is not actual network/physical authentication. Does not cover every lock order, concurrent source submission/native completion, owner cancellation race, durable Auth-level revocation or explicit reauthorization. No production migration or runtime enrollment.

## B3c-3a — atomic native completion fence (held)

One private owner-internal native completion body derived from released blob e7128fdcc3bba7e9eeee2015c23bea8f565e3bfa, old signature delegates without job context. Under the same production lock used by submission, a managed production denies the legacy callback before native writes. Managed completion binds exact job, producer/session, membership, assignment revision, attempt/lease, source/revision, fixed profile and export ID, requires first master ordinal and exact content-addressed render paths, checks lease again after native writes and commits ready status plus native receipt together. No runtime grant to new internal operation, no old callback role expansion. Current job constraint enforces receipt only for managed ready rows; managed ready row immutable. Test deliberately rejects final job write after native writes to verify rollback and checks ordinary legacy replay remains available. Managed replay after completion is deliberately denied until exact recovery protocol is implemented. Trusted carrier must independently authenticate worker and verify actual signed human producer session and exact bytes; no worker can supply Auth GUCs directly to this owner-only seam. Full live consumer inventory, legacy alternate master-writing paths, snapshot digest integrity, lock ordering and concurrent submission/completion/cancellation proofs remain required. No production changes, real media, credentials or release.

## B3c-3b-1 — exact lost-response receipt recovery (held)

The atomic ready write retains only a SHA-256 fingerprint of its successful lease token, never the completed raw lease; ready-row constraint requires the fingerprint and receipt, both absent on other states. Fixed worker recover_completion_v1 checks actual session principal, current assignment revision, exact job, attempt and export, current producer membership/session eligibility, and exact active lease or completed fingerprint. It reads under a share lock and returns committed with stored native receipt, or not_committed for the same currently active processing lease. Other cases deny; no renewal, new admission, retry, or publication authorization. A recovered receipt describes historical commit, not current byte availability. Revoked access denies recovery, requiring a future owner reconciliation path rather than silently bypassing revocation. No actual worker login or credential. Fictional fixture checks pending/committed, exact replay, mismatched inputs, revocation, row invariance and ACLs; actual lost-network-response recovery and concurrent completion/cancellation/submission still need end-to-end proof. Native completion remains owner-only; old callback cannot use managed path. No source snapshot integrity or Auth-level revocation history introduced here.

## B3c-3b-2 — native writer audit and contention proof (held)

Read-only live catalog census Dec 8: five function-body matches for production_masters or native completion, only native complete_verified_listening_production_v1 directly writes masters. Native binding, artifact guard, get_production reader and private callback are the other four. Effective table/column write privileges absent for anon, authenticated, service_role, private callback runtime and executor across six tables (productions, production_sources, production_masters, delivery_packages, delivery_package_artifacts, processing_jobs). All six RLS enabled; owner postgres; artifact guard sole noninternal trigger in these tables. This textual census is not exhaustive for dynamic SQL/indirect calls or privileged admin; full protected clone/consumer audit remains required. Existing disposable PG17 multi-session harness tests four observed lock races: legacy-first versus submission, submission-first versus legacy, managed completion-first versus internal cancellation, cancellation-first versus completion; confirms persisted masters/job state and exact recovered receipt. Synthetic producer claims/metadata and internal cancellation only, not released owner-facing cancel API. No implementation change or live mutation. Do not infer complete lock-order coverage, real Auth, media or host verification.

## B4c-3a — pre-render descriptor validation (held, no submission)

Transcript Core #2 exact bacedfe6850b48198d433ab8542955650430dd56 passed 107 tests (run 48177119739), including original-only staging/formation. This tranche defines a private owner-internal validation function only. Exact descriptor shape, fixed delivery profile, ASCII safe strings/keys, integer bounds, nonpublication, source/production/document/profile identities, original/extracted fingerprints, source format, canonical titles and the existing one-paragraph_group extracted narration unit byte count/hash are checked against the existing authorized source transaction and its locks. No claim of independently verifying local grouping, voice consent or model files: those local fingerprints are committed assertions pending trusted carrier verification. No raw source, bearer or lease in descriptor. 48 KiB extracted bound retained. Deterministic compact sorted-key JSON for restricted ASCII value domain is compared to a fixed vector computed with the existing Python canonical encoding; not a general JSON canonicalization standard. jsonb input normalizes duplicate keys and numeric lexical representation, so future trusted transport must reject duplicate keys and enforce exact source wire contract. The fixture supplies title/source_format columns and a minimal narration_units projection missing from the existing synthetic schema; no production schema changes. No job row, assignment, runtime execute grant, or source creation. Existing selected-export submission and completion remain unchanged. Next persist distinct descriptor/input commitment and separately bind eventual output export; update claim/recovery and Python job contract together, prove no pre-render job can enter old completion route. Review real source mutation/locking compatibility (including possible concurrent unit inserts), voice authority and protected signed carrier before activation. This check is not a submission receipt or unattended rendering authorization.

## B4c-3b-1 — canonical held pre-render intent (no dispatch)

B4c-3a exact 598f835547a64364f6aa109ef8510f93e5756796 passed isolated 48178568516 and custody 48178568447; earlier source replacement corruption and fictional identity mismatch corrected without weakening validation. New additive candidate persists immutable outbound_render_input_sha256 and outbound_render_input_descriptor on existing processing_jobs. The old outbound_input_sha256 remains selected-export identity, NULL for pre-render intent. One canonical row per production, same producer/session/membership/assignment revision, exact replay only. Existing source validator and canonical production lock held through private persistence; no new public or runtime submission grant. Receipt explicitly dispatch_approved=false and publication_approved=false, no export or lease. Old claim skips new rows at both candidate selection and locked recheck. Constraint independently bars processing/ready for pre-render rows; only queued or internal owner cancellation at attempt zero allowed. Existing selected-export completion/recovery cannot match NULL selected export. No silent rebind or second queue. Test checks exact replay/conflict, old claim/recovery/fence denial, internal claim check violation, immutable field ACL, cancellation and unchanged row; synthetic fixture only. No voice consent or unattended execution implied. New worker claim/output binding and separate reviewed voice-use grant remain required; no new output identity stored yet. In future completion, bind independent verified output evidence to this exact input and persist output ID atomically, not by rewriting the original input. Full source mutation/revocation and concurrency matrix, cross-repo Python integration and protected clone remain open. A held queued row is a reserved intent, not actual dispatch eligibility; user-facing status must distinguish it before activation.

## B4c-3b-2b-2 — held server acquisition and heartbeat

Transcript Core #2 0a4208f040297c33e9f8e32e8c5c28467b3d86c7 run 48183248739 passed 119 tests, including the proposed distinct client contract. New held server candidate matches claim/heartbeat versions and exact input scope; uses existing canonical job and lease kernel, no second queue. Separate empty dispatch admission relation ties job, input and narrator profile fingerprints to externally verified authority evidence digest, finite expiry, and one-way revocation. No issuer exists and no actual consent is inferred from digest; genuine voice-owner identity, evidence custody and independent verification are prerequisites for any future admission. No runtime execute grant on new methods. Existing claim/heartbeat/failure cannot cross into render jobs; shared exhausted cleanup and owner cancellation remain. The lease kernel and processing row guard check admission independently; ready remains barred. Current producer, exact canonical source/profile/title/text and input digest checked before acquisition/heartbeat, with current producer recheck under job lock. Admission must cover the next 120-second lease. Actual host must stop work on loss/revocation; local cancellation, source phantom inserts and all lock-order/race cases not yet proven. Proof uses rollback-only test grants and fictional admission rows; no real credential, voice, media, signed Auth, or activation. Existing selected-export methods and prior proofs retained. Future work: reviewed real admission issuer and revocation semantics, versioned failure/recovery/atomic output path, matching fixed transport and cancellable native pipeline; no release or activation of this isolated candidate. One admission per job with immutable expiry and no reactivation; reauthorization after revoke/expiry needs a separate reviewed policy, not an edit or silent renewal.

## B4c-3b-2c-1 — held atomic render output completion

Server acquisition exact 9376b4cd889abf54e832ac1620384a21747d396d passed isolated 48186728521 and custody 48186728523. This candidate adds output proposal and separate digest to the same canonical job, allowed only at ready; original pre-render descriptor and input hash remain immutable, old selected-export field remains NULL. A new owner-internal native completion signature carries exact verified output proposal; existing signature delegates NULL output to the same native implementation, preserving old fence. New pre/post fence matches exact job, producer/session, input, plan/grouping, native source and export evidence, timeline lineage and artifact size, checks active lease and dispatch admission, then stores the original native receipt and output proposal/digest in the same transaction as native master/package/artifact writes. Only the nonlogin writer receives the additional narrowly scoped output columns and deterministic encoder execution. No runtime execute grant, new actual admission, actual signed bearer or storage transfer. The raw timeline hash and output media bytes remain trusted receiver assertions (SQL checks metadata and parsed timeline lineage, not raw file serialization or audio); actual signed carrier and independent human review required. Proof uses isolated fictional source/storage metadata and temporary synthetic dispatch grant, tests exact match, stale lease, mismatched output, revocation and rollback injected at final ready update; repeats old native completion proof after installing new code. Next add render-specific failure and exact receipt recovery, cross-language packet and output digest proof, multi-session races including admission revocation and source mutation, trusted completion carrier and genuine voice-use authorization. No release or activation; no reauthorization policy change.

## B4c-3b-2c-2 — held pre-render failure and durable completion recovery

Atomic completion exact ea3c91e07ef1ea5ff832ecb2148e331b9041e562 verified isolated 48191067094 and custody 48191067165; repeated legacy proof fixed only fictional namespace collision. New separately versioned failure and recovery functions use existing canonical row, producer and assignment revision, exact input and attempt lease. Retryable/terminal failure reuses existing kernel; relinquishing an active lease requires current producer/assignment but not continuing voice admission, and does not authorize retry dispatch. Pending recovery requires current source/admission, same active lease and no output persisted; returns no output or receipt, no lease extension. Historical committed recovery requires journaled exact output-proposal SHA, same input/attempt and completed lease digest, current producer/assignment, returns immutable proposal and native receipt; admission revocation after successful completion does not erase a historical receipt or permit any new use. No new runtime grant. Proof uses rollback-only grants and fictional source/metadata and reuses full atomic-completion fixture with additional pending/committed, stale/mismatch, retry/terminal, revocation, ACL and row invariance assertions. A race can conservatively deny recovery; a denial is never permission to regenerate. Client still needs exact versioned recovery/failure validation and durable journal of output proposal SHA before submitting; unknown failure-report commit remains blocked pending explicit reconciliation, not blind replay. Cross-language wire and digest proof, lock-order races, actual trusted carrier, voice-owner consent and physical interruption remain outstanding. No release, activation or real permission.

## B4c-3b-4a — review wait logical lease transition (held)

Transcript Core #2 exact 83d0697c067f54d0d6cb9945cab91987c843265e
run 48212953287 passed 154 tests including actual fictional MP3 encoding.
Canonical review wait cannot be implemented as retry, perpetual heartbeat,
local-only delay, or ready. Existing processing_job_status enum includes
partially_processed but the outbound row constraint does not admit it;
do not repurpose that generic status without a render-specific review
checkpoint and reviewed persistence contract.

Extend the original pure lease kernel (no second engine) with logical
awaiting_review, hold_review (exact current live lease, preserve attempt,
clear lease/expiry, no error or retry), and resume_review (same attempt,
fresh server-generated token and 120s window). Ordinary claim, heartbeat,
failure and exhausted reaping cannot operate on awaiting_review; owner
cancellation can. A real failure after resumed attempt 3 still exhausts.
Four positive and 15 negative deterministic fixtures augment the original
proof; old proof marker remains for existing consumers. No runtime grant,
enum change, row update, endpoint or migration. Existing row apply facade
does not implement these logical transitions and must NOT expose them.

Next persistence design: same canonical render job, render-only immutable
review checkpoint (input digest and exact completed performance evidence,
surrendered lease digest, attempt, review-request time); separate current
independently authorized human selection evidence (exact master/timeline
and review identity, no self-approval). One hold/resume per checkpoint;
repeated suspension must not evade failure limits. Persist/recover exact
hold receipt before clearing the client slot, including unknown commit,
then exclude waiting jobs from normal claim/reap. Resume only through
render-specific trusted source/assignment/producer/voice and selection
fences with fresh DB token distinct from surrendered lease; no legacy
job access. Preserve current selected-export behavior and completion
atomicity. Recheck lease/source/authority at actual completion. Decide
whether to use a new explicit enum state or tightly scoped mapping with
full consumers/constraints census before DDL; no generic status change
in this tranche. Signed selection, expiry/revocation and cancel/review
races, journal recovery, and non-table master support still outstanding.
No source or consent data, production, host, or credentials touched.

## B4c-3b-4b — durable review hold and exact recovery (held)

Prior logical kernel 6ed050f7f75befd4309a4f99da868cb8c50fd33b isolated
48215933634 and custody 48215933655 passed, including 4 positive/15 negative
review cases and existing proofs. Same-row checkpoint stores only review
evidence SHA, surrendered lease SHA, attempt and server request time.
The existing physical partially_processed enum is mapped to logical
awaiting_review only for render jobs by the outbound constraint; old generic
job types retain existing behavior. Exact source/assignment/producer/admission
and live lease required to hold. No attempt increment; no active lease,
retry or completion. Normal claim/reap exclude held jobs. Generic primitive
cannot hold/resume; internal cancellation preserves checkpoint. Historical
recovery matches exact input, attempt, lease digest, review evidence and
current producer/assignment; distinguishes committed hold (including later
cancellation) from still-active not-committed. No voice or dispatch grant
from receipt. Worker-supplied evidence digest is a commitment, NOT actual
media verification or human approval. New endpoints remain ungranted.
Proof is included in already selected render recovery source/proof; no
workflow changes. Full installed-schema and application consumer census,
review evidence construction, resume after independently verified exact
selection, completion fence, admission renewal policy, concurrency and
client journal integration remain gates. No live mutation, credentials,
voice authorization, or publication.

## B4c-3b-4c — exact selection admission, resume and completion fence (held)

Prior exact 19649d2480c35df7a64dffb8b77fa92c76fe112e isolated 48217679404
and custody 48217679403 passed. Add private one-per-job selection admission,
bound to input/review evidence/attempt and immutable selected table timeline,
paused revision, master SHA, human reviewer membership/session and authority
evidence. No runtime or writer table access, issuer or genuine human
approval. Current selection requires current human owner/editor membership
revision/session and expiry/revocation check, as well as existing source,
producer, assignment and dispatch admission. Reuse normal render claim
poll; awaiting_review resumes under server-generated new lease without
incrementing attempt, captures immutable selection evidence on same job.
Subsequent retry increments normally; no repeated review hold/resume.
Historical hold recovery still works after resume, without a new lease.
Every reviewed active lease needs current selection. Crucially, render
completion now requires completed review resumption and exact selected
master/timeline/paused revision at both existing native completion fences;
legacy selected-export unchanged. Prior render-only direct completion now
denied. Existing rollback-only recovery proof extended for missing/wrong/
expired/revoked selection, resume, heartbeat, old lease, changed output,
no duplicate resume, and final atomic completion under resumed lease.
No workflow changes. Exact proof pending. Actual signed human selection
issuer, review evidence construction, dispatch/selection renewal policy
(current immutable expiry can block long waits), cross-language wire,
concurrency, client journal, guarded receiver and protected host tests
remain. The stored selection admission is not proof of human authorization
until a separately authorized carrier exists; no production or live data.

## B4c-3b-4e — current leased stage read (held)

Exact prior b008576f2272f083a95a93a9c3a409bcebd69b1f isolated 48224640579
and custody 48224640553 passed (OUTBOUND_RENDER_REVIEW_RESUME_PASS).
Resolve Transcript Core coordination dependency without altering claim
wire, new queue, or new identity. Fixed read_render_stage_v1 checks exact
workspace/job/input/attempt/lease, assigned worker, current source,
producer, admission, active lease and current reviewed selection under
existing lock order and kernel. Returns grouped_render or selected_export;
latter includes original review attempt/evidence digest and exact existing
selected-master packet, no reviewer private details or new authority.
No row change or lease extension. Waiting, stale or revoked states deny.
Endpoint remains ungranted; tests use rollback-only grant in existing
proof. Exact CI pending. Genuine signed selection and voice issuers and
renewal, protected review evidence delivery, client integration and
completion carrier remain separate gates.
