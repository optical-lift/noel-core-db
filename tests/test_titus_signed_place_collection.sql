\set ON_ERROR_STOP on
\i tests/test_radio_personal_subscription_listener.sql
CREATE TABLE titus.personal_places_v1(place_id uuid PRIMARY KEY,founder_person_id uuid,title text,place_kind text);
CREATE TABLE atlas.teaching_courses(id uuid PRIMARY KEY,created_by_person_entity_id uuid,name text,status text);
CREATE TABLE titus.personal_place_course_associations_v1(course_id uuid PRIMARY KEY,place_id uuid,founder_person_id uuid);
CREATE TABLE atlas.teaching_course_private_study_invitations(invitation_id uuid PRIMARY KEY,course_id uuid,learner_person_entity_id uuid,invited_by_person_entity_id uuid);
CREATE TABLE atlas.teaching_course_private_study_responses(invitation_id uuid,decision text,responded_by_person_entity_id uuid);
CREATE TABLE atlas.teaching_course_private_study_terminations(invitation_id uuid);
CREATE FUNCTION atlas.private_course_study_current_v1(
 p_course_id uuid,p_learner_person_entity_id uuid
) RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO pg_catalog
AS $$
 SELECT p_course_id IS NOT NULL AND p_learner_person_entity_id IS NOT NULL
 AND EXISTS(
  SELECT 1 FROM atlas.teaching_course_private_study_invitations i
  JOIN atlas.teaching_courses c ON c.id=i.course_id AND c.status='active'
  JOIN reality.entities learner ON learner.id=i.learner_person_entity_id
    AND learner.entity_kind='person' AND learner.identity_state='canonical'
  JOIN reality.entities author ON author.id=i.invited_by_person_entity_id
    AND author.entity_kind='person' AND author.identity_state='canonical'
  JOIN atlas.teaching_course_private_study_responses r
    ON r.invitation_id=i.invitation_id AND r.decision='accept'
    AND r.responded_by_person_entity_id=i.learner_person_entity_id
  WHERE i.course_id=p_course_id
    AND i.learner_person_entity_id=p_learner_person_entity_id
    AND i.invited_by_person_entity_id=c.created_by_person_entity_id
    AND NOT EXISTS(SELECT 1 FROM atlas.teaching_course_private_study_terminations t
      WHERE t.invitation_id=i.invitation_id)
 )
$$;
INSERT INTO titus.personal_places_v1 VALUES(fixture_id(33),fixture_id(1),'University','university'),(fixture_id(40),fixture_id(1),'University','university');
INSERT INTO atlas.teaching_courses VALUES(fixture_id(41),fixture_id(1),'Shared Course','active'),(fixture_id(42),fixture_id(1),'Unshared Course','active'),(fixture_id(43),fixture_id(2),'Personal original','active');
INSERT INTO titus.personal_place_course_associations_v1 VALUES(fixture_id(41),fixture_id(33),fixture_id(1)),(fixture_id(42),fixture_id(40),fixture_id(1));
INSERT INTO atlas.teaching_course_private_study_invitations VALUES(fixture_id(44),fixture_id(41),fixture_id(2),fixture_id(1)),(fixture_id(45),fixture_id(42),fixture_id(2),fixture_id(1));
INSERT INTO atlas.teaching_course_private_study_responses VALUES(fixture_id(44),'accept',fixture_id(2));
\i candidates/titus_signed_place_collection_v1/candidate.sql
DO $$ DECLARE r jsonb; BEGIN
 PERFORM set_config('test.user',fixture_id(2)::text,false);
 r:=public.titus_place_collection_self_api_v1();
 IF jsonb_array_length(r->'places')<>1 OR r->'places'->0->>'placeId'<>fixture_id(33)::text
 OR jsonb_array_length(r->'places'->0->'courses')<>1 OR jsonb_array_length(r->'places'->0->'programs')<>1
 OR r->'places'->0->'courses'->0->>'relationship'<>'learner'
 OR r->'places'->0->'programs'->0->>'relationship'<>'subscriber'
 OR jsonb_array_length(r->'unassociatedCourses')<>1 THEN RAISE EXCEPTION 'acquired Place collection mismatch: %',r; END IF;
 PERFORM set_config('test.user',fixture_id(1)::text,false);
 r:=public.titus_place_collection_self_api_v1();
 IF jsonb_array_length(r->'places')<>2 THEN RAISE EXCEPTION 'distinct same-name Places collapsed'; END IF;
 PERFORM set_config('test.user',fixture_id(32)::text,false);
 r:=public.titus_place_collection_self_api_v1();
 IF jsonb_array_length(r->'places')<>0 OR jsonb_array_length(r->'unassociatedCourses')<>0 THEN RAISE EXCEPTION 'foreign Place leaked'; END IF;
 INSERT INTO atlas.teaching_course_private_study_terminations VALUES(fixture_id(44));
 PERFORM set_config('test.user',fixture_id(2)::text,false);
 r:=public.titus_place_collection_self_api_v1();
 IF jsonb_array_length(r->'places'->0->'courses')<>0 OR jsonb_array_length(r->'places'->0->'programs')<>1 THEN RAISE EXCEPTION 'study withdrawal not isolated'; END IF;
 IF has_function_privilege('anon','public.titus_place_collection_self_api_v1()','EXECUTE') OR has_function_privilege('service_role','public.titus_place_collection_self_api_v1()','EXECUTE') THEN RAISE EXCEPTION 'unsigned collection grant'; END IF;
END $$;
