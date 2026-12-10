"""Bind native original custody to the extracted source used in a local production."""
from __future__ import annotations
import hashlib
import json
from pathlib import Path
import uuid

def digest(data):
    return hashlib.sha256(data).hexdigest()

def describe_native_source(root, production, evidence, review):
    # The existing narration evidence identifies the extracted text, not the
    # original DOCX. Reproduce native intake rather than relabel this digest.
    source_id = str(uuid.UUID(evidence["source_id"]))
    if source_id != evidence["source_id"] or evidence["source_revision"] != "intake-v1":
        raise ValueError("Unsupported native source identity")
    custody = root / "Manuscript Sources" / source_id
    if custody.resolve() != custody:
        raise ValueError("Unexpected native source custody path")
    def read(path, limit):
        if path.resolve() != path or not path.is_file():
            raise ValueError("Unexpected source file path")
        with path.open("rb") as handle:
            raw = handle.read(limit + 1)
        if not raw or len(raw) > limit:
            raise ValueError("Source file outside bounded intake")
        return raw
    receipt_raw = read(custody / "intake.json", 32 * 1024 * 1024)
    receipt = json.loads(receipt_raw)
    kind = receipt["original_format"]
    if kind not in ("txt", "docx"):
        raise ValueError("Unsupported native source format")
    original = read(custody / ("original." + kind), 8 * 1024 * 1024)
    extracted = read(custody / "extracted.txt", 8 * 1024 * 1024)
    source = read(production / "source.txt", 8 * 1024 * 1024)
    reviewed = review(original, kind)
    expected = {k: v for k, v in reviewed.items() if k != "text"}
    expected.update(schema="local-native-manuscript-intake-v1", source_id=source_id,
                    source_revision="intake-v1", original_format=kind)
    original_hash = digest(original)
    if (receipt != expected or reviewed["release_approved"] is not False
            or reviewed["source_sha256"] != original_hash
            or reviewed["extracted_sha256"] != digest(extracted)
            or reviewed["text"].encode("utf-8") != extracted
            or extracted != source or digest(source) != evidence["source_sha256"]
            or str(uuid.uuid5(uuid.NAMESPACE_URL, "urn:optical-lift:local-intake:" + kind + ":" + original_hash)) != source_id):
        raise ValueError("Original manuscript and narrated source do not match")
    # Detect a concurrent external edit before issuing local evidence.
    if (read(custody / "intake.json", 32 * 1024 * 1024) != receipt_raw
            or read(custody / ("original." + kind), 8 * 1024 * 1024) != original
            or read(custody / "extracted.txt", 8 * 1024 * 1024) != extracted
            or read(production / "source.txt", 8 * 1024 * 1024) != source):
        raise ValueError("Native source changed during inspection")
    return {"schema": "local-native-listening-source-evidence-v1",
            "source_id": source_id, "source_revision": evidence["source_revision"],
            "original_format": kind, "original_sha256": original_hash,
            "original_byte_size": len(original),
            "extracted_sha256": digest(extracted), "extracted_byte_size": len(extracted),
            "intake_receipt_sha256": digest(receipt_raw),
            "publication_approved": False}


# This is the receiving side of the existing private producer evidence
# boundary, not a public listener upload endpoint. No model, network,
# storage credentials, database privilege or publication grant is used.
from contextlib import contextmanager
import math
import os
import re
import subprocess
import tempfile

_HASH = re.compile(r"[a-f0-9]{64}")
_LIMITS = {"original":8*1024**2, "extracted":8*1024**2,
           "intake":32*1024**2, "plan":32*1024**2, "grouping":32*1024**2,
           "timeline":32*1024**2, "export":64*1024,
           "master":2*1024**3, "mp3":512*1024**2}
_LISTENING_FIELDS = set("""schema source_id source_revision source_sha256
 plan_sha256 grouping_sha256 table_revision paused_revision export_id
 export_receipt_sha256 master_sha256 artifact_sha256 mime_type byte_size
 duration_seconds title local_production_evidence_only publication_approved""".split())
_NATIVE_FIELDS = set("""schema source_id source_revision original_format
 original_sha256 original_byte_size extracted_sha256 extracted_byte_size
 intake_receipt_sha256 publication_approved""".split())

def _exact(obj, keys):
    if not isinstance(obj, dict) or set(obj) != set(keys):
        raise ValueError("Unexpected production evidence fields")

def _hash(value):
    if not isinstance(value,str) or not _HASH.fullmatch(value):
        raise ValueError("Expected exact production digest")
    return value

def _size(value,limit):
    if type(value) is not int or not 0<value<=limit:
        raise ValueError("Invalid bounded production size")
    return value

def _json(path):
    def no_duplicates(items):
        result={}
        for k,v in items:
            if k in result:
                raise ValueError("Duplicate receipt field")
            result[k]=v
        return result
    def no_constant(_):
        raise ValueError("Nonfinite receipt number")
    return json.loads(path.read_bytes(),object_pairs_hook=no_duplicates,parse_constant=no_constant)

def _receive(chunks, path, expected_hash, limit, size=None, *, guard=None):
    check=guard or (lambda: None)
    check()
    # Never accept filenames/paths from the sender. Read back the exact
    # private staged copy, not a local path that can be replaced by sender.
    count=0
    h=hashlib.sha256()
    with os.fdopen(os.open(path,os.O_WRONLY|os.O_CREAT|os.O_EXCL,0o600),"wb") as out:
        for chunk in chunks:
            check()
            if not isinstance(chunk,bytes) or len(chunk)>limit-count:
                raise ValueError("Invalid bounded production bytes")
            count+=len(chunk)
            if size is not None and count>size:
                raise ValueError("Production size mismatch")
            h.update(chunk)
            out.write(chunk)
        if not count or (size is not None and count!=size) or h.hexdigest()!=expected_hash:
            raise ValueError("Production bytes do not match selected evidence")
        out.flush()
        os.fsync(out.fileno())
    path.chmod(0o400)
    check()
    return count

@contextmanager
def verified_receiving_stage(bundle, streams, *, guard=None, runner=None):
    """Verify a bounded producer transfer into a private temporary stage.

    The calling trusted carrier must first independently authorize the
    signed producer. The yielded files are available ONLY during the
    context; the carrier must upload without replacement and verify the
    stored object version and bytes before invoking source completion.
    This function does not implement remote storage or signed authority.
    """
    from native_intake import review
    from private_mp3 import verify_pcm
    from master_production import measure,conforms,RATE
    from pronunciation_audition import encoded
    from verify_narration import sha256
    check=guard or (lambda: None)
    check()
    _exact(bundle,{"schema","listening","native_source"})
    if bundle["schema"]!="local-radio-admission-bundle-evidence-v1":
        raise ValueError("Unsupported native production bundle")
    l,n=bundle["listening"],bundle["native_source"]
    _exact(l,_LISTENING_FIELDS); _exact(n,_NATIVE_FIELDS); _exact(streams,_LIMITS)
    if (l["schema"]!="local-listening-admission-evidence-v1" or
        n["schema"]!="local-native-listening-source-evidence-v1" or
        l["source_revision"]!="intake-v1" or n["source_revision"]!="intake-v1" or
        l["source_id"]!=n["source_id"] or n["original_format"] not in ("txt","docx") or
        l["source_sha256"]!=n["extracted_sha256"] or
        l["mime_type"]!="audio/mpeg" or l["local_production_evidence_only"] is not True or
        l["publication_approved"] is not False or n["publication_approved"] is not False):
        raise ValueError("Native production evidence mismatch")
    if not isinstance(l["title"],str) or not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9 ._-]{0,119}",l["title"]) or l["title"].endswith(("."," ")):
        raise ValueError("Invalid export title")
    duration=l["duration_seconds"]
    if type(duration) not in (int,float) or not math.isfinite(duration) or duration<=0:
        raise ValueError("Invalid export duration")
    for k in ("source_sha256","plan_sha256","grouping_sha256","table_revision","paused_revision",
              "export_id","export_receipt_sha256","master_sha256","artifact_sha256"):
        _hash(l[k])
    for k in ("original_sha256","extracted_sha256","intake_receipt_sha256"):
        _hash(n[k])
    source_id=str(uuid.uuid5(uuid.NAMESPACE_URL,"urn:optical-lift:local-intake:"
                             +n["original_format"]+":"+n["original_sha256"]))
    if source_id!=l["source_id"]:
        raise ValueError("Native original identity mismatch")
    hashes={"original":n["original_sha256"],"extracted":n["extracted_sha256"],
            "intake":n["intake_receipt_sha256"],"plan":l["plan_sha256"],
            "grouping":l["grouping_sha256"],"timeline":l["table_revision"],
            "export":l["export_receipt_sha256"],"master":l["master_sha256"],"mp3":l["artifact_sha256"]}
    sizes={"original":_size(n["original_byte_size"],_LIMITS["original"]),
           "extracted":_size(n["extracted_byte_size"],_LIMITS["extracted"]),
           "mp3":_size(l["byte_size"],_LIMITS["mp3"])}
    with tempfile.TemporaryDirectory(prefix="transcript-core-verified-") as directory:
        root=Path(directory)
        paths={k:root/name for k,name in {"original":"original."+n["original_format"],
              "extracted":"extracted.txt","intake":"intake.json","plan":"plan.json",
              "grouping":"grouping.json","timeline":"listening.json","export":"export.json",
              "master":"master.wav","mp3":"delivery.mp3"}.items()}
        for k,path in paths.items():
            sizes[k]=_receive(streams[k],path,hashes[k],_LIMITS[k],sizes.get(k),guard=guard)
        reviewed=review(paths["original"].read_bytes(),n["original_format"])
        expected={k:v for k,v in reviewed.items() if k!="text"}
        expected.update(schema="local-native-manuscript-intake-v1",source_id=source_id,
                        source_revision="intake-v1",original_format=n["original_format"])
        if (_json(paths["intake"])!=expected or reviewed["text"].encode()!=paths["extracted"].read_bytes()
            or reviewed["source_sha256"]!=n["original_sha256"]
            or reviewed["extracted_sha256"]!=n["extracted_sha256"]):
            raise ValueError("Received native extraction does not reproduce")
        plan,groups,timeline,report=(_json(paths[k]) for k in ("plan","grouping","timeline","export"))
        for item,schema,flag in ((plan,"local-manuscript-plan-v1",None),
                                 (groups,"local-performance-plan-v1","release_approved"),
                                 (timeline,"local-table-listening-v1","release_approved"),
                                 (report,"local-private-mp3-export-v1","publication_approved")):
            if not isinstance(item,dict) or item.get("schema")!=schema or (flag and item.get(flag) is not False):
                raise ValueError("Invalid received production receipt")
        for item in (plan,groups):
            if any(item.get(k)!=l[k] for k in ("source_id","source_revision","source_sha256")):
                raise ValueError("Received plan source mismatch")
        if (groups.get("plan_sha256")!=l["plan_sha256"] or
            groups.get("narrator_profile_sha256")!=plan.get("narrator_profile_sha256") or
            groups.get("model_snapshot")!=plan.get("model_snapshot") or
            timeline.get("grouping_sha256")!=l["grouping_sha256"] or
            timeline.get("paused_revision")!=l["paused_revision"] or timeline.get("sample_rate")!=RATE or
            timeline.get("audio_sha256")!=l["master_sha256"] or timeline.get("loudness_conforms") is not True):
            raise ValueError("Received master lineage mismatch")
        segments,performances,spans=plan.get("segments"),groups.get("performances"),timeline.get("performances")
        if any(not isinstance(x,list) or not 0<len(x)<=5000 for x in (segments,performances,spans)):
            raise ValueError("Invalid production timeline")
        members=[m for g in performances for m in g["source_passages"]]
        if len(members)!=len(segments) or len({s["segment_id"] for s in segments})!=len(segments):
            raise ValueError("Production passage coverage mismatch")
        for i,(m,s) in enumerate(zip(members,segments,strict=True)):
            if (m["order"]!=i or s["order"]!=i or
                any(m[k]!=s[k] for k in ("segment_id","source_start","source_end")) or
                m["original_spoken_sha256"]!=s["spoken_sha256"]):
                raise ValueError("Production passage mapping mismatch")
        selection=report.get("selection")
        _exact(selection,{"schema","table_revision","source_audio_sha256","title","codec","bitrate",
                          "channels","sample_rate","publication_approved"})
        if (selection!={"schema":"local-private-mp3-selection-v1","table_revision":l["table_revision"],
                       "source_audio_sha256":l["master_sha256"],"title":l["title"],"codec":"libmp3lame",
                       "bitrate":"128k","channels":1,"sample_rate":RATE,"publication_approved":False}
            or digest(encoded(selection))!=l["export_id"] or report.get("mp3_sha256")!=l["artifact_sha256"]
            or report.get("size_bytes")!=sizes["mp3"] or report.get("duration_seconds")!=duration
            or report.get("loudness_conforms") is not True):
            raise ValueError("Received MP3 export mismatch")
        seconds=verify_pcm(paths["master"],spans,performances,guard=guard)
        if abs(seconds-duration)>=.25:
            raise ValueError("Received master duration mismatch")
        # Verify actual codec and audio levels, not claimed report fields.
        probe_args=["ffprobe","-v","error","-show_streams","-show_format",
                    "-of","json",str(paths["mp3"])]
        check()
        probe=json.loads((runner(probe_args,check=True,capture_output=True,text=True).stdout
                          if runner is not None else subprocess.check_output(probe_args,text=True,timeout=120)))
        track=probe["streams"]
        actual=float(probe["format"]["duration"])
        if (len(track)!=1 or track[0].get("codec_name")!="mp3" or track[0].get("channels")!=1 or
            int(track[0]["sample_rate"])!=RATE or not math.isfinite(actual) or
            abs(actual-seconds)>=.25 or abs(actual-duration)>=.001 or
            not conforms(measure(paths["master"],runner=runner)) or not conforms(measure(paths["mp3"],runner=runner))):
            raise ValueError("Received media profile verification failed")
        # Re-read after codec inspection. The temporary stage is exclusively
        # owned by this process; a future remote adapter must do its own
        # read-back verification and bind the actual stored version.
        for k,path in paths.items():
            check()
            if path.stat().st_size!=sizes[k] or sha256(path)!=hashes[k]:
                raise ValueError("Received stage changed during verification")
        check()
        yield {"files":paths,"sizes":dict(sizes),"sha256":dict(hashes),
               "original_format":n["original_format"],
               "timeline":timeline,"export_id":l["export_id"],"publication_approved":False}


# Existing private custody handoff. The transport implementation is
# intentionally unbound: no current worker has authority to perform this
# completion. These are server-only functions, never a browser RPC or an
# authentication mechanism.
def _uuid(value):
    if not isinstance(value,str) or str(uuid.UUID(value))!=value:
        raise ValueError("Expected source-issued UUID")
    return value

def _private_receipt(receipt,workspace,bucket,name=None):
    _exact(receipt,{"id","version","bucket","name","private"})
    _uuid(receipt["id"])
    if (receipt["private"] is not True or receipt["bucket"]!=bucket or
        not isinstance(receipt["name"],str) or not receipt["name"].startswith(workspace+"/") or
        any(p in ("",".","..") for p in receipt["name"].split("/")) or
        (name is not None and receipt["name"]!=name) or
        not isinstance(receipt["version"],str) or not 0<len(receipt["version"])<=200 or
        any(ord(c)<32 or ord(c)==127 for c in receipt["version"])):
        raise ValueError("Private exact storage object required")
    return dict(receipt)

def _confirm_remote_bytes(carrier,receipt,expected_size,expected_sha,*,guard=None):
    check=guard or (lambda: None)
    check()
    # Supabase Storage serves current-path bytes, not a historical-version GET.
    # Admit only the expected CURRENT object identity under the no-replacement
    # policy, and reject any object/version change across byte readback.
    if carrier.current_object(receipt["bucket"],receipt["name"])!=receipt:
        raise ValueError("Stored object version changed")
    count=0
    h=hashlib.sha256()
    for chunk in carrier.read_object(receipt):
        check()
        if not isinstance(chunk,bytes) or len(chunk)>expected_size-count:
            raise ValueError("Stored byte size mismatch")
        count+=len(chunk); h.update(chunk)
    if count!=expected_size or h.hexdigest()!=expected_sha:
        raise ValueError("Stored bytes differ from verified production")
    if carrier.current_object(receipt["bucket"],receipt["name"])!=receipt:
        raise ValueError("Stored object version changed during verification")

def register_verified_stage_original(stage,workspace,carrier):
    """Private source-only handoff, after verified_receiving_stage.

    The trusted host must independently verify the current producer's
    signed session and workspace authority, upload/create-only, read back the
    current immutable source bytes, then invoke the internal Noel manuscript
    registration under the same verified source context. It must never make
    this internal call an ordinary authenticated/client RPC.
    """
    w=_uuid(workspace)
    if carrier is None or carrier.resolve_current_original_admission(w) is not True:
        raise PermissionError("Current signed manuscript editor required")
    fmt=stage["original_format"]
    if fmt not in ("txt","docx") or stage["publication_approved"] is not False:
        raise ValueError("Unapproved native original required")
    sizes,hashes=stage["sizes"],stage["sha256"]
    _size(sizes["original"],_LIMITS["original"])
    sha=_hash(hashes["original"])
    mime="text/plain" if fmt=="txt" else "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
    name=f"{w}/manuscript/{sha}.{fmt}"
    bucket="transcript-core-script-sources"
    obj=_private_receipt(carrier.write_original_once(bucket,name,mime,stage["files"]["original"],
                                                      sizes["original"],sha),w,bucket,name)
    _confirm_remote_bytes(carrier,obj,sizes["original"],sha)
    if carrier.resolve_current_original_admission(w) is not True:
        raise PermissionError("Native original authority changed before registration")
    intent={"p_workspace_id":w,"p_object_id":obj["id"],"p_object_version":obj["version"],
            "p_original_sha256":sha,"p_original_byte_size":sizes["original"],
            "p_original_format":fmt}
    result=carrier.register_verified_manuscript_original(intent)
    _exact(result,{"contractVersion","assetId","workspaceId","originalSha256",
                   "objectId","objectVersion","sourceFormat","publication_approved"})
    if (result["contractVersion"]!="transcript_core_verified_manuscript_original_v1"
        or result["workspaceId"]!=w or result["originalSha256"]!=sha
        or result["objectId"]!=obj["id"] or result["objectVersion"]!=obj["version"]
        or result["sourceFormat"]!=fmt or result["publication_approved"] is not False):
        raise ValueError("Canonical manuscript source registration receipt mismatch")
    asset_id=_uuid(result["assetId"])
    if carrier.resolve_current_original_admission(w) is not True or carrier.current_object(bucket,name)!=obj:
        raise PermissionError("Original source authority or object changed after registration")
    return {"asset_id":asset_id,"original_object":obj,"publication_approved":False}

def _prepare_received_stage(stage,source,carrier,*,guard=None,allow_create=True):
    """Only call with the internally verified stage and source-resolved
    production intent from the trusted carrier. No caller-provided actor.
    Carrier must validate signed session, produce current source resolution,
    use private write-once storage with no overwrite, return exact object
    versions, and invoke the restricted Noel completion transaction.
    """
    _exact(source,{"workspace_id","production_id","manuscript_revision_id","master_ordinal",
                   "delivery_profile_id","profile_rule_version","profile_configuration","original_object"})
    w,p,r,profile=(_uuid(source[k]) for k in ("workspace_id","production_id","manuscript_revision_id","delivery_profile_id"))
    ordinal=source["master_ordinal"]
    if type(ordinal) is not int or not 0<ordinal<=2147483647:
        raise ValueError("Invalid source master ordinal")
    if (not isinstance(source["profile_rule_version"],str) or not 0<len(source["profile_rule_version"])<=200 or
        not isinstance(source["profile_configuration"],dict) or stage["publication_approved"] is not False):
        raise ValueError("Exact source profile and unapproved evidence required")
    # Source must accept exact versioned profile, manuscript, and production
    # under the current independently authenticated request before any upload.
    check=guard or (lambda: None)
    def authorize():
        check()
        confirmed=carrier.resolve_current_production(p,r,ordinal,profile)
        if confirmed!=source:
            raise PermissionError("Current production source or authority changed")
    authorize()
    original=_private_receipt(source["original_object"],w,"transcript-core-script-sources")
    sizes,hashes=stage["sizes"],stage["sha256"]
    _confirm_remote_bytes(carrier,original,sizes["original"],hashes["original"],guard=guard)
    stored={"original":original}
    # Preserve a deterministic exact retry location within the existing
    # private generated-render bucket. This path convention is held for
    # source review, not a new bucket, public path or separate asset registry.
    bucket="transcript-core-generated-renders"
    for kind,suffix,mime in (("master","wav","audio/wav"),("mp3","mp3","audio/mpeg")):
        authorize()
        expected_name=f"{w}/{p}/listening/{hashes[kind]}.{suffix}"
        # write_once must use no upsert, return an existing exact immutable
        # object on retry, and never overwrite or delete a conflicting object.
        candidate=(carrier.write_once(bucket,expected_name,mime,stage["files"][kind],sizes[kind],hashes[kind])
                   if allow_create else carrier.current_object(bucket,expected_name))
        receipt=_private_receipt(candidate,w,bucket,expected_name)
        _confirm_remote_bytes(carrier,receipt,sizes[kind],hashes[kind],guard=guard)
        stored[kind]=receipt
    if len({v["id"] for v in stored.values()})!=3:
        raise ValueError("Distinct original and render objects required")
    authorize()
    for v in stored.values():
        if carrier.current_object(v["bucket"],v["name"])!=v:
            raise ValueError("Stored object version changed before completion")
    args={"p_production_id":p,"p_manuscript_revision_id":r,
          "p_master_ordinal":ordinal,"p_delivery_profile_id":profile,
          "p_profile_rule_version":source["profile_rule_version"],
          "p_profile_configuration":source["profile_configuration"],
          "p_timeline_manifest":stage["timeline"],
          "p_evidence":{"original_object_id":original["id"],"original_object_version":original["version"],
            "original_sha256":hashes["original"],"original_byte_size":sizes["original"],
            "extracted_sha256":hashes["extracted"],"intake_receipt_sha256":hashes["intake"],
            "master_object_id":stored["master"]["id"],"master_object_version":stored["master"]["version"],
            "master_sha256":hashes["master"],"master_byte_size":sizes["master"],
            "mp3_object_id":stored["mp3"]["id"],"mp3_object_version":stored["mp3"]["version"],
            "mp3_sha256":hashes["mp3"],"mp3_byte_size":sizes["mp3"],
            "export_receipt_sha256":hashes["export"],"export_id":stage["export_id"],"publication_approved":False}}
    authorize()
    return args

def _complete_received_stage(stage,source,carrier):
    # Manual/legacy route uses the same preparation and unchanged callback.
    args=_prepare_received_stage(stage,source,carrier)
    p,r=source["production_id"],source["manuscript_revision_id"]
    hashes,sizes=stage["sha256"],stage["sizes"]
    result=carrier.complete_verified_listening_production(args)
    _exact(result,{"contractVersion","productionId","manuscriptRevisionId","productionMasterId","binding","publication_approved"})
    if (result["contractVersion"]!="transcript_core_verified_listening_completion_v1" or
        result["productionId"]!=p or result["manuscriptRevisionId"]!=r or result["publication_approved"] is not False):
        raise ValueError("Source completion receipt mismatch")
    _uuid(result["productionMasterId"])
    b=result["binding"]
    _exact(b,{"delivery_package_id","asset_id","artifact_sha256","byte_size","export_receipt_sha256","publication_approved"})
    _uuid(b["delivery_package_id"]); _uuid(b["asset_id"])
    if (b["artifact_sha256"]!=hashes["mp3"] or type(b["byte_size"]) is not int or b["byte_size"]!=sizes["mp3"] or
        b["export_receipt_sha256"]!=hashes["export"] or b["publication_approved"] is not False):
        raise ValueError("Source binding receipt mismatch")
    return result

def admit_verified_native_listening(bundle,streams,workspace,carrier):
    """One private encounter: verify producer, register original, bind to an
    ALREADY canonical native manuscript revision/production, and complete.

    The supplied workspace is a locator, never an identity or authorization
    claim. The trusted server carrier must independently resolve the current
    producer and the exact native source after original registration. There
    is no automatic manuscript/production creation, publication or recipient
    entitlement. Caller-supplied production IDs are never admitted here.
    """
    if carrier is None:
        raise PermissionError("Authorized transcript custody carrier unavailable")
    w=_uuid(workspace)
    if carrier.resolve_current_original_admission(w) is not True:
        raise PermissionError("Current signed manuscript editor required")
    # One verified, bounded receiving stage for all nine original/derived
    # files. No media Storage write can precede the native source resolution.
    with verified_receiving_stage(bundle,streams) as stage:
        original=register_verified_stage_original(stage,w,carrier)
        source=carrier.resolve_current_native_source(
            w,original["asset_id"],stage["sha256"]["extracted"],original["original_object"])
        if not isinstance(source,dict):
            raise PermissionError("Exact canonical native production unavailable")
        _exact(source,{"workspace_id","production_id","manuscript_revision_id","master_ordinal",
                       "delivery_profile_id","profile_rule_version","profile_configuration","original_object"})
        if (source["workspace_id"]!=w or source["original_object"]!=original["original_object"]
                or carrier.resolve_current_original_admission(w) is not True):
            raise PermissionError("Canonical native source or producer authority changed")
        result=_complete_received_stage(stage,source,carrier)
        if result.get("publication_approved") is not False:
            raise ValueError("Private admission cannot publish")
        return result


def transfer_verified_listening_production(bundle,streams,source,carrier):
    """Held orchestration only. Requires an independently authorized
    concrete carrier to be supplied; no default/production implementation.
    """
    if carrier is None:
        raise PermissionError("Authorized transcript custody carrier unavailable")
    # Verify authority independently before receiving potentially large files.
    if carrier.resolve_current_production(source["production_id"],source["manuscript_revision_id"],
            source["master_ordinal"],source["delivery_profile_id"])!=source:
        raise PermissionError("Current production source or authority changed")
    with verified_receiving_stage(bundle,streams) as stage:
        return _complete_received_stage(stage,source,carrier)


# Held producer storage adapter over the existing signed Supabase Storage
# carrier (TUS). Only the trusted host may instantiate it; no public route,
# default credentials, service-role key, DB connection or completion grant.
# A current-object resolver is still supplied by the independently approved
# source authority. Supabase exposes current-path reads, NOT S3 historical
# object versions; this adapter relies on the no-replacement policy and
# verifies current object identity before/after each read.
import base64
import time
import urllib.parse
import urllib.request
import urllib.error

_TUS_CHUNK=6*1024*1024
_TUS_PREFIX="/storage/v1/upload/resumable"
class _NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self,*args,**kwargs):
        return None

class SignedListeningStorage:
    def __init__(self,api_origin,publishable_key,access_token,resolve_object):
        # Configuration from trusted host only. Never take URLs, keys, or a
        # resolver from a browser admission packet. No remote arbitrary URL.
        if not re.fullmatch(r"https://[a-z0-9]{20}\.supabase\.co",api_origin):
            raise ValueError("Exact configured Supabase project origin required")
        if not isinstance(publishable_key,str) or not re.fullmatch(r"sb_publishable_[A-Za-z0-9_-]+",publishable_key):
            raise ValueError("Server configured publishable API key required")
        if not isinstance(access_token,str) or len(access_token)>16384 or not re.fullmatch(r"[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+",access_token):
            raise PermissionError("Signed user session required")
        if not callable(resolve_object):
            raise ValueError("Native source object resolution required")
        self._api=api_origin
        self._storage=api_origin.replace(".supabase.co",".storage.supabase.co")
        self._key=publishable_key
        self._token=access_token
        self._resolve=resolve_object
        self._opener=urllib.request.build_opener(urllib.request.ProxyHandler({}),_NoRedirect())
    def _request(self,origin,path,method="GET",data=None,headers=None):
        if origin not in (self._api,self._storage) or not path.startswith("/") or path.startswith("//"):
            raise ValueError("Unexpected signed Storage destination")
        h={"apikey":self._key,"Authorization":"Bearer "+self._token}
        h.update(headers or {})
        req=urllib.request.Request(origin+path,data=data,headers=h,method=method)
        # Only the adapter's own fixed endpoints may receive the bearer.
        return self._opener.open(req,timeout=60)
    def signed_producer(self):
        # GoTrue validates the exact bearer before we inspect its claims.
        # Local decoding by itself is never authentication.
        try:
            with self._request(self._api,"/auth/v1/user") as res:
                raw=res.read(65537)
                if len(raw)>65536: raise ValueError("Unbounded Auth response")
                user=json.loads(raw)
            part=self._token.split(".")[1]
            claims=json.loads(base64.urlsafe_b64decode(part+"="*(-len(part)%4)))
            uid=_uuid(user["id"]); sid=_uuid(claims["session_id"])
            if (claims["sub"]!=uid or claims["role"]!="authenticated" or
                claims.get("is_anonymous") is not False or user.get("is_anonymous") is True or
                type(claims["exp"]) is not int or claims["exp"]<=time.time() or
                claims["iss"]!=self._api+"/auth/v1"):
                raise ValueError("Current producer session required")
        except (KeyError,TypeError,ValueError,urllib.error.URLError) as exc:
            raise PermissionError("Signed producer verification failed") from None
        return {"sub":uid,"session_id":sid,"exp":claims["exp"],"role":"authenticated","is_anonymous":False}
    def _source_rpc(self,name,params):
        """Fixed, current-user public Transcript Core reader; never internal SQL.

        These released RPCs check the caller's own workspace access. They
        identify already existing source records, but are not publication
        authority or a way to invoke restricted completion functions.
        """
        allowed={
            "transcript_core_can_workspace_edit",
            "transcript_core_get_production",
            "transcript_core_get_manuscript_revision",
            "transcript_core_list_manuscript_documents",
            "transcript_core_private_mp3_profile_self_api_v1"}
        if name not in allowed or not isinstance(params,dict):
            raise ValueError("Unexpected native source operation")
        self.signed_producer()
        data=json.dumps(params,separators=(",",":"),allow_nan=False).encode("utf-8")
        if len(data)>4096:
            raise ValueError("Unbounded native source request")
        try:
            with self._request(self._api,"/rest/v1/rpc/"+name,"POST",data=data,
                headers={"Content-Type":"application/json","Accept":"application/json",
                         "Cache-Control":"no-store"}) as res:
                if res.status!=200:
                    raise PermissionError("Native source unavailable")
                body=res.read(65537)
                if not body or len(body)>65536:
                    raise ValueError("Unbounded native source response")
                return json.loads(body)
        except (urllib.error.URLError,ValueError,UnicodeError) as exc:
            raise PermissionError("Native source unavailable") from None

    def read_private_mp3_profile(self,workspace,establish=False):
        """One fixed signed source profile; explicit establishment is separate.

        The Noel source RPC is HELD until its protected clone/canonical release.
        Calling this library method never silently establishes a profile.
        It is not proof of permission to publish, transfer or distribute.
        """
        w=_uuid(workspace)
        if type(establish) is not bool:
            raise ValueError("Exact private profile mode required")
        receipt=self._source_rpc("transcript_core_private_mp3_profile_self_api_v1",
                                 {"p_workspace_id":w,"p_establish":establish})
        _exact(receipt,{"contractVersion","workspaceId","profileId",
                        "profileKey","ruleVersion","configuration","publication_approved"})
        expected={"schema":"transcript_core_private_mp3_delivery_profile_v1",
                  "artifactRole":"listening_mp3","mimeType":"audio/mpeg",
                  "codec":"libmp3lame","bitrate":"128k","channels":1,
                  "sampleRate":48000,"publication_approved":False}
        if (receipt["contractVersion"]!="transcript_core_private_mp3_profile_v1"
                or receipt["workspaceId"]!=w
                or receipt["profileKey"]!="private_audiobook_mp3"
                or receipt["ruleVersion"]!="native_private_mp3_v1"
                or receipt["configuration"]!=expected
                or receipt["publication_approved"] is not False):
            raise PermissionError("Private profile source receipt mismatch")
        _uuid(receipt["profileId"])
        return dict(receipt)

    def preflight_native_source(self,workspace,production,asset_id,extracted_sha):
        """Verify an exact existing manuscript-backed audiobook for this user.

        This checks the released authenticated source reader (not a title).
        Delivery profile, independent session custody, current storage object
        and the internal completion transaction remain TRUSTED-HOST gates.
        No IDs are created and no private asset metadata is returned.
        """
        w,p,a=(_uuid(value) for value in (workspace,production,asset_id))
        expected=_hash(extracted_sha)
        if self._source_rpc("transcript_core_can_workspace_edit",
                            {"target_workspace":w}) is not True:
            raise PermissionError("Current manuscript workspace editor required")
        params={"p_production_id":p}
        prod=self._source_rpc("transcript_core_get_production",params)
        if (not isinstance(prod,dict) or prod.get("id")!=p
                or prod.get("workspaceId")!=w or prod.get("kind")!="audiobook"
                or prod.get("status")=="archived" or
                not isinstance(prod.get("source"),dict) or
                prod["source"].get("kind")!="manuscript_revision"):
            raise PermissionError("Exact native audiobook production unavailable")
        rev=prod["source"].get("revisionId")
        _uuid(rev)
        revision=self._source_rpc("transcript_core_get_manuscript_revision",
                                  {"p_manuscript_revision_id":rev})
        if (not isinstance(revision,dict) or revision.get("id")!=rev
                or revision.get("sourceAssetId")!=a or
                revision.get("contentHash")!=expected or
                revision.get("manuscriptDocumentId") is None):
            raise PermissionError("Native original source revision mismatch")
        _uuid(revision["manuscriptDocumentId"])
        if (self._source_rpc("transcript_core_get_production",params)!=prod
                or self._source_rpc("transcript_core_get_manuscript_revision",
                                    {"p_manuscript_revision_id":rev})!=revision
                or self._source_rpc("transcript_core_can_workspace_edit",
                                    {"target_workspace":w}) is not True):
            raise PermissionError("Native source or editor access changed")
        return {"workspace_id":w,"production_id":p,
                "manuscript_revision_id":rev,"original_asset_id":a,
                "extracted_sha256":expected,
                "publication_approved":False}

    def current_object(self,bucket,name):
        # This callback must independently verify native permission and return
        # a current version receipt, NOT a client-provided object assertion.
        claims=self.signed_producer()
        receipt=self._resolve(claims,bucket,name)
        if receipt is None:
            return None
        w=name.split("/",1)[0]
        return _private_receipt(receipt,_uuid(w),bucket,name)
    def _location(self,header):
        if not isinstance(header,str) or len(header)>4096:
            raise ValueError("Invalid resumable upload location")
        url=urllib.parse.urlsplit(urllib.parse.urljoin(self._storage+_TUS_PREFIX+"/",header))
        origin=url.scheme+"://"+url.netloc
        if (origin!=self._storage or not url.path.startswith(_TUS_PREFIX+"/") or
            len(url.path)<=len(_TUS_PREFIX)+1 or url.query or url.fragment or
            any(x in (".","..") for x in urllib.parse.unquote(url.path).split("/"))):
            raise ValueError("Unexpected resumable upload location")
        return url.path
    @staticmethod
    def _offset(response,size):
        value=response.headers.get("Upload-Offset","")
        if not re.fullmatch(r"[0-9]{1,12}",value) or not 0<=int(value)<=size:
            raise ValueError("Invalid resumable upload offset")
        return int(value)
    def _head(self,location,size):
        with self._request(self._storage,location,"HEAD",headers={"Tus-Resumable":"1.0.0"}) as res:
            if res.status!=200 or res.headers.get("Upload-Length")!=str(size):
                raise ValueError("Unexpected resumable upload state")
            return self._offset(res,size)
    def write_once(self,bucket,name,mime,path,size,sha):
        _hash(sha)
        if bucket!="transcript-core-generated-renders":
            raise ValueError("Generated-render bucket required")
        parts=name.split("/")
        if len(parts)!=4 or parts[2]!="listening":
            raise ValueError("Exact production render path required")
        _uuid(parts[0]); _uuid(parts[1])
        suffix,limit={"audio/wav":(".wav",_LIMITS["master"]),"audio/mpeg":(".mp3",_LIMITS["mp3"])}.get(mime,(None,0))
        _size(size,limit)
        if (parts[3]!=sha+suffix or path.is_symlink() or not path.is_file()
                or path.stat().st_size!=size):
            raise ValueError("Selected render identity mismatch")
        # The verified receiver owns this private staged file, but hash it again
        # immediately before POST. A changed same-length file must not create
        # a content-addressed remote object containing different bytes.
        size_seen=0
        digest_now=hashlib.sha256()
        with path.open("rb") as selected:
            while True:
                block=selected.read(1024*1024)
                if not block: break
                size_seen+=len(block)
                if size_seen>size: raise ValueError("Selected render changed before upload")
                digest_now.update(block)
        if size_seen!=size or digest_now.hexdigest()!=sha:
            raise ValueError("Selected render changed before upload")
        existing=self.current_object(bucket,name)
        if existing is not None:
            # The coordinator MUST hash readback before using this receipt.
            return existing
        values={"bucketName":bucket,"objectName":name,"contentType":mime,"cacheControl":"0"}
        metadata=",".join(k+" "+base64.b64encode(v.encode()).decode("ascii") for k,v in values.items())
        h={"Tus-Resumable":"1.0.0","Upload-Length":str(size),"Upload-Metadata":metadata,"x-upsert":"false"}
        try:
            with self._request(self._storage,_TUS_PREFIX,"POST",data=b"",headers=h) as res:
                if res.status!=201: raise ValueError("Resumable upload not established")
                location=self._location(res.headers.get("Location"))
        except urllib.error.HTTPError as exc:
            if exc.code==409:
                existing=self.current_object(bucket,name)
                if existing is not None: return existing
            raise ValueError("Private upload establishment failed") from None
        offset=0
        with path.open("rb") as f:
            while offset<size:
                self.signed_producer()
                f.seek(offset)
                chunk=f.read(min(_TUS_CHUNK,size-offset))
                if not chunk: raise ValueError("Selected render truncated")
                target=offset+len(chunk)
                try:
                    with self._request(self._storage,location,"PATCH",data=chunk,headers={
                        "Tus-Resumable":"1.0.0","Content-Type":"application/offset+octet-stream","Upload-Offset":str(offset)}) as res:
                        if res.status!=204 or self._offset(res,size)!=target:
                            raise ValueError("Unexpected resumable upload progress")
                except (TimeoutError,urllib.error.URLError) as exc:
                    # Never treat an auth/permission/conflict error as retry.
                    if isinstance(exc,urllib.error.HTTPError) and exc.code not in (408,429,500,502,503,504):
                        raise ValueError("Private upload chunk refused") from None
                    # One bounded reconciliation of a lost PATCH receipt.
                    # Only resume the location just issued for this transfer.
                    observed=self._head(location,size)
                    if observed!=target:
                        if observed!=offset:
                            raise ValueError("Unexpected resumable upload state") from None
                        with self._request(self._storage,location,"PATCH",data=chunk,headers={
                            "Tus-Resumable":"1.0.0","Content-Type":"application/offset+octet-stream","Upload-Offset":str(offset)}) as res:
                            if res.status!=204 or self._offset(res,size)!=target:
                                raise ValueError("Private upload retry failed")
                offset=target
        receipt=self.current_object(bucket,name)
        if receipt is None:
            raise ValueError("Completed private upload has no current source receipt")
        return receipt
    def write_original_once(self,bucket,name,mime,path,size,sha):
        """Bounded authored manuscript original; existing private source
        bucket only. No upsert. The caller must independently verify current
        source authority and read back the exact bytes/receipt.
        """
        _hash(sha)
        if bucket!="transcript-core-script-sources":
            raise ValueError("Original source bucket required")
        parts=name.split("/")
        fmt=parts[-1].rsplit(".",1)[-1] if len(parts)==3 else None
        types={"txt":"text/plain",
               "docx":"application/vnd.openxmlformats-officedocument.wordprocessingml.document"}
        if (len(parts)!=3 or parts[1]!="manuscript" or fmt not in types
            or mime!=types[fmt] or parts[2]!=sha+"."+fmt):
            raise ValueError("Exact manuscript original content address required")
        _uuid(parts[0]); _size(size,_LIMITS["original"])
        if path.is_symlink() or not path.is_file() or path.stat().st_size!=size:
            raise ValueError("Original source must be private verified regular file")
        data=path.read_bytes()
        if len(data)!=size or digest(data)!=sha:
            raise ValueError("Native original bytes differ from verified evidence")
        self.signed_producer()
        old=self.current_object(bucket,name)
        if old is not None: return old
        target="/storage/v1/object/"+bucket+"/"+urllib.parse.quote(name,safe="/")
        try:
            with self._request(self._api,target,"POST",data=data,
                               headers={"Content-Type":mime,"x-upsert":"false"}) as res:
                if res.status not in (200,201):
                    raise ValueError("Original source upload not confirmed")
        except urllib.error.HTTPError as exc:
            if exc.code in (400,409):
                old=self.current_object(bucket,name)
                if old is not None: return old
            raise ValueError("Original source upload refused") from None
        current=self.current_object(bucket,name)
        if current is None:
            raise ValueError("Uploaded manuscript original has no current receipt")
        return current

    def read_object(self,receipt):
        bucket,name=receipt["bucket"],receipt["name"]
        if bucket not in ("transcript-core-script-sources","transcript-core-generated-renders"):
            raise ValueError("Private source bucket required")
        if self.current_object(bucket,name)!=receipt:
            raise ValueError("Current Storage object changed")
        path="/storage/v1/object/authenticated/"+bucket+"/"+urllib.parse.quote(name,safe="/")
        with self._request(self._api,path,headers={"Cache-Control":"no-cache","Accept-Encoding":"identity"}) as res:
            if res.status!=200:
                raise ValueError("Private current object read failed")
            while True:
                chunk=res.read(1024*1024)
                if not chunk: break
                yield chunk
        if self.current_object(bucket,name)!=receipt:
            raise ValueError("Current Storage object changed during readback")


class BoundNativeListeningCarrier:
    """Bind the existing private receiver to FIXED trusted host operations.

    This is no credential host, direct database connection, public API or
    authority issuer. The server that instantiates this adapter MUST own the
    already approved secret custody, independently verify Auth/session and
    bind the two internal invoker-only Noel calls to that *same* signed user.
    It must provide one current source-owned profile read, never caller JSON.
    An ordinary client cannot supply these callbacks or this Python object.
    """

    def __init__(self,storage,selected_production_id,
                 trusted_profile_read,trusted_register_original,
                 trusted_complete_listening):
        # Explicit original-only encounter before a production exists.
        # No invented production ID; source formation remains separate.
        self._production=_uuid(selected_production_id) if selected_production_id is not None else None
        if not all(callable(f) for f in (
                trusted_profile_read,trusted_register_original,trusted_complete_listening)):
            raise ValueError("Exact trusted source functions required")
        for name in ("signed_producer","_source_rpc","preflight_native_source",
                     "read_private_mp3_profile",
                     "write_original_once","write_once","current_object","read_object"):
            if not callable(getattr(storage,name,None)):
                raise ValueError("Signed native Storage and source reader required")
        self._storage=storage
        self._profile_read=trusted_profile_read
        self._register_original=trusted_register_original
        self._complete=trusted_complete_listening
        self._source=None
        self._original_asset=None
        self._original_hash=None

    def resolve_current_original_admission(self,workspace):
        w=_uuid(workspace)
        self._storage.signed_producer()
        return self._storage._source_rpc(
            "transcript_core_can_workspace_edit",{"target_workspace":w}) is True

    def register_verified_manuscript_original(self,intent):
        _exact(intent,{"p_workspace_id","p_object_id","p_object_version",
                       "p_original_sha256","p_original_byte_size","p_original_format"})
        w=_uuid(intent["p_workspace_id"])
        if not self.resolve_current_original_admission(w):
            raise PermissionError("Current signed manuscript editor required")
        # The bound host callback must execute only THIS private function
        # under the independently verified signed producer session. There is
        # no arbitrary SQL or service_role fallback in this adapter.
        return self._register_original(intent)

    def _current_profile(self,preflight):
        allowed={"workspace_id","production_id","manuscript_revision_id",
                 "master_ordinal","delivery_profile_id",
                 "profile_rule_version","profile_configuration"}
        profile=self._profile_read(dict(preflight))
        _exact(profile,allowed)
        if any(profile[k]!=preflight[k] for k in
               ("workspace_id","production_id","manuscript_revision_id")):
            raise PermissionError("Trusted source profile does not match manuscript")
        _uuid(profile["delivery_profile_id"])
        ordinal=profile["master_ordinal"]
        if type(ordinal) is not int or not 0<ordinal<=2147483647:
            raise ValueError("Current source master ordinal required")
        if (not isinstance(profile["profile_rule_version"],str) or
                not 0<len(profile["profile_rule_version"])<=200 or
                not isinstance(profile["profile_configuration"],dict)):
            raise ValueError("Versioned source delivery profile required")
        verified=self._storage.read_private_mp3_profile(
            preflight["workspace_id"],False)
        if (profile["delivery_profile_id"]!=verified["profileId"]
                or profile["profile_rule_version"]!=verified["ruleVersion"]
                or profile["profile_configuration"]!=verified["configuration"]):
            raise PermissionError("Current private MP3 profile source mismatch")
        return profile

    def resolve_current_native_source(self,workspace,asset_id,extracted_hash,original_receipt):
        w,a=(_uuid(value) for value in (workspace,asset_id))
        sha=_hash(extracted_hash)
        original=_private_receipt(original_receipt,w,"transcript-core-script-sources")
        if self._production is None:
            raise PermissionError("Original-only encounter has no selected production")
        preflight=self._storage.preflight_native_source(w,self._production,a,sha)
        profile=self._current_profile(preflight)
        source={**profile,"original_object":original}
        if not self.resolve_current_original_admission(w):
            raise PermissionError("Current signed source editor required")
        # An identical retry cannot silently rebind to a changed production,
        # original or delivery profile. A new explicitly selected encounter
        # must use a fresh adapter and must still pass the canonical SQL.
        if self._source is not None and self._source!=source:
            raise PermissionError("Previously selected source profile changed")
        self._source=source
        self._original_asset=a
        self._original_hash=sha
        return dict(source)

    def resolve_current_production(self,production_id,revision_id,ordinal,profile_id):
        if self._source is None or production_id!=self._production:
            return None
        source=self._source
        if (revision_id!=source["manuscript_revision_id"] or
                ordinal!=source["master_ordinal"] or
                profile_id!=source["delivery_profile_id"]):
            return None
        preflight=self._storage.preflight_native_source(
            source["workspace_id"],production_id,self._original_asset,self._original_hash)
        profile=self._current_profile(preflight)
        if ({**profile,"original_object":source["original_object"]}!=source or
                not self.resolve_current_original_admission(source["workspace_id"]) or
                self.current_object(source["original_object"]["bucket"],
                                    source["original_object"]["name"])!=source["original_object"]):
            raise PermissionError("Native source, profile or original object changed")
        return dict(source)

    def complete_verified_listening_production(self,args):
        keys={"p_production_id","p_manuscript_revision_id","p_master_ordinal",
              "p_delivery_profile_id","p_profile_rule_version",
              "p_profile_configuration","p_timeline_manifest","p_evidence"}
        _exact(args,keys)
        if self._source is None:
            raise PermissionError("No verified native source")
        source=self._source
        if (args["p_profile_rule_version"]!=source["profile_rule_version"] or
                args["p_profile_configuration"]!=source["profile_configuration"] or
                self.resolve_current_production(
                    args["p_production_id"],args["p_manuscript_revision_id"],
                    args["p_master_ordinal"],args["p_delivery_profile_id"])!=source):
            raise PermissionError("Current signed source completion denied")
        # Privileged host must recheck the real JWT/session inside its exact
        # transaction. The released SQL independently rechecks it again.
        return self._complete(args)

    def write_once(self,*args):
        return self._storage.write_once(*args)

    def write_original_once(self,*args):
        return self._storage.write_original_once(*args)

    def current_object(self,*args):
        return self._storage.current_object(*args)

    def read_object(self,*args):
        return self._storage.read_object(*args)
