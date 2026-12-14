#!/usr/bin/env python3
"""Integrated retained FICTIONAL Radio witness, not production admission.

Upgrade only the exact known binding body, install held technical evidence,
exercise genuine signed requests and restricted callback, then optionally
launch the exact improved private browser. No reset, reupload, rights grant,
publication or real production. Fetch source before mounting; remain offline.
"""
import argparse
import importlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import time
import types
import uuid

WORK = Path.home() / "Development/TitusRadio"
NOEL = WORK / "noel-radio"
TITUS = WORK / "titus"
REF = "396557fff585f9f258aefca250ecff6c3dfaba95"
PREVIEW_REF = "2de4efd7d069ed1b8c463e97339c1ca9671b31a7"
PREVIEW_BLOB = "0fe24a958e19a71454182c34a9eb0443c941be0c"
TITUS_REF = "d557a2bf603e607d1e81beb937a3f1aabc125d72"
DIR = "candidates/radio_publication_circulation_v1/"
BIND = DIR + "radio_completed_production_binding_candidate.sql"
BIND_BLOB = "f18471dd6ab8709995da7c094645bffacc874200"
MEDIA = DIR + "radio_completed_media_verification_candidate.sql"
MEDIA_BLOB = "972435ca503de3b273161defe337bee54a1ca01d"
ORIGINAL_BLOB = "4a865c191367f910ca93a37c8996a00742849a70"
HOST_BLOB = "686df45cb1b975314e0daacc0de6abaff9883095"
BIND_NAME = "public.titus_radio_bind_completed_production_self_api_v1"
BIND_SIGNATURE = BIND_NAME + "(uuid,uuid,uuid,uuid,uuid)"
CALLBACK = "transcript_core_callback_v1.private_verify_completed_media_structure_v1"
CALLBACK_SIGNATURE = CALLBACK + "(uuid,jsonb)"
ROLE = "transcript_core_private_callback_executor_v1"


def require(value, message):
    if not value:
        raise RuntimeError(message)


def source(repo, ref, path, expected=None):
    raw = subprocess.run(["git","-C",str(repo),"show",ref+":"+path],
                         check=True,capture_output=True).stdout
    if expected is not None:
        actual = subprocess.run(["git","hash-object","--stdin"],input=raw,
                                check=True,capture_output=True).stdout.decode().strip()
        require(actual == expected, "Pinned source blob differs: " + path)
    return raw


def module_from_source(name, path, raw):
    mod = types.ModuleType(name)
    mod.__file__ = str(path)
    sys.modules[name] = mod
    exec(compile(raw,str(path),"exec"),mod.__dict__)
    return mod


def definition(sql, name, tag):
    start = "CREATE FUNCTION " + name + "("
    require(sql.count(start) == 1, "Exact function start unavailable")
    tail = sql.split(start,1)[1]
    end = "END $" + tag + "$;"
    require(tail.count(end) == 1, "Exact function end unavailable")
    text = start + tail.split(end,1)[0] + end
    body = text.split("$"+tag+"$",2)
    require(len(body)==3, "Exact function body unavailable")
    return text, body[1]


def body_matches(old, runtime, native, signature, body):
    return old.admin(runtime,
        "SELECT coalesce((SELECT (p.prosrc="+native.literal(body)+
        " AND p.prosecdef AND p.provolatile='v' AND p.proconfig=ARRAY['search_path=pg_catalog'])"
        " FROM pg_proc p WHERE p.oid=to_regprocedure("+native.literal(signature)+")),false)::text;") == "true"


def upgrade(old, runtime, native, preview):
    old_sql = source(NOEL,preview.BIND_REF,BIND,preview.BIND_BLOB).decode()
    new_sql = source(NOEL,REF,BIND,BIND_BLOB).decode()
    media_sql = source(NOEL,REF,MEDIA,MEDIA_BLOB).decode()
    _, old_body = definition(old_sql,BIND_NAME,"bind")
    new_def, new_body = definition(new_sql,BIND_NAME,"bind")
    _, media_body = definition(media_sql,CALLBACK,"structure")
    historical = old.RUNTIME/"completed-preview-binding-source.json"
    require(historical.is_file() and json.loads(historical.read_text())=={"bindingBlob":preview.BIND_BLOB},
            "Historical completed binding installation marker differs")
    marker = old.RUNTIME/"completed-media-preflight-installed-source.json"
    pins = {"historicalBindingBlob":preview.BIND_BLOB,"hardenedBindingBlob":BIND_BLOB,
            "mediaVerificationBlob":MEDIA_BLOB}
    present = old.admin(runtime,
        "SELECT (to_regclass('titus.radio_completed_media_verifications_v1') IS NOT NULL)::int::text"
        "||'/'||(to_regprocedure("+native.literal(CALLBACK_SIGNATURE)+") IS NOT NULL)::int::text;")
    if present == "0/0":
        require(not marker.exists() and body_matches(old,runtime,native,BIND_SIGNATURE,old_body),
                "Unexpected binding definition or partial upgrade; do not reinstall")
        # Compare again in the transaction before replacing the exact body.
        guard = "DO $guard$ BEGIN IF NOT EXISTS(SELECT 1 FROM pg_proc p WHERE p.oid=to_regprocedure("+native.literal(BIND_SIGNATURE)+") AND p.prosrc="+native.literal(old_body)+") THEN RAISE EXCEPTION 'historical binding definition changed'; END IF; END $guard$;"
        old.admin(runtime,"BEGIN;\n"+guard+"\n"+new_def.replace("CREATE FUNCTION","CREATE OR REPLACE FUNCTION",1)+"\n"+media_sql+"\nCOMMIT;")
        old.write_json(marker,pins)
    else:
        require(present=="1/1" and marker.is_file() and json.loads(marker.read_text())==pins,
                "Existing media preflight installation source unknown")
    require(body_matches(old,runtime,native,BIND_SIGNATURE,new_body)
            and body_matches(old,runtime,native,CALLBACK_SIGNATURE,media_body),
            "Installed held function definition differs")
    acl = old.admin(runtime,"SELECT ("
        "has_function_privilege('authenticated',"+native.literal(BIND_SIGNATURE)+",'EXECUTE')"
        " AND NOT has_function_privilege('anon',"+native.literal(BIND_SIGNATURE)+",'EXECUTE')"
        " AND NOT has_function_privilege('service_role',"+native.literal(BIND_SIGNATURE)+",'EXECUTE')"
        " AND has_function_privilege("+native.literal(ROLE)+","+native.literal(CALLBACK_SIGNATURE)+",'EXECUTE')"
        " AND NOT has_function_privilege('authenticated',"+native.literal(CALLBACK_SIGNATURE)+",'EXECUTE')"
        " AND NOT has_function_privilege('anon',"+native.literal(CALLBACK_SIGNATURE)+",'EXECUTE')"
        " AND NOT has_function_privilege('service_role',"+native.literal(CALLBACK_SIGNATURE)+",'EXECUTE')"
        " AND NOT has_function_privilege('transcript_core_private_callback_runtime_v1',"+native.literal(CALLBACK_SIGNATURE)+",'EXECUTE')"
        " AND NOT has_table_privilege('authenticated','titus.radio_completed_media_verifications_v1','INSERT')"
        " AND NOT has_table_privilege('authenticated','titus.radio_completed_media_verifications_v1','SELECT')"
        " AND NOT has_table_privilege('service_role','titus.radio_completed_media_verifications_v1','INSERT')"
        " AND (SELECT relrowsecurity FROM pg_class WHERE oid='titus.radio_completed_media_verifications_v1'::regclass)"
        ")::text;")
    require(acl=="true","Installed structural verification ACL differs")
    old.admin(runtime,"NOTIFY pgrst, 'reload schema';")
    time.sleep(1)
    print("Exact hardened binder and media callback installed/read back; ACL checks PASS.",flush=True)


def counts(old,runtime):
    return old.admin(runtime,"SELECT (SELECT count(*) FROM titus.radio_distribution_rights_v1)::text||'/'||"
        "(SELECT count(*) FROM titus.radio_publication_staging_v1)::text||'/'||"
        "(SELECT count(*) FROM titus.radio_publication_receipts_v1)::text;")


def lineage_witness(old,runtime,native,key,owner,intake,bound):
    # Separate deterministic FICTIONAL alternate manifestations, never modify
    # the accepted production relationship. These test records are retained
    # inside the disposable fixture only; no actual binding is created.
    lit=native.literal
    ex=bound["expressionId"]
    for case in ("wrong-type","superseded","ambiguous","valid-conflict"):
        edition=str(uuid.uuid5(uuid.UUID(intake),"preflight-alternate:"+case))
        ids=[str(uuid.uuid5(uuid.UUID(edition),"relationship:"+str(n))) for n in (1,2)]
        rows=[(ids[0],"related_to" if case=="wrong-type" else "embodied_in","established",None)]
        if case=="superseded":
            rows.append((ids[1],"embodied_in","withdrawn",ids[0]))
        if case=="ambiguous":
            rows.append((ids[1],"embodied_in","established",None))
        ed=lit(edition)+"::uuid"
        canonical="fictional-radio-preflight-negative:"+edition
        statements=["BEGIN;","INSERT INTO wnph.manifestations(id,canonical_key,status,notes) VALUES("
            +ed+","+lit(canonical)+",'established','Disposable Radio lineage witness only') ON CONFLICT(id) DO NOTHING;"]
        for rid,kind,status,previous in rows:
            prev=lit(previous)+"::uuid" if previous else "NULL"
            statements.append("INSERT INTO wnph.expression_manifestations(id,expression_id,manifestation_id,relationship_type,status,supersedes_relationship_id) VALUES("
                +lit(rid)+"::uuid,"+lit(ex)+"::uuid,"+ed+","+lit(kind)+","+lit(status)+","+prev+") ON CONFLICT(id) DO NOTHING;")
            statements.append("DO $row$ BEGIN IF NOT EXISTS(SELECT 1 FROM wnph.expression_manifestations WHERE id="
                +lit(rid)+"::uuid AND expression_id="+lit(ex)+"::uuid AND manifestation_id="+ed+
                " AND relationship_type="+lit(kind)+" AND status="+lit(status)+" AND supersedes_relationship_id IS NOT DISTINCT FROM "+prev+
                ") THEN RAISE EXCEPTION 'alternate fictional relationship differs'; END IF; END $row$;")
        statements.append("DO $count$ BEGIN IF (SELECT count(*) FROM wnph.expression_manifestations WHERE manifestation_id="+ed+")<>"+str(len(rows))+
            " OR NOT EXISTS(SELECT 1 FROM wnph.manifestations WHERE id="+ed+" AND canonical_key="+lit(canonical)+
            " AND status='established') THEN RAISE EXCEPTION 'alternate fictional manifestation differs'; END IF; END $count$;")
        statements.append("COMMIT;")
        old.admin(runtime,"\n".join(statements))
        args={"p_intake_id":intake,"p_work_id":bound["workId"],"p_expression_id":ex,
              "p_manifestation_id":edition,"p_request_id":str(uuid.uuid5(uuid.UUID(edition),"request"))}
        status,data=native.request(old.API,key,"/rest/v1/rpc/"+BIND_NAME.split(".")[1],"POST",owner,body=args)
        answer=json.loads(data)
        expected="23505" if case=="valid-conflict" else "42501"
        message="conflicting completed production correspondence" if case=="valid-conflict" else "exact established native WEM and title required"
        require(status>=400 and answer.get("code")==expected and answer.get("message")==message,
                "Signed lineage denial not established: "+case)
        print("Signed lineage witness "+case+": PASS",flush=True)


def host_modules(old):
    name="private_completed_media_preflight_host"
    directory=old.RUNTIME/name
    directory.mkdir(mode=0o700,exist_ok=True)
    require(directory.is_dir() and not directory.is_symlink(),"Private host module location differs")
    files={"session_store.py":source(NOEL,REF,"host/moonwell/session_store.py"),
           "completed_original_verifier.py":source(NOEL,REF,"host/moonwell/completed_original_verifier.py",ORIGINAL_BLOB),
           "completed_media_verifier.py":source(NOEL,REF,"host/moonwell/completed_media_verifier.py",HOST_BLOB),
           "__init__.py":b""}
    for filename,raw in files.items():
        target=directory/filename
        if target.exists():
            require(not target.is_symlink() and target.read_bytes()==raw,"Private host source differs")
        else:
            target.write_bytes(raw)
    sys.path.insert(0,str(old.RUNTIME))
    return (importlib.import_module(name+".completed_original_verifier"),
            importlib.import_module(name+".completed_media_verifier"))


def verify_media(old,runtime,native,key,people,intake,owner,bound):
    orig,media=host_modules(old)
    storage=orig.SignedCompletedIntakeStorage(old.API,key)
    spool=old.RUNTIME/"completed-media-private-spool"
    spool.mkdir(mode=0o700,exist_ok=True)
    report=media.completed_media_report(storage,owner,intake,spool)
    require(report["chapterCount"]==43 and report["classCount"]==6 and report["durationMs"]==540000,
            "Fictional measured timeline differs")
    print("Actual signed originals fully decoded; 43 chapter boundaries and six class durations PASS.",flush=True)
    proof=runtime.RuntimeProof(old.DB,False)
    def invoke(claims,body,expected=None):
        # Established disposable credential carrier; claims are supplied ONLY
        # by the original verified GoTrue token, never invented.
        lit=native.literal
        sql=("BEGIN;\nSET LOCAL ROLE "+ROLE+";\n"
            "SELECT set_config('request.jwt.claims',"+lit(json.dumps(claims,separators=(",",":")))+",true) IS NOT NULL;\n"
            "SELECT set_config('request.jwt.claim.sub',"+lit(claims["sub"])+",true) IS NOT NULL;\n"
            "SELECT set_config('request.jwt.claim.role','authenticated',true) IS NOT NULL;\n"
            "SELECT "+CALLBACK+"("+lit(intake)+"::uuid,"+lit(json.dumps(body,separators=(",",":")))+"::jsonb)::text;\nCOMMIT;")
        result=proof.connect(sql)
        if expected is not None:
            require(result.returncode!=0 and runtime.failure(result)[1]==expected,
                    "Restricted media callback denial differs")
            return None
        require(result.returncode==0,"Restricted media callback failed: "+str(runtime.failure(result)))
        values=[json.loads(line) for line in result.stdout.splitlines() if line.startswith("{")]
        require(len(values)==1,"Expected one technical verification receipt")
        return values[0]
    with proof.credential():
        for role in ("subscriber","outsider"):
            token=old.token(native,key,people[role])
            invoke(storage.claims(token),report,"42501")
        wrong=json.loads(json.dumps(report))
        wrong["members"][0]["sha256"]="0"*64 if wrong["members"][0]["sha256"]!="0"*64 else "1"*64
        invoke(storage.claims(owner),wrong,"23514")
        receipt=invoke(storage.claims(owner),report)
        require(receipt==invoke(storage.claims(owner),report),"Exact media receipt replay differs")
        require(receipt["contractVersion"]=="titus_completed_media_verification_receipt_v1"
                and receipt["intakeId"]==intake and receipt["bindingId"]==bound["bindingId"]
                and receipt["packageSha256"]==bound["packageSha256"]
                and receipt["structurallyVerified"] is True
                and receipt["classContentEquivalenceVerified"] is False
                and receipt["publicationApproved"] is False
                and re.fullmatch(r"[a-f0-9]{64}",receipt["reportSha256"]),
                "Native media structure receipt differs")
    old.write_json(old.RUNTIME/"completed-fictional-media-verification-receipt.json",receipt)
    print("Restricted callback, changed digest denial, subscriber/outsider denial and exact replay PASS.",flush=True)
    print("Temporary callback credential removed; no semantic class-equivalence claim.",flush=True)


def launch(old,key):
    old.PRIOR_BROWSER=old.RUNTIME/"titus-completed-preview-browser"
    old.BROWSER=old.RUNTIME/"titus-completed-media-preflight-browser"
    old.TITUS_REF=TITUS_REF
    marker=old.RUNTIME/"completed-media-preflight-browser-source.txt"
    if old.BROWSER.exists():
        require(marker.is_file() and marker.read_text().strip()==TITUS_REF,"Private browser source differs")
    else:
        old.prepare_browser()
        marker.write_text(TITUS_REF+"\n")
    print("From the University account choose Completed productions, resume saved intake and refresh verification.",flush=True)
    old.launch(key)


def main():
    ap=argparse.ArgumentParser()
    ap.add_argument("--private-offline",action="store_true",required=True)
    ap.add_argument("--already-running",action="store_true")
    ap.add_argument("--browser",action="store_true")
    args=ap.parse_args()
    os.umask(0o077)
    preview=module_from_source("completed_preview_preflight",WORK/"run-completed-preview-lineage.py",
        source(NOEL,PREVIEW_REF,"scripts/run-radio-completed-preview-private.py",PREVIEW_BLOB))
    old=preview.prior_runner()
    old.verify_context()
    subprocess.run(["git","-C",str(TITUS),"cat-file","-e",TITUS_REF+"^{commit}"],check=True,capture_output=True)
    runtime,native=old.load_helpers()
    key=old.current_key(start=not args.already_running)
    people=old.fixture_people()
    intake,receipt,owner=preview.find_verified_intake(old,runtime,native,key,people)
    before=counts(old,runtime)
    prior=old.RUNTIME/"completed-fictional-binding-receipt.json"
    require(prior.is_file(),"Accepted fictional binding receipt missing")
    bound=json.loads(prior.read_text())
    require(bound["intakeId"]==intake and bound["publicationApproved"] is False,
            "Accepted fictional binding receipt differs")
    upgrade(old,runtime,native,preview)
    args_bind={"p_intake_id":intake,"p_work_id":bound["workId"],"p_expression_id":bound["expressionId"],
               "p_manifestation_id":bound["editionId"],
               "p_request_id":str(uuid.uuid5(uuid.UUID(intake),"completed-fictional-wem-v1:bind-request"))}
    require(old.rpc(native,key,owner,BIND_NAME.split(".")[1],args_bind)==bound,
            "Hardened binding changed previously accepted receipt")
    lineage_witness(old,runtime,native,key,owner,intake,bound)
    verify_media(old,runtime,native,key,people,intake,owner,bound)
    require(counts(old,runtime)==before,"Rights, staging or publication count changed unexpectedly")
    require(old.rpc(native,key,owner,BIND_NAME.split(".")[1],args_bind)==bound,
            "Retained correspondence changed")
    print("INTEGRATED FICTIONAL PRE-ADMISSION WITNESS: PASS",flush=True)
    print("No new rights, staging or publication receipt. No originals changed.",flush=True)
    if args.browser:
        launch(old,key)


if __name__=="__main__":
    try:
        main()
    except RuntimeError as exc:
        print("STOP: "+str(exc),file=sys.stderr)
        sys.exit(1)
    except Exception as exc:
        print("STOP: "+type(exc).__name__+". Do not share raw private diagnostics.",file=sys.stderr)
        sys.exit(1)
