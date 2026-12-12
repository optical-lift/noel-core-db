-- Structural/security checks on clone or after release; no private row data.
DO $post$
DECLARE t text; r text; p text;
BEGIN
  FOREACH t IN ARRAY ARRAY['condition_first_human_study_admissions_v1','condition_first_human_subject_consents_v1',
    'condition_first_human_packets_v1','condition_first_observatory_studies','condition_first_observatory_subjects',
    'condition_first_observatory_condition_observations'] LOOP
    IF NOT (SELECT relrowsecurity FROM pg_class WHERE oid=('draft.'||t)::regclass) THEN
      RAISE EXCEPTION 'RLS absent on %',t;
    END IF;
    FOREACH r IN ARRAY ARRAY['anon','authenticated','service_role'] LOOP
      FOREACH p IN ARRAY ARRAY['SELECT','INSERT','UPDATE','DELETE','TRUNCATE','REFERENCES','TRIGGER'] LOOP
        IF has_table_privilege(r,('draft.'||t)::regclass,p) THEN
          RAISE EXCEPTION 'Unexpected % privilege % on %',r,p,t;
        END IF;
      END LOOP;
    END LOOP;
  END LOOP;
  FOREACH r IN ARRAY ARRAY['anon','authenticated','service_role'] LOOP
    IF has_sequence_privilege(r,'draft.condition_first_human_packets_v1_packet_id_seq','USAGE,SELECT,UPDATE')
       OR has_function_privilege(r,'draft.require_condition_first_human_subject_v1(bigint,bigint)','EXECUTE')
       OR has_function_privilege(r,'draft.guard_condition_first_human_packet_v1()','EXECUTE') THEN
      RAISE EXCEPTION 'Unexpected private sequence/function access for %',r;
    END IF;
  END LOOP;
  IF NOT EXISTS(SELECT 1 FROM pg_constraint
    WHERE conrelid='draft.condition_first_observatory_studies'::regclass
      AND conname='condition_first_observatory_private_human_scope_v1_check')
    OR NOT EXISTS(SELECT 1 FROM pg_constraint
    WHERE conrelid='draft.condition_first_observatory_studies'::regclass
      AND conname='condition_first_observatory__celestial_human_diagnostic_p_check')
    OR NOT EXISTS(SELECT 1 FROM pg_constraint
    WHERE conrelid='draft.condition_first_observatory_studies'::regclass
      AND conname='condition_first_observatory__hidden_state_inference_prohi_check') THEN
    RAISE EXCEPTION 'Required scope or diagnostic safeguards absent';
  END IF;
END
$post$;

-- Execute all synthetic behavioral tests exclusively on the disposable clone.
SELECT (:'HOST' = '127.0.0.1'
    AND CASE WHEN :'PORT' ~ '^[0-9]+$' THEN :'PORT'::integer BETWEEN 38000 AND 60999 ELSE false END
    AND :'DBNAME' = 'postgres') AS run_human_clone_proof \gset
\if :run_human_clone_proof
BEGIN;
DO $proof$
DECLARE st bigint; other_st bigint; subj bigint; other_subj bigint; obs bigint;
  reading bigint; questionnaire bigint; answer bigint; followup bigint; next_answer bigint;
  fixture_st bigint; live_st bigint; live_identity uuid; live_subj bigint;
  prospective_at timestamptz:=(date_trunc('day',clock_timestamp() AT TIME ZONE 'UTC')+interval '1 day 12 hours') AT TIME ZONE 'UTC';
  day date:=(prospective_at AT TIME ZONE 'UTC')::date;
  prior_count bigint; q text; expected text; msg text; rejected boolean;
BEGIN
  INSERT INTO draft.condition_first_observatory_studies(study_key,study_title,study_purpose,subject_scope)
    VALUES('__validation_private_human_v1__','Synthetic private study','Disposable proof only','individual') RETURNING study_id INTO st;
  INSERT INTO draft.condition_first_observatory_studies(study_key,study_title,study_purpose,subject_scope)
    VALUES('__validation_private_human_other_v1__','Synthetic separate study','Disposable proof only','individual') RETURNING study_id INTO other_st;

  rejected:=false;
  BEGIN
    UPDATE draft.condition_first_observatory_studies SET status='active_private_human_observation',real_human_data_authorized=true WHERE study_id=st;
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS msg=MESSAGE_TEXT;
    rejected:=msg LIKE 'Private human activation requires explicit%';
  END;
  IF NOT rejected THEN RAISE EXCEPTION 'Unadmitted study activation denial failed'; END IF;
  INSERT INTO draft.condition_first_human_study_admissions_v1(study_id,authorized_by,authorization_reference)
    VALUES(st,'synthetic-test','synthetic://study-consent'),(other_st,'synthetic-test','synthetic://other-study-consent');
  rejected:=false;
  BEGIN
    INSERT INTO draft.condition_first_observatory_subjects(study_id,subject_key,subject_kind,is_fixture)
      VALUES(st,'pending-fixture','individual',true);
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS msg=MESSAGE_TEXT;
    rejected:=msg LIKE 'Private human studies cannot disguise%';
  END;
  IF NOT rejected THEN RAISE EXCEPTION 'Pending human study fixture denial failed'; END IF;
  UPDATE draft.condition_first_observatory_studies SET status='active_private_human_observation',real_human_data_authorized=true WHERE study_id IN(st,other_st);
  rejected:=false;
  BEGIN
    INSERT INTO draft.condition_first_observatory_subjects(study_id,subject_key,subject_kind,is_fixture)
      VALUES(st,'unconsented','individual',false);
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS msg=MESSAGE_TEXT;
    rejected:=msg LIKE 'Private human subject consent is absent%';
  END;
  IF NOT rejected THEN RAISE EXCEPTION 'Unconsented subject denial failed'; END IF;

  INSERT INTO draft.condition_first_human_subject_consents_v1(study_id,subject_key,consent_reference)
    VALUES(st,'synthetic-subject','synthetic://explicit-consent'),(other_st,'synthetic-other','synthetic://other-consent');
  INSERT INTO draft.condition_first_observatory_subjects(study_id,subject_key,subject_kind,is_fixture)
    VALUES(st,'synthetic-subject','individual',false) RETURNING subject_id INTO subj;
  INSERT INTO draft.condition_first_observatory_subjects(study_id,subject_key,subject_kind,is_fixture)
    VALUES(other_st,'synthetic-other','individual',false) RETURNING subject_id INTO other_subj;

  INSERT INTO draft.condition_first_human_packets_v1(study_id,subject_id,target_date,timezone_name,record_key,
    record_kind,source_reference,source_fidelity,source_temporality,prospective_from,body_text)
    VALUES(st,subj,day,'UTC','reading-1','reading','synthetic://reading','verbatim','contemporaneous',prospective_at,'Synthetic reading')
    RETURNING packet_id INTO reading;
  INSERT INTO draft.condition_first_human_packets_v1(study_id,subject_id,target_date,timezone_name,record_key,
    record_kind,source_reference,source_fidelity,parent_packet_id,structured_payload)
    VALUES(st,subj,day,'UTC','questionnaire-1','questionnaire','synthetic://questions','structured_original',reading,
      '{"questions":[{"id":1,"options":["A","B","unknown"]}]}') RETURNING packet_id INTO questionnaire;
  INSERT INTO draft.condition_first_human_packets_v1(study_id,subject_id,target_date,timezone_name,record_key,
    record_kind,source_reference,source_fidelity,parent_packet_id,structured_payload)
    VALUES(st,subj,day,'UTC','answer-1','response','synthetic://response','structured_original',questionnaire,
      '{"answers":{"1":"unknown"}}') RETURNING packet_id INTO answer;
  INSERT INTO draft.condition_first_human_packets_v1(study_id,subject_id,target_date,timezone_name,record_key,
    record_kind,source_reference,source_fidelity,parent_packet_id,body_text)
    VALUES(st,subj,day,'UTC','followup-1','followup','synthetic://followup','verbatim',answer,'Synthetic question') RETURNING packet_id INTO followup;
  INSERT INTO draft.condition_first_human_packets_v1(study_id,subject_id,target_date,timezone_name,record_key,
    record_kind,source_reference,source_fidelity,parent_packet_id,body_text)
    VALUES(st,subj,day,'UTC','followup-answer-1','response','synthetic://followup-answer','verbatim',followup,'Unknown') RETURNING packet_id INTO next_answer;
  INSERT INTO draft.condition_first_human_packets_v1(study_id,subject_id,target_date,timezone_name,record_key,
    record_kind,source_reference,source_fidelity,parent_packet_id,body_text)
    VALUES(st,subj,day,'UTC','correction-1','correction','synthetic://correction','verbatim',reading,'Synthetic correction');
  INSERT INTO draft.condition_first_human_packets_v1(study_id,subject_id,target_date,timezone_name,record_key,
    record_kind,source_reference,source_fidelity,source_temporality,body_text)
    VALUES(st,subj,day-1,'UTC','recovered-reading','reading','synthetic://recovery','summary','retrospective','Historical summary');
  INSERT INTO draft.condition_first_observatory_condition_observations(study_id,subject_id,observed_at,evidence_source_type,
    condition_domain,observation_text,is_fixture,evidence_locked,status,evidence_temporality)
    VALUES(st,subj,clock_timestamp(),'self_report','synthetic_test','Synthetic testimony',false,true,'locked','retrospective')
    RETURNING observation_id INTO obs;

  -- Each denial checks the specific guard (not just arbitrary SQL errors).
  FOR q,expected IN SELECT * FROM (VALUES
    (format('INSERT INTO draft.condition_first_observatory_subjects(study_id,subject_key,subject_kind,is_fixture) VALUES(%s,%L,%L,true)',st,'fixture-disguise','individual'),'Private human studies cannot disguise%'),
    (format('UPDATE draft.condition_first_observatory_subjects SET subject_key=%L WHERE subject_id=%s','rewritten',subj),'Private human source history is append-only%'),
    (format('UPDATE draft.condition_first_observatory_condition_observations SET observation_text=%L WHERE observation_id=%s','rewritten',obs),'Private human source history is append-only%'),
    (format('DELETE FROM draft.condition_first_observatory_condition_observations WHERE observation_id=%s',obs),'Private human source history requires separate%'),
    (format('INSERT INTO draft.condition_first_observatory_condition_observations(study_id,subject_id,evidence_source_type,condition_domain,is_fixture,evidence_temporality) VALUES(%s,%s,%L,%L,false,%L)',st,subj,'self_report','not-locked','retrospective'),'Private human observations require locked%'),
    (format('INSERT INTO draft.condition_first_observatory_condition_observations(study_id,subject_id,evidence_source_type,condition_domain,is_fixture,evidence_locked,status,evidence_temporality) VALUES(%s,%s,%L,%L,false,true,%L,%L)',st,other_subj,'self_report','mismatch','locked','retrospective'),'Private human subject/study mismatch%'),
    (format('INSERT INTO draft.condition_first_observatory_marker_instances(study_id,observation_id,marker_type,marker_state,is_fixture) VALUES(%s,%s,%L,%L,false)',st,obs,'time_state','test'),'Private human admission permits observation%'),
    (format('INSERT INTO draft.condition_first_observatory_operation_episodes(study_id,subject_id,observation_id,operation_key,authorization_state,is_fixture) VALUES(%s,%s,%s,%L,%L,false)',st,subj,obs,'test','not_evaluated'),'Private human admission permits observation%'),
    (format('UPDATE draft.condition_first_human_packets_v1 SET body_text=%L WHERE packet_id=%s','rewritten',reading),'Private human packets are append-only%'),
    (format('DELETE FROM draft.condition_first_human_packets_v1 WHERE packet_id=%s',reading),'Private human packets are append-only%'),
    (format('INSERT INTO draft.condition_first_human_packets_v1(study_id,subject_id,target_date,timezone_name,record_key,record_kind,source_reference,source_fidelity,parent_packet_id,body_text) VALUES(%s,%s,%L,%L,%L,%L,%L,%L,%s,%L)',other_st,other_subj,day,'UTC','wrong-parent','response','synthetic://wrong','verbatim',questionnaire,'wrong'),'Packet parent must match%'),
    (format('INSERT INTO draft.condition_first_human_packets_v1(study_id,subject_id,target_date,timezone_name,record_key,record_kind,source_reference,source_fidelity,parent_packet_id,body_text) VALUES(%s,%s,%L,%L,%L,%L,%L,%L,%s,%L)',st,subj,day-1,'UTC','wrong-day','response','synthetic://wrong','verbatim',questionnaire,'wrong'),'Packet parent must match%'),
    (format('INSERT INTO draft.condition_first_human_packets_v1(study_id,subject_id,target_date,timezone_name,record_key,record_kind,source_reference,source_fidelity,parent_packet_id,body_text) VALUES(%s,%s,%L,%L,%L,%L,%L,%L,%s,%L)',st,subj,day,'UTC','wrong-kind','response','synthetic://wrong','verbatim',reading,'wrong'),'Packet parent kind is inappropriate%'),
    (format('INSERT INTO draft.condition_first_human_packets_v1(study_id,subject_id,target_date,timezone_name,record_key,record_kind,source_reference,source_fidelity,source_temporality,prospective_from,body_text) VALUES(%s,%s,%L,%L,%L,%L,%L,%L,%L,%L,%L)',st,subj,day,'UTC','after-answer','reading','synthetic://late','verbatim','contemporaneous',prospective_at,'late'),'Prospective registration cannot be backdated%'),
    (format('INSERT INTO draft.condition_first_human_packets_v1(study_id,subject_id,target_date,timezone_name,record_key,record_kind,source_reference,source_fidelity,source_temporality,prospective_from,recorded_at,body_text) VALUES(%s,%s,%L,%L,%L,%L,%L,%L,%L,%L,%L,%L)',st,subj,day-2,'UTC','backdated','reading','synthetic://late','verbatim','contemporaneous',clock_timestamp()-interval '1 day',clock_timestamp()-interval '2 days','late'),'Prospective registration cannot be backdated%'),
    (format('INSERT INTO draft.condition_first_living_study_admissions_v1(study_id,authorized_by,authorization_reference) VALUES(%s,%L,%L)',st,'synthetic','synthetic://wrong-class'),'Nonhuman admission cannot overlap%'),
    (format('UPDATE draft.condition_first_observatory_studies SET real_human_data_authorized=false,status=%L WHERE study_id=%s','active_nonhuman_observation',st),'Private human study classification cannot be rewritten%')
  ) AS v(sql,pattern) LOOP
    rejected:=false;
    BEGIN EXECUTE q;
    EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS msg=MESSAGE_TEXT; rejected:=msg LIKE expected; END;
    IF NOT rejected THEN RAISE EXCEPTION 'Expected denial %; received %',expected,msg; END IF;
  END LOOP;

  UPDATE draft.condition_first_human_subject_consents_v1 SET revoked_at=clock_timestamp(),revocation_reference='synthetic://withdrawn'
    WHERE study_id=st AND subject_key='synthetic-subject';
  rejected:=false;
  BEGIN
    INSERT INTO draft.condition_first_human_packets_v1(study_id,subject_id,target_date,timezone_name,record_key,record_kind,source_reference,source_fidelity,body_text)
      VALUES(st,subj,day,'UTC','after-consent-revoked','observation','synthetic://late','verbatim','late');
  EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS msg=MESSAGE_TEXT; rejected:=msg LIKE 'Private human subject consent is absent or revoked%'; END;
  IF NOT rejected THEN RAISE EXCEPTION 'Revoked subject consent denial failed'; END IF;
  UPDATE draft.condition_first_human_study_admissions_v1 SET revoked_at=clock_timestamp(),revocation_reference='synthetic://study-withdrawn' WHERE study_id=other_st;
  rejected:=false;
  BEGIN
    INSERT INTO draft.condition_first_human_packets_v1(study_id,subject_id,target_date,timezone_name,record_key,record_kind,source_reference,source_fidelity,body_text)
      VALUES(other_st,other_subj,day,'UTC','after-study-revoked','observation','synthetic://late','verbatim','late');
  EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS msg=MESSAGE_TEXT; rejected:=msg LIKE 'Private human study admission is absent or revoked%'; END;
  IF NOT rejected THEN RAISE EXCEPTION 'Revoked study admission denial failed'; END IF;
  SELECT count(*) INTO prior_count FROM draft.condition_first_human_packets_v1 WHERE study_id=st;
  IF prior_count<>7 OR (SELECT body_text FROM draft.condition_first_human_packets_v1 WHERE packet_id=reading)<>'Synthetic reading' THEN
    RAISE EXCEPTION 'Prior source history was lost or altered';
  END IF;

  -- Existing fixture and nonhuman lanes remain distinct and functional.
  INSERT INTO draft.condition_first_observatory_studies(study_key,study_title,study_purpose,subject_scope,status)
    VALUES('__validation_human_fixture_compat__','Synthetic fixture','Compatibility only','individual','active_fixture_only') RETURNING study_id INTO fixture_st;
  INSERT INTO draft.condition_first_observatory_subjects(study_id,subject_key,subject_kind,is_fixture)
    VALUES(fixture_st,'synthetic-fixture','individual',true);
  FOR q,expected IN SELECT * FROM (VALUES
    (format('INSERT INTO draft.condition_first_observatory_condition_observations(study_id,subject_id,evidence_source_type,condition_domain,is_fixture) VALUES(%s,%s,%L,%L,true)',fixture_st,subj,'fixture','wrong-human-subject'),'Fixture cannot reference private human research%'),
    (format('INSERT INTO draft.condition_first_observatory_marker_instances(study_id,observation_id,marker_type,marker_state,is_fixture) VALUES(%s,%s,%L,%L,true)',fixture_st,obs,'time_state','wrong-human-observation'),'Fixture cannot reference private human research%'),
    (format('INSERT INTO draft.condition_first_observatory_operation_episodes(study_id,subject_id,observation_id,operation_key,authorization_state,is_fixture) VALUES(%s,%s,%s,%L,%L,true)',fixture_st,subj,obs,'wrong-human-operation','not_evaluated'),'Fixture cannot reference private human research%')
  ) AS v(sql,pattern) LOOP
    rejected:=false;
    BEGIN EXECUTE q;
    EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS msg=MESSAGE_TEXT; rejected:=msg LIKE expected; END;
    IF NOT rejected THEN RAISE EXCEPTION 'Cross-study fixture denial % failed; received %',expected,msg; END IF;
  END LOOP;
  INSERT INTO draft.condition_first_observatory_studies(study_key,study_title,study_purpose,subject_scope,status)
    VALUES('__validation_human_nonhuman_compat__','Synthetic nonhuman','Compatibility only','individual','active_nonhuman_observation') RETURNING study_id INTO live_st;
  INSERT INTO draft.condition_first_living_study_admissions_v1(study_id,authorized_by,authorization_reference)
    VALUES(live_st,'synthetic','synthetic://nonhuman-admission');
  INSERT INTO draft.condition_first_living_identities_v1(identity_key,subject_class)
    VALUES('__validation_human_nonhuman_identity__','animal') RETURNING living_identity_id INTO live_identity;
  INSERT INTO draft.condition_first_observatory_subjects(study_id,subject_key,subject_kind,is_fixture,living_identity_id)
    VALUES(live_st,'synthetic-nonhuman','individual',false,live_identity) RETURNING subject_id INTO live_subj;
  INSERT INTO draft.condition_first_observatory_condition_observations(study_id,subject_id,evidence_source_type,condition_domain,is_fixture,evidence_temporality)
    VALUES(live_st,live_subj,'observer_report','synthetic_compat',false,'retrospective');
END
$proof$;
ROLLBACK;
\echo PASS private human observation and packet behavioral proof executed and rolled back
\else
\echo ERROR: private human behavioral proof refused outside disposable loopback clone
\quit 3
\endif

-- Additional regression: historical reports lacking clock time must not
-- permanently prevent future prospective registration.
\if :run_human_clone_proof
BEGIN;
DO $date_proof$
DECLARE
  st bigint; subj bigint; other_subj bigint; rd bigint; qu bigint; src bigint;
  prospective_at timestamptz:=(date_trunc('day',clock_timestamp() AT TIME ZONE 'UTC')+interval '1 day 12 hours') AT TIME ZONE 'UTC';
  day date:=(prospective_at AT TIME ZONE 'UTC')::date;
  prior_day date:=day-1;
  meta jsonb; item record; rejected boolean; msg text;
BEGIN
  INSERT INTO draft.condition_first_observatory_studies(study_key,study_title,study_purpose,subject_scope)
    VALUES('__validation_prospective_date_guard_v1__','Synthetic date proof','Disposable proof only','individual') RETURNING study_id INTO st;
  INSERT INTO draft.condition_first_human_study_admissions_v1(study_id,authorized_by,authorization_reference)
    VALUES(st,'synthetic','synthetic://date-proof');
  UPDATE draft.condition_first_observatory_studies SET status='active_private_human_observation',real_human_data_authorized=true WHERE study_id=st;
  INSERT INTO draft.condition_first_human_subject_consents_v1(study_id,subject_key,consent_reference)
    VALUES(st,'synthetic-date-subject','synthetic://consent'),(st,'synthetic-other-subject','synthetic://consent');
  INSERT INTO draft.condition_first_observatory_subjects(study_id,subject_key,subject_kind,is_fixture)
    VALUES(st,'synthetic-date-subject','individual',false) RETURNING subject_id INTO subj;
  INSERT INTO draft.condition_first_observatory_subjects(study_id,subject_key,subject_kind,is_fixture)
    VALUES(st,'synthetic-other-subject','individual',false) RETURNING subject_id INTO other_subj;
  INSERT INTO draft.condition_first_human_packets_v1(study_id,subject_id,target_date,timezone_name,record_key,record_kind,
    source_reference,source_fidelity,source_temporality,body_text)
    VALUES(st,subj,prior_day,'UTC','old-reading','reading','synthetic://old','verbatim','retrospective','Synthetic prior reading') RETURNING packet_id INTO rd;
  INSERT INTO draft.condition_first_human_packets_v1(study_id,subject_id,target_date,timezone_name,record_key,record_kind,
    source_reference,source_fidelity,source_temporality,parent_packet_id,body_text)
    VALUES(st,subj,prior_day,'UTC','old-questions','questionnaire','synthetic://old','verbatim','retrospective',rd,'Synthetic prior questions') RETURNING packet_id INTO qu;
  INSERT INTO draft.condition_first_human_packets_v1(study_id,subject_id,target_date,timezone_name,record_key,record_kind,
    source_reference,source_fidelity,source_temporality,parent_packet_id,body_text)
    VALUES(st,subj,prior_day,'UTC','old-response','response','synthetic://old','verbatim','retrospective',qu,'Synthetic earlier testimony') RETURNING packet_id INTO src;
  meta:=jsonb_build_object('source_packet_id',src,'target_local_date',prior_day::text);
  INSERT INTO draft.condition_first_observatory_condition_observations(study_id,subject_id,observed_at,evidence_source_type,
    condition_domain,observation_text,structured_state,is_fixture,evidence_locked,status,evidence_temporality)
    VALUES(st,subj,NULL,'self_report','synthetic_date_proof','Synthetic earlier testimony',meta,false,true,'locked','retrospective');
  INSERT INTO draft.condition_first_human_packets_v1(study_id,subject_id,target_date,timezone_name,record_key,record_kind,
    source_reference,source_fidelity,source_temporality,prospective_from,body_text)
    VALUES(st,subj,day,'UTC','future-reading','reading','synthetic://future','verbatim','contemporaneous',prospective_at,'Synthetic future reading');
  IF NOT EXISTS (SELECT 1 FROM draft.condition_first_human_packets_v1 WHERE study_id=st AND record_key='future-reading' AND prospective_from=prospective_at) THEN
    RAISE EXCEPTION 'Earlier date-only evidence incorrectly prevents prospective registration';
  END IF;
  -- Each negative is confined to an exception subtransaction. A successful
  -- insertion raises a distinct error and fails the proof, never passing as
  -- an expected rejection.
  FOR item IN SELECT * FROM (VALUES
    ('missing-link',subj,'Synthetic earlier testimony','{}'::jsonb,NULL::timestamptz),
    ('invalid-link',subj,'Synthetic earlier testimony',jsonb_build_object('source_packet_id','invalid','target_local_date',prior_day::text),NULL::timestamptz),
    ('wrong-date',subj,'Synthetic earlier testimony',meta||jsonb_build_object('target_local_date',day::text),NULL::timestamptz),
    ('wrong-body',subj,'Synthetic unrelated testimony',meta,NULL::timestamptz),
    ('wrong-subject',other_subj,'Synthetic earlier testimony',meta,NULL::timestamptz),
    ('same-day-clock',subj,'Synthetic target-day testimony',meta,prospective_at)
  ) AS cases(label,subject_key_id,body,source_meta,clock_time)
  LOOP
    rejected:=false; msg:=NULL;
    BEGIN
      INSERT INTO draft.condition_first_observatory_condition_observations(study_id,subject_id,observed_at,evidence_source_type,
        condition_domain,observation_text,structured_state,is_fixture,evidence_locked,status,evidence_temporality)
        VALUES(st,item.subject_key_id,item.clock_time,'self_report','synthetic_date_proof',item.body,item.source_meta,false,true,'locked','retrospective');
      INSERT INTO draft.condition_first_human_packets_v1(study_id,subject_id,target_date,timezone_name,record_key,record_kind,
        source_reference,source_fidelity,source_temporality,prospective_from,body_text)
        VALUES(st,item.subject_key_id,day,'UTC','negative-'||item.label,'reading','synthetic://negative','verbatim','contemporaneous',prospective_at,'Should fail');
    EXCEPTION WHEN OTHERS THEN
      GET STACKED DIAGNOSTICS msg=MESSAGE_TEXT;
      rejected:=msg LIKE 'Prospective registration cannot be backdated%';
    END;
    IF NOT rejected THEN RAISE EXCEPTION 'Date proof denial % failed: %',item.label,msg; END IF;
  END LOOP;
  -- A same-day outcome packet continues to block even without a clock time.
  INSERT INTO draft.condition_first_human_packets_v1(study_id,subject_id,target_date,timezone_name,record_key,record_kind,
    source_reference,source_fidelity,source_temporality,body_text)
    VALUES(st,subj,day,'UTC','target-outcome','observation','synthetic://outcome','verbatim','retrospective','Synthetic outcome');
  rejected:=false;
  BEGIN
    INSERT INTO draft.condition_first_human_packets_v1(study_id,subject_id,target_date,timezone_name,record_key,record_kind,
      source_reference,source_fidelity,source_temporality,prospective_from,body_text)
      VALUES(st,subj,day,'UTC','after-target-outcome','reading','synthetic://late','verbatim','contemporaneous',prospective_at,'Should fail');
  EXCEPTION WHEN OTHERS THEN GET STACKED DIAGNOSTICS msg=MESSAGE_TEXT; rejected:=msg LIKE 'Prospective registration cannot be backdated%'; END;
  IF NOT rejected THEN RAISE EXCEPTION 'Same-day outcome denial failed: %',msg; END IF;
  IF NOT EXISTS (SELECT 1 FROM draft.condition_first_observatory_condition_observations
    WHERE study_id=st AND subject_id=subj AND observed_at IS NULL AND structured_state=meta AND observation_text='Synthetic earlier testimony') THEN
    RAISE EXCEPTION 'Historical evidence was not preserved';
  END IF;
END
$date_proof$;
ROLLBACK;
\echo PASS date-only historical observations allow future prospective registration; ambiguous and target-day evidence remain blocking
\else
\echo ERROR: prospective-date behavioral proof refused outside disposable loopback clone
\quit 3
\endif
