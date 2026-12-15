\set ON_ERROR_STOP on
CREATE ROLE anon; CREATE ROLE authenticated; CREATE ROLE service_role;
CREATE SCHEMA titus; CREATE SCHEMA wnph; CREATE SCHEMA storage; CREATE SCHEMA transcript_core; CREATE SCHEMA auth;
CREATE TABLE titus.personal_accounts_v1(person_id uuid PRIMARY KEY);
CREATE TABLE titus.radio_completed_production_intakes_v1(intake_id uuid PRIMARY KEY,ledger_id uuid,institution_id uuid,actor_id uuid,responsibility_id uuid,title text,workspace_id uuid);
CREATE TABLE wnph.historical_works(id uuid PRIMARY KEY,canonical_key text,canonical_label text,work_type text,status text);
CREATE TABLE wnph.expressions(id uuid PRIMARY KEY,canonical_key text,work_id uuid,expression_type text,status text);
CREATE TABLE wnph.manifestations(id uuid PRIMARY KEY,canonical_key text,format_statement text,status text);
CREATE TABLE wnph.expression_manifestations(id uuid DEFAULT gen_random_uuid(),expression_id uuid,manifestation_id uuid,relationship_type text,status text,supersedes_relationship_id uuid);
CREATE TABLE titus.radio_completed_production_bindings_v1(binding_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),intake_id uuid UNIQUE,ledger_id uuid NOT NULL,producer_id uuid NOT NULL,work_id uuid,expression_id uuid,manifestation_id uuid UNIQUE,metadata_asset_id uuid,primary_asset_id uuid,package_sha256 text,bound_by_person_id uuid,responsibility_id uuid NOT NULL,request_id uuid,bound_at timestamptz DEFAULT clock_timestamp(),UNIQUE(ledger_id,package_sha256));
CREATE TABLE titus.radio_completed_media_verifications_v1(binding_id uuid,package_sha256 text,verified_by_person_id uuid,authority_relation_id uuid,report_sha256 text,verified_at timestamptz,structural_report jsonb);
CREATE TABLE titus.radio_completed_current_assets_v1(intake_id uuid,asset_id uuid,asset_role text,ordinal int,mime_type text,expected_sha256 text,byte_size bigint,storage_bucket text,storage_path text,slot_id uuid,object_id uuid,object_version text);
CREATE TABLE titus.radio_verified_artifact_admissions_v1(completed_binding_id uuid,verification_receipt_sha256 text);
CREATE TABLE storage.objects(id uuid PRIMARY KEY);
CREATE TABLE transcript_core.assets(id uuid PRIMARY KEY);
CREATE TABLE transcript_core.workspace_memberships(workspace_id uuid,user_id uuid,role text);
CREATE FUNCTION public.fixture_id(n int) RETURNS uuid LANGUAGE sql IMMUTABLE AS $$ SELECT ('00000000-0000-4000-8000-'||lpad(n::text,12,'0'))::uuid $$;
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql AS $$ SELECT nullif(current_setting('test.user',true),'')::uuid $$;
CREATE FUNCTION titus.require_completed_intake_session_v1() RETURNS uuid LANGUAGE sql AS $$ SELECT public.fixture_id(99) $$;
CREATE FUNCTION titus.radio_completed_intake_current_self_v1(p_intake_id uuid) RETURNS titus.radio_completed_production_intakes_v1 LANGUAGE plpgsql AS $$ DECLARE i titus.radio_completed_production_intakes_v1; BEGIN SELECT * INTO i FROM titus.radio_completed_production_intakes_v1 WHERE intake_id=p_intake_id AND actor_id=auth.uid(); IF NOT FOUND THEN RAISE EXCEPTION 'foreign intake' USING ERRCODE='42501'; END IF; RETURN i; END $$;
CREATE FUNCTION titus.require_radio_completed_intake_self_v1(p_ledger_id uuid) RETURNS jsonb LANGUAGE sql AS $$ SELECT jsonb_build_object('personId',auth.uid(),'responsibilityId',NULL) $$;
CREATE FUNCTION titus.radio_completed_package_digest_v1(p uuid) RETURNS text LANGUAGE sql AS $$ SELECT CASE WHEN count(*)=2 THEN repeat('a',64) END FROM titus.radio_completed_current_assets_v1 WHERE intake_id=p $$;
CREATE FUNCTION titus.reject_account_context_original_mutation_v1() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'immutable'; END $$;
CREATE FUNCTION public.titus_radio_bind_completed_production_self_api_v1(p_intake_id uuid,p_work_id uuid,p_expression_id uuid,p_manifestation_id uuid,p_request_id uuid) RETURNS jsonb LANGUAGE sql SECURITY DEFINER AS $$ SELECT '{}'::jsonb $$;
INSERT INTO titus.personal_accounts_v1 VALUES(fixture_id(1)),(fixture_id(2));
INSERT INTO titus.radio_completed_production_intakes_v1 VALUES(fixture_id(3),NULL,NULL,fixture_id(1),NULL,'Fictional original',fixture_id(4));
INSERT INTO transcript_core.workspace_memberships VALUES(fixture_id(4),fixture_id(1),'owner');
INSERT INTO storage.objects VALUES(fixture_id(5)),(fixture_id(6));
INSERT INTO transcript_core.assets VALUES(fixture_id(7)),(fixture_id(8));
INSERT INTO titus.radio_completed_current_assets_v1 VALUES
(fixture_id(3),fixture_id(7),'continuous_audio',1,'audio/mp4',repeat('b',64),100,'private','audio',fixture_id(9),fixture_id(5),'1'),
(fixture_id(3),fixture_id(8),'publication_metadata',1,'application/json',repeat('c',64),50,'private','meta',fixture_id(10),fixture_id(6),'1');
\i candidates/radio_personal_original_correspondence_v1/candidate.sql
\i candidates/radio_personal_original_correspondence_v1/postconditions.sql
DO $$ DECLARE a jsonb;b jsonb; BEGIN
 PERFORM set_config('test.user',fixture_id(1)::text,false);
 BEGIN PERFORM public.titus_radio_declare_personal_original_self_api_v1(fixture_id(3),fixture_id(11),false); RAISE EXCEPTION 'unconfirmed original admitted'; EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 a:=public.titus_radio_declare_personal_original_self_api_v1(fixture_id(3),fixture_id(11),true);
 b:=public.titus_radio_declare_personal_original_self_api_v1(fixture_id(3),fixture_id(11),true);
 IF a->>'workId' IS DISTINCT FROM b->>'workId' OR b->>'alreadyExists'<>'true' OR a->>'publicationApproved'<>'false' THEN RAISE EXCEPTION 'declaration replay mismatch'; END IF;
 IF (SELECT count(*) FROM titus.radio_completed_publication_packages_v1 WHERE producer_id=fixture_id(1) AND ledger_id IS NULL AND structural_report->>'contractVersion'='titus_completed_original_integrity_v1')<>1 THEN RAISE EXCEPTION 'personal package missing'; END IF;
 BEGIN PERFORM public.titus_radio_bind_completed_production_self_api_v1(fixture_id(3),(a->>'workId')::uuid,(a->>'expressionId')::uuid,(a->>'editionId')::uuid,fixture_id(12)); RAISE EXCEPTION 'unrelated declaration accepted'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 PERFORM set_config('test.user',fixture_id(2)::text,false);
 BEGIN PERFORM public.titus_radio_declare_personal_original_self_api_v1(fixture_id(3),fixture_id(13),true); RAISE EXCEPTION 'foreign declaration accepted'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 DELETE FROM titus.radio_completed_current_assets_v1 WHERE asset_role='publication_metadata';
 IF EXISTS(SELECT 1 FROM titus.radio_completed_publication_packages_v1) THEN RAISE EXCEPTION 'incomplete package admitted'; END IF;
END $$;
DO $$ BEGIN IF (SELECT count(*) FROM wnph.historical_works)<>1 OR (SELECT count(*) FROM titus.radio_personal_original_declarations_v1)<>1 THEN RAISE EXCEPTION 'duplicate native originals'; END IF; END $$;
