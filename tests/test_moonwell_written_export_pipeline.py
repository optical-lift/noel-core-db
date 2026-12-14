import json
import unittest
from unittest.mock import patch

from host.moonwell.written_export_pipeline import RestrictedPostgresAdmissionCallback, SessionUnavailable
from host.moonwell.session_store import MacLoginKeychain


class Keychain:
    def __init__(self, value=b"db-password"):
        self.value = value
        self.reads = 0
    def get_callback_credential(self):
        self.reads += 1
        return self.value


class Cursor:
    def __init__(self):
        self.calls = []
        self.result = {"admissionId": "receipt", "alreadyExists": False}
    def __enter__(self): return self
    def __exit__(self, *args): return False
    def execute(self, query, params=None): self.calls.append((query, params))
    def fetchone(self): return (self.result,)


class Connection:
    def __init__(self): self.cur = Cursor()
    def __enter__(self): return self
    def __exit__(self, *args): return False
    def cursor(self): return self.cur


class GoTrueResponse:
    status = 200
    def __init__(self, user): self.user = user
    def __enter__(self): return self
    def __exit__(self, *args): return False
    def read(self): return json.dumps(self.user).encode()


def token_for(payload):
    import base64
    body = base64.urlsafe_b64encode(json.dumps(payload).encode()).decode().rstrip("=")
    return "header." + body + ".signature"


class WrittenCallbackTests(unittest.TestCase):
    def setUp(self):
        self.claims = {
            "sub": "person-1", "role": "authenticated", "is_anonymous": False,
            "session_id": "session-1", "exp": 4102444800,
        }
        self.request = {
            "ledgerId":"11111111-1111-4111-8111-111111111111",
            "productionId":"22222222-2222-4222-8222-222222222222",
            "manuscriptRevisionId":"33333333-3333-4333-8333-333333333333",
            "workId":"44444444-4444-4444-8444-444444444444",
            "expressionId":"55555555-5555-4555-8555-555555555555",
            "manifestationId":"66666666-6666-4666-8666-666666666666",
            "requestId":"77777777-7777-4777-8777-777777777777",
            "storagePath":"88888888-8888-4888-8888-888888888888/22222222-2222-4222-8222-222222222222/written/" + "a"*64 + ".pdf",
            "sourceRevisionSha256":"b"*64, "unitSnapshotSha256":"c"*64,
            "pdfSha256":"a"*64, "byteSize":1000, "readbackSha256":"a"*64,
            "exportReceipt":{"contractVersion":"titus_radio_written_pdf_export_receipt_v1"},
        }

    def callback(self, connect, keychain=None):
        return RestrictedPostgresAdmissionCallback(
            "https://project.example", "public-key", keychain or Keychain(),
            {"host":"db.example","dbname":"app","user":"transcript_core_private_callback_runtime_v1"},
            connect=connect,
        )

    @patch("host.moonwell.written_export_pipeline.urlopen")
    def test_validated_go_true_identity_precedes_claim_setup_and_fixed_callback(self, urlopen):
        urlopen.return_value = GoTrueResponse({"id":"person-1"})
        token = token_for(self.claims)
        connection = Connection()
        order = []
        def connect(**kwargs):
            order.append("connect")
            self.assertEqual(kwargs["password"], "db-password")
            self.assertEqual(kwargs["sslmode"], "require")
            return connection
        result = self.callback(connect).admit_written_pdf(token, self.request)
        self.assertEqual(result["admissionId"], "receipt")
        self.assertEqual(order, ["connect"])
        self.assertIn("SET LOCAL ROLE transcript_core_private_callback_executor_v1",
                      [q for q, _ in connection.cur.calls])
        final_sql, params = connection.cur.calls[-1]
        self.assertIn("private_admit_radio_written_pdf_by_path_v1", final_sql)
        self.assertEqual(len(params), 14)
        claim_call = connection.cur.calls[0]
        self.assertIn("request.jwt.claims", claim_call[0])
        self.assertEqual(json.loads(claim_call[1][0])["sub"], "person-1")

    @patch("host.moonwell.written_export_pipeline.urlopen")
    def test_go_true_identity_mismatch_never_connects_or_reads_callback_secret(self, urlopen):
        urlopen.return_value = GoTrueResponse({"id":"other-person"})
        keychain = Keychain()
        connected = []
        with self.assertRaises(SessionUnavailable):
            self.callback(lambda **kw: connected.append(kw), keychain).admit_written_pdf(
                token_for(self.claims), self.request
            )
        self.assertEqual(connected, [])
        self.assertEqual(keychain.reads, 0)

    @patch("host.moonwell.written_export_pipeline.urlopen")
    def test_anonymous_or_expired_claims_are_denied(self, urlopen):
        urlopen.return_value = GoTrueResponse({"id":"person-1"})
        claims = dict(self.claims, is_anonymous=True)
        with self.assertRaises(SessionUnavailable):
            self.callback(lambda **kw: self.fail("must not connect")).admit_written_pdf(
                token_for(claims), self.request
            )

    @patch("host.moonwell.written_export_pipeline.urlopen")
    def test_database_errors_are_redacted(self, urlopen):
        urlopen.return_value = GoTrueResponse({"id":"person-1"})
        callback = self.callback(lambda **kw: (_ for _ in ()).throw(RuntimeError("secret in driver output")))
        with self.assertRaisesRegex(SessionUnavailable, "admission failed") as caught:
            callback.admit_written_pdf(token_for(self.claims), self.request)
        self.assertNotIn("secret in driver output", str(caught.exception))


if __name__ == "__main__":
    unittest.main()
