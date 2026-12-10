-- Held source candidate only. Apply after exact Titus foundation candidate
-- 4e0585e1db414365db3f4fd957548cb64acf2d9b in a disposable clone.
-- This is Offering learner capacity, not Person time or a scheduled Resource claim.
BEGIN;

ALTER TABLE atlas.teaching_course_offerings
  ADD COLUMN learner_capacity integer NULL,
  ADD CONSTRAINT teaching_course_offerings_learner_capacity_positive
    CHECK (learner_capacity IS NULL OR learner_capacity > 0);

CREATE TABLE atlas.teaching_course_offering_capacity_events_v1 (
  capacity_event_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  offering_id uuid NOT NULL REFERENCES atlas.teaching_course_offerings(id) ON DELETE RESTRICT,
  actor_person_id uuid NOT NULL REFERENCES reality.entities(id) ON DELETE RESTRICT,
  request_id uuid NOT NULL,
  prior_capacity integer NULL,
  new_capacity integer NOT NULL CHECK (new_capacity > 0),
  occupied_at_change integer NOT NULL CHECK (occupied_at_change >= 0),
  occurred_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  UNIQUE (offering_id,request_id)
);
ALTER TABLE atlas.teaching_course_offering_capacity_events_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON atlas.teaching_course_offering_capacity_events_v1 FROM PUBLIC,anon,authenticated,service_role;

CREATE TABLE atlas.teaching_course_offering_admission_events_v1 (
  admission_event_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  UNIQUE (admission_event_id,offering_id),
  offering_id uuid NOT NULL REFERENCES atlas.teaching_course_offerings(id) ON DELETE RESTRICT,
  learner_person_id uuid NOT NULL REFERENCES reality.entities(id) ON DELETE RESTRICT,
  learner_offer_id uuid NOT NULL REFERENCES atlas.teaching_institution_participation_events_v1(request_id) ON DELETE RESTRICT,
  teacher_offer_id uuid NOT NULL REFERENCES atlas.teaching_institution_participation_events_v1(request_id) ON DELETE RESTRICT,
  institutional_account_admission_id uuid NOT NULL REFERENCES titus.institution_account_admissions_v1(admission_id) ON DELETE RESTRICT,
  actor_person_id uuid NOT NULL REFERENCES reality.entities(id) ON DELETE RESTRICT,
  request_id uuid NOT NULL,
  occupied_before integer NOT NULL CHECK (occupied_before >= 0),
  capacity_at_admission integer NOT NULL CHECK (capacity_at_admission > 0),
  admitted_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  UNIQUE (offering_id,request_id),
  UNIQUE (offering_id,learner_offer_id),
  CHECK (occupied_before < capacity_at_admission)
);
ALTER TABLE atlas.teaching_course_offering_admission_events_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON atlas.teaching_course_offering_admission_events_v1 FROM PUBLIC,anon,authenticated,service_role;
CREATE INDEX teaching_course_offering_admission_events_person_idx
  ON atlas.teaching_course_offering_admission_events_v1(offering_id,learner_person_id);

CREATE TABLE atlas.teaching_course_offering_seat_release_events_v1 (
  seat_release_event_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  offering_id uuid NOT NULL,
  admission_event_id uuid NOT NULL,
  actor_person_id uuid NOT NULL REFERENCES reality.entities(id) ON DELETE RESTRICT,
  request_id uuid NOT NULL,
  released_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  UNIQUE (offering_id,request_id),
  UNIQUE (admission_event_id),
  FOREIGN KEY (admission_event_id,offering_id)
    REFERENCES atlas.teaching_course_offering_admission_events_v1(admission_event_id,offering_id)
    ON DELETE RESTRICT
);
ALTER TABLE atlas.teaching_course_offering_seat_release_events_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON atlas.teaching_course_offering_seat_release_events_v1 FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION atlas.reject_teaching_offering_capacity_history_mutation_v1()
RETURNS trigger LANGUAGE plpgsql SET search_path=pg_catalog AS $$
BEGIN
  RAISE EXCEPTION 'Offering capacity and admission history is append-only.'
    USING ERRCODE='55000';
END $$;
REVOKE ALL ON FUNCTION atlas.reject_teaching_offering_capacity_history_mutation_v1()
  FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER teaching_course_offering_capacity_events_append_only
  BEFORE UPDATE OR DELETE ON atlas.teaching_course_offering_capacity_events_v1
  FOR EACH ROW EXECUTE FUNCTION atlas.reject_teaching_offering_capacity_history_mutation_v1();
CREATE TRIGGER teaching_course_offering_admission_events_append_only
  BEFORE UPDATE OR DELETE ON atlas.teaching_course_offering_admission_events_v1
  FOR EACH ROW EXECUTE FUNCTION atlas.reject_teaching_offering_capacity_history_mutation_v1();
CREATE TRIGGER teaching_course_offering_seat_release_events_append_only
  BEFORE UPDATE OR DELETE ON atlas.teaching_course_offering_seat_release_events_v1
  FOR EACH ROW EXECUTE FUNCTION atlas.reject_teaching_offering_capacity_history_mutation_v1();

CREATE FUNCTION public.shared_teaching_institution_offering_capacity_set_self_api_v1(
  p_offering uuid,p_learner_capacity integer,p_request uuid
) RETURNS jsonb
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE
  o atlas.teaching_course_offerings%ROWTYPE;
  prior_event atlas.teaching_course_offering_capacity_events_v1%ROWTYPE;
  actor uuid;
  occupied integer;
BEGIN
  IF p_offering IS NULL OR p_request IS NULL OR p_learner_capacity IS NULL OR p_learner_capacity<1 THEN
    RAISE EXCEPTION 'Exact positive Offering learner capacity and request are required.'
      USING ERRCODE='22023';
  END IF;

  SELECT * INTO o FROM atlas.teaching_course_offerings WHERE id=p_offering FOR UPDATE;
  IF NOT FOUND OR o.institution_delivery_right_id IS NULL OR o.state='retired' THEN
    RAISE EXCEPTION 'Current institutional Offering required.' USING ERRCODE='42501';
  END IF;
  PERFORM 1 FROM atlas.require_titus_delivery_ledger_self_v1(o.ledger_id);
  PERFORM atlas.require_current_titus_delivery_right_v1(o.institution_delivery_right_id);
  actor:=atlas.current_person_for_private_course_v1();

  SELECT * INTO prior_event
    FROM atlas.teaching_course_offering_capacity_events_v1
    WHERE offering_id=o.id AND request_id=p_request;
  IF FOUND THEN
    IF (prior_event.actor_person_id,prior_event.new_capacity)
       IS DISTINCT FROM (actor,p_learner_capacity) THEN
      RAISE EXCEPTION 'Capacity request changed on replay.' USING ERRCODE='23505';
    END IF;
    RETURN jsonb_build_object(
      'contractVersion','shared_teaching_institution_offering_capacity_v1',
      'offeringId',o.id,'capacityEventId',prior_event.capacity_event_id,
      'learnerCapacity',prior_event.new_capacity,'occupiedLearners',prior_event.occupied_at_change,
      'alreadyExists',true);
  END IF;

  SELECT count(*)::integer INTO occupied
    FROM atlas.teaching_course_offering_admission_events_v1 a
    WHERE a.offering_id=o.id
      AND NOT EXISTS (
        SELECT 1 FROM atlas.teaching_course_offering_seat_release_events_v1 r
        WHERE r.admission_event_id=a.admission_event_id
      );
  IF p_learner_capacity<occupied THEN
    RAISE EXCEPTION 'Capacity cannot be reduced below occupied places.'
      USING ERRCODE='23514';
  END IF;

  UPDATE atlas.teaching_course_offerings
    SET learner_capacity=p_learner_capacity
    WHERE id=o.id;
  INSERT INTO atlas.teaching_course_offering_capacity_events_v1(
    offering_id,actor_person_id,request_id,prior_capacity,new_capacity,occupied_at_change)
  VALUES(o.id,actor,p_request,o.learner_capacity,p_learner_capacity,occupied)
  RETURNING * INTO prior_event;

  RETURN jsonb_build_object(
    'contractVersion','shared_teaching_institution_offering_capacity_v1',
    'offeringId',o.id,'capacityEventId',prior_event.capacity_event_id,
    'learnerCapacity',prior_event.new_capacity,'occupiedLearners',occupied,
    'alreadyExists',false);
END $$;

CREATE FUNCTION public.shared_teaching_institution_offering_capacity_read_self_api_v1(
  p_offering uuid
) RETURNS jsonb
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE o atlas.teaching_course_offerings%ROWTYPE; occupied integer;
BEGIN
  SELECT * INTO o FROM atlas.teaching_course_offerings WHERE id=p_offering FOR SHARE;
  IF NOT FOUND OR o.institution_delivery_right_id IS NULL THEN
    RAISE EXCEPTION 'Current institutional Offering required.' USING ERRCODE='42501';
  END IF;
  PERFORM 1 FROM atlas.require_titus_delivery_ledger_self_v1(o.ledger_id);
  PERFORM atlas.require_current_titus_delivery_right_v1(o.institution_delivery_right_id);
  SELECT count(*)::integer INTO occupied
    FROM atlas.teaching_course_offering_admission_events_v1 a
    WHERE a.offering_id=o.id
      AND NOT EXISTS (
        SELECT 1 FROM atlas.teaching_course_offering_seat_release_events_v1 r
        WHERE r.admission_event_id=a.admission_event_id
      );
  RETURN jsonb_build_object(
    'contractVersion','shared_teaching_institution_offering_capacity_v1',
    'offeringId',o.id,'learnerCapacity',o.learner_capacity,
    'occupiedLearners',occupied,
    'remainingPlaces',CASE WHEN o.learner_capacity IS NULL THEN NULL ELSE o.learner_capacity-occupied END,
    'occupancyStatus','known');
END $$;

CREATE FUNCTION public.shared_teaching_institution_participant_admit_self_api_v1(
  p_offering uuid,p_teacher_offer uuid,p_learner_offer uuid,p_request uuid
) RETURNS jsonb
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE
  o atlas.teaching_course_offerings%ROWTYPE;
  prior_event atlas.teaching_course_offering_admission_events_v1%ROWTYPE;
  scope record;
  learner_offer atlas.teaching_institution_participation_events_v1%ROWTYPE;
  actor uuid;
  occupied integer;
  account_admission uuid;
BEGIN
  IF p_offering IS NULL OR p_teacher_offer IS NULL OR p_learner_offer IS NULL OR p_request IS NULL THEN
    RAISE EXCEPTION 'Exact Offering, appointed teacher, consented learner, and request required.'
      USING ERRCODE='22023';
  END IF;

  -- This lock serializes admission and capacity changes for this Offering.
  SELECT * INTO o FROM atlas.teaching_course_offerings WHERE id=p_offering FOR UPDATE;
  IF NOT FOUND OR o.state<>'open' OR o.institution_delivery_right_id IS NULL THEN
    RAISE EXCEPTION 'Exact open institutional Offering required.' USING ERRCODE='42501';
  END IF;
  PERFORM 1 FROM atlas.require_titus_delivery_ledger_self_v1(o.ledger_id);
  PERFORM atlas.require_current_titus_delivery_right_v1(o.institution_delivery_right_id);
  actor:=atlas.current_person_for_private_course_v1();

  SELECT * INTO STRICT scope
    FROM atlas.require_titus_offering_participation_v1(p_offering,p_teacher_offer,p_learner_offer);
  SELECT * INTO STRICT learner_offer
    FROM atlas.teaching_institution_participation_events_v1
    WHERE request_id=p_learner_offer AND offering_id=p_offering
      AND role='learner' AND action='offer' AND teacher_offer_id=p_teacher_offer;
  account_admission:=atlas.current_titus_offering_admission_v1(p_offering,scope.learner_person_id);
  IF account_admission IS NULL OR learner_offer.admission_id IS DISTINCT FROM account_admission THEN
    RAISE EXCEPTION 'Current institutional account admission required.' USING ERRCODE='42501';
  END IF;

  SELECT * INTO prior_event
    FROM atlas.teaching_course_offering_admission_events_v1
    WHERE offering_id=o.id AND request_id=p_request;
  IF FOUND THEN
    IF (prior_event.actor_person_id,prior_event.learner_person_id,prior_event.learner_offer_id,
        prior_event.teacher_offer_id,prior_event.institutional_account_admission_id)
       IS DISTINCT FROM (actor,scope.learner_person_id,p_learner_offer,p_teacher_offer,account_admission) THEN
      RAISE EXCEPTION 'Admission request changed on replay.' USING ERRCODE='23505';
    END IF;
    RETURN jsonb_build_object(
      'contractVersion','shared_teaching_institution_participant_admission_v1',
      'offeringId',o.id,'admissionEventId',prior_event.admission_event_id,
      'learnerPersonId',prior_event.learner_person_id,'learnerCapacity',prior_event.capacity_at_admission,
      'occupiedLearners',prior_event.occupied_before+1,'alreadyExists',true);
  END IF;

  -- One Person cannot occupy two places in this Offering at once, even when
  -- the earlier consent relationship has since ended. The Offering lock
  -- serializes this test with admission, capacity changes, and release.
  IF EXISTS (
    SELECT 1 FROM atlas.teaching_course_offering_admission_events_v1 a
    WHERE a.offering_id=o.id AND a.learner_person_id=scope.learner_person_id
      AND NOT EXISTS (
        SELECT 1 FROM atlas.teaching_course_offering_seat_release_events_v1 r
        WHERE r.admission_event_id=a.admission_event_id
      )
  ) THEN
    RAISE EXCEPTION 'Learner Person already occupies an unreleased place in this Offering.'
      USING ERRCODE='23505';
  END IF;

  IF o.learner_capacity IS NULL THEN
    RAISE EXCEPTION 'Offering learner capacity must be configured before admission.'
      USING ERRCODE='23514';
  END IF;
  SELECT count(*)::integer INTO occupied
    FROM atlas.teaching_course_offering_admission_events_v1 a
    WHERE a.offering_id=o.id
      AND NOT EXISTS (
        SELECT 1 FROM atlas.teaching_course_offering_seat_release_events_v1 r
        WHERE r.admission_event_id=a.admission_event_id
      );
  IF occupied>=o.learner_capacity THEN
    RAISE EXCEPTION 'Offering learner capacity is full.'
      USING ERRCODE='23514';
  END IF;

  INSERT INTO atlas.teaching_course_offering_admission_events_v1(
    offering_id,learner_person_id,learner_offer_id,teacher_offer_id,
    institutional_account_admission_id,actor_person_id,request_id,
    occupied_before,capacity_at_admission)
  VALUES(o.id,scope.learner_person_id,p_learner_offer,p_teacher_offer,
    account_admission,actor,p_request,occupied,o.learner_capacity)
  RETURNING * INTO prior_event;

  RETURN jsonb_build_object(
    'contractVersion','shared_teaching_institution_participant_admission_v1',
    'offeringId',o.id,'admissionEventId',prior_event.admission_event_id,
    'learnerPersonId',prior_event.learner_person_id,'learnerCapacity',prior_event.capacity_at_admission,
    'occupiedLearners',occupied+1,'alreadyExists',false);
END $$;

CREATE FUNCTION public.shared_teaching_institution_participant_release_seat_self_api_v1(
  p_offering uuid,p_admission_event uuid,p_request uuid
) RETURNS jsonb
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog AS $seat_release$
DECLARE
  o atlas.teaching_course_offerings%ROWTYPE;
  prior_release atlas.teaching_course_offering_seat_release_events_v1%ROWTYPE;
  admission atlas.teaching_course_offering_admission_events_v1%ROWTYPE;
  actor uuid;
  occupied integer;
BEGIN
  IF p_offering IS NULL OR p_admission_event IS NULL OR p_request IS NULL THEN
    RAISE EXCEPTION 'Exact Offering, historical admission, and release request are required.'
      USING ERRCODE='22023';
  END IF;

  SELECT * INTO o FROM atlas.teaching_course_offerings WHERE id=p_offering FOR UPDATE;
  IF NOT FOUND OR o.institution_delivery_right_id IS NULL OR o.state='retired' THEN
    RAISE EXCEPTION 'Current institutional Offering required.' USING ERRCODE='42501';
  END IF;
  PERFORM 1 FROM atlas.require_titus_delivery_ledger_self_v1(o.ledger_id);
  PERFORM atlas.require_current_titus_delivery_right_v1(o.institution_delivery_right_id);
  actor:=atlas.current_person_for_private_course_v1();

  SELECT * INTO prior_release FROM atlas.teaching_course_offering_seat_release_events_v1
    WHERE offering_id=o.id AND request_id=p_request;
  IF FOUND THEN
    IF (prior_release.actor_person_id,prior_release.admission_event_id)
       IS DISTINCT FROM (actor,p_admission_event) THEN
      RAISE EXCEPTION 'Seat release request changed on replay.' USING ERRCODE='23505';
    END IF;
    SELECT count(*)::integer INTO occupied FROM atlas.teaching_course_offering_admission_events_v1 a
      WHERE a.offering_id=o.id AND NOT EXISTS (
        SELECT 1 FROM atlas.teaching_course_offering_seat_release_events_v1 r
        WHERE r.admission_event_id=a.admission_event_id
      );
    RETURN jsonb_build_object('contractVersion','shared_teaching_institution_offering_seat_release_v1',
      'offeringId',o.id,'seatReleaseEventId',prior_release.seat_release_event_id,
      'admissionEventId',prior_release.admission_event_id,'occupiedLearners',occupied,'alreadyExists',true);
  END IF;

  SELECT * INTO admission FROM atlas.teaching_course_offering_admission_events_v1
    WHERE offering_id=o.id AND admission_event_id=p_admission_event;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Historical admission must belong to the exact Offering.' USING ERRCODE='42501';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM atlas.teaching_institution_participation_events_v1 ended
    WHERE ended.offer_id=admission.learner_offer_id AND ended.action='withdraw') THEN
    RAISE EXCEPTION 'Seat release requires the exact admitted learner withdrawal.' USING ERRCODE='42501';
  END IF;
  IF EXISTS (SELECT 1 FROM atlas.teaching_course_offering_seat_release_events_v1 r
    WHERE r.admission_event_id=admission.admission_event_id) THEN
    RAISE EXCEPTION 'Historical admission already has an explicit seat release.' USING ERRCODE='23505';
  END IF;

  INSERT INTO atlas.teaching_course_offering_seat_release_events_v1(
    offering_id,admission_event_id,actor_person_id,request_id)
  VALUES(o.id,admission.admission_event_id,actor,p_request)
  RETURNING * INTO prior_release;

  SELECT count(*)::integer INTO occupied FROM atlas.teaching_course_offering_admission_events_v1 a
    WHERE a.offering_id=o.id AND NOT EXISTS (
      SELECT 1 FROM atlas.teaching_course_offering_seat_release_events_v1 r
      WHERE r.admission_event_id=a.admission_event_id
    );
  RETURN jsonb_build_object('contractVersion','shared_teaching_institution_offering_seat_release_v1',
    'offeringId',o.id,'seatReleaseEventId',prior_release.seat_release_event_id,
    'admissionEventId',prior_release.admission_event_id,'occupiedLearners',occupied,'alreadyExists',false);
END $seat_release$;

REVOKE ALL ON FUNCTION public.shared_teaching_institution_offering_capacity_set_self_api_v1(uuid,integer,uuid),
  public.shared_teaching_institution_offering_capacity_read_self_api_v1(uuid),
  public.shared_teaching_institution_participant_admit_self_api_v1(uuid,uuid,uuid,uuid),
  public.shared_teaching_institution_participant_release_seat_self_api_v1(uuid,uuid,uuid)
  FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.shared_teaching_institution_offering_capacity_set_self_api_v1(uuid,integer,uuid),
  public.shared_teaching_institution_offering_capacity_read_self_api_v1(uuid),
  public.shared_teaching_institution_participant_admit_self_api_v1(uuid,uuid,uuid,uuid),
  public.shared_teaching_institution_participant_release_seat_self_api_v1(uuid,uuid,uuid)
  TO authenticated;


-- Every institutional material operation is downstream of a current, exact
-- Offering admission receipt. The admission API above deliberately uses the
-- consent/appointment guard directly to create that first receipt.
CREATE FUNCTION atlas.require_titus_offering_admitted_participation_v1(
 p_offering uuid,p_teacher_offer uuid,p_learner_offer uuid)
RETURNS TABLE(teacher_person_id uuid,learner_person_id uuid,course_id uuid,course_version_id uuid)
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE scope record; account_admission uuid;
BEGIN
 SELECT * INTO STRICT scope
 FROM atlas.require_titus_offering_participation_v1(p_offering,p_teacher_offer,p_learner_offer);
 account_admission:=atlas.current_titus_offering_admission_v1(p_offering,scope.learner_person_id);
 IF account_admission IS NULL OR NOT EXISTS(
   SELECT 1 FROM atlas.teaching_course_offering_admission_events_v1 a
   WHERE a.offering_id=p_offering
     AND a.learner_offer_id=p_learner_offer
     AND a.teacher_offer_id=p_teacher_offer
     AND a.learner_person_id=scope.learner_person_id
     AND a.institutional_account_admission_id=account_admission
     AND NOT EXISTS (
       SELECT 1 FROM atlas.teaching_course_offering_seat_release_events_v1 r
       WHERE r.admission_event_id=a.admission_event_id
     )
 ) THEN
   RAISE EXCEPTION 'Current capacity-governed Offering admission required for institutional teaching material.'
     USING ERRCODE='42501';
 END IF;
 RETURN QUERY SELECT scope.teacher_person_id,scope.learner_person_id,
                     scope.course_id,scope.course_version_id;
END $$;
REVOKE ALL ON FUNCTION atlas.require_titus_offering_admitted_participation_v1(uuid,uuid,uuid)
 FROM PUBLIC,anon,authenticated,service_role;

CREATE OR REPLACE FUNCTION public.shared_teaching_scheduled_class_discovery_self_api_v1(
 p_offering_id uuid,
 p_teacher_offer_id uuid,
 p_learner_offer_id uuid
) RETURNS jsonb
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog AS $capacity_schedule$
DECLARE
 actor uuid;
 scope record;
 sessions jsonb;
BEGIN
 actor:=atlas.current_person_for_private_course_v1();
 SELECT * INTO STRICT scope FROM atlas.require_titus_offering_admitted_participation_v1(
  p_offering_id,p_teacher_offer_id,p_learner_offer_id);
 IF actor IS DISTINCT FROM scope.learner_person_id THEN
  RAISE EXCEPTION 'Exact admitted Offering learner required' USING ERRCODE='42501';
 END IF;

 SELECT coalesce(jsonb_agg(jsonb_build_object(
  'sessionNumber',b.session_number,'deliveryKind',b.delivery_kind,
  'offeringId',b.offering_id,'offeringLedgerId',b.atlas_ledger_id,
  'ledgerId',b.ledger_id,'unitId',b.unit_id,
  'unitRevisionId',b.unit_revision_id,'snapshotId',b.snapshot_id,
  'occurrenceId',o.id,'startsAt',o.start_at,'endsAt',o.end_at,
  'invitationId',i.invitation_id,'readOperation','shared_teaching_private_study_sealed_unit_read_self_api_v1'
 ) ORDER BY o.start_at,b.session_number),'[]'::jsonb)
 INTO sessions
 FROM atlas.teaching_offering_class_occurrence_bindings b
 JOIN local_intel.occurrences o ON o.id=b.occurrence_id
 JOIN atlas.teaching_course_private_study_invitations i
   ON i.institution_learner_offer_id=p_learner_offer_id
  AND i.course_id=scope.course_id AND i.learner_person_entity_id=scope.learner_person_id
 JOIN ledger.occurrence_calendar_bindings cb
   ON cb.ledger_id=b.ledger_id AND cb.occurrence_id=b.occurrence_id
  AND cb.binding_state='active'
 JOIN LATERAL (
   SELECT current_decision.*
   FROM atlas.teaching_course_private_study_unit_decisions current_decision
   WHERE current_decision.invitation_id=i.invitation_id
     AND current_decision.unit_id=b.unit_id
   ORDER BY current_decision.event_seq DESC
   LIMIT 1
 ) d ON d.decision='allow'
    AND d.course_version_id=b.course_version_id
    AND d.snapshot_id=b.snapshot_id
 WHERE b.offering_id=p_offering_id AND b.course_version_id=scope.course_version_id;

 RETURN jsonb_build_object(
  'contractVersion','shared_teaching_scheduled_class_discovery_v1',
  'offeringId',p_offering_id,'sessions',sessions,
  'classTextReturned',false,
  'classAuthority','exact issued sealed Class',
  'mediaDeliveryState','unavailable',
  'recordingCarrier',NULL,
  'liveDeliveryCarrier',NULL
 );
END
$capacity_schedule$;
REVOKE ALL ON FUNCTION public.shared_teaching_scheduled_class_discovery_self_api_v1(uuid,uuid,uuid)
 FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.shared_teaching_scheduled_class_discovery_self_api_v1(uuid,uuid,uuid)
 TO authenticated;

CREATE OR REPLACE FUNCTION atlas.require_institution_study_invitation_v1(
 i atlas.teaching_course_private_study_invitations)
RETURNS void LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE e atlas.teaching_institution_participation_events_v1%ROWTYPE; scope record;
BEGIN
 SELECT * INTO e FROM atlas.teaching_institution_participation_events_v1
 WHERE request_id=i.institution_learner_offer_id AND action='offer' AND role='learner';
 IF e.request_id IS NULL THEN
  RAISE EXCEPTION 'Institutional study scope required' USING ERRCODE='42501';
 END IF;
 SELECT * INTO STRICT scope FROM atlas.require_titus_offering_admitted_participation_v1(e.offering_id,e.teacher_offer_id,e.request_id);
 IF (scope.teacher_person_id,scope.learner_person_id,scope.course_id)
 IS DISTINCT FROM (i.invited_by_person_entity_id,i.learner_person_entity_id,i.course_id) THEN
  RAISE EXCEPTION 'Institutional study scope changed' USING ERRCODE='42501';
 END IF;
END $$;
CREATE OR REPLACE FUNCTION public.shared_teaching_institution_unit_issue_self_api_v1(
 p_offering uuid,p_teacher_offer uuid,p_learner_offer uuid,p_unit uuid,p_request uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE scope record; actor uuid; snap uuid; invitation atlas.teaching_course_private_study_invitations%ROWTYPE;
 existing atlas.teaching_course_private_study_unit_decisions%ROWTYPE;
BEGIN
 IF p_unit IS NULL OR p_request IS NULL THEN
  RAISE EXCEPTION 'Exact Unit and request required' USING ERRCODE='22023';
 END IF;
 actor:=atlas.current_person_for_private_course_v1();
 SELECT * INTO STRICT scope FROM atlas.require_titus_offering_admitted_participation_v1(
  p_offering,p_teacher_offer,p_learner_offer);
 IF actor IS DISTINCT FROM scope.teacher_person_id THEN
  RAISE EXCEPTION 'Exact appointed teacher required' USING ERRCODE='42501';
 END IF;

 SELECT s.snapshot_id INTO snap FROM atlas.teaching_course_version_curriculum_snapshots s
 WHERE s.course_id=scope.course_id AND s.course_version_id=scope.course_version_id
 AND EXISTS(SELECT 1 FROM jsonb_array_elements(s.curriculum_payload->'units') u
  WHERE u->>'unitId'=p_unit::text AND u->>'revisionId' IS NOT NULL AND u->>'text' IS NOT NULL);
 IF snap IS NULL THEN
  RAISE EXCEPTION 'Exact sealed Unit required' USING ERRCODE='42501';
 END IF;

 INSERT INTO atlas.teaching_course_private_study_invitations(
  course_id,learner_person_entity_id,invited_by_person_entity_id,request_id,institution_learner_offer_id)
 VALUES(scope.course_id,scope.learner_person_id,actor,p_learner_offer,p_learner_offer)
 ON CONFLICT(institution_learner_offer_id) DO NOTHING;
 SELECT * INTO STRICT invitation FROM atlas.teaching_course_private_study_invitations
 WHERE institution_learner_offer_id=p_learner_offer;
 IF (invitation.course_id,invitation.learner_person_entity_id,invitation.invited_by_person_entity_id)
    IS DISTINCT FROM (scope.course_id,scope.learner_person_id,actor) THEN
  RAISE EXCEPTION 'Institutional invitation scope changed' USING ERRCODE='42501';
 END IF;

 INSERT INTO atlas.teaching_course_private_study_unit_decisions(
  invitation_id,unit_id,request_id,decision,course_version_id,snapshot_id,decided_by_person_entity_id)
 VALUES(invitation.invitation_id,p_unit,p_request,'allow',scope.course_version_id,snap,actor)
 ON CONFLICT(decided_by_person_entity_id,request_id) DO NOTHING;
 SELECT * INTO STRICT existing FROM atlas.teaching_course_private_study_unit_decisions
 WHERE decided_by_person_entity_id=actor AND request_id=p_request;
 IF (existing.invitation_id,existing.unit_id,existing.decision,existing.snapshot_id)
 IS DISTINCT FROM (invitation.invitation_id,p_unit,'allow',snap) THEN
  RAISE EXCEPTION 'Changed institutional Unit issue replay' USING ERRCODE='23505';
 END IF;
 RETURN jsonb_build_object('invitationId',invitation.invitation_id,'unitId',p_unit,
  'courseVersionId',scope.course_version_id,'snapshotId',snap,'eventSequence',existing.event_seq);
END $$;

COMMIT;
