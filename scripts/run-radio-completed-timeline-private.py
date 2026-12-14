#!/usr/bin/env python3
"""Read-only technical witness over the retained fictional, hash-matched originals.

Not a production verification writer, content-alignment proof, rights decision
or admission. No DB mutation or network fetch except the existing loopback
signed intake readback. Run with the private volume mounted, offline.
"""
import argparse
from decimal import Decimal, InvalidOperation
import hashlib
import json
from pathlib import Path
import subprocess
import sys
import types

WORK = Path.home() / "Development/TitusRadio"
NOEL = WORK / "noel-radio"
PREVIEW_REF = "2de4efd7d069ed1b8c463e97339c1ca9671b31a7"
PREVIEW_PATH = "scripts/run-radio-completed-preview-private.py"
PREVIEW_BLOB = "0fe24a958e19a71454182c34a9eb0443c941be0c"
# Candidate tolerances for container timebase rounding and MP3 encoder padding.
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


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--private-offline", action="store_true", required=True)
    ap.parse_args()
    raw = subprocess.run(["git", "-C", str(NOEL), "show", PREVIEW_REF + ":" + PREVIEW_PATH],
                         capture_output=True, check=True).stdout
    blob = subprocess.run(["git", "hash-object", "--stdin"], input=raw,
                          capture_output=True, check=True).stdout.decode().strip()
    require(blob == PREVIEW_BLOB, "Historical preview source differs")
    preview = types.ModuleType("completed_preview_timeline_witness")
    preview.__file__ = str(WORK / "run-completed-preview-lineage.py")
    sys.modules[preview.__name__] = preview
    exec(compile(raw, preview.__file__, "exec"), preview.__dict__)
    old = preview.prior_runner()
    old.verify_context()
    runtime, native = old.load_helpers()
    key = old.current_key(start=False)
    intake, receipt, owner = preview.find_verified_intake(
        old, runtime, native, key, old.fixture_people())
    slots = receipt["slots"]
    meta = [s for s in slots if s["role"] == "publication_metadata"]
    continuous = [s for s in slots if s["role"] == "continuous_audio"]
    classes = sorted((s for s in slots if s["role"] == "class_audio"), key=lambda s: s["ordinal"])
    require(len(meta) == len(continuous) == 1 and len(classes) == 6
            and continuous[0]["mimeType"] == "audio/mp4"
            and all(s["mimeType"] == "audio/mpeg" for s in classes),
            "Expected exact fictional M4B and six MP3 originals")
    metadata = json.loads(checked_path(old.PACKAGE, meta[0]).read_bytes())
    require(metadata.get("fictional") is True and metadata.get("title") == old.TITLE
            and metadata.get("continuousAudio") == continuous[0]["name"],
            "Fictional metadata correspondence differs")
    require([r.get("file") for r in metadata.get("classes", [])] == [s["name"] for s in classes],
            "Declared class order differs from native intake slots")
    primary = inspect_audio(old.PACKAGE, continuous[0])
    class_probes = {s["name"]: inspect_audio(old.PACKAGE, s) for s in classes}
    chapters, count, duration = compare_timeline(metadata, primary, class_probes)
    require(chapters == 43 and count == 6 and duration == 540000,
            "Unexpected fictional witness timeline")
    checked_path(old.PACKAGE, meta[0])
    # Reconfirm exact current custody after local inspection; no new receipt.
    end_intake, end_receipt, _ = preview.find_verified_intake(
        old, runtime, native, key, old.fixture_people())
    require(end_intake == intake and end_receipt == receipt,
            "Current native custody changed during technical inspection")
    print("PASS: one complete M4B and six class MP3s fully decoded.")
    print("PASS: 43 embedded chapter titles and boundaries agree with original metadata.")
    print("PASS: six class durations agree with declared intervals (candidate tolerance 250 ms).")
    print("Structural timeline witness only; class-content equivalence, rights and admission not asserted.")
    print("No database records or original files changed.")


if __name__ == "__main__":
    try:
        main()
    except RuntimeError as exc:
        print("STOP: " + str(exc), file=sys.stderr)
        sys.exit(1)
    except Exception as exc:
        print("STOP: " + type(exc).__name__ + ". Do not share private diagnostics.", file=sys.stderr)
        sys.exit(1)
