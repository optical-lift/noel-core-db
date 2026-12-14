-- HELD SOURCE ONLY. Operate on the already activated pilot, not a new root.
BEGIN;
CREATE FUNCTION atlas.is_institutional_pilot_routing_internal_v1(p_org uuid,p_ledger uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path=''
AS $fn$
 SELECT EXISTS(SELECT 1 FROM atlas.institutional_pilot_activation_reviews r
 WHERE r.activated_ledger_id=p_ledger OR r.routing_organization_id=p_org);
$fn$;

-- Canonical independently adjudicated responsibility, scoped to exact case,
-- subject, boundary, Ledger and routing organization. No automatic grant.
CREATE FUNCTION atlas.pilot_operation_relation_internal_v1(p_org uuid,p_ledger uuid,p_person uuid,p_operation text)
RETURNS uuid LANGUAGE sql STABLE SECURITY DEFINER SET search_path=''
AS $fn$
 SELECT reality.resolve_responsibility_relation_v1(p_person,'institutional_pilot_operations',p_operation,
 'entity',c.pilot_subject_entity_id,NULL,jsonb_build_object('implementationCaseId',c.id,'boundaryKey',c.pilot_boundary_key,
 'ledgerId',p_ledger,'organizationId',p_org))
 FROM atlas.institutional_pilot_activation_reviews r
 JOIN atlas.implementation_cases c ON c.id=r.implementation_case_id
 JOIN ledger.ledgers nl ON nl.id=r.activated_ledger_id AND nl.subject_entity_id=c.pilot_subject_entity_id
 JOIN atlas.ledgers al ON al.id=nl.id AND al.organization_id=p_org AND al.status='active'
 JOIN atlas.organizations o ON o.id=r.routing_organization_id AND o.status='active'
 JOIN atlas.ledger_organization_participations lop ON lop.ledger_id=nl.id AND lop.organization_id=o.id
 AND lop.participation_kind='governing' AND lop.is_compatibility_primary AND lop.status='active' AND lop.ended_at IS NULL
 WHERE r.activated_ledger_id=p_ledger AND r.routing_organization_id=p_org
 AND r.sponsor_decision='accepted' AND r.withdrawn_at IS NULL AND c.state='partially_active'
 AND c.pilot_sponsor_person_id=p_person AND nl.ledger_state='active' AND nl.retired_at IS NULL
 AND EXISTS(SELECT 1 FROM reality.auth_person_bindings b JOIN auth.users u ON u.id=b.auth_user_id
  WHERE b.person_entity_id=p_person AND b.binding_state='active' AND b.retired_at IS NULL
  AND u.deleted_at IS NULL AND u.email_confirmed_at IS NOT NULL AND NOT coalesce(u.is_anonymous,false)
  AND (u.banned_until IS NULL OR u.banned_until<=now()))
 AND atlas.person_has_native_ledger_connection_v1(p_org,p_ledger,p_person)
 AND p_operation IN ('ledger.connection.propose','ledger.connection.withdraw','work.standing.propose','work.standing.revoke',
 'work.create','work.assign','work.read','work.comment.read','work.comment.write','work.result.read')
 LIMIT 1;
$fn$;

-- Existing nonpilot paths retain their original resolver; neither the legacy
-- owner helper nor root-authority rows are changed by this pilot.
CREATE FUNCTION atlas.pilot_or_legacy_work_operation_actor_internal_v1(p_org uuid,p_ledger uuid,p_operation text,p_lock boolean DEFAULT false)
RETURNS uuid LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=''
AS $fn$
DECLARE v_actor uuid; v_relation uuid; v_auth uuid;
BEGIN
 IF NOT atlas.is_institutional_pilot_routing_internal_v1(p_org,p_ledger) THEN
  RETURN atlas.company_work_native_ledger_owner_self_v1(p_org,p_ledger);
 END IF;
 v_auth:=atlas.existing_person_claim_signed_actor_v1();
 v_actor:=atlas.current_person_id_v1();
 IF v_actor IS NULL THEN RAISE EXCEPTION 'Pilot operation unavailable' USING ERRCODE='42501'; END IF;
 IF p_lock THEN
  IF NOT atlas.institutional_pilot_actor_current_internal_v1(v_auth,v_actor) THEN
   RAISE EXCEPTION 'Pilot operation unavailable' USING ERRCODE='42501'; END IF;
 ELSE
  IF (SELECT count(*) FROM reality.auth_person_bindings b WHERE b.auth_user_id=v_auth
   AND b.binding_state='active' AND b.retired_at IS NULL)<>1 THEN
   RAISE EXCEPTION 'Pilot operation unavailable' USING ERRCODE='42501'; END IF;
 END IF;
 v_relation:=atlas.pilot_operation_relation_internal_v1(p_org,p_ledger,v_actor,p_operation);
 IF v_relation IS NULL THEN RAISE EXCEPTION 'Pilot operation unavailable' USING ERRCODE='42501'; END IF;
 IF p_lock THEN
  PERFORM 1 FROM reality.responsibility_relations rr WHERE rr.id=v_relation FOR SHARE;
  PERFORM 1 FROM atlas.institutional_pilot_activation_reviews r JOIN atlas.implementation_cases c ON c.id=r.implementation_case_id
  JOIN ledger.ledgers l ON l.id=r.activated_ledger_id
  JOIN ledger.seats s ON s.ledger_id=l.id AND s.person_entity_id=v_actor AND s.seat_state='active' AND s.ended_at IS NULL
  JOIN atlas.ledger_organization_participations lop ON lop.ledger_id=l.id AND lop.organization_id=r.routing_organization_id
  JOIN atlas.ledgers al ON al.id=l.id JOIN atlas.organizations o ON o.id=r.routing_organization_id
  WHERE r.activated_ledger_id=p_ledger AND r.routing_organization_id=p_org
  FOR SHARE OF r,c,l,s,lop,al,o;
  IF NOT FOUND OR atlas.pilot_operation_relation_internal_v1(p_org,p_ledger,v_actor,p_operation) IS DISTINCT FROM v_relation
  THEN RAISE EXCEPTION 'Pilot operation unavailable' USING ERRCODE='42501'; END IF;
 END IF;
 RETURN v_actor;
END;
$fn$;
REVOKE ALL ON FUNCTION atlas.is_institutional_pilot_routing_internal_v1(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION atlas.pilot_operation_relation_internal_v1(uuid,uuid,uuid,text) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION atlas.pilot_or_legacy_work_operation_actor_internal_v1(uuid,uuid,text,boolean) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION atlas.pilot_standing_issuer_current_internal_v1(p_org uuid,p_ledger uuid,p_person uuid,p_lock boolean DEFAULT false)
RETURNS boolean LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=''
AS $fn$
DECLARE v_relation uuid;
BEGIN
 IF NOT atlas.is_institutional_pilot_routing_internal_v1(p_org,p_ledger) THEN RETURN true; END IF;
 v_relation:=atlas.pilot_operation_relation_internal_v1(p_org,p_ledger,p_person,'work.standing.propose');
 IF v_relation IS NULL THEN RETURN false; END IF;
 IF p_lock THEN
  PERFORM 1 FROM reality.responsibility_relations rr WHERE rr.id=v_relation FOR SHARE;
  IF NOT FOUND THEN RETURN false; END IF;
 END IF;
 RETURN atlas.pilot_operation_relation_internal_v1(p_org,p_ledger,p_person,'work.standing.propose') IS NOT DISTINCT FROM v_relation;
END;
$fn$;
REVOKE ALL ON FUNCTION atlas.pilot_standing_issuer_current_internal_v1(uuid,uuid,uuid,boolean) FROM PUBLIC,anon,authenticated,service_role;
-- Read-only exact live-session predicate for existing recipient projections.
CREATE FUNCTION atlas.pilot_signed_session_current_internal_v1()
RETURNS boolean LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=''
AS $fn$
BEGIN
 PERFORM atlas.existing_person_claim_signed_actor_v1();
 RETURN true;
EXCEPTION WHEN SQLSTATE '42501' THEN RETURN false;
END;
$fn$;
REVOKE ALL ON FUNCTION atlas.pilot_signed_session_current_internal_v1() FROM PUBLIC,anon,authenticated,service_role;
COMMIT;
