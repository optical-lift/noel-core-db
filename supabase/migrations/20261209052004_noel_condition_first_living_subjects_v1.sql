BEGIN;

-- Source-only, observation-only extension to Noel's inherited Condition-First
-- Observatory. No founder decisions, animal identities or research data here.
-- Live humans and live intervention episodes remain prohibited.

ALTER TABLE draft.condition_first_observatory_studies
  DROP CONSTRAINT condition_first_observatory_studies_status_check;
ALTER TABLE draft.condition_first_observatory_studies
  ADD CONSTRAINT condition_first_observatory_studies_status_check
  CHECK (status IN ('designed','registered','active_fixture_only',
                   'active_nonhuman_observation','closed','cancelled'));

CREATE TABLE draft.condition_first_living_identities_v1 (
  living_identity_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  identity_key text NOT NULL UNIQUE CHECK (length(btrim(identity_key)) > 0),
  subject_class text NOT NULL CHECK (subject_class IN
    ('animal','plant','animal_group','plant_population','living_domain')),
  taxon_label text,
  identity_status text NOT NULL DEFAULT 'active'
    CHECK (identity_status IN ('active','disputed','closed')),
  created_at timestamptz NOT NULL DEFAULT now()
);
COMMENT ON TABLE draft.condition_first_living_identities_v1 IS
  'Permanent nonhuman subject identities independent of study, custody, location, name or changing functional assignment.';

CREATE TABLE draft.condition_first_living_study_admissions_v1 (
  study_id bigint PRIMARY KEY
    REFERENCES draft.condition_first_observatory_studies(study_id) ON DELETE RESTRICT,
  admission_scope text NOT NULL DEFAULT 'observation_only'
    CHECK (admission_scope = 'observation_only'),
  nonhuman_only boolean NOT NULL DEFAULT true CHECK (nonhuman_only),
  authorized_by text NOT NULL CHECK (length(btrim(authorized_by)) > 0),
  authorization_reference text NOT NULL
    CHECK (length(btrim(authorization_reference)) > 0),
  authorized_at timestamptz NOT NULL DEFAULT now(),
  revoked_at timestamptz,
  revocation_reference text,
  CHECK (revoked_at IS NULL OR revoked_at >= authorized_at)
);
COMMENT ON TABLE draft.condition_first_living_study_admissions_v1 IS
  'Private, revocable, study-specific admission for observation of nonhuman living subjects only. This is never permission to intervene.';

ALTER TABLE draft.condition_first_observatory_subjects
  ADD COLUMN living_identity_id uuid
  REFERENCES draft.condition_first_living_identities_v1(living_identity_id)
  ON DELETE RESTRICT;
CREATE INDEX condition_first_observatory_subjects_living_identity_v1_idx
  ON draft.condition_first_observatory_subjects(living_identity_id)
  WHERE living_identity_id IS NOT NULL;

ALTER TABLE draft.condition_first_observatory_condition_observations
  ADD COLUMN evidence_temporality text NOT NULL DEFAULT 'undetermined';
ALTER TABLE draft.condition_first_observatory_condition_observations
  ADD CONSTRAINT condition_first_observatory_evidence_temporality_v1_check
  CHECK (evidence_temporality IN
    ('contemporaneous','retrospective','undetermined'));

CREATE TABLE draft.condition_first_living_relationships_v1 (
  relationship_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  study_id bigint NOT NULL REFERENCES draft.condition_first_observatory_studies(study_id) ON DELETE RESTRICT,
  subject_identity_id uuid NOT NULL REFERENCES draft.condition_first_living_identities_v1(living_identity_id) ON DELETE RESTRICT,
  related_identity_id uuid REFERENCES draft.condition_first_living_identities_v1(living_identity_id) ON DELETE RESTRICT,
  related_party_reference text,
  relationship_kind text NOT NULL CHECK (relationship_kind IN
    ('biological_mother','biological_father','maternal_caregiver','group_member',
     'observed_association','ownership','stewardship','other')),
  evidence_basis text NOT NULL CHECK (evidence_basis IN
    ('direct_observation','original_record','custodian_report','seller_report','inference')),
  evidence_reference text NOT NULL CHECK (length(btrim(evidence_reference)) > 0),
  asserted_state text NOT NULL DEFAULT 'reported'
    CHECK (asserted_state IN ('reported','observed','corroborated','contested','retracted')),
  observed_at timestamptz,
  effective_from timestamptz,
  effective_to timestamptz,
  supersedes_relationship_id bigint REFERENCES draft.condition_first_living_relationships_v1(relationship_id) ON DELETE RESTRICT,
  recorded_at timestamptz NOT NULL DEFAULT now(),
  CHECK (subject_identity_id <> related_identity_id),
  CHECK (effective_to IS NULL OR effective_from IS NULL OR effective_to >= effective_from),
  CHECK ((relationship_kind IN ('ownership','stewardship') AND related_identity_id IS NULL AND related_party_reference IS NOT NULL AND length(btrim(related_party_reference))>0)
      OR (relationship_kind NOT IN ('ownership','stewardship') AND related_identity_id IS NOT NULL AND related_party_reference IS NULL))
);
CREATE INDEX condition_first_living_relationship_subject_v1_idx ON draft.condition_first_living_relationships_v1(subject_identity_id, relationship_kind, recorded_at);
CREATE INDEX condition_first_living_relationship_related_v1_idx ON draft.condition_first_living_relationships_v1(related_identity_id) WHERE related_identity_id IS NOT NULL;
CREATE INDEX condition_first_living_relationship_study_v1_idx ON draft.condition_first_living_relationships_v1(study_id, recorded_at);
COMMENT ON TABLE draft.condition_first_living_relationships_v1 IS
  'Append-only, evidence-bearing ancestry, ownership and stewardship assertions; correction is a linked assertion, never an overwrite.';

CREATE TABLE draft.condition_first_living_evidence_v1 (
  evidence_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  study_id bigint NOT NULL
    REFERENCES draft.condition_first_observatory_studies(study_id) ON DELETE RESTRICT,
  living_identity_id uuid NOT NULL
    REFERENCES draft.condition_first_living_identities_v1(living_identity_id)
    ON DELETE RESTRICT,
  observation_id bigint
    REFERENCES draft.condition_first_observatory_condition_observations(observation_id)
    ON DELETE RESTRICT,
  evidence_kind text NOT NULL CHECK (evidence_kind IN
    ('photo','video','measurement','source_document','witness_record',
     'veterinary_record','other')),
  source_locator text NOT NULL CHECK (length(btrim(source_locator)) > 0),
  source_hash_sha256 text CHECK
    (source_hash_sha256 IS NULL OR source_hash_sha256 ~ '^[0-9a-f]{64}$'),
  captured_at timestamptz,
  source_temporality text NOT NULL DEFAULT 'undetermined'
    CHECK (source_temporality IN
      ('contemporaneous','retrospective','undetermined')),
  evidence_state text NOT NULL DEFAULT 'reported'
    CHECK (evidence_state IN ('reported','observed','corroborated',
                              'contested','retracted')),
  supersedes_evidence_id bigint REFERENCES draft.condition_first_living_evidence_v1(evidence_id) ON DELETE RESTRICT,
  recorded_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX condition_first_living_evidence_identity_v1_idx
  ON draft.condition_first_living_evidence_v1(living_identity_id, recorded_at);
CREATE INDEX condition_first_living_evidence_observation_v1_idx
  ON draft.condition_first_living_evidence_v1(observation_id)
  WHERE observation_id IS NOT NULL;
COMMENT ON TABLE draft.condition_first_living_evidence_v1 IS
  'References to privately custodied physical evidence, keeping event time distinct from ingestion time; no evidence bytes are stored here.';

CREATE FUNCTION draft.guard_condition_first_living_identity_constancy_v1()
RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER
SET search_path = pg_catalog, draft
AS $body$
BEGIN
  IF TG_OP = 'DELETE' THEN
    RAISE EXCEPTION 'Permanent living identities cannot be deleted';
  END IF;
  IF NEW.living_identity_id IS DISTINCT FROM OLD.living_identity_id
     OR NEW.identity_key IS DISTINCT FROM OLD.identity_key
     OR NEW.subject_class IS DISTINCT FROM OLD.subject_class THEN
    RAISE EXCEPTION 'Permanent living subject identity fields cannot be rewritten';
  END IF;
  RETURN NEW;
END;
$body$;
CREATE TRIGGER guard_condition_first_living_identity_constancy_v1
  BEFORE UPDATE OR DELETE ON draft.condition_first_living_identities_v1
  FOR EACH ROW
  EXECUTE FUNCTION draft.guard_condition_first_living_identity_constancy_v1();

-- The inherited trigger rejected every real (non-fixture) row as though it
-- were a human observation. Extend the SAME guard, not a competing engine.
-- Existing fixture behavior is preserved; real human data remains disallowed.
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

CREATE FUNCTION draft.guard_condition_first_living_evidence_v1()
RETURNS trigger
LANGUAGE plpgsql SECURITY INVOKER
SET search_path = pg_catalog, draft
AS $body$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM draft.condition_first_observatory_studies st
    JOIN draft.condition_first_living_study_admissions_v1 a
      ON a.study_id=st.study_id AND a.revoked_at IS NULL
    JOIN draft.condition_first_observatory_subjects s
      ON s.study_id=st.study_id
    WHERE st.study_id=NEW.study_id
      AND st.status='active_nonhuman_observation'
      AND st.real_human_data_authorized=false
      AND a.nonhuman_only AND a.admission_scope='observation_only'
      AND s.living_identity_id=NEW.living_identity_id
      AND s.is_fixture=false
  ) THEN
    RAISE EXCEPTION 'Evidence requires an admitted nonhuman subject/study';
  END IF;
  IF NEW.observation_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM draft.condition_first_observatory_condition_observations o
    JOIN draft.condition_first_observatory_subjects s
      ON s.subject_id=o.subject_id
    WHERE o.observation_id=NEW.observation_id
      AND o.study_id=NEW.study_id AND o.is_fixture=false
      AND s.study_id=NEW.study_id AND s.is_fixture=false
      AND s.living_identity_id=NEW.living_identity_id
  ) THEN
    RAISE EXCEPTION 'Evidence observation/study/identity mismatch';
  END IF;
  RETURN NEW;
END;
$body$;

CREATE TRIGGER guard_condition_first_living_evidence_v1
  BEFORE INSERT ON draft.condition_first_living_evidence_v1
  FOR EACH ROW EXECUTE FUNCTION draft.guard_condition_first_living_evidence_v1();

CREATE FUNCTION draft.guard_condition_first_living_history_v1()
RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER
SET search_path = pg_catalog, draft
AS $body$
DECLARE prior record;
BEGIN
  IF TG_OP <> 'INSERT' THEN
    RAISE EXCEPTION 'Research history is immutable; append a superseding record';
  END IF;
  IF TG_TABLE_NAME = 'condition_first_living_evidence_v1' THEN
    IF NEW.supersedes_evidence_id IS NOT NULL THEN
      SELECT study_id,living_identity_id,observation_id INTO prior
      FROM draft.condition_first_living_evidence_v1
      WHERE evidence_id=NEW.supersedes_evidence_id;
      IF NOT FOUND OR prior.study_id IS DISTINCT FROM NEW.study_id
         OR prior.living_identity_id IS DISTINCT FROM NEW.living_identity_id
         OR prior.observation_id IS DISTINCT FROM NEW.observation_id THEN
        RAISE EXCEPTION 'Superseding evidence must retain study, identity and observation';
      END IF;
    END IF;
  ELSIF TG_TABLE_NAME = 'condition_first_living_relationships_v1' THEN
    IF NOT EXISTS (
      SELECT 1 FROM draft.condition_first_observatory_studies st
      JOIN draft.condition_first_living_study_admissions_v1 a ON a.study_id=st.study_id
      JOIN draft.condition_first_observatory_subjects s ON s.study_id=st.study_id
      WHERE st.study_id=NEW.study_id AND st.status='active_nonhuman_observation'
        AND st.real_human_data_authorized=false AND a.revoked_at IS NULL
        AND a.admission_scope='observation_only' AND a.nonhuman_only
        AND s.living_identity_id=NEW.subject_identity_id AND s.is_fixture=false
    ) THEN
      RAISE EXCEPTION 'Relationship assertions require an admitted nonhuman subject/study';
    END IF;
    IF NEW.supersedes_relationship_id IS NOT NULL THEN
      SELECT study_id,subject_identity_id,relationship_kind INTO prior
      FROM draft.condition_first_living_relationships_v1
      WHERE relationship_id=NEW.supersedes_relationship_id;
      IF NOT FOUND OR prior.study_id IS DISTINCT FROM NEW.study_id
         OR prior.subject_identity_id IS DISTINCT FROM NEW.subject_identity_id
         OR prior.relationship_kind IS DISTINCT FROM NEW.relationship_kind THEN
        RAISE EXCEPTION 'Superseding relationship must retain study, subject and kind';
      END IF;
    END IF;
  END IF;
  RETURN NEW;
END;
$body$;
CREATE TRIGGER guard_condition_first_living_evidence_history_v1
  BEFORE INSERT OR UPDATE OR DELETE ON draft.condition_first_living_evidence_v1
  FOR EACH ROW EXECUTE FUNCTION draft.guard_condition_first_living_history_v1();
CREATE TRIGGER guard_condition_first_living_relationship_history_v1
  BEFORE INSERT OR UPDATE OR DELETE ON draft.condition_first_living_relationships_v1
  FOR EACH ROW EXECUTE FUNCTION draft.guard_condition_first_living_history_v1();

CREATE FUNCTION draft.guard_condition_first_living_admission_history_v1()
RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER
SET search_path = pg_catalog, draft
AS $body$
BEGIN
  IF TG_OP = 'DELETE' THEN RAISE EXCEPTION 'Admission history cannot be deleted'; END IF;
  IF NEW.study_id IS DISTINCT FROM OLD.study_id
     OR NEW.admission_scope IS DISTINCT FROM OLD.admission_scope
     OR NEW.nonhuman_only IS DISTINCT FROM OLD.nonhuman_only
     OR NEW.authorized_by IS DISTINCT FROM OLD.authorized_by
     OR NEW.authorization_reference IS DISTINCT FROM OLD.authorization_reference
     OR NEW.authorized_at IS DISTINCT FROM OLD.authorized_at
     OR OLD.revoked_at IS NOT NULL OR NEW.revoked_at IS NULL
     OR NEW.revocation_reference IS NULL OR length(btrim(NEW.revocation_reference))=0 THEN
    RAISE EXCEPTION 'Admission changes must be one-way referenced revocation; authorization history is immutable';
  END IF;
  RETURN NEW;
END;
$body$;
CREATE TRIGGER guard_condition_first_living_admission_history_v1
  BEFORE UPDATE OR DELETE ON draft.condition_first_living_study_admissions_v1
  FOR EACH ROW EXECUTE FUNCTION draft.guard_condition_first_living_admission_history_v1();

-- The inherited draft objects currently have broad anon/authenticated grants
-- and no RLS. Close those paths BEFORE admitting real animal observations.
-- Initial custody is owner-only; no direct service-role or browser access.
DO $body$
DECLARE item record;
BEGIN
  FOR item IN
    SELECT n.nspname AS schema_name, c.relname AS table_name
    FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
    WHERE n.nspname='draft' AND c.relkind='r'
      AND c.relname LIKE 'condition_first_observatory_%'
  LOOP
    EXECUTE format('ALTER TABLE %I.%I ENABLE ROW LEVEL SECURITY',
      item.schema_name,item.table_name);
    EXECUTE format(
      'REVOKE ALL ON TABLE %I.%I FROM PUBLIC, anon, authenticated, service_role',
      item.schema_name,item.table_name);
  END LOOP;
  FOR item IN
    SELECT n.nspname AS schema_name, c.relname AS sequence_name
    FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
    WHERE n.nspname='draft' AND c.relkind='S'
      AND c.relname LIKE 'condition_first_observatory_%'
  LOOP
    EXECUTE format(
      'REVOKE ALL ON SEQUENCE %I.%I FROM PUBLIC, anon, authenticated, service_role',
      item.schema_name,item.sequence_name);
  END LOOP;
END;
$body$;

-- The legacy episode projection has default view-owner security and previously
-- granted anonymous access. Remove the bypass route before live admission.
ALTER VIEW draft.v_condition_first_observatory_episode_state
  SET (security_invoker = true);
REVOKE ALL ON TABLE draft.v_condition_first_observatory_episode_state
  FROM PUBLIC, anon, authenticated, service_role;

ALTER TABLE draft.condition_first_living_identities_v1 ENABLE ROW LEVEL SECURITY;
ALTER TABLE draft.condition_first_living_study_admissions_v1 ENABLE ROW LEVEL SECURITY;
ALTER TABLE draft.condition_first_living_relationships_v1 ENABLE ROW LEVEL SECURITY;
ALTER TABLE draft.condition_first_living_evidence_v1 ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE
 draft.condition_first_living_identities_v1,
 draft.condition_first_living_study_admissions_v1,
 draft.condition_first_living_relationships_v1,
 draft.condition_first_living_evidence_v1
 FROM PUBLIC, anon, authenticated, service_role;
-- Service-role transport may inspect admission/identity for existing trigger
-- checks, but receives no new insert/update/delete authority for these records.
GRANT SELECT ON TABLE
 draft.condition_first_living_identities_v1,
 draft.condition_first_living_study_admissions_v1
 TO service_role;

REVOKE ALL ON SEQUENCE
 draft.condition_first_living_relationships_v1_relationship_id_seq,
 draft.condition_first_living_evidence_v1_evidence_id_seq
 FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION
 draft.guard_condition_first_real_human_rows(),
 draft.guard_condition_first_living_evidence_v1(),
 draft.guard_condition_first_living_identity_constancy_v1()
 FROM PUBLIC, anon, authenticated, service_role;

COMMIT;
