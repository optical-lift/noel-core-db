-- Disposable PostgreSQL 17 catalog-only fixture; no protected credentials or production records.
CREATE SCHEMA atlas;
CREATE ROLE authenticated NOLOGIN;
CREATE ROLE anon NOLOGIN;
CREATE ROLE service_role NOLOGIN;
CREATE TABLE atlas.teaching_course_offerings (
  id uuid PRIMARY KEY,
  learner_capacity integer NULL,
  CONSTRAINT teaching_course_offerings_learner_capacity_positive
    CHECK (learner_capacity IS NULL OR learner_capacity > 0)
);
CREATE TABLE atlas.teaching_institution_learner_offers (id uuid PRIMARY KEY);
CREATE TABLE atlas.teaching_course_offering_capacity_events_v1 (
  capacity_event_id uuid PRIMARY KEY, offering_id uuid NOT NULL
);
CREATE TABLE atlas.teaching_course_offering_admission_events_v1 (
  admission_event_id uuid PRIMARY KEY, offering_id uuid NOT NULL,
  learner_person_id uuid NOT NULL,
  learner_offer_id uuid NOT NULL REFERENCES atlas.teaching_institution_learner_offers(id),
  UNIQUE (admission_event_id,offering_id)
);
CREATE INDEX teaching_course_offering_admission_events_offering_person_idx
  ON atlas.teaching_course_offering_admission_events_v1(offering_id, learner_person_id);
CREATE TABLE atlas.teaching_course_offering_seat_release_events_v1 (
  seat_release_event_id uuid PRIMARY KEY,
  offering_id uuid NOT NULL,
  admission_event_id uuid NOT NULL,
  FOREIGN KEY (admission_event_id,offering_id)
    REFERENCES atlas.teaching_course_offering_admission_events_v1(admission_event_id,offering_id)
);
ALTER TABLE atlas.teaching_course_offering_capacity_events_v1 ENABLE ROW LEVEL SECURITY;
ALTER TABLE atlas.teaching_course_offering_admission_events_v1 ENABLE ROW LEVEL SECURITY;
ALTER TABLE atlas.teaching_course_offering_seat_release_events_v1 ENABLE ROW LEVEL SECURITY;
CREATE FUNCTION atlas.catalog_fixture_append_only() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN RAISE EXCEPTION 'append-only fixture'; END $$;
CREATE TRIGGER capacity_events_append_only BEFORE UPDATE OR DELETE ON atlas.teaching_course_offering_capacity_events_v1
  FOR EACH ROW EXECUTE FUNCTION atlas.catalog_fixture_append_only();
CREATE TRIGGER admission_events_append_only BEFORE UPDATE OR DELETE ON atlas.teaching_course_offering_admission_events_v1
  FOR EACH ROW EXECUTE FUNCTION atlas.catalog_fixture_append_only();
CREATE TRIGGER seat_release_events_append_only BEFORE UPDATE OR DELETE ON atlas.teaching_course_offering_seat_release_events_v1
  FOR EACH ROW EXECUTE FUNCTION atlas.catalog_fixture_append_only();
INSERT INTO atlas.teaching_institution_learner_offers VALUES
 ('00000000-0000-4000-8000-000000000801');
INSERT INTO atlas.teaching_course_offering_admission_events_v1
  (admission_event_id,offering_id,learner_person_id,learner_offer_id)
VALUES
 ('00000000-0000-4000-8000-000000000801','00000000-0000-4000-8000-000000000701',
  '00000000-0000-4000-8000-000000000811','00000000-0000-4000-8000-000000000801'),
 ('00000000-0000-4000-8000-000000000899','00000000-0000-4000-8000-000000000701',
  '00000000-0000-4000-8000-000000000812','00000000-0000-4000-8000-000000000801');
INSERT INTO atlas.teaching_course_offering_capacity_events_v1
  (capacity_event_id,offering_id)
VALUES
 ('00000000-0000-4000-8000-000000000802','00000000-0000-4000-8000-000000000701'),
 ('00000000-0000-4000-8000-000000000899','00000000-0000-4000-8000-000000000701');
INSERT INTO atlas.teaching_course_offering_seat_release_events_v1
  (seat_release_event_id,admission_event_id,offering_id)
VALUES
 ('00000000-0000-4000-8000-000000000803','00000000-0000-4000-8000-000000000801',
  '00000000-0000-4000-8000-000000000701');
CREATE FUNCTION public.shared_teaching_institution_offering_capacity_set_self_api_v1(
  p_offering uuid, p_learner_capacity integer, p_request uuid) RETURNS void
  LANGUAGE plpgsql AS $$ BEGIN RETURN; END $$;
CREATE FUNCTION public.shared_teaching_institution_offering_capacity_read_self_api_v1(
  p_offering uuid) RETURNS void LANGUAGE plpgsql VOLATILE AS $$ BEGIN RETURN; END $$;
CREATE FUNCTION public.shared_teaching_institution_participant_admit_self_api_v1(
  p_offering uuid, p_teacher_offer uuid, p_learner_offer uuid, p_request uuid) RETURNS void
  LANGUAGE plpgsql AS $$ BEGIN RETURN; END $$;
CREATE FUNCTION public.shared_teaching_institution_offering_seat_release_self_api_v1(
  p_offering uuid, p_admission_event uuid, p_request uuid) RETURNS void
  LANGUAGE plpgsql AS $$ BEGIN RETURN; END $$;
CREATE FUNCTION public.shared_teaching_scheduled_class_discovery_self_api_v1(
  p_offering uuid, p_teacher_offer uuid, p_learner_offer uuid) RETURNS void
  LANGUAGE plpgsql VOLATILE AS $$ BEGIN RETURN; END $$;
REVOKE ALL ON FUNCTION public.shared_teaching_institution_offering_capacity_set_self_api_v1(uuid,integer,uuid) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.shared_teaching_institution_offering_capacity_read_self_api_v1(uuid) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.shared_teaching_institution_participant_admit_self_api_v1(uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.shared_teaching_institution_offering_seat_release_self_api_v1(uuid,uuid,uuid) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.shared_teaching_institution_offering_capacity_set_self_api_v1(uuid,integer,uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.shared_teaching_institution_offering_capacity_read_self_api_v1(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.shared_teaching_institution_participant_admit_self_api_v1(uuid,uuid,uuid,uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.shared_teaching_institution_offering_seat_release_self_api_v1(uuid,uuid,uuid) TO authenticated;
CREATE FUNCTION public.catalog_argument_vector_probe(
  p_offering uuid, p_learner_capacity integer, p_request uuid) RETURNS void
  LANGUAGE plpgsql AS $$ BEGIN RETURN; END $$;
