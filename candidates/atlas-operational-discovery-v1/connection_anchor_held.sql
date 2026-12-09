-- HELD: independent connection anchor, not a Ledger or Course grant.
-- Disposable clone only, after coexistence_held.sql.
-- No command registrations, active authorizations or credentials are inserted
-- by installation. The signed and service boundaries below are candidate APIs.
BEGIN;
DO $check$
DECLARE x record;
BEGIN
 FOR x IN SELECT * FROM (VALUES
 ('atlas.require_private_carrier_signed_user_v1()','f769aee8ffba8c4f873d381a0c9e7692'),
 ('atlas.establish_delegated_agent_authorization_self_api_v1(uuid,uuid,uuid,text,text[],text[],jsonb,jsonb,text,timestamp with time zone)','5bf19dbd009201b9d85730497ed82b8e'),
 ('atlas.issue_delegated_agent_credential_service_v1(uuid,text,timestamp with time zone,jsonb)','93423932bf2cc12dc822e133142fb480'),
 ('atlas.revoke_delegated_agent_authorization_self_api_v1(uuid,text)','524d0108e0804f53bf43700d0c0f60e1'),
 ('atlas.evaluate_delegated_agent_command_target_authority_v1(uuid,text,integer,jsonb)','0bc4ede3797cffdefb0e433c54a016a7')
 ) AS v(signature,expected) LOOP
 IF (SELECT md5(prosrc) FROM pg_proc WHERE oid=to_regprocedure(x.signature))
    IS DISTINCT FROM x.expected THEN RAISE EXCEPTION 'Anchor source drift: %',x.signature; END IF;
 END LOOP;
END
$check$;

CREATE FUNCTION atlas.operational_connection_anchor_current_v1(p_id uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY INVOKER SET search_path='pg_catalog'
AS $body$
 SELECT EXISTS (
 SELECT 1 FROM atlas.delegated_agent_authorizations a
 JOIN atlas.delegated_agent_carriers c ON c.id=a.carrier_id AND c.status='active'
 JOIN atlas.principals p ON p.id=a.principal_id AND p.status='active'
 WHERE a.id=p_id AND atlas.operational_connection_anchor_shape_v1(a)
 AND a.created_by_user_id=p.user_id
 AND c.stable_key='chatgpt_atlas_private' AND c.provider_key='openai' AND c.carrier_kind='ai_agent'
 AND c.metadata->>'pluginId'='plugin_asdk_app_sites_4c5c75d7fb808191a0f80e42ba2ce6e1'
 AND c.metadata->>'ownerPrincipalId'=p.id::text
 AND a.authorization_state='active' AND a.begins_at<=now()
 AND EXISTS(SELECT 1 FROM reality.auth_person_bindings b
 JOIN reality.entities e ON e.id=b.person_entity_id AND e.entity_kind='person' AND e.identity_state='canonical'
 WHERE b.auth_user_id=p.user_id AND b.person_entity_id=p.person_id
 AND b.binding_state='active' AND b.retired_at IS NULL)
 AND 1=(SELECT count(*) FROM reality.auth_person_bindings b WHERE b.auth_user_id=p.user_id
 AND b.binding_state='active' AND b.retired_at IS NULL)
 AND NOT EXISTS(SELECT 1 FROM atlas.delegated_agent_authorizations x
 WHERE x.id<>a.id AND x.carrier_id=a.carrier_id AND x.principal_id=a.principal_id
 AND x.authorization_state='active' AND x.begins_at<=now()
 AND (x.ends_at IS NULL OR x.ends_at>now()) AND 'operational.context.discover'=ANY(x.allowed_command_keys))
 AND EXISTS(SELECT 1 FROM atlas.agent_command_definitions d WHERE d.command_key='operational.context.discover'
 AND d.command_version=1 AND d.status='active' AND d.scope_kind='personal'
 AND d.execution_class='read' AND d.confirmation_requirement='none' AND d.target_contract->>'kind'='principal')
 AND (atlas.evaluate_delegated_agent_command_target_authority_v1(a.id,'operational.context.discover',1,
 jsonb_build_object('kind','principal','id',p.id::text))->>'allowed')='true'
 AND (atlas.evaluate_delegated_agent_command_target_authority_v1(a.id,'operational.context.discover',1,
 jsonb_build_object('kind','principal','id',p.id::text))->>'confirmationRequired')='false'
 );
$body$;
REVOKE ALL ON FUNCTION atlas.operational_connection_anchor_current_v1(uuid) FROM PUBLIC,anon,authenticated,service_role;

-- Signed owner selects the existing registered carrier, not a caller-supplied
-- identity or credential. Enrollment is serialized on that carrier.
CREATE FUNCTION public.shared_atlas_operational_connection_enroll_self_v1()
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='pg_catalog'
AS $body$
DECLARE u uuid:=atlas.require_private_carrier_signed_user_v1();
 p atlas.principals%ROWTYPE; c atlas.delegated_agent_carriers%ROWTYPE; ids uuid[]; aid uuid; replayed boolean;
BEGIN
 SELECT * INTO p FROM atlas.principals WHERE user_id=u AND status='active';
 IF NOT FOUND THEN RAISE EXCEPTION 'Active signed Principal required' USING ERRCODE='42501'; END IF;
 SELECT * INTO c FROM atlas.delegated_agent_carriers WHERE stable_key='chatgpt_atlas_private'
 AND provider_key='openai' AND carrier_kind='ai_agent' AND status='active'
 AND metadata->>'pluginId'='plugin_asdk_app_sites_4c5c75d7fb808191a0f80e42ba2ce6e1'
 AND metadata->>'ownerPrincipalId'=p.id::text FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Current owner carrier required' USING ERRCODE='42501'; END IF;
 SELECT array_agg(a.id ORDER BY a.id) INTO ids FROM atlas.delegated_agent_authorizations a
 WHERE a.carrier_id=c.id AND a.principal_id=p.id AND a.authorization_state='active'
 AND (a.ends_at IS NULL OR a.ends_at>clock_timestamp())
 AND 'operational.context.discover'=ANY(a.allowed_command_keys);
 IF coalesce(cardinality(ids),0)>1 THEN RAISE EXCEPTION 'Ambiguous anchor' USING ERRCODE='40001'; END IF;
 replayed:=coalesce(cardinality(ids),0)=1;
 IF replayed THEN aid:=ids[1];
 ELSE
  aid:=atlas.establish_delegated_agent_authorization_self_api_v1(c.id,NULL,NULL,'read',
   ARRAY['operational.context.discover'],ARRAY[]::text[],
   jsonb_build_object('targetKinds',jsonb_build_array('principal'),'targetIds',jsonb_build_array(p.id::text)),
   '{"forceAllCommits":false}'::jsonb,'Owner-approved private ChatGPT operational connection',NULL);
 END IF;
 IF NOT atlas.operational_connection_anchor_current_v1(aid) THEN
   RAISE EXCEPTION 'Connection authorization unavailable' USING ERRCODE='42501'; END IF;
 RETURN jsonb_build_object('contractVersion','atlas_operational_connection_enrollment_v1',
  'authorizationId',aid,'replayed',replayed);
END
$body$;
REVOKE ALL ON FUNCTION public.shared_atlas_operational_connection_enroll_self_v1() FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.shared_atlas_operational_connection_enroll_self_v1() TO authenticated;

-- Independent, exact signed-anchor credential. Never rebind or reuse the
-- existing Course bearer. The approved server delivery path remains separate.
CREATE FUNCTION public.shared_atlas_operational_connection_issue_service_v1(p_authorization uuid,p_token_hash text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='pg_catalog'
AS $body$
DECLARE a atlas.delegated_agent_authorizations%ROWTYPE; c atlas.delegated_agent_credentials%ROWTYPE; cid uuid;
BEGIN
 IF p_token_hash IS NULL OR p_token_hash !~ '^[0-9a-f]{64}$' THEN
  RAISE EXCEPTION 'Canonical hash required' USING ERRCODE='22023'; END IF;
 SELECT * INTO a FROM atlas.delegated_agent_authorizations WHERE id=p_authorization FOR UPDATE;
 IF NOT FOUND OR NOT atlas.operational_connection_anchor_current_v1(a.id) THEN
  RAISE EXCEPTION 'Current independent signed anchor required' USING ERRCODE='42501'; END IF;
 SELECT * INTO c FROM atlas.delegated_agent_credentials WHERE token_hash=p_token_hash;
 IF FOUND THEN
  IF c.authorization_id<>a.id OR c.credential_state<>'active' OR c.begins_at>clock_timestamp()
   OR c.expires_at IS NOT NULL OR c.metadata->>'operationalConnectionCredentialV1' IS DISTINCT FROM 'true' THEN
    RAISE EXCEPTION 'Credential identity mismatch' USING ERRCODE='42501'; END IF;
  RETURN jsonb_build_object('authorizationId',a.id,'credentialId',c.id,'replayed',true);
 END IF;
 IF EXISTS(SELECT 1 FROM atlas.delegated_agent_credentials WHERE authorization_id=a.id
  AND credential_state='active' AND (expires_at IS NULL OR expires_at>clock_timestamp())) THEN
   RAISE EXCEPTION 'Existing anchor credential requires governed revocation' USING ERRCODE='40001'; END IF;
 cid:=atlas.issue_delegated_agent_credential_service_v1(a.id,p_token_hash,NULL,'{"operationalConnectionCredentialV1":true}');
 RETURN jsonb_build_object('authorizationId',a.id,'credentialId',cid,'replayed',false);
END
$body$;
REVOKE ALL ON FUNCTION public.shared_atlas_operational_connection_issue_service_v1(uuid,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.shared_atlas_operational_connection_issue_service_v1(uuid,text) TO service_role;

-- Minimal operational context. No Course or Ledger disclosure. Resolve actor
-- from the credential source, not the request. Same transaction admission and
-- rate limit; authorization-before-credential lock order matches revocation.
CREATE FUNCTION public.shared_atlas_operational_connection_context_service_v1(p_token_hash text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='pg_catalog'
AS $body$
DECLARE a atlas.delegated_agent_authorizations%ROWTYPE; c atlas.delegated_agent_credentials%ROWTYPE;
 aid uuid; window_id bigint; used int:=0; previous jsonb;
BEGIN
 IF p_token_hash IS NULL OR p_token_hash !~ '^[0-9a-f]{64}$' THEN RETURN NULL; END IF;
 SELECT authorization_id INTO aid FROM atlas.delegated_agent_credentials WHERE token_hash=p_token_hash;
 SELECT * INTO a FROM atlas.delegated_agent_authorizations WHERE id=aid FOR SHARE;
 IF NOT FOUND OR NOT atlas.operational_connection_anchor_current_v1(a.id) THEN RETURN NULL; END IF;
 SELECT * INTO c FROM atlas.delegated_agent_credentials WHERE token_hash=p_token_hash AND authorization_id=a.id FOR UPDATE;
 IF NOT FOUND OR c.credential_state<>'active' OR c.begins_at>clock_timestamp() OR c.expires_at IS NOT NULL
 OR c.metadata->>'operationalConnectionCredentialV1' IS DISTINCT FROM 'true'
 OR NOT atlas.operational_connection_anchor_current_v1(a.id) THEN RETURN NULL; END IF;
 window_id:=floor(extract(epoch FROM clock_timestamp())/60)::bigint;
 previous:=c.metadata->'operationalConnectionAdmissionV1';
 IF previous IS NOT NULL THEN
  IF jsonb_typeof(previous)<>'object' OR coalesce(previous->>'window','') !~ '^[0-9]{1,18}$'
   OR coalesce(previous->>'count','') !~ '^[0-9]{1,2}$' THEN RETURN NULL; END IF;
  IF (previous->>'window')::bigint>window_id THEN RETURN NULL; END IF;
  IF (previous->>'window')::bigint=window_id THEN used:=(previous->>'count')::int; END IF;
 END IF;
 IF used>=12 THEN RETURN NULL; END IF;
 UPDATE atlas.delegated_agent_credentials SET metadata=jsonb_set(metadata,'{operationalConnectionAdmissionV1}',
 jsonb_build_object('window',window_id,'count',used+1),true),last_used_at=clock_timestamp() WHERE id=c.id;
 RETURN jsonb_build_object('contractVersion','atlas_operational_connection_context_v1',
 'state','ready','principalId',a.principal_id,'carrierId',a.carrier_id);
END
$body$;
REVOKE ALL ON FUNCTION public.shared_atlas_operational_connection_context_service_v1(text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.shared_atlas_operational_connection_context_service_v1(text) TO service_role;

-- Signed exact revoke, independently of current carrier readiness. Generic
-- writer revokes only this anchor and the credential bound to it.
CREATE FUNCTION public.shared_atlas_operational_connection_revoke_self_v1(p_authorization uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='pg_catalog'
AS $body$
DECLARE u uuid:=atlas.require_private_carrier_signed_user_v1();
BEGIN
 IF NOT EXISTS(SELECT 1 FROM atlas.delegated_agent_authorizations a
 JOIN atlas.principals p ON p.id=a.principal_id
 WHERE a.id=p_authorization AND p.user_id=u AND a.created_by_user_id=u
 AND atlas.operational_connection_anchor_shape_v1(a)
 AND atlas.operational_discovery_peer_v1(a.id)) THEN
  RAISE EXCEPTION 'Exact owner anchor required' USING ERRCODE='42501'; END IF;
 RETURN atlas.revoke_delegated_agent_authorization_self_api_v1(p_authorization,'Owner revoked operational connection');
END
$body$;
REVOKE ALL ON FUNCTION public.shared_atlas_operational_connection_revoke_self_v1(uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.shared_atlas_operational_connection_revoke_self_v1(uuid) TO authenticated;
COMMIT;
