-- Held source. Bilateral, edition-specific custody relationship only.
CREATE TABLE atlas.teaching_course_institution_delivery_rights (
 id uuid PRIMARY KEY,
 course_id uuid NOT NULL,
 course_version_id uuid NOT NULL REFERENCES atlas.teaching_course_version_curriculum_snapshots(course_version_id),
 ledger_id uuid NOT NULL REFERENCES atlas.ledgers(id),
 author_person_id uuid NOT NULL REFERENCES reality.entities(id),
 accepted_by_person_id uuid REFERENCES reality.entities(id),
 accepted_authority_id uuid REFERENCES atlas.principal_ledger_authorities(id),
 accepted_canonical_ledger_id uuid REFERENCES ledger.ledgers(id),
 accepted_ledger_binding_id uuid REFERENCES compatibility.legacy_bindings(id),
 revoked_by_person_id uuid REFERENCES reality.entities(id),
 offered_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 accepted_at timestamptz,
 revoked_at timestamptz,
 FOREIGN KEY (course_id, course_version_id) REFERENCES atlas.teaching_course_versions(course_id,id),
 CHECK ((accepted_at IS NULL AND accepted_by_person_id IS NULL AND accepted_authority_id IS NULL) OR
        (accepted_at IS NOT NULL AND accepted_by_person_id IS NOT NULL AND accepted_authority_id IS NOT NULL)),
 CHECK ((accepted_at IS NOT NULL) = (accepted_canonical_ledger_id IS NOT NULL)),
 CHECK ((accepted_at IS NOT NULL) = (accepted_ledger_binding_id IS NOT NULL)),
 CHECK (accepted_by_person_id IS DISTINCT FROM author_person_id),
 CHECK ((revoked_at IS NULL AND revoked_by_person_id IS NULL) OR
        (revoked_at IS NOT NULL AND revoked_by_person_id IS NOT NULL))
);
ALTER TABLE atlas.teaching_course_institution_delivery_rights ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON atlas.teaching_course_institution_delivery_rights FROM PUBLIC, anon, authenticated, service_role;

CREATE FUNCTION public.shared_teaching_institution_delivery_right_offer_self_api_v1(
 p_agreement_id uuid,p_course_id uuid,p_course_version_id uuid,p_ledger_id uuid
) RETURNS uuid LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE v_author uuid; v_right atlas.teaching_course_institution_delivery_rights%ROWTYPE;
BEGIN
 PERFORM atlas.require_private_course_author_self_v1(p_course_id,true);
 v_author:=atlas.current_person_for_private_course_v1();
 IF p_agreement_id IS NULL OR NOT EXISTS(
  SELECT 1 FROM atlas.teaching_courses c
  JOIN atlas.teaching_course_version_curriculum_snapshots s ON s.course_id=c.id
  JOIN atlas.ledgers l ON l.id=p_ledger_id AND l.status='active'
  WHERE c.id=p_course_id AND c.created_by_person_entity_id=v_author AND c.ledger_id IS NULL
    AND s.course_version_id=p_course_version_id AND s.sealed_by_person_entity_id=v_author
 ) THEN RAISE EXCEPTION 'Exact sealed Person Course edition and active Ledger required' USING ERRCODE='42501'; END IF;
 INSERT INTO atlas.teaching_course_institution_delivery_rights(id,course_id,course_version_id,ledger_id,author_person_id)
 VALUES(p_agreement_id,p_course_id,p_course_version_id,p_ledger_id,v_author) ON CONFLICT (id) DO NOTHING;
 SELECT * INTO STRICT v_right FROM atlas.teaching_course_institution_delivery_rights WHERE id=p_agreement_id;
 IF (v_right.course_id,v_right.course_version_id,v_right.ledger_id,v_right.author_person_id)
    IS DISTINCT FROM (p_course_id,p_course_version_id,p_ledger_id,v_author)
 THEN RAISE EXCEPTION 'Agreement request does not match' USING ERRCODE='42501'; END IF;
 RETURN v_right.id;
END $$;

CREATE FUNCTION public.shared_teaching_institution_delivery_right_decide_self_api_v1(
 p_agreement_id uuid,p_decision text
) RETURNS uuid LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE v_actor uuid; v_authority uuid; v_context jsonb; v_scope record; v_right atlas.teaching_course_institution_delivery_rights%ROWTYPE;
BEGIN
 v_actor:=atlas.current_person_for_private_course_v1();
 IF p_decision IS NULL OR p_decision NOT IN ('accept','revoke') THEN
  RAISE EXCEPTION 'Exact agreement decision required' USING ERRCODE='22023';
 END IF;
 SELECT * INTO v_right FROM atlas.teaching_course_institution_delivery_rights WHERE id=p_agreement_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Agreement unavailable' USING ERRCODE='42501'; END IF;
 IF p_decision='accept' OR v_actor<>v_right.author_person_id THEN
  SELECT * INTO STRICT v_scope FROM atlas.resolve_titus_delivery_ledger_v1(v_right.ledger_id);
  v_context:=titus.require_current_account_context_self_v1('institution',v_scope.canonical_ledger_id);
  IF v_context->>'personId' IS DISTINCT FROM v_actor::text
   OR v_context->>'ledgerId' IS DISTINCT FROM v_scope.canonical_ledger_id::text
   OR v_context->>'institutionId' IS DISTINCT FROM v_scope.institution_entity_id::text
  THEN RAISE EXCEPTION 'Exact current Titus institutional account required' USING ERRCODE='42501'; END IF;
  SELECT a.principal_ledger_authority_id INTO v_authority
  FROM atlas.capability_root_authority_context_self_v1(v_right.ledger_id) a
  JOIN atlas.person_canonical_entity_bindings b ON b.person_id=a.person_id
   AND b.canonical_entity_id=v_actor AND b.binding_state='verified';
  IF v_authority IS NULL THEN RAISE EXCEPTION 'Current scoped Ledger administrator required' USING ERRCODE='42501'; END IF;
 END IF;
 IF p_decision='accept' THEN
  IF v_actor=v_right.author_person_id OR v_right.revoked_at IS NOT NULL OR NOT EXISTS(
   SELECT 1 FROM atlas.teaching_courses c WHERE c.id=v_right.course_id AND c.status='active'
    AND c.ledger_id IS NULL AND c.created_by_person_entity_id=v_right.author_person_id
  ) THEN RAISE EXCEPTION 'Current agreement requires independent acceptance' USING ERRCODE='42501'; END IF;
  IF v_right.accepted_at IS NOT NULL THEN
   IF (v_actor,v_authority,v_scope.canonical_ledger_id,v_scope.ledger_binding_id) IS DISTINCT FROM
      (v_right.accepted_by_person_id,v_right.accepted_authority_id,v_right.accepted_canonical_ledger_id,v_right.accepted_ledger_binding_id)
   THEN RAISE EXCEPTION 'Agreement was accepted by another administrator' USING ERRCODE='42501'; END IF;
  ELSE
   UPDATE atlas.teaching_course_institution_delivery_rights
   SET accepted_at=clock_timestamp(),accepted_by_person_id=v_actor,accepted_authority_id=v_authority,
       accepted_canonical_ledger_id=v_scope.canonical_ledger_id,accepted_ledger_binding_id=v_scope.ledger_binding_id
   WHERE id=v_right.id;
  END IF;
 ELSIF v_right.revoked_at IS NULL THEN
  UPDATE atlas.teaching_course_institution_delivery_rights
  SET revoked_at=clock_timestamp(),revoked_by_person_id=v_actor WHERE id=v_right.id;
 END IF;
 RETURN v_right.id;
END $$;
REVOKE ALL ON FUNCTION public.shared_teaching_institution_delivery_right_offer_self_api_v1(uuid,uuid,uuid,uuid),
 public.shared_teaching_institution_delivery_right_decide_self_api_v1(uuid,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.shared_teaching_institution_delivery_right_offer_self_api_v1(uuid,uuid,uuid,uuid),
 public.shared_teaching_institution_delivery_right_decide_self_api_v1(uuid,text) TO authenticated;
