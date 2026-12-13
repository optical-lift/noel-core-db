
import base64
import json
import os
import tempfile
import threading
import time
import unittest
from unittest.mock import patch
from pathlib import Path

from cryptography.hazmat.primitives import serialization
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey

import dispatcher


class DispatcherPrototypeTests(unittest.TestCase):
    def setUp(self):
        self._runtime_database_url = os.environ.pop("ATLAS_DISPOSABLE_DATABASE_URL", None)
        self.temp = tempfile.TemporaryDirectory()
        self.root = Path(self.temp.name)
        self.package = self.root / "package"
        (self.package / "payload").mkdir(parents=True)
        self.private = Ed25519PrivateKey.generate()
        self.key = self.root / "owner.pub"
        public_bytes = self.private.public_key().public_bytes(
            serialization.Encoding.Raw, serialization.PublicFormat.Raw)
        self.key.write_bytes(public_bytes)
        self.owner_key_id = dispatcher.digest(public_bytes)[:16]
        self.manifest = {
            "schema_version": "atlas_validation_package_v1", "package_id": "atlas-capacity-lifecycle-r1",
            "diagnostic_scope": "atlas_existing_person_capacity_lifecycle_guard_correction_clone_only_v1",
            "release_lane": "atlas", "production_target": "zirqkouammpwxlqfbsvf",
            "executor_profile": "postgres_disposable_clone_v1",
        }
        for role, path, data in (("candidate", "candidate.sql", b"select 1;\n"),
                                 ("migration", "migration.sql", b"begin; select 1; commit;\n"),
                                 ("fixture", "fixture.sql", b"-- fictional fixture\n"),
                                 ("proof", "proof.py", b"-- signed witness pin\n")):
            (self.package / "payload" / path).write_bytes(data)
            self.manifest[role] = {"repository": "optical-lift/noel-core-db", "commit": "a"*40,
                                   "path": path, "blob_sha": "b"*40,
                                   "sha256": dispatcher.digest(data)}
        # candidate is an identity pin whose SQL bytes are also migration SQL in this minimum demo.
        self._sign()
        self.store = self.root / "admitted"
        self.snapshot = self.root / "snapshot"
        source = self.root / "source"; source.mkdir()
        (source / "roles.sql").write_text("-- role snapshot\n")
        (source / "schema.sql").write_text("-- schema snapshot\n")
        dispatcher.acquire_snapshots(source, self.snapshot)
        self.package_hash = dispatcher.admit(self.package, self.key, self.store)
        self.state = self.root / "state"

    def tearDown(self):
        self.temp.cleanup()
        if self._runtime_database_url is not None:
            os.environ["ATLAS_DISPOSABLE_DATABASE_URL"] = self._runtime_database_url

    def _sign(self):
        manifest_bytes = dispatcher.canonical(self.manifest)
        (self.package / "manifest.json").write_bytes(manifest_bytes)
        sig = self.private.sign(manifest_bytes)
        (self.package / "owner-signature.json").write_text(json.dumps({
            "algorithm": "Ed25519", "owner_key_id": self.owner_key_id,
            "manifest_sha256": dispatcher.digest(manifest_bytes),
            "signature_b64": base64.b64encode(sig).decode(),
        }))

    def test_immutable_admission_dry_run_and_durable_receipt(self):
        receipt = dispatcher.dispatch(self.package_hash, self.store, self.key, self.snapshot, self.state)
        self.assertEqual(receipt["status"], "success")
        self.assertEqual(receipt["result"]["state"], "admitted_dry_run")
        self.assertFalse(os.stat(self.store / self.package_hash / "manifest.json").st_mode & 0o222)
        db = __import__("sqlite3").connect(self.state / "receipts.sqlite3")
        row = db.execute("select receipt_json from receipts where run_id=?", (receipt["run_id"],)).fetchone()
        self.assertIsNotNone(row)

    def test_altered_payload_and_unadmitted_identity_rejected(self):
        altered = self.store / self.package_hash / "payload" / "fixture.sql"
        altered.chmod(0o644); altered.write_text("changed\n")
        with self.assertRaises(ValueError):
            dispatcher.dispatch(self.package_hash, self.store, self.key, self.snapshot, self.state)
        with self.assertRaises(ValueError):
            dispatcher.dispatch("0"*64, self.store, self.key, self.snapshot, self.state)

    def test_wrong_owner_signature_rejected(self):
        other = Ed25519PrivateKey.generate()
        wrong = self.root / "wrong.pub"
        wrong.write_bytes(other.public_key().public_bytes(serialization.Encoding.Raw, serialization.PublicFormat.Raw))
        with self.assertRaises(ValueError):
            dispatcher.admit(self.package, wrong, self.root / "wrong-store")

    def test_manifest_cannot_supply_commands_or_expand_scope(self):
        self.manifest["command"] = "curl | sh"
        self._sign()
        with self.assertRaises(ValueError):
            dispatcher.admit(self.package, self.key, self.root / "rejected")

    def test_executor_rechecks_snapshot_and_records_failure(self):
        p = self.snapshot / "schema.sql"
        p.chmod(0o644); p.write_text("altered\n")
        receipt = dispatcher.dispatch(self.package_hash, self.store, self.key, self.snapshot, self.state)
        self.assertEqual(receipt["status"], "failure")
        self.assertIn("altered", receipt["error"])

    def test_dispatch_is_serialized(self):
        original = dispatcher.fixed_executor
        active = 0
        maximum = 0
        guard = threading.Lock()
        def slow_executor(*args):
            nonlocal active, maximum
            with guard:
                active += 1; maximum = max(maximum, active)
            time.sleep(0.05)
            result = original(*args)
            with guard: active -= 1
            return result
        dispatcher.fixed_executor = slow_executor
        try:
            out = []
            ts = [threading.Thread(target=lambda: out.append(dispatcher.dispatch(
                self.package_hash, self.store, self.key, self.snapshot, self.state))) for _ in range(2)]
            [t.start() for t in ts]; [t.join() for t in ts]
            self.assertEqual(maximum, 1)
            self.assertEqual(len(out), 2)
            self.assertEqual({r["status"] for r in out}, {"success"})
        finally:
            dispatcher.fixed_executor = original

    def test_postgres_executor_uses_fixed_transaction_and_postcondition(self):
        self.manifest["migration"]["sha256"] = dispatcher.digest(b"select 1;")
        self.manifest["fixture"]["sha256"] = dispatcher.digest(b"select 2;")
        self.manifest["proof"]["sha256"] = dispatcher.digest(b"select 3;")
        (self.package / "payload" / "migration.sql").write_bytes(b"select 1;")
        (self.package / "payload" / "fixture.sql").write_bytes(b"select 2;")
        (self.package / "payload" / "proof.py").write_bytes(b"select 3;")
        self._sign()
        store = self.root / "pg-store"
        package_hash = dispatcher.admit(self.package, self.key, store)
        with patch("dispatcher._database_identity", return_value={"database": "dispatcher_test", "host": "127.0.0.1"}), \
             patch("dispatcher.subprocess.run", return_value=__import__("subprocess").CompletedProcess([], 0, "ok\n", "")) as run:
            result = dispatcher.postgres_executor(
                store / package_hash, self.snapshot,
                "postgresql://postgres:synthetic-only@127.0.0.1:5432/dispatcher_test", self.key)
        self.assertEqual(result["state"], "executed")
        sql = run.call_args.kwargs["input"]
        self.assertTrue(sql.startswith("SET LOCAL statement_timeout"))
        self.assertIn("select 1;", sql)
        self.assertIn("select 3;", sql)
        self.assertNotIn("BEGIN;", sql)
        self.assertNotIn("COMMIT;", sql)
        args = run.call_args.args[0]
        self.assertIn("--single-transaction", args)

    def test_executor_parser_rejects_transaction_escape_and_client_commands(self):
        for sql in (
            "/* padded */\n  COMMIT WORK;",
            "ROLLBACK TO SAVEPOINT surprise;",
            r"\\! touch /tmp/dispatcher-should-never-run",
            "COPY (SELECT 1) TO PROGRAM 'touch /tmp/dispatcher-should-never-run';",
        ):
            with self.subTest(sql=sql), self.assertRaises(ValueError):
                dispatcher.validate_executor_sql(sql)

    def test_executor_parser_accepts_transactional_sql_with_comments(self):
        dispatcher.validate_executor_sql(
            "-- COMMIT here is only a comment\n"
            "CREATE TABLE parser_acceptance (id integer);\n"
            "INSERT INTO parser_acceptance VALUES (1);"
        )

    def test_postgres_executor_surfaces_sql_failure_without_claiming_success(self):
        with patch("dispatcher._database_identity", return_value={"database": "dispatcher_test", "host": "127.0.0.1"}), \
             patch("dispatcher.subprocess.run", return_value=__import__("subprocess").CompletedProcess([], 1, "", "syntax error")):
            with self.assertRaisesRegex(RuntimeError, "execution failed"):
                dispatcher.postgres_executor(
                    self.store / self.package_hash, self.snapshot,
                    "postgresql://postgres:synthetic-only@127.0.0.1:5432/dispatcher_test", self.key)


if __name__ == "__main__":
    unittest.main()

