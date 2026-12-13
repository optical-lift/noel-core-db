"""Held trusted-host verification of completed external production originals.

This pipeline hashes every received byte without regenerating media. It does
not establish Work/Edition correspondence, admit or publish any production.
Use the existing dedicated callback runtime and current producer session.
"""
from __future__ import annotations

import base64
import hashlib
import json
import re
import time
from urllib.parse import quote, urlsplit
from urllib.request import (Request, build_opener, HTTPRedirectHandler,
                            ProxyHandler)
from uuid import UUID

from .session_store import SessionUnavailable

_CHUNK = 1024 * 1024
_LIMIT = 536870912
_BUCKET = "transcript-core-completed-productions"
_HASH = re.compile(r"^[a-f0-9]{64}$")
_MIMES = {"audio/mp4", "audio/mpeg", "image/png", "image/jpeg", "image/webp",
          "application/pdf", "application/json", "text/markdown"}
_SNAPSHOT_KEYS = {"contractVersion", "intakeId", "slotId", "personId",
                  "workspaceId", "bucket", "path", "objectId", "objectVersion",
                  "sha256", "byteSize", "mimeType", "publicationApproved"}


def _uuid(value):
    try:
        return isinstance(value, str) and str(UUID(value)) == value
    except (ValueError, TypeError, AttributeError):
        return False


class _NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


def _origin(url):
    u = urlsplit(url)
    if (u.username or u.password or u.query or u.fragment or u.path not in ("", "/")
            or not (u.scheme == "https" and u.hostname == "zirqkouammpwxlqfbsvf.supabase.co"
                    or u.scheme == "http" and u.hostname == "127.0.0.1"
                    and u.port == 55321)):
        raise SessionUnavailable("fixed reviewed Storage project origin required")
    return url.rstrip("/")


def _snapshot(raw, intake_id, slot_id):
    if (not isinstance(raw, dict) or set(raw) != _SNAPSHOT_KEYS
            or raw["contractVersion"] != "titus_completed_intake_verification_snapshot_v1"
            or raw["intakeId"] != intake_id or raw["slotId"] != slot_id
            or raw["publicationApproved"] is not False or raw["bucket"] != _BUCKET
            or not all(_uuid(raw[k]) for k in ("personId", "workspaceId", "objectId"))
            or raw["path"] != f"{raw['workspaceId']}/completed-intake/{intake_id}/{slot_id}"
            or not isinstance(raw["objectVersion"], str)
            or not 1 <= len(raw["objectVersion"]) <= 200
            or any(ord(c) < 32 or ord(c) == 127 for c in raw["objectVersion"])
            or not isinstance(raw["sha256"], str) or not _HASH.fullmatch(raw["sha256"])
            or type(raw["byteSize"]) is not int or not 1 <= raw["byteSize"] <= _LIMIT
            or not isinstance(raw["mimeType"], str) or raw["mimeType"] not in _MIMES):
        raise SessionUnavailable("private verification snapshot is invalid")
    return raw


class SignedCompletedIntakeStorage:
    def __init__(self, project_url, publishable_key, *, opener=None):
        self.origin = _origin(project_url)
        if not publishable_key:
            raise SessionUnavailable("public API key unavailable")
        self.key = publishable_key
        # Do not follow redirects or inherited proxy settings with a bearer.
        self.opener = opener or build_opener(ProxyHandler({}), _NoRedirect())

    def _request(self, path, token, body=None):
        req = Request(self.origin + path, data=body, headers={
            "apikey": self.key, "Authorization": "Bearer " + token,
            "Content-Type": "application/json", "Accept-Encoding": "identity",
        }, method="POST" if body is not None else "GET")
        return self.opener.open(req, timeout=30)

    def _json(self, path, token, body=None):
        try:
            with self._request(path, token, body) as response:
                if response.status != 200:
                    raise SessionUnavailable("signed verification source unavailable")
                data = response.read(262145)
                if len(data) > 262144:
                    raise SessionUnavailable("signed verification response exceeds bound")
                return json.loads(data)
        except Exception:
            raise SessionUnavailable("signed verification source unavailable") from None

    def claims(self, token):
        # The fixed GoTrue service validates the original signed token first.
        user = self._json("/auth/v1/user", token)
        try:
            parts = token.split(".")
            if len(parts) != 3:
                raise ValueError()
            claims = json.loads(base64.urlsafe_b64decode(parts[1] + "=" * (-len(parts[1]) % 4)))
            if (not isinstance(user, dict) or not isinstance(claims, dict)
                    or not _uuid(claims.get("sub")) or claims["sub"] != user.get("id")
                    or claims.get("role") != "authenticated"
                    or claims.get("is_anonymous") is not False
                    or not _uuid(claims.get("session_id"))
                    or type(claims.get("exp")) is not int or claims["exp"] <= time.time()):
                raise ValueError()
            return claims
        except Exception:
            raise SessionUnavailable("current signed producer session unavailable") from None

    def snapshot(self, token, intake_id, slot_id):
        if not _uuid(intake_id) or not _uuid(slot_id):
            raise SessionUnavailable("exact private intake identities required")
        data = self._json("/rest/v1/rpc/titus_radio_completed_intake_verification_snapshot_self_api_v1",
                          token, json.dumps({"p_intake_id": intake_id, "p_slot_id": slot_id}).encode())
        return _snapshot(data, intake_id, slot_id)

    def readback(self, token, snap, *, sink=None):
        snap = _snapshot(snap, snap["intakeId"], snap["slotId"])
        path = "/storage/v1/object/authenticated/" + _BUCKET + "/" + quote(snap["path"], safe="/")
        sha = hashlib.sha256()
        count = 0
        try:
            with self._request(path, token) as response:
                if response.status != 200 or response.headers.get("Content-Encoding", "identity") != "identity":
                    raise SessionUnavailable("exact original readback unavailable")
                length = response.headers.get("Content-Length")
                if length is not None and length != str(snap["byteSize"]):
                    raise SessionUnavailable("received length differs from manifest")
                while True:
                    chunk = response.read(_CHUNK)
                    if not chunk:
                        break
                    count += len(chunk)
                    if count > snap["byteSize"]:
                        raise SessionUnavailable("received bytes exceed manifest")
                    sha.update(chunk)
                    if sink is not None:
                        if sink.write(chunk) != len(chunk):
                            raise SessionUnavailable("private media spool write incomplete")
        except SessionUnavailable:
            raise
        except Exception:
            raise SessionUnavailable("private original readback interrupted") from None
        digest = sha.hexdigest()
        if count != snap["byteSize"] or digest != snap["sha256"]:
            raise SessionUnavailable("received original differs from manifest")
        return digest, count


class CompletedOriginalVerifier:
    def __init__(self, storage, callback):
        self.storage = storage
        self.callback = callback

    def verify_slot(self, token, intake_id, slot_id):
        self.storage.claims(token)
        before = self.storage.snapshot(token, intake_id, slot_id)
        digest, count = self.storage.readback(token, before)
        # Guard the readback against object replacement/version changes.
        after = self.storage.snapshot(token, intake_id, slot_id)
        if before != after:
            raise SessionUnavailable("private original changed during verification")
        # Revalidate signed producer immediately before committing receipt.
        claims = self.storage.claims(token)
        receipt = self.callback.verify_original(claims, after, digest, count)
        keys = {"contractVersion", "intakeId", "slotId", "assetId", "sha256",
                "byteSize", "publicationApproved"}
        if (not isinstance(receipt, dict) or set(receipt) != keys
                or receipt["contractVersion"] != "titus_completed_intake_asset_receipt_v1"
                or receipt["intakeId"] != intake_id or receipt["slotId"] != slot_id
                or not _uuid(receipt["assetId"]) or receipt["sha256"] != digest
                or receipt["byteSize"] != count or receipt["publicationApproved"] is not False):
            raise SessionUnavailable("native asset verification receipt did not match readback")
        return receipt


class RestrictedCompletedOriginalCallback:
    """Use existing Keychain callback credential, never a browser/service key."""

    def __init__(self, keychain, database, *, connect=None):
        self.keychain = keychain
        self.database = dict(database)
        self.connect = connect

    def verify_original(self, claims, snap, digest, count):
        connect = self.connect
        if connect is None:
            try:
                import psycopg
                connect = psycopg.connect
            except ImportError:
                raise SessionUnavailable("restricted PostgreSQL driver unavailable") from None
        # Fixed LOGIN role and executor. Host/database configuration must be
        # the reviewed callback destination. Do not accept a caller's DSN.
        try:
            password = self.keychain.get_callback_credential().decode("utf-8")
            if not password:
                raise ValueError()
            params = dict(self.database)
            params.update(user="transcript_core_private_callback_runtime_v1", password=password,
                          sslmode="verify-full", connect_timeout=10,
                          application_name="titus-radio-completed-original-verification")
            with connect(**params) as conn:
                with conn.cursor() as cur:
                    cur.execute("SELECT set_config('request.jwt.claims', %s, true)",
                                (json.dumps(claims, separators=(",", ":")),))
                    cur.execute("SELECT set_config('request.jwt.claim.sub', %s, true)", (claims["sub"],))
                    cur.execute("SELECT set_config('request.jwt.claim.role', 'authenticated', true)")
                    cur.execute("SET LOCAL ROLE transcript_core_private_callback_executor_v1")
                    cur.execute(
                        "SELECT transcript_core_callback_v1.private_verify_completed_intake_asset_v1("
                        "%s::uuid,%s::uuid,%s::uuid,%s::text,%s::text,%s::bigint)",
                        (snap["intakeId"], snap["slotId"], snap["objectId"],
                         snap["objectVersion"], digest, count))
                    row = cur.fetchone()
                    if not row or not isinstance(row[0], dict):
                        raise ValueError()
                    return row[0]
        except Exception:
            raise SessionUnavailable("restricted completed-original callback failed") from None
