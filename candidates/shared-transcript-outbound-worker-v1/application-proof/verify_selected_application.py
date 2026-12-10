"""TEST ONLY: exact Transcript Core driver/receipt contracts with disposable
PostgreSQL and the existing selected-job fixture; signed mode reuses the prior
real GoTrue/Storage matrix. No host secrets, renderer, release or publication.
"""
import argparse
from contextlib import contextmanager
from dataclasses import replace
import json
import os
from pathlib import Path
import sys
import uuid

HERE=Path(__file__).resolve().parent
sys.path.insert(0,str(HERE.parent))
import verify_worker_login as login
from verify_worker_login import runtime,managed,native,executor,require,uid,lit,ROLE
sys.path.insert(0,str(HERE/"source"))
from outbound_worker import Job,Denied,Unavailable,ContractError
from outbound_job_transport import FixedWorkerTransport
from private_native_callback_executor import PrivateNativeCallbackExecutor
from private_native_callback_transaction import FixedPrivateCallbackTransactions
from verify_private_callback_application_signed import ApplicationProof
from native_listening_source_evidence import _confirm_remote_bytes
from private_native_callback_host import DRIVER_VERSION

PASS="PASS exact Transcript Core selected worker transport and managed callback driver, signed local producer/Storage, receipt validation and recovery; clone only."

@contextmanager
def connection(proof,role,password):
    import psycopg
    require(psycopg.__version__==DRIVER_VERSION,"Pinned driver mismatch")
    require(not any(os.environ.get(k) for k in runtime.HOSTED) and
            not any(k.startswith("PG") for k in os.environ),"Unreviewed connection environment")
    require(password is not None and role in (ROLE,runtime.RUNTIME),"Exact disposable role required")
    conn=psycopg.connect(host="127.0.0.1",port=proof.port,dbname="postgres",
        user=role,password=password,sslmode="disable",gssencmode="disable",
        passfile="/dev/null",connect_timeout=10,autocommit=False,
        options="-c statement_timeout=30000 -c lock_timeout=5000")
    try:
        yield conn
    finally:
        try:
            require(int(conn.info.transaction_status)==0,"Unclosed application transaction")
            with conn.transaction(),conn.cursor() as c:
                c.execute("SELECT session_user::text,current_user::text,"
                          "coalesce(current_setting('request.jwt.claims',true),''),"
                          "coalesce(current_setting('request.jwt.claim.sub',true),'')")
                require(c.fetchone()==(role,role,"",""),"Application identity or claims survived transaction")
        finally:
            conn.close()

class AppWorker(login.Worker):
    def __init__(self,proof):
        super().__init__(proof)
        self.job=None
        self.operations=0

    def transport(self,w):
        return FixedWorkerTransport(w,lambda:connection(self.proof,ROLE,self.password))

    def _checked(self,operation,denial):
        self.operations+=1
        try:
            value=operation()
        except Denied:
            require(denial is not None,"Unexpected application worker denial")
            return None
        require(denial is None,"Expected application worker denial")
        return value

    def claim(self,w,denial=None):
        result=self._checked(lambda:self.transport(w).claim(w),denial)
        if result is not None:
            self.job=Job.from_claim(w,result)
        return result

    def exact(self,w,j,a,l,e=None):
        require(self.job is not None,"Missing typed application job")
        return replace(self.job,workspace=w,job=j,attempt=a,lease=l,
                       export=self.job.export if e is None else e)

    def heartbeat(self,w,j,a,l,denial=None):
        return self._checked(lambda:self.transport(w).heartbeat(self.exact(w,j,a,l)),denial)

    def recover(self,w,j,a,l,e,denial=None):
        return self._checked(lambda:self.transport(w).recover(self.exact(w,j,a,l,e)),denial)

class FictionalSigned:
    # Only the isolated fixture is unsigned. The exact app verifies its
    # returned claims, binds them in the transaction, and SQL checks the
    # persisted fictional Auth/session/membership rows.
    def __init__(self,claims):
        self.claims=claims
    def signed_producer(self):
        return dict(self.claims)

def isolated_complete(worker,w,j,lease,claims,intent):
    cb=PrivateNativeCallbackExecutor(FictionalSigned(claims),
        FixedPrivateCallbackTransactions(lambda:connection(worker.proof,runtime.RUNTIME,worker.proof.password)))
    job=worker.exact(w,j,1,lease)
    try:
        cb.complete_outbound(replace(job,lease=str(uuid.uuid4())),intent)
    except Unavailable:
        pass
    else:
        raise RuntimeError("Stale lease unexpectedly completed")
    receipt=cb.complete_outbound(job,intent)
    try:
        cb.complete_outbound(job,intent)
    except Unavailable:
        pass
    else:
        raise RuntimeError("Managed replay unexpectedly completed")
    return receipt

@contextmanager
def fixture_claims(proof):
    # ONLY on the already bounded isolated service. Add request-GUC support
    # to its two mock Auth functions; preserve its existing test-GUC fallback
    # for earlier fictional admin submission. Restore exact originals.
    original=proof.admin("SELECT pg_get_functiondef('auth.uid()'::regprocedure)||E';\\n'||pg_get_functiondef('auth.jwt()'::regprocedure)||';';")
    require(original,"Missing isolated Auth fixture definitions")
    try:
        proof.admin("""CREATE OR REPLACE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS
          $$ SELECT coalesce(nullif(current_setting('request.jwt.claim.sub',true),''),nullif(current_setting('test.listening_uid',true),''))::uuid $$;
          CREATE OR REPLACE FUNCTION auth.jwt() RETURNS jsonb LANGUAGE sql STABLE AS
          $$ SELECT coalesce(nullif(current_setting('request.jwt.claims',true),'')::jsonb,nullif(current_setting('test.listening_claims',true),'')::jsonb,'{}'::jsonb) $$;""")
        yield
    finally:
        proof.admin("\n".join(original))

class SignedApp(login.SignedWorker):
    def __init__(self,proof,worker):
        super().__init__(proof,worker)
        self.app=ApplicationProof(proof)
        self.driver_completions=0
        self.driver_denials=0

    def invoke(self,db,api,key,token,intent,*,lease=None,attempt=1,denied=False):
        job=self.worker.exact(self.workspace,self.job,attempt,lease or self.lease)
        s=self.app.storage(api,key,token,self.workspace,job.production)
        callbacks=self.app.callbacks(s)
        if denied:
            try:
                callbacks.complete_outbound(job,intent)
            except (Unavailable,ContractError,PermissionError,ValueError):
                self.driver_denials+=1
            else:
                raise RuntimeError("Denied managed application callback succeeded")
            # Keep the canonical independently signed SQLSTATE denial matrix;
            # the app may reject malformed intent before the DB connection.
            return super().invoke(db,api,key,token,intent,lease=lease,attempt=attempt,denied=True)
        e=intent["p_evidence"]
        for kind,bucket,name in (
            ("original",native.SOURCE,self.workspace+"/manuscript/"+e["original_sha256"]+".txt"),
            ("master",native.BUCKET,self.workspace+"/"+job.production+"/listening/"+e["master_sha256"]+".wav"),
            ("mp3",native.BUCKET,self.workspace+"/"+job.production+"/listening/"+e["mp3_sha256"]+".mp3")):
            obj=s.current_object(bucket,name)
            require(obj is not None and obj["id"]==e[kind+"_object_id"] and obj["version"]==e[kind+"_object_version"],
                    "Application current object mismatch")
            _confirm_remote_bytes(s,obj,e[kind+"_byte_size"],e[kind+"_sha256"])
        receipt=callbacks.complete_outbound(job,intent)
        self.driver_completions+=1
        return receipt

def main():
    parser=argparse.ArgumentParser()
    parser.add_argument("--db-url",required=True)
    parser.add_argument("--output")
    parser.add_argument("--isolated",action="store_true")
    args=parser.parse_args()
    require(args.isolated==(args.output is None),"Exact disposable mode")
    proof=runtime.RuntimeProof(args.db_url,args.isolated)
    worker=AppWorker(proof)
    with proof.credential(),worker.credential():
        worker.boundaries()
        proof.boundaries()
        with managed.managed_grant(proof):
            if args.isolated:
                with fixture_claims(proof):
                    login.isolated(proof,worker,variant=10,complete=isolated_complete)
            else:
                executor.execute_wrapper=proof.execute
                app=SignedApp(proof,worker)
                native.trusted_signed_local_original_registration=app.original
                native.trusted_signed_local_completion=app.complete
                try:
                    native.main()
                    require(app.receipt is not None and app.replays==1 and app.driver_completions==1 and app.driver_denials>=5,
                            "Incomplete exact application matrix")
                    require(Path(args.output).read_text()=="PASS signed local Storage and manuscript-original proof; bounded private native completion, replay and revocation denials; no publication.\n","Canonical fixture incomplete")
                finally:
                    proof.admin("DELETE FROM transcript_core.outbound_worker_principals_v1 WHERE principal_oid=(SELECT oid FROM pg_roles WHERE rolname="+lit(ROLE)+");")
        require(worker.operations>=8,"Incomplete actual driver operation matrix")
        proof.boundaries()
    if not args.isolated:
        Path(args.output).write_text(PASS+"\n")
    print("PASS exact held application driver: selected claim, heartbeat, managed completion, recovery, denial and transaction/credential cleanup",flush=True)

if __name__=="__main__":
    try:
        main()
    except Exception as error:
        print("FAIL selected application proof: "+type(error).__name__,file=sys.stderr)
        sys.exit(1)
