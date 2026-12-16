#!/usr/bin/env python3
"""PERSON-FIRST integrated witness; derived from the accepted signed intake witness (blob 8b284d70777faa707f8d47f0932cf53bbc6b760e); fictional completed circulation only.

Requires a disposable PG17 clone with installed Radio and this exact held
intake candidate, the existing signed foundation packet, and local Supabase
at 127.0.0.1:55321 (the recovered host verifier's reviewed local origin).
Preserves the intake assertions and adds signed publication, subscriber delivery and revocation.
Not browser/TUS, offline authorization, or live publication.
"""
import argparse
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import time
import uuid

ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT))
from host.moonwell.completed_original_verifier import SignedCompletedIntakeStorage, CompletedOriginalVerifier

def load(name,path):
    spec=importlib.util.spec_from_file_location(name,path)
    module=importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module

foundation=load("foundation",ROOT/"scripts/prepare-radio-signed-fixture-foundation.py")
probe=foundation.probe
require=probe.require
BUCKET="transcript-core-completed-productions"
NATIVE="candidates/shared-listening-delivery-artifact-v1"
PINS={
 "verify_generated_listening_storage_signed.py":"e7d3f38887ea1419940bf371f1dbb8aea7b16455",
 "verify_private_callback_executor_signed.py":"2431a312b1002bc05241bafad1c81da002dfa7df",
 "verify_private_callback_runtime_signed.py":"944c6d2bef403abf899f92ce3fa8343bb3860c11",
}
CANDIDATE="dc4e30e80b3ff1868f3aa9d47a30cc4c39f8bb70"
VERIFY="transcript_core_callback_v1.private_verify_completed_intake_asset_v1"
STRUCTURE="transcript_core_callback_v1.private_verify_completed_media_structure_v1"
def blob(path):
    body=path.read_bytes()
    return hashlib.sha1(b"blob "+str(len(body)).encode()+bytes([0])+body).hexdigest()
def recover_signed_upload(send, current_slot, verify_stored, pause):
    """Only recover an ambiguous gateway timeout, never a denied write.

    Signed exact-slot readback is mandatory before resending, and a stored
    object must pass independent byte/version readback. Do not turn a failed
    read into permission to resend. Three total attempts, all no-upsert.
    """
    for attempt in range(3):
        result=send()
        status,_=result
        if 200<=status<300:
            return
        if status!=504:
            raise AssertionError("signed original upload: local HTTP "+str(status))
        print("Transient gateway timeout; reconciling exact signed upload slot",flush=True)
        pause(2**attempt)
        slot=current_slot()
        if slot["stored"] is True:
            verify_stored()
            return
        require(slot["stored"] is False,"explicit empty signed slot required")
        if attempt==2:
            raise AssertionError("signed upload gateway timeout persisted after three attempts")

def require_signed_read_denial(send, diagnostic, pause):
    """A read is idempotent, but a server error is never an access denial.

    Retry the identical signed GET after bounded service errors. Accept only
    the established explicit HTTP denial statuses; immediately fail on any
    successful read or unexpected response. Emit only sanitized diagnostics.
    """
    for attempt in range(3):
        status,body=send()
        if status in (400,401,403,404):
            return status
        if status not in (500,502,503,504):
            raise AssertionError("listener private original: unexpected HTTP "+str(status))
        print("Listener private read: HTTP "+str(status)+"; "+diagnostic(body),flush=True)
        if attempt==2:
            raise AssertionError("listener private original: service error persisted; denial not established")
        pause(2**attempt)

def make_package(directory):
    # Short fictional production with the actual 43-section/six-class shape.
    from struct import pack
    import zlib
    duration=24
    title="Fictional Radio audio-first"
    chapters=[dict(ordinal=i+1,title=f"Fictional section {i+1}",
        startMs=duration*1000*i//43,endMs=duration*1000*(i+1)//43) for i in range(43)]
    metadata_file=directory/"chapters.ffmeta"
    metadata_file.write_text(";FFMETADATA1\n"+"\n".join(
        "[CHAPTER]\nTIMEBASE=1/1000\nSTART={startMs}\nEND={endMs}\ntitle={title}".format(**c) for c in chapters)+"\n")
    def ffmpeg(args):
        subprocess.run(["ffmpeg","-nostdin","-v","error","-y",*map(str,args)],check=True,capture_output=True,timeout=90)
    audio=directory/"continuous.m4b"
    ffmpeg(["-f","lavfi","-i","sine=frequency=440:sample_rate=44100",
        "-f","ffmetadata","-i",metadata_file,"-map","0:a","-map_metadata","1","-map_chapters","1",
        "-t",duration,"-c:a","aac","-b:a","96k","-f","mp4",audio])
    metadata_file.unlink()
    classes=[]
    for n in range(6):
        path=directory/f"class-{n+1:02d}.mp3"
        ffmpeg(["-ss",n*4,"-i",audio,"-t",4,"-map","0:a","-c:a","libmp3lame","-b:a","128k",path])
        classes.append(dict(ordinal=n+1,title=f"Fictional class {n+1}",file=path.name,startMs=n*4000,endMs=(n+1)*4000))
    def png_chunk(tag,data):
        return pack(">I",len(data))+tag+data+pack(">I",zlib.crc32(tag+data)&0xffffffff)
    (directory/"cover.png").write_bytes(b"\x89PNG\r\n\x1a\n"+png_chunk(b"IHDR",pack(">2I5B",32,32,8,2,0,0,0))
        +png_chunk(b"IDAT",zlib.compress((b"\x00"+bytes([38,72,61])*32)*32))+png_chunk(b"IEND",b""))
    media=load("radio_native_media",ROOT/"scripts/prepare-radio-native-artifact-fixture.py")
    (directory/"companion.pdf").write_bytes(media.make_pdf())
    def write(name,obj):
        (directory/name).write_text(json.dumps(obj))
    write("publication-metadata.json",dict(title=title,durationSeconds=duration,continuousAudio=audio.name,classes=classes,
        chapters=chapters,cover="cover.png",companion="companion.pdf",producer="Fictional Radio institution 1",fictional=True))
    def descriptor(name,role,mime,ordinal=1):
        raw=(directory/name).read_bytes()
        return dict(name=name,role=role,mimeType=mime,ordinal=ordinal,byteSize=len(raw),sha256=hashlib.sha256(raw).hexdigest())
    files=[descriptor(audio.name,"continuous_audio","audio/mp4")]
    files.extend(descriptor(c["file"],"class_audio","audio/mpeg",c["ordinal"]) for c in classes)
    files.extend([descriptor("cover.png","cover_art","image/png"),descriptor("companion.pdf","companion_pdf","application/pdf"),
        descriptor("publication-metadata.json","publication_metadata","application/json")])
    write("mastering-manifest.json",dict(fictional=True,originals=files))
    files.append(descriptor("mastering-manifest.json","mastering_manifest","application/json"))
    write("release-verification.json",dict(fictional=True,publicationApproved=False))
    files.append(descriptor("release-verification.json","release_receipt","application/json"))
    (directory/"approval-status.md").write_text("Fictional validation only; no real publication authorization.\n")
    files.append(descriptor("approval-status.md","approval_status","text/markdown"))
    return title,files

def main():
    p=argparse.ArgumentParser()
    p.add_argument("--db-url",required=True)
    p.add_argument("--foundation",type=Path,required=True)
    p.add_argument("--worker-source-root",type=Path,required=True)
    p.add_argument("--output",type=Path,required=True)
    a=p.parse_args()
    require(not any(os.getenv(k) for k in probe.HOSTED),"hosted credentials forbidden")
    require(re.fullmatch(r"postgresql://postgres:postgres@127[.]0[.]0[.]1:[0-9]+/postgres",a.db_url),"local database required")
    require(blob(ROOT/"candidates/radio_completed_intake_v1/candidate.sql")==CANDIDATE,"exact completed intake source required")
    require(blob(ROOT/"candidates/radio_completed_publication_v1/candidate.sql")=="a45d80771e06f31152fc2f6f910c92442962bd14","exact completed publication candidate required")
    root=a.worker_source_root.resolve()
    for name,pin in PINS.items():
        require(blob(root/NATIVE/name)==pin,"native witness pin mismatch")
    sys.path.insert(0,str(root/NATIVE))
    import verify_private_callback_runtime_signed as runtime
    native=runtime.native
    sql=lambda q:foundation.local_sql(a.db_url,q)
    require(sql("select current_setting('server_version_num')::int/10000")=="17","PG17 required")
    require(sql("select count(*) from auth.users")=="4","four fictional users required")
    require(sql("select count(*) from titus.radio_completed_production_intakes_v1")=="0","fresh completed intake required")
    packet=json.loads(a.foundation.read_text())
    require(packet["contract"]=="fictional_radio_fixture_foundation_v1" and set(packet["actors"])==set(probe.ROLES),"exact foundation required")
    for actor in packet["actors"].values():
        for field in ("personId","authUserId"):actor[field]=probe.fixture_uuid(actor[field])
    owner=packet["actors"]["publisher-a"]["personId"]
    ledger=None  # explicit personal source; fixture institutional standing is not used
    auth=load("local_auth",ROOT/"scripts/validate-atlas-c1-signed-http.py")
    api,key=auth.local_status()
    require(api=="http://127.0.0.1:55321","exact reviewed local host verifier origin required")
    http=probe.LocalHTTP(api,key)
    storage=SignedCompletedIntakeStorage(api,key)
    tokens={}
    for role,actor in packet["actors"].items():
        status,raw=http.call("/auth/v1/token?grant_type=password",{"email":"atlas-c1-radio-"+role+"@example.invalid","password":auth.PASSWORD})
        require(status==200,"fixture sign-in failed")
        token=json.loads(raw)["access_token"]
        claims=storage.claims(token)
        require(claims["sub"]==actor["authUserId"],"signed actor mismatch")
        tokens[role]=token
    def rpc(role,name,body,state=None):
        status,raw=http.call("/rest/v1/rpc/titus_radio_"+name,body,tokens[role])
        value=json.loads(raw)
        if state:
            require(status>=400 and value.get("code")==state,"expected "+name+" denial "+state)
            return
        require(status==200 and isinstance(value,dict),"signed "+name+" failed: "+str(status)+"/"+str(value.get("code")))
        return value
    def signed(role,name,params=None,state=None):
        status,raw=http.call("/rest/v1/rpc/"+name,params or {},tokens[role])
        value=json.loads(raw)
        if state:
            require(status>=400 and value.get("code")==state,"expected "+name+" denial "+state)
            return
        require(status==200 and isinstance(value,dict),"signed "+name+" failed: "+str(status)+"/"+str(value.get("code")))
        return value
    for role in ("publisher-a","publisher-b","listener"):
        account=signed(role,"titus_establish_personal_account_self_api_v1")
        require(account["personId"]==packet["actors"][role]["personId"] and account["established"] is True,"exact personal account")
        require(signed(role,"titus_establish_personal_account_self_api_v1")["alreadyExists"] is True,"account replay")
    access=signed("publisher-a","titus_authoring_access_self_api_v1")
    require(access["canUseTitus"] is True,"personal authoring without pilot")
    course=signed("publisher-a","shared_teaching_course_create_self_api_v1",{"p_request_id":probe.uid(),"p_title":"Fictional original Course"})
    course_id=probe.exact_uuid(course["courseId"])
    university=signed("publisher-a","titus_establish_university_self_api_v1",{"p_title":"Fictional University","p_request_id":probe.uid()})
    place=probe.exact_uuid(university["placeId"])
    association={"p_place_id":place,"p_course_id":course_id}
    signed("publisher-b","titus_associate_original_course_self_api_v1",association,"42501")
    signed("publisher-a","titus_associate_original_course_self_api_v1",association)
    station=signed("publisher-a","titus_establish_place_radio_self_api_v1",{"p_place_id":place})["stationId"]
    program=signed("publisher-a","titus_radio_establish_personal_program_self_api_v1",{"p_station_id":station,"p_title":"Fictional Podcast","p_request_id":probe.uid()})["programId"]
    invite=signed("publisher-a","shared_teaching_private_study_invite_self_api_v1",{"p_course_id":course_id,"p_learner_person_entity_id":packet["actors"]["listener"]["personId"],"p_request_id":probe.uid(),"p_expires_at":None})["invitationId"]
    signed("listener","shared_teaching_private_study_respond_self_api_v1",{"p_invitation_id":invite,"p_request_id":probe.uid(),"p_decision":"accept"})
    proof=runtime.RuntimeProof(a.db_url,False)
    lit=native.literal
    class Callback:
        def invoke(self,claims,fn,args,state=None):
            require(fn in (VERIFY,STRUCTURE),"fixed completed verification callback required")
            command=("BEGIN;\n"+runtime.IDENTITY+"\nSET LOCAL ROLE "+runtime.ROLE+";\n"+runtime.IDENTITY+"\n"
                +"SELECT set_config('request.jwt.claims',"+lit(json.dumps(claims,separators=(",",":")))+",true) IS NOT NULL;\n"
                +"SELECT set_config('request.jwt.claim.sub',"+lit(claims["sub"])+",true) IS NOT NULL;\n"
                +"SELECT "+fn+"("+",".join(args)+")::text;\nCOMMIT;\n"+runtime.CLEAN)
            result=proof.connect(command)
            lines=runtime.lines(result)
            require(lines[:4]==[runtime.BEFORE,runtime.DURING,"t","t"],"restricted callback identity/claims boundary")
            if state:
                require(result.returncode!=0 and lines==[runtime.BEFORE,runtime.DURING,"t","t"] and runtime.failure(result)==(7,state),
                    "expected restricted callback denial "+state)
                return
            require(result.returncode==0 and len(lines)==6 and lines[-1]==runtime.BEFORE+"/clean","restricted callback failed "+str(runtime.failure(result)))
            receipt=json.loads(lines[4])
            require(receipt["publicationApproved"] is False,"verification cannot publish")
            return receipt
        def verify_original(self,claims,snap,digest,count,state=None):
            return self.invoke(claims,VERIFY,[lit(snap["intakeId"])+"::uuid",lit(snap["slotId"])+"::uuid",
                lit(snap["objectId"])+"::uuid",lit(snap["objectVersion"]),lit(digest),str(count)+"::bigint"],state)
    callback=Callback()
    with tempfile.TemporaryDirectory(prefix="fictional-radio-completed-") as tmp, proof.credential():
        proof.boundaries()
        directory=Path(tmp)
        title,manifest=make_package(directory)
        prepare={"p_ledger_id":ledger,"p_request_id":probe.uid(),"p_title":title,"p_manifest":manifest}
        rpc("outsider","prepare_completed_intake_self_api_v1",prepare,"42501")
        receipt=rpc("publisher-a","prepare_completed_intake_self_api_v1",prepare)
        require(receipt["personId"]==owner and receipt["producerId"]==owner and receipt["ledgerId"] is None and receipt["publicationApproved"] is False
            and len(receipt["slots"])==13,"exact private intake receipt required")
        require(rpc("publisher-a","prepare_completed_intake_self_api_v1",prepare)==receipt,"intake replay differs")
        rpc("publisher-a","prepare_completed_intake_self_api_v1",{**prepare,"p_title":"Different fictional title"},"23505")
        intake=probe.exact_uuid(receipt["intakeId"])
        req={"p_intake_id":intake}
        for role in ("publisher-b","listener","outsider"):
            rpc(role,"read_completed_intake_self_api_v1",req,"42501")
        verifier=CompletedOriginalVerifier(storage,callback)
        for slot in receipt["slots"]:
            slotreq={**req,"p_slot_id":slot["slotId"]}
            permit=rpc("publisher-a","completed_intake_slot_self_api_v1",slotreq)
            require(permit["stored"] is False and permit["bucket"]==BUCKET and permit["sha256"]==slot["sha256"],"exact upload slot required")
            path="/storage/v1/object/"+BUCKET+"/"+native.urllib.parse.quote(permit["path"],safe="/")
            data=(directory/slot["name"]).read_bytes()
            native.denied(native.request(api,key,path,"POST",tokens["outsider"],data,slot["mimeType"],{"x-upsert":"false"}),"outsider upload")
            print("Signed upload: "+slot["role"]+" ordinal="+str(slot["ordinal"])+" bytes="+str(slot["byteSize"]),flush=True)
            def current_slot():
                current=rpc("publisher-a","completed_intake_slot_self_api_v1",slotreq)
                require(all(current[k]==permit[k] for k in ("intakeId","slotId","bucket","path","sha256","byteSize","mimeType")),
                    "reconciled upload slot identity differs")
                return current
            def verify_stored():
                before=storage.snapshot(tokens["publisher-a"],intake,slot["slotId"])
                digest,count=storage.readback(tokens["publisher-a"],before)
                require((digest,count)==(slot["sha256"],slot["byteSize"]) and
                    storage.snapshot(tokens["publisher-a"],intake,slot["slotId"])==before,
                    "ambiguous upload exact byte/version readback differs")
            recover_signed_upload(
                lambda:native.request(api,key,path,"POST",tokens["publisher-a"],data,slot["mimeType"],{"x-upsert":"false"}),
                current_slot,verify_stored,time.sleep)
            native.denied(native.request(api,key,path,"POST",tokens["publisher-a"],data,slot["mimeType"],{"x-upsert":"true"}),"overwrite original")
            read_path=path.replace("/object/","/object/authenticated/",1)
            # Independent signed policy predicate, plus actual denied Storage
            # read. Neither a false predicate alone nor a 5xx proves HTTP denial.
            policy_args={"p_bucket":BUCKET,"p_path":permit["path"]}
            for role,expected in (("publisher-a",True),("listener",False)):
                code,raw=http.call("/rest/v1/rpc/titus_radio_completed_intake_storage_allowed_self_v1",
                    policy_args,tokens[role])
                require(code==200 and json.loads(raw) is expected,"signed private Storage policy mismatch")
            require_signed_read_denial(
                lambda:native.request(api,key,read_path,token=tokens["listener"]),
                native.diagnostic,time.sleep)
            print("PASS listener private original and signed exact Storage predicate",flush=True)
            snap=storage.snapshot(tokens["publisher-a"],intake,slot["slotId"])
            callback.verify_original(storage.claims(tokens["publisher-a"]),snap,"0"*64,slot["byteSize"],"23514")
            callback.verify_original(storage.claims(tokens["outsider"]),snap,slot["sha256"],slot["byteSize"],"42501")
            first=verifier.verify_slot(tokens["publisher-a"],intake,slot["slotId"])
            require(first==verifier.verify_slot(tokens["publisher-a"],intake,slot["slotId"]),"native receipt replay differs")
        status=rpc("publisher-a","completed_intake_verified_self_api_v1",req)
        require(status["allFilesVerified"] is True and len(status["verifiedSlots"])==13,"all originals independently verified")
        declaration={**req,"p_request_id":probe.uid(),"p_confirm_original":True}
        rpc("listener","declare_personal_original_self_api_v1",declaration,"42501")
        original=rpc("publisher-a","declare_personal_original_self_api_v1",declaration)
        replay=rpc("publisher-a","declare_personal_original_self_api_v1",declaration)
        require(original["bindingId"]==replay["bindingId"] and replay["alreadyExists"] is True and original["publicationApproved"] is False,"exact personal original replay")
        edition={"workId":original["workId"],"expressionId":original["expressionId"],"manifestationId":original["editionId"]}
        # No host media-structure certification is required by the ordinary
        # upload release. Verify the actual original bytes and private preview.
        preview_count=0
        for slot in receipt["slots"]:
            slotreq={**req,"p_slot_id":slot["slotId"]}
            rpc("listener","completed_preview_asset_self_api_v1",slotreq,"42501")
            if slot["role"] not in ("continuous_audio","class_audio","cover_art","companion_pdf","publication_metadata"):
                rpc("publisher-a","completed_preview_asset_self_api_v1",slotreq,"42501");continue
            preview=rpc("publisher-a","completed_preview_asset_self_api_v1",slotreq)
            require(preview["sha256"]==slot["sha256"] and preview["publicationApproved"] is False,"exact preview permit")
            path="/storage/v1/object/authenticated/"+BUCKET+"/"+native.urllib.parse.quote(preview["path"],safe="/")
            count=min(128,slot["byteSize"])
            code,body=http.call(path,token=tokens["publisher-a"],byte_range=f"bytes=0-{count-1}")
            require(code==206 and body==(directory/slot["name"]).read_bytes()[:count],"exact private preview range")
            preview_count+=1
        require(preview_count==10,"ten permitted preview assets required")
        require(sql("select (not exists(select 1 from titus.radio_publication_receipts_v1) and "
            "not exists(select 1 from titus.radio_verified_artifact_admissions_v1) and "
            "not exists(select 1 from titus.radio_distribution_rights_v1))")=="t","intake must not admit or publish")

        # The accepted intake path above remains unchanged. Only now admit and
        # circulate the exact fictional package using independently signed actors.
        for role in ("listener","outsider","publisher-b"):
            rpc(role,"admit_completed_production_self_api_v1",req,"42501")
        admitted=rpc("publisher-a","admit_completed_production_self_api_v1",req)
        require(admitted==rpc("publisher-a","admit_completed_production_self_api_v1",req)
                and admitted["publicationApproved"] is False
                and admitted["editionId"]==edition["manifestationId"],"exact private admission/replay")
        def cmd(role,name,params=None,state=None):
            return rpc(role,name+"_self_api_v1",params or {},state)
        def catalog(role):
            result=cmd(role,"catalog",{"p_program_id":None})
            require(result["personId"]==packet["actors"][role]["personId"],"catalog actor mismatch")
            require(all(set(row)=={"publicationId","programId","title","editionId","artifactRole","publishedAt"}
                for row in result["publications"]),"catalog private evidence leakage")
            return {row["publicationId"] for row in result["publications"]}
        def rights(operation,predecessor=None):
            params={**req,"p_operation":operation,"p_request_id":probe.uid(),
                    "p_revocation_reason":"Fictional revocation" if operation=="revoke" else None}
            cmd("outsider","personal_right",params,"42501")
            first=cmd("publisher-a","personal_right",params)
            replay=cmd("publisher-a","personal_right",params)
            require(first["rightId"]==replay["rightId"] and replay["alreadyExists"] is True,"rights replay")
            return first["rightId"]
        right=rights("admit")
        fields=dict(p_ledger_id=ledger,p_program_id=program,p_work_id=edition["workId"],
            p_expression_id=edition["expressionId"],p_manifestation_id=edition["manifestationId"],
            p_artifact_admission_id=admitted["admissionId"],p_right_id=right)
        cmd("publisher-a","publish_edition",{**fields,"p_request_id":probe.uid()},"42501")
        cmd("publisher-b","stage_edition",{**fields,"p_request_id":probe.uid()},"42501")
        staged=cmd("publisher-a","stage_edition",{**fields,"p_request_id":probe.uid()})
        require(staged["published"] is False and not catalog("listener"),"staging must remain private")
        cmd("outsider","publish_edition",{**fields,"p_request_id":probe.uid()},"42501")
        publication_request={**fields,"p_request_id":probe.uid()}
        published=cmd("publisher-a","publish_edition",publication_request)
        pid=published["publicationId"]
        replay=cmd("publisher-a","publish_edition",publication_request)
        require(published["published"] is True and replay["publicationId"]==pid
            and replay["alreadyPublished"] is True,"explicit publication replay")
        pubreq={"p_publication_id":pid}
        def denied(role):
            require(pid not in catalog(role),"unauthorized catalog visibility")
            for name in ("authorize_playback","authorize_written_read","completed_publication_members"):
                cmd(role,name,pubreq,"42501")
        denied("listener");denied("outsider");denied("publisher-b")
        def subscribe(program_id):
            offer=cmd("publisher-a","offer_subscription",dict(p_ledger_id=ledger,p_station_id=station,
                p_program_id=program_id,p_recipient_id=packet["actors"]["listener"]["personId"],
                p_membership_id=None,p_request_id=probe.uid()))["offerId"]
            cmd("outsider","accept_subscription",dict(p_offer_id=offer,p_request_id=probe.uid()),"42501")
            return offer
        def accept(offer):
            return cmd("listener","accept_subscription",dict(p_offer_id=offer,p_request_id=probe.uid()))["subscriptionId"]
        offer=subscribe(program)
        denied("listener")
        sub=accept(offer)
        require(catalog("listener")=={pid},"accepted subscriber catalog")
        collection=signed("listener","titus_place_collection_self_api_v1")
        require(len(collection["places"])==1,"one shared originating Place")
        cover=collection["places"][0]
        require(cover["placeId"]==place and cover["owned"] is False
            and [x["courseId"] for x in cover["courses"]]==[course_id]
            and [x["programId"] for x in cover["programs"]]==[program],"independently accepted teaching and listening on one cover")
        other=signed("publisher-b","titus_place_collection_self_api_v1")
        require(all(x["placeId"]!=place for x in other["places"]),"foreign Place must not leak")
        allowed={"continuous_audio","class_audio","cover_art","companion_pdf","publication_metadata"}
        expected={s["slotId"]:s for s in receipt["slots"] if s["role"] in allowed}
        members=cmd("listener","completed_publication_members",pubreq)["members"]
        require(len(members)==10 and {m["slotId"] for m in members}==set(expected),"exact presentation membership")
        def check_storage(role,path,allowed_read,slot):
            code,raw=http.call("/rest/v1/rpc/titus_radio_completed_publication_storage_read_self_v1",
                {"p_bucket":BUCKET,"p_path":path},tokens[role])
            require(code==200 and json.loads(raw) is allowed_read,"signed circulation policy predicate")
            url="/storage/v1/object/authenticated/"+BUCKET+"/"+native.urllib.parse.quote(path,safe="/")
            if allowed_read:
                original=(directory/slot["name"]).read_bytes()
                n=min(128,len(original))
                code,raw=http.call(url,token=tokens[role],byte_range=f"bytes=0-{n-1}")
                require(code==206 and raw==original[:n],"signed exact range")
                code,raw=http.call(url,token=tokens[role])
                require(code==200 and raw==original and hashlib.sha256(raw).hexdigest()==slot["sha256"],"signed full original bytes")
            else:
                require_signed_read_denial(lambda:native.request(api,key,url,token=tokens[role]),native.diagnostic,time.sleep)
        permits={}
        for slot in receipt["slots"]:
            q={**pubreq,"p_slot_id":slot["slotId"]}
            original=rpc("publisher-a","completed_intake_slot_self_api_v1",{**req,"p_slot_id":slot["slotId"]})
            path=original["path"]
            cmd("outsider","completed_publication_asset",q,"42501")
            check_storage("outsider",path,False,slot)
            if slot["slotId"] not in expected:
                cmd("listener","completed_publication_asset",q,"42501")
                check_storage("listener",path,False,slot)
                continue
            m=next(m for m in members if m["slotId"]==slot["slotId"])
            permit=cmd("listener","completed_publication_asset",q)
            require(m["sha256"]==slot["sha256"]==permit["artifactSha256"]
                and m["assetId"]==permit["artifactId"] and m["role"]==slot["role"]
                and permit["storageBucket"]==BUCKET and permit["storagePath"]==path
                and permit["byteSize"]==slot["byteSize"] and permit["mimeType"]==slot["mimeType"],"exact signed asset")
            permits[slot["slotId"]]=path
            check_storage("listener",path,True,slot)
        for name,role in (("authorize_playback","continuous_audio"),("authorize_written_read","companion_pdf")):
            permit=cmd("listener",name,pubreq)
            slot=next(s for s in expected.values() if s["role"]==role)
            require(permit["artifactSha256"]==slot["sha256"] and permit["storagePath"]==permits[slot["slotId"]],"existing delivery correspondence")
        cursor=cmd("listener","listening_cursor",{**pubreq,"p_position_seconds":5.125})
        reread=cmd("listener","listening_cursor",{**pubreq,"p_position_seconds":None})
        require(cursor["positionSeconds"]==reread["positionSeconds"]==5.125
            and cursor["isPlaybackEvidence"] is False and reread["isPlaybackEvidence"] is False,"resume cursor")
        cmd("outsider","listening_cursor",{**pubreq,"p_position_seconds":None},"42501")
        cmd("outsider","end_subscription",dict(p_subscription_id=sub,p_request_id=probe.uid()),"42501")
        cmd("listener","end_subscription",dict(p_subscription_id=sub,p_request_id=probe.uid()))
        denied("listener")
        for sid,path in permits.items():
            cmd("listener","completed_publication_asset",{**pubreq,"p_slot_id":sid},"42501")
            check_storage("listener",path,False,expected[sid])
        cmd("listener","listening_cursor",{**pubreq,"p_position_seconds":None},"42501")
        # A second exact program offer proves independent rights withdrawal.
        accept(subscribe(program))
        require(catalog("listener")=={pid},"independent station subscription")
        rights("revoke",right)
        denied("listener")
        for sid,path in permits.items():
            cmd("listener","completed_publication_asset",{**pubreq,"p_slot_id":sid},"42501")
            check_storage("listener",path,False,expected[sid])
        require(sql("select count(*) from titus.radio_publication_receipts_v1")=="1","one immutable fictional publication")
    a.output.write_text(json.dumps(dict(signedPersonalTitus="PASS",verifiedOriginals=13,
        producerPreviewAssets=10,listenerPresentationAssets=10,unifiedPlace=True,personalCourse=True,
        subscriptionEnding=True,rightRevocation=True,livePublication=False,browserAcceptance=False,
        offlineAuthorization=False,playbackEvidence=False))+"\n")
    print("PASS fictional signed Person-first Titus, exact bytes and revocation; NOT browser or offline acceptance")
if __name__=="__main__":
    main()
