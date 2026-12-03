"""HELD host bindings. No entrypoint, secret issuance, job listener or activation.

Only a separately approved local operator may construct these bindings.
The existing receiver and callback executor remain the source authority.
"""
from contextlib import contextmanager
from dataclasses import dataclass, field
import hashlib
import json
from pathlib import Path
import re
import urllib.error
import urllib.parse

from native_listening_source_evidence import (
    SignedListeningStorage, BoundNativeListeningCarrier, _uuid, _private_receipt,
)
from private_native_callback_executor import PrivateNativeCallbackExecutor
from private_native_callback_transaction import FixedPrivateCallbackTransactions, _RUNTIME

PROJECT = "zirqkouammpwxlqfbsvf"
API = "https://" + PROJECT + ".supabase.co"
DB_HOST = "db." + PROJECT + ".supabase.co"
DRIVER_VERSION = "3.3.9"
BUCKETS = ("transcript-core-script-sources", "transcript-core-generated-renders")


@dataclass(frozen=True)
class ReviewedHost:
    """Nonsecret configuration. No caller-selected DSN, host or role."""
    db_host: str
    ca_file: Path
    execution_uid: int
    ca_sha256: str

    def __post_init__(self):
        if self.db_host != DB_HOST or type(self.execution_uid) is not int or self.execution_uid <= 0:
            raise ValueError("Exact reviewed non-root Moonwell identity and database host required")
        if not isinstance(self.ca_file, Path) or not self.ca_file.is_absolute():
            raise ValueError("Reviewed absolute CA path required")
        if not isinstance(self.ca_sha256, str) or not re.fullmatch(r"[0-9a-f]{64}", self.ca_sha256):
            raise ValueError("Exact reviewed CA fingerprint required")


class IsolatedCredentialCustody:
    """Interface only: approved OS-protected reader, NOT a secret store.

    The actual Keychain process/account ACL and issuer must be reviewed on
    Moonwell. The reader must never prompt, log or persist a value here.
    No environment-variable fallback, generic command or secret argument.
    """
    def __init__(self, host, read_secret):
        if not isinstance(host, ReviewedHost) or not callable(read_secret):
            raise ValueError("Approved local credential custody required")
        self.host = host
        self._read_secret = read_secret

    def password(self):
        import os
        if os.getuid() != self.host.execution_uid or os.geteuid() != self.host.execution_uid:
            raise PermissionError("Wrong local credential-holder identity")
        try:
            value = self._read_secret()
            if not isinstance(value, str) or not re.fullmatch(r"[A-Za-z0-9_-]{43,128}", value):
                raise ValueError("Missing or invalid dedicated credential")
            return value
        except Exception:
            raise PermissionError("Dedicated credential unavailable") from None


class PrivateConnectionProvider:
    """Fresh direct TLS connection; no pool, DSN or role selection by packet."""
    def __init__(self, host, custody):
        if not isinstance(host, ReviewedHost) or not isinstance(custody, IsolatedCredentialCustody) or custody.host != host:
            raise ValueError("Exact reviewed host and credential custody required")
        self.host = host
        self.custody = custody

    @contextmanager
    def __call__(self):
        import os
        # Reject libpq environment overrides, including service/pass files,
        # hostaddr, options, SSL keys and alternate authentication settings.
        if any(k.startswith("PG") for k in os.environ):
            raise PermissionError("Unreviewed libpq environment")
        ca = self.host.ca_file
        try:
            if ca.is_symlink() or not ca.is_file() or ca.stat().st_size > 1048576:
                raise ValueError("Invalid CA file")
            if hashlib.sha256(ca.read_bytes()).hexdigest() != self.host.ca_sha256:
                raise ValueError("CA fingerprint mismatch")
        except (OSError, ValueError):
            raise PermissionError("Reviewed CA unavailable") from None
        conn = None
        try:
            import psycopg
            if psycopg.__version__ != DRIVER_VERSION:
                raise RuntimeError("Unreviewed PostgreSQL driver")
            conn = psycopg.connect(
                host=self.host.db_host, port=5432, dbname="postgres",
                user=_RUNTIME, password=self.custody.password(),
                sslmode="verify-full", sslrootcert=str(ca),
                gssencmode="disable", connect_timeout=10,
                passfile="/dev/null", application_name="transcript-core-private-callback",
                autocommit=False, options="-c statement_timeout=30000 -c lock_timeout=5000",
            )
            yield conn
        except Exception:
            # Never expose DSN, password, claims, source values or driver error.
            raise PermissionError("Private database operation unavailable; reconcile exact receipt before retry") from None
        finally:
            if conn is not None:
                conn.close()


def _object_path(bucket, name, workspace, production):
    if bucket not in BUCKETS or not isinstance(name, str):
        raise ValueError("Exact native private object required")
    if bucket == BUCKETS[0]:
        pattern = re.escape(workspace) + r"/manuscript/[0-9a-f]{64}\.(txt|docx)"
    else:
        if production is None:
            raise PermissionError("No selected native production")
        pattern = re.escape(workspace + "/" + production) + r"/listening/[0-9a-f]{64}\.(wav|mp3)"
    if not re.fullmatch(pattern, name):
        raise PermissionError("Foreign or malformed native object path")
    return "/storage/v1/object/info/authenticated/" + bucket + "/" + urllib.parse.quote(name, safe="/")


class NativeObjectResolver:
    """Use Storage's signed current-object info, never ETag as object version.

    The two approved buckets must be independently verified private at
    activation and remain protected by existing native RLS. The hosted API
    response shape and denial semantics require actual signed clone proof.
    """
    def __init__(self, workspace, production):
        self.workspace = _uuid(workspace)
        self.production = _uuid(production) if production is not None else None
        self.storage = None

    def bind(self, storage):
        if self.storage is not None or not isinstance(storage, SignedListeningStorage):
            raise ValueError("One signed Storage adapter required")
        self.storage = storage

    def __call__(self, claims, bucket, name):
        path = _object_path(bucket, name, self.workspace, self.production)
        s = self.storage
        if s is None or s.signed_producer() != claims or s._source_rpc(
                "transcript_core_can_workspace_edit", {"target_workspace": self.workspace}) is not True:
            raise PermissionError("Current signed source editor required")
        try:
            with s._request(s._api, path, headers={"Cache-Control": "no-store", "Accept": "application/json"}) as res:
                raw = res.read(65537)
                if res.status != 200 or len(raw) > 65536:
                    raise ValueError("Unexpected object metadata response")
                data = json.loads(raw)
        except urllib.error.HTTPError as exc:
            # Only a genuine signed missing-object response may mean absence.
            # Other responses, including legacy 400 and 403, fail closed.
            if exc.code == 404 and s.signed_producer() == claims and s._source_rpc(
                    "transcript_core_can_workspace_edit", {"target_workspace": self.workspace}) is True:
                return None
            raise PermissionError("Private object metadata unavailable") from None
        except (ValueError, TypeError, urllib.error.URLError):
            raise PermissionError("Private object metadata unavailable") from None
        if (not isinstance(data, dict) or data.get("bucket_id") != bucket or
                data.get("name") != name or data.get("is_delete_marker") is True or
                data.get("archived_at") is not None):
            raise PermissionError("Current native Storage identity mismatch")
        if s.signed_producer() != claims or s._source_rpc(
                "transcript_core_can_workspace_edit", {"target_workspace": self.workspace}) is not True:
            raise PermissionError("Source authorization changed")
        return _private_receipt({"id": data.get("id"), "version": data.get("version"),
                                 "bucket": bucket, "name": name, "private": True},
                                self.workspace, bucket, name)


class FirstMasterSelection:
    """First admission only; never allocate a successor after an uncertain commit.

    Existing masters require a separately verified exact replay/recovery
    encounter, not ordinal guessing or automatic increment.
    """
    def __init__(self, storage, workspace, production):
        self.storage = storage
        self.workspace = _uuid(workspace)
        self.production = _uuid(production)

    def __call__(self, preflight):
        s, w, p = self.storage, self.workspace, self.production
        if preflight.get("workspace_id") != w or preflight.get("production_id") != p:
            raise PermissionError("Foreign production selection")
        if s._source_rpc("transcript_core_can_workspace_edit", {"target_workspace": w}) is not True:
            raise PermissionError("Current source editor required")
        prod = s._source_rpc("transcript_core_get_production", {"p_production_id": p})
        if (not isinstance(prod, dict) or prod.get("id") != p or prod.get("workspaceId") != w or
                prod.get("kind") != "audiobook" or prod.get("status") == "archived" or
                prod.get("source", {}).get("kind") != "manuscript_revision" or
                prod["source"].get("revisionId") != preflight.get("manuscript_revision_id") or
                "latestMaster" not in prod or prod["latestMaster"] is not None):
            raise PermissionError("First master unavailable; reconcile existing source before retry")
        profile = s.read_private_mp3_profile(w, False)
        if s._source_rpc("transcript_core_get_production", {"p_production_id": p}) != prod:
            raise PermissionError("Production changed during selection")
        return {"workspace_id": w, "production_id": p,
                "manuscript_revision_id": _uuid(preflight["manuscript_revision_id"]),
                "master_ordinal": 1, "delivery_profile_id": _uuid(profile["profileId"]),
                "profile_rule_version": profile["ruleVersion"],
                "profile_configuration": profile["configuration"]}


@dataclass(frozen=True)
class HostBindings:
    storage: SignedListeningStorage = field(repr=False)
    carrier: BoundNativeListeningCarrier = field(repr=False)


def _no_production(_):
    raise PermissionError("Explicit native production selection required")


def bind_reviewed_host(*, host, custody, producer_session, expected_producer_id, publishable_key, workspace, production=None):
    """Uncalled composition seam, never a CLI or automatic start.

    producer_session is the approved local signed-session provider, not a
    user packet or fabricated claims. No refresh or token persistence here.
    Existing source formation remains explicit; no creation in this method.
    """
    if not isinstance(host, ReviewedHost) or not isinstance(custody, IsolatedCredentialCustody) or custody.host != host:
        raise ValueError("Reviewed host custody required")
    if not callable(producer_session):
        raise ValueError("Approved signed producer session provider required")
    w = _uuid(workspace)
    producer = _uuid(expected_producer_id)
    p = _uuid(production) if production is not None else None
    resolver = NativeObjectResolver(w, p)
    try:
        token = producer_session()
        storage = SignedListeningStorage(API, publishable_key, token, resolver)
        resolver.bind(storage)
        if storage.signed_producer()["sub"] != producer:
            raise PermissionError("Wrong signed producer for the reviewed encounter")
        if storage._source_rpc("transcript_core_can_workspace_edit", {"target_workspace": w}) is not True:
            raise PermissionError("Source editor required")
    except Exception:
        raise PermissionError("Current signed producer session unavailable") from None
    callbacks = PrivateNativeCallbackExecutor(storage, FixedPrivateCallbackTransactions(
        PrivateConnectionProvider(host, custody)))
    def register_original(intent):
        if intent.get("p_workspace_id") != w or storage.signed_producer()["sub"] != producer:
            raise PermissionError("Foreign original or producer for the reviewed encounter")
        return callbacks.register_original(intent)

    def complete_listening(intent):
        if p is None or intent.get("p_production_id") != p or storage.signed_producer()["sub"] != producer:
            raise PermissionError("Foreign production or producer for the reviewed encounter")
        return callbacks.complete_listening(intent)

    selector = FirstMasterSelection(storage, w, p) if p is not None else _no_production
    carrier = BoundNativeListeningCarrier(storage, p, selector,
                                         register_original, complete_listening)
    return HostBindings(storage, carrier)
