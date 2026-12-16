# Atlas Los Domos operational pilot — production candidate package

This is the migration-generation input for the existing Atlas release lane. It composes the exact accepted Atlas pilot source candidates in `source-pins.json`; all source-specific preimage assertions remain. Only each source file’s outer `BEGIN`/`COMMIT` pair is removed so the generated migration has one transaction boundary. This is not a renamed or copied `integration.sql`.

The `atlas` lane owns the changed operational pilot schemas and operations. The migration reads canonical Reality Person/responsibility and Ledger sources without changing those owners or seeding relations. It grants no Principal root, Organization membership, purchase, entitlement, Work or pilot authority.

The production candidate has no fixture, synthetic account, signed-probe setup, browser test, evidence row, or authority row. `postconditions.sql` is clone-only validation. Fictional fixtures, signed probes, the browser journey, and the disposable runner remain separate. The generation request must use `fixture_path: none`. The first-time Person admission source is intentionally excluded because David’s admission is assigned separately; this candidate requires an already admitted canonical Person.

This source still cannot activate a real pilot by itself. It requires a separately admitted exact `institutional_pilot_operations` Reality relation and three independently reviewed evidence objects for governance, operating model, and runtime proof. Existing Foundry intake and custody review preserve and review material but do not admit that exact scoped relation. No authority row is seeded here.

Use `.github/workflows/migration-source-generation.yml` after this candidate commit is merged to canonical `main`; then validate the generated exact version through `.github/workflows/production-schema-clone-validation.yml`. Neither workflow installs the migration. Production release remains a separate owner-controlled request.
