-- Held release composition only; NOT a numbered migration or installation.
-- Accepted source head 03dd1716805b826bd791604ba9b78dab882b366d
-- Only the thirteen product SQL files; no local fixtures, restoration or audit SQL.
-- Outer atomic transaction; constituent top-level BEGIN/COMMIT removed.
BEGIN;

-- Exact held source: authority.sql (blob d18662e72663e131eff10610f4a4bc2dfcfc7815)
-- HELD development source for issue #3835. Disposable clone only.
-- This slice has no Work writer and is not a release migration.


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

-- Exact held source: owner-context.sql (blob 06b16c1c50c85b1c75b826b924b68a7c9ef24b19)
-- HELD actor-bound counterpart of native_intake_responsibility_owner_context_v1.
-- The signed native function and its ACL remain untouched.
CREATE FUNCTION atlas.native_intake_responsibility_owner_operation_core_v1(
 p_actor_user_id uuid,p_actor_principal_id uuid,
 p_organization_id uuid,p_ledger_id uuid,p_work_item_id uuid)
RETURNS uuid LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path=''
AS $body$
DECLARE v_owner uuid;
BEGIN
 SELECT c.person_id INTO STRICT v_owner
 FROM atlas.operational_ledger_work_context_v1(
  p_actor_user_id,p_actor_principal_id,p_ledger_id) c
 WHERE c.organization_id=p_organization_id;
 IF NOT atlas.person_has_native_ledger_connection_v1(p_organization_id,p_ledger_id,v_owner)
 OR NOT EXISTS(
  SELECT 1 FROM atlas.work_items w
  JOIN atlas.ledger_work_intakes i ON i.id=w.source_object_id
   AND i.work_item_id=w.id AND i.organization_id=w.organization_id
   AND i.ledger_id=p_ledger_id AND i.review_state='accepted_for_ledger'
  JOIN atlas.company_work_native_ledger_relevance rel
   ON rel.work_item_id=w.id AND rel.organization_id=w.organization_id
   AND rel.ledger_id=i.ledger_id AND rel.attribution_state='active'
   AND rel.evidence_kind='participant_attested'
   AND rel.established_by_person_id=i.submitted_by_person_id
  WHERE w.id=p_work_item_id AND w.organization_id=p_organization_id
   AND w.work_state='open' AND w.source_object_type='ledger_work_intake'
   AND w.metadata->>'sourceContract'='ledger_work_intake_v1'
   AND w.result_contract_key='ordinary_company_work_worker_attestation_v1'
   AND EXISTS(SELECT 1 FROM atlas.work_result_contract_policies policy
    WHERE policy.contract_key=w.result_contract_key AND policy.active
    AND policy.source_domain='organization' AND policy.acceptance_mode='worker_attestation')
 ) THEN RAISE EXCEPTION 'Exact accepted ordinary native Ledger intake required'
   USING ERRCODE='42501'; END IF;
 RETURN v_owner;
END
$body$;
REVOKE ALL ON FUNCTION atlas.native_intake_responsibility_owner_operation_core_v1(uuid,uuid,uuid,uuid,uuid)
 FROM PUBLIC,anon,authenticated,service_role;

-- Exact held source: submit-core.sql (blob 11a9f201a178cf494c60aebcf3cbccbdcbbf9a4f)
CREATE OR REPLACE FUNCTION atlas.submit_ledger_work_operation_core_v1(p_actor_user_id uuid,p_actor_principal_id uuid,p_ledger_id uuid, p_title text, p_attention_date_proposal date, p_source_action_id text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE who uuid;principal uuid;organization uuid;n integer;
 t text:=nullif(btrim(coalesce(p_title,'')),'');
 action text:=nullif(btrim(coalesce(p_source_action_id,'')),'');
 intake atlas.ledger_work_intakes%rowtype;work atlas.work_items%rowtype;
 new_now boolean:=false;stable text;
BEGIN
 SELECT c.person_id,c.organization_id INTO STRICT who,organization
 FROM atlas.operational_ledger_work_context_v1(p_actor_user_id,p_actor_principal_id,p_ledger_id) c;
 principal:=p_actor_principal_id;
 IF p_ledger_id IS NULL OR t IS NULL OR length(t)>500
    OR action IS NULL OR length(action)>128
 THEN RAISE EXCEPTION 'Exact Ledger, task text and source action required' USING errcode='22023';END IF;
 IF NOT atlas.principal_has_ledger_authority_v1(principal,p_ledger_id)
 THEN PERFORM atlas.current_active_ledger_seat_v1(p_ledger_id);END IF;
 SELECT count(*),(array_agg(lop.organization_id))[1] INTO n,organization
 FROM atlas.ledger_organization_participations lop
 JOIN atlas.ledgers l ON l.id=lop.ledger_id AND l.status='active'
 JOIN ledger.ledgers nl ON nl.id=lop.ledger_id AND nl.ledger_state='active' AND nl.retired_at IS NULL
 WHERE lop.ledger_id=p_ledger_id AND lop.status='active' AND lop.ended_at IS NULL
   AND lop.participation_kind IN ('governing','operating');
 IF n<>1 OR NOT(
    atlas.person_has_native_ledger_connection_v1(organization,p_ledger_id,who)
    OR atlas.principal_has_ledger_authority_v1(principal,p_ledger_id))
 THEN RAISE EXCEPTION 'Not admitted to exact Ledger' USING errcode='42501';END IF;
 IF NOT EXISTS(SELECT 1 FROM atlas.principal_ledger_authorities a
   JOIN atlas.principals p ON p.id=a.principal_id AND p.status='active'
   WHERE a.ledger_id=p_ledger_id AND a.authority_kind='root_governing' AND a.status='active')
 THEN RAISE EXCEPTION 'Ledger has no active root review' USING errcode='23514';END IF;
 IF NOT EXISTS(SELECT 1 FROM atlas.work_result_contract_policies policy
   WHERE policy.contract_key='ordinary_company_work_worker_attestation_v1'
   AND policy.active AND policy.source_domain='organization'
   AND policy.acceptance_mode='worker_attestation')
 THEN RAISE EXCEPTION 'Original Work contract unavailable' USING errcode='23514';END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('atlas.ledger.intake:'||who||':'||action,0));
 SELECT * INTO intake FROM atlas.ledger_work_intakes
   WHERE submitted_by_person_id=who AND source_action_id=action FOR UPDATE;
 IF intake.id IS NULL THEN
   new_now:=true;
   stable:='ledger-intake:'||md5(who::text||':'||action);
   intake.id:=gen_random_uuid();
   INSERT INTO atlas.work_items(organization_id,title,work_state,source_object_type,
     source_object_id,created_by_user_id,stable_key,metadata,result_contract_key)
   VALUES(organization,t,'open','ledger_work_intake',intake.id,p_actor_user_id,stable,
     jsonb_build_object('sourceContract','ledger_work_intake_v1','custody','institutional',
       'unassignedAtIntake',true,'attentionDateIsProposalOnly',true),
     'ordinary_company_work_worker_attestation_v1') RETURNING * INTO work;
   INSERT INTO atlas.company_work_native_ledger_relevance(
     organization_id,work_item_id,ledger_id,evidence_kind,attestation_source_ref,
     attestation_reason,established_by_person_id)
   VALUES(organization,work.id,p_ledger_id,'participant_attested',
     'atlas.work_items:'||work.id::text,
     'A canonical Person submitted unassigned Work under an exact signed Ledger delegation.',who);
   INSERT INTO atlas.company_work_result_contract_bindings_v1(
     organization_id,ledger_id,work_item_id,actor_person_id,actor_membership_id,
     contract_key,reason)
   VALUES(organization,p_ledger_id,work.id,who,NULL,
     'ordinary_company_work_worker_attestation_v1',
     'Original unassigned Ledger Work submitted for root review.');
   INSERT INTO atlas.ledger_work_intakes(id,organization_id,ledger_id,work_item_id,
     submitted_by_person_id,source_action_id,attention_date_proposal)
   VALUES(intake.id,organization,p_ledger_id,work.id,who,action,p_attention_date_proposal)
   RETURNING * INTO intake;
 ELSE
   SELECT * INTO work FROM atlas.work_items WHERE id=intake.work_item_id;
   IF intake.organization_id IS DISTINCT FROM organization
       OR intake.ledger_id IS DISTINCT FROM p_ledger_id
       OR intake.attention_date_proposal IS DISTINCT FROM p_attention_date_proposal
       OR work.title IS DISTINCT FROM t OR work.work_state IS DISTINCT FROM 'open'
   THEN RAISE EXCEPTION 'Source action belongs to different original Work' USING errcode='23505';END IF;
 END IF;
 RETURN jsonb_build_object('ok',true,'contractVersion','ledger_work_intake_v1',
   'intakeId',intake.id,'workItemId',work.id,'ledgerId',p_ledger_id,
   'attentionDateProposal',intake.attention_date_proposal,
   'reviewState',intake.review_state,'createdNow',new_now,
   'newPersonCreated',false,'assignedToPerson',false,
   'personDayPlacementEstablished',false,
   'notificationKind','private_ledger_root_inbox');
END;
$function$;
REVOKE ALL ON FUNCTION atlas.submit_ledger_work_operation_core_v1(uuid,uuid,uuid,text,date,text) FROM PUBLIC,anon,authenticated,service_role;

-- Exact held source: record-core.sql (blob acb18849d270b97fffb07fe49846ff72a4d9d442)
CREATE OR REPLACE FUNCTION atlas.record_ledger_work_operation_core_v1(p_actor_user_id uuid,p_actor_principal_id uuid,p_ledger_id uuid, p_title text, p_attention_date_proposal date, p_source_action_id text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE receipt jsonb; decision jsonb; governor uuid;
BEGIN
 receipt:=atlas.submit_ledger_work_operation_core_v1(p_actor_user_id,p_actor_principal_id,p_ledger_id,p_title,p_attention_date_proposal,p_source_action_id);
 IF receipt->>'createdNow'='true' AND receipt->>'reviewState'='submitted' THEN
   governor:=p_actor_principal_id;
   IF governor IS NOT NULL THEN
     decision:=atlas.decide_ledger_work_intake_root_operation_core_v1(p_actor_user_id,p_actor_principal_id,(receipt->>'intakeId')::uuid,
        'accepted_for_ledger',0,'Work established by its current Ledger governor.');
     IF decision->>'reviewState' IS DISTINCT FROM 'accepted_for_ledger'
       OR decision->>'workItemId' IS DISTINCT FROM receipt->>'workItemId'
       OR decision->>'ledgerId' IS DISTINCT FROM p_ledger_id::text
     THEN RAISE EXCEPTION 'Exact governing decision not confirmed' USING errcode='23514';END IF;
     receipt:=receipt||jsonb_build_object('reviewState','accepted_for_ledger','notificationKind',null);
   END IF;
 END IF;
 RETURN receipt||jsonb_build_object('contractVersion','ledger_work_record_v2');
END;
$function$;
REVOKE ALL ON FUNCTION atlas.record_ledger_work_operation_core_v1(uuid,uuid,uuid,text,date,text) FROM PUBLIC,anon,authenticated,service_role;

-- Exact held source: decision-core.sql (blob 5adfe2b4d00e3dc5827fd0511282e4d406bf144f)
CREATE OR REPLACE FUNCTION atlas.decide_ledger_work_intake_root_operation_core_v1(p_actor_user_id uuid,p_actor_principal_id uuid,p_intake_id uuid, p_decision text, p_expected_revision integer, p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE intake atlas.ledger_work_intakes%rowtype;root_principal uuid;
 reason text:=nullif(btrim(coalesce(p_reason,'')),'');
BEGIN
 IF p_decision NOT IN ('accepted_for_ledger','needs_details')
   OR p_expected_revision IS NULL OR reason IS NULL OR length(reason)>1000
 THEN RAISE EXCEPTION 'Unsupported decision, revision or reason' USING errcode='22023';END IF;
 SELECT * INTO intake FROM atlas.ledger_work_intakes WHERE id=p_intake_id FOR UPDATE;
 IF intake.id IS NULL THEN RAISE EXCEPTION 'Intake unavailable' USING errcode='42501';END IF;
 PERFORM 1 FROM atlas.operational_ledger_work_context_v1(p_actor_user_id,p_actor_principal_id,intake.ledger_id) c
 WHERE c.organization_id=intake.organization_id;
 IF NOT FOUND THEN RAISE EXCEPTION 'Exact root required' USING errcode='42501';END IF;
 root_principal:=p_actor_principal_id;
 IF intake.revision<>p_expected_revision OR intake.review_state NOT IN ('submitted','needs_details')
 THEN RAISE EXCEPTION 'Stale Work review' USING errcode='40001';END IF;
 IF NOT EXISTS(SELECT 1 FROM atlas.work_items w WHERE w.id=intake.work_item_id AND w.work_state='open')
 THEN RAISE EXCEPTION 'Original Work not open' USING errcode='23514';END IF;
 UPDATE atlas.ledger_work_intakes SET review_state=p_decision,
   revision=revision+1,reviewed_by_principal_id=root_principal,
   reviewed_at=now(),updated_at=now() WHERE id=intake.id RETURNING * INTO intake;
 INSERT INTO atlas.ledger_work_intake_decisions(intake_id,reviewer_principal_id,
   decision,reason,revision)
 VALUES(intake.id,root_principal,p_decision,reason,intake.revision);
 RETURN jsonb_build_object('ok',true,'contractVersion','ledger_work_intake_decision_v1',
   'intakeId',intake.id,'workItemId',intake.work_item_id,'ledgerId',intake.ledger_id,
   'reviewState',intake.review_state,'revision',intake.revision,
   'personWorkAssignmentCreated',false,'personalTodayChanged',false);
END;
$function$;
REVOKE ALL ON FUNCTION atlas.decide_ledger_work_intake_root_operation_core_v1(uuid,uuid,uuid,text,integer,text) FROM PUBLIC,anon,authenticated,service_role;

-- Exact held source: plan-core.sql (blob a55fd03d0c654567f414d03657c7688f5168e1c3)
CREATE OR REPLACE FUNCTION atlas.native_company_work_plan_transition_operation_core_v1(p_actor_user_id uuid,p_actor_principal_id uuid,p_ledger_id uuid,p_work_item_id uuid, p_allocation_id uuid, p_expected_plan_id uuid, p_service_date date, p_actor_person_id uuid, p_actor_membership_id uuid, p_plan_reason text, p_event_reason text, p_insert_metadata jsonb, p_update_metadata jsonb, p_event_metadata jsonb)
 RETURNS atlas.work_execution_plans
 LANGUAGE plpgsql
 SET search_path TO ''
AS $function$
DECLARE
  w atlas.work_items%rowtype;
  a atlas.work_allocations%rowtype;
  prior atlas.work_execution_plans%rowtype;
  result_plan atlas.work_execution_plans%rowtype;
  kind text;
BEGIN
  IF p_actor_person_id IS NULL THEN RAISE EXCEPTION 'Exact planning actor required' USING ERRCODE='42501'; END IF;
  SELECT * INTO w FROM atlas.work_items WHERE id=p_work_item_id FOR UPDATE;
  IF w.id IS NULL OR w.work_state<>'open' OR w.organization_id IS NULL
    OR w.household_id IS NOT NULL
  THEN RAISE EXCEPTION 'Exact open institutional original required' USING ERRCODE='23514'; END IF;
  PERFORM 1 FROM atlas.operational_ledger_work_context_v1(p_actor_user_id,p_actor_principal_id,p_ledger_id) c
  WHERE c.organization_id=w.organization_id AND c.person_id=p_actor_person_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'Exact current Ledger planning actor required' USING ERRCODE='42501'; END IF;
  SELECT * INTO a FROM atlas.work_allocations WHERE id=p_allocation_id
    AND work_item_id=w.id AND organization_id=w.organization_id
    AND allocation_role='responsible' AND state='active'
    AND assignee_membership_id IS NULL AND assignee_canonical_person_id IS NOT NULL;
  IF a.id IS NULL THEN RAISE EXCEPTION 'Exact active native responsible allocation required' USING ERRCODE='23514'; END IF;
  SELECT * INTO prior FROM atlas.work_execution_plans
    WHERE work_item_id=w.id AND plan_state IN ('active','needs_replan') FOR UPDATE;
  IF prior.id IS DISTINCT FROM p_expected_plan_id OR
    (prior.id IS NOT NULL AND (prior.responsible_allocation_id IS DISTINCT FROM a.id
      OR prior.organization_id IS DISTINCT FROM w.organization_id))
  THEN RAISE EXCEPTION 'Current plan identity or allocation changed' USING ERRCODE='23514'; END IF;
  IF p_service_date IS NULL THEN
    IF prior.id IS NULL THEN RAISE EXCEPTION 'Exact plan required for withdrawal' USING ERRCODE='23514'; END IF;
    UPDATE atlas.work_execution_plans SET plan_state='withdrawn',plan_reason=p_plan_reason,
      metadata=metadata||p_update_metadata WHERE id=prior.id RETURNING * INTO result_plan;
    INSERT INTO atlas.work_execution_plan_events(
      organization_id,work_item_id,plan_id,event_kind,from_planned_service_date,
      from_exposure_service_date,actor_membership_id,reason,metadata)
    VALUES(w.organization_id,w.id,prior.id,'withdrawn',prior.planned_service_date,
      prior.exposure_service_date,p_actor_membership_id,p_event_reason,p_event_metadata);
    RETURN result_plan;
  END IF;
  IF prior.id IS NULL THEN
    INSERT INTO atlas.work_execution_plans(
      organization_id,work_item_id,responsible_allocation_id,assignee_membership_id,
      planned_by_membership_id,plan_state,first_planned_service_date,planned_service_date,
      exposure_service_date,plan_reason,metadata)
    VALUES(w.organization_id,w.id,a.id,NULL,p_actor_membership_id,'active',
      p_service_date,p_service_date,p_service_date,p_plan_reason,p_insert_metadata)
    RETURNING * INTO result_plan;
    kind:='planned';
  ELSE
    UPDATE atlas.work_execution_plans SET planned_service_date=p_service_date,
      exposure_service_date=p_service_date,plan_state='active',plan_reason=p_plan_reason,
      planned_by_membership_id=p_actor_membership_id,rollover_count=0,
      metadata=metadata||p_update_metadata WHERE id=prior.id RETURNING * INTO result_plan;
    kind:=CASE WHEN prior.planned_service_date IS DISTINCT FROM p_service_date THEN 'rescheduled' ELSE 'planned' END;
  END IF;
  INSERT INTO atlas.work_execution_plan_events(
    organization_id,work_item_id,plan_id,event_kind,from_planned_service_date,to_planned_service_date,
    from_exposure_service_date,to_exposure_service_date,actor_membership_id,reason,metadata)
  VALUES(w.organization_id,w.id,result_plan.id,kind,prior.planned_service_date,
    result_plan.planned_service_date,prior.exposure_service_date,result_plan.exposure_service_date,
    p_actor_membership_id,p_event_reason,p_event_metadata);
  RETURN result_plan;
END;
$function$;
REVOKE ALL ON FUNCTION atlas.native_company_work_plan_transition_operation_core_v1(uuid,uuid,uuid,uuid,uuid,uuid,date,uuid,uuid,text,text,jsonb,jsonb,jsonb) FROM PUBLIC,anon,authenticated,service_role;

-- Exact held source: direct-create-core.sql (blob c29f646d6be5f5f74f0477e23e2db25ee29a4bc4)
CREATE OR REPLACE FUNCTION atlas.connected_ledger_direct_assign_operation_core_v1(p_actor_user_id uuid,p_actor_principal_id uuid,p_ledger_id uuid, p_recipient_person_id uuid, p_sentence text, p_execution_date date, p_source_action_id text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_sender uuid;v_org uuid;v_count integer;v_work atlas.work_items%rowtype;
 v_allocation atlas.work_allocations%rowtype;v_plan atlas.work_execution_plans%rowtype;
 v_title text:=nullif(btrim(coalesce(p_sentence,'')),'');
 v_action text:=nullif(btrim(coalesce(p_source_action_id,'')),'');
 v_key text;v_new boolean:=false;v_window jsonb;
begin
 SELECT c.person_id INTO STRICT v_sender FROM atlas.operational_ledger_work_context_v1(
  p_actor_user_id,p_actor_principal_id,p_ledger_id) c;
 if p_ledger_id is null or p_recipient_person_id is null
  or v_sender=p_recipient_person_id or p_execution_date is null
  or v_title is null or length(v_title)>500
  or v_action is null or length(v_action)>128 then
    raise exception 'One actual Person, recipient, Ledger, work sentence and date required' using errcode='22023';end if;
 -- Current seat and exact governing roots were checked by actor context.

 select count(*),(array_agg(x.organization_id))[1] into v_count,v_org
 from atlas.ledger_organization_participations x
 join atlas.ledgers l on l.id=x.ledger_id and l.status='active'
 join ledger.ledgers nl on nl.id=x.ledger_id and nl.ledger_state='active' and nl.retired_at is null
 where x.ledger_id=p_ledger_id and x.status='active' and x.ended_at is null
   and x.participation_kind in ('governing','operating');
 if v_count<>1
  or not atlas.person_has_native_ledger_connection_v1(v_org,p_ledger_id,v_sender)
  or not atlas.person_has_native_ledger_connection_v1(v_org,p_ledger_id,p_recipient_person_id) then
  raise exception 'Both Persons must actively share this exact operating Ledger' using errcode='42501';end if;
 if not exists(select 1 from atlas.work_result_contract_policies policy
 where policy.contract_key='ordinary_company_work_worker_attestation_v1'
  and policy.active and policy.source_domain='organization'
  and policy.acceptance_mode='worker_attestation') then
    raise exception 'Ordinary Company Work result contract unavailable' using errcode='23514';end if;
 v_key:='ledger-direct:'||p_actor_user_id::text||':'||md5(v_action);
 perform pg_advisory_xact_lock(hashtextextended('atlas.ledger.direct:'||v_org::text||':'||v_key,0));
 select * into v_work from atlas.work_items
 where organization_id=v_org and stable_key=v_key for update;
 if v_work.id is null then
   insert into atlas.work_items(organization_id,title,work_state,source_object_type,
    created_by_user_id,stable_key,metadata,result_contract_key)
   values(v_org,v_title,'open','ledger_connected_direct_task',p_actor_user_id,v_key,
    jsonb_build_object('sourceContract','ledger_connected_direct_assignment_v1',
      'sourceSurface','personal_notebook_daily_log','sourceActionId',v_action,
      'createdByPersonId',v_sender,'recipientPersonId',p_recipient_person_id,
      'nativeLedgerId',p_ledger_id,'requestedExecutionDate',p_execution_date,
      'custody','institutional','noAcceptanceNeeded',true),
    'ordinary_company_work_worker_attestation_v1')
   returning * into v_work;
   -- Bind the exact new original to the already-admitted service context
   -- before the responsibility trigger checks the allocation insertion.
   perform set_config('atlas.delegated_ledger_work_context',
    jsonb_set(current_setting('atlas.delegated_ledger_work_context',true)::jsonb,
     '{workItemId}',to_jsonb(v_work.id::text),true)::text,true);
   v_new:=true;
   insert into atlas.company_work_native_ledger_relevance(
    organization_id,work_item_id,ledger_id,evidence_kind,
    attestation_source_ref,attestation_reason,established_by_person_id)
   values(v_org,v_work.id,p_ledger_id,'participant_attested',
    'atlas.work_items:'||v_work.id::text,
    'Authentic shared Ledger connection directly issued ordinary work to another connected Person.',
    v_sender);
   insert into atlas.company_work_result_contract_bindings_v1(
    organization_id,ledger_id,work_item_id,actor_person_id,actor_membership_id,
    contract_key,reason)
   values(v_org,p_ledger_id,v_work.id,v_sender,null,
    'ordinary_company_work_worker_attestation_v1',
    'Authentic connected Person directly assigned ordinary Work under shared Ledger connections.');
   insert into atlas.work_allocations(
    organization_id,work_item_id,assignee_membership_id,assignee_canonical_person_id,
    assigned_by_membership_id,allocation_role,state,allocated_at,establishment_basis_kind,
    establishment_basis,metadata)
   values(v_org,v_work.id,null,p_recipient_person_id,null,'responsible','active',now(),
    'ledger_connection_direct_assignment',
    jsonb_build_object('contractVersion','exact_work_responsibility_establishment_v2',
      'basisKind','ledger_connection_direct_assignment',
      'organizationId',v_org,'workItemId',v_work.id,'nativeLedgerId',p_ledger_id,
      'senderPersonId',v_sender,'assigneePersonId',p_recipient_person_id,
      'authorizationBasis','active_mutual_native_ledger_connections','establishedAt',now()),
    jsonb_build_object('source','ledger_connected_direct_assignment_v1',
      'senderPersonId',v_sender,'employeeSeatRequired',false,
      'workerReadProven',false,'recipientMayReschedule',true))
   returning * into v_allocation;
   v_window:=atlas.company_work_execution_plan_window_check_v1(v_work.id,p_execution_date);
   if not coalesce((v_window->>'allowed')::boolean,false) then
    raise exception 'Requested work day conflicts with Work source window' using errcode='23514';end if;
   v_plan:=atlas.native_company_work_plan_transition_operation_core_v1(p_actor_user_id,p_actor_principal_id,p_ledger_id,v_work.id,v_allocation.id,NULL,p_execution_date,v_sender,NULL,
     'Original connected Person assigned dated Ledger Work under a shared active connection.',
     'Exact sender established an immediate work-on date in the recipient Person notebook.',
     jsonb_build_object('source','ledger_connected_direct_assignment_v1','senderPersonId',v_sender,'nativeLedgerId',p_ledger_id,'personNative',true),
     '{}'::jsonb,
     jsonb_build_object('source','ledger_connected_direct_assignment_v1','actorPersonId',v_sender));

 else
   if v_work.title is distinct from v_title
     or v_work.metadata->>'sourceActionId' is distinct from v_action
     or v_work.metadata->>'sourceContract' is distinct from 'ledger_connected_direct_assignment_v1'
     or v_work.metadata->>'createdByPersonId' is distinct from v_sender::text
     or v_work.metadata->>'recipientPersonId' is distinct from p_recipient_person_id::text
     or v_work.metadata->>'nativeLedgerId' is distinct from p_ledger_id::text
     or v_work.metadata->>'requestedExecutionDate' is distinct from p_execution_date::text
   then raise exception 'Reused source action refers to a different exact Work' using errcode='23505';end if;
   select * into v_allocation from atlas.work_allocations
    where work_item_id=v_work.id and establishment_basis_kind='ledger_connection_direct_assignment'
      and assignee_canonical_person_id=p_recipient_person_id
    order by allocated_at desc limit 1;
   select * into v_plan from atlas.work_execution_plans
    where work_item_id=v_work.id and responsible_allocation_id=v_allocation.id
    order by created_at limit 1;
   if v_allocation.id is null or v_plan.id is null then
     raise exception 'Original responsibility and day cannot be verified' using errcode='23514';end if;
 end if;
 return jsonb_build_object('ok',true,'contractVersion','ledger_connected_direct_assignment_v1',
  'state','assigned','workItemId',v_work.id,'allocationId',v_allocation.id,'planId',v_plan.id,
  'ledgerId',p_ledger_id,'responsiblePersonId',p_recipient_person_id,
  'executionDate',p_execution_date,'createdNow',v_new,
  'personDayPlacementEstablished',true,'acceptanceRequired',false,
  'employeeSeatRequired',false,'workerReadProven',false,
  'newPersonalTaskCreated',false);
end$function$;
REVOKE ALL ON FUNCTION atlas.connected_ledger_direct_assign_operation_core_v1(uuid,uuid,uuid,uuid,text,date,text) FROM PUBLIC,anon,authenticated,service_role;

-- Exact held source: accountability-core.sql (blob 5d51828bec5f90a4aefc798c5c883f5d89eebc3d)
-- Effective native source MD5 b5b1167703b6168af0c9b5126e494de1.
-- Private actor-bound copy; the signed native entrypoint remains unchanged.
DO $pin$ BEGIN
 IF (SELECT md5(prosrc) FROM pg_proc WHERE oid=
  'atlas.company_work_accountability_native_ledger_self_api_v1(uuid,uuid,text,integer,uuid)'::regprocedure)
  IS DISTINCT FROM 'b5b1167703b6168af0c9b5126e494de1' THEN
  RAISE EXCEPTION 'Effective native accountability source drift'; END IF;
END $pin$;
CREATE OR REPLACE FUNCTION atlas.company_work_accountability_native_ledger_operation_core_v1(p_actor_user_id uuid, p_principal_id uuid, p_organization_id uuid, p_ledger_id uuid, p_scope text DEFAULT 'native_ledger'::text, p_limit integer DEFAULT 200, p_after_work_item_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_actor_person_id uuid;
  v_items jsonb := '[]'::jsonb;
  v_last_id uuid;
  v_without_proof bigint;
BEGIN
  -- Actor came from the locked operational anchor. This private core rechecks
  -- Person, seat, exact participation and both current governing roots.
  SELECT c.person_id INTO STRICT v_actor_person_id
  FROM atlas.operational_ledger_work_context_v1(p_actor_user_id,p_principal_id,p_ledger_id) c
  WHERE c.organization_id=p_organization_id;

  IF p_scope IS NULL OR p_scope NOT IN ('native_ledger','organization') THEN
    RAISE EXCEPTION 'Scope must be native_ledger or organization.' USING ERRCODE='22023';
  END IF;
  IF p_limit IS NULL OR p_limit < 1 OR p_limit > 500 THEN
    RAISE EXCEPTION 'Limit must be between 1 and 500.' USING ERRCODE='22023';
  END IF;

  SELECT COALESCE(jsonb_agg(x.item ORDER BY x.work_item_id),'[]'::jsonb),
         max(x.work_item_id::text)::uuid
    INTO v_items,v_last_id
  FROM (
    SELECT w.id AS work_item_id,
      jsonb_build_object(
        'workItemId',w.id,
        'organizationId',w.organization_id,
        'organizationUnitId',w.organization_unit_id,
        'title',w.title,
        'operationClass',w.operation_class,
        'workState',w.work_state,
        'sourceObjectType',w.source_object_type,
        'resultContractKey',w.result_contract_key,
        'selectedNativeLedgerId',p_ledger_id,
        'nativeLedgerRelevance',CASE WHEN w.has_exact_ledger_evidence
           THEN 'established_for_selected_ledger'
           ELSE 'not_established_for_selected_ledger' END,
        'otherLedgerEvidenceDoesNotProveExclusion',true,
        'responsibility',jsonb_build_object(
           'allocationId',wa.id,
           'state',CASE WHEN wa.id IS NULL THEN 'no_active_responsible_allocation'
                        ELSE 'active_responsible_allocation_observed' END,
           'establishmentBasisKind',wa.establishment_basis_kind,
           'assigneeMembershipId',wa.assignee_membership_id,
           'assigneeInstitutionalPersonRecordId',
              coalesce(wa.assignee_institutional_person_record_id,
                       om_assignee.institutional_person_record_id),
           'assigneePersonId',coalesce(wa.assignee_canonical_person_id,ipr.person_id,om_assignee.person_id),
           'personProvenance',CASE
             WHEN wa.assignee_canonical_person_id IS NOT NULL
               THEN 'person_native_ledger_connection_receiver_uptake'
             WHEN wa.assignee_institutional_person_record_id IS NOT NULL
               THEN 'exact_allocation_institutional_person'
             WHEN om_assignee.institutional_person_record_id IS NOT NULL
               THEN 'active_allocation_to_membership_institutional_person'
             WHEN om_assignee.person_id IS NOT NULL
               THEN 'active_allocation_to_membership_person'
             ELSE 'no_source_person_resolution'
           END,
           'offeredResponsibilityCount',offers.offered_count
        ),
        'lastResponsibleAllocation',CASE WHEN wa_hist.id IS NULL THEN NULL ELSE
          jsonb_build_object(
            'allocationId',wa_hist.id,
            'allocationState',wa_hist.state,
            'establishmentBasisKind',wa_hist.establishment_basis_kind,
            'assigneeMembershipId',wa_hist.assignee_membership_id,
            'assigneeInstitutionalPersonRecordId',
               coalesce(wa_hist.assignee_institutional_person_record_id,
                        om_hist.institutional_person_record_id),
            'assigneePersonId',coalesce(wa_hist.assignee_canonical_person_id,ipr_hist.person_id,om_hist.person_id),
            'allocatedAt',wa_hist.allocated_at,
            'completedAt',wa_hist.completed_at,
            'releasedAt',wa_hist.released_at,
            'historicalNotCurrent',true
          ) END,
        'lastExecutionPlan',CASE WHEN ep_hist.id IS NULL THEN NULL ELSE
          jsonb_build_object(
            'planId',ep_hist.id,
            'planState',ep_hist.plan_state,
            'firstPlannedServiceDate',ep_hist.first_planned_service_date,
            'plannedServiceDate',ep_hist.planned_service_date,
            'exposureServiceDate',ep_hist.exposure_service_date,
            'rolloverCount',ep_hist.rollover_count,
            'historicalNotCurrent',true
          ) END,
        'planning',jsonb_build_object(
           'planId',ep.id,
           'planState',coalesce(ep.plan_state,'no_current_plan'),
           'plannedServiceDate',ep.planned_service_date,
           'firstPlannedServiceDate',ep.first_planned_service_date,
           'exposureServiceDate',ep.exposure_service_date,
           'rolloverCount',coalesce(ep.rollover_count,0),
           'sourceWindowEarliestAt',tc.earliest_lawful_at,
           'sourceWindowHardFinishAt',tc.hard_finish_at,
           'sourceWindowLatestLawfulAt',tc.latest_lawful_at,
           'planHistoryEventCount',coalesce(events.event_count,0),
           'openConflictCount',coalesce(conflicts.open_count,0)
        ),
        'workerProjection',jsonb_build_object(
           'state',CASE
             WHEN coalesce(wp.canonical_count,0)>0
               THEN 'governed_plan_projection_observed'
             WHEN coalesce(wp.related_count,0)>0
               THEN 'legacy_or_unverified_projection_observed'
             ELSE 'no_matching_worker_projection_observed' END,
           'canonicalProjectionCount',coalesce(wp.canonical_count,0),
           'otherRelatedProjectionCount',
             coalesce(wp.related_count,0)-coalesce(wp.canonical_count,0),
           'workerViewedReceipt','not_proven',
           'currentExecutionWarrant','not_proven_by_projection',
           'employeePrivateContextRead',false
        ),
        'latestWorkerReport',CASE WHEN lr.id IS NULL THEN NULL ELSE
          jsonb_build_object(
            'resultId',lr.id,'resultKind',lr.result_kind,
            'reportedAt',lr.reported_at,
            'reportedByInstitutionalPersonRecordId',lr.reported_by_institutional_person_record_id,
            'decision',coalesce(ra.decision,'no_acceptance_for_this_result'),
            'decisionAt',ra.accepted_at,
            'reportsSharingLatestTimestamp',lr.timestamp_tie_count,
            'exactOrderWithinTimestampProven',lr.timestamp_tie_count=1
          ) END,
        'latestAcceptedResult',CASE WHEN ar.id IS NULL THEN NULL ELSE
          jsonb_build_object(
            'resultId',ar.id,'resultKind',ar.result_kind,
            'reportedAt',ar.reported_at,
            'decision',ar.decision,'acceptedAt',ar.accepted_at,
            'acceptanceKind',ar.acceptance_kind
          ) END,
        'reportedResultCount',reports.total_count,
        'acceptedResultIsDistinctFromReport',true
      ) || CASE WHEN p_scope='native_ledger'
        AND w.has_exact_ledger_evidence
        AND w.created_by_user_id=p_actor_user_id
        AND w.household_id IS NULL
        AND w.work_state='open'
        AND w.result_contract_key='ordinary_company_work_worker_attestation_v1'
        AND atlas.person_has_native_ledger_connection_v1(w.organization_id,p_ledger_id,v_actor_person_id)
        AND NOT EXISTS(SELECT 1 FROM atlas.work_item_context_links c
          WHERE c.organization_id=w.organization_id AND c.work_item_id=w.id
          AND NOT (c.subject_domain='temporal' AND c.subject_kind='occurrence'))
        AND (
          (w.source_object_type='ledger_connected_direct_task'
           AND w.metadata->>'sourceContract'='ledger_connected_direct_assignment_v1'
           AND w.metadata->>'createdByPersonId'=v_actor_person_id::text
           AND w.metadata->>'nativeLedgerId'=p_ledger_id::text
           AND w.metadata->>'sourceActionId' LIKE 'composer:%'
           AND w.stable_key='ledger-direct:'||p_actor_user_id::text||':'||md5(w.metadata->>'sourceActionId'))
          OR (w.source_object_type='ledger_work_intake' AND EXISTS(
            SELECT 1 FROM atlas.ledger_work_intakes i
            WHERE i.id=w.source_object_id AND i.work_item_id=w.id
              AND i.organization_id=w.organization_id AND i.ledger_id=p_ledger_id
              AND i.submitted_by_person_id=v_actor_person_id
              AND i.source_action_id LIKE 'composer:%'
              AND i.review_state='accepted_for_ledger'))
        )
        THEN jsonb_build_object('authoredInstructions',w.instructions)
        ELSE '{}'::jsonb END AS item
    FROM (
      SELECT wi.*,
        EXISTS (
          SELECT 1 FROM atlas.company_work_native_ledger_relevance rel
          WHERE rel.organization_id=wi.organization_id
            AND rel.work_item_id=wi.id
            AND rel.ledger_id=p_ledger_id
            AND rel.attribution_state='active'
            AND (
              rel.evidence_kind in ('owner_attested','participant_attested')
              OR (rel.evidence_kind='source_verified' AND EXISTS (
                SELECT 1
                FROM atlas.company_work_native_ledger_exact_source_v1(
                  rel.work_item_id,rel.ledger_id
                ) proof
                WHERE proof.source_schema=rel.source_schema
                  AND proof.source_table=rel.source_table
                  AND proof.source_id=rel.source_id
              ))
            )
        ) AS has_exact_ledger_evidence
      FROM atlas.work_items wi
      WHERE wi.organization_id=p_organization_id
        AND (p_after_work_item_id IS NULL OR wi.id>p_after_work_item_id)
      ORDER BY wi.id
    ) w
    LEFT JOIN LATERAL (
      SELECT a.id,a.establishment_basis_kind,a.assignee_membership_id,
             a.assignee_canonical_person_id,a.assignee_institutional_person_record_id
      FROM atlas.work_allocations a
      WHERE a.organization_id=w.organization_id
        AND a.work_item_id=w.id
        AND a.allocation_role='responsible' AND a.state='active'
      ORDER BY a.allocated_at DESC,a.id DESC LIMIT 1
    ) wa ON true
    LEFT JOIN atlas.organization_memberships om_assignee
      ON om_assignee.id=wa.assignee_membership_id
     AND om_assignee.organization_id=w.organization_id
    LEFT JOIN atlas.institutional_person_records ipr
      ON ipr.id=coalesce(wa.assignee_institutional_person_record_id,
                         om_assignee.institutional_person_record_id)
     AND ipr.organization_id=w.organization_id
    -- Preserve the latest non-active responsible allocation as provenance:
    -- never advertise completed or released responsibility as current.
    LEFT JOIN LATERAL (
      SELECT a.id,a.state,a.establishment_basis_kind,a.assignee_membership_id,
             a.assignee_canonical_person_id,a.assignee_institutional_person_record_id,
             a.allocated_at,a.completed_at,a.released_at
      FROM atlas.work_allocations a
      WHERE a.organization_id=w.organization_id
        AND a.work_item_id=w.id
        AND a.allocation_role='responsible' AND a.state IN ('completed','released')
      ORDER BY a.allocated_at DESC,a.id DESC LIMIT 1
    ) wa_hist ON true
    LEFT JOIN atlas.organization_memberships om_hist
      ON om_hist.id=wa_hist.assignee_membership_id
     AND om_hist.organization_id=w.organization_id
    LEFT JOIN atlas.institutional_person_records ipr_hist
      ON ipr_hist.id=coalesce(wa_hist.assignee_institutional_person_record_id,
                            om_hist.institutional_person_record_id)
     AND ipr_hist.organization_id=w.organization_id
    LEFT JOIN LATERAL (
      SELECT count(*)::integer AS offered_count
      FROM atlas.company_work_responsibility_transfer_offers o
      WHERE o.organization_id=w.organization_id
        AND o.work_item_id=w.id AND o.offer_state='offered'
    ) offers ON true
    LEFT JOIN LATERAL (
      SELECT p.id,p.plan_state,p.responsible_allocation_id,
             p.assignee_membership_id,p.planned_service_date,
             p.first_planned_service_date,p.exposure_service_date,p.rollover_count
      FROM atlas.work_execution_plans p
      WHERE p.organization_id=w.organization_id
        AND p.work_item_id=w.id AND p.plan_state IN ('active','needs_replan')
      ORDER BY p.updated_at DESC,p.id DESC LIMIT 1
    ) ep ON true
    LEFT JOIN LATERAL (
      SELECT p.id,p.plan_state,p.planned_service_date,
             p.first_planned_service_date,p.exposure_service_date,p.rollover_count
      FROM atlas.work_execution_plans p
      WHERE p.organization_id=w.organization_id AND p.work_item_id=w.id
        AND p.plan_state IN ('completed','withdrawn')
      ORDER BY p.updated_at DESC,p.id DESC LIMIT 1
    ) ep_hist ON true
    LEFT JOIN LATERAL (
      SELECT t.earliest_lawful_at,t.hard_finish_at,t.latest_lawful_at
      FROM atlas.work_time_contracts t
      WHERE t.organization_id=w.organization_id AND t.work_item_id=w.id
        AND t.contract_state='active'
      ORDER BY t.created_at DESC,t.id DESC LIMIT 1
    ) tc ON true
    LEFT JOIN LATERAL (
      SELECT count(*)::integer AS event_count
      FROM atlas.work_execution_plan_events e
      WHERE e.organization_id=w.organization_id AND e.work_item_id=w.id
    ) events ON true
    LEFT JOIN LATERAL (
      SELECT count(*)::integer AS open_count
      FROM atlas.work_planning_conflicts c
      WHERE c.organization_id=w.organization_id AND c.work_item_id=w.id
        AND c.state='open'
    ) conflicts ON true
    LEFT JOIN LATERAL (
      SELECT count(*)::integer AS related_count,
        count(*) FILTER (
          WHERE ep.id IS NOT NULL
            AND ep.plan_state='active'
            AND ep.responsible_allocation_id=wa.id
            AND ep.assignee_membership_id=wa.assignee_membership_id
            AND p.source_kind='work_item'
            AND p.source_id=w.id
            AND p.planned_date=ep.exposure_service_date
            AND p.delivery_payload->>'projectionAuthority'='work_execution_plans'
            AND p.delivery_payload->>'managerPlanId'=ep.id::text
            AND p.delivery_payload->>'source'='company_work_employee_plan_projection_v1'
            AND p.delivery_payload->>'canonicalCompanyWorkProjection'='true'
        )::integer AS canonical_count
      FROM atlas.worker_week_projection_sources s
      JOIN atlas.worker_week_projection p ON p.id=s.projection_id
      WHERE s.work_item_id=w.id AND s.source_role='required'
        AND p.organization_id=w.organization_id
        AND wa.id IS NOT NULL
        AND p.organization_membership_id=wa.assignee_membership_id
    ) wp ON true
    LEFT JOIN LATERAL (
      SELECT r.id,r.result_kind,r.reported_at,
             r.reported_by_institutional_person_record_id,
             (SELECT count(*)::integer FROM atlas.work_execution_results tied
              WHERE tied.organization_id=r.organization_id
                AND tied.work_item_id=r.work_item_id
                AND tied.reported_at=r.reported_at) AS timestamp_tie_count
      FROM atlas.work_execution_results r
      WHERE r.organization_id=w.organization_id AND r.work_item_id=w.id
      -- A transaction timestamp may tie across multiple worker reports;
      -- UUID sorting is deterministic, never proof of report chronology.
      ORDER BY r.reported_at DESC,r.id DESC LIMIT 1
    ) lr ON true
    LEFT JOIN atlas.work_result_acceptances ra
      ON ra.execution_result_id=lr.id
     AND ra.organization_id=w.organization_id
     AND ra.work_item_id=w.id
    LEFT JOIN LATERAL (
      SELECT count(*)::integer AS total_count
      FROM atlas.work_execution_results r
      WHERE r.organization_id=w.organization_id AND r.work_item_id=w.id
    ) reports ON true
    LEFT JOIN LATERAL (
      SELECT r.id,r.result_kind,r.reported_at,a.decision,
             a.accepted_at,a.acceptance_kind
      FROM atlas.work_result_acceptances a
      JOIN atlas.work_execution_results r ON r.id=a.execution_result_id
       AND r.organization_id=a.organization_id
       AND r.work_item_id=a.work_item_id
      WHERE a.organization_id=w.organization_id
        AND a.work_item_id=w.id AND a.decision='accepted'
      ORDER BY a.accepted_at DESC,a.id DESC LIMIT 1
    ) ar ON true
    WHERE p_scope='organization' OR w.has_exact_ledger_evidence
    ORDER BY w.id
    LIMIT p_limit
  ) x;

  -- This count is diagnostic for institution-owned work with no CURRENT
  -- native Ledger evidence at all. It does not authorize showing those
  -- Work rows in the selected native Ledger.
  SELECT count(*) INTO v_without_proof
  FROM atlas.work_items wi
  WHERE wi.organization_id=p_organization_id
    AND NOT EXISTS (
      SELECT 1 FROM atlas.company_work_native_ledger_relevance rel
      WHERE rel.organization_id=wi.organization_id
        AND rel.work_item_id=wi.id
        AND rel.attribution_state='active'
        AND (rel.evidence_kind in ('owner_attested','participant_attested')
          OR (rel.evidence_kind='source_verified' AND EXISTS (
            SELECT 1 FROM atlas.company_work_native_ledger_exact_source_v1(
              rel.work_item_id,rel.ledger_id
            ) proof
            WHERE proof.source_schema=rel.source_schema
              AND proof.source_table=rel.source_table
              AND proof.source_id=rel.source_id
          )))
    );

  RETURN jsonb_build_object(
    'contractVersion','company_work_accountability_native_ledger_v1',
    'organizationId',p_organization_id,
    'selectedNativeLedgerId',p_ledger_id,
    'scopeMode',p_scope,
    'scopeRule',CASE WHEN p_scope='native_ledger'
      THEN 'only_currently_proven_exact_native_ledger_relevance'
      ELSE 'explicit_organization_accountability_not_ledger_attribution' END,
    'items',v_items,
    'pageLimit',p_limit,
    'nextAfterWorkItemId',v_last_id,
    'organizationWorkWithoutAnyCurrentNativeLedgerEvidenceCount',v_without_proof,
    'facts',jsonb_build_object(
      'workOwnedByOrganization',true,
      'reportIsNotAcceptance',true,
      'managerDoesNotImpersonateWorker',true,
      'projectionIsNotProofWorkerViewed',true,
      'projectionIsNotExecutionLease',true,
      'principalClockEscalationNotRequired',true,
      'privatePersonalAtlasNotRead',true,
      'noNewResponsibilityOrPlanCreated',true,
      'sortPriorityNotInvented',true
    )
  );
END
$function$;


REVOKE ALL ON FUNCTION atlas.company_work_accountability_native_ledger_operation_core_v1(uuid,uuid,uuid,uuid,text,integer,uuid) FROM PUBLIC,anon,authenticated,service_role;

-- Exact held source: reassign-preflight-core.sql (blob f140332410ec14a02bf3e0d6ae62ef3903c0fd87)
CREATE OR REPLACE FUNCTION atlas.work_focus_owner_reassignment_preflight_operation_core_v1(p_actor_user_id uuid,p_actor_principal_id uuid,p_organization_id uuid, p_ledger_id uuid, p_work_item_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_owner uuid; v_old atlas.work_allocations%rowtype; n integer;
BEGIN
 v_owner:=atlas.native_intake_responsibility_owner_operation_core_v1(
   p_actor_user_id,p_actor_principal_id,p_organization_id,p_ledger_id,p_work_item_id);
 SELECT count(*) INTO n FROM atlas.work_allocations
  WHERE work_item_id=p_work_item_id AND allocation_role='responsible' AND state='active';
 SELECT * INTO v_old FROM atlas.work_allocations
  WHERE work_item_id=p_work_item_id AND allocation_role='responsible' AND state='active'
  ORDER BY id LIMIT 1;
 IF n>1 OR (n=1 AND (v_old.assignee_canonical_person_id IS NULL
       OR v_old.assignee_membership_id IS NOT NULL
       OR v_old.organization_id IS DISTINCT FROM p_organization_id
       OR v_old.establishment_basis_kind IS NULL
       OR v_old.establishment_basis_kind NOT IN ('person_connection_receiver_uptake','ledger_connection_direct_assignment')
       OR v_old.establishment_basis->>'nativeLedgerId' IS DISTINCT FROM p_ledger_id::text))
 OR EXISTS(SELECT 1 FROM atlas.work_execution_plans WHERE work_item_id=p_work_item_id
      AND plan_state IN ('active','needs_replan'))
 OR EXISTS(SELECT 1 FROM atlas.work_execution_results WHERE work_item_id=p_work_item_id)
 OR EXISTS(SELECT 1 FROM atlas.work_result_acceptances WHERE work_item_id=p_work_item_id)
 OR EXISTS(SELECT 1 FROM atlas.company_work_initial_responsibility_offers
      WHERE work_item_id=p_work_item_id AND offer_state='offered')
 THEN RAISE EXCEPTION 'Existing responsibility, plan, result or offer requires separate reconciliation' USING ERRCODE='23514';END IF;
 RETURN jsonb_build_object('ok',true,'contractVersion','canonical_work_direct_reassignment_preflight_v1',
   'organizationId',p_organization_id,'ledgerId',p_ledger_id,'workItemId',p_work_item_id,
   'currentAllocationId',v_old.id,'currentPersonId',v_old.assignee_canonical_person_id,
   'canAssign',n=0,'canReassign',n=1,'governingPersonId',v_owner);
END;
$function$;
REVOKE ALL ON FUNCTION atlas.work_focus_owner_reassignment_preflight_operation_core_v1(uuid,uuid,uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

-- Exact held source: reassign-core.sql (blob f95014aee1bbb4ffaf39a60b90f61a1ae3d89979)
CREATE OR REPLACE FUNCTION atlas.work_focus_owner_reassign_direct_operation_core_v1(p_actor_user_id uuid,p_actor_principal_id uuid,p_organization_id uuid, p_ledger_id uuid, p_work_item_id uuid, p_expected_allocation_id uuid, p_target_person_id uuid, p_reason text, p_source_action_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_owner uuid; v_old_id uuid; v_new atlas.work_allocations%rowtype;
 v_check jsonb; v_reason text:=nullif(btrim(coalesce(p_reason,'')),'');
BEGIN
 IF p_target_person_id IS NULL OR p_source_action_id IS NULL
 OR v_reason IS NULL OR length(v_reason)>1200
 THEN RAISE EXCEPTION 'Exact target, action and reason required' USING ERRCODE='22023';END IF;
 v_owner:=atlas.native_intake_responsibility_owner_operation_core_v1(p_actor_user_id,p_actor_principal_id,p_organization_id,p_ledger_id,p_work_item_id);
 IF NOT atlas.person_has_native_ledger_connection_v1(p_organization_id,p_ledger_id,p_target_person_id)
 THEN RAISE EXCEPTION 'Target Person not connected to the exact Ledger' USING ERRCODE='42501';END IF;
 -- Same lock order used by original assignment; retain original row and all historical allocations.
 PERFORM pg_advisory_xact_lock(hashtextextended('atlas.company_work.responsibility:'||p_work_item_id::text,0));
 PERFORM pg_advisory_xact_lock(hashtextextended('atlas.company_work.plan:'||p_work_item_id::text,0));
 PERFORM 1 FROM atlas.work_items WHERE id=p_work_item_id AND organization_id=p_organization_id FOR UPDATE;
 v_owner:=atlas.native_intake_responsibility_owner_operation_core_v1(p_actor_user_id,p_actor_principal_id,p_organization_id,p_ledger_id,p_work_item_id);
 SELECT * INTO v_new FROM atlas.work_allocations WHERE work_item_id=p_work_item_id
   AND establishment_basis_kind='ledger_connection_direct_assignment'
   AND metadata->>'source'='native_ledger_intake_responsibility_v1'
   AND establishment_basis->>'sourceActionId'=p_source_action_id::text;
 IF v_new.id IS NOT NULL THEN
   IF v_new.state<>'active' OR v_new.assignee_canonical_person_id IS DISTINCT FROM p_target_person_id
    OR v_new.establishment_basis->>'nativeLedgerId' IS DISTINCT FROM p_ledger_id::text
    OR v_new.establishment_basis->>'senderPersonId' IS DISTINCT FROM v_owner::text
    OR v_new.establishment_basis->>'previousAllocationId' IS DISTINCT FROM p_expected_allocation_id::text
    OR v_new.establishment_basis->>'decisionReason' IS DISTINCT FROM v_reason
   THEN RAISE EXCEPTION 'Action no longer matches current original responsibility' USING ERRCODE='23505';END IF;
 ELSE
   v_check:=atlas.work_focus_owner_reassignment_preflight_operation_core_v1(p_actor_user_id,p_actor_principal_id,p_organization_id,p_ledger_id,p_work_item_id);
   v_old_id:=(v_check->>'currentAllocationId')::uuid;
   IF v_old_id IS DISTINCT FROM p_expected_allocation_id
   THEN RAISE EXCEPTION 'Responsibility changed; reread the original' USING ERRCODE='40001';END IF;
   IF v_check->>'currentPersonId'=p_target_person_id::text
   THEN RAISE EXCEPTION 'Person already responsible' USING ERRCODE='22023';END IF;
   IF v_old_id IS NOT NULL THEN
     UPDATE atlas.work_allocations SET state='released',released_at=now(),updated_at=now(),release_reason=v_reason
       WHERE id=v_old_id AND state='active' AND work_item_id=p_work_item_id;
     IF NOT FOUND THEN RAISE EXCEPTION 'Stale responsibility' USING ERRCODE='40001';END IF;
   END IF;
   INSERT INTO atlas.work_allocations(organization_id,work_item_id,assignee_canonical_person_id,
       allocation_role,state,allocated_at,establishment_basis_kind,establishment_basis,metadata)
     VALUES(p_organization_id,p_work_item_id,p_target_person_id,'responsible','active',now(),
       'ledger_connection_direct_assignment',
       jsonb_build_object('contractVersion','exact_work_responsibility_establishment_v2',
         'basisKind','ledger_connection_direct_assignment','organizationId',p_organization_id,
         'nativeLedgerId',p_ledger_id,'workItemId',p_work_item_id,'assigneePersonId',p_target_person_id,
         'senderPersonId',v_owner,'sourceActionId',p_source_action_id,'decisionReason',v_reason,
         'previousAllocationId',p_expected_allocation_id,'authorizationBasis','governor_accepted_native_intake'),
       jsonb_build_object('source','native_ledger_intake_responsibility_v1','workerAttestedAsSelf',false))
       RETURNING * INTO v_new;
 END IF;
 RETURN jsonb_build_object('ok',true,'contractVersion','canonical_work_direct_reassignment_v1',
   'workItemId',p_work_item_id,'organizationId',p_organization_id,'ledgerId',p_ledger_id,
   'previousAllocationId',p_expected_allocation_id,'newAllocationId',v_new.id,
   'currentResponsiblePersonId',p_target_person_id,'newWorkCreated',false,'originalWorkPreserved',true,
   'newTaskCreated',false,'workerAttestedAsSelf',false,'planCreated',false);
END;
$function$;
REVOKE ALL ON FUNCTION atlas.work_focus_owner_reassign_direct_operation_core_v1(uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,uuid) FROM PUBLIC,anon,authenticated,service_role;

-- Exact held source: allocation-guard.sql (blob fd06cf13456615487356e052cb2952049e429858)
-- HELD development source. Exact actor proof at the native allocation trigger.
-- The signed branch is retained; a service request carries only its already
-- admitted operational anchor and exact Work coordinates in transaction state.

CREATE FUNCTION atlas.operational_ledger_work_trigger_authority_v1(
 p_organization_id uuid,p_ledger_id uuid,p_work_item_id uuid,
 p_sender_person_id uuid,p_recipient_person_id uuid,p_source_action text)
RETURNS boolean LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path='pg_catalog'
AS $body$
DECLARE raw text;context jsonb;v_token_hash text;grant_id uuid;g atlas.delegated_agent_authorizations%ROWTYPE;
 anchor_id uuid;credential atlas.delegated_agent_credentials%ROWTYPE;actor record;
BEGIN
 IF auth.uid() IS NOT NULL THEN RETURN false; END IF;
 raw:=current_setting('atlas.delegated_ledger_work_context',true);
 IF raw IS NULL OR length(raw)>1000 THEN RETURN false; END IF;
 BEGIN context:=raw::jsonb; EXCEPTION WHEN OTHERS THEN RETURN false; END;
 IF jsonb_typeof(context)<>'object' OR
  (SELECT array_agg(key ORDER BY key) FROM jsonb_object_keys(context) key)
   IS DISTINCT FROM ARRAY['authorizationId','command','recipientPersonId',
    'requestId','tokenHash','workItemId']::text[]
 OR context->>'authorizationId' !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
 OR context->>'workItemId' IS DISTINCT FROM p_work_item_id::text
 OR context->>'recipientPersonId' IS DISTINCT FROM p_recipient_person_id::text
 OR context->>'requestId' !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
 OR context->>'command' NOT IN ('ledger.work.create','ledger.work.reassign')
 OR context->>'tokenHash' !~ '^[0-9a-f]{64}$'
 THEN RETURN false; END IF;
 IF p_source_action IS DISTINCT FROM (CASE WHEN context->>'command'='ledger.work.create'
  AND p_source_action LIKE 'composer:%'
  THEN 'composer:'||(context->>'requestId') ELSE context->>'requestId' END)
 THEN RETURN false; END IF;
 v_token_hash:=context->>'tokenHash';grant_id:=(context->>'authorizationId')::uuid;
 SELECT * INTO g FROM atlas.delegated_agent_authorizations WHERE id=grant_id;
 IF g.id IS NULL OR g.ledger_id IS DISTINCT FROM p_ledger_id
 OR g.scope->>'operationalAnchorId' !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
 THEN RETURN false; END IF;
 anchor_id:=(g.scope->>'operationalAnchorId')::uuid;
 SELECT * INTO credential FROM atlas.delegated_agent_credentials c
 WHERE c.token_hash=v_token_hash AND c.authorization_id=anchor_id
 AND c.credential_state='active' AND c.begins_at<=clock_timestamp()
 AND c.expires_at IS NULL
 AND c.metadata->>'operationalConnectionCredentialV1'='true';
 IF credential.id IS NULL OR NOT atlas.operational_ledger_work_grant_current_v1(g.id,anchor_id)
 THEN RETURN false; END IF;
 SELECT * INTO STRICT actor FROM atlas.operational_ledger_work_context_v1(
  g.created_by_user_id,g.principal_id,p_ledger_id);
 IF actor.organization_id IS DISTINCT FROM p_organization_id
 OR actor.person_id IS DISTINCT FROM p_sender_person_id
 OR NOT atlas.person_has_native_ledger_connection_v1(
  p_organization_id,p_ledger_id,p_recipient_person_id)
 THEN RETURN false; END IF;
 RETURN true;
EXCEPTION WHEN OTHERS THEN RETURN false;
END
$body$;
REVOKE ALL ON FUNCTION atlas.operational_ledger_work_trigger_authority_v1(uuid,uuid,uuid,uuid,uuid,text)
 FROM PUBLIC,anon,authenticated,service_role;

DO $patch$
DECLARE oid_value regprocedure:='atlas.guard_work_allocation_responsibility_establishment_v2()'::regprocedure;
 source text;body text;before_meta jsonb;after_meta jsonb;
 intake_old text;intake_new text;direct_root_old text;direct_root_new text;
 direct_sender_old text;direct_sender_new text;
BEGIN
 IF (SELECT md5(prosrc) FROM pg_proc WHERE oid=oid_value)
  IS DISTINCT FROM '411b87c710cee0e49ddbae84bf95e3f2'
 THEN RAISE EXCEPTION 'Effective allocation trigger source drift'; END IF;
 SELECT pg_get_functiondef(oid_value),prosrc,to_jsonb(p)-'prosrc'
 INTO source,body,before_meta FROM pg_proc p WHERE p.oid=oid_value;
 intake_old:='if atlas.current_person_id_v1() is distinct from (v_basis->>''senderPersonId'')::uuid
       or atlas.native_intake_responsibility_owner_context_v1(
          new.organization_id,(v_basis->>''nativeLedgerId'')::uuid,new.work_item_id)
          is distinct from (v_basis->>''senderPersonId'')::uuid';
 intake_new:='if NOT ((auth.uid() IS NOT NULL
       AND atlas.current_person_id_v1() is not distinct from (v_basis->>''senderPersonId'')::uuid
       AND atlas.native_intake_responsibility_owner_context_v1(
          new.organization_id,(v_basis->>''nativeLedgerId'')::uuid,new.work_item_id)
          is not distinct from (v_basis->>''senderPersonId'')::uuid)
      OR (auth.uid() IS NULL AND atlas.operational_ledger_work_trigger_authority_v1(
          new.organization_id,(v_basis->>''nativeLedgerId'')::uuid,new.work_item_id,
          (v_basis->>''senderPersonId'')::uuid,new.assignee_canonical_person_id,
          v_basis->>''sourceActionId'')))';
 direct_root_old:='IF NOT EXISTS (SELECT 1 FROM atlas.capability_root_authority_context_self_v1((v_basis->>''nativeLedgerId'')::uuid))';
 direct_root_new:='IF auth.uid() IS NOT NULL AND NOT EXISTS (SELECT 1 FROM atlas.capability_root_authority_context_self_v1((v_basis->>''nativeLedgerId'')::uuid))';
 direct_sender_old:='if atlas.current_person_id_v1() is distinct from (v_basis->>''senderPersonId'')::uuid
      or not atlas.person_has_native_ledger_connection_v1(';
 direct_sender_new:='if ((auth.uid() IS NOT NULL AND atlas.current_person_id_v1() is distinct from (v_basis->>''senderPersonId'')::uuid)
      OR (auth.uid() IS NULL AND NOT atlas.operational_ledger_work_trigger_authority_v1(
        new.organization_id,(v_basis->>''nativeLedgerId'')::uuid,new.work_item_id,
        (v_basis->>''senderPersonId'')::uuid,new.assignee_canonical_person_id,
        (SELECT w.metadata->>''sourceActionId'' FROM atlas.work_items w WHERE w.id=new.work_item_id))))
      or not atlas.person_has_native_ledger_connection_v1(';
 IF (length(body)-length(replace(body,intake_old,'')))/length(intake_old)<>1
 OR (length(body)-length(replace(body,direct_root_old,'')))/length(direct_root_old)<>1
 OR (length(body)-length(replace(body,direct_sender_old,'')))/length(direct_sender_old)<>1
 THEN RAISE EXCEPTION 'Allocation guard insertion points changed'; END IF;
 source:=replace(replace(replace(source,intake_old,intake_new),
  direct_root_old,direct_root_new),direct_sender_old,direct_sender_new);
 body:=replace(replace(replace(body,intake_old,intake_new),
  direct_root_old,direct_root_new),direct_sender_old,direct_sender_new);
 EXECUTE source;
 SELECT to_jsonb(p)-'prosrc' INTO after_meta FROM pg_proc p WHERE p.oid=oid_value;
 IF after_meta IS DISTINCT FROM before_meta OR
  (SELECT prosrc FROM pg_proc WHERE oid=oid_value) IS DISTINCT FROM body
 THEN RAISE EXCEPTION 'Allocation trigger wrapper metadata or source changed'; END IF;
END
$patch$;

-- Exact held source: read-operations.sql (blob 375d3d02d6cfad2bfc37f54dc4ce276771ea8f65)
-- HELD development source. Requires authority.sql and accountability-core.sql.


CREATE FUNCTION public.shared_atlas_ledger_work_ledgers_service_v1(p_token_hash text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='pg_catalog'
AS $body$
DECLARE actor record;anchor atlas.delegated_agent_authorizations%ROWTYPE;
 grant_row atlas.delegated_agent_authorizations%ROWTYPE;ctx record;
 items jsonb:='[]'::jsonb;n integer:=0;ledger_name text;organization_name text;
BEGIN
 SELECT * INTO STRICT actor FROM atlas.operational_connection_actor_service_v1(
  p_token_hash,'operational.context.discover');
 SELECT * INTO STRICT anchor FROM atlas.delegated_agent_authorizations x
 WHERE x.id=actor.authorization_id;
 FOR grant_row IN SELECT x.* FROM atlas.delegated_agent_authorizations x
 WHERE x.carrier_id=anchor.carrier_id AND x.principal_id=anchor.principal_id
 AND x.ledger_id IS NOT NULL AND x.authorization_state='active'
 AND x.begins_at<=now() AND (x.ends_at IS NULL OR x.ends_at>now())
 AND 'ledger.work.ledgers.read'=ANY(x.allowed_command_keys)
 ORDER BY x.ledger_id,x.id FOR SHARE LOOP
  IF NOT atlas.operational_ledger_work_grant_current_v1(grant_row.id,anchor.id) THEN
   CONTINUE; END IF;
  SELECT * INTO STRICT ctx FROM atlas.operational_ledger_work_context_v1(
   actor.user_id,actor.principal_id,grant_row.ledger_id);
  SELECT l.name INTO STRICT ledger_name FROM atlas.ledgers l
   WHERE l.id=grant_row.ledger_id AND l.status='active';
  SELECT o.name INTO STRICT organization_name FROM atlas.organizations o
   WHERE o.id=ctx.organization_id AND o.status='active';
  n:=n+1;
  IF n>100 THEN RAISE EXCEPTION 'Authorized Ledger set exceeds bounded discovery' USING ERRCODE='42501'; END IF;
  items:=items||jsonb_build_array(jsonb_build_object(
   'ledgerId',grant_row.ledger_id,'ledgerName',ledger_name,
   'organizationId',ctx.organization_id,'organizationName',organization_name));
 END LOOP;
 RETURN jsonb_build_object('ok',true,'contractVersion','atlas_ledger_work_ledgers_v1',
  'items',items);
EXCEPTION WHEN no_data_found OR too_many_rows THEN
 RAISE EXCEPTION 'Current operational Ledger discovery unavailable' USING ERRCODE='42501';
END
$body$;
REVOKE ALL ON FUNCTION public.shared_atlas_ledger_work_ledgers_service_v1(text)
 FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.shared_atlas_ledger_work_ledgers_service_v1(text) TO service_role;

CREATE FUNCTION public.shared_atlas_ledger_work_people_service_v1(
 p_token_hash text,p_organization_id uuid,p_ledger_id uuid,p_limit integer,p_after_person_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='pg_catalog'
AS $body$
DECLARE actor record;items jsonb;next_id uuid;more boolean;
BEGIN
 SELECT * INTO STRICT actor FROM atlas.operational_ledger_work_actor_service_v1(
  p_token_hash,'ledger.work.people.read',p_organization_id,p_ledger_id);
 IF p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 100 THEN
  RAISE EXCEPTION 'Page size out of range' USING ERRCODE='22023'; END IF;
 SELECT coalesce(jsonb_agg(jsonb_build_object('personId',q.id,'name',q.display_name)
  ORDER BY q.id),'[]'::jsonb) INTO items FROM (
  SELECT DISTINCT e.id,e.display_name FROM ledger.seats s
  JOIN reality.entities e ON e.id=s.person_entity_id
  WHERE s.ledger_id=p_ledger_id AND s.seat_state='active' AND s.ended_at IS NULL
  AND e.entity_kind='person' AND e.identity_state='canonical'
  AND atlas.person_has_native_ledger_connection_v1(p_organization_id,p_ledger_id,e.id)
  AND (p_after_person_id IS NULL OR e.id>p_after_person_id)
  ORDER BY e.id LIMIT p_limit) q;
 IF jsonb_array_length(items)>0 THEN
  next_id:=(items->(jsonb_array_length(items)-1)->>'personId')::uuid;
  SELECT EXISTS(SELECT 1 FROM ledger.seats s
   JOIN reality.entities e ON e.id=s.person_entity_id
   WHERE s.ledger_id=p_ledger_id AND s.seat_state='active' AND s.ended_at IS NULL
   AND e.entity_kind='person' AND e.identity_state='canonical'
   AND atlas.person_has_native_ledger_connection_v1(p_organization_id,p_ledger_id,e.id)
   AND e.id>next_id) INTO more;
 ELSE more:=false; END IF;
 RETURN jsonb_build_object('ok',true,'contractVersion','atlas_ledger_work_people_v1',
  'organizationId',p_organization_id,'ledgerId',p_ledger_id,'items',items,
  'hasMore',more,'nextPersonId',CASE WHEN more THEN next_id ELSE NULL END);
END
$body$;
REVOKE ALL ON FUNCTION public.shared_atlas_ledger_work_people_service_v1(text,uuid,uuid,integer,uuid)
 FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.shared_atlas_ledger_work_people_service_v1(text,uuid,uuid,integer,uuid)
 TO service_role;

CREATE FUNCTION public.shared_atlas_ledger_work_list_service_v1(
 p_token_hash text,p_organization_id uuid,p_ledger_id uuid,
 p_limit integer,p_after_work_item_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='pg_catalog'
AS $body$
DECLARE actor record;native jsonb;items jsonb;more boolean;next_id uuid;
BEGIN
 SELECT * INTO STRICT actor FROM atlas.operational_ledger_work_actor_service_v1(
  p_token_hash,'ledger.work.list',p_organization_id,p_ledger_id);
 IF p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 100 THEN
  RAISE EXCEPTION 'Page size out of range' USING ERRCODE='22023'; END IF;
 native:=atlas.company_work_accountability_native_ledger_operation_core_v1(
  actor.user_id,actor.principal_id,p_organization_id,p_ledger_id,
  'native_ledger',p_limit+1,p_after_work_item_id);
 more:=jsonb_array_length(native->'items')>p_limit;
 SELECT coalesce(jsonb_agg(jsonb_build_object(
  'workItemId',item->'workItemId','title',item->'title',
  'workState',item->'workState','sourceObjectType',item->'sourceObjectType',
  'resultContractKey',item->'resultContractKey',
  'responsibility',jsonb_build_object(
   'allocationId',item->'responsibility'->'allocationId',
   'personId',item->'responsibility'->'assigneePersonId'),
  'planning',jsonb_build_object(
   'planId',item->'planning'->'planId',
   'executionDate',item->'planning'->'plannedServiceDate'))
  ORDER BY ordinality),'[]'::jsonb),
  (array_agg((item->>'workItemId')::uuid ORDER BY ordinality DESC))[1]
 INTO items,next_id
 FROM jsonb_array_elements(native->'items') WITH ORDINALITY x(item,ordinality)
 WHERE ordinality<=p_limit;
 RETURN jsonb_build_object('ok',true,'contractVersion','atlas_ledger_work_list_v1',
  'organizationId',p_organization_id,'ledgerId',p_ledger_id,
  'items',items,'hasMore',more,
  'nextAfterWorkItemId',CASE WHEN more THEN next_id ELSE NULL END);
END
$body$;
REVOKE ALL ON FUNCTION public.shared_atlas_ledger_work_list_service_v1(text,uuid,uuid,integer,uuid)
 FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.shared_atlas_ledger_work_list_service_v1(text,uuid,uuid,integer,uuid)
 TO service_role;

CREATE FUNCTION public.shared_atlas_ledger_work_read_service_v1(
 p_token_hash text,p_organization_id uuid,p_ledger_id uuid,p_work_item_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='pg_catalog'
AS $body$
DECLARE actor record;w atlas.work_items%ROWTYPE;allocation atlas.work_allocations%ROWTYPE;
 plan atlas.work_execution_plans%ROWTYPE;intake atlas.ledger_work_intakes%ROWTYPE;
 authored_instructions text; resolved_person uuid;
BEGIN
 SELECT * INTO STRICT actor FROM atlas.operational_ledger_work_actor_service_v1(
  p_token_hash,'ledger.work.read',p_organization_id,p_ledger_id);
 SELECT * INTO w FROM atlas.work_items x WHERE x.id=p_work_item_id
 AND x.organization_id=p_organization_id
 AND EXISTS(SELECT 1 FROM atlas.company_work_native_ledger_relevance r
  WHERE r.work_item_id=x.id AND r.organization_id=x.organization_id
  AND r.ledger_id=p_ledger_id AND r.attribution_state='active'
  AND (r.evidence_kind IN ('owner_attested','participant_attested')
   OR (r.evidence_kind='source_verified' AND EXISTS(
    SELECT 1 FROM atlas.company_work_native_ledger_exact_source_v1(r.work_item_id,r.ledger_id) proof
    WHERE proof.source_schema=r.source_schema AND proof.source_table=r.source_table
    AND proof.source_id=r.source_id))));
 IF w.id IS NULL THEN RAISE EXCEPTION 'Exact original Work unavailable' USING ERRCODE='42501'; END IF;
 IF w.source_object_type='ledger_work_intake' THEN
  SELECT * INTO intake FROM atlas.ledger_work_intakes i
  WHERE i.id=w.source_object_id AND i.work_item_id=w.id AND i.organization_id=p_organization_id
  AND i.ledger_id=p_ledger_id AND i.review_state='accepted_for_ledger';
  IF intake.id IS NULL THEN RAISE EXCEPTION 'Accepted original intake required' USING ERRCODE='42501'; END IF;
 END IF;
 SELECT * INTO allocation FROM atlas.work_allocations a WHERE a.work_item_id=w.id
 AND a.organization_id=p_organization_id AND a.allocation_role='responsible'
 AND a.state='active' ORDER BY a.id LIMIT 1;
 IF (SELECT count(*) FROM atlas.work_allocations a WHERE a.work_item_id=w.id
  AND a.allocation_role='responsible' AND a.state='active')>1 THEN
  RAISE EXCEPTION 'Ambiguous original responsibility' USING ERRCODE='23514'; END IF;
 SELECT * INTO plan FROM atlas.work_execution_plans p WHERE p.work_item_id=w.id
 AND p.organization_id=p_organization_id AND p.plan_state='active' ORDER BY p.id LIMIT 1;
 IF (SELECT count(*) FROM atlas.work_execution_plans p WHERE p.work_item_id=w.id
  AND p.plan_state='active')>1 THEN RAISE EXCEPTION 'Ambiguous original plan' USING ERRCODE='23514'; END IF;
 -- Match the native accountability projection: the delegated reader does not
 -- disclose raw instructions outside its existing authored-instructions gate.
 IF w.created_by_user_id=actor.user_id AND w.household_id IS NULL
 AND w.work_state='open'
 AND w.result_contract_key='ordinary_company_work_worker_attestation_v1'
 AND atlas.person_has_native_ledger_connection_v1(p_organization_id,p_ledger_id,actor.person_id)
 AND NOT EXISTS(SELECT 1 FROM atlas.work_item_context_links c
  WHERE c.organization_id=w.organization_id AND c.work_item_id=w.id
  AND NOT (c.subject_domain='temporal' AND c.subject_kind='occurrence'))
 AND ((w.source_object_type='ledger_connected_direct_task'
   AND w.metadata->>'sourceContract'='ledger_connected_direct_assignment_v1'
   AND w.metadata->>'createdByPersonId'=actor.person_id::text
   AND w.metadata->>'nativeLedgerId'=p_ledger_id::text
   AND w.metadata->>'sourceActionId' LIKE 'composer:%'
   AND w.stable_key='ledger-direct:'||actor.user_id::text||':'||md5(w.metadata->>'sourceActionId'))
  OR (w.source_object_type='ledger_work_intake' AND intake.id IS NOT NULL
   AND intake.submitted_by_person_id=actor.person_id AND intake.source_action_id LIKE 'composer:%'))
 THEN authored_instructions:=w.instructions; END IF;
 IF allocation.id IS NOT NULL THEN
  SELECT coalesce(a.assignee_canonical_person_id,ipr.person_id,om.person_id)
   INTO resolved_person
  FROM atlas.work_allocations a
  LEFT JOIN atlas.organization_memberships om ON om.id=a.assignee_membership_id
   AND om.organization_id=a.organization_id
  LEFT JOIN atlas.institutional_person_records ipr
   ON ipr.id=coalesce(a.assignee_institutional_person_record_id,om.institutional_person_record_id)
   AND ipr.organization_id=a.organization_id
  WHERE a.id=allocation.id AND a.organization_id=p_organization_id;
 END IF;
 RETURN jsonb_build_object('ok',true,'contractVersion','atlas_ledger_work_read_v1',
  'organizationId',p_organization_id,'ledgerId',p_ledger_id,'workItemId',w.id,
  'title',w.title,'instructions',authored_instructions,'workState',w.work_state,
  'sourceObjectType',w.source_object_type,'resultContractKey',w.result_contract_key,
  'intakeId',intake.id,'reviewState',intake.review_state,
  'allocationId',allocation.id,'responsiblePersonId',resolved_person,
  'planId',plan.id,'executionDate',plan.planned_service_date,
  'oneCanonicalWorkIdentity',true);
END
$body$;
REVOKE ALL ON FUNCTION public.shared_atlas_ledger_work_read_service_v1(text,uuid,uuid,uuid)
 FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.shared_atlas_ledger_work_read_service_v1(text,uuid,uuid,uuid)
 TO service_role;

-- Exact held source: write-operations.sql (blob 175a077401233c24419216ce4c365a0550a72b31)
-- HELD development source. Requires authority, native actor cores and guard.

CREATE FUNCTION public.shared_atlas_ledger_work_create_service_v1(
 p_token_hash text,p_organization_id uuid,p_ledger_id uuid,
 p_sentence text,p_recipient_person_id uuid,p_execution_date date,
 p_source_action_id uuid,p_details text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='pg_catalog'
AS $body$
DECLARE actor record;action text;v_title text;details text;existing_intake uuid;
 existing_direct uuid;prior boolean;receipt jsonb;allocation jsonb;work_id uuid;
 allocation_id uuid;plan_id uuid;intake_id uuid;work atlas.work_items%ROWTYPE;
BEGIN
 SELECT * INTO STRICT actor FROM atlas.operational_ledger_work_actor_service_v1(
  p_token_hash,'ledger.work.create',p_organization_id,p_ledger_id);
 v_title:=nullif(btrim(coalesce(p_sentence,'')),'');
 details:=nullif(btrim(coalesce(p_details,'')),'');
 IF p_source_action_id IS NULL OR p_recipient_person_id IS NULL
 OR v_title IS NULL OR length(v_title)>500 OR v_title IS DISTINCT FROM p_sentence
 OR (p_details IS NOT NULL AND (details IS NULL OR length(details)>10000
   OR details IS DISTINCT FROM p_details))
 THEN RAISE EXCEPTION 'Exact connected recipient, original text and request required'
  USING ERRCODE='22023'; END IF;
 IF NOT atlas.person_has_native_ledger_connection_v1(
  p_organization_id,p_ledger_id,p_recipient_person_id) THEN
  RAISE EXCEPTION 'Recipient is not connected to exact Ledger' USING ERRCODE='42501'; END IF;
 -- Native dated peer authoring requires another Person. The undated path
 -- supports either the author or another current connected Person.
 IF p_execution_date IS NOT NULL AND p_recipient_person_id=actor.person_id THEN
  RAISE EXCEPTION 'Dated self placement requires the signed native self path'
   USING ERRCODE='42501'; END IF;
 action:='composer:'||p_source_action_id::text;
 PERFORM pg_advisory_xact_lock(hashtextextended(
  'atlas.contextual-composer:'||actor.person_id::text||':'||action,0));
 SELECT i.work_item_id INTO existing_intake FROM atlas.ledger_work_intakes i
 WHERE i.submitted_by_person_id=actor.person_id AND i.source_action_id=action;
 SELECT w.id INTO existing_direct FROM atlas.work_items w
 WHERE w.stable_key='ledger-direct:'||actor.user_id::text||':'||md5(action);
 IF existing_intake IS NOT NULL AND existing_direct IS NOT NULL
 OR (existing_intake IS NOT NULL AND p_execution_date IS NOT NULL)
 OR (existing_direct IS NOT NULL AND p_execution_date IS NULL)
 THEN RAISE EXCEPTION 'Action belongs to another original Work operation'
  USING ERRCODE='23505'; END IF;
 prior:=existing_intake IS NOT NULL OR existing_direct IS NOT NULL;
 -- The trigger independently verifies this exact operational credential,
 -- grant, Work, request and recipient before allowing responsibility.
 PERFORM set_config('atlas.delegated_ledger_work_context',
  jsonb_build_object('tokenHash',p_token_hash,'authorizationId',actor.authorization_id,
   'command','ledger.work.create','requestId',p_source_action_id,
   'recipientPersonId',p_recipient_person_id,
   'workItemId',coalesce(existing_intake,existing_direct))::text,true);
 IF p_execution_date IS NULL THEN
  receipt:=atlas.record_ledger_work_operation_core_v1(
   actor.user_id,actor.principal_id,p_ledger_id,v_title,NULL,action);
  work_id:=(receipt->>'workItemId')::uuid;intake_id:=(receipt->>'intakeId')::uuid;
  IF receipt->>'ok' IS DISTINCT FROM 'true'
   OR receipt->>'reviewState' IS DISTINCT FROM 'accepted_for_ledger'
   OR work_id IS NULL OR intake_id IS NULL
  THEN RAISE EXCEPTION 'Accepted original Work required' USING ERRCODE='PT409'; END IF;
  -- New original ID is known only after intake creation. Update transaction
  -- context before the allocation trigger; it must match the new Work.
  PERFORM set_config('atlas.delegated_ledger_work_context',
   jsonb_build_object('tokenHash',p_token_hash,'authorizationId',actor.authorization_id,
    'command','ledger.work.create','requestId',p_source_action_id,
    'recipientPersonId',p_recipient_person_id,'workItemId',work_id)::text,true);
  allocation:=atlas.work_focus_owner_reassign_direct_operation_core_v1(
   actor.user_id,actor.principal_id,p_organization_id,p_ledger_id,
   work_id,NULL,p_recipient_person_id,
   'Author selected responsibility in the notebook.',p_source_action_id);
  allocation_id:=(allocation->>'newAllocationId')::uuid;
  IF allocation->>'ok' IS DISTINCT FROM 'true' OR allocation_id IS NULL
   OR allocation->>'workItemId' IS DISTINCT FROM work_id::text
   OR allocation->>'currentResponsiblePersonId' IS DISTINCT FROM p_recipient_person_id::text
  THEN RAISE EXCEPTION 'Original responsibility unconfirmed' USING ERRCODE='PT409'; END IF;
 ELSE
  -- The dated native path creates one Work, allocation and plan in one call.
  -- The allocation trigger needs the new Work ID; the direct core sets its
  -- Work-specific context immediately after inserting that original.
  receipt:=atlas.connected_ledger_direct_assign_operation_core_v1(
   actor.user_id,actor.principal_id,p_ledger_id,p_recipient_person_id,
   v_title,p_execution_date,action);
  work_id:=(receipt->>'workItemId')::uuid;
  allocation_id:=(receipt->>'allocationId')::uuid;
  plan_id:=(receipt->>'planId')::uuid;
  IF receipt->>'ok' IS DISTINCT FROM 'true' OR work_id IS NULL
   OR allocation_id IS NULL OR plan_id IS NULL
   OR receipt->>'responsiblePersonId' IS DISTINCT FROM p_recipient_person_id::text
   OR receipt->>'executionDate' IS DISTINCT FROM p_execution_date::text
  THEN RAISE EXCEPTION 'Dated original Work unconfirmed' USING ERRCODE='PT409'; END IF;
 END IF;
 SELECT * INTO work FROM atlas.work_items w WHERE w.id=work_id
 AND w.organization_id=p_organization_id AND w.created_by_user_id=actor.user_id
 AND w.work_state='open' AND w.title=v_title FOR UPDATE;
 IF work.id IS NULL THEN RAISE EXCEPTION 'Original Work unavailable' USING ERRCODE='42501'; END IF;
 IF prior THEN
  IF work.instructions IS DISTINCT FROM details THEN
   RAISE EXCEPTION 'Original details changed; inspect Work' USING ERRCODE='23505'; END IF;
 ELSE
  IF work.instructions IS NOT NULL THEN
   RAISE EXCEPTION 'Initial details already established' USING ERRCODE='PT409'; END IF;
  IF details IS NOT NULL THEN
   UPDATE atlas.work_items SET instructions=details WHERE id=work_id RETURNING * INTO work;
  END IF;
 END IF;
 IF work.instructions IS DISTINCT FROM details
 OR NOT EXISTS(SELECT 1 FROM atlas.work_allocations a WHERE a.id=allocation_id
  AND a.work_item_id=work_id AND a.organization_id=p_organization_id
  AND a.allocation_role='responsible' AND a.state='active'
  AND a.assignee_canonical_person_id=p_recipient_person_id)
 OR (p_execution_date IS NULL AND EXISTS(SELECT 1 FROM atlas.work_execution_plans p
  WHERE p.work_item_id=work_id AND p.plan_state IN ('active','needs_replan')))
 OR (p_execution_date IS NOT NULL AND NOT EXISTS(SELECT 1 FROM atlas.work_execution_plans p
  WHERE p.id=plan_id AND p.work_item_id=work_id AND p.responsible_allocation_id=allocation_id
  AND p.plan_state='active' AND p.planned_service_date=p_execution_date
  AND p.exposure_service_date=p_execution_date))
 THEN RAISE EXCEPTION 'Original Work changed; reopen it' USING ERRCODE='PT409'; END IF;
 RETURN jsonb_build_object('ok',true,'contractVersion','atlas_ledger_work_creation_v1',
  'organizationId',p_organization_id,'ledgerId',p_ledger_id,
  'workItemId',work_id,'intakeId',intake_id,'allocationId',allocation_id,
  'planId',plan_id,'responsiblePersonId',p_recipient_person_id,
  'executionDate',p_execution_date,'title',v_title,'instructions',details,
  'oneCanonicalWorkIdentity',true,'newPersonalTaskCreated',false);
END
$body$;
REVOKE ALL ON FUNCTION public.shared_atlas_ledger_work_create_service_v1(text,uuid,uuid,text,uuid,date,uuid,text)
 FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.shared_atlas_ledger_work_create_service_v1(text,uuid,uuid,text,uuid,date,uuid,text)
 TO service_role;

CREATE FUNCTION public.shared_atlas_ledger_work_reassign_service_v1(
 p_token_hash text,p_organization_id uuid,p_ledger_id uuid,p_work_item_id uuid,
 p_expected_allocation_id uuid,p_target_person_id uuid,p_reason text,p_source_action_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='pg_catalog'
AS $body$
DECLARE actor record;receipt jsonb;
BEGIN
 SELECT * INTO STRICT actor FROM atlas.operational_ledger_work_actor_service_v1(
  p_token_hash,'ledger.work.reassign',p_organization_id,p_ledger_id);
 IF p_work_item_id IS NULL OR p_expected_allocation_id IS NULL
 OR p_target_person_id IS NULL OR p_source_action_id IS NULL THEN
  RAISE EXCEPTION 'Original Work, current allocation, recipient and request required'
   USING ERRCODE='22023'; END IF;
 PERFORM set_config('atlas.delegated_ledger_work_context',
  jsonb_build_object('tokenHash',p_token_hash,'authorizationId',actor.authorization_id,
   'command','ledger.work.reassign','requestId',p_source_action_id,
   'recipientPersonId',p_target_person_id,'workItemId',p_work_item_id)::text,true);
 receipt:=atlas.work_focus_owner_reassign_direct_operation_core_v1(
  actor.user_id,actor.principal_id,p_organization_id,p_ledger_id,
  p_work_item_id,p_expected_allocation_id,p_target_person_id,
  p_reason,p_source_action_id);
 IF receipt->>'ok' IS DISTINCT FROM 'true'
 OR receipt->>'workItemId' IS DISTINCT FROM p_work_item_id::text
 OR receipt->>'previousAllocationId' IS DISTINCT FROM p_expected_allocation_id::text
 OR receipt->>'currentResponsiblePersonId' IS DISTINCT FROM p_target_person_id::text
 OR receipt->>'originalWorkPreserved' IS DISTINCT FROM 'true'
 THEN RAISE EXCEPTION 'Original Work reassignment unconfirmed' USING ERRCODE='PT409'; END IF;
 RETURN receipt;
END
$body$;
REVOKE ALL ON FUNCTION public.shared_atlas_ledger_work_reassign_service_v1(text,uuid,uuid,uuid,uuid,uuid,text,uuid)
 FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.shared_atlas_ledger_work_reassign_service_v1(text,uuid,uuid,uuid,uuid,uuid,text,uuid)
 TO service_role;

COMMIT;
