#!/usr/bin/env python3
"""Positive and negative regression for persisted Git credential configuration."""
from __future__ import annotations

import os
import subprocess
import tempfile
import unittest
from unittest.mock import patch
from pathlib import Path

from scripts.atlas_checkout_git_credentials import credential_config_names

HEADER_KEY = "http.https://github.com/.extraheader"
SENTINEL = "AUTHORIZATION: basic do-not-print-this-test-secret"


def git(cwd: Path, *args: str, env: dict[str, str]) -> None:
    subprocess.run(
        ["git", "-C", str(cwd), *args],
        check=True,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        env=env,
    )


class CredentialConfigRegression(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name)
        self.home = self.root / "home"
        self.home.mkdir()
        self.global_config = self.root / "global.gitconfig"
        self.global_config.write_text("")
        self.env = {
            **os.environ,
            "HOME": str(self.home),
            "GIT_CONFIG_GLOBAL": str(self.global_config),
            "GIT_CONFIG_NOSYSTEM": "1",
        }
        env_patch = patch.dict(os.environ, self.env)
        env_patch.start()
        self.addCleanup(env_patch.stop)
        self.repo = self.root / "repo"
        self.repo.mkdir()
        git(self.repo, "init", "-q", env=self.env)

    def tearDown(self) -> None:
        self.tmp.cleanup()

    def test_negative_benign_configuration_is_not_flagged(self) -> None:
        git(self.repo, "config", "--local", "user.name", "fictional", env=self.env)
        git(self.repo, "config", "--local", "credential.useHttpPath", "true", env=self.env)
        self.assertEqual(credential_config_names(self.repo), ())

    def test_positive_local_extraheader_is_detected_without_value(self) -> None:
        git(self.repo, "config", "--local", "--add", HEADER_KEY, SENTINEL, env=self.env)
        found = credential_config_names(self.repo)
        self.assertIn(HEADER_KEY, found)
        self.assertNotIn(SENTINEL, repr(found))

    def test_positive_global_helper_and_worktree_askpass_are_detected(self) -> None:
        git(self.repo, "config", "--global", "credential.helper", "store --file=/tmp/private-creds", env=self.env)
        git(self.repo, "config", "--local", "extensions.worktreeConfig", "true", env=self.env)
        git(self.repo, "config", "--worktree", "core.askpass", "/tmp/private-askpass", env=self.env)
        found = credential_config_names(self.repo)
        self.assertIn("credential.helper", found)
        self.assertIn("core.askpass", found)
        self.assertNotIn("/tmp/private-creds", repr(found))
        self.assertNotIn("/tmp/private-askpass", repr(found))


if __name__ == "__main__":
    unittest.main()
