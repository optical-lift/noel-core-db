BEGIN;

-- Listing converts an ended relationship into an omitted item. Detail reads
-- and writes still use the same guard and deny expired authority explicitly.
CREATE FUNCTION atlas.institution_study_invitation_current_v1(
 invitation atlas.teaching_course_private_study_invitations)
RETURNS boolean LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
 PERFORM atlas.require_institution_study_invitation_v1(invitation);
 RETURN true;
EXCEPTION WHEN insufficient_privilege THEN
 RETURN false;
END $$;
REVOKE ALL ON FUNCTION atlas.institution_study_invitation_current_v1(atlas.teaching_course_private_study_invitations)
 FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION public.shared_teaching_institution_delivery_self_api_v1(p_offering uuid,p_teacher_offer uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE actor uuid; offering atlas.teaching_course_offerings%ROWTYPE; items jsonb;
BEGIN
 actor:=atlas.current_person_for_private_course_v1();
 SELECT * INTO offering FROM atlas.teaching_course_offerings WHERE id=p_offering FOR SHARE;
 IF offering.state IS DISTINCT FROM 'open' OR offering.institution_delivery_right_id IS NULL
 OR actor IS DISTINCT FROM atlas.current_titus_offering_teacher_v1(p_offering,p_teacher_offer) THEN
  RAISE EXCEPTION 'Exact active Offering teacher required' USING ERRCODE='42501';
 END IF;
 PERFORM atlas.require_current_titus_delivery_right_v1(offering.institution_delivery_right_id);
 SELECT coalesce(jsonb_agg(jsonb_build_object(
  'invitationId',q.invitation_id,'learnerPersonId',q.learner_person_entity_id,
  'learnerOfferId',q.institution_learner_offer_id,'state','accept','issued',coalesce(q.units,'[]'::jsonb))
  ORDER BY q.invitation_id),'[]'::jsonb) INTO items
 FROM (
  SELECT i.invitation_id,i.learner_person_entity_id,i.institution_learner_offer_id,
   (SELECT jsonb_agg(jsonb_build_object('unitId',d.unit_id,'courseVersionId',d.course_version_id,
     'snapshotId',d.snapshot_id) ORDER BY d.unit_id)
    FROM (SELECT DISTINCT ON (e.unit_id) e.* FROM atlas.teaching_course_private_study_unit_decisions e
     WHERE e.invitation_id=i.invitation_id ORDER BY e.unit_id,e.event_seq DESC) d
    WHERE d.decision='allow' AND d.course_version_id=offering.course_version_id) units
  FROM atlas.teaching_course_private_study_invitations i
  JOIN atlas.teaching_institution_participation_events_v1 e ON e.request_id=i.institution_learner_offer_id
  WHERE e.offering_id=p_offering AND e.teacher_offer_id=p_teacher_offer
   AND i.course_id=offering.course_id AND i.invited_by_person_entity_id=actor
   AND atlas.institution_study_invitation_current_v1(i)
  ORDER BY i.invitation_id LIMIT 101
 ) q;
 IF jsonb_array_length(items)>100 THEN RAISE EXCEPTION 'Offering register exceeds bounded view' USING ERRCODE='54000'; END IF;
 RETURN jsonb_build_object('contractVersion','institution_teaching_delivery_v1','offeringId',p_offering,
  'courseId',offering.course_id,'invitations',items,'publicPublication',false);
END $$;

CREATE FUNCTION public.shared_teaching_institution_review_inbox_self_api_v1(
 p_offering uuid,p_teacher_offer uuid,p_before uuid DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE register jsonb; actor uuid; cursor_at timestamptz; items jsonb;
BEGIN
 register:=public.shared_teaching_institution_delivery_self_api_v1(p_offering,p_teacher_offer);
 actor:=atlas.current_person_for_private_course_v1();
 IF p_before IS NOT NULL THEN
  SELECT s.recorded_at INTO cursor_at FROM atlas.teaching_course_private_answer_submissions s
  JOIN atlas.teaching_course_private_study_answer_revisions a ON a.answer_revision_id=s.answer_revision_id
  WHERE s.submission_id=p_before AND s.reviewer_person_entity_id=actor
  AND EXISTS (SELECT 1 FROM jsonb_array_elements(register->'invitations') i
   WHERE i->>'invitationId'=a.invitation_id::text AND EXISTS (
    SELECT 1 FROM jsonb_array_elements(i->'issued') u
    WHERE u->>'unitId'=a.unit_id::text AND u->>'snapshotId'=a.snapshot_id::text))
  AND NOT EXISTS (SELECT 1 FROM atlas.teaching_course_private_answer_review_events e
   WHERE e.submission_id=s.submission_id AND e.event_kind='withdraw');
  IF cursor_at IS NULL THEN RAISE EXCEPTION 'Invalid Offering inbox cursor' USING ERRCODE='42501'; END IF;
 END IF;
 SELECT coalesce(jsonb_agg(jsonb_build_object('submissionId',q.submission_id,
  'answerRevisionId',q.answer_revision_id,'unitId',q.unit_id,'activityId',q.activity_id,
  'revisionNumber',q.revision_no,'recordedAt',q.recorded_at,'state',q.state)
  ORDER BY q.recorded_at DESC,q.submission_id DESC),'[]'::jsonb) INTO items
 FROM (
  SELECT s.submission_id,s.answer_revision_id,s.recorded_at,a.unit_id,a.activity_id,a.revision_no,
   CASE WHEN EXISTS (SELECT 1 FROM atlas.teaching_course_private_answer_review_events e
    WHERE e.submission_id=s.submission_id AND e.event_kind='feedback') THEN 'feedback'
   WHEN EXISTS (SELECT 1 FROM atlas.teaching_course_private_answer_review_events e
    WHERE e.submission_id=s.submission_id AND e.event_kind='accept_review') THEN 'accepted'
   ELSE 'submitted' END state
  FROM atlas.teaching_course_private_answer_submissions s
  JOIN atlas.teaching_course_private_study_answer_revisions a ON a.answer_revision_id=s.answer_revision_id
  WHERE s.reviewer_person_entity_id=actor
  AND EXISTS (SELECT 1 FROM jsonb_array_elements(register->'invitations') i
   WHERE i->>'invitationId'=a.invitation_id::text AND EXISTS (
    SELECT 1 FROM jsonb_array_elements(i->'issued') u
    WHERE u->>'unitId'=a.unit_id::text AND u->>'snapshotId'=a.snapshot_id::text))
  AND NOT EXISTS (SELECT 1 FROM atlas.teaching_course_private_answer_review_events e
   WHERE e.submission_id=s.submission_id AND e.event_kind='withdraw')
  AND (p_before IS NULL OR (s.recorded_at,s.submission_id)<(cursor_at,p_before))
  ORDER BY s.recorded_at DESC,s.submission_id DESC LIMIT 21
 ) q;
 RETURN jsonb_build_object('contractVersion','institution_private_answer_review_inbox_v1',
  'offeringId',p_offering,'courseId',register->'courseId',
  'items',CASE WHEN jsonb_array_length(items)>20 THEN items-20 ELSE items END,
  'more',jsonb_array_length(items)>20);
END $$;

REVOKE ALL ON FUNCTION public.shared_teaching_institution_delivery_self_api_v1(uuid,uuid),
 public.shared_teaching_institution_review_inbox_self_api_v1(uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.shared_teaching_institution_delivery_self_api_v1(uuid,uuid),
 public.shared_teaching_institution_review_inbox_self_api_v1(uuid,uuid,uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.shared_teaching_private_answer_review_inbox_self_api_v1(p_course_id uuid,p_before uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $$
DECLARE v_course uuid;v_person uuid;v_before_at timestamptz;items jsonb;
BEGIN
 v_course:=atlas.require_private_course_author_self_v1(p_course_id,true);
 v_person:=atlas.current_person_for_private_course_v1();
 IF p_before IS NOT NULL THEN
  SELECT s.recorded_at INTO v_before_at FROM atlas.teaching_course_private_answer_submissions s
  JOIN atlas.teaching_course_private_study_answer_revisions a ON a.answer_revision_id=s.answer_revision_id
  JOIN atlas.teaching_course_private_study_invitations i ON i.invitation_id=a.invitation_id
  WHERE s.submission_id=p_before AND s.reviewer_person_entity_id=v_person AND i.institution_learner_offer_id IS NULL AND i.course_id=v_course;
  IF v_before_at IS NULL THEN RAISE EXCEPTION 'invalid inbox cursor' USING ERRCODE='42501'; END IF;
 END IF;
 SELECT coalesce(jsonb_agg(jsonb_build_object('submissionId',q.submission_id,'answerRevisionId',q.answer_revision_id,
 'unitId',q.unit_id,'activityId',q.activity_id,'revisionNumber',q.revision_no,'recordedAt',q.recorded_at,'state',q.state)
 ORDER BY q.recorded_at DESC,q.submission_id DESC),'[]'::jsonb) INTO items FROM (
 SELECT s.submission_id,s.answer_revision_id,s.recorded_at,a.unit_id,a.activity_id,a.revision_no,
 CASE WHEN EXISTS(SELECT 1 FROM atlas.teaching_course_private_answer_review_events e WHERE e.submission_id=s.submission_id AND e.event_kind='feedback') THEN 'feedback'
 WHEN EXISTS(SELECT 1 FROM atlas.teaching_course_private_answer_review_events e WHERE e.submission_id=s.submission_id AND e.event_kind='accept_review') THEN 'accepted'
 ELSE 'submitted' END AS state
 FROM atlas.teaching_course_private_answer_submissions s
 JOIN atlas.teaching_course_private_study_answer_revisions a ON a.answer_revision_id=s.answer_revision_id
 JOIN atlas.teaching_course_private_study_invitations i ON i.invitation_id=a.invitation_id
 JOIN LATERAL (SELECT d.decision,d.snapshot_id FROM atlas.teaching_course_private_study_unit_decisions d
 WHERE d.invitation_id=i.invitation_id AND d.unit_id=a.unit_id ORDER BY event_seq DESC LIMIT 1) d ON d.decision='allow' AND d.snapshot_id=a.snapshot_id
 WHERE s.reviewer_person_entity_id=v_person AND i.institution_learner_offer_id IS NULL AND i.course_id=v_course AND i.invited_by_person_entity_id=v_person
 AND atlas.private_course_study_current_v1(v_course,i.learner_person_entity_id)
 AND NOT EXISTS(SELECT 1 FROM atlas.teaching_course_private_answer_review_events e WHERE e.submission_id=s.submission_id AND e.event_kind='withdraw')
 AND (p_before IS NULL OR (s.recorded_at,s.submission_id)<(v_before_at,p_before))
 ORDER BY s.recorded_at DESC,s.submission_id DESC LIMIT 21
 ) q;
 RETURN jsonb_build_object('contractVersion','private_answer_review_inbox_v1','courseId',v_course,
 'items',CASE WHEN jsonb_array_length(items)>20 THEN items-20 ELSE items END,
 'more',jsonb_array_length(items)>20);
END $$;

COMMIT;
