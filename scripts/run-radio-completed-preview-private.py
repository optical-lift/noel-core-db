#!/usr/bin/env python3
"""Continue the already verified private fictional intake into WEM and preview.

No real production, hosted credentials, schema reacquisition, database reset,
rights grant, admission or publication. Fetch source before mounting the
private volume. Run only on the offline Mac with the retained local runtime.
"""
import argparse
import json
import os
from pathlib import Path
import subprocess
import sys
import time
import types
import uuid
from urllib.parse import quote

WORK=Path.home()/"Development/TitusRadio"
NOEL=WORK/"noel-radio"
TITUS=WORK/"titus"
OLD_REF="efa0e3636e87bf3e5215632bd8182c1fade85bdd"
# Historical exact component exercised by the owner; never relabel a retained installation.
# The later lineage-hardened candidate requires its own installation/witness.
BIND_REF="f7dacac747a27c417e49afe15c479aee01637a0d"
BIND_BLOB="1176bea1bbb299e437378a3acf79a3285ebd3cef"
TITUS_REF="b25668cd94ab890b1a55847800f3906d0bdb6ea8"
BIND_PATH="candidates/radio_publication_circulation_v1/radio_completed_production_binding_candidate.sql"

def require(cond,label):
    if not cond:raise RuntimeError(label)

def git(repo,ref,path):
    return subprocess.run(["git","-C",str(repo),"show",ref+":"+path],capture_output=True,check=True).stdout

def prior_runner():
    source=git(NOEL,OLD_REF,"scripts/run-radio-completed-intake-private.py")
    module=types.ModuleType("completed_private_fixture")
    module.__file__=str(WORK/"run-completed-intake.py")
    sys.modules[module.__name__]=module
    exec(compile(source,module.__file__,"exec"),module.__dict__)
    return module

def install(old,runtime):
    sql=git(NOEL,BIND_REF,BIND_PATH)
    blob=subprocess.run(["git","hash-object","--stdin"],input=sql,capture_output=True,check=True).stdout.decode().strip()
    require(blob==BIND_BLOB,"Pinned binding component differs")
    marker=old.RUNTIME/"completed-preview-binding-source.json"
    present=old.admin(runtime,"SELECT (to_regclass('titus.radio_completed_production_bindings_v1') IS NOT NULL)::text;")
    if present=="true":
        require(marker.is_file() and json.loads(marker.read_text())=={"bindingBlob":BIND_BLOB},
                "Existing completed binding installation source unknown")
    else:
        require(present=="false" and not marker.exists(),"Unexpected partial binding installation")
        old.admin(runtime,"BEGIN;\n"+sql.decode()+"\nCOMMIT;")
        marker.write_text(json.dumps({"bindingBlob":BIND_BLOB}))
    old.admin(runtime,"NOTIFY pgrst, 'reload schema';")
    time.sleep(1)
    print("Exact completed-production binding and preview component installed.",flush=True)

def find_verified_intake(old,runtime,native,key,people):
    actor=people["publisher-a"]["person"]
    token=old.token(native,key,people["publisher-a"])
    ids=old.admin(runtime,"SELECT intake_id::text FROM titus.radio_completed_production_intakes_v1 WHERE actor_id="
        +native.literal(actor)+"::uuid AND title="+native.literal(old.TITLE)+";").splitlines()
    require(len(ids)==1 and str(uuid.UUID(ids[0]))==ids[0],"Exact previously verified fictional intake missing")
    intake=ids[0]
    receipt=old.rpc(native,key,token,"titus_radio_read_completed_intake_self_api_v1",{"p_intake_id":intake})
    status=old.rpc(native,key,token,"titus_radio_completed_intake_verified_self_api_v1",{"p_intake_id":intake})
    expected={f["name"]:f for f in json.loads((old.PACKAGE/"fixture-ready.json").read_text())["files"]}
    require(receipt["personId"]==actor and receipt["publicationApproved"] is False and len(expected)==13
            and len(receipt["slots"])==13 and len(status["verifiedSlots"])==13
            and status["allFilesVerified"] is True and status["publicationApproved"] is False
            and {s["name"] for s in receipt["slots"]}==set(expected),"Retained verified fictional package differs")
    for s in receipt["slots"]:
        f=expected[s["name"]]
        require(s["stored"] is True and s["sha256"]==f["sha256"] and s["byteSize"]==f["byteSize"]
                and old.sha(old.PACKAGE/s["name"])==s["sha256"],"Fictional original differs")
    print("All 13 earlier verified native asset receipts retained; no reupload.",flush=True)
    return intake,receipt,token

def fictional_wem(old,runtime,native,intake):
    # Fixture formation only. This is not a production WNPH creation API or
    # evidence of rights. The exact fictional intake determines stable keys.
    ids={kind:str(uuid.uuid5(uuid.UUID(intake),"completed-fictional-wem-v1:"+kind))
         for kind in ("work","expression","manifestation","bind-request")}
    lit=native.literal
    key="fictional-completed-radio:"+intake
    work,expression,edition=[lit(ids[k])+"::uuid" for k in ("work","expression","manifestation")]
    relationship=lit(str(uuid.uuid5(uuid.UUID(intake),"completed-fictional-wem-v1:relationship")))+"::uuid"
    sql=f"""
BEGIN;
INSERT INTO wnph.historical_works(id,canonical_key,canonical_label,work_type,language_code,status,notes)
 VALUES({work},{lit(key+":work")},{lit(old.TITLE)},'audio_drama','en','established','Disposable fictional completed-production witness only')
 ON CONFLICT(id) DO NOTHING;
INSERT INTO wnph.expressions(id,canonical_key,work_id,expression_type,language_code,status,summary)
 VALUES({expression},{lit(key+":expression")},{work},'audio_drama','en','established','Fictional externally completed audio expression')
 ON CONFLICT(id) DO NOTHING;
INSERT INTO wnph.manifestations(id,canonical_key,publisher_name,publication_statement,extent_statement,format_statement,status,notes)
 VALUES({edition},{lit(key+":edition")},'Fictional University Radio','Private fictional edition, not published',
  '43 sections and 6 classes','M4B, MP3, PNG and PDF','established','Fixture only')
 ON CONFLICT(id) DO NOTHING;
INSERT INTO wnph.expression_manifestations(id,expression_id,manifestation_id,relationship_type,status)
 SELECT {relationship},{expression},{edition},'embodied_in','established'
 WHERE NOT EXISTS (
   SELECT 1 FROM wnph.expression_manifestations x
   WHERE x.expression_id={expression}
     AND x.manifestation_id={edition}
 )
 ON CONFLICT(id) DO NOTHING;
DO $fixture$
BEGIN
 IF NOT EXISTS(SELECT 1 FROM wnph.historical_works w JOIN wnph.expressions e ON e.work_id=w.id
  JOIN wnph.expression_manifestations em ON em.expression_id=e.id JOIN wnph.manifestations m ON m.id=em.manifestation_id
  WHERE w.id={work} AND w.canonical_key={lit(key+":work")} AND w.canonical_label={lit(old.TITLE)}
   AND e.id={expression} AND e.canonical_key={lit(key+":expression")}
   AND em.id={relationship}
   AND em.relationship_type='embodied_in'
   AND em.status='established'
   AND em.supersedes_relationship_id IS NULL
   AND NOT EXISTS (
     SELECT 1 FROM wnph.expression_manifestations c
     WHERE c.supersedes_relationship_id=em.id
   )
   AND (
     SELECT count(*)
     FROM wnph.expression_manifestations x
     WHERE x.expression_id={expression}
       AND x.manifestation_id={edition}
   )=1
   AND m.id={edition} AND m.canonical_key={lit(key+":edition")})
 THEN RAISE EXCEPTION 'fictional identity fixture conflict'; END IF;
END $fixture$;
COMMIT;
"""
    old.admin(runtime,sql)
    return ids

def bind_and_check(old,runtime,native,key,people,intake,receipt,owner):
    ids=fictional_wem(old,runtime,native,intake)
    name="titus_radio_bind_completed_production_self_api_v1"
    args={"p_intake_id":intake,"p_work_id":ids["work"],"p_expression_id":ids["expression"],
          "p_manifestation_id":ids["manifestation"],"p_request_id":ids["bind-request"]}
    def denied(token,rpc,args):
        status,data=native.request(old.API,key,"/rest/v1/rpc/"+rpc,"POST",token,body=args)
        require(status in (400,401,403,404,409),"Unauthorized or conflicting "+rpc+" was not denied")
    denied(owner,name,{**args,"p_expression_id":str(uuid.uuid4())})
    bound=old.rpc(native,key,owner,name,args)
    require(bound["contractVersion"]=="titus_completed_production_binding_v1" and bound["producerId"]==receipt["producerId"]
        and bound["workId"]==ids["work"] and bound["expressionId"]==ids["expression"]
        and bound["editionId"]==ids["manifestation"] and bound["publicationApproved"] is False,
        "Native completed package binding receipt differs")
    require(old.rpc(native,key,owner,name,args)==bound,"Exact binding replay differs")
    print("Signed exact WEM correspondence and conflicting identity denial: PASS",flush=True)
    preview="titus_radio_completed_preview_asset_self_api_v1"
    roles={"continuous_audio","class_audio","cover_art","companion_pdf","publication_metadata"}
    count=0
    for role in ("subscriber","outsider"):
        stranger=old.token(native,key,people[role])
        denied(stranger,name,args)
        for slot in receipt["slots"]:
            slot_args={"p_intake_id":intake,"p_slot_id":slot["slotId"]}
            denied(stranger,preview,slot_args)
        print(role.capitalize()+" completed-package binding and all preview permits denied: PASS",flush=True)
    for slot in receipt["slots"]:
        slot_args={"p_intake_id":intake,"p_slot_id":slot["slotId"]}
        if slot["role"] not in roles:
            denied(owner,preview,slot_args)
            continue
        permit=old.rpc(native,key,owner,preview,slot_args)
        require(permit["role"]==slot["role"] and permit["sha256"]==slot["sha256"]
            and permit["byteSize"]==slot["byteSize"] and permit["publicationApproved"] is False
            and permit["path"]==receipt["workspaceId"]+"/completed-intake/"+intake+"/"+slot["slotId"],
            "Current private preview permit differs")
        end=min(255,slot["byteSize"]-1)
        url="/storage/v1/object/authenticated/"+permit["bucket"]+"/"+quote(permit["path"],safe="/")
        status,data=native.request(old.API,key,url,token=owner,headers={"Range":f"bytes=0-{end}"})
        with (old.PACKAGE/slot["name"]).open("rb") as f:expected=f.read(end+1)
        require(status==206 and data==expected,"Actual private preview byte range differs")
        count+=1
    require(count==10,"Unexpected preview role count")
    old.write_json(old.RUNTIME/"completed-fictional-binding-receipt.json",bound)
    print("Ten permitted original preview assets and restricted evidence roles: PASS",flush=True)
    print("No distribution right or publication receipt created.",flush=True)

def browser(old,key):
    # A fresh disposable application checkout. The previous fixture and
    # browser checkpoint remain untouched; same localhost origin preserves
    # the already saved intake reference.
    old.PRIOR_BROWSER=old.RUNTIME/"titus-completed-intake-browser"
    old.BROWSER=old.RUNTIME/"titus-completed-preview-browser"
    old.TITUS_REF=TITUS_REF
    marker=old.RUNTIME/"completed-preview-browser-source.txt"
    if old.BROWSER.exists():
        require(marker.is_file() and marker.read_text().strip()==TITUS_REF,"Existing preview browser source differs")
    else:
        old.prepare_browser()
        marker.write_text(TITUS_REF+"\n")
    print("Open http://localhost:3003/radio/producer",flush=True)
    print("Select Resume saved intake, Refresh custody verification, then Open private preview.",flush=True)
    old.launch(key)

def main():
    ap=argparse.ArgumentParser()
    ap.add_argument("--private-offline",action="store_true",required=True)
    ap.add_argument("--already-running",action="store_true")
    args=ap.parse_args()
    os.umask(0o077)
    old=prior_runner()
    old.verify_context()
    runtime,native=old.load_helpers()
    people=old.fixture_people()
    key=old.current_key(start=not args.already_running)
    intake,receipt,owner=find_verified_intake(old,runtime,native,key,people)
    install(old,runtime)
    bind_and_check(old,runtime,native,key,people,intake,receipt,owner)
    browser(old,key)

if __name__=="__main__":
    try:main()
    except RuntimeError as exc:
        print("STOP: "+str(exc),file=sys.stderr);sys.exit(1)
    except subprocess.CalledProcessError as exc:
        print("STOP: local command failed; exit "+str(exc.returncode)+". Do not share raw private diagnostics.",file=sys.stderr);sys.exit(1)
    except Exception as exc:
        print("STOP: "+type(exc).__name__+". Do not share raw private diagnostics.",file=sys.stderr);sys.exit(1)
