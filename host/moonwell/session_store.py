"""Private login-keychain storage for renewable producer and callback sessions.

The LaunchAgent runs in the dedicated macOS service user's logged-in session.
Access tokens and refresh tokens are never written to files, command arguments,
or process environment. The helper must be compiled from keychain_secret.swift.
"""
from __future__ import annotations

from dataclasses import dataclass
from datetime import datetime, timezone
import json
from pathlib import Path
import re
import subprocess
from typing import Callable


_SERVICE = "com.titus-radio.moonwell"
_ACCOUNT_RE = re.compile(r"^[a-zA-Z0-9._:-]{1,180}$")


class SessionUnavailable(RuntimeError):
    pass


@dataclass(frozen=True)
class ProducerSession:
    session_id: str
    access_token: str
    refresh_token: str
    expires_at: datetime

    @classmethod
    def parse(cls, raw: bytes) -> "ProducerSession":
        try:
            value = json.loads(raw)
            expiry = datetime.fromisoformat(value["expires_at"].replace("Z", "+00:00"))
            session = cls(
                session_id=str(value["session_id"]),
                access_token=str(value["access_token"]),
                refresh_token=str(value["refresh_token"]),
                expires_at=expiry,
            )
        except (KeyError, TypeError, ValueError, json.JSONDecodeError) as exc:
            raise SessionUnavailable("stored producer session is malformed") from exc
        if not session.session_id or not session.access_token or not session.refresh_token:
            raise SessionUnavailable("stored producer session is incomplete")
        if session.expires_at.tzinfo is None:
            raise SessionUnavailable("producer session expiry must include a timezone")
        return session

    def current_access_token(self, now: datetime | None = None) -> str:
        now = now or datetime.now(timezone.utc)
        if self.expires_at <= now:
            raise SessionUnavailable("producer session has expired; renewal is required")
        return self.access_token


class MacLoginKeychain:
    """Small noninteractive adapter to macOS Keychain Services."""

    def __init__(
        self,
        helper: str | Path,
        run: Callable = subprocess.run,
    ) -> None:
        self.helper = Path(helper)
        self._run = run

    def _invoke(self, action: str, account: str, secret: bytes | None = None) -> bytes:
        if not self.helper.is_absolute() or not self.helper.is_file():
            raise SessionUnavailable("Keychain helper is unavailable")
        if not _ACCOUNT_RE.fullmatch(account):
            raise ValueError("invalid Keychain account name")
        try:
            result = self._run(
                [str(self.helper), action, _SERVICE, account],
                input=secret,
                stdout=subprocess.PIPE,
                stderr=subprocess.PIPE,
                check=False,
                timeout=10,
            )
        except (OSError, subprocess.TimeoutExpired) as exc:
            raise SessionUnavailable("Keychain is unavailable or locked") from exc
        if result.returncode != 0:
            raise SessionUnavailable("Keychain item unavailable or access denied")
        return result.stdout

    def get(self, account: str) -> bytes:
        return self._invoke("get", account)

    def set(self, account: str, secret: bytes) -> None:
        if not secret:
            raise ValueError("empty secrets are not stored")
        self._invoke("set", account, secret)

    def delete(self, account: str) -> None:
        self._invoke("delete", account)

    def get_producer_session(self, session_id: str) -> ProducerSession:
        account = f"producer-session:{session_id}"
        return ProducerSession.parse(self.get(account))

    def set_producer_session(self, session: ProducerSession) -> None:
        if session.expires_at.tzinfo is None:
            raise ValueError("session expiry must include a timezone")
        raw = json.dumps({
            "session_id": session.session_id,
            "access_token": session.access_token,
            "refresh_token": session.refresh_token,
            "expires_at": session.expires_at.isoformat(),
        }, separators=(",", ":"), sort_keys=True).encode()
        self.set(f"producer-session:{session.session_id}", raw)

    def revoke_producer_session(self, session_id: str) -> None:
        self.delete(f"producer-session:{session_id}")

    def get_worker_credential(self) -> bytes:
        return self.get("worker-runtime-credential")

    def get_callback_credential(self) -> bytes:
        return self.get("callback-runtime-credential")
