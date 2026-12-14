"""Credential-free isolated PostgreSQL ACL parity witness; never a linked database."""
import os
from pathlib import Path
import subprocess

ROOT = Path(__file__).resolve().parents[1]
PARITY = ROOT / "scripts/atlas-nominal-planning-disposable-acl-parity.sql"
INSTALLED = ROOT / "supabase/migrations/20261213205001_atlas_person_day_arbitration_v1.sql"
env = dict(os.environ, PGHOST="127.0.0.1", PGPORT="55497", PGUSER="postgres",
           PGDATABASE="postgres", PGPASSWORD="nominal-fixture-only")
env.pop("PGOPTIONS", None)

def run(sql=None, parity=False, flag=False, expected=True):
    e = dict(env)
    if flag:
        e["PGOPTIONS"] = "-c nominal_planning.disposable_clone=true"
    args = ["psql", "-X", "-qAt", "-v", "ON_ERROR_STOP=1"]
    args += ["-f", str(PARITY)] if parity else ["-c", sql]
    p = subprocess.run(args, env=e, text=True, capture_output=True)
    assert (p.returncode == 0) == expected, p.stdout + p.stderr
    return p.stdout.strip() if expected else p.stderr

fit = "public.personal_day_arbitration_and_fit_self_api_v1(date,uuid,integer)"
corr = "public.personal_day_commitment_correspondence_self_api_v1(date)"
private_fit = "atlas.personal_day_arbitration_and_fit_self_api_v1(date,uuid,integer)"
private_load = "atlas.personal_cumulative_planning_evidence_internal_v1(date,uuid)"
run("""
CREATE ROLE anon;
CREATE ROLE authenticated;
CREATE ROLE service_role;
CREATE ROLE unexpected_reader;
CREATE SCHEMA atlas;
CREATE FUNCTION atlas.personal_day_arbitration_and_fit_self_api_v1(date,uuid,integer)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO ''
AS 'SELECT NULL::jsonb';
CREATE FUNCTION atlas.personal_day_commitment_correspondence_self_api_v1(date)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO ''
AS 'SELECT NULL::jsonb';
CREATE FUNCTION atlas.personal_cumulative_planning_evidence_internal_v1(date,uuid)
RETURNS jsonb LANGUAGE sql STABLE SET search_path TO '' AS 'SELECT NULL::jsonb';
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA atlas FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION public.nominal_unrelated_fixture() RETURNS int LANGUAGE sql AS 'SELECT 1';
GRANT EXECUTE ON FUNCTION public.nominal_unrelated_fixture() TO anon,service_role;
""")
installed = INSTALLED.read_text()
for name in ("personal_day_arbitration_and_fit_self_api_v1",
             "personal_day_commitment_correspondence_self_api_v1"):
    prefix = "CREATE OR REPLACE FUNCTION public." + name + "("
    run(prefix + installed.split(prefix, 1)[1].split("$function$;", 1)[0] + "$function$;")
for sig in (fit,corr):
    run(f"REVOKE ALL ON FUNCTION {sig} FROM PUBLIC; GRANT EXECUTE ON FUNCTION {sig} TO anon,authenticated,service_role;")

def grants(sig):
    return run("SELECT concat_ws(',',has_function_privilege('anon',"+
        f"'{sig}','EXECUTE'),has_function_privilege('authenticated','{sig}','EXECUTE'),"+
        f"has_function_privilege('service_role','{sig}','EXECUTE'));")

assert grants(fit) == grants(corr) == "t,t,t"
assert "outside disposable clone" in run(parity=True, expected=False)
assert grants(fit) == "t,t,t"
run(f"GRANT EXECUTE ON FUNCTION {fit} TO unexpected_reader;")
assert "unexpected wrapper source or ACL" in run(parity=True,flag=True,expected=False)
assert grants(fit) == grants(corr) == "t,t,t"
run(f"REVOKE EXECUTE ON FUNCTION {fit} FROM unexpected_reader;")
run(f"GRANT EXECUTE ON FUNCTION {private_load} TO authenticated;")
assert "unexpected private ACL" in run(parity=True,flag=True,expected=False)
assert grants(fit) == grants(corr) == "t,t,t"
run(f"REVOKE EXECUTE ON FUNCTION {private_load} FROM authenticated;")
assert "PASS exact nominal planning disposable public wrapper ACL parity" in run(parity=True,flag=True)
assert grants(fit) == grants(corr) == "f,t,f"
assert grants(private_fit) == grants(private_load) == "f,f,f"
assert grants("public.nominal_unrelated_fixture()") == "t,t,t"
assert "PASS exact nominal planning disposable public wrapper ACL parity" in run(parity=True,flag=True)
print("PASS real PostgreSQL: exact clone ACL repair, fail-closed guards, idempotence and unrelated grant preservation")
