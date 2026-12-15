BEGIN;
-- Native original identity and a signed, narrowly scoped declaration.
-- Neither a claim of authorship nor the byte receipt is independent legal clearance.
CREATE TABLE titus.radio_personal_original_declarations_v1 (
 intake_id uuid PRIMARY KEY REFERENCES titus.radio_completed_production_intakes_v1(intake_id) ON DELETE RESTRICT,
 person_id uuid NOT NULL REFERENCES titus.personal_accounts_v1(person_id) ON DELETE RESTRICT,
 work_id uuid NOT NULL UNIQUE REFERENCES wnph.historical_works(id) ON DELETE RESTRICT,
 expression_id uuid NOT NULL UNIQUE REFERENCES wnph.expressions(id) ON DELETE RESTRICT,
 manifestation_id uuid NOT NULL UNIQUE REFERENCES wnph.manifestations(id) ON DELETE RESTRICT,
 package_sha256 text NOT NULL CHECK(package_sha256~'^[a-f0-9]{64}$'),
 request_id uuid NOT NULL,
 declaration_text text NOT NULL CHECK(declaration_text='I created this original work and have authority to share this edition privately, including its included material.'),
 declared_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 UNIQUE(person_id,request_id)
);
ALTER TABLE titus.radio_personal_original_declarations_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON titus.radio_personal_original_declarations_v1 FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER personal_original_declaration_immutable_v1 BEFORE UPDATE OR DELETE ON titus.radio_personal_original_declarations_v1
 FOR EACH ROW EXECUTE FUNCTION titus.reject_account_context_original_mutation_v1();

ALTER TABLE titus.radio_completed_production_bindings_v1
 ALTER COLUMN ledger_id DROP NOT NULL,
 ALTER COLUMN responsibility_id DROP NOT NULL,
 ADD CONSTRAINT radio_completed_binding_scope_v1 CHECK(
 (ledger_id IS NULL AND responsibility_id IS NULL AND producer_id=bound_by_person_id)
 OR (ledger_id IS NOT NULL AND responsibility_id IS NOT NULL));
CREATE UNIQUE INDEX radio_personal_binding_package_v1 ON titus.radio_completed_production_bindings_v1(producer_id,package_sha256) WHERE ledger_id IS NULL;

CREATE OR REPLACE FUNCTION public.titus_radio_bind_completed_production_self_api_v1(
 p_intake_id uuid,p_work_id uuid,p_expression_id uuid,p_manifestation_id uuid,p_request_id uuid
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $bind$
DECLARE v_intake titus.radio_completed_production_intakes_v1%ROWTYPE;
 v_standing jsonb; v_digest text; v_meta uuid; v_primary uuid;
 v_prior titus.radio_completed_production_bindings_v1%ROWTYPE;
BEGIN
 IF p_intake_id IS NULL OR p_work_id IS NULL OR p_expression_id IS NULL OR p_manifestation_id IS NULL
 OR p_request_id IS NULL THEN RAISE EXCEPTION 'exact completed-production WEM correspondence required' USING ERRCODE='22023'; END IF;
 PERFORM titus.require_completed_intake_session_v1();
 v_intake:=titus.radio_completed_intake_current_self_v1(p_intake_id);
 v_standing:=titus.require_radio_completed_intake_self_v1(v_intake.ledger_id);
 IF (v_standing->>'responsibilityId')::uuid IS DISTINCT FROM v_intake.responsibility_id
 THEN RAISE EXCEPTION 'current source binding responsibility changed' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM transcript_core.workspace_memberships m WHERE m.workspace_id=v_intake.workspace_id
  AND m.user_id=auth.uid() AND m.role IN ('owner','editor') FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'current native workspace editor required' USING ERRCODE='42501'; END IF;
 -- Lock the exact intake, current objects and asset rows during binding.
 PERFORM 1 FROM titus.radio_completed_production_intakes_v1 WHERE intake_id=p_intake_id FOR UPDATE;
 PERFORM 1 FROM storage.objects o JOIN titus.radio_completed_current_assets_v1 a ON a.object_id=o.id
  WHERE a.intake_id=p_intake_id FOR SHARE OF o;
 PERFORM 1 FROM transcript_core.assets x JOIN titus.radio_completed_current_assets_v1 a ON a.asset_id=x.id
  WHERE a.intake_id=p_intake_id FOR SHARE OF x;
 v_digest:=titus.radio_completed_package_digest_v1(p_intake_id);
 IF v_digest IS NULL THEN RAISE EXCEPTION 'every original requires current verified custody' USING ERRCODE='23514'; END IF;
 SELECT a.asset_id INTO v_meta FROM titus.radio_completed_current_assets_v1 a
  WHERE a.intake_id=p_intake_id AND a.asset_role='publication_metadata';
 SELECT a.asset_id INTO v_primary FROM titus.radio_completed_current_assets_v1 a
  WHERE a.intake_id=p_intake_id AND a.asset_role='continuous_audio' AND a.ordinal=1;
 IF v_meta IS NULL OR v_primary IS NULL
 THEN RAISE EXCEPTION 'completed continuous-audio edition and metadata required' USING ERRCODE='22023'; END IF;

 IF v_intake.ledger_id IS NULL AND NOT EXISTS(
 SELECT 1 FROM titus.radio_personal_original_declarations_v1 d
 WHERE d.intake_id=p_intake_id AND d.person_id=v_intake.actor_id AND d.work_id=p_work_id
 AND d.expression_id=p_expression_id AND d.manifestation_id=p_manifestation_id
 AND d.package_sha256=v_digest AND d.request_id=p_request_id)
 THEN RAISE EXCEPTION 'exact personal original declaration required' USING ERRCODE='42501'; END IF;

 -- The same native WEM correspondence predicate used by signed manuscript
 -- binding. Title agreement is required, but never treated as identity proof.
 -- The signed producer explicitly attests the correspondence by exact IDs.
 PERFORM 1 FROM wnph.historical_works w
 JOIN wnph.expressions e ON e.id=p_expression_id AND e.work_id=w.id
 JOIN wnph.expression_manifestations em ON em.expression_id=e.id AND em.manifestation_id=p_manifestation_id
 JOIN wnph.manifestations m ON m.id=p_manifestation_id AND m.status='established'
 WHERE w.id=p_work_id AND w.canonical_label=v_intake.title
 AND w.status='established' AND e.status='established' AND em.status='established'
 AND em.relationship_type='embodied_in'
 AND NOT EXISTS (
  SELECT 1 FROM wnph.expression_manifestations successor
  WHERE successor.supersedes_relationship_id=em.id
 )
 AND 1=(
  SELECT count(*) FROM wnph.expression_manifestations current_em
  WHERE current_em.expression_id=e.id AND current_em.manifestation_id=m.id
   AND NOT EXISTS (
    SELECT 1 FROM wnph.expression_manifestations successor
    WHERE successor.supersedes_relationship_id=current_em.id
   )
 )
 FOR SHARE OF w,e,em,m;
 IF NOT FOUND THEN RAISE EXCEPTION 'exact established native WEM and title required' USING ERRCODE='42501'; END IF;
 SELECT * INTO v_prior FROM titus.radio_completed_production_bindings_v1 b WHERE b.intake_id=p_intake_id;
 IF v_prior.binding_id IS NOT NULL THEN
  IF (v_prior.ledger_id,v_prior.producer_id,v_prior.work_id,v_prior.expression_id,v_prior.manifestation_id,
      v_prior.metadata_asset_id,v_prior.primary_asset_id,v_prior.package_sha256,v_prior.bound_by_person_id,v_prior.responsibility_id)
   IS DISTINCT FROM (v_intake.ledger_id,coalesce(v_intake.institution_id,v_intake.actor_id),p_work_id,p_expression_id,p_manifestation_id,
      v_meta,v_primary,v_digest,v_intake.actor_id,v_intake.responsibility_id)
  THEN RAISE EXCEPTION 'conflicting completed production correspondence' USING ERRCODE='23505'; END IF;
 ELSE
  INSERT INTO titus.radio_completed_production_bindings_v1(intake_id,ledger_id,producer_id,work_id,expression_id,
   manifestation_id,metadata_asset_id,primary_asset_id,package_sha256,bound_by_person_id,responsibility_id,request_id)
  VALUES(p_intake_id,v_intake.ledger_id,coalesce(v_intake.institution_id,v_intake.actor_id),p_work_id,p_expression_id,p_manifestation_id,
   v_meta,v_primary,v_digest,v_intake.actor_id,v_intake.responsibility_id,p_request_id)
  RETURNING * INTO v_prior;
 END IF;
 RETURN jsonb_build_object('contractVersion','titus_completed_production_binding_v1','bindingId',v_prior.binding_id,
  'intakeId',p_intake_id,'producerId',coalesce(v_intake.institution_id,v_intake.actor_id),'workId',p_work_id,'expressionId',p_expression_id,
  'editionId',p_manifestation_id,'packageSha256',v_digest,'publicationApproved',false);
END $bind$;

-- Establish a NEW original only on explicit declaration. Never adopt a
-- catalog Work by title, reuse someone else's identifiers, or imply public
-- publication. The same native binder verifies custody and correspondence.
CREATE FUNCTION public.titus_radio_declare_personal_original_self_api_v1(p_intake_id uuid,p_request_id uuid,p_confirm_original boolean)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $declare$
DECLARE i titus.radio_completed_production_intakes_v1%ROWTYPE;
 d titus.radio_personal_original_declarations_v1%ROWTYPE; digest text;
 w uuid; e uuid; m uuid; binding jsonb;
BEGIN
 IF p_intake_id IS NULL OR p_request_id IS NULL OR p_confirm_original IS DISTINCT FROM true
 THEN RAISE EXCEPTION 'explicit original-work declaration required' USING ERRCODE='22023'; END IF;
 PERFORM titus.require_completed_intake_session_v1();
 i:=titus.radio_completed_intake_current_self_v1(p_intake_id);
 IF i.ledger_id IS NOT NULL OR i.institution_id IS NOT NULL OR i.responsibility_id IS NOT NULL
 THEN RAISE EXCEPTION 'personal original intake required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM titus.radio_completed_production_intakes_v1 WHERE intake_id=p_intake_id FOR UPDATE;
 digest:=titus.radio_completed_package_digest_v1(p_intake_id);
 IF digest IS NULL THEN RAISE EXCEPTION 'verified originals required' USING ERRCODE='23514'; END IF;
 SELECT * INTO d FROM titus.radio_personal_original_declarations_v1 WHERE intake_id=p_intake_id;
 IF d.intake_id IS NOT NULL THEN
  IF d.person_id IS DISTINCT FROM i.actor_id OR d.request_id IS DISTINCT FROM p_request_id OR d.package_sha256 IS DISTINCT FROM digest
  THEN RAISE EXCEPTION 'conflicting original declaration' USING ERRCODE='23505'; END IF;
  w:=d.work_id; e:=d.expression_id; m:=d.manifestation_id;
 ELSE
  w:=gen_random_uuid(); e:=gen_random_uuid(); m:=gen_random_uuid();
  INSERT INTO wnph.historical_works(id,canonical_key,canonical_label,work_type,status)
   VALUES(w,'titus-original:'||w::text,i.title,'original_production','established');
  INSERT INTO wnph.expressions(id,canonical_key,work_id,expression_type,status)
   VALUES(e,'titus-expression:'||e::text,w,'completed_production','established');
  INSERT INTO wnph.manifestations(id,canonical_key,format_statement,status)
   VALUES(m,'titus-edition:'||m::text,'Completed digital production','established');
  INSERT INTO wnph.expression_manifestations(expression_id,manifestation_id,relationship_type,status)
   VALUES(e,m,'embodied_in','established');
  INSERT INTO titus.radio_personal_original_declarations_v1(intake_id,person_id,work_id,expression_id,manifestation_id,package_sha256,request_id,declaration_text)
   VALUES(p_intake_id,i.actor_id,w,e,m,digest,p_request_id,'I created this original work and have authority to share this edition privately, including its included material.');
 END IF;
 binding:=public.titus_radio_bind_completed_production_self_api_v1(p_intake_id,w,e,m,p_request_id);
 RETURN jsonb_build_object('contractVersion','titus_personal_original_declaration_v1','intakeId',p_intake_id,
 'personId',i.actor_id,'workId',w,'expressionId',e,'editionId',m,'bindingId',binding->>'bindingId',
 'packageSha256',digest,'alreadyExists',d.intake_id IS NOT NULL,'publicationApproved',false);
END $declare$;
REVOKE ALL ON FUNCTION public.titus_radio_declare_personal_original_self_api_v1(uuid,uuid,boolean) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.titus_radio_declare_personal_original_self_api_v1(uuid,uuid,boolean) TO authenticated;

CREATE OR REPLACE VIEW titus.radio_completed_publication_packages_v1 AS
 SELECT b.binding_id,b.intake_id,b.ledger_id,b.producer_id,b.work_id,b.expression_id,b.manifestation_id,
        b.package_sha256,v.report_sha256,v.verified_at,v.structural_report,
        a.asset_id,a.expected_sha256 AS artifact_sha256,a.byte_size,a.storage_bucket,a.storage_path,a.mime_type
 FROM titus.radio_completed_production_bindings_v1 b
 JOIN titus.radio_completed_production_intakes_v1 i ON i.intake_id=b.intake_id
  AND i.ledger_id IS NOT DISTINCT FROM b.ledger_id AND coalesce(i.institution_id,i.actor_id)=b.producer_id
  AND i.actor_id=b.bound_by_person_id AND i.responsibility_id IS NOT DISTINCT FROM b.responsibility_id
 JOIN titus.radio_completed_media_verifications_v1 v ON v.binding_id=b.binding_id
  AND v.package_sha256=b.package_sha256 AND v.verified_by_person_id=b.bound_by_person_id
  AND v.authority_relation_id IS NOT DISTINCT FROM b.responsibility_id
 JOIN titus.radio_completed_current_assets_v1 a ON a.intake_id=b.intake_id
  AND a.asset_id=b.primary_asset_id AND a.asset_role='continuous_audio' AND a.ordinal=1 AND a.mime_type='audio/mp4'
 JOIN titus.radio_completed_current_assets_v1 meta ON meta.intake_id=b.intake_id
  AND meta.asset_id=b.metadata_asset_id AND meta.asset_role='publication_metadata' AND meta.mime_type='application/json'
 JOIN wnph.historical_works w ON w.id=b.work_id AND w.status='established' AND w.canonical_label=i.title
 JOIN wnph.expressions e ON e.id=b.expression_id AND e.work_id=w.id AND e.status='established'
 JOIN wnph.manifestations m ON m.id=b.manifestation_id AND m.status='established'
 JOIN wnph.expression_manifestations em ON em.expression_id=e.id AND em.manifestation_id=m.id
  AND em.status='established' AND em.relationship_type='embodied_in'
 WHERE b.package_sha256=titus.radio_completed_package_digest_v1(b.intake_id)
 AND NOT EXISTS(SELECT 1 FROM wnph.expression_manifestations successor WHERE successor.supersedes_relationship_id=em.id)
 AND 1=(SELECT count(*) FROM wnph.expression_manifestations current_em
   WHERE current_em.expression_id=e.id AND current_em.manifestation_id=m.id
   AND NOT EXISTS(SELECT 1 FROM wnph.expression_manifestations successor
     WHERE successor.supersedes_relationship_id=current_em.id))
 AND v.report_sha256=encode(sha256(convert_to(v.structural_report::text,'UTF8')),'hex')
 AND v.structural_report->>'contractVersion'='titus_completed_media_structure_v1'
 AND v.structural_report->>'intakeId'=b.intake_id::text
 AND v.structural_report->'fullAudioDecode'='true'::jsonb
 AND v.structural_report->'embeddedChaptersMatch'='true'::jsonb
 AND v.structural_report->'classDurationsMatch'='true'::jsonb
 AND v.structural_report->'classContentEquivalenceVerified'='false'::jsonb
 AND v.structural_report->'publicationApproved'='false'::jsonb
 AND v.structural_report->'members'=(SELECT jsonb_agg(jsonb_build_object(
   'slotId',x.slot_id,'assetId',x.asset_id,'objectId',x.object_id,'objectVersion',x.object_version,
   'role',x.asset_role,'ordinal',x.ordinal,'sha256',x.expected_sha256,'byteSize',x.byte_size)
   ORDER BY x.asset_role,x.ordinal)
   FROM titus.radio_completed_current_assets_v1 x WHERE x.intake_id=b.intake_id
   AND x.asset_role IN ('continuous_audio','class_audio','publication_metadata'))
 AND NOT EXISTS (SELECT 1 FROM titus.radio_verified_artifact_admissions_v1 prior
   WHERE prior.completed_binding_id=b.binding_id AND prior.verification_receipt_sha256 IS DISTINCT FROM v.report_sha256)
 UNION ALL
 SELECT b.binding_id,b.intake_id,b.ledger_id,b.producer_id,b.work_id,b.expression_id,b.manifestation_id,
        b.package_sha256,proof.report_sha256,b.bound_at AS verified_at,proof.receipt AS structural_report,
        a.asset_id,a.expected_sha256 AS artifact_sha256,a.byte_size,a.storage_bucket,a.storage_path,a.mime_type
 FROM titus.radio_completed_production_bindings_v1 b
 JOIN titus.radio_completed_production_intakes_v1 i ON i.intake_id=b.intake_id
  AND i.ledger_id IS NOT DISTINCT FROM b.ledger_id AND coalesce(i.institution_id,i.actor_id)=b.producer_id
  AND i.actor_id=b.bound_by_person_id AND i.responsibility_id IS NOT DISTINCT FROM b.responsibility_id
 JOIN titus.radio_completed_current_assets_v1 a ON a.intake_id=b.intake_id
  AND a.asset_id=b.primary_asset_id AND a.asset_role='continuous_audio' AND a.ordinal=1 AND a.mime_type='audio/mp4'
 JOIN titus.radio_completed_current_assets_v1 meta ON meta.intake_id=b.intake_id
  AND meta.asset_id=b.metadata_asset_id AND meta.asset_role='publication_metadata' AND meta.mime_type='application/json'
 JOIN wnph.historical_works w ON w.id=b.work_id AND w.status='established' AND w.canonical_label=i.title
 JOIN wnph.expressions e ON e.id=b.expression_id AND e.work_id=w.id AND e.status='established'
 JOIN wnph.manifestations m ON m.id=b.manifestation_id AND m.status='established'
 JOIN wnph.expression_manifestations em ON em.expression_id=e.id AND em.manifestation_id=m.id
  AND em.status='established' AND em.relationship_type='embodied_in'
 CROSS JOIN LATERAL (
  SELECT jsonb_build_object('contractVersion','titus_completed_original_integrity_v1',
   'intakeId',b.intake_id,'bindingId',b.binding_id,'packageSha256',b.package_sha256,
   'verificationBasis','independent_original_byte_readback','fullAudioDecode',false,
   'embeddedChaptersMatch',false,'classDurationsMatch',false,
   'classContentEquivalenceVerified',false,'publicationApproved',false,
   'members',(SELECT jsonb_agg(jsonb_build_object(
    'slotId',x.slot_id,'assetId',x.asset_id,'objectId',x.object_id,'objectVersion',x.object_version,
    'role',x.asset_role,'ordinal',x.ordinal,'sha256',x.expected_sha256,'byteSize',x.byte_size)
    ORDER BY x.asset_role,x.ordinal)
    FROM titus.radio_completed_current_assets_v1 x WHERE x.intake_id=b.intake_id)) AS receipt
 ) evidence
 CROSS JOIN LATERAL (
  SELECT evidence.receipt,encode(sha256(convert_to(evidence.receipt::text,'UTF8')),'hex') AS report_sha256
 ) proof
 WHERE b.package_sha256=titus.radio_completed_package_digest_v1(b.intake_id)
 AND NOT EXISTS(SELECT 1 FROM wnph.expression_manifestations successor WHERE successor.supersedes_relationship_id=em.id)
 AND 1=(SELECT count(*) FROM wnph.expression_manifestations current_em
   WHERE current_em.expression_id=e.id AND current_em.manifestation_id=m.id
   AND NOT EXISTS(SELECT 1 FROM wnph.expression_manifestations successor
     WHERE successor.supersedes_relationship_id=current_em.id))

 AND (
  EXISTS (SELECT 1 FROM titus.radio_verified_artifact_admissions_v1 prior
   WHERE prior.completed_binding_id=b.binding_id AND prior.verification_receipt_sha256=proof.report_sha256)
  OR (
   NOT EXISTS (SELECT 1 FROM titus.radio_verified_artifact_admissions_v1 prior WHERE prior.completed_binding_id=b.binding_id)
   AND NOT EXISTS (SELECT 1 FROM titus.radio_completed_media_verifications_v1 stronger WHERE stronger.binding_id=b.binding_id)
  )
 );

REVOKE ALL ON titus.radio_completed_publication_packages_v1 FROM PUBLIC,anon,authenticated,service_role;
COMMIT;
