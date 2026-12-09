# Teaching media and live delivery contract — held design draft

**Disposition:** proposal only. This document defines no schema, function, endpoint, grant, provider, storage object, live room, or runtime behavior. No protected execution, migration, or release is authorized by this draft.

## Sources checked

| Concern | Exact source | What it establishes |
|---|---|---|
| Exact schedule-to-Class association | Noel #3427 head `839b36dc9dfcfb6aab47998875ceb0ba295d1bad`, [candidate.sql](https://github.com/optical-lift/noel-core-db/blob/839b36dc9dfcfb6aab47998875ceb0ba295d1bad/candidates/shared-teaching-offering-occurrence-v1/candidate.sql) | `atlas.teaching_offering_class_occurrence_bindings` ties an Offering, canonical Ledger, sealed course version/snapshot/unit revision, materialized occurrence, session number, and delivery kind. It checks current delivery authority and an active Ledger occurrence binding. Its learner discovery returns no media carrier. |
| Teacher appointment, learner admission and consent | Noel #3398 head `4e0585e1db414365db3f4fd957548cb64acf2d9b`, [participation.sql](https://github.com/optical-lift/noel-core-db/blob/4e0585e1db414365db3f4fd957548cb64acf2d9b/candidates/shared-titus-institution-delivery-rights-v1/participation.sql) | Append-only appointment/participation events. `atlas.current_titus_offering_admission_v1` checks an accepted, non-withdrawn admission; `atlas.current_titus_offering_teacher_v1` resolves an accepted, non-revoked teacher appointment; `atlas.require_titus_offering_participation_v1` requires the open Offering, current delivery right, exact teacher and learner offers, learner acceptance by the named learner, no later withdrawal/revocation, and current admission. |
| Class issuance | Noel #3398 head, [classroom_issuance.sql](https://github.com/optical-lift/noel-core-db/blob/4e0585e1db414365db3f4fd957548cb64acf2d9b/candidates/shared-titus-institution-delivery-rights-v1/classroom_issuance.sql) | `public.shared_teaching_institution_unit_issue_self_api_v1` issues an exact sealed Unit/snapshot under an accepted Offering participation scope; `atlas.teaching_course_private_study_unit_decisions` records current unit authorization. |
| Learner Class read | Noel #3398 head, [classroom_discovery.sql](https://github.com/optical-lift/noel-core-db/blob/4e0585e1db414365db3f4fd957548cb64acf2d9b/candidates/shared-titus-institution-delivery-rights-v1/classroom_discovery.sql) | `atlas.require_institution_study_invitation_v1` re-resolves the current Offering participation scope before allowing institutional study; the sealed Unit read is scoped by current invitation and exact issued Unit/snapshot. |
| Custodied recording lineage | Noel main source at `a4484c8c49decf51f8e03e7808e19413fb8cf4af`, [candidate.sql](https://github.com/optical-lift/noel-core-db/blob/a4484c8c49decf51f8e03e7808e19413fb8cf4af/candidates/shared-listening-delivery-artifact-v1/candidate.sql) | `transcript_core.delivery_package_artifacts` immutably binds an existing package to a distinct `transcript_core.assets` row with artifact hash/size and master/export receipt hashes. Its trigger checks package, production, master, profile, workspace and generated-render lineage. This is listening-artifact lineage, not Teaching authorization. |
| Private generated-object verification | Noel main source at the same commit, [canonical_native_private_listening_completion_v1.sql](https://github.com/optical-lift/noel-core-db/blob/a4484c8c49decf51f8e03e7808e19413fb8cf4af/candidates/shared-listening-delivery-artifact-v1/canonical_native_private_listening_completion_v1.sql) | The internal completion source verifies exact private object identity/version, bucket, metadata, size, path and current signed workspace session before it records the native asset/package lineage. It never sets publication approval true. |

The #3427 and #3398 sources are held candidates, not evidence of protected database execution or production release. The Transcript Core listening source only answers how a generated private listening artifact is custodied. None of these contracts currently binds that artifact to a Teaching Class or grants a learner stream.

## Recorded delivery: proposed sequence

The logical contract can be specified without selecting a transport provider. Its implementation must remain blocked until the source-owned Class-to-asset binding and a private byte-serving route are approved.

1. **Teacher prepares and custodies a recording.** Reuse Transcript Core's existing authored-original, production/master, delivery-profile/package, generated-asset, and `delivery_package_artifacts` lineage. The source work preserves exact storage object version evidence and keeps the recording private. The original sealed Class remains unchanged.
2. **A separate source operation binds the artifact to exact teaching material.** The binding must reference the tuple already present in the #3427 occurrence/Class relation: `offering_id, course_version_id, snapshot_id, unit_id, unit_revision_id`; then reference the already-custodied `delivery_package_id, asset_id, artifact_sha256`, and exact verified object identity/version. It must not infer the association from a title, filename, URL, session label, or matching text.
3. **Before issuing a stream receipt, resolve current learner authority.** Re-run `atlas.require_titus_offering_participation_v1(offering_id, teacher_offer_id, learner_offer_id)`, then verify the exact current issued Unit decision, snapshot and revision, active Offering delivery right, active occurrence/Class association, and immutable package/artifact lineage. A missing, withdrawn, revoked, stale, cross-Offering, wrong-revision or changed-object condition denies the request.
4. **Return only an opaque, short-lived, learner-scoped receipt.** The receipt is bound to the exact Offering, learner offer, Class revision, asset and object version, and has an expiry. It contains no reusable public/permanent media URL. A future same-origin Titus delivery route must validate the receipt and current authority again as it serves each bounded request/segment; revocation must stop subsequent reads. The exact expiry maximum, receipt format, byte-range policy, and server-side transport are implementation decisions that need an owning contract.
5. **Keep authority distinct.** A successful package export is not publication approval. Asset custody is not Class issuance. Class issuance is not media entitlement. Possession of a receipt is not a permanent grant.

### Missing authority relation

No existing relation/function in the inspected source links `transcript_core.delivery_package_artifacts` (or an exact verified asset version) to `atlas.teaching_offering_class_occurrence_bindings` or its sealed Class tuple. This relationship requires an explicitly reviewed Source-of-Truth decision: which canonical source owns it, whether binding is at Offering+Class edition, Offering+specific occurrence, or both, and how replacing/superseding a recording is represented without mutating either the Class Original or existing artifact lineage.

A second missing contract is the same-origin private stream operation that can turn the authorized exact binding into short-lived byte access while preserving immediate revocation semantics. No such learner playback route or stream-receipt function is identified in these sources. Do not implement by exposing `storage_path`, a permanent object URL, a general signed URL, or the existing audiobook player without a new authorized route.

## Live Q&A: proposed boundary

The #3427 relation already provides an exact occurrence associated with an Offering and sealed Class. It does not establish a meeting. An occurrence is a time-bound scheduled event; a meeting carrier is a separate authority-bearing source, and a join capability is a scoped, revocable access projection.

A future learner join projection would need to resolve, in order:

- the exact active Offering/occurrence relation and current scheduled session;
- the learner's current accepted participation and non-withdrawn admission through the existing Offering resolver;
- an independently authorized, active Atlas meeting carrier already linked to that occurrence;
- current meeting-specific participation/join authority and any revocation state.

It could return a learner-scoped, short-lived, revocable join capability only after those checks. It must not return provider identifiers or permanent join links to general schedule discovery. The provider-specific join action, if any, belongs behind Atlas's governed meeting carrier.

### Missing authority relation

No existing meeting carrier relation, occurrence-to-meeting binding function, or learner-scoped join/revocation operation was identified in the inspected Atlas/Noel source. Therefore this draft does not name a meeting table, fabricate a meeting ID, or propose an insert shape. The unresolved authority dependency is an Atlas source contract identifying the canonical meeting carrier and its owner, permitted join operation, attendee authority, revocation semantics, and occurrence-linking rule. Until that is identified, Titus can show an unavailable state only.

## Review boundary

This document is a contract draft only. It changes no existing Originals, issues no delivery right, accepts no media or meeting URLs, adds no storage/provider dependency, creates no live schedule or room, and has no executable path. Any later implementation must begin from the exact unresolved authority decisions above and receive its own source review, tests, and protected validation where required.
