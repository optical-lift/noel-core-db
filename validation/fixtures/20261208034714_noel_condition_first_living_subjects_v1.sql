-- Schema-clone-only behavioral proof. All synthetic records are rolled back.
-- No actual animals, founder language, or private research data.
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
