-- HELD SOURCE ONLY. Apply after candidate.sql to a disposable clone.
-- This extension uses the existing anchor credential; no credential is issued
-- or rebound, and no authorization is established by installation.
BEGIN;
DO $preflight$
DECLARE r record;
BEGIN
 FOR r IN SELECT * FROM (VALUES
 ('atlas.operational_discovery_peer_v1(uuid)','a1a1c89a44bfdb92d850b1278ee571cc'),
 ('atlas.operational_connection_actor_service_v1(text,text)','5923ad3315663cf201968b2365682e04'),
 ('atlas.operational_connection_anchor_current_v1(uuid)','531c9be1e80585847c7763b490d43a24'),
 ('atlas.require_private_carrier_signed_user_v1()','f769aee8ffba8c4f873d381a0c9e7692'),
 ('atlas.establish_delegated_agent_authorization_self_api_v1(uuid,uuid,uuid,text,text[],text[],jsonb,jsonb,text,timestamp with time zone)','5bf19dbd009201b9d85730497ed82b8e'),
 ('atlas.revoke_delegated_agent_authorization_self_api_v1(uuid,text)','524d0108e0804f53bf43700d0c0f60e1'),
 ('atlas.evaluate_delegated_agent_command_authority_v1(uuid,text,integer)','e82f08ed5d1584bd58ef18cd43376c8f'),
 ('atlas.evaluate_delegated_agent_command_target_authority_v1(uuid,text,integer,jsonb)','0bc4ede3797cffdefb0e433c54a016a7'),
 ('atlas.reality_access_self_api_v1()','41a2d166c1070cc6f9936e1becdcd815')
 ) AS v(signature,expected) LOOP
 IF (SELECT md5(prosrc) FROM pg_proc WHERE oid=to_regprocedure(r.signature)) IS DISTINCT FROM r.expected THEN
 RAISE EXCEPTION 'Extension source drift: %',r.signature;
 END IF;
 END LOOP;
END
$preflight$;

CREATE FUNCTION atlas.operational_extension_commands_v1(p_group text)
RETURNS text[] LANGUAGE sql IMMUTABLE SECURITY INVOKER SET search_path='pg_catalog'
AS $body$
 SELECT CASE p_group
 WHEN 'household_members' THEN ARRAY['personal.household.members.read','personal.household.member.upsert']
 WHEN 'private_courses' THEN ARRAY['teaching.private.course.catalog','teaching.private.course.create']
 ELSE NULL::text[] END;
$body$;
REVOKE ALL ON FUNCTION atlas.operational_extension_commands_v1(text) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION atlas.operational_extension_shape_v1(p atlas.delegated_agent_authorizations,p_anchor uuid,p_group text)
RETURNS boolean LANGUAGE sql IMMUTABLE SECURITY INVOKER SET search_path='pg_catalog'
AS $body$
 SELECT coalesce(
 p_anchor IS NOT NULL AND atlas.operational_extension_commands_v1(p_group) IS NOT NULL
 AND (p).principal_id IS NOT NULL AND (p).ledger_id IS NULL AND (p).delegating_seat_id IS NULL
 AND (p).max_execution_class='commit'
 AND (p).allowed_command_keys=atlas.operational_extension_commands_v1(p_group)
 AND (p).denied_command_keys=ARRAY[]::text[]
 AND (p).scope=jsonb_build_object('targetKinds',jsonb_build_array('principal'),
 'targetIds',jsonb_build_array((p).principal_id::text),'operationalAnchorId',p_anchor::text)
 AND (p).confirmation_policy='{"forceAllCommits":false}'::jsonb
 AND (p).purpose='Owner-approved private ChatGPT extension: '||p_group
 AND (p).ends_at IS NULL AND (p).created_by_user_id IS NOT NULL
 AND (p).basis->>'establishedBy'='principal_self_api'
 AND (p).basis->>'userId'=(p).created_by_user_id::text,false);
$body$;
REVOKE ALL ON FUNCTION atlas.operational_extension_shape_v1(atlas.delegated_agent_authorizations,uuid,text) FROM PUBLIC,anon,authenticated,service_role;

-- Independent extension peers are excluded only from legacy NEGATIVE peer
-- filters. This predicate never establishes positive SK101 authority.
CREATE FUNCTION atlas.operational_extension_peer_v1(p_authorization uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY INVOKER SET search_path='pg_catalog'
AS $body$
 SELECT EXISTS(
 SELECT 1 FROM atlas.delegated_agent_authorizations e
 JOIN atlas.delegated_agent_authorizations a ON a.id::text=e.scope->>'operationalAnchorId'
  AND a.carrier_id=e.carrier_id AND a.principal_id=e.principal_id
  AND a.created_by_user_id=e.created_by_user_id
 JOIN atlas.principals p ON p.id=e.principal_id AND p.user_id=e.created_by_user_id
 JOIN atlas.delegated_agent_carriers c ON c.id=e.carrier_id
 WHERE e.id=p_authorization AND atlas.operational_connection_anchor_shape_v1(a)
 AND c.stable_key='chatgpt_atlas_private' AND c.provider_key='openai' AND c.carrier_kind='ai_agent'
 AND c.metadata->>'ownerPrincipalId'=p.id::text
 AND c.metadata->>'pluginId'='plugin_asdk_app_sites_4c5c75d7fb808191a0f80e42ba2ce6e1'
 AND (atlas.operational_extension_shape_v1(e,a.id,'household_members')
 OR atlas.operational_extension_shape_v1(e,a.id,'private_courses')));
$body$;
REVOKE ALL ON FUNCTION atlas.operational_extension_peer_v1(uuid) FROM PUBLIC,anon,authenticated,service_role;

DO $peer_patch$
DECLARE old_def text;old_body text;old_meta jsonb;after_meta jsonb;oid_value oid;
 old_fragment text:='AND (atlas.operational_discovery_peer_shape_v1(a) OR atlas.operational_connection_anchor_shape_v1(a))';
 new_fragment text:='AND (atlas.operational_discovery_peer_shape_v1(a) OR atlas.operational_connection_anchor_shape_v1(a) OR atlas.operational_extension_peer_v1(a.id))';
BEGIN
 oid_value:=to_regprocedure('atlas.operational_discovery_peer_v1(uuid)');
 SELECT pg_get_functiondef(p.oid),p.prosrc,to_jsonb(p)-'prosrc' INTO old_def,old_body,old_meta FROM pg_proc p WHERE p.oid=oid_value;
 IF (length(old_body)-length(replace(old_body,old_fragment,'')))/length(old_fragment) IS DISTINCT FROM 1 THEN
 RAISE EXCEPTION 'Nonunique extension peer patch'; END IF;
 EXECUTE replace(old_def,old_fragment,new_fragment);
 SELECT to_jsonb(p)-'prosrc' INTO after_meta FROM pg_proc p WHERE p.oid=oid_value;
 IF old_meta IS DISTINCT FROM after_meta OR (SELECT prosrc FROM pg_proc WHERE oid=oid_value) IS DISTINCT FROM replace(old_body,old_fragment,new_fragment) THEN
 RAISE EXCEPTION 'Extension peer ACL or source drift'; END IF;
END
$peer_patch$;

INSERT INTO atlas.agent_command_definitions
(command_key,command_version,label,scope_kind,execution_class,confirmation_requirement,operation_class_key,capability_key,capability_version,handler_key,status,input_contract,target_contract,metadata)
SELECT v.command,1,v.label,'personal',v.class,'none',NULL,NULL,NULL,v.command||'.v1','active',
 jsonb_build_object('contractVersion','atlas_delegated_command_transport_v1','action',v.action,'additionalProperties',false),
 jsonb_build_object('kind','principal','required',jsonb_build_array()),
 jsonb_build_object('serviceFunction',v.rpc,'authority','standing_private_owner_extension_v1','receipt',v.receipt)
FROM (VALUES
 ('personal.household.members.read','Read my Household members','read','read','shared_atlas_household_members_read_service_v1','atlas_household_members_read_v1'),
 ('personal.household.member.upsert','Maintain my Household member records','commit','upsert','shared_atlas_household_member_upsert_service_v1','atlas_household_member_upsert_v1'),
 ('teaching.private.course.catalog','Discover my private Courses','read','read','shared_atlas_private_course_catalog_service_v1','shared_teaching_course_catalog_v1'),
 ('teaching.private.course.create','Create my private Course','commit','create','shared_atlas_private_course_create_service_v1','shared_course_create_self_v1')
) v(command,label,class,action,rpc,receipt);

CREATE FUNCTION atlas.operational_extension_current_v1(p_extension uuid,p_anchor uuid,p_group text)
RETURNS boolean LANGUAGE sql STABLE SECURITY INVOKER SET search_path='pg_catalog'
AS $body$
 SELECT EXISTS(SELECT 1 FROM atlas.delegated_agent_authorizations e
 JOIN atlas.delegated_agent_authorizations a ON a.id=p_anchor AND a.carrier_id=e.carrier_id AND a.principal_id=e.principal_id
 AND a.created_by_user_id=e.created_by_user_id
 WHERE e.id=p_extension AND atlas.operational_connection_anchor_current_v1(a.id)
 AND atlas.operational_extension_shape_v1(e,a.id,p_group)
 AND e.authorization_state='active' AND e.begins_at<=now()
 AND NOT EXISTS(SELECT 1 FROM atlas.delegated_agent_authorizations x
 WHERE x.id<>e.id AND x.carrier_id=e.carrier_id AND x.principal_id=e.principal_id
 AND x.authorization_state='active' AND (x.ends_at IS NULL OR x.ends_at>now())
 AND x.allowed_command_keys&&atlas.operational_extension_commands_v1(p_group))
 AND NOT EXISTS(SELECT 1 FROM unnest(atlas.operational_extension_commands_v1(p_group)) k(command)
 LEFT JOIN atlas.agent_command_definitions d ON d.command_key=k.command AND d.command_version=1
 WHERE d.command_key IS NULL OR d.status IS DISTINCT FROM 'active' OR d.scope_kind IS DISTINCT FROM 'personal'
 OR d.execution_class IS DISTINCT FROM CASE WHEN k.command IN ('personal.household.members.read','teaching.private.course.catalog') THEN 'read' ELSE 'commit' END
 OR d.confirmation_requirement IS DISTINCT FROM 'none' OR d.target_contract->>'kind' IS DISTINCT FROM 'principal'
 OR (atlas.evaluate_delegated_agent_command_target_authority_v1(e.id,k.command,1,jsonb_build_object('kind','principal','id',e.principal_id::text))->>'allowed') IS DISTINCT FROM 'true'
 OR (atlas.evaluate_delegated_agent_command_target_authority_v1(e.id,k.command,1,jsonb_build_object('kind','principal','id',e.principal_id::text))->>'confirmationRequired') IS DISTINCT FROM 'false'));
$body$;
REVOKE ALL ON FUNCTION atlas.operational_extension_current_v1(uuid,uuid,text) FROM PUBLIC,anon,authenticated,service_role;

-- Signed UI selects a fixed group, never a command list, identity or carrier.
CREATE FUNCTION public.shared_atlas_operational_extension_enroll_self_v1(p_group text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='pg_catalog'
AS $body$
DECLARE u uuid:=atlas.require_private_carrier_signed_user_v1();
 p atlas.principals%ROWTYPE;c atlas.delegated_agent_carriers%ROWTYPE;a atlas.delegated_agent_authorizations%ROWTYPE;
 keys text[]:=atlas.operational_extension_commands_v1(p_group);ids uuid[];eid uuid;replayed boolean;
BEGIN
 IF keys IS NULL THEN RAISE EXCEPTION 'Unknown extension group' USING ERRCODE='22023'; END IF;
 SELECT * INTO STRICT p FROM atlas.principals WHERE user_id=u AND status='active';
 SELECT * INTO STRICT c FROM atlas.delegated_agent_carriers WHERE stable_key='chatgpt_atlas_private' AND provider_key='openai'
 AND carrier_kind='ai_agent' AND status='active' AND metadata->>'ownerPrincipalId'=p.id::text
 AND metadata->>'pluginId'='plugin_asdk_app_sites_4c5c75d7fb808191a0f80e42ba2ce6e1' FOR UPDATE;
 SELECT * INTO STRICT a FROM atlas.delegated_agent_authorizations x WHERE x.principal_id=p.id AND x.carrier_id=c.id
 AND atlas.operational_connection_anchor_current_v1(x.id) FOR SHARE;
 SELECT array_agg(x.id ORDER BY x.id) INTO ids FROM atlas.delegated_agent_authorizations x WHERE x.carrier_id=c.id AND x.principal_id=p.id
 AND x.authorization_state='active' AND (x.ends_at IS NULL OR x.ends_at>now()) AND x.allowed_command_keys&&keys;
 IF coalesce(cardinality(ids),0)>1 THEN RAISE EXCEPTION 'Ambiguous extension' USING ERRCODE='40001'; END IF;
 replayed:=coalesce(cardinality(ids),0)=1;
 IF replayed THEN eid:=ids[1];
 ELSE
 eid:=atlas.establish_delegated_agent_authorization_self_api_v1(c.id,NULL,NULL,'commit',keys,ARRAY[]::text[],
 jsonb_build_object('targetKinds',jsonb_build_array('principal'),'targetIds',jsonb_build_array(p.id::text),'operationalAnchorId',a.id::text),
 '{"forceAllCommits":false}'::jsonb,'Owner-approved private ChatGPT extension: '||p_group,NULL);
 END IF;
 IF NOT atlas.operational_extension_current_v1(eid,a.id,p_group) THEN RAISE EXCEPTION 'Extension unavailable' USING ERRCODE='42501'; END IF;
 RETURN jsonb_build_object('contractVersion','atlas_operational_extension_enrollment_v1','group',p_group,'authorizationId',eid,'anchorId',a.id,'replayed',replayed);
EXCEPTION WHEN no_data_found OR too_many_rows THEN
 RAISE EXCEPTION 'Unique active owner connection required' USING ERRCODE='42501';
END
$body$;
REVOKE ALL ON FUNCTION public.shared_atlas_operational_extension_enroll_self_v1(text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.shared_atlas_operational_extension_enroll_self_v1(text) TO authenticated;

CREATE FUNCTION public.shared_atlas_operational_extension_revoke_self_v1(p_authorization uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='pg_catalog'
AS $body$
DECLARE u uuid:=atlas.require_private_carrier_signed_user_v1();
BEGIN
 IF NOT EXISTS(SELECT 1 FROM atlas.delegated_agent_authorizations e
 JOIN atlas.principals p ON p.id=e.principal_id AND p.user_id=u
 WHERE e.id=p_authorization AND e.created_by_user_id=u AND atlas.operational_extension_peer_v1(e.id))
 THEN RAISE EXCEPTION 'Exact owner extension required' USING ERRCODE='42501'; END IF;
 RETURN atlas.revoke_delegated_agent_authorization_self_api_v1(p_authorization,'Owner revoked operational extension');
END
$body$;
REVOKE ALL ON FUNCTION public.shared_atlas_operational_extension_revoke_self_v1(uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.shared_atlas_operational_extension_revoke_self_v1(uuid) TO authenticated;

-- Admission uses the existing exact anchor, credential lock and rate counter.
-- Hold the extension row through the actual operation to serialize revocation.
CREATE FUNCTION atlas.operational_extension_actor_service_v1(p_token_hash text,p_group text,p_command text)
RETURNS TABLE(user_id uuid,principal_id uuid,person_id uuid,extension_id uuid)
LANGUAGE plpgsql SECURITY INVOKER SET search_path='pg_catalog'
AS $body$
DECLARE actor record;a atlas.delegated_agent_authorizations%ROWTYPE;e atlas.delegated_agent_authorizations%ROWTYPE;
 keys text[]:=atlas.operational_extension_commands_v1(p_group);person uuid;
BEGIN
 IF keys IS NULL OR NOT coalesce(p_command=ANY(keys),false) THEN RAISE EXCEPTION 'Unknown extension command' USING ERRCODE='42501'; END IF;
 SELECT * INTO STRICT actor FROM atlas.operational_connection_actor_service_v1(p_token_hash,'operational.context.discover');
 SELECT * INTO STRICT a FROM atlas.delegated_agent_authorizations x WHERE x.id=actor.authorization_id;
 SELECT * INTO STRICT e FROM atlas.delegated_agent_authorizations x WHERE x.carrier_id=a.carrier_id AND x.principal_id=a.principal_id
 AND x.authorization_state='active' AND (x.ends_at IS NULL OR x.ends_at>now()) AND x.allowed_command_keys&&keys FOR SHARE;
 IF NOT atlas.operational_extension_current_v1(e.id,a.id,p_group) THEN RAISE EXCEPTION 'Extension authority unavailable' USING ERRCODE='42501'; END IF;
 SELECT p.person_id INTO STRICT person FROM atlas.principals p WHERE p.id=actor.principal_id AND p.user_id=actor.user_id AND p.status='active';
 IF (SELECT count(*) FROM atlas.principals p WHERE p.user_id=actor.user_id AND p.status='active')<>1
 OR NOT EXISTS(SELECT 1 FROM auth.users u WHERE u.id=actor.user_id AND u.deleted_at IS NULL AND (u.banned_until IS NULL OR u.banned_until<=now()))
 OR NOT EXISTS(SELECT 1 FROM personal.atlases pa WHERE pa.person_entity_id=person AND pa.atlas_state='active' AND pa.native)
 THEN RAISE EXCEPTION 'Current native Person unavailable' USING ERRCODE='42501'; END IF;
 user_id:=actor.user_id;principal_id:=actor.principal_id;person_id:=person;extension_id:=e.id;
 RETURN NEXT;
EXCEPTION WHEN no_data_found OR too_many_rows THEN
 RAISE EXCEPTION 'Unique extension authority unavailable' USING ERRCODE='42501';
END
$body$;
REVOKE ALL ON FUNCTION atlas.operational_extension_actor_service_v1(text,text,text) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION public.shared_atlas_household_members_read_service_v1(p_token_hash text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='pg_catalog'
AS $body$
DECLARE actor record;
BEGIN
 SELECT * INTO STRICT actor FROM atlas.operational_extension_actor_service_v1(p_token_hash,'household_members','personal.household.members.read');
 RETURN atlas.personal_household_members_operation_core_v1(actor.user_id)||jsonb_build_object('contractVersion','atlas_household_members_read_v1');
END
$body$;
REVOKE ALL ON FUNCTION public.shared_atlas_household_members_read_service_v1(text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.shared_atlas_household_members_read_service_v1(text) TO service_role;

-- No identity links, account creation, active-state changes or arbitrary
-- JSON fields. A create retry cannot silently amend an existing member.
CREATE FUNCTION public.shared_atlas_household_member_upsert_service_v1(p_token_hash text,p_member_id uuid,p_request_id uuid,p_display_name text,p_relationship text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='pg_catalog'
AS $body$
DECLARE actor record;h uuid;m atlas.household_members%ROWTYPE;request_key text;input jsonb;
 name text:=btrim(coalesce(p_display_name,''));rel text:=nullif(btrim(p_relationship),'');
BEGIN
 IF (p_member_id IS NULL)=(p_request_id IS NULL) OR length(name) NOT BETWEEN 1 AND 150 OR length(coalesce(rel,''))>150
 THEN RAISE EXCEPTION 'Exact member edit or stable create request required' USING ERRCODE='22023'; END IF;
 SELECT * INTO STRICT actor FROM atlas.operational_extension_actor_service_v1(p_token_hash,'household_members','personal.household.member.upsert');
 -- Stabilize active principal selection and the current Household row.
 PERFORM 1 FROM atlas.principals p WHERE p.id=actor.principal_id AND p.user_id=actor.user_id AND p.status='active' FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Current Principal unavailable' USING ERRCODE='42501'; END IF;
 h:=atlas.current_household_for_actor_operation_core_v1(actor.user_id);
 IF h IS NULL THEN RAISE EXCEPTION 'Active Household required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM atlas.households x WHERE x.id=h AND x.principal_id=actor.principal_id AND x.status='active' FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Current Household unavailable' USING ERRCODE='42501'; END IF;
 IF h IS DISTINCT FROM atlas.current_household_for_actor_operation_core_v1(actor.user_id) THEN
  RAISE EXCEPTION 'Household selection changed' USING ERRCODE='40001'; END IF;
 input:=jsonb_build_object('displayName',name,'relationship',rel);
 IF p_member_id IS NOT NULL THEN
  SELECT * INTO m FROM atlas.household_members WHERE id=p_member_id AND household_id=h AND active FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Active Household member unavailable' USING ERRCODE='42501'; END IF;
  input:=input||jsonb_build_object('memberId',p_member_id);
 ELSE
  request_key:='connector:'||p_request_id::text;
  SELECT * INTO m FROM atlas.household_members WHERE household_id=h AND metadata->>'source'='personal_atlas_household'
  AND metadata->>'personalAtlasRequestKey'=request_key FOR UPDATE;
  IF FOUND THEN
   IF m.display_name IS DISTINCT FROM name OR m.relationship IS DISTINCT FROM rel OR NOT m.active OR m.user_id IS NOT NULL OR m.household_role='principal' THEN
    RAISE EXCEPTION 'Member request conflicts with current record' USING ERRCODE='23505';
   END IF;
   RETURN jsonb_build_object('ok',true,'contractVersion','atlas_household_member_upsert_v1','member',jsonb_build_object('id',m.id,'displayName',m.display_name,'relationship',m.relationship,'self',false,'active',m.active));
  END IF;
  IF EXISTS(SELECT 1 FROM atlas.household_members x WHERE x.household_id=h AND x.active AND lower(btrim(x.display_name))=lower(name)) THEN
   RAISE EXCEPTION 'Existing Household member requires exact edit' USING ERRCODE='23505'; END IF;
  input:=input||jsonb_build_object('requestKey',request_key);
 END IF;
 -- The shared core must use the same exact Household or fail without writing.
 RETURN atlas.personal_household_upsert_member_operation_core_v1(actor.user_id,input,h)||jsonb_build_object('contractVersion','atlas_household_member_upsert_v1');
END
$body$;
REVOKE ALL ON FUNCTION public.shared_atlas_household_member_upsert_service_v1(text,uuid,uuid,text,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.shared_atlas_household_member_upsert_service_v1(text,uuid,uuid,text,text) TO service_role;

CREATE FUNCTION public.shared_atlas_private_course_catalog_service_v1(p_token_hash text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='pg_catalog'
AS $body$
DECLARE actor record;
BEGIN
 SELECT * INTO STRICT actor FROM atlas.operational_extension_actor_service_v1(p_token_hash,'private_courses','teaching.private.course.catalog');
 RETURN atlas.private_course_catalog_operation_core_v1(actor.person_id);
END
$body$;
REVOKE ALL ON FUNCTION public.shared_atlas_private_course_catalog_service_v1(text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.shared_atlas_private_course_catalog_service_v1(text) TO service_role;

CREATE FUNCTION public.shared_atlas_private_course_create_service_v1(p_token_hash text,p_request_id uuid,p_title text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='pg_catalog'
AS $body$
DECLARE actor record;
BEGIN
 SELECT * INTO STRICT actor FROM atlas.operational_extension_actor_service_v1(p_token_hash,'private_courses','teaching.private.course.create');
 RETURN atlas.private_course_create_operation_core_v1(actor.user_id,actor.person_id,p_request_id,p_title);
END
$body$;
REVOKE ALL ON FUNCTION public.shared_atlas_private_course_create_service_v1(text,uuid,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.shared_atlas_private_course_create_service_v1(text,uuid,text) TO service_role;
-- Signed settings source: no credentials, no caller-selected identity, no
-- optimistic browser receipt treated as authority.
CREATE FUNCTION public.shared_atlas_operational_extensions_status_self_v1()
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='pg_catalog'
AS $body$
DECLARE u uuid:=atlas.require_private_carrier_signed_user_v1();
 p atlas.principals%ROWTYPE;c atlas.delegated_agent_carriers%ROWTYPE;
 aid uuid;anchors uuid[];ids uuid[];e atlas.delegated_agent_authorizations%ROWTYPE;
 group_key text;groups jsonb:='[]'::jsonb;state text;eid uuid;
BEGIN
 SELECT * INTO STRICT p FROM atlas.principals WHERE user_id=u AND status='active';
 SELECT * INTO STRICT c FROM atlas.delegated_agent_carriers WHERE stable_key='chatgpt_atlas_private'
 AND provider_key='openai' AND carrier_kind='ai_agent' AND status='active'
 AND metadata->>'ownerPrincipalId'=p.id::text
 AND metadata->>'pluginId'='plugin_asdk_app_sites_4c5c75d7fb808191a0f80e42ba2ce6e1';
 SELECT array_agg(a.id) INTO anchors FROM atlas.delegated_agent_authorizations a
 WHERE a.principal_id=p.id AND a.carrier_id=c.id AND atlas.operational_connection_anchor_current_v1(a.id);
 IF cardinality(anchors)=1 THEN aid:=anchors[1]; END IF;
 FOREACH group_key IN ARRAY ARRAY['household_members','private_courses'] LOOP
  eid:=NULL;
  SELECT array_agg(x.id) INTO ids FROM atlas.delegated_agent_authorizations x
  WHERE x.principal_id=p.id AND x.carrier_id=c.id AND x.authorization_state='active'
   AND (x.ends_at IS NULL OR x.ends_at>now()) AND x.allowed_command_keys&&atlas.operational_extension_commands_v1(group_key);
  IF coalesce(cardinality(ids),0)=0 THEN state:='not_authorized';
  ELSIF cardinality(ids)<>1 THEN state:='unavailable';
  ELSE
   SELECT * INTO e FROM atlas.delegated_agent_authorizations x WHERE x.id=ids[1];
   IF atlas.operational_extension_peer_v1(e.id) AND e.created_by_user_id=u THEN
    eid:=e.id;
    state:=CASE WHEN aid IS NOT NULL AND atlas.operational_extension_current_v1(e.id,aid,group_key) THEN 'authorized' ELSE 'unavailable' END;
   ELSE state:='unavailable'; END IF;
  END IF;
  groups:=groups||jsonb_build_array(jsonb_build_object('group',group_key,'state',state,'authorizationId',eid));
 END LOOP;
 RETURN jsonb_build_object('contractVersion','atlas_operational_extensions_status_v1','anchorId',aid,'groups',groups);
EXCEPTION WHEN no_data_found OR too_many_rows THEN
 RAISE EXCEPTION 'Unique active owner connection required' USING ERRCODE='42501';
END
$body$;
REVOKE ALL ON FUNCTION public.shared_atlas_operational_extensions_status_self_v1() FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.shared_atlas_operational_extensions_status_self_v1() TO authenticated;

COMMIT;
