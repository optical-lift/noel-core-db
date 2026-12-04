-- Held follow-on. Requires exact U1 account-context source and edition-rights source.
-- Receipt discovery is not an Offering, Teaching license, or delivery permission.
CREATE FUNCTION public.shared_teaching_institution_delivery_right_receipts_self_api_v1(
 p_course_id uuid,p_ledger_id uuid,p_after_id uuid DEFAULT NULL,p_scope text DEFAULT NULL
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE
 v_person uuid; v_personal boolean; v_account jsonb; v_scope record; v_canonical uuid; v_binding uuid; v_items jsonb;
BEGIN
 v_person:=atlas.current_person_for_private_course_v1();
 IF p_course_id IS NULL OR p_ledger_id IS NULL THEN
  RAISE EXCEPTION 'Exact Course and Ledger required' USING ERRCODE='22023';
 END IF;

 SELECT EXISTS(SELECT 1 FROM atlas.teaching_courses c
  WHERE c.id=p_course_id AND c.ledger_id IS NULL AND c.created_by_person_entity_id=v_person)
 INTO v_personal;
 IF p_scope IS NOT NULL AND p_scope NOT IN ('author','institution') THEN
  RAISE EXCEPTION 'Exact receipt scope required' USING ERRCODE='22023';
 END IF;
 IF p_scope='author' AND NOT v_personal THEN
  RAISE EXCEPTION 'Original author scope required' USING ERRCODE='42501';
 END IF;
 IF p_scope='institution' THEN v_personal:=false; END IF;
 IF NOT v_personal THEN
  SELECT * INTO STRICT v_scope FROM atlas.resolve_titus_delivery_ledger_v1(p_ledger_id);
  v_canonical:=v_scope.canonical_ledger_id; v_binding:=v_scope.ledger_binding_id;
  v_account:=titus.require_current_account_context_self_v1('institution',v_scope.canonical_ledger_id);
  IF v_account->>'kind' IS DISTINCT FROM 'institution'
   OR v_account->>'ledgerId' IS DISTINCT FROM v_scope.canonical_ledger_id::text
   OR v_account->>'personId' IS DISTINCT FROM v_person::text
   OR v_account->>'institutionId' IS DISTINCT FROM v_scope.institution_entity_id::text
  THEN RAISE EXCEPTION 'Exact current Titus institutional account required' USING ERRCODE='42501'; END IF;
  PERFORM 1 FROM atlas.capability_root_authority_context_self_v1(p_ledger_id) a
  JOIN atlas.person_canonical_entity_bindings b ON b.person_id=a.person_id
   AND b.canonical_entity_id=v_person AND b.binding_state='verified'
  WHERE a.principal_ledger_authority_id IS NOT NULL;
  IF NOT FOUND THEN RAISE EXCEPTION 'Exact current Ledger authority required' USING ERRCODE='42501'; END IF;
 END IF;

 SELECT coalesce(jsonb_agg(jsonb_build_object(
   'agreementId',r.id,'courseVersionId',r.course_version_id,
   'recordedState',CASE WHEN r.revoked_at IS NOT NULL THEN 'revoked'
                        WHEN r.accepted_at IS NOT NULL THEN 'accepted' ELSE 'offered' END,
   'offeredAt',r.offered_at,'acceptedAt',r.accepted_at,'revokedAt',r.revoked_at
 ) ORDER BY r.id),'[]'::jsonb) INTO v_items
 FROM (
  SELECT d.id,d.course_version_id,d.offered_at,d.accepted_at,d.revoked_at
  FROM atlas.teaching_course_institution_delivery_rights d
  WHERE d.course_id=p_course_id AND d.ledger_id=p_ledger_id
    AND (NOT v_personal OR d.author_person_id=v_person)
    AND (v_personal OR d.accepted_at IS NULL OR
      (d.accepted_canonical_ledger_id,d.accepted_ledger_binding_id)=
      (v_canonical,v_binding))
    AND (p_after_id IS NULL OR d.id>p_after_id)
  ORDER BY d.id LIMIT 51
 ) r;
 RETURN jsonb_build_object(
  'contractVersion','institution_delivery_right_receipts_v1',
  'scope',CASE WHEN v_personal THEN 'author' ELSE 'institution' END,
  'courseId',p_course_id,'ledgerId',p_ledger_id,
  'items',CASE WHEN jsonb_array_length(v_items)=51 THEN v_items - 50 ELSE v_items END,
  'nextAfterId',CASE WHEN jsonb_array_length(v_items)=51 THEN v_items->49->'agreementId' END
 );
END $$;
REVOKE ALL ON FUNCTION public.shared_teaching_institution_delivery_right_receipts_self_api_v1(uuid,uuid,uuid,text)
 FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.shared_teaching_institution_delivery_right_receipts_self_api_v1(uuid,uuid,uuid,text)
 TO authenticated;
