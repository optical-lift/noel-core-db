from pathlib import Path
import re
import unittest

from pglast import parse_sql


ROOT = Path(__file__).resolve().parents[1]
CANDIDATE = ROOT / "candidates/radio_publication_circulation_v1/radio_publication_circulation_production_candidate.sql"
OPERATOR = ROOT / "candidates/radio_publication_circulation_v1/radio_station_establishment_offer_candidate.sql"
POSTCONDITIONS = ROOT / "candidates/radio_publication_circulation_v1/radio_publication_circulation_postconditions.sql"


class RadioPublicationSourceContract(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.sql = CANDIDATE.read_text(encoding="utf-8")
        cls.operator = OPERATOR.read_text(encoding="utf-8")
        cls.postconditions = POSTCONDITIONS.read_text(encoding="utf-8")

    def test_held_completed_binding_lineage_source(self):
        # Source checks only; signed negative and replay witnesses remain required.
        binding = (CANDIDATE.parent / "radio_completed_production_binding_candidate.sql").read_text(encoding="utf-8")
        self.assertGreater(len(parse_sql(binding)), 0)
        self.assertIn("em.relationship_type='embodied_in'", binding)
        self.assertIn("successor.supersedes_relationship_id=em.id", binding)
        self.assertIn("successor.supersedes_relationship_id=current_em.id", binding)
        self.assertIn("SELECT count(*) FROM wnph.expression_manifestations current_em", binding)
        runner = (ROOT / "scripts/run-radio-completed-preview-private.py").read_text(encoding="utf-8")
        compile(runner, "run-radio-completed-preview-private.py", "exec")
        self.assertNotIn("ON CONFLICT(expression_id,manifestation_id,relationship_type)", runner)
        self.assertIn("completed-fictional-wem-v1:relationship", runner)
        self.assertIn("c.supersedes_relationship_id=em.id", runner)

    def test_completed_timeline_witness_rejects_media_disagreement(self):
        import runpy
        witness = runpy.run_path(str(ROOT / "scripts/run-radio-completed-timeline-private.py"))
        compare = witness["compare_timeline"]
        chapter = {"ordinal":1,"title":"Section","startMs":0,"endMs":10000}
        metadata = {"durationSeconds":10,"chapters":[chapter],
                    "classes":[{**chapter,"file":"class.mp3"}]}
        primary = {"format":{"format_name":"mov,mp4,m4a","duration":"10.0"},
                   "streams":[{"codec_type":"audio","codec_name":"aac","duration":"10"}],
                   "chapters":[{"start_time":"0","end_time":"10","tags":{"title":"Section"}}]}
        mp3 = {"format":{"format_name":"mp3","duration":"10.024"},
               "streams":[{"codec_type":"audio","codec_name":"mp3"}]}
        self.assertEqual(compare(metadata, primary, {"class.mp3":mp3}), (1,1,10000))
        with self.assertRaises(RuntimeError):
            compare(metadata, {**primary,"chapters":[]}, {"class.mp3":mp3})
        with self.assertRaises(RuntimeError):
            compare(metadata, {**primary,"chapters":[{**primary["chapters"][0],"end_time":"9"}]}, {"class.mp3":mp3})
        with self.assertRaises(RuntimeError):
            compare(metadata, primary, {"class.mp3":{**mp3,"format":{"format_name":"mp3","duration":"8"}}})
        with self.assertRaises(RuntimeError):
            compare(metadata, primary, {"other.mp3":mp3})

    def test_integrated_preflight_exact_function_extraction_and_scope(self):
        import runpy
        witness = runpy.run_path(str(ROOT / "scripts/run-radio-completed-admission-preflight-private.py"))
        for key, name, tag in (("BIND","BIND_NAME","bind"),("MEDIA","CALLBACK","structure")):
            sql = (ROOT / witness[key]).read_text(encoding="utf-8")
            definition, body = witness["definition"](sql,witness[name],tag)
            self.assertGreater(len(parse_sql(definition)),0)
            self.assertIn("BEGIN",body)
        runner = (ROOT / "scripts/run-radio-completed-admission-preflight-private.py").read_text(encoding="utf-8")
        self.assertNotIn("db reset",runner)
        self.assertNotIn("INSERT INTO titus.radio_publication_receipts_v1",runner)
        self.assertIn("proof.credential()",runner)
        self.assertIn("storage.claims(token)",runner)

    def test_postgresql_outer_sql_parses(self):
        self.assertGreater(len(parse_sql(self.sql)), 0)

    def test_clone_postconditions_parse(self):
        self.assertGreater(len(parse_sql(self.postconditions)), 0)

    def test_first_online_release_postconditions_cover_exact_public_api_set(self):
        post = (CANDIDATE.parent / "radio_online_release_postconditions.sql").read_text(encoding="utf-8")
        self.assertGreater(len(parse_sql(post)), 0)
        functions = re.findall(r"CREATE (?:OR REPLACE )?FUNCTION (public\.titus_[a-z0-9_]+)\((.*?)\)\s*RETURNS", self.sql, re.S | re.I)
        expected = {name+"("+",".join(part.split()[1] for part in args.split(",") if part.strip())+")" for name,args in functions}
        actual = set(re.findall(r"'(public\.titus_[a-z0-9_]+\([^']*\))'", post.split("DO $radio_online_release$",1)[1]))
        self.assertEqual(expected, actual)
        self.assertIn("array_agg(a.attname::text ORDER BY k.ord)",post)
        self.assertIn("radio_published_private_artifact_read_v1",post)
        self.assertIn("private_complete_and_admit_radio_audio_v1",post)
        self.assertNotIn("radio_completed_production_intake",post)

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
        extensions = [
            "radio_governed_rights_admission_candidate.sql",
            "radio_signed_artifact_admission_candidate.sql",
            "radio_audio_artifact_callback_candidate.sql",
            "radio_native_written_pdf_custody_candidate.sql",
        ]
        extension = (chr(10) * 2).join((ROOT / "candidates/radio_publication_circulation_v1" / name).read_text(encoding="utf-8") for name in extensions)
        package = "-- Canonical production-source prerequisites, independently checked." + chr(10) + (ROOT / "candidates/radio_publication_circulation_v1/radio_canonical_prerequisites_candidate.sql").read_text(encoding="utf-8") + (chr(10) * 2) + (chr(10) * 2).join(
            f"-- Promoted source component {index}: {name}" + chr(10)
            + self.promote_held_component((ROOT / "candidates/radio_publication_circulation_v1" / name).read_text(encoding="utf-8"))
            for index, name in enumerate(component_names, start=1)
        ) + (chr(10) * 2) + extension
        self.assertEqual(self.sql, package)

    @staticmethod
    def promote_held_component(source):
        source = source.replace("-- Execute ONLY with app.shared_course_clone='approved' on network-isolated PG17.\n", "")
        source = source.replace('-- personal / institution account CONTEXTS. Clone-only source, NOT a migration.', '-- personal / institution account CONTEXTS; production promotion source.')
        source = source.replace('-- Only isolated synthetic schema clone; NOT a migration or production issuer.', '-- Historical clone-only execution authorization is removed at promotion; security checks remain.')
        source = source.replace("'generated-renders'", "'transcript-core-generated-renders'")
        pattern = re.compile(r"IF\s+current_setting\('app\.shared_course_clone',true\)\s+IS\s+DISTINCT\s+FROM\s+'approved'\s+OR\s+(.*?)\s+THEN\s+RAISE EXCEPTION\s+'([^']*)'\s+USING ERRCODE='42501';\s+END IF;", re.S | re.I)
        def replace_gate(match):
            conditions = re.split(r'\s+OR\s+', match.group(1).strip(), flags=re.I)
            checks = []
            for condition in conditions:
                label = re.search(r"to_reg(?:procedure|class|namespace)\('([^']+)'\)", condition, re.I)
                label = label.group(1) if label else condition.strip()
                checks.append(" IF " + condition.strip() + " THEN\n  RAISE EXCEPTION 'Radio source prerequisite missing: " + label.replace("'", "''") + "' USING ERRCODE='42501';\n END IF;")
            return "\n".join(checks)
        result, count = pattern.subn(replace_gate, source)
        if "app.shared_course_clone" in result:
            raise AssertionError("promoted migration must not use clone-only approval setting")
        return result

    def test_promoted_package_excludes_historical_clone_authorization(self):
        self.assertNotIn("app.shared_course_clone", self.sql)
        self.assertNotIn("Execute ONLY with", self.sql)
        for held in (ROOT / "candidates/radio_publication_circulation_v1").glob("*_candidate.sql"):
            if held.name != "radio_publication_circulation_production_candidate.sql":
                text = held.read_text(encoding="utf-8")
                if "current_setting('app.shared_course_clone'" in text:
                    self.assertIn("current_setting('app.shared_course_clone'", text)
        self.assertIn("Radio source prerequisite missing: atlas.current_person_for_private_course_v1()", self.sql)
        self.assertIn("Radio source prerequisite missing: ledger.ledgers", self.sql)
        self.assertIn("Radio source prerequisite missing: reality.entities", self.sql)


    def test_production_preflight_names_canonical_prerequisites_individually(self):
        required = (
            "atlas.current_person_for_private_course_v1()",
            "reality.entities", "reality.auth_person_bindings", "reality.responsibility_relations",
            "ledger.ledgers", "wnph.historical_works", "wnph.expressions",
            "wnph.manifestations", "wnph.expression_manifestations", "wnph.rights_components",
            "transcript_core.assets", "transcript_core.productions", "transcript_core.delivery_packages",
            "transcript_core.delivery_package_artifacts", "auth.sessions", "storage.objects",
            "public.transcript_core_path_workspace(text)",
            "transcript_core.bind_verified_listening_delivery_artifact_v1",
            "complete_verified_listening_with_job_internal_v1",
            "require_outbound_assignment_revision_v1",
            "transcript_core.processing_jobs",
            "transcript_core.outbound_worker_assignments_v1",
        )
        for value in required:
            self.assertIn(value, self.sql)
        self.assertNotIn("current_setting('app.shared_course_clone'", self.sql)
        self.assertIn("Radio prerequisite missing: WNPH rights components", self.sql)
        self.assertIn("Radio prerequisite missing: WNPH rights determinations", self.sql)
        self.assertIn("Radio prerequisite missing: Transcript Core productions", self.sql)
        preflight = self.sql.split("$radio_canonical_prerequisites$;", 1)[0]
        self.assertNotRegex(preflight, r"IF to_reg(?:class|procedure|namespace)\([^\n]+\) IS NULL OR")

    def test_governed_rights_writer_has_independent_authority_and_exact_evidence(self):
        for required in (
            "institution_distribution_rights_management",
            "'admit_distribution_rights','supersede_distribution_rights','revoke_distribution_rights'",
            "reality.resolve_responsibility_relation_v1",
            "wnph.expression_manifestations",
            "d.overall_status='cleared'",
            "evidence_locator",
            "evidence_sha256",
            "institution_ledger_id",
            "authority_relation_id",
            "operation_request_id",
            "admission_operation",
            "revocation_reason",
        ):
            self.assertIn(required, self.sql)
        self.assertIn("public.titus_radio_distribution_rights_self_api_v1", self.sql)
        self.assertIn("conflicting rights operation replay", self.sql)
        self.assertIn("current same-institution exact rights predecessor required", self.sql)

    def test_assignment_fenced_audio_admission_uses_native_completion_and_private_receipt(self):
        for required in (
            "transcript_core_callback_v1.private_complete_and_admit_radio_audio_v1",
            "transcript_core.require_outbound_assignment_revision_v1",
            "complete_verified_listening_with_job_internal_v1",
            "outbound_completed_lease_sha256",
            "source_assignment_revision",
            "completion_receipt_sha256",
            "conflicting or revoked completed-artifact replay",
        ):
            self.assertIn(required, self.sql)
        self.assertNotIn("GRANT EXECUTE ON FUNCTION transcript_core_callback_v1.private_complete_and_admit_radio_audio_v1", self.sql.split(" TO authenticated", 1)[0])

    def test_rights_revocation_is_an_immutable_zero_operation_successor(self):
        self.assertIn("admission_operation='revoke'", self.sql)
        self.assertIn("cardinality(permitted_operations)=0 AND btrim(coalesce(revocation_reason,''))<>''", self.sql)
        self.assertIn("supersedes_right_id IS NOT NULL", self.sql)
        self.assertIn("BEFORE UPDATE OR DELETE ON titus.radio_distribution_rights_v1", self.sql)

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


    def test_private_delivery_matches_released_transcript_core_bucket(self):
        core = (ROOT / "supabase/migrations/20261119235547_shared_listening_delivery_artifact_v1.sql").read_text(encoding="utf-8")
        completion = (ROOT / "supabase/migrations/20261122021443_shared_native_private_listening_completion_v1.sql").read_text(encoding="utf-8")
        self.assertIn("artifact_role text not null check (artifact_role = 'listening_mp3')", core)
        self.assertIn("transcript-core-generated-renders", completion)
        self.assertIn("asset.storage_bucket='transcript-core-generated-renders'", self.sql)
        self.assertNotRegex(self.sql, r"asset\.storage_bucket\s*=\s*'generated-renders'")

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
            "asset.storage_bucket='transcript-core-generated-renders'",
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

    def test_no_release_migration_or_live_execution_added(self):
        self.assertFalse(any(ROOT.glob("supabase/migrations/*_radio_publication_circulation_v1.sql")) )
        self.assertIn("HELD Radio realization/circulation adapter", self.sql)


    def test_revocation_accepts_no_forward_interval_and_records_successor(self):
        rights = (ROOT / "candidates/radio_publication_circulation_v1/radio_governed_rights_admission_candidate.sql").read_text(encoding="utf-8")
        self.assertIn("(p_operation='revoke' AND (p_valid_from IS NOT NULL OR p_valid_until IS NOT NULL))", rights)
        self.assertIn("CASE WHEN p_operation='revoke' THEN clock_timestamp() ELSE p_valid_from END", rights)
        self.assertIn("cardinality(p_permitted_operations)<>0 OR p_supersedes_right_id IS NULL", rights)
        self.assertIn("conflicting rights operation replay", rights)
    def test_written_pdf_custody_uses_native_manuscript_units_not_audio_production(self):
        written = (ROOT / "candidates/radio_publication_circulation_v1/radio_native_written_pdf_custody_candidate.sql").read_text(encoding="utf-8")
        for required in (
            "transcript_core.written_delivery_packages_v1",
            "transcript_core.written_delivery_package_artifacts_v1",
            "transcript_core.require_verified_written_object_v1",
            "transcript_core.complete_verified_written_export_v1",
            "transcript_core_callback_v1.private_complete_verified_written_export_v1",
            "transcript_core.narration_units",
            "'written_export'",
            "'application/pdf'",
            "unit_snapshot_sha256",
            "ordered manuscript units",
            "conflicting written export replay",
            "titus.radio_verified_artifact_packages_v1",
            "private_admit_radio_written_pdf_v1",
            "'written_pdf'",
        ):
            self.assertIn(required, written)
        self.assertIn("JOIN titus.radio_verified_artifact_packages_v1 b", self.sql)
        self.assertNotIn("written_pdf' AND asset.mime_type='audio/mpeg'", self.sql)

    def test_written_component_has_one_ordered_definition_per_object(self):
        written = (ROOT / "candidates/radio_publication_circulation_v1/radio_native_written_pdf_custody_candidate.sql").read_text(encoding="utf-8")
        definitions = re.findall(r"^\s*CREATE\s+(?:OR\s+REPLACE\s+)?(FUNCTION|TABLE|TRIGGER|POLICY|VIEW|INDEX)\s+([a-zA-Z0-9_.]+)", written, re.I | re.M)
        names = [f"{kind.lower()}:{name.lower()}" for kind, name in definitions]
        duplicates = sorted({name for name in names if names.count(name) > 1})
        self.assertEqual(duplicates, [])
        for function_name in (
            "transcript_core.reject_written_delivery_mutation_v1",
            "transcript_core.complete_verified_written_export_v1",
            "transcript_core_callback_v1.private_complete_verified_written_export_v1",
            "transcript_core_callback_v1.private_admit_radio_written_pdf_v1",
            "transcript_core_callback_v1.private_admit_radio_written_pdf_by_path_v1",
        ):
            self.assertEqual(len(re.findall(r"CREATE FUNCTION " + re.escape(function_name), written)), 1)
        self.assertEqual(written.count("CREATE FUNCTION transcript_core.reject_written_delivery_mutation_v1"), 1)

    def test_audio_admission_acl_uses_exact_four_jsonb_function_identity(self):
        callback = (ROOT / "candidates/radio_publication_circulation_v1/radio_audio_artifact_callback_candidate.sql").read_text(encoding="utf-8")
        signature = r"uuid,integer,uuid,uuid,uuid,uuid,uuid,integer,uuid,text,jsonb,jsonb,jsonb,jsonb"
        for command in ("REVOKE ALL ON FUNCTION", "GRANT EXECUTE ON FUNCTION"):
            self.assertRegex(callback, re.escape(command + " transcript_core_callback_v1.private_complete_and_admit_radio_audio_v1") + r"\(\s*" + signature + r"\s*\)")
        self.assertNotRegex(callback, r"private_complete_and_admit_radio_audio_v1\(\s*" + signature[:-6] + r"\s*\)\s+TO transcript_core_private_callback_executor_v1")
        self.assertIn("TO transcript_core_private_callback_executor_v1", callback)
        self.assertIn("FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1,", callback)
        self.assertIn("transcript_core_moonwell_job_runtime_v1;", callback)

if __name__ == "__main__":
    unittest.main()

