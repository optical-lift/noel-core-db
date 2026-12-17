-- Held sender-side encounter, exact pilot only. No directory or account lookup.
BEGIN;
CREATE FUNCTION public.read_institutional_pilot_connection_management_self_api_v1(p_organization_id uuid,p_ledger_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=''
AS $fn$
DECLARE v_actor uuid; v_propose boolean; v_withdraw boolean; v_standing boolean; v_revoke boolean; v_items jsonb;
BEGIN
 IF NOT atlas.is_institutional_pilot_routing_internal_v1(p_organization_id,p_ledger_id) THEN
  RAISE EXCEPTION 'Pilot management unavailable' USING ERRCODE='42501'; END IF;
 PERFORM atlas.existing_person_claim_signed_actor_v1();
 v_actor:=atlas.current_person_id_v1();
 v_propose:=atlas.pilot_operation_relation_internal_v1(p_organization_id,p_ledger_id,v_actor,'ledger.connection.propose') IS NOT NULL;
 v_withdraw:=atlas.pilot_operation_relation_internal_v1(p_organization_id,p_ledger_id,v_actor,'ledger.connection.withdraw') IS NOT NULL;
 v_standing:=atlas.pilot_operation_relation_internal_v1(p_organization_id,p_ledger_id,v_actor,'work.standing.propose') IS NOT NULL;
 v_revoke:=atlas.pilot_operation_relation_internal_v1(p_organization_id,p_ledger_id,v_actor,'work.standing.revoke') IS NOT NULL;
 IF NOT(v_propose OR v_withdraw OR v_standing OR v_revoke) THEN
  RAISE EXCEPTION 'Pilot management unavailable' USING ERRCODE='42501'; END IF;
 -- Only this actor's existing pending, unexpired proposals. No arbitrary
 -- recipient identity discovery and no private contact or Auth data.
 SELECT coalesce(jsonb_agg(jsonb_build_object('inviteId',i.id,'recipientPersonId',i.recipient_person_id,
  'recipientName',e.display_name,'terms',i.terms,'expiresAt',i.expires_at,'state',i.state)
  ORDER BY i.created_at,i.id),'[]'::jsonb) INTO v_items
 FROM atlas.native_ledger_person_connection_invites i JOIN reality.entities e ON e.id=i.recipient_person_id
 WHERE (v_propose OR v_withdraw) AND i.organization_id=p_organization_id AND i.ledger_id=p_ledger_id
 AND i.proposer_person_id=v_actor AND i.state='pending' AND i.expires_at>now()
 AND e.entity_kind='person' AND e.identity_state='canonical';
 RETURN jsonb_build_object('ok',true,'contractVersion','institutional_pilot_connection_management_v1',
 'organizationId',p_organization_id,'ledgerId',p_ledger_id,'actorPersonId',v_actor,
 'canProposeConnection',v_propose,'canWithdrawConnection',v_withdraw,'canProposeStanding',v_standing,
 'canRevokeStanding',v_revoke,'pendingInvitations',v_items);
END;
$fn$;
REVOKE ALL ON FUNCTION public.read_institutional_pilot_connection_management_self_api_v1(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.read_institutional_pilot_connection_management_self_api_v1(uuid,uuid) TO authenticated;
COMMIT;
