from datetime import datetime, timedelta, timezone
from pathlib import Path
import json
import unittest
import tempfile
from unittest.mock import patch

from host.moonwell.session_store import MacLoginKeychain, ProducerSession, SessionUnavailable
from host.moonwell.session_renewal import GoTrueRefreshClient, renew_if_due, revoke_and_forget


class FakeRunner:
    def __init__(self, output=b"", returncode=0):
        self.output = output
        self.returncode = returncode
        self.calls = []

    def __call__(self, argv, **kwargs):
        self.calls.append((argv, kwargs))
        class Result:
            pass
        result = Result()
        result.stdout = self.output
        result.stderr = b""
        result.returncode = self.returncode
        return result


class MemorySessionStore:
    def __init__(self, session):
        self.session = session
        self.writes = []

    def get_producer_session(self, session_id):
        return self.session

    def set_producer_session(self, session):
        self.writes.append(session)
        self.session = session


class FakeRefreshClient:
    def __init__(self, response):
        self.response = response
        self.tokens = []

    def refresh(self, refresh_token):
        self.tokens.append(refresh_token)
        return self.response


class MoonwellSessionStoreTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.helper = Path(self.temp.name) / "keychain-helper"
        self.helper.write_text("test helper placeholder", encoding="utf-8")
        self.helper.chmod(0o700)

    def test_secret_is_stdin_data_not_command_line_or_environment(self):
        secret = b"session-token-that-must-not-leak"
        runner = FakeRunner()
        store = MacLoginKeychain(self.helper, run=runner)
        session_id = "00000000-0000-4000-8000-000000000001"
        store.set_producer_session(ProducerSession(
            session_id, "fictional-access", secret.decode(),
            datetime.now(timezone.utc) + timedelta(minutes=15)))
        argv, options = runner.calls[0]
        self.assertIn(secret.decode(), options["input"].decode())
        self.assertNotIn(secret.decode(), " ".join(argv))
        self.assertNotIn("env", options)
        self.assertEqual(argv[1:], ["set", "producer-session:" + session_id])

    def test_session_renewal_payload_is_written_to_private_keychain_interface(self):
        expiry = datetime.now(timezone.utc) + timedelta(minutes=15)
        session = ProducerSession("00000000-0000-4000-8000-000000000002", "access-secret", "refresh-secret", expiry)
        runner = FakeRunner()
        store = MacLoginKeychain(self.helper, run=runner)
        store.set_producer_session(session)
        _, options = runner.calls[0]
        saved = json.loads(options["input"])
        self.assertEqual(saved["session_id"], "00000000-0000-4000-8000-000000000002")
        self.assertEqual(saved["access_token"], "access-secret")
        self.assertEqual(saved["refresh_token"], "refresh-secret")
        self.assertIn("producer-session:00000000-0000-4000-8000-000000000002", runner.calls[0][0])

    def test_session_can_be_recovered_from_the_keychain_adapter(self):
        raw = json.dumps({
            "session_id": "session-3",
            "access_token": "access-secret",
            "refresh_token": "refresh-secret",
            "expires_at": (datetime.now(timezone.utc) + timedelta(minutes=15)).isoformat(),
        }).encode()
        runner = FakeRunner(output=raw)
        store = MacLoginKeychain(self.helper, run=runner)
        session = store.get_producer_session("session-3")
        self.assertEqual(session.current_access_token(), "access-secret")
        self.assertEqual(runner.calls[0][0][-1], "producer-session:session-3")

    def test_due_session_renews_and_rotates_refresh_token_into_store(self):
        now = datetime.now(timezone.utc)
        current = ProducerSession("s-rotate", "old-access", "old-refresh", now + timedelta(seconds=30))
        store = MemorySessionStore(current)
        client = FakeRefreshClient(("new-access", "new-refresh", 3600))
        renewed = renew_if_due(store, client, "s-rotate", now=now)
        self.assertEqual(client.tokens, ["old-refresh"])
        self.assertEqual(renewed.access_token, "new-access")
        self.assertEqual(renewed.refresh_token, "new-refresh")
        self.assertEqual(renewed.session_id, "s-rotate")
        self.assertEqual(store.writes, [renewed])

    def test_far_from_expiry_does_not_refresh(self):
        now = datetime.now(timezone.utc)
        current = ProducerSession("s-stable", "access", "refresh", now + timedelta(hours=1))
        store = MemorySessionStore(current)
        client = FakeRefreshClient(("unused", "unused", 3600))
        returned = renew_if_due(store, client, "s-stable", now=now)
        self.assertEqual(returned, current)
        self.assertEqual(client.tokens, [])
        self.assertEqual(store.writes, [])


    @patch("host.moonwell.session_renewal.urlopen")
    def test_logout_revokes_only_local_auth_session_before_deleting_keychain_item(self, mock_urlopen):
        session_id = "00000000-0000-4000-8000-000000000001"
        expiry = datetime.now(timezone.utc) + timedelta(minutes=15)
        session = ProducerSession(session_id, "fictional-access", "fictional-refresh", expiry)
        events = []

        class Store:
            def get_producer_session(self, requested):
                self.assert_id = requested
                return session
            def revoke_producer_session(self, requested):
                events.append(("delete", requested))

        response = mock_urlopen.return_value.__enter__.return_value
        client = GoTrueRefreshClient("https://fictional.supabase.co", "fictional-publishable")
        revoke_and_forget(Store(), client, session_id)
        request = mock_urlopen.call_args.args[0]
        self.assertEqual(request.full_url, "https://fictional.supabase.co/auth/v1/logout?scope=local")
        self.assertEqual(request.get_method(), "POST")
        self.assertEqual(request.get_header("Authorization"), "Bearer fictional-access")
        self.assertEqual(events, [("delete", session_id)])

    @patch("host.moonwell.session_renewal.urlopen")
    def test_logout_network_failure_keeps_keychain_refresh_session(self, mock_urlopen):
        session_id = "00000000-0000-4000-8000-000000000001"
        session = ProducerSession(session_id, "fictional-access", "fictional-refresh",
                                  datetime.now(timezone.utc) + timedelta(minutes=15))
        deleted = []

        class Store:
            def get_producer_session(self, requested):
                return session
            def revoke_producer_session(self, requested):
                deleted.append(requested)

        mock_urlopen.side_effect = OSError("fictional network failure")
        with self.assertRaises(SessionUnavailable):
            revoke_and_forget(Store(), GoTrueRefreshClient(
                "https://fictional.supabase.co", "fictional-publishable"), session_id)
        self.assertEqual(deleted, [])

    def test_expired_session_fails_closed(self):
        session = ProducerSession(
            "session-2", "access", "refresh",
            datetime.now(timezone.utc) - timedelta(seconds=1),
        )
        with self.assertRaises(SessionUnavailable):
            session.current_access_token()

    def test_malformed_or_timezone_free_session_is_rejected(self):
        with self.assertRaises(SessionUnavailable):
            ProducerSession.parse(b'{"session_id":"s","access_token":"a","refresh_token":"r","expires_at":"2026-12-12T00:00:00"}')

    def test_keychain_denial_does_not_return_or_log_secret(self):
        runner = FakeRunner(returncode=1)
        store = MacLoginKeychain(self.helper, run=runner)
        with self.assertRaises(SessionUnavailable) as caught:
            store.get("producer-session:s")
        self.assertNotIn("token", str(caught.exception).lower())


if __name__ == "__main__":
    unittest.main()
