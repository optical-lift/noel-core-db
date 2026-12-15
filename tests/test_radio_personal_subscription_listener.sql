\set ON_ERROR_STOP on
CREATE ROLE anon; CREATE ROLE authenticated; CREATE ROLE service_role;
CREATE SCHEMA ledger; CREATE SCHEMA reality; CREATE SCHEMA atlas; CREATE SCHEMA titus; CREATE SCHEMA wnph; CREATE SCHEMA storage; CREATE SCHEMA transcript_core; CREATE SCHEMA auth;
CREATE TABLE titus.personal_accounts_v1(person_id uuid PRIMARY KEY);
CREATE TABLE titus.radio_completed_production_intakes_v1(intake_id uuid PRIMARY KEY,ledger_id uuid,institution_id uuid,actor_id uuid,responsibility_id uuid,title text,workspace_id uuid);
CREATE TABLE wnph.historical_works(id uuid PRIMARY KEY,canonical_key text,canonical_label text,work_type text,status text);
CREATE TABLE wnph.expressions(id uuid PRIMARY KEY,canonical_key text,work_id uuid,expression_type text,status text);
CREATE TABLE wnph.manifestations(id uuid PRIMARY KEY,canonical_key text,format_statement text,status text);
CREATE TABLE wnph.expression_manifestations(id uuid DEFAULT gen_random_uuid(),expression_id uuid,manifestation_id uuid,relationship_type text,status text,supersedes_relationship_id uuid);
CREATE TABLE titus.radio_completed_production_bindings_v1(binding_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),intake_id uuid UNIQUE,ledger_id uuid NOT NULL,producer_id uuid NOT NULL,work_id uuid,expression_id uuid,manifestation_id uuid UNIQUE,metadata_asset_id uuid,primary_asset_id uuid,package_sha256 text,bound_by_person_id uuid,responsibility_id uuid NOT NULL,request_id uuid,bound_at timestamptz DEFAULT clock_timestamp(),UNIQUE(ledger_id,package_sha256));
CREATE TABLE titus.radio_completed_media_verifications_v1(binding_id uuid,package_sha256 text,verified_by_person_id uuid,authority_relation_id uuid,report_sha256 text,verified_at timestamptz,structural_report jsonb);
CREATE TABLE titus.radio_completed_current_assets_v1(intake_id uuid,asset_id uuid,asset_role text,ordinal int,mime_type text,expected_sha256 text,byte_size bigint,storage_bucket text,storage_path text,slot_id uuid,object_id uuid,object_version text);
CREATE TABLE titus.radio_verified_artifact_admissions_v1(admission_id uuid PRIMARY KEY,completed_binding_id uuid,verification_receipt_sha256 text,work_id uuid,expression_id uuid,manifestation_id uuid,asset_id uuid,artifact_role text,artifact_sha256 text,byte_size bigint,readback_sha256 text,completed_package_sha256 text,delivery_package_id uuid,written_delivery_package_id uuid,source_master_sha256 text,export_receipt_sha256 text);
CREATE TABLE storage.objects(id uuid PRIMARY KEY);
CREATE TABLE transcript_core.assets(id uuid PRIMARY KEY,storage_bucket text,content_hash text,byte_size bigint,mime_type text,storage_path text);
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
INSERT INTO transcript_core.assets(id,storage_bucket,content_hash,byte_size,mime_type) VALUES(fixture_id(7),'transcript-core-completed-productions',repeat('b',64),100,'audio/mp4'),(fixture_id(8),'transcript-core-completed-productions',repeat('c',64),50,'application/json');
INSERT INTO titus.radio_completed_current_assets_v1 VALUES
(fixture_id(3),fixture_id(7),'continuous_audio',1,'audio/mp4',repeat('b',64),100,'private','audio',fixture_id(9),fixture_id(5),'1'),
(fixture_id(3),fixture_id(8),'publication_metadata',1,'application/json',repeat('c',64),50,'private','meta',fixture_id(10),fixture_id(6),'1');
\i candidates/radio_personal_original_correspondence_v1/candidate.sql
\i candidates/radio_personal_original_correspondence_v1/postconditions.sql

CREATE TABLE ledger.ledgers(id uuid PRIMARY KEY,ledger_state text,retired_at timestamptz,subject_entity_id uuid);
CREATE TABLE titus.radio_stations_v1(station_id uuid PRIMARY KEY,ledger_id uuid,owner_person_id uuid,retired_at timestamptz,established_at timestamptz,place_id uuid,title text);
CREATE TABLE titus.radio_programs_v1(program_id uuid PRIMARY KEY,station_id uuid,title text,retired_at timestamptz,established_at timestamptz);
CREATE TABLE wnph.rights_components(id uuid PRIMARY KEY,determination_id uuid,work_id uuid,expression_id uuid,manifestation_id uuid,component_status text,supersedes_component_id uuid,rationale text);
CREATE TABLE wnph.rights_determinations(id uuid PRIMARY KEY,overall_status text,supersedes_determination_id uuid);
CREATE TABLE titus.radio_distribution_rights_v1(right_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),right_key text UNIQUE,rights_component_id uuid NOT NULL,work_id uuid,expression_id uuid,manifestation_id uuid,grantor_label text,evidence_locator text,evidence_sha256 text,permitted_operations text[],valid_from timestamptz,valid_until timestamptz,supersedes_right_id uuid UNIQUE,institution_ledger_id uuid NOT NULL,authorized_by_person_id uuid,authority_relation_id uuid NOT NULL,admission_operation text,operation_request_id uuid,revocation_reason text,UNIQUE(authorized_by_person_id,operation_request_id));
CREATE TABLE titus.radio_publication_staging_v1(staging_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),actor_id uuid,request_id uuid,ledger_id uuid NOT NULL,program_id uuid,work_id uuid,expression_id uuid,manifestation_id uuid,right_id uuid,artifact_admission_id uuid,UNIQUE(actor_id,request_id));
CREATE TABLE titus.radio_publication_receipts_v1(publication_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),staging_id uuid UNIQUE,work_id uuid,expression_id uuid,manifestation_id uuid,artifact_admission_id uuid,right_id uuid,publisher_person_id uuid,publisher_responsibility_id uuid NOT NULL,ledger_id uuid NOT NULL,program_id uuid,request_id uuid,published_at timestamptz NOT NULL DEFAULT clock_timestamp(),UNIQUE(publisher_person_id,request_id));
CREATE TABLE titus.radio_verified_artifact_packages_v1(package_id uuid,asset_id uuid,artifact_sha256 text,byte_size bigint,source_master_sha256 text,export_receipt_sha256 text);
CREATE FUNCTION titus.require_radio_operator_self_v1(p_ledger_id uuid,p_operation text) RETURNS jsonb LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'institutional branch not configured in fixture' USING ERRCODE='42501'; END $$;
CREATE FUNCTION public.titus_radio_stage_edition_self_api_v1(p_ledger_id uuid,p_program_id uuid,p_work_id uuid,p_expression_id uuid,p_manifestation_id uuid,p_artifact_admission_id uuid,p_right_id uuid,p_request_id uuid) RETURNS jsonb LANGUAGE sql SECURITY DEFINER AS $$ SELECT '{}'::jsonb $$;
CREATE FUNCTION public.titus_radio_publish_edition_self_api_v1(p_ledger_id uuid,p_program_id uuid,p_work_id uuid,p_expression_id uuid,p_manifestation_id uuid,p_artifact_admission_id uuid,p_right_id uuid,p_request_id uuid) RETURNS jsonb LANGUAGE sql SECURITY DEFINER AS $$ SELECT '{}'::jsonb $$;
CREATE FUNCTION public.titus_radio_publication_workspace_self_api_v1(p_ledger_id uuid) RETURNS jsonb LANGUAGE sql SECURITY DEFINER AS $$ SELECT '{}'::jsonb $$;
REVOKE ALL ON FUNCTION public.titus_radio_stage_edition_self_api_v1(uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid),public.titus_radio_publish_edition_self_api_v1(uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid),public.titus_radio_publication_workspace_self_api_v1(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.titus_radio_stage_edition_self_api_v1(uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid),public.titus_radio_publish_edition_self_api_v1(uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid),public.titus_radio_publication_workspace_self_api_v1(uuid) TO authenticated;
INSERT INTO titus.radio_stations_v1(station_id,ledger_id,owner_person_id,retired_at,established_at) VALUES(fixture_id(20),NULL,fixture_id(1),NULL,clock_timestamp()),(fixture_id(21),NULL,fixture_id(2),NULL,clock_timestamp());
INSERT INTO titus.radio_programs_v1 VALUES(fixture_id(22),fixture_id(20),'Own program',NULL,clock_timestamp()),(fixture_id(23),fixture_id(21),'Other program',NULL,clock_timestamp());
\i candidates/radio_personal_publication_v1/candidate.sql
\i candidates/radio_personal_publication_v1/postconditions.sql

CREATE TABLE reality.entities(id uuid PRIMARY KEY,entity_kind text,identity_state text);
INSERT INTO reality.entities VALUES(fixture_id(1),'person','canonical'),(fixture_id(2),'person','canonical'),(fixture_id(32),'person','canonical');
CREATE TABLE reality.responsibility_relations(id uuid,carrier_person_entity_id uuid,responsibility_key text,jurisdiction_kind text,jurisdiction_entity_id uuid,jurisdiction_domain text,scope jsonb,relation_state text,ended_at timestamptz,began_at timestamptz,permitted_operations text[]);
CREATE FUNCTION reality.resolve_responsibility_relation_v1(uuid,text,text,text,uuid,text,jsonb) RETURNS uuid LANGUAGE sql AS $$ SELECT NULL::uuid $$;
CREATE FUNCTION atlas.current_person_for_private_course_v1() RETURNS uuid LANGUAGE sql AS $$ SELECT auth.uid() $$;
CREATE TABLE titus.institution_account_admissions_v1(admission_id uuid,ledger_id uuid,institution_entity_id uuid,person_entity_id uuid,accepted_at timestamptz);
CREATE TABLE titus.institution_account_admission_withdrawals_v1(admission_id uuid,ended_at timestamptz);
CREATE TABLE titus.library_memberships_v1(membership_id uuid,ledger_id uuid,person_id uuid,accepted_at timestamptz,valid_until timestamptz);
CREATE TABLE titus.library_membership_endings_v1(membership_id uuid,ended_at timestamptz);
CREATE TABLE titus.radio_subscription_offers_v1(offer_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),issuer_id uuid,issuer_responsibility_id uuid NOT NULL,recipient_id uuid,ledger_id uuid NOT NULL,station_id uuid,program_id uuid,membership_id uuid,request_id uuid,offered_at timestamptz DEFAULT clock_timestamp(),UNIQUE(issuer_id,request_id));
CREATE TABLE titus.radio_subscriptions_v1(subscription_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),station_id uuid,ledger_id uuid NOT NULL,program_id uuid,person_id uuid,membership_id uuid,issuer_person_id uuid,source_receipt text UNIQUE,accepted_at timestamptz,valid_until timestamptz);
CREATE TABLE titus.radio_subscription_acceptances_v1(offer_id uuid PRIMARY KEY,recipient_id uuid,request_id uuid,subscription_id uuid UNIQUE);
CREATE TABLE titus.radio_subscription_offer_cancellations_v1(offer_id uuid PRIMARY KEY,issuer_id uuid,request_id uuid);
CREATE TABLE titus.radio_subscription_endings_v1(subscription_id uuid PRIMARY KEY,ended_by_person_id uuid,source_receipt text,ended_at timestamptz);
CREATE FUNCTION public.titus_radio_accept_subscription_self_api_v1(p_offer_id uuid,p_request_id uuid) RETURNS jsonb LANGUAGE sql SECURITY DEFINER AS $$ SELECT '{}'::jsonb $$;
REVOKE ALL ON FUNCTION public.titus_radio_accept_subscription_self_api_v1(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.titus_radio_accept_subscription_self_api_v1(uuid,uuid) TO authenticated;
UPDATE titus.radio_stations_v1 SET title='Own Place',place_id=fixture_id(33) WHERE station_id=fixture_id(20);
UPDATE transcript_core.assets SET storage_path='original/audio' WHERE id=fixture_id(7);
-- Scope fixture uses a companion member so both listening and reading are tested.
CREATE OR REPLACE FUNCTION titus.radio_completed_package_digest_v1(p uuid) RETURNS text LANGUAGE sql AS $$ SELECT CASE WHEN count(*)=3 THEN repeat('a',64) END FROM titus.radio_completed_current_assets_v1 WHERE intake_id=p $$;
INSERT INTO titus.radio_completed_current_assets_v1 VALUES(fixture_id(3),fixture_id(34),'companion_pdf',1,'application/pdf',repeat('d',64),25,'private','pdf',fixture_id(35),fixture_id(36),'1');
\i candidates/radio_personal_subscription_listener_v1/candidate.sql
\i candidates/radio_personal_subscription_listener_v1/postconditions.sql
DO $$
DECLARE a jsonb;r jsonb; pub jsonb; o jsonb; sub jsonb; w uuid;e uuid;m uuid;rid uuid;pid uuid;oid uuid;sid uuid; admission uuid:=fixture_id(24);
BEGIN
 PERFORM set_config('test.user',fixture_id(1)::text,false);
 a:=public.titus_radio_declare_personal_original_self_api_v1(fixture_id(3),fixture_id(11),true);
 w:=(a->>'workId')::uuid;e:=(a->>'expressionId')::uuid;m:=(a->>'editionId')::uuid;
 INSERT INTO titus.radio_verified_artifact_admissions_v1(admission_id,completed_binding_id,verification_receipt_sha256,work_id,expression_id,manifestation_id,asset_id,artifact_role,artifact_sha256,byte_size,readback_sha256,completed_package_sha256)
 SELECT admission,cp.binding_id,cp.report_sha256,w,e,m,cp.asset_id,'completed_production',cp.artifact_sha256,cp.byte_size,cp.artifact_sha256,cp.package_sha256 FROM titus.radio_completed_publication_packages_v1 cp;
 r:=public.titus_radio_personal_right_self_api_v1(fixture_id(3),'admit',fixture_id(25));
 rid:=(r->>'rightId')::uuid;
 PERFORM public.titus_radio_stage_edition_self_api_v1(NULL,fixture_id(22),w,e,m,admission,rid,fixture_id(28));
 pub:=public.titus_radio_publish_edition_self_api_v1(NULL,fixture_id(22),w,e,m,admission,rid,fixture_id(27));
 pid:=(pub->>'publicationId')::uuid;
 o:=public.titus_radio_offer_subscription_self_api_v1(NULL,fixture_id(20),fixture_id(22),fixture_id(2),NULL,fixture_id(37));
 oid:=(o->>'offerId')::uuid;
 PERFORM set_config('test.user',fixture_id(32)::text,false);
 BEGIN PERFORM public.titus_radio_accept_subscription_self_api_v1(oid,fixture_id(38)); RAISE EXCEPTION 'foreign offer accepted'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 PERFORM set_config('test.user',fixture_id(2)::text,false);
 IF jsonb_array_length(public.titus_radio_subscription_inbox_self_api_v1()->'offers')<>1 THEN RAISE EXCEPTION 'personal offer missing'; END IF;
 IF jsonb_array_length(public.titus_radio_catalog_self_api_v1(NULL)->'publications')<>0 OR titus.radio_publication_entitled_self_v1(pid,'private_stream') IS NOT NULL THEN RAISE EXCEPTION 'offer granted access before consent'; END IF;
 sub:=public.titus_radio_accept_subscription_self_api_v1(oid,fixture_id(38));
 sid:=(sub->>'subscriptionId')::uuid;
 IF public.titus_radio_accept_subscription_self_api_v1(oid,fixture_id(38))->>'subscriptionId'<>sid::text THEN RAISE EXCEPTION 'acceptance replay drift'; END IF;
 IF jsonb_array_length(public.titus_radio_catalog_self_api_v1(NULL)->'publications')<>1 OR titus.radio_publication_entitled_self_v1(pid,'private_stream') IS NULL OR titus.radio_publication_entitled_self_v1(pid,'private_read') IS NULL THEN RAISE EXCEPTION 'subscribed publication inaccessible'; END IF;
 IF public.titus_radio_subscribed_stations_self_api_v1()->'subscriptions'->0->>'placeId'<>fixture_id(33)::text THEN RAISE EXCEPTION 'Place identity missing'; END IF;
 IF (SELECT count(*) FROM titus.radio_completed_publication_members_self_v1(pid))<>3 THEN RAISE EXCEPTION 'personal presentation members unavailable'; END IF;
 PERFORM set_config('test.user',fixture_id(1)::text,false);
 PERFORM public.titus_radio_personal_right_self_api_v1(fixture_id(3),'revoke',fixture_id(39),'Withdraw');
 PERFORM set_config('test.user',fixture_id(2)::text,false);
 IF titus.radio_publication_entitled_self_v1(pid,'private_stream') IS NOT NULL OR jsonb_array_length(public.titus_radio_catalog_self_api_v1(NULL)->'publications')<>0 THEN RAISE EXCEPTION 'withdrawn publication accessible'; END IF;
END $$;
