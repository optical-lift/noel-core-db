from pathlib import Path
import re
import unittest

from pglast import parse_sql


ROOT = Path(__file__).resolve().parents[1]
CANDIDATE = ROOT / "candidates/radio_publication_circulation_v1/radio_publication_circulation_candidate.sql"
OPERATOR = ROOT / "candidates/radio_publication_circulation_v1/radio_station_establishment_offer_candidate.sql"
POSTCONDITIONS = ROOT / "candidates/radio_publication_circulation_v1/radio_publication_circulation_postconditions.sql"


class RadioPublicationSourceContract(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.sql = CANDIDATE.read_text(encoding="utf-8")
        cls.operator = OPERATOR.read_text(encoding="utf-8")
        cls.postconditions = POSTCONDITIONS.read_text(encoding="utf-8")

    def test_online_release_exact_transaction_and_postconditions(self):
        import hashlib
        from pglast import ast
        source = (CANDIDATE.parent / "radio_online_release_candidate.sql").read_bytes()
        self.assertTrue(source.startswith(b"BEGIN;\n"))
        self.assertTrue(source.endswith(b"COMMIT;\n"))
        body = source[len(b"BEGIN;\n"):-len(b"COMMIT;\n")]
        self.assertEqual(hashlib.sha1(b"blob "+str(len(body)).encode()+b"\0"+body).hexdigest(),"e9c3e7c4a9ca05d89adc047417581ce1b766953d")
        parsed = parse_sql(source.decode())
        transactions = [i for i,statement in enumerate(parsed) if isinstance(statement.stmt,ast.TransactionStmt)]
        self.assertEqual(transactions,[0,len(parsed)-1])
        post = (CANDIDATE.parent / "radio_online_release_postconditions.sql").read_text()
        self.assertGreater(len(parse_sql(post)),0)
        functions = re.findall(r"CREATE (?:OR REPLACE )?FUNCTION (public\.titus_[a-z0-9_]+)\((.*?)\)\s*RETURNS",body.decode(),re.S|re.I)
        expected = {name+"("+",".join(part.split()[1] for part in args.split(",") if part.strip())+")" for name,args in functions}
        actual = set(re.findall(r"'(public\.titus_[a-z0-9_]+\([^']*\))'",post.split("DO $radio_online_release$",1)[1]))
        self.assertEqual(expected,actual)
        self.assertEqual(len(actual),24)

    def test_postgresql_outer_sql_parses(self):
        self.assertGreater(len(parse_sql(self.sql)), 0)

    def test_clone_postconditions_parse(self):
        self.assertGreater(len(parse_sql(self.postconditions)), 0)

    def test_canonical_candidate_is_exact_component_package(self):
        component_names = (
            "titus_account_context_candidate.sql",
            "titus_institution_account_admission_issuer_candidate.sql",
            "radio_subscribed_station_collection_candidate.sql",
            "radio_station_establishment_offer_candidate.sql",
            "radio_subscription_disposition_candidate.sql",
            "radio_subscription_recipient_candidate.sql",
            "radio_operator_workspace_candidate.sql",
            "radio_publication_circulation_component.sql",
        )
        package = (chr(10) * 2).join(
            f"-- Extracted source component {index}: {name}" + chr(10)
            + (ROOT / "candidates/radio_publication_circulation_v1" / name).read_text(encoding="utf-8")
            for index, name in enumerate(component_names, start=1)
        )
        self.assertEqual(self.sql, package)

    def test_reuses_canonical_wnph_identity_without_new_work_or_edition_registry(self):
        for relation in (
            "wnph.historical_works",
            "wnph.expressions",
            "wnph.manifestations",
            "wnph.expression_manifestations",
        ):
            self.assertIn(relation, self.sql)
        self.assertNotRegex(self.sql, r"CREATE\s+TABLE\s+titus\.(?:radio_)?(?:works|editions)\b")

    def test_publication_requires_separate_scoped_rights_and_verified_receipt(self):
        for required in (
            "wnph.rights_components",
            "permitted_operations",
            "'private_catalog'=ANY(r.permitted_operations)",
            "'private_stream'=ANY(r.permitted_operations)",
            "readback_sha256",
            "artifact_sha256=a.readback_sha256",
            "verification_receipt_sha256",
            "titus.radio_verified_artifact_admissions_v1",
        ):
            self.assertIn(required, self.sql)

    def test_staging_is_not_publication_and_publish_is_atomic_receipt(self):
        self.assertIn("titus.radio_publication_staging_v1", self.sql)
        self.assertIn("titus.radio_publication_receipts_v1", self.sql)
        self.assertIn("public.titus_radio_stage_edition_self_api_v1", self.sql)
        self.assertIn("public.titus_radio_publish_edition_self_api_v1", self.sql)
        self.assertRegex(self.sql, r"staging_id uuid NOT NULL UNIQUE")
        self.assertIn("'published',true", self.sql)
        self.assertIn("titus.radio_publication_receipts_v1", self.sql[self.sql.index("FUNCTION public.titus_radio_catalog_self_api_v1"):])

    def test_operator_scope_is_operation_specific(self):
        self.assertIn("'stage_edition','publish_edition'", self.operator)
        self.assertIn("p_operation=ANY(r.permitted_operations)", self.operator)

    def test_private_tables_remain_closed_and_originals_immutable(self):
        self.assertGreaterEqual(self.sql.count("ENABLE ROW LEVEL SECURITY"), 4)
        self.assertGreaterEqual(self.sql.count("REVOKE ALL ON titus."), 4)
        self.assertGreaterEqual(self.sql.count("BEFORE UPDATE OR DELETE"), 4)
        self.assertIn("TO authenticated", self.sql)

    def test_private_delivery_and_progress_are_per_request_and_entitlement_bound(self):
        for required in (
            "titus.radio_publication_entitled_self_v1",
            "public.titus_radio_authorize_playback_self_api_v1",
            "public.titus_radio_authorize_written_read_self_api_v1",
            "titus.radio_private_artifact_storage_access_self_v1",
            "radio_published_private_artifact_read_v1",
            "public.titus_radio_listening_cursor_self_api_v1",
            "'isPlaybackEvidence',false",
            "PRIMARY KEY(person_id,edition_id)",
            "edition_key:=(e->>'editionId')::uuid",
            "WHERE person_id=actor AND edition_id=edition_key",
            "asset.storage_bucket='generated-renders'",
            "asset.content_hash=a.artifact_sha256",
        ):
            self.assertIn(required, self.sql)

    def test_extraction_does_not_import_unrelated_course_candidate(self):
        self.assertNotRegex(self.sql, r"CREATE\s+TABLE\s+titus\.(?:course_|curriculum_)")
        self.assertNotIn("person_first_candidate", self.sql)
        self.assertNotIn("CREATE TABLE wnph.historical_works", self.sql)
        self.assertNotIn("CREATE TABLE transcript_core.delivery_package_artifacts", self.sql)
        self.assertNotIn("CREATE TABLE ledger.ledgers", self.sql)
        self.assertNotIn("CREATE TABLE reality.entities", self.sql)

    def test_retired_uninstalled_radio_migration_cannot_be_released(self):
        import hashlib
        import json
        record = json.loads((ROOT / "custody/radio-uninstalled-migration-disposition-v1.json").read_text())
        self.assertEqual(record["originalVersion"], "20261214020139")
        self.assertEqual(record["disposition"], "retired_uninstalled_do_not_release")
        self.assertFalse((ROOT / record["originalMigrationPath"]).exists())
        self.assertFalse((ROOT / record["originalValidationPath"]).exists())
        def blob(p):
            body = p.read_bytes()
            return hashlib.sha1(b"blob "+str(len(body)).encode()+bytes([0])+body).hexdigest()
        self.assertEqual(blob(ROOT / record["preservedOriginalCandidatePath"]), record["originalMigrationBlob"])
        self.assertEqual(blob(ROOT / record["preservedOriginalPostconditionsPath"]), record["originalValidationBlob"])
        self.assertEqual(blob(ROOT / record["replacementCandidatePath"]), record["replacementCandidateBlob"])
        files = list(ROOT.glob("supabase/migrations/*_radio_publication_circulation_v1.sql"))
        self.assertLessEqual(len(files), 1)
        for f in files:
            self.assertNotEqual(f.name[:14], record["originalVersion"])
            self.assertEqual(blob(f), record["replacementCandidateBlob"])

    def test_signed_journey_import_and_loopback_boundary(self):
        import importlib.util
        spec = importlib.util.spec_from_file_location("radio_signed_journey", ROOT / "scripts/validate-radio-publication-signed-http.py")
        mod = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(mod)
        for remote in ("https://127.0.0.1:54321", "http://example.invalid:54321",
                       "http://localhost:54321", "http://127.0.0.1:54321/path",
                       "http://127.0.0.1:54321?target=hosted"):
            with self.assertRaises(AssertionError):
                mod.LocalHTTP(remote, "fixture")
        local = mod.LocalHTTP("http://127.0.0.1:54321", "fixture")
        self.assertEqual(local.api, "http://127.0.0.1:54321")
        self.assertIsNone(mod.NoRedirect().redirect_request(None, None, 302, "", {}, "https://example.invalid"))
        with self.assertRaises(AssertionError):
            mod.fixture_uuid("00000000-0000-4000-8000-000000000001")
        self.assertEqual(mod.fixture_uuid("f9a00000-0000-4000-8000-000000000001"),
                         "f9a00000-0000-4000-8000-000000000001")


    def test_foundation_uses_canonical_recovery_and_distinct_fictional_actors(self):
        import importlib.util
        spec = importlib.util.spec_from_file_location("radio_foundation", ROOT / "scripts/prepare-radio-signed-fixture-foundation.py")
        mod = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(mod)
        sql, packet = mod.build_sql("C1-local-synthetic-not-for-production-2026!")
        self.assertGreater(len(parse_sql(sql)), 20)
        self.assertEqual(packet["contract"], "fictional_radio_fixture_foundation_v1")
        self.assertEqual(len({v[k] for v in packet["actors"].values() for k in ("authUserId", "personId")}), 8)
        self.assertEqual(len(set(packet["ledgers"].values())), 2)
        self.assertEqual(len(packet["editions"]), 3)
        # The exact candidate requires invitation provenance on every admission.
        # Bootstrap only fictional invitation-only manager responsibilities.
        self.assertNotIn("INSERT INTO titus.institution_account_admissions_v1",sql)
        self.assertNotIn("INSERT INTO titus.institution_account_invitations_v1",sql)
        self.assertEqual(sql.count("'titus_institution_account_management'"),2)
        self.assertEqual(sql.count("ARRAY['invite']"),2)
        self.assertIn(packet["actors"]["publisher-b"]["personId"]+"','titus_institution_account_management'",sql)
        self.assertIn(packet["actors"]["publisher-a"]["personId"]+"','titus_institution_account_management'",sql)
        foundation_source=(ROOT/"scripts/prepare-radio-signed-fixture-foundation.py").read_text()
        self.assertIn("/rest/v1/rpc/titus_institution_account_invite_self_api_v1",foundation_source)
        self.assertEqual(foundation_source.count("/rest/v1/rpc/titus_institution_account_accept_self_api_v1"),2)
        self.assertIn("source_invitation_id='{invitation_id}'",foundation_source)
        self.assertIn("issuer cannot accept addressed invitation",foundation_source)
        self.assertEqual(sql.count("INSERT INTO wnph.recovery_cases"), 3)
        self.assertEqual(sql.count("INSERT INTO wnph.rights_determinations"), 3)
        for table in ("radio_verified_artifact_admissions_v1", "radio_distribution_rights_v1",
                      "radio_stations_v1", "radio_subscriptions_v1", "radio_publication_receipts_v1"):
            self.assertNotIn("INSERT INTO titus." + table, sql)
        self.assertNotIn("request.jwt.claim", sql)
        for edition in packet["editions"].values():
            self.assertNotIn("artifactAdmissionId", edition)


    def test_native_media_builder_import_and_pdf_object_offsets(self):
        import importlib.util
        spec = importlib.util.spec_from_file_location("radio_native_fixture", ROOT / "scripts/prepare-radio-native-artifact-fixture.py")
        mod = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(mod)
        pdf = mod.make_pdf()
        self.assertTrue(pdf.startswith(b"%PDF-1.4"))
        xref = int(pdf.split(b"startxref")[1].split()[0])
        self.assertEqual(pdf[xref:xref+4], b"xref")
        entries = pdf[xref:].splitlines()[3:8]
        self.assertEqual(len(entries), 5)
        for index, entry in enumerate(entries, 1):
            offset = int(entry.split()[0])
            self.assertTrue(pdf[offset:].startswith(f"{index} 0 obj".encode()))
        self.assertEqual(len(mod.PINS), 5)
        for pin in mod.PINS.values():
            self.assertRegex(pin, r"^[0-9a-f]{40}$")
        source = (ROOT / "scripts/prepare-radio-native-artifact-fixture.py").read_text()
        self.assertNotIn("INSERT INTO titus.radio_verified_artifact_admissions_v1", source)
        self.assertNotIn("INSERT INTO titus.radio_publication_receipts_v1", source)
        self.assertIn("worker.check_claim", source)
        self.assertIn("worker.check_committed", source)
        self.assertIn("invoke(role,WRITTEN,params)", source)


    def test_held_pdf_retry_repair_preserves_other_migration_bytes(self):
        import hashlib
        import json
        old = (CANDIDATE.parent / "radio_online_release_candidate.sql").read_text()
        new = (CANDIDATE.parent / "radio_online_release_written_retry_corrected_candidate.sql").read_text()
        old_return = "'packageId',prior.package_id,'assetId',prior.asset_id,'alreadyExists',true);"
        new_return = "'packageId',prior.package_id,'assetId',prior.asset_id,'exportReceiptSha256',prior.export_receipt_sha256,'alreadyExists',true);"
        old_hash = " receipt_sha:=encode(sha256(convert_to(native_receipt::text,'UTF8')),'hex');" + chr(10) + " verify_receipt:=jsonb_build_object('contractVersion','titus_radio_written_artifact_verified_v1',"
        new_hash = " -- The operational alreadyExists flag changes on retry; the custody receipt must not." + chr(10) + " receipt_sha:=encode(sha256(convert_to((native_receipt - 'alreadyExists')::text,'UTF8')),'hex');" + chr(10) + " verify_receipt:=jsonb_build_object('contractVersion','titus_radio_written_artifact_verified_v1',"
        self.assertEqual(old.count(old_return), 1)
        self.assertEqual(old.count(old_hash), 1)
        self.assertEqual(new, old.replace(old_return,new_return).replace(old_hash,new_hash))
        self.assertEqual(len(parse_sql(new)),len(parse_sql(old)))
        original = dict(contractVersion="transcript_core_written_delivery_v1",packageId="fictional",assetId="fictional",exportReceiptSha256="a"*64,alreadyExists=False)
        repeat = {**original, "alreadyExists":True}
        def digest(r):
            return hashlib.sha256(json.dumps(r,sort_keys=True).encode()).hexdigest()
        self.assertNotEqual(digest(original),digest(repeat))
        self.assertEqual(digest({k:v for k,v in original.items() if k!="alreadyExists"}),
                         digest({k:v for k,v in repeat.items() if k!="alreadyExists"}))
        self.assertIn("admission.verification_receipt_sha256 IS DISTINCT FROM",new)
        self.assertIn("prior.export_receipt_sha256 IS DISTINCT FROM receipt_sha",new)


if __name__ == "__main__":
    unittest.main()
