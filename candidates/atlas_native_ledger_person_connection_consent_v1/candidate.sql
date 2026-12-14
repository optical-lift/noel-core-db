-- HELD source candidate, not a production migration.
-- A private invitation is evidence of prospective participation, not a Seat,
-- employment, a Work offer, or authority to manage another Person.
BEGIN;
CREATE TABLE atlas.native_ledger_person_connection_invites (
 id uuid PRIMARY KEY,
 organization_id uuid NOT NULL REFERENCES atlas.organizations(id) ON DELETE RESTRICT,
 ledger_id uuid NOT NULL REFERENCES ledger.ledgers(id) ON DELETE RESTRICT,
 proposer_person_id uuid NOT NULL REFERENCES reality.entities(id) ON DELETE RESTRICT,
 proposer_principal_id uuid NOT NULL REFERENCES atlas.principals(id) ON DELETE RESTRICT,
 proposer_auth_user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT,
 recipient_person_id uuid NOT NULL REFERENCES reality.entities(id) ON DELETE RESTRICT,
 terms text NOT NULL CHECK(length(btrim(terms)) BETWEEN 12 AND 2000),
 expires_at timestamptz NOT NULL,
 state text NOT NULL DEFAULT 'pending' CHECK(state IN ('pending','accepted','declined','withdrawn')),
 seat_id uuid REFERENCES ledger.seats(id) ON DELETE RESTRICT,
 decided_by_person_id uuid REFERENCES reality.entities(id) ON DELETE RESTRICT,
 decided_by_auth_user_id uuid REFERENCES auth.users(id) ON DELETE RESTRICT,
 decided_at timestamptz,
 created_at timestamptz NOT NULL DEFAULT now(),
 CHECK(proposer_person_id<>recipient_person_id),
 CHECK(expires_at>created_at),
 CHECK((state='pending' AND decided_at IS NULL AND decided_by_person_id IS NULL
      AND decided_by_auth_user_id IS NULL AND seat_id IS NULL)
    OR (state='accepted' AND decided_at IS NOT NULL AND decided_by_person_id=recipient_person_id
      AND decided_by_auth_user_id IS NOT NULL AND seat_id IS NOT NULL)
    OR (state IN ('declined','withdrawn') AND decided_at IS NOT NULL
      AND decided_by_person_id IS NOT NULL AND decided_by_auth_user_id IS NOT NULL AND seat_id IS NULL))
);
ALTER TABLE atlas.native_ledger_person_connection_invites ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON atlas.native_ledger_person_connection_invites FROM PUBLIC,anon,authenticated,service_role;
CREATE INDEX native_ledger_connection_invite_recipient_v1
 ON atlas.native_ledger_person_connection_invites(recipient_person_id,state,expires_at,id);

-- Signed, confirmed Auth session resolves an existing Person and active
-- Principal container. No identity creation, inferred email match or billing.
CREATE FUNCTION atlas.native_ledger_connection_actor_internal_v1()
RETURNS uuid LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=''
AS $fn$
DECLARE v_uid uuid:=auth.uid(); v_person uuid; v_principal uuid;
BEGIN
 PERFORM atlas.existing_person_claim_signed_actor_v1();
 IF v_uid IS NULL OR NOT EXISTS(SELECT 1 FROM auth.users u WHERE u.id=v_uid
   AND u.deleted_at IS NULL AND u.email_confirmed_at IS NOT NULL
   AND NOT coalesce(u.is_anonymous,false)
   AND (u.banned_until IS NULL OR u.banned_until<=now())) THEN
   RAISE EXCEPTION 'Verified human session required' USING ERRCODE='42501';
 END IF;
 v_person:=atlas.current_person_id_v1(); v_principal:=atlas.current_principal_id_v1();
 IF v_person IS NULL OR v_principal IS NULL OR
   (SELECT count(*) FROM reality.auth_person_bindings b
    WHERE b.auth_user_id=v_uid AND b.binding_state='active' AND b.retired_at IS NULL)<>1 OR
   NOT EXISTS(SELECT 1 FROM atlas.principals p WHERE p.id=v_principal
     AND p.person_id=v_person AND p.status='active') THEN
   RAISE EXCEPTION 'Canonical signed Person and active Principal required' USING ERRCODE='42501';
 END IF;
 RETURN v_person;
END;
$fn$;

-- Revalidate the actual proposer, not the accepting worker's identity, without
-- setting claims or invoking an owner API as the worker. Lock source authority
-- rows so a concurrent change cannot silently authorize this acceptance.
CREATE FUNCTION atlas.native_ledger_connection_proposer_current_internal_v1(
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

CREATE FUNCTION public.propose_native_ledger_person_connection_self_api_v1(
 p_organization_id uuid,p_ledger_id uuid,p_recipient_person_id uuid,
 p_invite_id uuid,p_terms text,p_expires_at timestamptz
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $fn$
DECLARE v_actor uuid; v_principal uuid; v_row atlas.native_ledger_person_connection_invites%ROWTYPE;
BEGIN
 v_actor:=atlas.native_ledger_connection_actor_internal_v1();
 IF atlas.company_work_native_ledger_owner_self_v1(p_organization_id,p_ledger_id) IS DISTINCT FROM v_actor THEN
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

-- Direct invitation encounter only, no broad roster or institution read.
CREATE FUNCTION public.read_native_ledger_person_connection_self_api_v1(p_invite_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $fn$
DECLARE v_actor uuid; v_row atlas.native_ledger_person_connection_invites%ROWTYPE; v_name text;
BEGIN
 v_actor:=atlas.native_ledger_connection_actor_internal_v1();
 SELECT * INTO v_row FROM atlas.native_ledger_person_connection_invites i
 WHERE i.id=p_invite_id AND i.recipient_person_id=v_actor AND i.state='pending' AND i.expires_at>now();
 IF NOT FOUND OR NOT atlas.native_ledger_connection_proposer_current_internal_v1(
 v_row.organization_id,v_row.ledger_id,v_row.proposer_person_id,v_row.proposer_principal_id,v_row.proposer_auth_user_id) THEN
   RAISE EXCEPTION 'Connection unavailable' USING ERRCODE='42501';
 END IF;
 SELECT l.name INTO v_name FROM ledger.ledgers l WHERE l.id=v_row.ledger_id;
 RETURN jsonb_build_object('ok',true,'contractVersion','native_ledger_person_connection_v1',
 'inviteId',v_row.id,'ledgerId',v_row.ledger_id,'ledgerName',v_name,'terms',v_row.terms,
 'expiresAt',v_row.expires_at,'state','pending','employmentInferred',false,
 'assignmentAuthorityInferred',false,'managementAuthorityInferred',false);
END;
$fn$;

CREATE FUNCTION public.respond_native_ledger_person_connection_self_api_v1(
 p_invite_id uuid,p_decision text
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $fn$
DECLARE v_actor uuid; v_row atlas.native_ledger_person_connection_invites%ROWTYPE; v_seat uuid; v_state text;
BEGIN
 v_actor:=atlas.native_ledger_connection_actor_internal_v1();
 IF p_decision IS NULL OR p_decision NOT IN ('accept','decline') THEN
   RAISE EXCEPTION 'Explicit decision required' USING ERRCODE='22023';
 END IF;
 v_state:=CASE WHEN p_decision='accept' THEN 'accepted' ELSE 'declined' END;
 SELECT * INTO v_row FROM atlas.native_ledger_person_connection_invites i
 WHERE i.id=p_invite_id AND i.recipient_person_id=v_actor;
 IF NOT FOUND THEN RAISE EXCEPTION 'Connection unavailable' USING ERRCODE='42501'; END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('native_ledger_person_connection:'||v_row.ledger_id::text||':'||v_actor::text,0));
 SELECT * INTO STRICT v_row FROM atlas.native_ledger_person_connection_invites i
 WHERE i.id=p_invite_id AND i.recipient_person_id=v_actor FOR UPDATE;
 IF v_row.state=v_state AND v_row.decided_by_person_id=v_actor AND v_row.decided_by_auth_user_id=auth.uid() THEN
   IF v_state='accepted' AND NOT EXISTS(SELECT 1 FROM ledger.seats s WHERE s.id=v_row.seat_id
      AND s.ledger_id=v_row.ledger_id AND s.person_entity_id=v_actor AND s.seat_state='active' AND s.ended_at IS NULL) THEN
     RAISE EXCEPTION 'Connection unavailable' USING ERRCODE='42501';
   END IF;
   RETURN jsonb_build_object('ok',true,'contractVersion','native_ledger_person_connection_v1',
     'inviteId',p_invite_id,'state',v_state,'seatId',v_row.seat_id,'idempotent',true,
     'seatCreated',false,'workAssigned',false,'managementAuthorityGranted',false,'employmentCreated',false);
 END IF;
 IF v_row.state<>'pending' OR v_row.expires_at<=now() OR
    NOT atlas.native_ledger_connection_proposer_current_internal_v1(
    v_row.organization_id,v_row.ledger_id,v_row.proposer_person_id,v_row.proposer_principal_id,v_row.proposer_auth_user_id) THEN
   RAISE EXCEPTION 'Connection unavailable' USING ERRCODE='42501';
 END IF;
 IF v_state='accepted' THEN
   IF EXISTS(SELECT 1 FROM ledger.seats s WHERE s.ledger_id=v_row.ledger_id
      AND s.person_entity_id=v_actor AND s.seat_state IN ('active','paused')) THEN
     RAISE EXCEPTION 'Connection unavailable' USING ERRCODE='42501';
   END IF;
   INSERT INTO ledger.seats(ledger_id,person_entity_id,seat_basis)
   VALUES(v_row.ledger_id,v_actor,jsonb_build_object(
      'basisKind','explicit_native_person_connection_consent_v1','invitationId',v_row.id,
      'organizationId',v_row.organization_id,'proposedByPersonId',v_row.proposer_person_id,
      'acceptedByPersonId',v_actor,'acceptedByAuthUserId',auth.uid()))
   RETURNING id INTO v_seat;
 END IF;
 UPDATE atlas.native_ledger_person_connection_invites SET state=v_state,seat_id=v_seat,
   decided_by_person_id=v_actor,decided_by_auth_user_id=auth.uid(),decided_at=now() WHERE id=v_row.id;
 RETURN jsonb_build_object('ok',true,'contractVersion','native_ledger_person_connection_v1',
 'inviteId',p_invite_id,'state',v_state,'seatId',v_seat,'idempotent',false,
 'seatCreated',v_seat IS NOT NULL,'workAssigned',false,'managementAuthorityGranted',false,'employmentCreated',false);
END;
$fn$;

CREATE FUNCTION public.withdraw_native_ledger_person_connection_self_api_v1(
 p_invite_id uuid,p_organization_id uuid,p_ledger_id uuid
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $fn$
DECLARE v_actor uuid; v_row atlas.native_ledger_person_connection_invites%ROWTYPE;
BEGIN
 v_actor:=atlas.native_ledger_connection_actor_internal_v1();
 IF atlas.company_work_native_ledger_owner_self_v1(p_organization_id,p_ledger_id) IS DISTINCT FROM v_actor THEN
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
REVOKE ALL ON FUNCTION atlas.native_ledger_connection_actor_internal_v1() FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION atlas.native_ledger_connection_proposer_current_internal_v1(uuid,uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.propose_native_ledger_person_connection_self_api_v1(uuid,uuid,uuid,uuid,text,timestamptz) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.read_native_ledger_person_connection_self_api_v1(uuid) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.respond_native_ledger_person_connection_self_api_v1(uuid,text) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.withdraw_native_ledger_person_connection_self_api_v1(uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.propose_native_ledger_person_connection_self_api_v1(uuid,uuid,uuid,uuid,text,timestamptz) TO authenticated;
GRANT EXECUTE ON FUNCTION public.read_native_ledger_person_connection_self_api_v1(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.respond_native_ledger_person_connection_self_api_v1(uuid,text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.withdraw_native_ledger_person_connection_self_api_v1(uuid,uuid,uuid) TO authenticated;
-- Recipient-only discovery from the actual signed Person, not a directory.
-- Return at most one current actionable invitation so the notebook can
-- serialize encounters. No terms are disclosed until exact-case review.
CREATE FUNCTION public.next_native_ledger_person_connection_self_api_v1()
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $fn$
DECLARE v_actor uuid; v_row atlas.native_ledger_person_connection_invites%ROWTYPE;
 v_inviter text; v_organization text; v_ledger text;
BEGIN
 v_actor:=atlas.native_ledger_connection_actor_internal_v1();
 FOR v_row IN SELECT i.* FROM atlas.native_ledger_person_connection_invites i
 WHERE i.recipient_person_id=v_actor AND i.state='pending' AND i.expires_at>clock_timestamp()
 ORDER BY i.created_at,i.id
 LOOP
   -- Re-read exact pending evidence under lock before projecting.
   PERFORM 1 FROM atlas.native_ledger_person_connection_invites i
   WHERE i.id=v_row.id AND i.recipient_person_id=v_actor AND i.state='pending'
   AND i.expires_at>clock_timestamp() FOR SHARE;
   IF NOT FOUND THEN CONTINUE; END IF;
   IF NOT atlas.native_ledger_connection_proposer_current_internal_v1(
      v_row.organization_id,v_row.ledger_id,v_row.proposer_person_id,
      v_row.proposer_principal_id,v_row.proposer_auth_user_id) THEN CONTINUE; END IF;
   IF EXISTS(SELECT 1 FROM ledger.seats s WHERE s.ledger_id=v_row.ledger_id
      AND s.person_entity_id=v_actor AND s.seat_state IN ('active','paused')) THEN CONTINUE; END IF;
   SELECT e.display_name,o.name,l.name INTO STRICT v_inviter,v_organization,v_ledger
   FROM reality.entities e CROSS JOIN atlas.organizations o CROSS JOIN ledger.ledgers l
   WHERE e.id=v_row.proposer_person_id AND o.id=v_row.organization_id AND l.id=v_row.ledger_id;
   IF v_row.expires_at<=clock_timestamp() THEN CONTINUE; END IF;
   RETURN jsonb_build_object('ok',true,'contractVersion','native_ledger_connection_discovery_v1',
     'state','pending','invitation',jsonb_build_object('inviteId',v_row.id,
       'inviterName',v_inviter,'organizationName',v_organization,'ledgerName',v_ledger,
       'expiresAt',v_row.expires_at));
 END LOOP;
 RETURN jsonb_build_object('ok',true,'contractVersion','native_ledger_connection_discovery_v1',
   'state','none','invitation',null);
END;
$fn$;
REVOKE ALL ON FUNCTION public.next_native_ledger_person_connection_self_api_v1() FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.next_native_ledger_person_connection_self_api_v1() TO authenticated;
COMMIT;
