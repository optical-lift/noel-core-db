BEGIN;

-- Schema only. No real human identities, research text or authorization rows.
-- Owner-only human observation admission; no diagnostic or intervention authority.
ALTER TABLE draft.condition_first_observatory_studies
  DROP CONSTRAINT condition_first_observatory_st_real_human_data_authorized_check,
  DROP CONSTRAINT condition_first_observatory_studies_status_check;
ALTER TABLE draft.condition_first_observatory_studies
  ADD CONSTRAINT condition_first_observatory_studies_status_check
    CHECK (status IN ('designed','registered','active_fixture_only','active_nonhuman_observation',
      'active_private_human_observation','closed','cancelled')),
  ADD CONSTRAINT condition_first_observatory_private_human_scope_v1_check
    CHECK ((status='active_private_human_observation' AND real_human_data_authorized)
       OR (status IN ('closed','cancelled'))
       OR (status NOT IN ('active_private_human_observation','closed','cancelled') AND NOT real_human_data_authorized));

CREATE TABLE draft.condition_first_human_study_admissions_v1 (
  study_id bigint PRIMARY KEY REFERENCES draft.condition_first_observatory_studies(study_id) ON DELETE RESTRICT,
  admission_scope text NOT NULL DEFAULT 'private_observation_only' CHECK (admission_scope='private_observation_only'),
  authorized_by text NOT NULL CHECK (btrim(authorized_by)<>''),
  authorization_reference text NOT NULL CHECK (btrim(authorization_reference)<>''),
  authorized_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  revoked_at timestamptz,
  revocation_reference text,
  CHECK ((revoked_at IS NULL AND revocation_reference IS NULL) OR
    (revoked_at >= authorized_at AND revocation_reference IS NOT NULL AND btrim(revocation_reference)<>''))
);
CREATE TABLE draft.condition_first_human_subject_consents_v1 (
  study_id bigint NOT NULL REFERENCES draft.condition_first_human_study_admissions_v1(study_id) ON DELETE RESTRICT,
  subject_key text NOT NULL CHECK (btrim(subject_key)<>''),
  consent_reference text NOT NULL CHECK (btrim(consent_reference)<>''),
  consent_scope text NOT NULL DEFAULT 'private_observation_only' CHECK (consent_scope='private_observation_only'),
  authorized_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  revoked_at timestamptz,
  revocation_reference text,
  PRIMARY KEY(study_id,subject_key),
  CHECK ((revoked_at IS NULL AND revocation_reference IS NULL) OR
    (revoked_at >= authorized_at AND revocation_reference IS NOT NULL AND btrim(revocation_reference)<>''))
);

CREATE FUNCTION draft.guard_condition_first_human_admission_history_v1()
RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog,draft AS $body$
DECLARE st record;
BEGIN
  IF TG_OP='DELETE' THEN RAISE EXCEPTION 'Private human authorization history cannot be deleted'; END IF;
  IF TG_OP='UPDATE' THEN
    IF (to_jsonb(NEW)-'revoked_at'-'revocation_reference') IS DISTINCT FROM
       (to_jsonb(OLD)-'revoked_at'-'revocation_reference')
       OR OLD.revoked_at IS NOT NULL OR NEW.revoked_at IS NULL
       OR NEW.revocation_reference IS NULL OR btrim(NEW.revocation_reference)='' THEN
      RAISE EXCEPTION 'Private human authorization changes require one-way referenced revocation';
    END IF;
    NEW.revoked_at:=clock_timestamp();
    RETURN NEW;
  END IF;
  IF NEW.revoked_at IS NOT NULL OR NEW.revocation_reference IS NOT NULL THEN
    RAISE EXCEPTION 'New private human authorization must be active';
  END IF;
  NEW.authorized_at:=clock_timestamp();
  IF TG_TABLE_NAME='condition_first_human_study_admissions_v1' THEN
    SELECT status,subject_scope,real_human_data_authorized INTO st
      FROM draft.condition_first_observatory_studies WHERE study_id=NEW.study_id FOR UPDATE;
    IF NOT FOUND OR st.status NOT IN ('designed','registered') OR st.real_human_data_authorized
       OR st.subject_scope NOT IN ('individual','mixed')
       OR EXISTS (SELECT 1 FROM draft.condition_first_living_study_admissions_v1 WHERE study_id=NEW.study_id)
       OR EXISTS (SELECT 1 FROM draft.condition_first_observatory_subjects WHERE study_id=NEW.study_id)
       OR EXISTS (SELECT 1 FROM draft.condition_first_observatory_condition_observations WHERE study_id=NEW.study_id)
       OR EXISTS (SELECT 1 FROM draft.condition_first_observatory_marker_instances WHERE study_id=NEW.study_id)
       OR EXISTS (SELECT 1 FROM draft.condition_first_observatory_operation_episodes WHERE study_id=NEW.study_id) THEN
      RAISE EXCEPTION 'Private human admission requires an empty designed individual or mixed study';
    END IF;
  ELSE
    PERFORM draft.require_condition_first_human_study_v1(NEW.study_id);
  END IF;
  RETURN NEW;
END;
$body$;

CREATE FUNCTION draft.require_condition_first_human_study_v1(p_study bigint)
RETURNS void LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog,draft AS $body$
BEGIN
  PERFORM 1 FROM draft.condition_first_observatory_studies
    WHERE study_id=p_study AND status='active_private_human_observation'
      AND real_human_data_authorized AND condition_first_required
      AND hidden_state_inference_prohibited AND celestial_human_diagnostic_prohibited
      AND NOT function_assignment_required FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Private human observation requires an active human study'; END IF;
  PERFORM 1 FROM draft.condition_first_human_study_admissions_v1
    WHERE study_id=p_study AND revoked_at IS NULL FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Private human study admission is absent or revoked'; END IF;
END;
$body$;
CREATE FUNCTION draft.require_condition_first_human_consent_v1(p_study bigint,p_subject text)
RETURNS void LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog,draft AS $body$
BEGIN
  PERFORM draft.require_condition_first_human_study_v1(p_study);
  PERFORM 1 FROM draft.condition_first_human_subject_consents_v1
    WHERE study_id=p_study AND subject_key=p_subject AND revoked_at IS NULL FOR SHARE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Private human subject consent is absent or revoked'; END IF;
END;
$body$;
CREATE FUNCTION draft.require_condition_first_human_subject_v1(p_study bigint,p_subject bigint)
RETURNS void LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog,draft AS $body$
DECLARE k text;
BEGIN
  PERFORM draft.require_condition_first_human_study_v1(p_study);
  SELECT subject_key INTO k FROM draft.condition_first_observatory_subjects
    WHERE study_id=p_study AND subject_id=p_subject AND NOT is_fixture
      AND subject_kind='individual' AND living_identity_id IS NULL AND function_key IS NULL
      AND function_assignment_state='unassigned' AND status='active' FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Private human subject/study mismatch or unadmitted subject'; END IF;
  PERFORM draft.require_condition_first_human_consent_v1(p_study,k);
END;
$body$;
CREATE TRIGGER guard_condition_first_human_study_admission_v1 BEFORE INSERT OR UPDATE OR DELETE
  ON draft.condition_first_human_study_admissions_v1 FOR EACH ROW
  EXECUTE FUNCTION draft.guard_condition_first_human_admission_history_v1();
CREATE TRIGGER guard_condition_first_human_subject_consent_v1 BEFORE INSERT OR UPDATE OR DELETE
  ON draft.condition_first_human_subject_consents_v1 FOR EACH ROW
  EXECUTE FUNCTION draft.guard_condition_first_human_admission_history_v1();

-- Keep nonhuman admission separate, including a pending human admission.
CREATE FUNCTION draft.guard_condition_first_nonhuman_admission_separation_v1()
RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog,draft AS $body$
BEGIN
  PERFORM 1 FROM draft.condition_first_observatory_studies WHERE study_id=NEW.study_id FOR SHARE;
  IF EXISTS (SELECT 1 FROM draft.condition_first_human_study_admissions_v1 WHERE study_id=NEW.study_id)
     OR EXISTS (SELECT 1 FROM draft.condition_first_observatory_studies WHERE study_id=NEW.study_id AND real_human_data_authorized) THEN
    RAISE EXCEPTION 'Nonhuman admission cannot overlap a private human admission';
  END IF;
  RETURN NEW;
END;
$body$;
CREATE TRIGGER guard_condition_first_nonhuman_admission_separation_v1 BEFORE INSERT
  ON draft.condition_first_living_study_admissions_v1 FOR EACH ROW
  EXECUTE FUNCTION draft.guard_condition_first_nonhuman_admission_separation_v1();

CREATE FUNCTION draft.guard_condition_first_human_study_state_v1()
RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog,draft AS $body$
BEGIN
  IF TG_OP='UPDATE' AND OLD.real_human_data_authorized THEN
    IF NOT NEW.real_human_data_authorized OR NEW.study_id IS DISTINCT FROM OLD.study_id
       OR NEW.study_key IS DISTINCT FROM OLD.study_key OR NEW.subject_scope IS DISTINCT FROM OLD.subject_scope
       OR (OLD.status IN ('closed','cancelled') AND NEW.status IS DISTINCT FROM OLD.status)
       OR NEW.function_assignment_required THEN
      RAISE EXCEPTION 'Private human study classification cannot be rewritten or reopened';
    END IF;
  END IF;
  IF NEW.status='active_private_human_observation' THEN
    IF NEW.subject_scope NOT IN ('individual','mixed') OR NEW.function_assignment_required THEN
      RAISE EXCEPTION 'Private human observation cannot require inferred function';
    END IF;
    PERFORM 1 FROM draft.condition_first_human_study_admissions_v1
      WHERE study_id=NEW.study_id AND revoked_at IS NULL FOR SHARE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Private human activation requires explicit study admission'; END IF;
    IF TG_OP='UPDATE' AND NOT OLD.real_human_data_authorized THEN
      IF OLD.status NOT IN ('designed','registered')
        OR EXISTS (SELECT 1 FROM draft.condition_first_living_study_admissions_v1 WHERE study_id=NEW.study_id)
        OR EXISTS (SELECT 1 FROM draft.condition_first_observatory_subjects WHERE study_id=NEW.study_id)
        OR EXISTS (SELECT 1 FROM draft.condition_first_observatory_condition_observations WHERE study_id=NEW.study_id)
        OR EXISTS (SELECT 1 FROM draft.condition_first_observatory_marker_instances WHERE study_id=NEW.study_id)
        OR EXISTS (SELECT 1 FROM draft.condition_first_observatory_operation_episodes WHERE study_id=NEW.study_id) THEN
        RAISE EXCEPTION 'Private human activation cannot reclassify existing research';
      END IF;
    END IF;
  ELSIF NEW.real_human_data_authorized AND (TG_OP='INSERT' OR NOT OLD.real_human_data_authorized) THEN
    RAISE EXCEPTION 'Private human study classification requires active admission first';
  END IF;
  RETURN NEW;
END;
$body$;
CREATE TRIGGER guard_condition_first_human_study_state_v1 BEFORE INSERT OR UPDATE
  ON draft.condition_first_observatory_studies FOR EACH ROW
  EXECUTE FUNCTION draft.guard_condition_first_human_study_state_v1();

CREATE OR REPLACE FUNCTION draft.guard_condition_first_real_human_rows()
RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER
SET search_path = pg_catalog, draft
AS $body$
DECLARE
  v_status text;
  v_human_authorized boolean;
  v_identity uuid;
  v_class text;
BEGIN
  -- Serialize legacy admissions/fixture insertion with study activation.
  PERFORM 1 FROM draft.condition_first_observatory_studies WHERE study_id=NEW.study_id FOR SHARE;
  IF TG_OP = 'UPDATE' THEN
    IF NEW.study_id IS DISTINCT FROM OLD.study_id OR NEW.is_fixture IS DISTINCT FROM OLD.is_fixture THEN
      RAISE EXCEPTION 'Recorded Observatory study and fixture classification cannot be rewritten';
    END IF;
    IF TG_TABLE_NAME = 'condition_first_observatory_subjects' THEN
      IF NEW.living_identity_id IS DISTINCT FROM OLD.living_identity_id THEN
        RAISE EXCEPTION 'Recorded subject identity cannot be rewritten';
      END IF;
    ELSIF TG_TABLE_NAME = 'condition_first_observatory_condition_observations' THEN
      IF NEW.subject_id IS DISTINCT FROM OLD.subject_id THEN
        RAISE EXCEPTION 'Recorded observation subject cannot be rewritten';
      END IF;
      IF NEW.evidence_source_type IS DISTINCT FROM OLD.evidence_source_type
         OR NEW.condition_domain IS DISTINCT FROM OLD.condition_domain
         OR NEW.evidence_temporality IS DISTINCT FROM OLD.evidence_temporality THEN
        RAISE EXCEPTION 'Recorded observation evidence classification cannot be rewritten';
      END IF;
    END IF;
  END IF;
  IF COALESCE(NEW.is_fixture, true) THEN
    -- A fixture belonging to another study cannot refer to a private human
    -- subject or observation. The inherited fixture branch otherwise returns
    -- before validating its foreign keys' study membership.
    IF TG_TABLE_NAME IN ('condition_first_observatory_condition_observations',
                         'condition_first_observatory_operation_episodes') THEN
      IF EXISTS (
        SELECT 1 FROM draft.condition_first_observatory_subjects sub
        JOIN draft.condition_first_observatory_studies st ON st.study_id=sub.study_id
        WHERE sub.subject_id=NEW.subject_id AND st.real_human_data_authorized
      ) THEN
        RAISE EXCEPTION 'Fixture cannot reference private human research';
      END IF;
    END IF;
    IF TG_TABLE_NAME IN ('condition_first_observatory_marker_instances',
                         'condition_first_observatory_operation_episodes') THEN
      IF EXISTS (
        SELECT 1 FROM draft.condition_first_observatory_condition_observations obs
        JOIN draft.condition_first_observatory_studies st ON st.study_id=obs.study_id
        WHERE obs.observation_id=NEW.observation_id AND st.real_human_data_authorized
      ) THEN
        RAISE EXCEPTION 'Fixture cannot reference private human research';
      END IF;
    END IF;
    IF EXISTS (SELECT 1 FROM draft.condition_first_observatory_studies st
        WHERE st.study_id=NEW.study_id AND st.real_human_data_authorized)
       OR EXISTS (SELECT 1 FROM draft.condition_first_human_study_admissions_v1
        WHERE study_id=NEW.study_id) THEN
      RAISE EXCEPTION 'Private human studies cannot disguise real rows as fixtures';
    END IF;
    IF EXISTS (
      SELECT 1 FROM draft.condition_first_observatory_studies st
      WHERE st.study_id=NEW.study_id
        AND st.status='active_nonhuman_observation'
    ) THEN
      RAISE EXCEPTION 'Live nonhuman studies cannot disguise real rows as fixtures';
    END IF;
    RETURN NEW;
  END IF;

  SELECT s.status, s.real_human_data_authorized
    INTO v_status, v_human_authorized
  FROM draft.condition_first_observatory_studies s
  WHERE s.study_id = NEW.study_id;

  IF v_human_authorized THEN
    IF TG_OP <> 'INSERT' THEN
      RAISE EXCEPTION 'Private human source history is append-only';
    END IF;
    IF TG_TABLE_NAME = 'condition_first_observatory_subjects' THEN
      PERFORM draft.require_condition_first_human_consent_v1(NEW.study_id,NEW.subject_key);
      IF NEW.subject_kind <> 'individual' OR NEW.living_identity_id IS NOT NULL
         OR NEW.function_key IS NOT NULL OR NEW.function_assignment_state <> 'unassigned'
         OR NEW.function_assignment_source IS NOT NULL
         OR cardinality(NEW.function_assignment_claim_ids) <> 0 OR NEW.status <> 'active' THEN
        RAISE EXCEPTION 'Private human subjects cannot carry nonhuman identity or inferred function';
      END IF;
    ELSIF TG_TABLE_NAME = 'condition_first_observatory_condition_observations' THEN
      PERFORM draft.require_condition_first_human_subject_v1(NEW.study_id,NEW.subject_id);
      IF NEW.evidence_source_type NOT IN ('self_report','observer_report','structured_measurement','artifact_record','task_record','body_status_record')
        OR NOT NEW.evidence_locked OR NEW.status <> 'locked'
        OR NEW.evidence_temporality = 'undetermined' THEN
        RAISE EXCEPTION 'Private human observations require locked, explicitly timed source evidence';
      END IF;
    ELSE
      RAISE EXCEPTION 'Private human admission permits observation, not marker diagnosis or operation episodes';
    END IF;
    RETURN NEW;
  END IF;

  IF NOT FOUND OR COALESCE(v_human_authorized,false)
     OR v_status IS DISTINCT FROM 'active_nonhuman_observation'
     OR NOT EXISTS (
       SELECT 1 FROM draft.condition_first_living_study_admissions_v1 a
       WHERE a.study_id = NEW.study_id
         AND a.admission_scope = 'observation_only'
         AND a.nonhuman_only AND a.revoked_at IS NULL
     )
  THEN
    RAISE EXCEPTION
      'Non-fixture rows require an active, explicitly admitted nonhuman observation study';
  END IF;

  IF TG_TABLE_NAME = 'condition_first_observatory_subjects' THEN
    v_identity := NEW.living_identity_id;
    SELECT i.subject_class INTO v_class
    FROM draft.condition_first_living_identities_v1 i
    WHERE i.living_identity_id = v_identity;
    IF v_identity IS NULL OR NOT FOUND THEN
      RAISE EXCEPTION 'Real nonhuman subjects require a permanent living identity';
    END IF;
    IF (NEW.subject_kind = 'individual'
        AND v_class NOT IN ('animal','plant'))
       OR (NEW.subject_kind = 'corporate_body'
        AND v_class NOT IN ('animal_group','plant_population','living_domain'))
    THEN
      RAISE EXCEPTION 'Study subject scope conflicts with living identity class';
    END IF;

  ELSIF TG_TABLE_NAME =
    'condition_first_observatory_condition_observations' THEN
    IF NEW.subject_id IS NULL THEN
      RAISE EXCEPTION 'Real observations require an admitted subject';
    END IF;
    SELECT s.living_identity_id INTO v_identity
    FROM draft.condition_first_observatory_subjects s
    WHERE s.subject_id=NEW.subject_id AND s.study_id=NEW.study_id
      AND s.is_fixture=false AND s.living_identity_id IS NOT NULL;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Observation subject/study mismatch or unadmitted subject';
    END IF;

  ELSIF TG_TABLE_NAME = 'condition_first_observatory_marker_instances' THEN
    SELECT s.living_identity_id INTO v_identity
    FROM draft.condition_first_observatory_condition_observations o
    JOIN draft.condition_first_observatory_subjects s
      ON s.subject_id=o.subject_id AND s.study_id=o.study_id
    WHERE o.observation_id=NEW.observation_id
      AND o.study_id=NEW.study_id AND o.is_fixture=false
      AND s.is_fixture=false AND s.living_identity_id IS NOT NULL;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Real marker requires a matching nonhuman observation';
    END IF;

  ELSIF TG_TABLE_NAME = 'condition_first_observatory_operation_episodes' THEN
    RAISE EXCEPTION
      'Live nonhuman operation episodes are not authorized by observation-only admission';
  ELSE
    RAISE EXCEPTION 'Unsupported non-fixture Observatory write';
  END IF;

  RETURN NEW;
END;
$body$;


-- Prevent deleting or rewriting private human subject and raw observation history.
CREATE FUNCTION draft.guard_condition_first_human_source_delete_v1()
RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog,draft AS $body$
BEGIN
  IF EXISTS (SELECT 1 FROM draft.condition_first_observatory_studies
       WHERE study_id=OLD.study_id AND real_human_data_authorized) THEN
    RAISE EXCEPTION 'Private human source history requires separate governed disposition';
  END IF;
  RETURN OLD;
END;
$body$;
CREATE TRIGGER guard_condition_first_human_subject_delete_v1 BEFORE DELETE
  ON draft.condition_first_observatory_subjects FOR EACH ROW
  EXECUTE FUNCTION draft.guard_condition_first_human_source_delete_v1();
CREATE TRIGGER guard_condition_first_human_observation_delete_v1 BEFORE DELETE
  ON draft.condition_first_observatory_condition_observations FOR EACH ROW
  EXECUTE FUNCTION draft.guard_condition_first_human_source_delete_v1();

-- Private source packets, not a second condition engine: readings, question sets,
-- responses, historical source recoveries and analyses remain separate events.
CREATE TABLE draft.condition_first_human_packets_v1 (
  packet_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  study_id bigint NOT NULL REFERENCES draft.condition_first_human_study_admissions_v1(study_id) ON DELETE RESTRICT,
  subject_id bigint NOT NULL REFERENCES draft.condition_first_observatory_subjects(subject_id) ON DELETE RESTRICT,
  target_date date NOT NULL,
  timezone_name text NOT NULL CHECK (btrim(timezone_name)<>''),
  record_key text NOT NULL CHECK (btrim(record_key)<>''),
  record_kind text NOT NULL CHECK (record_kind IN ('profile','reading','questionnaire','response','followup',
    'observation','adjudication','method_revision','coordinate_verification','weekly_review','correction')),
  parent_packet_id bigint,
  source_reference text NOT NULL CHECK (btrim(source_reference)<>''),
  source_fidelity text NOT NULL CHECK (source_fidelity IN ('verbatim','summary','partial','structured_original')),
  source_event_at timestamptz,
  source_temporality text NOT NULL DEFAULT 'undetermined' CHECK (source_temporality IN ('contemporaneous','retrospective','undetermined')),
  prospective_from timestamptz,
  recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  body_text text,
  structured_payload jsonb NOT NULL DEFAULT '{}'::jsonb CHECK (jsonb_typeof(structured_payload)='object'),
  CHECK (coalesce(btrim(body_text),'')<>'' OR structured_payload<>'{}'::jsonb),
  CHECK (source_event_at IS NULL OR source_event_at<=recorded_at),
  CHECK (prospective_from IS NULL OR (record_kind='reading' AND source_temporality='contemporaneous' AND prospective_from>=recorded_at)),
  UNIQUE(study_id,subject_id,target_date,record_key),
  UNIQUE(study_id,subject_id,target_date,packet_id),
  FOREIGN KEY(study_id,subject_id,target_date,parent_packet_id)
    REFERENCES draft.condition_first_human_packets_v1(study_id,subject_id,target_date,packet_id) ON DELETE RESTRICT,
  CHECK (parent_packet_id IS NULL OR parent_packet_id<>packet_id)
);
CREATE INDEX condition_first_human_packets_subject_date_v1_idx
  ON draft.condition_first_human_packets_v1(study_id,subject_id,target_date,recorded_at,packet_id);
CREATE FUNCTION draft.guard_condition_first_human_packet_v1()
RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog,draft AS $body$
DECLARE prior_kind text; prior_timezone text;
BEGIN
  IF TG_OP<>'INSERT' THEN RAISE EXCEPTION 'Private human packets are append-only'; END IF;
  PERFORM draft.require_condition_first_human_subject_v1(NEW.study_id,NEW.subject_id);
  IF NOT EXISTS (SELECT 1 FROM pg_timezone_names WHERE name=NEW.timezone_name) THEN
    RAISE EXCEPTION 'Packet timezone must be a recognized database timezone';
  END IF;
  NEW.recorded_at:=clock_timestamp();
  IF NEW.prospective_from IS NOT NULL AND
    (NEW.prospective_from<NEW.recorded_at OR (NEW.prospective_from AT TIME ZONE NEW.timezone_name)::date<>NEW.target_date
     OR NEW.source_fidelity NOT IN ('verbatim','structured_original')
     OR NEW.source_temporality<>'contemporaneous'
     OR EXISTS (SELECT 1 FROM draft.condition_first_human_packets_v1
       WHERE study_id=NEW.study_id AND subject_id=NEW.subject_id AND target_date=NEW.target_date
         AND record_kind IN ('response','observation','adjudication'))
     OR EXISTS (SELECT 1 FROM draft.condition_first_observatory_condition_observations
       WHERE study_id=NEW.study_id AND subject_id=NEW.subject_id
         AND (observed_at IS NULL OR (observed_at AT TIME ZONE NEW.timezone_name)::date=NEW.target_date))) THEN
    RAISE EXCEPTION 'Prospective registration cannot be backdated or follow recorded outcomes';
  END IF;
  IF NEW.parent_packet_id IS NOT NULL THEN
    SELECT record_kind,timezone_name INTO prior_kind,prior_timezone FROM draft.condition_first_human_packets_v1
      WHERE packet_id=NEW.parent_packet_id AND study_id=NEW.study_id
        AND subject_id=NEW.subject_id AND target_date=NEW.target_date;
    IF NOT FOUND OR prior_timezone<>NEW.timezone_name THEN
      RAISE EXCEPTION 'Packet parent must match study, subject, day and timezone';
    END IF;
  END IF;
  IF NEW.record_kind='response' AND (NEW.parent_packet_id IS NULL OR prior_kind NOT IN ('questionnaire','followup'))
    OR NEW.record_kind='followup' AND (NEW.parent_packet_id IS NULL OR prior_kind NOT IN ('response','adjudication'))
    OR NEW.record_kind='coordinate_verification' AND (NEW.parent_packet_id IS NULL OR prior_kind<>'reading')
    OR NEW.record_kind='correction' AND NEW.parent_packet_id IS NULL
    OR NEW.record_kind='questionnaire' AND NEW.parent_packet_id IS NOT NULL AND prior_kind<>'reading'
    OR NEW.record_kind='adjudication' AND (NEW.parent_packet_id IS NULL OR prior_kind NOT IN ('response','observation'))
    OR NEW.record_kind IN ('profile','reading','weekly_review') AND NEW.parent_packet_id IS NOT NULL THEN
    RAISE EXCEPTION 'Packet parent kind is inappropriate for record kind';
  END IF;
  RETURN NEW;
END;
$body$;
CREATE TRIGGER guard_condition_first_human_packet_v1 BEFORE INSERT OR UPDATE OR DELETE
  ON draft.condition_first_human_packets_v1 FOR EACH ROW
  EXECUTE FUNCTION draft.guard_condition_first_human_packet_v1();

ALTER TABLE draft.condition_first_human_study_admissions_v1 ENABLE ROW LEVEL SECURITY;
ALTER TABLE draft.condition_first_human_subject_consents_v1 ENABLE ROW LEVEL SECURITY;
ALTER TABLE draft.condition_first_human_packets_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE draft.condition_first_human_study_admissions_v1,
  draft.condition_first_human_subject_consents_v1,draft.condition_first_human_packets_v1
  FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON SEQUENCE draft.condition_first_human_packets_v1_packet_id_seq FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION draft.guard_condition_first_human_admission_history_v1(),
  draft.require_condition_first_human_study_v1(bigint),
  draft.require_condition_first_human_consent_v1(bigint,text),
  draft.require_condition_first_human_subject_v1(bigint,bigint),
  draft.guard_condition_first_human_study_state_v1(),
  draft.guard_condition_first_nonhuman_admission_separation_v1(),
  draft.guard_condition_first_human_source_delete_v1(),
  draft.guard_condition_first_human_packet_v1(),
  draft.guard_condition_first_real_human_rows()
  FROM PUBLIC,anon,authenticated,service_role;
COMMIT;
