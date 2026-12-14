#!/usr/bin/env python3
"""Regression of the actual failing authorization path parser; no network."""
import importlib.util, unittest
from pathlib import Path
spec=importlib.util.spec_from_file_location("proof",Path(__file__).with_name("local-oauth-proof.py"))
proof=importlib.util.module_from_spec(spec)
spec.loader.exec_module(proof)
class AuthorizationPath(unittest.TestCase):
    def test_opaque_id(self):
        value="fictionalOpaqueAuthIdentifier12345"
        self.assertEqual(proof.authorization_path([value]),value)
    def test_uuid_also_opaque(self):
        value="10000000-0000-4000-8000-000000000001"
        self.assertEqual(proof.authorization_path([value]),value)
    def test_reject_unsafe_paths(self):
        for values in ([],[""],["a","b"],["../x"],["a/b"],["a%2Fb"],["a?b"],["x"*513]):
            with self.subTest(values=values):
                with self.assertRaises(AssertionError):
                    proof.authorization_path(values)
if __name__=="__main__": unittest.main()
