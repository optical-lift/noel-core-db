-- Held institutional participation, following the append-only #2471 consent pattern.
-- Account admission, appointment, learner consent and material issuance are separate.
CREATE TABLE atlas.teaching_institution_participation_events_v1 (
 request_id uuid PRIMARY KEY,
 offering_id uuid NOT NULL REFERENCES atlas.teaching_course_offerings(id),
 offer_id uuid REFERENCES atlas.teaching_institution_participation_events_v1(request_id),
 person_id uuid NOT NULL REFERENCES reality.entities(id),
 actor_id uuid NOT NULL REFERENCES reality.entities(id),
 admission_id uuid NOT NULL REFERENCES titus.institution_account_admissions_v1(admission_id),
 role text NOT NULL CHECK (role IN ('teacher','learner')),
 action text NOT NULL CHECK (action IN ('offer','accept','withdraw','revoke')),
 teacher_offer_id uuid REFERENCES atlas.teaching_institution_participation_events_v1(request_id),
 recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 CHECK ((action='offer')=(offer_id IS NULL)),
 CHECK ((role='teacher')=(teacher_offer_id IS NULL)),
 UNIQUE (offer_id,action)
);
ALTER TABLE atlas.teaching_institution_participation_events_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON atlas.teaching_institution_participation_events_v1 FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER institutional_participation_event_immutable
 BEFORE UPDATE OR DELETE ON atlas.teaching_institution_participation_events_v1
 FOR EACH ROW EXECUTE FUNCTION titus.reject_account_context_original_mutation_v1();
CREATE INDEX ON atlas.teaching_institution_participation_events_v1(offering_id,person_id,role);

CREATE FUNCTION atlas.current_titus_offering_admission_v1(p_offering uuid,p_person uuid)
RETURNS uuid LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE admissions uuid[]; valid uuid;
BEGIN
 -- U1 withdrawal locks the same admission row FOR UPDATE before recording its ending.
 SELECT array_agg(locked.admission_id) INTO admissions FROM (
  SELECT a.admission_id
  FROM atlas.teaching_course_offerings o
  CROSS JOIN LATERAL atlas.resolve_titus_delivery_ledger_v1(o.ledger_id) scope
  JOIN titus.institution_account_admissions_v1 a ON a.person_entity_id=p_person
   AND a.ledger_id=scope.canonical_ledger_id AND a.institution_entity_id=scope.institution_entity_id
  JOIN reality.entities p ON p.id=a.person_entity_id AND p.entity_kind='person'
   AND p.identity_state='canonical'
  WHERE o.id=p_offering AND o.institution_delivery_right_id IS NOT NULL
   AND a.accepted_at<=clock_timestamp()
  ORDER BY a.admission_id
  FOR SHARE OF a,p
 ) locked;
 -- A separate statement observes a withdrawal that committed while waiting above.
 SELECT CASE WHEN count(*)=1 THEN min(a.id::text)::uuid END INTO valid
 FROM unnest(admissions) AS a(id)
 WHERE NOT EXISTS (
  SELECT 1 FROM titus.institution_account_admission_withdrawals_v1 w WHERE w.admission_id=a.id
 );
 RETURN valid;
END $$;
REVOKE ALL ON FUNCTION atlas.current_titus_offering_admission_v1(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION atlas.current_titus_offering_teacher_v1(p_offering uuid,p_offer uuid)
RETURNS uuid LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path=pg_catalog AS $$
 SELECT e.person_id
 FROM atlas.teaching_institution_participation_events_v1 e
 WHERE e.request_id=p_offer AND e.offering_id=p_offering AND e.action='offer' AND e.role='teacher'
  AND e.admission_id=atlas.current_titus_offering_admission_v1(p_offering,e.person_id)
  AND EXISTS (SELECT 1 FROM atlas.teaching_institution_participation_events_v1 a
   WHERE a.offer_id=e.request_id AND a.action='accept')
  AND NOT EXISTS (SELECT 1 FROM atlas.teaching_institution_participation_events_v1 a
   WHERE a.offer_id=e.request_id AND a.action IN ('withdraw','revoke'));
$$;
REVOKE ALL ON FUNCTION atlas.current_titus_offering_teacher_v1(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION public.shared_teaching_institution_participation_self_api_v1(
 p_offering uuid,p_request uuid,p_action text,p_role text,p_person uuid,p_offer uuid,
 p_teacher_offer uuid,p_explicit_consent boolean)
RETURNS uuid LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE o atlas.teaching_course_offerings%ROWTYPE;
 prior atlas.teaching_institution_participation_events_v1%ROWTYPE;
 existing atlas.teaching_institution_participation_events_v1%ROWTYPE;
 actor uuid; admission uuid; teacher uuid;
BEGIN
 actor:=atlas.current_person_for_private_course_v1();
 IF p_request IS NULL OR p_person IS NULL OR p_action IS NULL OR p_role IS NULL
 OR p_action NOT IN ('offer','accept','withdraw','revoke') OR p_role NOT IN ('teacher','learner')
 OR (p_action='offer') IS DISTINCT FROM (p_offer IS NULL)
 OR (p_role='teacher') IS DISTINCT FROM (p_teacher_offer IS NULL)
 OR p_explicit_consent IS DISTINCT FROM (p_action='accept') THEN
  RAISE EXCEPTION 'Exact institutional participation request and explicit acceptance required' USING ERRCODE='22023';
 END IF;
 SELECT * INTO o FROM atlas.teaching_course_offerings WHERE id=p_offering FOR UPDATE;
 IF NOT FOUND OR o.institution_delivery_right_id IS NULL THEN
  RAISE EXCEPTION 'Exact institutional offering required' USING ERRCODE='42501';
 END IF;
 IF p_action IN ('offer','accept') THEN
  IF o.state<>'open' THEN RAISE EXCEPTION 'Offering not open' USING ERRCODE='42501'; END IF;
  PERFORM atlas.require_current_titus_delivery_right_v1(o.institution_delivery_right_id);
  admission:=atlas.current_titus_offering_admission_v1(o.id,p_person);
  IF admission IS NULL THEN RAISE EXCEPTION 'Current exact participant admission required' USING ERRCODE='42501'; END IF;
 END IF;
 IF p_action='revoke' OR (p_action='offer' AND p_role='teacher') THEN
  PERFORM 1 FROM atlas.require_titus_delivery_ledger_self_v1(o.ledger_id);
 ELSIF p_action IN ('accept','withdraw') AND actor IS DISTINCT FROM p_person THEN
  RAISE EXCEPTION 'Only the named participant may decide for self' USING ERRCODE='42501';
 END IF;
 IF p_role='learner' AND p_action IN ('offer','accept') THEN
  teacher:=atlas.current_titus_offering_teacher_v1(o.id,p_teacher_offer);
  IF teacher IS NULL OR teacher=p_person OR (p_action='offer' AND actor IS DISTINCT FROM teacher) THEN
   RAISE EXCEPTION 'Exact accepted teacher appointment required' USING ERRCODE='42501';
  END IF;
 ELSIF p_role='teacher' AND p_action='offer' AND actor=p_person THEN
  RAISE EXCEPTION 'Independent teacher required' USING ERRCODE='42501';
 END IF;
 IF p_action<>'offer' THEN
  SELECT * INTO prior FROM atlas.teaching_institution_participation_events_v1 WHERE request_id=p_offer;
  IF NOT FOUND OR (prior.action,prior.offering_id,prior.person_id,prior.role,prior.teacher_offer_id)
     IS DISTINCT FROM ('offer',o.id,p_person,p_role,p_teacher_offer)
   OR (p_action='accept' AND prior.admission_id IS DISTINCT FROM admission) THEN
   RAISE EXCEPTION 'Exact current participation offer required' USING ERRCODE='42501';
  END IF;
  admission:=prior.admission_id;
 END IF;
 SELECT * INTO existing FROM atlas.teaching_institution_participation_events_v1 WHERE request_id=p_request;
 IF FOUND THEN
  IF (existing.offering_id,existing.offer_id,existing.person_id,existing.actor_id,existing.admission_id,
      existing.role,existing.action,existing.teacher_offer_id)
     IS DISTINCT FROM (o.id,p_offer,p_person,actor,admission,p_role,p_action,p_teacher_offer) THEN
   RAISE EXCEPTION 'Participation request changed on replay' USING ERRCODE='23505';
  END IF;
  RETURN existing.request_id;
 END IF;
 IF p_action='accept' AND EXISTS (
  SELECT 1 FROM atlas.teaching_institution_participation_events_v1 e
   WHERE e.offer_id=p_offer AND e.action IN ('withdraw','revoke')
 ) THEN RAISE EXCEPTION 'Participation offer ended' USING ERRCODE='42501'; END IF;
 IF p_action='offer' AND EXISTS (
  SELECT 1 FROM atlas.teaching_institution_participation_events_v1 e
   WHERE e.offering_id=o.id AND e.person_id=p_person AND e.role=p_role
     AND e.action='offer' AND e.admission_id=admission
     AND NOT EXISTS (SELECT 1 FROM atlas.teaching_institution_participation_events_v1 x
       WHERE x.offer_id=e.request_id AND x.action IN ('withdraw','revoke'))
 ) THEN RAISE EXCEPTION 'Current participation offer already exists' USING ERRCODE='23505'; END IF;
 INSERT INTO atlas.teaching_institution_participation_events_v1
  (request_id,offering_id,offer_id,person_id,actor_id,admission_id,role,action,teacher_offer_id)
 VALUES (p_request,o.id,p_offer,p_person,actor,admission,p_role,p_action,p_teacher_offer);
 RETURN p_request;
END $$;
REVOKE ALL ON FUNCTION public.shared_teaching_institution_participation_self_api_v1(uuid,uuid,text,text,uuid,uuid,uuid,boolean)
 FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.shared_teaching_institution_participation_self_api_v1(uuid,uuid,text,text,uuid,uuid,uuid,boolean)
 TO authenticated;

-- Caller must additionally prove the signed actor and exact issued Unit/edition.
-- Used inside the delivery transaction; locks last through the operation.
CREATE FUNCTION atlas.require_titus_offering_participation_v1(
 p_offering uuid,p_teacher_offer uuid,p_learner_offer uuid)
RETURNS TABLE(teacher_person_id uuid,learner_person_id uuid,course_id uuid,course_version_id uuid)
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE o atlas.teaching_course_offerings%ROWTYPE;
 r atlas.teaching_course_institution_delivery_rights%ROWTYPE;
 l atlas.teaching_institution_participation_events_v1%ROWTYPE;
 teacher uuid;
BEGIN
 SELECT * INTO o FROM atlas.teaching_course_offerings WHERE id=p_offering FOR SHARE;
 IF NOT FOUND OR o.state<>'open' OR o.institution_delivery_right_id IS NULL THEN
  RAISE EXCEPTION 'Exact open institutional Offering required' USING ERRCODE='42501';
 END IF;
 r:=atlas.require_current_titus_delivery_right_v1(o.institution_delivery_right_id);
 IF (r.course_id,r.course_version_id,r.ledger_id) IS DISTINCT FROM (o.course_id,o.course_version_id,o.ledger_id) THEN
  RAISE EXCEPTION 'Offering and delivery right differ' USING ERRCODE='42501';
 END IF;
 teacher:=atlas.current_titus_offering_teacher_v1(o.id,p_teacher_offer);
 SELECT * INTO l FROM atlas.teaching_institution_participation_events_v1 e
 WHERE e.request_id=p_learner_offer AND e.offering_id=o.id AND e.action='offer'
 AND e.role='learner' AND e.teacher_offer_id=p_teacher_offer;
 IF teacher IS NULL OR l.request_id IS NULL OR l.person_id=teacher
 OR l.admission_id IS DISTINCT FROM atlas.current_titus_offering_admission_v1(o.id,l.person_id)
 OR NOT EXISTS (
  SELECT 1 FROM atlas.teaching_institution_participation_events_v1 e
  WHERE e.offer_id=l.request_id AND e.action='accept' AND e.actor_id=l.person_id
 )
 OR EXISTS (
  SELECT 1 FROM atlas.teaching_institution_participation_events_v1 e
  WHERE e.offer_id=l.request_id AND e.action IN ('withdraw','revoke')
 ) THEN
  RAISE EXCEPTION 'Current accepted teacher and named learner required' USING ERRCODE='42501';
 END IF;
 RETURN QUERY SELECT teacher,l.person_id,o.course_id,o.course_version_id;
END $$;
REVOKE ALL ON FUNCTION atlas.require_titus_offering_participation_v1(uuid,uuid,uuid)
 FROM PUBLIC,anon,authenticated,service_role;
