"""Clone-only signed managed completion probe, using canonical native fixture.
No live user, worker credential, production grant, voice, or publication.
The worker lease is fixture-issued by the existing kernel; this is NOT a
worker LOGIN/claim test. The sole real LOGIN is the existing callback runtime.
"""
import argparse
from contextlib import contextmanager
import copy
import json
from pathlib import Path
import sys
import uuid

HERE=Path(__file__).resolve().parent
sys.path.insert(0,str(HERE.parent/"shared-listening-delivery-artifact-v1"))
import verify_private_callback_runtime_signed as runtime
from verify_private_callback_runtime_signed import executor,native

FN="transcript_core_callback_v1.private_complete_outbound_listening_v1"
SIG=FN+"(uuid,uuid,integer,uuid,text,jsonb,jsonb,jsonb,uuid,integer,uuid,jsonb)"
WRITER="transcript_core_outbound_job_writer_v1"
NULL_CALL=FN+"(NULL::uuid,NULL::uuid,NULL::integer,NULL::uuid,NULL::text,NULL::jsonb,NULL::jsonb,NULL::jsonb,NULL::uuid,NULL::integer,NULL::uuid,NULL::jsonb)"
PASS="PASS existing genuine disposable callback LOGIN, signed managed selected completion, exact lease/source/bytes and denied replay, unchanged original callback boundary after cleanup; clone only."
require=runtime.require

def lit(v):
    return native.literal(str(v))

def js(v):
    return lit(json.dumps(v,separators=(",",":"),sort_keys=True))+"::jsonb"

def uid(v):
    return lit(native.uid(v))+"::uuid"

def acl(proof):
    roles=("anon","authenticated","service_role",runtime.RUNTIME,runtime.ROLE,
           "transcript_core_moonwell_job_runtime_v1",WRITER)
    return proof.admin("SELECT rolname||':'||has_function_privilege(rolname,"+
        lit(SIG)+",'EXECUTE')::text FROM pg_roles WHERE rolname IN ("+
        ",".join(map(lit,roles))+") ORDER BY rolname;")

@contextmanager
def managed_grant(proof):
    before=acl(proof)
    require(len(before)==7 and all(x.endswith(":false") for x in before),"Default managed ACL not closed")
    proof.denied("SELECT "+NULL_CALL+";","42501",switched=True)
    try:
        proof.admin("GRANT EXECUTE ON FUNCTION "+SIG+" TO "+runtime.ROLE+";")
        after=acl(proof)
        require(after==[x.replace(":false",":true") if x.startswith(runtime.ROLE+":") else x for x in before],
                "Only the existing executor may receive the disposable proof grant")
        proof.denied("SELECT "+NULL_CALL+";","42501")
        proof.denied("SELECT "+NULL_CALL+";","22023",switched=True)
        yield
    finally:
        proof.admin("REVOKE EXECUTE ON FUNCTION "+SIG+" FROM "+runtime.ROLE+";")
        require(acl(proof)==before,"Managed callback proof grant not removed")
        proof.denied("SELECT "+NULL_CALL+";","42501",switched=True)

def execute(proof,db,claims,call,denied=False):
    # Reuse the exact existing runtime transaction, identity/claims checks,
    # SQLSTATE/line denials and transaction reset. Only substitute its fixed
    # completion name during this synchronous test call; no arbitrary SQL.
    require(call.startswith(FN+"("),"Wrong managed fixture callback")
    prior=executor._COMPLETE
    try:
        executor._COMPLETE=FN
        return proof.execute(db,claims,call,denied)
    finally:
        executor._COMPLETE=prior

def completion_call(intent,job,attempt,lease):
    require(set(intent)=={"p_production_id","p_manuscript_revision_id","p_master_ordinal",
         "p_delivery_profile_id","p_profile_rule_version","p_profile_configuration",
         "p_timeline_manifest","p_evidence"},"Exact native intent")
    require(type(intent["p_master_ordinal"]) is int and intent["p_master_ordinal"]==1 and
            type(attempt) is int and 1<=attempt<=3,"Exact first master and attempt")
    args=[uid(intent["p_production_id"]),uid(intent["p_manuscript_revision_id"]),str(intent["p_master_ordinal"]),
          uid(intent["p_delivery_profile_id"]),lit(intent["p_profile_rule_version"]),js(intent["p_profile_configuration"]),
          js(intent["p_timeline_manifest"]),js(intent["p_evidence"]),uid(job),str(attempt),uid(lease),"NULL::jsonb"]
    return FN+"("+",".join(args)+")"

class SignedManaged:
    def __init__(self,proof):
        self.proof=proof
        self.original_asset=self.workspace=self.viewer=self.job=self.lease=self.profile=self.selected=self.receipt=None
        self.replays=0

    def original(self,db,api,key,token,workspace,obj_id,version,content):
        asset=executor.trusted_wrapped_original(db,api,key,token,workspace,obj_id,version,content)
        require(self.original_asset in (None,asset) and self.workspace in (None,workspace),"Original identity changed")
        self.original_asset,self.workspace=asset,workspace
        return asset

    def setup(self,db,api,key,token,intent):
        claims=executor.signed_claims(db,api,key,token)
        self.profile=json.loads(native.ok(native.request(api,key,
            "/rest/v1/rpc/transcript_core_private_mp3_profile_self_api_v1","POST",token,
            {"p_workspace_id":self.workspace,"p_establish":True}),"canonical private profile"))
        require(self.profile["workspaceId"]==self.workspace and self.profile["publication_approved"] is False,
                "Exact private source profile")
        worker=str(uuid.uuid4())
        self.proof.admin("INSERT INTO transcript_core.outbound_worker_assignments_v1(workspace_id,worker_id,enabled) VALUES ("+
                         uid(self.workspace)+","+uid(worker)+",true);")
        params=[uid(self.workspace),uid(intent["p_production_id"]),uid(intent["p_manuscript_revision_id"]),
                uid(self.original_asset),uid(self.profile["profileId"]),lit(intent["p_evidence"]["export_id"])]
        rows=self.proof.admin("BEGIN; SELECT set_config('request.jwt.claims',"+lit(json.dumps(claims))+
            ",true) IS NOT NULL; SELECT set_config('request.jwt.claim.sub',"+lit(claims["sub"])+
            ",true) IS NOT NULL; SELECT transcript_core.submit_outbound_audiobook_job_v1("+",".join(params)+")::text; COMMIT;")
        require(rows[:2]==["t","t"] and len(rows)==3,"Signed owner fixture submission")
        submitted=json.loads(rows[2])
        self.job=native.uid(submitted["jobId"])
        require(submitted["exportId"]==intent["p_evidence"]["export_id"] and submitted["publication_approved"] is False,
                "Exact selected submission")
        self.acquire(worker)

    def acquire(self,worker):
        # This is a clone-only lease fixture, not an authenticated Moonwell
        # acquisition claim. Use the same canonical lease kernel, no new
        # worker credential, row mutation shortcut or alternative queue.
        prior=self.proof.admin("SELECT pg_has_role('postgres',"+lit(WRITER)+",'SET')::text;")
        changed=prior==["false"]
        require(prior in (["true"],["false"]),"Cannot determine fixture writer role")
        if changed:
            edge=self.proof.admin("SELECT m.admin_option::text||':'||m.set_option::text||':'||m.inherit_option::text FROM pg_auth_members m JOIN pg_roles r ON r.oid=m.roleid JOIN pg_roles u ON u.oid=m.member WHERE r.rolname="+lit(WRITER)+" AND u.rolname='postgres';")
            require(edge==["true:false:false"],"Unexpected writer creator membership")
            self.proof.admin("GRANT "+WRITER+" TO postgres WITH SET TRUE, INHERIT FALSE GRANTED BY postgres;")
        try:
            rows=self.proof.admin("BEGIN; SET LOCAL ROLE "+WRITER+
                "; SELECT transcript_core.apply_outbound_job_lease_v1("+uid(self.job)+",'claim',"+uid(worker)+",0,NULL)::text; COMMIT;")
            require(len(rows)==1,"Exact fixture lease result")
            claim=json.loads(rows[0])
            self.lease=native.uid(claim["leaseId"])
            require(claim["status"]=="processing" and claim["attempt"]==1,"Fixture lease not acquired")
        finally:
            if changed:
                self.proof.admin("REVOKE "+WRITER+" FROM postgres GRANTED BY postgres;")
                require(self.proof.admin("SELECT pg_has_role('postgres',"+lit(WRITER)+",'SET')::text;")==prior and
                        self.proof.admin("SELECT count(*) FROM pg_auth_members m JOIN pg_roles r ON r.oid=m.roleid WHERE r.rolname="+lit(WRITER)+";")==["1"],
                        "Fixture SET membership not restored")

    def adapted(self,intent):
        selected=copy.deepcopy(intent)
        selected.update(p_delivery_profile_id=self.profile["profileId"],
                        p_profile_rule_version=self.profile["ruleVersion"],
                        p_profile_configuration=self.profile["configuration"])
        return selected

    def row(self):
        value=self.proof.admin("SELECT jsonb_build_object('status',status,'attempt',attempt,'lease',outbound_lease_id,"
            "'completedLeaseSha',outbound_completed_lease_sha256,'receipt',outbound_completion_receipt)::text "
            "FROM transcript_core.processing_jobs WHERE id="+uid(self.job)+";")
        require(len(value)==1,"Exact canonical job row")
        return json.loads(value[0])

    def invoke(self,db,api,key,token,intent,*,lease=None,attempt=1,denied=False):
        claims=executor.signed_claims(db,api,key,token)
        return execute(self.proof,db,claims,completion_call(intent,self.job,attempt,lease or self.lease),denied)

    def complete(self,db,api,key,token,intent,expected_denial=False):
        # The existing fixture begins with an independent viewer denial,
        # then an owner stale-object denial, then success and exact replay.
        if self.viewer is None:
            require(expected_denial and self.job is None,"Unexpected fixture order")
            self.viewer=token
            return executor.trusted_wrapped_completion(db,api,key,token,intent,True)
        if self.job is None:
            require(expected_denial and token!=self.viewer,"Expected signed owner fixture setup")
            self.setup(db,api,key,token,intent)
            selected=self.adapted(intent)
            before=self.row()
            # Independently restore the actual object version for the scope
            # tests; the original stale fixture remains stale below.
            valid=copy.deepcopy(selected)
            e=valid["p_evidence"]
            versions=self.proof.admin("SELECT version FROM storage.objects WHERE id="+uid(e["mp3_object_id"])+";")
            require(len(versions)==1,"Actual private MP3 version")
            e["mp3_object_version"]=versions[0]
            self.invoke(db,api,key,self.viewer,valid,denied=True)
            self.invoke(db,api,key,token,valid,lease=str(uuid.uuid4()),denied=True)
            self.invoke(db,api,key,token,valid,attempt=2,denied=True)
            foreign=copy.deepcopy(valid)
            foreign["p_evidence"]["export_id"]=native.digest(b"wrong selected export")
            self.invoke(db,api,key,token,foreign,denied=True)
            executor.trusted_wrapped_completion(db,api,key,token,valid,True)
            self.invoke(db,api,key,token,selected,denied=True)
            require(self.row()==before,"Rejected callback changed canonical job")
            print("PASS signed viewer, stale lease/attempt, wrong export, old callback bypass and stale object denial",flush=True)
            return None
        selected=self.adapted(intent)
        if expected_denial:
            before=self.row()
            self.invoke(db,api,key,token,selected,denied=True)
            require(self.row()==before,"Rejected callback changed completed job")
            return None
        if self.receipt is not None:
            require(selected==self.selected,"Fixture replay changed exact selected evidence")
            before=self.row()
            self.invoke(db,api,key,token,selected,denied=True)
            require(self.row()==before and before["receipt"]==self.receipt,"Canonical receipt changed after replay denial")
            self.replays+=1
            # Canonical fixture expects an idempotent receipt. Recover the
            # committed row through TEST ADMIN inspection, not a second
            # completion or an assertion of real worker recovery.
            return self.receipt
        receipt=self.invoke(db,api,key,token,selected)
        e=selected["p_evidence"]
        require(receipt["contractVersion"]=="transcript_core_verified_listening_completion_v1" and
            receipt["productionId"]==selected["p_production_id"] and
            receipt["manuscriptRevisionId"]==selected["p_manuscript_revision_id"] and
            receipt["binding"]["artifact_sha256"]==e["mp3_sha256"] and
            receipt["binding"]["byte_size"]==e["mp3_byte_size"] and
            receipt["binding"]["export_receipt_sha256"]==e["export_receipt_sha256"] and
            receipt["binding"]["publication_approved"] is False,"Managed native receipt mismatch")
        row=self.row()
        require(row=={"status":"ready","attempt":1,"lease":None,
                      "completedLeaseSha":native.digest(self.lease.encode()),"receipt":receipt},
                "Managed completion did not atomically settle exact lease")
        self.selected,self.receipt=selected,receipt
        print("PASS genuine signed managed callback committed one private master/package/artifact and exact job receipt",flush=True)
        return receipt

def main():
    parser=argparse.ArgumentParser()
    parser.add_argument("--db-url",required=True)
    parser.add_argument("--output")
    parser.add_argument("--isolated",action="store_true")
    args=parser.parse_args()
    require(args.isolated==(args.output is None),"Exact isolated or signed proof mode")
    proof=runtime.RuntimeProof(args.db_url,args.isolated)
    with proof.credential():
        proof.boundaries()
        with managed_grant(proof):
            if not args.isolated:
                executor.execute_wrapper=proof.execute
                app=SignedManaged(proof)
                native.trusted_signed_local_original_registration=app.original
                native.trusted_signed_local_completion=app.complete
                native.main()
                require(app.receipt is not None and app.replays==1 and proof.denials>=7,
                        "Incomplete signed managed callback matrix")
                require(Path(args.output).read_text()=="PASS signed local Storage and manuscript-original proof; bounded private native completion, replay and revocation denials; no publication.\n",
                        "Canonical signed fixture did not finish")
        proof.boundaries()
    if not args.isolated:
        Path(args.output).write_text(PASS+"\n")
    print("PASS managed callback default-deny, temporary exact executor scope, real callback LOGIN and cleanup",flush=True)

if __name__=="__main__":
    try:
        main()
    except Exception as error:
        print("FAIL managed callback proof: "+type(error).__name__,file=sys.stderr)
        sys.exit(1)
