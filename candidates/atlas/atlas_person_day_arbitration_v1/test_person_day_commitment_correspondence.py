#!/usr/bin/env python3
from pathlib import Path
import re
import unittest
from pglast import parse_sql

ROOT=Path(__file__).resolve().parents[3]
SQL=ROOT/"candidates/atlas/atlas_person_day_arbitration_v1/01_person_day_commitment_correspondence.sql"
FIT_SQL=ROOT/"candidates/atlas/atlas_person_day_arbitration_v1/02_person_day_arbitration_and_fit.sql"

class PersonDayCorrespondenceContract(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.source=SQL.read_text(encoding="utf-8")
        cls.lower=cls.source.lower()
        cls.fit_source=FIT_SQL.read_text(encoding="utf-8")

    def test_sql_parses_and_is_source_only(self):
        statements=parse_sql(self.source)
        self.assertGreaterEqual(len(statements),7)
        self.assertIn("HELD SOURCE-ONLY",self.source)
        self.assertNotIn("supabase/migrations",str(SQL))
        self.assertRegex(self.lower,r"to_regprocedure\('atlas[.]personal_day_commitment_correspondence_self_api_v1\(date\)'\) is not null")

    def test_exact_person_and_responsibility_correspondence(self):
        for marker in (
            "atlas.current_person_id_v1()",
            "atlas.personal_atlas_compatibility_principal_id_v1(v_person)",
            "a.assignee_canonical_person_id=v_person",
            "a.assignee_membership_id IS NULL",
            "a.allocation_role='responsible'",
            "a.state='active'",
            "'canonicalWorkItemId',w.id",
            "'responsibilityAllocationId',a.id",
            "'currentPlanId',p.id",
        ):
            self.assertIn(marker,self.source)

    def test_capacity_and_source_bounds_are_explicit(self):
        for marker in (
            "atlas.principal_capacity_day_state_v1(v_principal,p_service_date)",
            "atlas.household_events",
            "atlas.household_rhythms",
            "atlas.owner_obligations",
            "'estimatedMinutes',null",
            "'noContiguousWindowFit',true",
            "'noPlacementAuthority',true",
            "'noScheduleMutation',true",
            "'noActualOrResultAssertion',true",
        ):
            self.assertIn(marker,self.source)
        self.assertIn("'dateOnlyPlansAreNotTimeIntervals',true",self.source)
        self.assertIn("'activeAllocationIsCorrespondenceNotNewConsent',true",self.source)

    def test_transport_grant_is_authenticated_only(self):
        self.assertIn("REVOKE ALL ON FUNCTION atlas.personal_day_commitment_correspondence_self_api_v1(date)",self.source)
        self.assertIn("FROM PUBLIC,anon,authenticated,service_role;",self.source)
        self.assertIn("FROM PUBLIC,anon,service_role;",self.source)
        grants=re.findall(r"(?im)^grant\s+execute\s+on\s+function\s+([^\n]+?)\s+to\s+([^;]+);",self.source)
        self.assertEqual(grants,[("public.personal_day_commitment_correspondence_self_api_v1(date)","authenticated")])

    def test_reader_does_not_mutate_work_or_claim_fit(self):
        function=self.source.split("CREATE OR REPLACE FUNCTION atlas.",1)[1].split("$function$;",1)[0].lower()
        for forbidden in ("insert into atlas.work_", "update atlas.work_", "delete from atlas.work_"):
            self.assertNotIn(forbidden,function)
        self.assertIn("noContiguousWindowFit",self.source)
        self.assertIn("noPlacementAuthority",self.source)


    def test_arbitration_and_contiguous_fit_are_executable_and_bounded(self):
        parsed=parse_sql(self.fit_source)
        self.assertGreaterEqual(len(parsed),8)
        lower=self.fit_source.lower()
        for marker in (
            "atlas.personal_day_commitment_correspondence_self_api_v1(p_service_date)",
            "atlas.principal_capacity_blocks_v1",
            "atlas.principal_capacity_adjustments",
            "range_agg(tstzrange",
            "tstzmultirange",
            "unknown_duration",
            "no_contiguous_known_window",
            "window_candidate_with_unarbitrated_work",
            "'commonAttentionSequence',v_attention_sequence",
            "'priorityRankingState','not_ranked_without_source_priority_evidence'",
            "'orderingBasis','recorded_work_responsibility_and_date_only_plan'",
            "'knownWindowCandidateIsNotPlacementAuthority',true",
            "'noReservationOrPlanMutation',true",
            "'externalCalendarCoverageEstablished',false",
            "'dateOnlyPlansAreTimeIntervals',false",
            "'nominalCapacityAdjustmentMinutesAreNotContiguousTime',true",
        ):
            self.assertIn(marker.lower(),lower)
        body=self.fit_source.split("CREATE FUNCTION atlas.personal_day_arbitration_and_fit_self_api_v1(",1)[1].split("$function$;",1)[0].lower()
        for forbidden in ("insert into atlas.work_", "update atlas.work_", "delete from atlas.work_"):
            self.assertNotIn(forbidden,body)


    def test_composed_package_is_exact_atomic_component_composition(self):
        import hashlib
        def blob_sha(raw):
            return hashlib.sha1(b"blob "+str(len(raw)).encode()+b"\\0"+raw).hexdigest()
        first_bytes=SQL.read_bytes()
        second_bytes=FIT_SQL.read_bytes()
        first=first_bytes.decode("utf-8")
        second=second_bytes.decode("utf-8")
        composed=(ROOT/"candidates/atlas/atlas_person_day_arbitration_v1/03_person_day_arbitration_composed.sql").read_text(encoding="utf-8")
        self.assertEqual(blob_sha(first_bytes),"8dac6b21f30cae42f5db7760e25fb3f77e518a1b")
        self.assertEqual(blob_sha(second_bytes),"e8f282860ca2909b7983ef41ba012b4692093b54")
        def body(source):
            lines=source.splitlines()
            lines.remove("BEGIN;")
            lines.remove("COMMIT;")
            return "\\n".join(lines).rstrip()+"\\n"
        expected=("-- HELD SOURCE-ONLY Person/day composed package; not a migration.\\n"
            "-- Components are exact Noel main blobs 8dac6b21 and e8f28286.\\n"
            "-- Transaction wrappers are composed once so the pair installs atomically.\\n"
            "BEGIN;\\n"+body(first)+"\\n"+body(second)+"COMMIT;\\n")
        self.assertEqual(composed,expected)
        self.assertGreaterEqual(len(parse_sql(composed)),15)
        self.assertIn("personal_day_commitment_correspondence_self_api_v1",composed)
        self.assertIn("personal_day_arbitration_and_fit_self_api_v1",composed)

    def test_fit_rpc_is_authenticated_only(self):
        self.assertIn("REVOKE ALL ON FUNCTION atlas.personal_day_arbitration_and_fit_self_api_v1(date,uuid,integer)",self.fit_source)
        self.assertIn("FROM PUBLIC,anon,authenticated,service_role;",self.fit_source)
        grants=re.findall(r"(?im)^grant\s+execute\s+on\s+function\s+([^\n]+?)\s+to\s+([^;]+);",self.fit_source)
        self.assertEqual(grants,[("public.personal_day_arbitration_and_fit_self_api_v1(date,uuid,integer)","authenticated")])

if __name__=="__main__":
    unittest.main()
