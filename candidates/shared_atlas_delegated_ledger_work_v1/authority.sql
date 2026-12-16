-- HELD development source for issue #3835. Disposable clone only.
-- This slice has no Work writer and is not a release migration.
BEGIN;

CREATE FUNCTION atlas.operational_ledger_work_commands_v1()
RETURNS text[] LANGUAGE sql IMMUTABLE SECURITY INVOKER SET search_path='pg_catalog'
AS $body$ SELECT ARRAY[
 'ledger.work.ledgers.read','ledger.work.people.read','ledger.work.create',
 'ledger.work.read','ledger.work.list','ledger.work.reassign']::text[] $body$;
REVOKE ALL ON FUNCTION atlas.operational_ledger_work_commands_v1() FROM PUBLIC,anon,authenticated,service_role;

INSERT INTO atlas.agent_command_definitions
(command_key,command_version,label,scope_kind,execution_class,confirmation_requirement,
 operation_class_key,capability_key,capability_version,handler_key,status,input_contract,target_contract,metadata)
SELECT v.command,1,v.label,'ledger',v.class,'none',NULL,NULL,NULL,v.command||'.v1','active',
 jsonb_build_object('contractVersion','atlas_delegated_command_transport_v1','action',v.action,'additionalProperties',false),
 jsonb_build_object('kind','ledger','required',jsonb_build_array()),
 jsonb_build_object('serviceFunction',v.rpc,'authority','exact_signed_ledger_root_v1','receipt',v.receipt)
FROM (VALUES
 ('ledger.work.ledgers.read','Read authorized Ledger headers','read','read','shared_atlas_ledger_work_ledgers_service_v1','atlas_ledger_work_ledgers_v1'),
 ('ledger.work.people.read','Read eligible connected Persons','read','read','shared_atlas_ledger_work_people_service_v1','atlas_ledger_work_people_v1'),
 ('ledger.work.create','Create one original Ledger Work','commit','create','shared_atlas_ledger_work_create_service_v1','atlas_ledger_work_creation_v1'),
 ('ledger.work.read','Read one original Ledger Work','read','read','shared_atlas_ledger_work_read_service_v1','atlas_ledger_work_read_v1'),
 ('ledger.work.list','List exact Ledger accountability','read','read','shared_atlas_ledger_work_list_service_v1','atlas_ledger_work_list_v1'),
 ('ledger.work.reassign','Change original Work responsibility','commit','update','shared_atlas_ledger_work_reassign_service_v1','canonical_work_direct_reassignment_v1')
) v(command,label,class,action,rpc,receipt);

-- Actor coordinates are supplied only by the signed enrollment or by the
-- locked operational credential anchor. This routine is private and never an
-- RPC. It reproduces the current native two-root, seat and participation gate.
CREATE FUNCTION atlas.operational_ledger_work_context_v1(
 p_user uuid,p_principal uuid,p_ledger uuid)
RETURNS TABLE(person_id uuid,organization_id uuid,seat_id uuid,primary_ledger_id uuid)
LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path='pg_catalog'
AS $body$
DECLARE p atlas.principals%ROWTYPE; n integer; selected_seat uuid;v_org uuid;
BEGIN
 IF p_user IS NULL OR p_principal IS NULL OR p_ledger IS NULL THEN
  RAISE EXCEPTION 'Exact actor and Ledger required' USING ERRCODE='42501'; END IF;
 SELECT * INTO p FROM atlas.principals p0
 WHERE p0.id=p_principal AND p0.user_id=p_user AND p0.status='active'
 AND p0.person_id IS NOT NULL;
 IF NOT FOUND OR (SELECT count(*) FROM atlas.principals
   WHERE user_id=p_user AND status='active')<>1
 OR NOT EXISTS(SELECT 1 FROM auth.users u WHERE u.id=p_user AND u.deleted_at IS NULL
   AND (u.banned_until IS NULL OR u.banned_until<=now()))
 OR NOT EXISTS(SELECT 1 FROM reality.auth_person_bindings b
   JOIN reality.entities e ON e.id=b.person_entity_id
   WHERE b.auth_user_id=p_user AND b.person_entity_id=p.person_id
   AND b.binding_state='active' AND b.retired_at IS NULL
   AND e.entity_kind='person' AND e.identity_state='canonical')
 OR (SELECT count(*) FROM reality.auth_person_bindings b WHERE b.auth_user_id=p_user
   AND b.binding_state='active' AND b.retired_at IS NULL)<>1
 OR NOT EXISTS(SELECT 1 FROM personal.atlases pa WHERE pa.person_entity_id=p.person_id
   AND pa.atlas_state='active' AND pa.native)
 THEN RAISE EXCEPTION 'Current canonical Person required' USING ERRCODE='42501'; END IF;

 SELECT count(*),(array_agg(lop.organization_id))[1] INTO n,v_org
 FROM atlas.ledger_organization_participations lop
 JOIN atlas.ledgers al ON al.id=lop.ledger_id AND al.status='active'
 JOIN ledger.ledgers nl ON nl.id=al.id AND nl.ledger_state='active' AND nl.retired_at IS NULL
 WHERE lop.ledger_id=p_ledger AND lop.status='active' AND lop.ended_at IS NULL
 AND lop.participation_kind IN ('governing','operating');
 IF n<>1 OR v_org IS NULL THEN
  RAISE EXCEPTION 'Unique active Ledger organization required' USING ERRCODE='42501'; END IF;

 SELECT count(*),(array_agg(lop.ledger_id))[1] INTO n,primary_ledger_id
 FROM atlas.ledger_organization_participations lop
 JOIN atlas.ledgers al ON al.id=lop.ledger_id AND al.status='active'
 WHERE lop.organization_id=v_org AND lop.status='active' AND lop.ended_at IS NULL
 AND lop.participation_kind='governing' AND lop.is_compatibility_primary;
 IF n<>1 OR primary_ledger_id IS NULL THEN
  RAISE EXCEPTION 'Unique organization governing Ledger required' USING ERRCODE='42501'; END IF;

 IF NOT EXISTS(SELECT 1 FROM atlas.principal_ledger_authorities a
   JOIN atlas.ledgers l ON l.id=a.ledger_id AND l.status='active'
   WHERE a.principal_id=p_principal AND a.ledger_id=p_ledger
   AND a.authority_kind='root_governing' AND a.status='active')
 OR NOT EXISTS(SELECT 1 FROM atlas.principal_ledger_authorities a
   JOIN atlas.ledgers l ON l.id=a.ledger_id AND l.status='active'
   WHERE a.principal_id=p_principal AND a.ledger_id=primary_ledger_id
   AND a.authority_kind='root_governing' AND a.status='active')
 OR NOT atlas.principal_has_ledger_authority_v1(p_principal,p_ledger)
 OR NOT atlas.principal_has_ledger_authority_v1(p_principal,primary_ledger_id)
 THEN RAISE EXCEPTION 'Both native and organization governing roots required' USING ERRCODE='42501'; END IF;

 SELECT s.id INTO selected_seat FROM ledger.seats s
 WHERE s.ledger_id=p_ledger AND s.person_entity_id=p.person_id
 AND s.seat_state='active' ORDER BY s.began_at DESC,s.id LIMIT 1;
 IF selected_seat IS NULL OR NOT EXISTS(SELECT 1 FROM ledger.seats s
   WHERE s.id=selected_seat AND s.ended_at IS NULL)
 OR NOT atlas.person_has_native_ledger_connection_v1(v_org,p_ledger,p.person_id)
 THEN RAISE EXCEPTION 'Current native Ledger seat required' USING ERRCODE='42501'; END IF;
 person_id:=p.person_id;organization_id:=v_org;seat_id:=selected_seat;
 RETURN NEXT;
END
$body$;
REVOKE ALL ON FUNCTION atlas.operational_ledger_work_context_v1(uuid,uuid,uuid)
 FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION atlas.operational_ledger_work_grant_current_v1(p_grant uuid,p_anchor uuid)
RETURNS boolean LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path='pg_catalog'
AS $body$
DECLARE g atlas.delegated_agent_authorizations%ROWTYPE;
 a atlas.delegated_agent_authorizations%ROWTYPE; c record;k text; d atlas.agent_command_definitions%ROWTYPE;
 decision jsonb;
BEGIN
 SELECT * INTO g FROM atlas.delegated_agent_authorizations WHERE id=p_grant;
 SELECT * INTO a FROM atlas.delegated_agent_authorizations WHERE id=p_anchor;
 IF g.id IS NULL OR a.id IS NULL OR NOT atlas.operational_connection_anchor_current_v1(a.id)
 OR g.carrier_id IS DISTINCT FROM a.carrier_id OR g.principal_id IS DISTINCT FROM a.principal_id
 OR g.created_by_user_id IS DISTINCT FROM a.created_by_user_id
 OR g.ledger_id IS NULL OR g.delegating_seat_id IS NULL
 OR g.authorization_state<>'active' OR g.begins_at>now() OR (g.ends_at IS NOT NULL AND g.ends_at<=now())
 OR g.max_execution_class<>'commit'
 OR g.allowed_command_keys IS DISTINCT FROM atlas.operational_ledger_work_commands_v1()
 OR g.denied_command_keys IS DISTINCT FROM ARRAY[]::text[]
 OR g.scope IS DISTINCT FROM jsonb_build_object('targetKinds',jsonb_build_array('ledger'),
  'targetIds',jsonb_build_array(g.ledger_id::text),'operationalAnchorId',a.id::text)
 OR g.confirmation_policy IS DISTINCT FROM '{"forceAllCommits":false}'::jsonb
 OR g.purpose IS DISTINCT FROM 'Owner-approved private ChatGPT Ledger Work'
 OR g.basis->>'establishedBy' IS DISTINCT FROM 'principal_self_api'
 OR g.basis->>'userId' IS DISTINCT FROM g.created_by_user_id::text
 OR EXISTS(SELECT 1 FROM atlas.delegated_agent_authorizations x
    WHERE x.id<>g.id AND x.carrier_id=g.carrier_id AND x.principal_id=g.principal_id
    AND x.ledger_id=g.ledger_id AND x.authorization_state='active'
    AND x.begins_at<=now() AND (x.ends_at IS NULL OR x.ends_at>now())
    AND x.allowed_command_keys&&atlas.operational_ledger_work_commands_v1())
 THEN RETURN false; END IF;
 BEGIN
  SELECT * INTO STRICT c FROM atlas.operational_ledger_work_context_v1(
   g.created_by_user_id,g.principal_id,g.ledger_id);
 EXCEPTION WHEN OTHERS THEN RETURN false; END;
 IF c.seat_id IS DISTINCT FROM g.delegating_seat_id THEN RETURN false; END IF;
 FOREACH k IN ARRAY atlas.operational_ledger_work_commands_v1() LOOP
  SELECT * INTO d FROM atlas.agent_command_definitions
  WHERE command_key=k AND command_version=1;
  IF d.command_key IS NULL OR d.status<>'active' OR d.scope_kind<>'ledger'
    OR d.confirmation_requirement<>'none' OR d.target_contract->>'kind'<>'ledger'
    OR d.execution_class IS DISTINCT FROM (CASE WHEN k IN
     ('ledger.work.create','ledger.work.reassign') THEN 'commit' ELSE 'read' END)
  THEN RETURN false; END IF;
  decision:=atlas.evaluate_delegated_agent_command_target_authority_v1(
   g.id,k,1,jsonb_build_object('kind','ledger','id',g.ledger_id::text));
  IF decision->>'allowed' IS DISTINCT FROM 'true'
    OR decision->>'confirmationRequired' IS DISTINCT FROM 'false'
  THEN RETURN false; END IF;
 END LOOP;
 RETURN true;
END
$body$;
REVOKE ALL ON FUNCTION atlas.operational_ledger_work_grant_current_v1(uuid,uuid)
 FROM PUBLIC,anon,authenticated,service_role;

-- Signed owner selects a Ledger only. Carrier, Principal, seat and commands
-- are derived inside the existing signed authority and operational anchor.
CREATE FUNCTION public.shared_atlas_ledger_work_enroll_self_v1(p_ledger_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='pg_catalog'
AS $body$
DECLARE u uuid:=atlas.require_private_carrier_signed_user_v1();
 p atlas.principals%ROWTYPE;carrier atlas.delegated_agent_carriers%ROWTYPE;
 a atlas.delegated_agent_authorizations%ROWTYPE;c record; ids uuid[]; gid uuid;replayed boolean;
BEGIN
 SELECT * INTO STRICT p FROM atlas.principals WHERE user_id=u AND status='active';
 SELECT * INTO STRICT carrier FROM atlas.delegated_agent_carriers
 WHERE stable_key='chatgpt_atlas_private' AND provider_key='openai'
 AND carrier_kind='ai_agent' AND status='active'
 AND metadata->>'ownerPrincipalId'=p.id::text
 AND metadata->>'pluginId'='plugin_asdk_app_sites_4c5c75d7fb808191a0f80e42ba2ce6e1' FOR UPDATE;
 SELECT * INTO STRICT a FROM atlas.delegated_agent_authorizations x
 WHERE x.principal_id=p.id AND x.carrier_id=carrier.id
 AND atlas.operational_connection_anchor_current_v1(x.id) FOR SHARE;
 SELECT * INTO STRICT c FROM atlas.operational_ledger_work_context_v1(u,p.id,p_ledger_id);
 SELECT array_agg(x.id ORDER BY x.id) INTO ids FROM atlas.delegated_agent_authorizations x
 WHERE x.carrier_id=carrier.id AND x.principal_id=p.id AND x.ledger_id=p_ledger_id
 AND x.authorization_state='active' AND x.begins_at<=now()
 AND (x.ends_at IS NULL OR x.ends_at>now())
 AND x.allowed_command_keys&&atlas.operational_ledger_work_commands_v1();
 IF coalesce(cardinality(ids),0)>1 THEN
  RAISE EXCEPTION 'Ambiguous exact Ledger grant' USING ERRCODE='40001'; END IF;
 replayed:=coalesce(cardinality(ids),0)=1;
 IF replayed THEN gid:=ids[1];
 ELSE
  gid:=atlas.establish_delegated_agent_authorization_self_api_v1(
   carrier.id,p_ledger_id,c.seat_id,'commit',atlas.operational_ledger_work_commands_v1(),
   ARRAY[]::text[],jsonb_build_object('targetKinds',jsonb_build_array('ledger'),
    'targetIds',jsonb_build_array(p_ledger_id::text),'operationalAnchorId',a.id::text),
   '{"forceAllCommits":false}'::jsonb,'Owner-approved private ChatGPT Ledger Work',NULL);
 END IF;
 IF NOT atlas.operational_ledger_work_grant_current_v1(gid,a.id) THEN
  RAISE EXCEPTION 'Exact Ledger grant unavailable' USING ERRCODE='42501'; END IF;
 RETURN jsonb_build_object('contractVersion','atlas_ledger_work_enrollment_v1',
  'ledgerId',p_ledger_id,'organizationId',c.organization_id,
  'authorizationId',gid,'anchorId',a.id,'replayed',replayed);
EXCEPTION WHEN no_data_found OR too_many_rows THEN
 RAISE EXCEPTION 'Unique signed owner authority required' USING ERRCODE='42501';
END
$body$;
REVOKE ALL ON FUNCTION public.shared_atlas_ledger_work_enroll_self_v1(uuid)
 FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.shared_atlas_ledger_work_enroll_self_v1(uuid) TO authenticated;

CREATE FUNCTION public.shared_atlas_ledger_work_revoke_self_v1(p_authorization_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='pg_catalog'
AS $body$
DECLARE u uuid:=atlas.require_private_carrier_signed_user_v1();
BEGIN
 IF NOT EXISTS(SELECT 1 FROM atlas.delegated_agent_authorizations g
 JOIN atlas.principals p ON p.id=g.principal_id AND p.user_id=u AND p.status='active'
 JOIN atlas.delegated_agent_carriers c ON c.id=g.carrier_id
 WHERE g.id=p_authorization_id AND g.created_by_user_id=u
 AND c.stable_key='chatgpt_atlas_private' AND c.provider_key='openai'
 AND c.metadata->>'ownerPrincipalId'=p.id::text
 AND g.ledger_id IS NOT NULL AND g.delegating_seat_id IS NOT NULL
 AND g.allowed_command_keys=atlas.operational_ledger_work_commands_v1()
 AND g.denied_command_keys=ARRAY[]::text[]
 AND g.scope->'targetKinds'=jsonb_build_array('ledger')
 AND g.scope->'targetIds'=jsonb_build_array(g.ledger_id::text)
 AND g.purpose='Owner-approved private ChatGPT Ledger Work'
 AND g.basis->>'establishedBy'='principal_self_api'
 AND g.basis->>'userId'=u::text)
 THEN RAISE EXCEPTION 'Current exact Ledger grant required' USING ERRCODE='42501'; END IF;
 RETURN atlas.revoke_delegated_agent_authorization_self_api_v1(
  p_authorization_id,'Owner revoked delegated Ledger Work');
END
$body$;
REVOKE ALL ON FUNCTION public.shared_atlas_ledger_work_revoke_self_v1(uuid)
 FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.shared_atlas_ledger_work_revoke_self_v1(uuid) TO authenticated;

-- Operational admission locks the existing credential anchor first, then the
-- exact independent Ledger grant for the duration of the service operation.
CREATE FUNCTION atlas.operational_ledger_work_actor_service_v1(
 p_token_hash text,p_command text,p_organization_id uuid,p_ledger_id uuid)
RETURNS TABLE(user_id uuid,principal_id uuid,person_id uuid,
 organization_id uuid,ledger_id uuid,authorization_id uuid)
LANGUAGE plpgsql SECURITY INVOKER SET search_path='pg_catalog'
AS $body$
DECLARE actor record;a atlas.delegated_agent_authorizations%ROWTYPE;
 g atlas.delegated_agent_authorizations%ROWTYPE;c record;
BEGIN
 IF p_command NOT IN ('ledger.work.people.read','ledger.work.create',
  'ledger.work.read','ledger.work.list','ledger.work.reassign')
 OR p_organization_id IS NULL OR p_ledger_id IS NULL THEN
  RAISE EXCEPTION 'Exact Ledger Work command and context required' USING ERRCODE='42501'; END IF;
 SELECT * INTO STRICT actor FROM atlas.operational_connection_actor_service_v1(
  p_token_hash,'operational.context.discover');
 SELECT * INTO STRICT a FROM atlas.delegated_agent_authorizations x
 WHERE x.id=actor.authorization_id;
 SELECT * INTO STRICT g FROM atlas.delegated_agent_authorizations x
 WHERE x.carrier_id=a.carrier_id AND x.principal_id=a.principal_id
 AND x.ledger_id=p_ledger_id AND x.authorization_state='active'
 AND x.begins_at<=now() AND (x.ends_at IS NULL OR x.ends_at>now())
 AND p_command=ANY(x.allowed_command_keys)
 FOR SHARE;
 IF NOT atlas.operational_ledger_work_grant_current_v1(g.id,a.id) THEN
  RAISE EXCEPTION 'Current exact Ledger grant required' USING ERRCODE='42501'; END IF;
 SELECT * INTO STRICT c FROM atlas.operational_ledger_work_context_v1(
  actor.user_id,actor.principal_id,p_ledger_id);
 IF c.organization_id IS DISTINCT FROM p_organization_id THEN
  RAISE EXCEPTION 'Exact organization and Ledger required' USING ERRCODE='42501'; END IF;
 user_id:=actor.user_id;principal_id:=actor.principal_id;person_id:=c.person_id;
 organization_id:=c.organization_id;ledger_id:=p_ledger_id;authorization_id:=g.id;
 RETURN NEXT;
EXCEPTION WHEN no_data_found OR too_many_rows THEN
 RAISE EXCEPTION 'Unique exact Ledger authority unavailable' USING ERRCODE='42501';
END
$body$;
REVOKE ALL ON FUNCTION atlas.operational_ledger_work_actor_service_v1(text,text,uuid,uuid)
 FROM PUBLIC,anon,authenticated,service_role;

-- Structural recognition only, for legacy negative peer filters. This does
-- not evaluate a grant and must never be used as positive authority.
CREATE FUNCTION atlas.operational_ledger_work_peer_shape_v1(
 p atlas.delegated_agent_authorizations)
RETURNS boolean LANGUAGE sql IMMUTABLE SECURITY INVOKER SET search_path='pg_catalog'
AS $body$
 SELECT coalesce((p).ledger_id IS NOT NULL AND (p).delegating_seat_id IS NOT NULL
 AND (p).max_execution_class='commit'
 AND (p).allowed_command_keys=atlas.operational_ledger_work_commands_v1()
 AND (p).denied_command_keys=ARRAY[]::text[]
 AND (p).scope=jsonb_build_object('targetKinds',jsonb_build_array('ledger'),
  'targetIds',jsonb_build_array((p).ledger_id::text),
  'operationalAnchorId',(p).scope->>'operationalAnchorId')
 AND (p).confirmation_policy='{"forceAllCommits":false}'::jsonb
 AND (p).purpose='Owner-approved private ChatGPT Ledger Work'
 AND (p).created_by_user_id IS NOT NULL
 AND (p).basis->>'establishedBy'='principal_self_api'
 AND (p).basis->>'userId'=(p).created_by_user_id::text,false);
$body$;
REVOKE ALL ON FUNCTION atlas.operational_ledger_work_peer_shape_v1(atlas.delegated_agent_authorizations)
 FROM PUBLIC,anon,authenticated,service_role;

DO $peer_patch$
DECLARE signature regprocedure:='atlas.operational_discovery_peer_v1(uuid)'::regprocedure;
 old_definition text;old_body text;old_meta jsonb;new_meta jsonb;
 needle text:='OR atlas.operational_extension_peer_v1(a.id))';
 replacement text:='OR atlas.operational_extension_peer_v1(a.id) OR atlas.operational_ledger_work_peer_shape_v1(a))';
BEGIN
 IF (SELECT md5(prosrc) FROM pg_proc WHERE oid=signature) IS DISTINCT FROM
  'bb359545455e2bf29d04254b2345dc42' THEN
  RAISE EXCEPTION 'Installed peer source drift'; END IF;
 SELECT pg_get_functiondef(signature),prosrc,to_jsonb(p)-'prosrc'
 INTO old_definition,old_body,old_meta FROM pg_proc p WHERE p.oid=signature;
 IF (length(old_body)-length(replace(old_body,needle,'')))/length(needle)<>1 THEN
  RAISE EXCEPTION 'Peer insertion point changed'; END IF;
 EXECUTE replace(old_definition,needle,replacement);
 SELECT to_jsonb(p)-'prosrc' INTO new_meta FROM pg_proc p WHERE p.oid=signature;
 IF new_meta IS DISTINCT FROM old_meta OR
  (SELECT prosrc FROM pg_proc WHERE oid=signature) IS DISTINCT FROM replace(old_body,needle,replacement)
 THEN RAISE EXCEPTION 'Peer metadata or source drift'; END IF;
END
$peer_patch$;

-- Signed settings discovery only. Never exposes other principals' grants or
-- personnel. Lost root/seat/anchor does not hide a previously issued grant.
CREATE FUNCTION public.shared_atlas_ledger_work_status_self_v1()
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='pg_catalog'
AS $body$
DECLARE u uuid:=atlas.require_private_carrier_signed_user_v1();
 p atlas.principals%ROWTYPE; carrier atlas.delegated_agent_carriers%ROWTYPE;
 anchors uuid[]; anchor uuid; lid uuid; ctx record; eligible boolean;
 ids uuid[]; gid uuid; state text; lname text; oname text; org uuid;
 items jsonb:='[]'::jsonb;
BEGIN
 SELECT * INTO STRICT p FROM atlas.principals WHERE user_id=u AND status='active';
 SELECT * INTO STRICT carrier FROM atlas.delegated_agent_carriers c
 WHERE c.stable_key='chatgpt_atlas_private' AND c.provider_key='openai'
 AND c.carrier_kind='ai_agent' AND c.status='active'
 AND c.metadata->>'ownerPrincipalId'=p.id::text
 AND c.metadata->>'pluginId'='plugin_asdk_app_sites_4c5c75d7fb808191a0f80e42ba2ce6e1';
 SELECT array_agg(a.id) INTO anchors FROM atlas.delegated_agent_authorizations a
 WHERE a.carrier_id=carrier.id AND a.principal_id=p.id
 AND atlas.operational_connection_anchor_current_v1(a.id);
 IF cardinality(anchors)=1 THEN anchor:=anchors[1]; END IF;
 FOR lid IN
  SELECT s.ledger_id FROM ledger.seats s WHERE s.person_entity_id=p.person_id
   AND s.seat_state='active' AND s.ended_at IS NULL
  UNION
  SELECT g.ledger_id FROM atlas.delegated_agent_authorizations g
   WHERE g.carrier_id=carrier.id AND g.principal_id=p.id AND g.created_by_user_id=u
   AND g.ledger_id IS NOT NULL AND g.authorization_state='active'
   AND (g.ends_at IS NULL OR g.ends_at>now())
   AND atlas.operational_ledger_work_peer_shape_v1(g)
 LOOP
  eligible:=false;lname:=NULL;oname:=NULL;org:=NULL;gid:=NULL;
  BEGIN
   SELECT * INTO STRICT ctx FROM atlas.operational_ledger_work_context_v1(u,p.id,lid);
   SELECT l.name INTO STRICT lname FROM atlas.ledgers l WHERE l.id=lid AND l.status='active';
   SELECT o.name INTO STRICT oname FROM atlas.organizations o
    WHERE o.id=ctx.organization_id AND o.status='active';
   eligible:=true;org:=ctx.organization_id;
  EXCEPTION WHEN insufficient_privilege OR no_data_found OR too_many_rows THEN
   eligible:=false;lname:=NULL;oname:=NULL;org:=NULL;
  END;
  SELECT array_agg(g.id ORDER BY g.id) INTO ids
   FROM atlas.delegated_agent_authorizations g
   WHERE g.carrier_id=carrier.id AND g.principal_id=p.id AND g.created_by_user_id=u
   AND g.ledger_id=lid AND g.authorization_state='active'
   AND (g.ends_at IS NULL OR g.ends_at>now())
   AND atlas.operational_ledger_work_peer_shape_v1(g);
  IF NOT eligible AND coalesce(cardinality(ids),0)=0 THEN CONTINUE; END IF;
  IF coalesce(cardinality(ids),0)=0 THEN
   state:=CASE WHEN eligible AND anchor IS NOT NULL AND NOT EXISTS(
    SELECT 1 FROM atlas.delegated_agent_authorizations g
    WHERE g.carrier_id=carrier.id AND g.principal_id=p.id AND g.ledger_id=lid
    AND g.authorization_state='active' AND (g.ends_at IS NULL OR g.ends_at>now())
    AND g.allowed_command_keys&&atlas.operational_ledger_work_commands_v1()
   ) THEN 'not_authorized' ELSE 'unavailable' END;
  ELSIF cardinality(ids)=1 THEN
   gid:=ids[1];
   state:=CASE WHEN eligible AND anchor IS NOT NULL AND
    atlas.operational_ledger_work_grant_current_v1(gid,anchor)
    THEN 'authorized' ELSE 'unavailable' END;
  ELSE state:='unavailable'; END IF;
  items:=items||jsonb_build_array(jsonb_build_object(
   'ledgerId',lid,'ledgerName',lname,'organizationId',org,'organizationName',oname,
   'eligible',eligible,'state',state,'authorizationIds',to_jsonb(coalesce(ids,ARRAY[]::uuid[]))));
 END LOOP;
 RETURN jsonb_build_object('contractVersion','atlas_ledger_work_status_v1',
  'anchorId',anchor,'items',items);
EXCEPTION WHEN no_data_found OR too_many_rows THEN
 RAISE EXCEPTION 'Unique signed owner authority required' USING ERRCODE='42501';
END
$body$;
REVOKE ALL ON FUNCTION public.shared_atlas_ledger_work_status_self_v1()
 FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.shared_atlas_ledger_work_status_self_v1() TO authenticated;
COMMIT;
