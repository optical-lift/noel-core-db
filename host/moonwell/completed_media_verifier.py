"""Trusted-host structural verification of completed external audio.

The signed producer is revalidated against exact original asset/object versions.
The report is evidence for admission, not a publication or a claim of class
content equivalence. Only an explicitly configured private spool is used.
"""
from decimal import Decimal, InvalidOperation
import hashlib
import json
from pathlib import Path
import subprocess
import tempfile

from .completed_original_verifier import SessionUnavailable, _snapshot, _uuid

CHAPTER_TOLERANCE_MS = 50
AUDIO_TOLERANCE_MS = 250


def require(condition, reason):
    if not condition:
        raise RuntimeError(reason)


def ms(value):
    try:
        parsed = Decimal(str(value))
        require(parsed.is_finite() and 0 <= parsed <= 86400,
                "Invalid measured media time")
        return int(round(parsed * 1000))
    except (InvalidOperation, ValueError, TypeError):
        raise RuntimeError("Invalid measured media time") from None


def near(a, b, tolerance, reason):
    require(abs(a - b) <= tolerance, reason)


def timeline(rows, total):
    require(isinstance(rows, list) and 0 < len(rows) <= 1000,
            "Missing or oversized timeline")
    previous = 0
    for index, row in enumerate(rows, 1):
        require(isinstance(row, dict) and type(row.get("ordinal")) is int
                and row["ordinal"] == index and isinstance(row.get("title"), str)
                and bool(row["title"].strip())
                and type(row.get("startMs")) is int and type(row.get("endMs")) is int
                and previous <= row["startMs"] < row["endMs"] <= total,
                "Invalid ordered timeline")
        previous = row["endMs"]
    return rows


def audio_duration(probe, kind):
    fmt = probe.get("format", {})
    streams = [s for s in probe.get("streams", []) if s.get("codec_type") == "audio"]
    require(len(streams) == 1, "Exactly one audio stream required for this witness")
    names = str(fmt.get("format_name", "")).split(",")
    if kind == "m4b":
        require("mp4" in names and streams[0].get("codec_name") == "aac",
                "Expected AAC in MP4 container")
    else:
        require("mp3" in names and streams[0].get("codec_name") == "mp3",
                "Expected MP3 audio container and stream")
    duration = ms(fmt.get("duration"))
    require(duration > 0, "Empty audio")
    if streams[0].get("duration") not in (None, "N/A"):
        near(ms(streams[0]["duration"]), duration, AUDIO_TOLERANCE_MS,
             "Audio stream/container duration differs")
    return duration


def compare_timeline(metadata, continuous, classes):
    total = ms(metadata.get("durationSeconds"))
    chapters = timeline(metadata.get("chapters"), total)
    class_rows = timeline(metadata.get("classes"), total)
    near(audio_duration(continuous, "m4b"), total, AUDIO_TOLERANCE_MS,
         "Continuous duration differs from metadata")
    embedded = continuous.get("chapters", [])
    require(len(embedded) == len(chapters), "Embedded chapter count differs")
    for row, measured in zip(chapters, embedded):
        require(measured.get("tags", {}).get("title") == row["title"],
                "Embedded chapter title differs")
        near(ms(measured.get("start_time")), row["startMs"], CHAPTER_TOLERANCE_MS,
             "Embedded chapter start differs")
        near(ms(measured.get("end_time")), row["endMs"], CHAPTER_TOLERANCE_MS,
             "Embedded chapter end differs")
    filenames = [row.get("file") for row in class_rows]
    require(all(isinstance(name, str) for name in filenames)
            and len(set(filenames)) == len(filenames)
            and set(filenames) == set(classes), "Class media correspondence differs")
    for row in class_rows:
        near(audio_duration(classes[row["file"]], "mp3"),
             row["endMs"] - row["startMs"], AUDIO_TOLERANCE_MS,
             "Class duration differs from its declared interval")
    return len(chapters), len(class_rows), total


def checked_path(package, slot):
    name = slot["name"]
    require(isinstance(name, str) and name == Path(name).name
            and name not in ("", ".", ".."), "Invalid original filename")
    path = package / name
    require(path.is_file() and not path.is_symlink(), "Original missing or indirect")
    count = 0
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        while chunk := stream.read(1024 * 1024):
            count += len(chunk)
            require(count <= slot["byteSize"], "Original exceeds verified byte size")
            digest.update(chunk)
    require(count == slot["byteSize"] and digest.hexdigest() == slot["sha256"],
            "Original differs from verified custody receipt")
    return path


def inspect_audio(package, slot):
    path = checked_path(package, slot)
    probe = subprocess.run(["ffprobe", "-v", "error", "-protocol_whitelist", "file",
                            "-show_format", "-show_streams", "-show_chapters",
                            "-of", "json", str(path)], capture_output=True, timeout=120)
    require(probe.returncode == 0 and len(probe.stdout) <= 2 * 1024 * 1024,
            "Media structure probe failed")
    decoded = subprocess.run(["ffmpeg", "-nostdin", "-hide_banner", "-v", "error",
                              "-xerror", "-protocol_whitelist", "file", "-i", str(path),
                              "-map", "0:a:0", "-f", "null", "-"],
                             capture_output=True, timeout=600)
    require(decoded.returncode == 0 and not decoded.stderr, "Full audio decode failed")
    checked_path(package, slot)
    return json.loads(probe.stdout)



_MEDIA_ROLES = {"continuous_audio", "class_audio", "publication_metadata"}


def _signed_package(storage, token, intake_id):
    payload = json.dumps({"p_intake_id": intake_id}).encode()
    receipt = storage._json(
        "/rest/v1/rpc/titus_radio_read_completed_intake_self_api_v1", token, payload)
    status = storage._json(
        "/rest/v1/rpc/titus_radio_completed_intake_verified_self_api_v1", token, payload)
    require(isinstance(receipt, dict) and isinstance(status, dict)
            and receipt.get("contractVersion") == "titus_completed_production_intake_v1"
            and status.get("contractVersion") == "titus_completed_intake_verification_status_v1"
            and receipt.get("intakeId") == status.get("intakeId") == intake_id
            and receipt.get("publicationApproved") is False
            and status.get("publicationApproved") is False
            and status.get("allFilesVerified") is True
            and _uuid(receipt.get("personId"))
            and status.get("personId") == receipt["personId"]
            and _uuid(receipt.get("workspaceId")), "Current signed package is unavailable")
    slots, verified = receipt.get("slots"), status.get("verifiedSlots")
    require(isinstance(slots, list) and isinstance(verified, list)
            and 0 < len(slots) == len(verified) <= 107, "Incomplete verified package")
    require(all(isinstance(s, dict) and _uuid(s.get("slotId")) for s in slots)
            and all(isinstance(s, dict) and _uuid(s.get("slotId")) and _uuid(s.get("assetId"))
                    for s in verified), "Invalid signed slot identity")
    by_id = {s["slotId"]:s for s in verified}
    require(len(by_id) == len(slots) == len({s["slotId"] for s in slots})
            and set(by_id) == {s["slotId"] for s in slots}, "Conflicting slot receipts")
    for slot in slots:
        v = by_id[slot["slotId"]]
        require(slot.get("stored") is True and slot.get("sha256") == v.get("sha256")
                and type(slot.get("byteSize")) is int
                and slot["byteSize"] == v.get("byteSize"), "Slot custody differs")
    return receipt, status, by_id


def completed_media_report(storage, token, intake_id, private_spool_root, *, inspect=inspect_audio):
    """Measure exact signed Storage originals; no DB writes or rights grants."""
    try:
        require(_uuid(intake_id), "Exact private intake required")
        claims = storage.claims(token)
        require(_uuid(claims.get("sub")) and _uuid(claims.get("session_id")),
                "Current signed session required")
        receipt, status, verified = _signed_package(storage, token, intake_id)
        root = Path(private_spool_root)
        require(root.is_dir() and not root.is_symlink() and root.stat().st_mode & 0o077 == 0,
                "Configured private media spool unavailable")
        selected = sorted((s for s in receipt["slots"] if s.get("role") in _MEDIA_ROLES),
                          key=lambda s: (s["role"], s["ordinal"]))
        primary = [s for s in selected if s["role"] == "continuous_audio"]
        metadata = [s for s in selected if s["role"] == "publication_metadata"]
        classes = [s for s in selected if s["role"] == "class_audio"]
        require(len(primary) == len(metadata) == 1 and 0 < len(classes) <= 100
                and primary[0]["mimeType"] == "audio/mp4"
                and metadata[0]["mimeType"] == "application/json"
                and 0 < metadata[0]["byteSize"] <= 5242880
                and all(s["mimeType"] == "audio/mpeg" for s in classes),
                "This structural profile requires M4B, class MP3s and JSON")
        require([s["ordinal"] for s in classes] == list(range(1,len(classes)+1)),
                "Class slot order differs")
        names = [s["name"] for s in selected]
        require(all(isinstance(n,str) and n == Path(n).name and n not in ("",".","..")
                    for n in names) and len(set(names)) == len(names), "Invalid or duplicate original filename")
        members, snapshots = [], {}
        with tempfile.TemporaryDirectory(prefix="radio-media-", dir=root) as tmp:
            spool = Path(tmp)
            for slot in selected:
                sid = slot["slotId"]
                snap = _snapshot(storage.snapshot(token,intake_id,sid),intake_id,sid)
                require(snap["personId"] == receipt["personId"]
                        and snap["workspaceId"] == receipt["workspaceId"]
                        and all(snap[k] == slot[k] for k in ("sha256","byteSize","mimeType")),
                        "Signed asset snapshot differs")
                with (spool / slot["name"]).open("xb") as sink:
                    digest, count = storage.readback(token,snap,sink=sink)
                require(digest == slot["sha256"] and count == slot["byteSize"],
                        "Independent media readback differs")
                checked_path(spool,slot)
                require(storage.snapshot(token,intake_id,sid) == snap,
                        "Media object version changed")
                snapshots[sid] = snap
                members.append({"slotId":sid,"assetId":verified[sid]["assetId"],
                                "objectId":snap["objectId"],"objectVersion":snap["objectVersion"],
                                "role":slot["role"],"ordinal":slot["ordinal"],
                                "sha256":digest,"byteSize":count})
            meta = json.loads(checked_path(spool,metadata[0]).read_bytes())
            require(isinstance(meta,dict) and meta.get("title") == receipt["title"]
                    and meta.get("continuousAudio") == primary[0]["name"],
                    "Original metadata identity differs")
            require([r.get("file") for r in meta.get("classes",[])] == [s["name"] for s in classes],
                    "Original class order differs")
            chapters, count, duration = compare_timeline(
                meta, inspect(spool,primary[0]), {s["name"]:inspect(spool,s) for s in classes})
            for slot in selected:
                checked_path(spool,slot)
                require(storage.snapshot(token,intake_id,slot["slotId"]) == snapshots[slot["slotId"]],
                        "Media object version changed during inspection")
        after, after_status, _ = _signed_package(storage,token,intake_id)
        require(after == receipt and after_status == status,
                "Current verified package changed during inspection")
        fresh = storage.claims(token)
        require(fresh.get("sub") == claims["sub"] and fresh.get("session_id") == claims["session_id"],
                "Signed session changed during inspection")
        return {"contractVersion":"titus_completed_media_structure_v1",
                "intakeId":intake_id,"members":members,"durationMs":duration,
                "chapterCount":chapters,"classCount":count,
                "fullAudioDecode":True,"embeddedChaptersMatch":True,"classDurationsMatch":True,
                "classContentEquivalenceVerified":False,"publicationApproved":False}
    except SessionUnavailable:
        raise
    except Exception:
        raise SessionUnavailable("Private media structure verification failed") from None


class RestrictedCompletedMediaCallback:
    """Use the existing dedicated callback credential and exact verified session."""
    def __init__(self, keychain, database, *, connect=None):
        self.keychain = keychain
        self.database = dict(database)
        self.connect = connect

    def verify_structure(self, claims, intake_id, report):
        import re
        connect = self.connect
        if connect is None:
            try:
                import psycopg
                connect = psycopg.connect
            except ImportError:
                raise SessionUnavailable("Restricted PostgreSQL driver unavailable") from None
        try:
            password = self.keychain.get_callback_credential().decode("utf-8")
            if not password:
                raise ValueError()
            params = dict(self.database)
            params.update(user="transcript_core_private_callback_runtime_v1",
                          password=password,sslmode="verify-full",connect_timeout=10,
                          application_name="titus-radio-completed-media-structure")
            with connect(**params) as conn:
                with conn.cursor() as cur:
                    cur.execute("SELECT set_config('request.jwt.claims', %s, true)",
                                (json.dumps(claims,separators=(",",":")),))
                    cur.execute("SELECT set_config('request.jwt.claim.sub', %s, true)",(claims["sub"],))
                    cur.execute("SELECT set_config('request.jwt.claim.role', 'authenticated', true)")
                    cur.execute("SET LOCAL ROLE transcript_core_private_callback_executor_v1")
                    cur.execute("SELECT transcript_core_callback_v1.private_verify_completed_media_structure_v1(%s::uuid,%s::jsonb)",
                                (intake_id,json.dumps(report,separators=(",",":"))))
                    row = cur.fetchone()
                    receipt = row[0] if row else None
                    keys = {"contractVersion","intakeId","bindingId","packageSha256","reportSha256",
                            "structurallyVerified","classContentEquivalenceVerified","publicationApproved"}
                    if (not isinstance(receipt,dict) or set(receipt)!=keys
                            or receipt["contractVersion"]!="titus_completed_media_verification_receipt_v1"
                            or receipt["intakeId"]!=intake_id or not _uuid(receipt["bindingId"])
                            or not all(isinstance(receipt[k],str) and re.fullmatch(r"[a-f0-9]{64}",receipt[k])
                                       for k in ("packageSha256","reportSha256"))
                            or receipt["structurallyVerified"] is not True
                            or receipt["classContentEquivalenceVerified"] is not False
                            or receipt["publicationApproved"] is not False):
                        raise ValueError()
                    return receipt
        except Exception:
            raise SessionUnavailable("Restricted media structure callback failed") from None


def verify_completed_media(storage, callback, token, intake_id, private_spool_root):
    report = completed_media_report(storage,token,intake_id,private_spool_root)
    # Current signed identity is checked again immediately before the callback.
    claims = storage.claims(token)
    return callback.verify_structure(claims,intake_id,report)
