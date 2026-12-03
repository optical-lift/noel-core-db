"""TEST ONLY: run exact held Transcript Core app code inside Noel's existing
disposable signed GoTrue/Storage fixture. No hosted endpoint, credential, media,
new user/queue service, role grant, or production activation.

The application production transport is deliberately NOT used here: only the
test constructor/provider are loopback. All signed verification, object
resolution, selector, transaction and callback executor logic is imported
unchanged from the exact reviewed Transcript Core source snapshot.
"""
import argparse
from contextlib import contextmanager
import copy
import json
import os
from pathlib import Path
import re
import sys
import urllib.request

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
sys.path.insert(0, str(HERE / "source"))
import verify_private_callback_runtime_signed as runtime
import verify_generated_listening_storage_signed as native
from native_listening_source_evidence import SignedListeningStorage, _NoRedirect, _confirm_remote_bytes
from private_native_callback_host import NativeObjectResolver, FirstMasterSelection, DRIVER_VERSION
from private_native_callback_executor import PrivateNativeCallbackExecutor
from private_native_callback_transaction import FixedPrivateCallbackTransactions, _RUNTIME

PASS = ("PASS exact held application driver and signed native Storage metadata, "
        "first-master/profile selection, private callbacks/replay/denial and disposable credential cleanup; "
        "loopback only, no production TLS or host activation.")


def require(condition, message):
    if not condition:
        raise AssertionError(message)


class LocalSignedStorage(SignedListeningStorage):
    """Only constructor differs: local disposable HTTP and CLI fixture key.
    Inherits the unchanged real GoTrue /auth/v1/user and signed Storage calls.
    """
    def __init__(self, api, key, token, resolver):
        require(api == "http://127.0.0.1:54321", "Disposable local API only")
        require(isinstance(token, str) and len(token) <= 16384 and
                re.fullmatch(r"[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+", token),
                "Genuine local signed token required")
        self._api = self._storage = api
        self._key = key
        self._token = token
        self._resolve = resolver
        self._opener = urllib.request.build_opener(urllib.request.ProxyHandler({}), _NoRedirect())


class ApplicationProof:
    def __init__(self, proof):
        import psycopg
        require(psycopg.__version__ == DRIVER_VERSION, "Exact reviewed driver required")
        self.driver = psycopg
        self.proof = proof
        self.connections = 0
        self.last_sqlstate = None
        self.originals = 0
        self.completions = 0
        self.denials = 0
        self.profile = None
        self.last_success = None
        self.original_asset = None
        self.original_registration = native.trusted_signed_local_original_registration
        self.completion = native.trusted_signed_local_completion

    @contextmanager
    def connect(self):
        require(not any(os.environ.get(k) for k in runtime.HOSTED), "Hosted credential environment forbidden")
        require(not any(k.startswith("PG") for k in os.environ), "Unreviewed libpq environment")
        require(self.proof.password is not None, "Disposable credential required")
        conn = self.driver.connect(host="127.0.0.1", port=self.proof.port,
            dbname="postgres", user=_RUNTIME, password=self.proof.password,
            sslmode="disable", gssencmode="disable", passfile="/dev/null",
            connect_timeout=10, autocommit=False,
            options="-c statement_timeout=30000 -c lock_timeout=5000")
        self.connections += 1
        self.last_sqlstate = None
        try:
            yield conn
        except self.driver.Error as error:
            self.last_sqlstate = error.sqlstate
            raise
        finally:
            try:
                require(int(conn.info.transaction_status) == 0,
                        "Application callback did not close its transaction")
                with conn.transaction(), conn.cursor() as cursor:
                    cursor.execute("SELECT session_user::text,current_user::text,"
                        "coalesce(current_setting('request.jwt.claims',true),''),"
                        "coalesce(current_setting('request.jwt.claim.sub',true),'')")
                    require(cursor.fetchone() == (_RUNTIME,_RUNTIME,"",""),
                            "Application role or signed claims survived transaction")
            finally:
                conn.close()

    def storage(self, api, key, token, workspace, production=None):
        require(api == "http://127.0.0.1:54321", "Disposable local API only")
        resolver = NativeObjectResolver(workspace,production)
        s = LocalSignedStorage(api,key,token,resolver)
        resolver.bind(s)
        s.signed_producer()
        return s

    def callbacks(self,s):
        return PrivateNativeCallbackExecutor(s,FixedPrivateCallbackTransactions(self.connect))

    def original(self,db,api,key,token,workspace,obj_id,version,content):
        s=self.storage(api,key,token,workspace)
        path=workspace+"/manuscript/"+native.digest(content)+".txt"
        receipt=s.current_object(native.SOURCE,path)
        require(receipt is not None and receipt["id"]==obj_id and receipt["version"]==version,
                "Signed object-info does not match native original identity/version")
        _confirm_remote_bytes(s,receipt,len(content),native.digest(content))
        result=self.callbacks(s).register_original({
            "p_workspace_id":workspace,"p_object_id":obj_id,"p_object_version":version,
            "p_original_sha256":native.digest(content),"p_original_byte_size":len(content),
            "p_original_format":"txt"})
        asset=native.uid(result["assetId"])
        require(native.sql(db,"select count(*) from transcript_core.assets where id="+native.literal(asset))=="1",
                "Application original did not commit")
        require(self.original_registration(db,api,key,token,workspace,obj_id,version,content)==asset,
                "Application and native exact original replay disagree")
        if self.profile is None:
            # This is the existing canonical source RPC, explicitly established
            # only by the fixture's signed fictional owner. The original
            # canonical fixture also retains its own fictional profile row.
            self.profile=s.read_private_mp3_profile(workspace,True)
        else:
            require(s.read_private_mp3_profile(workspace,False)==self.profile,
                    "Canonical signed profile changed")
        self.original_asset=asset
        self.originals+=1
        return asset

    def complete(self,db,api,key,token,intent,expected_denial=False):
        require(self.profile is not None and self.original_asset is not None,
                "Verified fictional source and canonical profile required")
        # Adapt only the existing fixture's synthetic profile to the real
        # released native private MP3 profile. Every other evidence field,
        # including the intentional stale/conflict cases, stays unchanged.
        selected=copy.deepcopy(intent)
        w=self.profile["workspaceId"]
        p=selected["p_production_id"]
        selected.update(p_delivery_profile_id=self.profile["profileId"],
                        p_profile_rule_version=self.profile["ruleVersion"],
                        p_profile_configuration=self.profile["configuration"])
        s=self.storage(api,key,token,w,p)
        callbacks=self.callbacks(s)
        before=self.connections
        if expected_denial:
            try:
                callbacks.complete_listening(selected)
            except PermissionError:
                require(self.connections==before+1 and self.last_sqlstate in ("42501","22023","23514","23505"),
                        "Expected denial did not reach native callback with bounded SQLSTATE")
                self.denials+=1
                return None
            raise AssertionError("Invalid application completion unexpectedly succeeded")

        evidence=selected["p_evidence"]
        pre=s.preflight_native_source(w,p,self.original_asset,evidence["extracted_sha256"])
        selector=FirstMasterSelection(s,w,p)
        if self.last_success is None:
            chosen=selector(pre)
            require(chosen=={
                "workspace_id":w,"production_id":p,"manuscript_revision_id":selected["p_manuscript_revision_id"],
                "master_ordinal":selected["p_master_ordinal"],"delivery_profile_id":selected["p_delivery_profile_id"],
                "profile_rule_version":selected["p_profile_rule_version"],
                "profile_configuration":selected["p_profile_configuration"]},
                "Signed first master selection differs from current native profile")
            print("PASS canonical signed first-master and read-only profile selection",flush=True)
        else:
            # The ordinary first-master selector must refuse successors.
            try:
                selector(pre)
            except PermissionError:
                pass
            else:
                raise AssertionError("Existing master was treated as a new first admission")
            require(selected==self.last_success[3], "Exact reviewed callback replay required")
        for kind,bucket,name in (
            ("original",native.SOURCE,w+"/manuscript/"+evidence["original_sha256"]+".txt"),
            ("master",native.BUCKET,w+"/"+p+"/listening/"+evidence["master_sha256"]+".wav"),
            ("mp3",native.BUCKET,w+"/"+p+"/listening/"+evidence["mp3_sha256"]+".mp3")):
            receipt=s.current_object(bucket,name)
            require(receipt is not None and receipt["id"]==evidence[kind+"_object_id"] and
                    receipt["version"]==evidence[kind+"_object_version"],
                    "Signed object-info differs from canonical fixture identity/version")
            _confirm_remote_bytes(s,receipt,evidence[kind+"_byte_size"],evidence[kind+"_sha256"])
        result=callbacks.complete_listening(selected)
        master=native.uid(result["productionMasterId"])
        require(native.sql(db,"select count(*) from transcript_core.production_masters where id="+native.literal(master))=="1",
                "Application completion did not commit")
        require(self.completion(db,api,key,token,selected)==result,
                "Application and native canonical replay disagree")
        if self.last_success is not None:
            require(result==self.last_success[4],"Exact application replay changed receipt")
        self.last_success=(api,key,token,selected,result)
        self.completions+=1
        return result

    def after_revocation(self):
        require(self.last_success is not None,"Missing completed application callback")
        api,key,token,intent,_=self.last_success
        # A previously signed owner has been revoked by the canonical fixture.
        resolver=NativeObjectResolver(self.profile["workspaceId"],intent["p_production_id"])
        s=LocalSignedStorage(api,key,token,resolver)
        resolver.bind(s)
        before=self.connections
        try:
            self.callbacks(s).complete_listening(intent)
        except PermissionError:
            require(self.connections==before,"Revoked producer reached private driver")
            print("PASS revoked signed producer denied before application connection",flush=True)
            return
        raise AssertionError("Revoked producer unexpectedly completed")


def main():
    parser=argparse.ArgumentParser()
    parser.add_argument("--db-url",required=True)
    parser.add_argument("--output",required=True)
    args=parser.parse_args()
    proof=runtime.RuntimeProof(args.db_url,False)
    with proof.credential():
        proof.boundaries()
        app=ApplicationProof(proof)
        native.trusted_signed_local_original_registration=app.original
        native.trusted_signed_local_completion=app.complete
        native.main()
        require(app.originals>=2 and app.completions>=2 and app.denials>=3,
                "Incomplete application callback matrix")
        app.after_revocation()
        require(Path(args.output).read_text() ==
                "PASS signed local Storage and manuscript-original proof; bounded private native completion, replay and revocation denials; no publication.\n",
                "Existing canonical fixture did not finish")
    Path(args.output).write_text(PASS+"\n")
    print("PASS exact application driver, real native metadata and disposable credential cleanup",flush=True)


if __name__=="__main__":
    try:
        main()
    except Exception as error:
        # Fixed failure category only. Never print tracebacks, SQL, token,
        # credential, fixture identifier or raw HTTP body.
        print("FAIL held application proof: "+type(error).__name__,file=sys.stderr)
        sys.exit(1)
