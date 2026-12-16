BEGIN;
-- Account-local preparation, not direct Foundry workspace access.
-- A proposal is held in the existing command invocation; only the signed
-- recipient can adopt it into their own native Foundry evidence history.
INSERT INTO atlas.agent_command_definitions
 (command_key,command_version,label,scope_kind,execution_class,confirmation_requirement,handler_key,status,input_contract,target_contract,metadata)
VALUES ('personal.onboarding.evidence.prepare',1,'Prepare source material for my review','personal','prepare','none',
 'personal.onboarding.evidence.prepare.v1','active',
 '{"action":"execute","contractVersion":"atlas_delegated_command_transport_v1","additionalProperties":false}'::jsonb,
 '{"kind":"principal","required":[]}'::jsonb,
 '{"receipt":"atlas_practitioner_evidence_proposal_v1","authority":"account_owner_practitioner_assistance_v1"}'::jsonb);
-- Held candidate: account-owner consent for an existing practitioner carrier.
-- No real identities, no data seeds, no credentials, no replacement of owner anchor.
-- Operational invocation is a separate acceptance gate. These routines establish
-- and revoke the canonical grant, not an Auth session or a client-task writer.

CREATE FUNCTION atlas.practitioner_assistance_profile_v1()
RETURNS text[] LANGUAGE sql IMMUTABLE SET search_path TO 'pg_catalog' AS $$
 SELECT ARRAY[
  'personal.onboarding.evidence.prepare',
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
 AND atlas.personal_atlas_access_status_operation_core_v1(p.user_id,p.id)->>'accessState'='active'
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
 IF NOT EXISTS(SELECT 1 FROM atlas.principals p WHERE p.id=owner_id
  AND atlas.personal_atlas_access_status_operation_core_v1(p.user_id,p.id)->>'accessState'='active') THEN
  RAISE EXCEPTION 'Active account access required' USING ERRCODE='42501';
 END IF;
 IF owner_id=c.practitioner_principal_id THEN
  RAISE EXCEPTION 'Distinct account owner required' USING ERRCODE='42501';
 END IF;
 RETURN jsonb_build_object('contractVersion','atlas_practitioner_assistance_consent_v1',
  'carrierId',p_carrier,'practitionerPersonId',c.practitioner_person_id,
  'practitionerName',c.practitioner_name,'profile','account_onboarding_v1',
  'consentableCommands',to_jsonb(atlas.practitioner_assistance_profile_v1()),
  'fullProfileImplemented',true,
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
 IF NOT EXISTS(SELECT 1 FROM atlas.principals p WHERE p.id=owner_id
  AND atlas.personal_atlas_access_status_operation_core_v1(p.user_id,p.id)->>'accessState'='active') THEN
  RAISE EXCEPTION 'Active account access required' USING ERRCODE='42501';
 END IF;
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
LANGUAGE sql STABLE SET search_path TO 'pg_catalog' AS $$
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
 AND atlas.personal_atlas_access_status_operation_core_v1(owner.user_id,owner.id)->>'accessState'='active'
 AND atlas.personal_atlas_access_status_operation_core_v1(practitioner.user_id,practitioner.id)->>'accessState'='active'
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
$$;

-- No account directory: only accounts whose owners actually granted this
-- carrier assistance. No credential values or client Auth user IDs returned.
CREATE FUNCTION public.list_practitioner_assisted_accounts_service_v1(p_token_hash text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE anchor record; items jsonb;
BEGIN
 SELECT * INTO STRICT anchor FROM atlas.operational_connection_actor_service_v1(p_token_hash,'operational.context.discover');
 SELECT coalesce(jsonb_agg(jsonb_build_object('grantId',a.id,
  'accountPersonId',ctx.account_person_id,'accountName',e.display_name,
  'profile','account_onboarding_v1','consentedCommands',to_jsonb(ctx.allowed_commands),
  'implementedCommands',to_jsonb(ARRAY(SELECT k FROM unnest(ctx.allowed_commands) k
   WHERE k=ANY(atlas.practitioner_assistance_implemented_commands_v1())
   AND coalesce((atlas.evaluate_delegated_agent_command_target_authority_v1(a.id,k,1,
    jsonb_build_object('kind','principal','id',ctx.account_principal_id::text))->>'allowed')::boolean,false)
   AND NOT coalesce((atlas.evaluate_delegated_agent_command_target_authority_v1(a.id,k,1,
    jsonb_build_object('kind','principal','id',ctx.account_principal_id::text))->>'confirmationRequired')::boolean,true)
   ORDER BY k)))
  ORDER BY e.display_name,a.id),'[]'::jsonb)
 INTO items FROM atlas.delegated_agent_authorizations a
 CROSS JOIN LATERAL atlas.practitioner_assistance_current_v1(a.id,anchor.authorization_id) ctx
 JOIN reality.entities e ON e.id=ctx.account_person_id
 WHERE a.basis->>'practitionerAssistanceProfile'='account_onboarding_v1'
 AND a.basis->>'practitionerPrincipalId'=anchor.principal_id::text;
 RETURN jsonb_build_object('contractVersion','atlas_practitioner_assisted_accounts_v1','items',items);
END;
$$;

-- Internal selector for subsequent reviewed domain adapters. It takes a
-- grant ID, not a caller-supplied account identity. The grant lock serializes
-- revocation with the eventual operation and receipt in the SAME transaction.
-- No domain operation currently calls it; it must never be a public RPC.
CREATE FUNCTION atlas.resolve_practitioner_assistance_operation_v1(p_token_hash text,p_grant uuid,p_command text)
RETURNS TABLE(grant_id uuid,anchor_id uuid,account_principal_id uuid,account_user_id uuid,
 account_person_id uuid,practitioner_principal_id uuid,practitioner_person_id uuid,carrier_id uuid)
LANGUAGE plpgsql SET search_path TO 'pg_catalog' AS $$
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
$$;

REVOKE ALL ON FUNCTION atlas.practitioner_assistance_current_v1(uuid,uuid),
 atlas.resolve_practitioner_assistance_operation_v1(text,uuid,text)
 FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.list_practitioner_assisted_accounts_service_v1(text)
 FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.list_practitioner_assisted_accounts_service_v1(text) TO service_role;

-- First actual domain adapters under the reusable account grant.
-- All other consented operations remain unavailable until their canonical
-- owner/actor provenance and disclosure contracts are integrated.
CREATE FUNCTION atlas.practitioner_assistance_implemented_commands_v1()
RETURNS text[] LANGUAGE sql IMMUTABLE SET search_path TO 'pg_catalog' AS $$
 SELECT ARRAY['personal.task.create','personal.task.read','personal.task.search','personal.task.update',
  'personal.task.set_completion','personal.task.remove','personal.household.members.read',
  'personal.household.member.upsert','teaching.private.course.catalog','personal.onboarding.evidence.prepare',
  'personal.assignment.people.read','personal.assignment.read','personal.assignment.sent.read',
  'teaching.private.course.authoring.read','teaching.private.course.create','teaching.private.course.authoring.write']::text[];
$$;

CREATE FUNCTION public.execute_practitioner_assistance_service_v1(
 p_token_hash text,p_grant uuid,p_expected_account_person uuid,p_command text,p_request_id uuid,p_input jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE ctx record; inv atlas.agent_command_invocations%ROWTYPE; cred uuid;
  k text; target jsonb; authority jsonb; provenance jsonb; response jsonb;
  begin_result jsonb; completion_result jsonb; v_task_id uuid; v_due_date date;
  original atlas.task_entries%ROWTYPE; v_revision bigint; desired_done boolean; filtered jsonb;
  current_household uuid; v_member_id uuid; piece jsonb;
  v_course_id uuid; v_unit_id uuid; course_revision uuid; course_reference text; course_operation text;
  course_expected_revision integer; course_payload jsonb; course_keys text[]; course_receipt jsonb;
  practitioner_user uuid; course_unit atlas.teaching_course_units%ROWTYPE; unit_revision atlas.teaching_course_unit_revisions%ROWTYPE;
BEGIN
 IF p_request_id IS NULL OR p_expected_account_person IS NULL OR p_command IS NULL
 OR NOT (p_command=ANY(atlas.practitioner_assistance_implemented_commands_v1()))
 OR jsonb_typeof(p_input) IS DISTINCT FROM 'object' THEN
  RAISE EXCEPTION 'Unsupported or malformed assistance command' USING ERRCODE='22023';
 END IF;
 IF p_command='personal.task.create' THEN
  IF (p_input-ARRAY['sentence','dueDate','details'])<>'{}'::jsonb
   OR jsonb_typeof(p_input->'sentence') IS DISTINCT FROM 'string'
   OR NOT (p_input?'dueDate')
   OR jsonb_typeof(p_input->'dueDate') NOT IN ('string','null')
   OR (p_input?'details' AND jsonb_typeof(p_input->'details') NOT IN ('string','null'))
   OR (jsonb_typeof(p_input->'dueDate')='string' AND p_input->>'dueDate' !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$')
   OR length(btrim(p_input->>'sentence')) NOT BETWEEN 1 AND 500
   OR coalesce(length(p_input->>'details'),0)>10000 THEN
   RAISE EXCEPTION 'Exact personal Task create payload required' USING ERRCODE='22023';
  END IF;
  v_due_date:=(p_input->>'dueDate')::date;
 ELSIF p_command='personal.task.read' THEN
  IF (p_input-'taskId')<>'{}'::jsonb OR jsonb_typeof(p_input->'taskId') IS DISTINCT FROM 'string'
   OR p_input->>'taskId' !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' THEN
   RAISE EXCEPTION 'Exact Task identity required' USING ERRCODE='22023';
  END IF;
  v_task_id:=(p_input->>'taskId')::uuid;
 ELSIF p_command='personal.task.search' THEN
  IF (p_input-ARRAY['query','status','includeArchived','limit','offset'])<>'{}'::jsonb
   OR NOT (p_input ?& ARRAY['query','status','includeArchived','limit','offset'])
   OR jsonb_typeof(p_input->'query') NOT IN ('string','null')
   OR coalesce(length(p_input->>'query'),0)>200
   OR jsonb_typeof(p_input->'status') NOT IN ('string','null')
   OR (p_input->>'status' IS NOT NULL AND p_input->>'status' NOT IN ('open','done'))
   OR jsonb_typeof(p_input->'includeArchived') IS DISTINCT FROM 'boolean'
   OR jsonb_typeof(p_input->'limit') IS DISTINCT FROM 'number'
   OR jsonb_typeof(p_input->'offset') IS DISTINCT FROM 'number'
   OR p_input->>'limit' !~ '^[0-9]{1,3}$' OR p_input->>'offset' !~ '^[0-9]{1,5}$'
   OR (p_input->>'limit')::integer NOT BETWEEN 1 AND 100
   OR (p_input->>'offset')::integer NOT BETWEEN 0 AND 10000 THEN
   RAISE EXCEPTION 'Exact bounded Task search required' USING ERRCODE='22023';
  END IF;
 ELSIF p_command IN ('personal.task.update','personal.task.set_completion','personal.task.remove') THEN
  IF jsonb_typeof(p_input->'taskId') IS DISTINCT FROM 'string'
   OR p_input->>'taskId' !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
   OR jsonb_typeof(p_input->'expectedRevision') IS DISTINCT FROM 'number'
   OR p_input->>'expectedRevision' !~ '^[0-9]{1,15}$'
   OR p_input->>'expectedStatus' IS NULL OR p_input->>'expectedStatus' NOT IN ('open','done') THEN
   RAISE EXCEPTION 'Exact Task and current revision/status required' USING ERRCODE='22023';
  END IF;
  v_task_id:=(p_input->>'taskId')::uuid; v_revision:=(p_input->>'expectedRevision')::bigint;
  IF p_command='personal.task.update' THEN
   IF (p_input-ARRAY['taskId','expectedRevision','expectedStatus','sentence','dueDate'])<>'{}'::jsonb
    OR jsonb_typeof(p_input->'sentence') IS DISTINCT FROM 'string'
    OR length(btrim(p_input->>'sentence')) NOT BETWEEN 1 AND 500
    OR NOT(p_input?'dueDate') OR jsonb_typeof(p_input->'dueDate') NOT IN ('string','null')
    OR (jsonb_typeof(p_input->'dueDate')='string' AND p_input->>'dueDate' !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$') THEN
    RAISE EXCEPTION 'Exact Task edit required' USING ERRCODE='22023';
   END IF;
   v_due_date:=(p_input->>'dueDate')::date;
  ELSIF p_command='personal.task.set_completion' THEN
   IF (p_input-ARRAY['taskId','expectedRevision','expectedStatus','done'])<>'{}'::jsonb
    OR jsonb_typeof(p_input->'done') IS DISTINCT FROM 'boolean' THEN
    RAISE EXCEPTION 'Exact Task completion required' USING ERRCODE='22023';
   END IF;
   desired_done:=(p_input->>'done')::boolean;
  ELSIF (p_input-ARRAY['taskId','expectedRevision','expectedStatus'])<>'{}'::jsonb THEN
   RAISE EXCEPTION 'Exact Task removal required' USING ERRCODE='22023';
  END IF;
 ELSIF p_command='personal.assignment.people.read' THEN
  IF p_input<>'{}'::jsonb THEN RAISE EXCEPTION 'Empty read input required' USING ERRCODE='22023'; END IF;
 ELSIF p_command='personal.assignment.read' THEN
  IF (p_input-'taskId')<>'{}'::jsonb OR jsonb_typeof(p_input->'taskId') IS DISTINCT FROM 'string'
   OR p_input->>'taskId' !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' THEN
   RAISE EXCEPTION 'Exact Task identity required' USING ERRCODE='22023';
  END IF;
  v_task_id:=(p_input->>'taskId')::uuid;
 ELSIF p_command='personal.assignment.sent.read' THEN
  IF (p_input-ARRAY['limit','beforeId'])<>'{}'::jsonb OR NOT(p_input ?& ARRAY['limit','beforeId'])
   OR jsonb_typeof(p_input->'limit') IS DISTINCT FROM 'number' OR p_input->>'limit' !~ '^[0-9]{1,3}$'
   OR (p_input->>'limit')::integer NOT BETWEEN 1 AND 100
   OR jsonb_typeof(p_input->'beforeId') NOT IN ('string','null')
   OR (p_input->>'beforeId' IS NOT NULL AND p_input->>'beforeId' !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$') THEN
   RAISE EXCEPTION 'Bounded sent-original page required' USING ERRCODE='22023';
  END IF;
 ELSIF p_command='teaching.private.course.authoring.read' THEN
  IF (p_input-ARRAY['operation','courseId','unitId','revisionId','reference'])<>'{}'::jsonb
   OR NOT(p_input ?& ARRAY['operation','courseId','unitId','revisionId','reference'])
   OR jsonb_typeof(p_input->'operation') IS DISTINCT FROM 'string' THEN
   RAISE EXCEPTION 'Exact Course read required' USING ERRCODE='22023';
  END IF;
  FOR piece IN SELECT value FROM jsonb_each(p_input- 'operation') LOOP
   IF jsonb_typeof(piece) NOT IN ('string','null') OR (jsonb_typeof(piece)='string'
    AND piece#>>'{}' !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$') THEN
    RAISE EXCEPTION 'Exact Course identities required' USING ERRCODE='22023';
   END IF;
  END LOOP;
  course_operation:=p_input->>'operation';v_course_id:=(p_input->>'courseId')::uuid;
  v_unit_id:=(p_input->>'unitId')::uuid;course_revision:=(p_input->>'revisionId')::uuid;course_reference:=p_input->>'reference';
  IF course_operation NOT IN ('catalog','course_title_read','unit_title_read','unit_outline_read','course_material_read',
   'unit_material_read','composition_read','pending_proposals_read','revision_history_read','revision_compare')
   OR ((course_operation='catalog') IS DISTINCT FROM (v_course_id IS NULL))
   OR (course_operation IN ('unit_title_read','unit_material_read') AND v_unit_id IS NULL)
   OR (course_operation NOT IN ('unit_title_read','unit_material_read','revision_history_read','revision_compare') AND v_unit_id IS NOT NULL)
   OR (course_operation='revision_compare' AND (course_revision IS NULL OR course_reference IS NULL))
   OR (course_operation<>'revision_compare' AND (course_revision IS NOT NULL OR course_reference IS NOT NULL)) THEN
   RAISE EXCEPTION 'Exact Course operation and target required' USING ERRCODE='22023';
  END IF;
 ELSIF p_command IN ('teaching.private.course.create','teaching.private.course.authoring.write') THEN
  IF p_command='teaching.private.course.create' THEN
   IF (p_input-'title')<>'{}'::jsonb OR jsonb_typeof(p_input->'title') IS DISTINCT FROM 'string' THEN
    RAISE EXCEPTION 'Exact Course title required' USING ERRCODE='22023'; END IF;
   course_operation:='course_create';course_payload:=p_input;
  ELSE
   IF (p_input-ARRAY['operation','courseId','unitId','expectedRevision','payload'])<>'{}'::jsonb
    OR NOT(p_input ?& ARRAY['operation','courseId','unitId','expectedRevision','payload'])
    OR jsonb_typeof(p_input->'operation') IS DISTINCT FROM 'string'
    OR jsonb_typeof(p_input->'payload') IS DISTINCT FROM 'object'
    OR jsonb_typeof(p_input->'courseId') NOT IN ('string','null')
    OR jsonb_typeof(p_input->'unitId') NOT IN ('string','null')
    OR jsonb_typeof(p_input->'expectedRevision') NOT IN ('number','null')
    OR (p_input->>'courseId' IS NOT NULL AND p_input->>'courseId' !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$')
    OR (p_input->>'unitId' IS NOT NULL AND p_input->>'unitId' !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$')
    OR (p_input->>'expectedRevision' IS NOT NULL AND p_input->>'expectedRevision' !~ '^[0-9]{1,4}$')
   THEN RAISE EXCEPTION 'Exact Course write required' USING ERRCODE='22023'; END IF;
   course_operation:=p_input->>'operation';v_course_id:=(p_input->>'courseId')::uuid;
   v_unit_id:=(p_input->>'unitId')::uuid;course_expected_revision:=(p_input->>'expectedRevision')::integer;
   course_payload:=p_input->'payload';
  END IF;
  course_keys:=CASE course_operation
   WHEN 'course_create' THEN ARRAY['title']
   WHEN 'unit_create' THEN ARRAY['kind','title']
   WHEN 'course_title_save' THEN ARRAY['title','expectedTitle']
   WHEN 'unit_title_save' THEN ARRAY['title','expectedTitle']
   WHEN 'course_material_save' THEN ARRAY['text']
   WHEN 'unit_material_save' THEN ARRAY['text']
   WHEN 'unit_move' THEN ARRAY['position']
   WHEN 'composition_save' THEN ARRAY['members']
   WHEN 'unit_subsection_save' THEN ARRAY['baseText','selectionStart','selectionEnd','replacement']
   WHEN 'revision_recover' THEN ARRAY['revisionId']
   ELSE NULL END;
  IF course_keys IS NULL OR NOT(course_payload ?& course_keys) OR course_payload-course_keys<>'{}'::jsonb
   OR ((course_operation='course_create') IS DISTINCT FROM (v_course_id IS NULL))
   OR ((course_operation IN ('unit_title_save','unit_material_save','unit_move','unit_subsection_save','revision_recover')) IS DISTINCT FROM (v_unit_id IS NOT NULL))
   OR ((course_operation IN ('course_create','unit_create')) IS DISTINCT FROM (course_expected_revision IS NULL))
  THEN RAISE EXCEPTION 'Exact operation and target required' USING ERRCODE='22023'; END IF;
  IF course_payload?'title' AND (jsonb_typeof(course_payload->'title') IS DISTINCT FROM 'string'
   OR course_payload->>'title'<>btrim(course_payload->>'title') OR length(course_payload->>'title') NOT BETWEEN 1 AND 150
   OR course_payload->>'title' ~ '[[:cntrl:]]') THEN RAISE EXCEPTION 'Invalid title' USING ERRCODE='22023'; END IF;
  IF course_payload?'expectedTitle' AND (jsonb_typeof(course_payload->'expectedTitle') IS DISTINCT FROM 'string'
    OR length(course_payload->>'expectedTitle')>150) THEN RAISE EXCEPTION 'Exact previous title required' USING ERRCODE='22023'; END IF;
  IF course_payload?'text' AND (jsonb_typeof(course_payload->'text') IS DISTINCT FROM 'string'
    OR length(course_payload->>'text')>(CASE WHEN course_operation='course_material_save' THEN 40000 ELSE 20000 END))
  THEN RAISE EXCEPTION 'Invalid manuscript text' USING ERRCODE='22023'; END IF;
  IF course_operation='unit_create' AND (jsonb_typeof(course_payload->'kind') IS DISTINCT FROM 'string'
    OR course_payload->>'kind' NOT IN ('lesson','assignment')) THEN RAISE EXCEPTION 'Invalid Unit kind' USING ERRCODE='22023'; END IF;
  IF course_operation='composition_save' THEN
   IF jsonb_typeof(course_payload->'members') IS DISTINCT FROM 'array' THEN RAISE EXCEPTION 'Composition array required' USING ERRCODE='22023'; END IF;
   IF jsonb_array_length(course_payload->'members')>100 THEN RAISE EXCEPTION 'Composition exceeds bounds' USING ERRCODE='22023'; END IF;
  END IF;
  IF course_operation='unit_move' AND (jsonb_typeof(course_payload->'position') IS DISTINCT FROM 'number'
   OR course_payload->>'position' !~ '^[1-9][0-9]{0,9}$') THEN RAISE EXCEPTION 'Integer position required' USING ERRCODE='22023'; END IF;
  IF course_operation='unit_subsection_save' AND (jsonb_typeof(course_payload->'baseText') IS DISTINCT FROM 'string'
   OR jsonb_typeof(course_payload->'replacement') IS DISTINCT FROM 'string'
   OR jsonb_typeof(course_payload->'selectionStart') IS DISTINCT FROM 'number' OR course_payload->>'selectionStart' !~ '^[0-9]{1,5}$'
   OR jsonb_typeof(course_payload->'selectionEnd') IS DISTINCT FROM 'number' OR course_payload->>'selectionEnd' !~ '^[0-9]{1,5}$')
  THEN RAISE EXCEPTION 'Exact subsection witness required' USING ERRCODE='22023'; END IF;
  IF course_operation='revision_recover' AND (jsonb_typeof(course_payload->'revisionId') IS DISTINCT FROM 'string'
   OR course_payload->>'revisionId' !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$')
  THEN RAISE EXCEPTION 'Exact historical revision required' USING ERRCODE='22023'; END IF;
 ELSIF p_command='personal.onboarding.evidence.prepare' THEN
  IF (p_input-ARRAY['title','sourceRef','originalAuthor','originalText','segments'])<>'{}'::jsonb
   OR NOT(p_input ?& ARRAY['title','sourceRef','originalAuthor','originalText','segments'])
   OR jsonb_typeof(p_input->'title') IS DISTINCT FROM 'string'
   OR length(btrim(p_input->>'title')) NOT BETWEEN 1 AND 150
   OR jsonb_typeof(p_input->'sourceRef') IS DISTINCT FROM 'string'
   OR length(btrim(p_input->>'sourceRef')) NOT BETWEEN 1 AND 1000
   OR jsonb_typeof(p_input->'originalAuthor') NOT IN ('string','null')
   OR coalesce(length(btrim(p_input->>'originalAuthor')),0)>150
   OR jsonb_typeof(p_input->'originalText') IS DISTINCT FROM 'string'
   OR length(btrim(p_input->>'originalText'))<1 OR length(p_input->>'originalText')>18000
   OR jsonb_typeof(p_input->'segments') IS DISTINCT FROM 'array' THEN
   RAISE EXCEPTION 'Exact attributed source material required' USING ERRCODE='22023';
  END IF;
  IF jsonb_array_length(p_input->'segments') NOT BETWEEN 1 AND 24 THEN
   RAISE EXCEPTION 'Between 1 and 24 source segments required' USING ERRCODE='22023';
  END IF;
  FOR piece IN SELECT value FROM jsonb_array_elements(p_input->'segments') LOOP
   IF jsonb_typeof(piece) IS DISTINCT FROM 'object' OR (piece-ARRAY['text','kind'])<>'{}'::jsonb
    OR jsonb_typeof(piece->'text') IS DISTINCT FROM 'string'
    OR length(btrim(piece->>'text'))<1 OR length(piece->>'text')>4000
    OR strpos(p_input->>'originalText',piece->>'text')=0
    OR coalesce(piece->>'kind','') NOT IN ('place','recurrence','commercial','operating_instruction','work','observation','relationship','unresolved') THEN
    RAISE EXCEPTION 'Segments must quote original source; suggested kinds only' USING ERRCODE='22023';
   END IF;
  END LOOP;
 ELSIF p_command IN ('personal.household.members.read','teaching.private.course.catalog') THEN
  IF p_input<>'{}'::jsonb THEN RAISE EXCEPTION 'Empty read input required' USING ERRCODE='22023'; END IF;
 ELSIF p_command='personal.household.member.upsert' THEN
  IF (p_input-ARRAY['householdId','memberId','displayName','relationship'])<>'{}'::jsonb
   OR NOT(p_input ?& ARRAY['householdId','memberId','displayName','relationship'])
   OR jsonb_typeof(p_input->'householdId') IS DISTINCT FROM 'string'
   OR p_input->>'householdId' !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
   OR jsonb_typeof(p_input->'memberId') NOT IN ('string','null')
   OR (p_input->>'memberId' IS NOT NULL AND p_input->>'memberId' !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$')
   OR jsonb_typeof(p_input->'displayName') IS DISTINCT FROM 'string'
   OR length(btrim(p_input->>'displayName')) NOT BETWEEN 1 AND 150
   OR jsonb_typeof(p_input->'relationship') NOT IN ('string','null')
   OR coalesce(length(btrim(p_input->>'relationship')),0)>150 THEN
   RAISE EXCEPTION 'Exact household member input required' USING ERRCODE='22023';
  END IF;
  current_household:=(p_input->>'householdId')::uuid; v_member_id:=(p_input->>'memberId')::uuid;
 END IF;
 SELECT * INTO STRICT ctx FROM atlas.resolve_practitioner_assistance_operation_v1(p_token_hash,p_grant,p_command);
 IF ctx.account_person_id IS DISTINCT FROM p_expected_account_person THEN
  RAISE EXCEPTION 'Selected account differs from consent grant' USING ERRCODE='42501';
 END IF;
 -- The existing resolver locks the active anchor credential and the owner
 -- grant until this transaction ends; do not cache an admission in transport.
 SELECT id INTO STRICT cred FROM atlas.delegated_agent_credentials
  WHERE token_hash=p_token_hash AND authorization_id=ctx.anchor_id AND credential_state='active';
 k:='practitioner-assistance:'||p_request_id::text;
 target:=jsonb_build_object('kind','principal','id',ctx.account_principal_id::text);
 authority:=atlas.evaluate_delegated_agent_command_target_authority_v1(p_grant,p_command,1,target);
 provenance:=jsonb_build_object('practitionerPersonId',ctx.practitioner_person_id,
  'practitionerPrincipalId',ctx.practitioner_principal_id,'accountPersonId',ctx.account_person_id,
  'accountPrincipalId',ctx.account_principal_id,'carrierId',ctx.carrier_id,
  'credentialAnchorId',ctx.anchor_id,'accountGrantId',p_grant,'requestId',p_request_id,
  'actorKind','delegated_practitioner_carrier');
 PERFORM pg_advisory_xact_lock(hashtextextended(p_grant::text||':'||k,0));
 SELECT * INTO inv FROM atlas.agent_command_invocations
  WHERE authorization_id=p_grant AND idempotency_key=k FOR UPDATE;
 IF FOUND THEN
  IF inv.carrier_id IS DISTINCT FROM ctx.carrier_id OR inv.principal_id IS DISTINCT FROM ctx.account_principal_id
   OR inv.command_key IS DISTINCT FROM p_command OR inv.command_version<>1
   OR inv.target IS DISTINCT FROM target OR inv.input IS DISTINCT FROM p_input
   OR inv.invocation_state<>'succeeded' OR NOT EXISTS(
    SELECT 1 FROM atlas.agent_command_invocation_events e WHERE e.invocation_id=inv.id
    AND e.event_kind='command_requested' AND e.evidence->'practitionerAssistance'=provenance) THEN
   RAISE EXCEPTION 'Assistance request replay differs or is unfinished' USING ERRCODE='23505';
  END IF;
  RETURN jsonb_build_object('contractVersion','atlas_practitioner_assistance_execution_v1',
   'invocationId',inv.id,'grantId',p_grant,'requestId',p_request_id,'command',p_command,
   'accountPersonId',ctx.account_person_id,'practitionerPersonId',ctx.practitioner_person_id,
   'replayed',true,'result',inv.result);
 END IF;
 -- Reuse canonical invocation/event custody; credential identifies the
 -- practitioner anchor, authorization identifies the separate owner grant.
 INSERT INTO atlas.agent_command_invocations(authorization_id,credential_id,carrier_id,principal_id,
  command_key,command_version,idempotency_key,target,input,authority_snapshot,invocation_state,
  confirmation_required,authorized_at)
 VALUES(p_grant,cred,ctx.carrier_id,ctx.account_principal_id,p_command,1,k,target,p_input,
  authority,'authorized',false,now()) RETURNING * INTO inv;
 INSERT INTO atlas.agent_command_invocation_events(invocation_id,event_kind,to_state,actor_kind,evidence)
 VALUES(inv.id,'command_requested','authorized','agent',authority||jsonb_build_object('practitionerAssistance',provenance));
 begin_result:=atlas.mark_delegated_agent_command_executing_service_v1(inv.id);
 IF begin_result->>'state' IS DISTINCT FROM 'executing' THEN
  RAISE EXCEPTION 'Canonical invocation not admitted' USING ERRCODE='42501';
 END IF;
 CASE p_command
 WHEN 'personal.task.create' THEN
  -- The native creation core stores the task OWNER, not a human actor.
  -- Actual delegated actor is recorded by this same-transaction invocation.
  response:=atlas.create_atlas_task_initial_details_operation_core_v1(
   ctx.account_user_id,ctx.account_principal_id,p_input->>'sentence',v_due_date,
   'practitioner:'||p_grant::text||':'||p_request_id::text,p_input->>'details');
  IF coalesce((response->>'ok')::boolean,false) IS NOT TRUE OR jsonb_typeof(response->'task') IS DISTINCT FROM 'object'
   OR NOT EXISTS(SELECT 1 FROM atlas.task_entries t WHERE t.id=(response->'task'->>'id')::uuid
    AND t.owner_user_id=ctx.account_user_id AND t.principal_id=ctx.account_principal_id
    AND t.source_action_id='practitioner:'||p_grant::text||':'||p_request_id::text) THEN
   RAISE EXCEPTION 'Canonical Task receipt unavailable' USING ERRCODE='PT409';
  END IF;
 WHEN 'personal.task.read' THEN
  -- Account scope is not permission to disclose another owner's shared Task.
  IF NOT EXISTS(SELECT 1 FROM atlas.task_entries t WHERE t.id=v_task_id
   AND t.owner_user_id=ctx.account_user_id AND t.principal_id=ctx.account_principal_id) THEN
   RAISE EXCEPTION 'Owned Task unavailable' USING ERRCODE='42501';
  END IF;
  response:=atlas.read_personal_task_text_date_operation_core_v1(ctx.account_user_id,ctx.account_principal_id,v_task_id);
  IF response IS NULL OR jsonb_typeof(response) IS DISTINCT FROM 'object' THEN
   RAISE EXCEPTION 'Canonical Task receipt unavailable' USING ERRCODE='PT409';
  END IF;
 WHEN 'personal.task.search' THEN
  -- Reuse native search. Its source cursor can traverse shared incoming
  -- Tasks; disclose only account-owned originals and preserve the original
  -- cursor/hasMore even if the resulting page is sparse.
  response:=atlas.personal_task_search_operation_core_v1(ctx.account_user_id,ctx.account_principal_id,
   p_input->>'query',p_input->>'status',(p_input->>'includeArchived')::boolean,
   (p_input->>'limit')::integer,(p_input->>'offset')::integer);
  IF jsonb_typeof(response->'items') IS DISTINCT FROM 'array' THEN
   RAISE EXCEPTION 'Canonical Task search receipt unavailable' USING ERRCODE='PT409';
  END IF;
  SELECT coalesce(jsonb_agg(item ORDER BY ordinal),'[]'::jsonb) INTO filtered
  FROM jsonb_array_elements(response->'items') WITH ORDINALITY AS e(item,ordinal)
  WHERE EXISTS(SELECT 1 FROM atlas.task_entries t WHERE t.id=(item->>'taskId')::uuid
   AND t.owner_user_id=ctx.account_user_id AND t.principal_id=ctx.account_principal_id);
  response:=jsonb_set(response,'{items}',filtered)||jsonb_build_object('ok',true,'ownedOriginalsOnly',true);
 WHEN 'personal.task.update','personal.task.set_completion','personal.task.remove' THEN
  SELECT * INTO original FROM atlas.task_entries t WHERE t.id=v_task_id
   AND t.owner_user_id=ctx.account_user_id AND t.principal_id=ctx.account_principal_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Owned Task unavailable' USING ERRCODE='42501'; END IF;
  IF original.amendment_revision IS DISTINCT FROM v_revision OR original.status IS DISTINCT FROM p_input->>'expectedStatus' THEN
   RAISE EXCEPTION 'Task changed; read again' USING ERRCODE='PT409';
  END IF;
  -- Do not attribute shared Work events or another Person's completion
  -- to the owner. Shared operations need their actor-aware native contract.
  IF original.archived_at IS NOT NULL OR EXISTS(SELECT 1 FROM atlas.personal_task_assignment_revisions_v1 x WHERE x.task_id=v_task_id) THEN
   RAISE EXCEPTION 'Shared or archived Task requires its own governed operation' USING ERRCODE='42501';
  END IF;
  IF p_command='personal.task.update' THEN
   response:=atlas.amend_personal_task_text_date_operation_core_v1(ctx.account_user_id,ctx.account_principal_id,v_task_id,v_revision,p_input->>'sentence',v_due_date);
   IF response->>'taskId' IS DISTINCT FROM v_task_id::text THEN RAISE EXCEPTION 'Task edit receipt unavailable' USING ERRCODE='PT409'; END IF;
  ELSIF p_command='personal.task.set_completion' THEN
   response:=atlas.set_atlas_task_done_operation_core_v1(ctx.account_user_id,ctx.account_principal_id,v_task_id,desired_done);
   IF response->'task'->>'id' IS DISTINCT FROM v_task_id::text
    OR response->'task'->>'status' IS DISTINCT FROM (CASE WHEN desired_done THEN 'done' ELSE 'open' END) THEN
    RAISE EXCEPTION 'Task completion receipt unavailable' USING ERRCODE='PT409';
   END IF;
  ELSE
   response:=atlas.delete_unlinked_personal_task_operation_core_v1(ctx.account_user_id,ctx.account_principal_id,v_task_id);
   IF response->>'deletedTaskId' IS DISTINCT FROM v_task_id::text OR EXISTS(SELECT 1 FROM atlas.task_entries t WHERE t.id=v_task_id) THEN
    RAISE EXCEPTION 'Task removal receipt unavailable' USING ERRCODE='PT409';
   END IF;
  END IF;
  IF coalesce((response->>'ok')::boolean,false) IS NOT TRUE THEN
   RAISE EXCEPTION 'Canonical Task mutation unavailable' USING ERRCODE='PT409';
  END IF;
 WHEN 'personal.household.members.read' THEN
  response:=atlas.personal_household_members_operation_core_v1(ctx.account_user_id);
  IF coalesce((response->>'ok')::boolean,false) IS NOT TRUE OR jsonb_typeof(response->'members') IS DISTINCT FROM 'array' THEN
   RAISE EXCEPTION 'Household read receipt unavailable' USING ERRCODE='PT409';
  END IF;
 WHEN 'personal.household.member.upsert' THEN
  IF atlas.current_household_for_actor_operation_core_v1(ctx.account_user_id) IS DISTINCT FROM current_household THEN
   RAISE EXCEPTION 'Selected Household changed' USING ERRCODE='42501';
  END IF;
  -- Never modify the identity of an independently connected Person.
  IF v_member_id IS NOT NULL THEN
   PERFORM 1 FROM atlas.household_members m WHERE m.id=v_member_id AND m.household_id=current_household
    AND m.active AND m.person_id IS NULL AND m.user_id IS NULL AND m.household_role IS DISTINCT FROM 'principal' FOR UPDATE;
   IF NOT FOUND OR EXISTS(SELECT 1 FROM atlas.household_member_identity_links l WHERE l.household_member_id=v_member_id AND l.link_state='active') THEN
    RAISE EXCEPTION 'Unlinked display member required' USING ERRCODE='42501';
   END IF;
  END IF;
  response:=atlas.personal_household_upsert_member_operation_core_v1(ctx.account_user_id,
   jsonb_build_object('memberId',v_member_id,'displayName',p_input->>'displayName','relationship',p_input->>'relationship',
    'requestKey','practitioner:'||p_grant::text||':'||p_request_id::text),current_household);
  IF coalesce((response->>'ok')::boolean,false) IS NOT TRUE OR jsonb_typeof(response->'member') IS DISTINCT FROM 'object'
   OR (v_member_id IS NOT NULL AND response->'member'->>'id' IS DISTINCT FROM v_member_id::text)
   OR NOT EXISTS(SELECT 1 FROM atlas.household_members m WHERE m.id=(response->'member'->>'id')::uuid AND m.household_id=current_household) THEN
   RAISE EXCEPTION 'Household member receipt unavailable' USING ERRCODE='PT409';
  END IF;
 WHEN 'personal.assignment.people.read' THEN
  response:=atlas.personal_connected_task_choices_operation_core_v1(ctx.account_user_id,ctx.account_principal_id);
  IF response->>'actorPersonId' IS DISTINCT FROM ctx.account_person_id::text OR jsonb_typeof(response->'items') IS DISTINCT FROM 'array' THEN
   RAISE EXCEPTION 'Account connection receipt unavailable' USING ERRCODE='PT409'; END IF;
 WHEN 'personal.assignment.read' THEN
  -- The entrusted account's original only; an incoming shared Task does not
  -- expand consent into another owner's notebook.
  IF NOT EXISTS(SELECT 1 FROM atlas.task_entries t WHERE t.id=v_task_id AND t.owner_user_id=ctx.account_user_id AND t.principal_id=ctx.account_principal_id) THEN
   RAISE EXCEPTION 'Owned original unavailable' USING ERRCODE='42501'; END IF;
  response:=atlas.read_personal_task_assignment_operation_core_v1(ctx.account_user_id,ctx.account_principal_id,v_task_id);
  IF response->>'taskId' IS DISTINCT FROM v_task_id::text OR response->>'ownerPersonId' IS DISTINCT FROM ctx.account_person_id::text
   OR response->>'actorPersonId' IS DISTINCT FROM ctx.account_person_id::text OR response->>'isOriginalOwner' IS DISTINCT FROM 'true' THEN
   RAISE EXCEPTION 'Assignment read receipt unavailable' USING ERRCODE='PT409'; END IF;
 WHEN 'personal.assignment.sent.read' THEN
  response:=atlas.personal_sent_original_tasks_operation_core_v1(ctx.account_user_id,ctx.account_principal_id,
   (p_input->>'limit')::integer,(p_input->>'beforeId')::uuid);
  IF jsonb_typeof(response->'items') IS DISTINCT FROM 'array' OR response->>'activeResponsibility' IS DISTINCT FROM 'false' THEN
   RAISE EXCEPTION 'Sent-original receipt unavailable' USING ERRCODE='PT409'; END IF;
 WHEN 'teaching.private.course.authoring.read' THEN
  IF course_operation='catalog' THEN
   response:=atlas.private_course_catalog_operation_core_v1(ctx.account_person_id);
   SELECT coalesce(jsonb_agg(item ORDER BY ordinal),'[]'::jsonb) INTO filtered
    FROM jsonb_array_elements(response->'courses') WITH ORDINALITY AS e(item,ordinal)
    WHERE EXISTS(SELECT 1 FROM atlas.teaching_courses c WHERE c.id=(item->>'courseId')::uuid
     AND c.created_by_person_entity_id=ctx.account_person_id AND c.ledger_id IS NULL);
   response:=jsonb_set(response,'{courses}',filtered);
  ELSE
   v_course_id:=atlas.require_delegated_private_course_v1(v_course_id,ctx.account_person_id,false);
   IF v_unit_id IS NOT NULL AND NOT EXISTS(SELECT 1 FROM atlas.teaching_course_units u WHERE u.unit_id=v_unit_id AND u.course_id=v_course_id) THEN
    RAISE EXCEPTION 'Authorized Unit required' USING ERRCODE='42501'; END IF;
   IF course_operation='unit_material_read' THEN
    response:=atlas.private_course_unit_read_operation_core_v1(v_course_id,v_unit_id);
   ELSE
    response:=atlas.private_course_management_read_core_v1(v_course_id,course_operation,v_unit_id,course_revision,course_reference);
   END IF;
   IF response->>'courseId' IS DISTINCT FROM v_course_id::text THEN RAISE EXCEPTION 'Course read receipt unavailable' USING ERRCODE='PT409'; END IF;
  END IF;
  IF jsonb_typeof(response) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'Course source unavailable' USING ERRCODE='PT409'; END IF;
  response:=response||jsonb_build_object('ok',true);
 WHEN 'teaching.private.course.create','teaching.private.course.authoring.write' THEN
  -- Owner-side entitlement and Course custody are distinct from the
  -- practitioner who authors the new revision. No fabricated signed claims.
  IF NOT titus.authoring_grant_current_active_v1(ctx.account_person_id) THEN
   RAISE EXCEPTION 'Current account owner Titus authoring access required' USING ERRCODE='42501'; END IF;
  SELECT p.user_id INTO STRICT practitioner_user FROM atlas.principals p
   WHERE p.id=ctx.practitioner_principal_id AND p.person_id=ctx.practitioner_person_id AND p.status='active';
  IF atlas.personal_task_ready_person_v1(practitioner_user) IS DISTINCT FROM ctx.practitioner_person_id THEN
   RAISE EXCEPTION 'Practitioner identity no longer current' USING ERRCODE='42501'; END IF;
  IF course_operation='course_create' THEN
   -- The native founding tuple is the immutable private Course custody
   -- identity. Link it directly to this canonical invocation (not an
   -- arbitrary client request), whose event records the actual practitioner.
   course_receipt:=atlas.private_course_create_operation_core_v1(ctx.account_user_id,ctx.account_person_id,inv.id,course_payload->>'title');
   v_course_id:=(course_receipt->>'courseId')::uuid;
   PERFORM atlas.require_delegated_private_course_v1(v_course_id,ctx.account_person_id,false);
   IF NOT EXISTS(SELECT 1 FROM atlas.teaching_courses c WHERE c.id=v_course_id AND c.create_request_id=inv.id
    AND c.created_by_person_entity_id=ctx.account_person_id AND c.created_by_auth_user_id=ctx.account_user_id) THEN
    RAISE EXCEPTION 'Course founding custody receipt unavailable' USING ERRCODE='PT409'; END IF;
  ELSE
   v_course_id:=atlas.require_delegated_private_course_v1(v_course_id,ctx.account_person_id,true);
   IF v_unit_id IS NOT NULL AND NOT EXISTS(SELECT 1 FROM atlas.teaching_course_units u WHERE u.unit_id=v_unit_id AND u.course_id=v_course_id) THEN
    RAISE EXCEPTION 'Authorized Unit required' USING ERRCODE='42501'; END IF;
   -- Standing assistance is not the separate human decision to remove
   -- composition members. Existing owner confirmation path stays untouched.
   IF course_operation='composition_save' AND atlas.sk101_composition_removes_members_v1(v_course_id,course_expected_revision,course_payload->'members') THEN
    RAISE EXCEPTION 'Owner signed composition removal required' USING ERRCODE='42501'; END IF;
   IF course_operation='unit_create' THEN
    PERFORM atlas.private_course_unit_create_operation_core_v1(v_course_id,practitioner_user,ctx.practitioner_person_id,v_course_id,inv.id,course_payload->>'kind',course_payload->>'title');
    SELECT * INTO STRICT course_unit FROM atlas.teaching_course_units u WHERE u.course_id=v_course_id AND u.create_request_id=inv.id
     AND u.created_by_person_entity_id=ctx.practitioner_person_id AND u.created_by_auth_user_id=practitioner_user;
    v_unit_id:=course_unit.unit_id;
    course_receipt:=jsonb_build_object('contractVersion','atlas_private_course_unit_create_v1','unitId',v_unit_id,'kind',course_unit.kind,'title',course_unit.title,'position',course_unit.display_position);
   ELSIF course_operation='unit_material_save' THEN
    PERFORM atlas.private_course_unit_save_operation_core_v1(v_course_id,practitioner_user,ctx.practitioner_person_id,v_unit_id,inv.id,course_expected_revision,course_payload->>'text');
    SELECT * INTO STRICT unit_revision FROM atlas.teaching_course_unit_revisions r WHERE r.unit_id=v_unit_id AND r.edit_request_id=inv.id
     AND r.recorded_by_person_entity_id=ctx.practitioner_person_id AND r.recorded_by_auth_user_id=practitioner_user;
    course_receipt:=jsonb_build_object('contractVersion','atlas_private_course_unit_save_v1','unitId',v_unit_id,'revisionId',unit_revision.revision_id,
     'revisionNumber',unit_revision.revision_number,'textLength',length(unit_revision.body_text));
   ELSE
    course_receipt:=atlas.private_course_management_write_core_v1(v_course_id,practitioner_user,ctx.practitioner_person_id,course_operation,v_unit_id,inv.id,course_expected_revision,course_payload);
   END IF;
  END IF;
  IF v_course_id IS NULL OR jsonb_typeof(course_receipt) IS DISTINCT FROM 'object' THEN
   RAISE EXCEPTION 'Canonical Course receipt unavailable' USING ERRCODE='PT409'; END IF;
  response:=jsonb_build_object('ok',true,'contractVersion','atlas_private_course_authoring_write_v1','operation',course_operation,
   'courseId',v_course_id,'unitId',v_unit_id,'requestId',inv.id,'receipt',course_receipt);
 WHEN 'personal.onboarding.evidence.prepare' THEN
  -- No workspace query, source-custody grant or canonical Foundry mutation.
  -- The actual input and practitioner identity are held in the existing
  -- invocation and append-only command_requested event. The recipient
  -- decides independently whether to capture the source as evidence.
  response:=jsonb_build_object('ok',true,'contractVersion','atlas_practitioner_evidence_proposal_v1',
   'proposalId',inv.id,'title',p_input->>'title','state','prepared_for_owner_review',
   'canonicalMutation',false,'foundryAccess',false);
 WHEN 'teaching.private.course.catalog' THEN
  response:=atlas.private_course_catalog_operation_core_v1(ctx.account_person_id);
  IF jsonb_typeof(response->'courses') IS DISTINCT FROM 'array' THEN
   RAISE EXCEPTION 'Course catalog receipt unavailable' USING ERRCODE='PT409';
  END IF;
  SELECT coalesce(jsonb_agg(item ORDER BY ordinal),'[]'::jsonb) INTO filtered
  FROM jsonb_array_elements(response->'courses') WITH ORDINALITY AS e(item,ordinal)
  WHERE EXISTS(SELECT 1 FROM atlas.teaching_courses c WHERE c.id=(item->>'courseId')::uuid
    AND c.created_by_person_entity_id=ctx.account_person_id AND c.ledger_id IS NULL);
  response:=jsonb_set(response,'{courses}',filtered)||jsonb_build_object('ok',true);
 END CASE;
 completion_result:=atlas.complete_delegated_agent_command_service_v1(inv.id,true,response,'{}'::jsonb);
 IF completion_result->>'state' IS DISTINCT FROM 'succeeded'
 OR completion_result->'result' IS DISTINCT FROM response THEN
  RAISE EXCEPTION 'Canonical execution receipt unavailable' USING ERRCODE='PT409';
 END IF;
 RETURN jsonb_build_object('contractVersion','atlas_practitioner_assistance_execution_v1',
  'invocationId',inv.id,'grantId',p_grant,'requestId',p_request_id,'command',p_command,
  'accountPersonId',ctx.account_person_id,'practitionerPersonId',ctx.practitioner_person_id,
  'replayed',false,'result',response);
END;
$$;
REVOKE ALL ON FUNCTION atlas.practitioner_assistance_implemented_commands_v1()
 FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.execute_practitioner_assistance_service_v1(text,uuid,uuid,text,uuid,jsonb)
 FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.execute_practitioner_assistance_service_v1(text,uuid,uuid,text,uuid,jsonb)
 TO service_role;


-- Recipient-owned review of previously entrusted material. The review survives
-- revocation: revocation stops new practitioner work, not the owner's access
-- to already-delivered source material. No other account may inspect it.
CREATE FUNCTION public.list_practitioner_evidence_proposals_self_api_v1()
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE owner_id uuid:=atlas.practitioner_assistance_owner_v1(); items jsonb;
BEGIN
 SELECT coalesce(jsonb_agg(jsonb_build_object(
  'proposalId',i.id,'preparedAt',i.completed_at,'source',i.input,
  'practitionerPersonId',e.evidence->'practitionerAssistance'->>'practitionerPersonId',
  'adoptedWorkspaceId',f.workspace_id,'adoptedEntryId',f.event_id
 ) ORDER BY i.completed_at DESC,i.id),'[]'::jsonb)
 INTO items FROM (
  SELECT * FROM atlas.agent_command_invocations
  WHERE principal_id=owner_id AND command_key='personal.onboarding.evidence.prepare'
   AND command_version=1 AND invocation_state='succeeded'
   AND result->>'contractVersion'='atlas_practitioner_evidence_proposal_v1'
  ORDER BY completed_at DESC,id LIMIT 80
 ) i JOIN atlas.delegated_agent_authorizations a ON a.id=i.authorization_id AND a.principal_id=owner_id
  AND a.basis->>'practitionerAssistanceProfile'='account_onboarding_v1'
 JOIN atlas.agent_command_invocation_events e ON e.invocation_id=i.id AND e.event_kind='command_requested'
  AND e.evidence->'practitionerAssistance'->>'accountGrantId'=a.id::text
 LEFT JOIN foundry.events f ON f.event_id='foundry-reality-intake-'||i.id::text
  AND EXISTS(SELECT 1 FROM foundry.workspace_authority_registry_v1 w WHERE w.workspace_id=f.workspace_id AND w.owner_principal_id=owner_id)
 WHERE e.evidence->'practitionerAssistance'->>'accountPrincipalId'=owner_id::text;
 RETURN jsonb_build_object('contractVersion','atlas_practitioner_evidence_proposals_v1','items',items);
END;
$$;

-- An actual signed owner chooses the existing workspace. Native signed
-- capture records the human who accepted this evidence, not a fabricated
-- practitioner Auth session. Preserve the exact original text, attribution
-- as supplied (not verified authorship), and immutable proposal reference.
CREATE FUNCTION public.adopt_practitioner_evidence_proposal_self_api_v1(p_proposal uuid,p_workspace text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'pg_catalog' AS $$
DECLARE owner_id uuid:=atlas.practitioner_assistance_owner_v1(); i atlas.agent_command_invocations%ROWTYPE;
 provenance jsonb; original_text text; receipt jsonb;
BEGIN
 IF p_proposal IS NULL OR p_workspace IS NULL OR length(p_workspace)>180 THEN
  RAISE EXCEPTION 'Exact proposal and workspace required' USING ERRCODE='22023';
 END IF;
 SELECT inv.* INTO i FROM atlas.agent_command_invocations inv
 JOIN atlas.delegated_agent_authorizations a ON a.id=inv.authorization_id AND a.principal_id=owner_id
 WHERE inv.id=p_proposal AND inv.principal_id=owner_id AND inv.command_key='personal.onboarding.evidence.prepare'
  AND inv.command_version=1 AND inv.invocation_state='succeeded'
  AND inv.result->>'contractVersion'='atlas_practitioner_evidence_proposal_v1'
  AND a.basis->>'practitionerAssistanceProfile'='account_onboarding_v1';
 IF NOT FOUND THEN RAISE EXCEPTION 'Prepared evidence unavailable' USING ERRCODE='42501'; END IF;
 SELECT e.evidence->'practitionerAssistance' INTO STRICT provenance
 FROM atlas.agent_command_invocation_events e WHERE e.invocation_id=i.id AND e.event_kind='command_requested'
  AND e.evidence->'practitionerAssistance'->>'accountPrincipalId'=owner_id::text
  AND e.evidence->'practitionerAssistance'->>'accountGrantId'=i.authorization_id::text;
 IF NOT EXISTS(SELECT 1 FROM foundry.workspace_authority_registry_v1 w
  WHERE w.workspace_id=p_workspace AND w.owner_principal_id=owner_id AND w.revoked_at IS NULL
  AND w.suspended_at IS NULL AND w.custody_review_state NOT IN ('revoked','suspended')) THEN
  RAISE EXCEPTION 'Owned active workspace required' USING ERRCODE='42501';
 END IF;
 original_text:='Practitioner-prepared source; accepted for unresolved evidence by signed workspace owner.'
  || E'\nProposal: '||i.id::text||E'\nPractitioner Person: '||(provenance->>'practitionerPersonId')
  ||E'\nTitle: '||(i.input->>'title')||E'\nSource reference: '||(i.input->>'sourceRef')
  ||E'\nAttributed original author (as supplied): '||coalesce(i.input->>'originalAuthor','Unspecified')
  ||E'\n\nOriginal text follows verbatim:\n'||(i.input->>'originalText');
 receipt:=atlas.capture_foundry_reality_input_self_api_v1(p_workspace,i.id,original_text,
  i.input->'segments','authorized_source_reference',NULL);
 IF coalesce((receipt->>'ok')::boolean,false) IS NOT TRUE
  OR receipt->>'workspaceId' IS DISTINCT FROM p_workspace
  OR receipt->>'entryId' IS DISTINCT FROM ('foundry-reality-intake-'||i.id::text)
  OR NOT EXISTS(SELECT 1 FROM foundry.events f WHERE f.workspace_id=p_workspace
   AND f.event_id=receipt->>'entryId' AND f.envelope->'payload'->>'original_text'=original_text
   AND f.envelope->'payload'->>'author_principal_id'=owner_id::text) THEN
  RAISE EXCEPTION 'Native evidence receipt unavailable' USING ERRCODE='PT409';
 END IF;
 RETURN jsonb_build_object('contractVersion','atlas_practitioner_evidence_adoption_v1','proposalId',i.id,
  'workspaceId',p_workspace,'entryId',receipt->>'entryId','replayed',receipt->'replayed',
  'canonicalMutation',false,'foundryAccess',false);
END;
$$;
REVOKE ALL ON FUNCTION public.list_practitioner_evidence_proposals_self_api_v1(),
 public.adopt_practitioner_evidence_proposal_self_api_v1(uuid,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.list_practitioner_evidence_proposals_self_api_v1(),
 public.adopt_practitioner_evidence_proposal_self_api_v1(uuid,text) TO authenticated;

COMMIT;
