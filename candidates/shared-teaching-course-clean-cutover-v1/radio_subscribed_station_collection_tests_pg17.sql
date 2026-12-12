-- HELD synthetic source projection only; fixture owner creates invented
-- originals. Never treat these as genuine consent, issuer or signed proof.
SAVEPOINT radio_collection_probe;
\i /source/candidates/shared-teaching-course-clean-cutover-v1/radio_subscribed_station_collection_candidate.sql
DO $blank$
DECLARE n text;
BEGIN
 FOREACH n IN ARRAY ARRAY['radio_stations_v1','radio_programs_v1','library_memberships_v1',
 'library_membership_endings_v1','radio_subscriptions_v1','radio_subscription_endings_v1'] LOOP
  IF has_table_privilege('anon','titus.'||n,'SELECT')
  OR has_table_privilege('authenticated','titus.'||n,'SELECT')
  OR has_table_privilege('authenticated','titus.'||n,'INSERT')
  OR NOT (SELECT relrowsecurity FROM pg_class WHERE oid=to_regclass('titus.'||n))
  THEN RAISE EXCEPTION 'Radio private original ACL widened'; END IF;
 END LOOP;
 IF EXISTS(SELECT FROM titus.radio_stations_v1) OR EXISTS(SELECT FROM titus.radio_subscriptions_v1)
 OR EXISTS(SELECT FROM titus.library_memberships_v1)
 OR has_function_privilege('anon','public.titus_radio_subscribed_stations_self_api_v1()','EXECUTE')
 OR NOT has_function_privilege('authenticated','public.titus_radio_subscribed_stations_self_api_v1()','EXECUTE')
 THEN RAISE EXCEPTION 'Radio source zero-seed/ACL violation'; END IF;
END $blank$;

INSERT INTO titus.radio_stations_v1(station_id,ledger_id,title,established_at)
VALUES
 ('f3000000-0000-4000-8000-000000000001','77777777-7777-4777-8777-777777777777','Fictional station',clock_timestamp()-interval '1 day'),
 ('f3000000-0000-4000-8000-000000000002','77777777-7777-4777-8777-777777777777','Fictional station',clock_timestamp()-interval '1 day');
INSERT INTO titus.radio_programs_v1(program_id,station_id,title,established_at)
VALUES
 ('f3000000-0000-4000-8000-000000000003','f3000000-0000-4000-8000-000000000001','First fictional program',clock_timestamp()-interval '1 day'),
 ('f3000000-0000-4000-8000-000000000004','f3000000-0000-4000-8000-000000000001','Second fictional program',clock_timestamp()-interval '1 day');
INSERT INTO titus.library_memberships_v1(membership_id,ledger_id,person_id,issuer_person_id,source_receipt,accepted_at)
VALUES('f3000000-0000-4000-8000-000000000005','77777777-7777-4777-8777-777777777777',
 'dddddddd-dddd-4ddd-8ddd-dddddddddddd','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',
 'fictional-membership-1',clock_timestamp()-interval '1 hour');
INSERT INTO titus.radio_subscriptions_v1(subscription_id,station_id,ledger_id,program_id,person_id,membership_id,issuer_person_id,source_receipt,accepted_at)
VALUES
 ('f3000000-0000-4000-8000-000000000011','f3000000-0000-4000-8000-000000000001','77777777-7777-4777-8777-777777777777','f3000000-0000-4000-8000-000000000003','dddddddd-dddd-4ddd-8ddd-dddddddddddd','f3000000-0000-4000-8000-000000000005','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','fictional-subscription-1',clock_timestamp()-interval '30 minutes'),
 ('f3000000-0000-4000-8000-000000000012','f3000000-0000-4000-8000-000000000001','77777777-7777-4777-8777-777777777777','f3000000-0000-4000-8000-000000000004','dddddddd-dddd-4ddd-8ddd-dddddddddddd','f3000000-0000-4000-8000-000000000005','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','fictional-subscription-2',clock_timestamp()-interval '30 minutes'),
 ('f3000000-0000-4000-8000-000000000013','f3000000-0000-4000-8000-000000000002','77777777-7777-4777-8777-777777777777',NULL,'dddddddd-dddd-4ddd-8ddd-dddddddddddd',NULL,'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','fictional-subscription-3',clock_timestamp()-interval '30 minutes');
-- Expired independent subscription must not reappear as a cover.
INSERT INTO titus.radio_subscriptions_v1(subscription_id,station_id,ledger_id,person_id,issuer_person_id,source_receipt,accepted_at,valid_until)
VALUES('f3000000-0000-4000-8000-000000000014','f3000000-0000-4000-8000-000000000001','77777777-7777-4777-8777-777777777777','dddddddd-dddd-4ddd-8ddd-dddddddddddd','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','fictional-expired-subscription',clock_timestamp()-interval '2 hours',clock_timestamp()-interval '1 hour');

SET LOCAL ROLE authenticated;
SET LOCAL request.jwt.claims='{"sub":"cccccccc-cccc-4ccc-8ccc-cccccccccccc","session_id":"5ccccccc-cccc-4ccc-8ccc-cccccccccccc"}';
DO $subscriber$
DECLARE r jsonb;
BEGIN
 r:=public.titus_radio_subscribed_stations_self_api_v1();
 IF r->>'personId' IS DISTINCT FROM 'dddddddd-dddd-4ddd-8ddd-dddddddddddd'
 OR r->>'contractVersion' IS DISTINCT FROM 'titus_radio_subscribed_stations_v1'
 OR jsonb_array_length(r->'subscriptions')<>3
 OR r->'subscriptions'->0->>'stationId' IS DISTINCT FROM 'f3000000-0000-4000-8000-000000000001'
 OR r->'subscriptions'->2->>'stationId' IS DISTINCT FROM 'f3000000-0000-4000-8000-000000000002'
 OR r->'subscriptions'->0->>'programName' IS DISTINCT FROM 'First fictional program'
 OR r->'subscriptions'->2->>'programId' IS DISTINCT FROM NULL
 OR r->'subscriptions'->2->>'programName' IS DISTINCT FROM NULL
 THEN RAISE EXCEPTION 'subscription projection missing or mixed station originals'; END IF;
END $subscriber$;
-- The Course author and membership issuer gets no subscriptions by those facts.
SET LOCAL request.jwt.claims='{"sub":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa","session_id":"5aaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa"}';
DO $other$
BEGIN
 IF public.titus_radio_subscribed_stations_self_api_v1()->'subscriptions' IS DISTINCT FROM '[]'::jsonb
 THEN RAISE EXCEPTION 'other Person received subscriber catalog'; END IF;
END $other$;
SET LOCAL request.jwt.claims='{"sub":"cccccccc-cccc-4ccc-8ccc-cccccccccccc","session_id":"5aaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa"}';
DO $bad_session$
DECLARE denied boolean:=false;
BEGIN
 BEGIN PERFORM public.titus_radio_subscribed_stations_self_api_v1();
 EXCEPTION WHEN insufficient_privilege THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'wrong session obtained station source'; END IF;
END $bad_session$;
RESET ROLE;

DO $foreign_keys$
DECLARE denied boolean:=false;
BEGIN
 BEGIN
  INSERT INTO titus.radio_subscriptions_v1(station_id,ledger_id,program_id,person_id,issuer_person_id,source_receipt,accepted_at)
  VALUES('f3000000-0000-4000-8000-000000000002','77777777-7777-4777-8777-777777777777',
  'f3000000-0000-4000-8000-000000000003','dddddddd-dddd-4ddd-8ddd-dddddddddddd','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','fictional-invalid-program',clock_timestamp());
 EXCEPTION WHEN foreign_key_violation THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'cross-station program accepted'; END IF;
 denied:=false;
 BEGIN
  INSERT INTO titus.radio_subscriptions_v1(station_id,ledger_id,person_id,membership_id,issuer_person_id,source_receipt,accepted_at)
  VALUES('f3000000-0000-4000-8000-000000000001','77777777-7777-4777-8777-777777777777',
  'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','f3000000-0000-4000-8000-000000000005',
  'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','fictional-invalid-member',clock_timestamp());
 EXCEPTION WHEN foreign_key_violation THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'another Person borrowed membership'; END IF;
 denied:=false;
 BEGIN
  UPDATE titus.radio_subscriptions_v1 SET program_id=NULL WHERE subscription_id='f3000000-0000-4000-8000-000000000011';
 EXCEPTION WHEN object_not_in_prerequisite_state THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'subscription original rewritten'; END IF;
END $foreign_keys$;

INSERT INTO titus.library_membership_endings_v1 VALUES(
 'f3000000-0000-4000-8000-000000000005','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','fictional-membership-ending',clock_timestamp());
SET LOCAL ROLE authenticated;
SET LOCAL request.jwt.claims='{"sub":"cccccccc-cccc-4ccc-8ccc-cccccccccccc","session_id":"5ccccccc-cccc-4ccc-8ccc-cccccccccccc"}';
DO $membership_end$
DECLARE r jsonb;
BEGIN
 r:=public.titus_radio_subscribed_stations_self_api_v1();
 IF jsonb_array_length(r->'subscriptions')<>1
 OR r->'subscriptions'->0->>'subscriptionId' IS DISTINCT FROM 'f3000000-0000-4000-8000-000000000013'
 THEN RAISE EXCEPTION 'ended membership affected unrelated subscription or retained included programs'; END IF;
END $membership_end$;
RESET ROLE;
INSERT INTO titus.radio_subscription_endings_v1 VALUES(
 'f3000000-0000-4000-8000-000000000013','dddddddd-dddd-4ddd-8ddd-dddddddddddd','fictional-subscription-ending',clock_timestamp());
SET LOCAL ROLE authenticated;
DO $subscription_end$
BEGIN
 IF public.titus_radio_subscribed_stations_self_api_v1()->'subscriptions' IS DISTINCT FROM '[]'::jsonb
 THEN RAISE EXCEPTION 'ended subscriber still received station'; END IF;
END $subscription_end$;
RESET ROLE;

-- Compile and exercise the held publication/catalog adapter in the same
-- network-isolated PG17 rollback. These schemas are fictional test fixtures.
CREATE SCHEMA wnph;
CREATE TABLE wnph.historical_works(
 id uuid PRIMARY KEY, canonical_key text NOT NULL UNIQUE, canonical_label text NOT NULL);
CREATE TABLE wnph.expressions(
 id uuid PRIMARY KEY, canonical_key text NOT NULL UNIQUE, work_id uuid NOT NULL REFERENCES wnph.historical_works(id));
CREATE TABLE wnph.manifestations(
 id uuid PRIMARY KEY, canonical_key text NOT NULL UNIQUE, status text NOT NULL);
CREATE TABLE wnph.expression_manifestations(
 id uuid PRIMARY KEY, expression_id uuid NOT NULL REFERENCES wnph.expressions(id),
 manifestation_id uuid NOT NULL REFERENCES wnph.manifestations(id));
CREATE TABLE wnph.rights_determinations(id uuid PRIMARY KEY,overall_status text NOT NULL,supersedes_determination_id uuid);
CREATE TABLE wnph.rights_components(
 id uuid PRIMARY KEY, determination_id uuid NOT NULL REFERENCES wnph.rights_determinations(id),
 component_status text NOT NULL, work_id uuid, expression_id uuid, manifestation_id uuid,
 rationale text,supersedes_component_id uuid);
CREATE SCHEMA transcript_core;
CREATE TABLE transcript_core.delivery_packages(id uuid PRIMARY KEY);
CREATE TABLE transcript_core.assets(id uuid PRIMARY KEY,storage_bucket text,storage_path text,content_hash text,byte_size bigint,mime_type text);
CREATE SCHEMA IF NOT EXISTS storage;
CREATE TABLE IF NOT EXISTS storage.objects(bucket_id text NOT NULL,name text NOT NULL,PRIMARY KEY(bucket_id,name));
CREATE TABLE transcript_core.delivery_package_artifacts(
 delivery_package_id uuid REFERENCES transcript_core.delivery_packages(id),
 asset_id uuid REFERENCES transcript_core.assets(id), artifact_sha256 text, byte_size bigint,
 source_master_sha256 text, export_receipt_sha256 text);
CREATE TABLE IF NOT EXISTS reality.responsibility_relations(id uuid PRIMARY KEY);
CREATE FUNCTION titus.require_radio_operator_self_v1(p_ledger_id uuid,p_operation text)
RETURNS jsonb LANGUAGE sql STABLE AS $test$
 SELECT CASE WHEN p_operation IN ('stage_edition','publish_edition') AND p_ledger_id='77777777-7777-4777-8777-777777777777'
  THEN jsonb_build_object('personId','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','responsibilityId','f8000000-0000-4000-8000-000000000001')
  WHEN p_operation IN ('stage_edition','publish_edition') AND p_ledger_id='88888888-8888-4888-8888-888888888888'
  THEN jsonb_build_object('personId','eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee','responsibilityId','f8000000-0000-4000-8000-000000000002')
  ELSE NULL END $test$;

\i /source/candidates/shared-teaching-course-clean-cutover-v1/radio_publication_circulation_candidate.sql

DO $radio_publication_shape$
BEGIN
 IF to_regprocedure('public.titus_radio_publish_edition_self_api_v1(uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid)') IS NULL
 OR to_regprocedure('public.titus_radio_stage_edition_self_api_v1(uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid)') IS NULL
 OR to_regprocedure('public.titus_radio_catalog_self_api_v1(uuid)') IS NULL
 OR to_regprocedure('public.titus_radio_publication_workspace_self_api_v1(uuid)') IS NULL
 OR to_regprocedure('public.titus_radio_authorize_playback_self_api_v1(uuid)') IS NULL
 OR to_regprocedure('public.titus_radio_authorize_written_read_self_api_v1(uuid)') IS NULL
 OR to_regprocedure('public.titus_radio_listening_cursor_self_api_v1(uuid,numeric)') IS NULL
 OR to_regprocedure('titus.radio_publication_entitled_self_v1(uuid,text)') IS NULL
 OR NOT (SELECT relrowsecurity FROM pg_class WHERE oid='titus.radio_publication_receipts_v1'::regclass)
 OR has_table_privilege('authenticated','titus.radio_publication_receipts_v1','SELECT')
 OR (CASE WHEN to_regrole('service_role') IS NULL THEN false ELSE has_table_privilege('service_role','titus.radio_verified_artifact_admissions_v1','INSERT') END)
 THEN RAISE EXCEPTION 'Radio publication source shape or private ACL changed'; END IF;
 IF EXISTS(SELECT 1 FROM titus.radio_publication_receipts_v1)
 OR EXISTS(SELECT 1 FROM titus.radio_publication_staging_v1)
 OR EXISTS(SELECT 1 FROM titus.radio_distribution_rights_v1)
 OR EXISTS(SELECT 1 FROM titus.radio_verified_artifact_admissions_v1)
 THEN RAISE EXCEPTION 'synthetic publication source unexpectedly seeded real-like rows'; END IF;
END $radio_publication_shape$;

RESET ROLE;
INSERT INTO reality.entities(id,entity_kind,stable_key) VALUES
 ('eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee','person','fictional-second-publisher'),
 ('55555555-5555-4555-8555-555555555555','business','fictional-second-institution');
INSERT INTO ledger.ledgers(id,subject_entity_id,ledger_state,retired_at)
 VALUES('88888888-8888-4888-8888-888888888888','55555555-5555-4555-8555-555555555555','active',NULL);
INSERT INTO reality.responsibility_relations(id) VALUES
 ('f8000000-0000-4000-8000-000000000001'),('f8000000-0000-4000-8000-000000000002');
INSERT INTO titus.radio_stations_v1(station_id,ledger_id,title,established_at)
 VALUES('f6000000-0000-4000-8000-000000000002','88888888-8888-4888-8888-888888888888','Second fictional institution',clock_timestamp()-interval '1 day');
INSERT INTO titus.radio_programs_v1(program_id,station_id,title,established_at) VALUES
 ('f7000000-0000-4000-8000-000000000001','f3000000-0000-4000-8000-000000000001','Fictional audio program',clock_timestamp()-interval '1 day'),
 ('f7000000-0000-4000-8000-000000000002','f6000000-0000-4000-8000-000000000002','Fictional written program',clock_timestamp()-interval '1 day'),
 ('f7000000-0000-4000-8000-000000000003','f3000000-0000-4000-8000-000000000001','Fictional alternate audio program',clock_timestamp()-interval '1 day');
INSERT INTO titus.radio_subscriptions_v1(subscription_id,station_id,ledger_id,program_id,person_id,issuer_person_id,source_receipt,accepted_at) VALUES
 ('f7000000-0000-4000-8000-000000000011','f3000000-0000-4000-8000-000000000001','77777777-7777-4777-8777-777777777777','f7000000-0000-4000-8000-000000000001','dddddddd-dddd-4ddd-8ddd-dddddddddddd','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','fictional-audio-subscription',clock_timestamp()-interval '1 hour'),
 ('f7000000-0000-4000-8000-000000000012','f6000000-0000-4000-8000-000000000002','88888888-8888-4888-8888-888888888888','f7000000-0000-4000-8000-000000000002','dddddddd-dddd-4ddd-8ddd-dddddddddddd','eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee','fictional-written-subscription',clock_timestamp()-interval '1 hour'),
 ('f7000000-0000-4000-8000-000000000013','f3000000-0000-4000-8000-000000000001','77777777-7777-4777-8777-777777777777','f7000000-0000-4000-8000-000000000003','dddddddd-dddd-4ddd-8ddd-dddddddddddd','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','fictional-second-audio-program-subscription',clock_timestamp()-interval '1 hour');
INSERT INTO wnph.historical_works(id,canonical_key,canonical_label) VALUES
 ('f9000000-0000-4000-8000-000000000001','fictional-audio-work','Fictional audio Work'),
 ('f9000000-0000-4000-8000-000000000002','fictional-written-work','Fictional written Work');
INSERT INTO wnph.expressions(id,canonical_key,work_id) VALUES
 ('f9000000-0000-4000-8000-000000000011','fictional-audio-expression','f9000000-0000-4000-8000-000000000001'),
 ('f9000000-0000-4000-8000-000000000012','fictional-written-expression','f9000000-0000-4000-8000-000000000002');
INSERT INTO wnph.manifestations(id,canonical_key,status) VALUES
 ('f9000000-0000-4000-8000-000000000021','fictional-audio-edition','established'),
 ('f9000000-0000-4000-8000-000000000022','fictional-written-edition','established');
INSERT INTO wnph.expression_manifestations(id,expression_id,manifestation_id) VALUES
 ('f9000000-0000-4000-8000-000000000031','f9000000-0000-4000-8000-000000000011','f9000000-0000-4000-8000-000000000021'),
 ('f9000000-0000-4000-8000-000000000032','f9000000-0000-4000-8000-000000000012','f9000000-0000-4000-8000-000000000022');
INSERT INTO wnph.rights_determinations(id,overall_status) VALUES
 ('f9000000-0000-4000-8000-000000000041','cleared'),('f9000000-0000-4000-8000-000000000042','cleared');
INSERT INTO wnph.rights_components(id,determination_id,component_status,work_id,rationale) VALUES
 ('f9000000-0000-4000-8000-000000000051','f9000000-0000-4000-8000-000000000041','licensed','f9000000-0000-4000-8000-000000000001','Fictional signed private-stream grant'),
 ('f9000000-0000-4000-8000-000000000052','f9000000-0000-4000-8000-000000000042','licensed','f9000000-0000-4000-8000-000000000002','Fictional signed private-read grant');
INSERT INTO titus.radio_distribution_rights_v1(right_id,right_key,rights_component_id,work_id,expression_id,manifestation_id,grantor_label,evidence_locator,evidence_sha256,permitted_operations,valid_from) VALUES
 ('f9000000-0000-4000-8000-000000000061','fictional-audio-right','f9000000-0000-4000-8000-000000000051','f9000000-0000-4000-8000-000000000001','f9000000-0000-4000-8000-000000000011','f9000000-0000-4000-8000-000000000021','Fictional grantor','fixture://audio-right',repeat('1',64),ARRAY['private_catalog','private_stream'],clock_timestamp()-interval '1 hour'),
 ('f9000000-0000-4000-8000-000000000062','fictional-written-right','f9000000-0000-4000-8000-000000000052','f9000000-0000-4000-8000-000000000002','f9000000-0000-4000-8000-000000000012','f9000000-0000-4000-8000-000000000022','Fictional grantor','fixture://written-right',repeat('2',64),ARRAY['private_catalog','private_read'],clock_timestamp()-interval '1 hour');
INSERT INTO transcript_core.delivery_packages(id) VALUES ('f9000000-0000-4000-8000-000000000071'),('f9000000-0000-4000-8000-000000000072');
INSERT INTO transcript_core.assets(id,storage_bucket,storage_path,content_hash,byte_size,mime_type) VALUES
 ('f9000000-0000-4000-8000-000000000081','generated-renders','fictional/audio.mp3',repeat('a',64),64,'audio/mpeg'),
 ('f9000000-0000-4000-8000-000000000082','generated-renders','fictional/written.pdf',repeat('b',64),128,'application/pdf');
INSERT INTO storage.objects(bucket_id,name) VALUES ('generated-renders','fictional/audio.mp3'),('generated-renders','fictional/written.pdf');
INSERT INTO transcript_core.delivery_package_artifacts(delivery_package_id,asset_id,artifact_sha256,byte_size,source_master_sha256,export_receipt_sha256) VALUES
 ('f9000000-0000-4000-8000-000000000071','f9000000-0000-4000-8000-000000000081',repeat('a',64),64,repeat('c',64),repeat('d',64)),
 ('f9000000-0000-4000-8000-000000000072','f9000000-0000-4000-8000-000000000082',repeat('b',64),128,repeat('e',64),repeat('f',64));
INSERT INTO titus.radio_verified_artifact_admissions_v1(admission_id,admission_key,work_id,expression_id,manifestation_id,delivery_package_id,asset_id,artifact_role,artifact_sha256,byte_size,source_master_sha256,export_receipt_sha256,readback_sha256,verification_receipt_sha256,verified_at) VALUES
 ('f9000000-0000-4000-8000-000000000091','fictional-audio-admission','f9000000-0000-4000-8000-000000000001','f9000000-0000-4000-8000-000000000011','f9000000-0000-4000-8000-000000000021','f9000000-0000-4000-8000-000000000071','f9000000-0000-4000-8000-000000000081','listening_mp3',repeat('a',64),64,repeat('c',64),repeat('d',64),repeat('a',64),repeat('9',64),clock_timestamp()),
 ('f9000000-0000-4000-8000-000000000092','fictional-written-admission','f9000000-0000-4000-8000-000000000002','f9000000-0000-4000-8000-000000000012','f9000000-0000-4000-8000-000000000022','f9000000-0000-4000-8000-000000000072','f9000000-0000-4000-8000-000000000082','written_pdf',repeat('b',64),128,repeat('e',64),repeat('f',64),repeat('b',64),repeat('8',64),clock_timestamp());

SET LOCAL ROLE authenticated;
SET LOCAL request.jwt.claims='{"sub":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa","session_id":"5aaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa"}';
DO $publisher_workspace_a$
DECLARE a jsonb;
BEGIN
 a:=public.titus_radio_publication_workspace_self_api_v1('77777777-7777-4777-8777-777777777777');
 IF NOT EXISTS(SELECT 1 FROM jsonb_array_elements(a->'eligibleEditions') q WHERE q->>'artifactAdmissionId'='f9000000-0000-4000-8000-000000000091' AND q->>'artifactRole'='listening_mp3')
 OR a->>'personId' IS DISTINCT FROM 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb'
 THEN RAISE EXCEPTION 'first publisher workspace did not return exact audio candidate: %',a; END IF;
 PERFORM public.titus_radio_stage_edition_self_api_v1('77777777-7777-4777-8777-777777777777','f7000000-0000-4000-8000-000000000001','f9000000-0000-4000-8000-000000000001','f9000000-0000-4000-8000-000000000011','f9000000-0000-4000-8000-000000000021','f9000000-0000-4000-8000-000000000091','f9000000-0000-4000-8000-000000000061','f9000000-0000-4000-8000-000000000101');
 PERFORM public.titus_radio_stage_edition_self_api_v1('77777777-7777-4777-8777-777777777777','f7000000-0000-4000-8000-000000000003','f9000000-0000-4000-8000-000000000001','f9000000-0000-4000-8000-000000000011','f9000000-0000-4000-8000-000000000021','f9000000-0000-4000-8000-000000000091','f9000000-0000-4000-8000-000000000061','f9000000-0000-4000-8000-000000000103');
END $publisher_workspace_a$;
SET LOCAL request.jwt.claims='{"sub":"eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee","session_id":"5eeeeeee-eeee-4eee-8eee-eeeeeeeeeeee"}';
DO $publisher_workspace_b$
DECLARE b jsonb;
BEGIN
 b:=public.titus_radio_publication_workspace_self_api_v1('88888888-8888-4888-8888-888888888888');
 IF NOT EXISTS(SELECT 1 FROM jsonb_array_elements(b->'eligibleEditions') q WHERE q->>'artifactAdmissionId'='f9000000-0000-4000-8000-000000000092' AND q->>'artifactRole'='written_pdf')
 OR b->>'personId' IS DISTINCT FROM 'eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee'
 THEN RAISE EXCEPTION 'second publisher workspace did not return exact written candidate: %',b; END IF;
 PERFORM public.titus_radio_stage_edition_self_api_v1('88888888-8888-4888-8888-888888888888','f7000000-0000-4000-8000-000000000002','f9000000-0000-4000-8000-000000000002','f9000000-0000-4000-8000-000000000012','f9000000-0000-4000-8000-000000000022','f9000000-0000-4000-8000-000000000092','f9000000-0000-4000-8000-000000000062','f9000000-0000-4000-8000-000000000102');
END $publisher_workspace_b$;
SET LOCAL request.jwt.claims='{"sub":"cccccccc-cccc-4ccc-8ccc-cccccccccccc","session_id":"5ccccccc-cccc-4ccc-8ccc-cccccccccccc"}';
DO $staging_private$
BEGIN IF public.titus_radio_catalog_self_api_v1(NULL)->'publications' IS DISTINCT FROM '[]'::jsonb
 THEN RAISE EXCEPTION 'private staging appeared in subscriber catalog'; END IF; END $staging_private$;
SET LOCAL request.jwt.claims='{"sub":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa","session_id":"5aaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa"}';
DO $publish_audio$
DECLARE r jsonb;
BEGIN
 r:=public.titus_radio_publish_edition_self_api_v1('77777777-7777-4777-8777-777777777777','f7000000-0000-4000-8000-000000000001','f9000000-0000-4000-8000-000000000001','f9000000-0000-4000-8000-000000000011','f9000000-0000-4000-8000-000000000021','f9000000-0000-4000-8000-000000000091','f9000000-0000-4000-8000-000000000061','f9000000-0000-4000-8000-000000000111');
 IF r->>'published' IS DISTINCT FROM 'true' THEN RAISE EXCEPTION 'explicit audio Publish failed'; END IF;
 r:=public.titus_radio_publish_edition_self_api_v1('77777777-7777-4777-8777-777777777777','f7000000-0000-4000-8000-000000000003','f9000000-0000-4000-8000-000000000001','f9000000-0000-4000-8000-000000000011','f9000000-0000-4000-8000-000000000021','f9000000-0000-4000-8000-000000000091','f9000000-0000-4000-8000-000000000061','f9000000-0000-4000-8000-000000000113');
 IF r->>'published' IS DISTINCT FROM 'true' THEN RAISE EXCEPTION 'second publication of same Edition failed'; END IF;
END $publish_audio$;
SET LOCAL request.jwt.claims='{"sub":"cccccccc-cccc-4ccc-8ccc-cccccccccccc","session_id":"5ccccccc-cccc-4ccc-8ccc-cccccccccccc"}';
DO $audio_listener$
DECLARE r jsonb;cursor_state jsonb;
BEGIN
 r:=public.titus_radio_catalog_self_api_v1(NULL);
 IF jsonb_array_length(r->'publications')<>2 OR NOT EXISTS(SELECT 1 FROM jsonb_array_elements(r->'publications') q WHERE q->>'artifactRole'='listening_mp3' AND q->>'programId'='f7000000-0000-4000-8000-000000000003') THEN RAISE EXCEPTION 'same Edition publication missing from authorized catalog'; END IF;
 SELECT x INTO r FROM jsonb_array_elements(r->'publications') x WHERE x->>'programId'='f7000000-0000-4000-8000-000000000001';
 r:=public.titus_radio_authorize_playback_self_api_v1((r->>'publicationId')::uuid);
 IF r->>'mimeType'<>'audio/mpeg' OR r->>'storageBucket'<>'generated-renders' THEN RAISE EXCEPTION 'subscriber playback permit missing'; END IF;
 cursor_state:=public.titus_radio_listening_cursor_self_api_v1((r->>'publicationId')::uuid,42.125);
 IF cursor_state->>'positionSeconds'<>'42.125' OR cursor_state->>'isPlaybackEvidence'<>'false' OR cursor_state->>'editionId'<>'f9000000-0000-4000-8000-000000000021' THEN RAISE EXCEPTION 'canonical Edition cursor failed'; END IF;
 SELECT x INTO r FROM jsonb_array_elements(public.titus_radio_catalog_self_api_v1(NULL)->'publications') x WHERE x->>'programId'='f7000000-0000-4000-8000-000000000003';
 cursor_state:=public.titus_radio_listening_cursor_self_api_v1((r->>'publicationId')::uuid,NULL);
 IF cursor_state->>'positionSeconds'<>'42.125' OR cursor_state->>'editionId'<>'f9000000-0000-4000-8000-000000000021' OR cursor_state->>'isPlaybackEvidence'<>'false' THEN RAISE EXCEPTION 'cursor did not continue across publications of one Edition'; END IF;
 IF NOT public.titus_radio_private_artifact_storage_access_self_v1('generated-renders','fictional/audio.mp3') THEN RAISE EXCEPTION 'private audio Storage authorization denied'; END IF;
END $audio_listener$;
SET LOCAL request.jwt.claims='{"sub":"eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee","session_id":"5eeeeeee-eeee-4eee-8eee-eeeeeeeeeeee"}';
DO $publisher_b$
DECLARE result jsonb;
BEGIN
 result:=public.titus_radio_publish_edition_self_api_v1('88888888-8888-4888-8888-888888888888','f7000000-0000-4000-8000-000000000002','f9000000-0000-4000-8000-000000000002','f9000000-0000-4000-8000-000000000012','f9000000-0000-4000-8000-000000000022','f9000000-0000-4000-8000-000000000092','f9000000-0000-4000-8000-000000000062','f9000000-0000-4000-8000-000000000121');
 IF result->>'published' IS DISTINCT FROM 'true' THEN RAISE EXCEPTION 'second publisher could not publish within its own Ledger'; END IF;
END $publisher_b$;
SET LOCAL request.jwt.claims='{"sub":"cccccccc-cccc-4ccc-8ccc-cccccccccccc","session_id":"5ccccccc-cccc-4ccc-8ccc-cccccccccccc"}';
DO $written_listener$
DECLARE r jsonb;
BEGIN
 r:=public.titus_radio_catalog_self_api_v1(NULL);
 IF jsonb_array_length(r->'publications')<>3 OR NOT EXISTS(SELECT 1 FROM jsonb_array_elements(r->'publications') x WHERE x->>'artifactRole'='written_pdf') THEN RAISE EXCEPTION 'written publication missing from subscriber catalog'; END IF;
 SELECT x INTO r FROM jsonb_array_elements(r->'publications') x WHERE x->>'artifactRole'='written_pdf';
 r:=public.titus_radio_authorize_written_read_self_api_v1((r->>'publicationId')::uuid);
 IF r->>'mimeType'<>'application/pdf' OR NOT public.titus_radio_private_artifact_storage_access_self_v1('generated-renders','fictional/written.pdf')
 THEN RAISE EXCEPTION 'private written Edition access denied'; END IF;
END $written_listener$;
SET LOCAL request.jwt.claims='{"sub":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa","session_id":"5aaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa"}';
DO $unauthorized_listener$
DECLARE denied boolean:=false;
BEGIN
 BEGIN PERFORM public.titus_radio_authorize_playback_self_api_v1('f9000000-0000-4000-8000-000000000111');
 EXCEPTION WHEN insufficient_privilege THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'unsubscribed Person bypassed private playback'; END IF;
END $unauthorized_listener$;
RESET ROLE;

SET LOCAL ROLE authenticated;
DO $radio_catalog_empty$
DECLARE result jsonb;
BEGIN
 result:=public.titus_radio_catalog_self_api_v1(NULL);
 IF result->>'contractVersion' IS DISTINCT FROM 'titus_radio_catalog_v1'
 OR result->'publications' IS DISTINCT FROM '[]'::jsonb
 THEN RAISE EXCEPTION 'empty private Radio catalog contract mismatch'; END IF;
END $radio_catalog_empty$;
DO $radio_private_denials$
DECLARE denied boolean:=false;
BEGIN
 BEGIN PERFORM public.titus_radio_authorize_playback_self_api_v1('f3000000-0000-4000-8000-000000000099');
 EXCEPTION WHEN insufficient_privilege THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'unauthorized audio publication was exposed'; END IF;
 denied:=false;
 BEGIN PERFORM public.titus_radio_listening_cursor_self_api_v1('f3000000-0000-4000-8000-000000000099',12);
 EXCEPTION WHEN insufficient_privilege THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'unauthorized listening cursor was accepted'; END IF;
 IF public.titus_radio_private_artifact_storage_access_self_v1('generated-renders','fictional/object.mp3')
 THEN RAISE EXCEPTION 'unauthorized Storage object passed private Radio policy'; END IF;
END $radio_private_denials$;
RESET ROLE;

ROLLBACK TO SAVEPOINT radio_collection_probe;
