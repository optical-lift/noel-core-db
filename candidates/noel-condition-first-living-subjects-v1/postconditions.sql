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
    IF v_table LIKE 'condition_first_observatory_%' AND
       has_table_privilege('service_role',('draft.'||v_table)::regclass,'INSERT,UPDATE,DELETE,TRUNCATE') THEN
      RAISE EXCEPTION 'Inherited service-role write remains on %', v_table;
    END IF;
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

-- Schema-clone-only behavioral proof. All synthetic records are rolled back.
-- No actual animals, founder language, or private research data.
-- Execute only on the disposable loopback clone, never on a remote database.
SELECT (:'HOST' = '127.0.0.1'\n    AND CASE WHEN :'PORT' ~ '^[0-9]+
\if :run_living_clone_proof
BEGIN;
DO $proof$
DECLARE
  v_live_study bigint;
  v_fixture_study bigint;
  v_subject bigint;
  v_observation bigint;
  v_identity uuid;
  v_other_identity uuid;
  v_message text;
  v_rejected boolean;
BEGIN
  INSERT INTO draft.condition_first_observatory_studies
    (study_key,study_title,study_purpose,subject_scope,status)
  VALUES
    ('__validation_living_nonhuman_v1__','Synthetic nonhuman study',
     'Schema validation only','individual','active_nonhuman_observation')
  RETURNING study_id INTO v_live_study;

  INSERT INTO draft.condition_first_living_study_admissions_v1
    (study_id,authorized_by,authorization_reference)
  VALUES (v_live_study,'fixture-validation-only','rolled-back-validation');

  INSERT INTO draft.condition_first_living_identities_v1
    (identity_key,subject_class,taxon_label)
  VALUES ('__validation_animal_1__','animal','synthetic test only')
  RETURNING living_identity_id INTO v_identity;

  INSERT INTO draft.condition_first_living_identities_v1
    (identity_key,subject_class)
  VALUES ('__validation_animal_2__','animal')
  RETURNING living_identity_id INTO v_other_identity;

  INSERT INTO draft.condition_first_observatory_subjects
    (study_id,subject_key,subject_kind,is_fixture,living_identity_id)
  VALUES (v_live_study,'__validation_subject_1__','individual',
          false,v_identity)
  RETURNING subject_id INTO v_subject;

  INSERT INTO draft.condition_first_observatory_condition_observations
    (study_id,subject_id,evidence_source_type,condition_domain,
     observation_text,is_fixture,evidence_temporality)
  VALUES (v_live_study,v_subject,'structured_measurement',
          'observed_nonhuman_condition',
          'Synthetic schema-validation measurement only',
          false,'contemporaneous')
  RETURNING observation_id INTO v_observation;

  INSERT INTO draft.condition_first_living_evidence_v1
    (study_id,living_identity_id,observation_id,evidence_kind,
     source_locator,source_temporality)
  VALUES (v_live_study,v_identity,v_observation,'measurement',
          'synthetic://clone-only/no-private-data',
          'contemporaneous');

  INSERT INTO draft.condition_first_living_relationships_v1
    (subject_identity_id,related_identity_id,relationship_kind,
     evidence_basis,evidence_reference)
  VALUES (v_identity,v_other_identity,'biological_mother',
          'original_record','synthetic://unverified-test-document');

  -- Evidence cannot be attached to an unadmitted identity.
  v_rejected := false;
  BEGIN
    INSERT INTO draft.condition_first_living_evidence_v1
      (study_id,living_identity_id,observation_id,evidence_kind,source_locator)
    VALUES (v_live_study,v_other_identity,v_observation,'measurement',
            'synthetic://wrong-identity');
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_message = MESSAGE_TEXT;
    v_rejected := v_message LIKE 'Evidence requires an admitted nonhuman subject/study%';
  END;
  IF NOT v_rejected THEN
    RAISE EXCEPTION 'Unadmitted evidence identity denial failed';
  END IF;

  -- Recorded identity and fixture classification cannot be reassigned.
  v_rejected := false;
  BEGIN
    UPDATE draft.condition_first_observatory_subjects SET living_identity_id=v_other_identity WHERE subject_id=v_subject;
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_message = MESSAGE_TEXT;
    v_rejected := v_message LIKE 'Recorded subject identity cannot be rewritten%';
  END;
  IF NOT v_rejected THEN RAISE EXCEPTION 'Subject reassignment denial failed'; END IF;
  v_rejected := false;
  BEGIN
    UPDATE draft.condition_first_observatory_condition_observations SET is_fixture=true WHERE observation_id=v_observation;
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_message = MESSAGE_TEXT;
    v_rejected := v_message LIKE 'Recorded Observatory study and fixture classification cannot be rewritten%';
  END;
  IF NOT v_rejected THEN RAISE EXCEPTION 'Observation reclassification denial failed'; END IF;

  -- Rewriting a permanent identity must fail.
  v_rejected := false;
  BEGIN
    UPDATE draft.condition_first_living_identities_v1
    SET identity_key='__illegal_rewrite__'
    WHERE living_identity_id=v_identity;
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_message = MESSAGE_TEXT;
    v_rejected := v_message LIKE
      'Permanent living subject identity fields cannot be rewritten%';
  END;
  IF NOT v_rejected THEN
    RAISE EXCEPTION 'Identity rewrite denial failed';
  END IF;

  -- Operation episodes are NOT authorized by observation-only admission.
  v_rejected := false;
  BEGIN
    INSERT INTO draft.condition_first_observatory_operation_episodes
      (study_id,subject_id,observation_id,operation_key,
       authorization_state,is_fixture)
    VALUES (v_live_study,v_subject,v_observation,'__synthetic_rule__',
            'not_evaluated',false);
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_message = MESSAGE_TEXT;
    v_rejected := v_message LIKE
      'Live nonhuman operation episodes are not authorized%';
  END;
  IF NOT v_rejected THEN
    RAISE EXCEPTION 'Observation-only intervention denial failed';
  END IF;

  -- Live studies cannot use fixture flags to evade their custody boundary.
  v_rejected := false;
  BEGIN
    INSERT INTO draft.condition_first_observatory_condition_observations
      (study_id,subject_id,evidence_source_type,condition_domain,
       is_fixture)
    VALUES (v_live_study,v_subject,'fixture','__synthetic__',true);
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_message = MESSAGE_TEXT;
    v_rejected := v_message LIKE
      'Live nonhuman studies cannot disguise%';
  END;
  IF NOT v_rejected THEN
    RAISE EXCEPTION 'Fixture-disguise denial failed';
  END IF;

  -- Previously valid fixture-only studies remain usable for fixture rows.
  INSERT INTO draft.condition_first_observatory_studies
    (study_key,study_title,study_purpose,subject_scope,status)
  VALUES ('__validation_fixture_v1__','Synthetic fixture study',
          'Fixture compatibility','individual','active_fixture_only')
  RETURNING study_id INTO v_fixture_study;
  INSERT INTO draft.condition_first_observatory_subjects
    (study_id,subject_key,subject_kind,is_fixture)
  VALUES (v_fixture_study,'__validation_fixture_subject__','individual',true);

  -- Neither an unrelated fixture study nor revoked admission permits real rows.
  v_rejected := false;
  BEGIN
    INSERT INTO draft.condition_first_observatory_subjects
      (study_id,subject_key,subject_kind,is_fixture,living_identity_id)
    VALUES (v_fixture_study,'__invalid_real_subject__',
            'individual',false,v_identity);
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_message = MESSAGE_TEXT;
    v_rejected := v_message LIKE
      'Non-fixture rows require an active%';
  END;
  IF NOT v_rejected THEN
    RAISE EXCEPTION 'Unadmitted live subject denial failed';
  END IF;

  UPDATE draft.condition_first_living_study_admissions_v1
  SET revoked_at=now(),revocation_reference='synthetic-validation'
  WHERE study_id=v_live_study;
  v_rejected := false;
  BEGIN
    INSERT INTO draft.condition_first_observatory_condition_observations
      (study_id,subject_id,evidence_source_type,condition_domain,is_fixture)
    VALUES (v_live_study,v_subject,'observer_report',
            '__synthetic_after_revocation__',false);
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_message = MESSAGE_TEXT;
    v_rejected := v_message LIKE
      'Non-fixture rows require an active%';
  END;
  IF NOT v_rejected THEN
    RAISE EXCEPTION 'Revoked live study admission denial failed';
  END IF;
END
$proof$;
ROLLBACK;
\echo PASS living-subject behavioral proof executed and rolled back
\else
\echo ERROR: living-subject behavioral proof refused outside disposable loopback clone\n\quit 3
\endif
\n             THEN :'PORT'::integer BETWEEN 38000 AND 60999\n             ELSE false END\n    AND :'DBNAME' = 'postgres') AS run_living_clone_proof \gset
\if :run_living_clone_proof
BEGIN;
DO $proof$
DECLARE
  v_live_study bigint;
  v_fixture_study bigint;
  v_subject bigint;
  v_observation bigint;
  v_identity uuid;
  v_other_identity uuid;
  v_message text;
  v_rejected boolean;
BEGIN
  INSERT INTO draft.condition_first_observatory_studies
    (study_key,study_title,study_purpose,subject_scope,status)
  VALUES
    ('__validation_living_nonhuman_v1__','Synthetic nonhuman study',
     'Schema validation only','individual','active_nonhuman_observation')
  RETURNING study_id INTO v_live_study;

  INSERT INTO draft.condition_first_living_study_admissions_v1
    (study_id,authorized_by,authorization_reference)
  VALUES (v_live_study,'fixture-validation-only','rolled-back-validation');

  INSERT INTO draft.condition_first_living_identities_v1
    (identity_key,subject_class,taxon_label)
  VALUES ('__validation_animal_1__','animal','synthetic test only')
  RETURNING living_identity_id INTO v_identity;

  INSERT INTO draft.condition_first_living_identities_v1
    (identity_key,subject_class)
  VALUES ('__validation_animal_2__','animal')
  RETURNING living_identity_id INTO v_other_identity;

  INSERT INTO draft.condition_first_observatory_subjects
    (study_id,subject_key,subject_kind,is_fixture,living_identity_id)
  VALUES (v_live_study,'__validation_subject_1__','individual',
          false,v_identity)
  RETURNING subject_id INTO v_subject;

  INSERT INTO draft.condition_first_observatory_condition_observations
    (study_id,subject_id,evidence_source_type,condition_domain,
     observation_text,is_fixture,evidence_temporality)
  VALUES (v_live_study,v_subject,'structured_measurement',
          'observed_nonhuman_condition',
          'Synthetic schema-validation measurement only',
          false,'contemporaneous')
  RETURNING observation_id INTO v_observation;

  INSERT INTO draft.condition_first_living_evidence_v1
    (study_id,living_identity_id,observation_id,evidence_kind,
     source_locator,source_temporality)
  VALUES (v_live_study,v_identity,v_observation,'measurement',
          'synthetic://clone-only/no-private-data',
          'contemporaneous');

  INSERT INTO draft.condition_first_living_relationships_v1
    (subject_identity_id,related_identity_id,relationship_kind,
     evidence_basis,evidence_reference)
  VALUES (v_identity,v_other_identity,'biological_mother',
          'original_record','synthetic://unverified-test-document');

  -- Evidence cannot be attached to an unadmitted identity.
  v_rejected := false;
  BEGIN
    INSERT INTO draft.condition_first_living_evidence_v1
      (study_id,living_identity_id,observation_id,evidence_kind,source_locator)
    VALUES (v_live_study,v_other_identity,v_observation,'measurement',
            'synthetic://wrong-identity');
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_message = MESSAGE_TEXT;
    v_rejected := v_message LIKE 'Evidence requires an admitted nonhuman subject/study%';
  END;
  IF NOT v_rejected THEN
    RAISE EXCEPTION 'Unadmitted evidence identity denial failed';
  END IF;

  -- Recorded identity and fixture classification cannot be reassigned.
  v_rejected := false;
  BEGIN
    UPDATE draft.condition_first_observatory_subjects SET living_identity_id=v_other_identity WHERE subject_id=v_subject;
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_message = MESSAGE_TEXT;
    v_rejected := v_message LIKE 'Recorded subject identity cannot be rewritten%';
  END;
  IF NOT v_rejected THEN RAISE EXCEPTION 'Subject reassignment denial failed'; END IF;
  v_rejected := false;
  BEGIN
    UPDATE draft.condition_first_observatory_condition_observations SET is_fixture=true WHERE observation_id=v_observation;
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_message = MESSAGE_TEXT;
    v_rejected := v_message LIKE 'Recorded Observatory study and fixture classification cannot be rewritten%';
  END;
  IF NOT v_rejected THEN RAISE EXCEPTION 'Observation reclassification denial failed'; END IF;

  -- Rewriting a permanent identity must fail.
  v_rejected := false;
  BEGIN
    UPDATE draft.condition_first_living_identities_v1
    SET identity_key='__illegal_rewrite__'
    WHERE living_identity_id=v_identity;
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_message = MESSAGE_TEXT;
    v_rejected := v_message LIKE
      'Permanent living subject identity fields cannot be rewritten%';
  END;
  IF NOT v_rejected THEN
    RAISE EXCEPTION 'Identity rewrite denial failed';
  END IF;

  -- Operation episodes are NOT authorized by observation-only admission.
  v_rejected := false;
  BEGIN
    INSERT INTO draft.condition_first_observatory_operation_episodes
      (study_id,subject_id,observation_id,operation_key,
       authorization_state,is_fixture)
    VALUES (v_live_study,v_subject,v_observation,'__synthetic_rule__',
            'not_evaluated',false);
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_message = MESSAGE_TEXT;
    v_rejected := v_message LIKE
      'Live nonhuman operation episodes are not authorized%';
  END;
  IF NOT v_rejected THEN
    RAISE EXCEPTION 'Observation-only intervention denial failed';
  END IF;

  -- Live studies cannot use fixture flags to evade their custody boundary.
  v_rejected := false;
  BEGIN
    INSERT INTO draft.condition_first_observatory_condition_observations
      (study_id,subject_id,evidence_source_type,condition_domain,
       is_fixture)
    VALUES (v_live_study,v_subject,'fixture','__synthetic__',true);
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_message = MESSAGE_TEXT;
    v_rejected := v_message LIKE
      'Live nonhuman studies cannot disguise%';
  END;
  IF NOT v_rejected THEN
    RAISE EXCEPTION 'Fixture-disguise denial failed';
  END IF;

  -- Previously valid fixture-only studies remain usable for fixture rows.
  INSERT INTO draft.condition_first_observatory_studies
    (study_key,study_title,study_purpose,subject_scope,status)
  VALUES ('__validation_fixture_v1__','Synthetic fixture study',
          'Fixture compatibility','individual','active_fixture_only')
  RETURNING study_id INTO v_fixture_study;
  INSERT INTO draft.condition_first_observatory_subjects
    (study_id,subject_key,subject_kind,is_fixture)
  VALUES (v_fixture_study,'__validation_fixture_subject__','individual',true);

  -- Neither an unrelated fixture study nor revoked admission permits real rows.
  v_rejected := false;
  BEGIN
    INSERT INTO draft.condition_first_observatory_subjects
      (study_id,subject_key,subject_kind,is_fixture,living_identity_id)
    VALUES (v_fixture_study,'__invalid_real_subject__',
            'individual',false,v_identity);
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_message = MESSAGE_TEXT;
    v_rejected := v_message LIKE
      'Non-fixture rows require an active%';
  END;
  IF NOT v_rejected THEN
    RAISE EXCEPTION 'Unadmitted live subject denial failed';
  END IF;

  UPDATE draft.condition_first_living_study_admissions_v1
  SET revoked_at=now(),revocation_reference='synthetic-validation'
  WHERE study_id=v_live_study;
  v_rejected := false;
  BEGIN
    INSERT INTO draft.condition_first_observatory_condition_observations
      (study_id,subject_id,evidence_source_type,condition_domain,is_fixture)
    VALUES (v_live_study,v_subject,'observer_report',
            '__synthetic_after_revocation__',false);
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_message = MESSAGE_TEXT;
    v_rejected := v_message LIKE
      'Non-fixture rows require an active%';
  END;
  IF NOT v_rejected THEN
    RAISE EXCEPTION 'Revoked live study admission denial failed';
  END IF;
END
$proof$;
ROLLBACK;
\echo PASS living-subject behavioral proof executed and rolled back
\else
\echo SKIP living-subject behavioral proof outside disposable clone endpoint
\endif
