"""Package-level orchestration for the existing trusted Moonwell carrier.

No new authority, network endpoint, credential storage, publication or job queue.
The existing service must supply its reviewed Keychain and callback adapters.
"""
import json

from .completed_original_verifier import CompletedOriginalVerifier, _uuid
from .completed_media_verifier import verify_completed_media, _signed_package
from .session_store import SessionUnavailable


def _require(ok, reason):
    if not ok:
        raise SessionUnavailable(reason)


def _current_session(keychain, storage, session_id, expected_subject=None):
    session = keychain.get_producer_session(session_id)
    _require(session.session_id == session_id, "Stored producer session differs")
    token = session.current_access_token()
    claims = storage.claims(token)
    subject = claims.get("sub")
    _require(_uuid(subject) and claims.get("session_id") == session_id
             and (expected_subject is None or subject == expected_subject),
             "Current producer session identity differs")
    return token, subject


def _custody(storage, token, intake_id):
    body = json.dumps({"p_intake_id": intake_id}).encode()
    receipt = storage._json("/rest/v1/rpc/titus_radio_read_completed_intake_self_api_v1", token, body)
    status = storage._json("/rest/v1/rpc/titus_radio_completed_intake_verified_self_api_v1", token, body)
    _require(isinstance(receipt, dict) and isinstance(status, dict)
             and receipt.get("contractVersion") == "titus_completed_production_intake_v1"
             and status.get("contractVersion") == "titus_completed_intake_verification_status_v1"
             and receipt.get("intakeId") == status.get("intakeId") == intake_id
             and _uuid(receipt.get("personId"))
             and receipt["personId"] == status.get("personId")
             and receipt.get("publicationApproved") is False
             and status.get("publicationApproved") is False
             and type(status.get("allFilesVerified")) is bool,
             "Current private intake is unavailable")
    slots, verified = receipt.get("slots"), status.get("verifiedSlots")
    _require(isinstance(slots, list) and isinstance(verified, list)
             and 0 < len(slots) <= 107 and len(verified) <= len(slots)
             and all(isinstance(s, dict) and _uuid(s.get("slotId"))
                     and s.get("stored") is True for s in slots)
             and all(isinstance(s, dict) and _uuid(s.get("slotId"))
                     and _uuid(s.get("assetId")) for s in verified),
             "All original files must first be stored")
    by_slot = {s["slotId"]: s for s in slots}
    by_verified = {s["slotId"]: s for s in verified}
    _require(len(by_slot) == len(slots) and len(by_verified) == len(verified)
             and set(by_verified) <= set(by_slot)
             and all(v.get("sha256") == by_slot[k].get("sha256")
                     and v.get("byteSize") == by_slot[k].get("byteSize")
                     for k, v in by_verified.items())
             and status["allFilesVerified"] == (len(by_verified) == len(by_slot)),
             "Conflicting original custody receipts")
    return receipt, by_verified


def verify_original_package(keychain, storage, callback, session_id, intake_id):
    """Verify missing original receipts only; resumable and fail-closed."""
    _require(_uuid(session_id) and _uuid(intake_id), "Exact session and intake required")
    token, subject = _current_session(keychain, storage, session_id)
    receipt, verified = _custody(storage, token, intake_id)
    verifier = CompletedOriginalVerifier(storage, callback)
    for slot in receipt["slots"]:
        if slot["slotId"] in verified:
            continue
        token, _ = _current_session(keychain, storage, session_id, subject)
        result = verifier.verify_slot(token, intake_id, slot["slotId"])
        _require(result["sha256"] == slot["sha256"] and result["byteSize"] == slot["byteSize"],
                 "Original receipt differs from selected intake")
    token, _ = _current_session(keychain, storage, session_id, subject)
    after, _, by_id = _signed_package(storage, token, intake_id)
    _require(after == receipt, "Private intake changed during verification")
    return {"intakeId": intake_id, "verifiedOriginals": len(by_id),
            "allFilesVerified": True, "publicationApproved": False}


def verify_bound_package_structure(keychain, storage, callback, session_id, intake_id,
                                   private_spool_root):
    """Run only after explicit producer WEM binding; callback enforces binding."""
    _require(_uuid(session_id) and _uuid(intake_id), "Exact session and intake required")
    token, subject = _current_session(keychain, storage, session_id)
    _signed_package(storage, token, intake_id)
    receipt = verify_completed_media(storage, callback, token, intake_id, private_spool_root)
    _current_session(keychain, storage, session_id, subject)
    return receipt
