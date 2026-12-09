-- Held universal Atlas meeting-delivery contract. No provider or live meeting is created.
-- Compose after the institutional, schedule, and capacity candidates.
BEGIN;

CREATE TABLE atlas.teaching_meeting_carriers_v1 (
  meeting_carrier_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  schedule_binding_id uuid NOT NULL UNIQUE
    REFERENCES atlas.teaching_offering_class_occurrence_bindings(binding_id) ON DELETE RESTRICT,
  carrier_reference_sha256 text NOT NULL CHECK (carrier_reference_sha256 ~ '^[0-9a-f]{64}$'),
  carrier_state text NOT NULL CHECK (carrier_state IN ('ready','unavailable','revoked')),
  established_by_person_id uuid NOT NULL REFERENCES reality.entities(id) ON DELETE RESTRICT,
  responsibility_relation_id uuid NOT NULL REFERENCES reality.responsibility_relations(id) ON DELETE RESTRICT,
  request_id uuid NOT NULL UNIQUE,
  established_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
ALTER TABLE atlas.teaching_meeting_carriers_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON atlas.teaching_meeting_carriers_v1 FROM PUBLIC,anon,authenticated,service_role;

CREATE TABLE atlas.teaching_meeting_join_receipts_v1 (
  join_receipt_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  join_token uuid NOT NULL UNIQUE DEFAULT gen_random_uuid(),
  meeting_carrier_id uuid NOT NULL
    REFERENCES atlas.teaching_meeting_carriers_v1(meeting_carrier_id) ON DELETE RESTRICT,
  learner_person_id uuid NOT NULL REFERENCES reality.entities(id) ON DELETE RESTRICT,
  teacher_offer_id uuid NOT NULL,
  learner_offer_id uuid NOT NULL,
  request_id uuid NOT NULL UNIQUE,
  issued_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  expires_at timestamptz NOT NULL,
  CHECK (expires_at>issued_at AND expires_at<=issued_at+interval '5 minutes')
);
ALTER TABLE atlas.teaching_meeting_join_receipts_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON atlas.teaching_meeting_join_receipts_v1 FROM PUBLIC,anon,authenticated,service_role;

CREATE TABLE atlas.teaching_meeting_join_outcome_events_v1 (
  outcome_event_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  join_receipt_id uuid NOT NULL
    REFERENCES atlas.teaching_meeting_join_receipts_v1(join_receipt_id) ON DELETE RESTRICT,
  outcome text NOT NULL CHECK (outcome IN ('joined','denied','unavailable','revoked')),
  transport_receipt_sha256 text CHECK (transport_receipt_sha256 IS NULL OR transport_receipt_sha256 ~ '^[0-9a-f]{64}$'),
  request_id uuid NOT NULL UNIQUE,
  recorded_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
ALTER TABLE atlas.teaching_meeting_join_outcome_events_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON atlas.teaching_meeting_join_outcome_events_v1 FROM PUBLIC,anon,authenticated,service_role;

CREATE TABLE atlas.teaching_meeting_carrier_revocation_events_v1 (
  revocation_event_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  meeting_carrier_id uuid NOT NULL UNIQUE
    REFERENCES atlas.teaching_meeting_carriers_v1(meeting_carrier_id) ON DELETE RESTRICT,
  actor_person_id uuid NOT NULL REFERENCES reality.entities(id) ON DELETE RESTRICT,
  responsibility_relation_id uuid NOT NULL REFERENCES reality.responsibility_relations(id) ON DELETE RESTRICT,
  request_id uuid NOT NULL UNIQUE,
  revoked_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
ALTER TABLE atlas.teaching_meeting_carrier_revocation_events_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON atlas.teaching_meeting_carrier_revocation_events_v1 FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION atlas.reject_teaching_meeting_history_mutation_v1()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $meeting_history$
BEGIN
  RAISE EXCEPTION 'Meeting delivery history is append-only' USING ERRCODE='55000';
END
$meeting_history$;
REVOKE ALL ON FUNCTION atlas.reject_teaching_meeting_history_mutation_v1()
  FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER teaching_meeting_carriers_immutable
  BEFORE UPDATE OR DELETE ON atlas.teaching_meeting_carriers_v1
  FOR EACH ROW EXECUTE FUNCTION atlas.reject_teaching_meeting_history_mutation_v1();
CREATE TRIGGER teaching_meeting_carrier_revocations_immutable
  BEFORE UPDATE OR DELETE ON atlas.teaching_meeting_carrier_revocation_events_v1
  FOR EACH ROW EXECUTE FUNCTION atlas.reject_teaching_meeting_history_mutation_v1();
CREATE TRIGGER teaching_meeting_join_receipts_immutable
  BEFORE UPDATE OR DELETE ON atlas.teaching_meeting_join_receipts_v1
  FOR EACH ROW EXECUTE FUNCTION atlas.reject_teaching_meeting_history_mutation_v1();
CREATE TRIGGER teaching_meeting_join_outcomes_immutable
  BEFORE UPDATE OR DELETE ON atlas.teaching_meeting_join_outcome_events_v1
  FOR EACH ROW EXECUTE FUNCTION atlas.reject_teaching_meeting_history_mutation_v1();

CREATE FUNCTION public.shared_teaching_meeting_carrier_bind_self_api_v1(
 p_schedule_binding uuid,p_carrier_reference_sha256 text,p_request uuid
) RETURNS jsonb
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog AS $bind_meeting$
DECLARE
  schedule atlas.teaching_offering_class_occurrence_bindings%ROWTYPE;
  scope record;
  actor uuid;
  authority uuid;
  prior atlas.teaching_meeting_carriers_v1%ROWTYPE;
  carrier atlas.teaching_meeting_carriers_v1%ROWTYPE;
BEGIN
  IF p_schedule_binding IS NULL OR p_request IS NULL OR
     p_carrier_reference_sha256 IS NULL OR p_carrier_reference_sha256 !~ '^[0-9a-f]{64}$' THEN
    RAISE EXCEPTION 'Exact meeting carrier digest and schedule binding required' USING ERRCODE='22023';
  END IF;
  SELECT * INTO STRICT schedule FROM atlas.teaching_offering_class_occurrence_bindings
    WHERE binding_id=p_schedule_binding;
  IF schedule.delivery_kind<>'live_qa' THEN
    RAISE EXCEPTION 'Meeting carrier requires a live Q&A occurrence' USING ERRCODE='42501';
  END IF;
  SELECT * INTO STRICT scope FROM atlas.resolve_titus_delivery_ledger_v1(schedule.ledger_id);
  PERFORM atlas.require_current_titus_delivery_right_v1(
    (SELECT institution_delivery_right_id FROM atlas.teaching_course_offerings
     WHERE id=schedule.offering_id));
  actor:=atlas.current_person_for_private_course_v1();
  SELECT r.id INTO authority FROM reality.responsibility_relations r
    WHERE r.carrier_person_entity_id=actor
      AND r.responsibility_key='institutional_meeting_operations'
      AND r.relation_state='active'
      AND r.jurisdiction_kind='entity'
      AND r.jurisdiction_entity_id=scope.institution_entity_id
      AND r.scope->'ledgerIds' ? schedule.ledger_id::text
      AND r.permitted_operations @> ARRAY['meeting.bind']
    ORDER BY r.created_at DESC LIMIT 1;
  IF authority IS NULL THEN
    RAISE EXCEPTION 'Current institutional meeting responsibility required' USING ERRCODE='42501';
  END IF;
  SELECT * INTO prior FROM atlas.teaching_meeting_carriers_v1
    WHERE schedule_binding_id=p_schedule_binding OR request_id=p_request;
  IF FOUND THEN
    IF (prior.schedule_binding_id,prior.carrier_reference_sha256,
        prior.established_by_person_id,prior.responsibility_relation_id,prior.request_id)
       IS DISTINCT FROM (p_schedule_binding,p_carrier_reference_sha256,actor,authority,p_request) THEN
      RAISE EXCEPTION 'Meeting carrier bind request conflicts with prior receipt' USING ERRCODE='23505';
    END IF;
    RETURN jsonb_build_object('meetingCarrierId',prior.meeting_carrier_id,'alreadyExists',true);
  END IF;
  INSERT INTO atlas.teaching_meeting_carriers_v1(
    schedule_binding_id,carrier_reference_sha256,carrier_state,
    established_by_person_id,responsibility_relation_id,request_id
  ) VALUES(p_schedule_binding,p_carrier_reference_sha256,'ready',actor,authority,p_request)
  RETURNING * INTO carrier;
  RETURN jsonb_build_object('meetingCarrierId',carrier.meeting_carrier_id,'alreadyExists',false);
END
$bind_meeting$;
REVOKE ALL ON FUNCTION public.shared_teaching_meeting_carrier_bind_self_api_v1(uuid,text,uuid)
  FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.shared_teaching_meeting_carrier_bind_self_api_v1(uuid,text,uuid)
  TO authenticated;

CREATE FUNCTION public.shared_teaching_meeting_carrier_revoke_self_api_v1(
 p_meeting_carrier_id uuid,p_request uuid
) RETURNS jsonb
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog AS $revoke_meeting$
DECLARE
  carrier atlas.teaching_meeting_carriers_v1%ROWTYPE;
  schedule atlas.teaching_offering_class_occurrence_bindings%ROWTYPE;
  scope record;
  actor uuid;
  authority uuid;
  prior atlas.teaching_meeting_carrier_revocation_events_v1%ROWTYPE;
  event atlas.teaching_meeting_carrier_revocation_events_v1%ROWTYPE;
BEGIN
  IF p_meeting_carrier_id IS NULL OR p_request IS NULL THEN
    RAISE EXCEPTION 'Exact meeting carrier and revocation request required' USING ERRCODE='22023';
  END IF;
  SELECT * INTO STRICT carrier FROM atlas.teaching_meeting_carriers_v1
    WHERE meeting_carrier_id=p_meeting_carrier_id;
  SELECT * INTO STRICT schedule FROM atlas.teaching_offering_class_occurrence_bindings
    WHERE binding_id=carrier.schedule_binding_id;
  SELECT * INTO STRICT scope FROM atlas.resolve_titus_delivery_ledger_v1(schedule.ledger_id);
  actor:=atlas.current_person_for_private_course_v1();
  SELECT r.id INTO authority FROM reality.responsibility_relations r
    WHERE r.carrier_person_entity_id=actor
      AND r.responsibility_key='institutional_meeting_operations'
      AND r.relation_state='active' AND r.jurisdiction_kind='entity'
      AND r.jurisdiction_entity_id=scope.institution_entity_id
      AND r.scope->'ledgerIds' ? schedule.ledger_id::text
      AND r.permitted_operations @> ARRAY['meeting.revoke']
    ORDER BY r.created_at DESC LIMIT 1;
  IF authority IS NULL THEN
    RAISE EXCEPTION 'Current institutional meeting revocation responsibility required' USING ERRCODE='42501';
  END IF;
  SELECT * INTO prior FROM atlas.teaching_meeting_carrier_revocation_events_v1
    WHERE meeting_carrier_id=carrier.meeting_carrier_id OR request_id=p_request;
  IF FOUND THEN
    IF (prior.meeting_carrier_id,prior.actor_person_id,prior.responsibility_relation_id,prior.request_id)
       IS DISTINCT FROM (carrier.meeting_carrier_id,actor,authority,p_request) THEN
      RAISE EXCEPTION 'Meeting carrier revocation replay changed' USING ERRCODE='23505';
    END IF;
    RETURN jsonb_build_object('revocationEventId',prior.revocation_event_id,'alreadyExists',true);
  END IF;
  INSERT INTO atlas.teaching_meeting_carrier_revocation_events_v1(
    meeting_carrier_id,actor_person_id,responsibility_relation_id,request_id
  ) VALUES(carrier.meeting_carrier_id,actor,authority,p_request)
  RETURNING * INTO event;
  RETURN jsonb_build_object('revocationEventId',event.revocation_event_id,'alreadyExists',false);
END
$revoke_meeting$;
REVOKE ALL ON FUNCTION public.shared_teaching_meeting_carrier_revoke_self_api_v1(uuid,uuid)
  FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.shared_teaching_meeting_carrier_revoke_self_api_v1(uuid,uuid)
  TO authenticated;

CREATE FUNCTION public.shared_teaching_meeting_join_authorize_self_api_v1(
 p_schedule_binding uuid,p_teacher_offer uuid,p_learner_offer uuid,p_request uuid
) RETURNS jsonb
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog AS $authorize_join$
DECLARE
  schedule atlas.teaching_offering_class_occurrence_bindings%ROWTYPE;
  carrier atlas.teaching_meeting_carriers_v1%ROWTYPE;
  scope record;
  actor uuid;
  receipt atlas.teaching_meeting_join_receipts_v1%ROWTYPE;
  prior atlas.teaching_meeting_join_receipts_v1%ROWTYPE;
BEGIN
  SELECT * INTO STRICT schedule FROM atlas.teaching_offering_class_occurrence_bindings
    WHERE binding_id=p_schedule_binding;
  IF schedule.delivery_kind<>'live_qa' OR p_request IS NULL THEN
    RAISE EXCEPTION 'Exact live Q&A schedule and join request required' USING ERRCODE='22023';
  END IF;
  SELECT * INTO STRICT scope FROM atlas.require_titus_offering_admitted_participation_v1(
    schedule.offering_id,p_teacher_offer,p_learner_offer);
  actor:=atlas.current_person_for_private_course_v1();
  IF actor IS DISTINCT FROM scope.learner_person_id THEN
    RAISE EXCEPTION 'Exact admitted Offering learner required' USING ERRCODE='42501';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM ledger.occurrence_calendar_bindings cb
    WHERE cb.ledger_id=schedule.ledger_id AND cb.occurrence_id=schedule.occurrence_id
      AND cb.binding_state='active') THEN
    RAISE EXCEPTION 'Current active scheduled occurrence required' USING ERRCODE='42501';
  END IF;
  IF NOT EXISTS (
    SELECT 1
    FROM atlas.teaching_course_private_study_invitations i
    JOIN atlas.teaching_course_private_study_unit_decisions d
      ON d.invitation_id=i.invitation_id AND d.unit_id=schedule.unit_id
     AND d.course_version_id=schedule.course_version_id
     AND d.snapshot_id=schedule.snapshot_id AND d.decision='allow'
    CROSS JOIN LATERAL jsonb_array_elements(
      (SELECT s.curriculum_payload->'units'
       FROM atlas.teaching_course_version_curriculum_snapshots s
       WHERE s.snapshot_id=schedule.snapshot_id)
    ) u
    WHERE i.institution_learner_offer_id=p_learner_offer
      AND i.course_id=scope.course_id AND i.learner_person_entity_id=actor
      AND u->>'unitId'=schedule.unit_id::text
      AND u->>'revisionId'=schedule.unit_revision_id::text
  ) THEN
    RAISE EXCEPTION 'Exact current issued sealed Class revision required' USING ERRCODE='42501';
  END IF;
  SELECT * INTO STRICT carrier FROM atlas.teaching_meeting_carriers_v1 c
    WHERE c.schedule_binding_id=schedule.binding_id AND c.carrier_state='ready'
      AND NOT EXISTS (SELECT 1 FROM atlas.teaching_meeting_carrier_revocation_events_v1 r
        WHERE r.meeting_carrier_id=c.meeting_carrier_id);
  SELECT * INTO prior FROM atlas.teaching_meeting_join_receipts_v1
    WHERE learner_person_id=actor AND request_id=p_request;
  IF FOUND THEN
    IF (prior.meeting_carrier_id,prior.teacher_offer_id,prior.learner_offer_id)
       IS DISTINCT FROM (carrier.meeting_carrier_id,p_teacher_offer,p_learner_offer) THEN
      RAISE EXCEPTION 'Meeting join request changed on replay' USING ERRCODE='23505';
    END IF;
    IF prior.expires_at<=clock_timestamp() THEN
      RAISE EXCEPTION 'Meeting join authorization expired; use a new request' USING ERRCODE='42501';
    END IF;
    RETURN jsonb_build_object('joinToken',prior.join_token,'expiresAt',prior.expires_at,
      'meetingCarrierId',carrier.meeting_carrier_id,'permanentJoinUrl',NULL);
  END IF;
  INSERT INTO atlas.teaching_meeting_join_receipts_v1(
    meeting_carrier_id,learner_person_id,teacher_offer_id,learner_offer_id,request_id,expires_at
  ) VALUES(carrier.meeting_carrier_id,actor,p_teacher_offer,p_learner_offer,p_request,
    clock_timestamp()+interval '5 minutes')
  RETURNING * INTO receipt;
  RETURN jsonb_build_object('joinToken',receipt.join_token,'expiresAt',receipt.expires_at,
    'meetingCarrierId',carrier.meeting_carrier_id,'permanentJoinUrl',NULL);
END
$authorize_join$;
REVOKE ALL ON FUNCTION public.shared_teaching_meeting_join_authorize_self_api_v1(uuid,uuid,uuid,uuid)
  FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.shared_teaching_meeting_join_authorize_self_api_v1(uuid,uuid,uuid,uuid)
  TO authenticated;

CREATE FUNCTION public.shared_teaching_meeting_join_source_server_v1(
 p_join_token uuid,p_learner_person uuid
) RETURNS jsonb
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog AS $resolve_join$
DECLARE
  receipt atlas.teaching_meeting_join_receipts_v1%ROWTYPE;
  carrier atlas.teaching_meeting_carriers_v1%ROWTYPE;
  schedule atlas.teaching_offering_class_occurrence_bindings%ROWTYPE;
  scope record;
BEGIN
  SELECT * INTO STRICT receipt FROM atlas.teaching_meeting_join_receipts_v1
    WHERE join_token=p_join_token AND learner_person_id=p_learner_person
      AND expires_at>clock_timestamp();
  SELECT * INTO STRICT carrier FROM atlas.teaching_meeting_carriers_v1 c
    WHERE c.meeting_carrier_id=receipt.meeting_carrier_id AND c.carrier_state='ready'
      AND NOT EXISTS (SELECT 1 FROM atlas.teaching_meeting_carrier_revocation_events_v1 r
        WHERE r.meeting_carrier_id=c.meeting_carrier_id);
  SELECT * INTO STRICT schedule FROM atlas.teaching_offering_class_occurrence_bindings
    WHERE binding_id=carrier.schedule_binding_id;
  SELECT * INTO STRICT scope FROM atlas.require_titus_offering_admitted_participation_v1(
    schedule.offering_id,receipt.teacher_offer_id,receipt.learner_offer_id);
  IF scope.learner_person_id IS DISTINCT FROM receipt.learner_person_id OR
     NOT EXISTS (SELECT 1 FROM ledger.occurrence_calendar_bindings cb
       WHERE cb.ledger_id=schedule.ledger_id AND cb.occurrence_id=schedule.occurrence_id
         AND cb.binding_state='active') THEN
    RAISE EXCEPTION 'Current meeting participant entitlement required' USING ERRCODE='42501';
  END IF;
  RETURN jsonb_build_object('meetingCarrierId',carrier.meeting_carrier_id,
    'carrierReferenceSha256',carrier.carrier_reference_sha256,
    'occurrenceId',schedule.occurrence_id,'expiresAt',receipt.expires_at);
END
$resolve_join$;
REVOKE ALL ON FUNCTION public.shared_teaching_meeting_join_source_server_v1(uuid,uuid)
  FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.shared_teaching_meeting_join_source_server_v1(uuid,uuid)
  TO service_role;

CREATE FUNCTION public.shared_teaching_meeting_join_outcome_record_server_v1(
 p_join_token uuid,p_learner_person uuid,p_outcome text,p_transport_receipt_sha256 text,p_request uuid
) RETURNS jsonb
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog AS $record_join$
DECLARE
  receipt atlas.teaching_meeting_join_receipts_v1%ROWTYPE;
  event atlas.teaching_meeting_join_outcome_events_v1%ROWTYPE;
BEGIN
  IF p_outcome NOT IN ('joined','denied','unavailable','revoked') OR p_request IS NULL OR
     (p_transport_receipt_sha256 IS NOT NULL AND p_transport_receipt_sha256 !~ '^[0-9a-f]{64}$') THEN
    RAISE EXCEPTION 'Exact external transport outcome receipt required' USING ERRCODE='22023';
  END IF;
  SELECT * INTO STRICT receipt FROM atlas.teaching_meeting_join_receipts_v1
    WHERE join_token=p_join_token AND learner_person_id=p_learner_person;
  INSERT INTO atlas.teaching_meeting_join_outcome_events_v1(
    join_receipt_id,outcome,transport_receipt_sha256,request_id
  ) VALUES(receipt.join_receipt_id,p_outcome,p_transport_receipt_sha256,p_request)
  ON CONFLICT(request_id) DO NOTHING;
  SELECT * INTO STRICT event FROM atlas.teaching_meeting_join_outcome_events_v1
    WHERE request_id=p_request;
  IF (event.join_receipt_id,event.outcome,event.transport_receipt_sha256)
     IS DISTINCT FROM (receipt.join_receipt_id,p_outcome,p_transport_receipt_sha256) THEN
    RAISE EXCEPTION 'Meeting outcome replay changed' USING ERRCODE='23505';
  END IF;
  RETURN jsonb_build_object('outcomeEventId',event.outcome_event_id,'outcome',event.outcome);
END
$record_join$;
REVOKE ALL ON FUNCTION public.shared_teaching_meeting_join_outcome_record_server_v1(uuid,uuid,text,text,uuid)
  FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.shared_teaching_meeting_join_outcome_record_server_v1(uuid,uuid,text,text,uuid)
  TO service_role;

COMMIT;
