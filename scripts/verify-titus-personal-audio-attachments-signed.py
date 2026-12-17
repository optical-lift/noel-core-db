#!/usr/bin/env python3
"""Personal Radio optional attachments signed witness, derived from the released ordinary signed lifecycle. Fictional MP3 and optional cover/PDF; disposable circulation.

Requires a disposable PG17 clone with installed Radio and this exact held
intake candidate, the existing signed foundation packet, and local Supabase
at 127.0.0.1:55321 (the recovered host verifier's reviewed local origin).
Preserves the intake assertions and adds signed publication, subscriber delivery and revocation.
Not browser/TUS, offline authorization, or live publication.
"""
import argparse
import base64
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
        try:
            status,body=send()
        except TimeoutError:
            if attempt==2:
                raise
            print("Retrying identical signed GET after timeout",flush=True)
            pause(2**attempt)
            continue
        if status in (400,401,403,404):
            return status
        if status not in (500,502,503,504):
            raise AssertionError("listener private original: unexpected HTTP "+str(status))
        print("Listener private read: HTTP "+str(status)+"; "+diagnostic(body),flush=True)
        if attempt==2:
            raise AssertionError("listener private original: service error persisted; denial not established")
        pause(2**attempt)

def descriptor(path,role,mime):
    raw=path.read_bytes()
    return dict(name=path.name,role=role,mimeType=mime,ordinal=1,byteSize=len(raw),
                sha256=hashlib.sha256(raw).hexdigest())

def make_package(directory,attachments):
    # Real codec bytes, no manufactured external mastering or release evidence.
    title="Fictional ordinary personal Radio"
    audio=directory/"original.mp3"
    subprocess.run(["ffmpeg","-nostdin","-v","error","-y","-f","lavfi","-i",
        "sine=frequency=440:sample_rate=44100","-t","12","-c:a","libmp3lame",
        "-b:a","128k",str(audio)],check=True,capture_output=True,timeout=60)
    meta=directory/"titus-audio-metadata.json"
    meta.write_text(json.dumps(dict(contractVersion="titus_ordinary_audio_metadata_v1",
        title=title,continuousAudio=audio.name),separators=(",",":"),ensure_ascii=False))
    manifest=[descriptor(audio,"continuous_audio","audio/mpeg"),
              descriptor(meta,"publication_metadata","application/json")]
    if attachments in ("cover","both"):
        cover=directory/"cover.png"
        cover.write_bytes(base64.b64decode("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aE1sAAAAASUVORK5CYII="))
        manifest.append(descriptor(cover,"cover_art","image/png"))
    if attachments in ("pdf","both"):
        pdf=directory/"companion.pdf"
        # A real minimal one-page PDF with exact xref offsets; no private content.
        objects=[b"<< /Type /Catalog /Pages 2 0 R >>",
                 b"<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
                 b"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 100 100] /Resources << >> /Contents 4 0 R >>",
                 b"<< /Length 0 >>\nstream\nendstream"]
        body=bytearray(b"%PDF-1.4\n");offsets=[]
        for index,obj in enumerate(objects,1):
            offsets.append(len(body))
            body.extend(str(index).encode()+b" 0 obj\n"+obj+b"\nendobj\n")
        xref=len(body)
        body.extend(b"xref\n0 5\n0000000000 65535 f \n")
        for offset in offsets: body.extend(f"{offset:010d} 00000 n \n".encode())
        body.extend(f"trailer\n<< /Size 5 /Root 1 0 R >>\nstartxref\n{xref}\n%%EOF\n".encode())
        pdf.write_bytes(body)
        manifest.append(descriptor(pdf,"companion_pdf","application/pdf"))
    return title,manifest

def main():
    p=argparse.ArgumentParser()
    p.add_argument("--db-url",required=True)
    p.add_argument("--foundation",type=Path,required=True)
    p.add_argument("--worker-source-root",type=Path,required=True)
    p.add_argument("--output",type=Path,required=True)
    p.add_argument("--attachments",choices=("none","cover","pdf","both"),required=True)
    p.add_argument("--sharing",action="store_true",help="exercise held listener sharing on the same disposable lifecycle")
    p.add_argument("--identity",action="store_true",help="exercise held collection identity on the same disposable lifecycle")
    a=p.parse_args()
    require(not a.identity or (a.sharing and a.attachments=="both"),"identity requires existing full sharing and cover journey")
    if a.identity:
        identity_root=ROOT/"candidates/titus_radio_collection_identity_v1"
        require(blob(identity_root/"candidate.sql")=="261862038b5f75ba308d31cd3997dc74b5b13235","exact identity candidate required")
        require(blob(identity_root/"postconditions.sql")=="e0138fe8ede12881c0f865463facd4b5277508e9","exact identity postconditions required")
    require(not any(os.getenv(k) for k in probe.HOSTED),"hosted credentials forbidden")
    require(re.fullmatch(r"postgresql://postgres:postgres@127[.]0[.]0[.]1:[0-9]+/postgres",a.db_url),"local database required")
    require(blob(ROOT/"candidates/titus_radio_ordinary_personal_audio_v1/candidate.sql")=="a6706db6afcd12dbeaad077a5420618bdd32b3f9","exact ordinary intake source required")
    require(blob(ROOT/"candidates/titus_radio_ordinary_personal_audio_v1/postconditions.sql")=="d9624bd2d70cabb32c0f8ad96ea45ad8795b40a8","exact ordinary postconditions required")
    require(blob(ROOT/"candidates/radio_completed_intake_v1/candidate.sql")==CANDIDATE,"exact completed intake source required")
    require(blob(ROOT/"candidates/radio_completed_publication_v1/candidate.sql")=="a45d80771e06f31152fc2f6f910c92442962bd14","exact completed publication candidate required")
    require(blob(ROOT/"candidates/titus_radio_personal_audio_attachments_v1/candidate.sql")=="8a35644b603c1140471e5568c7c82c302fcfef89","exact attachment intake source required")
    require(blob(ROOT/"candidates/titus_radio_personal_audio_attachments_v1/postconditions.sql")=="96c021fd9d18cf29cdff09bcb735aa363a3eceb1","exact attachment postconditions required")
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
        title,manifest=make_package(directory,a.attachments)
        prepare={"p_ledger_id":ledger,"p_request_id":probe.uid(),"p_title":title,"p_manifest":manifest}
        rpc("publisher-a","prepare_completed_intake_self_api_v1",{**prepare,"p_ledger_id":packet["actors"]["publisher-a"]["personId"]},"22023")
        rpc("outsider","prepare_completed_intake_self_api_v1",prepare,"42501")
        receipt=rpc("publisher-a","prepare_completed_intake_self_api_v1",prepare)
        require(receipt["personId"]==owner and receipt["producerId"]==owner and receipt["ledgerId"] is None and receipt["publicationApproved"] is False
            and len(receipt["slots"])==len(manifest),"exact private intake receipt required")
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
        require(status["allFilesVerified"] is True and len(status["verifiedSlots"])==len(manifest),"all originals independently verified")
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
        require(preview_count==len(manifest),"all permitted preview assets required")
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
        workspace=cmd("publisher-a","publication_workspace",{"p_ledger_id":None})
        require(any(x["artifactAdmissionId"]==admitted["admissionId"] and x["rightId"]==right
                    for x in workspace["eligibleEditions"]),"ordinary MP3 publisher eligibility")
        require(any(x["programId"]==program for x in workspace["programs"]),"selected personal program eligible")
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
        def register(role="publisher-a",state=None):
            return signed(role,"titus_radio_personal_program_workspace_self_api_v1",{"p_program_id":program},state)
        owner_register=register()
        require(owner_register["personId"]==owner and owner_register["programId"]==program,"exact owned program register")
        require(any(row["publicationId"]==pid and row["state"]=="published" for row in owner_register["publications"]),"published recording in owner register")
        require(all(row["intakeId"]!=intake for row in owner_register["privateProductions"]),"published production not mislabeled draft")
        register("listener","42501")
        register("publisher-b","42501")
        register("outsider","42501")
        profile={"p_program_id":program,"p_publication_id":None,"p_expected_revision":0,"p_request_id":probe.uid(),
                 "p_display_title":None,"p_description":"Fictional program description","p_recording_order":"oldest"}
        for other_role in ("publisher-b","listener","outsider"):
            cmd(other_role,"change_personal_presentation",profile,"42501")
        updated=cmd("publisher-a","change_personal_presentation",profile)
        require(updated["presentation"]["revision"]==1 and cmd("publisher-a","change_personal_presentation",profile)==updated,"settings replay")
        cmd("publisher-a","change_personal_presentation",{**profile,"p_request_id":probe.uid()},"23505")
        presentation={**profile,"p_publication_id":pid,"p_request_id":probe.uid(),"p_display_title":"Fictional revised display title",
                      "p_description":"Fictional recording description","p_recording_order":None}
        changed=cmd("publisher-a","change_personal_presentation",presentation)
        require(changed["presentation"]["revision"]==1,"recording presentation revision")
        require(register()["settings"]==updated["presentation"],"settings register")
        require(register()["publications"][0]["presentation"]==changed["presentation"],"recording presentation register")
        replay=cmd("publisher-a","publish_edition",publication_request)
        require(published["published"] is True and replay["publicationId"]==pid
            and replay["alreadyPublished"] is True,"explicit publication replay")
        pubreq={"p_publication_id":pid}
        def denied(role):
            require(pid not in catalog(role),"unauthorized catalog visibility")
            for name in ("authorize_playback","authorize_written_read","completed_publication_members"):
                cmd(role,name,pubreq,"42501")
        denied("listener");denied("outsider");denied("publisher-b")
        identity_subscribe=identity_end=identity_withdrawal=identity_shared=None
        if a.identity:
            identity=load("identity",identity_root/"signed_identity_witness.py")
            identity_subscribe,identity_end,identity_withdrawal,identity_shared=identity.exercise_identity(http,tokens,program,pid,receipt,require,probe.uid)
        sharing_after_withdrawal=None
        if a.sharing:
            sharing=load("sharing",ROOT/"candidates/titus_radio_listener_sharing_v1/signed_sharing_witness.py")
            sharing_after_withdrawal=sharing.exercise_sharing(api,native,http,tokens,program,pid,receipt,directory,require,probe.uid,identity_check=identity_shared)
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
        require(any(row["offerId"]==offer and row["state"]=="invited" for row in register()["invitations"]),"pending invitation register")
        sub=accept(offer)
        if identity_subscribe: identity_subscribe()
        require(any(row["offerId"]==offer and row["state"]=="subscribed" for row in register()["invitations"]),"accepted subscription register")
        # Establish the stream independently of catalog and reject absent companion.
        # A readable MP3 must not disappear merely because no PDF exists.
        primary=cmd("listener","authorize_playback",pubreq)
        audio=next(f for f in receipt["slots"] if f["role"]=="continuous_audio")
        require(primary["artifactSha256"]==audio["sha256"] and primary["mimeType"]=="audio/mpeg",
                "accepted subscriber exact ordinary stream permit")
        if a.attachments in ("pdf","both"):
            written=cmd("listener","authorize_written_read",pubreq)
            pdf_slot=next(f for f in receipt["slots"] if f["role"]=="companion_pdf")
            require(written["artifactSha256"]==pdf_slot["sha256"] and written["mimeType"]=="application/pdf","exact companion permit")
        else:
            cmd("listener","authorize_written_read",pubreq,"42501")
        require(catalog("listener")=={pid},"accepted subscriber catalog")
        def library(role):
            return signed(role,"titus_radio_program_listening_library_self_api_v1",{"p_program_id":program})["recordings"]
        recordings=library("listener")
        require(len(recordings)==1 and recordings[0]["publicationId"]==pid and recordings[0]["positionSeconds"]==0,"authorized library")
        require(recordings[0]["coverSlotId"]==next((f["slotId"] for f in receipt["slots"] if f["role"]=="cover_art"),None),"authorized cover slot")
        require(recordings[0]["companionSlotId"]==next((f["slotId"] for f in receipt["slots"] if f["role"]=="companion_pdf"),None),"authorized companion slot")
        require(library("outsider")==[] and library("publisher-b")==[],"no foreign listener library")
        require(recordings[0]["presentation"]==changed["presentation"] and recordings[0]["title"]==title,"editorial title leaves original identity unchanged")
        require(cmd("listener","program_listening_library",{"p_program_id":program})["settings"]==updated["presentation"],"subscriber program settings")
        require(cmd("outsider","program_listening_library",{"p_program_id":program})["settings"]["description"]=="","no outsider program settings disclosure")
        scoped=cmd("listener","catalog",{"p_program_id":program})
        require({x["publicationId"] for x in scoped["publications"]}=={pid},"selected program catalog")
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
        require(len(members)==len(expected) and {m["slotId"] for m in members}==set(expected),"exact presentation membership")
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
        if a.attachments in ("pdf","both"):
            written=cmd("listener","authorize_written_read",pubreq)
            pdf_slot=next(f for f in receipt["slots"] if f["role"]=="companion_pdf")
            require(written["artifactSha256"]==pdf_slot["sha256"] and written["mimeType"]=="application/pdf","exact companion permit")
        else:
            cmd("listener","authorize_written_read",pubreq,"42501")
        for name,role in (("authorize_playback","continuous_audio"),):
            permit=cmd("listener",name,pubreq)
            slot=next(s for s in expected.values() if s["role"]==role)
            require(permit["artifactSha256"]==slot["sha256"] and permit["storagePath"]==permits[slot["slotId"]],"existing delivery correspondence")
        cursor=cmd("listener","listening_cursor",{**pubreq,"p_position_seconds":5.125})
        reread=cmd("listener","listening_cursor",{**pubreq,"p_position_seconds":None})
        require(cursor["positionSeconds"]==reread["positionSeconds"]==5.125
            and cursor["isPlaybackEvidence"] is False and reread["isPlaybackEvidence"] is False,"resume cursor")
        require(library("listener")[0]["positionSeconds"]==5.125,"own library resume position")
        cmd("outsider","listening_cursor",{**pubreq,"p_position_seconds":None},"42501")
        cmd("outsider","end_subscription",dict(p_subscription_id=sub,p_request_id=probe.uid()),"42501")
        cmd("listener","end_subscription",dict(p_subscription_id=sub,p_request_id=probe.uid()))
        require(library("listener")==[],"ended subscription removes library access")
        if identity_end: identity_end()
        denied("listener")
        for sid,path in permits.items():
            cmd("listener","completed_publication_asset",{**pubreq,"p_slot_id":sid},"42501")
            check_storage("listener",path,False,expected[sid])
        cmd("listener","listening_cursor",{**pubreq,"p_position_seconds":None},"42501")
        # A second exact program offer proves independent rights withdrawal.
        accept(subscribe(program))
        if identity_subscribe: identity_subscribe()
        require(catalog("listener")=={pid},"independent station subscription")
        # One signed journey covers all four independent attachment compositions.
        # Keep each immutable edition until the owner explicitly withdraws it.
        require(a.attachments=="both","combined witness starts with both optional files")
        initial_files={f["role"]:f for f in manifest}
        prior_intake=intake; prior_pid=pid; prior_right=right
        prior_edition=edition["manifestationId"]; prior_manifest=manifest
        prior_slots=receipt["slots"]; prior_paths=permits
        compositions=["both"]
        for variant,extra_roles in (("pdf",["companion_pdf"]),("none",[]),("cover",["cover_art"])):
            revised_manifest=[initial_files[r] for r in ["continuous_audio","publication_metadata"]+extra_roles]
            revision={"p_predecessor_intake_id":prior_intake,"p_request_id":probe.uid(),"p_manifest":revised_manifest}
            cmd("listener","prepare_personal_media_revision",revision,"42501")
            cmd("publisher-b","prepare_personal_media_revision",revision,"42501")
            cmd("publisher-a","prepare_personal_media_revision",{**revision,"p_manifest":prior_manifest},"22023")
            for role in ("continuous_audio","publication_metadata"):
                altered=[{**f,"sha256":"f"*64} if f["role"]==role else f for f in revised_manifest]
                cmd("publisher-a","prepare_personal_media_revision",{**revision,"p_manifest":altered},"22023")
            revised=cmd("publisher-a","prepare_personal_media_revision",revision)
            require(revised==cmd("publisher-a","prepare_personal_media_revision",revision),"revision preparation replay")
            next_intake=revised["intakeId"]
            require(next_intake!=prior_intake and revised["title"]==title and revised["publicationApproved"] is False,"private revised intake identity")
            require(any(row["intakeId"]==next_intake and row["predecessorIntakeId"]==prior_intake for row in register()["privateProductions"]),"revision recoverable in owner register")
            next_paths={}
            for slot in revised["slots"]:
                q={"p_intake_id":next_intake,"p_slot_id":slot["slotId"]}
                permit=rpc("publisher-a","completed_intake_slot_self_api_v1",q)
                path="/storage/v1/object/"+BUCKET+"/"+native.urllib.parse.quote(permit["path"],safe="/")
                data=(directory/slot["name"]).read_bytes()
                def revision_slot():
                    return rpc("publisher-a","completed_intake_slot_self_api_v1",q)
                def revision_readback():
                    snapshot=storage.snapshot(tokens["publisher-a"],next_intake,slot["slotId"])
                    require(storage.readback(tokens["publisher-a"],snapshot)==(slot["sha256"],slot["byteSize"]),"revision bytes")
                recover_signed_upload(lambda:native.request(api,key,path,"POST",tokens["publisher-a"],data,slot["mimeType"],{"x-upsert":"false"}),revision_slot,revision_readback,time.sleep)
                verifier.verify_slot(tokens["publisher-a"],next_intake,slot["slotId"])
                rpc("listener","completed_preview_asset_self_api_v1",q,"42501")
                check_storage("listener",permit["path"],False,slot)
                next_paths[slot["slotId"]]=permit["path"]
                if len(next_paths)<len(revised["slots"]):
                    # A partial intake must remain ineligible even for its owner.
                    rpc("publisher-a","completed_preview_asset_self_api_v1",q,"42501")
            nr={"p_intake_id":next_intake}
            status=cmd("publisher-a","completed_intake_verified",nr)
            require(status["allFilesVerified"] and len(status["verifiedSlots"])==len(revised_manifest),"revision exact verification")
            for slot in revised["slots"]:
                q={**nr,"p_slot_id":slot["slotId"]}
                preview=rpc("publisher-a","completed_preview_asset_self_api_v1",q)
                require(preview["sha256"]==slot["sha256"] and preview["byteSize"]==slot["byteSize"]
                    and preview["path"]==next_paths[slot["slotId"]] and preview["publicationApproved"] is False,"revision preview")
                path="/storage/v1/object/authenticated/"+BUCKET+"/"+native.urllib.parse.quote(preview["path"],safe="/")
                count=min(128,slot["byteSize"])
                code,body=http.call(path,token=tokens["publisher-a"],byte_range=f"bytes=0-{count-1}")
                require(code==206 and body==(directory/slot["name"]).read_bytes()[:count],"exact revised private preview range")
                rpc("listener","completed_preview_asset_self_api_v1",q,"42501")
            print("PASS complete independently verified revision preview: "+variant,flush=True)
            declaration={**nr,"p_request_id":revised["requestId"],"p_confirm_original":True}
            next_original=cmd("publisher-a","declare_personal_original",declaration)
            require(next_original["workId"]==edition["workId"] and next_original["editionId"]!=prior_edition,"same Work new Edition")
            next_admission=cmd("publisher-a","admit_completed_production",nr)
            next_right=cmd("publisher-a","personal_right",{**nr,"p_operation":"admit","p_request_id":revised["requestId"],"p_revocation_reason":None})["rightId"]
            nf={**fields,"p_work_id":next_original["workId"],"p_expression_id":next_original["expressionId"],"p_manifestation_id":next_original["editionId"],"p_artifact_admission_id":next_admission["admissionId"],"p_right_id":next_right}
            cmd("publisher-a","stage_edition",{**nf,"p_request_id":probe.uid()})
            require(catalog("listener")=={prior_pid},"revision private until explicit publication")
            next_pid=cmd("publisher-a","publish_edition",{**nf,"p_request_id":probe.uid()})["publicationId"]
            require(catalog("listener")=={prior_pid,next_pid},"both immutable publications remain until explicit withdrawal")
            require(any(row["publicationId"]==next_pid and row["predecessorIntakeId"]==prior_intake for row in register()["publications"]),"published revision provenance")
            next_req={"p_publication_id":next_pid}
            require(cmd("listener","authorize_playback",next_req)["artifactSha256"]==audio["sha256"],"revised exact audio authority")
            new_members=cmd("listener","completed_publication_members",next_req)["members"]
            require({m["slotId"] for m in new_members}==set(next_paths),"exact revised presentation membership")
            row=next(row for row in library("listener") if row["publicationId"]==next_pid)
            require(row["coverSlotId"]==next((f["slotId"] for f in revised["slots"] if f["role"]=="cover_art"),None),"revised cover coordinate")
            require(row["companionSlotId"]==next((f["slotId"] for f in revised["slots"] if f["role"]=="companion_pdf"),None),"revised companion coordinate")
            if "companion_pdf" in extra_roles:
                require(cmd("listener","authorize_written_read",next_req)["artifactSha256"]==initial_files["companion_pdf"]["sha256"],"revised PDF permit")
            else:
                cmd("listener","authorize_written_read",next_req,"42501")
            for slot in revised["slots"]:
                q={**next_req,"p_slot_id":slot["slotId"]}
                permit=cmd("listener","completed_publication_asset",q)
                require(permit["artifactSha256"]==slot["sha256"] and permit["storagePath"]==next_paths[slot["slotId"]],"revised signed member permit")
                cmd("outsider","completed_publication_asset",q,"42501")
                check_storage("listener",permit["storagePath"],True,slot)
                check_storage("outsider",permit["storagePath"],False,slot)
            revoke={"p_intake_id":prior_intake,"p_operation":"revoke","p_request_id":probe.uid(),"p_revocation_reason":"Fictional previous edition withdrawal"}
            cmd("outsider","personal_right",revoke,"42501")
            revoked=cmd("publisher-a","personal_right",revoke)
            require(cmd("publisher-a","personal_right",revoke)["rightId"]==revoked["rightId"],"withdrawal replay")
            require(catalog("listener")=={next_pid},"withdrawing old edition leaves revised publication entitled")
            if sharing_after_withdrawal and prior_pid==pid: sharing_after_withdrawal()
            if identity_withdrawal and prior_pid==pid: identity_withdrawal()
            require(any(row["publicationId"]==prior_pid and row["state"]=="withdrawn" for row in register()["publications"]),"withdrawal recorded in owner register")
            for name in ("authorize_playback","authorize_written_read","completed_publication_members"):
                cmd("listener",name,{"p_publication_id":prior_pid},"42501")
            for slot in prior_slots:
                cmd("listener","completed_publication_asset",{"p_publication_id":prior_pid,"p_slot_id":slot["slotId"]},"42501")
                check_storage("listener",prior_paths[slot["slotId"]],False,slot)
            compositions.append(variant)
            prior_intake=next_intake;prior_pid=next_pid;prior_right=next_right
            prior_edition=next_original["editionId"];prior_manifest=revised_manifest
            prior_slots=revised["slots"];prior_paths=next_paths
        require(sql("select count(*) from titus.radio_publication_receipts_v1")=="4","four immutable fictional publication receipts")
        require(sql("select count(distinct work_id) from titus.radio_personal_original_declarations_v1")=="1","one original Work")
        require(sql("select count(*) from titus.radio_personal_media_revision_intents_v1")=="3","three exact predecessor intents")
    if a.sharing: print("PASS signed Radio listener sharing lifecycle",flush=True)
    if a.identity: print("PASS signed Radio collection identity lifecycle",flush=True)
    a.output.write_text(json.dumps(dict(**({"signedCollectionIdentity":"PASS"} if a.identity else {}),signedPersonalRadioAttachments="PASS",attachments=compositions,verifiedOriginals=len(manifest),mediaRevisions=3,
        producerPreviewAssets=preview_count,listenerPresentationAssets=len(members),unifiedPlace=True,personalCourse=True,
        subscriptionEnding=True,rightRevocation=True,livePublication=False,browserAcceptance=False,
        offlineAuthorization=False,playbackEvidence=False))+"\n")
    print("PASS fictional personal MP3 with optional attachments, exact bytes and revocation; NOT browser or offline acceptance")
if __name__=="__main__":
    main()
