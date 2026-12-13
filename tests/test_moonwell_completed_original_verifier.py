import hashlib
import io
import json
import unittest
from unittest.mock import Mock
from pglast import parse_sql
from pathlib import Path

from host.moonwell.completed_original_verifier import (
    SignedCompletedIntakeStorage, CompletedOriginalVerifier, SessionUnavailable,
    _CHUNK, _snapshot,
)

INTAKE = "00000000-0000-4000-8000-000000000001"
SLOT = "00000000-0000-4000-8000-000000000002"
WORKSPACE = "00000000-0000-4000-8000-000000000003"
ASSET = "00000000-0000-4000-8000-000000000004"
DATA = b"original bytes" * 200000
SHA = hashlib.sha256(DATA).hexdigest()
SNAP = {
    "contractVersion": "titus_completed_intake_verification_snapshot_v1",
    "intakeId": INTAKE, "slotId": SLOT, "personId": ASSET,
    "workspaceId": WORKSPACE, "bucket": "transcript-core-completed-productions",
    "path": WORKSPACE + "/completed-intake/" + INTAKE + "/" + SLOT,
    "objectId": ASSET, "objectVersion": "fictional-version-1",
    "sha256": SHA, "byteSize": len(DATA), "mimeType": "audio/mp4",
    "publicationApproved": False,
}
RECEIPT = {
    "contractVersion": "titus_completed_intake_asset_receipt_v1",
    "intakeId": INTAKE, "slotId": SLOT, "assetId": ASSET, "sha256": SHA,
    "byteSize": len(DATA), "publicationApproved": False,
}


class Response(io.BytesIO):
    status = 200
    headers = {}
    def read(self, n=-1):
        if n < 1 or n > _CHUNK:
            raise AssertionError("readback must be bounded")
        return super().read(n)


class CompletedOriginalTest(unittest.TestCase):
    def test_bounded_byte_exact_readback(self):
        opener = Mock()
        opener.open.return_value = Response(DATA)
        storage = SignedCompletedIntakeStorage("http://127.0.0.1:55321", "fictional-key", opener=opener)
        self.assertEqual(storage.readback("fictional-token", SNAP), (SHA, len(DATA)))
        request = opener.open.call_args.args[0]
        self.assertIn("/storage/v1/object/authenticated/transcript-core-completed-productions/", request.full_url)
        self.assertEqual(request.get_header("Authorization"), "Bearer fictional-token")
        for payload in (DATA[:-1], DATA + b"x", b"x" * len(DATA)):
            opener.open.return_value = Response(payload)
            with self.assertRaises(SessionUnavailable):
                storage.readback("fictional-token", SNAP)

    def test_private_media_spool_uses_exact_readback(self):
        opener = Mock()
        opener.open.return_value = Response(DATA)
        storage = SignedCompletedIntakeStorage("http://127.0.0.1:55321", "fictional-key", opener=opener)
        sink = io.BytesIO()
        self.assertEqual(storage.readback("fictional-token", SNAP, sink=sink), (SHA, len(DATA)))
        self.assertEqual(sink.getvalue(), DATA)
        opener.open.return_value = Response(DATA)
        sink = Mock()
        sink.write.return_value = 0
        with self.assertRaises(SessionUnavailable):
            storage.readback("fictional-token", SNAP, sink=sink)

    def test_completed_media_report_denies_incomplete_signed_package(self):
        from host.moonwell.completed_media_verifier import completed_media_report
        storage = Mock()
        storage.claims.return_value = {"sub":ASSET,"session_id":SLOT}
        storage._json.return_value = {}
        with self.assertRaises(SessionUnavailable):
            completed_media_report(storage,"fictional-token",INTAKE,"unused")
        storage.readback.assert_not_called()

    def test_callback_only_after_matching_snapshot_and_readback(self):
        storage = Mock()
        callback = Mock()
        storage.snapshot.side_effect = [SNAP, SNAP]
        storage.readback.return_value = (SHA, len(DATA))
        storage.claims.return_value = {"sub": ASSET}
        callback.verify_original.return_value = RECEIPT
        self.assertEqual(CompletedOriginalVerifier(storage, callback).verify_slot("token", INTAKE, SLOT), RECEIPT)
        self.assertEqual(storage.claims.call_count, 2)
        callback.verify_original.assert_called_once_with({"sub": ASSET}, SNAP, SHA, len(DATA))

    def test_version_change_and_failed_read_never_commit(self):
        for changed in ({**SNAP, "objectVersion": "different"}, {**SNAP, "objectId": SLOT}):
            storage = Mock()
            callback = Mock()
            storage.snapshot.side_effect = [SNAP, changed]
            storage.readback.return_value = (SHA, len(DATA))
            with self.assertRaises(SessionUnavailable):
                CompletedOriginalVerifier(storage, callback).verify_slot("token", INTAKE, SLOT)
            callback.verify_original.assert_not_called()
        storage = Mock()
        callback = Mock()
        storage.snapshot.return_value = SNAP
        storage.readback.side_effect = SessionUnavailable("interrupted")
        with self.assertRaises(SessionUnavailable):
            CompletedOriginalVerifier(storage, callback).verify_slot("token", INTAKE, SLOT)
        callback.verify_original.assert_not_called()

    def test_wrong_receipt_and_forged_path_are_not_accepted(self):
        for bad in ({**SNAP, "publicationApproved": True}, {**SNAP, "path": "different"},
                    {**SNAP, "byteSize": True}, {**SNAP, "bucket": "public"}):
            with self.assertRaises(SessionUnavailable):
                _snapshot(bad, INTAKE, SLOT)
        storage = Mock()
        callback = Mock()
        storage.snapshot.return_value = SNAP
        storage.readback.return_value = (SHA, len(DATA))
        callback.verify_original.return_value = {**RECEIPT, "publicationApproved": True}
        with self.assertRaises(SessionUnavailable):
            CompletedOriginalVerifier(storage, callback).verify_slot("token", INTAKE, SLOT)

    def test_held_sql_parses_without_modifying_provenance_enum_or_publication(self):
        root = Path(__file__).resolve().parents[1] / "candidates/radio_publication_circulation_v1"
        for name in ("radio_completed_production_intake_candidate.sql", "radio_completed_production_custody_candidate.sql",
                     "radio_completed_production_binding_candidate.sql",
                     "radio_completed_media_verification_candidate.sql"):
            text = (root / name).read_text()
            self.assertGreater(len(parse_sql(text)), 0)
            self.assertNotIn("ALTER TYPE transcript_core.asset_provenance_class", text)
            self.assertNotIn("INSERT INTO titus.radio_publication_receipts_v1", text)

    def test_media_callback_not_invoked_when_current_package_denied(self):
        from host.moonwell.completed_media_verifier import verify_completed_media
        storage = Mock()
        storage.claims.return_value = {"sub":ASSET,"session_id":SLOT}
        storage._json.return_value = {}
        callback = Mock()
        with self.assertRaises(SessionUnavailable):
            verify_completed_media(storage,callback,"fictional-token",INTAKE,"unused")
        callback.verify_structure.assert_not_called()
