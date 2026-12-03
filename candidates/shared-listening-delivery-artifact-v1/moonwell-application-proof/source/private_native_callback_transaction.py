"""HELD source-only transaction adapter for the two private native callbacks.

This is NOT a connection provider, credential holder, queue, listener, public
endpoint or deployable host. A future separately approved source-owned worker
must inject a *fresh*, already-authenticated database connection context.
The factory refuses inherited sessions, wrong database identities and missing
transaction boundaries, then changes role only within a fresh transaction.

No bearer, JWT claim, SQL/function name, database URL, role or identifier
comes from the caller. The existing PrivateNativeCallbackExecutor separately
performs genuine GoTrue verification and binds only verified LOCAL claims;
the underlying Noel functions recheck source and session under locks.
"""
from __future__ import annotations

from contextlib import contextmanager


# Exact identities correspond to the separately held Noel role source.
_RUNTIME = "transcript_core_private_callback_runtime_v1"
_EXECUTOR = "transcript_core_private_callback_executor_v1"
_CHECK_LOGIN = "SELECT session_user::text, current_user::text"
_CHECK_ACTIVE = "SELECT current_user::text"
_ENTER_EXECUTOR = "SET LOCAL ROLE transcript_core_private_callback_executor_v1"


class FixedPrivateCallbackTransactions:
    """Injects only the approved host's connection *provider*, never a DSN.

    The provider must return a context manager yielding a psycopg-compatible
    connection; its genuine session_user must equal the fixed private login.
    The connection must be idle, support an explicit fresh transaction, and
    provide a cursor context manager. An available DB connection is NOT
    authorization to activate this class in production.
    """

    def __init__(self, open_connection):
        if not callable(open_connection):
            raise ValueError("Approved private connection provider required")
        self._open_connection = open_connection

    @contextmanager
    def __call__(self):
        with self._open_connection() as connection:
            # PostgreSQL/libpq: IDLE is status 0. Never turn a pre-existing
            # transaction or session role into this worker's authorization.
            status = getattr(getattr(connection, "info", None),
                             "transaction_status", None)
            if status is None or type(status) is bool or int(status) != 0:
                raise PermissionError("Fresh private transaction required")
            if not callable(getattr(connection, "transaction", None)):
                raise PermissionError("Explicit transaction boundary required")
            if not callable(getattr(connection, "cursor", None)):
                raise PermissionError("Private database cursor required")

            with connection.transaction():
                with connection.cursor() as cursor:
                    cursor.execute(_CHECK_LOGIN)
                    row = cursor.fetchone()
                    if (not isinstance(row, (tuple, list)) or len(row) != 2 or
                            row[0] != _RUNTIME or row[1] != _RUNTIME):
                        raise PermissionError("Wrong source-owned database identity")

                    # The exact pre-approved role is hardcoded; never accept
                    # arbitrary role names or SET statements from an upload.
                    cursor.execute(_ENTER_EXECUTOR)
                    cursor.execute(_CHECK_ACTIVE)
                    active = cursor.fetchone()
                    if (not isinstance(active, (tuple, list)) or
                            len(active) != 1 or active[0] != _EXECUTOR):
                        raise PermissionError("Private callback role switch denied")
                    yield cursor
