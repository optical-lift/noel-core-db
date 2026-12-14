# Moonwell completed-production verification — local operator entrypoint

This is a source-only operator path. It is not an installed service, queue, or new credential issuer. Use the existing dedicated standard Mac service account, approved signed worker and Keychain helper, FileVault, and login session. The helper and read-only preflight are recovered unchanged from the held host source. A reviewed direct database connection to the fixed Noel project requires a trusted CA and network reachability; no pooler or alternate project fallback is introduced.

The private configuration is service-owned mode 0600 and contains exactly these **non-secret** fields: serviceUser, workerExecutable, keychainHelper, privateSpoolRoot (existing 0700 directory), publishableKey (sb_publishable_), databaseRootCert. Paths are absolute. Do not put passwords or access/refresh tokens here. The existing Keychain must already contain the restricted callback credential and the selected producer session under the established names. This entrypoint does not provision them or renew an expired session. Do not run as root or as a personal administrator.

From the reviewed repository checkout:

    python3 -m host.moonwell.verify_completed_intake --config /absolute/private/config.json preflight

Preflight is read-only and does not retrieve a credential or contact production. After separate host approval and a signed producer's exact intake transfer:

    python3 -m host.moonwell.verify_completed_intake --config /absolute/private/config.json --session SESSION_UUID --intake INTAKE_UUID originals

Then use the producer UI to bind the exact established Work / Expression / Edition. With the same current producer session:

    python3 -m host.moonwell.verify_completed_intake --config /absolute/private/config.json --session SESSION_UUID --intake INTAKE_UUID structure

Originals verifies only missing current custody receipts and reconciles all originals. Structure measures the current signed original media and uses the existing restricted callback. Neither admits, publishes, or grants distribution rights. Resume in the producer UI for explicit admission and publishing. Host needs Python with psycopg, ffmpeg and ffprobe already installed. No secret values or private media belong in Git or diagnostics. If preflight fails, stop; do not bypass the gate. Actual host signing identity, Keychain ACLs, session provisioning and connectivity must be confirmed on the physical Mac before any real run.
