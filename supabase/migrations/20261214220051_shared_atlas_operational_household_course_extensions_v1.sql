-- HELD RELEASE COMPOSITION; not authorized for production until all gates pass.
-- Exact inputs: candidate.sql Git blob 8ae4b3a42973d5c9db0aafce27abb24dc803da42; extension_held.sql Git blob efcf3bbdd3b6b877aca43ea767aed368c8eabb85.
-- One outer transaction is mandatory for the release wrapper and ledger receipt.
BEGIN;
-- HELD SOURCE ONLY: no production installation or new delegation authority.
DO $preflight$
DECLARE r record;
BEGIN
 FOR r IN SELECT * FROM (VALUES
 ('atlas.principal_current_household_id_v1()','026d9d6e71c660cc09ffb4cc150a5e4c'),
 ('atlas.personal_household_members_self_api_v1()','d5ba209d87f504e6e97590fef77d1026'),
 ('atlas.personal_household_upsert_member_self_api_v1(jsonb)','e69116e8d17e4eddba8cfc20a22f833f'),
 ('public.shared_teaching_course_catalog_self_api_v1()','6ac3844a4494dad39f52b3c924e8a5c0'),
 ('public.shared_teaching_course_create_self_api_v1(uuid,text)','09decc245c68026b93b148829980849e'),
 ('atlas.current_person_for_private_course_v1()','2193c178e3628c5fad3f8c617b23a8a5'),
 ('titus.require_authoring_access_v1()','4d785a4cfeafe5c8109ad68c29eb9fd1'),
 ('titus.authoring_grant_current_active_v1(uuid)','19ce9db5fa234c3d249209049428932e')
 ) AS v(signature,expected) LOOP
  IF (SELECT md5(prosrc) FROM pg_proc WHERE oid=to_regprocedure(r.signature)) IS DISTINCT FROM r.expected THEN
   RAISE EXCEPTION 'Native operation source drift: %',r.signature;
  END IF;
 END LOOP;
END;
$preflight$;
CREATE TEMP TABLE operation_core_original_metadata ON COMMIT DROP AS
 SELECT oid,to_jsonb(p)-'prosrc' AS metadata FROM pg_proc p WHERE oid IN (to_regprocedure('atlas.principal_current_household_id_v1()'),to_regprocedure('atlas.personal_household_members_self_api_v1()'),to_regprocedure('atlas.personal_household_upsert_member_self_api_v1(jsonb)'),to_regprocedure('public.shared_teaching_course_catalog_self_api_v1()'),to_regprocedure('public.shared_teaching_course_create_self_api_v1(uuid,text)'));
CREATE FUNCTION atlas.current_household_for_actor_operation_core_v1(p_actor_user_id uuid) RETURNS uuid
LANGUAGE sql STABLE SECURITY INVOKER SET search_path='pg_catalog'
AS $core$
  select h.id
  from atlas.households h
  join atlas.principals p on p.id = h.principal_id
  where p.user_id = p_actor_user_id
    and p.status = 'active'
    and h.status = 'active'
  order by
    case when p.active_household_id = h.id then 0 else 1 end,
    h.created_at,
    h.id
  limit 1;
$core$;
REVOKE ALL ON FUNCTION atlas.current_household_for_actor_operation_core_v1(uuid) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION atlas.personal_household_members_operation_core_v1(p_actor_user_id uuid) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path='pg_catalog'
AS $core$
declare
  v_user_id uuid;
  v_household_id uuid;
  v_household atlas.households%rowtype;
  v_members jsonb := '[]'::jsonb;
begin
  v_user_id := p_actor_user_id;
  if v_user_id is null then
    raise exception 'Sign in required.' using errcode='42501';
  end if;

  v_household_id := atlas.current_household_for_actor_operation_core_v1(p_actor_user_id);
  if v_household_id is null then
    return jsonb_build_object('ok',true,'hasPrincipal',false,'household',null,'members','[]'::jsonb);
  end if;

  select * into v_household from atlas.households where id=v_household_id;

  select coalesce(jsonb_agg(jsonb_build_object(
    'id',m.id,
    'displayName',m.display_name,
    'relationship',m.relationship,
    'self',coalesce((m.user_id=v_user_id or m.household_role='principal'),false),
    'active',m.active
  ) order by case when (m.user_id=v_user_id or m.household_role='principal') then 0 else 1 end,m.created_at,m.id),'[]'::jsonb)
    into v_members
    from atlas.household_members m
    where m.household_id=v_household_id and m.active=true;

  return jsonb_build_object(
    'ok',true,
    'hasPrincipal',true,
    'household',jsonb_build_object('id',v_household.id,'name',v_household.name,'timezone',v_household.timezone),
    'members',v_members
  );
end;
$core$;
REVOKE ALL ON FUNCTION atlas.personal_household_members_operation_core_v1(uuid) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION atlas.personal_household_upsert_member_operation_core_v1(p_actor_user_id uuid, p_input jsonb, p_expected_household uuid DEFAULT NULL) RETURNS jsonb
LANGUAGE plpgsql SECURITY INVOKER SET search_path='pg_catalog'
AS $core$
declare
  v_user_id uuid;
  v_household_id uuid;
  v_member_id uuid;
  v_request_key text;
  v_name text;
  v_relationship text;
  v_active boolean := true;
  v_member atlas.household_members%rowtype;
begin
  v_user_id := p_actor_user_id;
  if v_user_id is null then
    raise exception 'Sign in required.' using errcode='42501';
  end if;

  v_household_id := atlas.current_household_for_actor_operation_core_v1(p_actor_user_id);
  if v_household_id is null then
    raise exception 'Active Principal household required.' using errcode='42501';
  end if;

  if p_expected_household is not null and v_household_id is distinct from p_expected_household then
    raise exception 'Household selection changed' using errcode='40001';
  end if;

  v_name := nullif(trim(p_input->>'displayName'),'');
  v_relationship := nullif(trim(p_input->>'relationship'),'');
  v_request_key := nullif(trim(p_input->>'requestKey'),'');
  if nullif(trim(p_input->>'memberId'),'') is not null then
    v_member_id := (p_input->>'memberId')::uuid;
  end if;
  if p_input ? 'active' then
    v_active := (p_input->>'active')::boolean;
  end if;

  if v_name is null then
    raise exception 'Name required.' using errcode='22023';
  end if;

  if v_member_id is not null then
    select * into v_member
      from atlas.household_members
      where id=v_member_id and household_id=v_household_id
      for update;

    if v_member.id is null then
      raise exception 'Household member not found.' using errcode='22023';
    end if;
    if v_member.user_id is not null or v_member.household_role='principal' then
      raise exception 'The Principal household member is not editable here.' using errcode='42501';
    end if;

    update atlas.household_members
      set display_name=v_name,
          relationship=case when p_input ? 'relationship' then v_relationship else relationship end,
          active=v_active,
          metadata=metadata || jsonb_build_object('source','personal_atlas_household'),
          updated_at=now()
      where id=v_member.id
      returning * into v_member;
  else
    if v_request_key is null then
      raise exception 'requestKey required for a new household member.' using errcode='22023';
    end if;

    select * into v_member
      from atlas.household_members
      where household_id=v_household_id
        and metadata->>'source'='personal_atlas_household'
        and metadata->>'personalAtlasRequestKey'=v_request_key
      limit 1
      for update;

    if v_member.id is null then
      insert into atlas.household_members(
        household_id,user_id,display_name,relationship,household_role,active,metadata
      ) values(
        v_household_id,null,v_name,v_relationship,'member',v_active,
        jsonb_build_object(
          'source','personal_atlas_household',
          'personalAtlasRequestKey',v_request_key
        )
      )
      returning * into v_member;
    else
      update atlas.household_members
        set display_name=v_name,
            relationship=case when p_input ? 'relationship' then v_relationship else relationship end,
            active=v_active,
            updated_at=now()
        where id=v_member.id
        returning * into v_member;
    end if;
  end if;

  return jsonb_build_object('ok',true,'member',jsonb_build_object(
    'id',v_member.id,
    'displayName',v_member.display_name,
    'relationship',v_member.relationship,
    'self',false,
    'active',v_member.active
  ));
end;
$core$;
REVOKE ALL ON FUNCTION atlas.personal_household_upsert_member_operation_core_v1(uuid,jsonb,uuid) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION atlas.private_course_catalog_operation_core_v1(p_actor_person_id uuid) RETURNS jsonb
LANGUAGE plpgsql SECURITY INVOKER SET search_path='pg_catalog'
AS $core$
DECLARE v_person uuid;v_courses jsonb;
BEGIN
 v_person:=p_actor_person_id;
 IF v_person IS NULL THEN RAISE EXCEPTION 'Verified Person required' USING ERRCODE='42501'; END IF;
 SELECT coalesce(jsonb_agg(jsonb_build_object(
  'courseId',c.id,'title',c.name,
  'state',CASE WHEN c.status='active' THEN 'draft' ELSE 'retired' END,
  'createdAt',c.created_at)
  ORDER BY c.created_at,c.id),'[]'::jsonb) INTO v_courses
 FROM atlas.teaching_courses c WHERE c.created_by_person_entity_id=v_person;
 RETURN jsonb_build_object(
  'contractVersion','shared_teaching_course_catalog_v1','courses',v_courses);
END
$core$;
REVOKE ALL ON FUNCTION atlas.private_course_catalog_operation_core_v1(uuid) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION atlas.private_course_create_operation_core_v1(p_actor_user_id uuid, p_actor_person_id uuid, p_request_id uuid, p_title text) RETURNS jsonb
LANGUAGE plpgsql SECURITY INVOKER SET search_path='pg_catalog'
AS $core$
DECLARE
 v_person uuid;v_auth uuid;v_title text;v_found atlas.teaching_courses%ROWTYPE;v_id uuid;
BEGIN
 v_person:=p_actor_person_id;
 v_auth:=p_actor_user_id;
 IF v_auth IS NULL OR v_person IS NULL OR NOT titus.authoring_grant_current_active_v1(v_person) THEN
  RAISE EXCEPTION 'current Titus authoring access required' USING ERRCODE='42501';
 END IF;
 IF (SELECT count(*) FROM reality.auth_person_bindings b WHERE b.auth_user_id=v_auth AND b.binding_state='active' AND b.retired_at IS NULL)<>1 OR NOT EXISTS(SELECT 1 FROM reality.auth_person_bindings b JOIN reality.entities e ON e.id=b.person_entity_id AND e.entity_kind='person' AND e.identity_state='canonical' WHERE b.auth_user_id=v_auth AND b.person_entity_id=v_person AND b.binding_state='active' AND b.retired_at IS NULL) THEN
  RAISE EXCEPTION 'unique current canonical Person required' USING ERRCODE='42501';
 END IF;
 IF p_request_id IS NULL THEN
  RAISE EXCEPTION 'idempotent request ID required' USING ERRCODE='22023';
 END IF;
 v_title:=btrim(coalesce(p_title,''));
 IF length(v_title) NOT BETWEEN 1 AND 150 THEN
  RAISE EXCEPTION 'valid Course title required' USING ERRCODE='22023';
 END IF;
 -- Serialize source acts by this canonical Person without a Course/Ledger
 -- lock; source permission is not derived from the private Titus workspace.
 PERFORM 1 FROM reality.entities e WHERE e.id=v_person FOR UPDATE;
 IF NOT FOUND THEN
  RAISE EXCEPTION 'current Person unavailable' USING ERRCODE='42501';
 END IF;
 SELECT * INTO v_found FROM atlas.teaching_courses
 WHERE created_by_person_entity_id=v_person AND create_request_id=p_request_id FOR UPDATE;
 IF v_found.id IS NOT NULL THEN
  IF coalesce((SELECT r.previous_title FROM atlas.teaching_object_title_revisions r
    WHERE r.course_id=v_found.id AND r.object_kind='course'
      AND r.object_id=v_found.id AND r.revision_number=1),v_found.name)
    IS DISTINCT FROM v_title THEN
   RAISE EXCEPTION 'Course retry changed founding title' USING ERRCODE='23505';
  END IF;
  RETURN jsonb_build_object('contractVersion','shared_course_create_self_v1',
   'courseId',v_found.id,'alreadyExists',true);
 END IF;
 v_id:=gen_random_uuid();
 INSERT INTO atlas.teaching_courses(
  id,course_key,name,status,created_by_person_entity_id,
  created_by_auth_user_id,create_request_id)
 VALUES (v_id,v_id::text,v_title,'active',v_person,v_auth,p_request_id);
 RETURN jsonb_build_object('contractVersion','shared_course_create_self_v1',
  'courseId',v_id,'alreadyExists',false);
END
$core$;
REVOKE ALL ON FUNCTION atlas.private_course_create_operation_core_v1(uuid,uuid,uuid,text) FROM PUBLIC,anon,authenticated,service_role;
CREATE OR REPLACE FUNCTION atlas.principal_current_household_id_v1()
 RETURNS uuid
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'atlas', 'auth'
AS $function$
 SELECT atlas.current_household_for_actor_operation_core_v1(auth.uid());
$function$;

CREATE OR REPLACE FUNCTION atlas.personal_household_members_self_api_v1()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'atlas', 'auth'
AS $function$
BEGIN
 RETURN atlas.personal_household_members_operation_core_v1(auth.uid());
END;
$function$;

CREATE OR REPLACE FUNCTION atlas.personal_household_upsert_member_self_api_v1(p_input jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'atlas', 'auth'
AS $function$
BEGIN
 RETURN atlas.personal_household_upsert_member_operation_core_v1(auth.uid(),p_input);
END;
$function$;

CREATE OR REPLACE FUNCTION public.shared_teaching_course_catalog_self_api_v1()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
BEGIN
 RETURN atlas.private_course_catalog_operation_core_v1(atlas.current_person_for_private_course_v1());
END;
$function$;

CREATE OR REPLACE FUNCTION public.shared_teaching_course_create_self_api_v1(p_request_id uuid, p_title text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
BEGIN
 RETURN atlas.private_course_create_operation_core_v1(auth.uid(),titus.require_authoring_access_v1(),p_request_id,p_title);
END;
$function$;

DO $postflight$
BEGIN
 IF EXISTS(SELECT 1 FROM operation_core_original_metadata old LEFT JOIN pg_proc p ON p.oid=old.oid WHERE old.metadata IS DISTINCT FROM to_jsonb(p)-'prosrc') THEN
  RAISE EXCEPTION 'Native wrapper metadata or ACL drift';
 END IF;
END;
$postflight$;

-- HELD SOURCE ONLY. Apply after candidate.sql to a disposable clone.
-- This extension uses the existing anchor credential; no credential is issued
-- or rebound, and no authorization is established by installation.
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
