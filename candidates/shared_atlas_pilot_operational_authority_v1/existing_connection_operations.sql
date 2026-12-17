-- Exact held connection source with narrow pilot branches.
BEGIN;

CREATE OR REPLACE FUNCTION atlas.native_ledger_connection_proposer_current_internal_v1(
 p_org uuid,p_ledger uuid,p_person uuid,p_principal uuid,p_auth uuid
) RETURNS boolean LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path=''
AS $fn$
DECLARE v_primary uuid;
BEGIN
 PERFORM 1 FROM auth.users u JOIN reality.auth_person_bindings b ON b.auth_user_id=u.id
 JOIN reality.entities e ON e.id=b.person_entity_id
 JOIN atlas.principals p ON p.person_id=e.id
 WHERE u.id=p_auth AND u.deleted_at IS NULL AND u.email_confirmed_at IS NOT NULL
 AND NOT coalesce(u.is_anonymous,false) AND (u.banned_until IS NULL OR u.banned_until<=now())
 AND b.binding_state='active' AND b.retired_at IS NULL
 AND e.id=p_person AND e.entity_kind='person' AND e.identity_state='canonical'
 AND p.id=p_principal AND p.status='active'
 FOR SHARE OF u,b,e,p;
 IF NOT FOUND THEN RETURN false; END IF;
 PERFORM 1 FROM atlas.ledger_organization_participations lop
 JOIN atlas.ledgers al ON al.id=lop.ledger_id
 JOIN ledger.ledgers nl ON nl.id=al.id
 JOIN atlas.organizations o ON o.id=lop.organization_id
 WHERE lop.organization_id=p_org AND lop.ledger_id=p_ledger
 AND lop.status='active' AND lop.ended_at IS NULL
 AND lop.participation_kind IN ('governing','operating')
 AND al.status='active' AND nl.ledger_state='active' AND nl.retired_at IS NULL AND o.status='active'
 FOR SHARE OF lop,al,nl,o;
 IF NOT FOUND THEN RETURN false; END IF;
 BEGIN
 SELECT lop.ledger_id INTO STRICT v_primary
 FROM atlas.ledger_organization_participations lop JOIN atlas.ledgers al ON al.id=lop.ledger_id
 WHERE lop.organization_id=p_org AND lop.status='active' AND lop.ended_at IS NULL
 AND lop.participation_kind='governing' AND lop.is_compatibility_primary AND al.status='active'
 FOR SHARE OF lop,al;
 EXCEPTION WHEN no_data_found OR too_many_rows THEN RETURN false;
 END;
 PERFORM 1 FROM ledger.seats s WHERE s.ledger_id=p_ledger AND s.person_entity_id=p_person
 AND s.seat_state='active' AND s.ended_at IS NULL FOR SHARE OF s;
 IF NOT FOUND THEN RETURN false; END IF;
 IF atlas.is_institutional_pilot_routing_internal_v1(p_org,p_ledger) THEN
  PERFORM 1 FROM reality.responsibility_relations rr WHERE rr.id=atlas.pilot_operation_relation_internal_v1(p_org,p_ledger,p_person,'ledger.connection.propose') FOR SHARE;
  RETURN FOUND AND atlas.pilot_operation_relation_internal_v1(p_org,p_ledger,p_person,'ledger.connection.propose') IS NOT NULL;
 END IF;
 PERFORM 1 FROM atlas.principal_ledger_authorities a
 WHERE a.principal_id=p_principal AND a.ledger_id=p_ledger
 AND a.authority_kind='root_governing' AND a.status='active' FOR SHARE OF a;
 IF NOT FOUND THEN RETURN false; END IF;
 PERFORM 1 FROM atlas.principal_ledger_authorities a
 WHERE a.principal_id=p_principal AND a.ledger_id=v_primary
 AND a.authority_kind='root_governing' AND a.status='active' FOR SHARE OF a;
 RETURN FOUND;
END;
$fn$;

CREATE OR REPLACE FUNCTION public.propose_native_ledger_person_connection_self_api_v1(
 p_organization_id uuid,p_ledger_id uuid,p_recipient_person_id uuid,
 p_invite_id uuid,p_terms text,p_expires_at timestamptz
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $fn$
DECLARE v_actor uuid; v_principal uuid; v_row atlas.native_ledger_person_connection_invites%ROWTYPE;
BEGIN
 v_actor:=atlas.native_ledger_connection_actor_internal_v1();
 IF atlas.pilot_or_legacy_work_operation_actor_internal_v1(p_organization_id,p_ledger_id,'ledger.connection.propose',true) IS DISTINCT FROM v_actor THEN
   RAISE EXCEPTION 'Connection unavailable' USING ERRCODE='42501';
 END IF;
 v_principal:=atlas.current_principal_id_v1();
 IF p_invite_id IS NULL OR p_recipient_person_id IS NULL OR p_recipient_person_id=v_actor
 OR p_terms IS NULL OR length(btrim(p_terms)) NOT BETWEEN 12 AND 2000
 OR p_expires_at IS NULL OR p_expires_at<=now() OR p_expires_at>now()+interval '30 days' THEN
   RAISE EXCEPTION 'Exact Person, explicit terms and bounded expiry required' USING ERRCODE='22023';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('native_ledger_person_connection:'||p_ledger_id::text||':'||p_recipient_person_id::text,0));
 IF NOT atlas.native_ledger_connection_proposer_current_internal_v1(
    p_organization_id,p_ledger_id,v_actor,v_principal,auth.uid()) THEN
   RAISE EXCEPTION 'Connection unavailable' USING ERRCODE='42501';
 END IF;
 SELECT * INTO v_row FROM atlas.native_ledger_person_connection_invites i WHERE i.id=p_invite_id FOR UPDATE;
 IF FOUND THEN
   IF v_row.organization_id IS DISTINCT FROM p_organization_id OR v_row.ledger_id IS DISTINCT FROM p_ledger_id
   OR v_row.proposer_person_id IS DISTINCT FROM v_actor OR v_row.proposer_auth_user_id IS DISTINCT FROM auth.uid()
   OR v_row.recipient_person_id IS DISTINCT FROM p_recipient_person_id OR v_row.terms IS DISTINCT FROM btrim(p_terms)
   OR v_row.expires_at IS DISTINCT FROM p_expires_at THEN
     RAISE EXCEPTION 'Connection unavailable' USING ERRCODE='42501';
   END IF;
   RETURN jsonb_build_object('ok',true,'contractVersion','native_ledger_person_connection_v1',
     'inviteId',v_row.id,'state',v_row.state,'idempotent',true,'seatCreated',false);
 END IF;
 -- Already established, exact canonical Person only. No directory search,
 -- Auth provisioning, email matching, employment or subscription.
 IF NOT EXISTS(SELECT 1 FROM reality.entities e JOIN atlas.principals p ON p.person_id=e.id
    JOIN reality.auth_person_bindings b ON b.person_entity_id=e.id
    JOIN auth.users u ON u.id=b.auth_user_id
    WHERE e.id=p_recipient_person_id AND e.entity_kind='person' AND e.identity_state='canonical'
    AND p.status='active' AND b.binding_state='active' AND b.retired_at IS NULL
    AND u.deleted_at IS NULL AND u.email_confirmed_at IS NOT NULL AND NOT coalesce(u.is_anonymous,false)
    AND (u.banned_until IS NULL OR u.banned_until<=now()))
 OR EXISTS(SELECT 1 FROM ledger.seats s WHERE s.ledger_id=p_ledger_id AND s.person_entity_id=p_recipient_person_id
   AND s.seat_state IN ('active','paused'))
 OR EXISTS(SELECT 1 FROM atlas.native_ledger_person_connection_invites i
    WHERE i.ledger_id=p_ledger_id AND i.recipient_person_id=p_recipient_person_id AND i.state='pending' AND i.expires_at>now()) THEN
    RAISE EXCEPTION 'Connection unavailable' USING ERRCODE='42501';
 END IF;
 INSERT INTO atlas.native_ledger_person_connection_invites
 (id,organization_id,ledger_id,proposer_person_id,proposer_principal_id,proposer_auth_user_id,recipient_person_id,terms,expires_at)
 VALUES(p_invite_id,p_organization_id,p_ledger_id,v_actor,v_principal,auth.uid(),p_recipient_person_id,btrim(p_terms),p_expires_at);
 RETURN jsonb_build_object('ok',true,'contractVersion','native_ledger_person_connection_v1',
   'inviteId',p_invite_id,'state','pending','idempotent',false,'seatCreated',false);
END;
$fn$;

CREATE OR REPLACE FUNCTION public.withdraw_native_ledger_person_connection_self_api_v1(
 p_invite_id uuid,p_organization_id uuid,p_ledger_id uuid
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $fn$
DECLARE v_actor uuid; v_row atlas.native_ledger_person_connection_invites%ROWTYPE;
BEGIN
 v_actor:=atlas.native_ledger_connection_actor_internal_v1();
 IF atlas.pilot_or_legacy_work_operation_actor_internal_v1(p_organization_id,p_ledger_id,'ledger.connection.withdraw',true) IS DISTINCT FROM v_actor THEN
   RAISE EXCEPTION 'Connection unavailable' USING ERRCODE='42501';
 END IF;
 SELECT * INTO v_row FROM atlas.native_ledger_person_connection_invites i
 WHERE i.id=p_invite_id AND i.organization_id=p_organization_id AND i.ledger_id=p_ledger_id
 AND i.proposer_person_id=v_actor FOR UPDATE;
 IF NOT FOUND OR v_row.state NOT IN ('pending','withdrawn') THEN
   RAISE EXCEPTION 'Connection unavailable' USING ERRCODE='42501';
 END IF;
 IF v_row.state='pending' THEN
   UPDATE atlas.native_ledger_person_connection_invites SET state='withdrawn',decided_by_person_id=v_actor,
      decided_by_auth_user_id=auth.uid(),decided_at=now() WHERE id=v_row.id;
 END IF;
 RETURN jsonb_build_object('ok',true,'contractVersion','native_ledger_person_connection_v1',
 'inviteId',p_invite_id,'state','withdrawn','seatCreated',false);
END;
$fn$;

COMMIT;
