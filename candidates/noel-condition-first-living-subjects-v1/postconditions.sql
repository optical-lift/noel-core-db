-- Read-only structural and security postconditions, suitable for clone.
DO $post$
DECLARE v_table text;
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid='draft.condition_first_observatory_studies'::regclass
      AND conname='condition_first_observatory_studies_status_check'
      AND pg_get_constraintdef(oid) LIKE '%active_nonhuman_observation%'
  ) THEN
    RAISE EXCEPTION 'Nonhuman observation status admission is missing';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_attribute
    WHERE attrelid='draft.condition_first_observatory_subjects'::regclass
      AND attname='living_identity_id' AND NOT attisdropped
  ) THEN
    RAISE EXCEPTION 'Permanent identity link is missing';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_attribute
    WHERE attrelid='draft.condition_first_observatory_condition_observations'::regclass
      AND attname='evidence_temporality' AND NOT attisdropped
  ) THEN
    RAISE EXCEPTION 'Observation temporality is missing';
  END IF;

  FOREACH v_table IN ARRAY ARRAY[
    'condition_first_observatory_studies',
    'condition_first_observatory_subjects',
    'condition_first_observatory_condition_observations',
    'condition_first_observatory_marker_instances',
    'condition_first_observatory_operation_rules',
    'condition_first_observatory_operation_episodes',
    'condition_first_observatory_outcomes',
    'condition_first_observatory_reinquiries',
    'condition_first_living_identities_v1',
    'condition_first_living_study_admissions_v1',
    'condition_first_living_relationships_v1',
    'condition_first_living_evidence_v1'
  ] LOOP
    IF NOT (SELECT relrowsecurity FROM pg_class
            WHERE oid=('draft.'||v_table)::regclass) THEN
      RAISE EXCEPTION 'Missing RLS on %', v_table;
    END IF;
    IF has_table_privilege('anon',('draft.'||v_table)::regclass,'SELECT')
       OR has_table_privilege('authenticated',
          ('draft.'||v_table)::regclass,'SELECT')
    THEN
      RAISE EXCEPTION 'Public or authenticated direct read remains on %',
        v_table;
    END IF;
  END LOOP;

  IF has_table_privilege('anon',
       'draft.v_condition_first_observatory_episode_state'::regclass,'SELECT')
     OR has_table_privilege('authenticated',
       'draft.v_condition_first_observatory_episode_state'::regclass,'SELECT')
  THEN
    RAISE EXCEPTION 'Legacy Observatory view still publicly readable';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_class
    WHERE oid='draft.v_condition_first_observatory_episode_state'::regclass
      AND reloptions @> ARRAY['security_invoker=true']
  ) THEN
    RAISE EXCEPTION 'Legacy Observatory view is not security-invoker';
  END IF;
END
$post$;
