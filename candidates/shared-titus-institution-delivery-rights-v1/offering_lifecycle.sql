CREATE FUNCTION atlas.require_titus_delivery_ledger_self_v1(p_ledger_id uuid)
RETURNS TABLE(person_id uuid,principal_id uuid)
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE v_actor uuid; v_context jsonb; v_scope record;
BEGIN
 v_actor:=atlas.current_person_for_private_course_v1();
 SELECT * INTO STRICT v_scope FROM atlas.resolve_titus_delivery_ledger_v1(p_ledger_id);
 v_context:=titus.require_current_account_context_self_v1('institution',v_scope.canonical_ledger_id);
 IF v_context->>'personId' IS DISTINCT FROM v_actor::text
 OR v_context->>'ledgerId' IS DISTINCT FROM v_scope.canonical_ledger_id::text
 OR v_context->>'institutionId' IS DISTINCT FROM v_scope.institution_entity_id::text
 THEN RAISE EXCEPTION 'Exact current Titus institutional account required' USING ERRCODE='42501'; END IF;
 RETURN QUERY SELECT a.person_id,a.principal_id
 FROM atlas.capability_root_authority_context_self_v1(p_ledger_id) a
 JOIN atlas.person_canonical_entity_bindings b ON b.person_id=a.person_id
  AND b.canonical_entity_id=v_actor AND b.binding_state='verified'
 WHERE a.principal_ledger_authority_id IS NOT NULL;
 IF NOT FOUND THEN RAISE EXCEPTION 'Exact Ledger root authority required' USING ERRCODE='42501'; END IF;
END $$;
REVOKE ALL ON FUNCTION atlas.require_titus_delivery_ledger_self_v1(uuid) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION atlas.require_current_titus_delivery_right_v1(p_right uuid)
RETURNS atlas.teaching_course_institution_delivery_rights
LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE r atlas.teaching_course_institution_delivery_rights%ROWTYPE; v_activations uuid[]; v_scope record;
BEGIN
 SELECT * INTO r FROM atlas.teaching_course_institution_delivery_rights WHERE id=p_right FOR SHARE;
 IF NOT FOUND OR r.accepted_at IS NULL OR r.revoked_at IS NOT NULL THEN
  RAISE EXCEPTION 'Exact accepted delivery right required' USING ERRCODE='42501';
 END IF;
 SELECT * INTO STRICT v_scope FROM atlas.resolve_titus_delivery_ledger_v1(r.ledger_id);
 IF (r.accepted_canonical_ledger_id,r.accepted_ledger_binding_id) IS DISTINCT FROM
    (v_scope.canonical_ledger_id,v_scope.ledger_binding_id) THEN
  RAISE EXCEPTION 'Accepted Ledger correspondence changed' USING ERRCODE='42501';
 END IF;
 SELECT array_agg(a.id) INTO v_activations FROM (
  SELECT ca.id FROM atlas.capability_activations ca
  WHERE ca.ledger_id=r.ledger_id AND ca.capability_key='teaching'
    AND ca.capability_version=1 AND ca.state='active'
    AND atlas.teaching_activation_active_v1(r.ledger_id,ca.id)
  FOR SHARE
 ) a;
 IF cardinality(v_activations) IS DISTINCT FROM 1 OR NOT EXISTS(
  SELECT 1 FROM atlas.teaching_courses c WHERE c.id=r.course_id AND c.ledger_id IS NULL
   AND c.created_by_person_entity_id=r.author_person_id AND c.status='active'
 ) THEN RAISE EXCEPTION 'Current exact Ledger Teaching activation and Person Course required' USING ERRCODE='42501'; END IF;
 RETURN r;
END $$;
REVOKE ALL ON FUNCTION atlas.require_current_titus_delivery_right_v1(uuid) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION public.shared_teaching_institution_offering_create_self_api_v1(p_offering_id uuid,p_delivery_right_id uuid)
RETURNS uuid LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE r atlas.teaching_course_institution_delivery_rights%ROWTYPE; v_person uuid; v_principal uuid;
 o atlas.teaching_course_offerings%ROWTYPE;
BEGIN
 r:=atlas.require_current_titus_delivery_right_v1(p_delivery_right_id);
 SELECT a.person_id,a.principal_id INTO STRICT v_person,v_principal
 FROM atlas.require_titus_delivery_ledger_self_v1(r.ledger_id) a;
 INSERT INTO atlas.teaching_course_offerings(id,ledger_id,course_id,course_version_id,state,delivery_mode,
  created_by_person_id,created_by_principal_id,institution_delivery_right_id)
 VALUES(p_offering_id,r.ledger_id,r.course_id,r.course_version_id,'draft','cohort',v_person,v_principal,r.id)
 ON CONFLICT(id) DO NOTHING;
 SELECT * INTO STRICT o FROM atlas.teaching_course_offerings WHERE id=p_offering_id;
 IF (o.institution_delivery_right_id,o.created_by_person_id,o.created_by_principal_id)
 IS DISTINCT FROM (r.id,v_person,v_principal)
 THEN RAISE EXCEPTION 'Offering request does not match' USING ERRCODE='42501'; END IF;
 RETURN o.id;
END $$;

CREATE FUNCTION public.shared_teaching_institution_offering_decide_self_api_v1(p_offering_id uuid,p_state text)
RETURNS uuid LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=pg_catalog AS $$
DECLARE o atlas.teaching_course_offerings%ROWTYPE;
BEGIN
 IF p_state IS NULL OR p_state NOT IN ('open','closed','retired') THEN
  RAISE EXCEPTION 'Exact Offering decision required' USING ERRCODE='22023';
 END IF;
 SELECT * INTO o FROM atlas.teaching_course_offerings WHERE id=p_offering_id FOR UPDATE;
 IF NOT FOUND OR o.institution_delivery_right_id IS NULL THEN
  RAISE EXCEPTION 'Institutional Offering required' USING ERRCODE='42501';
 END IF;
 PERFORM 1 FROM atlas.require_titus_delivery_ledger_self_v1(o.ledger_id);
 IF p_state='open' THEN PERFORM atlas.require_current_titus_delivery_right_v1(o.institution_delivery_right_id); END IF;
 IF p_state<>o.state THEN
  UPDATE atlas.teaching_course_offerings
  SET state=p_state,updated_at=clock_timestamp(),
   opened_at=CASE WHEN p_state='open' THEN clock_timestamp() ELSE opened_at END,
   closed_at=CASE WHEN p_state='closed' THEN clock_timestamp() ELSE closed_at END,
   retired_at=CASE WHEN p_state='retired' THEN clock_timestamp() ELSE retired_at END
  WHERE id=o.id;
 END IF;
 RETURN o.id;
END $$;
REVOKE ALL ON FUNCTION public.shared_teaching_institution_offering_create_self_api_v1(uuid,uuid),
 public.shared_teaching_institution_offering_decide_self_api_v1(uuid,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.shared_teaching_institution_offering_create_self_api_v1(uuid,uuid),
 public.shared_teaching_institution_offering_decide_self_api_v1(uuid,text) TO authenticated;

CREATE OR REPLACE FUNCTION atlas.guard_teaching_course_offering_update_v1()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'atlas'
AS $function$
declare v_course atlas.teaching_courses%rowtype;
begin
  if old.ledger_id is distinct from new.ledger_id
     or old.course_id is distinct from new.course_id
     or old.course_version_id is distinct from new.course_version_id
     or old.created_by_person_id is distinct from new.created_by_person_id
     or old.created_by_principal_id is distinct from new.created_by_principal_id
     or old.created_at is distinct from new.created_at then
    raise exception 'Teaching Course Offering identity/version custody is immutable.' using errcode='55000';
  end if;
  if old.state='retired' and new.state<>'retired' then
    raise exception 'Retired Teaching Course Offering is terminal.' using errcode='55000';
  end if;
  if old.state<>new.state and not (
    (old.state='draft' and new.state in ('open','retired')) or
    (old.state='open' and new.state in ('closed','retired')) or
    (old.state='closed' and new.state='retired')
  ) then
    raise exception 'Illegal Teaching Course Offering state transition.' using errcode='23514';
  end if;
  if old.state<>new.state and new.state='open' and new.institution_delivery_right_id is null then
    select * into v_course from atlas.teaching_courses where id=new.course_id;
    if v_course.id is null or v_course.status<>'active' or not atlas.teaching_activation_active_v1(new.ledger_id,v_course.capability_activation_id) then
      raise exception 'Active Course and active Teaching capability required to open Offering.' using errcode='23514';
    end if;
  end if;
  return new;
end;
$function$;
