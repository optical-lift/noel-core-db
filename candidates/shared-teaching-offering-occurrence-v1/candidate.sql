-- Shared Offering/Class/schedule relation. Candidate only; it does not create
-- occurrences or issue teaching material. Administrators use the existing
-- signed recurrence and calendar operations first; learner reads return only
-- exact already-issued Classes for the accepted Offering.
BEGIN;

CREATE TABLE atlas.teaching_offering_class_occurrence_bindings (
  binding_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  atlas_ledger_id uuid NOT NULL,
  ledger_id uuid NOT NULL,
  offering_id uuid NOT NULL,
  course_id uuid NOT NULL,
  course_version_id uuid NOT NULL,
  snapshot_id uuid NOT NULL
    REFERENCES atlas.teaching_course_version_curriculum_snapshots(snapshot_id) ON DELETE RESTRICT,
  unit_id uuid NOT NULL,
  unit_revision_id uuid NOT NULL,
  occurrence_id uuid NOT NULL
    REFERENCES local_intel.occurrences(id) ON DELETE RESTRICT,
  session_number integer NOT NULL CHECK (session_number BETWEEN 1 AND 100),
  delivery_kind text NOT NULL CHECK (delivery_kind IN ('recorded_lecture','live_qa')),
  request_id uuid NOT NULL,
  established_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  FOREIGN KEY (atlas_ledger_id, offering_id)
    REFERENCES atlas.teaching_course_offerings(ledger_id, id) ON DELETE RESTRICT,
  FOREIGN KEY (ledger_id, occurrence_id)
    REFERENCES ledger.occurrence_calendar_bindings(ledger_id, occurrence_id) ON DELETE RESTRICT,
  FOREIGN KEY (course_id, course_version_id)
    REFERENCES atlas.teaching_course_versions(course_id, id) ON DELETE RESTRICT,
  UNIQUE (ledger_id, request_id),
  UNIQUE (offering_id, session_number),
  UNIQUE (offering_id, occurrence_id)
);

CREATE INDEX teaching_offering_class_occurrence_window_idx
 ON atlas.teaching_offering_class_occurrence_bindings(offering_id, occurrence_id);

ALTER TABLE atlas.teaching_offering_class_occurrence_bindings ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON atlas.teaching_offering_class_occurrence_bindings
 FROM PUBLIC, anon, authenticated, service_role;

CREATE FUNCTION public.shared_teaching_offering_class_occurrence_bind_self_api_v1(
 p_ledger_id uuid,
 p_offering_id uuid,
 p_session_number integer,
 p_delivery_kind text,
 p_unit_id uuid,
 p_unit_revision_id uuid,
 p_snapshot_id uuid,
 p_occurrence_id uuid,
 p_request_id uuid
) RETURNS jsonb
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog AS $bind$
DECLARE
 o atlas.teaching_course_offerings%ROWTYPE;
 revision jsonb;
 relation_id uuid;
 delivery_scope record;
 prior atlas.teaching_offering_class_occurrence_bindings%ROWTYPE;
BEGIN
 IF p_request_id IS NULL OR p_session_number NOT BETWEEN 1 AND 100
    OR p_delivery_kind NOT IN ('recorded_lecture','live_qa')
    OR p_unit_id IS NULL OR p_unit_revision_id IS NULL
    OR p_snapshot_id IS NULL OR p_occurrence_id IS NULL THEN
  RAISE EXCEPTION 'Exact scheduled Class request required' USING ERRCODE='22023';
 END IF;

 SELECT * INTO STRICT o FROM atlas.teaching_course_offerings
  WHERE id=p_offering_id FOR SHARE;
 SELECT * INTO STRICT delivery_scope
  FROM atlas.resolve_titus_delivery_ledger_v1(o.ledger_id);
 IF delivery_scope.canonical_ledger_id IS DISTINCT FROM p_ledger_id THEN
  RAISE EXCEPTION 'Exact canonical Ledger mapping required' USING ERRCODE='42501';
 END IF;
 relation_id:=atlas.require_ledger_schedule_responsibility_v1(p_ledger_id,'calendar.write');
 IF o.state NOT IN ('draft','open') OR o.institution_delivery_right_id IS NULL THEN
  RAISE EXCEPTION 'Current institutional Offering required' USING ERRCODE='42501';
 END IF;
 PERFORM atlas.require_current_titus_delivery_right_v1(o.institution_delivery_right_id);

 IF NOT EXISTS (
   SELECT 1 FROM ledger.occurrence_calendar_bindings b
   WHERE b.ledger_id=p_ledger_id AND b.occurrence_id=p_occurrence_id
     AND b.binding_state='active'
 ) THEN
  RAISE EXCEPTION 'Use the signed Ledger calendar binding before teaching delivery' USING ERRCODE='42501';
 END IF;

 SELECT u INTO revision
 FROM atlas.teaching_course_version_curriculum_snapshots s
 CROSS JOIN LATERAL jsonb_array_elements(s.curriculum_payload->'units') u
 WHERE s.snapshot_id=p_snapshot_id AND s.course_id=o.course_id
   AND s.course_version_id=o.course_version_id
   AND u->>'unitId'=p_unit_id::text
   AND u->>'revisionId'=p_unit_revision_id::text
   AND u->>'text' IS NOT NULL;
 IF revision IS NULL THEN
  RAISE EXCEPTION 'Exact sealed Class revision required' USING ERRCODE='42501';
 END IF;

 INSERT INTO atlas.teaching_offering_class_occurrence_bindings(
  atlas_ledger_id,ledger_id,offering_id,course_id,course_version_id,snapshot_id,
  unit_id,unit_revision_id,occurrence_id,session_number,delivery_kind,request_id
 ) VALUES (
  o.ledger_id,p_ledger_id,o.id,o.course_id,o.course_version_id,p_snapshot_id,
  p_unit_id,p_unit_revision_id,p_occurrence_id,p_session_number,p_delivery_kind,p_request_id
 ) ON CONFLICT DO NOTHING;

 SELECT * INTO STRICT prior FROM atlas.teaching_offering_class_occurrence_bindings
 WHERE (ledger_id=p_ledger_id AND request_id=p_request_id)
    OR (offering_id=p_offering_id AND session_number=p_session_number)
    OR (offering_id=p_offering_id AND occurrence_id=p_occurrence_id)
 ORDER BY established_at LIMIT 1;
 IF (prior.atlas_ledger_id,prior.ledger_id,prior.offering_id,prior.course_id,prior.course_version_id,
     prior.snapshot_id,prior.unit_id,prior.unit_revision_id,prior.occurrence_id,
     prior.session_number,prior.delivery_kind,prior.request_id)
 IS DISTINCT FROM
    (o.ledger_id,p_ledger_id,o.id,o.course_id,o.course_version_id,p_snapshot_id,p_unit_id,
     p_unit_revision_id,p_occurrence_id,p_session_number,p_delivery_kind,p_request_id) THEN
  RAISE EXCEPTION 'Scheduled Class replay conflicts with an existing binding' USING ERRCODE='23505';
 END IF;

 RETURN jsonb_build_object(
  'contractVersion','shared_teaching_offering_class_occurrence_v1',
  'state','ready','offeringId',o.id,'offeringLedgerId',prior.atlas_ledger_id,
  'ledgerId',prior.ledger_id,'sessionNumber',prior.session_number,
  'deliveryKind',prior.delivery_kind,'unitId',prior.unit_id,
  'unitRevisionId',prior.unit_revision_id,'snapshotId',prior.snapshot_id,
  'occurrenceId',prior.occurrence_id,'bindingId',prior.binding_id,
  'responsibilityRelationId',relation_id
 );
END
$bind$;

CREATE FUNCTION public.shared_teaching_scheduled_class_discovery_self_api_v1(
 p_offering_id uuid,
 p_teacher_offer_id uuid,
 p_learner_offer_id uuid
) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog AS $read$
DECLARE
 actor uuid;
 scope record;
 sessions jsonb;
BEGIN
 actor:=atlas.current_person_for_private_course_v1();
 SELECT * INTO STRICT scope FROM atlas.require_titus_offering_participation_v1(
  p_offering_id,p_teacher_offer_id,p_learner_offer_id);
 IF actor IS DISTINCT FROM scope.learner_person_id THEN
  RAISE EXCEPTION 'Exact accepted Offering learner required' USING ERRCODE='42501';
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
 JOIN atlas.teaching_course_private_study_unit_decisions d
   ON d.invitation_id=i.invitation_id AND d.unit_id=b.unit_id
  AND d.course_version_id=b.course_version_id AND d.snapshot_id=b.snapshot_id
  AND d.decision='allow'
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
$read$;

REVOKE ALL ON FUNCTION public.shared_teaching_offering_class_occurrence_bind_self_api_v1(uuid,uuid,integer,text,uuid,uuid,uuid,uuid,uuid)
 FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.shared_teaching_scheduled_class_discovery_self_api_v1(uuid,uuid,uuid)
 FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.shared_teaching_offering_class_occurrence_bind_self_api_v1(uuid,uuid,integer,text,uuid,uuid,uuid,uuid,uuid)
 TO authenticated;
GRANT EXECUTE ON FUNCTION public.shared_teaching_scheduled_class_discovery_self_api_v1(uuid,uuid,uuid)
 TO authenticated;

COMMIT;
