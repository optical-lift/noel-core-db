#!/usr/bin/env python3
"""Held Radio circulation witness. Run only on an independently prepared,
schema-only disposable PG17 clone, with the exact numbered migration installed.
Fixture construction and protected carrier integration are separate prerequisites.
No direct Radio writers, forged claims, hosted credentials or real accounts.
"""
import argparse
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import re
import urllib.error
import urllib.parse
import urllib.request
import uuid

ROOT = Path(__file__).resolve().parents[1]
MIGRATION = ROOT / "candidates/radio_publication_circulation_v1/radio_online_release_written_retry_corrected_candidate.sql"
BLOB = "2bd472da68b0e2f12a3c543d1c6a44d69ef5beed"
BUCKET = "transcript-core-generated-renders"
ROLES = ("publisher-a", "publisher-b", "listener", "outsider")
HOSTED = ("NOEL_CORE_DATABASE_URL", "DATABASE_URL", "SUPABASE_DB_URL",
          "SUPABASE_ACCESS_TOKEN", "SUPABASE_SERVICE_ROLE_KEY", "SUPABASE_SECRET_KEY")

def require(ok, label):
    if not ok:
        raise AssertionError(label)

def uid():
    return str(uuid.uuid4())

def fixture_uuid(value):
    value = str(uuid.UUID(value))
    require(value.startswith("f9a00000-"), "reserved fictional fixture namespace required")
    return value

def exact_uuid(value):
    return str(uuid.UUID(value))

class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None

class LocalHTTP:
    def __init__(self, api, key):
        parsed = urllib.parse.urlsplit(api)
        require(parsed.scheme == "http" and parsed.hostname == "127.0.0.1"
                and parsed.port is not None and not parsed.username and not parsed.password
                and not parsed.path and not parsed.query and not parsed.fragment,
                "literal loopback local Supabase required")
        self.api, self.key = api, key
        self.opener = urllib.request.build_opener(urllib.request.ProxyHandler({}), NoRedirect())

    def call(self, path, body=None, token=None, byte_range=None):
        headers = {"apikey": self.key}
        if token:
            headers["Authorization"] = "Bearer " + token
        if body is not None:
            headers["Content-Type"] = "application/json"
        if byte_range:
            headers["Range"] = byte_range
        req = urllib.request.Request(self.api + path,
            data=None if body is None else json.dumps(body).encode(), headers=headers,
            method="GET" if body is None else "POST")
        try:
            with self.opener.open(req, timeout=25) as response:
                return response.status, response.read()
        except urllib.error.HTTPError as exc:
            return exc.code, exc.read()

    def rpc(self, name, params, token):
        status, raw = self.call("/rest/v1/rpc/titus_radio_" + name, params, token)
        try:
            payload = json.loads(raw)
        except (ValueError, UnicodeError):
            payload = None
        return status, payload

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--db-url", required=True)
    parser.add_argument("--fixture", required=True, type=Path)
    parser.add_argument("--output", required=True, type=Path)
    args = parser.parse_args()
    require(re.fullmatch(r"postgresql://postgres:postgres@127[.]0[.]0[.]1:[0-9]+/postgres", args.db_url),
            "job-owned disposable database URI required")
    require(not any(os.getenv(k) for k in HOSTED), "hosted credentials forbidden")
    body = MIGRATION.read_bytes()
    require(hashlib.sha1(b"blob " + str(len(body)).encode() + bytes([0]) + body).hexdigest() == BLOB,
            "exact corrected Radio candidate required")
    spec = importlib.util.spec_from_file_location("local_auth", ROOT / "scripts/validate-atlas-c1-signed-http.py")
    auth = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(auth)
    sql = lambda q: auth.sql(args.db_url, q)
    require(sql("select current_setting('server_version_num')::int/10000") == "17", "PG17 required")
    require(sql("select (not exists(select 1 from titus.radio_publication_receipts_v1) and "
                "not exists(select 1 from titus.radio_publication_staging_v1) and "
                "not exists(select 1 from titus.radio_subscriptions_v1) and "
                "not exists(select 1 from titus.radio_stations_v1) and "
                "not exists(select 1 from titus.radio_distribution_rights_v1))") == "t",
            "fresh Radio circulation fixture required")
    fixture = json.loads(args.fixture.read_text())
    require(fixture["contract"] == "fictional_radio_signed_fixture_v1", "fictional fixture contract required")
    actors = fixture["actors"]
    require(set(actors) == set(ROLES), "four separate fixture actors required")
    for role in ROLES:
        for field in ("authUserId", "personId"):
            actors[role][field] = fixture_uuid(actors[role][field])
    require(len({a[k] for a in actors.values() for k in ("authUserId", "personId")}) == 8,
            "four independent Person and Auth identities required")
    require(sql("select count(*) from auth.users") == "4", "schema-only fixture with exactly four fictional users required")
    for role, actor in actors.items():
        user, person = actor["authUserId"], actor["personId"]
        email = "atlas-c1-radio-" + role + "@example.invalid"
        require(sql(f"select count(*) from auth.users u join reality.auth_person_bindings b "
                    f"on b.auth_user_id=u.id where u.id='{user}' and u.email='{email}' "
                    f"and b.person_entity_id='{person}' and b.binding_state='active'") == "1",
                "fixture Auth/Person binding mismatch")
    api, key = auth.local_status()
    http = LocalHTTP(api, key)
    sql("notify pgrst, 'reload schema'")
    tokens, sessions = {}, set()
    for role in ROLES:
        status, raw = http.call("/auth/v1/token?grant_type=password",
            {"email": "atlas-c1-radio-" + role + "@example.invalid", "password": auth.PASSWORD})
        require(status == 200, "fixture GoTrue sign-in failed: " + role)
        token = json.loads(raw)["access_token"]
        claims = auth.jwt_payload(token)
        session = exact_uuid(claims["session_id"])
        user = actors[role]["authUserId"]
        require(claims.get("sub") == user and claims.get("role") == "authenticated",
                "signed actor identity mismatch")
        require(session not in sessions and sql(f"select count(*) from auth.sessions where id='{session}' "
                f"and user_id='{user}'") == "1", "independent persisted GoTrue session required")
        sessions.add(session)
        tokens[role] = token

    def rpc(role, name, params, denied=False):
        status, data = http.rpc(name, params, tokens[role])
        if denied:
            require(status == 403 and isinstance(data, dict) and data.get("code") == "42501",
                    name + " did not return canonical authorization denial")
        else:
            require(status == 200, name + " failed HTTP " + str(status))
        return data

    def command(role, name, **params):
        return rpc(role, name + "_self_api_v1", params)

    def deny(role, name, **params):
        return rpc(role, name + "_self_api_v1", params, denied=True)

    def catalog(role):
        data = command(role, "catalog", p_program_id=None)
        require(data["personId"] == actors[role]["personId"], "catalog resolved wrong Person")
        for row in data["publications"]:
            require(set(row) == {"publicationId", "programId", "title", "editionId", "artifactRole", "publishedAt"},
                    "catalog leaks or changes metadata contract")
        return {row["publicationId"] for row in data["publications"]}

    def station(role, ledger, label):
        return command(role, "establish", p_ledger_id=ledger, p_station_id=None,
                       p_title=label, p_request_id=uid())["stationId"]

    def program(role, ledger, station_id, label):
        return command(role, "establish", p_ledger_id=ledger, p_station_id=station_id,
                       p_title=label, p_request_id=uid())["programId"]

    def subscribe(role, ledger, station_id, program_id, membership):
        offer = command(role, "offer_subscription", p_ledger_id=ledger, p_station_id=station_id,
            p_program_id=program_id, p_recipient_id=actors["listener"]["personId"],
            p_membership_id=membership, p_request_id=uid())["offerId"]
        deny("outsider", "accept_subscription", p_offer_id=offer, p_request_id=uid())
        require(not catalog("listener"), "offer alone created a publication")
        inbox = command("listener", "subscription_inbox")
        require(any(row.get("offerId") == offer for row in inbox["offers"]), "named recipient offer missing")
        require(not command("listener", "subscribed_stations")["subscriptions"] or
                all(row.get("programId") != program_id for row in command("listener", "subscribed_stations")["subscriptions"]),
                "unaccepted offer created entitlement")
        return command("listener", "accept_subscription", p_offer_id=offer,
                       p_request_id=uid())["subscriptionId"]

    def rights(role, edition, ledger, operation, predecessor=None):
        revoke = operation == "revoke"
        evidence = "fictional://radio/" + operation + "/" + edition["manifestationId"]
        params = dict(p_operation=operation, p_ledger_id=ledger, p_work_id=edition["workId"],
            p_expression_id=edition["expressionId"], p_manifestation_id=edition["manifestationId"],
            p_rights_component_id=edition["rightsComponentId"], p_evidence_locator=evidence,
            p_evidence_sha256=hashlib.sha256(evidence.encode()).hexdigest(),
            p_permitted_operations=[] if revoke else ["private_catalog", edition["operation"]],
            p_valid_from=None if revoke else "2020-01-01T00:00:00Z", p_valid_until=None,
            p_supersedes_right_id=predecessor, p_revocation_reason="Fictional revocation" if revoke else None,
            p_request_id=uid())
        deny("outsider", "distribution_rights", **params)
        result = command(role, "distribution_rights", **params)
        replay = command(role, "distribution_rights", **params)
        require(result["operation"] == operation and replay["rightId"] == result["rightId"]
                and replay["alreadyExists"] is True, "rights replay identity mismatch")
        return result["rightId"]

    ledgers = {r: fixture_uuid(fixture["ledgers"][r]) for r in ROLES[:2]}
    require(len(set(ledgers.values())) == 2, "independent institutions required")
    editions = fixture["editions"]
    require(set(editions) == {"audio-first", "audio-second", "written"}, "three exact editions required")
    for name, edition in editions.items():
        for field in ("workId", "expressionId", "manifestationId", "rightsComponentId"):
            edition[field] = fixture_uuid(edition[field])
        edition["artifactAdmissionId"] = exact_uuid(edition["artifactAdmissionId"])
        edition["operation"] = "private_read" if name == "written" else "private_stream"
        require(re.fullmatch(r"[0-9a-f]{64}", edition["sha256"]), "fixture byte digest required")
        require(isinstance(edition["byteSize"], int) and edition["byteSize"] >= 2, "fixture byte size required")
        parts = edition["storagePath"].split("/")
        require(len(parts) == 4 and parts[2] == ("written" if name == "written" else "listening")
                and re.fullmatch(r"[A-Za-z0-9_.-]+", parts[3]) and parts[3] not in (".", ".."),
                "native fixture Storage path required")
        workspace, production = exact_uuid(parts[0]), exact_uuid(parts[1])
        admission = edition["artifactAdmissionId"]
        require(sql(f"select count(*) from titus.radio_verified_artifact_admissions_v1 a "
                    f"join transcript_core.assets x on x.id=a.asset_id "
                    f"join transcript_core.productions p on p.workspace_id=x.workspace_id "
                    f"join titus.radio_transcript_source_bindings_v1 b on b.production_id=p.id "
                    f"and b.workspace_id=x.workspace_id and b.work_id=a.work_id "
                    f"and b.expression_id=a.expression_id and b.manifestation_id=a.manifestation_id "
                    f"where a.admission_id='{admission}' and x.workspace_id='{workspace}' "
                    f"and p.id='{production}' and x.storage_path like '{workspace}/{production}/%'") == "1",
                "actual bound native fixture production and artifact required")
        if name == "written":
            require(parts[3] == edition["sha256"] + ".pdf", "native content-addressed PDF required")
    require(len({e["manifestationId"] for e in editions.values()}) == 3, "distinct editions required")
    require(len({e["storagePath"] for e in editions.values()}) == 3, "distinct fixture objects required")
    station_a = station("publisher-a", ledgers["publisher-a"], "Fictional audio station")
    station_b = station("publisher-b", ledgers["publisher-b"], "Fictional written station")
    require(station_a != station_b, "station isolation")
    prog_a = program("publisher-a", ledgers["publisher-a"], station_a, "Fictional audio programme")
    prog_b = program("publisher-b", ledgers["publisher-b"], station_b, "Fictional written programme")
    deny("publisher-b", "establish", p_ledger_id=ledgers["publisher-a"],
         p_station_id=station_a, p_title="Forbidden", p_request_id=uid())
    membership = fixture_uuid(fixture["listenerMembershipId"])
    sub_a = subscribe("publisher-a", ledgers["publisher-a"], station_a, prog_a, membership)
    sub_b = subscribe("publisher-b", ledgers["publisher-b"], station_b, prog_b, None)
    require(sub_a != sub_b and not catalog("listener") and not catalog("outsider"), "initial catalog isolation")
    publications, permits, right_ids = {}, {}, {}

    def publish(name, role, programme):
        edition, ledger = editions[name], ledgers[role]
        right_id = rights(role, edition, ledger, "admit")
        right_ids[name] = right_id
        fields = dict(p_ledger_id=ledger, p_program_id=programme, p_work_id=edition["workId"],
            p_expression_id=edition["expressionId"], p_manifestation_id=edition["manifestationId"],
            p_artifact_admission_id=edition["artifactAdmissionId"], p_right_id=right_id)
        deny(role, "publish_edition", **fields, p_request_id=uid())
        deny("outsider", "stage_edition", **fields, p_request_id=uid())
        staged = command(role, "stage_edition", **fields, p_request_id=uid())
        require(staged["published"] is False and catalog("listener") == set(publications.values()),
                "staging changed publication visibility")
        deny("outsider", "publish_edition", **fields, p_request_id=uid())
        request = uid()
        receipt = command(role, "publish_edition", **fields, p_request_id=request)
        replay = command(role, "publish_edition", **fields, p_request_id=request)
        pid = receipt["publicationId"]
        require(receipt["published"] is True and receipt["editionId"] == edition["manifestationId"]
                and replay["publicationId"] == pid and replay["alreadyPublished"] is True,
                "explicit Publish or idempotent receipt failed")
        publications[name] = pid
        require(catalog("listener") == set(publications.values()) and not catalog("outsider"),
                "published recipient catalog mismatch")
        endpoint = "authorize_written_read" if name == "written" else "authorize_playback"
        deny("outsider", endpoint, p_publication_id=pid)
        permit = command("listener", endpoint, p_publication_id=pid)
        require(permit["editionId"] == edition["manifestationId"] and permit["storageBucket"] == BUCKET
                and permit["storagePath"] == edition["storagePath"] and permit["artifactSha256"] == edition["sha256"]
                and permit["byteSize"] == edition["byteSize"]
                and permit["mimeType"] == ("application/pdf" if name == "written" else "audio/mpeg"),
                "exact private permit correspondence failed")
        permits[name] = permit
        storage(name, "listener", True)
        storage(name, "outsider", False)

    def storage(name, actor, allowed):
        permit = permits[name]
        data = rpc(actor, "private_artifact_storage_access_self_v1",
                   dict(p_bucket=BUCKET, p_path=permit["storagePath"]))
        require(data is allowed, "per-request Storage predicate mismatch")
        path = "/storage/v1/object/authenticated/" + BUCKET + "/" + urllib.parse.quote(permit["storagePath"], safe="/")
        status, raw = http.call(path, token=tokens[actor], byte_range="bytes=0-1")
        if allowed:
            require(status == 206 and len(raw) == 2, "authorized byte-range read failed")
            status, raw = http.call(path, token=tokens[actor])
            require(status == 200 and len(raw) == permit["byteSize"]
                    and hashlib.sha256(raw).hexdigest() == permit["artifactSha256"], "authorized full-byte readback mismatch")
        else:
            require(status in (400, 401, 403, 404), "unauthorized Storage byte delivery")

    publish("audio-first", "publisher-a", prog_a)
    pid = publications["audio-first"]
    cursor = command("listener", "listening_cursor", p_publication_id=pid, p_position_seconds=42.125)
    reread = command("listener", "listening_cursor", p_publication_id=pid, p_position_seconds=None)
    require(cursor["positionSeconds"] == reread["positionSeconds"] == 42.125
            and cursor["isPlaybackEvidence"] is False and reread["isPlaybackEvidence"] is False,
            "resume cursor is not verified playback")
    deny("outsider", "listening_cursor", p_publication_id=pid, p_position_seconds=12)
    publish("audio-second", "publisher-a", prog_a)
    publish("written", "publisher-b", prog_b)
    deny("outsider", "end_subscription", p_subscription_id=sub_a, p_request_id=uid())
    command("listener", "end_subscription", p_subscription_id=sub_a, p_request_id=uid())
    require(catalog("listener") == {publications["written"]}, "subscription termination scope mismatch")
    for name in ("audio-first", "audio-second"):
        deny("listener", "authorize_playback", p_publication_id=publications[name])
        deny("listener", "listening_cursor", p_publication_id=publications[name], p_position_seconds=None)
        storage(name, "listener", False)
    storage("written", "listener", True)
    rights("publisher-b", editions["written"], ledgers["publisher-b"], "revoke", right_ids["written"])
    require(not catalog("listener"), "revoked right retained catalog visibility")
    deny("listener", "authorize_written_read", p_publication_id=publications["written"])
    storage("written", "listener", False)
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps({"migrationVersion": "20261214020139",
        "migrationBlob": BLOB, "signedCirculationJourney": "PASS",
        "scope": "fictional independent GoTrue actors, signed RPCs and private Storage bytes",
        "livePublication": False, "playbackEvidence": False,
        "fixtureAdmissionLifecycleProvenByThisScript": False}, indent=2) + "\n")

if __name__ == "__main__":
    main()
