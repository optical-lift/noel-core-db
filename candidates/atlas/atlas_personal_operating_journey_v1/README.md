# Current-capacity native Person planning package

This source package serves **Understand my day** and **Prepare for the future** by making existing native plan transitions and cumulative nominal capacity evidence available on the installed extraction-aware Person capacity foundation. It does not replace the existing Today Notebook experience.

## Ordered migration source

- `01_native_plan_transition_consolidation.sql` is the accepted five-entrance plan transition source, Noel #3420 commit `77b2ecb2e4635fe5ebb8f02d198bcf1a2794956e`, blob `2554236737e7dba3c6b6167745ce89c338cdcaec`.
- `02_cumulative_nominal_planning_evidence.sql` is the accepted nominal evidence source, Noel #3434 commit `c28c90e249c2ec902c7b1fbe9552188a9f8e9cd4`, blob `619bd89edf7a3535b68f32f9fea33c05519910c1`.
- `03_canonical_native_person_planning.sql` is the byte-for-byte concatenation of files 01 then 02. The candidate source-contract job checks exact equality and parses the composite SQL.

The accepted fixture is `candidates/atlas-native-work-edit-date-unified-release-20261030/fixture.sql`, blob `78a163e06573a85fbdaf7c4e62dfbd0dfe4ccd5d`.

## Current-schema acceptance

Each owner request executed on its own current-schema disposable clone, preserving validator isolation:

- Baseline parity: run [49121739531](https://github.com/optical-lift/noel-core-db/actions/runs/49121739531), artifact [16679163613](https://github.com/optical-lift/noel-core-db/actions/runs/49121739531/artifacts/16679163613) — success.
- Consolidated parity: run [49122769830](https://github.com/optical-lift/noel-core-db/actions/runs/49122769830), artifact [16680137562](https://github.com/optical-lift/noel-core-db/actions/runs/49122769830/artifacts/16680137562) — success.
- Cumulative nominal evidence: run [49121762690](https://github.com/optical-lift/noel-core-db/actions/runs/49121762690), artifact [16679249468](https://github.com/optical-lift/noel-core-db/actions/runs/49121762690/artifacts/16679249468) — success.

All three clone runs reported zero candidate-introduced schema lint errors; 14 pre-existing findings remained unchanged. Preserve historical pre-capacity receipts #48186844262, #48188640808, and #48215763881 as evidence for their exact earlier source and schema.

## Meaning and release boundary

The cumulative reader reports nominal duration exclusions, unknown durations, and overlaps. It does not prove actual fit, reserve capacity, authorize placement, or schedule Work. Fit, arbitration, governed placement, concurrency/replay, execution, Actual, Result, and recalculation remain future operating work to connect to the existing Today encounter.

This is a source candidate only. It is not an installed migration and does not authorize release. Next, generate the exact canonical migration through the governed source-generation workflow, validate that generated package on a disposable current-schema clone, and obtain the separate owner release decision before any installation.
