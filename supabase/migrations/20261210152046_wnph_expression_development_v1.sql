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
    'dependency_reconsideration', 'next_step'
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
  v_requested_case_id uuid;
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

  IF p_recovery_case_key IS NOT NULL THEN
    SELECT id INTO v_requested_case_id FROM wnph.recovery_cases WHERE canonical_key=p_recovery_case_key;
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended('wnph-expression-development:' || p_workspace_key, 0));

  SELECT * INTO v_workspace
  FROM wnph.expression_development_workspaces
  WHERE canonical_key = p_workspace_key;
  IF v_workspace.id IS NOT NULL THEN
    SELECT * INTO v_expression FROM wnph.expressions WHERE id = v_workspace.expression_id;
    IF v_workspace.work_id = (SELECT id FROM wnph.historical_works WHERE canonical_key=p_work_key)
       AND v_expression.canonical_key = p_expression_key
       AND v_expression.expression_type = p_expression_type
       AND v_expression.language_code IS NOT DISTINCT FROM p_language_code
       AND v_workspace.recovery_case_id IS NOT DISTINCT FROM v_requested_case_id
       AND (p_recovery_case_key IS NULL OR v_requested_case_id IS NOT NULL)
       AND v_workspace.development_mode = p_development_mode
       AND (p_new_work_label IS NULL OR EXISTS (SELECT 1 FROM wnph.historical_works w
         WHERE w.id=v_workspace.work_id AND w.canonical_label=p_new_work_label
           AND w.work_type IS NOT DISTINCT FROM p_new_work_type
           AND w.language_code IS NOT DISTINCT FROM p_language_code)) THEN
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
     OR jsonb_typeof(p_profile_data) IS DISTINCT FROM 'object'
     OR NOT (p_profile_data ?& ARRAY[
       'audience','purpose','language','voice','fidelity_requirements','naming_conventions',
       'interpretive_constraints','illustration_direction','uncertainty_policy','permitted_operations'
     ])
     OR jsonb_typeof(p_profile_data->'audience') IS DISTINCT FROM 'array'
     OR jsonb_typeof(p_profile_data->'purpose') IS DISTINCT FROM 'string'
     OR coalesce(btrim(p_profile_data->>'purpose'),'')=''
     OR jsonb_typeof(p_profile_data->'language') IS DISTINCT FROM 'string'
     OR coalesce(btrim(p_profile_data->>'language'),'')=''
     OR jsonb_typeof(p_profile_data->'voice') IS DISTINCT FROM 'string'
     OR jsonb_typeof(p_profile_data->'fidelity_requirements') IS DISTINCT FROM 'array'
     OR jsonb_typeof(p_profile_data->'naming_conventions') IS DISTINCT FROM 'object'
     OR jsonb_typeof(p_profile_data->'interpretive_constraints') IS DISTINCT FROM 'array'
     OR jsonb_typeof(p_profile_data->'illustration_direction') IS DISTINCT FROM 'object'
     OR jsonb_typeof(p_profile_data->'uncertainty_policy') IS DISTINCT FROM 'string'
     OR jsonb_typeof(p_profile_data->'permitted_operations') IS DISTINCT FROM 'array' THEN
    RAISE EXCEPTION 'Expression Development: profile requires a stable key, version, authority, and all profile domains'
      USING ERRCODE = '22023';
  END IF;
  IF p_scope_kind IS NULL OR p_scope_kind NOT IN ('publishing_house','development_mode','methodology','expression','passage') THEN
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
  WHERE p.id=p_profile_id AND p.scope_kind='methodology'
    AND NOT EXISTS (SELECT 1 FROM wnph.expression_development_profiles n WHERE n.supersedes_profile_id=p.id);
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
  IF p_application_status IS NULL OR p_application_status NOT IN ('adopted','withdrawn') THEN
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
  IF p_expected_revision IS NULL OR p_expected_revision < 0 THEN
    RAISE EXCEPTION 'Expression Development: expected revision is required and must be nonnegative' USING ERRCODE = '22023';
  END IF;
  IF coalesce(btrim(p_workspace_key), '') = '' OR coalesce(btrim(p_operation_key), '') = '' OR p_events IS NULL OR jsonb_typeof(p_events) <> 'array'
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

  IF p_expected_revision IS DISTINCT FROM v_workspace.current_revision THEN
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
           OR jsonb_typeof(v_payload->'text_content') IS DISTINCT FROM 'string'
           OR coalesce(v_payload->>'text_content','') = ''
           OR jsonb_typeof(v_payload->'ordinal') IS DISTINCT FROM 'number'
           OR coalesce(v_payload->>'ordinal','') !~ '^[0-9]+$'
           OR (v_payload->>'ordinal')::numeric < 0 OR (v_payload->>'ordinal')::numeric > 2147483647
           OR jsonb_typeof(v_payload->'source_refs') IS DISTINCT FROM 'array'
           OR coalesce(v_payload->>'content_origin','') NOT IN ('verbatim_recovered','recovered_summary','newly_reconstructed','owner_provided')
           OR (v_payload->>'content_origin'='verbatim_recovered' AND jsonb_array_length(v_payload->'source_refs')=0)
           OR coalesce(v_payload->>'evidence_status','') NOT IN
             ('private_working','owner_selected','research_hypothesis','source_observation_unverified','unresolved') THEN
          RAISE EXCEPTION 'Expression Development: manuscript block must remain provisional and include explicit source references'
            USING ERRCODE = '22023';
        END IF;
        FOR v_ref IN SELECT value FROM jsonb_array_elements(coalesce(v_payload->'source_refs','[]'::jsonb)) LOOP
          IF jsonb_typeof(v_ref) IS DISTINCT FROM 'object'
             OR NOT (v_ref ?| ARRAY['expression_key','source_package_key','source_block_key','source_block_id','source_asset_key','source_asset_id','locator'])
             OR (v_ref ? 'locator' AND coalesce(btrim(v_ref->>'source_system'),'')='')
             OR (v_ref ? 'locator' AND jsonb_typeof(v_ref->'locator') NOT IN ('string','object'))
             OR (v_ref ? 'locator' AND jsonb_typeof(v_ref->'locator')='string' AND coalesce(btrim(v_ref->>'locator'),'')='')
             OR (v_ref ? 'locator' AND jsonb_typeof(v_ref->'locator')='object' AND v_ref->'locator'='{}'::jsonb)
             OR coalesce(btrim(v_ref->>'expression_key'),'')='' AND coalesce(btrim(v_ref->>'source_package_key'),'')=''
                AND coalesce(btrim(v_ref->>'source_block_key'),'')='' AND coalesce(btrim(v_ref->>'source_asset_key'),'')=''
                AND NOT (v_ref ? 'locator') THEN
            RAISE EXCEPTION 'Expression Development: source reference must be a nonempty recognized locator object'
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
              AND se.work_id=v_workspace.work_id AND sp.package_status<>'retired'
              AND NOT EXISTS (SELECT 1 FROM wnph.publication_source_packages n WHERE n.supersedes_package_id=sp.id)
          ) THEN
            RAISE EXCEPTION 'Expression Development: source package reference is absent or belongs to another Work'
              USING ERRCODE = '55000';
          END IF;
          IF (nullif(v_ref->>'source_block_id','') IS NOT NULL AND nullif(v_ref->>'source_block_key','') IS NULL)
             OR (nullif(v_ref->>'source_asset_id','') IS NOT NULL AND nullif(v_ref->>'source_asset_key','') IS NULL) THEN
            RAISE EXCEPTION 'Expression Development: source asset/block ids cannot be supplied without their stable key'
              USING ERRCODE='22023';
          END IF;
          IF nullif(v_ref->>'source_block_key','') IS NOT NULL
             AND (nullif(v_ref->>'source_package_key','') IS NULL
               OR coalesce(btrim(v_ref->>'source_block_id'),'') !~ '^[0-9a-fA-F-]{36}$') THEN
            RAISE EXCEPTION 'Expression Development: source block references require exact package key and block id' USING ERRCODE='22023';
          END IF;
          IF nullif(v_ref->>'source_block_key','') IS NOT NULL AND NOT EXISTS (
            SELECT 1 FROM wnph.publication_source_blocks sb
            JOIN wnph.publication_source_packages sp ON sp.id = sb.source_package_id
            JOIN wnph.expressions se ON se.id = sp.expression_id
            WHERE sb.id=(v_ref->>'source_block_id')::uuid
              AND sb.block_key = v_ref->>'source_block_key'
              AND sp.canonical_key=v_ref->>'source_package_key' AND se.work_id = v_workspace.work_id
              AND sp.package_status<>'retired'
              AND NOT EXISTS (SELECT 1 FROM wnph.publication_source_packages newer_package WHERE newer_package.supersedes_package_id=sp.id)
              AND NOT EXISTS (SELECT 1 FROM wnph.publication_source_blocks newer WHERE newer.supersedes_block_id=sb.id)
          ) THEN
            RAISE EXCEPTION 'Expression Development: source block is absent or belongs to a different Work'
              USING ERRCODE = '55000';
          END IF;
          IF nullif(v_ref->>'source_asset_key','') IS NOT NULL
             AND (nullif(v_ref->>'source_package_key','') IS NULL
               OR coalesce(btrim(v_ref->>'source_asset_id'),'') !~ '^[0-9a-fA-F-]{36}$') THEN
            RAISE EXCEPTION 'Expression Development: source asset references require exact package key and asset id' USING ERRCODE='22023';
          END IF;
          IF nullif(v_ref->>'source_asset_key','') IS NOT NULL AND NOT EXISTS (
            SELECT 1 FROM wnph.publication_source_assets sa
            JOIN wnph.publication_source_packages sp ON sp.id=sa.source_package_id
            JOIN wnph.expressions se ON se.id=sp.expression_id
            WHERE sa.id=(v_ref->>'source_asset_id')::uuid AND sa.asset_key=v_ref->>'source_asset_key'
              AND sp.canonical_key=v_ref->>'source_package_key' AND se.work_id=v_workspace.work_id
              AND sp.package_status<>'retired'
              AND NOT EXISTS (SELECT 1 FROM wnph.publication_source_packages newer_package WHERE newer_package.supersedes_package_id=sp.id)
              AND NOT EXISTS (SELECT 1 FROM wnph.publication_source_assets newer WHERE newer.supersedes_asset_id=sa.id)
          ) THEN
            RAISE EXCEPTION 'Expression Development: source asset is absent, superseded, or belongs to a different Work'
              USING ERRCODE='55000';
          END IF;
          IF nullif(v_ref->>'source_block_key','') IS NOT NULL
             AND nullif(v_ref->>'source_package_key','') IS NOT NULL
             AND NOT EXISTS (
               SELECT 1 FROM wnph.publication_source_blocks sb
               JOIN wnph.publication_source_packages sp ON sp.id=sb.source_package_id
               WHERE sb.block_key=v_ref->>'source_block_key' AND sp.canonical_key=v_ref->>'source_package_key'
             ) THEN
            RAISE EXCEPTION 'Expression Development: source block and package reference identify different records'
              USING ERRCODE='55000';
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
           OR NOT (v_payload ? 'selected') OR v_payload->'selected'='null'::jsonb
           OR jsonb_typeof(v_payload->'alternatives') IS DISTINCT FROM 'array'
           OR jsonb_typeof(v_payload->'dependencies') IS DISTINCT FROM 'array'
           OR coalesce(btrim(v_payload->>'rationale'), '') = ''
           OR coalesce(v_payload->>'evidence_status','') NOT IN
             ('owner_editorial_preference','research_hypothesis','source_observation_unverified','unresolved')
           OR coalesce(v_payload->>'authority','') NOT IN ('owner','editor','researcher','derived')
           OR coalesce(v_payload->>'scope','') NOT IN ('global','context') THEN
          RAISE EXCEPTION 'Expression Development: decision requires issue, selection, alternatives, rationale, authority, and non-promoted evidence status'
            USING ERRCODE = '22023';
        END IF;
        FOR v_ref IN SELECT value FROM jsonb_array_elements(coalesce(v_payload->'dependencies','[]'::jsonb)) LOOP
          IF jsonb_typeof(v_ref)<>'object'
             OR coalesce(v_ref->>'event_kind','') NOT IN
               ('manuscript_block','illustration_direction','visual_reference','continuity_entity','continuity_state')
             OR coalesce(btrim(v_ref->>'record_key'),'')=''
             OR coalesce(btrim(v_ref->>'event_id'),'') !~ '^[0-9a-fA-F-]{36}$' THEN
            RAISE EXCEPTION 'Expression Development: each decision dependency must identify the exact manuscript, continuity, or visual event'
              USING ERRCODE = '22023';
          END IF;
        END LOOP;
        IF jsonb_array_length(v_payload->'dependencies') <>
          (SELECT count(DISTINCT (dep.value->>'event_kind',dep.value->>'record_key'))
           FROM jsonb_array_elements(v_payload->'dependencies') dep(value)) THEN
          RAISE EXCEPTION 'Expression Development: decision dependencies must not repeat a record identity'
            USING ERRCODE='22023';
        END IF;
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
        IF jsonb_typeof(v_payload->'direction') IS DISTINCT FROM 'object'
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
          IF coalesce(btrim(v_payload->>'source_asset_key'),'') = ''
             OR coalesce(btrim(v_payload->>'source_asset_id'),'') !~ '^[0-9a-fA-F-]{36}$'
             OR NOT EXISTS (
               SELECT 1 FROM wnph.publication_source_assets sa
               JOIN wnph.publication_source_packages sp ON sp.id=sa.source_package_id
               JOIN wnph.expressions se ON se.id=sp.expression_id
               WHERE sa.id=(v_payload->>'source_asset_id')::uuid
                 AND sa.asset_key=v_payload->>'source_asset_key' AND se.work_id=v_workspace.work_id
                 AND sp.package_status<>'retired'
                 AND NOT EXISTS (SELECT 1 FROM wnph.publication_source_packages newer_package WHERE newer_package.supersedes_package_id=sp.id)
                 AND NOT EXISTS (SELECT 1 FROM wnph.publication_source_assets n WHERE n.supersedes_asset_id=sa.id)
             ) THEN
            RAISE EXCEPTION 'Expression Development: historical visual evidence must bind the exact active source asset id and key from the same Work'
              USING ERRCODE = '55000';
          END IF;
        ELSIF coalesce(v_payload->>'sha256','') !~ '^[0-9a-f]{64}$'
           OR coalesce(btrim(v_payload->>'private_storage_uri'),'') = ''
           OR coalesce(btrim(v_payload->'asset_identity'->>'asset_key'),'')=''
           OR coalesce(btrim(v_payload->'asset_identity'->>'version'),'')=''
           OR v_payload->'asset_identity'->>'sha256' IS DISTINCT FROM v_payload->>'sha256'
           OR v_payload->'asset_identity'->>'private_storage_uri' IS DISTINCT FROM v_payload->>'private_storage_uri' THEN
          RAISE EXCEPTION 'Expression Development: original visual asset requires a private URI and content hash'
            USING ERRCODE = '22023';
        END IF;
        IF v_payload->>'status'='owner_approved_reference' THEN
          IF jsonb_typeof(v_payload->'asset_identity') IS DISTINCT FROM 'object'
             OR coalesce(btrim(v_payload->>'approval_decision_event_id'),'') !~ '^[0-9a-fA-F-]{36}$'
             OR NOT EXISTS (
               SELECT 1 FROM wnph.expression_development_events d
               WHERE d.workspace_id=v_workspace.id AND d.id=(v_payload->>'approval_decision_event_id')::uuid
                 AND d.event_kind='editorial_decision'
                 AND d.payload->>'authority'='owner'
                 AND d.payload->>'evidence_status'='owner_editorial_preference'
                 AND d.payload->'selected'->'asset_identity'=v_payload->'asset_identity'
                 AND NOT EXISTS (SELECT 1 FROM wnph.expression_development_events c WHERE c.supersedes_event_id=d.id)
             ) THEN
            RAISE EXCEPTION 'Expression Development: owner approval must name the exact active decision and exact authorized asset identity'
              USING ERRCODE = '55000';
          END IF;
          IF NOT ((coalesce(btrim(v_payload->'asset_identity'->>'asset_key'),'')<>''
                    AND coalesce(btrim(v_payload->'asset_identity'->>'version'),'')<>''
                    AND coalesce(v_payload->'asset_identity'->>'sha256','') ~ '^[0-9a-f]{64}$')
               OR (coalesce(btrim(v_payload->'asset_identity'->>'source_asset_key'),'')<>''
                    AND coalesce(btrim(v_payload->'asset_identity'->>'source_asset_id'),'') ~ '^[0-9a-fA-F-]{36}$')) THEN
            RAISE EXCEPTION 'Expression Development: approved asset identity requires an immutable key/version/hash or exact source asset id/key'
              USING ERRCODE = '22023';
          END IF;
        END IF;
      WHEN 'composition_member' THEN
        IF coalesce(btrim(v_payload->>'member_expression_key'), '') = ''
           OR coalesce(v_payload->>'membership_status','') NOT IN ('included','proposed','unresolved')
           OR jsonb_typeof(v_payload->'sequence_ordinal') IS DISTINCT FROM 'number'
           OR coalesce(v_payload->>'sequence_ordinal','') !~ '^[0-9]+$'
           OR (v_payload->>'sequence_ordinal')::numeric < 0 THEN
          RAISE EXCEPTION 'Expression Development: composition membership requires an explicit member, order, and state'
            USING ERRCODE = '22023';
        END IF;
        IF EXISTS (
          SELECT 1 FROM wnph.expression_development_events e
          WHERE e.workspace_id=v_workspace.id AND e.event_kind='composition_member'
            AND NOT EXISTS (SELECT 1 FROM wnph.expression_development_events c WHERE c.supersedes_event_id=e.id)
            AND (e.payload->>'member_expression_key'=v_payload->>'member_expression_key'
              OR e.payload->>'sequence_ordinal'=v_payload->>'sequence_ordinal')
        ) THEN
          RAISE EXCEPTION 'Expression Development: active composition member and sequence ordinal must be unique' USING ERRCODE = '23505';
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
           OR v_payload ? 'packet_body'
           OR coalesce(btrim(v_payload->>'source_system'),'')=''
           OR coalesce(v_payload->>'verification_status','unverified_locator')<>'unverified_locator'
           OR coalesce((v_payload->>'verified')::boolean,false) THEN
          RAISE EXCEPTION 'Expression Development: research reference is only an unverified locator until the governed bridge resolves a frozen record'
            USING ERRCODE = '22023';
        END IF;
        v_payload := v_payload || jsonb_build_object('verification_status','unverified_locator','verified',false);
      WHEN 'dependency_reconsideration' THEN
        IF coalesce(btrim(v_payload->>'decision_event_id'),'') !~ '^[0-9a-fA-F-]{36}$'
           OR coalesce(btrim(v_payload->>'superseding_decision_event_id'),'') !~ '^[0-9a-fA-F-]{36}$'
           OR coalesce(btrim(v_payload->>'dependent_event_id'),'') !~ '^[0-9a-fA-F-]{36}$'
           OR coalesce(v_payload->>'disposition','') NOT IN ('reconsidered','not_applicable')
           OR coalesce(btrim(v_payload->>'reason'),'')='' THEN
          RAISE EXCEPTION 'Expression Development: reconsideration must name exact governing and dependent events, disposition, and reason' USING ERRCODE='22023';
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

  IF EXISTS (
    SELECT 1
    FROM wnph.expression_development_events d
    CROSS JOIN LATERAL jsonb_array_elements(coalesce(d.payload->'dependencies','[]'::jsonb)) dep(value)
    WHERE d.operation_id=v_operation.id AND d.event_kind='editorial_decision'
      AND NOT EXISTS (
        SELECT 1 FROM wnph.expression_development_events target
        WHERE target.id=(dep.value->>'event_id')::uuid
          AND target.workspace_id=v_workspace.id
          AND target.event_kind=dep.value->>'event_kind'
          AND target.record_key=dep.value->>'record_key'
      )
  ) THEN
    RAISE EXCEPTION 'Expression Development: decision dependency event identity does not resolve inside this workspace'
      USING ERRCODE = '55000';
  END IF;
  IF EXISTS (
    SELECT 1 FROM wnph.expression_development_events r
    WHERE r.operation_id=v_operation.id AND r.event_kind='dependency_reconsideration'
      AND NOT EXISTS (
        SELECT 1 FROM wnph.expression_development_events oldd
        JOIN wnph.expression_development_events newd ON newd.id=(r.payload->>'superseding_decision_event_id')::uuid
        JOIN wnph.expression_development_events target ON target.id=(r.payload->>'dependent_event_id')::uuid
        WHERE oldd.id=(r.payload->>'decision_event_id')::uuid
          AND oldd.workspace_id=v_workspace.id AND newd.workspace_id=v_workspace.id
          AND target.workspace_id=v_workspace.id
          AND oldd.event_kind='editorial_decision' AND newd.event_kind='editorial_decision'
          AND target.event_kind IN ('manuscript_block','illustration_direction','visual_reference','continuity_entity','continuity_state')
          AND EXISTS (SELECT 1 FROM jsonb_array_elements(coalesce(oldd.payload->'dependencies','[]'::jsonb)) dep(value)
            JOIN wnph.expression_development_events dependency_event
              ON dependency_event.id=(dep.value->>'event_id')::uuid
            WHERE dependency_event.workspace_id=v_workspace.id
              AND dependency_event.event_kind=target.event_kind
              AND dependency_event.record_key=target.record_key
              AND dep.value->>'event_kind'=target.event_kind
              AND dep.value->>'record_key'=target.record_key)
          AND EXISTS (SELECT 1 FROM wnph.expression_development_events child WHERE child.supersedes_event_id=oldd.id AND child.id=newd.id)
      )
  ) THEN
    RAISE EXCEPTION 'Expression Development: reconsideration does not match a recorded governing dependency and supersession'
      USING ERRCODE = '55000';
  END IF;

  UPDATE wnph.expression_development_workspaces
  SET current_revision = v_revision
  WHERE id = v_workspace.id;

  RETURN v_operation.response;
END;
$function$;

CREATE OR REPLACE FUNCTION public.wnph_expression_development_packet_v2(
  p_workspace_key text,
  p_context_block_keys text[],
  p_block_after_ordinal integer,
  p_block_after_record_key text,
  p_block_page_size integer,
  p_support_after_revision integer,
  p_support_after_ordinal integer,
  p_support_page_size integer,
  p_reconsideration_after_decision_id uuid,
  p_reconsideration_after_dependency_ordinal integer,
  p_reconsideration_page_size integer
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
  v_profiles jsonb;
  v_support jsonb;
  v_reconsideration jsonb;
  v_reconsideration_has_more boolean;
  v_next_reconsideration_decision_id uuid;
  v_next_reconsideration_ordinal integer;
  v_block_has_more boolean;
  v_support_has_more boolean;
  v_next_revision integer;
  v_next_ordinal integer;
  v_next_block_ordinal integer;
  v_next_block_key text;
  v_unresolved_block_keys text[];
  v_total_blocks integer;
  v_context_state text;
  v_packet jsonb;
BEGIN
  IF p_support_after_revision IS NULL OR p_support_after_revision < 0
     OR p_support_after_ordinal IS NULL OR p_support_after_ordinal < -1
     OR p_support_page_size IS NULL OR p_support_page_size < 1 OR p_support_page_size > 100
     OR p_reconsideration_after_dependency_ordinal IS NULL OR p_reconsideration_after_dependency_ordinal < 0
     OR (p_reconsideration_after_decision_id IS NULL AND p_reconsideration_after_dependency_ordinal<>0)
     OR p_reconsideration_page_size IS NULL OR p_reconsideration_page_size<1 OR p_reconsideration_page_size>100
     OR p_block_after_ordinal IS NULL OR p_block_after_ordinal < -1
     OR p_block_after_record_key IS NULL OR (p_block_after_ordinal=-1 AND p_block_after_record_key<>'')
     OR (p_block_after_ordinal>=0 AND p_block_after_record_key='')
     OR p_block_page_size IS NULL OR p_block_page_size < 1 OR p_block_page_size > 100
     OR (p_context_block_keys IS NOT NULL AND cardinality(p_context_block_keys) > 100) THEN
    RAISE EXCEPTION 'Expression Development: invalid context or support-page cursor/size'
      USING ERRCODE = '22023';
  END IF;
  SELECT * INTO v_workspace FROM wnph.expression_development_workspaces WHERE canonical_key=p_workspace_key;
  IF v_workspace.id IS NULL THEN RAISE EXCEPTION 'Expression Development: workspace not found' USING ERRCODE = 'P0002'; END IF;
  SELECT * INTO v_expression FROM wnph.expressions WHERE id=v_workspace.expression_id;
  SELECT * INTO v_work FROM wnph.historical_works WHERE id=v_workspace.work_id;
  IF v_expression.id IS NULL OR v_expression.work_id<>v_workspace.work_id OR v_work.id IS NULL THEN
    RAISE EXCEPTION 'Expression Development: workspace identity does not match its Work and Expression' USING ERRCODE='55000';
  END IF;
  IF v_workspace.recovery_case_id IS NOT NULL THEN
    SELECT * INTO v_case FROM wnph.recovery_cases WHERE id=v_workspace.recovery_case_id;
    IF v_case.id IS NULL OR v_case.work_id <> v_workspace.work_id THEN
      RAISE EXCEPTION 'Expression Development: stored Recovery Case identity mismatch' USING ERRCODE = '55000';
    END IF;
  END IF;

  SELECT count(*) INTO v_total_blocks FROM wnph.expression_development_events e
  WHERE e.workspace_id=v_workspace.id AND e.event_kind='manuscript_block'
    AND NOT EXISTS (SELECT 1 FROM wnph.expression_development_events c WHERE c.supersedes_event_id=e.id)
    AND coalesce(e.payload->>'block_state','active')<>'deleted';
  IF p_context_block_keys IS NOT NULL AND cardinality(p_context_block_keys)=0 THEN
    v_context_state := 'empty_selected_context';
    v_blocks := '[]'::jsonb;
    v_block_has_more := false;
  ELSE
    v_context_state := CASE WHEN v_total_blocks=0 THEN 'missing_manuscript'
      WHEN p_block_after_ordinal>=0 THEN 'block_page_continued'
      WHEN p_context_block_keys IS NULL THEN 'block_page_started'
      ELSE 'selected_context' END;
    WITH ordered AS (
      SELECT e.id,e.record_key,e.payload,o.revision,(e.payload->>'ordinal')::integer ordinal,
        row_number() OVER (ORDER BY (e.payload->>'ordinal')::integer,e.record_key) rn
      FROM wnph.expression_development_events e
      JOIN wnph.expression_development_operations o ON o.id=e.operation_id
      WHERE e.workspace_id=v_workspace.id AND e.event_kind='manuscript_block'
        AND NOT EXISTS (SELECT 1 FROM wnph.expression_development_events c WHERE c.supersedes_event_id=e.id)
        AND coalesce(e.payload->>'block_state','active')<>'deleted'
        AND (p_context_block_keys IS NULL OR e.record_key=ANY(p_context_block_keys))
        AND ((e.payload->>'ordinal')::integer,e.record_key) > (p_block_after_ordinal,p_block_after_record_key)
    ), page AS (SELECT * FROM ordered ORDER BY ordinal,record_key LIMIT p_block_page_size+1)
    SELECT coalesce(jsonb_agg(jsonb_build_object('record_key',id_row.record_key,'event_id',id_row.id,
      'revision',id_row.revision,'payload',id_row.payload) ORDER BY id_row.ordinal,id_row.record_key)
        FILTER (WHERE id_row.rn<=p_block_page_size),'[]'::jsonb),
      count(*)>p_block_page_size,
      max(ordinal) FILTER (WHERE rn=p_block_page_size),
      max(record_key) FILTER (WHERE rn=p_block_page_size)
    INTO v_blocks,v_block_has_more,v_next_block_ordinal,v_next_block_key
    FROM page id_row;
  END IF;
  IF p_context_block_keys IS NOT NULL THEN
    SELECT coalesce(array_agg(k),'{}'::text[]) INTO v_unresolved_block_keys
    FROM unnest(p_context_block_keys) k
    WHERE NOT EXISTS (SELECT 1 FROM wnph.expression_development_events e
      WHERE e.workspace_id=v_workspace.id AND e.event_kind='manuscript_block' AND e.record_key=k
        AND NOT EXISTS (SELECT 1 FROM wnph.expression_development_events c WHERE c.supersedes_event_id=e.id)
        AND coalesce(e.payload->>'block_state','active')<>'deleted');
  ELSE
    v_unresolved_block_keys := '{}';
  END IF;
  IF cardinality(coalesce(v_unresolved_block_keys,'{}'::text[]))>0 AND v_total_blocks>0 THEN
    v_context_state := 'selected_keys_not_found';
  END IF;

  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'profile_id',p.id,'profile_key',p.canonical_key,'profile_version',p.profile_version,
    'scope_kind',p.scope_kind,'scope_key',p.scope_key,'authority_ref',p.authority_ref,
    'profile_data',p.profile_data,'supersedes_profile_id',p.supersedes_profile_id,
    'explicit_method_adoption',EXISTS (
      SELECT 1 FROM wnph.expression_development_workspace_profiles a
      WHERE a.workspace_id=v_workspace.id AND a.profile_id=p.id AND a.application_status='adopted'
        AND NOT EXISTS (SELECT 1 FROM wnph.expression_development_workspace_profiles z WHERE z.supersedes_link_id=a.id)
    )
  ) ORDER BY CASE p.scope_kind WHEN 'publishing_house' THEN 1 WHEN 'development_mode' THEN 2 WHEN 'methodology' THEN 3 WHEN 'expression' THEN 4 ELSE 5 END,p.canonical_key,p.profile_version),'[]'::jsonb)
  INTO v_profiles
  FROM wnph.expression_development_profiles p
  WHERE (
    -- An adopted methodology is a pinned version. Newer profile versions do
    -- not replace it until a new adoption link explicitly supersedes it.
    (p.scope_kind='methodology' AND EXISTS (
      SELECT 1 FROM wnph.expression_development_workspace_profiles a
      WHERE a.workspace_id=v_workspace.id AND a.profile_id=p.id AND a.application_status='adopted'
        AND NOT EXISTS (SELECT 1 FROM wnph.expression_development_workspace_profiles z WHERE z.supersedes_link_id=a.id)))
    OR (
      p.scope_kind<>'methodology'
      AND NOT EXISTS (SELECT 1 FROM wnph.expression_development_profiles n WHERE n.supersedes_profile_id=p.id)
      AND ((p.scope_kind='publishing_house')
        OR (p.scope_kind='development_mode' AND p.scope_key=v_workspace.development_mode)
        OR (p.scope_kind='expression' AND p.scope_expression_id=v_workspace.expression_id)
        OR (p.scope_kind='passage' AND p.scope_expression_id=v_workspace.expression_id
          AND p.scope_key=ANY(coalesce(p_context_block_keys,ARRAY[]::text[]))))
    )
  );

  WITH ordered AS (
    SELECT e.id,e.workspace_id,e.event_kind,e.record_key,e.payload,o.revision,e.event_ordinal,
      row_number() OVER (ORDER BY o.revision,e.event_ordinal) rn
    FROM wnph.expression_development_events e JOIN wnph.expression_development_operations o ON o.id=e.operation_id
    WHERE e.workspace_id=v_workspace.id AND e.event_kind<>'manuscript_block'
      AND (o.revision>p_support_after_revision OR (o.revision=p_support_after_revision AND e.event_ordinal>p_support_after_ordinal))
  ), page AS (
    SELECT * FROM ordered ORDER BY revision,event_ordinal LIMIT p_support_page_size+1
  )
  SELECT coalesce(jsonb_agg(jsonb_build_object(
      'event_id',id,'event_kind',event_kind,'record_key',record_key,'revision',revision,
      'event_ordinal',event_ordinal,'active',NOT EXISTS (SELECT 1 FROM wnph.expression_development_events c WHERE c.supersedes_event_id=page.id),
      'payload',CASE WHEN event_kind='research_packet_reference' THEN payload || jsonb_build_object('verified',false,'verification_status','unverified_locator') ELSE payload END
    ) ORDER BY revision,event_ordinal) FILTER (WHERE rn<=p_support_page_size),'[]'::jsonb),
    count(*)>p_support_page_size,
    max(revision) FILTER (WHERE rn=p_support_page_size),
    max(event_ordinal) FILTER (WHERE rn=p_support_page_size)
  INTO v_support,v_support_has_more,v_next_revision,v_next_ordinal FROM page;

  WITH queue AS (
    SELECT d.id decision_id,sup.id superseding_id,target.id dependent_id,dep.value dependency,dep.ordinality dependency_ordinal
    FROM wnph.expression_development_events d
    JOIN wnph.expression_development_events sup ON sup.supersedes_event_id=d.id
      AND NOT EXISTS (SELECT 1 FROM wnph.expression_development_events later WHERE later.supersedes_event_id=sup.id)
    CROSS JOIN LATERAL jsonb_array_elements(coalesce(d.payload->'dependencies','[]'::jsonb)) WITH ORDINALITY dep(value,ordinality)
    JOIN wnph.expression_development_events target ON target.workspace_id=v_workspace.id
      AND target.event_kind=dep.value->>'event_kind' AND target.record_key=dep.value->>'record_key'
      AND NOT EXISTS (SELECT 1 FROM wnph.expression_development_events tc WHERE tc.supersedes_event_id=target.id)
    WHERE d.workspace_id=v_workspace.id AND d.event_kind='editorial_decision'
      AND (p_reconsideration_after_decision_id IS NULL
        OR (d.id,dep.ordinality)>(p_reconsideration_after_decision_id,p_reconsideration_after_dependency_ordinal))
      AND NOT EXISTS (SELECT 1 FROM wnph.expression_development_events done
        WHERE done.workspace_id=v_workspace.id AND done.event_kind='dependency_reconsideration'
          AND done.payload->>'decision_event_id'=d.id::text
          AND done.payload->>'superseding_decision_event_id'=sup.id::text
          AND done.payload->>'dependent_event_id'=target.id::text
          AND NOT EXISTS (SELECT 1 FROM wnph.expression_development_events dc WHERE dc.supersedes_event_id=done.id))
  ), page AS (SELECT *,row_number() OVER (ORDER BY decision_id,dependency_ordinal) rn
    FROM queue ORDER BY decision_id,dependency_ordinal LIMIT p_reconsideration_page_size+1)
  SELECT coalesce(jsonb_agg(jsonb_build_object('superseded_decision_event_id',decision_id,
      'superseding_event_id',superseding_id,'dependency_event_id',(dependency->>'event_id')::uuid,
      'dependent_event_id',dependent_id,'current_target_event_id',dependent_id,
      'dependency',dependency)
      ORDER BY decision_id,dependency_ordinal) FILTER (WHERE rn<=p_reconsideration_page_size),'[]'::jsonb),
    count(*)>p_reconsideration_page_size,
    (array_agg(decision_id ORDER BY decision_id,dependency_ordinal) FILTER (WHERE rn=p_reconsideration_page_size))[1],
    max(dependency_ordinal) FILTER (WHERE rn=p_reconsideration_page_size)
  INTO v_reconsideration,v_reconsideration_has_more,v_next_reconsideration_decision_id,v_next_reconsideration_ordinal
  FROM page;

  SELECT jsonb_build_object(
    'packet_contract','wnph_expression_development_packet_v2',
    'authority_boundary',jsonb_build_object('private_development',true,'source_verified',false,'publication_admitted',false,'publication_released',false,'derived_summaries_are_not_authoritative',true),
    'identity',jsonb_build_object('workspace_id',v_workspace.id,'workspace_key',v_workspace.canonical_key,
      'work_id',v_work.id,'work_key',v_work.canonical_key,'work_label',v_work.canonical_label,
      'expression_id',v_expression.id,'expression_key',v_expression.canonical_key,'expression_type',v_expression.expression_type,
      'expression_status',v_expression.status,'development_mode',v_workspace.development_mode,
      'recovery_case_key',v_case.canonical_key,'revision',v_workspace.current_revision),
    'manuscript_context',jsonb_build_object('selection_state',v_context_state,'total_active_block_count',v_total_blocks,
      'returned_block_count',jsonb_array_length(v_blocks),'requested_block_keys',coalesce(to_jsonb(p_context_block_keys),'null'::jsonb),
      'unresolved_block_keys',to_jsonb(coalesce(v_unresolved_block_keys,'{}'::text[])),'blocks',v_blocks,
      'block_page',jsonb_build_object('limit',p_block_page_size,'has_more',v_block_has_more,
        'next_after_ordinal',CASE WHEN v_block_has_more THEN v_next_block_ordinal ELSE NULL END,
        'next_after_record_key',CASE WHEN v_block_has_more THEN v_next_block_key ELSE NULL END),
      'complete_for_selected_keys',p_block_after_ordinal=-1 AND NOT v_block_has_more
        AND cardinality(coalesce(v_unresolved_block_keys,'{}'::text[]))=0,
      'final_page_for_selected_context',NOT v_block_has_more
        AND cardinality(coalesce(v_unresolved_block_keys,'{}'::text[]))=0),
    'governing_profiles',v_profiles,
    'global_editorial_constraints',coalesce((SELECT jsonb_agg(jsonb_build_object('event_id',e.id,'record_key',e.record_key,'payload',e.payload) ORDER BY o.revision DESC,e.event_ordinal)
      FROM wnph.expression_development_events e JOIN wnph.expression_development_operations o ON o.id=e.operation_id
      WHERE e.workspace_id=v_workspace.id AND e.event_kind='editorial_decision'
        AND e.payload->>'scope'='global'
        AND NOT EXISTS (SELECT 1 FROM wnph.expression_development_events c WHERE c.supersedes_event_id=e.id)),'[]'::jsonb),
    'support_records',v_support,
    'support_page',jsonb_build_object('limit',p_support_page_size,'has_more',v_support_has_more,
      'next_after_revision',CASE WHEN v_support_has_more THEN v_next_revision ELSE NULL END,
      'next_after_event_ordinal',CASE WHEN v_support_has_more THEN v_next_ordinal ELSE NULL END,
      'final_page_for_support_history',NOT v_support_has_more,
      'restart_all_pages_if_workspace_revision_changes',v_workspace.current_revision),
    'reconsideration_queue',v_reconsideration,
    'reconsideration_page',jsonb_build_object('limit',p_reconsideration_page_size,'has_more',v_reconsideration_has_more,
      'restart_all_pages_if_workspace_revision_changes',v_workspace.current_revision,
      'next_after_decision_id',CASE WHEN v_reconsideration_has_more THEN v_next_reconsideration_decision_id ELSE NULL END,
      'next_after_dependency_ordinal',CASE WHEN v_reconsideration_has_more THEN v_next_reconsideration_ordinal ELSE NULL END),
    'packet_provenance',jsonb_build_object('generated_from_canonical_workspace_records',true,
      'research_payloads_are_not_copied_from_noel',true,'research_references_verified',false,
      'support_records_paginated_without_silent_omission',true,
      'reconsideration_records_paginated_without_silent_omission',true,
      'all_packet_pages_require_same_workspace_revision',true)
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
REVOKE ALL ON FUNCTION public.wnph_expression_development_packet_v2(text,text[],integer,text,integer,integer,integer,integer,uuid,integer,integer)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.wnph_create_expression_development_workspace_v1(text,text,text,text,text,text,text,text,text)
  TO service_role;
GRANT EXECUTE ON FUNCTION public.wnph_record_expression_development_profile_v1(text,integer,text,text,text,text,jsonb,uuid)
  TO service_role;
GRANT EXECUTE ON FUNCTION public.wnph_set_expression_development_methodology_v1(text,uuid,text,uuid,uuid)
  TO service_role;
GRANT EXECUTE ON FUNCTION public.wnph_record_expression_development_operation_v1(text,integer,text,jsonb)
  TO service_role;
GRANT EXECUTE ON FUNCTION public.wnph_expression_development_packet_v2(text,text[],integer,text,integer,integer,integer,integer,uuid,integer,integer)
  TO service_role;


-- Public publication reads must use the immutable payload frozen by an exact
-- authorized release. Mutable render inputs remain service-role internals.
REVOKE ALL ON public.v_wnph_expression_media_input_v1,
  public.v_wnph_expression_media_receipts_v1,
  public.v_wnph_expression_publication_raster_input_v1,
  public.v_wnph_expression_render_input_v1,
  public.v_wnph_publication_expression_master_v1
  FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.wnph_publication_expression_snapshot_v4(text)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.wnph_publication_expression_snapshot_v4(text) TO service_role;

-- This internal resolver is deliberately not executable by application roles.
-- Public readers consume only one integrity-checked, exact current release.
CREATE OR REPLACE FUNCTION wnph.resolve_public_publication_release_v1(p_public_slug text)
RETURNS SETOF wnph.publication_releases
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO 'pg_catalog','wnph','public'
AS $function$
  WITH current_candidates AS MATERIALIZED (
    SELECT r.*
    FROM wnph.publication_releases r
    WHERE r.public_slug=p_public_slug
      AND NOT EXISTS (SELECT 1 FROM wnph.publication_releases s WHERE s.supersedes_release_id=r.id)
  )
  SELECT r.*
  FROM current_candidates r
  JOIN wnph.expressions e ON e.id=r.expression_id AND e.work_id=r.work_id
  WHERE (SELECT count(*) FROM current_candidates)=1
    AND r.release_state='released'
    AND r.public_payload IS NOT NULL
    AND r.payload_sha256 IS NOT NULL
    AND r.payload_sha256=encode(extensions.digest(convert_to(r.public_payload::text,'UTF8'),'sha256'),'hex')
$function$;
REVOKE ALL ON FUNCTION wnph.resolve_public_publication_release_v1(text) FROM PUBLIC, anon, authenticated, service_role;

CREATE OR REPLACE FUNCTION public.wnph_publication_release_v1(p_public_slug text)
RETURNS jsonb
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog','wnph','public'
AS $function$
DECLARE v_release wnph.publication_releases%ROWTYPE;
BEGIN
  SELECT * INTO v_release FROM wnph.resolve_public_publication_release_v1(p_public_slug);
  IF v_release.id IS NULL THEN
    RAISE EXCEPTION 'WNPH public release not found' USING ERRCODE='P0002';
  END IF;
  RETURN jsonb_build_object('contract_version','wnph_publication_release_v1',
    'payload_sha256',v_release.payload_sha256,'payload',v_release.public_payload);
END;
$function$;
REVOKE ALL ON FUNCTION public.wnph_publication_release_v1(text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.wnph_publication_release_v1(text) TO service_role;

CREATE OR REPLACE FUNCTION public.wnph_public_title_v1(p_public_slug text)
RETURNS jsonb
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog','wnph','public'
AS $function$
DECLARE
  v_release wnph.publication_releases%ROWTYPE;
  v_payload jsonb;
BEGIN
  SELECT * INTO v_release FROM wnph.resolve_public_publication_release_v1(p_public_slug);
  IF v_release.id IS NULL THEN
    RAISE EXCEPTION 'WNPH public title not found' USING ERRCODE='P0002';
  END IF;
  v_payload:=v_release.public_payload;
  RETURN jsonb_build_object(
    'contract_version','wnph_public_title_v1',
    'release',jsonb_build_object('release_key',v_release.release_key,'public_slug',v_release.public_slug,
      'release_sequence',v_release.release_sequence,'released_at',v_release.released_at,
      'render_master_sha256',v_release.render_master_sha256,'payload_sha256',v_release.payload_sha256),
    'bibliographic',v_payload->'bibliographic','rights',coalesce(v_payload->'rights','[]'::jsonb),
    'chapters',coalesce(v_payload->'chapters','[]'::jsonb),
    'public_provenance',coalesce(v_payload->'public_provenance','{}'::jsonb));
END;
$function$;

CREATE OR REPLACE FUNCTION public.wnph_public_read_chapter_v1(p_public_slug text,p_chapter_number integer)
RETURNS jsonb
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog','wnph','public'
AS $function$
DECLARE
  v_release wnph.publication_releases%ROWTYPE;
  v_payload jsonb;
  v_chapter jsonb;
  v_chapter_key text;
  v_chapter_path text;
  v_blocks jsonb;
  v_media jsonb;
  v_chapter_count integer;
BEGIN
  IF p_chapter_number IS NULL OR p_chapter_number<1 THEN
    RAISE EXCEPTION 'WNPH public chapter number invalid' USING ERRCODE='22023';
  END IF;
  SELECT * INTO v_release FROM wnph.resolve_public_publication_release_v1(p_public_slug);
  IF v_release.id IS NULL THEN
    RAISE EXCEPTION 'WNPH public chapter not found' USING ERRCODE='P0002';
  END IF;
  v_payload:=v_release.public_payload;
  SELECT c.value INTO v_chapter
  FROM jsonb_array_elements(coalesce(v_payload->'chapters','[]'::jsonb)) c(value)
  WHERE (c.value->>'chapter_number')::integer=p_chapter_number;
  IF v_chapter IS NULL THEN RAISE EXCEPTION 'WNPH public chapter not found' USING ERRCODE='P0002'; END IF;
  v_chapter_key:=v_chapter->>'chapter_block_key';
  SELECT b.value->>'render_path' INTO v_chapter_path
  FROM jsonb_array_elements(coalesce(v_payload->'ordered_blocks','[]'::jsonb)) b(value)
  WHERE b.value->>'block_key'=v_chapter_key;
  IF v_chapter_path IS NULL THEN RAISE EXCEPTION 'WNPH public chapter structure unresolved' USING ERRCODE='P0001'; END IF;
  SELECT coalesce(jsonb_agg(b.value ORDER BY b.ord),'[]'::jsonb) INTO v_blocks
  FROM jsonb_array_elements(coalesce(v_payload->'ordered_blocks','[]'::jsonb)) WITH ORDINALITY b(value,ord)
  WHERE b.value->>'render_path'=v_chapter_path OR b.value->>'render_path' LIKE v_chapter_path||'.%';
  SELECT coalesce(jsonb_agg(m.value ORDER BY m.ord),'[]'::jsonb) INTO v_media
  FROM jsonb_array_elements(coalesce(v_payload->'media_placements','[]'::jsonb)) WITH ORDINALITY m(value,ord)
  WHERE (m.value->'anchor_data'->>'chapter_number')::integer=p_chapter_number;
  v_chapter_count:=jsonb_array_length(coalesce(v_payload->'chapters','[]'::jsonb));
  RETURN jsonb_build_object('contract_version','wnph_public_read_chapter_v1',
    'release',jsonb_build_object('release_key',v_release.release_key,'public_slug',v_release.public_slug,
      'release_sequence',v_release.release_sequence,'released_at',v_release.released_at,
      'render_master_sha256',v_release.render_master_sha256),
    'bibliographic',v_payload->'bibliographic','chapter',v_chapter,'chapter_count',v_chapter_count,
    'previous_chapter',CASE WHEN p_chapter_number>1 THEN p_chapter_number-1 ELSE NULL END,
    'next_chapter',CASE WHEN p_chapter_number<v_chapter_count THEN p_chapter_number+1 ELSE NULL END,
    'blocks',v_blocks,'media_placements',v_media);
END;
$function$;

CREATE OR REPLACE FUNCTION public.wnph_public_library_v1()
RETURNS jsonb
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path TO 'pg_catalog','wnph','public'
AS $function$
WITH release_slugs AS (
  SELECT DISTINCT r.public_slug FROM wnph.publication_releases r WHERE r.public_slug IS NOT NULL
), active_releases AS (
  SELECT r.* FROM release_slugs s
  CROSS JOIN LATERAL wnph.resolve_public_publication_release_v1(s.public_slug) r
), books AS (
  SELECT r.public_slug,r.release_sequence,r.released_at,r.render_master_sha256,r.payload_sha256,
    r.public_payload->'bibliographic' AS bibliographic,
    coalesce(jsonb_array_length(r.public_payload->'chapters'),0) AS chapter_count,
    coalesce(jsonb_array_length(r.public_payload->'media_placements'),0) AS media_count,
    coalesce(
      (SELECT m->'image' FROM jsonb_array_elements(coalesce(r.public_payload->'media_placements','[]'::jsonb)) m
       WHERE m->>'media_role'='interior_color_plate' ORDER BY (m->>'sequence_ordinal')::integer LIMIT 1),
      (SELECT m->'image' FROM jsonb_array_elements(coalesce(r.public_payload->'media_placements','[]'::jsonb)) m
       ORDER BY (m->>'sequence_ordinal')::integer LIMIT 1)
    ) AS representative_image
  FROM active_releases r
), public_books AS (
  SELECT jsonb_build_object('public_slug',public_slug,'release_sequence',release_sequence,'released_at',released_at,
    'render_master_sha256',render_master_sha256,'payload_sha256',payload_sha256,'bibliographic',bibliographic,
    'chapter_count',chapter_count,'media_count',media_count,'representative_image',representative_image) AS book,
    public_slug,released_at,media_count,bibliographic FROM books
), shelf_rows AS (
  SELECT 'newly-recovered'::text AS shelf_key,'Newly recovered'::text AS shelf_title,10 AS shelf_order,public_slug FROM public_books
  UNION ALL SELECT 'illustrated-books','Illustrated books',20,public_slug FROM public_books WHERE media_count>0
  UNION ALL SELECT 'childrens-books','Children''s books',30,public_slug FROM public_books
    WHERE lower(coalesce(bibliographic->>'work_type','')) LIKE '%child%'
), shelves AS (
  SELECT jsonb_agg(jsonb_build_object('shelf_key',s.shelf_key,'title',s.shelf_title,
    'book_slugs',(SELECT jsonb_agg(sr.public_slug ORDER BY pb.released_at DESC,sr.public_slug)
      FROM shelf_rows sr JOIN public_books pb ON pb.public_slug=sr.public_slug WHERE sr.shelf_key=s.shelf_key))
    ORDER BY s.shelf_order) AS data
  FROM (SELECT DISTINCT shelf_key,shelf_title,shelf_order FROM shelf_rows) s
)
SELECT jsonb_build_object('contract_version','wnph_public_library_v1',
  'books',coalesce((SELECT jsonb_agg(book ORDER BY released_at DESC,public_slug) FROM public_books),'[]'::jsonb),
  'shelves',coalesce((SELECT data FROM shelves),'[]'::jsonb))
$function$;

COMMIT;
