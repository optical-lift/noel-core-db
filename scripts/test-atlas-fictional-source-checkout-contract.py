#!/usr/bin/env python3
"""Static guards for Atlas's exact-source checkout boundary."""
from pathlib import Path
import re

workflow = Path(".github/workflows/atlas-fictional-source-checkout.yml").read_text()
checker = Path("scripts/atlas_checkout_git_credentials.py").read_text()
assert "github.event.issue.author_association == 'OWNER'" in workflow
assert "github.ref == 'refs/heads/main'" in workflow
assert "secrets.ATLAS_SOURCE_READ_TOKEN" in workflow
assert workflow.count("secrets.ATLAS_SOURCE_READ_TOKEN") == 1
assert "persist-credentials: false" in workflow
assert workflow.index("Checkout exact private Atlas source") < workflow.index("Run source-only Home regressions")
checkout = workflow.split("      - name: Checkout exact private Atlas source",1)[1].split("      - name:",1)[0]
assert "repository: optical-lift/atlas" in checkout
assert "ref: ${{ steps.request.outputs.atlas_sha }}" in checkout
assert "token: ${{ secrets.ATLAS_SOURCE_READ_TOKEN }}" in checkout
assert "environment:" not in workflow
assert "NOEL_CORE_DATABASE_URL" not in workflow
assert "SUPABASE_" not in workflow
assert "database_url" not in workflow.lower()
assert "atlas_fictional_home_source_checkout_v1" in workflow
assert "a18118e0d475bc26d0d2bc18285cd84ad75869df" in workflow
assert re.search(r"remote get-url origin", workflow)
assert "atlas_checkout_git_credentials.py --repository atlas-source" in workflow
assert "python3 -m unittest scripts.test_atlas_checkout_git_credentials" in workflow
assert "http\\\\..*extraheader" not in workflow
assert r"http\\..*\\.extraheader" in checker
assert r"http\\\\..*" not in checker
assert "--show-origin" in checker and "--name-only" in checker
print("PASS: exact private source checkout is owner-gated and credential-scoped")
