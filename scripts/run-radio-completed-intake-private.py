#!/usr/bin/env python3
"""Private local fictional completed-production intake browser witness.

No network destination other than the retained loopback development stack.
Run only with the encrypted private runtime mounted and the Mac offline.
Does not fetch source, access a hosted project, publish, or use real media.
The source-only repository trees are fetched BEFORE mounting the private
volume. This script never uploads diagnostics or database contents.
"""
from __future__ import annotations
import argparse
import hashlib
import io
import json
import os
from pathlib import Path
import re
import shutil
import struct
import subprocess
import sys
import tarfile
import tempfile
import uuid
import zlib

HOME=Path.home()
WORK=HOME/"Development/TitusRadio"
NOEL=WORK/"noel-radio"
TITUS=WORK/"titus"
RUNTIME=Path("/Volumes/NoelDevelopment/private-review/runtime-radio-v3")
BROWSER=RUNTIME/"titus-completed-intake-browser"
PRIOR_BROWSER=RUNTIME/"titus-browser"
PACKAGE=RUNTIME/"fictional-completed-intake-package"
TITLE="The Garden at Dawn — Completed Production (Fictional)"
NOEL_REF="d7f88ae0412b768732d870ac963735df310dfcab"
TITUS_REF="7b2cde861f984b8d5c90533238a4343009181845"
DIR="candidates/radio_publication_circulation_v1/"
SQL_FILES=[
 ("radio_completed_production_intake_candidate.sql","bb4e085a2d08f3c501f0aeb7c6e5379ff58d1cd2"),
 ("radio_completed_production_custody_candidate.sql","588a3e60a5fe5ac6d4afc89b21ee6ea9d4d10ee6"),
]
VERIFIER="host/moonwell/completed_original_verifier.py"
VERIFIER_SHA="497e9ac288daf2e75d634d0939c52c89e59e2cd7"
DB="postgresql://postgres:postgres@127.0.0.1:55322/postgres"
API="http://127.0.0.1:55321"
ROLE="transcript_core_private_callback_executor_v1"
CALLBACK="transcript_core_callback_v1.private_verify_completed_intake_asset_v1"
BUCKET="transcript-core-completed-productions"

def require(condition,message):
    if not condition:
        raise RuntimeError(message)

def run(args,*,cwd=None,timeout=120,**kwargs):
    return subprocess.run([str(x) for x in args],cwd=cwd,timeout=timeout,
                          check=True,capture_output=True,**kwargs).stdout

def read_git(repo,ref,path,blob=None):
    content=run(["git","-C",repo,"show",ref+":"+path])
    if blob:
        actual=run(["git","hash-object","--stdin"],input=content).decode().strip()
        require(actual==blob,"Pinned source blob mismatch: "+Path(path).name)
    return content

def verify_context():
    require(RUNTIME.is_dir() and (RUNTIME/"radio-fictional-identities.json").is_file(),
            "Retained private fictional runtime is not mounted")
    require(PRIOR_BROWSER.is_dir(),"Earlier private browser adapter not present")
    require((RUNTIME/"subscriber-readback.pdf").is_file(),"Earlier fictional PDF missing")
    config=(RUNTIME/"supabase/config.toml").read_text()
    require(re.search(r'(?m)^project_id\s*=\s*"noel_radio_private_v3"\s*$',config),
            "Wrong Supabase project")
    for repo,ref in ((NOEL,NOEL_REF),(TITUS,TITUS_REF)):
        require(run(["git","-C",repo,"rev-parse",ref+"^{commit}"]).decode().strip()==ref,
                "Pinned held source was not fetched before going offline")
    for path in ("supabase","psql","ffmpeg","ffprobe"):
        require(shutil.which(path),"Required local executable missing: "+path)
    # No inherited production credentials, HTTP proxy or libpq overrides.
    for k in list(os.environ):
        if k.startswith("PG") or k.lower().endswith("_proxy") or k in (
          "NOEL_CORE_DATABASE_URL","DATABASE_URL","SUPABASE_DB_URL","SUPABASE_ACCESS_TOKEN",
          "SUPABASE_SERVICE_ROLE_KEY","SUPABASE_SECRET_KEY","VERCEL","VERCEL_ENV","VERCEL_TOKEN"):
            os.environ.pop(k,None)
    os.environ["NO_PROXY"]="127.0.0.1,localhost"

def load_helpers():
    # Use the established signed disposable callback probe, never a new
    # privileged production role. Its unchanged source is already local.
    helper=NOEL/"candidates/shared-listening-delivery-artifact-v1"
    sys.path.insert(0,str(helper))
    import verify_private_callback_runtime_signed as runtime
    return runtime,runtime.native

def current_key(start=False):
    if start:
        print("Starting retained private Supabase runtime...",flush=True)
        run(["supabase","start","-x","realtime,imgproxy,mailpit,postgres-meta,studio,edge-runtime,logflare,vector,supavisor"],
            cwd=RUNTIME,timeout=240)
    raw=run(["supabase","status","-o","env"],cwd=RUNTIME).decode()
    values={k.strip():v.strip().strip('"') for k,v in
            (line.split("=",1) for line in raw.splitlines() if "=" in line)}
    require(values.get("API_URL")==API and values.get("DB_URL")==DB and values.get("ANON_KEY"),
            "Retained private loopback endpoints differ; refusing")
    return values["ANON_KEY"]

def admin(runtime,statement):
    result=runtime.psql(55322,"postgres","postgres",statement)
    require(result.returncode==0,"Local DB operation failed at SQLSTATE "+str(runtime.failure(result)))
    return result.stdout.strip()

def fixture_people():
    people=json.loads((RUNTIME/"radio-fictional-identities.json").read_text())["people"]
    for role in ("publisher-a","subscriber","outsider"):
        p=people[role]
        require(p["email"].endswith("@example.invalid") and
                all(str(uuid.UUID(p[k]))==p[k] for k in ("user","person")),
                "Only previously established fictional people are permitted")
    return people

def install(runtime):
    require(admin(runtime,"SELECT (to_regclass('titus.radio_publication_receipts_v1') IS NOT NULL "
              "AND to_regprocedure('transcript_core_callback_v1.private_complete_and_admit_radio_audio_v1(uuid,integer,uuid,uuid,uuid,uuid,uuid,integer,uuid,text,jsonb,jsonb,jsonb,jsonb)') IS NOT NULL)::text;")=="true",
            "Previously working canonical Radio and worker are missing; do not reset")
    require(int(admin(runtime,"SELECT count(*) FROM titus.radio_publication_receipts_v1;"))>=2,
            "Prior fictional publication receipts missing; do not reconstruct")
    marker=RUNTIME/"completed-intake-installed-source.json"
    expected={name:blob for name,blob in SQL_FILES}
    present=admin(runtime,"SELECT (to_regclass('titus.radio_completed_production_intakes_v1') IS NOT NULL)::int::text"
        "||'/'||(to_regclass('titus.radio_completed_intake_asset_receipts_v1') IS NOT NULL)::int::text;")
    if present=="1/1":
        require(marker.is_file() and json.loads(marker.read_text())==expected,
                "Existing intake installation source cannot be confirmed")
    else:
        require(present=="0/0" and not marker.exists(),"Unexpected partial intake installation; stop")
        statements=[read_git(NOEL,NOEL_REF,DIR+name,blob).decode() for name,blob in SQL_FILES]
        admin(runtime,"BEGIN;\n"+"\n".join(statements)+"\nCOMMIT;\n")
        marker.write_text(json.dumps(expected,sort_keys=True))
    admin(runtime,"NOTIFY pgrst, 'reload schema';")
    print("Pinned held intake and custody SQL installed in retained private database.",flush=True)

def sha(path):
    h=hashlib.sha256()
    with path.open("rb") as f:
        for data in iter(lambda:f.read(1024*1024),b""):
            h.update(data)
    return h.hexdigest()

def write_json(path,obj):
    path.write_text(json.dumps(obj,indent=2,ensure_ascii=False)+"\n")

def media(args):
    run(["ffmpeg","-nostdin","-hide_banner","-loglevel","error","-y",*args],timeout=240)

def create_package():
    marker=PACKAGE/"fixture-ready.json"
    if PACKAGE.exists():
        require(marker.is_file(),"Incomplete fictional package; preserve it for diagnosis")
        info=json.loads(marker.read_text())
        require(info["title"]==TITLE and all((PACKAGE/f["name"]).is_file()
            and sha(PACKAGE/f["name"])==f["sha256"] for f in info["files"]),
            "Existing fictional package integrity differs")
        return
    PACKAGE.mkdir(mode=0o700)
    print("Generating fictional multi-chunk production (no real media)...",flush=True)
    duration=540
    chapters=[]
    for i in range(43):
        start=duration*1000*i//43
        end=duration*1000*(i+1)//43
        chapters.append({"ordinal":i+1,"title":f"Fictional section {i+1}","startMs":start,"endMs":end})
    meta=PACKAGE/"chapters.ffmeta"
    meta.write_text(";FFMETADATA1\n"+ "\n".join("[CHAPTER]\nTIMEBASE=1/1000\nSTART={startMs}\nEND={endMs}\ntitle={title}".format(**c) for c in chapters)+"\n")
    audio=PACKAGE/"continuous.m4b"
    media(["-f","lavfi","-i","anoisesrc=color=white:amplitude=0.008:sample_rate=48000",
           "-f","ffmetadata","-i",str(meta),"-map","0:a","-map_metadata","1","-map_chapters","1",
           "-t",str(duration),"-c:a","aac","-b:a","160k","-movflags","+faststart","-f","mp4",str(audio)])
    require(audio.stat().st_size>6*1024*1024,"Fictional continuous audio did not exceed one TUS chunk")
    probe=json.loads(run(["ffprobe","-v","error","-show_chapters","-show_format","-of","json",audio]))
    require(len(probe.get("chapters",[]))==43,"Fictional M4B chapter count mismatch")
    classes=[]
    for n in range(6):
        path=PACKAGE/f"class-{n+1:02d}.mp3"
        media(["-ss",str(n*90),"-i",str(audio),"-t","90","-map","0:a",
               "-c:a","libmp3lame","-b:a","128k",str(path)])
        classes.append({"ordinal":n+1,"title":f"Fictional class {n+1}","file":path.name,"startMs":n*90000,"endMs":(n+1)*90000})
    # Deliberately simple original fixture cover, not real producer artwork.
    def png_chunk(tag,data):
        return struct.pack(">I",len(data))+tag+data+struct.pack(">I",zlib.crc32(tag+data)&0xffffffff)
    png=b"\x89PNG\r\n\x1a\n"+png_chunk(b"IHDR",struct.pack(">2I5B",512,512,8,2,0,0,0))
    png+=png_chunk(b"IDAT",zlib.compress((b"\x00"+bytes([38,72,61])*512)*512))+png_chunk(b"IEND",b"")
    (PACKAGE/"cover.png").write_bytes(png)
    shutil.copyfile(RUNTIME/"subscriber-readback.pdf",PACKAGE/"companion.pdf")
    write_json(PACKAGE/"publication-metadata.json",{
      "title":TITLE,"subtitle":"Synthetic completed-production intake witness","volume":1,
      "producer":"Fictional University Radio","producedFor":"Fictional Institute","language":"en",
      "format":"fictional educational audio","durationSeconds":duration,"continuousAudio":audio.name,
      "classes":classes,"chapters":chapters,"cover":"cover.png","companion":"companion.pdf","fictional":True})
    originals=[audio,*[PACKAGE/c["file"] for c in classes],PACKAGE/"cover.png",PACKAGE/"companion.pdf",PACKAGE/"publication-metadata.json"]
    write_json(PACKAGE/"mastering-manifest.json",{"fictional":True,"originals":[
        {"name":p.name,"byteSize":p.stat().st_size,"sha256":sha(p)} for p in originals]})
    write_json(PACKAGE/"release-verification.json",{"fictional":True,"verifiedLocalFixture":True,
        "originalManifestSha256":sha(PACKAGE/"mastering-manifest.json"),"publicationApproved":False})
    (PACKAGE/"approval-status.md").write_text("# Fictional acceptance only\nNo real content. No production publication authorization.\n")
    meta.unlink()
    names=[*originals,PACKAGE/"mastering-manifest.json",PACKAGE/"release-verification.json",PACKAGE/"approval-status.md"]
    write_json(marker,{"title":TITLE,"files":[{"name":p.name,"byteSize":p.stat().st_size,"sha256":sha(p)} for p in names]})
    print("Fictional M4B (43 chapters), six MP3s, cover, companion and release documents ready.",flush=True)

def replace_once(text,old,new,label):
    require(text.count(old)==1,"Offline adapter source mismatch: "+label)
    return text.replace(old,new,1)

def prepare_browser():
    require(not BROWSER.exists(),"Intake browser already exists; use the existing private copy")
    BROWSER.mkdir(mode=0o700)
    archive=run(["git","-C",TITUS,"archive",TITUS_REF])
    with tarfile.open(fileobj=io.BytesIO(archive),mode="r:") as tar:
        tar.extractall(BROWSER,filter="data")
    (BROWSER/"node_modules").symlink_to(TITUS/"node_modules",target_is_directory=True)
    # Reuse the previously exercised disposable sign-in, localhost auth and
    # offline fonts. Never change the original Titus engineering checkout.
    for name in ("lib/atlas/titus-auth.ts","app/auth/start/route.ts","app/layout.tsx","app/globals.css"):
        shutil.copyfile(PRIOR_BROWSER/name,BROWSER/name)
    auth=BROWSER/"lib/atlas/titus-auth.ts"
    s=auth.read_text()
    require("TITUS_LOCAL_FIXTURE_MODE" in s and "http://127.0.0.1:55321" in s,
            "Previous private auth adapter does not match retained runtime")
    auth.write_text(s)
    # Only this private copy accepts local legacy public anon keys.
    old=r"/^sb_publishable_[A-Za-z0-9_-]{8,}$/"
    new=r"/^(?:sb_publishable_[A-Za-z0-9_-]{8,}|eyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+)$/"
    for path in (BROWSER/"lib").rglob("*.ts"):
        s=path.read_text()
        if old in s:
            path.write_text(s.replace(old,new))
    source=BROWSER/"lib/titus/radio-completed-production-intake-source.ts"
    s=source.read_text()
    old='  if(issuer.protocol!=="https:"||issuer.hostname!=="zirqkouammpwxlqfbsvf.supabase.co")return failure(503);\n  const endpoint="https://"+issuer.hostname.replace(".supabase.co",".storage.supabase.co")+"/storage/v1/upload/resumable/sign";'
    new='  if(process.env.TITUS_LOCAL_FIXTURE_MODE!=="true"||issuer.origin!=="http://127.0.0.1:55321")return failure(503);\n  const endpoint="http://127.0.0.1:55321/storage/v1/upload/resumable/sign";'
    source.write_text(replace_once(s,old,new,"completed intake Storage origin"))
    print("Disposable completed-intake browser adapter ready.",flush=True)

def launch(key):
    env={"HOME":str(HOME),"USER":os.environ.get("USER",""),"PATH":os.environ["PATH"],
         "TMPDIR":str(RUNTIME),"NEXT_TELEMETRY_DISABLED":"1","NEXT_PUBLIC_SUPABASE_URL":API,
         "SUPABASE_SERVICE_ROLE_KEY":key,"TITUS_CATALOG_PUBLISHABLE_KEY":key,
         "TITUS_LOCAL_FIXTURE_MODE":"true","TITUS_LOCAL_FIXTURE_STATE":str(RUNTIME/"radio-fictional-identities.json")}
    for flag in ("ATLAS_OAUTH","CANONICAL_COURSE_SOURCE","ACCOUNT_CONTEXT_SOURCE","RADIO_COLLECTION_SOURCE",
                 "RADIO_PUBLICATION_SOURCE","RADIO_PLAYBACK_SOURCE","RADIO_WRITTEN_SOURCE","RADIO_PUBLISHER_SOURCE",
                 "RADIO_OPERATOR_SOURCE","RADIO_RECIPIENT_SOURCE","RADIO_COMPLETED_INTAKE_SOURCE","RADIO_COMPLETED_INTAKE_WRITES"):
        env["TITUS_"+flag+"_ENABLED"]="true"
    print("\nSign in at http://localhost:3003/auth/start as University publisher.",flush=True)
    print("Then visit http://localhost:3003/radio/producer.",flush=True)
    print("Title: "+TITLE,flush=True)
    print("Choose files from: "+str(PACKAGE),flush=True)
    print("Keep offline. No production content.",flush=True)
    os.chdir(BROWSER)
    os.execve(str(BROWSER/"node_modules/.bin/next"),
              ["next","dev","--webpack","-H","localhost","-p","3003"],env)

def token(native,key,p):
    status,data=native.request(API,key,"/auth/v1/token?grant_type=password","POST",
                             body={"email":p["email"],"password":p["password"]})
    require(status==200,"Fictional GoTrue sign-in failed")
    signed=json.loads(data)
    require(signed.get("user",{}).get("id")==p["user"],"Wrong signed fictional Person")
    return signed["access_token"]

def rpc(native,key,bearer,name,args):
    status,data=native.request(API,key,"/rest/v1/rpc/"+name,"POST",bearer,body=args)
    require(status==200,"Signed "+name+" failed HTTP "+str(status)+"; "+native.diagnostic(data))
    return json.loads(data)

def verify(runtime,native,key,people):
    # Materialize ONLY the exact source-controlled verifier in the encrypted
    # local runtime. Import via a separate namespace from the original repo.
    import importlib.util
    hostroot=RUNTIME/"completed-intake-host-source"
    hostroot.mkdir(mode=0o700,exist_ok=True)
    (hostroot/"__init__.py").write_text("")
    (hostroot/"session_store.py").write_bytes(read_git(NOEL,NOEL_REF,"host/moonwell/session_store.py"))
    (hostroot/"completed_original_verifier.py").write_bytes(read_git(NOEL,NOEL_REF,VERIFIER,VERIFIER_SHA))
    sys.path.insert(0,str(RUNTIME))
    spec=importlib.util.spec_from_file_location("private_completed_host",hostroot/"__init__.py",
                    submodule_search_locations=[str(hostroot)])
    require(spec is not None and spec.loader is not None,"Private verifier package unavailable")
    mod=importlib.util.module_from_spec(spec);sys.modules[spec.name]=mod;spec.loader.exec_module(mod)
    from private_completed_host.completed_original_verifier import SignedCompletedIntakeStorage,CompletedOriginalVerifier
    from urllib.parse import quote
    owner=token(native,key,people["publisher-a"])
    actor=people["publisher-a"]["person"]
    rows=admin(runtime,"SELECT intake_id::text FROM titus.radio_completed_production_intakes_v1 WHERE actor_id="
        +native.literal(actor)+"::uuid AND title="+native.literal(TITLE)+" ORDER BY created_at;").splitlines()
    require(len(rows)==1 and str(uuid.UUID(rows[0]))==rows[0],"Prepare exactly one fictional intake with the displayed title")
    intake=rows[0]
    receipt=rpc(native,key,owner,"titus_radio_read_completed_intake_self_api_v1",{"p_intake_id":intake})
    expected={f["name"]:f for f in json.loads((PACKAGE/"fixture-ready.json").read_text())["files"]}
    slots=receipt["slots"]
    require(receipt["personId"]==actor and receipt["publicationApproved"] is False and
            len(slots)==len(expected) and {s["name"] for s in slots}==set(expected),
            "Intake does not contain the exact complete fictional package")
    for slot in slots:
        f=expected[slot["name"]]
        require(slot["stored"] is True and slot["sha256"]==f["sha256"] and slot["byteSize"]==f["byteSize"],
                "Complete the actual browser uploads first")
    storage=SignedCompletedIntakeStorage(API,key)
    proof=runtime.RuntimeProof(DB,False)
    class LocalCallback:
        def execute(self,claims,snap,digest,count,denial=False):
            params=[native.literal(snap["intakeId"])+"::uuid",native.literal(snap["slotId"])+"::uuid",
                    native.literal(snap["objectId"])+"::uuid",native.literal(snap["objectVersion"]),
                    native.literal(digest),str(count)+"::bigint"]
            statement=("BEGIN;\nSET LOCAL ROLE "+ROLE+";\n"
                "SELECT set_config('request.jwt.claims',"+native.literal(json.dumps(claims,separators=(",",":")))+",true) IS NOT NULL;\n"
                "SELECT set_config('request.jwt.claim.sub',"+native.literal(claims["sub"])+",true) IS NOT NULL;\n"
                "SELECT "+CALLBACK+"("+",".join(params)+")::text;\nCOMMIT;\n")
            result=proof.connect(statement)
            if denial:
                require(result.returncode!=0 and runtime.failure(result)[1] in ("42501","23514","23505"),
                        "Wrong readback was not denied at the restricted callback")
                return None
            require(result.returncode==0,"Restricted original verification callback failed: "+str(runtime.failure(result)))
            receipts=[json.loads(line) for line in result.stdout.splitlines() if line.startswith("{")]
            require(len(receipts)==1,"Expected one native verification receipt")
            return receipts[0]
        def verify_original(self,claims,snap,digest,count):
            return self.execute(claims,snap,digest,count)
    callback=LocalCallback()
    verified=[]
    with proof.credential():
        first=storage.snapshot(owner,intake,slots[0]["slotId"])
        wrong="0"*64 if first["sha256"]!="0"*64 else "1"*64
        callback.execute(storage.claims(owner),first,wrong,first["byteSize"],denial=True)
        print("Incorrect original digest denied by actual restricted callback.",flush=True)
        verifier=CompletedOriginalVerifier(storage,callback)
        for slot in slots:
            value=verifier.verify_slot(owner,intake,slot["slotId"])
            verified.append(value)
            print("Independent original byte/version verification: PASS ("+slot["role"]+")",flush=True)
        require(verifier.verify_slot(owner,intake,slots[0]["slotId"])==verified[0],
                "Exact verification replay changed the receipt")
    print("Temporary callback credential removed; exact verification replay: PASS",flush=True)
    status=rpc(native,key,owner,"titus_radio_completed_intake_verified_self_api_v1",{"p_intake_id":intake})
    require(status["allFilesVerified"] is True and status["publicationApproved"] is False and
            len(status["verifiedSlots"])==len(slots),"Current native custody status mismatch")
    for role in ("subscriber","outsider"):
        stranger=token(native,key,people[role])
        for name,args in (
            ("titus_radio_read_completed_intake_self_api_v1",{"p_intake_id":intake}),
            ("titus_radio_completed_intake_verified_self_api_v1",{"p_intake_id":intake}),
            ("titus_radio_completed_intake_slot_self_api_v1",{"p_intake_id":intake,"p_slot_id":slots[0]["slotId"]})):
            code,_=native.request(API,key,"/rest/v1/rpc/"+name,"POST",stranger,body=args)
            require(code in (400,401,403,404),"Foreign signed intake RPC unexpectedly succeeded")
        for slot in slots:
            snap=storage.snapshot(owner,intake,slot["slotId"])
            url="/storage/v1/object/authenticated/"+BUCKET+"/"+quote(snap["path"],safe="/")
            code,_=native.request(API,key,url,token=stranger,headers={"Range":"bytes=0-255"})
            require(code in (400,401,403,404),"Foreign signed original read unexpectedly succeeded")
        print(role.capitalize()+" private intake and all original objects denied: PASS",flush=True)
    print("=== FICTIONAL COMPLETED-PRODUCTION ORIGINAL CUSTODY: PASS ===",flush=True)
    print("Refresh custody verification in the producer browser. Nothing admitted or published.",flush=True)

def main():
    ap=argparse.ArgumentParser()
    ap.add_argument("operation",choices=["prepare","resume-browser","verify"])
    ap.add_argument("--private-offline",action="store_true",required=True)
    args=ap.parse_args()
    os.umask(0o077)
    verify_context()
    runtime,native=load_helpers()
    people=fixture_people()
    key=current_key(start=args.operation=="prepare")
    if args.operation=="prepare":
        install(runtime);create_package();prepare_browser();launch(key)
    elif args.operation=="resume-browser":
        require(BROWSER.is_dir(),"Private browser copy missing")
        launch(key)
    else:
        verify(runtime,native,key,people)

if __name__=="__main__":
    try:
        main()
    except RuntimeError as exc:
        print("STOP: "+str(exc),file=sys.stderr);sys.exit(1)
    except subprocess.CalledProcessError as exc:
        print("STOP: local command failed; exit "+str(exc.returncode)+". Do not share raw private diagnostics.",file=sys.stderr);sys.exit(1)
    except Exception as exc:
        print("STOP: "+type(exc).__name__+". Do not share raw private diagnostics.",file=sys.stderr);sys.exit(1)
