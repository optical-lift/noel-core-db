"""Held outbound job coordinator; no executable host wiring or live transport.

The source and completion adapters are injected, never chosen by job data.
No public listener, cloud fallback, producer bearer, or credential reader.
"""
from __future__ import annotations

from contextlib import contextmanager
from dataclasses import dataclass, field
from datetime import datetime
import fcntl
import hashlib
import json
import os
from pathlib import Path
import re
import stat
import tempfile
import threading
import time
from typing import Protocol
from uuid import UUID


class Unavailable(Exception):
    """Transport cannot confirm the outcome. Never imply rollback."""


class Denied(Exception):
    """Definitive authority denial. Stop; no fallback or blind retry."""


class ContractError(Exception):
    """Malformed or incompatible trusted adapter result."""


class PreparationFailure(Exception):
    def __init__(self, retryable: bool):
        super().__init__("Local preparation failed")
        if type(retryable) is not bool:
            raise ContractError("Invalid failure classification")
        self.retryable = retryable


def uuid(value):
    if type(value) is not str or str(UUID(value)) != value:
        raise ContractError("Noncanonical identity")
    return value


def digest(value):
    if type(value) is not str or re.fullmatch(r"[0-9a-f]{64}", value) is None:
        raise ContractError("Noncanonical digest")
    return value


def expiry(value):
    if type(value) is not str:
        raise ContractError("Missing server lease deadline")
    try:
        result = datetime.fromisoformat(value.replace("Z", "+00:00"))
        if result.utcoffset() is None:
            raise ValueError()
    except ValueError:
        raise ContractError("Invalid server lease deadline") from None
    return result


def canonical(value):
    try:
        return json.dumps(value, sort_keys=True, separators=(",", ":"),
                          ensure_ascii=True, allow_nan=False).encode("ascii")
    except (TypeError, ValueError):
        raise ContractError("Invalid checkpoint evidence") from None


@dataclass(frozen=True)
class Job:
    workspace: str
    job: str
    production: str
    revision: str
    asset: str
    profile: str
    export: str
    attempt: int
    lease: str = field(repr=False)

    def __post_init__(self):
        for value in (self.workspace, self.job, self.production, self.revision,
                      self.asset, self.profile, self.lease):
            uuid(value)
        digest(self.export)
        if type(self.attempt) is not int or not 1 <= self.attempt <= 3:
            raise ContractError("Invalid attempt")

    @classmethod
    def from_claim(cls, workspace, value):
        if not isinstance(value, dict) or value.get("publication_approved") is not False:
            raise ContractError("Private claim required")
        fields = ("workspaceId", "jobId", "productionId", "manuscriptRevisionId",
                  "sourceAssetId", "profileId", "exportId", "attempt", "leaseId")
        if set(value) != set(fields) | {"status", "leaseExpiresAt", "retryAt", "reason", "publication_approved"}:
            raise ContractError("Exact selected-export claim required")
        try:
            job = cls(*(value[k] for k in fields))
        except (KeyError, ValueError, TypeError):
            raise ContractError("Invalid claim") from None
        if job.workspace != workspace:
            raise ContractError("Foreign workspace claim")
        job.check_lease(value)
        return job

    def check_lease(self, value):
        if (not isinstance(value, dict) or value.get("jobId") != self.job
                or type(value.get("attempt")) is not int
                or value["attempt"] != self.attempt
                or value.get("leaseId") != self.lease or value.get("status") != "processing"
                or value.get("retryAt") is not None or value.get("reason") is not None):
            raise ContractError("Lease response mismatch")
        return expiry(value.get("leaseExpiresAt"))

    def check_receipt(self, receipt, artifact_sha256=None):
        if (not isinstance(receipt, dict)
                or receipt.get("contractVersion") != "transcript_core_verified_listening_completion_v1"
                or receipt.get("productionId") != self.production
                or receipt.get("manuscriptRevisionId") != self.revision
                or receipt.get("publication_approved") is not False
                or not isinstance(receipt.get("binding"), dict)
                or receipt["binding"].get("publication_approved") is not False):
            raise ContractError("Canonical completion mismatch")
        uuid(receipt.get("productionMasterId"))
        actual = digest(receipt["binding"].get("artifact_sha256"))
        if artifact_sha256 is not None and actual != artifact_sha256:
            raise ContractError("Completion artifact mismatch")
        return receipt

    def check_recovery(self, result, artifact_sha256=None):
        if (not isinstance(result, dict)
                or result.get("contractVersion") != "transcript_core_outbound_completion_recovery_v1"
                or result.get("jobId") != self.job
                or type(result.get("attempt")) is not int or result["attempt"] != self.attempt
                or result.get("exportId") != self.export
                or result.get("publication_approved") is not False):
            raise ContractError("Recovery response mismatch")
        if result.get("state") == "committed":
            return self.check_receipt(result.get("completionReceipt"), artifact_sha256)
        if result.get("state") == "not_committed" and result.get("completionReceipt", False) is None:
            return None
        raise ContractError("Invalid recovery state")


def validate_intent(job, value):
    # Reuse the existing native executor's exact field vocabulary.
    from private_native_callback_executor import _COMPLETION_KEYS, _EVIDENCE_KEYS
    if not isinstance(value, dict) or set(value) != _COMPLETION_KEYS:
        raise ContractError("Exact native completion intent required")
    if (value["p_production_id"] != job.production
            or value["p_manuscript_revision_id"] != job.revision
            or value["p_delivery_profile_id"] != job.profile
            or type(value["p_master_ordinal"]) is not int or value["p_master_ordinal"] != 1
            or value["p_profile_rule_version"] != "native_private_mp3_v1"
            or not isinstance(value["p_profile_configuration"], dict)
            or value["p_profile_configuration"].get("publication_approved") is not False
            or not isinstance(value["p_timeline_manifest"], dict)
            or not value["p_timeline_manifest"]):
        raise ContractError("Native intent does not match claimed job")
    e = value["p_evidence"]
    if (not isinstance(e, dict) or set(e) != _EVIDENCE_KEYS
            or e.get("publication_approved") is not False or e.get("export_id") != job.export):
        raise ContractError("Exact private export evidence required")
    for k in ("original_sha256", "extracted_sha256", "intake_receipt_sha256",
              "master_sha256", "mp3_sha256", "export_receipt_sha256"):
        digest(e[k])
    for k in ("original_object_id", "master_object_id", "mp3_object_id"):
        uuid(e[k])
    for k, limit in (("original_byte_size", 8388608), ("master_byte_size", 2147483648),
                     ("mp3_byte_size", 536870912)):
        if type(e[k]) is not int or not 0 < e[k] <= limit:
            raise ContractError("Invalid native byte size")
    for k in ("original_object_version", "master_object_version", "mp3_object_version"):
        v = e[k]
        if type(v) is not str or not 1 <= len(v) <= 200 or any(ord(c) < 32 or ord(c) == 127 for c in v):
            raise ContractError("Invalid native object version")
    return e["mp3_sha256"]


class Transport(Protocol):
    """Fixed methods only. Each operation returns after confirmed commit.

    Implementations must use fresh scoped transactions and bounded timeouts,
    and map definitive denials separately from unknown transport outcomes.
    """
    def claim(self, workspace: str) -> dict | None: ...
    def heartbeat(self, job: Job) -> dict: ...
    def recover(self, job: Job) -> dict: ...
    def report_failure(self, job: Job, retryable: bool) -> dict: ...
    def reap(self, workspace: str) -> dict | None: ...


class NativePipeline(Protocol):
    """Local source-bound adapter to existing native narration components.

    prepare checks exact source and voice authorization and local artifacts.
    If resume_only, reopen verified immutable evidence; do not regenerate.
    Guard must be checked around every bounded operation; long subprocesses
    must be cancellable. No live source creation or publication here.
    """
    def prepare(self, job: Job, guard: LeaseGuard, *, resume_only: bool) -> dict: ...
    def complete(self, job: Job, evidence: dict) -> dict: ...


@dataclass(frozen=True)
class Checkpoint:
    job: Job = field(repr=False)
    phase: str
    evidence_sha256: str | None = None
    artifact_sha256: str | None = None

    def __post_init__(self):
        if self.phase not in ("claimed", "completion_pending", "failure_pending"):
            raise ContractError("Invalid journal phase")
        if self.phase == "completion_pending":
            digest(self.evidence_sha256)
            digest(self.artifact_sha256)
        elif self.evidence_sha256 is not None or self.artifact_sha256 is not None:
            raise ContractError("Unexpected evidence digest")


class Journal:
    """Single private local recovery slot, not a canonical job ledger.

    Directory must already exist, owned by the executing non-shared account.
    Only exact job identity, current attempt lease and evidence digest stored.
    No producer tokens, source text, audio, DB credentials or arbitrary paths.
    Local lease custody is an activation gate, not a production authorization.
    """
    def __init__(self, root: Path):
        self.root = Path(root)
        self.path = self.root / "active-job.json"
        self.claim_marker = self.root / "claim-pending"
        self._validate_root()

    def _validate_root(self):
        if not self.root.is_absolute() or self.root.resolve() != self.root:
            raise PermissionError("Exact nonsymlink private journal root required")
        info = self.root.lstat()
        if (not stat.S_ISDIR(info.st_mode) or info.st_uid != os.geteuid()
                or info.st_mode & 0o077):
            raise PermissionError("Private journal ownership/mode required")

    def _open(self, path, flags):
        fd = os.open(path, flags | os.O_NOFOLLOW, 0o600)
        info = os.fstat(fd)
        if (not stat.S_ISREG(info.st_mode) or info.st_uid != os.geteuid()
                or info.st_mode & 0o077 or info.st_nlink != 1):
            os.close(fd)
            raise PermissionError("Private journal file required")
        return fd

    @contextmanager
    def locked(self):
        self._validate_root()
        fd = self._open(self.root / ".worker.lock", os.O_CREAT | os.O_RDWR)
        try:
            fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
            yield
        finally:
            os.close(fd)

    def load(self):
        try:
            fd = self._open(self.path, os.O_RDONLY)
        except FileNotFoundError:
            return None
        with os.fdopen(fd, "rb") as f:
            raw = f.read(8193)
        try:
            if len(raw) > 8192:
                raise ValueError()
            value = json.loads(raw)
            if set(value) != {"version", "job", "phase", "evidence_sha256", "artifact_sha256"} or value["version"] != 1:
                raise ValueError()
            return Checkpoint(Job(**value["job"]), value["phase"], value["evidence_sha256"], value["artifact_sha256"])
        except (ValueError, TypeError, KeyError, ContractError):
            raise ContractError("Invalid private journal; operator reconciliation required") from None

    def _sync_root(self):
        fd = os.open(self.root, os.O_RDONLY | os.O_DIRECTORY)
        try:
            os.fsync(fd)
        finally:
            os.close(fd)

    def save(self, checkpoint):
        self._validate_root()
        data = canonical({"version": 1, "job": vars(checkpoint.job),
                          "phase": checkpoint.phase, "evidence_sha256": checkpoint.evidence_sha256,
                          "artifact_sha256": checkpoint.artifact_sha256})
        self._atomic_write(self.path, data)

    def _atomic_write(self, target, data):
        fd, name = tempfile.mkstemp(prefix=".checkpoint-", dir=self.root)
        try:
            with os.fdopen(fd, "wb") as f:
                f.write(data)
                f.flush()
                os.fsync(f.fileno())
            os.replace(name, target)
            self._sync_root()
        finally:
            if os.path.exists(name):
                os.unlink(name)

    def clear(self):
        self.path.unlink()
        self._sync_root()

    def has_claim_pending(self):
        try:
            fd = self._open(self.claim_marker, os.O_RDONLY)
        except FileNotFoundError:
            return False
        with os.fdopen(fd, "rb") as f:
            if f.read(32) != b"claim-pending-v1":
                raise ContractError("Invalid pending-claim marker")
        return True

    def mark_claim_pending(self):
        if self.has_claim_pending():
            raise ContractError("Uncertain claim requires operator reconciliation")
        self._atomic_write(self.claim_marker, b"claim-pending-v1")

    def clear_claim_pending(self):
        if self.has_claim_pending():
            self.claim_marker.unlink()
            self._sync_root()


class LeaseGuard:
    """Independent heartbeat during local preparation, with a conservative
    monotonic safety window. Server time/lease checks remain authoritative.
    A transport timeout must be bounded by the reviewed adapter.
    """
    def __init__(self, transport, job, *, interval=30, safety_window=90, clock=time.monotonic):
        if not 0 < interval < safety_window < 120:
            raise ValueError("Invalid lease safety window")
        self.transport, self.job = transport, job
        self.interval, self.window, self.clock = interval, safety_window, clock
        self.stop_event = threading.Event()
        self.lost = threading.Event()
        self.deadline = 0.0
        self.thread = None

    def refresh(self):
        start = self.clock()
        self.job.check_lease(self.transport.heartbeat(self.job))
        self.deadline = start + self.window
        self.check()

    def check(self):
        if self.lost.is_set() or self.clock() >= self.deadline:
            raise Unavailable("Local lease guard stopped")

    def _loop(self):
        while not self.stop_event.wait(self.interval):
            try:
                self.refresh()
            except Exception:
                self.lost.set()
                return

    def __enter__(self):
        self.refresh()
        self.thread = threading.Thread(target=self._loop, name="lease-guard", daemon=True)
        self.thread.start()
        return self

    def __exit__(self, *exc):
        self.stop_event.set()
        self.thread.join()
        # No heartbeat may race the completion call. The caller checks the
        # guard and renews synchronously again before invoking completion.


class OutboundWorker:
    """One workspace, one job at a time; no runtime credentials or entrypoint."""
    def __init__(self, workspace, journal: Journal, transport: Transport, pipeline: NativePipeline):
        self.workspace = uuid(workspace)
        self.journal, self.transport, self.pipeline = journal, transport, pipeline

    def run_once(self):
        """Return a fixed outcome, never exception text or private payload.

        idle/completed/failure_reported/review_held: safe to continue polling.
        deferred: retry exact reconciliation on same local checkpoint.
        blocked: preserve state; explicit operator reconciliation required.
        """
        try:
            with self.journal.locked():
                return self._run_locked()
        except Unavailable:
            return "deferred"
        except Exception:
            # Unexpected adapter errors also stop without exposing source,
            # credentials or payloads. BaseException still permits shutdown.
            return "blocked"

    def run_until_stopped(self, stop: threading.Event, *, idle_delay=5, retry_delay=10):
        """Injected host loop. Returns on shutdown or a blocked outcome.

        No default host, unbounded immediate retry, or hidden auto-restart.
        A future service launcher must preserve blocked state across restarts.
        """
        if not 1 <= idle_delay <= 60 or not 1 <= retry_delay <= 60:
            raise ValueError("Bounded polling interval required")
        while not stop.is_set():
            result = self.run_once()
            if result == "blocked":
                return "blocked"
            if result == "deferred":
                stop.wait(retry_delay)
            elif result == "idle":
                stop.wait(idle_delay)
            else:
                stop.wait(1)
        return "stopped"

    def _claim_checkpoint(self, raw):
        return Checkpoint(Job.from_claim(self.workspace, raw), "claimed")

    def _recover_checkpoint(self, cp):
        return cp.job.check_recovery(self.transport.recover(cp.job), cp.artifact_sha256)

    def _failure_checkpoint(self, job):
        return Checkpoint(job, "failure_pending")

    def _check_failure(self, job, result, retryable):
        expected = "failed_retryable" if retryable and job.attempt < 3 else "failed_terminal"
        if (not isinstance(result, dict) or result.get("jobId") != job.job
                or type(result.get("attempt")) is not int or result["attempt"] != job.attempt
                or result.get("status") != expected or result.get("leaseId", False) is not None):
            raise ContractError("Failure receipt mismatch")

    def _completion_checkpoint(self, cp, evidence):
        raw = canonical(evidence)
        if len(raw) > 2 * 1024 * 1024:
            raise ContractError("Unbounded native completion intent")
        evidence = json.loads(raw)
        artifact = validate_intent(cp.job, evidence)
        fingerprint = hashlib.sha256(raw).hexdigest()
        if cp.phase == "completion_pending" and (cp.evidence_sha256 != fingerprint
                                                or cp.artifact_sha256 != artifact):
            raise ContractError("Prepared completion evidence changed")
        return Checkpoint(cp.job, "completion_pending", fingerprint, artifact), evidence

    def _check_completion_receipt(self, cp, receipt, evidence):
        return cp.job.check_receipt(receipt, cp.artifact_sha256)

    def _resume_special_checkpoint(self, cp):
        return None

    def _handle_prepared(self, cp, evidence, guard):
        return None

    def _run_locked(self):
        cp = self.journal.load()
        if cp is None:
            # A lost claim response has no local identity. Server lease expiry
            # handles this; stop rather than blindly claiming another job.
            if self.journal.has_claim_pending():
                return "blocked"
            self.transport.reap(self.workspace)
            self.journal.mark_claim_pending()
            try:
                raw = self.transport.claim(self.workspace)
            except Unavailable:
                return "blocked"
            if raw is None:
                self.journal.clear_claim_pending()
                return "idle"
            cp = self._claim_checkpoint(raw)
            self.journal.save(cp)
            self.journal.clear_claim_pending()
        else:
            if cp.job.workspace != self.workspace or cp.phase == "failure_pending":
                return "blocked"
            # A durable exact job supersedes a pending acquisition marker.
            self.journal.clear_claim_pending()
            # Never render/complete until prior uncertain state is reconciled.
            special = self._resume_special_checkpoint(cp)
            if special is not None:
                return special
            result = self._recover_checkpoint(cp)
            if result is not None:
                if cp.phase != "completion_pending":
                    raise ContractError("Unexpected committed receipt")
                self.journal.clear()
                return "completed"

        job = cp.job
        guard = LeaseGuard(self.transport, job)
        try:
            with guard:
                evidence = self.pipeline.prepare(job, guard, resume_only=cp.phase == "completion_pending")
                guard.check()
        except PreparationFailure as failure:
            if cp.phase != "claimed":
                return "blocked"
            guard.check()
            guard.refresh()
            # Ambiguous failure response is not blindly retried.
            self.journal.save(self._failure_checkpoint(job))
            try:
                result = self.transport.report_failure(job, failure.retryable)
            except Unavailable:
                return "blocked"
            self._check_failure(job, result, failure.retryable)
            self.journal.clear()
            return "failure_reported"

        guard.check()
        guard.refresh()
        special = self._handle_prepared(cp, evidence, guard)
        if special is not None:
            return special
        # Same exact native request shape as the existing callback executor.
        # This is shape/binding validation only; the adapter and database
        # must independently verify actual source and object evidence.
        pending, evidence = self._completion_checkpoint(cp, evidence)
        self.journal.save(pending)
        guard.check()
        # No heartbeat in parallel with completion; database checks expiry
        # and authorization before and after writes. Unknown result retains
        # journal; subsequent run recovers before any new local work.
        receipt = self._check_completion_receipt(pending, self.pipeline.complete(job, evidence), evidence)
        recovered = self._recover_checkpoint(pending)
        if recovered != receipt:
            raise ContractError("Completion not independently reconciled")
        self.journal.clear()
        return "completed"
