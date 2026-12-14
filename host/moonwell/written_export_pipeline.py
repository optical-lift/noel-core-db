"""Trusted host-side native PDF staging, readback and Radio admission.

The access JWT is validated with GoTrue before it is installed as transaction-local
claims for the fixed callback runtime. The callback uses a dedicated restricted
database role; no service-role key is used.
"""
from __future__ import annotations

from dataclasses import dataclass
import base64
import hashlib
import json
from pathlib import Path
import re
import subprocess
from typing import Protocol
from urllib.error import HTTPError, URLError
from urllib.parse import quote
from urllib.request import Request, urlopen

from .session_store import SessionUnavailable


_HEX = re.compile(r"^[0-9a-f]{64}$")
_UUID = re.compile(r"^[0-9a-fA-F-]{36}$")
_MAX_PDF = 536870912


class PrivateStorage(Protocol):
    def stage_pdf(self, access_token: str, storage_path: str, data: bytes) -> None: ...
    def read_pdf(self, access_token: str, storage_path: str) -> bytes: ...


class AdmissionCallback(Protocol):
    def admit_written_pdf(self, access_token: str, request: dict) -> dict: ...


@dataclass(frozen=True)
class SupabasePrivateStorage:
    project_url: str
    publishable_key: str
    timeout_seconds: int = 60

    def _request(self, method: str, path: str, token: str, body: bytes | None = None):
        url = self.project_url.rstrip("/") + path
        req = Request(url, data=body, method=method, headers={
            "apikey": self.publishable_key,
            "authorization": "Bearer " + token,
            "content-type": "application/pdf" if body is not None else "application/json",
            "x-upsert": "false",
        })
        try:
            with urlopen(req, timeout=self.timeout_seconds) as response:
                return response.status, response.read()
        except HTTPError as exc:
            if method == "POST" and exc.code == 409:
                raise FileExistsError("content-addressed PDF path already exists") from None
            raise SessionUnavailable("private Storage operation failed") from None
        except (OSError, URLError) as exc:
            raise SessionUnavailable("private Storage is unavailable") from exc

    def _object_path(self, storage_path: str) -> str:
        return "/storage/v1/object/transcript-core-generated-renders/" + quote(storage_path, safe="/")

    def stage_pdf(self, access_token: str, storage_path: str, data: bytes) -> None:
        try:
            self._request("POST", self._object_path(storage_path), access_token, data)
        except FileExistsError:
            current = self.read_pdf(access_token, storage_path)
            if hashlib.sha256(current).digest() != hashlib.sha256(data).digest():
                raise SessionUnavailable("content-addressed PDF path conflicts with existing bytes")

    def read_pdf(self, access_token: str, storage_path: str) -> bytes:
        _, data = self._request("GET", self._object_path(storage_path), access_token)
        return data


@dataclass(frozen=True)
class WrittenExportRequest:
    ledger_id: str
    production_id: str
    manuscript_revision_id: str
    work_id: str
    expression_id: str
    manifestation_id: str
    request_id: str


class WrittenExportPipeline:
    def __init__(self, project_url: str, publishable_key: str,
                 renderer: str | Path, storage: PrivateStorage,
                 callback: AdmissionCallback, run=subprocess.run):
        self.project_url = project_url.rstrip("/")
        self.publishable_key = publishable_key
        self.renderer = Path(renderer)
        self.storage = storage
        self.callback = callback
        self._run = run

    def _rpc_snapshot(self, token: str, request: WrittenExportRequest) -> dict:
        url = self.project_url + "/rest/v1/rpc/transcript_core_written_export_snapshot_self_api_v1"
        body = json.dumps({
            "p_production": request.production_id,
            "p_revision": request.manuscript_revision_id,
        }, separators=(",", ":")).encode()
        req = Request(url, data=body, method="POST", headers={
            "apikey": self.publishable_key,
            "authorization": "Bearer " + token,
            "content-type": "application/json",
        })
        try:
            with urlopen(req, timeout=30) as response:
                value = json.loads(response.read())
        except (OSError, URLError, HTTPError, ValueError) as exc:
            raise SessionUnavailable("authorized manuscript snapshot unavailable") from exc
        if value.get("productionId") != request.production_id or value.get("manuscriptRevisionId") != request.manuscript_revision_id:
            raise SessionUnavailable("manuscript snapshot identity mismatch")
        if value.get("publication_approved") is not False:
            raise SessionUnavailable("written export cannot publish")
        if not _HEX.fullmatch(value.get("sourceRevisionSha256", "")) or not _HEX.fullmatch(value.get("unitSnapshotSha256", "")):
            raise SessionUnavailable("native manuscript snapshot digests are missing")
        return value

    def export_and_admit(self, access_token: str, request: WrittenExportRequest) -> dict:
        for identity in request.__dict__.values():
            if not _UUID.fullmatch(identity):
                raise ValueError("all written Edition and request identities must be UUIDs")
        if not self.renderer.is_absolute() or not self.renderer.is_file():
            raise SessionUnavailable("signed native PDF renderer is unavailable")
        snapshot = self._rpc_snapshot(access_token, request)
        render_input = {
            "workId": request.work_id,
            "expressionId": request.expression_id,
            "manifestationId": request.manifestation_id,
            "productionId": request.production_id,
            "manuscriptRevisionId": request.manuscript_revision_id,
            "sourceRevisionSha256": snapshot["sourceRevisionSha256"],
            "unitSnapshotSha256": snapshot["unitSnapshotSha256"],
            "title": snapshot["title"],
            "units": snapshot["units"],
        }
        try:
            result = self._run([str(self.renderer)], input=json.dumps(render_input).encode(),
                               stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                               check=True, timeout=300)
        except (OSError, subprocess.SubprocessError) as exc:
            raise SessionUnavailable("native written PDF rendering failed") from exc
        pdf = result.stdout
        if not pdf.startswith(b"%PDF-") or not 1 <= len(pdf) <= _MAX_PDF:
            raise SessionUnavailable("native renderer returned an invalid PDF")
        pdf_sha = hashlib.sha256(pdf).hexdigest()
        storage_path = f"{snapshot['workspaceId']}/{request.production_id}/written/{pdf_sha}.pdf"
        self.storage.stage_pdf(access_token, storage_path, pdf)
        readback = self.storage.read_pdf(access_token, storage_path)
        readback_sha = hashlib.sha256(readback).hexdigest()
        if len(readback) != len(pdf) or readback_sha != pdf_sha:
            raise SessionUnavailable("private written PDF readback did not match staged bytes")
        receipt = {
            "contractVersion": "titus_radio_written_pdf_export_receipt_v1",
            "productionId": request.production_id,
            "manuscriptRevisionId": request.manuscript_revision_id,
            "sourceRevisionSha256": snapshot["sourceRevisionSha256"],
            "unitSnapshotSha256": snapshot["unitSnapshotSha256"],
            "pdfSha256": pdf_sha,
            "byteSize": str(len(pdf)),
            "readbackSha256": readback_sha,
            "publication_approved": False,
        }
        return self.callback.admit_written_pdf(access_token, {
            "ledgerId": request.ledger_id,
            "productionId": request.production_id,
            "manuscriptRevisionId": request.manuscript_revision_id,
            "workId": request.work_id,
            "expressionId": request.expression_id,
            "manifestationId": request.manifestation_id,
            "requestId": request.request_id,
            "storagePath": storage_path,
            "sourceRevisionSha256": snapshot["sourceRevisionSha256"],
            "unitSnapshotSha256": snapshot["unitSnapshotSha256"],
            "pdfSha256": pdf_sha,
            "byteSize": len(pdf),
            "readbackSha256": readback_sha,
            "exportReceipt": receipt,
        })


def verify_go_true_access_token(project_url: str, publishable_key: str, token: str) -> dict:
    """Validate the token with GoTrue before any DB callback claim setup."""
    url = project_url.rstrip("/") + "/auth/v1/user"
    req = Request(url, headers={"apikey": publishable_key, "authorization": "Bearer " + token})
    try:
        with urlopen(req, timeout=20) as response:
            user = json.loads(response.read())
    except (OSError, URLError, HTTPError, ValueError) as exc:
        raise SessionUnavailable("producer session is not current") from exc
    parts = token.split(".")
    if len(parts) != 3:
        raise SessionUnavailable("producer session token is malformed")
    try:
        payload = parts[1] + "=" * (-len(parts[1]) % 4)
        claims = json.loads(base64.urlsafe_b64decode(payload))
    except (ValueError, json.JSONDecodeError) as exc:
        raise SessionUnavailable("producer session claims are malformed") from exc
    if (claims.get("sub") != user.get("id") or claims.get("role") != "authenticated"
        or claims.get("is_anonymous") is not False or not claims.get("session_id")
        or int(claims.get("exp", 0)) <= __import__("time").time()):
        raise SessionUnavailable("GoTrue user and signed session claims do not match")
    return claims


class RestrictedPostgresAdmissionCallback:
    """Invoke only the fixed written-artifact callback with current GoTrue claims.

    The callback DB password comes from the login Keychain. The connection logs in
    as the dedicated callback runtime, then assumes only the executor role whose
    function grant is limited to the immutable written admission operation.
    """
    def __init__(self, project_url: str, publishable_key: str, keychain,
                 database: dict, connect=None):
        self.project_url = project_url
        self.publishable_key = publishable_key
        self.keychain = keychain
        self.database = dict(database)
        self._connect = connect

    def admit_written_pdf(self, access_token: str, request: dict) -> dict:
        claims = verify_go_true_access_token(self.project_url, self.publishable_key, access_token)
        if self._connect is None:
            try:
                import psycopg
            except ImportError as exc:
                raise SessionUnavailable("restricted PostgreSQL driver is unavailable") from exc
            connect = psycopg.connect
        else:
            connect = self._connect

        password = self.keychain.get_callback_credential()
        if not password:
            raise SessionUnavailable("callback runtime credential unavailable")
        params = dict(self.database)
        params.update({"password": password.decode("utf-8"), "sslmode": "require",
                       "connect_timeout": 10, "application_name": "titus-radio-moonwell-written-admission"})
        try:
            with connect(**params) as conn:
                with conn.cursor() as cur:
                    cur.execute("SELECT set_config('request.jwt.claims', %s, true)", (json.dumps(claims, separators=(",", ":")),))
                    cur.execute("SELECT set_config('request.jwt.claim.sub', %s, true)", (claims["sub"],))
                    cur.execute("SELECT set_config('request.jwt.claim.role', 'authenticated', true)")
                    cur.execute("SET LOCAL ROLE transcript_core_private_callback_executor_v1")
                    cur.execute(
                        "SELECT transcript_core_callback_v1.private_admit_radio_written_pdf_by_path_v1("
                        "%s::uuid,%s::uuid,%s::uuid,%s::uuid,%s::uuid,%s::uuid,%s::uuid,"
                        "%s::text,%s::text,%s::text,%s::text,%s::bigint,%s::text,%s::jsonb)",
                        (request["ledgerId"], request["productionId"], request["manuscriptRevisionId"],
                         request["workId"], request["expressionId"], request["manifestationId"],
                         request["requestId"], request["storagePath"], request["sourceRevisionSha256"],
                         request["unitSnapshotSha256"], request["pdfSha256"], request["byteSize"],
                         request["readbackSha256"], json.dumps(request["exportReceipt"], separators=(",", ":"))),
                    )
                    row = cur.fetchone()
                    if not row or not isinstance(row[0], dict):
                        raise SessionUnavailable("written artifact callback returned no admission receipt")
                    return row[0]
        except SessionUnavailable:
            raise
        except Exception as exc:
            # Driver errors may contain connection details or SQL parameters.
            raise SessionUnavailable("restricted written artifact admission failed") from exc
