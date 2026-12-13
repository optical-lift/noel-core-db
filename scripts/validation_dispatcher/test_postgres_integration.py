#!/usr/bin/env python3
"""Real synthetic PostgreSQL integration proof for the validation dispatcher."""
from __future__ import annotations
import base64,json,os,subprocess,tempfile
from pathlib import Path
from cryptography.hazmat.primitives import serialization
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey
import dispatcher
DB_URL=os.environ["ATLAS_DISPOSABLE_DATABASE_URL"]
DB_NAME=os.environ["ATLAS_DISPOSABLE_DATABASE_NAME"]
def psql(sql:str)->str:
    p=subprocess.run(["psql","--no-psqlrc","--set","ON_ERROR_STOP=1","-At",DB_URL],input=sql,text=True,capture_output=True,check=False)
    if p.returncode: raise AssertionError(p.stderr)
    return p.stdout.strip()
def package(root:Path,migration:str,fixture:str,proof:str):
    payload=root/"payload"; payload.mkdir()
    private=Ed25519PrivateKey.generate(); public=private.public_key().public_bytes(serialization.Encoding.Raw,serialization.PublicFormat.Raw)
    key=root/"owner.pub"; key.write_bytes(public)
    manifest={"schema_version":"atlas_validation_package_v1","package_id":"atlas-synthetic-postgres-r1","diagnostic_scope":"atlas_synthetic_postgres_clone_only_v1","release_lane":"atlas","production_target":"zirqkouammpwxlqfbsvf","executor_profile":"postgres_disposable_clone_v1"}
    for role,name,data_text in (("candidate","candidate.sql","-- identity"),("migration","migration.sql",migration),("fixture","fixture.sql",fixture),("proof","proof.sql",proof)):
        data=data_text.encode(); (payload/name).write_bytes(data); manifest[role]={"repository":"optical-lift/noel-core-db","commit":"a"*40,"path":name,"blob_sha":"b"*40,"sha256":dispatcher.digest(data)}
    raw=dispatcher.canonical(manifest); (root/"manifest.json").write_bytes(raw)
    (root/"owner-signature.json").write_text(json.dumps({"algorithm":"Ed25519","owner_key_id":dispatcher.digest(public)[:16],"manifest_sha256":dispatcher.digest(raw),"signature_b64":base64.b64encode(private.sign(raw)).decode()}))
    return key
def main():
  with tempfile.TemporaryDirectory() as td:
    root=Path(td)/"package"; root.mkdir()
    key=package(root,"create table dispatcher_receipt_test (id integer primary key);","insert into dispatcher_receipt_test values (1);","DO $$ BEGIN IF (SELECT count(*) FROM dispatcher_receipt_test) <> 1 THEN RAISE EXCEPTION 'postcondition failed'; END IF; END $$;")
    snap=Path(td)/"snapshot"; snap.mkdir(); (snap/"roles.sql").write_text("-- synthetic roles"); (snap/"schema.sql").write_text("-- synthetic schema")
    (snap/"snapshot-manifest.json").write_text(json.dumps({"format":"schema_snapshot_v1","sha256":{"roles.sql":dispatcher.digest((snap/"roles.sql").read_bytes()),"schema.sql":dispatcher.digest((snap/"schema.sql").read_bytes())}}))
    store=Path(td)/"store"; h=dispatcher.admit(root,key,store); state=Path(td)/"state"
    ok=dispatcher.dispatch(h,store,key,snap,state); print("positive receipt:",json.dumps(ok,sort_keys=True))
    assert ok["status"]=="success" and ok["result"]["state"]=="executed" and ok["result"]["database_identity"]["database"]==DB_NAME and psql("select count(*) from dispatcher_receipt_test;")=="1"
    try: dispatcher.postgres_executor(store/h,snap,"postgresql://postgres:synthetic-only@127.0.0.1:5432/wrong_database",key); raise AssertionError("wrong database accepted")
    except ValueError: pass
    original=(root/"payload"/"fixture.sql").read_text()
    altered=store/h/"payload"/"fixture.sql"; altered.chmod(0o644); altered.write_text("insert into dispatcher_receipt_test values (2);")
    try: dispatcher.dispatch(h,store,key,snap,state); raise AssertionError("altered package accepted")
    except ValueError: pass
    altered.write_text(original); altered.chmod(0o444)
    schema=snap/"schema.sql"; schema.chmod(0o644); schema.write_text("tampered")
    failed_snapshot=dispatcher.dispatch(h,store,key,snap,state); print("snapshot rejection receipt:",json.dumps(failed_snapshot,sort_keys=True))
    assert failed_snapshot["status"]=="failure" and "snapshot" in failed_snapshot["error"]
    schema.write_text("-- synthetic schema"); schema.chmod(0o444)
    root2=Path(td)/"package-fail"; root2.mkdir(); key2=package(root2,"insert into dispatcher_receipt_test values (3);","select 1;","select 1/0;")
    h2=dispatcher.admit(root2,key2,store); failed=dispatcher.dispatch(h2,store,key2,snap,state); print("failure receipt:",json.dumps(failed,sort_keys=True))
    assert failed["status"]=="failure" and psql("select count(*) from dispatcher_receipt_test;")=="1"
    attacks = [
      ("commented-commit", "/* parser must see through comments */ COMMIT WORK;"),
      ("psql-client-command", r"\! touch /tmp/dispatcher-client-command-escaped"),
      ("server-copy-program", "COPY (SELECT 1) TO PROGRAM 'touch /tmp/dispatcher-copy-escaped';"),
      ("plpgsql-transaction-control", "DO $tag$ BEGIN INSERT INTO dispatcher_receipt_test VALUES (9); COMMIT; END $tag$;"),
    ]
    for index,(label,attack) in enumerate(attacks):
      bad_root=Path(td)/("package-"+label); bad_root.mkdir()
      bad_key=package(bad_root,attack,"select 1;","select 1;")
      bad_hash=dispatcher.admit(bad_root,bad_key,store)
      rejected=dispatcher.dispatch(bad_hash,store,bad_key,snap,state)
      print(label+" rejection receipt:",json.dumps(rejected,sort_keys=True))
      assert rejected["status"]=="failure", label+" unexpectedly executed"
      assert psql("select count(*) from dispatcher_receipt_test;")=="1", label+" changed database state"
    assert not Path("/tmp/dispatcher-client-command-escaped").exists()
    assert not Path("/tmp/dispatcher-copy-escaped").exists()
    print("PASS: identity pin, transaction AST boundary, psql/COPY rejection, rollback, tamper rejection, and receipts")
if __name__=="__main__": main()
