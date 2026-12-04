-- Held candidate. No deployment or data changes.
CREATE OR REPLACE FUNCTION public.shared_teaching_private_study_recipients_self_api_v1(
 p_course_id uuid,p_offering_id uuid
) RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=pg_catalog
AS $$
DECLARE v_learner_source uuid; v_ledger uuid; v_author uuid; v_items jsonb;
BEGIN
 v_learner_source:=atlas.require_private_course_author_self_v1(p_course_id,true);
 v_author:=atlas.current_person_for_private_course_v1();
 SELECT o.ledger_id INTO v_ledger
 FROM atlas.teaching_course_offerings o
 JOIN atlas.teaching_courses c ON c.id=o.course_id AND c.ledger_id=o.ledger_id
 WHERE o.id=p_offering_id AND o.course_id=v_learner_source AND o.state='open'
 AND c.status='active' AND atlas.teaching_activation_active_v1(o.ledger_id,c.capability_activation_id);
 IF v_ledger IS NULL OR v_author IS NULL THEN
  RAISE EXCEPTION 'Current Course Offering required' USING ERRCODE='42501';
 END IF;
 PERFORM 1 FROM atlas.capability_root_authority_context_self_v1(v_ledger) a
 WHERE a.principal_ledger_authority_id IS NOT NULL;
 IF NOT FOUND THEN RAISE EXCEPTION 'Offering roster authority required' USING ERRCODE='42501'; END IF;

 SELECT coalesce(jsonb_agg(jsonb_build_object('personId',q.person_id,'label',q.label)
  ORDER BY q.label,q.person_id),'[]'::jsonb) INTO v_items FROM (
  SELECT DISTINCT e.id AS person_id,btrim(e.display_name) AS label
  FROM atlas.teaching_enrollments en
  JOIN atlas.people ap ON ap.id=en.person_id AND ap.status='active'
  JOIN atlas.person_canonical_entity_bindings b ON b.person_id=ap.id AND b.binding_state='verified'
  JOIN reality.entities e ON e.id=b.canonical_entity_id AND e.entity_kind='person' AND e.identity_state='canonical'
  WHERE en.offering_id=p_offering_id AND en.ledger_id=v_ledger AND en.state='active'
  AND e.id<>v_author AND length(btrim(e.display_name)) BETWEEN 1 AND 150
  AND NOT EXISTS (SELECT 1 FROM atlas.teaching_course_private_study_invitations i
    WHERE i.course_id=v_learner_source AND i.learner_person_entity_id=e.id)
  ORDER BY label,person_id LIMIT 101
 ) q;
 IF jsonb_array_length(v_items)>100 THEN
  RAISE EXCEPTION 'Offering recipient set exceeds bounded view' USING ERRCODE='54000';
 END IF;
 RETURN jsonb_build_object('contractVersion','private_study_offering_recipients_v1',
  'courseId',v_learner_source,'offeringId',p_offering_id,'items',v_items);
END;
$$;
REVOKE ALL ON FUNCTION public.shared_teaching_private_study_recipients_self_api_v1(uuid,uuid)
 FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.shared_teaching_private_study_recipients_self_api_v1(uuid,uuid)
 TO authenticated;
