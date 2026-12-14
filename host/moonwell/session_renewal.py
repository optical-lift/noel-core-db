"""Renew producer sessions without persisting bearer material outside Keychain."""
from __future__ import annotations

from dataclasses import dataclass
from datetime import datetime, timedelta, timezone
import json
from typing import Protocol
from urllib.error import URLError, HTTPError
from urllib.request import Request, urlopen

from .session_store import MacLoginKeychain, ProducerSession, SessionUnavailable


class SessionStore(Protocol):
    def get_producer_session(self, session_id: str) -> ProducerSession: ...
    def set_producer_session(self, session: ProducerSession) -> None: ...
    def revoke_producer_session(self, session_id: str) -> None: ...


class RefreshClient(Protocol):
    def refresh(self, refresh_token: str) -> tuple[str, str, int]: ...


@dataclass(frozen=True)
class GoTrueRefreshClient:
    project_url: str
    publishable_key: str
    timeout_seconds: int = 15

    def refresh(self, refresh_token: str) -> tuple[str, str, int]:
        if not self.project_url.startswith("https://") or not self.publishable_key:
            raise SessionUnavailable("HTTPS Auth configuration is required")
        request = Request(
            self.project_url.rstrip("/") + "/auth/v1/token?grant_type=refresh_token",
            data=json.dumps({"refresh_token": refresh_token}).encode(),
            headers={
                "apikey": self.publishable_key,
                "content-type": "application/json",
            },
            method="POST",
        )
        try:
            with urlopen(request, timeout=self.timeout_seconds) as response:
                value = json.loads(response.read())
        except (OSError, URLError, HTTPError, ValueError) as exc:
            # Never include the URL response body or refresh token in logs/errors.
            raise SessionUnavailable("producer session renewal failed") from exc
        try:
            access = str(value["access_token"])
            rotated = str(value.get("refresh_token") or refresh_token)
            seconds = int(value["expires_in"])
        except (KeyError, TypeError, ValueError) as exc:
            raise SessionUnavailable("Auth returned an incomplete renewal") from exc
        if not access or not rotated or seconds <= 0:
            raise SessionUnavailable("Auth returned an invalid renewal")
        return access, rotated, seconds

    def revoke_local(self, access_token: str) -> None:
        """End only the host's Auth session; never sign the Person out globally."""
        if not self.project_url.startswith("https://") or not self.publishable_key or not access_token:
            raise SessionUnavailable("HTTPS Auth configuration is required")
        request = Request(
            self.project_url.rstrip("/") + "/auth/v1/logout?scope=local",
            data=b"",
            headers={
                "apikey": self.publishable_key,
                "authorization": "Bearer " + access_token,
            },
            method="POST",
        )
        try:
            with urlopen(request, timeout=self.timeout_seconds):
                return
        except HTTPError as exc:
            # An already invalid or expired session needs no additional server action.
            if exc.code in (401, 403, 404):
                return
            raise SessionUnavailable("producer session revocation failed") from None
        except (OSError, URLError) as exc:
            raise SessionUnavailable("producer session revocation is unavailable") from exc


def revoke_and_forget(store: SessionStore, client: GoTrueRefreshClient, session_id: str) -> None:
    """Revoke the exact current Auth session before removing its local refresh token."""
    session = store.get_producer_session(session_id)
    client.revoke_local(session.access_token)
    store.revoke_producer_session(session_id)


def renew_if_due(
    store: SessionStore,
    client: RefreshClient,
    session_id: str,
    *,
    now: datetime | None = None,
    renew_before: timedelta = timedelta(minutes=3),
) -> ProducerSession:
    now = now or datetime.now(timezone.utc)
    session = store.get_producer_session(session_id)
    if session.expires_at > now + renew_before:
        return session
    access, refresh, seconds = client.refresh(session.refresh_token)
    renewed = ProducerSession(
        session_id=session.session_id,
        access_token=access,
        refresh_token=refresh,
        expires_at=now + timedelta(seconds=seconds),
    )
    store.set_producer_session(renewed)
    return renewed
