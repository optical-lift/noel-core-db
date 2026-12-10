"""Verify exact atomic held assembly. Source fragments remain authoritative.
Only transaction separators and install-only custody guards differ.
"""
import argparse
from pathlib import Path
import sys
base = Path(__file__).resolve().parent
names = ["lease_transition_kernel.sql","job_persistence_candidate.sql","job_source_authority_candidate.sql","job_submission_candidate.sql","worker_identity_candidate.sql","worker_recovery_candidate.sql","native_completion_fence_candidate.sql","render_input_validation_candidate.sql","render_intent_persistence_candidate.sql","render_acquisition_candidate.sql","render_atomic_completion_candidate.sql","render_recovery_candidate.sql"]
header = "-- HELD canonical atomic assembly of reviewed outbound worker source tranches.\n-- No live credential, worker enrollment, callback grant, voice or publication.\nBEGIN;\n"
start = "-- Atomic install-only custody; no runtime receives this authority.\nDO $install_writer_begin$\nBEGIN\n IF current_user IS DISTINCT FROM 'postgres' OR session_user IS DISTINCT FROM 'postgres'\n THEN RAISE EXCEPTION 'OUTBOUND_INSTALL_REQUIRES_MIGRATION_OWNER'; END IF;\n IF NOT EXISTS(SELECT 1 FROM pg_roles WHERE rolname='transcript_core_outbound_job_writer_v1'\n AND NOT rolcanlogin AND NOT rolinherit AND NOT rolsuper AND NOT rolcreaterole\n AND NOT rolcreatedb AND NOT rolbypassrls AND NOT rolreplication)\n THEN RAISE EXCEPTION 'OUTBOUND_INSTALL_WRITER_ROLE_MISMATCH'; END IF;\n IF has_schema_privilege('transcript_core_outbound_job_writer_v1','transcript_core','CREATE')\n THEN RAISE EXCEPTION 'OUTBOUND_INSTALL_WRITER_ALREADY_HAS_CREATE'; END IF;\n IF NOT (SELECT rolsuper FROM pg_roles WHERE rolname=current_user) THEN\n  IF (SELECT count(*) FROM pg_auth_members m JOIN pg_roles r ON r.oid=m.roleid\n      WHERE r.rolname='transcript_core_outbound_job_writer_v1')<>1\n   OR NOT EXISTS(SELECT 1 FROM pg_auth_members m JOIN pg_roles r ON r.oid=m.roleid\n      JOIN pg_roles u ON u.oid=m.member JOIN pg_roles g ON g.oid=m.grantor\n      WHERE r.rolname='transcript_core_outbound_job_writer_v1' AND u.rolname='postgres'\n      AND g.rolname<>'postgres' AND g.rolsuper AND m.admin_option AND NOT m.set_option AND NOT m.inherit_option)\n   OR pg_has_role('postgres','transcript_core_outbound_job_writer_v1','SET')\n   OR pg_has_role('postgres','transcript_core_outbound_job_writer_v1','USAGE')\n  THEN RAISE EXCEPTION 'OUTBOUND_INSTALL_CREATOR_EDGE_MISMATCH'; END IF;\n  EXECUTE 'GRANT transcript_core_outbound_job_writer_v1 TO postgres WITH SET TRUE, INHERIT TRUE GRANTED BY postgres';\n  IF (SELECT count(*) FROM pg_auth_members m JOIN pg_roles r ON r.oid=m.roleid\n      WHERE r.rolname='transcript_core_outbound_job_writer_v1')<>2\n   OR NOT EXISTS(SELECT 1 FROM pg_auth_members m JOIN pg_roles r ON r.oid=m.roleid\n      JOIN pg_roles u ON u.oid=m.member JOIN pg_roles g ON g.oid=m.grantor\n      WHERE r.rolname='transcript_core_outbound_job_writer_v1' AND u.rolname='postgres'\n      AND g.rolname='postgres' AND NOT m.admin_option AND m.set_option AND m.inherit_option)\n  THEN RAISE EXCEPTION 'OUTBOUND_INSTALL_TEMPORARY_EDGE_MISMATCH'; END IF;\n END IF;\nEND $install_writer_begin$;\nGRANT CREATE ON SCHEMA transcript_core TO transcript_core_outbound_job_writer_v1;\n"
worker = "DO $install_worker_schema_begin$\nBEGIN\n IF has_schema_privilege('transcript_core_outbound_job_writer_v1','transcript_core_worker_v1','CREATE')\n THEN RAISE EXCEPTION 'OUTBOUND_INSTALL_WORKER_SCHEMA_ALREADY_WRITABLE'; END IF;\nEND $install_worker_schema_begin$;\nGRANT CREATE ON SCHEMA transcript_core_worker_v1 TO transcript_core_outbound_job_writer_v1;\n"
end = "-- Revoke before the one COMMIT. Any exception rolls back the entire install.\nREVOKE CREATE ON SCHEMA transcript_core,transcript_core_worker_v1 FROM transcript_core_outbound_job_writer_v1;\nDO $install_writer_end$\nBEGIN\n IF NOT (SELECT rolsuper FROM pg_roles WHERE rolname=current_user) THEN\n  EXECUTE 'REVOKE transcript_core_outbound_job_writer_v1 FROM postgres GRANTED BY postgres';\n  IF (SELECT count(*) FROM pg_auth_members m JOIN pg_roles r ON r.oid=m.roleid\n      WHERE r.rolname='transcript_core_outbound_job_writer_v1')<>1\n   OR NOT EXISTS(SELECT 1 FROM pg_auth_members m JOIN pg_roles r ON r.oid=m.roleid\n      JOIN pg_roles u ON u.oid=m.member JOIN pg_roles g ON g.oid=m.grantor\n      WHERE r.rolname='transcript_core_outbound_job_writer_v1' AND u.rolname='postgres'\n      AND g.rolname<>'postgres' AND g.rolsuper AND m.admin_option AND NOT m.set_option AND NOT m.inherit_option)\n   OR pg_has_role('postgres','transcript_core_outbound_job_writer_v1','SET')\n   OR pg_has_role('postgres','transcript_core_outbound_job_writer_v1','USAGE')\n  THEN RAISE EXCEPTION 'OUTBOUND_INSTALL_CREATOR_EDGE_NOT_RESTORED'; END IF;\n END IF;\n IF has_schema_privilege('transcript_core_outbound_job_writer_v1','transcript_core','CREATE')\n OR has_schema_privilege('transcript_core_outbound_job_writer_v1','transcript_core_worker_v1','CREATE')\n OR has_function_privilege('transcript_core_private_callback_executor_v1',\n 'transcript_core_callback_v1.private_complete_outbound_listening_v1(uuid,uuid,integer,uuid,text,jsonb,jsonb,jsonb,uuid,integer,uuid,jsonb)','EXECUTE')\n THEN RAISE EXCEPTION 'OUTBOUND_INSTALL_AUTHORITY_NOT_RESTORED'; END IF;\nEND $install_writer_end$;\n"
expected = header
for name in names:
    body = "\n".join(line for line in (base/name).read_text().split("\n") if line not in ("BEGIN;", "COMMIT;"))
    if name == "worker_identity_candidate.sql":
        anchor = "CREATE SCHEMA transcript_core_worker_v1;\n"
        assert body.count(anchor) == 1
        body = body.replace(anchor, anchor+worker)
    expected += "\n-- Exact stage: "+name+"\n"+body+"\n"
    if name == "job_persistence_candidate.sql":
        expected += start
expected += "\n"+end+"COMMIT;\n"
assert (base/"canonical_outbound_worker_candidate.sql").read_text() == expected
assert expected.splitlines().count("BEGIN;") == expected.splitlines().count("COMMIT;") == 1
parser = argparse.ArgumentParser()
parser.add_argument("--rollback-only", action="store_true")
args = parser.parse_args()
if args.rollback_only:
    sys.stdout.write(expected[:-len("COMMIT;\n")]+(base/"canonical_outbound_worker_postconditions.sql").read_text()+"\nROLLBACK;\n")
else:
    print("PASS exact atomic outbound package, stage identity and install-only privilege guards")
