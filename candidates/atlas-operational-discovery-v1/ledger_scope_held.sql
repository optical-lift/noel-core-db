-- HELD SOURCE ONLY. Install only on an independently authorized disposable clone.
-- Not a migration, grant enrollment, executable command registration, or carrier endpoint.
-- The calling admission layer is deliberately NOT implemented here.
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
