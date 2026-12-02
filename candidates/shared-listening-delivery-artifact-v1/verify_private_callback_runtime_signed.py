"""TEST ONLY. Genuine loopback LOGIN through the existing signed callback fixture.
No hosted credentials, real media, deployable carrier, or production authority.
The canonical executor and native signed Storage/GoTrue helpers stay unchanged.
"""
import argparse
import base64
import hashlib
import hmac
import json
import os
from pathlib import Path
import re
import secrets
import subprocess
import sys
from contextlib import contextmanager

import verify_private_callback_executor_signed as executor

native = executor.native
RUNTIME = "transcript_core_private_callback_runtime_v1"
ROLE = executor.ROLE
IDENTITY = "SELECT session_user::text || '/' || current_user::text;"
BEFORE = RUNTIME + "/" + RUNTIME
DURING = RUNTIME + "/" + ROLE
CLEAN = ("SELECT session_user::text || '/' || current_user::text || '/' || "
         "CASE WHEN coalesce(current_setting('request.jwt.claims',true),'')='' "
         "AND coalesce(current_setting('request.jwt.claim.sub',true),'')='' "
         "THEN 'clean' ELSE 'dirty' END;")
NULL_ORIGINAL = executor._REGISTER + "(NULL::uuid,NULL::uuid,NULL::text,NULL::text,NULL::bigint,NULL::text)"
NULL_COMPLETE = executor._COMPLETE + "(NULL::uuid,NULL::uuid,NULL::integer,NULL::uuid,NULL::text,NULL::jsonb,NULL::jsonb,NULL::jsonb)"
SUCCESS = "PASS genuine disposable runtime login, fixed SET LOCAL callbacks, signed native GoTrue/Storage, transaction reset and denial; no publication or hosted credentials."
HOSTED = ("NOEL_CORE_DATABASE_URL", "DATABASE_URL", "SUPABASE_DB_URL",
          "SUPABASE_ACCESS_TOKEN", "SUPABASE_SERVICE_ROLE_KEY", "SUPABASE_SECRET_KEY")


def require(condition, label):
    if not condition:
        raise RuntimeError(label)


def validate_local(db, isolated):
    require(not any(os.environ.get(k) for k in HOSTED), "Hosted credential environment forbidden")
    pattern = (r"postgresql://postgres:ephemeral-fixture-only@127[.]0[.]0[.]1:5432/postgres"
               if isolated else r"postgresql://postgres:postgres@127[.]0[.]0[.]1:[0-9]+/postgres")
    require(re.fullmatch(pattern, db) is not None, "Exact disposable loopback database required")
    port = int(db.rsplit(":", 1)[1].split("/")[0])
    require(0 < port < 65536, "Invalid local DB port")
    return port


def psql(port, user, password, statement):
    # Do not inherit libpq service files, routing, passwords or PGOPTIONS.
    env = {k: v for k, v in os.environ.items() if not k.startswith("PG")}
    env.update(PGPASSWORD=password, PGPASSFILE="/dev/null",
               PGSSLMODE="disable", PGGSSENCMODE="disable",
               PGCONNECT_TIMEOUT="10", LC_ALL="C")
    return subprocess.run(
        ["psql", "-XAtqw", "-h", "127.0.0.1", "-p", str(port), "-U", user,
         "-d", "postgres", "-v", "ON_ERROR_STOP=1", "-v", "VERBOSITY=sqlstate", "-f", "-"],
        input=statement, env=env, capture_output=True, text=True, timeout=60)


def lines(result):
    return result.stdout.splitlines()


def failure(result):
    match = re.search(r"psql:<stdin>:(\d+): ERROR:\s*([A-Z0-9]{5})", result.stderr)
    return (int(match.group(1)), match.group(2)) if match else (0, "unknown")


def scram(password):
    # Send only a SCRAM verifier over stdin to the local admin connection.
    # Neither the password nor verifier is printed or placed in artifacts.
    salt = secrets.token_bytes(16)
    salted = hashlib.pbkdf2_hmac("sha256", password.encode("ascii"), salt, 4096)
    client = hmac.digest(salted, b"Client Key", "sha256")
    server = hmac.digest(salted, b"Server Key", "sha256")
    b64 = lambda v: base64.b64encode(v).decode("ascii")
    return "SCRAM-SHA-256$4096:" + b64(salt) + "$" + b64(hashlib.sha256(client).digest()) + ":" + b64(server)


class RuntimeProof:
    def __init__(self, db, isolated):
        self.port = validate_local(db, isolated)
        self.admin_password = "ephemeral-fixture-only" if isolated else "postgres"
        self.password = secrets.token_urlsafe(48)
        self.calls = 0
        self.denials = 0

    def admin(self, statement):
        result = psql(self.port, "postgres", self.admin_password, statement)
        require(result.returncode == 0, "Disposable admin operation failed")
        return lines(result)

    def connect(self, statement, password=None):
        return psql(self.port, RUNTIME, self.password if password is None else password, statement)

    def reject_password(self, password):
        result = self.connect(IDENTITY, password)
        require(result.returncode != 0 and not result.stdout and
                "password authentication failed" in result.stderr.lower(),
                "Password authentication was not proven to reject invalid credentials")

    @contextmanager
    def credential(self):
        require(self.admin("SELECT session_user::text || '/' || current_user::text;") == ["postgres/postgres"],
                "Wrong disposable admin identity")
        require(self.admin("SELECT (rolcanlogin AND NOT rolinherit AND NOT rolsuper AND "
                           "NOT rolbypassrls AND rolpassword IS NULL)::text "
                           "FROM pg_authid WHERE rolname='" + RUNTIME + "';") == ["true"],
                "Expected fresh passwordless restricted runtime role")
        try:
            self.admin("ALTER ROLE " + RUNTIME + " PASSWORD '" + scram(self.password) + "';")
            self.reject_password(secrets.token_urlsafe(48))
            result = self.connect(IDENTITY)
            require(result.returncode == 0 and lines(result) == [BEFORE],
                    "Dedicated runtime password authentication or exact identity failed")
            yield self
        finally:
            self.admin("ALTER ROLE " + RUNTIME + " PASSWORD NULL;")
            require(self.admin("SELECT (rolpassword IS NULL)::text FROM pg_authid WHERE rolname='" + RUNTIME + "';") == ["true"],
                    "Disposable credential cleanup failed")
            self.reject_password(self.password)
            self.password = None

    def denied(self, sql, state, switched=False):
        prefix = "BEGIN;\n" + IDENTITY + "\n"
        expected = [BEFORE]
        if switched:
            prefix += "SET LOCAL ROLE " + ROLE + ";\n" + IDENTITY + "\n"
            expected.append(DURING)
        result = self.connect(prefix + sql + "\nROLLBACK;\n")
        require(result.returncode != 0 and lines(result) == expected and
                failure(result) == (prefix.count("\n") + 1, state),
                "Expected genuine runtime denial at intended statement: " + str(failure(result)))

    def boundaries(self):
        for other in ("postgres", "anon", "authenticated", "service_role"):
            self.denied("SET LOCAL ROLE " + other + ";", "42501")
        for call in (NULL_ORIGINAL, NULL_COMPLETE):
            self.denied("SELECT " + call + ";", "42501")
            self.denied("SELECT " + call + ";", "22023", switched=True)
        for table in ("transcript_core.assets", "auth.sessions", "storage.objects"):
            for switched in (False, True):
                self.denied("SELECT 1 FROM " + table + " LIMIT 1;", "42501", switched)
        for ending in ("COMMIT", "ROLLBACK"):
            result = self.connect("BEGIN;\n" + IDENTITY + "\nSET LOCAL ROLE " + ROLE +
                                  ";\n" + IDENTITY + "\n" + ending + ";\n" + CLEAN)
            require(result.returncode == 0 and lines(result) == [BEFORE, DURING, BEFORE + "/clean"],
                    "Transaction-local role did not reset")
        print("PASS actual LOGIN authentication, invalid password, unrelated SET, direct table/callback denial and transaction reset", flush=True)

    def execute(self, db, claims, function_call, expected_denial=False):
        require(function_call.startswith((executor._REGISTER + "(", executor._COMPLETE + "(")),
                "Only existing fixed fixture callback functions permitted")
        # Existing wrapper verifies the genuine GoTrue bearer and native
        # session before this method. SQL claims never enter command arguments.
        statement = ("BEGIN;\n" + IDENTITY + "\nSET LOCAL ROLE " + ROLE + ";\n" + IDENTITY + "\n"
                     "SELECT set_config('request.jwt.claims'," +
                     native.literal(json.dumps(claims, separators=(",", ":"))) + ",true) IS NOT NULL;\n"
                     "SELECT set_config('request.jwt.claim.sub'," +
                     native.literal(claims["sub"]) + ",true) IS NOT NULL;\n"
                     "SELECT " + function_call + "::text;\nCOMMIT;\n" + CLEAN)
        result = self.connect(statement)
        output = lines(result)
        require(output[:4] == [BEFORE, DURING, "t", "t"], "Runtime login/role/claims setup did not complete")
        if expected_denial:
            line, state = failure(result)
            require(result.returncode != 0 and output == [BEFORE, DURING, "t", "t"] and
                    line == 7 and state in ("42501", "22023", "23514", "23505"),
                    "Expected callback-specific denial, got " + str((line, state)))
            self.denials += 1
            return None
        require(result.returncode == 0 and len(output) == 6 and output[-1] == BEFORE + "/clean",
                "Authenticated runtime callback or transaction reset failed: " + str(failure(result)))
        receipt = json.loads(output[4])
        require(receipt.get("publication_approved") is False, "Unexpected publication authority")
        self.calls += 1
        return receipt


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--db-url", required=True)
    parser.add_argument("--output")
    parser.add_argument("--isolated", action="store_true")
    args = parser.parse_args()
    require(args.isolated == (args.output is None), "Isolated mode has no signed proof output")
    proof = RuntimeProof(args.db_url, args.isolated)
    with proof.credential():
        proof.boundaries()
        if not args.isolated:
            # Reuse the existing signed matrix and its canonical replay checks.
            # Interpose ONLY the fixed wrapper transaction, not admin fixtures.
            executor.execute_wrapper = proof.execute
            executor.main()
            require(proof.calls >= 4 and proof.denials >= 3,
                    "Signed callback matrix did not execute through real runtime login")
    if not args.isolated:
        Path(args.output).write_text(SUCCESS + "\n")
    print("PASS disposable runtime credential removed and old password rejected", flush=True)


if __name__ == "__main__":
    try:
        main()
    except Exception as error:
        # Never print SQL, password, verifier, bearer, receipt or raw stderr.
        message = str(error) if type(error) is RuntimeError else type(error).__name__
        print("FAIL runtime proof: " + message, file=sys.stderr)
        sys.exit(1)
