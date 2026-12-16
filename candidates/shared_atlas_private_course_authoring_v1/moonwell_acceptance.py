#!/usr/bin/env python3
"""Local-only adapter for the established sealed-baseline Moonwell clone harness.

No hosted credentials, production access, deployment, or persistent runtime
changes. Exact candidate/overlay source and independently approved baseline
are required. This file does not create a new validation workflow.
"""
import argparse, hashlib, importlib.metadata, json, os, re, shlex, shutil
import subprocess, sys, tempfile
from pathlib import Path

BASE = "31a0d993e943be7516444f87e3d27ca6ae9c0c8d"
CANDIDATE = "fab6d909cef107439a0f6f3eb736479d66d1d9cf"
DIR = "candidates/shared_atlas_private_course_authoring_v1/"
HARNESS = "scripts/validate-production-schema-clone.sh"
HOUSE = "supabase/migrations/20261214220051_shared_atlas_operational_household_course_extensions_v1.sql"
ASSIGN = "supabase/migrations/20261215001308_shared_atlas_operational_personal_assignments_v1.sql"
SQL = {
    "native_cores.sql": "a5811b26e8ebd8752313d5305d9f4470976a56c8",
    "management_cores.sql": "abdcf580060dc9693e373890530c2c427f6d0a9b",
    "delegated_authoring.sql": "99c2a0099d30dc4649ace34d88fbdadd951d5965",
}
DRIVER = "validate_full_authoring_local.py"
DRIVER_BLOB = "fbc81fe0ba57cd14b6b75ac01bb65ae29d173aa2"
BASE_PINS = {
    HARNESS: "1c9939162961a16a19ef0d20ed6ff10a6379d88a",
    "scripts/check-migration-release-lane.sh": "83c519fd4ce1551dbc81ee1161ef314511077571",
    "scripts/noel_dev_baseline.py": "6a9a732da91f6d99a5a481f6995bc29ef535785c",
    "scripts/validate-atlas-c1-signed-http.py": "1b82e698705e473280f1fc55b0e762bce243effb",
    HOUSE: "2e6500b007f1ce448f8eb9316a29dfa49e3c7f61",
    ASSIGN: "452f4cad469dfe1cbd60c676dc053340088fd94d",
}
ORIGINS = {
    "https://github.com/optical-lift/noel-core-db",
    "https://github.com/optical-lift/noel-core-db.git",
    "git@github.com:optical-lift/noel-core-db",
    "git@github.com:optical-lift/noel-core-db.git",
    "ssh://git@github.com/optical-lift/noel-core-db.git",
    "ssh://git@github.com/optical-lift/noel-core-db",
}
FORBIDDEN = "NOEL_CORE_DATABASE_URL DATABASE_URL SUPABASE_DB_URL SUPABASE_ACCESS_TOKEN SUPABASE_SERVICE_ROLE_KEY SUPABASE_SECRET_KEY SUPABASE_URL SUPABASE_ANON_KEY SUPABASE_PUBLISHABLE_KEY PGHOST PGHOSTADDR PGPORT PGDATABASE PGUSER PGPASSWORD PGPASSFILE PGSERVICE PGSERVICEFILE PGOPTIONS DOCKER_HOST".split()
VERSION = "20261215235959"  # scratch identifier only; never a migration registration
EXPECTED = "PASS signed full private Course authoring across existing and newly created originals; exact revision, provenance, isolation and revocation\n"

def require(ok, message):
    if not ok:
        raise RuntimeError(message)

def capture(*argv):
    return subprocess.check_output(argv, text=True, stderr=subprocess.DEVNULL).strip()

def git(root, *argv):
    return capture("git", "-C", str(root), *argv)

def blob(data):
    return hashlib.sha1(b"blob " + str(len(data)).encode() + b"\0" + data).hexdigest()

def sha(data):
    return hashlib.sha256(data).hexdigest()

def pinned(root, commit, path, expected):
    data = subprocess.check_output(["git", "-C", str(root), "show", commit + ":" + path])
    require(blob(data) == expected, "Source pin mismatch: " + path)
    return data

def replace_once(source, old, new):
    require(source.count(old) == 1, "Existing harness seam absent or ambiguous: " + old[:60])
    return source.replace(old, new, 1)

def locate(explicit):
    roots = [Path(explicit).expanduser()] if explicit else []
    if not explicit:
        home = Path.home() / "Development" / "AtlasConnector"
        if home.is_dir():
            roots = sorted(home.iterdir())
    found = []
    for root in roots:
        if not root.is_dir():
            continue
        try:
            if git(root, "remote", "get-url", "origin").rstrip("/") in ORIGINS:
                found.append(root.resolve())
        except subprocess.CalledProcessError:
            pass
    require(found, "No existing authorized Noel checkout in ~/Development/AtlasConnector; use --noel with its path")
    return next((p for p in found if git(p, "rev-parse", "HEAD") == BASE), found[0])

def exact_commit(root, commit):
    if subprocess.run(["git", "-C", str(root), "cat-file", "-e", commit + "^{commit}"],
                      stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode:
        subprocess.run(["git", "-C", str(root), "fetch", "--no-tags", "--no-write-fetch-head",
                        "--no-recurse-submodules", "origin", commit], check=True)
    require(git(root, "rev-parse", commit + "^{commit}") == commit, "Unexpected Git commit")

# Reuse the existing Moonwell disposable-port procedure, not the shared
# persistent runtime. Supabase's own harness retains ownership of cleanup.
PORT_HOOK = r'''
python3 - "$project_dir/supabase/config.toml" "$local_database_port" <<'PY_COURSE_PORTS'
from pathlib import Path
import random,re,socket,sys
p=Path(sys.argv[1]); occupied={int(sys.argv[2]),55321,54321,54322,55322,57421,57422}; sockets=[]
def free_port():
    for n in random.SystemRandom().sample(range(38000,61000),1024):
        if n in occupied: continue
        s=socket.socket()
        try: s.bind(('0.0.0.0',n))
        except OSError: s.close();continue
        occupied.add(n);sockets.append(s);return n
    raise RuntimeError('No isolated port available')
section='';out=[];api_found=False
for line in p.read_text().splitlines(keepends=True):
    m=re.match(r'^\s*\[([^]]+)\]\s*$',line)
    if m:section=m.group(1)
    m=re.match(r'^(\s*)(port|shadow_port|inspector_port|smtp_port|pop3_port|vector_port)\s*=\s*\d+\s*$',line)
    if m and not(section=='db' and m.group(2)=='port'):
        if section=='api' and m.group(2)=='port':api_found=True
        line=f'{m.group(1)}{m.group(2)} = {free_port()}\n'
    out.append(line)
assert api_found,'API port not found'
p.write_text(''.join(out))
for s in sockets:s.close()
PY_COURSE_PORTS
'''

def build_harness(source, base, inputs, driver):
    q = lambda name: shlex.quote(str(inputs / name))
    source = replace_once(source, 'repo_root="$(cd "$(dirname "' + '$' + '{BASH_SOURCE[0]}")/.." && pwd)"',
                          'repo_root=' + shlex.quote(str(base)))
    seam = 'database_url="postgresql://postgres:postgres@127.0.0.1:' + '$' + '{local_database_port}/postgres"\n'
    source = replace_once(source, seam, seam + PORT_HOOK)
    source = replace_once(source, '    supabase db start >"$startup_log" 2>&1',
                          '    supabase start -x realtime,storage-api,imgproxy,mailpit,postgres-meta,studio,edge-runtime,logflare,vector,supavisor >"$startup_log" 2>&1')
    prereq = '''phase="local exact Course authoring prerequisites"
[[ "$database_url" =~ ^postgresql://postgres:postgres@127[.]0[.]0[.]1:[0-9]+/postgres$ ]]
(( local_database_port >= 38000 && local_database_port <= 60999 ))
[ "$(psql "$database_url" -X -Atqc "SELECT NOT EXISTS(SELECT 1 FROM auth.users) AND NOT EXISTS(SELECT 1 FROM atlas.teaching_courses) AND NOT EXISTS(SELECT 1 FROM atlas.delegated_agent_authorizations) AND NOT EXISTS(SELECT 1 FROM atlas.agent_command_definitions WHERE command_key IN ('operational.context.discover','personal.household.members.read','personal.assignment.people.read'))")" = t ]
psql "$database_url" -X -v ON_ERROR_STOP=1 -f '''+q("task-prefix.sql")+''' >"$artifacts_dir/task-prefix.log" 2>&1
psql "$database_url" -X -v ON_ERROR_STOP=1 -f '''+q("household-course.sql")+''' >"$artifacts_dir/household-course.log" 2>&1
psql "$database_url" -X -v ON_ERROR_STOP=1 -f '''+q("personal-assignments.sql")+''' >"$artifacts_dir/personal-assignments.log" 2>&1
[ "$(psql "$database_url" -X -Atqc "SELECT count(*) FROM atlas.agent_command_definitions WHERE command_key='operational.context.discover' OR command_key LIKE 'personal.task.%' OR command_key IN ('personal.household.members.read','personal.household.member.upsert','teaching.private.course.catalog','teaching.private.course.create') OR command_key LIKE 'personal.assignment.%'")" = 16 ]
echo 'PASS exact released operational prerequisites'
'''
    seam = 'phase="baseline domain schema lint"\nrun_lint baseline\n'
    source = replace_once(source, seam, prereq + "\n" + seam)
    hook = '''phase="signed full Course authoring acceptance"
cd "$project_dir"
[[ "$database_url" =~ ^postgresql://postgres:postgres@127[.]0[.]0[.]1:[0-9]+/postgres$ ]]
psql "$database_url" -X -v ON_ERROR_STOP=1 -c "NOTIFY pgrst, 'reload schema'" >"$artifacts_dir/course-reload.log" 2>&1
'''+shlex.quote(sys.executable)+" "+shlex.quote(str(driver))+''' --db-url "$database_url" --output "$artifacts_dir/signed-course-receipt.txt" >"$artifacts_dir/signed-course.log" 2>&1
test -s "$artifacts_dir/signed-course-receipt.txt"
grep -Fxq '''+shlex.quote(EXPECTED.rstrip("\n"))+''' "$artifacts_dir/signed-course-receipt.txt"
'''
    seam = 'phase="local database advisors"\n'
    return replace_once(source, seam, hook + "\n" + seam)

def main():
    os.umask(0o077)
    sys.dont_write_bytecode = True
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--private-root", required=True)
    p.add_argument("--manifest", required=True)
    p.add_argument("--prefix-sha256", required=True)
    p.add_argument("--noel")
    args = p.parse_args()
    require(not any(os.environ.get(k) for k in FORBIDDEN), "Inherited hosted/libpq/Docker setting; use a clean local Terminal")
    for name in ("git","psql","supabase","docker","bash","python3"):
        require(shutil.which(name), name + " required")
    require(capture("supabase","--version").splitlines()[-1] == "2.116.0", "Previously approved Supabase CLI 2.116.0 required")
    require(capture("docker","context","inspect","--format","{{.Endpoints.docker.Host}}").startswith("unix:///"), "Local Docker Unix socket required")
    subprocess.run(["docker","info"],stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL,check=True)
    root=Path(args.private_root).expanduser().resolve()
    parent=root/"connector-scratch"; baseline=root/"sealed-baseline-v3"
    origin=locate(args.noel)
    for commit in (BASE,CANDIDATE):
        exact_commit(origin,commit)
    try: version=importlib.metadata.version("pglast")
    except importlib.metadata.PackageNotFoundError: version=None
    if version!="8.7":
        for folder in (parent,root,origin.parent,origin):
            py=folder/".acceptance-venv/bin/python"
            if py.is_file() and subprocess.run([str(py),"-c",'import importlib.metadata; assert importlib.metadata.version("pglast")=="8.7"'],stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL).returncode==0:
                os.execv(str(py),[str(py),str(Path(__file__).resolve()),*sys.argv[1:]])
        raise RuntimeError("Existing pglast 8.7 acceptance venv required")
    # Use an unchanged historical worktree when available; otherwise one
    # detached worktree in the existing private scratch area, never a reset.
    require(parent.is_dir() and not parent.is_symlink(), "Existing private connector-scratch required")
    require(parent.stat().st_mode & 0o077 == 0, "Private scratch must not allow group/other access")
    prefix=parent/"task-prefix.sql"
    require(prefix.is_file() and not prefix.is_symlink() and sha(prefix.read_bytes())==args.prefix_sha256, "Approved Task prefix digest mismatch")
    work=Path(tempfile.mkdtemp(prefix="course-authoring-3915-",dir=parent))
    inputs=work/"inputs";inputs.mkdir(mode=0o700)
    logs=work/"diagnostics";logs.mkdir(mode=0o700)
    tmp=work/"tmp";tmp.mkdir(mode=0o700)
    base=origin;owned_checkout=False
    receipt={"candidate":CANDIDATE,"baselineHarness":BASE,"baselineManifest":args.manifest,
             "prefixSha256":args.prefix_sha256,"status":"preparing","sourcePins":SQL,"signedDriver":DRIVER_BLOB}
    def save():
        (work/"receipt.json").write_text(json.dumps(receipt,indent=2)+"\n")
    try:
        if git(origin,"rev-parse","HEAD")!=BASE or git(origin,"status","--porcelain","--untracked-files=no"):
            base=work/"baseline-source"
            subprocess.run(["git","-C",str(origin),"worktree","add","--detach",str(base),BASE],check=True)
            owned_checkout=True
        require(git(base,"rev-parse","HEAD")==BASE and not git(base,"status","--porcelain","--untracked-files=no"),"Baseline checkout not exact and clean")
        files={name:pinned(base,BASE,name,digest) for name,digest in BASE_PINS.items()}
        for name,data in files.items():
            require((base/name).read_bytes()==data,"Baseline worktree drift: "+name)
        sys.path.insert(0,str(base/"scripts"))
        from noel_dev_baseline import verify, private_dir
        private_dir(parent);verify(baseline,args.manifest)
        candidate=b"".join(pinned(origin,CANDIDATE,DIR+name,digest) for name,digest in SQL.items())
        driver_data=pinned(origin,CANDIDATE,DIR+DRIVER,DRIVER_BLOB)
        compile(driver_data,DRIVER,"exec")
        candidate_name=VERSION+"_shared_private_course_authoring_LOCAL_ONLY.sql"
        for name,data in (("roles.sql",(baseline/"roles.sql").read_bytes()),
                          ("schema.sql",(baseline/"schema.sql").read_bytes()),
                          ("task-prefix.sql",prefix.read_bytes()),
                          ("household-course.sql",files[HOUSE]),
                          ("personal-assignments.sql",files[ASSIGN]),(candidate_name,candidate)):
            (inputs/name).write_bytes(data)
        driver=inputs/DIR/DRIVER
        driver.parent.mkdir(parents=True,mode=0o700)
        driver.write_bytes(driver_data)
        (inputs/"scripts").symlink_to(base/"scripts",target_is_directory=True)
        local=work/"local-clone-harness.sh"
        local.write_text(build_harness(files[HARNESS].decode(),base,inputs,driver))
        subprocess.run(["bash","-n",str(local)],check=True)
        env={**os.environ,"TMPDIR":str(tmp),"PATH":str(Path(sys.executable).parent)+os.pathsep+os.environ.get("PATH",""),"PYTHONDONTWRITEBYTECODE":"1"}
        cmd=["bash",str(local),"--migration-version",VERSION,"--release-lane","shared",
             "--candidate-migration",str(inputs/candidate_name),"--roles-dump",str(inputs/"roles.sql"),
             "--schema-dump",str(inputs/"schema.sql"),"--artifacts-dir",str(logs)]
        receipt["status"]="running";receipt["candidateSha256"]=sha(candidate);save()
        print("PASS pinned source and reviewed baseline; starting disposable signed Course acceptance",flush=True)
        with (work/"harness.log").open("w") as log:
            result=subprocess.run(cmd,cwd=base,env=env,stdout=log,stderr=subprocess.STDOUT)
        receipt["exitCode"]=result.returncode
        require(result.returncode==0,"Signed acceptance failed; private diagnostics retained at "+str(work))
        signed=logs/"signed-course-receipt.txt"
        require(signed.is_file() and signed.read_text()==EXPECTED,"Missing exact signed Course receipt")
        receipt["status"]="passed";receipt["receiptSha256"]=sha(signed.read_bytes())
        print(EXPECTED.rstrip("\n"))
        print("Private receipt:",work/"receipt.json")
    except BaseException:
        receipt["status"]="failed"
        raise
    finally:
        save()
        shutil.rmtree(inputs,ignore_errors=True)
        shutil.rmtree(tmp,ignore_errors=True)
        if owned_checkout:
            subprocess.run(["git","-C",str(origin),"worktree","remove",str(base)],check=False)
        if receipt["status"]!="passed":
            print("FAIL — private receipt and diagnostics:",work,flush=True)

if __name__=="__main__":
    main()
