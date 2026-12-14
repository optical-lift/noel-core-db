"""Local entrypoint contract: no real host, credentials or network."""
import json
import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
from host.moonwell import verify_completed_intake as cli
from host.moonwell.session_store import SessionUnavailable

def uid(n):
    return f"00000000-0000-4000-8000-{n:012d}"

class LocalEntrypoint(unittest.TestCase):
    def test_config_private_and_exact_no_caller_database_or_tokens(self):
        with tempfile.TemporaryDirectory() as root:
            root=Path(root)
            for name in ("worker","helper","ca"):
                (root/name).touch()
            cfg={"serviceUser":"moonwell","workerExecutable":str(root/"worker"),
                 "keychainHelper":str(root/"helper"),"privateSpoolRoot":str(root),
                 "publishableKey":"sb_publishable_fictional","databaseRootCert":str(root/"ca")}
            p=root/"config.json"
            p.write_text(json.dumps(cfg));p.chmod(0o600)
            self.assertEqual(cli.read_config(p),cfg)
            p.chmod(0o644)
            with self.assertRaises(SessionUnavailable):
                cli.read_config(p)
            p.chmod(0o600)
            for extra in ("database","accessToken","callbackPassword"):
                p.write_text(json.dumps({**cfg,extra:"fictional"}))
                with self.assertRaises(SessionUnavailable):
                    cli.read_config(p)
    def test_preflight_never_opens_credentials_or_network(self):
        with patch.object(cli,"preflight") as pre, patch.object(cli,"MacLoginKeychain") as key, patch.object(cli,"SignedCompletedIntakeStorage") as storage:
            self.assertEqual(cli.execute({},"preflight")["credentialAccess"],False)
            pre.assert_called_once();key.assert_not_called();storage.assert_not_called()
    def test_exact_phase_and_fixed_tls_destination(self):
        cfg={"keychainHelper":"/private/helper","publishableKey":"sb_publishable_fictional",
             "databaseRootCert":"/private/ca","privateSpoolRoot":"/private/spool"}
        with patch.object(cli,"preflight"), patch.object(cli,"MacLoginKeychain") as key, patch.object(cli,"SignedCompletedIntakeStorage") as storage, patch.object(cli,"RestrictedCompletedOriginalCallback") as cb, patch.object(cli,"verify_original_package",return_value={"verifiedOriginals":13}) as verify:
            with self.assertRaises(SessionUnavailable):
                cli.execute(cfg,"originals","invalid",uid(2))
            key.assert_not_called()
            self.assertEqual(cli.execute(cfg,"originals",uid(1),uid(2)),{"verifiedOriginals":13,"allFilesVerified":True,"publicationApproved":False})
            storage.assert_called_once_with(cli.ORIGIN,cfg["publishableKey"])
            cb.assert_called_once_with(key.return_value,{"host":cli.DATABASE,"port":5432,"dbname":"postgres","sslrootcert":"/private/ca"})
            verify.assert_called_once_with(key.return_value,storage.return_value,cb.return_value,uid(1),uid(2))
    def test_failed_preflight_blocks_every_phase(self):
        with patch.object(cli,"preflight",side_effect=SessionUnavailable("blocked")),patch.object(cli,"MacLoginKeychain") as key:
            with self.assertRaises(SessionUnavailable):
                cli.execute({},"structure",uid(1),uid(2))
            key.assert_not_called()

if __name__=="__main__":
    unittest.main()
