#!/bin/bash
set -euo pipefail

# Read-only installation gate. This script never creates an account, changes
# FileVault, installs a plist, writes a credential, or activates launchd.
: "${MOONWELL_SERVICE_USER:?Set the already-provisioned dedicated account name}"
: "${MOONWELL_WORKER_EXECUTABLE:?Set the absolute signed executable path}"
: "${MOONWELL_KEYCHAIN_HELPER:?Set the absolute Keychain bridge path}"

if [[ "$MOONWELL_SERVICE_USER" == "root" || "$(id -un)" != "$MOONWELL_SERVICE_USER" ]]; then
  echo "Run from the dedicated non-root service user's login session." >&2
  exit 2
fi
uid="$(id -u)"
if [[ "$uid" -lt 501 ]]; then
  echo "Refusing a system or root UID for the user LaunchAgent." >&2
  exit 2
fi
if id -Gn | grep -qE '(^|[[:space:]])admin([[:space:]]|$)'; then
  echo "The Moonwell service account must be a standard, non-admin account." >&2
  exit 2
fi
if ! launchctl print "gui/$uid" >/dev/null 2>&1; then
  echo "No logged-in GUI launchd domain; user LaunchAgent cannot run." >&2
  exit 2
fi
if [[ ! -x "$MOONWELL_WORKER_EXECUTABLE" || ! -x "$MOONWELL_KEYCHAIN_HELPER" ]]; then
  echo "Signed worker executable or Keychain helper is missing." >&2
  exit 2
fi
if ! codesign --verify --strict "$MOONWELL_WORKER_EXECUTABLE" >/dev/null 2>&1 ||
   ! codesign --verify --strict "$MOONWELL_KEYCHAIN_HELPER" >/dev/null 2>&1; then
  echo "Both executables must have a valid host-approved code signature." >&2
  exit 2
fi
if ! /usr/bin/security list-keychains -d user 2>/dev/null | grep -q 'login.keychain-db'; then
  echo "Dedicated user's login Keychain is not available." >&2
  exit 2
fi
if ! /usr/bin/fdesetup status 2>/dev/null | grep -q 'FileVault is On'; then
  echo "FileVault must be enabled before placing live credentials on this host." >&2
  exit 2
fi
echo "Preflight passed for the current logged-in service-user session."
echo "This confirms no launchd installation or service activation."
