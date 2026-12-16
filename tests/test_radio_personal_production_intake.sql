\set ON_ERROR_STOP on
CREATE ROLE anon; CREATE ROLE authenticated; CREATE ROLE service_role;
CREATE SCHEMA titus; CREATE SCHEMA atlas; CREATE SCHEMA reality; CREATE SCHEMA auth; CREATE SCHEMA storage; CREATE SCHEMA transcript_core; CREATE SCHEMA transcript_core_callback_v1;
CREATE TABLE reality.entities(id uuid PRIMARY KEY,entity_kind text,identity_state text);
CREATE TABLE reality.responsibility_relations(id uuid PRIMARY KEY,carrier_person_entity_id uuid,jurisdiction_entity_id uuid,relation_state text,ended_at timestamptz,permitted_operations text[],responsibility_key text,jurisdiction_kind text,jurisdiction_domain text,scope jsonb,began_at timestamptz);
CREATE TABLE titus.personal_accounts_v1(person_id uuid PRIMARY KEY);
CREATE TABLE transcript_core.workspace_memberships(workspace_id uuid,user_id uuid,role text);
CREATE TABLE storage.objects(bucket_id text,name text);
CREATE TABLE titus.radio_completed_production_intakes_v1(intake_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),ledger_id uuid NOT NULL,institution_id uuid NOT NULL,actor_id uuid NOT NULL,auth_user_id uuid NOT NULL,responsibility_id uuid NOT NULL,workspace_id uuid NOT NULL UNIQUE,request_id uuid NOT NULL,title text NOT NULL,original_manifest jsonb NOT NULL,created_at timestamptz DEFAULT clock_timestamp(),UNIQUE(actor_id,request_id));
CREATE TABLE titus.radio_completed_production_intake_slots_v1(slot_id uuid PRIMARY KEY,intake_id uuid REFERENCES titus.radio_completed_production_intakes_v1(intake_id),asset_role text,ordinal integer,original_filename text,mime_type text,byte_size bigint,expected_sha256 text,storage_path text);
CREATE TABLE titus.radio_completed_intake_asset_receipts_v1(slot_id uuid PRIMARY KEY,authority_relation_id uuid NOT NULL);
CREATE FUNCTION public.fixture_uuid(n int) RETURNS uuid LANGUAGE sql IMMUTABLE AS $$ SELECT ('00000000-0000-4000-8000-'||lpad(n::text,12,'0'))::uuid $$;
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql AS $$ SELECT nullif(current_setting('test.user',true),'')::uuid $$;
CREATE FUNCTION atlas.current_person_for_private_course_v1() RETURNS uuid LANGUAGE sql SECURITY DEFINER AS $$ SELECT CASE auth.uid() WHEN public.fixture_uuid(11) THEN public.fixture_uuid(1) WHEN public.fixture_uuid(12) THEN public.fixture_uuid(2) WHEN public.fixture_uuid(13) THEN public.fixture_uuid(3) END $$;
CREATE FUNCTION titus.require_completed_intake_session_v1() RETURNS uuid LANGUAGE plpgsql AS $$ BEGIN IF auth.uid() IS NULL OR current_setting('test.session',true) IS DISTINCT FROM 'current' THEN RAISE EXCEPTION 'signed session required' USING ERRCODE='42501'; END IF; RETURN public.fixture_uuid(99); END $$;
CREATE FUNCTION titus.require_radio_operator_self_v1(p_ledger_id uuid,p_operation text) RETURNS jsonb LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'institution unavailable in fixture' USING ERRCODE='42501'; END $$;
CREATE FUNCTION titus.require_current_account_context_self_v1(p_kind text,p_ledger_id uuid) RETURNS jsonb LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'institution unavailable in fixture' USING ERRCODE='42501'; END $$;
CREATE FUNCTION reality.resolve_responsibility_relation_v1(uuid,text,text,text,uuid,text,jsonb) RETURNS uuid LANGUAGE sql AS $$ SELECT NULL::uuid $$;
CREATE FUNCTION public.transcript_core_create_workspace(p_title text) RETURNS uuid LANGUAGE plpgsql AS $$ DECLARE id uuid:=gen_random_uuid(); BEGIN INSERT INTO transcript_core.workspace_memberships VALUES(id,auth.uid(),'owner'); RETURN id; END $$;
CREATE FUNCTION titus.validate_radio_completed_intake_manifest_v1(p_manifest jsonb) RETURNS void LANGUAGE plpgsql AS $$ BEGIN IF jsonb_typeof(p_manifest) IS DISTINCT FROM 'array' OR jsonb_array_length(p_manifest)=0 THEN RAISE EXCEPTION 'invalid manifest'; END IF; END $$;
CREATE FUNCTION titus.require_radio_completed_intake_self_v1(p_ledger_id uuid) RETURNS jsonb LANGUAGE sql AS $$ SELECT '{}'::jsonb $$;
CREATE FUNCTION titus.radio_completed_intake_current_self_v1(p_intake_id uuid) RETURNS titus.radio_completed_production_intakes_v1 LANGUAGE sql AS $$ SELECT * FROM titus.radio_completed_production_intakes_v1 WHERE false $$;
CREATE FUNCTION titus.radio_completed_intake_receipt_v1(p_intake_id uuid) RETURNS jsonb LANGUAGE sql AS $$ SELECT '{}'::jsonb $$;
CREATE FUNCTION public.titus_radio_prepare_completed_intake_self_api_v1(p_ledger_id uuid,p_request_id uuid,p_title text,p_manifest jsonb) RETURNS jsonb LANGUAGE sql SECURITY DEFINER AS $$ SELECT '{}'::jsonb $$;
CREATE FUNCTION transcript_core_callback_v1.private_verify_completed_intake_asset_v1(uuid,uuid,uuid,text,text,bigint) RETURNS jsonb LANGUAGE sql AS $$ SELECT '{}'::jsonb $$;
REVOKE ALL ON FUNCTION public.titus_radio_prepare_completed_intake_self_api_v1(uuid,uuid,text,jsonb),titus.require_radio_completed_intake_self_v1(uuid),transcript_core_callback_v1.private_verify_completed_intake_asset_v1(uuid,uuid,uuid,text,text,bigint) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.titus_radio_prepare_completed_intake_self_api_v1(uuid,uuid,text,jsonb) TO authenticated;
INSERT INTO reality.entities VALUES(public.fixture_uuid(1),'person','canonical'),(public.fixture_uuid(2),'person','canonical'),(public.fixture_uuid(3),'person','canonical');
INSERT INTO titus.personal_accounts_v1 VALUES(public.fixture_uuid(1)),(public.fixture_uuid(2));
\i candidates/radio_personal_production_intake_v1/candidate.sql
\i candidates/radio_personal_production_intake_v1/postconditions.sql
DO $$
DECLARE a jsonb;b jsonb; intake uuid; manifest jsonb:='[{"role":"continuous_audio","ordinal":1,"name":"fixture.m4b","mimeType":"audio/mp4","byteSize":1,"sha256":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"}]';
BEGIN
 PERFORM set_config('test.user',public.fixture_uuid(11)::text,false);
 PERFORM set_config('test.session','current',false);
 a:=public.titus_radio_prepare_completed_intake_self_api_v1(NULL,public.fixture_uuid(21),'Original',manifest);
 intake:=(a->>'intakeId')::uuid;
 IF a->>'producerId'<>public.fixture_uuid(1)::text OR a->'ledgerId'<>'null'::jsonb OR a->>'publicationApproved'<>'false' THEN RAISE EXCEPTION 'incorrect personal receipt'; END IF;
 b:=public.titus_radio_prepare_completed_intake_self_api_v1(NULL,public.fixture_uuid(21),'Original',manifest);
 IF b->>'intakeId'<>intake::text THEN RAISE EXCEPTION 'replay changed intake'; END IF;
 PERFORM titus.radio_completed_intake_current_self_v1(intake);
 PERFORM set_config('test.user',public.fixture_uuid(12)::text,false);
 BEGIN PERFORM titus.radio_completed_intake_current_self_v1(intake); RAISE EXCEPTION 'foreign intake read'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 PERFORM set_config('test.user',public.fixture_uuid(13)::text,false);
 BEGIN PERFORM public.titus_radio_prepare_completed_intake_self_api_v1(NULL,public.fixture_uuid(22),'No account',manifest); RAISE EXCEPTION 'accountless intake accepted'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 PERFORM set_config('test.user',public.fixture_uuid(11)::text,false);
 PERFORM set_config('test.session','expired',false);
 BEGIN PERFORM titus.radio_completed_intake_current_self_v1(intake); RAISE EXCEPTION 'stale session accepted'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 PERFORM set_config('test.session','current',false);
 DELETE FROM transcript_core.workspace_memberships WHERE user_id=auth.uid();
 BEGIN PERFORM titus.radio_completed_intake_current_self_v1(intake); RAISE EXCEPTION 'removed membership accepted'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
DO $$ BEGIN IF (SELECT count(*) FROM titus.radio_completed_production_intakes_v1)<>1 THEN RAISE EXCEPTION 'unexpected intake writes'; END IF; END $$;
