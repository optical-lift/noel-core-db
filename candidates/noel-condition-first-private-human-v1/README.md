# Private human Condition-First Observatory v1

Status: held source candidate. No production release or actual human-data admission.

## Purpose and custody

Extend the existing Noel study, subject and condition-observation authorities with a separately admitted human observation scope. The original blanket study-level prohibition becomes an explicit active private human scope. Human subject participation requires separate explicit consent, not merely study approval. Existing fixture and nonhuman lanes, canonical study IDs, nonhuman permanent identities, and research law remain intact.

No cross-domain identity join, Atlas or Titus access, publication, new connector, public API, diagnostic authority, inferred function assignment, or permission to intervene is introduced. The existing study checks against hidden-state inference and celestial-human diagnosis remain mandatory. Human identities are study-local pseudonymous keys, not animal/plant identities or public Persons. The existing connected authorized server-side research operator is sufficient for ordinary DML once release and case admission have passed. No additional browser/service-role grants. These are database-owner custody surfaces, not a delegated public human-subject enrollment system.

## Data model

- Existing `draft.condition_first_observatory_studies`: new active private human observation status with explicit human authorization, never automatic. Admission starts with an empty designed/registered study. Prior fixtures and nonhuman observations cannot be reclassified.
- `draft.condition_first_human_study_admissions_v1`: dated authorization and one-way referenced revocation; observation-only.
- `draft.condition_first_human_subject_consents_v1`: dated, study-local subject consent and one-way revocation. No inferred consent from birth details, study affiliation or observed activity.
- Existing `draft.condition_first_observatory_subjects`: canonical subject record, with unassigned function and no nonhuman living identity.
- Existing `draft.condition_first_observatory_condition_observations`: locked explicitly timed raw self-report, observer report or measurement records, without permitting inference or assigning function. Separate correction/testimony records preserve prior evidence.
- `draft.condition_first_human_packets_v1`: private companion source custody for readings, profiles, questionnaire instruments, responses, follow-up, observations, adjudication, method revisions, coordinate verification, weekly reviews and linked corrections. This is not an alternative operation-authorization engine. Source text and structured payload remain separate from actual observed conditions; no automatic mapping from text to condition, diagnosis or intervention.

Same-study, same-subject, same-local-day packet links preserve reading → questionnaire → response → follow-up → response and adjudication. Parent-kind guards preserve lineage; baseline questionnaires can be independent of readings. Stable record keys prevent accidental duplicate intake. A later correction refers to the original without rewriting it. Source temporality, fidelity, event time, recording time and target date are distinct. Database-assigned recording time cannot be backdated by an insert. Prospective coverage starts no earlier than actual registration, only for a contemporaneous exact/structured reading and before recorded outcomes for that day. This is a custody guarantee, not proof of actual blinded collection or prediction validity. Source recovery is retrospective and must never be mislabeled prospective. Study/subject locks serialize packet and raw observation admission with revocation; proposed prospective registration must not follow recorded outcomes.

## Ordinary conversational workflow after release

1. Read the registered study and verify current study authorization, participant consent, role boundary and source context. Record a private study admission and subject consent only from actual explicit owner/participant authorization. Use a study-local pseudonym and protected source locator. Activate the study, insert its canonical subject. No personal values belong in Git.
2. Read the most recent paired records ordered by target date, recorded_at and packet_id. Retain all source versions and nulls. Retrieve the existing Noel methodology spec and relevant celestial research trail.
3. Add exact reading text and hypothesis/condition predictions to a reading packet before outcome collection; record verified astronomical coordinates separately from historical interpretations, and preserve uncertainty. For genuine prospective coverage use the database's current time and a future coverage boundary within the target local day. If it has already happened, record the reading as retrospective, with the actual source fidelity.
4. The following day append the full questionnaire (including negative/null/unknown choices), exact responses, further question/answer pairs and adjudication. Use the original target date and matching timezone even though collection happens later. Do not rewrite a source packet or upgrade summaries to verbatim.
5. Record actual manifestations, self-report, dates and source evidence in the existing condition-observation table when appropriate. Keep reading interpretations and inferred formation candidates in analysis packets, never as raw observed facts. Treat formation, manifestation and recognition as distinct candidate time coordinates. Preserve unsupported and contrary observations.
6. Every seven observed days append a weekly review with referenced packet IDs, competing hypotheses, predeclared failure criteria and comparison/control limitations. No promotion based on correspondence alone. A celestial marker is not evidence of hidden state, diagnosis or operation authority.
7. Verify inserts, lineage, consent, before/after row counts and unchanged production migration ledger. Use normal private transactions; no routine migrations or private source text in Git.

Example retrieval (parameters, not actual case data):
```sql
SELECT packet_id, target_date, timezone_name, record_kind, record_key,
       parent_packet_id, source_reference, source_fidelity, source_temporality,
       source_event_at, recorded_at, prospective_from, body_text, structured_payload
FROM draft.condition_first_human_packets_v1
WHERE study_id = :study_id AND subject_id = :subject_id
ORDER BY target_date, recorded_at, packet_id;
```

Revocation prevents further intake but does not silently delete history. Retention/disposition, a re-consent/reopening workflow and individual-level access outside the owner connection require a separately reviewed extension. No clinical or research intervention authority is implied. Explicit consent and ordinary source hygiene are still operator duties; arbitrary free text cannot be mechanically proven true or nonidentifying by SQL.

## Validation and release

Candidate includes structural/private privilege checks and synthetic positive/negative behavioral tests, including exact pairing, cross-subject/date denial, backdating, append-only history, revoked consent/study denial, fixture disguise, human/nonhuman separation, and existing fixture/nonhuman compatibility. All synthetic test rows execute only on a disposable loopback production-shaped clone and roll back. No real human data is in any candidate or test.

1. Owner reviews exact candidate source and ordinary CI; source-only admission under existing Noel rules.
2. Owner opens the canonical migration generation request (Noel lane, migration name `noel_condition_first_private_human_v1`) using the merged immutable candidate and these three candidate paths.
3. Generated source is separately reviewed and protected clone validation requested on exact migration/fixture/validation pins. Source admission is not production authorization.
4. Only after successful protected clone proof and exact owner approval may the governed production release run. Verify receipt/source equality, structure, privacy, existing-data invariance and ordinary owner read/write path.
5. Admit actual private study and subject by ordinary DML, then ingest the prior paired journal as retrospective evidence with exact source fidelity. Verify completeness before claiming operational migration.

No direct production DDL, no fixture disguise, no application access changes, no public/private research bodies in Git.
