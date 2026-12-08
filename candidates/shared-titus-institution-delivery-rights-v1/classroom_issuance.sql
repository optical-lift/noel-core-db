BEGIN;
-- Held institutional teaching source. Install only with the classroom compatibility guards below.
ALTER TABLE atlas.teaching_course_private_study_invitations
 ADD COLUMN institution_learner_offer_id uuid UNIQUE
 REFERENCES atlas.teaching_institution_participation_events_v1(request_id);
ALTER TABLE atlas.teaching_course_private_study_invitations
 DROP CONSTRAINT teaching_course_private_study_course_id_learner_person_enti_key;
CREATE UNIQUE INDEX private_study_personal_course_learner_key
 ON atlas.teaching_course_private_study_invitations(course_id,learner_person_entity_id)
 WHERE institution_learner_offer_id IS NULL;

-- Revalidate the immutable invitation against the live Offering relationship.
CREATE FUNCTION atlas.require_institution_study_invitation_v1(
 i atlas.teaching_course_private_study_invitations)
RETURNS void LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE e atlas.teaching_institution_participation_events_v1%ROWTYPE; scope record;
BEGIN
 SELECT * INTO e FROM atlas.teaching_institution_participation_events_v1
 WHERE request_id=i.institution_learner_offer_id AND action='offer' AND role='learner';
 IF e.request_id IS NULL THEN
  RAISE EXCEPTION 'Institutional study scope required' USING ERRCODE='42501';
 END IF;
 SELECT * INTO STRICT scope FROM atlas.require_titus_offering_participation_v1(e.offering_id,e.teacher_offer_id,e.request_id);
 IF (scope.teacher_person_id,scope.learner_person_id,scope.course_id)
 IS DISTINCT FROM (i.invited_by_person_entity_id,i.learner_person_entity_id,i.course_id) THEN
  RAISE EXCEPTION 'Institutional study scope changed' USING ERRCODE='42501';
 END IF;
END $$;
REVOKE ALL ON FUNCTION atlas.require_institution_study_invitation_v1(atlas.teaching_course_private_study_invitations)
 FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION public.shared_teaching_institution_unit_issue_self_api_v1(
 p_offering uuid,p_teacher_offer uuid,p_learner_offer uuid,p_unit uuid,p_request uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE scope record; actor uuid; snap uuid; invitation atlas.teaching_course_private_study_invitations%ROWTYPE;
 existing atlas.teaching_course_private_study_unit_decisions%ROWTYPE;
BEGIN
 IF p_unit IS NULL OR p_request IS NULL THEN
  RAISE EXCEPTION 'Exact Unit and request required' USING ERRCODE='22023';
 END IF;
 actor:=atlas.current_person_for_private_course_v1();
 SELECT * INTO STRICT scope FROM atlas.require_titus_offering_participation_v1(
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
REVOKE ALL ON FUNCTION public.shared_teaching_institution_unit_issue_self_api_v1(uuid,uuid,uuid,uuid,uuid)
 FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.shared_teaching_institution_unit_issue_self_api_v1(uuid,uuid,uuid,uuid,uuid)
 TO authenticated;


CREATE OR REPLACE FUNCTION atlas.private_course_study_current_v1(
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
  WHERE i.institution_learner_offer_id IS NULL AND i.course_id=p_course_id
    AND i.learner_person_entity_id=p_learner_person_entity_id
    AND i.invited_by_person_entity_id=c.created_by_person_entity_id
    AND NOT EXISTS(SELECT 1 FROM atlas.teaching_course_private_study_terminations t
      WHERE t.invitation_id=i.invitation_id)
 )
$$;

CREATE OR REPLACE FUNCTION public.shared_teaching_private_study_invite_self_api_v1(
 p_course_id uuid,p_learner_person_entity_id uuid,
 p_request_id uuid,p_expires_at timestamptz
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path TO pg_catalog
AS $invite$
DECLARE
 v_person uuid;v_existing atlas.teaching_course_private_study_invitations%ROWTYPE;
 v_invitation uuid;
BEGIN
 IF p_course_id IS NULL OR p_learner_person_entity_id IS NULL
 OR p_request_id IS NULL OR
 (p_expires_at IS NOT NULL AND p_expires_at<=clock_timestamp()) THEN
  RAISE EXCEPTION 'valid exact private study invitation required' USING ERRCODE='22023';
 END IF;
 PERFORM atlas.require_private_course_author_self_v1(p_course_id,true);
 v_person:=atlas.current_person_for_private_course_v1();
 IF p_learner_person_entity_id=v_person OR NOT EXISTS (
  SELECT 1 FROM reality.entities e
   WHERE e.id=p_learner_person_entity_id AND e.entity_kind='person'
    AND e.identity_state='canonical'
 ) THEN
  RAISE EXCEPTION 'known distinct canonical learner Person required'
   USING ERRCODE='42501';
 END IF;
 SELECT * INTO v_existing FROM atlas.teaching_course_private_study_invitations i
 WHERE i.invited_by_person_entity_id=v_person AND i.request_id=p_request_id AND i.institution_learner_offer_id IS NULL;
 IF v_existing.invitation_id IS NOT NULL THEN
  IF v_existing.course_id IS DISTINCT FROM p_course_id
   OR v_existing.learner_person_entity_id IS DISTINCT FROM p_learner_person_entity_id
   OR v_existing.expires_at IS DISTINCT FROM p_expires_at THEN
   RAISE EXCEPTION 'changed immutable private study invitation request'
    USING ERRCODE='23505';
  END IF;
  RETURN jsonb_build_object('contractVersion','private_course_study_v1',
   'invitationId',v_existing.invitation_id,'alreadyExists',true,
   'consentAccepted',false,'canReadMaterial',false,'canSubmitWork',false);
 END IF;
 IF EXISTS(
  SELECT 1 FROM atlas.teaching_course_private_study_invitations i
   WHERE i.course_id=p_course_id AND i.institution_learner_offer_id IS NULL
     AND i.learner_person_entity_id=p_learner_person_entity_id
 ) THEN
  RAISE EXCEPTION 'this Course/learner already has a study invitation'
   USING ERRCODE='23505';
 END IF;
 INSERT INTO atlas.teaching_course_private_study_invitations(
  course_id,learner_person_entity_id,invited_by_person_entity_id,
  request_id,expires_at
 ) VALUES (p_course_id,p_learner_person_entity_id,v_person,p_request_id,p_expires_at)
 RETURNING invitation_id INTO v_invitation;
 RETURN jsonb_build_object('contractVersion','private_course_study_v1',
  'invitationId',v_invitation,'alreadyExists',false,
  'consentAccepted',false,'canReadMaterial',false,'canSubmitWork',false);
END $invite$;

CREATE OR REPLACE FUNCTION public.shared_teaching_private_study_unit_decide_self_api_v1(
 p_invitation_id uuid,p_unit_id uuid,p_request_id uuid,
 p_decision text,p_course_version_id uuid
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path TO pg_catalog
AS $decide$
DECLARE
 v_person uuid;v_inv atlas.teaching_course_private_study_invitations%ROWTYPE;
 v_old atlas.teaching_course_private_study_unit_decisions%ROWTYPE;
 v_snapshot atlas.teaching_course_version_curriculum_snapshots%ROWTYPE;
 v_event bigint;v_snapshot_id uuid;
BEGIN
 IF p_invitation_id IS NULL OR p_unit_id IS NULL OR p_request_id IS NULL
 OR p_decision NOT IN ('allow','withhold')
 OR (p_decision='allow' AND p_course_version_id IS NULL)
 OR (p_decision='withhold' AND p_course_version_id IS NOT NULL)
 THEN RAISE EXCEPTION 'exact private Unit edition decision required'
  USING ERRCODE='22023'; END IF;
 -- Acquire Course lock first, consistent with author invitation/withdrawal.
 SELECT * INTO v_inv FROM atlas.teaching_course_private_study_invitations
 WHERE invitation_id=p_invitation_id;
 IF v_inv.invitation_id IS NULL OR v_inv.institution_learner_offer_id IS NOT NULL THEN
  RAISE EXCEPTION 'known private study original required' USING ERRCODE='42501';
 END IF;
 PERFORM atlas.require_private_course_author_self_v1(v_inv.course_id,true);
 v_person:=atlas.current_person_for_private_course_v1();
 IF v_inv.invited_by_person_entity_id IS DISTINCT FROM v_person OR
 NOT EXISTS(SELECT 1 FROM atlas.teaching_course_units u
   WHERE u.unit_id=p_unit_id AND u.course_id=v_inv.course_id) THEN
  RAISE EXCEPTION 'exact authored study Unit required' USING ERRCODE='42501';
 END IF;
 -- Idempotent retries must remain valid, not rewrite original decision.
 SELECT * INTO v_old FROM atlas.teaching_course_private_study_unit_decisions
 WHERE decided_by_person_entity_id=v_person AND request_id=p_request_id;
 IF v_old.event_seq IS NOT NULL THEN
  IF v_old.invitation_id IS DISTINCT FROM p_invitation_id
  OR v_old.unit_id IS DISTINCT FROM p_unit_id
  OR v_old.decision IS DISTINCT FROM p_decision
  OR v_old.course_version_id IS DISTINCT FROM p_course_version_id THEN
   RAISE EXCEPTION 'changed private Unit decision replay' USING ERRCODE='23505';
  END IF;
  RETURN jsonb_build_object('contractVersion','private_study_unit_decision_v1',
   'invitationId',p_invitation_id,'unitId',p_unit_id,'decision',p_decision,
   'alreadyExists',true,'canReadMaterial',false,'canSubmitWork',false);
 END IF;
 IF p_decision='allow' THEN
  IF NOT atlas.private_course_study_current_v1(
    v_inv.course_id,v_inv.learner_person_entity_id) THEN
   RAISE EXCEPTION 'signed accepted private study required'
    USING ERRCODE='42501'; END IF;
  SELECT * INTO v_snapshot FROM atlas.teaching_course_version_curriculum_snapshots s
   WHERE s.course_id=v_inv.course_id
     AND s.course_version_id=p_course_version_id
     AND s.sealed_by_person_entity_id=v_person;
  IF v_snapshot.snapshot_id IS NULL OR NOT EXISTS(
   SELECT 1 FROM jsonb_array_elements(
     v_snapshot.curriculum_payload->'units') q(unit)
    WHERE q.unit->>'unitId'=p_unit_id::text
      AND q.unit->>'revisionId' IS NOT NULL
      AND q.unit->>'text' IS NOT NULL
  ) THEN
   RAISE EXCEPTION 'original complete author-sealed Unit edition required'
    USING ERRCODE='42501';
  END IF;
  v_snapshot_id:=v_snapshot.snapshot_id;
 END IF;
 INSERT INTO atlas.teaching_course_private_study_unit_decisions(
  invitation_id,unit_id,request_id,decision,course_version_id,
  snapshot_id,decided_by_person_entity_id)
 VALUES(p_invitation_id,p_unit_id,p_request_id,p_decision,p_course_version_id,
  v_snapshot_id,v_person)
 RETURNING event_seq INTO v_event;
 RETURN jsonb_build_object('contractVersion','private_study_unit_decision_v1',
  'invitationId',p_invitation_id,'unitId',p_unit_id,'decision',p_decision,
  'eventSequence',v_event,'alreadyExists',false,
  'canReadMaterial',false,'canSubmitWork',false);
END $decide$;

CREATE OR REPLACE FUNCTION public.shared_teaching_private_study_offer_read_self_api_v1(
 p_invitation_id uuid
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path TO pg_catalog
AS $read_offer$
DECLARE v_person uuid;v_inv atlas.teaching_course_private_study_invitations%ROWTYPE;
 v_title text;v_decision text;
BEGIN
 v_person:=atlas.current_person_for_private_course_v1();
 SELECT i.* INTO v_inv
 FROM atlas.teaching_course_private_study_invitations i
 JOIN atlas.teaching_courses c ON c.id=i.course_id AND c.status='active'
  AND (i.institution_learner_offer_id IS NOT NULL OR c.created_by_person_entity_id=i.invited_by_person_entity_id)
 WHERE i.invitation_id=p_invitation_id AND i.learner_person_entity_id=v_person;
 IF v_inv.invitation_id IS NULL OR
 EXISTS(SELECT 1 FROM atlas.teaching_course_private_study_terminations t
    WHERE t.invitation_id=v_inv.invitation_id) THEN
  RAISE EXCEPTION 'known current private study invitation required'
    USING ERRCODE='42501';
 END IF;
 IF v_inv.institution_learner_offer_id IS NOT NULL THEN
  PERFORM atlas.require_institution_study_invitation_v1(v_inv);
  v_decision:='accept';
 ELSE
 SELECT r.decision INTO v_decision
 FROM atlas.teaching_course_private_study_responses r
 WHERE r.invitation_id=v_inv.invitation_id;
 END IF;
 IF v_decision IS NULL AND v_inv.expires_at IS NOT NULL
 AND v_inv.expires_at<=clock_timestamp() THEN
  RAISE EXCEPTION 'known current private study invitation required'
    USING ERRCODE='42501';
 END IF;
 SELECT c.name INTO v_title FROM atlas.teaching_courses c
 WHERE c.id=v_inv.course_id;
 RETURN jsonb_build_object('contractVersion','private_course_study_offer_v1',
  'invitationId',v_inv.invitation_id,'courseTitle',v_title,
  'state',coalesce(v_decision,'offered'),
  'consentAccepted',coalesce(v_decision='accept',false),
  'canReadMaterial',false,'canSubmitWork',false);
END $read_offer$;

CREATE OR REPLACE FUNCTION public.shared_teaching_private_study_respond_self_api_v1(
 p_invitation_id uuid,p_request_id uuid,p_decision text
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path TO pg_catalog
AS $respond$
DECLARE v_person uuid;v_inv atlas.teaching_course_private_study_invitations%ROWTYPE;
 v_prev atlas.teaching_course_private_study_responses%ROWTYPE;
 v_id uuid;
BEGIN
 IF p_invitation_id IS NULL OR p_request_id IS NULL
 OR p_decision IS NULL OR p_decision NOT IN ('accept','decline') THEN
  RAISE EXCEPTION 'exact signed study consent choice required' USING ERRCODE='22023';
 END IF;
 v_person:=atlas.current_person_for_private_course_v1();
 SELECT i.* INTO v_inv FROM atlas.teaching_course_private_study_invitations i
 JOIN atlas.teaching_courses c ON c.id=i.course_id AND c.status='active'
   AND c.created_by_person_entity_id=i.invited_by_person_entity_id
 WHERE i.invitation_id=p_invitation_id AND i.institution_learner_offer_id IS NULL AND i.learner_person_entity_id=v_person
 FOR UPDATE OF i;
 IF v_inv.invitation_id IS NULL THEN
  RAISE EXCEPTION 'known current private study invitation required'
   USING ERRCODE='42501';
 END IF;
 SELECT * INTO v_prev FROM atlas.teaching_course_private_study_responses r
 WHERE r.invitation_id=v_inv.invitation_id;
 IF v_prev.response_id IS NOT NULL THEN
  IF v_prev.request_id IS DISTINCT FROM p_request_id
  OR v_prev.decision IS DISTINCT FROM p_decision
  OR v_prev.responded_by_person_entity_id IS DISTINCT FROM v_person THEN
   RAISE EXCEPTION 'private study consent is immutable'
    USING ERRCODE='23505';
  END IF;
  RETURN jsonb_build_object('contractVersion','private_course_study_respond_v1',
   'invitationId',p_invitation_id,'decision',p_decision,
   'alreadyExists',true,'canReadMaterial',false,'canSubmitWork',false);
 END IF;
 IF EXISTS(SELECT 1 FROM atlas.teaching_course_private_study_terminations t
     WHERE t.invitation_id=v_inv.invitation_id)
 OR (v_inv.expires_at IS NOT NULL AND v_inv.expires_at<=clock_timestamp())
 THEN RAISE EXCEPTION 'current private study invitation required'
  USING ERRCODE='42501'; END IF;
 INSERT INTO atlas.teaching_course_private_study_responses(
  invitation_id,request_id,decision,responded_by_person_entity_id
 ) VALUES(p_invitation_id,p_request_id,p_decision,v_person)
 RETURNING response_id INTO v_id;
 RETURN jsonb_build_object('contractVersion','private_course_study_respond_v1',
  'invitationId',p_invitation_id,'decision',p_decision,
  'alreadyExists',false,'canReadMaterial',false,'canSubmitWork',false);
END $respond$;

CREATE OR REPLACE FUNCTION public.shared_teaching_private_study_withdraw_self_api_v1(
 p_invitation_id uuid,p_request_id uuid
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path TO pg_catalog
AS $withdraw$
DECLARE v_person uuid;v_inv atlas.teaching_course_private_study_invitations%ROWTYPE;
 v_kind text;v_previous atlas.teaching_course_private_study_terminations%ROWTYPE;
BEGIN
 IF p_invitation_id IS NULL OR p_request_id IS NULL THEN
  RAISE EXCEPTION 'exact private study withdrawal required' USING ERRCODE='22023';
 END IF;
 v_person:=atlas.current_person_for_private_course_v1();
 -- Check participant BEFORE locking private rows. Lock Course before
 -- invitation everywhere a Course-author mutation can race with invite.
 SELECT i.* INTO v_inv
 FROM atlas.teaching_course_private_study_invitations i
 WHERE i.invitation_id=p_invitation_id AND i.institution_learner_offer_id IS NULL
  AND v_person IN (i.learner_person_entity_id,i.invited_by_person_entity_id);
 IF v_inv.invitation_id IS NULL THEN
  RAISE EXCEPTION 'known current private study invitation required'
    USING ERRCODE='42501';
 END IF;
 IF v_person=v_inv.invited_by_person_entity_id THEN
  PERFORM atlas.require_private_course_author_self_v1(v_inv.course_id,true);
  v_kind:='author_withdrew';
 ELSE
  PERFORM 1 FROM atlas.teaching_courses c
   WHERE c.id=v_inv.course_id AND c.status='active' FOR SHARE;
  IF NOT FOUND THEN
   RAISE EXCEPTION 'current private study Course required'
    USING ERRCODE='42501';
  END IF;
  v_kind:='learner_withdrew';
 END IF;
 SELECT i.* INTO v_inv
 FROM atlas.teaching_course_private_study_invitations i
 WHERE i.invitation_id=p_invitation_id AND i.institution_learner_offer_id IS NULL
  AND v_person IN (i.learner_person_entity_id,i.invited_by_person_entity_id)
 FOR UPDATE;
 IF v_inv.invitation_id IS NULL THEN
  RAISE EXCEPTION 'current private study invitation required'
    USING ERRCODE='42501';
 END IF;
 SELECT * INTO v_previous FROM atlas.teaching_course_private_study_terminations t
 WHERE t.invitation_id=v_inv.invitation_id;
 IF v_previous.termination_id IS NOT NULL THEN
  IF v_previous.request_id IS DISTINCT FROM p_request_id
  OR v_previous.terminated_by_person_entity_id IS DISTINCT FROM v_person
  OR v_previous.termination_kind IS DISTINCT FROM v_kind THEN
   RAISE EXCEPTION 'private study withdrawal is terminal'
    USING ERRCODE='23505'; END IF;
  RETURN jsonb_build_object('contractVersion','private_course_study_withdraw_v1',
   'invitationId',p_invitation_id,'alreadyExists',true,
   'canReadMaterial',false,'canSubmitWork',false);
 END IF;
 INSERT INTO atlas.teaching_course_private_study_terminations(
  invitation_id,request_id,terminated_by_person_entity_id,termination_kind
 ) VALUES(p_invitation_id,p_request_id,v_person,v_kind);
 RETURN jsonb_build_object('contractVersion','private_course_study_withdraw_v1',
  'invitationId',p_invitation_id,'alreadyExists',false,
  'canReadMaterial',false,'canSubmitWork',false);
END $withdraw$;

CREATE OR REPLACE FUNCTION public.shared_teaching_private_study_delivery_self_api_v1(p_course_id uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog
AS $delivery$
DECLARE v_person uuid;v_course uuid;v_invites jsonb;v_editions jsonb;
BEGIN
 v_course:=atlas.require_private_course_author_self_v1(p_course_id,true);
 v_person:=atlas.current_person_for_private_course_v1();
 IF (SELECT count(*) FROM atlas.teaching_course_private_study_invitations i
 WHERE i.course_id=v_course AND i.invited_by_person_entity_id=v_person AND i.institution_learner_offer_id IS NULL)>100
 OR (SELECT count(*) FROM atlas.teaching_course_version_curriculum_snapshots s
 WHERE s.course_id=v_course AND s.sealed_by_person_entity_id=v_person)>100
 THEN RAISE EXCEPTION 'delivery register exceeds bounded view' USING ERRCODE='54000';END IF;
 SELECT coalesce(jsonb_agg(jsonb_build_object(
  'invitationId',i.invitation_id,'learnerPersonId',i.learner_person_entity_id,
  'state',CASE WHEN t.termination_id IS NOT NULL THEN 'withdrawn'
   WHEN r.decision IS NOT NULL THEN r.decision
   WHEN i.expires_at IS NOT NULL AND i.expires_at<=clock_timestamp() THEN 'expired' ELSE 'offered' END,
  'issued',coalesce((SELECT jsonb_agg(jsonb_build_object('unitId',d.unit_id,'courseVersionId',d.course_version_id,
    'snapshotId',d.snapshot_id) ORDER BY d.unit_id) FROM (
    SELECT DISTINCT ON(u.unit_id) u.unit_id,u.course_version_id,u.snapshot_id,u.decision
    FROM atlas.teaching_course_private_study_unit_decisions u WHERE u.invitation_id=i.invitation_id
    ORDER BY u.unit_id,u.event_seq DESC) d WHERE d.decision='allow' AND t.termination_id IS NULL),'[]'::jsonb))
  ORDER BY i.invited_at,i.invitation_id),'[]'::jsonb) INTO v_invites
 FROM atlas.teaching_course_private_study_invitations i
 LEFT JOIN atlas.teaching_course_private_study_responses r ON r.invitation_id=i.invitation_id
 LEFT JOIN atlas.teaching_course_private_study_terminations t ON t.invitation_id=i.invitation_id
 WHERE i.course_id=v_course AND i.invited_by_person_entity_id=v_person AND i.institution_learner_offer_id IS NULL;
 SELECT coalesce(jsonb_agg(jsonb_build_object('courseVersionId',s.course_version_id,
  'snapshotId',s.snapshot_id,'title',v.title,'versionNo',v.version_no,
  'units',(SELECT coalesce(jsonb_agg(jsonb_build_object('unitId',u.item->'unitId',
   'title',u.item->'title','kind',u.item->'kind','position',u.item->'position',
   'revisionId',u.item->'revisionId','revisionNumber',u.item->'revisionNumber')
   ORDER BY (u.item->>'position')::integer,u.item->>'unitId'),'[]'::jsonb)
   FROM jsonb_array_elements(s.curriculum_payload->'units') u(item)))
  ORDER BY v.version_no),'[]'::jsonb) INTO v_editions
 FROM atlas.teaching_course_version_curriculum_snapshots s
 JOIN atlas.teaching_course_versions v ON v.id=s.course_version_id AND v.course_id=s.course_id
 WHERE s.course_id=v_course AND s.sealed_by_person_entity_id=v_person;
 RETURN jsonb_build_object('contractVersion','private_study_delivery_v1','courseId',v_course,
  'invitations',v_invites,'editions',v_editions,'publicPublication',false);
END $delivery$;

CREATE OR REPLACE FUNCTION public.shared_teaching_private_study_sealed_unit_read_self_api_v1(
 p_invitation_id uuid,p_unit_id uuid
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path TO pg_catalog
AS $read_one$
DECLARE
 v_person uuid;v_inv atlas.teaching_course_private_study_invitations%ROWTYPE;
 v_decision atlas.teaching_course_private_study_unit_decisions%ROWTYPE;
 v_snap atlas.teaching_course_version_curriculum_snapshots%ROWTYPE;
 v_unit jsonb;
BEGIN
 IF p_invitation_id IS NULL OR p_unit_id IS NULL THEN
  RAISE EXCEPTION 'exact private study Unit required' USING ERRCODE='22023';
 END IF;
 v_person:=atlas.current_person_for_private_course_v1();
 SELECT i.* INTO v_inv FROM atlas.teaching_course_private_study_invitations i
 WHERE i.invitation_id=p_invitation_id
  AND i.learner_person_entity_id=v_person;
 IF v_inv.invitation_id IS NULL THEN
  RAISE EXCEPTION 'current own private study required' USING ERRCODE='42501';
 END IF;
 IF v_inv.institution_learner_offer_id IS NOT NULL THEN
  PERFORM atlas.require_institution_study_invitation_v1(v_inv);
 ELSE
 -- Course lock serializes with author issue and retirement, then invitation
 -- lock serializes with withdrawal; readers never depend on browser-role tags.
 PERFORM 1 FROM atlas.teaching_courses c
  WHERE c.id=v_inv.course_id AND c.status='active'
    AND c.created_by_person_entity_id=v_inv.invited_by_person_entity_id
  FOR SHARE;
 IF NOT FOUND THEN
  RAISE EXCEPTION 'current exact Course required' USING ERRCODE='42501';
 END IF;
 SELECT i.* INTO v_inv FROM atlas.teaching_course_private_study_invitations i
  WHERE i.invitation_id=p_invitation_id AND i.learner_person_entity_id=v_person
  FOR SHARE;
 IF v_inv.invitation_id IS NULL OR NOT atlas.private_course_study_current_v1(
  v_inv.course_id,v_person) THEN
  RAISE EXCEPTION 'current signed accepted study required' USING ERRCODE='42501';
 END IF;
 END IF;
 SELECT d.* INTO v_decision FROM atlas.teaching_course_private_study_unit_decisions d
 WHERE d.invitation_id=v_inv.invitation_id AND d.unit_id=p_unit_id
 ORDER BY d.event_seq DESC LIMIT 1;
 IF v_decision.event_seq IS NULL OR v_decision.decision<>'allow' THEN
  RAISE EXCEPTION 'exact author-released Unit unavailable' USING ERRCODE='42501';
 END IF;
 SELECT s.* INTO v_snap FROM atlas.teaching_course_version_curriculum_snapshots s
 WHERE s.snapshot_id=v_decision.snapshot_id AND s.course_id=v_inv.course_id
  AND s.course_version_id=v_decision.course_version_id
  AND (v_inv.institution_learner_offer_id IS NOT NULL OR s.sealed_by_person_entity_id=v_inv.invited_by_person_entity_id);
 IF v_snap.snapshot_id IS NULL THEN
  RAISE EXCEPTION 'original immutable Unit edition unavailable' USING ERRCODE='42501';
 END IF;
 SELECT q.unit INTO v_unit FROM jsonb_array_elements(
  v_snap.curriculum_payload->'units') q(unit)
 WHERE q.unit->>'unitId'=p_unit_id::text;
 IF v_unit IS NULL THEN
  RAISE EXCEPTION 'exact sealed Unit unavailable' USING ERRCODE='42501';
 END IF;
 RETURN jsonb_build_object('contractVersion','private_study_sealed_unit_read_v1',
  'invitationId',v_inv.invitation_id,
  'courseId',v_inv.course_id,'courseVersionId',v_snap.course_version_id,
  'unitId',p_unit_id,'snapshotId',v_snap.snapshot_id,
  'unit',jsonb_build_object(
    'unitId',p_unit_id,'kind',v_unit->'kind','title',v_unit->'title',
    'position',v_unit->'position',
    'revisionId',v_unit->'revisionId',
    'revisionNumber',v_unit->'revisionNumber','text',v_unit->'text'),
  'canReadOtherUnits',false,'canReadManuscript',false,
  'canReadCurriculum',false,'canSubmitWork',false,'canTeach',false);
END $read_one$;

CREATE OR REPLACE FUNCTION public.shared_teaching_private_study_index_self_api_v1(p_invitation_id uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog
AS $index$
DECLARE v_person uuid;v_inv atlas.teaching_course_private_study_invitations%ROWTYPE;
 v_unit_id uuid;v_record jsonb;v_items jsonb:='[]'::jsonb;v_count integer:=0;
BEGIN
 v_person:=atlas.current_person_for_private_course_v1();
 SELECT i.* INTO v_inv FROM atlas.teaching_course_private_study_invitations i
 WHERE i.invitation_id=p_invitation_id AND i.learner_person_entity_id=v_person;
 IF v_inv.invitation_id IS NULL THEN
  RAISE EXCEPTION 'current own private study required' USING ERRCODE='42501'; END IF;
 IF v_inv.institution_learner_offer_id IS NOT NULL THEN
  PERFORM atlas.require_institution_study_invitation_v1(v_inv);
 ELSE
 PERFORM 1 FROM atlas.teaching_courses c WHERE c.id=v_inv.course_id AND c.status='active'
  AND c.created_by_person_entity_id=v_inv.invited_by_person_entity_id FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'current exact Course required' USING ERRCODE='42501'; END IF;
 SELECT i.* INTO v_inv FROM atlas.teaching_course_private_study_invitations i
 WHERE i.invitation_id=p_invitation_id AND i.learner_person_entity_id=v_person FOR SHARE;
 IF v_inv.invitation_id IS NULL OR NOT atlas.private_course_study_current_v1(v_inv.course_id,v_person)
 THEN RAISE EXCEPTION 'current signed accepted study required' USING ERRCODE='42501'; END IF;
 END IF;
 FOR v_unit_id IN SELECT latest.unit_id FROM (
   SELECT DISTINCT ON(d.unit_id) d.unit_id,d.decision FROM atlas.teaching_course_private_study_unit_decisions d
   WHERE d.invitation_id=p_invitation_id ORDER BY d.unit_id,d.event_seq DESC
  ) latest WHERE latest.decision='allow' ORDER BY latest.unit_id LIMIT 101
 LOOP
  v_count:=v_count+1;
  IF v_count>100 THEN RAISE EXCEPTION 'issued study index exceeds bounded view' USING ERRCODE='54000'; END IF;
  v_record:=public.shared_teaching_private_study_sealed_unit_read_self_api_v1(p_invitation_id,v_unit_id);
  v_items:=v_items||jsonb_build_array(jsonb_build_object(
   'unitId',v_record->'unitId','courseVersionId',v_record->'courseVersionId',
   'snapshotId',v_record->'snapshotId','revisionId',v_record->'unit'->'revisionId',
   'title',v_record->'unit'->'title','kind',v_record->'unit'->'kind',
   'position',v_record->'unit'->'position'));
 END LOOP;
 -- Only reveal membership when both exact Units were issued from the
 -- SAME immutable snapshot. Older seals without composition stay flat.
 SELECT coalesce(jsonb_agg(x.item||jsonb_build_object(
  'classUnitId',m.member->'classUnitId','depth',m.member->'depth')
  ORDER BY (x.item->>'position')::integer,x.item->>'unitId'),'[]'::jsonb)
 INTO v_items FROM jsonb_array_elements(v_items) x(item)
 JOIN atlas.teaching_course_version_curriculum_snapshots s
  ON s.snapshot_id=(x.item->>'snapshotId')::uuid AND s.course_id=v_inv.course_id
 LEFT JOIN LATERAL (
  SELECT q.member FROM jsonb_array_elements(coalesce(s.curriculum_payload->'composition'->'members','[]'::jsonb)) q(member)
  WHERE q.member->>'unitId'=x.item->>'unitId'
  AND EXISTS(SELECT 1 FROM jsonb_array_elements(v_items) parent(item)
   WHERE parent.item->>'unitId'=q.member->>'classUnitId'
   AND parent.item->>'snapshotId'=x.item->>'snapshotId' AND parent.item->>'kind'='lesson')
 ) m ON true;
 RETURN jsonb_build_object('contractVersion','private_study_issued_index_v1',
  'invitationId',p_invitation_id,'courseId',v_inv.course_id,'units',v_items,
  'canReadCurriculum',false,'canReadManuscript',false);
END $index$;

CREATE OR REPLACE FUNCTION atlas.private_answer_reviewer_current_v1(
 a atlas.teaching_course_private_study_answer_revisions,p_reviewer uuid)
RETURNS void LANGUAGE plpgsql VOLATILE SET search_path TO pg_catalog AS $$
DECLARE i atlas.teaching_course_private_study_invitations%ROWTYPE;
 d atlas.teaching_course_private_study_unit_decisions%ROWTYPE;
BEGIN
 SELECT * INTO i FROM atlas.teaching_course_private_study_invitations
 WHERE invitation_id=a.invitation_id AND invited_by_person_entity_id=p_reviewer
 AND learner_person_entity_id=a.learner_person_entity_id;
 IF i.invitation_id IS NULL THEN RAISE EXCEPTION 'exact named reviewer required' USING ERRCODE='42501'; END IF;
 IF i.institution_learner_offer_id IS NOT NULL THEN
  IF atlas.current_person_for_private_course_v1() IS DISTINCT FROM p_reviewer THEN
   RAISE EXCEPTION 'Current signed reviewer required' USING ERRCODE='42501';
  END IF;
  PERFORM atlas.require_institution_study_invitation_v1(i);
 ELSE
 -- Same lock order as existing author release/withdrawal. Require current
 -- author write access even for review read in this narrow held contract.
 PERFORM atlas.require_private_course_author_self_v1(i.course_id,true);
 PERFORM 1 FROM atlas.teaching_course_private_study_invitations WHERE invitation_id=i.invitation_id FOR SHARE;
 IF NOT atlas.private_course_study_current_v1(i.course_id,i.learner_person_entity_id)
 THEN RAISE EXCEPTION 'current accepted direct study required' USING ERRCODE='42501'; END IF;
 END IF;
 SELECT * INTO d FROM atlas.teaching_course_private_study_unit_decisions
 WHERE invitation_id=i.invitation_id AND unit_id=a.unit_id ORDER BY event_seq DESC LIMIT 1;
 IF d.decision IS DISTINCT FROM 'allow' OR d.snapshot_id IS DISTINCT FROM a.snapshot_id
 THEN RAISE EXCEPTION 'current released answer edition required' USING ERRCODE='42501'; END IF;
END $$;

COMMIT;
