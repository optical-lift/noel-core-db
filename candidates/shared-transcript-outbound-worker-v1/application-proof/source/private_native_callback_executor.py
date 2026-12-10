"""HELD private fixed-function callback executor for the existing native receiver.

This is not a network server or deployable credential host. A separately
approved source-owned runtime must inject BOTH a genuinely signed-user Storage
adapter and a private transactional database cursor factory. Neither the
database role, password, connection string, HTTP endpoint nor actor identity
comes from the upload bundle. No default executor or public RPC exists.

The factory must open one fresh owner-gated transaction, commit only on clean
exit and roll back on every exception. The database role must have *only*
the separately reviewed fixed-function authority; service_role is not enough.
All actual Storage bytes are verified by the existing receiver before these
callbacks, and existing Noel functions independently recheck native source,
Auth session, workspace editor, current object/version and replay under locks.
This module is not a substitute for those controls.
"""
from __future__ import annotations

import json
import time

from native_listening_source_evidence import _exact, _hash, _uuid

_REGISTER = (
    "SELECT transcript_core_callback_v1.private_register_verified_manuscript_original_v1("
    "%s::uuid,%s::uuid,%s::text,%s::text,%s::bigint,%s::text)"
)
_COMPLETE = (
    "SELECT transcript_core_callback_v1.private_complete_verified_listening_production_v1("
    "%s::uuid,%s::uuid,%s::integer,%s::uuid,%s::text,"
    "%s::jsonb,%s::jsonb,%s::jsonb)"
)
_COMPLETE_OUTBOUND = (
    "SELECT transcript_core_callback_v1.private_complete_outbound_listening_v1("
    "%s::uuid,%s::uuid,%s::integer,%s::uuid,%s::text,"
    "%s::jsonb,%s::jsonb,%s::jsonb,%s::uuid,%s::integer,%s::uuid,%s::jsonb)"
)
_SET_CLAIMS = "SELECT set_config('request.jwt.claims',%s::text,true)"
_SET_SUB = "SELECT set_config('request.jwt.claim.sub',%s::text,true)"
_ORIGINAL_KEYS = {
    "p_workspace_id", "p_object_id", "p_object_version",
    "p_original_sha256", "p_original_byte_size", "p_original_format",
}
_COMPLETION_KEYS = {
    "p_production_id", "p_manuscript_revision_id", "p_master_ordinal",
    "p_delivery_profile_id", "p_profile_rule_version",
    "p_profile_configuration", "p_timeline_manifest", "p_evidence",
}
_EVIDENCE_KEYS = {
    "original_object_id", "original_object_version", "original_sha256",
    "original_byte_size", "extracted_sha256", "intake_receipt_sha256",
    "master_object_id", "master_object_version", "master_sha256",
    "master_byte_size", "mp3_object_id", "mp3_object_version", "mp3_sha256",
    "mp3_byte_size", "export_receipt_sha256", "export_id",
    "publication_approved",
}


def _json(value, limit):
    if not isinstance(value, dict):
        raise ValueError("Exact native source JSON object required")
    raw = json.dumps(value, sort_keys=True, separators=(",", ":"),
                     allow_nan=False, ensure_ascii=False)
    if len(raw.encode("utf-8")) > limit:
        raise ValueError("Unbounded native source JSON")
    return raw


def _version(value):
    if not isinstance(value, str) or not 1 <= len(value) <= 200 or any(
            ord(c) < 32 or ord(c) == 127 for c in value):
        raise ValueError("Exact current object/profile version required")
    return value


class PrivateNativeCallbackExecutor:
    """Fixed private callbacks, callable only by an approved internal source host.

    The storage adapter's signed_producer() independently contacts GoTrue
    /auth/v1/user on EVERY call. Only its returned canonical verified subject,
    session, expiry and authentication role enter the disposable transaction
    GUCs. Unverified JWT claims, actor IDs and arbitrary SQL are not accepted.
    """

    def __init__(self, signed_storage, private_transaction):
        if not callable(getattr(signed_storage, "signed_producer", None)):
            raise ValueError("Independently verified GoTrue carrier required")
        if not callable(private_transaction):
            raise ValueError("Approved private transaction factory required")
        self._storage = signed_storage
        self._transaction = private_transaction

    def _verified_claims(self):
        actor = self._storage.signed_producer()
        _exact(actor, {"sub", "session_id", "exp", "role", "is_anonymous"})
        sub, session = _uuid(actor["sub"]), _uuid(actor["session_id"])
        exp = actor["exp"]
        if (actor["role"] != "authenticated" or actor["is_anonymous"] is not False
                or type(exp) is not int or exp <= time.time()):
            raise PermissionError("Current signed source producer required")
        return {"sub": sub, "session_id": session, "exp": exp,
                "role": "authenticated", "is_anonymous": False}

    def _invoke(self, statement, parameters, result_contract, intent, *, managed_validator=None):
        # Genuine GoTrue verification is mandatory before obtaining a private
        # database transaction; the underlying SQL then verifies persisted
        # session/workspace/Storage state and revocation again before COMMIT.
        claims = self._verified_claims()
        try:
            with self._transaction() as cursor:
                cursor.execute(_SET_CLAIMS, (_json(claims, 2048),))
                cursor.execute(_SET_SUB, (claims["sub"],))
                cursor.execute(statement, parameters)
                record = cursor.fetchone()
                if not isinstance(record, (tuple, list)) or len(record) != 1:
                    raise ValueError("One verified private source receipt required")
                receipt = record[0]
                if isinstance(receipt, str):
                    if len(receipt) > 65536:
                        raise ValueError("Unbounded private receipt")
                    receipt = json.loads(receipt)
                if (not isinstance(receipt, dict) or
                        receipt.get("contractVersion") != result_contract or
                        receipt.get("publication_approved") is not False):
                    raise ValueError("Private source receipt was not verified")
                if result_contract == "transcript_core_verified_manuscript_original_v1":
                    if (receipt.get("workspaceId") != intent["p_workspace_id"] or
                            receipt.get("objectId") != intent["p_object_id"] or
                            receipt.get("objectVersion") != intent["p_object_version"] or
                            receipt.get("originalSha256") != intent["p_original_sha256"] or
                            receipt.get("sourceFormat") != intent["p_original_format"]):
                        raise ValueError("Original receipt disagrees with selected source")
                    _uuid(receipt["assetId"])
                else:
                    if (receipt.get("productionId") != intent["p_production_id"] or
                            receipt.get("manuscriptRevisionId") != intent["p_manuscript_revision_id"] or
                            receipt.get("binding", {}).get("publication_approved") is not False or
                            receipt["binding"].get("artifact_sha256") != intent["p_evidence"]["mp3_sha256"]):
                        raise ValueError("Completion receipt disagrees with verified source")
                    _uuid(receipt["productionMasterId"])
                # A mismatch raises INSIDE the transaction and rolls it back.
                if managed_validator is not None:
                    managed_validator(receipt)
                return receipt
        except Exception:
            # Do not return SQL errors, bearer claims, DB connection details,
            # Storage object paths or credentials to any caller.
            if managed_validator is not None:
                # Commit acknowledgement may be lost. The worker must recover
                # exact canonical state before deciding to replay.
                from outbound_worker import Unavailable
                raise Unavailable("Managed completion outcome unconfirmed") from None
            raise PermissionError("Private native source transaction denied") from None

    def register_original(self, intent):
        _exact(intent, _ORIGINAL_KEYS)
        _uuid(intent["p_workspace_id"])
        _uuid(intent["p_object_id"])
        _hash(intent["p_original_sha256"])
        _version(intent["p_object_version"])
        size = intent["p_original_byte_size"]
        if type(size) is not int or not 0 < size <= 8388608:
            raise ValueError("Invalid native original byte size")
        if intent["p_original_format"] not in ("txt", "docx"):
            raise ValueError("Invalid native original format")
        return self._invoke(
            _REGISTER,
            (intent["p_workspace_id"], intent["p_object_id"],
             intent["p_object_version"], intent["p_original_sha256"],
             size, intent["p_original_format"]),
            "transcript_core_verified_manuscript_original_v1", intent,
        )

    @staticmethod
    def _completion_parameters(intent):
        _exact(intent, _COMPLETION_KEYS)
        for field in ("p_production_id", "p_manuscript_revision_id",
                      "p_delivery_profile_id"):
            _uuid(intent[field])
        ordinal = intent["p_master_ordinal"]
        if type(ordinal) is not int or not 0 < ordinal <= 2147483647:
            raise ValueError("Invalid native master ordinal")
        _version(intent["p_profile_rule_version"])
        config = intent["p_profile_configuration"]
        evidence = intent["p_evidence"]
        _exact(evidence, _EVIDENCE_KEYS)
        for field in ("original_sha256", "extracted_sha256", "master_sha256",
                      "mp3_sha256", "export_receipt_sha256", "export_id",
                      "intake_receipt_sha256"):
            _hash(evidence[field])
        for field in ("original_object_id", "master_object_id", "mp3_object_id"):
            _uuid(evidence[field])
        for field in ("original_object_version", "master_object_version",
                      "mp3_object_version"):
            _version(evidence[field])
        for field, limit in (("original_byte_size", 8388608),
                             ("master_byte_size", 2147483648),
                             ("mp3_byte_size", 536870912)):
            n = evidence[field]
            if type(n) is not int or not 0 < n <= limit:
                raise ValueError("Invalid native verified byte size")
        if evidence["publication_approved"] is not False or config.get(
                "publication_approved") is not False:
            raise ValueError("Private completion is never publication")
        return (intent["p_production_id"], intent["p_manuscript_revision_id"],
                ordinal, intent["p_delivery_profile_id"],
                intent["p_profile_rule_version"], _json(config, 4096),
                _json(intent["p_timeline_manifest"], 1048576),
                _json(evidence, 8192))

    def complete_listening(self, intent):
        return self._invoke(_COMPLETE, self._completion_parameters(intent),
                            "transcript_core_verified_listening_completion_v1", intent)

    def complete_outbound(self, job, evidence):
        """Held third fixed operation; no grant or new runtime is implied."""
        from outbound_worker import Job, ContractError, validate_intent
        if type(job) is Job:
            # Existing selected recordings do not load the rendering stack.
            validate_intent(job, evidence)
            intent, proposal = evidence, None
        else:
            from outbound_render_contract import RenderClaim
            from outbound_render_worker import validate_render_request
            if type(job) is not RenderClaim:
                raise ContractError("Exact managed job required")
            validate_render_request(job, evidence)
            intent, proposal = evidence["nativeRequest"], evidence["outputProposal"]
        params = self._completion_parameters(intent) + (
            job.job, job.attempt, job.lease,
            None if proposal is None else _json(proposal, 8192))
        def verify(receipt):
            if proposal is not None:
                job.check_native_receipt(receipt, proposal)
            else:
                e = intent["p_evidence"]
                job.check_receipt(receipt, e["mp3_sha256"])
                _exact(receipt, {"contractVersion", "productionId", "manuscriptRevisionId",
                                 "productionMasterId", "binding", "publication_approved"})
                b = receipt["binding"]
                _exact(b, {"delivery_package_id", "asset_id", "artifact_sha256", "byte_size",
                           "export_receipt_sha256", "publication_approved"})
                _uuid(b["delivery_package_id"]); _uuid(b["asset_id"])
                if (type(b["byte_size"]) is not int or b["byte_size"] != e["mp3_byte_size"]
                        or b["export_receipt_sha256"] != e["export_receipt_sha256"]):
                    raise ContractError("Managed selected-export receipt mismatch")
        return self._invoke(_COMPLETE_OUTBOUND, params,
                            "transcript_core_verified_listening_completion_v1", intent,
                            managed_validator=verify)
