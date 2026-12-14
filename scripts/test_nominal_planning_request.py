import os
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT=Path(__file__).resolve().parents[1]
TITLE="Production schema validation request: Atlas Person/day nominal planning signed current-schema"
FIELDS={
 "diagnostic_scope":"atlas_person_day_nominal_planning_signed_clone_only_v1",
 "release_lane":"atlas","production_target":"zirqkouammpwxlqfbsvf",
 "candidate_sha":"cc2796388bc92542702672a80e82caab54efd306",
 "migration_blob":"8dc3f681dc0e137412afe06eef5f22cbeff51ff2",
 "fixture_blob":"d20e7ae2e3180f65bba3986659b35953a0192d16",
 "proof_blob":"3b7bd03953080605fd4dd5e165e8cee25c81533c"
}

class NominalRequest(unittest.TestCase):
 def run_request(self,fields=FIELDS,actor="optical-lift",extra=""):
    source=(ROOT/".github/workflows/production-schema-clone-validation.yml").read_text()
    start=source.index("          python3 - <<'PY'\n")+len("          python3 - <<'PY'\n")
    end=source.index("\n          PY",start)
    parser="\n".join(line[10:] if line.startswith("          ") else line for line in source[start:end].splitlines())
    with tempfile.TemporaryDirectory() as temporary:
        output=Path(temporary)/"github-output"
        env=dict(os.environ,ISSUE_TITLE=TITLE,ISSUE_BODY="\n".join(f"{k}: {v}" for k,v in fields.items())+extra,
                 REQUEST_ACTOR=actor,REPO_OWNER="optical-lift",GITHUB_OUTPUT=str(output))
        run=subprocess.run(["python3","-c",parser],env=env,capture_output=True,text=True)
        return run,output.read_text() if output.exists() else ""

 def test_exact_request(self):
    r,o=self.run_request()
    self.assertEqual(r.returncode,0,r.stderr)
    self.assertEqual(o,"migration_version=20261214024316\nrelease_lane=atlas\ncandidate_sha="+FIELDS["candidate_sha"]+"\nperson_day_arbitration_probe=1\n")

 def test_wrong_actor_or_pin_refused(self):
    for r,o in [self.run_request(actor="other"),self.run_request(fields=dict(FIELDS,proof_blob="0"*40)),
                self.run_request(extra="\ncandidate_sha: "+"0"*40)]:
        self.assertNotEqual(r.returncode,0)
        self.assertEqual(o,"")

 def test_harness_reuses_signed_runner_and_pins(self):
    shell=(ROOT/"scripts/validate-production-schema-clone.sh").read_text()
    for pin in ("20261213205001", "f99f970a3b25191f06ad764c599e4e646c25e021",
                "20261214024316",FIELDS["candidate_sha"],FIELDS["migration_blob"],FIELDS["fixture_blob"],FIELDS["proof_blob"]):
        self.assertIn(pin,shell)
    self.assertIn("REFUSE nominal planning clone without exact signed witness",shell)
    self.assertIn('python3 "$person_day_proof" --db-url "$database_url"',shell)

 def test_actual_runner_argument_lifecycle(self):
    # Execute the actual argument parser and later initialization block.
    # No hosted credentials, database startup, or migration execution.
    shell=(ROOT/"scripts/validate-production-schema-clone.sh").read_text()
    begin=shell.index('if [[ ! "$version" =~')
    end=shell.index("# HELD exact TWO Anna/field-weeding service-only queue roots;")
    later=shell.index("signed_http_probe=false\n",begin)
    program=shell[:begin]+shell[later:end]+'\nprintf "%s %s %s\\n" "$native_plan_installation_probe" "$cumulative_installation_probe" "$person_day_arbitration_probe"\n'
    for args,want in [
        ([], "false false false"),
        (["--native-plan-installation-probe"], "true false false"),
        (["--cumulative-installation-probe"], "false true false"),
        (["--person-day-arbitration-probe"], "false false true"),
    ]:
        result=subprocess.run(["bash","-c",program,"actual-parser",*args],capture_output=True,text=True)
        self.assertEqual(result.returncode,0,result.stderr)
        self.assertEqual(result.stdout.strip(),want)
    # All three defaults must occur before the parse and exactly once.
    for name in ("native_plan_installation_probe","cumulative_installation_probe","person_day_arbitration_probe"):
        self.assertEqual(shell.count(name+"=false"),1)
        self.assertLess(shell.index(name+"=false"),shell.index('while [ "$#" -gt 0 ]; do'))

 def test_nominal_catalog_diagnostic_is_read_only_and_local(self):
    shell=(ROOT/"scripts/validate-production-schema-clone.sh").read_text()
    begin=shell.index("# Exact nominal planning candidate: read-only catalog diagnostics")
    end=shell.index("# Exact nominal planning clone parity:",begin)
    probe=shell[begin:end]
    self.assertLess(shell.index('phase="candidate validation fixture application"'),begin)
    self.assertLess(end,shell.index('phase="candidate migration application"'))
    self.assertIn('[ "$version" = 20261214024316 ] && [ "$person_day_arbitration_probe" = true ]',probe)
    self.assertIn('127.0.0.1:',probe)
    self.assertIn("BEGIN READ ONLY;",probe)
    self.assertIn("nominal-planning-restored-read-boundary.json",probe)
    for role in ("anon","authenticated","service_role"):
        self.assertIn("has_function_privilege('"+role+"',p.oid,'EXECUTE')",probe)
    for name in ("atlas.personal_day_arbitration_and_fit_self_api_v1",
                 "public.personal_day_arbitration_and_fit_self_api_v1",
                 "atlas.personal_cumulative_planning_evidence_internal_v1",
                 "public.personal_day_commitment_correspondence_self_api_v1"):
        self.assertIn(name,probe)
    for forbidden in ("REVOKE ","GRANT ","CREATE OR REPLACE ","ALTER ROLE "):
        self.assertNotIn(forbidden,probe)

 def test_exact_disposable_wrapper_acl_parity(self):
    from pglast import parse_sql
    shell=(ROOT/"scripts/validate-production-schema-clone.sh").read_text()
    begin=shell.index("# Exact nominal planning clone parity:")
    end=shell.index("# PRE1 TEST ONLY: inspect ALL local Atlas",begin)
    probe=shell[begin:end]
    self.assertLess(shell.index("nominal-planning-restored-read-boundary.json"),begin)
    self.assertLess(end,shell.index('phase="candidate migration application"'))
    self.assertIn('[ "$version" = 20261214024316 ] && [ "$person_day_arbitration_probe" = true ]',probe)
    self.assertIn('127.0.0.1:',probe)
    self.assertIn('PGOPTIONS="-c nominal_planning.disposable_clone=true"',probe)
    sql=(ROOT/"scripts/atlas-nominal-planning-disposable-acl-parity.sql").read_text()
    self.assertEqual(len(parse_sql(sql)),7)
    installed=(ROOT/"supabase/migrations/20261213205001_atlas_person_day_arbitration_v1.sql").read_text()
    expected=[]
    for name,args in (("personal_day_arbitration_and_fit_self_api_v1","date,uuid,integer"),
                      ("personal_day_commitment_correspondence_self_api_v1","date")):
        body=installed.split("CREATE OR REPLACE FUNCTION public."+name+"(",1)[1].split("$function$",2)[1].strip()
        self.assertIn("'"+body+"'",sql)
        expected.append("REVOKE EXECUTE ON FUNCTION public."+name+"("+args+") FROM anon,service_role;")
    self.assertEqual([line for line in sql.splitlines() if line.startswith("REVOKE ")],expected)
    for required in ("current_setting('nominal_planning.disposable_clone',true)",
                     "a.grantee NOT IN (owner_oid,auth_oid,anon_oid,service_oid)",
                     "a.is_grantable","f.proacl::text IS DISTINCT FROM '{postgres=X/postgres}'",
                     "REFUSE nominal planning clone parity postcondition"):
        self.assertIn(required,sql)
    for forbidden in ("GRANT EXECUTE","ALTER ROLE","CREATE OR REPLACE","CASCADE"):
        self.assertNotIn(forbidden,sql)

 def test_signed_nominal_fixture_uses_admitted_decomposed_originals(self):
    import hashlib
    from pglast import parse_sql
    witness=ROOT/"candidates/atlas/atlas_person_day_arbitration_v1/validate_signed_nominal_planning_connection.py"
    data=witness.read_bytes()
    self.assertEqual(hashlib.sha1(b"blob "+str(len(data)).encode()+b"\x00"+data).hexdigest(),FIELDS["proof_blob"])
    source=data.decode()
    compile(source,str(witness),"exec")
    fixture=(ROOT/"validation/fixtures/20261029204551_atlas_work_self_assignment_native_v1.sql").read_bytes()
    self.assertEqual(hashlib.sha1(b"blob "+str(len(fixture)).encode()+b"\x00"+fixture).hexdigest(),"fc8da3d425f2377b51fccfcc2c31d193359219f0")
    suffix=fixture.decode().split("-- Candidate-specific original decomposition is composed onto the existing",1)[1]
    self.assertEqual(len(parse_sql("-- Candidate-specific original decomposition is composed onto the existing"+suffix)),4)
    for identity in ("000000000971","000000000972"):
        self.assertIn(identity,suffix)
        self.assertIn(identity,source)
    setup=source.split("def setup_exact_responsibility_fixture(db):",1)[1].split("def rpc_status",1)[0]
    self.assertIn("work_decomposition_groups",setup)
    self.assertIn("INSERT INTO atlas.organization_memberships",setup)
    self.assertIn("Responsibility must be established by actual signed RPC",setup)
    self.assertIn("Placement must be established by actual signed RPC",setup)
    for forbidden in ("INSERT INTO atlas.work_allocations","INSERT INTO atlas.work_execution_plans","set_config("):
        self.assertNotIn(forbidden,setup)
        self.assertNotIn(forbidden,suffix)
    self.assertIn("Existing owner-authorized responsibility setup must pass: ",source)
    self.assertIn("Signed competing original placement: ",source)
    self.assertIn("Existing authorized date-only writer: ",source)

 def test_execute_actual_witness_fixture_setup(self):
    # Execute the actual helper with the real fixture bytes. No DB, credentials,
    # or external service. Parse the actual emitted transaction, not a copy.
    import runpy
    from unittest.mock import patch
    from pglast import parse_sql
    path=ROOT/"candidates/atlas/atlas_person_day_arbitration_v1/validate_signed_nominal_planning_connection.py"
    namespace=runpy.run_path(str(path),run_name="nominal_fixture_test")
    setup=namespace["setup_exact_responsibility_fixture"]
    seen=[]
    def capture(db,statement):
        self.assertEqual(db,"isolated-mock")
        seen.append(statement)
        if statement.startswith("BEGIN;"):
            statements=parse_sql(statement)
            self.assertEqual(len(statements),9)
            return "COMMIT"
        self.assertTrue(statement.lstrip().lower().startswith("select count(*)"))
        return "2" if "join atlas.work_decomposition_members" in statement else "0"
    with patch.dict(setup.__globals__,{"sql":capture}):
        setup("isolated-mock")
    self.assertEqual(len(seen),5)
    self.assertTrue(seen[1].startswith("BEGIN;\n-- Candidate-specific original decomposition"))
    self.assertTrue(seen[1].endswith("COMMIT;"))
    # The same executable guard must reject tampered bytes before any SQL.
    seen.clear()
    with patch.dict(setup.__globals__,{"sql":capture}), patch("pathlib.Path.read_bytes",return_value=b"tampered"):
        with self.assertRaisesRegex(AssertionError,"Exact released self-assignment fixture required"):
            setup("isolated-mock")
    self.assertEqual(seen,[])
