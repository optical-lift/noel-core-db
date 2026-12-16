BEGIN;
-- Held candidate: account-owner consent for an existing practitioner carrier.
-- No real identities, no data seeds, no credentials, no replacement of owner anchor.
-- Operational invocation is a separate acceptance gate. These routines establish
-- and revoke the canonical grant, not an Auth session or a client-task writer.

CREATE FUNCTION atlas.practitioner_assistance_profile_v1()
RETURNS text[] LANGUAGE sql IMMUTABLE SET search_path TO 'pg_catalog' AS $$
 SELECT ARRAY[
  'personal.assignment.people.read','personal.assignment.read','personal.assignment.sent.read',
  'personal.household.members.read','personal.household.member.upsert',
  'personal.task.create','personal.task.read','personal.task.remove','personal.task.search',
  'personal.task.set_completion','personal.task.update',
  'teaching.private.course.authoring.read','teaching.private.course.authoring.write',
  'teaching.private.course.catalog','teaching.private.course.create'
 ]::text[];
$$;

CREATE FUNCTION atlas.practitioner_assistance_carrier_v1(p_carrier uuid)
RETURNS TABLE(practitioner_principal_id uuid, practitioner_person_id uuid, practitioner_name text)
LANGUAGE sql STABLE SET search_path TO 'pg_catalog' AS $$
 SELECT p.id,p.person_id,e.display_name
 FROM atlas.delegated_agent_carriers c
 JOIN atlas.principals p ON p.id::text=c.metadata->>'ownerPrincipalId' AND p.status='active'
 JOIN reality.entities e ON e.id=p.person_id AND e.entity_kind='person' AND e.identity_state='canonical'
 WHERE c.id=p_carrier AND c.status='active'
 AND atlas.personal_task_ready_person_v1(p.user_id)=p.person_id
 AND EXISTS (
  SELECT 1 FROM atlas.delegated_agent_authorizations a
  JOIN atlas.delegated_agent_credentials cr ON cr.authorization_id=a.id
  WHERE a.carrier_id=c.id AND a.principal_id=p.id
  AND atlas.operational_connection_anchor_current_v1(a.id)
  AND cr.credential_state='active' AND cr.begins_at<=now()
  AND (cr.expires_at IS NULL OR cr.expires_at>now())
  AND cr.metadata->>'operationalConnectionCredentialV1'='true'
 );
$$;

CREATE FUNCTION atlas.practitioner_assistance_owner_v1()
RETURNS uuid LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE u uuid:=atlas.require_private_carrier_signed_user_v1(); p uuid;
BEGIN
 SELECT id INTO STRICT p FROM atlas.principals WHERE user_id=u AND status='active'
  AND person_id=atlas.personal_task_ready_person_v1(u);
 RETURN p;
END;
$$;

-- A link carries only the exact carrier ID. It has no bearer authority.
-- This signed inspection resolves the name from the current carrier owner.
CREATE FUNCTION public.inspect_practitioner_assistance_self_api_v1(p_carrier uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE owner_id uuid:=atlas.practitioner_assistance_owner_v1(); c record;
BEGIN
 SELECT * INTO STRICT c FROM atlas.practitioner_assistance_carrier_v1(p_carrier);
 IF owner_id=c.practitioner_principal_id THEN
  RAISE EXCEPTION 'Distinct account owner required' USING ERRCODE='42501';
 END IF;
 RETURN jsonb_build_object('contractVersion','atlas_practitioner_assistance_consent_v1',
  'carrierId',p_carrier,'practitionerPersonId',c.practitioner_person_id,
  'practitionerName',c.practitioner_name,'profile','account_onboarding_v1',
  'consentableCommands',to_jsonb(atlas.practitioner_assistance_profile_v1()),
  'operationalAdaptersReady',false,
  'accountOwnerPrincipalId',owner_id,'grantsAccess',false);
END;
$$;

-- Recipient can approve the entire visible profile at once, or a subset.
-- The exact command snapshot is retained; a future new risk is not implicitly
-- granted by adding a registry row. No fixed client or practitioner identity.
CREATE FUNCTION public.grant_practitioner_assistance_self_api_v1(
 p_carrier uuid,p_practitioner_person uuid,p_profile text,
 p_confirmed_commands text[],p_request_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE owner_id uuid:=atlas.practitioner_assistance_owner_v1(); c record;
 old atlas.delegated_agent_authorizations%ROWTYPE; gid uuid; cmds text[];
BEGIN
 IF p_carrier IS NULL OR p_practitioner_person IS NULL OR p_request_id IS NULL
 OR p_profile IS DISTINCT FROM 'account_onboarding_v1'
 OR coalesce(cardinality(p_confirmed_commands),0)=0
 OR array_position(p_confirmed_commands,NULL) IS NOT NULL
 OR NOT (p_confirmed_commands <@ atlas.practitioner_assistance_profile_v1()) THEN
  RAISE EXCEPTION 'Explicit valid consent snapshot required' USING ERRCODE='22023';
 END IF;
 SELECT array_agg(DISTINCT k ORDER BY k) INTO cmds FROM unnest(p_confirmed_commands) AS k;
 IF cardinality(cmds)<>cardinality(p_confirmed_commands) THEN
  RAISE EXCEPTION 'Duplicate command' USING ERRCODE='22023';
 END IF;
 SELECT * INTO STRICT c FROM atlas.practitioner_assistance_carrier_v1(p_carrier);
 IF owner_id=c.practitioner_principal_id OR c.practitioner_person_id IS DISTINCT FROM p_practitioner_person THEN
  RAISE EXCEPTION 'Practitioner identity changed or invalid' USING ERRCODE='42501';
 END IF;
 IF EXISTS (SELECT 1 FROM unnest(cmds) k WHERE NOT EXISTS (
  SELECT 1 FROM atlas.agent_command_definitions d WHERE d.command_key=k AND d.command_version=1
  AND d.status='active' AND d.scope_kind='personal'
  AND d.target_contract->>'kind'='principal' AND d.execution_class IN ('read','prepare','commit')
  AND d.confirmation_requirement='none')) THEN
  RAISE EXCEPTION 'Consent profile no longer matches active command contracts' USING ERRCODE='42501';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('practitioner-assistance:'||owner_id::text,0));
 SELECT * INTO old FROM atlas.delegated_agent_authorizations a
 WHERE a.principal_id=owner_id AND a.basis->>'practitionerAssistanceRequestId'=p_request_id::text;
 IF FOUND THEN
  IF old.carrier_id IS DISTINCT FROM p_carrier OR old.allowed_command_keys IS DISTINCT FROM cmds
  OR old.basis->>'practitionerPersonId' IS DISTINCT FROM p_practitioner_person::text THEN
   RAISE EXCEPTION 'Consent request replay differs' USING ERRCODE='23505';
  END IF;
  RETURN jsonb_build_object('contractVersion','atlas_practitioner_assistance_grant_v1',
   'grantId',old.id,'state',old.authorization_state,'replayed',true);
 END IF;
 IF EXISTS(SELECT 1 FROM atlas.delegated_agent_authorizations a
  WHERE a.principal_id=owner_id AND a.carrier_id=p_carrier
  AND a.basis->>'practitionerAssistanceProfile'='account_onboarding_v1'
  AND a.authorization_state='active' AND (a.ends_at IS NULL OR a.ends_at>now())) THEN
  RAISE EXCEPTION 'Existing active assistance grant; review or revoke before replacing' USING ERRCODE='23505';
 END IF;
 gid:=atlas.establish_delegated_agent_authorization_self_api_v1(
  p_carrier,NULL,NULL,'commit',cmds,ARRAY[]::text[],
  jsonb_build_object('targetKinds',jsonb_build_array('principal'),
   'targetIds',jsonb_build_array(owner_id::text)),
  '{"forceAllCommits":false}'::jsonb,'Account-owner practitioner assistance',NULL);
 UPDATE atlas.delegated_agent_authorizations SET basis=basis||jsonb_build_object(
  'practitionerAssistanceProfile','account_onboarding_v1',
  'practitionerAssistanceRequestId',p_request_id::text,
  'practitionerPrincipalId',c.practitioner_principal_id::text,
  'practitionerPersonId',c.practitioner_person_id::text)
 WHERE id=gid AND principal_id=owner_id;
 RETURN jsonb_build_object('contractVersion','atlas_practitioner_assistance_grant_v1',
  'grantId',gid,'state','active','replayed',false);
END;
$$;

CREATE FUNCTION public.list_practitioner_assistance_self_api_v1()
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE owner_id uuid:=atlas.practitioner_assistance_owner_v1(); items jsonb;
BEGIN
 SELECT coalesce(jsonb_agg(jsonb_build_object('grantId',a.id,'carrierId',a.carrier_id,
  'practitionerPersonId',a.basis->>'practitionerPersonId',
  'practitionerName',e.display_name,'profile',a.basis->>'practitionerAssistanceProfile',
  'commands',to_jsonb(a.allowed_command_keys),'state',a.authorization_state,
  'practitionerCarrierCurrent',EXISTS(SELECT 1 FROM atlas.practitioner_assistance_carrier_v1(a.carrier_id)),
  'createdAt',a.created_at,'revokedAt',a.revoked_at) ORDER BY a.created_at DESC,a.id),'[]')
 INTO items FROM atlas.delegated_agent_authorizations a
 LEFT JOIN reality.entities e ON e.id::text=a.basis->>'practitionerPersonId'
 WHERE a.principal_id=owner_id AND a.basis->>'practitionerAssistanceProfile'='account_onboarding_v1';
 RETURN jsonb_build_object('contractVersion','atlas_practitioner_assistance_list_v1','items',items);
END;
$$;

CREATE FUNCTION public.revoke_practitioner_assistance_self_api_v1(p_grant uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE owner_id uuid:=atlas.practitioner_assistance_owner_v1();
BEGIN
 IF NOT EXISTS(SELECT 1 FROM atlas.delegated_agent_authorizations a
  WHERE a.id=p_grant AND a.principal_id=owner_id
  AND a.basis->>'practitionerAssistanceProfile'='account_onboarding_v1') THEN
  RAISE EXCEPTION 'Assistance grant unavailable' USING ERRCODE='42501';
 END IF;
 RETURN atlas.revoke_delegated_agent_authorization_self_api_v1(p_grant,'Account owner revoked practitioner assistance');
END;
$$;

REVOKE ALL ON FUNCTION atlas.practitioner_assistance_profile_v1(),
 atlas.practitioner_assistance_carrier_v1(uuid),atlas.practitioner_assistance_owner_v1()
 FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.inspect_practitioner_assistance_self_api_v1(uuid),
 public.grant_practitioner_assistance_self_api_v1(uuid,uuid,text,text[],uuid),
 public.list_practitioner_assistance_self_api_v1(),
 public.revoke_practitioner_assistance_self_api_v1(uuid)
 FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.inspect_practitioner_assistance_self_api_v1(uuid),
 public.grant_practitioner_assistance_self_api_v1(uuid,uuid,text,text[],uuid),
 public.list_practitioner_assistance_self_api_v1(),
 public.revoke_practitioner_assistance_self_api_v1(uuid) TO authenticated;
-- The practitioner credential is always admitted against its EXISTING owner
-- anchor. The distinct client authorization is separately checked; never
-- reinterpret the credential as the client or synthesize an Auth session.
CREATE FUNCTION atlas.practitioner_assistance_current_v1(p_grant uuid,p_anchor uuid)
RETURNS TABLE(account_principal_id uuid,account_user_id uuid,account_person_id uuid,
 practitioner_principal_id uuid,practitioner_person_id uuid,carrier_id uuid,allowed_commands text[])
LANGUAGE sql STABLE SET search_path TO 'pg_catalog' AS $
 SELECT owner.id,owner.user_id,owner.person_id,practitioner.id,practitioner.person_id,
  a.carrier_id,a.allowed_command_keys
 FROM atlas.delegated_agent_authorizations a
 JOIN atlas.delegated_agent_authorizations anchor ON anchor.id=p_anchor AND anchor.carrier_id=a.carrier_id
 JOIN atlas.principals owner ON owner.id=a.principal_id AND owner.status='active'
 JOIN atlas.principals practitioner ON practitioner.id=anchor.principal_id AND practitioner.status='active'
 WHERE a.id=p_grant AND atlas.operational_connection_anchor_current_v1(anchor.id)
 AND owner.id<>practitioner.id AND a.created_by_user_id=owner.user_id
 AND atlas.personal_task_ready_person_v1(owner.user_id)=owner.person_id
 AND atlas.personal_task_ready_person_v1(practitioner.user_id)=practitioner.person_id
 AND a.authorization_state='active' AND a.begins_at<=now() AND (a.ends_at IS NULL OR a.ends_at>now())
 AND a.basis->>'establishedBy'='principal_self_api' AND a.basis->>'userId'=owner.user_id::text
 AND a.basis->>'practitionerAssistanceProfile'='account_onboarding_v1'
 AND a.basis->>'practitionerPrincipalId'=practitioner.id::text
 AND a.basis->>'practitionerPersonId'=practitioner.person_id::text
 AND a.purpose='Account-owner practitioner assistance'
 AND a.ledger_id IS NULL AND a.delegating_seat_id IS NULL
 AND a.scope=jsonb_build_object('targetKinds',jsonb_build_array('principal'),'targetIds',jsonb_build_array(owner.id::text))
 AND a.max_execution_class='commit' AND a.denied_command_keys=ARRAY[]::text[]
 AND a.confirmation_policy='{"forceAllCommits":false}'::jsonb
 AND cardinality(a.allowed_command_keys)>0 AND a.allowed_command_keys <@ atlas.practitioner_assistance_profile_v1();
$;

-- No account directory: only accounts whose owners actually granted this
-- carrier assistance. No credential values or client Auth user IDs returned.
CREATE FUNCTION public.list_practitioner_assisted_accounts_service_v1(p_token_hash text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $
DECLARE anchor record; items jsonb;
BEGIN
 SELECT * INTO STRICT anchor FROM atlas.operational_connection_actor_service_v1(p_token_hash,'operational.context.discover');
 SELECT coalesce(jsonb_agg(jsonb_build_object('grantId',a.id,
  'accountPersonId',ctx.account_person_id,'accountName',e.display_name,
  'profile','account_onboarding_v1','consentedCommands',to_jsonb(ctx.allowed_commands))
  ORDER BY e.display_name,a.id),'[]'::jsonb)
 INTO items FROM atlas.delegated_agent_authorizations a
 CROSS JOIN LATERAL atlas.practitioner_assistance_current_v1(a.id,anchor.authorization_id) ctx
 JOIN reality.entities e ON e.id=ctx.account_person_id
 WHERE a.basis->>'practitionerAssistanceProfile'='account_onboarding_v1'
 AND a.basis->>'practitionerPrincipalId'=anchor.principal_id::text;
 RETURN jsonb_build_object('contractVersion','atlas_practitioner_assisted_accounts_v1','items',items);
END;
$;

-- Internal selector for subsequent reviewed domain adapters. It takes a
-- grant ID, not a caller-supplied account identity. The grant lock serializes
-- revocation with the eventual operation and receipt in the SAME transaction.
-- No domain operation currently calls it; it must never be a public RPC.
CREATE FUNCTION atlas.resolve_practitioner_assistance_operation_v1(p_token_hash text,p_grant uuid,p_command text)
RETURNS TABLE(grant_id uuid,anchor_id uuid,account_principal_id uuid,account_user_id uuid,
 account_person_id uuid,practitioner_principal_id uuid,practitioner_person_id uuid,carrier_id uuid)
LANGUAGE plpgsql SET search_path TO 'pg_catalog' AS $
DECLARE anchor record; ctx record; decision jsonb;
BEGIN
 SELECT * INTO STRICT anchor FROM atlas.operational_connection_actor_service_v1(p_token_hash,'operational.context.discover');
 PERFORM 1 FROM atlas.delegated_agent_authorizations a WHERE a.id=p_grant FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Assistance unavailable' USING ERRCODE='42501'; END IF;
 SELECT * INTO ctx FROM atlas.practitioner_assistance_current_v1(p_grant,anchor.authorization_id);
 IF NOT FOUND OR p_command IS NULL OR NOT (p_command=ANY(ctx.allowed_commands)) THEN
  RAISE EXCEPTION 'Assistance unavailable' USING ERRCODE='42501';
 END IF;
 decision:=atlas.evaluate_delegated_agent_command_target_authority_v1(p_grant,p_command,1,
  jsonb_build_object('kind','principal','id',ctx.account_principal_id::text));
 IF coalesce((decision->>'allowed')::boolean,false) IS NOT TRUE
 OR coalesce((decision->>'confirmationRequired')::boolean,true) IS NOT FALSE THEN
  RAISE EXCEPTION 'Assistance unavailable' USING ERRCODE='42501';
 END IF;
 RETURN QUERY SELECT p_grant,anchor.authorization_id,ctx.account_principal_id,ctx.account_user_id,
  ctx.account_person_id,ctx.practitioner_principal_id,ctx.practitioner_person_id,ctx.carrier_id;
END;
$;

REVOKE ALL ON FUNCTION atlas.practitioner_assistance_current_v1(uuid,uuid),
 atlas.resolve_practitioner_assistance_operation_v1(text,uuid,text)
 FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.list_practitioner_assisted_accounts_service_v1(text)
 FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.list_practitioner_assisted_accounts_service_v1(text) TO service_role;

COMMIT;
