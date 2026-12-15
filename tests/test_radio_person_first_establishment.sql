\set ON_ERROR_STOP on
CREATE ROLE anon; CREATE ROLE authenticated; CREATE ROLE service_role;
CREATE SCHEMA reality; CREATE SCHEMA ledger; CREATE SCHEMA titus; CREATE SCHEMA atlas;
CREATE TABLE reality.entities(id uuid PRIMARY KEY,entity_kind text,identity_state text);
CREATE TABLE ledger.ledgers(id uuid PRIMARY KEY);
CREATE TABLE reality.responsibility_relations(id uuid PRIMARY KEY);
CREATE FUNCTION atlas.current_person_for_private_course_v1() RETURNS uuid LANGUAGE sql AS $$ SELECT nullif(current_setting('test.person',true),'')::uuid $$;
CREATE FUNCTION titus.reject_account_context_original_mutation_v1() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'immutable'; END $$;
CREATE TABLE titus.radio_stations_v1(station_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),ledger_id uuid NOT NULL REFERENCES ledger.ledgers(id),title text NOT NULL,established_at timestamptz DEFAULT clock_timestamp() NOT NULL,retired_at timestamptz,UNIQUE(station_id,ledger_id));
CREATE TABLE titus.radio_programs_v1(program_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),station_id uuid NOT NULL REFERENCES titus.radio_stations_v1(station_id),title text NOT NULL,established_at timestamptz DEFAULT clock_timestamp() NOT NULL,retired_at timestamptz,UNIQUE(program_id,station_id));
CREATE TABLE titus.radio_establishment_receipts_v1(actor_id uuid NOT NULL REFERENCES reality.entities(id),request_id uuid NOT NULL,responsibility_id uuid NOT NULL REFERENCES reality.responsibility_relations(id),ledger_id uuid NOT NULL REFERENCES ledger.ledgers(id),station_id uuid NOT NULL REFERENCES titus.radio_stations_v1(station_id),program_id uuid REFERENCES titus.radio_programs_v1(program_id),title text NOT NULL,PRIMARY KEY(actor_id,request_id));
INSERT INTO reality.entities VALUES('00000000-0000-4000-8000-000000000001','person','canonical'),('00000000-0000-4000-8000-000000000002','person','canonical');
INSERT INTO ledger.ledgers VALUES('00000000-0000-4000-8000-000000000003');
INSERT INTO titus.radio_stations_v1(station_id,ledger_id,title) VALUES('00000000-0000-4000-8000-000000000004','00000000-0000-4000-8000-000000000003','Institutional original');
\i candidates/radio_person_first_establishment_v1/candidate.sql
DO $$ BEGIN
 IF has_function_privilege('anon','public.titus_radio_personal_workspace_self_api_v1()','EXECUTE') OR
 has_function_privilege('service_role','public.titus_radio_establish_personal_program_self_api_v1(uuid,text,uuid)','EXECUTE') OR
 has_table_privilege('authenticated','titus.personal_accounts_v1','INSERT') THEN RAISE EXCEPTION 'unexpected access'; END IF;
END $$;
SET ROLE authenticated;
SELECT set_config('test.person','00000000-0000-4000-8000-000000000001',false);
DO $$
DECLARE a jsonb;b jsonb;w jsonb;
BEGIN
 w:=public.titus_radio_personal_workspace_self_api_v1();
 IF w->'accountEstablished'<>'false'::jsonb OR w->'programs'<>'[]'::jsonb THEN RAISE EXCEPTION 'read creates account or exposes foreign place'; END IF;
 a:=public.titus_radio_establish_personal_program_self_api_v1(NULL,'Fictional podcast','00000000-0000-4000-8000-000000000005');
 b:=public.titus_radio_establish_personal_program_self_api_v1(NULL,'Fictional podcast','00000000-0000-4000-8000-000000000005');
 IF a->>'programId'<>b->>'programId' OR b->'alreadyExists'<>'true'::jsonb THEN RAISE EXCEPTION 'replay changed program'; END IF;
 w:=public.titus_radio_personal_workspace_self_api_v1();
 IF w->'accountEstablished'<>'true'::jsonb OR jsonb_array_length(w->'programs')<>1 THEN RAISE EXCEPTION 'personal program unavailable'; END IF;
 BEGIN
 PERFORM public.titus_radio_establish_personal_program_self_api_v1('00000000-0000-4000-8000-000000000004','No','00000000-0000-4000-8000-000000000006');
 RAISE EXCEPTION 'institutional scope admitted'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 PERFORM set_config('test.person','00000000-0000-4000-8000-000000000002',false);
 IF public.titus_radio_personal_workspace_self_api_v1()->'programs'<>'[]'::jsonb THEN RAISE EXCEPTION 'foreign program disclosed'; END IF;
 BEGIN
 PERFORM public.titus_radio_establish_personal_program_self_api_v1((a->>'stationId')::uuid,'No','00000000-0000-4000-8000-000000000007');
 RAISE EXCEPTION 'foreign place admitted'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 PERFORM set_config('test.person','',false);
 BEGIN
 PERFORM public.titus_establish_personal_account_self_api_v1();
 RAISE EXCEPTION 'unsigned account admitted'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;
DO $$ BEGIN
 IF (SELECT count(*) FROM titus.radio_stations_v1 WHERE ledger_id IS NOT NULL)<>1
 OR (SELECT count(*) FROM titus.radio_stations_v1 WHERE owner_person_id IS NOT NULL AND ledger_id IS NULL)<>1
 OR (SELECT count(*) FROM titus.personal_accounts_v1)<>1 THEN RAISE EXCEPTION 'scope or rollback mismatch'; END IF;
END $$;
