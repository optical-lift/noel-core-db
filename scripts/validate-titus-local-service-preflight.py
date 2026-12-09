#!/usr/bin/env python3
"""Sanitized preflight for the disposable local Titus signed-service footprint.

Raw CLI output and credential values stay in memory and are never written to logs.
This checks only the job-owned loopback project; it has no hosted fallback.
"""
import argparse
import ipaddress
import os
import re
import subprocess
import sys
import urllib.error
import urllib.parse
import urllib.request


HOSTED_CREDENTIALS = (
    "NOEL_CORE_DATABASE_URL", "DATABASE_URL", "SUPABASE_DB_URL",
    "SUPABASE_ACCESS_TOKEN", "SUPABASE_SERVICE_ROLE_KEY", "SUPABASE_SECRET_KEY",
)
EXPECTED_SCHEMAS = "public,graphql_public,atlas"
EXPECTED_DB = re.compile(r"^postgresql://postgres:postgres@127[.]0[.]0[.]1:([0-9]+)/postgres$")


class PreflightFailure(Exception):
    def __init__(self, message, facts):
        super().__init__(message)
        self.message = message
        self.facts = list(facts)


def parse_status_env(raw):
    values = {}
    for line in raw.splitlines():
        line = line.strip()
        if line.startswith("export "):
            line = line[7:].lstrip()
        if "=" not in line:
            continue
        name, value = line.split("=", 1)
        values[name.strip()] = value.strip().strip('"').strip("'")
    return values


def loopback_api(api):
    try:
        parsed = urllib.parse.urlsplit(api)
        if parsed.scheme != "http" or parsed.username or parsed.password:
            return False
        if parsed.path not in ("", "/") or parsed.query or parsed.fragment:
            return False
        if not parsed.port:
            return False
        host = parsed.hostname
        return host == "localhost" or ipaddress.ip_address(host).is_loopback
    except (ValueError, TypeError):
        return False


def psql_identity(db_url):
    query = """
SELECT current_database();
SELECT setting
FROM pg_db_role_setting AS rs
JOIN pg_roles AS r ON r.oid = rs.setrole
JOIN pg_database AS d ON d.oid = rs.setdatabase
CROSS JOIN LATERAL unnest(rs.setconfig) AS config(setting)
WHERE r.rolname = 'authenticator'
  AND d.datname = current_database()
  AND setting LIKE 'pgrst.db_schemas=%';
"""
    result = subprocess.run(
        ["psql", db_url, "-X", "-A", "-t", "-v", "ON_ERROR_STOP=1", "-c", query],
        capture_output=True, text=True, check=False,
    )
    if result.returncode != 0:
        return None
    return [line.strip() for line in result.stdout.splitlines() if line.strip()]


def http_status(url, headers):
    request = urllib.request.Request(url, headers=headers, method="GET")
    try:
        with urllib.request.urlopen(request, timeout=8) as response:
            return response.status
    except urllib.error.HTTPError as error:
        return error.code
    except Exception:
        return None


def evaluate(db_url, expected_port, status_runner=subprocess.run,
             psql_runner=psql_identity, request_runner=http_status):
    facts = []

    def require(condition, success, failure):
        facts.append(("PASS " if condition else "FAIL ") + (success if condition else failure))
        if not condition:
            raise PreflightFailure(failure, facts)

    if any(os.environ.get(name) for name in HOSTED_CREDENTIALS):
        require(False, "", "Hosted credential guard rejected")
    require(True, "Hosted credential guard passed", "Hosted credential guard rejected")

    try:
        status = status_runner(
            ["supabase", "status", "-o", "env"],
            capture_output=True, text=True, check=False,
        )
        status_ok = status.returncode == 0
        values = parse_status_env(status.stdout or "")
    except Exception:
        status_ok = False
        values = {}
    require(status_ok, "Supabase CLI status command succeeded",
            "Supabase CLI status command failed")

    api = values.get("API_URL", "")
    anon_key = values.get("ANON_KEY") or values.get("SUPABASE_ANON_KEY") or ""
    require(bool(api), "API URL field present", "API URL field absent")
    require(bool(anon_key), "Anon-key field present", "Anon-key field absent")

    parsed_db = EXPECTED_DB.fullmatch(db_url)
    require(bool(parsed_db) and int(parsed_db.group(1)) == int(expected_port),
            "Disposable database URL is loopback and matches the allocated port",
            "Disposable database identity rejected")
    require(values.get("DB_URL") == db_url,
            "Supabase CLI database identity matched",
            "Supabase CLI database identity rejected")

    is_local = loopback_api(api)
    require(is_local, "API destination confirmed loopback",
            "API destination rejected as non-loopback")

    try:
        identity = psql_runner(db_url)
    except Exception:
        identity = None
    require(identity == ["postgres", "pgrst.db_schemas=" + EXPECTED_SCHEMAS],
            "Disposable PostgreSQL and Atlas-schema configuration confirmed",
            "Disposable database identity or Atlas-schema configuration failed")

    auth_status = request_runner(api.rstrip("/") + "/auth/v1/health",
                                 {"apikey": anon_key})
    require(auth_status == 200, "GoTrue and API gateway ready",
            "GoTrue or API gateway unavailable")

    rest_status = request_runner(api.rstrip("/") + "/rest/v1/",
                                 {"apikey": anon_key, "Accept-Profile": "atlas"})
    require(rest_status == 200, "PostgREST Atlas schema exposure and reload confirmed",
            "PostgREST Atlas schema exposure or reload failed")
    return facts


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--db-url", required=True)
    parser.add_argument("--expected-port", type=int, required=True)
    args = parser.parse_args()
    try:
        facts = evaluate(args.db_url, args.expected_port)
    except PreflightFailure as failure:
        for fact in failure.facts:
            print(fact)
        print("FAIL " + failure.message)
        return 1
    for fact in facts:
        print(fact)
    print("PASS Titus disposable signed-service preflight")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
