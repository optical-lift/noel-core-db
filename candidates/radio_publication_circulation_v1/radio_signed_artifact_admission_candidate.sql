-- Exact institution-authored correspondence from native Transcript Core
-- manuscript revision to canonical WNPH Work / Expression / Manifestation.
-- This is a separate attestation from rights and artifact custody.
CREATE TABLE titus.radio_transcript_source_bindings_v1 (
 binding_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 ledger_id uuid NOT NULL REFERENCES ledger.ledgers(id) ON DELETE RESTRICT,
 workspace_id uuid NOT NULL REFERENCES transcript_core.workspaces(id) ON DELETE RESTRICT,
 production_id uuid NOT NULL REFERENCES transcript_core.productions(id) ON DELETE RESTRICT,
 manuscript_revision_id uuid NOT NULL REFERENCES transcript_core.manuscript_revisions(id) ON DELETE RESTRICT,
 work_id uuid NOT NULL REFERENCES wnph.historical_works(id) ON DELETE RESTRICT,
 expression_id uuid NOT NULL REFERENCES wnph.expressions(id) ON DELETE RESTRICT,
 manifestation_id uuid NOT NULL REFERENCES wnph.manifestations(id) ON DELETE RESTRICT,
 source_asset_id uuid NOT NULL REFERENCES transcript_core.assets(id) ON DELETE RESTRICT,
 source_sha256 text NOT NULL CHECK(source_sha256~'^[0-9a-f]{64}$'),
 source_locator text NOT NULL CHECK(btrim(source_locator)<>''),
 bound_by_person_id uuid NOT NULL REFERENCES reality.entities(id) ON DELETE RESTRICT,
 authority_relation_id uuid NOT NULL REFERENCES reality.responsibility_relations(id) ON DELETE RESTRICT,
 request_id uuid NOT NULL,
 bound_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 UNIQUE(production_id,manuscript_revision_id),
 UNIQUE(bound_by_person_id,request_id)
);
ALTER TABLE titus.radio_transcript_source_bindings_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON titus.radio_transcript_source_bindings_v1 FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER radio_transcript_source_bindings_immutable_v1
 BEFORE UPDATE OR DELETE ON titus.radio_transcript_source_bindings_v1
 FOR EACH ROW EXECUTE FUNCTION titus.reject_radio_publication_mutation_v1();

CREATE FUNCTION public.titus_radio_bind_transcript_source_self_api_v1(
 p_ledger_id uuid,p_workspace_id uuid,p_production_id uuid,p_revision_id uuid,
 p_work_id uuid,p_expression_id uuid,p_manifestation_id uuid,p_request_id uuid
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path TO pg_catalog AS $radio_bind_source$
DECLARE ctx jsonb; actor uuid; institution uuid; relation_id uuid; resolved uuid;
 source_row record; prior titus.radio_transcript_source_bindings_v1%ROWTYPE;
 new_id uuid;
BEGIN
 IF p_ledger_id IS NULL OR p_workspace_id IS NULL OR p_production_id IS NULL
  OR p_revision_id IS NULL OR p_work_id IS NULL OR p_expression_id IS NULL
  OR p_manifestation_id IS NULL OR p_request_id IS NULL
 THEN RAISE EXCEPTION 'exact Transcript Core source correspondence required' USING ERRCODE='22023'; END IF;
 ctx:=titus.require_current_account_context_self_v1('institution',p_ledger_id);
 actor:=(ctx->>'personId')::uuid; institution:=(ctx->>'institutionId')::uuid;
 SELECT r.id INTO relation_id FROM reality.responsibility_relations r
 WHERE r.carrier_person_entity_id=actor
  AND r.responsibility_key='institution_publication_management'
  AND r.jurisdiction_kind='entity' AND r.jurisdiction_entity_id=institution
  AND r.jurisdiction_domain IS NULL AND r.scope=jsonb_build_object('ledgerId',p_ledger_id::text)
  AND r.relation_state='active' AND r.ended_at IS NULL AND r.began_at<=clock_timestamp()
  AND 'bind_production_source'=ANY(r.permitted_operations) FOR SHARE;
 IF relation_id IS NULL THEN RAISE EXCEPTION 'current institutional source-binding authority required' USING ERRCODE='42501'; END IF;
 resolved:=reality.resolve_responsibility_relation_v1(actor,'institution_publication_management',
  'bind_production_source','entity',institution,NULL,jsonb_build_object('ledgerId',p_ledger_id::text));
 IF resolved IS DISTINCT FROM relation_id THEN RAISE EXCEPTION 'canonical source-binding authority mismatch' USING ERRCODE='42501'; END IF;

 SELECT p.workspace_id,p.id production_id,mr.id revision_id,a.id asset_id,a.content_hash,
  a.storage_bucket,a.storage_path
 INTO source_row
 FROM transcript_core.productions p
 JOIN transcript_core.production_sources ps ON ps.production_id=p.id
 JOIN transcript_core.manuscript_revisions mr ON mr.id=ps.manuscript_revision_id
 JOIN transcript_core.manuscript_documents md ON md.id=mr.manuscript_document_id
 JOIN transcript_core.assets a ON a.id=mr.source_asset_id
 JOIN transcript_core.workspace_memberships wm ON wm.workspace_id=p.workspace_id
 WHERE p.id=p_production_id AND p.workspace_id=p_workspace_id
  AND ps.manuscript_revision_id=p_revision_id AND ps.script_revision_id IS NULL
  AND md.workspace_id=p.workspace_id AND mr.content_hash ~ '^[0-9a-f]{64}$'
  AND a.workspace_id=p.workspace_id AND a.provenance_class='manuscript_source'
  AND a.storage_bucket='transcript-core-script-sources'
  AND a.content_hash ~ '^[0-9a-f]{64}$'
  AND wm.user_id=auth.uid() AND wm.role IN ('owner','editor')
 FOR SHARE OF p,ps,mr,md,a,wm;
 IF NOT FOUND THEN RAISE EXCEPTION 'current native manuscript source and workspace authority required' USING ERRCODE='42501'; END IF;

 PERFORM 1 FROM wnph.historical_works w
 JOIN wnph.expressions e ON e.id=p_expression_id AND e.work_id=w.id
 JOIN wnph.expression_manifestations em ON em.expression_id=e.id AND em.manifestation_id=p_manifestation_id
 JOIN wnph.manifestations m ON m.id=p_manifestation_id AND m.status='established'
 WHERE w.id=p_work_id FOR SHARE OF w,e,em,m;
 IF NOT FOUND THEN RAISE EXCEPTION 'exact canonical WNPH correspondence required' USING ERRCODE='42501'; END IF;
 SELECT * INTO prior FROM titus.radio_transcript_source_bindings_v1
 WHERE bound_by_person_id=actor AND request_id=p_request_id;
 IF prior.binding_id IS NOT NULL THEN
  IF (prior.ledger_id,prior.workspace_id,prior.production_id,prior.manuscript_revision_id,
      prior.work_id,prior.expression_id,prior.manifestation_id,prior.source_asset_id,
      prior.authority_relation_id)
     IS DISTINCT FROM
     (p_ledger_id,p_workspace_id,p_production_id,p_revision_id,p_work_id,p_expression_id,
      p_manifestation_id,source_row.asset_id,relation_id)
  THEN RAISE EXCEPTION 'conflicting source binding replay' USING ERRCODE='23505'; END IF;
  RETURN jsonb_build_object('contractVersion','titus_radio_source_binding_v1',
    'bindingId',prior.binding_id,'alreadyExists',true);
 END IF;
 INSERT INTO titus.radio_transcript_source_bindings_v1(
  ledger_id,workspace_id,production_id,manuscript_revision_id,work_id,expression_id,
  manifestation_id,source_asset_id,source_sha256,source_locator,bound_by_person_id,
  authority_relation_id,request_id)
 VALUES(p_ledger_id,p_workspace_id,p_production_id,p_revision_id,p_work_id,p_expression_id,
  p_manifestation_id,source_row.asset_id,source_row.content_hash,
  source_row.storage_bucket||'/'||source_row.storage_path,actor,relation_id,p_request_id)
 RETURNING binding_id INTO new_id;
 RETURN jsonb_build_object('contractVersion','titus_radio_source_binding_v1',
  'bindingId',new_id,'sourceSha256',source_row.content_hash,'alreadyExists',false);
END
$radio_bind_source$;
REVOKE ALL ON FUNCTION public.titus_radio_bind_transcript_source_self_api_v1(uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid)
 FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.titus_radio_bind_transcript_source_self_api_v1(uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid)
 TO authenticated;

-- Callback principal identity is installed as an explicit owner-controlled
-- mapping. The callback credential cannot choose a worker by request input.
CREATE TABLE transcript_core.outbound_callback_principals_v1 (
 principal_oid oid PRIMARY KEY,
 worker_id uuid NOT NULL UNIQUE,
 enabled boolean NOT NULL DEFAULT true,
 registered_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 revoked_at timestamptz,
 CHECK ((enabled AND revoked_at IS NULL) OR (NOT enabled AND revoked_at IS NOT NULL))
);
ALTER TABLE transcript_core.outbound_callback_principals_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON transcript_core.outbound_callback_principals_v1
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1,
 transcript_core_private_callback_executor_v1,transcript_core_moonwell_job_runtime_v1;

ALTER TABLE titus.radio_verified_artifact_admissions_v1
 ALTER COLUMN delivery_package_id DROP NOT NULL,
 ADD COLUMN written_delivery_package_id uuid,
 ADD COLUMN source_job_id uuid REFERENCES transcript_core.processing_jobs(id) ON DELETE RESTRICT,
 ADD COLUMN source_job_attempt integer,
 ADD COLUMN source_worker_id uuid,
 ADD COLUMN source_assignment_revision uuid,
 ADD COLUMN completion_receipt_sha256 text,
 ADD CONSTRAINT radio_verified_artifact_source_shape_v1 CHECK (
  (artifact_role='listening_mp3' AND delivery_package_id IS NOT NULL AND written_delivery_package_id IS NULL
    AND source_job_id IS NOT NULL AND source_job_attempt BETWEEN 1 AND 3
    AND source_worker_id IS NOT NULL AND source_assignment_revision IS NOT NULL
    AND completion_receipt_sha256 ~ '^[0-9a-f]{64}$')
  OR
  (artifact_role='written_pdf' AND delivery_package_id IS NULL AND written_delivery_package_id IS NOT NULL
    AND source_job_id IS NULL AND source_job_attempt IS NULL
    AND source_worker_id IS NULL AND source_assignment_revision IS NULL
    AND completion_receipt_sha256 IS NOT NULL
    AND completion_receipt_sha256 ~ '^[0-9a-f]{64}$')
 ),
 ADD CONSTRAINT radio_verified_artifact_job_once_v1 UNIQUE(source_job_id,source_job_attempt);
