-- HELD SOURCE ONLY. Install only on an independently authorized disposable clone.
-- Not a migration, grant enrollment, or carrier endpoint. This candidate adds
-- the fixed private-owner connection anchor and bounded personal Task adapters.
BEGIN;
DO $preflight$
DECLARE x record; actual text;
BEGIN
  FOR x IN SELECT * FROM (VALUES
    ('atlas.principal_has_ledger_authority_v1(uuid,uuid)','3ecd620566151f9fe0ffca6e3f64f1f4'),
    ('atlas.capability_root_authority_context_self_v1(uuid)','7f1b64ecd0ba3c2c55622f1b52b4c42f'),
    ('atlas.teaching_courses_admin_self_api_v1(uuid)','5c859b494aafe165f1cd568d2a4f5900'),
    ('atlas.evaluate_delegated_agent_command_authority_v1(uuid,text,integer)','e82f08ed5d1584bd58ef18cd43376c8f'),
    ('atlas.evaluate_delegated_agent_command_target_authority_v1(uuid,text,integer,jsonb)','0bc4ede3797cffdefb0e433c54a016a7'),
    ('atlas.sk101_compatible_management_peer_v1(uuid,uuid)','455d9ee30d79e4b5bbbed2b6a730f2f9')
  ) AS p(signature,expected) LOOP
    SELECT md5(prosrc) INTO actual FROM pg_catalog.pg_proc
      WHERE oid=pg_catalog.to_regprocedure(x.signature);
    IF actual IS DISTINCT FROM x.expected THEN
      RAISE EXCEPTION 'Operational discovery source drift: %',x.signature;
    END IF;
  END LOOP;
  IF pg_catalog.to_regprocedure('atlas.operational_discovery_ledger_scope_v1(uuid,uuid,uuid,text,uuid,integer)') IS NOT NULL THEN
    RAISE EXCEPTION 'Operational discovery candidate already exists';
  END IF;
END
$preflight$;

-- Internal projection only. The carrier/principal coordinates must come from
-- independently authenticated admission, never from an MCP caller. No role
-- receives execution privileges here. It consumes an exact independently
-- signed grant and does not establish or extend one.
CREATE FUNCTION atlas.operational_discovery_ledger_scope_v1(
  p_carrier uuid, p_principal uuid, p_authorization uuid, p_command text,
  p_after_course uuid, p_limit integer
) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path TO 'pg_catalog'
AS $function$
DECLARE
  g atlas.delegated_agent_authorizations%ROWTYPE;
  l atlas.ledgers%ROWTYPE;
  evaluation jsonb;
  org_name text;
  items jsonb;
  more boolean;
  next_cursor uuid;
BEGIN
  IF p_carrier IS NULL OR p_principal IS NULL OR p_authorization IS NULL
     OR NOT coalesce(p_command IN ('operational.ledger.discover','teaching.institution.course.discover'),false)
     OR p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 100
     OR (p_command='operational.ledger.discover' AND p_after_course IS NOT NULL) THEN
    RETURN NULL;
  END IF;
  SELECT a.* INTO g
    FROM atlas.delegated_agent_authorizations a
    JOIN atlas.delegated_agent_carriers c ON c.id=a.carrier_id
    JOIN atlas.principals pr ON pr.id=a.principal_id
    WHERE a.id=p_authorization AND a.carrier_id=p_carrier AND a.principal_id=p_principal
      AND c.status='active' AND c.carrier_kind='ai_agent'
      AND pr.status='active' AND pr.person_id IS NOT NULL
      AND a.created_by_user_id=pr.user_id
      AND a.basis->>'establishedBy'='principal_self_api'
      AND a.basis->>'userId'=pr.user_id::text
      AND a.authorization_state='active' AND a.begins_at<=now()
      AND (a.ends_at IS NULL OR now()<a.ends_at)
      AND a.ledger_id IS NOT NULL AND a.delegating_seat_id IS NULL
      AND a.max_execution_class='read'
      AND c.stable_key='chatgpt_atlas_private' AND c.provider_key='openai'
      AND c.metadata->>'ownerPrincipalId'=pr.id::text
      AND a.confirmation_policy='{"forceAllCommits":false}'::jsonb
      AND a.purpose='Owner-approved private ChatGPT operational discovery '||p_command
      AND a.allowed_command_keys=ARRAY[p_command]
      AND a.denied_command_keys=ARRAY[]::text[]
      AND a.scope=jsonb_build_object('targetKinds',jsonb_build_array('ledger'),
                                    'targetIds',jsonb_build_array(a.ledger_id::text))
      AND EXISTS (
        SELECT 1 FROM reality.auth_person_bindings b
        JOIN reality.entities e ON e.id=b.person_entity_id
        WHERE b.auth_user_id=pr.user_id AND b.binding_state='active' AND b.retired_at IS NULL
          AND b.person_entity_id=pr.person_id AND e.entity_kind='person' AND e.identity_state='canonical'
      )
      AND 1=(SELECT count(*) FROM reality.auth_person_bindings b
        WHERE b.auth_user_id=pr.user_id AND b.binding_state='active' AND b.retired_at IS NULL);
  IF NOT FOUND THEN RETURN NULL; END IF;

  -- Refuse ambiguous current grants for the same command and Ledger.
  IF EXISTS (
    SELECT 1 FROM atlas.delegated_agent_authorizations a
    WHERE a.id<>g.id AND a.carrier_id=g.carrier_id AND a.principal_id=g.principal_id
      AND a.ledger_id=g.ledger_id AND a.authorization_state='active'
      AND a.begins_at<=now() AND (a.ends_at IS NULL OR now()<a.ends_at)
      AND p_command=ANY(a.allowed_command_keys)
  ) THEN RETURN NULL; END IF;

  -- The proposed commands are NOT registered by this candidate. Until an
  -- independently admitted exact active definition exists, this denies.
  IF NOT EXISTS (
    SELECT 1 FROM atlas.agent_command_definitions d
    WHERE d.command_key=p_command AND d.command_version=1 AND d.status='active'
      AND d.scope_kind='ledger' AND d.execution_class='read'
      AND d.confirmation_requirement='none' AND d.target_contract->>'kind'='ledger'
  ) THEN RETURN NULL; END IF;
  evaluation:=atlas.evaluate_delegated_agent_command_target_authority_v1(
    g.id,p_command,1,jsonb_build_object('kind','ledger','id',g.ledger_id::text));
  IF evaluation->>'allowed' IS DISTINCT FROM 'true'
     OR evaluation->>'confirmationRequired' IS DISTINCT FROM 'false'
     OR NOT atlas.principal_has_ledger_authority_v1(g.principal_id,g.ledger_id) THEN
    RETURN NULL;
  END IF;
  SELECT * INTO l FROM atlas.ledgers WHERE id=g.ledger_id AND status='active';
  IF NOT FOUND THEN RETURN NULL; END IF;
  IF l.organization_id IS NOT NULL THEN
    SELECT name INTO org_name FROM atlas.organizations WHERE id=l.organization_id AND status='active';
    IF NOT FOUND THEN RETURN NULL; END IF;
  END IF;

  IF p_command='operational.ledger.discover' THEN
    RETURN jsonb_build_object('contractVersion','atlas_operational_ledger_discovery_v1',
      'ledgerId',l.id,'ledgerName',l.name,'ledgerKind',l.ledger_kind,
      'organizationId',l.organization_id,'organizationName',org_name);
  END IF;

  -- A Ledger discovery grant is not a Course discovery grant. A Course
  -- discovery grant exposes only active Ledger-owned Course headers. No
  -- personal Course, Unit, edition body, enrollment or private learner work.
  WITH page AS (
    SELECT t.id,t.name,t.course_key FROM atlas.teaching_courses t
    WHERE t.ledger_id=l.id AND t.status='active'
      AND (p_after_course IS NULL OR t.id>p_after_course)
    ORDER BY t.id LIMIT p_limit+1
  ), numbered AS (
    SELECT *,row_number() OVER (ORDER BY id) AS rn FROM page
  )
  SELECT coalesce(jsonb_agg(jsonb_build_object('courseId',id,'title',name,'courseKey',course_key)
                           ORDER BY id) FILTER (WHERE rn<=p_limit),'[]'::jsonb),
         count(*)>p_limit,
         (array_agg(id ORDER BY id DESC) FILTER (WHERE rn<=p_limit))[1]
    INTO items,more,next_cursor FROM numbered;
  RETURN jsonb_build_object('contractVersion','atlas_operational_course_discovery_v1',
    'ledgerId',l.id,'items',items,'nextCursor',CASE WHEN more THEN next_cursor ELSE NULL END);
END
$function$;
REVOKE ALL ON FUNCTION atlas.operational_discovery_ledger_scope_v1(uuid,uuid,uuid,text,uuid,integer)
  FROM PUBLIC, anon, authenticated, service_role;
COMMIT;
-- HELD SOURCE. Disposable clone only, after ledger_scope_held.sql.
-- A compatibility classification is NOT current authority or admission.
-- No grant, command registration, credential, new public RPC or data writes.
BEGIN;
DO $preflight$
DECLARE x record;
BEGIN
 FOR x IN SELECT * FROM (VALUES
 ('atlas.private_atlas_carrier_grant_current_v1(uuid)','d1f3538b902c31a0d9edcefc30b1865a'),
 ('atlas.private_atlas_carrier_standing_grant_current_v1(uuid)','9a28c3fac44abcee492a51736d2f48dd'),
 ('atlas.private_atlas_carrier_working_grant_current_v1(uuid)','7ea9e619e341fcd94f33273301d921c5'),
 ('atlas.sk101_management_admissible_v1(uuid,text)','84d1f572f7318bd0a86196af04b4a040'),
 ('public.shared_private_atlas_carrier_enroll_self_api_v1(uuid,timestamp with time zone)','8c1261207d027342d93abae0ac460c26'),
 ('public.shared_private_atlas_carrier_enroll_standing_self_api_v1(uuid)','7383881a6c0babad7733b55ab02df62b'),
 ('public.shared_private_atlas_carrier_enroll_working_self_api_v1(uuid,timestamp with time zone)','744a898953383737fd72bdbd3d17bd03'),
 ('atlas.sk101_compatible_management_peer_v1(uuid,uuid)','455d9ee30d79e4b5bbbed2b6a730f2f9'),
 ('atlas.sk101_lock_standing_management_v1(text,uuid,text,boolean)','94d8eca260223d09b89fe1e7d5189b11'),
 ('atlas.sk101_standing_carrier_anchor_current_v1(uuid)','ae8b84b5b4f564d126be7f5641a83a29')
 ) AS v(signature,expected) LOOP
  IF (SELECT md5(prosrc) FROM pg_catalog.pg_proc WHERE oid=pg_catalog.to_regprocedure(x.signature))
     IS DISTINCT FROM x.expected THEN
    RAISE EXCEPTION 'Carrier coexistence source drift: %',x.signature;
  END IF;
 END LOOP;
 IF pg_catalog.to_regprocedure('atlas.operational_discovery_peer_shape_v1(atlas.delegated_agent_authorizations)') IS NOT NULL
 OR pg_catalog.to_regprocedure('atlas.operational_discovery_peer_v1(uuid)') IS NOT NULL
 OR pg_catalog.to_regprocedure('atlas.operational_connection_anchor_shape_v1(atlas.delegated_agent_authorizations)') IS NOT NULL THEN
   RAISE EXCEPTION 'Coexistence helper already present';
 END IF;
END
$preflight$;

-- Only the exact two new read-only command shapes are disjoint. An expired,
-- revoked, or root-lapsed discovery grant cannot exercise discovery; it must
-- not, solely by loss of that independent scope, disable legacy Course work.
CREATE FUNCTION atlas.operational_discovery_peer_shape_v1(p atlas.delegated_agent_authorizations)
RETURNS boolean LANGUAGE sql IMMUTABLE SECURITY INVOKER SET search_path TO 'pg_catalog'
AS $shape$
 SELECT coalesce(
   (p).ledger_id IS NOT NULL AND (p).delegating_seat_id IS NULL
   AND (p).max_execution_class='read'
   AND cardinality((p).allowed_command_keys)=1
   AND ((p).allowed_command_keys)[1] IN ('operational.ledger.discover','teaching.institution.course.discover')
   AND (p).denied_command_keys=ARRAY[]::text[]
   AND (p).scope=jsonb_build_object('targetKinds',jsonb_build_array('ledger'),
                         'targetIds',jsonb_build_array((p).ledger_id::text))
   AND (p).confirmation_policy='{"forceAllCommits":false}'::jsonb
   AND (p).purpose='Owner-approved private ChatGPT operational discovery '||((p).allowed_command_keys)[1]
   AND (p).created_by_user_id IS NOT NULL
   AND (p).basis->>'establishedBy'='principal_self_api'
   AND (p).basis->>'userId'=(p).created_by_user_id::text,
 false);
$shape$;
REVOKE ALL ON FUNCTION atlas.operational_discovery_peer_shape_v1(atlas.delegated_agent_authorizations)
 FROM PUBLIC, anon, authenticated, service_role;

-- An independently signed connection anchor is another disjoint read-only
-- peer, not a Course authorization or a resource permission.
CREATE FUNCTION atlas.operational_connection_anchor_shape_v1(p atlas.delegated_agent_authorizations)
RETURNS boolean LANGUAGE sql IMMUTABLE SECURITY INVOKER SET search_path TO 'pg_catalog'
AS $anchor_shape$
 SELECT coalesce(
   (p).ledger_id IS NULL AND (p).delegating_seat_id IS NULL
   AND (p).principal_id IS NOT NULL
   AND (p).max_execution_class='commit'
   AND (p).allowed_command_keys=ARRAY['operational.context.discover','personal.task.search','personal.task.read','personal.task.create','personal.task.update','personal.task.set_completion','personal.task.remove']
   AND (p).denied_command_keys=ARRAY[]::text[]
   AND (p).scope=jsonb_build_object('targetKinds',jsonb_build_array('principal'),
                         'targetIds',jsonb_build_array((p).principal_id::text))
   AND (p).confirmation_policy='{"forceAllCommits":false}'::jsonb
   AND (p).purpose='Owner-approved private ChatGPT operational connection'
   AND (p).ends_at IS NULL
   AND (p).created_by_user_id IS NOT NULL
   AND (p).basis->>'establishedBy'='principal_self_api'
   AND (p).basis->>'userId'=(p).created_by_user_id::text,
 false);
$anchor_shape$;
REVOKE ALL ON FUNCTION atlas.operational_connection_anchor_shape_v1(atlas.delegated_agent_authorizations)
 FROM PUBLIC, anon, authenticated, service_role;

CREATE FUNCTION atlas.operational_discovery_peer_v1(p_authorization uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY INVOKER SET search_path TO 'pg_catalog'
AS $peer$
 SELECT EXISTS(
   SELECT 1 FROM atlas.delegated_agent_authorizations a
   JOIN atlas.principals pr ON pr.id=a.principal_id
   JOIN atlas.delegated_agent_carriers c ON c.id=a.carrier_id
   WHERE a.id=p_authorization
     AND a.created_by_user_id=pr.user_id
     AND c.stable_key='chatgpt_atlas_private'
     AND c.provider_key='openai' AND c.carrier_kind='ai_agent'
     AND c.metadata->>'ownerPrincipalId'=pr.id::text
     AND c.metadata->>'pluginId'='plugin_asdk_app_sites_4c5c75d7fb808191a0f80e42ba2ce6e1'
     AND (atlas.operational_discovery_peer_shape_v1(a) OR atlas.operational_connection_anchor_shape_v1(a))
 );
$peer$;
REVOKE ALL ON FUNCTION atlas.operational_discovery_peer_v1(uuid)
 FROM PUBLIC, anon, authenticated, service_role;

-- Change only *negative peer filters*; never substitute the new classifier
-- for a positive SK101 management grant or credential test. Exact source
-- preimage, one-match cardinality, exact postimage and metadata/ACL parity.
DO $patch$
DECLARE x record; oid_value oid; old_def text; old_body text; expected_body text;
        before_meta jsonb; after_meta jsonb; count_matches integer;
BEGIN
 FOR x IN SELECT * FROM (VALUES
 ('atlas.private_atlas_carrier_grant_current_v1(uuid)',
  'AND x.principal_id=a.principal_id AND x.authorization_state=''active'' AND (x.ends_at IS NULL OR x.ends_at>clock_timestamp()))',
  'AND x.principal_id=a.principal_id AND x.authorization_state=''active'' AND (x.ends_at IS NULL OR x.ends_at>clock_timestamp()) AND NOT atlas.operational_discovery_peer_v1(x.id))'),
 ('atlas.private_atlas_carrier_standing_grant_current_v1(uuid)',
  'AND NOT atlas.sk101_compatible_management_peer_v1(x.id,tc.id))',
  'AND NOT atlas.sk101_compatible_management_peer_v1(x.id,tc.id) AND NOT atlas.operational_discovery_peer_v1(x.id))'),
 ('atlas.private_atlas_carrier_working_grant_current_v1(uuid)',
  'AND NOT atlas.sk101_compatible_management_peer_v1(x.id,tc.id))',
  'AND NOT atlas.sk101_compatible_management_peer_v1(x.id,tc.id) AND NOT atlas.operational_discovery_peer_v1(x.id))'),
 ('atlas.sk101_management_admissible_v1(uuid,text)',
  'AND NOT atlas.sk101_compatible_management_peer_v1(x.id,''2763f907-fdce-47d2-8308-3cd42c2d2e35'')',
  'AND NOT atlas.sk101_compatible_management_peer_v1(x.id,''2763f907-fdce-47d2-8308-3cd42c2d2e35'') AND NOT atlas.operational_discovery_peer_v1(x.id)'),
 ('public.shared_private_atlas_carrier_enroll_self_api_v1(uuid,timestamp with time zone)',
  'AND authorization_state=''active'' AND (ends_at IS NULL OR ends_at>clock_timestamp());',
  'AND authorization_state=''active'' AND (ends_at IS NULL OR ends_at>clock_timestamp()) AND NOT atlas.operational_discovery_peer_v1(id);'),
 ('public.shared_private_atlas_carrier_enroll_standing_self_api_v1(uuid)',
  'AND NOT atlas.sk101_compatible_management_peer_v1(id,p_course_id);',
  'AND NOT atlas.sk101_compatible_management_peer_v1(id,p_course_id) AND NOT atlas.operational_discovery_peer_v1(id);'),
 ('public.shared_private_atlas_carrier_enroll_working_self_api_v1(uuid,timestamp with time zone)',
  'AND NOT atlas.sk101_compatible_management_peer_v1(id,p_course_id);',
  'AND NOT atlas.sk101_compatible_management_peer_v1(id,p_course_id) AND NOT atlas.operational_discovery_peer_v1(id);')
 ) AS v(signature,old_fragment,new_fragment) LOOP
  oid_value:=pg_catalog.to_regprocedure(x.signature);
  SELECT p.prosrc,pg_catalog.pg_get_functiondef(p.oid),
    to_jsonb(p)-'prosrc' INTO old_body,old_def,before_meta
    FROM pg_catalog.pg_proc p WHERE p.oid=oid_value;
  count_matches:=(length(old_body)-length(replace(old_body,x.old_fragment,'')))/length(x.old_fragment);
  IF count_matches IS DISTINCT FROM 1 THEN RAISE EXCEPTION 'Nonunique patch: %',x.signature; END IF;
  expected_body:=replace(old_body,x.old_fragment,x.new_fragment);
  EXECUTE replace(old_def,x.old_fragment,x.new_fragment);
  SELECT to_jsonb(p)-'prosrc' INTO after_meta FROM pg_catalog.pg_proc p WHERE p.oid=oid_value;
  IF before_meta IS DISTINCT FROM after_meta OR
     (SELECT prosrc FROM pg_catalog.pg_proc WHERE oid=oid_value) IS DISTINCT FROM expected_body THEN
    RAISE EXCEPTION 'Unexpected source or ACL/metadata change: %',x.signature;
  END IF;
 END LOOP;
END
$patch$;
COMMIT;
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

CREATE FUNCTION atlas.operational_connection_commands_current_v1(p_authorization uuid,p_principal uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY INVOKER SET search_path='pg_catalog'
AS $commands$
 WITH required(command_key,execution_class) AS (VALUES
  ('operational.context.discover','read'),
  ('personal.task.search','read'),
  ('personal.task.read','read'),
  ('personal.task.create','commit'),
  ('personal.task.update','commit'),
  ('personal.task.set_completion','commit'),
  ('personal.task.remove','commit')
 )
 SELECT NOT EXISTS(
   SELECT 1 FROM required r LEFT JOIN atlas.agent_command_definitions d
    ON d.command_key=r.command_key AND d.command_version=1
   WHERE d.command_key IS NULL OR d.status<>'active' OR d.scope_kind<>'personal'
    OR d.execution_class<>r.execution_class OR d.confirmation_requirement<>'none'
    OR d.target_contract->>'kind'<>'principal'
 ) AND NOT EXISTS(
   SELECT 1 FROM required r
   WHERE coalesce((atlas.evaluate_delegated_agent_command_target_authority_v1(
    p_authorization,r.command_key,1,jsonb_build_object('kind','principal','id',p_principal::text)
   )->>'allowed')::boolean,false) IS NOT TRUE
   OR coalesce((atlas.evaluate_delegated_agent_command_target_authority_v1(
    p_authorization,r.command_key,1,jsonb_build_object('kind','principal','id',p_principal::text)
   )->>'confirmationRequired')::boolean,true) IS NOT FALSE
 );
$commands$;
REVOKE ALL ON FUNCTION atlas.operational_connection_commands_current_v1(uuid,uuid)
 FROM PUBLIC,anon,authenticated,service_role;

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
 AND atlas.operational_connection_commands_current_v1(a.id,p.id)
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
  aid:=atlas.establish_delegated_agent_authorization_self_api_v1(c.id,NULL,NULL,'commit',
   ARRAY['operational.context.discover','personal.task.search','personal.task.read','personal.task.create','personal.task.update','personal.task.set_completion','personal.task.remove'],ARRAY[]::text[],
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
 IF used>=60 THEN RETURN NULL; END IF;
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
 AND atlas.operational_connection_anchor_shape_v1(a)) THEN
  RAISE EXCEPTION 'Exact owner anchor required' USING ERRCODE='42501'; END IF;
 RETURN atlas.revoke_delegated_agent_authorization_self_api_v1(p_authorization,'Owner revoked operational connection');
END
$body$;
REVOKE ALL ON FUNCTION public.shared_atlas_operational_connection_revoke_self_v1(uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.shared_atlas_operational_connection_revoke_self_v1(uuid) TO authenticated;


-- One standing, revocable owner connection exposes a bounded native Task set.
-- Each command is a typed adapter onto existing Atlas owner APIs.
INSERT INTO atlas.agent_command_definitions
 (command_key,command_version,label,scope_kind,execution_class,confirmation_requirement,
  operation_class_key,capability_key,capability_version,handler_key,status,
  input_contract,target_contract,metadata)
VALUES
 ('operational.context.discover',1,'Read authenticated operational context','personal','read','none',
  NULL,NULL,NULL,'operational.context.discover.v1','active',
  jsonb_build_object('contractVersion','atlas_delegated_command_transport_v1','action','read','additionalProperties',false),
  jsonb_build_object('kind','principal','required',jsonb_build_array()),
  jsonb_build_object('serviceFunction','shared_atlas_operational_connection_context_service_v1','authority','standing_private_owner_connection_v1',
                     'receipt','atlas_operational_connection_context_v1')),
 ('personal.task.search',1,'Search my personal Tasks','personal','read','none',
  NULL,NULL,NULL,'personal.task.search.v1','active',
  jsonb_build_object('contractVersion','atlas_delegated_command_transport_v1','action','read','additionalProperties',false),
  jsonb_build_object('kind','principal','required',jsonb_build_array()),
  jsonb_build_object('serviceFunction','shared_atlas_personal_task_search_service_v1','authority','standing_private_owner_connection_v1',
                     'receipt','atlas_personal_task_search_v1')),
 ('personal.task.read',1,'Read my personal Task','personal','read','none',
  NULL,NULL,NULL,'personal.task.read.v1','active',
  jsonb_build_object('contractVersion','atlas_delegated_command_transport_v1','action','read','additionalProperties',false),
  jsonb_build_object('kind','principal','required',jsonb_build_array()),
  jsonb_build_object('serviceFunction','shared_atlas_personal_task_read_service_v1','authority','standing_private_owner_connection_v1',
                     'receipt','personal_task_text_date_read_v1')),
 ('personal.task.create',1,'Create a personal Task','personal','commit','none',
  NULL,NULL,NULL,'personal.task.create.v1','active',
  jsonb_build_object('contractVersion','atlas_delegated_command_transport_v1','action','create','additionalProperties',false),
  jsonb_build_object('kind','principal','required',jsonb_build_array()),
  jsonb_build_object('serviceFunction','shared_atlas_personal_task_create_service_v1','authority','standing_private_owner_connection_v1',
                     'receipt','atlas_task_create_v1')),
 ('personal.task.update',1,'Update or reschedule a personal Task','personal','commit','none',
  NULL,NULL,NULL,'personal.task.update.v1','active',
  jsonb_build_object('contractVersion','atlas_delegated_command_transport_v1','action','update','additionalProperties',false),
  jsonb_build_object('kind','principal','required',jsonb_build_array()),
  jsonb_build_object('serviceFunction','shared_atlas_personal_task_update_service_v1','authority','standing_private_owner_connection_v1',
                     'receipt','personal_task_text_date_amend_v1')),
 ('personal.task.set_completion',1,'Complete or reopen a personal Task','personal','commit','none',
  NULL,NULL,NULL,'personal.task.set_completion.v1','active',
  jsonb_build_object('contractVersion','atlas_delegated_command_transport_v1','action','set_completion','additionalProperties',false),
  jsonb_build_object('kind','principal','required',jsonb_build_array()),
  jsonb_build_object('serviceFunction','shared_atlas_personal_task_completion_service_v1','authority','standing_private_owner_connection_v1',
                     'receipt','atlas_task_completion_v1')),
 ('personal.task.remove',1,'Permanently remove an eligible personal Task','personal','commit','none',
  NULL,NULL,NULL,'personal.task.remove.v1','active',
  jsonb_build_object('contractVersion','atlas_delegated_command_transport_v1','action','remove','additionalProperties',false),
  jsonb_build_object('kind','principal','required',jsonb_build_array()),
  jsonb_build_object('serviceFunction','shared_atlas_personal_task_remove_service_v1','authority','standing_private_owner_connection_v1',
                     'receipt','personal_task_permanent_delete_v1'));

-- Service adapters resolve an actor from the separate revocable owner credential.
-- Shared operation cores receive that verified actor explicitly; no Auth claims
-- are synthesized and no request supplies user or Principal identifiers.
CREATE FUNCTION atlas.operational_connection_actor_service_v1(p_token_hash text,p_command text)
RETURNS TABLE(authorization_id uuid,principal_id uuid,user_id uuid)
LANGUAGE plpgsql SECURITY INVOKER SET search_path='pg_catalog'
AS $actor$
DECLARE a atlas.delegated_agent_authorizations%ROWTYPE; c atlas.delegated_agent_credentials%ROWTYPE;
 aid uuid; window_id bigint; used integer:=0; previous jsonb; decision jsonb;
BEGIN
 IF p_token_hash IS NULL OR p_token_hash !~ '^[0-9a-f]{64}$'
   OR p_command NOT IN ('operational.context.discover','personal.task.search','personal.task.read','personal.task.create','personal.task.update','personal.task.set_completion','personal.task.remove') THEN
   RAISE EXCEPTION 'Operational authority unavailable' USING ERRCODE='42501';
 END IF;
 SELECT dac.authorization_id INTO aid
  FROM atlas.delegated_agent_credentials AS dac
  WHERE dac.token_hash=p_token_hash;
 SELECT * INTO a FROM atlas.delegated_agent_authorizations WHERE id=aid FOR SHARE;
 IF NOT FOUND OR NOT atlas.operational_connection_anchor_current_v1(a.id)
   OR p_command <> ALL(a.allowed_command_keys) THEN
   RAISE EXCEPTION 'Operational authority unavailable' USING ERRCODE='42501';
 END IF;
 SELECT dac.* INTO c
  FROM atlas.delegated_agent_credentials AS dac
  WHERE dac.token_hash=p_token_hash AND dac.authorization_id=a.id FOR UPDATE;
 IF NOT FOUND OR c.credential_state<>'active' OR c.begins_at>clock_timestamp()
  OR c.expires_at IS NOT NULL
  OR c.metadata->>'operationalConnectionCredentialV1' IS DISTINCT FROM 'true'
  OR NOT atlas.operational_connection_anchor_current_v1(a.id) THEN
   RAISE EXCEPTION 'Operational credential unavailable' USING ERRCODE='42501';
 END IF;
 decision:=atlas.evaluate_delegated_agent_command_target_authority_v1(
  a.id,p_command,1,jsonb_build_object('kind','principal','id',a.principal_id::text));
 IF coalesce((decision->>'allowed')::boolean,false) IS NOT TRUE
  OR coalesce((decision->>'confirmationRequired')::boolean,true) IS NOT FALSE THEN
   RAISE EXCEPTION 'Operational command unavailable' USING ERRCODE='42501';
 END IF;
 window_id:=floor(extract(epoch FROM clock_timestamp())/60)::bigint;
 previous:=c.metadata->'operationalConnectionAdmissionV1';
 IF previous IS NOT NULL THEN
  IF jsonb_typeof(previous)<>'object' OR coalesce(previous->>'window','') !~ '^[0-9]{1,18}$'
   OR coalesce(previous->>'count','') !~ '^[0-9]{1,2}$' THEN
   RAISE EXCEPTION 'Operational admission unavailable' USING ERRCODE='42501'; END IF;
  IF (previous->>'window')::bigint>window_id THEN
   RAISE EXCEPTION 'Operational admission unavailable' USING ERRCODE='42501'; END IF;
  IF (previous->>'window')::bigint=window_id THEN used:=(previous->>'count')::integer; END IF;
 END IF;
 IF used>=60 THEN RAISE EXCEPTION 'Operational rate limit reached' USING ERRCODE='42501'; END IF;
 UPDATE atlas.delegated_agent_credentials SET
  metadata=jsonb_set(coalesce(metadata,'{}'::jsonb),'{operationalConnectionAdmissionV1}',
   jsonb_build_object('window',window_id,'count',used+1),true),
  last_used_at=clock_timestamp()
 WHERE id=c.id;
 authorization_id:=a.id;principal_id:=a.principal_id;user_id:=a.created_by_user_id;
 RETURN NEXT;
END
$actor$;
REVOKE ALL ON FUNCTION atlas.operational_connection_actor_service_v1(text,text)
 FROM PUBLIC,anon,authenticated,service_role;

-- This search is the canonical private-task read surface for the authenticated
-- owner. It uses Atlas assignment rules and returns bounded source rows only.
CREATE FUNCTION atlas.personal_task_search_operation_core_v1(p_actor_user_id uuid,p_principal_id uuid,
 p_query text DEFAULT NULL,p_status text DEFAULT NULL,p_include_archived boolean DEFAULT false,
 p_limit integer DEFAULT 50,p_offset integer DEFAULT 0
) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path='pg_catalog'
AS $search_core$
DECLARE v_principal uuid:=p_principal_id; q text:=nullif(btrim(coalesce(p_query,'')),'');
 items jsonb; has_more boolean;
BEGIN
 IF p_actor_user_id IS NULL OR p_limit NOT BETWEEN 1 AND 100 OR p_offset NOT BETWEEN 0 AND 10000
  OR p_status IS NOT NULL AND p_status NOT IN ('open','done')
  OR q IS NOT NULL AND char_length(q)>200 THEN
  RAISE EXCEPTION 'Valid bounded personal Task search required' USING ERRCODE='22023';
 END IF;
 WITH eligible AS (
  SELECT t.id,t.sentence,t.due_date,t.status,t.archived_at,t.created_at,t.completed_at,
   t.amendment_revision,
   EXISTS(SELECT 1 FROM atlas.work_items w
     WHERE w.source_object_type='personal_dated_task' AND w.source_object_id=t.id) AS linked_work,
   NOT EXISTS(SELECT 1 FROM atlas.personal_task_assignment_revisions_v1 a
     WHERE a.task_id=t.id) AS private_task
  FROM atlas.task_entries t
  WHERE atlas.personal_task_assigned_actor_v1(t.id,p_actor_user_id,v_principal)
   AND (q IS NULL OR strpos(lower(t.sentence),lower(q))>0)
   AND (p_status IS NULL OR t.status=p_status)
   AND (p_include_archived OR t.archived_at IS NULL)
  ORDER BY t.due_date ASC NULLS LAST,t.created_at DESC,t.id DESC
  LIMIT p_limit+1 OFFSET p_offset
 ), numbered AS (
  SELECT e.*,row_number() OVER(ORDER BY due_date ASC NULLS LAST,created_at DESC,id DESC) rn
  FROM eligible e
 )
 SELECT coalesce(jsonb_agg(jsonb_build_object(
   'taskId',id,'sentence',sentence,'dueDate',due_date,'status',status,
   'archived',archived_at IS NOT NULL,'createdAt',created_at,'completedAt',completed_at,
   'amendmentRevision',amendment_revision,'linkedWork',linked_work,
   'canRemove',private_task AND NOT linked_work
  ) ORDER BY due_date ASC NULLS LAST,created_at DESC,id DESC) FILTER(WHERE rn<=p_limit),'[]'::jsonb),
  coalesce(bool_or(rn>p_limit),false)
 INTO items,has_more FROM numbered;
 RETURN jsonb_build_object('contractVersion','atlas_personal_task_search_v1',
   'query',q,'status',p_status,'includeArchived',p_include_archived,'items',items,
   'limit',p_limit,'offset',p_offset,'hasMore',has_more);
END
$search_core$;
CREATE FUNCTION atlas.personal_task_search_self_api_v1(
 p_query text DEFAULT NULL,p_status text DEFAULT NULL,p_include_archived boolean DEFAULT false,
 p_limit integer DEFAULT 50,p_offset integer DEFAULT 0
) RETURNS jsonb
LANGUAGE sql STABLE SECURITY INVOKER SET search_path='pg_catalog','atlas','auth'
AS $search$
 SELECT atlas.personal_task_search_operation_core_v1(
  auth.uid(),atlas.require_active_task_principal_v1(),
  p_query,p_status,p_include_archived,p_limit,p_offset);
$search$;
REVOKE ALL ON FUNCTION atlas.personal_task_search_self_api_v1(text,text,boolean,integer,integer)
 FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION atlas.bind_private_owner_task_service_v1(p_token_hash text,p_command text)
RETURNS TABLE(authorization_id uuid,principal_id uuid,user_id uuid)
LANGUAGE plpgsql SECURITY INVOKER SET search_path='pg_catalog','atlas'
AS $bind$
DECLARE a record;
BEGIN
 SELECT * INTO a FROM atlas.operational_connection_actor_service_v1(p_token_hash,p_command);
 IF NOT FOUND THEN RAISE EXCEPTION 'Operational authority unavailable' USING ERRCODE='42501'; END IF;
 authorization_id:=a.authorization_id;principal_id:=a.principal_id;user_id:=a.user_id;
 RETURN NEXT;
END
$bind$;
REVOKE ALL ON FUNCTION atlas.bind_private_owner_task_service_v1(text,text)
 FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION public.shared_atlas_personal_task_search_service_v1(
 p_token_hash text,p_query text DEFAULT NULL,p_status text DEFAULT NULL,
 p_include_archived boolean DEFAULT false,p_limit integer DEFAULT 50,p_offset integer DEFAULT 0
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='pg_catalog'
AS $service$
DECLARE actor record;
BEGIN
 SELECT * INTO actor FROM atlas.bind_private_owner_task_service_v1(p_token_hash,'personal.task.search');
 RETURN atlas.personal_task_search_operation_core_v1(actor.user_id,actor.principal_id,p_query,p_status,p_include_archived,p_limit,p_offset);
END
$service$;
REVOKE ALL ON FUNCTION public.shared_atlas_personal_task_search_service_v1(text,text,text,boolean,integer,integer) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.shared_atlas_personal_task_search_service_v1(text,text,text,boolean,integer,integer) TO service_role;

CREATE FUNCTION public.shared_atlas_personal_task_read_service_v1(p_token_hash text,p_task_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='pg_catalog'
AS $service$
DECLARE actor record;
BEGIN
 SELECT * INTO actor FROM atlas.bind_private_owner_task_service_v1(p_token_hash,'personal.task.read');
 RETURN atlas.read_personal_task_text_date_operation_core_v1(actor.user_id,actor.principal_id,p_task_id);
END
$service$;
REVOKE ALL ON FUNCTION public.shared_atlas_personal_task_read_service_v1(text,uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.shared_atlas_personal_task_read_service_v1(text,uuid) TO service_role;

CREATE FUNCTION public.shared_atlas_personal_task_create_service_v1(
 p_token_hash text,p_sentence text,p_due_date date,p_source_action_id text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='pg_catalog'
AS $service$
DECLARE actor record; result jsonb;
BEGIN
 SELECT * INTO actor FROM atlas.bind_private_owner_task_service_v1(p_token_hash,'personal.task.create');
 result:=atlas.create_atlas_task_initial_details_operation_core_v1(actor.user_id,actor.principal_id,p_sentence,p_due_date,p_source_action_id,NULL);
 IF coalesce((result->>'ok')::boolean,false) IS NOT TRUE OR jsonb_typeof(result->'task')<>'object' THEN
  RAISE EXCEPTION 'Canonical Task receipt unavailable' USING ERRCODE='PT409';
 END IF;
 RETURN jsonb_build_object('ok',true,'contractVersion','atlas_task_create_v1','task',result->'task');
END
$service$;
REVOKE ALL ON FUNCTION public.shared_atlas_personal_task_create_service_v1(text,text,date,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.shared_atlas_personal_task_create_service_v1(text,text,date,text) TO service_role;

CREATE FUNCTION public.shared_atlas_personal_task_update_service_v1(
 p_token_hash text,p_task_id uuid,p_expected_revision bigint,
 p_change_sentence boolean,p_new_sentence text,p_change_due_date boolean,p_new_due_date date)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='pg_catalog'
AS $service$
DECLARE actor record; v_current jsonb; new_sentence text; new_due_date date;
BEGIN
 SELECT * INTO actor FROM atlas.bind_private_owner_task_service_v1(p_token_hash,'personal.task.update');
 IF NOT coalesce(p_change_sentence,false) AND NOT coalesce(p_change_due_date,false)
  OR p_change_sentence IS NULL OR p_change_due_date IS NULL
  OR p_change_sentence AND p_new_sentence IS NULL
  OR NOT p_change_sentence AND p_new_sentence IS NOT NULL
  OR NOT p_change_due_date AND p_new_due_date IS NOT NULL THEN
  RAISE EXCEPTION 'One exact Task change required' USING ERRCODE='22023';
 END IF;
 v_current:=atlas.read_personal_task_text_date_operation_core_v1(actor.user_id,actor.principal_id,p_task_id);
 IF v_current IS NULL OR coalesce((v_current->>'canEdit')::boolean,false) IS NOT TRUE THEN
  RAISE EXCEPTION 'Task is not editable in this authority' USING ERRCODE='42501';
 END IF;
 new_sentence:=CASE WHEN p_change_sentence THEN p_new_sentence ELSE v_current->>'sentence' END;
 new_due_date:=CASE WHEN p_change_due_date THEN p_new_due_date ELSE nullif(v_current->>'dueDate','')::date END;
 RETURN atlas.amend_personal_task_text_date_operation_core_v1(actor.user_id,actor.principal_id,p_task_id,p_expected_revision,new_sentence,new_due_date);
END
$service$;
REVOKE ALL ON FUNCTION public.shared_atlas_personal_task_update_service_v1(text,uuid,bigint,boolean,text,boolean,date) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.shared_atlas_personal_task_update_service_v1(text,uuid,bigint,boolean,text,boolean,date) TO service_role;

CREATE FUNCTION public.shared_atlas_personal_task_completion_service_v1(p_token_hash text,p_task_id uuid,p_done boolean)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='pg_catalog'
AS $service$
DECLARE actor record; result jsonb;
BEGIN
 SELECT * INTO actor FROM atlas.bind_private_owner_task_service_v1(p_token_hash,'personal.task.set_completion');
 result:=atlas.set_atlas_task_done_operation_core_v1(actor.user_id,actor.principal_id,p_task_id,p_done);
 IF coalesce((result->>'ok')::boolean,false) IS NOT TRUE OR jsonb_typeof(result->'task')<>'object' THEN
  RAISE EXCEPTION 'Canonical Task completion receipt unavailable' USING ERRCODE='PT409';
 END IF;
 RETURN result||jsonb_build_object('contractVersion','atlas_task_completion_v1');
END
$service$;
REVOKE ALL ON FUNCTION public.shared_atlas_personal_task_completion_service_v1(text,uuid,boolean) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.shared_atlas_personal_task_completion_service_v1(text,uuid,boolean) TO service_role;

CREATE FUNCTION public.shared_atlas_personal_task_remove_service_v1(p_token_hash text,p_task_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='pg_catalog'
AS $service$
DECLARE actor record;
BEGIN
 SELECT * INTO actor FROM atlas.bind_private_owner_task_service_v1(p_token_hash,'personal.task.remove');
 RETURN atlas.delete_unlinked_personal_task_operation_core_v1(actor.user_id,actor.principal_id,p_task_id);
END
$service$;
REVOKE ALL ON FUNCTION public.shared_atlas_personal_task_remove_service_v1(text,uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.shared_atlas_personal_task_remove_service_v1(text,uuid) TO service_role;


-- Share canonical Task operation logic between the authenticated Atlas API
-- and the delegated ChatGPT adapter. Actor coordinates are supplied only by
-- these two closed entrypoint families; core functions are not directly granted.
BEGIN;
CREATE FUNCTION atlas.amend_personal_task_text_date_operation_core_v1(p_actor_user_id uuid,p_principal_id uuid,p_task_id uuid, p_expected_revision bigint, p_new_sentence text, p_new_due_date date)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY INVOKER
 SET search_path TO 'pg_catalog'
AS $operation_core$
DECLARE
 v_principal uuid := p_principal_id;
 v_old atlas.task_entries%ROWTYPE;
 v_new atlas.task_entries%ROWTYPE;
 v_sentence text := btrim(coalesce(p_new_sentence,''));
 v_event uuid;
 v_original_day date;
BEGIN
 IF p_task_id IS NULL OR p_expected_revision IS NULL OR p_expected_revision<0
   OR char_length(v_sentence) NOT BETWEEN 1 AND 500 THEN
   RAISE EXCEPTION 'Exact task, revision and text required' USING ERRCODE='22023';
 END IF;
 -- Company Work promotion locks this same original row before linking it.
 SELECT * INTO v_old FROM atlas.task_entries t
 WHERE t.id=p_task_id AND t.owner_user_id=p_actor_user_id
   AND t.principal_id=v_principal FOR UPDATE;
 IF NOT FOUND THEN
   RAISE EXCEPTION 'Owned task unavailable' USING ERRCODE='42501';
 END IF;
 IF v_old.status<>'open' OR v_old.archived_at IS NOT NULL THEN
   RAISE EXCEPTION 'Only open unarchived tasks may be amended' USING ERRCODE='23514';
 END IF;
 IF EXISTS(SELECT 1 FROM atlas.work_items w
   WHERE w.source_object_type='personal_dated_task'
   AND w.source_object_id=v_old.id) THEN
   RAISE EXCEPTION 'Transferred task text and date remain source evidence'
     USING ERRCODE='23514';
 END IF;
 IF v_old.amendment_revision<>p_expected_revision THEN
   -- Lost-response retry: only the IMMEDIATELY prior revision, the exact
   -- desired state, and its recorded original event may replay as success.
   -- A later mutation, changed payload or different actor cannot replay.
   IF v_old.amendment_revision=p_expected_revision+1
      AND v_old.sentence IS NOT DISTINCT FROM v_sentence
      AND v_old.due_date IS NOT DISTINCT FROM p_new_due_date THEN
     SELECT e.id,e.before_due_date INTO v_event,v_original_day
     FROM atlas.personal_task_amendment_events_v1 e
     WHERE e.task_id=v_old.id
       AND e.owner_user_id=v_old.owner_user_id
       AND e.principal_id=v_old.principal_id
       AND e.before_revision=p_expected_revision
       AND e.after_revision=v_old.amendment_revision
       AND e.after_sentence IS NOT DISTINCT FROM v_sentence
       AND e.after_due_date IS NOT DISTINCT FROM p_new_due_date;
     IF v_event IS NOT NULL THEN
       RETURN jsonb_build_object(
         'ok',true,'contractVersion','personal_task_text_date_amend_v1',
         'taskId',v_old.id,'sentence',v_old.sentence,
         'oldDueDate',v_original_day,'dueDate',v_old.due_date,
         'amendmentRevision',v_old.amendment_revision,
         'changed',true,'idempotent',true,
         'amendmentEventId',v_event,
         'oneOriginalTaskId',true,'noInstitutionalWorkChanged',true);
     END IF;
   END IF;
   RAISE EXCEPTION 'Task changed; read again before editing' USING ERRCODE='PT409';
 END IF;
 IF v_old.sentence IS NOT DISTINCT FROM v_sentence
    AND v_old.due_date IS NOT DISTINCT FROM p_new_due_date THEN
   RETURN jsonb_build_object(
    'ok',true,'contractVersion','personal_task_text_date_amend_v1',
    'taskId',v_old.id,'sentence',v_old.sentence,'dueDate',v_old.due_date,
    'amendmentRevision',v_old.amendment_revision,'changed',false,'idempotent',true,
    'oneOriginalTaskId',true,'noInstitutionalWorkChanged',true);
 END IF;
 UPDATE atlas.task_entries t
 SET sentence=v_sentence,due_date=p_new_due_date,
     amendment_revision=v_old.amendment_revision+1
 WHERE t.id=v_old.id AND t.owner_user_id=p_actor_user_id
   AND t.principal_id=v_principal
 RETURNING * INTO v_new;
 IF v_new.id IS NULL THEN
   RAISE EXCEPTION 'Original task write unavailable' USING ERRCODE='PT409';
 END IF;
 INSERT INTO atlas.personal_task_amendment_events_v1 (
  task_id,owner_user_id,principal_id,before_sentence,after_sentence,
  before_due_date,after_due_date,before_revision,after_revision)
 VALUES (v_old.id,v_old.owner_user_id,v_old.principal_id,
  v_old.sentence,v_new.sentence,v_old.due_date,v_new.due_date,
  v_old.amendment_revision,v_new.amendment_revision)
 RETURNING id INTO v_event;
 RETURN jsonb_build_object(
  'ok',true,'contractVersion','personal_task_text_date_amend_v1',
  'taskId',v_new.id,'sentence',v_new.sentence,
  'oldDueDate',v_old.due_date,'dueDate',v_new.due_date,
  'amendmentRevision',v_new.amendment_revision,'changed',true,'idempotent',false,
  'amendmentEventId',v_event,'oneOriginalTaskId',true,
  'noInstitutionalWorkChanged',true);
END
$operation_core$;

REVOKE ALL ON FUNCTION atlas.amend_personal_task_text_date_operation_core_v1(uuid,uuid,uuid,bigint,text,date) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION atlas.create_atlas_task_initial_details_operation_core_v1(p_actor_user_id uuid,p_principal_id uuid,p_sentence text, p_due_date date, p_source_action_id text, p_details text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY INVOKER
 SET search_path TO 'pg_catalog'
AS $operation_core$
declare
  v_principal uuid := p_principal_id;
  v_user uuid := p_actor_user_id;
  v_sentence text := btrim(coalesce(p_sentence,''));
  v_key text := btrim(coalesce(p_source_action_id,''));
  v_task atlas.task_entries%rowtype;
  v_details text:=nullif(btrim(coalesce(p_details,'')),'');
begin
  if length(v_sentence) not between 1 and 500 then
    raise exception 'Enter one sentence (1-500 characters).' using errcode='22023';
  end if;
  if char_length(v_details)>10000 then raise exception 'Details too long' using errcode='22023'; end if;
  if length(v_key) not between 1 and 128 then
    raise exception 'Source action ID is required.' using errcode='22023';
  end if;

  insert into atlas.task_entries(owner_user_id,principal_id,sentence,due_date,source_action_id,details)
  values (v_user,v_principal,v_sentence,p_due_date,v_key,v_details)
  on conflict (owner_user_id,source_action_id) do nothing
  returning * into v_task;

  if v_task.id is null then
    select * into v_task from atlas.task_entries
      where owner_user_id=v_user and source_action_id=v_key;
    if v_task.id is null or v_task.principal_id<>v_principal
       or v_task.sentence<>v_sentence or v_task.due_date IS DISTINCT FROM p_due_date OR v_task.details IS DISTINCT FROM v_details then
      raise exception 'The submission key belongs to a different task.' using errcode='23505';
    end if;
  end if;

  return jsonb_build_object('ok',true,'task',jsonb_build_object(
    'id',v_task.id,'sentence',v_task.sentence,'dueDate',v_task.due_date,
    'status',v_task.status,'details',v_task.details));
end;
$operation_core$;

REVOKE ALL ON FUNCTION atlas.create_atlas_task_initial_details_operation_core_v1(uuid,uuid,text,date,text,text) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION atlas.delete_unlinked_personal_task_operation_core_v1(p_actor_user_id uuid,p_principal_id uuid,p_task_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY INVOKER
 SET search_path TO 'pg_catalog'
AS $operation_core$
declare
  v_task atlas.task_entries%rowtype;
  v_principal uuid:=p_principal_id;
begin
  if p_actor_user_id is null or p_task_id is null then
    raise exception 'Signed-in Person and exact original task required.'
      using errcode='42501';
  end if;
  select * into v_task from atlas.task_entries
    where id=p_task_id and owner_user_id=p_actor_user_id
      and principal_id=v_principal for update;
  if v_task.id is null then
    raise exception 'Personal task was not found in your authenticated source.'
      using errcode='42501';
  end if;
  if exists (
    select 1 from atlas.work_items w
    where w.source_object_type='personal_dated_task'
      and w.source_object_id=v_task.id
  ) then
    raise exception 'Institutional Work has this source; use governed Work retirement.'
      using errcode='23514';
  end if;
  IF EXISTS(SELECT 1 FROM atlas.personal_task_assignment_revisions_v1 a WHERE a.task_id=v_task.id)
  THEN RAISE EXCEPTION 'Shared original history cannot be permanently deleted' USING ERRCODE='23514'; END IF;
  delete from atlas.task_entries
    where id=v_task.id and owner_user_id=p_actor_user_id and principal_id=v_principal;
  if not found then raise exception 'Original task deletion could not be confirmed.'
    using errcode='40001'; end if;
  return jsonb_build_object(
    'ok',true,'contractVersion','personal_task_permanent_delete_v1',
    'deletedTaskId',v_task.id,'previousDate',v_task.due_date,
    'noInstitutionalWorkDeleted',true,'permanentlyDeleted',true);
end
$operation_core$;

REVOKE ALL ON FUNCTION atlas.delete_unlinked_personal_task_operation_core_v1(uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION atlas.read_personal_task_text_date_operation_core_v1(p_actor_user_id uuid,p_principal_id uuid,p_task_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY INVOKER
 SET search_path TO 'pg_catalog'
AS $operation_core$
DECLARE
 v_principal uuid := p_principal_id;
 v_task atlas.task_entries%ROWTYPE;
 v_linked boolean;
BEGIN
 IF p_task_id IS NULL THEN
   RAISE EXCEPTION 'Exact task required' USING ERRCODE='22023';
 END IF;
 SELECT * INTO v_task FROM atlas.task_entries t
 WHERE t.id=p_task_id AND t.owner_user_id=p_actor_user_id
   AND t.principal_id=v_principal;
 IF NOT FOUND THEN
   RAISE EXCEPTION 'Owned task unavailable' USING ERRCODE='42501';
 END IF;
 SELECT EXISTS(SELECT 1 FROM atlas.work_items w
  WHERE w.source_object_type='personal_dated_task'
    AND w.source_object_id=v_task.id) INTO v_linked;
 RETURN jsonb_build_object(
  'ok',true,'contractVersion','personal_task_text_date_read_v1',
  'taskId',v_task.id,'sentence',v_task.sentence,'dueDate',v_task.due_date,
  'status',v_task.status,'amendmentRevision',v_task.amendment_revision,
  'archived',v_task.archived_at IS NOT NULL,'linkedCompanyWork',v_linked,
  'canEdit',v_task.status='open' AND v_task.archived_at IS NULL AND NOT v_linked,
  'oneOriginalTaskId',true);
END
$operation_core$;

REVOKE ALL ON FUNCTION atlas.read_personal_task_text_date_operation_core_v1(uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION atlas.set_atlas_task_done_operation_core_v1(p_actor_user_id uuid,p_principal_id uuid,p_task_id uuid, p_done boolean)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY INVOKER
 SET search_path TO 'pg_catalog'
AS $operation_core$
DECLARE
  v_principal uuid:=p_principal_id;
  v_task atlas.task_entries%ROWTYPE;
  v_assignment_revision bigint;v_actor uuid;v_prior_status text;v_event uuid;
  v_original_owner boolean;
BEGIN
  IF p_task_id IS NULL OR p_done IS NULL THEN
    RAISE EXCEPTION 'Task and completion state required.' USING ERRCODE='22023';
  END IF;
  -- Serialize with the institutional promotion's SELECT FOR UPDATE:
  -- neither request can inspect a stale source state while the other acts.
  SELECT * INTO v_task FROM atlas.task_entries t
  WHERE t.id=p_task_id AND (
    (t.owner_user_id=p_actor_user_id AND t.principal_id=v_principal)
    OR atlas.personal_task_assignment_recipient_current_v1(t.id,p_actor_user_id)) FOR UPDATE;
  IF v_task.id IS NULL THEN
    RAISE EXCEPTION 'Task not found.' USING ERRCODE='42501';
  END IF;

  v_original_owner:=v_task.owner_user_id=p_actor_user_id AND v_task.principal_id=v_principal;
  IF NOT atlas.personal_task_assigned_actor_v1(v_task.id,p_actor_user_id,v_principal)
    OR (NOT v_original_owner AND NOT atlas.personal_task_lock_recipient_v1(v_task.id,p_actor_user_id))
  THEN RAISE EXCEPTION 'Current assigned Person required' USING ERRCODE='42501'; END IF;
  SELECT max(revision) INTO v_assignment_revision FROM atlas.personal_task_assignment_revisions_v1
   WHERE task_id=v_task.id;
  IF v_assignment_revision IS NOT NULL THEN
   v_actor:=atlas.personal_task_ready_person_v1(p_actor_user_id);
   IF v_actor IS NULL OR v_task.archived_at IS NOT NULL THEN
    RAISE EXCEPTION 'Active assigned Person and unarchived original required' USING ERRCODE='42501'; END IF;
   -- Reopening shared completed Work is limited to the actual completing
   -- actor or original owner who is still assigned. Unassigned sender cannot.
   IF NOT p_done AND v_task.status='done' AND NOT v_original_owner AND NOT EXISTS(
    SELECT 1 FROM (SELECT e.* FROM atlas.personal_task_shared_completion_events_v1 e
     WHERE e.task_id=v_task.id ORDER BY e.recorded_at DESC,e.id DESC LIMIT 1) recent
    WHERE recent.after_status='done' AND recent.actor_person_id=v_actor
   ) THEN RAISE EXCEPTION 'Only the completing Person or assigned owner may reopen' USING ERRCODE='42501'; END IF;
  END IF;
  v_prior_status:=v_task.status;

  -- Do not permit independent success/failure state on original Person
  -- evidence once Company Work has accepted custody of execution.
  IF EXISTS (
    SELECT 1 FROM atlas.task_entries t
    JOIN atlas.work_items w ON w.source_object_type='personal_dated_task'
     AND w.source_object_id=t.id
    WHERE t.id=p_task_id AND t.owner_user_id=p_actor_user_id
      AND t.principal_id=v_principal
  ) THEN
    RAISE EXCEPTION 'Transferred Company Work cannot be completed as a personal dated task.'
      USING ERRCODE='23514';
  END IF;
  IF v_assignment_revision IS NOT NULL AND v_prior_status=(CASE WHEN p_done THEN 'done' ELSE 'open' END) THEN
    RETURN jsonb_build_object('ok',true,'idempotent',true,'task',jsonb_build_object(
      'id',v_task.id,'sentence',v_task.sentence,'dueDate',v_task.due_date,'status',v_task.status));
  END IF;
  UPDATE atlas.task_entries
    SET status=CASE WHEN p_done THEN 'done' ELSE 'open' END,
        completed_at=CASE WHEN p_done THEN now() ELSE NULL END
  WHERE id=v_task.id
  RETURNING * INTO v_task;
  IF v_task.id IS NULL THEN
    RAISE EXCEPTION 'Task not found.' USING ERRCODE='42501';
  END IF;
  IF v_assignment_revision IS NOT NULL THEN
   INSERT INTO atlas.personal_task_shared_completion_events_v1(task_id,assignment_revision,
     actor_person_id,actor_principal_id,actor_user_id,before_status,after_status)
   VALUES(v_task.id,v_assignment_revision,v_actor,v_principal,p_actor_user_id,v_prior_status,v_task.status)
   RETURNING id INTO v_event;
  END IF;
  RETURN jsonb_build_object('ok',true,'completionEventId',v_event,'task',jsonb_build_object(
    'id',v_task.id,'sentence',v_task.sentence,'dueDate',v_task.due_date,
    'status',v_task.status));
END
$operation_core$;

REVOKE ALL ON FUNCTION atlas.set_atlas_task_done_operation_core_v1(uuid,uuid,uuid,boolean) FROM PUBLIC,anon,authenticated,service_role;

REVOKE ALL ON FUNCTION atlas.personal_task_search_operation_core_v1(uuid,uuid,text,text,boolean,integer,integer)
 FROM PUBLIC,anon,authenticated,service_role;

CREATE OR REPLACE FUNCTION atlas.create_atlas_task_initial_details_internal_v1(
 p_sentence text,p_due_date date,p_source_action_id text,p_details text)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path TO 'pg_catalog'
AS $native_core$
 SELECT atlas.create_atlas_task_initial_details_operation_core_v1(
  auth.uid(),atlas.require_active_task_principal_v1(),p_sentence,p_due_date,p_source_action_id,p_details);
$native_core$;

CREATE OR REPLACE FUNCTION atlas.read_personal_task_text_date_self_api_v1(p_task_id uuid)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO 'pg_catalog'
AS $native_core$
 SELECT atlas.read_personal_task_text_date_operation_core_v1(
  auth.uid(),atlas.require_active_task_principal_v1(),p_task_id);
$native_core$;

CREATE OR REPLACE FUNCTION atlas.amend_personal_task_text_date_self_api_v1(
 p_task_id uuid,p_expected_revision bigint,p_new_sentence text,p_new_due_date date)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path TO 'pg_catalog'
AS $native_core$
 SELECT atlas.amend_personal_task_text_date_operation_core_v1(
  auth.uid(),atlas.require_active_task_principal_v1(),p_task_id,p_expected_revision,p_new_sentence,p_new_due_date);
$native_core$;

CREATE OR REPLACE FUNCTION atlas.set_atlas_task_done_self_api_v1(p_task_id uuid,p_done boolean)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path TO 'pg_catalog'
AS $native_core$
 SELECT atlas.set_atlas_task_done_operation_core_v1(
  auth.uid(),atlas.require_active_task_principal_v1(),p_task_id,p_done);
$native_core$;

CREATE OR REPLACE FUNCTION atlas.delete_unlinked_personal_task_self_api_v1(p_task_id uuid)
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path TO 'pg_catalog'
AS $native_core$
 SELECT atlas.delete_unlinked_personal_task_operation_core_v1(
  auth.uid(),atlas.require_active_task_principal_v1(),p_task_id);
$native_core$;

COMMIT;
