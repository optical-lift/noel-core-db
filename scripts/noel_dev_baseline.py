#!/usr/bin/env python3
"""Offline baseline review/sealing. Never contacts a database."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import stat
import sys
from pglast.parser import parse_sql_json

NAMES = ("roles.sql", "schema.sql")
ALLOWED = set("""VariableSetStmt CreateSchemaStmt CreateStmt AlterTableStmt
AlterSeqStmt CreateSeqStmt IndexStmt CreateFunctionStmt AlterFunctionStmt
CreateTrigStmt CreatePolicyStmt AlterPolicyStmt GrantStmt GrantRoleStmt
AlterDefaultPrivilegesStmt AlterOwnerStmt CommentStmt ViewStmt CreateEnumStmt
CreateDomainStmt CompositeTypeStmt AlterEnumStmt CreateExtensionStmt
AlterExtensionStmt CreateRoleStmt AlterRoleStmt AlterRoleSetStmt CreateTypeStmt
DefineStmt CreateRangeStmt CreateCastStmt CreateConversionStmt CreateOpClassStmt
CreateOpFamilyStmt AlterOpFamilyStmt CreateStatsStmt AlterStatsStmt RuleStmt
CreateCollationStmt AlterCollationStmt SecLabelStmt RenameStmt AlterObjectSchemaStmt
CreateEventTrigStmt AlterEventTrigStmt AlterPublicationStmt""".split())
ROLE_ALLOWED = set("CreateRoleStmt AlterRoleStmt AlterRoleSetStmt GrantRoleStmt CommentStmt VariableSetStmt SelectStmt".split())
SUSPECT = re.compile(r"(?i)(?:postgres(?:ql)?|https?|amqps?|redis)://[^/\s'\"@]+:[^/\s'\"@]+@|-----BEGIN [A-Z ]*PRIVATE KEY-----|\b(?:sb_secret_|sk_live_|ghp_|github_pat_|AKIA)[A-Za-z0-9_-]{8,}|\beyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}")
HEX = re.compile(r"^[0-9a-f]{64}$")
SHA = re.compile(r"^[0-9a-f]{40}$")

class Refusal(ValueError):
    pass

def digest(data):
    return hashlib.sha256(data).hexdigest()

def private_dir(path):
    path = Path(path).expanduser()
    if path.is_symlink() or not path.is_dir():
        raise Refusal("expected existing non-symlink directory")
    st = path.stat()
    if st.st_uid != os.getuid() or stat.S_IMODE(st.st_mode) & 0o077:
        raise Refusal("directory must be private and owned by current user")
    for parent in (path.resolve(), *path.resolve().parents):
        if (parent / ".git").exists():
            raise Refusal("baseline custody must be outside Git")
    return path

def read_private(root, name):
    path = root / name
    if path.is_symlink() or not path.is_file():
        raise Refusal("expected regular non-symlink input file")
    st = path.stat()
    if st.st_uid != os.getuid() or stat.S_IMODE(st.st_mode) & 0o077:
        raise Refusal("input file must be private and owned by current user")
    return path.read_bytes()

def walk(value):
    if isinstance(value, dict):
        yield value
        for v in value.values():
            yield from walk(v)
    elif isinstance(value, list):
        for v in value:
            yield from walk(v)

def strip_locations(v):
    if isinstance(v, dict):
        return {k:strip_locations(x) for k,x in v.items() if k not in ("location","stmt_location","stmt_len")}
    if isinstance(v, list):
        return [strip_locations(x) for x in v]
    return v

def scan(data, kind):
    if not data or b"\x00" in data:
        raise Refusal("empty or binary input")
    try:
        source = data.decode("utf-8")
    except UnicodeError:
        raise Refusal("SQL must be UTF-8") from None
    if SUSPECT.search(source):
        raise Refusal("credential-like literal; private review required")
    clean, keys = [], []
    for line in source.splitlines():
        if line.lstrip().startswith("\\"):
            m = re.fullmatch(r"\\(restrict|unrestrict) ([A-Za-z0-9]+)\s*",line)
            if not m:
                raise Refusal("unapproved psql meta command")
            keys.append(m.groups())
        else:
            clean.append(line)
    if keys and not (len(keys)==2 and keys[0][0]=="restrict" and keys[1]==("unrestrict",keys[0][1])):
        raise Refusal("unbalanced pg_dump restriction")
    try:
        stmts = json.loads(parse_sql_json("\n".join(clean)))["stmts"]
        prologue = json.loads(parse_sql_json("SELECT pg_catalog.set_config('search_path', '', false);"))["stmts"][0]["stmt"]
    except Exception:
        raise Refusal("SQL parse failed; inspect privately") from None
    if not stmts:
        raise Refusal("empty statement set")
    for entry in stmts:
        node = entry["stmt"]
        tag = next(iter(node))
        if tag == "SelectStmt":
            if strip_locations(node)!=strip_locations(prologue):
                raise Refusal("unapproved SELECT")
        elif tag not in ALLOWED:
            raise Refusal("unapproved top-level statement type: "+tag)
        if kind=="roles" and tag not in ROLE_ALLOWED:
            raise Refusal("unexpected non-role statement")
        for obj in walk(node):
            if obj.get("DefElem",{}).get("defname","").lower()=="password":
                raise Refusal("role password option requires removal and review")
    return len(stmts)

def inspect(root):
    results={}
    for name in NAMES:
        data=read_private(root,name)
        results[name]={"sha256":digest(data),"bytes":len(data),"statements":scan(data,name.split(".")[0])}
    return results

def write_private(path,data):
    fd=os.open(path,os.O_WRONLY|os.O_CREAT|os.O_EXCL,0o600)
    with os.fdopen(fd,"wb") as f:
        f.write(data)

def seal(source,destination,source_commit,acquisition_sha,review_ref):
    if not SHA.fullmatch(source_commit) or not HEX.fullmatch(acquisition_sha):
        raise Refusal("invalid acquisition pins")
    if not re.fullmatch(r"[A-Za-z0-9._:/#-]{1,200}",review_ref):
        raise Refusal("invalid non-sensitive review identifier")
    source=private_dir(source)
    results=inspect(source)
    destination=Path(destination).expanduser()
    private_dir(destination.parent)
    destination.mkdir(mode=0o700)
    try:
        for name in NAMES:
            data=read_private(source,name)
            if digest(data)!=results[name]["sha256"]:
                raise Refusal("input changed during sealing")
            write_private(destination/name,data)
        manifest={"format":"noel-development-baseline-v1","purpose":"fictional-development-only",
                  "postgres_major":17,"supabase_cli":"2.116.0","source_commit":source_commit,
                  "acquisition_sha256":acquisition_sha,"review_ref":review_ref,"files":results}
        payload=(json.dumps(manifest,sort_keys=True,indent=2)+"\n").encode()
        write_private(destination/"manifest.json",payload)
        return digest(payload)
    except BaseException:
        shutil.rmtree(destination)
        raise

def verify(root,approved):
    if not HEX.fullmatch(approved):
        raise Refusal("independently approved manifest SHA-256 required")
    root=private_dir(root)
    payload=read_private(root,"manifest.json")
    if digest(payload)!=approved:
        raise Refusal("manifest does not match independent approval")
    try:
        m=json.loads(payload)
        if (m["format"],m["purpose"],m["postgres_major"],m["supabase_cli"])!=("noel-development-baseline-v1","fictional-development-only",17,"2.116.0"):
            raise Refusal("manifest contract mismatch")
        if not SHA.fullmatch(m["source_commit"]) or not HEX.fullmatch(m["acquisition_sha256"]):
            raise Refusal("manifest source pins invalid")
        if m["files"]!=inspect(root):
            raise Refusal("baseline bytes or inspection changed")
    except (KeyError,TypeError,json.JSONDecodeError):
        raise Refusal("invalid manifest") from None
    return m


# A local, non-executing review locator. Counts are safe to share; the
# private report contains line numbers and categories only, never literals.
# These are deliberately broad review cues, not evidence of a secret or
# permission to execute the SQL. Misses and false positives are possible.
REVIEW_PATTERNS = {
    "url_or_connection": re.compile(r"(?i)\b(?:https?|postgres(?:ql)?|amqps?|redis|s3|ftp)://"),
    "uuid_literal": re.compile(r"(?i)\b[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\b"),
    "email_like": re.compile(r"(?i)\b[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}\b"),
    "credential_like": SUSPECT,
    "credential_terms": re.compile(r"(?i)\b(?:password|api[_ -]?key|access[_ -]?token|refresh[_ -]?token|client[_ -]?secret|authorization|bearer|private[_ -]?key|vault\.decrypted_secrets)\b"),
    "external_execution": re.compile(r"(?i)\b(?:net\.http_\w+|http_(?:get|post|put|delete|patch)|dblink\w*|postgres_fdw|pg_net|pg_cron|cron\.schedule\w*|lo_import|lo_export|pg_read_file|pg_read_binary_file|pg_execute_server_program|copy\s+.+\s+program)\b"),
    "platform_customization": re.compile(r"(?i)\b(?:auth|storage|realtime|vault|cron|net)\s*\."),
    "publication_or_subscription": re.compile(r"(?i)\b(?:ALTER|CREATE|DROP)\s+(?:PUBLICATION|SUBSCRIPTION)\b"),
    "long_quoted_token": re.compile(r"""['"][A-Za-z0-9_+/=-]{40,}['"]"""),
}

def review_inventory(root, report):
    root = private_dir(root)
    report = Path(report).expanduser()
    private_dir(report.parent)
    findings = {}
    summary = {}
    for name in NAMES:
        data = read_private(root, name)
        try:
            source = data.decode("utf-8")
        except UnicodeError:
            raise Refusal("SQL must be UTF-8") from None
        categories = {k: [] for k in REVIEW_PATTERNS}
        for number, line in enumerate(source.splitlines(), 1):
            for category, pattern in REVIEW_PATTERNS.items():
                if pattern.search(line):
                    categories[category].append(number)
        findings[name] = categories
        summary[name] = {"sha256": digest(data), "bytes": len(data),
                         "matching_lines": {k: len(v) for k, v in categories.items()}}
    payload = {"format": "noel-development-review-locators-v1",
               "warning": "Review cues only; not a safety or approval verdict.",
               "files": summary, "line_numbers": findings}
    write_private(report, (json.dumps(payload, sort_keys=True, indent=2)+"\n").encode())
    return summary


def main():
    p=argparse.ArgumentParser(description=__doc__)
    sub=p.add_subparsers(dest="command",required=True)
    a=sub.add_parser("inspect"); a.add_argument("directory")
    a=sub.add_parser("review-inventory"); a.add_argument("directory"); a.add_argument("--private-report",required=True)
    a=sub.add_parser("seal"); a.add_argument("source"); a.add_argument("destination")
    a.add_argument("--source-commit",required=True); a.add_argument("--acquisition-sha256",required=True); a.add_argument("--review-ref",required=True)
    a=sub.add_parser("verify"); a.add_argument("directory"); a.add_argument("--approved-manifest-sha256",required=True)
    args=p.parse_args()
    try:
        if args.command=="inspect":
            print(json.dumps(inspect(private_dir(args.directory)),sort_keys=True))
        elif args.command=="review-inventory":
            print(json.dumps(review_inventory(args.directory,args.private_report),sort_keys=True))
        elif args.command=="seal":
            print(seal(args.source,args.destination,args.source_commit,args.acquisition_sha256,args.review_ref))
        else:
            verify(args.directory,args.approved_manifest_sha256)
            print("PASS approved baseline manifest and SQL identities")
    except (Refusal,OSError) as e:
        print("Baseline refused: "+(str(e) if isinstance(e,Refusal) else "private file operation failed"),file=sys.stderr)
        return 1
    return 0

if __name__=="__main__":
    raise SystemExit(main())
