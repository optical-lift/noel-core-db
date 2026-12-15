BEGIN;
-- One signed collection, not a new entitlement or material-disclosure source.
-- Existing accepted private study and subscribed-station readers remain the
-- authority for acquired entries. Association does not convey access.
CREATE FUNCTION public.titus_place_collection_self_api_v1()
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $collection$
DECLARE actor uuid; subscriptions jsonb; result jsonb; places_count bigint; course_count bigint; program_count bigint; established boolean;
BEGIN
 actor:=atlas.current_person_for_private_course_v1();
 IF actor IS NULL OR NOT EXISTS(SELECT 1 FROM reality.entities e WHERE e.id=actor AND e.entity_kind='person' AND e.identity_state='canonical')
 THEN RAISE EXCEPTION 'current canonical Person required' USING ERRCODE='42501'; END IF;
 established:=EXISTS(SELECT 1 FROM titus.personal_accounts_v1 WHERE person_id=actor);
 subscriptions:=public.titus_radio_subscribed_stations_self_api_v1();
 IF subscriptions->>'personId' IS DISTINCT FROM actor::text OR jsonb_typeof(subscriptions->'subscriptions') IS DISTINCT FROM 'array'
 THEN RAISE EXCEPTION 'current subscription source unavailable' USING ERRCODE='42501'; END IF;
 WITH authorized_courses AS (
  SELECT c.id course_id,c.name title,a.place_id,NULL::uuid invitation_id,'author'::text relationship
  FROM atlas.teaching_courses c
  LEFT JOIN titus.personal_place_course_associations_v1 a ON a.course_id=c.id AND a.founder_person_id=c.created_by_person_entity_id
  WHERE c.created_by_person_entity_id=actor
  UNION ALL
  SELECT c.id,c.name,a.place_id,i.invitation_id,'learner'
  FROM atlas.teaching_course_private_study_invitations i
  JOIN atlas.teaching_courses c ON c.id=i.course_id AND c.created_by_person_entity_id=i.invited_by_person_entity_id
  LEFT JOIN titus.personal_place_course_associations_v1 a ON a.course_id=c.id AND a.founder_person_id=c.created_by_person_entity_id
  WHERE i.learner_person_entity_id=actor AND c.created_by_person_entity_id<>actor AND atlas.private_course_study_current_v1(c.id,actor)
 ), authorized_programs AS (
  SELECT p.program_id,p.station_id,p.title,s.place_id,'publisher'::text relationship
  FROM titus.radio_programs_v1 p JOIN titus.radio_stations_v1 s ON s.station_id=p.station_id
  WHERE s.owner_person_id=actor AND s.ledger_id IS NULL AND s.place_id IS NOT NULL
    AND s.retired_at IS NULL AND p.retired_at IS NULL AND s.established_at<=clock_timestamp() AND p.established_at<=clock_timestamp()
  UNION
  SELECT p.program_id,p.station_id,p.title,s.place_id,'subscriber'
  FROM jsonb_array_elements(subscriptions->'subscriptions') r
  JOIN titus.radio_stations_v1 s ON s.station_id=(r->>'stationId')::uuid AND s.place_id=(r->>'placeId')::uuid
  JOIN titus.radio_programs_v1 p ON p.program_id=(r->>'programId')::uuid AND p.station_id=s.station_id
  WHERE s.ledger_id IS NULL AND s.owner_person_id<>actor
 ), visible_places AS (
  SELECT p.* FROM titus.personal_places_v1 p WHERE p.founder_person_id=actor
   OR EXISTS(SELECT 1 FROM authorized_courses c WHERE c.place_id=p.place_id)
   OR EXISTS(SELECT 1 FROM authorized_programs r WHERE r.place_id=p.place_id)
 ), place_rows AS (
  SELECT p.place_id,p.title,p.place_kind,p.founder_person_id=actor owned,
   coalesce((SELECT jsonb_agg(jsonb_build_object('courseId',c.course_id,'title',c.title,'invitationId',c.invitation_id,'relationship',c.relationship) ORDER BY c.title,c.course_id) FROM authorized_courses c WHERE c.place_id=p.place_id),'[]'::jsonb) courses,
   coalesce((SELECT jsonb_agg(jsonb_build_object('programId',r.program_id,'stationId',r.station_id,'title',r.title,'relationship',r.relationship) ORDER BY r.title,r.program_id) FROM authorized_programs r WHERE r.place_id=p.place_id),'[]'::jsonb) programs
  FROM visible_places p
 )
 SELECT jsonb_build_object('contractVersion','titus_place_collection_v1','personId',actor,'accountEstablished',established,
  'places',coalesce((SELECT jsonb_agg(jsonb_build_object('placeId',p.place_id,'title',p.title,'kind',p.place_kind,'owned',p.owned,'courses',p.courses,'programs',p.programs) ORDER BY p.title,p.place_id) FROM place_rows p),'[]'::jsonb),
  'unassociatedCourses',coalesce((SELECT jsonb_agg(jsonb_build_object('courseId',c.course_id,'title',c.title,'invitationId',c.invitation_id,'relationship',c.relationship) ORDER BY c.title,c.course_id) FROM authorized_courses c WHERE c.place_id IS NULL),'[]'::jsonb)),
  (SELECT count(*) FROM visible_places),(SELECT count(*) FROM authorized_courses),(SELECT count(*) FROM authorized_programs)
 INTO result,places_count,course_count,program_count;
 IF greatest(places_count,course_count,program_count)>1000 THEN RAISE EXCEPTION 'collection exceeds bounded response' USING ERRCODE='54000'; END IF;
 RETURN result;
END $collection$;
REVOKE ALL ON FUNCTION public.titus_place_collection_self_api_v1() FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.titus_place_collection_self_api_v1() TO authenticated;
COMMIT;
