-- Noel-only correction to temporal registration. No data updates or grants.
-- Supersedes the NULL observed_at predicate in the installed private human guard.
BEGIN;
CREATE OR REPLACE FUNCTION draft.guard_condition_first_human_packet_v1()
RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path=pg_catalog,draft AS $body$
DECLARE prior_kind text; prior_timezone text;
BEGIN
  IF TG_OP<>'INSERT' THEN RAISE EXCEPTION 'Private human packets are append-only'; END IF;
  PERFORM draft.require_condition_first_human_subject_v1(NEW.study_id,NEW.subject_id);
  IF NOT EXISTS (SELECT 1 FROM pg_timezone_names WHERE name=NEW.timezone_name) THEN
    RAISE EXCEPTION 'Packet timezone must be a recognized database timezone';
  END IF;
  NEW.recorded_at:=clock_timestamp();
  IF NEW.prospective_from IS NOT NULL AND
    (NEW.prospective_from<NEW.recorded_at OR (NEW.prospective_from AT TIME ZONE NEW.timezone_name)::date<>NEW.target_date
     OR NEW.source_fidelity NOT IN ('verbatim','structured_original')
     OR NEW.source_temporality<>'contemporaneous'
     OR EXISTS (SELECT 1 FROM draft.condition_first_human_packets_v1
       WHERE study_id=NEW.study_id AND subject_id=NEW.subject_id AND target_date=NEW.target_date
         AND record_kind IN ('response','observation','adjudication'))
     OR EXISTS (SELECT 1 FROM draft.condition_first_observatory_condition_observations o
       WHERE o.study_id=NEW.study_id AND o.subject_id=NEW.subject_id
         AND (
           (o.observed_at AT TIME ZONE NEW.timezone_name)::date=NEW.target_date
           OR (o.observed_at IS NULL AND NOT EXISTS (
             -- An undated clock time is not an undated observation when its
             -- locked, verbatim source has an independently stored target day.
             -- Only a strictly earlier, same-scope source day qualifies.
             SELECT 1 FROM draft.condition_first_human_packets_v1 p
             WHERE p.study_id=o.study_id AND p.subject_id=o.subject_id
               AND p.packet_id::text=o.structured_state->>'source_packet_id'
               AND p.record_kind IN ('response','observation')
               AND p.source_fidelity IN ('verbatim','structured_original')
               AND p.source_temporality='retrospective'
               AND p.timezone_name=NEW.timezone_name
               AND p.target_date<NEW.target_date
               AND p.target_date::text=o.structured_state->>'target_local_date'
               AND p.body_text IS NOT NULL AND p.body_text=o.observation_text
               AND NOT o.is_fixture AND o.evidence_locked AND o.status='locked'
               AND o.evidence_temporality='retrospective'
           ))
         ))) THEN
    RAISE EXCEPTION 'Prospective registration cannot be backdated or follow recorded outcomes';
  END IF;
  IF NEW.parent_packet_id IS NOT NULL THEN
    SELECT record_kind,timezone_name INTO prior_kind,prior_timezone FROM draft.condition_first_human_packets_v1
      WHERE packet_id=NEW.parent_packet_id AND study_id=NEW.study_id
        AND subject_id=NEW.subject_id AND target_date=NEW.target_date;
    IF NOT FOUND OR prior_timezone<>NEW.timezone_name THEN
      RAISE EXCEPTION 'Packet parent must match study, subject, day and timezone';
    END IF;
  END IF;
  IF NEW.record_kind='response' AND (NEW.parent_packet_id IS NULL OR prior_kind NOT IN ('questionnaire','followup'))
    OR NEW.record_kind='followup' AND (NEW.parent_packet_id IS NULL OR prior_kind NOT IN ('response','adjudication'))
    OR NEW.record_kind='coordinate_verification' AND (NEW.parent_packet_id IS NULL OR prior_kind<>'reading')
    OR NEW.record_kind='correction' AND NEW.parent_packet_id IS NULL
    OR NEW.record_kind='questionnaire' AND NEW.parent_packet_id IS NOT NULL AND prior_kind<>'reading'
    OR NEW.record_kind='adjudication' AND (NEW.parent_packet_id IS NULL OR prior_kind NOT IN ('response','observation'))
    OR NEW.record_kind IN ('profile','reading','weekly_review') AND NEW.parent_packet_id IS NOT NULL THEN
    RAISE EXCEPTION 'Packet parent kind is inappropriate for record kind';
  END IF;
  RETURN NEW;
END;
$body$;
COMMIT;
