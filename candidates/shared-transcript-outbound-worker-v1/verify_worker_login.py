"""Actual disposable worker LOGIN and managed completion/recovery.

Reuses the existing runtime credential proof, native selected job submission,
signed GoTrue/Storage fixture and five fixed worker operations. Isolated mode
uses existing fictional Auth rows; full mode uses genuine local signed Auth.
No production credentials, host enrollment, grants or publication.
"""
import argparse
from contextlib import contextmanager
import copy
import json
from pathlib import Path
import secrets
import sys
import time
import uuid

import verify_managed_completion_signed as managed
runtime=managed.runtime
native=managed.native
executor=managed.executor
require=runtime.require
lit,uid,js=managed.lit,managed.uid,managed.js
ROLE="transcript_core_moonwell_job_runtime_v1"
ID=ROLE+"/"+ROLE
PREFIX="transcript_core_worker_v1."
PASS="PASS genuine disposable worker and callback LOGIN, signed selected submission, actual claim/heartbeat, atomic managed completion, exact recovery and cleanup; clone only."

class Worker:
    def __init__(self,proof):
        self.proof=proof
        self.password=secrets.token_urlsafe(48)

    def connect(self,statement,password=None):
        return runtime.psql(self.proof.port,ROLE,self.password if password is None else password,statement)

    def reject_password(self,password):
        result=self.connect(runtime.IDENTITY,password)
        require(result.returncode!=0 and not result.stdout and
                "password authentication failed" in result.stderr.lower(),"Worker password denial unproved")

    @contextmanager
    def credential(self):
        admin=self.proof.admin
        check="SELECT (NOT rolcanlogin AND NOT rolinherit AND NOT rolsuper AND NOT rolbypassrls AND NOT rolcreaterole AND NOT rolcreatedb AND NOT rolreplication AND rolpassword IS NULL)::text FROM pg_authid WHERE rolname="+lit(ROLE)+";"
        require(admin(check)==["true"],"Fresh NOLOGIN worker role required")
        try:
            admin("ALTER ROLE "+ROLE+" LOGIN PASSWORD "+lit(runtime.scram(self.password))+";")
            self.reject_password(secrets.token_urlsafe(48))
            result=self.connect(runtime.IDENTITY)
            require(result.returncode==0 and runtime.lines(result)==[ID],"Actual worker identity not established")
            yield self
        finally:
            try:
                admin("ALTER ROLE "+ROLE+" PASSWORD NULL;")
                self.reject_password(self.password)
            finally:
                admin("ALTER ROLE "+ROLE+" NOLOGIN;")
                require(admin(check)==["true"],"Worker login/credential cleanup failed")
                self.password=None

    def query(self,call,*,denial=None):
        require(call.startswith(PREFIX) and call.split("(",1)[0] in
                {PREFIX+x for x in ("claim_next_v1","heartbeat_v1","recover_completion_v1","report_failure_v1","reap_next_exhausted_v1")},
                "Unexpected worker operation")
        result=self.connect("BEGIN;\n"+runtime.IDENTITY+"\nSELECT coalesce("+call+"::text,'null');\nCOMMIT;\n"+runtime.CLEAN)
        output=runtime.lines(result)
        if denial:
            require(result.returncode!=0 and output==[ID] and runtime.failure(result)==(3,denial),
                    "Expected worker statement denial not observed: "+str(runtime.failure(result)))
            return None
        require(result.returncode==0 and len(output)==3 and output[0]==ID and output[-1]==ID+"/clean",
                "Worker transaction failed: "+str(runtime.failure(result)))
        return json.loads(output[1])

    def boundaries(self):
        for statement in ("SET LOCAL ROLE postgres;","SET LOCAL ROLE anon;","SET LOCAL ROLE authenticated;",
                          "SET LOCAL ROLE service_role;","SET LOCAL ROLE "+runtime.RUNTIME+";",
                          "SET LOCAL ROLE "+runtime.ROLE+";",
                          "SELECT 1 FROM transcript_core.processing_jobs LIMIT 1;",
                          "SELECT 1 FROM auth.sessions LIMIT 1;","SELECT 1 FROM storage.objects LIMIT 1;",
                          "SELECT "+managed.NULL_CALL+";"):
            result=self.connect("BEGIN;\n"+runtime.IDENTITY+"\n"+statement+"\nROLLBACK;\n")
            require(result.returncode!=0 and runtime.lines(result)==[ID] and runtime.failure(result)==(3,"42501"),
                    "Direct worker privilege escaped: "+str(runtime.failure(result)))
        print("PASS actual worker login, wrong password, no SET/direct table/callback authority",flush=True)

    def claim(self,w,**kwargs):
        return self.query(PREFIX+"claim_next_v1("+uid(w)+")",**kwargs)

    def heartbeat(self,w,j,a,l,**kwargs):
        return self.query(PREFIX+"heartbeat_v1("+",".join([uid(w),uid(j),str(a),uid(l)])+")",**kwargs)

    def recover(self,w,j,a,l,e,**kwargs):
        return self.query(PREFIX+"recover_completion_v1("+",".join([uid(w),uid(j),str(a),uid(l),lit(e)])+")",**kwargs)

    def check_claim(self,w,j,export):
        c=self.claim(w)
        require(c is not None and c["jobId"]==j and c["workspaceId"]==w and c["exportId"]==export
                and c["status"]=="processing" and c["attempt"]==1 and c["publication_approved"] is False,
                "Actual worker claim mismatch")
        lease=native.uid(c["leaseId"])
        require(self.claim(w) is None,"Duplicate acquisition")
        require(self.heartbeat(w,j,1,lease)["leaseId"]==lease,"Actual heartbeat mismatch")
        self.heartbeat(w,j,1,str(uuid.uuid4()),denial="22023")
        pending=self.recover(w,j,1,lease,export)
        require(pending["state"]=="not_committed" and pending["completionReceipt"] is None,"Pending recovery mismatch")
        self.recover(w,j,1,lease,"0"*64,denial="42501")
        return lease

    def check_committed(self,w,j,lease,export,receipt):
        value=self.recover(w,j,1,lease,export)
        require(value["state"]=="committed" and value["completionReceipt"]==receipt
                and value["publication_approved"] is False,"Actual worker recovery mismatch")
        self.recover(w,j,1,str(uuid.uuid4()),export,denial="42501")
        require(self.claim(w) is None,"Completed job reacquired")
        print("PASS actual worker claim, heartbeat, pending and committed recovery, wrong lease/export denial",flush=True)

class SignedWorker(managed.SignedManaged):
    def __init__(self,proof,worker):
        super().__init__(proof)
        self.worker=worker
        self.export=None

    def setup(self,db,api,key,token,intent):
        self.export=intent["p_evidence"]["export_id"]
        super().setup(db,api,key,token,intent)

    def acquire(self,worker):
        self.worker.claim(self.workspace,denial="42501")
        self.proof.admin("INSERT INTO transcript_core.outbound_worker_principals_v1(principal_oid,worker_id) SELECT oid,"+
                         uid(worker)+" FROM pg_roles WHERE rolname="+lit(ROLE)+";")
        self.worker.claim(str(uuid.uuid4()),denial="42501")
        self.lease=self.worker.check_claim(self.workspace,self.job,self.export)

    def complete(self,db,api,key,token,intent,expected_denial=False):
        old=self.receipt
        value=super().complete(db,api,key,token,intent,expected_denial)
        if not expected_denial and old is None and self.receipt is not None:
            self.worker.check_committed(self.workspace,self.job,self.lease,self.export,self.receipt)
        return value

def isolated(proof,worker,variant=8,complete=None):
    # Reuse the committed fictional source from native_completion_contention_fixture;
    # previous contention proof settled its first three productions.
    # A distinct fourth production uses the same canonical source/profile.
    def f(n): return f"32000000-0000-4000-8000-{n:012d}"
    w,p,rev,asset=f(1),f(variant),f(4),f(2)
    export=format(variant,'x')*64
    master,mp3=f(variant+10),f(variant+11)
    profile=proof.admin("SELECT id FROM transcript_core.delivery_profiles WHERE workspace_id="+uid(w)+" AND profile_key='private_audiobook_mp3';")[0]
    user="00000000-0000-0000-0000-000000001101"
    claims={"role":"authenticated","is_anonymous":False,"sub":user,
            "session_id":"00000000-0000-0000-0000-000000002101","exp":int(time.time())+3600}
    auth="SET LOCAL test.listening_uid="+lit(user)+";\nSET LOCAL test.listening_claims="+lit(json.dumps(claims))+";\n"
    proof.admin("BEGIN; INSERT INTO transcript_core.productions(id,workspace_id) VALUES("+uid(p)+","+uid(w)+");"
                "INSERT INTO transcript_core.production_sources(production_id,manuscript_revision_id) VALUES("+uid(p)+","+uid(rev)+");"
                "INSERT INTO storage.objects(id,bucket_id,name,version,metadata) VALUES("+
                uid(master)+",'transcript-core-generated-renders',"+lit(w+"/"+p+"/listening/"+"d"*64+".wav")+",'master-v1',"+
                js({"size":100,"mimetype":"audio/wav"})+"),("+uid(mp3)+",'transcript-core-generated-renders',"+
                lit(w+"/"+p+"/listening/"+"e"*64+".mp3")+",'mp3-v1',"+js({"size":50,"mimetype":"audio/mpeg"})+"); COMMIT;")
    submitted=json.loads(proof.admin("BEGIN;\n"+auth+"SELECT transcript_core.submit_outbound_audiobook_job_v1("+
                 ",".join([uid(w),uid(p),uid(rev),uid(asset),uid(profile),lit(export)])+")::text;\nCOMMIT;")[0])
    j=native.uid(submitted["jobId"])
    worker.claim(str(uuid.uuid4()),denial="42501")
    lease=worker.check_claim(w,j,export)
    config=json.loads(proof.admin("SELECT configuration::text FROM transcript_core.delivery_profiles WHERE id="+uid(profile)+";")[0])
    intent={"p_production_id":p,"p_manuscript_revision_id":rev,"p_master_ordinal":1,
            "p_delivery_profile_id":profile,"p_profile_rule_version":"native_private_mp3_v1",
            "p_profile_configuration":config,"p_timeline_manifest":{"fixture":"timeline"},
            "p_evidence":{"original_object_id":f(11),"original_object_version":"original-v1",
                "original_sha256":"a"*64,"original_byte_size":20,"extracted_sha256":"b"*64,"intake_receipt_sha256":"c"*64,
                "master_object_id":master,"master_object_version":"master-v1","master_sha256":"d"*64,"master_byte_size":100,
                "mp3_object_id":mp3,"mp3_object_version":"mp3-v1","mp3_sha256":"e"*64,"mp3_byte_size":50,
                "export_receipt_sha256":"f"*64,"export_id":export,"publication_approved":False}}
    if complete is not None:
        receipt=complete(worker,w,j,lease,claims,intent)
    else:
        # Genuine callback login, isolated Auth GUCs are explicitly fictional.
        statement="BEGIN;\n"+runtime.IDENTITY+"\nSET LOCAL ROLE "+runtime.ROLE+";\n"+runtime.IDENTITY+"\n"+auth+"SELECT "+managed.completion_call(intent,j,1,lease)+"::text;\nCOMMIT;\n"+runtime.CLEAN
        result=proof.connect(statement)
        out=runtime.lines(result)
        require(result.returncode==0 and len(out)==4 and out[:2]==[runtime.BEFORE,runtime.DURING]
                and out[-1]==runtime.BEFORE+"/clean","Actual isolated callback failed: "+str(runtime.failure(result)))
        receipt=json.loads(out[2])
    require(receipt["productionId"]==p and receipt["publication_approved"] is False,"Wrong callback receipt")
    worker.check_committed(w,j,lease,export,receipt)
    proof.admin("UPDATE transcript_core.workspace_memberships SET role='viewer' WHERE workspace_id="+uid(w)+" AND user_id="+uid(user)+";")
    worker.recover(w,j,1,lease,export,denial="42501")
    proof.admin("UPDATE transcript_core.workspace_memberships SET role='owner' WHERE workspace_id="+uid(w)+" AND user_id="+uid(user)+";")
    worker.recover(w,j,1,lease,export,denial="42501")
    print("PASS actual worker recovery denies revoked/restored producer authority",flush=True)

def main():
    parser=argparse.ArgumentParser()
    parser.add_argument("--db-url",required=True)
    parser.add_argument("--output")
    parser.add_argument("--isolated",action="store_true")
    args=parser.parse_args()
    require(args.isolated==(args.output is None),"Exact disposable proof mode")
    proof=runtime.RuntimeProof(args.db_url,args.isolated)
    worker=Worker(proof)
    with proof.credential(),worker.credential():
        proof.boundaries()
        worker.boundaries()
        with managed.managed_grant(proof):
            if args.isolated:
                isolated(proof,worker)
            else:
                executor.execute_wrapper=proof.execute
                app=SignedWorker(proof,worker)
                native.trusted_signed_local_original_registration=app.original
                native.trusted_signed_local_completion=app.complete
                try:
                    native.main()
                    require(app.receipt is not None and app.replays==1 and proof.denials>=7,"Incomplete signed worker matrix")
                    require(Path(args.output).read_text()=="PASS signed local Storage and manuscript-original proof; bounded private native completion, replay and revocation denials; no publication.\n","Canonical fixture incomplete")
                finally:
                    proof.admin("DELETE FROM transcript_core.outbound_worker_principals_v1 WHERE principal_oid=(SELECT oid FROM pg_roles WHERE rolname="+lit(ROLE)+");")
        proof.boundaries()
    if not args.isolated:
        Path(args.output).write_text(PASS+"\n")
    print("PASS disposable worker LOGIN removed, old password rejected, original callback permissions restored",flush=True)

if __name__=="__main__":
    try:
        main()
    except Exception as error:
        # Only controlled diagnostics; no SQL/credentials/claims/receipts.
        print("FAIL worker proof: "+(str(error) if type(error) is RuntimeError else type(error).__name__),file=sys.stderr)
        sys.exit(1)
