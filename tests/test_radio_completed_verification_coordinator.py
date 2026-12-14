"""Coordinator tests use fictional identities and mocked adapters, no credentials/network."""
import unittest
from unittest.mock import patch
from types import SimpleNamespace

from host.moonwell.completed_verification_coordinator import (
    verify_original_package, verify_bound_package_structure,
)
from host.moonwell.session_store import SessionUnavailable


def uid(n):
    return f"00000000-0000-4000-8000-{n:012d}"


class CoordinatorTests(unittest.TestCase):
    def setUp(self):
        self.session, self.intake, self.subject, self.person = map(uid, range(1,5))
        self.slots = [{"slotId": uid(n), "sha256": "a"*64, "byteSize": n, "stored": True}
                      for n in (5,6)]
        self.verified = {self.slots[0]["slotId"]: {**self.slots[0], "assetId":uid(9)}}
        self.receipt = {"contractVersion":"titus_completed_production_intake_v1",
                        "intakeId":self.intake,"personId":self.person,
                        "workspaceId":uid(8),"slots":self.slots,"publicationApproved":False}
        self.keychain = SimpleNamespace(get_producer_session=lambda _: SimpleNamespace(
            session_id=self.session,current_access_token=lambda:"fictional"))
        self.storage = SimpleNamespace(claims=lambda _:{"sub":self.subject,"session_id":self.session},
                                       _json=self.read)
        self.calls=[]

    def read(self, path, token, body):
        if path.endswith("read_completed_intake_self_api_v1"):
            return self.receipt
        return {"contractVersion":"titus_completed_intake_verification_status_v1",
                "intakeId":self.intake,"personId":self.person,
                "verifiedSlots":list(self.verified.values()),
                "allFilesVerified":len(self.verified)==len(self.slots),
                "publicationApproved":False}

    def verify(self, token, intake, slot_id):
        self.calls.append(slot_id)
        s=next(s for s in self.slots if s["slotId"]==slot_id)
        result={"slotId":slot_id,"assetId":uid(10),"sha256":s["sha256"],"byteSize":s["byteSize"]}
        self.verified[slot_id]=result
        return result

    def test_resume_skips_current_receipt_and_requires_final_complete_readback(self):
        with patch("host.moonwell.completed_verification_coordinator.CompletedOriginalVerifier",
                   return_value=SimpleNamespace(verify_slot=self.verify)):
            result=verify_original_package(self.keychain,self.storage,object(),self.session,self.intake)
            self.assertEqual(self.calls,[self.slots[1]["slotId"]])
            self.assertEqual(result["verifiedOriginals"],2)
            self.assertFalse(result["publicationApproved"])
            verify_original_package(self.keychain,self.storage,object(),self.session,self.intake)
            self.assertEqual(len(self.calls),1)

    def test_incomplete_transfer_and_wrong_session_fail_before_callback(self):
        with patch("host.moonwell.completed_verification_coordinator.CompletedOriginalVerifier") as verifier:
            self.slots[1]["stored"]=False
            with self.assertRaises(SessionUnavailable):
                verify_original_package(self.keychain,self.storage,object(),self.session,self.intake)
            self.slots[1]["stored"]=True
            self.storage.claims=lambda _:{"sub":self.subject,"session_id":uid(99)}
            with self.assertRaises(SessionUnavailable):
                verify_original_package(self.keychain,self.storage,object(),self.session,self.intake)
            verifier.assert_not_called()

    def test_conflicting_receipt_denied(self):
        self.verified[self.slots[0]["slotId"]]["sha256"]="b"*64
        with self.assertRaises(SessionUnavailable):
            verify_original_package(self.keychain,self.storage,object(),self.session,self.intake)

    def test_structure_requires_all_current_originals_and_existing_callback(self):
        with patch("host.moonwell.completed_verification_coordinator.verify_completed_media",
                   return_value={"structurallyVerified":True,"publicationApproved":False}) as verify:
            with self.assertRaises((RuntimeError,SessionUnavailable)):
                verify_bound_package_structure(self.keychain,self.storage,object(),self.session,self.intake,"/private")
            verify.assert_not_called()
            self.verify("fictional",self.intake,self.slots[1]["slotId"])
            callback=object()
            result=verify_bound_package_structure(self.keychain,self.storage,callback,self.session,self.intake,"/private")
            verify.assert_called_once_with(self.storage,callback,"fictional",self.intake,"/private")
            self.assertFalse(result["publicationApproved"])


if __name__=="__main__":
    unittest.main()
