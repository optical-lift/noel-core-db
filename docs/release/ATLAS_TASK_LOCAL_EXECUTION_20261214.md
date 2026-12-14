# Atlas Task local execution evidence — 20261214012727

This record contains only fictional local test identifiers and hashes. The approved baseline SQL, raw logs, local credentials, and database diagnostics remain on Moonwell's encrypted NoelDevelopment volume.

## Exact source

- Canonical migration version: `20261214012727_shared_atlas_operational_connection_v1`.
- Migration Git blob: `524b1378ada778b7814224ebcf89cc97ddfc0132`; SHA-256: `c3ff1d5f24408b01c71f12cad31a372ab7aa67c1e12b4b71fa0207d23497bb09`. Its bytes were unchanged in the passing tests.
- Original fixture Git blob: `5e94eee9ef01829baa4af4e30d9df51ef66de689`; original validation Git blob: `6b27ae5f3b6269b6b7a64fbdc57577f823eed7ee`.
- Tested corrected fixture SHA-256: `438c99a8a70d1a1dd5bd475d7452a719faab281feac72c83398c06875e3d61db`; tested corrected validation SHA-256: `17dd28f45c26e4f833f7e355c3aae3550ccbeeb6465e967d4c5e6cf2ede21dea`.

## Local setup and result

- Independently approved schema-only fictional baseline v3 manifest SHA-256: `c523dadc4cd1b6620e01d774ce0c1d5b56659d1553b9243139045a244c210970` (verifier passed).
- Pinned Supabase CLI `2.116.0`, local PostgreSQL 17, a random disposable database/API port, and the current canonical clone harness with the merged worker-owner restoration corrections. No existing local Supabase environment was modified.
- The fictionalized baseline changes source hashes in four unrelated SK101 functions. The disposable candidate restored those exact functions from reviewed Noel migration blobs `54ae5e06377a229530807f01a4878bc52ff4a8f7` and `8b1d9fff57ba821a0302cc156070f0a0eb9cb2d7` before applying the unmodified Task migration. Combined local candidate SHA-256: `b31c6741d3f3b4f5a3c49593be99ae0c84ce9c4415e405c87cf9d55091bc87a8`.
- Final independent disposable restore: **PASS** for migration, fictional fixture, PostgreSQL postconditions, Atlas HTTP handler, private Site worker transport, and zero introduced schema lint findings. The final retained private receipt reports `result=PASS`; its input hashes match the files above.

The PostgreSQL checks exercised creation, positive search, retrieval, edit and reschedule, completion and reopening, eligible removal, Work-linked removal denial, cross-Person read/search/edit/completion isolation, invalid and revoked credential denial, canonical row readback, and native authenticated RPCs. The test-only Auth context used a fictional Auth user and disposable Personal Atlas access grant; no application adapter set Auth claims.

The HTTP checks sent loopback requests through the Atlas handler and through the private Site worker to the handler, with local PostgREST as the fixed RPC facade. They exercised context discovery, Task search and retrieval, creation, editing and rescheduling, completion and reopening, eligible removal, canonical database readback, and invalid/revoked credential denial. The Site and Atlas validators were corrected to accept the database's exact search contract, which has no `ok` field. SK101 transport suites remained passing. No production URL, credential, data, or database was used.

## Release boundary

The earlier [protected run 49196441968](https://github.com/optical-lift/noel-core-db/actions/runs/49196441968) failed during then-current role restoration before candidate execution. Noel #3690 and #3692 are merged on current main and address this infrastructure boundary. This local result is not a current-production-schema protected validation, production installation, credential activation, Atlas deployment, or Site deployment. Those gates remain separate and owner-held where required.
