"""Explicit local producer verification, never a daemon or credential installer.

Run from the reviewed checkout in the already-provisioned dedicated Mac login.
The non-secret config fixes the project and existing signed host prerequisites.
"""
import argparse
import json
import os
from pathlib import Path
import re
import stat
import subprocess
import sys

from .completed_original_verifier import (
    SignedCompletedIntakeStorage, RestrictedCompletedOriginalCallback, _uuid,
)
from .completed_media_verifier import RestrictedCompletedMediaCallback
from .completed_verification_coordinator import (
    verify_original_package, verify_bound_package_structure,
)
from .session_store import MacLoginKeychain, SessionUnavailable

PROJECT = "zirqkouammpwxlqfbsvf"
ORIGIN = "https://" + PROJECT + ".supabase.co"
DATABASE = "db." + PROJECT + ".supabase.co"
FIELDS = {"serviceUser", "workerExecutable", "keychainHelper", "privateSpoolRoot",
          "publishableKey", "databaseRootCert"}


def require(condition, reason):
    if not condition:
        raise SessionUnavailable(reason)


def local_path(value, *, directory=False):
    require(isinstance(value, str) and Path(value).is_absolute(), "Absolute local path required")
    p = Path(value)
    require(not p.is_symlink() and (p.is_dir() if directory else p.is_file()),
            "Reviewed local path unavailable")
    return p


def read_config(path):
    p = local_path(str(path))
    st = p.stat()
    require(st.st_uid == os.getuid() and st.st_mode & 0o077 == 0
            and stat.S_ISREG(st.st_mode) and st.st_size <= 16384,
            "Private service-owned configuration required")
    raw = json.loads(p.read_text())
    require(isinstance(raw, dict) and set(raw) == FIELDS
            and isinstance(raw["serviceUser"], str)
            and re.fullmatch(r"[A-Za-z0-9._-]{1,80}", raw["serviceUser"])
            and raw["serviceUser"] != "root"
            and isinstance(raw["publishableKey"], str)
            and re.fullmatch(r"sb_publishable_[A-Za-z0-9_-]{8,}", raw["publishableKey"]),
            "Exact non-secret host configuration required")
    for k in ("workerExecutable", "keychainHelper", "databaseRootCert"):
        local_path(raw[k])
    spool = local_path(raw["privateSpoolRoot"], directory=True)
    require(spool.stat().st_uid == os.getuid() and spool.stat().st_mode & 0o077 == 0,
            "Private service-owned media spool required")
    return raw


def preflight(cfg):
    require(sys.platform == "darwin" and os.getuid() >= 501, "Dedicated Mac login required")
    require(not any(k.startswith("PG") for k in os.environ),
            "Unset inherited PostgreSQL connection settings")
    script = Path(__file__).with_name("install_preflight.sh")
    env = {"PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
           "MOONWELL_SERVICE_USER": cfg["serviceUser"],
           "MOONWELL_WORKER_EXECUTABLE": cfg["workerExecutable"],
           "MOONWELL_KEYCHAIN_HELPER": cfg["keychainHelper"]}
    result = subprocess.run(["/bin/bash", str(script)], env=env, capture_output=True,
                            timeout=30, check=False)
    require(result.returncode == 0, "Dedicated login, signing, Keychain or FileVault preflight failed")
    # No credential access or network request in preflight.


def execute(cfg, phase, session_id=None, intake_id=None):
    preflight(cfg)
    if phase == "preflight":
        return {"hostPreflight": "PASS", "credentialAccess": False, "publicationApproved": False}
    require(phase in ("originals", "structure") and _uuid(session_id) and _uuid(intake_id),
            "Exact phase, producer session and intake required")
    keychain = MacLoginKeychain(cfg["keychainHelper"])
    storage = SignedCompletedIntakeStorage(ORIGIN, cfg["publishableKey"])
    database = {"host": DATABASE, "port": 5432, "dbname": "postgres",
                "sslrootcert": cfg["databaseRootCert"]}
    if phase == "originals":
        receipt = verify_original_package(keychain, storage,
            RestrictedCompletedOriginalCallback(keychain, database), session_id, intake_id)
        return {"verifiedOriginals": receipt["verifiedOriginals"], "allFilesVerified": True,
                "publicationApproved": False}
    receipt = verify_bound_package_structure(keychain, storage,
        RestrictedCompletedMediaCallback(keychain, database), session_id, intake_id,
        cfg["privateSpoolRoot"])
    return {"structurallyVerified": receipt["structurallyVerified"],
            "classContentEquivalenceVerified": receipt["classContentEquivalenceVerified"],
            "publicationApproved": False}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--config", required=True, type=Path)
    parser.add_argument("--session")
    parser.add_argument("--intake")
    parser.add_argument("phase", choices=("preflight", "originals", "structure"))
    args = parser.parse_args()
    try:
        print(json.dumps(execute(read_config(args.config), args.phase, args.session, args.intake)))
    except Exception:
        # No raw response, database exception, private IDs or secret in diagnostics.
        print("STOP: local verification prerequisites or signed evidence unavailable.", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
