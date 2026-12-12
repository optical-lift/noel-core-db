#!/usr/bin/env python3
"""Run the disposable fictional Atlas acceptance boundary.

The runner only accepts local disposable service URLs. Production credentials
are rejected before the application or browser process is started.
"""
from __future__ import annotations
import json, os, subprocess, sys, time
from pathlib import Path
FORBIDDEN=("NOEL_CORE_DATABASE_URL","SUPABASE_SERVICE_ROLE_KEY","ATLAS_SOURCE_READ_TOKEN")
def require_isolated_env():
    if os.environ.get("NOEL_CORE_DATABASE_URL") or os.environ.get("SUPABASE_SERVICE_ROLE_KEY"):
        raise RuntimeError("production credential reached fictional runtime")
    url=os.environ.get("ATLAS_DISPOSABLE_SUPABASE_URL","")
    if not url or not url.startswith(("http://127.0.0.1:","http://localhost:")):
        raise RuntimeError("fictional runtime requires a loopback Supabase URL")
    return url
def run(argv, env, **kw):
    return subprocess.run(argv,env=env,check=True,**kw)
def main():
    url=require_isolated_env(); root=Path(os.environ.get("ATLAS_RUNTIME_ROOT","runtime-evidence")); root.mkdir(parents=True,exist_ok=True)
    env=os.environ.copy(); env.pop("NOEL_CORE_DATABASE_URL",None); env.pop("SUPABASE_SERVICE_ROLE_KEY",None); env["NEXT_PUBLIC_SUPABASE_URL"]=url
    env.setdefault("NEXT_PUBLIC_SUPABASE_ANON_KEY",os.environ.get("ATLAS_DISPOSABLE_ANON_KEY",""))
    app=Path(os.environ.get("ATLAS_SOURCE_DIR","atlas-source")); app_url=os.environ.get("ATLAS_APP_URL","http://127.0.0.1:3000")
    if not (app/"package.json").is_file(): raise RuntimeError("exact Atlas checkout is absent")
    proc=subprocess.Popen(["npm","run","start","--","-H","127.0.0.1","-p","3000"],cwd=app,env=env,stdout=(root/"atlas.log").open("w"),stderr=subprocess.STDOUT)
    try:
        deadline=time.time()+90
        import urllib.request
        while time.time()<deadline:
            try:
                with urllib.request.urlopen(app_url,timeout=2) as r:
                    if r.status<500: break
            except Exception: time.sleep(1)
        else: raise RuntimeError("Atlas app did not become ready")
        run(["node",str(Path(__file__).with_name("atlas_fictional_browser_test.mjs"))],env={**env,"ATLAS_APP_URL":app_url,"ATLAS_RUNTIME_ROOT":str(root)},cwd=Path.cwd())
        (root/"runtime-receipt.json").write_text(json.dumps({"contract":"atlas_fictional_runtime_v1","app_url":app_url,"status":"passed","production_credentials":"absent"},sort_keys=True))
    finally:
        proc.terminate(); proc.wait(timeout=15)
if __name__=="__main__": main()
