from pathlib import Path
import unittest
from pglast import parse_sql

ROOT=Path(__file__).resolve().parents[3]
CANDIDATE=Path(__file__).with_name("04_existing_nominal_planning_connection_held.sql")
INSTALLED=ROOT/"supabase/migrations/20261213205001_atlas_person_day_arbitration_v1.sql"

class NominalPlanningConnection(unittest.TestCase):
    def test_exact_preimage_and_no_new_transport(self):
        sql=CANDIDATE.read_text()
        old=INSTALLED.read_text().split("CREATE FUNCTION atlas.personal_day_arbitration_and_fit_self_api_v1(",1)[1].split("$function$",2)[1]
        self.assertEqual(sql.split("$oldbody$",2)[1],old)
        self.assertEqual(len(parse_sql(sql)),5)
        self.assertEqual(sql.count("CREATE OR REPLACE FUNCTION "),1)
        self.assertNotIn("CREATE OR REPLACE FUNCTION public.",sql)
        self.assertNotIn("GRANT EXECUTE",sql)

    def test_exact_existing_private_evidence_and_date_law(self):
        body=CANDIDATE.read_text().split("CREATE OR REPLACE FUNCTION atlas.personal_day_arbitration_and_fit_self_api_v1(",1)[1]
        for marker in (
            "v_target->>'currentPlanState'='active'",
            "v_target->>'plannedServiceDate'=p_service_date::text",
            "v_exclude := (v_target->>'currentPlanId')::uuid",
            "atlas.personal_cumulative_planning_evidence_internal_v1(p_service_date,v_exclude)",
            "v_nominal->>'personId' IS DISTINCT FROM v_person::text",
            "atlas.company_work_execution_plan_window_check_v1(",
            "v_contract_count<>1",
            "c.organization_id IS NOT DISTINCT FROM",
            "c.household_id IS NOT DISTINCT FROM",
            "'recordedEstimateMinutes',v_expected",
            "'durationMinutes',p_duration_minutes",
            "'completeCoverage',false,'placementAuthorized',false",
            "'expectedMinutesAreNotReservations',true",
            "'noReservationOrPlanMutation',true",
        ):
            self.assertIn(marker,body)
        for forbidden in ("insert into atlas.work_", "update atlas.work_", "delete from atlas.work_"):
            self.assertNotIn(forbidden,body.lower())
