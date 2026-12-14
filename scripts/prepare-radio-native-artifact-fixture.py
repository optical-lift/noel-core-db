#!/usr/bin/env python3
"""Native artifact fixture for the numbered Radio signed journey.
Only runs on the job-owned loopback PG17/Supabase stack after the foundation
builder. All media is invented, local, private and byte-verified. Existing
restricted callback and worker LOGIN helpers are pinned and reused.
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
import uuid
import wave

ROOT=Path(__file__).resolve().parents[1]
spec=importlib.util.spec_from_file_location("foundation", ROOT/"scripts/prepare-radio-signed-fixture-foundation.py")
foundation=importlib.util.module_from_spec(spec)
spec.loader.exec_module(foundation)
probe=foundation.probe
require=probe.require
BUCKET=probe.BUCKET
SOURCE="transcript-core-script-sources"
NATIVE="candidates/shared-listening-delivery-artifact-v1/"
WORKER="candidates/shared-transcript-outbound-worker-v1/"
PINS={
 NATIVE+"verify_generated_listening_storage_signed.py":"e7d3f38887ea1419940bf371f1dbb8aea7b16455",
 NATIVE+"verify_private_callback_executor_signed.py":"2431a312b1002bc05241bafad1c81da002dfa7df",
 NATIVE+"verify_private_callback_runtime_signed.py":"944c6d2bef403abf899f92ce3fa8343bb3860c11",
 WORKER+"verify_managed_completion_signed.py":"4fa19b2c84d3b944f2e9410199315839e932e42a",
 WORKER+"verify_worker_login.py":"8a0db3259ab0d4fb7e0f5c82a191b961029e3090",
}
AUDIO="transcript_core_callback_v1.private_complete_and_admit_radio_audio_v1"
WRITTEN="transcript_core_callback_v1.private_admit_radio_written_pdf_by_path_v1"

def blob(p):
    data=p.read_bytes()
    return hashlib.sha1(b"blob "+str(len(data)).encode()+bytes([0])+data).hexdigest()

def sha(data):
    return hashlib.sha256(data).hexdigest()

def make_pdf():
    stream=b"BT /F1 12 Tf 20 100 Td (Fictional Radio PDF fixture) Tj ET"
    objects=[b"<< /Type /Catalog /Pages 2 0 R >>",
             b"<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
             b"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 300 150] /Resources << /Font << /F1 4 0 R >> >> /Contents 5 0 R >>",
             b"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>",
             b"<< /Length "+str(len(stream)).encode()+b" >>\nstream\n"+stream+b"\nendstream"]
    data=b"%PDF-1.4\n"
    offsets=[0]
    for n,obj in enumerate(objects,1):
        offsets.append(len(data));data+=str(n).encode()+b" 0 obj\n"+obj+b"\nendobj\n"
    xref=len(data)
    data+=b"xref\n0 6\n0000000000 65535 f \n"
    for offset in offsets[1:]:
        data+=f"{offset:010d} 00000 n \n".encode()
    return data+b"trailer\n<< /Size 6 /Root 1 0 R >>\nstartxref\n"+str(xref).encode()+b"\n%%EOF\n"

def make_audio(ordinal):
    # Actual decodable audio, not merely a MIME-labelled string.
    with tempfile.TemporaryDirectory() as directory:
        wav=Path(directory)/"master.wav"
        mp3=Path(directory)/"listening.mp3"
        with wave.open(str(wav),"wb") as handle:
            handle.setparams((1,2,44100,0,"NONE","not compressed"))
            handle.writeframes(b"".join((int(300 if (i//(25+ordinal))%2 else -300)).to_bytes(2,"little",signed=True)
                                       for i in range(44100)))
        subprocess.run(["ffmpeg","-nostdin","-v","error","-i",str(wav),"-codec:a","libmp3lame",
                        "-b:a","128k",str(mp3)],check=True,capture_output=True,timeout=30)
        subprocess.run(["ffmpeg","-nostdin","-v","error","-i",str(mp3),"-f","null","-"],
                       check=True,capture_output=True,timeout=30)
        return wav.read_bytes(),mp3.read_bytes()

def main():
    p=argparse.ArgumentParser()
    p.add_argument("--db-url",required=True)
    p.add_argument("--foundation",required=True,type=Path)
    p.add_argument("--worker-source-root",required=True,type=Path)
    p.add_argument("--output",required=True,type=Path)
    a=p.parse_args()
    require(not any(os.getenv(k) for k in probe.HOSTED),"hosted credentials forbidden")
    require(re.fullmatch(r"postgresql://postgres:postgres@127[.]0[.]0[.]1:[0-9]+/postgres",a.db_url),
            "job-owned disposable loopback database required")
    require(blob(probe.MIGRATION)==probe.BLOB,"exact numbered migration required")
    root=a.worker_source_root.resolve()
    for path,expected in PINS.items():
        require(blob(root/path)==expected,"immutable native helper mismatch: "+path)
    sys.path.insert(0,str(root/WORKER))
    import verify_worker_login as worker_source
    runtime, native, executor=worker_source.runtime, worker_source.native, worker_source.executor
    require(Path(worker_source.__file__).resolve()==(root/WORKER/"verify_worker_login.py").resolve(),"worker helper origin")
    require(Path(runtime.__file__).resolve()==(root/NATIVE/"verify_private_callback_runtime_signed.py").resolve(),"runtime helper origin")
    require(Path(native.__file__).resolve()==(root/NATIVE/"verify_generated_listening_storage_signed.py").resolve(),"native helper origin")
    require(Path(executor.__file__).resolve()==(root/NATIVE/"verify_private_callback_executor_signed.py").resolve(),"executor helper origin")
    require(Path(worker_source.managed.__file__).resolve()==(root/WORKER/"verify_managed_completion_signed.py").resolve(),"managed helper origin")
    sql=lambda q: foundation.local_sql(a.db_url,q)
    require(sql("select current_setting('server_version_num')::int/10000")=="17","PG17 required")
    require(sql("select (not exists(select 1 from transcript_core.productions) and "
                "not exists(select 1 from titus.radio_verified_artifact_admissions_v1) and "
                "not exists(select 1 from titus.radio_publication_receipts_v1) and "
                "not exists(select 1 from titus.radio_distribution_rights_v1) and "
                "not exists(select 1 from transcript_core.outbound_worker_principals_v1) and "
                "not exists(select 1 from transcript_core.outbound_callback_principals_v1))")=="t",
            "fresh native fixture required")
    packet=json.loads(a.foundation.read_text())
    require(packet["contract"]=="fictional_radio_fixture_foundation_v1","foundation-only packet required")
    require(set(packet["actors"])==set(probe.ROLES) and set(packet["editions"])=={"audio-first","audio-second","written"},
            "exact fixture roles and editions required")
    for actor in packet["actors"].values():
        for field in ("personId","authUserId"):
            actor[field]=probe.fixture_uuid(actor[field])
    for name,edition in packet["editions"].items():
        require(set(edition)=={"workId","expressionId","manifestationId","rightsComponentId"},"no pre-fabricated admission allowed")
        for k in edition: edition[k]=probe.fixture_uuid(edition[k])
    for role in probe.ROLES[:2]: packet["ledgers"][role]=probe.fixture_uuid(packet["ledgers"][role])
    packet["listenerMembershipId"]=probe.fixture_uuid(packet["listenerMembershipId"])
    require(sql("select count(*) from auth.users")=="4","four fictional actors only")
    for bucket in (SOURCE,BUCKET):
        sql("insert into storage.buckets(id,name,public) values("+native.literal(bucket)+","+native.literal(bucket)+",false) on conflict(id) do nothing;")
        require(sql("select public is false from storage.buckets where id="+native.literal(bucket))=="t","private bucket required")
    # Do not rerun native policy restoration after installing Radio: the exact
    # numbered candidate already extends those restored policies.
    require(sql("select count(*) from pg_policies where schemaname='storage' and tablename='objects' "
                "and policyname in ('radio_published_private_artifact_read_v1','transcript_core_listening_render_read_guard_v1',"
                "'transcript_core_written_render_read_guard_v1')")=="3","installed Radio Storage policy boundary required")
    api,key,_=native.local_status()
    http=probe.LocalHTTP(api,key)
    spec2=importlib.util.spec_from_file_location("local_auth",ROOT/"scripts/validate-atlas-c1-signed-http.py")
    auth=importlib.util.module_from_spec(spec2);spec2.loader.exec_module(auth)
    tokens={}
    for role,actor in packet["actors"].items():
        status,raw=http.call("/auth/v1/token?grant_type=password",
           {"email":"atlas-c1-radio-"+role+"@example.invalid","password":auth.PASSWORD})
        require(status==200,"signed media fixture login failed")
        token=json.loads(raw)["access_token"]
        claims=executor.signed_claims(a.db_url,api,key,token)
        require(claims["sub"]==actor["authUserId"],"signed fixture actor mismatch")
        tokens[role]=token
    def rpc(role,name,body):
        return json.loads(native.ok(native.request(api,key,"/rest/v1/rpc/"+name,"POST",tokens[role],body),name))
    def object_url(bucket,path,read=False):
        return "/storage/v1/object/"+("authenticated/" if read else "")+bucket+"/"+native.urllib.parse.quote(path,safe="/")
    def transfer(role,bucket,path,data,mime):
        native.ok(native.request(api,key,object_url(bucket,path),"POST",tokens[role],data,mime,
                  {"x-upsert":"false"}),"signed private fixture upload")
        require(native.ok(native.request(api,key,object_url(bucket,path,True),token=tokens[role]),
                 "signed private fixture readback")==data,"native bytes differ")
        native.denied(native.request(api,key,object_url(bucket,path,True),token=tokens["outsider"]),"unrelated object read before admission")
        row=json.loads(sql("select json_build_object('id',id,'version',version,'size',metadata->>'size','mime',metadata->>'mimetype')::text "
                       "from storage.objects where bucket_id="+native.literal(bucket)+" and name="+native.literal(path)))
        require(probe.exact_uuid(row["id"]) and row["version"] and row["size"]==str(len(data)) and row["mime"]==mime,
                "exact local Storage object evidence")
        return row
    proof=runtime.RuntimeProof(a.db_url,False)
    worker=worker_source.Worker(proof)
    lit,uid,js=worker_source.lit,worker_source.uid,worker_source.js
    worker_id=str(uuid.uuid4())
    def invoke(role,fn,args,denied=False):
        require(fn in (executor._REGISTER,AUDIO,WRITTEN),"fixed native fixture callback required")
        claims=executor.signed_claims(a.db_url,api,key,tokens[role])
        old=executor._COMPLETE
        try:
            executor._COMPLETE=fn
            return proof.execute(a.db_url,claims,fn+"("+",".join(args)+")",denied)
        finally:
            executor._COMPLETE=old
    with proof.credential(), worker.credential():
        proof.boundaries();worker.boundaries()
        proof.admin("INSERT INTO transcript_core.outbound_worker_principals_v1(principal_oid,worker_id) SELECT oid,"+
                    uid(worker_id)+" FROM pg_roles WHERE rolname="+lit(worker_source.ROLE)+";")
        proof.admin("INSERT INTO transcript_core.outbound_callback_principals_v1(principal_oid,worker_id) SELECT oid,"+
                    uid(worker_id)+" FROM pg_roles WHERE rolname="+lit(runtime.RUNTIME)+";")
        try:
            for ordinal,(name,edition) in enumerate(packet["editions"].items(),1):
                role="publisher-b" if name=="written" else "publisher-a"
                ledger=packet["ledgers"][role]
                work,expr,manifest=(edition[k] for k in ("workId","expressionId","manifestationId"))
                workspace=probe.exact_uuid(rpc(role,"transcript_core_create_workspace",{"p_name":"Fictional Radio "+name}))
                original=("Fictional private manuscript "+name+".").encode()
                original_sha=sha(original)
                original_path=workspace+"/manuscript/"+original_sha+".txt"
                source=transfer(role,SOURCE,original_path,original,"text/plain")
                receipt=invoke(role,executor._REGISTER,[uid(workspace),uid(source["id"]),lit(source["version"]),lit(original_sha),str(len(original)),"'txt'"])
                require(receipt["workspaceId"]==workspace and receipt["originalSha256"]==original_sha,"native original identity mismatch")
                asset=probe.exact_uuid(receipt["assetId"])
                doc=probe.exact_uuid(rpc(role,"transcript_core_create_manuscript_document",{"p_workspace_id":workspace,"p_title":"Fictional "+name}))
                revision=probe.exact_uuid(rpc(role,"transcript_core_create_manuscript_revision",{
                    "p_manuscript_document_id":doc,"p_content_hash":original_sha,"p_source_format":"txt",
                    "p_units":[{"sequence":1,"kind":"paragraph","text":original.decode()}],"p_source_asset_id":asset}))
                production=probe.exact_uuid(rpc(role,"transcript_core_create_production",{
                    "p_workspace_id":workspace,"p_title":"Fictional "+name,"p_production_kind":"audiobook",
                    "p_source_kind":"manuscript_revision","p_source_revision_id":revision}))
                bind={"p_ledger_id":ledger,"p_workspace_id":workspace,"p_production_id":production,"p_revision_id":revision,
                      "p_work_id":work,"p_expression_id":expr,"p_manifestation_id":manifest,"p_request_id":str(uuid.uuid4())}
                status,raw=http.call("/rest/v1/rpc/titus_radio_bind_transcript_source_self_api_v1",bind,tokens["outsider"])
                require(status==403 and json.loads(raw).get("code")=="42501","unrelated source binding must deny")
                binding=rpc(role,"titus_radio_bind_transcript_source_self_api_v1",bind)
                require(binding["sourceSha256"]==original_sha and rpc(role,"titus_radio_bind_transcript_source_self_api_v1",bind)["bindingId"]==binding["bindingId"],
                        "native source binding or replay mismatch")
                before=sql("select count(*) from titus.radio_verified_artifact_admissions_v1")
                if name=="written":
                    artifact=make_pdf()
                    path=f"{workspace}/{production}/written/{sha(artifact)}.pdf"
                    transfer(role,BUCKET,path,artifact,"application/pdf")
                    units=sql("select encode(sha256(convert_to(coalesce(jsonb_agg(jsonb_build_object("
                              "'sequence',n.sequence,'kind',n.unit_kind,'chapterKey',n.chapter_key,'chapterTitle',n.chapter_title,"
                              "'povKey',n.pov_key,'povDisplayName',n.pov_display_name,'text',n.text,'sourceAnchor',n.source_anchor)"
                              " order by n.sequence)::text,'[]'),'UTF8')),'hex') from transcript_core.narration_units n "
                              "where n.manuscript_revision_id="+uid(revision))
                    evidence={"productionId":production,"manuscriptRevisionId":revision,"sourceRevisionSha256":original_sha,
                              "unitSnapshotSha256":units,"publication_approved":False}
                    params=[uid(ledger),uid(production),uid(revision),uid(work),uid(expr),uid(manifest),uid(str(uuid.uuid4())),
                            lit(path),lit(original_sha),lit(units),lit(sha(artifact)),str(len(artifact)),lit(sha(artifact)),js(evidence)]
                    invoke("outsider",WRITTEN,params,True)
                    require(sql("select count(*) from titus.radio_verified_artifact_admissions_v1")==before,"denied PDF changed admission state")
                    result=invoke(role,WRITTEN,params)
                    require(invoke(role,WRITTEN,params)["admissionId"]==result["admissionId"],"PDF exact replay")
                else:
                    master,artifact=make_audio(ordinal)
                    master_path=f"{workspace}/{production}/listening/{sha(master)}.wav"
                    path=f"{workspace}/{production}/listening/{sha(artifact)}.mp3"
                    master_obj=transfer(role,BUCKET,master_path,master,"audio/wav")
                    audio_obj=transfer(role,BUCKET,path,artifact,"audio/mpeg")
                    profile=rpc(role,"transcript_core_private_mp3_profile_self_api_v1",{"p_workspace_id":workspace,"p_establish":True})
                    require(profile["workspaceId"]==workspace and profile["publication_approved"] is False,"native private profile required")
                    proof.admin("INSERT INTO transcript_core.outbound_worker_assignments_v1(workspace_id,worker_id,enabled) VALUES ("+
                                uid(workspace)+","+uid(worker_id)+",true);")
                    export=sha(("fictional selected "+name).encode())
                    evidence={"original_object_id":source["id"],"original_object_version":source["version"],
                      "original_sha256":original_sha,"original_byte_size":len(original),"extracted_sha256":original_sha,
                      "intake_receipt_sha256":sha(b"fictional intake"),"master_object_id":master_obj["id"],"master_object_version":master_obj["version"],
                      "master_sha256":sha(master),"master_byte_size":len(master),"mp3_object_id":audio_obj["id"],"mp3_object_version":audio_obj["version"],
                      "mp3_sha256":sha(artifact),"mp3_byte_size":len(artifact),"export_receipt_sha256":sha(("fictional export "+name).encode()),
                      "export_id":export,"publication_approved":False}
                    # Same signed internal submission seam as the protected
                    # worker witness. Actual local bearer verified first.
                    claims=executor.signed_claims(a.db_url,api,key,tokens[role])
                    args=[uid(workspace),uid(production),uid(revision),uid(asset),uid(profile["profileId"]),lit(export)]
                    rows=proof.admin("BEGIN; SELECT set_config('request.jwt.claims',"+lit(json.dumps(claims))+
                       ",true) IS NOT NULL; SELECT set_config('request.jwt.claim.sub',"+lit(claims["sub"])+
                       ",true) IS NOT NULL; SELECT transcript_core.submit_outbound_audiobook_job_v1("+",".join(args)+")::text; COMMIT;")
                    require(rows[:2]==["t","t"] and len(rows)==3,"signed canonical job submission")
                    submitted=json.loads(rows[2]);job=probe.exact_uuid(submitted["jobId"])
                    require(submitted["exportId"]==export and submitted["publication_approved"] is False,"selected native job receipt")
                    lease=worker.check_claim(workspace,job,export)
                    params=[uid(job),"1",uid(lease),uid(ledger),uid(work),uid(expr),uid(manifest),"1",
                        uid(profile["profileId"]),lit(profile["ruleVersion"]),js(profile["configuration"]),
                        js({"fixture":"fictional decodable tone; no real narration"}),js(evidence),"NULL::jsonb"]
                    wrong=list(params);wrong[2]=uid(str(uuid.uuid4()))
                    invoke(role,AUDIO,wrong,True)
                    invoke("outsider",AUDIO,params,True)
                    require(sql("select count(*) from titus.radio_verified_artifact_admissions_v1")==before,"denied audio changed admission state")
                    result=invoke(role,AUDIO,params)
                    replay=invoke(role,AUDIO,params)
                    require(replay["admissionId"]==result["admissionId"] and replay["alreadyExists"] is True,"audio admission replay")
                    native_receipt=json.loads(sql("select outbound_completion_receipt::text from transcript_core.processing_jobs where id="+uid(job)))
                    worker.check_committed(workspace,job,lease,export,native_receipt)
                admission=probe.exact_uuid(result["admissionId"])
                require(result["publication_approved"] is False,"callback cannot publish")
                require(sql("select count(*) from titus.radio_verified_artifact_admissions_v1")==str(int(before)+1),"exact one native admission")
                require(sql("select count(*) from titus.radio_publication_receipts_v1")=="0","admission cannot publish")
                require(sql("select count(*) from titus.radio_verified_artifact_admissions_v1 a join transcript_core.assets x on x.id=a.asset_id "
                            "where a.admission_id="+uid(admission)+" and a.artifact_sha256="+lit(sha(artifact))+
                            " and a.readback_sha256="+lit(sha(artifact))+" and a.byte_size="+str(len(artifact))+
                            " and x.storage_path="+lit(path)+" and x.storage_bucket="+lit(BUCKET))=="1","admission and native exact bytes differ")
                edition.update(artifactAdmissionId=admission,storagePath=path,sha256=sha(artifact),byteSize=len(artifact))
        finally:
            # Job-local enrollments and credentials are not installed or retained.
            proof.admin("DELETE FROM transcript_core.outbound_callback_principals_v1 WHERE worker_id="+uid(worker_id)+";")
            proof.admin("DELETE FROM transcript_core.outbound_worker_principals_v1 WHERE worker_id="+uid(worker_id)+";")
    packet["contract"]="fictional_radio_signed_fixture_v1"
    a.output.parent.mkdir(parents=True,exist_ok=True)
    a.output.write_text(json.dumps(packet,indent=2)+"\n")
    print("PASS native fictional audio and PDF admission, signed callback, worker claim and exact byte readback; NOT publication")

if __name__=="__main__":
    main()
