#!/usr/bin/env python3
"""Restricted unprivileged prototype for immutable clone-validation packages."""
from __future__ import annotations
import argparse,base64,fcntl,hashlib,json,os,shutil,sqlite3,tempfile,time,uuid,subprocess
from pathlib import Path
from typing import Any
from cryptography.exceptions import InvalidSignature
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PublicKey
MANIFEST_KEYS={"schema_version","package_id","diagnostic_scope","release_lane","production_target","candidate","migration","fixture","proof","executor_profile"}
PIN_KEYS={"repository","commit","path","blob_sha","sha256"}
ALLOWED_LANES={"atlas","wnph","titus","noel","shared"}; ALLOWED_PROFILES={"postgres_disposable_clone_v1"}
SECRET_ENV=("SUPABASE","DATABASE_URL","NOEL_CORE_DATABASE_URL","POSTGRES_PASSWORD")
def digest(data:bytes)->str:return hashlib.sha256(data).hexdigest()
def canonical(obj:Any)->bytes:return json.dumps(obj,sort_keys=True,separators=(",",":"),ensure_ascii=False).encode()
def validate_manifest(m):
    if set(m)!=MANIFEST_KEYS or m.get("schema_version")!="atlas_validation_package_v1":raise ValueError("manifest fields/schema are not exactly admitted")
    if not isinstance(m["package_id"],str) or not m["package_id"].startswith("atlas-"):raise ValueError("invalid package_id")
    if m["release_lane"] not in ALLOWED_LANES or m["executor_profile"] not in ALLOWED_PROFILES:raise ValueError("lane or executor profile is not allowlisted")
    if m["production_target"]!="zirqkouammpwxlqfbsvf":raise ValueError("unexpected target")
    if not isinstance(m["diagnostic_scope"],str) or not m["diagnostic_scope"].endswith("_clone_only_v1"):raise ValueError("scope must be clone-only")
    for name in ("candidate","migration","fixture","proof"):
        pin=m[name]
        if not isinstance(pin,dict) or set(pin)!=PIN_KEYS:raise ValueError(f"invalid {name} pin")
        for k,v in pin.items():
            if not isinstance(v,str) or not v:raise ValueError(f"invalid {name}.{k}")
        if not all(c in "0123456789abcdef" for c in pin["blob_sha"].lower()) or len(pin["blob_sha"])!=40:raise ValueError(f"invalid {name}.blob_sha")
        if len(pin["sha256"])!=64 or any(c not in "0123456789abcdef" for c in pin["sha256"].lower()):raise ValueError(f"invalid {name}.sha256")
        if pin["path"].startswith("/") or ".." in Path(pin["path"]).parts:raise ValueError(f"unsafe {name}.path")
def verify_signature(package:Path,owner_public_key:Path):
    manifest_bytes=(package/"manifest.json").read_bytes(); manifest=json.loads(manifest_bytes); validate_manifest(manifest)
    for role in ("candidate","migration","fixture","proof"):
        item=manifest[role]; payload=(package/"payload"/item["path"]).read_bytes()
        if digest(payload)!=item["sha256"]:raise ValueError(f"{role} content digest mismatch")
    envelope=json.loads((package/"owner-signature.json").read_text())
    if set(envelope)!={"algorithm","owner_key_id","manifest_sha256","signature_b64"}:raise ValueError("invalid owner signature envelope")
    if envelope["algorithm"]!="Ed25519" or envelope["manifest_sha256"]!=digest(canonical(manifest)):raise ValueError("signature does not identify canonical manifest")
    public_bytes=owner_public_key.read_bytes()
    if envelope["owner_key_id"]!=digest(public_bytes)[:16]:raise ValueError("owner key identifier is not the externally pinned key")
    try:Ed25519PublicKey.from_public_bytes(public_bytes).verify(base64.b64decode(envelope["signature_b64"],validate=True),canonical(manifest))
    except (InvalidSignature,ValueError) as exc:raise ValueError("owner authorization signature invalid") from exc
    material=bytearray(canonical(manifest))
    for role in ("candidate","migration","fixture","proof"):
        path=manifest[role]["path"].encode(); data=(package/"payload"/manifest[role]["path"]).read_bytes()
        material.extend(len(path).to_bytes(8,"big")); material.extend(path); material.extend(len(data).to_bytes(8,"big")); material.extend(data)
    return manifest,digest(bytes(material))
def admit(package,key_path,store):
    _,h=verify_signature(package,key_path); dest=store/h; store.mkdir(parents=True,exist_ok=True)
    if dest.exists():verify_signature(dest,key_path); return h
    tmp=Path(tempfile.mkdtemp(prefix=".admit-",dir=store))
    try:
        shutil.copytree(package,tmp,dirs_exist_ok=True)
        for p in sorted(tmp.rglob("*"),reverse=True):p.chmod(0o555 if p.is_dir() else 0o444)
        tmp.rename(dest)
    except Exception:shutil.rmtree(tmp,ignore_errors=True); raise
    return h
def acquire_snapshots(source_dir,output):
    output.mkdir(parents=True,exist_ok=False); result={}
    for name in ("roles.sql","schema.sql"):
        b=(source_dir/name).read_bytes(); (output/name).write_bytes(b); (output/name).chmod(0o444); result[name]=digest(b)
    (output/"snapshot-manifest.json").write_text(json.dumps({"format":"schema_snapshot_v1","sha256":result},sort_keys=True)); (output/"snapshot-manifest.json").chmod(0o444); return result
def fixed_executor(package_dir,snapshot_dir):
    if any(k.startswith(SECRET_ENV) for k in os.environ):raise RuntimeError("executor environment contains protected credentials")
    manifest=json.loads((package_dir/"manifest.json").read_text()); snapshot=json.loads((snapshot_dir/"snapshot-manifest.json").read_text())
    if snapshot.get("format")!="schema_snapshot_v1" or set(snapshot.get("sha256",{}))!={"roles.sql","schema.sql"}:raise ValueError("invalid snapshot manifest")
    for n,h in snapshot["sha256"].items():
        if digest((snapshot_dir/n).read_bytes())!=h:raise ValueError("schema snapshot was altered")
    return {"state":"admitted_dry_run","executor_profile":manifest["executor_profile"],"candidate_sha":manifest["candidate"]["commit"],"snapshot_sha256":snapshot["sha256"]}
def postgres_executor(package_dir,snapshot_dir,database_url,key_path):
    if any(k.startswith(SECRET_ENV) for k in os.environ):raise RuntimeError("executor environment contains protected credentials")
    if not database_url or "NOEL_CORE_DATABASE_URL" in database_url:raise ValueError("a disposable database URL is required")
    manifest,_=verify_signature(package_dir,key_path); snapshot=json.loads((snapshot_dir/"snapshot-manifest.json").read_text())
    if snapshot.get("format")!="schema_snapshot_v1":raise ValueError("invalid snapshot manifest")
    paths=[(package_dir/"payload"/manifest[r]["path"],r) for r in ("migration","fixture","proof")]
    for path,role in paths:
        if not path.is_file():raise ValueError(f"missing admitted {role}")
    sql="BEGIN;\n"+"\n".join(path.read_text() for path,_ in paths)+"\nCOMMIT;\n"
    proc=subprocess.run(["psql","--no-psqlrc","--set","ON_ERROR_STOP=1","--quiet",database_url],input=sql,text=True,stdout=subprocess.PIPE,stderr=subprocess.PIPE,check=False)
    if proc.returncode!=0:raise RuntimeError("disposable PostgreSQL execution failed: "+proc.stderr[-500:])
    return {"state":"executed","executor_profile":manifest["executor_profile"],"candidate_sha":manifest["candidate"]["commit"],"stdout_sha256":digest(proc.stdout.encode()),"postcondition":"passed"}
def dispatch(package_hash,store,key_path,snapshot_dir,state):
    lock_path=state/"dispatcher.lock"; state.mkdir(parents=True,exist_ok=True)
    with lock_path.open("a+") as lock:
        fcntl.flock(lock,fcntl.LOCK_EX); package_dir=store/package_hash
        if not package_dir.is_dir():raise ValueError("package identity is not admitted")
        manifest,actual=verify_signature(package_dir,key_path)
        if actual!=package_hash:raise ValueError("admitted package identity changed")
        started=time.time(); run_id=str(uuid.uuid4())
        try:
            url=os.environ.get("ATLAS_DISPOSABLE_DATABASE_URL"); result=postgres_executor(package_dir,snapshot_dir,url,key_path) if url else fixed_executor(package_dir,snapshot_dir); status,error="success",None
        except Exception as exc:status,result,error="failure",{},str(exc)
        receipt={"receipt_version":"validation_receipt_v1","run_id":run_id,"package_sha256":package_hash,"package_id":manifest["package_id"],"candidate_sha":manifest["candidate"]["commit"],"status":status,"started_at_epoch":started,"finished_at_epoch":time.time(),"result":result,"error":error}
        db=sqlite3.connect(state/"receipts.sqlite3")
        with db:
            db.execute("create table if not exists receipts (run_id text primary key, package_sha256 text not null, receipt_json text not null)")
            db.execute("insert into receipts values (?, ?, ?)",(run_id,package_hash,json.dumps(receipt,sort_keys=True)))
        db.close(); return receipt
def main():
    p=argparse.ArgumentParser(); sub=p.add_subparsers(dest="op",required=True)
    a=sub.add_parser("admit"); a.add_argument("package",type=Path); a.add_argument("key",type=Path); a.add_argument("store",type=Path)
    s=sub.add_parser("snapshot"); s.add_argument("source_dir",type=Path); s.add_argument("output",type=Path)
    d=sub.add_parser("dispatch"); d.add_argument("package_hash"); d.add_argument("store",type=Path); d.add_argument("key",type=Path); d.add_argument("snapshot",type=Path); d.add_argument("state",type=Path)
    args=p.parse_args()
    if args.op=="admit":print(admit(args.package,args.key,args.store))
    elif args.op=="snapshot":print(json.dumps(acquire_snapshots(args.source_dir,args.output),sort_keys=True))
    else:print(json.dumps(dispatch(args.package_hash,args.store,args.key,args.snapshot,args.state),sort_keys=True))
if __name__=="__main__":main()
