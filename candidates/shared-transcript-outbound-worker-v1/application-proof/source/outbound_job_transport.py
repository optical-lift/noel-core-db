"""HELD fixed outbound job transport, separate from private media callbacks.

No default configuration, usable credential, enrollment, or service launcher.
The NOLOGIN Noel candidate must not be activated by this module.
"""
from contextlib import contextmanager
import hashlib
import json
import os
import re
import stat

from outbound_worker import (
    ContractError, Denied, Job, Unavailable, canonical, expiry, uuid,
)
from private_native_callback_host import ReviewedHost, DB_HOST, DRIVER_VERSION

ROLE = "transcript_core_moonwell_job_runtime_v1"
UID = 502
IDENTITY = "SELECT session_user::text,current_user::text"
CLAIM = "SELECT transcript_core_worker_v1.claim_next_v1(%s::uuid)"
HEARTBEAT = "SELECT transcript_core_worker_v1.heartbeat_v1(%s::uuid,%s::uuid,%s::integer,%s::uuid)"
RECOVER = "SELECT transcript_core_worker_v1.recover_completion_v1(%s::uuid,%s::uuid,%s::integer,%s::uuid,%s::text)"
FAIL = "SELECT transcript_core_worker_v1.report_failure_v1(%s::uuid,%s::uuid,%s::integer,%s::uuid,%s::boolean)"
REAP = "SELECT transcript_core_worker_v1.reap_next_exhausted_v1(%s::uuid)"
_DENIALS = {
    ("42501", "OUTBOUND_PRINCIPAL_REQUIRED"),
    ("42501", "OUTBOUND_PRINCIPAL_NOT_ASSIGNED"),
    ("42501", "OUTBOUND_PRODUCER_NOT_CURRENT"),
    ("42501", "OUTBOUND_JOB_UNAVAILABLE"),
    ("42501", "OUTBOUND_ASSIGNMENT_REVOKED_OR_CHANGED"),
    ("42501", "OUTBOUND_RECOVERY_UNAVAILABLE"),
    ("42501", "OUTBOUND_RENDER_RECOVERY_UNAVAILABLE"),
    ("42501", "OUTBOUND_RENDER_DISPATCH_NOT_ADMITTED"),
    ("42501", "OUTBOUND_RENDER_SOURCE_CHANGED"),
    ("42501", "OUTBOUND_REVIEW_UNAVAILABLE"),
    ("42501", "OUTBOUND_RENDER_STAGE_UNAVAILABLE"),
    ("42501", "OUTBOUND_REVIEW_SELECTION_NOT_CURRENT"),
    ("42501", "OUTBOUND_REVIEW_SELECTION_REQUIRED"),
    ("22023", "OUTBOUND_LEASE_DENIED"),
}


class WorkerCredentialCustody:
    """Distinct injection seam, never an implemented keychain reader.

    The reviewed issuer/account/rotation and concrete secret reader are
    separate gates. No environment, callback-credential or CLI fallback.
    """
    def __init__(self, host, read_worker_secret):
        if (not isinstance(host, ReviewedHost) or host.execution_uid != UID
                or not callable(read_worker_secret)):
            raise ValueError("Exact reviewed worker custody required")
        self.host = host
        self._reader = read_worker_secret

    def password(self):
        if os.getuid() != UID or os.geteuid() != UID:
            raise Denied("Wrong local worker identity")
        try:
            value = self._reader()
            if not isinstance(value, str) or not re.fullmatch(r"[A-Za-z0-9_-]{43,128}", value):
                raise ValueError()
            return value
        except Exception:
            raise Denied("Dedicated worker credential unavailable") from None


class WorkerConnectionProvider:
    """One fresh direct TLS connection per fixed operation, never pooled."""
    def __init__(self, host, custody):
        if (not isinstance(host, ReviewedHost) or host.execution_uid != UID
                or not isinstance(custody, WorkerCredentialCustody) or custody.host != host):
            raise ValueError("Distinct reviewed worker credential custody required")
        self.host, self.custody = host, custody

    @contextmanager
    def __call__(self):
        if os.getuid() != UID or os.geteuid() != UID:
            raise Denied("Wrong local worker identity")
        if any(key.startswith("PG") for key in os.environ):
            raise Denied("Unreviewed libpq environment")
        ca = self.host.ca_file
        try:
            info = ca.lstat()
            if (ca.resolve() != ca or not stat.S_ISREG(info.st_mode)
                    or info.st_uid != 0 or info.st_mode & 0o022 or info.st_size > 1048576
                    or hashlib.sha256(ca.read_bytes()).hexdigest() != self.host.ca_sha256):
                raise ValueError()
        except (OSError, ValueError):
            raise Denied("Reviewed worker CA unavailable") from None
        conn = None
        try:
            import psycopg
            if psycopg.__version__ != DRIVER_VERSION:
                raise Denied("Unreviewed PostgreSQL driver")
            conn = psycopg.connect(
                host=DB_HOST, port=5432, dbname="postgres", user=ROLE,
                password=self.custody.password(), sslmode="verify-full",
                sslrootcert=str(ca), gssencmode="disable", connect_timeout=10,
                passfile="/dev/null", application_name="transcript-core-outbound-worker",
                autocommit=False,
                options="-c statement_timeout=15000 -c lock_timeout=5000 -c idle_in_transaction_session_timeout=20000",
            )
            yield conn
        except (Denied, ContractError, Unavailable):
            raise
        except Exception:
            raise Unavailable("Worker database outcome unconfirmed") from None
        finally:
            if conn is not None:
                try:
                    conn.close()
                except Exception:
                    raise Unavailable("Worker connection outcome unconfirmed") from None


def _decode(row):
    if not isinstance(row, (tuple, list)) or len(row) != 1:
        raise ContractError("One fixed worker receipt required")
    value = row[0]
    if isinstance(value, str):
        if len(value.encode("utf-8")) > 65536:
            raise ContractError("Unbounded worker receipt")
        try:
            value = json.loads(value)
        except ValueError:
            raise ContractError("Invalid worker receipt") from None
    if value is not None and (not isinstance(value, dict) or len(canonical(value)) > 65536):
        raise ContractError("Invalid worker receipt")
    return value


def _terminal(value, *, job=None, retryable=False):
    if not isinstance(value, dict):
        raise ContractError("Failure or reap receipt required")
    uuid(value.get("jobId"))
    attempt = value.get("attempt")
    if type(attempt) is not int or not 1 <= attempt <= 3:
        raise ContractError("Failure attempt mismatch")
    if job is None:
        if attempt != 3:
            raise ContractError("Reap attempt mismatch")
        status, reason = "failed_terminal", "ATTEMPTS_EXHAUSTED"
    else:
        if value["jobId"] != job.job or attempt != job.attempt:
            raise ContractError("Failure identity mismatch")
        if retryable and attempt < 3:
            status, reason = "failed_retryable", "RETRY_PENDING"
        else:
            status = "failed_terminal"
            reason = "ATTEMPTS_EXHAUSTED" if retryable else "TERMINAL_FAILURE"
    if (value.get("status") != status or value.get("reason") != reason
            or value.get("leaseId", False) is not None
            or value.get("leaseExpiresAt", False) is not None):
        raise ContractError("Failure transition mismatch")
    if status == "failed_retryable":
        expiry(value.get("retryAt"))
    elif value.get("retryAt", False) is not None:
        raise ContractError("Unexpected retry")
    return value


class FixedWorkerTransport:
    """Only five public methods; no generic query, role switch, Auth GUC,
    callback or source creation. Identity is verified inside each transaction.
    Receipt validation runs before commit; an uncertain commit is never a denial.
    """
    def __init__(self, workspace, open_connection):
        self.workspace = uuid(workspace)
        if not callable(open_connection):
            raise ValueError("Reviewed worker connection provider required")
        self._open = open_connection

    def _workspace(self, value):
        if uuid(value) != self.workspace:
            raise Denied("Foreign worker workspace")
        return value

    def _job(self, job):
        if not isinstance(job, Job):
            raise ContractError("Exact claimed job required")
        return self._workspace(job.workspace), job.job, job.attempt, job.lease

    def _invoke(self, statement, params, validate):
        # The only callers are the five fixed methods below. Never exposed as
        # a generic remote SQL endpoint. No success until transaction exit.
        try:
            with self._open() as connection:
                status = getattr(getattr(connection, "info", None), "transaction_status", None)
                if status is None or type(status) is bool or int(status) != 0:
                    raise Denied("Fresh worker transaction required")
                with connection.transaction():
                    with connection.cursor() as cursor:
                        cursor.execute(IDENTITY)
                        if cursor.fetchone() not in ((ROLE, ROLE), [ROLE, ROLE]):
                            raise Denied("Wrong database worker identity")
                        try:
                            cursor.execute(statement, params)
                        except Exception as exc:
                            # Only the exact reviewed statement denials map to
                            # Denied; never inspect/log arbitrary error strings.
                            key = (getattr(exc, "sqlstate", None),
                                   getattr(getattr(exc, "diag", None), "message_primary", None))
                            if key in _DENIALS:
                                raise Denied("Worker authority denied") from None
                            raise Unavailable("Worker operation unconfirmed") from None
                        value = _decode(cursor.fetchone())
                        result = validate(value)
                return result
        except (Denied, ContractError, Unavailable):
            raise
        except Exception:
            # Includes commit/rollback/connect failures; no rollback claim.
            raise Unavailable("Worker transaction outcome unconfirmed") from None

    def claim(self, workspace):
        w = self._workspace(workspace)
        def validate(value):
            if value is not None:
                Job.from_claim(w, value)
            return value
        return self._invoke(CLAIM, (w,), validate)

    def heartbeat(self, job):
        def validate(value):
            job.check_lease(value)
            return value
        return self._invoke(HEARTBEAT, self._job(job), validate)

    def recover(self, job):
        def validate(value):
            job.check_recovery(value)
            return value
        return self._invoke(RECOVER, self._job(job) + (job.export,), validate)

    def report_failure(self, job, retryable):
        if type(retryable) is not bool:
            raise ContractError("Exact failure classification required")
        return self._invoke(FAIL, self._job(job) + (retryable,),
                            lambda value: _terminal(value, job=job, retryable=retryable))

    def reap(self, workspace):
        return self._invoke(REAP, (self._workspace(workspace),),
                            lambda value: None if value is None else _terminal(value))
