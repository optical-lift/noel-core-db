-- HELD structural-media evidence for already verified external productions.
-- Requires the lineage-hardened completed binding, not a new publication
-- registry. This receipt does not admit distribution or authorize playback.
CREATE TABLE titus.radio_completed_media_verifications_v1 (
 binding_id uuid PRIMARY KEY REFERENCES titus.radio_completed_production_bindings_v1(binding_id) ON DELETE RESTRICT,
 package_sha256 text NOT NULL CHECK(package_sha256~'^[0-9a-f]{64}$'),
 structural_report jsonb NOT NULL CHECK(jsonb_typeof(structural_report)='object'),
 report_sha256 text NOT NULL CHECK(report_sha256~'^[0-9a-f]{64}$'),
 verified_by_person_id uuid NOT NULL REFERENCES reality.entities(id) ON DELETE RESTRICT,
 verified_session_id uuid NOT NULL,
 authority_relation_id uuid NOT NULL REFERENCES reality.responsibility_relations(id) ON DELETE RESTRICT,
 verified_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
ALTER TABLE titus.radio_completed_media_verifications_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON titus.radio_completed_media_verifications_v1 FROM PUBLIC,anon,authenticated,service_role,
 transcript_core_private_callback_runtime_v1,transcript_core_private_callback_executor_v1;
CREATE TRIGGER radio_completed_media_verification_immutable_v1
 BEFORE UPDATE OR DELETE ON titus.radio_completed_media_verifications_v1
 FOR EACH ROW EXECUTE FUNCTION titus.reject_radio_publication_mutation_v1();

-- A restricted host attests actual full decode and structural correspondence.
-- Browser clients cannot attest measurements, and structural success is not
-- proof that an independently encoded class has the same semantic content.
CREATE FUNCTION transcript_core_callback_v1.private_verify_completed_media_structure_v1(
 p_intake_id uuid,p_report jsonb
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $structure$
DECLARE v_sid uuid; v_intake titus.radio_completed_production_intakes_v1%ROWTYPE;
 v_binding titus.radio_completed_production_bindings_v1%ROWTYPE;
 v_prior titus.radio_completed_media_verifications_v1%ROWTYPE;
 v_members jsonb; v_classes integer; v_primary integer; v_metadata integer;
 v_duration numeric; v_chapters numeric; v_digest text; v_report_sha text;
BEGIN
 IF session_user<>'transcript_core_private_callback_runtime_v1'
 THEN RAISE EXCEPTION 'dedicated private callback runtime required' USING ERRCODE='42501'; END IF;
 IF p_intake_id IS NULL OR jsonb_typeof(p_report) IS DISTINCT FROM 'object'
 OR octet_length(p_report::text)>131072
 THEN RAISE EXCEPTION 'exact bounded structural report required' USING ERRCODE='22023'; END IF;
 v_sid:=titus.require_completed_intake_session_v1();
 v_intake:=titus.radio_completed_intake_current_self_v1(p_intake_id);
 -- Acquire the same standing before taking the intake lock as the binder.
 IF (titus.require_radio_completed_intake_self_v1(v_intake.ledger_id)->>'responsibilityId')::uuid
  IS DISTINCT FROM v_intake.responsibility_id
 THEN RAISE EXCEPTION 'current media verification responsibility changed' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM titus.radio_completed_production_intakes_v1 WHERE intake_id=p_intake_id FOR UPDATE;
 SELECT * INTO v_binding FROM titus.radio_completed_production_bindings_v1
 WHERE intake_id=p_intake_id FOR SHARE;
 IF v_binding.binding_id IS NULL
 THEN RAISE EXCEPTION 'existing signed native WEM correspondence required' USING ERRCODE='42501'; END IF;
 -- Exact replay reuses the owning operation's signed standing, current
 -- relationship and locked custody checks. The binding must already exist.
 PERFORM public.titus_radio_bind_completed_production_self_api_v1(
  p_intake_id,v_binding.work_id,v_binding.expression_id,v_binding.manifestation_id,v_binding.request_id);
 v_digest:=titus.radio_completed_package_digest_v1(p_intake_id);
 IF v_digest IS NULL OR v_digest IS DISTINCT FROM v_binding.package_sha256
 THEN RAISE EXCEPTION 'current package correspondence changed' USING ERRCODE='23514'; END IF;
 SELECT jsonb_agg(jsonb_build_object('slotId',a.slot_id,'assetId',a.asset_id,
   'objectId',a.object_id,'objectVersion',a.object_version,'role',a.asset_role,
   'ordinal',a.ordinal,'sha256',a.expected_sha256,'byteSize',a.byte_size)
   ORDER BY a.asset_role,a.ordinal),
  count(*) FILTER (WHERE a.asset_role='class_audio' AND a.mime_type='audio/mpeg'),
  count(*) FILTER (WHERE a.asset_role='continuous_audio' AND a.mime_type='audio/mp4'),
  count(*) FILTER (WHERE a.asset_role='publication_metadata' AND a.mime_type='application/json')
 INTO v_members,v_classes,v_primary,v_metadata
 FROM titus.radio_completed_current_assets_v1 a WHERE a.intake_id=p_intake_id
 AND a.asset_role IN ('class_audio','continuous_audio','publication_metadata');
 IF v_members IS NULL OR v_primary<>1 OR v_metadata<>1 OR v_classes NOT BETWEEN 1 AND 100
 OR jsonb_array_length(v_members)<>v_classes+2
 OR jsonb_typeof(p_report->'durationMs') IS DISTINCT FROM 'number'
 OR jsonb_typeof(p_report->'chapterCount') IS DISTINCT FROM 'number'
 THEN RAISE EXCEPTION 'current supported structural profile required' USING ERRCODE='23514'; END IF;
 v_duration:=(p_report->>'durationMs')::numeric;
 v_chapters:=(p_report->>'chapterCount')::numeric;
 IF v_duration NOT BETWEEN 1 AND 86400000 OR v_duration<>trunc(v_duration)
 OR v_chapters NOT BETWEEN 1 AND 1000 OR v_chapters<>trunc(v_chapters)
 OR p_report IS DISTINCT FROM jsonb_build_object(
  'contractVersion','titus_completed_media_structure_v1','intakeId',p_intake_id,
  'members',v_members,'durationMs',v_duration,'chapterCount',v_chapters,'classCount',v_classes,
  'fullAudioDecode',true,'embeddedChaptersMatch',true,'classDurationsMatch',true,
  'classContentEquivalenceVerified',false,'publicationApproved',false)
 THEN RAISE EXCEPTION 'structural report does not match current native package' USING ERRCODE='23514'; END IF;
 v_report_sha:=encode(sha256(convert_to(p_report::text,'UTF8')),'hex');
 SELECT * INTO v_prior FROM titus.radio_completed_media_verifications_v1
 WHERE binding_id=v_binding.binding_id;
 IF v_prior.binding_id IS NULL THEN
  INSERT INTO titus.radio_completed_media_verifications_v1(binding_id,package_sha256,structural_report,
   report_sha256,verified_by_person_id,verified_session_id,authority_relation_id)
  VALUES(v_binding.binding_id,v_digest,p_report,v_report_sha,v_intake.actor_id,v_sid,v_intake.responsibility_id)
  RETURNING * INTO v_prior;
 ELSIF (v_prior.package_sha256,v_prior.structural_report,v_prior.report_sha256,
        v_prior.verified_by_person_id,v_prior.authority_relation_id)
  IS DISTINCT FROM (v_digest,p_report,v_report_sha,v_intake.actor_id,v_intake.responsibility_id)
 THEN RAISE EXCEPTION 'conflicting structural verification replay' USING ERRCODE='23505'; END IF;
 RETURN jsonb_build_object('contractVersion','titus_completed_media_verification_receipt_v1',
  'intakeId',p_intake_id,'bindingId',v_binding.binding_id,'packageSha256',v_digest,
  'reportSha256',v_report_sha,'structurallyVerified',true,
  'classContentEquivalenceVerified',false,'publicationApproved',false);
END $structure$;
REVOKE ALL ON FUNCTION transcript_core_callback_v1.private_verify_completed_media_structure_v1(uuid,jsonb)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1,
 transcript_core_moonwell_job_runtime_v1,transcript_core_private_callback_executor_v1;
GRANT EXECUTE ON FUNCTION transcript_core_callback_v1.private_verify_completed_media_structure_v1(uuid,jsonb)
 TO transcript_core_private_callback_executor_v1;
