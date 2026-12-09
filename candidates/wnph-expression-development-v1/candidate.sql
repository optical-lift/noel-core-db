BEGIN;

-- Private authoring custody is deliberately separate from source-derived
-- publication blocks. Nothing written here is source-verified, admitted, or
-- eligible for rendering by virtue of being present in this kernel.

CREATE TABLE wnph.expression_development_workspaces (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  canonical_key text NOT NULL UNIQUE CHECK (btrim(canonical_key) <> ''),
  work_id uuid NOT NULL REFERENCES wnph.historical_works(id),
  expression_id uuid NOT NULL UNIQUE REFERENCES wnph.expressions(id),
  recovery_case_id uuid REFERENCES wnph.recovery_cases(id),
  development_mode text NOT NULL CHECK (development_mode = ANY (ARRAY[
    'historical_restoration', 'transcription', 'translation',
    'functional_translation', 'reconstruction', 'literary_adaptation',
    'illustration', 'original_authorship'
  ])),
  current_revision integer NOT NULL DEFAULT 0 CHECK (current_revision >= 0),
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (id, work_id),
  UNIQUE (id, expression_id)
);

CREATE TABLE wnph.expression_development_profiles (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  canonical_key text NOT NULL CHECK (btrim(canonical_key) <> ''),
  profile_version integer NOT NULL CHECK (profile_version > 0),
  scope_kind text NOT NULL CHECK (scope_kind = ANY (ARRAY[
    'publishing_house','development_mode','methodology','expression','passage'
  ])),
  scope_key text,
  scope_expression_id uuid REFERENCES wnph.expressions(id),
  authority_ref text NOT NULL CHECK (btrim(authority_ref) <> ''),
  profile_data jsonb NOT NULL CHECK (jsonb_typeof(profile_data) = 'object'),
  supersedes_profile_id uuid UNIQUE REFERENCES wnph.expression_development_profiles(id),
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (id, canonical_key),
  UNIQUE (canonical_key, profile_version),
  CHECK (supersedes_profile_id IS NULL OR supersedes_profile_id <> id),
  CHECK (
    (scope_kind='publishing_house' AND scope_key IS NULL AND scope_expression_id IS NULL)
    OR (scope_kind IN ('development_mode','methodology') AND btrim(coalesce(scope_key,'')) <> '' AND scope_expression_id IS NULL)
    OR (scope_kind='expression' AND scope_expression_id IS NOT NULL AND scope_key IS NULL)
    OR (scope_kind='passage' AND scope_expression_id IS NOT NULL AND btrim(coalesce(scope_key,'')) <> '')
  ),
  CHECK (profile_data ?& ARRAY[
    'audience','purpose','language','voice','fidelity_requirements','naming_conventions',
    'interpretive_constraints','illustration_direction','uncertainty_policy','permitted_operations'
  ])
);

CREATE TABLE wnph.expression_development_operations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  workspace_id uuid NOT NULL REFERENCES wnph.expression_development_workspaces(id),
  revision integer NOT NULL CHECK (revision > 0),
  operation_key text NOT NULL CHECK (btrim(operation_key) <> ''),
  request_sha256 text NOT NULL CHECK (request_sha256 ~ '^[0-9a-f]{64}$'),
  event_count integer NOT NULL CHECK (event_count > 0),
  response jsonb NOT NULL CHECK (jsonb_typeof(response) = 'object'),
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (workspace_id, revision),
  UNIQUE (workspace_id, operation_key),
  UNIQUE (id, workspace_id)
);

CREATE TABLE wnph.expression_development_events (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  workspace_id uuid NOT NULL REFERENCES wnph.expression_development_workspaces(id),
  operation_id uuid NOT NULL,
  event_ordinal integer NOT NULL CHECK (event_ordinal >= 0),
  event_kind text NOT NULL CHECK (event_kind = ANY (ARRAY[
    'manuscript_block', 'missing_material', 'editorial_decision',
    'continuity_entity', 'continuity_state', 'illustration_direction',
    'visual_reference', 'composition_member', 'research_packet_reference',
    'next_step'
  ])),
  record_key text NOT NULL CHECK (btrim(record_key) <> ''),
  payload jsonb NOT NULL CHECK (jsonb_typeof(payload) = 'object'),
  supersedes_event_id uuid REFERENCES wnph.expression_development_events(id),
  payload_sha256 text NOT NULL CHECK (payload_sha256 ~ '^[0-9a-f]{64}$'),
  created_at timestamptz NOT NULL DEFAULT now(),
  FOREIGN KEY (operation_id, workspace_id)
    REFERENCES wnph.expression_development_operations(id, workspace_id),
  UNIQUE (operation_id, event_ordinal),
  UNIQUE (id, workspace_id, event_kind, record_key),
  CHECK (supersedes_event_id IS NULL OR supersedes_event_id <> id)
);

CREATE TABLE wnph.expression_development_workspace_profiles (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  workspace_id uuid NOT NULL REFERENCES wnph.expression_development_workspaces(id),
  profile_id uuid NOT NULL,
  profile_key text NOT NULL CHECK (btrim(profile_key) <> ''),
  application_status text NOT NULL CHECK (application_status IN ('adopted','withdrawn')),
  adoption_decision_event_id uuid NOT NULL REFERENCES wnph.expression_development_events(id),
  supersedes_link_id uuid UNIQUE REFERENCES wnph.expression_development_workspace_profiles(id),
  created_at timestamptz NOT NULL DEFAULT now(),
  CHECK (supersedes_link_id IS NULL OR supersedes_link_id <> id),
  FOREIGN KEY (profile_id, profile_key)
    REFERENCES wnph.expression_development_profiles(id, canonical_key)
);

CREATE INDEX expression_development_events_current_idx
  ON wnph.expression_development_events(workspace_id, event_kind, record_key, created_at DESC);
CREATE INDEX expression_development_events_operation_idx
  ON wnph.expression_development_events(operation_id, event_ordinal);

CREATE OR REPLACE FUNCTION wnph.expression_development_reject_history_mutation_v1()
RETURNS trigger
LANGUAGE plpgsql
SET search_path TO 'pg_catalog', 'wnph'
AS $function$
BEGIN
  RAISE EXCEPTION 'Expression Development history is append-only'
    USING ERRCODE = '55000';
END;
$function$;

CREATE TRIGGER expression_development_operations_immutable
BEFORE UPDATE OR DELETE ON wnph.expression_development_operations
FOR EACH ROW EXECUTE FUNCTION wnph.expression_development_reject_history_mutation_v1();

CREATE TRIGGER expression_development_events_immutable
BEFORE UPDATE OR DELETE ON wnph.expression_development_events
FOR EACH ROW EXECUTE FUNCTION wnph.expression_development_reject_history_mutation_v1();

CREATE TRIGGER expression_development_profiles_immutable
BEFORE UPDATE OR DELETE ON wnph.expression_development_profiles
FOR EACH ROW EXECUTE FUNCTION wnph.expression_development_reject_history_mutation_v1();

CREATE TRIGGER expression_development_workspace_profiles_immutable
BEFORE UPDATE OR DELETE ON wnph.expression_development_workspace_profiles
FOR EACH ROW EXECUTE FUNCTION wnph.expression_development_reject_history_mutation_v1();

ALTER TABLE wnph.expression_development_workspaces ENABLE ROW LEVEL SECURITY;
ALTER TABLE wnph.expression_development_operations ENABLE ROW LEVEL SECURITY;
ALTER TABLE wnph.expression_development_events ENABLE ROW LEVEL SECURITY;
ALTER TABLE wnph.expression_development_profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE wnph.expression_development_workspace_profiles ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON wnph.expression_development_workspaces,
  wnph.expression_development_operations,
  wnph.expression_development_events,
  wnph.expression_development_profiles,
  wnph.expression_development_workspace_profiles
  FROM PUBLIC, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.wnph_create_expression_development_workspace_v1(
  p_workspace_key text,
  p_work_key text,
  p_expression_key text,
  p_expression_type text,
  p_development_mode text,
  p_recovery_case_key text DEFAULT NULL,
  p_new_work_label text DEFAULT NULL,
  p_new_work_type text DEFAULT NULL,
  p_language_code text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'wnph', 'public'
AS $function$
DECLARE
  v_work wnph.historical_works%ROWTYPE;
  v_expression wnph.expressions%ROWTYPE;
  v_case wnph.recovery_cases%ROWTYPE;
  v_workspace wnph.expression_development_workspaces%ROWTYPE;
BEGIN
  IF coalesce(btrim(p_workspace_key), '') = '' OR coalesce(btrim(p_work_key), '') = ''
     OR coalesce(btrim(p_expression_key), '') = '' OR coalesce(btrim(p_expression_type), '') = '' THEN
    RAISE EXCEPTION 'Expression Development: workspace, Work, Expression, and Expression type keys are required'
      USING ERRCODE = '22023';
  END IF;
  IF p_development_mode IS NULL OR p_development_mode NOT IN (
    'historical_restoration', 'transcription', 'translation',
    'functional_translation', 'reconstruction', 'literary_adaptation',
    'illustration', 'original_authorship'
  ) THEN
    RAISE EXCEPTION 'Expression Development: unsupported development mode'
      USING ERRCODE = '22023';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('wnph-expression-development:' || p_workspace_key, 0));

  SELECT * INTO v_workspace
  FROM wnph.expression_development_workspaces
  WHERE canonical_key = p_workspace_key;
  IF v_workspace.id IS NOT NULL THEN
    SELECT * INTO v_expression FROM wnph.expressions WHERE id = v_workspace.expression_id;
    IF v_workspace.work_id::text = (SELECT id::text FROM wnph.historical_works WHERE canonical_key=p_work_key)
       AND v_expression.canonical_key = p_expression_key
       AND v_expression.expression_type = p_expression_type
       AND v_workspace.development_mode = p_development_mode THEN
      RETURN jsonb_build_object(
        'workspace_id', v_workspace.id,
        'workspace_key', v_workspace.canonical_key,
        'work_id', v_workspace.work_id,
        'expression_id', v_workspace.expression_id,
        'expression_key', p_expression_key,
        'revision', v_workspace.current_revision,
        'idempotent_replay', true
      );
    END IF;
    RAISE EXCEPTION 'Expression Development: workspace key already identifies different records'
      USING ERRCODE = '23505';
  END IF;

  SELECT * INTO v_work FROM wnph.historical_works WHERE canonical_key = p_work_key;
  IF v_work.id IS NULL THEN
    IF coalesce(btrim(p_new_work_label), '') = '' THEN
      RAISE EXCEPTION 'Expression Development: Work not found and no new Work label was supplied'
        USING ERRCODE = 'P0002';
    END IF;
    INSERT INTO wnph.historical_works(canonical_key, canonical_label, work_type, language_code, status)
    VALUES (p_work_key, p_new_work_label, p_new_work_type, p_language_code, 'private_developing')
    RETURNING * INTO v_work;
  ELSIF p_new_work_label IS NOT NULL THEN
    RAISE EXCEPTION 'Expression Development: new Work label supplied for an existing Work'
      USING ERRCODE = '22023';
  END IF;

  IF p_recovery_case_key IS NOT NULL THEN
    SELECT * INTO v_case FROM wnph.recovery_cases WHERE canonical_key = p_recovery_case_key;
    IF v_case.id IS NULL THEN
      RAISE EXCEPTION 'Expression Development: Recovery Case not found' USING ERRCODE = 'P0002';
    END IF;
    IF v_case.work_id <> v_work.id THEN
      RAISE EXCEPTION 'Expression Development: Recovery Case belongs to a different Work'
        USING ERRCODE = '55000';
    END IF;
  END IF;

  IF EXISTS (SELECT 1 FROM wnph.expressions WHERE canonical_key = p_expression_key) THEN
    RAISE EXCEPTION 'Expression Development: Expression key already exists; development must not adopt or mutate an existing Expression'
      USING ERRCODE = '23505';
  END IF;

  INSERT INTO wnph.expressions(canonical_key, work_id, expression_type, language_code, status)
  VALUES (p_expression_key, v_work.id, p_expression_type, p_language_code, 'private_developing')
  RETURNING * INTO v_expression;

  INSERT INTO wnph.expression_development_workspaces(
    canonical_key, work_id, expression_id, recovery_case_id, development_mode
  ) VALUES (
    p_workspace_key, v_work.id, v_expression.id, v_case.id, p_development_mode
  ) RETURNING * INTO v_workspace;

  RETURN jsonb_build_object(
    'workspace_id', v_workspace.id,
    'workspace_key', v_workspace.canonical_key,
    'work_id', v_workspace.work_id,
    'work_key', p_work_key,
    'expression_id', v_workspace.expression_id,
    'expression_key', v_expression.canonical_key,
    'development_mode', v_workspace.development_mode,
    'revision', 0,
    'private_only', true
  );
END;
$function$;

CREATE OR REPLACE FUNCTION public.wnph_record_expression_development_profile_v1(
  p_profile_key text,
  p_profile_version integer,
  p_scope_kind text,
  p_scope_key text,
  p_scope_expression_key text,
  p_authority_ref text,
  p_profile_data jsonb,
  p_supersedes_profile_id uuid DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'wnph', 'public'
AS $function$
DECLARE
  v_prior wnph.expression_development_profiles%ROWTYPE;
  v_expression wnph.expressions%ROWTYPE;
  v_expression_id uuid;
  v_new wnph.expression_development_profiles%ROWTYPE;
  v_active_exists boolean;
BEGIN
  IF coalesce(btrim(p_profile_key),'')='' OR coalesce(btrim(p_authority_ref),'')=''
     OR p_profile_version IS NULL OR p_profile_version < 1
     OR jsonb_typeof(p_profile_data)<>'object'
     OR NOT (p_profile_data ?& ARRAY[
       'audience','purpose','language','voice','fidelity_requirements','naming_conventions',
       'interpretive_constraints','illustration_direction','uncertainty_policy','permitted_operations'
     ]) THEN
    RAISE EXCEPTION 'Expression Development: profile requires a stable key, version, authority, and all profile domains'
      USING ERRCODE = '22023';
  END IF;
  IF p_scope_kind NOT IN ('publishing_house','development_mode','methodology','expression','passage') THEN
    RAISE EXCEPTION 'Expression Development: unsupported profile scope' USING ERRCODE = '22023';
  END IF;
  IF p_scope_kind='publishing_house' AND (p_scope_key IS NOT NULL OR p_scope_expression_key IS NOT NULL) THEN
    RAISE EXCEPTION 'Expression Development: publishing-house profile is not scoped to a Work or mode'
      USING ERRCODE = '22023';
  ELSIF p_scope_kind IN ('development_mode','methodology') AND
      (coalesce(btrim(p_scope_key),'')='' OR p_scope_expression_key IS NOT NULL) THEN
    RAISE EXCEPTION 'Expression Development: mode and methodology profiles require a scope key only'
      USING ERRCODE = '22023';
  ELSIF p_scope_kind IN ('expression','passage') THEN
    IF coalesce(btrim(p_scope_expression_key),'')='' THEN
      RAISE EXCEPTION 'Expression Development: Expression and passage profiles require an Expression key'
        USING ERRCODE = '22023';
    END IF;
    SELECT * INTO v_expression FROM wnph.expressions WHERE canonical_key=p_scope_expression_key;
    IF v_expression.id IS NULL THEN
      RAISE EXCEPTION 'Expression Development: profile Expression not found' USING ERRCODE = 'P0002';
    END IF;
    v_expression_id := v_expression.id;
    IF p_scope_kind='expression' AND p_scope_key IS NOT NULL THEN
      RAISE EXCEPTION 'Expression Development: expression profile scope key belongs in Expression identity'
        USING ERRCODE = '22023';
    ELSIF p_scope_kind='passage' AND coalesce(btrim(p_scope_key),'')='' THEN
      RAISE EXCEPTION 'Expression Development: passage profile requires a stable passage key'
        USING ERRCODE = '22023';
    END IF;
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('wnph-expression-development-profile:' || p_profile_key, 0));
  IF p_supersedes_profile_id IS NULL THEN
    SELECT EXISTS (
      SELECT 1 FROM wnph.expression_development_profiles p
      WHERE p.canonical_key=p_profile_key
        AND NOT EXISTS (SELECT 1 FROM wnph.expression_development_profiles n WHERE n.supersedes_profile_id=p.id)
    ) INTO v_active_exists;
    IF v_active_exists OR p_profile_version<>1 THEN
      RAISE EXCEPTION 'Expression Development: profile already has an active version; supersede it explicitly'
        USING ERRCODE = '23505';
    END IF;
  ELSE
    SELECT * INTO v_prior FROM wnph.expression_development_profiles WHERE id=p_supersedes_profile_id;
    IF v_prior.id IS NULL OR v_prior.canonical_key<>p_profile_key
       OR v_prior.scope_kind<>p_scope_kind OR v_prior.scope_key IS DISTINCT FROM p_scope_key
       OR v_prior.scope_expression_id IS DISTINCT FROM v_expression_id
       OR p_profile_version<>v_prior.profile_version+1
       OR EXISTS (SELECT 1 FROM wnph.expression_development_profiles n WHERE n.supersedes_profile_id=v_prior.id) THEN
      RAISE EXCEPTION 'Expression Development: profile supersession must extend the active version in the same scope'
        USING ERRCODE = '55000';
    END IF;
  END IF;

  INSERT INTO wnph.expression_development_profiles(
    canonical_key,profile_version,scope_kind,scope_key,scope_expression_id,
    authority_ref,profile_data,supersedes_profile_id
  ) VALUES (
    p_profile_key,p_profile_version,p_scope_kind,p_scope_key,v_expression_id,
    p_authority_ref,p_profile_data,p_supersedes_profile_id
  ) RETURNING * INTO v_new;

  RETURN jsonb_build_object('profile_id',v_new.id,'profile_key',v_new.canonical_key,
    'profile_version',v_new.profile_version,'scope_kind',v_new.scope_kind,
    'scope_key',v_new.scope_key,'supersedes_profile_id',v_new.supersedes_profile_id);
END;
$function$;

CREATE OR REPLACE FUNCTION public.wnph_set_expression_development_methodology_v1(
  p_workspace_key text,
  p_profile_id uuid,
  p_application_status text,
  p_owner_decision_event_id uuid,
  p_supersedes_link_id uuid DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'wnph', 'public'
AS $function$
DECLARE
  v_workspace wnph.expression_development_workspaces%ROWTYPE;
  v_profile wnph.expression_development_profiles%ROWTYPE;
  v_decision wnph.expression_development_events%ROWTYPE;
  v_prior wnph.expression_development_workspace_profiles%ROWTYPE;
  v_new wnph.expression_development_workspace_profiles%ROWTYPE;
BEGIN
  SELECT * INTO v_workspace FROM wnph.expression_development_workspaces
  WHERE canonical_key=p_workspace_key FOR UPDATE;
  IF v_workspace.id IS NULL THEN
    RAISE EXCEPTION 'Expression Development: workspace not found' USING ERRCODE = 'P0002';
  END IF;
  SELECT * INTO v_profile FROM wnph.expression_development_profiles p
  WHERE p.id=p_profile_id AND p.scope_kind='methodology';
  IF v_profile.id IS NULL THEN
    RAISE EXCEPTION 'Expression Development: active methodology profile not found' USING ERRCODE = 'P0002';
  END IF;
  SELECT * INTO v_decision FROM wnph.expression_development_events
  WHERE id=p_owner_decision_event_id;
  IF v_decision.id IS NULL OR v_decision.workspace_id<>v_workspace.id
     OR v_decision.event_kind<>'editorial_decision'
     OR v_decision.payload->>'authority'<>'owner'
     OR v_decision.payload->>'evidence_status'<>'owner_editorial_preference'
     OR v_decision.payload->>'profile_key'<>v_profile.canonical_key
     OR (v_decision.payload->>'profile_version')::integer<>v_profile.profile_version
     OR EXISTS (SELECT 1 FROM wnph.expression_development_events n WHERE n.supersedes_event_id=v_decision.id) THEN
    RAISE EXCEPTION 'Expression Development: methodology adoption or withdrawal requires its active owner decision'
      USING ERRCODE = '55000';
  END IF;
  IF p_application_status NOT IN ('adopted','withdrawn') THEN
    RAISE EXCEPTION 'Expression Development: invalid methodology application status' USING ERRCODE = '22023';
  END IF;
  IF p_supersedes_link_id IS NULL THEN
    IF p_application_status<>'adopted' OR EXISTS (
      SELECT 1 FROM wnph.expression_development_workspace_profiles a
      WHERE a.workspace_id=v_workspace.id AND a.profile_key=v_profile.canonical_key
        AND NOT EXISTS (SELECT 1 FROM wnph.expression_development_workspace_profiles n WHERE n.supersedes_link_id=a.id)
    ) THEN
      RAISE EXCEPTION 'Expression Development: methodology must be newly adopted or explicitly supersede the current application'
        USING ERRCODE = '23505';
    END IF;
  ELSE
    SELECT * INTO v_prior FROM wnph.expression_development_workspace_profiles WHERE id=p_supersedes_link_id;
    IF v_prior.id IS NULL OR v_prior.workspace_id<>v_workspace.id OR v_prior.profile_key<>v_profile.canonical_key
       OR v_prior.application_status<>'adopted'
       OR EXISTS (SELECT 1 FROM wnph.expression_development_workspace_profiles n WHERE n.supersedes_link_id=v_prior.id)
       OR p_application_status NOT IN ('adopted','withdrawn') THEN
      RAISE EXCEPTION 'Expression Development: methodology change must supersede its active application'
        USING ERRCODE = '55000';
    END IF;
  END IF;
  INSERT INTO wnph.expression_development_workspace_profiles(
    workspace_id,profile_id,profile_key,application_status,adoption_decision_event_id,supersedes_link_id
  ) VALUES (
    v_workspace.id,v_profile.id,v_profile.canonical_key,p_application_status,v_decision.id,p_supersedes_link_id
  ) RETURNING * INTO v_new;
  RETURN jsonb_build_object('application_id',v_new.id,'workspace_key',p_workspace_key,
    'profile_id',v_profile.id,'profile_key',v_profile.canonical_key,'profile_version',v_profile.profile_version,
    'application_status',p_application_status,
    'supersedes_link_id',p_supersedes_link_id);
END;
$function$;

CREATE OR REPLACE FUNCTION public.wnph_record_expression_development_operation_v1(
  p_workspace_key text,
  p_expected_revision integer,
  p_operation_key text,
  p_events jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'wnph', 'public', 'extensions'
AS $function$
DECLARE
  v_workspace wnph.expression_development_workspaces%ROWTYPE;
  v_operation wnph.expression_development_operations%ROWTYPE;
  v_operation_id uuid := gen_random_uuid();
  v_hash text;
  v_revision integer;
  v_event_id uuid;
  v_event jsonb;
  v_kind text;
  v_key text;
  v_payload jsonb;
  v_supersedes uuid;
  v_old wnph.expression_development_events%ROWTYPE;
  v_ref jsonb;
  v_source_work uuid;
  v_count integer := 0;
BEGIN
  IF coalesce(btrim(p_operation_key), '') = '' OR p_events IS NULL OR jsonb_typeof(p_events) <> 'array'
     OR jsonb_array_length(p_events) = 0 OR jsonb_array_length(p_events) > 100 THEN
    RAISE EXCEPTION 'Expression Development: operation key and 1–100 event objects are required'
      USING ERRCODE = '22023';
  END IF;

  SELECT * INTO v_workspace
  FROM wnph.expression_development_workspaces
  WHERE canonical_key = p_workspace_key
  FOR UPDATE;
  IF v_workspace.id IS NULL THEN
    RAISE EXCEPTION 'Expression Development: workspace not found' USING ERRCODE = 'P0002';
  END IF;

  v_hash := encode(extensions.digest(convert_to(jsonb_build_object(
    'workspace_key', p_workspace_key,
    'expected_revision', p_expected_revision,
    'events', p_events
  )::text, 'UTF8'), 'sha256'), 'hex');

  SELECT * INTO v_operation
  FROM wnph.expression_development_operations
  WHERE workspace_id = v_workspace.id AND operation_key = p_operation_key;
  IF v_operation.id IS NOT NULL THEN
    IF v_operation.request_sha256 <> v_hash THEN
      RAISE EXCEPTION 'Expression Development: idempotency key replayed with different content'
        USING ERRCODE = '23505';
    END IF;
    RETURN v_operation.response || jsonb_build_object('idempotent_replay', true);
  END IF;

  IF p_expected_revision <> v_workspace.current_revision THEN
    RAISE EXCEPTION 'Expression Development: stale revision; expected %, current %',
      p_expected_revision, v_workspace.current_revision USING ERRCODE = '40001';
  END IF;

  v_revision := v_workspace.current_revision + 1;
  INSERT INTO wnph.expression_development_operations(
    id, workspace_id, revision, operation_key, request_sha256, event_count, response
  ) VALUES (
    v_operation_id, v_workspace.id, v_revision, p_operation_key, v_hash,
    jsonb_array_length(p_events),
    jsonb_build_object(
      'workspace_key', p_workspace_key,
      'revision', v_revision,
      'operation_id', v_operation_id,
      'event_count', jsonb_array_length(p_events),
      'events', coalesce((
        SELECT jsonb_agg(jsonb_build_object(
          'event_id', value->>'event_id',
          'event_kind', value->>'event_kind',
          'record_key', value->>'record_key'
        ) ORDER BY ordinality)
        FROM jsonb_array_elements(p_events) WITH ORDINALITY
      ), '[]'::jsonb),
      'idempotent_replay', false
    )
  ) RETURNING * INTO v_operation;

  FOR v_event IN SELECT value FROM jsonb_array_elements(p_events) LOOP
    IF jsonb_typeof(v_event) <> 'object' THEN
      RAISE EXCEPTION 'Expression Development: event must be an object' USING ERRCODE = '22023';
    END IF;
    v_kind := nullif(btrim(v_event->>'event_kind'), '');
    v_key := nullif(btrim(v_event->>'record_key'), '');
    v_payload := v_event->'payload';
    v_event_id := nullif(v_event->>'event_id','')::uuid;
    v_supersedes := nullif(v_event->>'supersedes_event_id', '')::uuid;
    IF v_event_id IS NULL OR v_kind IS NULL OR v_key IS NULL OR v_payload IS NULL OR jsonb_typeof(v_payload) <> 'object' THEN
      RAISE EXCEPTION 'Expression Development: event_id, event_kind, record_key, and object payload are required'
        USING ERRCODE = '22023';
    END IF;

    CASE v_kind
      WHEN 'manuscript_block' THEN
        IF coalesce(btrim(v_payload->>'block_type'), '') = ''
           OR jsonb_typeof(v_payload->'text_content') <> 'string'
           OR coalesce(v_payload->>'text_content','') = ''
           OR jsonb_typeof(coalesce(v_payload->'source_refs','[]'::jsonb)) <> 'array'
           OR coalesce(v_payload->>'evidence_status','') NOT IN
             ('private_working','owner_selected','research_hypothesis','source_observation_unverified','unresolved') THEN
          RAISE EXCEPTION 'Expression Development: manuscript block must remain provisional and include explicit source references'
            USING ERRCODE = '22023';
        END IF;
        FOR v_ref IN SELECT value FROM jsonb_array_elements(coalesce(v_payload->'source_refs','[]'::jsonb)) LOOP
          IF jsonb_typeof(v_ref) <> 'object' THEN
            RAISE EXCEPTION 'Expression Development: each source reference must be an object'
              USING ERRCODE = '22023';
          END IF;
          IF nullif(v_ref->>'expression_key','') IS NOT NULL THEN
            SELECT work_id INTO v_source_work FROM wnph.expressions
            WHERE canonical_key = v_ref->>'expression_key';
            IF v_source_work IS NULL THEN
              RAISE EXCEPTION 'Expression Development: referenced Expression does not exist'
                USING ERRCODE = 'P0002';
            END IF;
            IF v_source_work <> v_workspace.work_id AND NOT EXISTS (
              SELECT 1 FROM wnph.expression_development_events cm
              WHERE cm.workspace_id=v_workspace.id AND cm.event_kind='composition_member'
                AND cm.payload->>'member_expression_key'=v_ref->>'expression_key'
                AND cm.payload->>'membership_status'='included'
                AND NOT EXISTS (SELECT 1 FROM wnph.expression_development_events cc WHERE cc.supersedes_event_id=cm.id)
            ) THEN
              RAISE EXCEPTION 'Expression Development: another Work may be referenced only through an active explicit composition member'
                USING ERRCODE = '55000';
            END IF;
          END IF;
          IF nullif(v_ref->>'source_package_key','') IS NOT NULL AND NOT EXISTS (
            SELECT 1 FROM wnph.publication_source_packages sp
            JOIN wnph.expressions se ON se.id=sp.expression_id
            WHERE sp.canonical_key=v_ref->>'source_package_key'
              AND se.work_id=v_workspace.work_id
          ) THEN
            RAISE EXCEPTION 'Expression Development: source package reference is absent or belongs to another Work'
              USING ERRCODE = '55000';
          END IF;
          IF nullif(v_ref->>'source_block_key','') IS NOT NULL AND NOT EXISTS (
            SELECT 1 FROM wnph.publication_source_blocks sb
            JOIN wnph.publication_source_packages sp ON sp.id = sb.source_package_id
            JOIN wnph.expressions se ON se.id = sp.expression_id
            WHERE sb.block_key = v_ref->>'source_block_key'
              AND se.work_id = v_workspace.work_id
              AND NOT EXISTS (SELECT 1 FROM wnph.publication_source_blocks newer WHERE newer.supersedes_block_id=sb.id)
          ) THEN
            RAISE EXCEPTION 'Expression Development: source block is absent or belongs to a different Work'
              USING ERRCODE = '55000';
          END IF;
        END LOOP;
      WHEN 'missing_material' THEN
        IF coalesce(btrim(v_payload->>'location'),'')=''
           OR coalesce(btrim(v_payload->>'why_missing'),'')=''
           OR coalesce(v_payload->>'recovery_status','') NOT IN
             ('not_located','conversation_not_recoverable','source_not_yet_transcribed','owner_review_required','partial_recovery') THEN
          RAISE EXCEPTION 'Expression Development: missing material needs an exact location, reason, and recovery state'
            USING ERRCODE = '22023';
        END IF;
      WHEN 'editorial_decision' THEN
        IF coalesce(btrim(v_payload->>'issue'), '') = ''
           OR NOT (v_payload ? 'selected')
           OR jsonb_typeof(coalesce(v_payload->'alternatives','[]'::jsonb)) <> 'array'
           OR jsonb_typeof(coalesce(v_payload->'dependencies','[]'::jsonb)) <> 'array'
           OR coalesce(btrim(v_payload->>'rationale'), '') = ''
           OR coalesce(v_payload->>'evidence_status','') NOT IN
             ('owner_editorial_preference','research_hypothesis','source_observation_unverified','unresolved')
           OR coalesce(v_payload->>'authority','') NOT IN ('owner','editor','researcher','derived') THEN
          RAISE EXCEPTION 'Expression Development: decision requires issue, selection, alternatives, rationale, authority, and non-promoted evidence status'
            USING ERRCODE = '22023';
        END IF;
        FOR v_ref IN SELECT value FROM jsonb_array_elements(coalesce(v_payload->'dependencies','[]'::jsonb)) LOOP
          IF jsonb_typeof(v_ref)<>'object'
             OR coalesce(v_ref->>'event_kind','') NOT IN
               ('manuscript_block','illustration_direction','visual_reference','continuity_entity','continuity_state')
             OR coalesce(btrim(v_ref->>'record_key'),'')='' THEN
            RAISE EXCEPTION 'Expression Development: each decision dependency must identify a manuscript, continuity, or visual record'
              USING ERRCODE = '22023';
          END IF;
        END LOOP;
      WHEN 'continuity_entity' THEN
        IF coalesce(btrim(v_payload->>'entity_type'), '') = ''
           OR coalesce(btrim(v_payload->>'label'), '') = ''
           OR coalesce(v_payload->>'identity_status','') NOT IN
             ('candidate','unresolved','owner_selected','source_observation_unverified') THEN
          RAISE EXCEPTION 'Expression Development: continuity entity requires a provisional identity status'
            USING ERRCODE = '22023';
        END IF;
      WHEN 'continuity_state' THEN
        IF coalesce(btrim(v_payload->>'entity_key'), '') = ''
           OR coalesce(btrim(v_payload->>'state_or_condition'), '') = ''
           OR coalesce(btrim(v_payload->>'operation'), '') = ''
           OR NOT EXISTS (
             SELECT 1 FROM wnph.expression_development_events e
             WHERE e.workspace_id=v_workspace.id AND e.event_kind='continuity_entity'
               AND e.record_key=v_payload->>'entity_key'
               AND NOT EXISTS (SELECT 1 FROM wnph.expression_development_events c WHERE c.supersedes_event_id=e.id)
           ) THEN
          RAISE EXCEPTION 'Expression Development: continuity state requires an active entity and an explicit condition and operation'
            USING ERRCODE = '22023';
        END IF;
      WHEN 'illustration_direction' THEN
        IF jsonb_typeof(v_payload->'direction') <> 'object'
           OR coalesce(v_payload->>'evidence_status','') NOT IN
             ('owner_editorial_preference','research_hypothesis','source_observation_unverified','unresolved') THEN
          RAISE EXCEPTION 'Expression Development: illustration direction must be scoped and epistemically labeled'
            USING ERRCODE = '22023';
        END IF;
      WHEN 'visual_reference' THEN
        IF coalesce(v_payload->>'status','') NOT IN ('exploratory','owner_approved_reference','historical_source_reference') THEN
          RAISE EXCEPTION 'Expression Development: unsupported visual reference status' USING ERRCODE = '22023';
        END IF;
        IF v_payload->>'status'='historical_source_reference' THEN
          IF coalesce(v_payload->>'source_asset_key','') = '' OR NOT EXISTS (
            SELECT 1 FROM wnph.publication_source_assets sa
            JOIN wnph.publication_source_packages sp ON sp.id=sa.source_package_id
            JOIN wnph.expressions se ON se.id=sp.expression_id
            WHERE sa.asset_key=v_payload->>'source_asset_key' AND se.work_id=v_workspace.work_id
          ) THEN
            RAISE EXCEPTION 'Expression Development: historical visual evidence must resolve to a source asset from the same Work'
              USING ERRCODE = '55000';
          END IF;
        ELSIF coalesce(v_payload->>'sha256','') !~ '^[0-9a-f]{64}$'
           OR coalesce(btrim(v_payload->>'private_storage_uri'),'') = '' THEN
          RAISE EXCEPTION 'Expression Development: original visual asset requires a private URI and content hash'
            USING ERRCODE = '22023';
        END IF;
        IF v_payload->>'status'='owner_approved_reference' AND NOT EXISTS (
          SELECT 1 FROM wnph.expression_development_events d
          WHERE d.workspace_id=v_workspace.id AND d.event_kind='editorial_decision'
            AND d.record_key=v_payload->>'approval_decision_key'
            AND d.payload->>'authority'='owner'
            AND NOT EXISTS (SELECT 1 FROM wnph.expression_development_events c WHERE c.supersedes_event_id=d.id)
        ) THEN
          RAISE EXCEPTION 'Expression Development: approved visual reference requires an active owner decision'
            USING ERRCODE = '55000';
        END IF;
      WHEN 'composition_member' THEN
        IF coalesce(btrim(v_payload->>'member_expression_key'), '') = ''
           OR coalesce(v_payload->>'membership_status','') NOT IN ('included','proposed','unresolved')
           OR coalesce((v_payload->>'sequence_ordinal')::integer,-1) < 0 THEN
          RAISE EXCEPTION 'Expression Development: composition membership requires an explicit member, order, and state'
            USING ERRCODE = '22023';
        END IF;
        IF NOT EXISTS (
          SELECT 1 FROM wnph.expressions e
          WHERE e.canonical_key=v_payload->>'member_expression_key'
            AND e.id <> v_workspace.expression_id
        ) THEN
          RAISE EXCEPTION 'Expression Development: composition member must be a distinct existing Expression'
            USING ERRCODE = '55000';
        END IF;
      WHEN 'research_packet_reference' THEN
        IF coalesce(btrim(v_payload->>'packet_key'), '') = ''
           OR coalesce(btrim(v_payload->>'packet_version'), '') = ''
           OR coalesce(v_payload->>'sha256','') !~ '^[0-9a-f]{64}$'
           OR v_payload ? 'packet_body' THEN
          RAISE EXCEPTION 'Expression Development: research reference requires a frozen packet key/version/hash and must not embed packet content'
            USING ERRCODE = '22023';
        END IF;
      WHEN 'next_step' THEN
        IF coalesce(btrim(v_payload->>'operation'), '') = ''
           OR coalesce(btrim(v_payload->>'continuation_point'), '') = '' THEN
          RAISE EXCEPTION 'Expression Development: continuation requires an exact next operation and point'
            USING ERRCODE = '22023';
        END IF;
    END CASE;

    IF v_supersedes IS NULL THEN
      IF EXISTS (
        SELECT 1 FROM wnph.expression_development_events e
        WHERE e.workspace_id=v_workspace.id AND e.event_kind=v_kind AND e.record_key=v_key
          AND NOT EXISTS (SELECT 1 FROM wnph.expression_development_events c WHERE c.supersedes_event_id=e.id)
      ) THEN
        RAISE EXCEPTION 'Expression Development: active record already exists; supersede it explicitly'
          USING ERRCODE = '23505';
      END IF;
    ELSE
      SELECT * INTO v_old FROM wnph.expression_development_events WHERE id=v_supersedes;
      IF v_old.id IS NULL OR v_old.workspace_id<>v_workspace.id
         OR v_old.event_kind<>v_kind OR v_old.record_key<>v_key
         OR EXISTS (SELECT 1 FROM wnph.expression_development_events c WHERE c.supersedes_event_id=v_old.id) THEN
        RAISE EXCEPTION 'Expression Development: supersession must target the active record version in this workspace'
          USING ERRCODE = '55000';
      END IF;
    END IF;

    INSERT INTO wnph.expression_development_events(
      id, workspace_id, operation_id, event_ordinal, event_kind, record_key,
      payload, supersedes_event_id, payload_sha256
    ) VALUES (
      v_event_id, v_workspace.id, v_operation.id, v_count, v_kind, v_key,
      v_payload, v_supersedes,
      encode(extensions.digest(convert_to(v_payload::text,'UTF8'),'sha256'),'hex')
    );
    v_count := v_count + 1;
  END LOOP;

  UPDATE wnph.expression_development_workspaces
  SET current_revision = v_revision
  WHERE id = v_workspace.id;

  RETURN v_operation.response;
END;
$function$;

CREATE OR REPLACE FUNCTION public.wnph_expression_development_packet_v1(
  p_workspace_key text,
  p_context_block_keys text[] DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO 'pg_catalog', 'wnph', 'public'
AS $function$
DECLARE
  v_workspace wnph.expression_development_workspaces%ROWTYPE;
  v_expression wnph.expressions%ROWTYPE;
  v_work wnph.historical_works%ROWTYPE;
  v_case wnph.recovery_cases%ROWTYPE;
  v_blocks jsonb;
  v_packet jsonb;
BEGIN
  IF p_context_block_keys IS NOT NULL AND cardinality(p_context_block_keys) > 100 THEN
    RAISE EXCEPTION 'Expression Development: at most 100 context blocks may be requested'
      USING ERRCODE = '22023';
  END IF;
  SELECT * INTO v_workspace FROM wnph.expression_development_workspaces WHERE canonical_key=p_workspace_key;
  IF v_workspace.id IS NULL THEN
    RAISE EXCEPTION 'Expression Development: workspace not found' USING ERRCODE = 'P0002';
  END IF;
  SELECT * INTO v_expression FROM wnph.expressions WHERE id=v_workspace.expression_id;
  SELECT * INTO v_work FROM wnph.historical_works WHERE id=v_workspace.work_id;
  IF v_workspace.recovery_case_id IS NOT NULL THEN
    SELECT * INTO v_case FROM wnph.recovery_cases WHERE id=v_workspace.recovery_case_id;
    IF v_case.work_id <> v_workspace.work_id THEN
      RAISE EXCEPTION 'Expression Development: stored Recovery Case identity mismatch' USING ERRCODE = '55000';
    END IF;
  END IF;

  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'record_key',e.record_key,
    'event_id',e.id,
    'revision',o.revision,
    'payload',e.payload
  ) ORDER BY coalesce((e.payload->>'ordinal')::integer, o.revision), e.record_key), '[]'::jsonb)
  INTO v_blocks
  FROM wnph.expression_development_events e
  JOIN wnph.expression_development_operations o ON o.id=e.operation_id
  WHERE e.workspace_id=v_workspace.id AND e.event_kind='manuscript_block'
    AND NOT EXISTS (SELECT 1 FROM wnph.expression_development_events c WHERE c.supersedes_event_id=e.id)
    AND coalesce(e.payload->>'block_state','active') <> 'deleted'
    AND (p_context_block_keys IS NOT NULL AND e.record_key=ANY(p_context_block_keys)
         OR p_context_block_keys IS NULL AND e.record_key IN (
           SELECT recent.record_key FROM wnph.expression_development_events recent
           JOIN wnph.expression_development_operations ro ON ro.id=recent.operation_id
           WHERE recent.workspace_id=v_workspace.id AND recent.event_kind='manuscript_block'
             AND NOT EXISTS (SELECT 1 FROM wnph.expression_development_events rc WHERE rc.supersedes_event_id=recent.id)
             AND coalesce(recent.payload->>'block_state','active') <> 'deleted'
           ORDER BY coalesce((recent.payload->>'ordinal')::integer, ro.revision) DESC
           LIMIT 20
         ));

  SELECT jsonb_build_object(
    'packet_contract','wnph_expression_development_packet_v1',
    'authority_boundary',jsonb_build_object(
      'private_development',true,
      'source_verified',false,
      'publication_admitted',false,
      'publication_released',false,
      'derived_summaries_are_not_authoritative',true
    ),
    'identity',jsonb_build_object(
      'workspace_id',v_workspace.id,
      'workspace_key',v_workspace.canonical_key,
      'work_id',v_work.id,
      'work_key',v_work.canonical_key,
      'work_label',v_work.canonical_label,
      'expression_id',v_expression.id,
      'expression_key',v_expression.canonical_key,
      'expression_type',v_expression.expression_type,
      'expression_status',v_expression.status,
      'development_mode',v_workspace.development_mode,
      'recovery_case_key',v_case.canonical_key,
      'revision',v_workspace.current_revision
    ),
    'authoritative_records',jsonb_build_object(
      'manuscript_blocks',v_blocks,
      'missing_material_records',(
        SELECT coalesce(jsonb_agg(jsonb_build_object('record_key',e.record_key,'event_id',e.id,'payload',e.payload)
          ORDER BY e.record_key), '[]'::jsonb)
        FROM wnph.expression_development_events e
        WHERE e.workspace_id=v_workspace.id AND e.event_kind='missing_material'
          AND NOT EXISTS (SELECT 1 FROM wnph.expression_development_events c WHERE c.supersedes_event_id=e.id)
      ),
      'editorial_profiles',(
        SELECT coalesce(jsonb_agg(jsonb_build_object(
          'profile_id',p.id,'profile_key',p.canonical_key,'profile_version',p.profile_version,
          'scope_kind',p.scope_kind,'scope_key',p.scope_key,'authority_ref',p.authority_ref,
          'profile_data',p.profile_data,'supersedes_profile_id',p.supersedes_profile_id,
          'active',NOT EXISTS (SELECT 1 FROM wnph.expression_development_profiles n WHERE n.supersedes_profile_id=p.id),
          'explicit_method_adoption',EXISTS (
            SELECT 1 FROM wnph.expression_development_workspace_profiles a
            WHERE a.workspace_id=v_workspace.id AND a.profile_id=p.id
              AND a.application_status='adopted'
              AND NOT EXISTS (SELECT 1 FROM wnph.expression_development_workspace_profiles z WHERE z.supersedes_link_id=a.id)
          )
        ) ORDER BY CASE p.scope_kind WHEN 'publishing_house' THEN 1 WHEN 'development_mode' THEN 2 WHEN 'methodology' THEN 3 WHEN 'expression' THEN 4 ELSE 5 END, p.canonical_key, p.profile_version), '[]'::jsonb)
        FROM wnph.expression_development_profiles p
        WHERE (p.scope_kind='publishing_house'
          OR (p.scope_kind='development_mode' AND p.scope_key=v_workspace.development_mode)
          OR (p.scope_kind='expression' AND p.scope_expression_id=v_workspace.expression_id)
          OR (p.scope_kind='passage' AND p.scope_expression_id=v_workspace.expression_id
              AND p.scope_key=ANY(coalesce(p_context_block_keys,ARRAY[]::text[])))
          OR (p.scope_kind='methodology' AND EXISTS (
              SELECT 1 FROM wnph.expression_development_workspace_profiles a
              WHERE a.workspace_id=v_workspace.id AND a.profile_id=p.id
                AND a.application_status='adopted'
                AND NOT EXISTS (SELECT 1 FROM wnph.expression_development_workspace_profiles z WHERE z.supersedes_link_id=a.id)
          )))
      ),
      'editorial_decisions',(
        SELECT coalesce(jsonb_agg(jsonb_build_object('record_key',e.record_key,'event_id',e.id,'payload',e.payload)
          ORDER BY o.revision DESC), '[]'::jsonb)
        FROM wnph.expression_development_events e JOIN wnph.expression_development_operations o ON o.id=e.operation_id
        WHERE e.workspace_id=v_workspace.id AND e.event_kind='editorial_decision'
          AND NOT EXISTS (SELECT 1 FROM wnph.expression_development_events c WHERE c.supersedes_event_id=e.id)
      ),
      'continuity_entities',(
        SELECT coalesce(jsonb_agg(jsonb_build_object('record_key',e.record_key,'event_id',e.id,'payload',e.payload)
          ORDER BY e.record_key), '[]'::jsonb)
        FROM wnph.expression_development_events e
        WHERE e.workspace_id=v_workspace.id AND e.event_kind='continuity_entity'
          AND NOT EXISTS (SELECT 1 FROM wnph.expression_development_events c WHERE c.supersedes_event_id=e.id)
      ),
      'continuity_states',(
        SELECT coalesce(jsonb_agg(jsonb_build_object('record_key',e.record_key,'event_id',e.id,'payload',e.payload)
          ORDER BY e.record_key), '[]'::jsonb)
        FROM wnph.expression_development_events e
        WHERE e.workspace_id=v_workspace.id AND e.event_kind='continuity_state'
          AND NOT EXISTS (SELECT 1 FROM wnph.expression_development_events c WHERE c.supersedes_event_id=e.id)
      ),
      'illustration_directions',(
        SELECT coalesce(jsonb_agg(jsonb_build_object('record_key',e.record_key,'event_id',e.id,'payload',e.payload)
          ORDER BY e.record_key), '[]'::jsonb)
        FROM wnph.expression_development_events e
        WHERE e.workspace_id=v_workspace.id AND e.event_kind='illustration_direction'
          AND NOT EXISTS (SELECT 1 FROM wnph.expression_development_events c WHERE c.supersedes_event_id=e.id)
      ),
      'visual_references',(
        SELECT coalesce(jsonb_agg(jsonb_build_object('record_key',e.record_key,'event_id',e.id,'payload',e.payload)
          ORDER BY e.record_key), '[]'::jsonb)
        FROM wnph.expression_development_events e
        WHERE e.workspace_id=v_workspace.id AND e.event_kind='visual_reference'
          AND NOT EXISTS (SELECT 1 FROM wnph.expression_development_events c WHERE c.supersedes_event_id=e.id)
      ),
      'composition_members',(
        SELECT coalesce(jsonb_agg(jsonb_build_object('record_key',e.record_key,'event_id',e.id,'payload',e.payload)
          ORDER BY coalesce((e.payload->>'sequence_ordinal')::integer,0)), '[]'::jsonb)
        FROM wnph.expression_development_events e
        WHERE e.workspace_id=v_workspace.id AND e.event_kind='composition_member'
          AND NOT EXISTS (SELECT 1 FROM wnph.expression_development_events c WHERE c.supersedes_event_id=e.id)
      ),
      'research_packet_references',(
        SELECT coalesce(jsonb_agg(jsonb_build_object('record_key',e.record_key,'event_id',e.id,'payload',e.payload)
          ORDER BY e.record_key), '[]'::jsonb)
        FROM wnph.expression_development_events e
        WHERE e.workspace_id=v_workspace.id AND e.event_kind='research_packet_reference'
          AND NOT EXISTS (SELECT 1 FROM wnph.expression_development_events c WHERE c.supersedes_event_id=e.id)
      ),
      'next_step',(
        SELECT jsonb_build_object('record_key',e.record_key,'event_id',e.id,'payload',e.payload)
        FROM wnph.expression_development_events e
        WHERE e.workspace_id=v_workspace.id AND e.event_kind='next_step'
          AND NOT EXISTS (SELECT 1 FROM wnph.expression_development_events c WHERE c.supersedes_event_id=e.id)
        ORDER BY e.created_at DESC LIMIT 1
      ),
      'reconsideration_queue',(
        SELECT coalesce(jsonb_agg(jsonb_build_object(
          'superseded_decision_key',d.record_key,
          'superseded_decision_event_id',d.id,
          'superseding_event_id',sup.id,
          'dependency',dep.value,
          'dependent_record_current',EXISTS (
            SELECT 1 FROM wnph.expression_development_events target
            WHERE target.workspace_id=v_workspace.id
              AND target.event_kind=dep.value->>'event_kind'
              AND target.record_key=dep.value->>'record_key'
              AND NOT EXISTS (SELECT 1 FROM wnph.expression_development_events tc WHERE tc.supersedes_event_id=target.id)
          )
        ) ORDER BY d.record_key, dep.ordinality), '[]'::jsonb)
        FROM wnph.expression_development_events d
        JOIN wnph.expression_development_events sup ON sup.supersedes_event_id=d.id
        CROSS JOIN LATERAL jsonb_array_elements(coalesce(d.payload->'dependencies','[]'::jsonb)) WITH ORDINALITY dep(value,ordinality)
        WHERE d.workspace_id=v_workspace.id AND d.event_kind='editorial_decision'
      ),
      'source_lineage',(
        SELECT coalesce(jsonb_agg(jsonb_build_object(
          'block_key',e.record_key,'block_event_id',e.id,
          'source_refs',coalesce(e.payload->'source_refs','[]'::jsonb)
        ) ORDER BY e.record_key), '[]'::jsonb)
        FROM wnph.expression_development_events e
        WHERE e.workspace_id=v_workspace.id AND e.event_kind='manuscript_block'
          AND NOT EXISTS (SELECT 1 FROM wnph.expression_development_events c WHERE c.supersedes_event_id=e.id)
      )
    ),
    'missing_material',CASE WHEN jsonb_array_length(v_blocks)=0
      THEN jsonb_build_array('No verbatim manuscript blocks are recorded in this workspace.')
      ELSE '[]'::jsonb END,
    'packet_provenance',jsonb_build_object(
      'generated_from_canonical_workspace_records',true,
      'research_payloads_are_not_copied_from_noel',true,
      'research_packet_references_require_separate_governed_custody',true
    )
  ) INTO v_packet;
  RETURN v_packet;
END;
$function$;

REVOKE ALL ON FUNCTION public.wnph_create_expression_development_workspace_v1(text,text,text,text,text,text,text,text,text)
  FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.wnph_record_expression_development_profile_v1(text,integer,text,text,text,text,jsonb,uuid)
  FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.wnph_set_expression_development_methodology_v1(text,uuid,text,uuid,uuid)
  FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.wnph_record_expression_development_operation_v1(text,integer,text,jsonb)
  FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.wnph_expression_development_packet_v1(text,text[])
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.wnph_create_expression_development_workspace_v1(text,text,text,text,text,text,text,text,text)
  TO service_role;
GRANT EXECUTE ON FUNCTION public.wnph_record_expression_development_profile_v1(text,integer,text,text,text,text,jsonb,uuid)
  TO service_role;
GRANT EXECUTE ON FUNCTION public.wnph_set_expression_development_methodology_v1(text,uuid,text,uuid,uuid)
  TO service_role;
GRANT EXECUTE ON FUNCTION public.wnph_record_expression_development_operation_v1(text,integer,text,jsonb)
  TO service_role;
GRANT EXECUTE ON FUNCTION public.wnph_expression_development_packet_v1(text,text[])
  TO service_role;

COMMIT;
