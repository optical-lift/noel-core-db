# Exact held validation request

Title: Production schema validation request: Shared Titus Person-first signed clone

```
diagnostic_scope: shared_titus_person_first_clone_only_v1
release_lane: shared
production_target: zirqkouammpwxlqfbsvf
candidate_sha: 6657188ba6be652ce13ce90de9d0e1497537898c
candidate_blob: 9ad770c5628bfa4904da2c0bb32b3d35bf237940
postconditions_blob: f2d4872647df558a14ed2ff75683316c9415e2a6
signed_witness_blob: 49c5a7a1cde16d9305462bf4ca2ac6b7c01832e9
```

This request permits a protected schema-only disposable clone, not a release. Exact component, worker, original verifier, and signed fixture source pins remain enforced. The released intake and publication Storage policies are restored from their exact source before the candidate runs; no production data copied. Successful fixture receipt is required. Separate numbered migration generation and production authorization follow only after integrated acceptance.
