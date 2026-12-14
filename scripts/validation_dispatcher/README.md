
# Unprivileged protected-validation dispatcher prototype

This prototype separates admission, schema acquisition, and disposable candidate execution. It is not installed in Noel's protected workflow and grants no protected or production authority.

## Contract

- A package contains only `manifest.json`, pinned migration/fixture/proof files, and a detached owner signature. The manifest has a closed, typed schema; no executable path, shell, URL, environment override, or arbitrary argument is accepted.
- The package digest covers the canonical manifest and exact file bytes. Admission verifies each SHA-256 and an Ed25519 signature over the digest using an externally provisioned owner public key. Admitted bytes are copied into a content-addressed read-only directory.
- Schema acquisition is an independent operation. Its caller may use the protected credential boundary, but the resulting immutable role/schema snapshots are data-only inputs. Candidate execution receives no production credentials.
- Dispatch takes a global advisory file lock, verifies the signed package and snapshot digests again, then invokes one fixed executor interface. Receipts are append-only JSON records with package, snapshot, runner, outcome, and timestamps.
- The PostgreSQL executor parses package SQL with a PostgreSQL grammar parser and rejects transaction-control AST nodes, psql backslash commands, and server-side COPY statements before opening the execution path. The fixed psql `--single-transaction` boundary remains in force; an actual synthetic PostgreSQL integration exercises SQL transaction escape attempts and confirms rollback/state preservation.
- The prototype executor deliberately stops at a fixed dry-run boundary unless a separately reviewed disposable-clone backend is configured. It never evaluates a manifest-supplied command.

## Running the demonstrations

```sh
python3 -m unittest -v
```

The tests create fictional keys, a SQL candidate, and fixture bytes in temporary directories. They prove exact-package admission, tamper and signature rejection, serialized dispatch, receipt persistence, and that the fixed executor receives no production-secret environment variables.

## Transition path

Keep schema/role snapshot acquisition inside the existing protected environment and retain its owner-authored issue gate, production environment approval, serialized GitHub Actions concurrency, immutable artifact upload, and current fixed clone harness. Once reviewed, the protected workflow can call an immutable admitted-package resolver and pass its verified package plus exported snapshot artifact to the existing harness. Adoption requires security review and exact workflow authorization; this prototype does not replace those gates.

