from pathlib import Path
import ast
import unittest
from pglast import parse_sql

ROOT=Path(__file__).resolve().parents[3]
CANDIDATE=Path(__file__).with_name("05_responsible_person_work_estimate_held.sql")
WITNESS=Path(__file__).with_name("validate_signed_own_work_estimate.py")

class EstimateSourceContract(unittest.TestCase):
    def test_held_source_and_membranes(self):
        s=CANDIDATE.read_text()
        self.assertGreater(len(parse_sql(s)),10)
        self.assertEqual(s.count("CREATE FUNCTION public."),2)
        self.assertEqual(s.count("GRANT EXECUTE ON FUNCTION public."),2)
        self.assertEqual(s.count("FROM PUBLIC,anon,authenticated,service_role;"),5)
        self.assertNotIn("CREATE TABLE",s.upper())
        self.assertNotIn("SET_CONFIG",s.upper())
        self.assertNotIn("request.jwt.claim",s)
        ast.parse(WITNESS.read_text())

    def test_shared_scope_exact_current_responsibility(self):
        s=CANDIDATE.read_text()
        for marker in ("auth.uid() IS NULL","atlas.current_person_id_v1()",
          "atlas.company_work_native_ledger_owner_self_v1",
          "atlas.native_intake_responsibility_owner_context_v1",
          "v_owner IS DISTINCT FROM v_person",
          "atlas.company_work_native_ledger_exact_source_v1",
          "a.id=p_allocation_id","a.assignee_canonical_person_id=v_person",
          "a.allocation_role='responsible' AND a.state='active'",
          "a.establishment_basis->>'nativeLedgerId'=p_ledger_id::text",
          "atlas.person_has_native_ledger_connection_v1"):
            self.assertIn(marker,s)
        self.assertEqual(s.count("atlas.own_ledger_work_estimate_context_internal_v1(p_work_item_id,p_ledger_id,p_allocation_id)"),3)

    def test_only_time_contract_history_mutation(self):
        s=CANDIDATE.read_text()
        for marker in ("p_minutes NOT BETWEEN 1 AND 1440",
          "atlas.company_work.responsibility:", "atlas.company_work.plan:",
          "FOR UPDATE","v_contract.id IS DISTINCT FROM p_expected_contract_id",
          "v_contract.source_kind IS DISTINCT FROM v_source",
          "v_contract.hard_finish_at IS NOT NULL",
          "v_contract.due_on_date IS NOT NULL",
          "v_contract.consequence_of_delay IS DISTINCT FROM '{}'::jsonb",
          "contract_state='superseded'", "'actorUserId',auth.uid()",
          "'priorContractId',v_contract.id","'noPlanMutation',true",
          "'noReservation',true","'noResultAssertion',true"):
            self.assertIn(marker,s)
        for forbidden in ("insert into atlas.work_items","update atlas.work_items",
          "insert into atlas.work_allocations","update atlas.work_allocations",
          "insert into atlas.work_execution_plans","update atlas.work_execution_plans",
          "delete from","native_company_work_plan_transition_internal_v1"):
            self.assertNotIn(forbidden,s.lower())

if __name__=="__main__":
    unittest.main()
