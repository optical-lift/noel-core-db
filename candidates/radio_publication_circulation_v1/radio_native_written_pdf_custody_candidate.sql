-- Native written manuscript export custody. This is a separate PDF path; it
-- reads Transcript Core manuscript revisions and does not create an audio job,
-- master, delivery profile, or listening artifact.
DO $written_pdf_preflight$
BEGIN
 IF to_regclass('transcript_core.manuscript_revisions') IS NULL
  OR to_regclass('transcript_core.narration_units') IS NULL
  OR to_regclass('transcript_core.production_sources') IS NULL THEN
  RAISE EXCEPTION 'native manuscript revision and ordered units are required';
 END IF;
 IF to_regprocedure('transcript_core.require_verified_listening_object_v1(uuid,uuid,text,text,text,bigint)') IS NULL
  OR to_regprocedure('public.transcript_core_path_workspace(text)') IS NULL THEN
  RAISE EXCEPTION 'private Storage object verification prerequisites are required';
 END IF;
END
$written_pdf_preflight$;

ALTER TYPE transcript_core.asset_provenance_class ADD VALUE IF NOT EXISTS 'written_export';

CREATE FUNCTION transcript_core.require_verified_written_object_v1(
 p_workspace uuid,p_object uuid,p_version text,p_size bigint
) RETURNS storage.objects LANGUAGE plpgsql SECURITY INVOKER
SET search_path TO pg_catalog AS $written_object$
DECLARE o storage.objects%ROWTYPE;
BEGIN
 IF p_workspace IS NULL OR p_object IS NULL OR p_version IS NULL
  OR length(p_version) NOT BETWEEN 1 AND 200 OR p_size IS NULL OR p_size<1 THEN
  RAISE EXCEPTION 'exact private written object evidence required' USING ERRCODE='22023';
 END IF;
 PERFORM 1 FROM storage.buckets b
 WHERE b.id='transcript-core-generated-renders' AND b.public IS FALSE FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'private export bucket required' USING ERRCODE='42501'; END IF;
 SELECT * INTO o FROM storage.objects x
 WHERE x.id=p_object AND x.version=p_version
  AND x.bucket_id='transcript-core-generated-renders'
  AND x.archived_at IS NULL AND coalesce(x.is_delete_marker,false)=false
  AND public.transcript_core_path_workspace(x.name)=p_workspace
  AND x.metadata->>'size'=p_size::text
  AND x.metadata->>'mimetype'='application/pdf'
 FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'verified private PDF object changed' USING ERRCODE='23514'; END IF;
 IF (SELECT count(*) FROM storage.objects x
   WHERE x.bucket_id=o.bucket_id AND x.name=o.name AND x.archived_at IS NULL
    AND coalesce(x.is_delete_marker,false)=false)<>1 THEN
  RAISE EXCEPTION 'ambiguous current private PDF object' USING ERRCODE='23514';
 END IF;
 RETURN o;
END
$written_object$;
REVOKE ALL ON FUNCTION transcript_core.require_verified_written_object_v1(uuid,uuid,text,bigint)
 FROM PUBLIC,anon,authenticated,service_role;



-- Signed editor read for the native exporter. It selects the exact revision
-- already attached to the production; it does not bind WNPH identity or rights.
CREATE FUNCTION public.transcript_core_written_export_snapshot_self_api_v1(
 p_production uuid,p_revision uuid
) RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path TO pg_catalog AS $written_snapshot$
DECLARE uid uuid; claims jsonb; sid uuid; workspace uuid; revision_hash text;
 title text; units jsonb; units_sha text;
BEGIN
 uid:=auth.uid(); claims:=auth.jwt();
 IF uid IS NULL OR claims->>'role' IS DISTINCT FROM 'authenticated'
  OR coalesce(claims->>'is_anonymous','true')<>'false'
  OR coalesce(claims->>'session_id','') !~ '^[a-f0-9-]{36} in the
-- exact selected production's private written namespace. Staging is not custody.
CREATE FUNCTION transcript_core.written_render_storage_authorized_self_v1(
 p_bucket text,p_name text
) RETURNS boolean LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path TO pg_catalog AS $written_upload$
DECLARE uid uuid; claims jsonb; sid uuid; w uuid; p uuid;
BEGIN
 IF p_bucket IS DISTINCT FROM 'transcript-core-generated-renders' OR p_name IS NULL OR
  p_name !~ '^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}/[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}/written/[0-9a-f]{64}\.pdf (
 package_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 operation_request_id uuid NOT NULL,
 workspace_id uuid NOT NULL REFERENCES transcript_core.workspaces(id) ON DELETE RESTRICT,
 production_id uuid NOT NULL REFERENCES transcript_core.productions(id) ON DELETE RESTRICT,
 manuscript_revision_id uuid NOT NULL REFERENCES transcript_core.manuscript_revisions(id) ON DELETE RESTRICT,
 source_revision_sha256 text NOT NULL CHECK(source_revision_sha256~'^[0-9a-f]{64}$'),
 unit_snapshot_sha256 text NOT NULL CHECK(unit_snapshot_sha256~'^[0-9a-f]{64}$'),
 asset_id uuid NOT NULL REFERENCES transcript_core.assets(id) ON DELETE RESTRICT,
 artifact_sha256 text NOT NULL CHECK(artifact_sha256~'^[0-9a-f]{64}$'),
 byte_size bigint NOT NULL CHECK(byte_size BETWEEN 1 AND 536870912),
 object_id uuid NOT NULL,
 object_version text NOT NULL CHECK(length(object_version) BETWEEN 1 AND 200),
 export_receipt jsonb NOT NULL CHECK(jsonb_typeof(export_receipt)='object'),
 export_receipt_sha256 text NOT NULL CHECK(export_receipt_sha256~'^[0-9a-f]{64}$'),
 readback_sha256 text NOT NULL CHECK(readback_sha256~'^[0-9a-f]{64}$'),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 CHECK(artifact_sha256=readback_sha256),
 UNIQUE(production_id,manuscript_revision_id,artifact_sha256),
 UNIQUE(production_id,manuscript_revision_id,operation_request_id)
);
CREATE TABLE transcript_core.written_delivery_package_artifacts_v1 (
 package_id uuid NOT NULL REFERENCES transcript_core.written_delivery_packages_v1(package_id) ON DELETE RESTRICT,
 asset_id uuid NOT NULL REFERENCES transcript_core.assets(id) ON DELETE RESTRICT,
 artifact_role text NOT NULL CHECK(artifact_role='written_pdf'),
 artifact_sha256 text NOT NULL CHECK(artifact_sha256~'^[0-9a-f]{64}$'),
 byte_size bigint NOT NULL CHECK(byte_size BETWEEN 1 AND 536870912),
 export_receipt_sha256 text NOT NULL CHECK(export_receipt_sha256~'^[0-9a-f]{64}$'),
 readback_sha256 text NOT NULL CHECK(readback_sha256~'^[0-9a-f]{64}$'),
 PRIMARY KEY(package_id,artifact_role),
 UNIQUE(asset_id),
 CHECK(artifact_sha256=readback_sha256)
);
ALTER TABLE transcript_core.written_delivery_packages_v1 ENABLE ROW LEVEL SECURITY;
ALTER TABLE transcript_core.written_delivery_package_artifacts_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON transcript_core.written_delivery_packages_v1,
 transcript_core.written_delivery_package_artifacts_v1 FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION transcript_core.reject_written_delivery_mutation_v1()
RETURNS trigger LANGUAGE plpgsql SET search_path TO pg_catalog AS $written_immutable$
BEGIN
 RAISE EXCEPTION 'native written export receipts are immutable' USING ERRCODE='55000';
END
$written_immutable$;
CREATE TRIGGER written_delivery_package_immutable_v1
 BEFORE UPDATE OR DELETE ON transcript_core.written_delivery_packages_v1
 FOR EACH ROW EXECUTE FUNCTION transcript_core.reject_written_delivery_mutation_v1();
CREATE TRIGGER written_delivery_artifact_immutable_v1
 BEFORE UPDATE OR DELETE ON transcript_core.written_delivery_package_artifacts_v1
 FOR EACH ROW EXECUTE FUNCTION transcript_core.reject_written_delivery_mutation_v1();
REVOKE ALL ON FUNCTION transcript_core.reject_written_delivery_mutation_v1()
 FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION transcript_core.complete_verified_written_export_v1(
 p_production uuid,p_revision uuid,p_object uuid,p_object_version text,
 p_source_revision_sha256 text,p_unit_snapshot_sha256 text,
 p_pdf_sha256 text,p_pdf_byte_size bigint,p_readback_sha256 text,
 p_export_receipt jsonb,p_request_id uuid
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER
SET search_path TO pg_catalog AS $written_complete$
DECLARE uid uuid; claims jsonb; sid uuid; exp_epoch bigint; workspace uuid;
 source_asset transcript_core.assets%ROWTYPE; revision transcript_core.manuscript_revisions%ROWTYPE;
 obj storage.objects%ROWTYPE; asset_id uuid; units_sha text; receipt_sha text; v_package_id uuid;
 prior transcript_core.written_delivery_packages_v1%ROWTYPE; package_id uuid;
BEGIN
 IF p_production IS NULL OR p_revision IS NULL OR p_object IS NULL
  OR p_request_id IS NULL OR p_source_revision_sha256 !~ '^[0-9a-f]{64}$'
  OR p_unit_snapshot_sha256 !~ '^[0-9a-f]{64}$'
  OR p_pdf_sha256 !~ '^[0-9a-f]{64}$' OR p_readback_sha256 IS DISTINCT FROM p_pdf_sha256
  OR p_pdf_byte_size IS NULL OR p_pdf_byte_size NOT BETWEEN 1 AND 536870912
  OR jsonb_typeof(p_export_receipt) IS DISTINCT FROM 'object'
  OR p_export_receipt->'publication_approved' IS DISTINCT FROM 'false'::jsonb
 THEN RAISE EXCEPTION 'exact private written export evidence required' USING ERRCODE='22023'; END IF;

 uid:=auth.uid(); claims:=auth.jwt();
 IF uid IS NULL OR claims->>'role' IS DISTINCT FROM 'authenticated'
  OR coalesce(claims->>'is_anonymous','true')<>'false'
  OR coalesce(claims->>'session_id','') !~ '^[a-f0-9-]{36}$'
  OR coalesce(claims->>'exp','') !~ '^[0-9]{1,12}$'
 THEN RAISE EXCEPTION 'current signed manuscript session required' USING ERRCODE='42501'; END IF;
 sid:=(claims->>'session_id')::uuid; exp_epoch:=(claims->>'exp')::bigint;
 IF exp_epoch<=extract(epoch FROM clock_timestamp()) THEN
  RAISE EXCEPTION 'current signed manuscript session required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM auth.users u JOIN auth.sessions s ON s.user_id=u.id
 WHERE u.id=uid AND s.id=sid AND u.deleted_at IS NULL
  AND u.email_confirmed_at IS NOT NULL
  AND (u.banned_until IS NULL OR u.banned_until<=clock_timestamp())
  AND (s.not_after IS NULL OR s.not_after>clock_timestamp()) FOR SHARE OF u,s;
 IF NOT FOUND THEN RAISE EXCEPTION 'current signed manuscript session required' USING ERRCODE='42501'; END IF;

 SELECT p.workspace_id INTO workspace FROM transcript_core.productions p
 WHERE p.id=p_production AND p.status<>'archived' FOR UPDATE;
 IF workspace IS NULL THEN RAISE EXCEPTION 'current manuscript production required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM transcript_core.workspace_memberships m
 WHERE m.workspace_id=workspace AND m.user_id=uid AND m.role IN ('owner','editor') FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'current manuscript editor required' USING ERRCODE='42501'; END IF;
 SELECT mr.* INTO revision FROM transcript_core.manuscript_revisions mr
 JOIN transcript_core.production_sources ps ON ps.production_id=p_production
  AND ps.manuscript_revision_id=mr.id AND ps.script_revision_id IS NULL
 JOIN transcript_core.manuscript_documents md ON md.id=mr.manuscript_document_id
 WHERE mr.id=p_revision AND md.workspace_id=workspace
  AND mr.content_hash=p_source_revision_sha256 FOR SHARE OF mr,ps,md;
 IF revision.id IS NULL THEN RAISE EXCEPTION 'selected native manuscript revision changed' USING ERRCODE='23514'; END IF;
 SELECT a.* INTO source_asset FROM transcript_core.assets a
 WHERE a.id=revision.source_asset_id AND a.workspace_id=workspace
  AND a.provenance_class='manuscript_source'
  AND a.storage_bucket='transcript-core-script-sources' FOR SHARE;
 IF source_asset.id IS NULL THEN RAISE EXCEPTION 'native manuscript source asset unavailable' USING ERRCODE='23514'; END IF;

 SELECT encode(sha256(convert_to(coalesce(jsonb_agg(jsonb_build_object(
   'sequence',n.sequence,'kind',n.unit_kind,'chapterKey',n.chapter_key,
   'chapterTitle',n.chapter_title,'povKey',n.pov_key,'povDisplayName',n.pov_display_name,
   'text',n.text,'sourceAnchor',n.source_anchor) ORDER BY n.sequence)::text,'[]'),'UTF8')),'hex')
 INTO units_sha FROM transcript_core.narration_units n
 WHERE n.manuscript_revision_id=p_revision;
 IF units_sha IS DISTINCT FROM p_unit_snapshot_sha256 THEN
  RAISE EXCEPTION 'native written export does not match ordered manuscript units' USING ERRCODE='23514'; END IF;
 obj:=transcript_core.require_verified_written_object_v1(workspace,p_object,p_object_version,p_pdf_byte_size);
 receipt_sha:=encode(sha256(convert_to(p_export_receipt::text,'UTF8')),'hex');
 IF p_export_receipt->>'productionId' IS DISTINCT FROM p_production::text
  OR p_export_receipt->>'manuscriptRevisionId' IS DISTINCT FROM p_revision::text
  OR p_export_receipt->>'sourceRevisionSha256' IS DISTINCT FROM p_source_revision_sha256
  OR p_export_receipt->>'unitSnapshotSha256' IS DISTINCT FROM units_sha
  OR p_export_receipt->>'pdfSha256' IS DISTINCT FROM p_pdf_sha256
  OR p_export_receipt->>'byteSize' IS DISTINCT FROM p_pdf_byte_size::text
  OR p_export_receipt->>'objectId' IS DISTINCT FROM p_object::text
  OR p_export_receipt->>'objectVersion' IS DISTINCT FROM p_object_version
 THEN RAISE EXCEPTION 'written export receipt identity mismatch' USING ERRCODE='23514'; END IF;
 SELECT * INTO prior FROM transcript_core.written_delivery_packages_v1
 WHERE production_id=p_production AND manuscript_revision_id=p_revision
  AND operation_request_id=p_request_id;
 IF prior.package_id IS NOT NULL THEN
  IF prior.artifact_sha256 IS DISTINCT FROM p_pdf_sha256
   OR prior.source_revision_sha256 IS DISTINCT FROM p_source_revision_sha256
   OR prior.unit_snapshot_sha256 IS DISTINCT FROM units_sha
   OR prior.asset_id IS DISTINCT FROM (
    SELECT a.id FROM transcript_core.assets a
    WHERE a.workspace_id=workspace AND a.storage_bucket=obj.bucket_id AND a.storage_path=obj.name)
   OR prior.export_receipt_sha256 IS DISTINCT FROM receipt_sha
   OR prior.object_id IS DISTINCT FROM p_object OR prior.object_version IS DISTINCT FROM p_object_version
  THEN RAISE EXCEPTION 'conflicting written export replay' USING ERRCODE='23505'; END IF;
  RETURN jsonb_build_object('contractVersion','transcript_core_written_delivery_v1',
   'packageId',prior.package_id,'assetId',prior.asset_id,'alreadyExists',true);
 END IF;

 INSERT INTO transcript_core.assets(workspace_id,provenance_class,storage_bucket,storage_path,
  content_hash,mime_type,byte_size)
 VALUES(workspace,'written_export',obj.bucket_id,obj.name,p_pdf_sha256,'application/pdf',p_pdf_byte_size)
 ON CONFLICT(workspace_id,storage_bucket,storage_path) DO NOTHING;
 SELECT a.id INTO asset_id FROM transcript_core.assets a
 WHERE a.workspace_id=workspace AND a.storage_bucket=obj.bucket_id AND a.storage_path=obj.name
  AND a.provenance_class='written_export' AND a.content_hash=p_pdf_sha256
  AND a.mime_type='application/pdf' AND a.byte_size=p_pdf_byte_size FOR SHARE;
 IF asset_id IS NULL THEN RAISE EXCEPTION 'existing Storage asset conflicts with written PDF' USING ERRCODE='23505'; END IF;
 INSERT INTO transcript_core.written_delivery_packages_v1(
  operation_request_id,workspace_id,production_id,manuscript_revision_id,source_revision_sha256,
  unit_snapshot_sha256,asset_id,artifact_sha256,byte_size,object_id,object_version,
  export_receipt,export_receipt_sha256,readback_sha256)
 VALUES(p_request_id,workspace,p_production,p_revision,p_source_revision_sha256,units_sha,
  asset_id,p_pdf_sha256,p_pdf_byte_size,p_object,p_object_version,p_export_receipt,
  receipt_sha,p_readback_sha256)
 RETURNING package_id INTO v_package_id;
 INSERT INTO transcript_core.written_delivery_package_artifacts_v1(
  package_id,asset_id,artifact_role,artifact_sha256,byte_size,export_receipt_sha256,readback_sha256)
 VALUES(v_package_id,asset_id,'written_pdf',p_pdf_sha256,p_pdf_byte_size,receipt_sha,p_readback_sha256);
 RETURN jsonb_build_object('contractVersion','transcript_core_written_delivery_v1',
  'packageId',v_package_id,'assetId',asset_id,'exportReceiptSha256',receipt_sha,'alreadyExists',false);
END
$written_complete$;

CREATE FUNCTION transcript_core_callback_v1.private_complete_verified_written_export_v1(
 p_production uuid,p_revision uuid,p_object uuid,p_object_version text,
 p_source_revision_sha256 text,p_unit_snapshot_sha256 text,
 p_pdf_sha256 text,p_pdf_byte_size bigint,p_readback_sha256 text,
 p_export_receipt jsonb,p_request_id uuid
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path TO pg_catalog AS $private_written$
BEGIN
 IF session_user<>'transcript_core_private_callback_runtime_v1' THEN
  RAISE EXCEPTION 'dedicated private callback runtime required' USING ERRCODE='42501'; END IF;
 RETURN transcript_core.complete_verified_written_export_v1(
  p_production,p_revision,p_object,p_object_version,p_source_revision_sha256,
  p_unit_snapshot_sha256,p_pdf_sha256,p_pdf_byte_size,p_readback_sha256,
  p_export_receipt,p_request_id);
END
$private_written$;
REVOKE ALL ON FUNCTION transcript_core_callback_v1.private_complete_verified_written_export_v1(
 uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb,uuid)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1;
GRANT EXECUTE ON FUNCTION transcript_core_callback_v1.private_complete_verified_written_export_v1(
 uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb,uuid)
 TO transcript_core_private_callback_executor_v1;

-- One shared package-source view keeps downstream Radio consumers independent
-- of the audio package table for written PDF realizations.
CREATE VIEW titus.radio_verified_artifact_packages_v1 AS
 SELECT b.delivery_package_id AS package_id,b.asset_id,b.artifact_role,
  b.artifact_sha256,b.byte_size,b.source_master_sha256,b.export_receipt_sha256
 FROM transcript_core.delivery_package_artifacts b
 UNION ALL
 SELECT b.package_id,b.asset_id,b.artifact_role,b.artifact_sha256,b.byte_size,
  NULL::text AS source_master_sha256,b.export_receipt_sha256
 FROM transcript_core.written_delivery_package_artifacts_v1 b;
REVOKE ALL ON titus.radio_verified_artifact_packages_v1 FROM PUBLIC,anon,authenticated,service_role;

ALTER TABLE titus.radio_verified_artifact_admissions_v1
 ALTER COLUMN source_master_sha256 DROP NOT NULL,
 ADD COLUMN source_revision_sha256 text,
 ADD CONSTRAINT radio_written_revision_hash_shape_v1 CHECK (
  (artifact_role='listening_mp3' AND source_master_sha256 IS NOT NULL AND source_revision_sha256 IS NULL)
  OR (artifact_role='written_pdf' AND source_master_sha256 IS NULL
      AND source_revision_sha256~'^[0-9a-f]{64}$')
 ),
 ADD CONSTRAINT radio_written_package_fk_v1 FOREIGN KEY(written_delivery_package_id)
  REFERENCES transcript_core.written_delivery_packages_v1(package_id) ON DELETE RESTRICT;


-- Radio consumes the native PDF package only after the trusted callback
-- confirms its independent institutional Work/Expression/Manifestation map.
CREATE FUNCTION transcript_core_callback_v1.private_admit_radio_written_pdf_v1(
 p_ledger uuid,p_production uuid,p_revision uuid,
 p_work uuid,p_expression uuid,p_manifestation uuid,p_request_id uuid,
 p_object uuid,p_object_version text,p_source_revision_sha256 text,
 p_unit_snapshot_sha256 text,p_pdf_sha256 text,p_pdf_byte_size bigint,
 p_readback_sha256 text,p_export_receipt jsonb
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path TO pg_catalog AS $radio_written_callback$
DECLARE binding titus.radio_transcript_source_bindings_v1%ROWTYPE;
 native_receipt jsonb; package_id uuid; asset_id uuid; receipt_sha text;
 package transcript_core.written_delivery_packages_v1%ROWTYPE;
 admission titus.radio_verified_artifact_admissions_v1%ROWTYPE; verify_receipt jsonb;
BEGIN
 IF session_user<>'transcript_core_private_callback_runtime_v1' THEN
  RAISE EXCEPTION 'dedicated private callback runtime required' USING ERRCODE='42501'; END IF;
 IF p_ledger IS NULL OR p_production IS NULL OR p_revision IS NULL
  OR p_work IS NULL OR p_expression IS NULL OR p_manifestation IS NULL
  OR p_request_id IS NULL OR p_object IS NULL
  OR p_source_revision_sha256 !~ '^[0-9a-f]{64}$'
  OR p_unit_snapshot_sha256 !~ '^[0-9a-f]{64}$'
  OR p_pdf_sha256 !~ '^[0-9a-f]{64}$'
  OR p_readback_sha256 IS DISTINCT FROM p_pdf_sha256
 THEN RAISE EXCEPTION 'exact written Edition export admission required' USING ERRCODE='22023'; END IF;

 SELECT * INTO binding FROM titus.radio_transcript_source_bindings_v1 b
 WHERE b.ledger_id=p_ledger AND b.production_id=p_production
  AND b.manuscript_revision_id=p_revision AND b.work_id=p_work
  AND b.expression_id=p_expression AND b.manifestation_id=p_manifestation
 FOR SHARE;
 IF binding.binding_id IS NULL THEN
  RAISE EXCEPTION 'current institutional WEM source binding required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM wnph.historical_works w
 JOIN wnph.expressions e ON e.id=p_expression AND e.work_id=w.id
 JOIN wnph.expression_manifestations em ON em.expression_id=e.id AND em.manifestation_id=p_manifestation
 JOIN wnph.manifestations m ON m.id=p_manifestation AND m.status='established'
 WHERE w.id=p_work FOR SHARE OF w,e,em,m;
 IF NOT FOUND THEN RAISE EXCEPTION 'exact canonical WEM correspondence required' USING ERRCODE='42501'; END IF;

 native_receipt:=transcript_core_callback_v1.private_complete_verified_written_export_v1(
  p_production,p_revision,p_object,p_object_version,p_source_revision_sha256,
  p_unit_snapshot_sha256,p_pdf_sha256,p_pdf_byte_size,p_readback_sha256,
  p_export_receipt,p_request_id);
 package_id:=(native_receipt->>'packageId')::uuid;
 asset_id:=(native_receipt->>'assetId')::uuid;
 IF package_id IS NULL OR asset_id IS NULL THEN
  RAISE EXCEPTION 'native Transcript Core written package missing' USING ERRCODE='23514'; END IF;
 SELECT * INTO STRICT package FROM transcript_core.written_delivery_packages_v1 p
 WHERE p.package_id=package_id AND p.production_id=p_production
  AND p.manuscript_revision_id=p_revision AND p.asset_id=asset_id
  AND p.source_revision_sha256=p_source_revision_sha256
  AND p.unit_snapshot_sha256=p_unit_snapshot_sha256
  AND p.artifact_sha256=p_pdf_sha256 AND p.readback_sha256=p_pdf_sha256
  AND p.export_receipt_sha256=native_receipt->>'exportReceiptSha256'
 FOR SHARE;
 PERFORM 1 FROM transcript_core.written_delivery_package_artifacts_v1 a
 JOIN transcript_core.assets x ON x.id=a.asset_id
 WHERE a.package_id=package_id AND a.asset_id=asset_id
  AND a.artifact_role='written_pdf' AND a.artifact_sha256=p_pdf_sha256
  AND a.readback_sha256=p_pdf_sha256 AND a.byte_size=p_pdf_byte_size
  AND x.workspace_id=package.workspace_id AND x.provenance_class='written_export'
  AND x.storage_bucket='transcript-core-generated-renders'
  AND x.content_hash=p_pdf_sha256 AND x.mime_type='application/pdf'
  AND x.byte_size=p_pdf_byte_size
 FOR SHARE OF a,x;
 IF NOT FOUND THEN RAISE EXCEPTION 'native written PDF asset correspondence required' USING ERRCODE='23514'; END IF;

 receipt_sha:=encode(sha256(convert_to(native_receipt::text,'UTF8')),'hex');
 verify_receipt:=jsonb_build_object('contractVersion','titus_radio_written_artifact_verified_v1',
  'sourceBindingId',binding.binding_id,'writtenPackageId',package_id,'assetId',asset_id,
  'workId',p_work,'expressionId',p_expression,'manifestationId',p_manifestation,
  'sourceRevisionSha256',p_source_revision_sha256,'unitSnapshotSha256',p_unit_snapshot_sha256,
  'artifactSha256',p_pdf_sha256,'byteSize',p_pdf_byte_size,'readbackSha256',p_readback_sha256,
  'exportReceiptSha256',package.export_receipt_sha256,'nativeReceiptSha256',receipt_sha,
  'publication_approved',false);
 SELECT * INTO admission FROM titus.radio_verified_artifact_admissions_v1 a
 WHERE a.admission_key='radio-written-request:'||p_request_id::text;
 IF admission.admission_id IS NOT NULL THEN
  IF admission.work_id IS DISTINCT FROM p_work
   OR admission.expression_id IS DISTINCT FROM p_expression
   OR admission.manifestation_id IS DISTINCT FROM p_manifestation
   OR admission.written_delivery_package_id IS DISTINCT FROM package_id
   OR admission.asset_id IS DISTINCT FROM asset_id
   OR admission.artifact_sha256 IS DISTINCT FROM p_pdf_sha256
   OR admission.source_revision_sha256 IS DISTINCT FROM p_source_revision_sha256
   OR admission.export_receipt_sha256 IS DISTINCT FROM package.export_receipt_sha256
   OR admission.readback_sha256 IS DISTINCT FROM p_readback_sha256
   OR admission.verification_receipt_sha256 IS DISTINCT FROM encode(sha256(convert_to(verify_receipt::text,'UTF8')),'hex')
  THEN RAISE EXCEPTION 'conflicting written artifact replay' USING ERRCODE='23505'; END IF;
  RETURN jsonb_build_object('contractVersion','titus_radio_verified_artifact_admission_v1',
   'admissionId',admission.admission_id,'alreadyExists',true,'publication_approved',false);
 END IF;
 INSERT INTO titus.radio_verified_artifact_admissions_v1(
  admission_key,work_id,expression_id,manifestation_id,delivery_package_id,
  written_delivery_package_id,asset_id,artifact_role,artifact_sha256,byte_size,
  source_master_sha256,source_revision_sha256,export_receipt_sha256,readback_sha256,
  verification_receipt_sha256,verified_at,source_job_id,source_job_attempt,
  source_worker_id,source_assignment_revision,completion_receipt_sha256)
 VALUES('radio-written-request:'||p_request_id::text,p_work,p_expression,p_manifestation,
  NULL,package_id,asset_id,'written_pdf',p_pdf_sha256,p_pdf_byte_size,NULL,
  p_source_revision_sha256,package.export_receipt_sha256,p_readback_sha256,
  encode(sha256(convert_to(verify_receipt::text,'UTF8')),'hex'),clock_timestamp(),
  NULL,NULL,NULL,NULL,NULL)
 RETURNING * INTO admission;
 RETURN jsonb_build_object('contractVersion','titus_radio_verified_artifact_admission_v1',
  'admissionId',admission.admission_id,'alreadyExists',false,'publication_approved',false);
END
$radio_written_callback$;
REVOKE ALL ON FUNCTION transcript_core_callback_v1.private_admit_radio_written_pdf_v1(
 uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1;
GRANT EXECUTE ON FUNCTION transcript_core_callback_v1.private_admit_radio_written_pdf_v1(
 uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb)
 TO transcript_core_private_callback_executor_v1;

 THEN RETURN false; END IF;
 uid:=auth.uid(); claims:=auth.jwt();
 IF uid IS NULL OR claims->>'role' IS DISTINCT FROM 'authenticated'
  OR coalesce(claims->>'is_anonymous','true')<>'false'
  OR coalesce(claims->>'session_id','') !~ '^[a-f0-9-]{36} (
 package_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 operation_request_id uuid NOT NULL,
 workspace_id uuid NOT NULL REFERENCES transcript_core.workspaces(id) ON DELETE RESTRICT,
 production_id uuid NOT NULL REFERENCES transcript_core.productions(id) ON DELETE RESTRICT,
 manuscript_revision_id uuid NOT NULL REFERENCES transcript_core.manuscript_revisions(id) ON DELETE RESTRICT,
 source_revision_sha256 text NOT NULL CHECK(source_revision_sha256~'^[0-9a-f]{64}$'),
 unit_snapshot_sha256 text NOT NULL CHECK(unit_snapshot_sha256~'^[0-9a-f]{64}$'),
 asset_id uuid NOT NULL REFERENCES transcript_core.assets(id) ON DELETE RESTRICT,
 artifact_sha256 text NOT NULL CHECK(artifact_sha256~'^[0-9a-f]{64}$'),
 byte_size bigint NOT NULL CHECK(byte_size BETWEEN 1 AND 536870912),
 object_id uuid NOT NULL,
 object_version text NOT NULL CHECK(length(object_version) BETWEEN 1 AND 200),
 export_receipt jsonb NOT NULL CHECK(jsonb_typeof(export_receipt)='object'),
 export_receipt_sha256 text NOT NULL CHECK(export_receipt_sha256~'^[0-9a-f]{64}$'),
 readback_sha256 text NOT NULL CHECK(readback_sha256~'^[0-9a-f]{64}$'),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 CHECK(artifact_sha256=readback_sha256),
 UNIQUE(production_id,manuscript_revision_id,artifact_sha256),
 UNIQUE(production_id,manuscript_revision_id,operation_request_id)
);
CREATE TABLE transcript_core.written_delivery_package_artifacts_v1 (
 package_id uuid NOT NULL REFERENCES transcript_core.written_delivery_packages_v1(package_id) ON DELETE RESTRICT,
 asset_id uuid NOT NULL REFERENCES transcript_core.assets(id) ON DELETE RESTRICT,
 artifact_role text NOT NULL CHECK(artifact_role='written_pdf'),
 artifact_sha256 text NOT NULL CHECK(artifact_sha256~'^[0-9a-f]{64}$'),
 byte_size bigint NOT NULL CHECK(byte_size BETWEEN 1 AND 536870912),
 export_receipt_sha256 text NOT NULL CHECK(export_receipt_sha256~'^[0-9a-f]{64}$'),
 readback_sha256 text NOT NULL CHECK(readback_sha256~'^[0-9a-f]{64}$'),
 PRIMARY KEY(package_id,artifact_role),
 UNIQUE(asset_id),
 CHECK(artifact_sha256=readback_sha256)
);
ALTER TABLE transcript_core.written_delivery_packages_v1 ENABLE ROW LEVEL SECURITY;
ALTER TABLE transcript_core.written_delivery_package_artifacts_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON transcript_core.written_delivery_packages_v1,
 transcript_core.written_delivery_package_artifacts_v1 FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION transcript_core.reject_written_delivery_mutation_v1()
RETURNS trigger LANGUAGE plpgsql SET search_path TO pg_catalog AS $written_immutable$
BEGIN
 RAISE EXCEPTION 'native written export receipts are immutable' USING ERRCODE='55000';
END
$written_immutable$;
CREATE TRIGGER written_delivery_package_immutable_v1
 BEFORE UPDATE OR DELETE ON transcript_core.written_delivery_packages_v1
 FOR EACH ROW EXECUTE FUNCTION transcript_core.reject_written_delivery_mutation_v1();
CREATE TRIGGER written_delivery_artifact_immutable_v1
 BEFORE UPDATE OR DELETE ON transcript_core.written_delivery_package_artifacts_v1
 FOR EACH ROW EXECUTE FUNCTION transcript_core.reject_written_delivery_mutation_v1();
REVOKE ALL ON FUNCTION transcript_core.reject_written_delivery_mutation_v1()
 FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION transcript_core.complete_verified_written_export_v1(
 p_production uuid,p_revision uuid,p_object uuid,p_object_version text,
 p_source_revision_sha256 text,p_unit_snapshot_sha256 text,
 p_pdf_sha256 text,p_pdf_byte_size bigint,p_readback_sha256 text,
 p_export_receipt jsonb,p_request_id uuid
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER
SET search_path TO pg_catalog AS $written_complete$
DECLARE uid uuid; claims jsonb; sid uuid; exp_epoch bigint; workspace uuid;
 source_asset transcript_core.assets%ROWTYPE; revision transcript_core.manuscript_revisions%ROWTYPE;
 obj storage.objects%ROWTYPE; asset_id uuid; units_sha text; receipt_sha text; v_package_id uuid;
 prior transcript_core.written_delivery_packages_v1%ROWTYPE; package_id uuid;
BEGIN
 IF p_production IS NULL OR p_revision IS NULL OR p_object IS NULL
  OR p_request_id IS NULL OR p_source_revision_sha256 !~ '^[0-9a-f]{64}$'
  OR p_unit_snapshot_sha256 !~ '^[0-9a-f]{64}$'
  OR p_pdf_sha256 !~ '^[0-9a-f]{64}$' OR p_readback_sha256 IS DISTINCT FROM p_pdf_sha256
  OR p_pdf_byte_size IS NULL OR p_pdf_byte_size NOT BETWEEN 1 AND 536870912
  OR jsonb_typeof(p_export_receipt) IS DISTINCT FROM 'object'
  OR p_export_receipt->'publication_approved' IS DISTINCT FROM 'false'::jsonb
 THEN RAISE EXCEPTION 'exact private written export evidence required' USING ERRCODE='22023'; END IF;

 uid:=auth.uid(); claims:=auth.jwt();
 IF uid IS NULL OR claims->>'role' IS DISTINCT FROM 'authenticated'
  OR coalesce(claims->>'is_anonymous','true')<>'false'
  OR coalesce(claims->>'session_id','') !~ '^[a-f0-9-]{36}$'
  OR coalesce(claims->>'exp','') !~ '^[0-9]{1,12}$'
 THEN RAISE EXCEPTION 'current signed manuscript session required' USING ERRCODE='42501'; END IF;
 sid:=(claims->>'session_id')::uuid; exp_epoch:=(claims->>'exp')::bigint;
 IF exp_epoch<=extract(epoch FROM clock_timestamp()) THEN
  RAISE EXCEPTION 'current signed manuscript session required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM auth.users u JOIN auth.sessions s ON s.user_id=u.id
 WHERE u.id=uid AND s.id=sid AND u.deleted_at IS NULL
  AND u.email_confirmed_at IS NOT NULL
  AND (u.banned_until IS NULL OR u.banned_until<=clock_timestamp())
  AND (s.not_after IS NULL OR s.not_after>clock_timestamp()) FOR SHARE OF u,s;
 IF NOT FOUND THEN RAISE EXCEPTION 'current signed manuscript session required' USING ERRCODE='42501'; END IF;

 SELECT p.workspace_id INTO workspace FROM transcript_core.productions p
 WHERE p.id=p_production AND p.status<>'archived' FOR UPDATE;
 IF workspace IS NULL THEN RAISE EXCEPTION 'current manuscript production required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM transcript_core.workspace_memberships m
 WHERE m.workspace_id=workspace AND m.user_id=uid AND m.role IN ('owner','editor') FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'current manuscript editor required' USING ERRCODE='42501'; END IF;
 SELECT mr.* INTO revision FROM transcript_core.manuscript_revisions mr
 JOIN transcript_core.production_sources ps ON ps.production_id=p_production
  AND ps.manuscript_revision_id=mr.id AND ps.script_revision_id IS NULL
 JOIN transcript_core.manuscript_documents md ON md.id=mr.manuscript_document_id
 WHERE mr.id=p_revision AND md.workspace_id=workspace
  AND mr.content_hash=p_source_revision_sha256 FOR SHARE OF mr,ps,md;
 IF revision.id IS NULL THEN RAISE EXCEPTION 'selected native manuscript revision changed' USING ERRCODE='23514'; END IF;
 SELECT a.* INTO source_asset FROM transcript_core.assets a
 WHERE a.id=revision.source_asset_id AND a.workspace_id=workspace
  AND a.provenance_class='manuscript_source'
  AND a.storage_bucket='transcript-core-script-sources' FOR SHARE;
 IF source_asset.id IS NULL THEN RAISE EXCEPTION 'native manuscript source asset unavailable' USING ERRCODE='23514'; END IF;

 SELECT encode(sha256(convert_to(coalesce(jsonb_agg(jsonb_build_object(
   'sequence',n.sequence,'kind',n.unit_kind,'chapterKey',n.chapter_key,
   'chapterTitle',n.chapter_title,'povKey',n.pov_key,'povDisplayName',n.pov_display_name,
   'text',n.text,'sourceAnchor',n.source_anchor) ORDER BY n.sequence)::text,'[]'),'UTF8')),'hex')
 INTO units_sha FROM transcript_core.narration_units n
 WHERE n.manuscript_revision_id=p_revision;
 IF units_sha IS DISTINCT FROM p_unit_snapshot_sha256 THEN
  RAISE EXCEPTION 'native written export does not match ordered manuscript units' USING ERRCODE='23514'; END IF;
 obj:=transcript_core.require_verified_written_object_v1(workspace,p_object,p_object_version,p_pdf_byte_size);
 receipt_sha:=encode(sha256(convert_to(p_export_receipt::text,'UTF8')),'hex');
 IF p_export_receipt->>'productionId' IS DISTINCT FROM p_production::text
  OR p_export_receipt->>'manuscriptRevisionId' IS DISTINCT FROM p_revision::text
  OR p_export_receipt->>'sourceRevisionSha256' IS DISTINCT FROM p_source_revision_sha256
  OR p_export_receipt->>'unitSnapshotSha256' IS DISTINCT FROM units_sha
  OR p_export_receipt->>'pdfSha256' IS DISTINCT FROM p_pdf_sha256
  OR p_export_receipt->>'byteSize' IS DISTINCT FROM p_pdf_byte_size::text
  OR p_export_receipt->>'objectId' IS DISTINCT FROM p_object::text
  OR p_export_receipt->>'objectVersion' IS DISTINCT FROM p_object_version
 THEN RAISE EXCEPTION 'written export receipt identity mismatch' USING ERRCODE='23514'; END IF;
 SELECT * INTO prior FROM transcript_core.written_delivery_packages_v1
 WHERE production_id=p_production AND manuscript_revision_id=p_revision
  AND operation_request_id=p_request_id;
 IF prior.package_id IS NOT NULL THEN
  IF prior.artifact_sha256 IS DISTINCT FROM p_pdf_sha256
   OR prior.source_revision_sha256 IS DISTINCT FROM p_source_revision_sha256
   OR prior.unit_snapshot_sha256 IS DISTINCT FROM units_sha
   OR prior.asset_id IS DISTINCT FROM (
    SELECT a.id FROM transcript_core.assets a
    WHERE a.workspace_id=workspace AND a.storage_bucket=obj.bucket_id AND a.storage_path=obj.name)
   OR prior.export_receipt_sha256 IS DISTINCT FROM receipt_sha
   OR prior.object_id IS DISTINCT FROM p_object OR prior.object_version IS DISTINCT FROM p_object_version
  THEN RAISE EXCEPTION 'conflicting written export replay' USING ERRCODE='23505'; END IF;
  RETURN jsonb_build_object('contractVersion','transcript_core_written_delivery_v1',
   'packageId',prior.package_id,'assetId',prior.asset_id,'alreadyExists',true);
 END IF;

 INSERT INTO transcript_core.assets(workspace_id,provenance_class,storage_bucket,storage_path,
  content_hash,mime_type,byte_size)
 VALUES(workspace,'written_export',obj.bucket_id,obj.name,p_pdf_sha256,'application/pdf',p_pdf_byte_size)
 ON CONFLICT(workspace_id,storage_bucket,storage_path) DO NOTHING;
 SELECT a.id INTO asset_id FROM transcript_core.assets a
 WHERE a.workspace_id=workspace AND a.storage_bucket=obj.bucket_id AND a.storage_path=obj.name
  AND a.provenance_class='written_export' AND a.content_hash=p_pdf_sha256
  AND a.mime_type='application/pdf' AND a.byte_size=p_pdf_byte_size FOR SHARE;
 IF asset_id IS NULL THEN RAISE EXCEPTION 'existing Storage asset conflicts with written PDF' USING ERRCODE='23505'; END IF;
 INSERT INTO transcript_core.written_delivery_packages_v1(
  operation_request_id,workspace_id,production_id,manuscript_revision_id,source_revision_sha256,
  unit_snapshot_sha256,asset_id,artifact_sha256,byte_size,object_id,object_version,
  export_receipt,export_receipt_sha256,readback_sha256)
 VALUES(p_request_id,workspace,p_production,p_revision,p_source_revision_sha256,units_sha,
  asset_id,p_pdf_sha256,p_pdf_byte_size,p_object,p_object_version,p_export_receipt,
  receipt_sha,p_readback_sha256)
 RETURNING package_id INTO v_package_id;
 INSERT INTO transcript_core.written_delivery_package_artifacts_v1(
  package_id,asset_id,artifact_role,artifact_sha256,byte_size,export_receipt_sha256,readback_sha256)
 VALUES(v_package_id,asset_id,'written_pdf',p_pdf_sha256,p_pdf_byte_size,receipt_sha,p_readback_sha256);
 RETURN jsonb_build_object('contractVersion','transcript_core_written_delivery_v1',
  'packageId',v_package_id,'assetId',asset_id,'exportReceiptSha256',receipt_sha,'alreadyExists',false);
END
$written_complete$;

CREATE FUNCTION transcript_core_callback_v1.private_complete_verified_written_export_v1(
 p_production uuid,p_revision uuid,p_object uuid,p_object_version text,
 p_source_revision_sha256 text,p_unit_snapshot_sha256 text,
 p_pdf_sha256 text,p_pdf_byte_size bigint,p_readback_sha256 text,
 p_export_receipt jsonb,p_request_id uuid
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path TO pg_catalog AS $private_written$
BEGIN
 IF session_user<>'transcript_core_private_callback_runtime_v1' THEN
  RAISE EXCEPTION 'dedicated private callback runtime required' USING ERRCODE='42501'; END IF;
 RETURN transcript_core.complete_verified_written_export_v1(
  p_production,p_revision,p_object,p_object_version,p_source_revision_sha256,
  p_unit_snapshot_sha256,p_pdf_sha256,p_pdf_byte_size,p_readback_sha256,
  p_export_receipt,p_request_id);
END
$private_written$;
REVOKE ALL ON FUNCTION transcript_core_callback_v1.private_complete_verified_written_export_v1(
 uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb,uuid)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1;
GRANT EXECUTE ON FUNCTION transcript_core_callback_v1.private_complete_verified_written_export_v1(
 uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb,uuid)
 TO transcript_core_private_callback_executor_v1;

-- One shared package-source view keeps downstream Radio consumers independent
-- of the audio package table for written PDF realizations.
CREATE VIEW titus.radio_verified_artifact_packages_v1 AS
 SELECT b.delivery_package_id AS package_id,b.asset_id,b.artifact_role,
  b.artifact_sha256,b.byte_size,b.source_master_sha256,b.export_receipt_sha256
 FROM transcript_core.delivery_package_artifacts b
 UNION ALL
 SELECT b.package_id,b.asset_id,b.artifact_role,b.artifact_sha256,b.byte_size,
  NULL::text AS source_master_sha256,b.export_receipt_sha256
 FROM transcript_core.written_delivery_package_artifacts_v1 b;
REVOKE ALL ON titus.radio_verified_artifact_packages_v1 FROM PUBLIC,anon,authenticated,service_role;

ALTER TABLE titus.radio_verified_artifact_admissions_v1
 ALTER COLUMN source_master_sha256 DROP NOT NULL,
 ADD COLUMN source_revision_sha256 text,
 ADD CONSTRAINT radio_written_revision_hash_shape_v1 CHECK (
  (artifact_role='listening_mp3' AND source_master_sha256 IS NOT NULL AND source_revision_sha256 IS NULL)
  OR (artifact_role='written_pdf' AND source_master_sha256 IS NULL
      AND source_revision_sha256~'^[0-9a-f]{64}$')
 ),
 ADD CONSTRAINT radio_written_package_fk_v1 FOREIGN KEY(written_delivery_package_id)
  REFERENCES transcript_core.written_delivery_packages_v1(package_id) ON DELETE RESTRICT;


-- Radio consumes the native PDF package only after the trusted callback
-- confirms its independent institutional Work/Expression/Manifestation map.
CREATE FUNCTION transcript_core_callback_v1.private_admit_radio_written_pdf_v1(
 p_ledger uuid,p_production uuid,p_revision uuid,
 p_work uuid,p_expression uuid,p_manifestation uuid,p_request_id uuid,
 p_object uuid,p_object_version text,p_source_revision_sha256 text,
 p_unit_snapshot_sha256 text,p_pdf_sha256 text,p_pdf_byte_size bigint,
 p_readback_sha256 text,p_export_receipt jsonb
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path TO pg_catalog AS $radio_written_callback$
DECLARE binding titus.radio_transcript_source_bindings_v1%ROWTYPE;
 native_receipt jsonb; package_id uuid; asset_id uuid; receipt_sha text;
 package transcript_core.written_delivery_packages_v1%ROWTYPE;
 admission titus.radio_verified_artifact_admissions_v1%ROWTYPE; verify_receipt jsonb;
BEGIN
 IF session_user<>'transcript_core_private_callback_runtime_v1' THEN
  RAISE EXCEPTION 'dedicated private callback runtime required' USING ERRCODE='42501'; END IF;
 IF p_ledger IS NULL OR p_production IS NULL OR p_revision IS NULL
  OR p_work IS NULL OR p_expression IS NULL OR p_manifestation IS NULL
  OR p_request_id IS NULL OR p_object IS NULL
  OR p_source_revision_sha256 !~ '^[0-9a-f]{64}$'
  OR p_unit_snapshot_sha256 !~ '^[0-9a-f]{64}$'
  OR p_pdf_sha256 !~ '^[0-9a-f]{64}$'
  OR p_readback_sha256 IS DISTINCT FROM p_pdf_sha256
 THEN RAISE EXCEPTION 'exact written Edition export admission required' USING ERRCODE='22023'; END IF;

 SELECT * INTO binding FROM titus.radio_transcript_source_bindings_v1 b
 WHERE b.ledger_id=p_ledger AND b.production_id=p_production
  AND b.manuscript_revision_id=p_revision AND b.work_id=p_work
  AND b.expression_id=p_expression AND b.manifestation_id=p_manifestation
 FOR SHARE;
 IF binding.binding_id IS NULL THEN
  RAISE EXCEPTION 'current institutional WEM source binding required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM wnph.historical_works w
 JOIN wnph.expressions e ON e.id=p_expression AND e.work_id=w.id
 JOIN wnph.expression_manifestations em ON em.expression_id=e.id AND em.manifestation_id=p_manifestation
 JOIN wnph.manifestations m ON m.id=p_manifestation AND m.status='established'
 WHERE w.id=p_work FOR SHARE OF w,e,em,m;
 IF NOT FOUND THEN RAISE EXCEPTION 'exact canonical WEM correspondence required' USING ERRCODE='42501'; END IF;

 native_receipt:=transcript_core_callback_v1.private_complete_verified_written_export_v1(
  p_production,p_revision,p_object,p_object_version,p_source_revision_sha256,
  p_unit_snapshot_sha256,p_pdf_sha256,p_pdf_byte_size,p_readback_sha256,
  p_export_receipt,p_request_id);
 package_id:=(native_receipt->>'packageId')::uuid;
 asset_id:=(native_receipt->>'assetId')::uuid;
 IF package_id IS NULL OR asset_id IS NULL THEN
  RAISE EXCEPTION 'native Transcript Core written package missing' USING ERRCODE='23514'; END IF;
 SELECT * INTO STRICT package FROM transcript_core.written_delivery_packages_v1 p
 WHERE p.package_id=package_id AND p.production_id=p_production
  AND p.manuscript_revision_id=p_revision AND p.asset_id=asset_id
  AND p.source_revision_sha256=p_source_revision_sha256
  AND p.unit_snapshot_sha256=p_unit_snapshot_sha256
  AND p.artifact_sha256=p_pdf_sha256 AND p.readback_sha256=p_pdf_sha256
  AND p.export_receipt_sha256=native_receipt->>'exportReceiptSha256'
 FOR SHARE;
 PERFORM 1 FROM transcript_core.written_delivery_package_artifacts_v1 a
 JOIN transcript_core.assets x ON x.id=a.asset_id
 WHERE a.package_id=package_id AND a.asset_id=asset_id
  AND a.artifact_role='written_pdf' AND a.artifact_sha256=p_pdf_sha256
  AND a.readback_sha256=p_pdf_sha256 AND a.byte_size=p_pdf_byte_size
  AND x.workspace_id=package.workspace_id AND x.provenance_class='written_export'
  AND x.storage_bucket='transcript-core-generated-renders'
  AND x.content_hash=p_pdf_sha256 AND x.mime_type='application/pdf'
  AND x.byte_size=p_pdf_byte_size
 FOR SHARE OF a,x;
 IF NOT FOUND THEN RAISE EXCEPTION 'native written PDF asset correspondence required' USING ERRCODE='23514'; END IF;

 receipt_sha:=encode(sha256(convert_to(native_receipt::text,'UTF8')),'hex');
 verify_receipt:=jsonb_build_object('contractVersion','titus_radio_written_artifact_verified_v1',
  'sourceBindingId',binding.binding_id,'writtenPackageId',package_id,'assetId',asset_id,
  'workId',p_work,'expressionId',p_expression,'manifestationId',p_manifestation,
  'sourceRevisionSha256',p_source_revision_sha256,'unitSnapshotSha256',p_unit_snapshot_sha256,
  'artifactSha256',p_pdf_sha256,'byteSize',p_pdf_byte_size,'readbackSha256',p_readback_sha256,
  'exportReceiptSha256',package.export_receipt_sha256,'nativeReceiptSha256',receipt_sha,
  'publication_approved',false);
 SELECT * INTO admission FROM titus.radio_verified_artifact_admissions_v1 a
 WHERE a.admission_key='radio-written-request:'||p_request_id::text;
 IF admission.admission_id IS NOT NULL THEN
  IF admission.work_id IS DISTINCT FROM p_work
   OR admission.expression_id IS DISTINCT FROM p_expression
   OR admission.manifestation_id IS DISTINCT FROM p_manifestation
   OR admission.written_delivery_package_id IS DISTINCT FROM package_id
   OR admission.asset_id IS DISTINCT FROM asset_id
   OR admission.artifact_sha256 IS DISTINCT FROM p_pdf_sha256
   OR admission.source_revision_sha256 IS DISTINCT FROM p_source_revision_sha256
   OR admission.export_receipt_sha256 IS DISTINCT FROM package.export_receipt_sha256
   OR admission.readback_sha256 IS DISTINCT FROM p_readback_sha256
   OR admission.verification_receipt_sha256 IS DISTINCT FROM encode(sha256(convert_to(verify_receipt::text,'UTF8')),'hex')
  THEN RAISE EXCEPTION 'conflicting written artifact replay' USING ERRCODE='23505'; END IF;
  RETURN jsonb_build_object('contractVersion','titus_radio_verified_artifact_admission_v1',
   'admissionId',admission.admission_id,'alreadyExists',true,'publication_approved',false);
 END IF;
 INSERT INTO titus.radio_verified_artifact_admissions_v1(
  admission_key,work_id,expression_id,manifestation_id,delivery_package_id,
  written_delivery_package_id,asset_id,artifact_role,artifact_sha256,byte_size,
  source_master_sha256,source_revision_sha256,export_receipt_sha256,readback_sha256,
  verification_receipt_sha256,verified_at,source_job_id,source_job_attempt,
  source_worker_id,source_assignment_revision,completion_receipt_sha256)
 VALUES('radio-written-request:'||p_request_id::text,p_work,p_expression,p_manifestation,
  NULL,package_id,asset_id,'written_pdf',p_pdf_sha256,p_pdf_byte_size,NULL,
  p_source_revision_sha256,package.export_receipt_sha256,p_readback_sha256,
  encode(sha256(convert_to(verify_receipt::text,'UTF8')),'hex'),clock_timestamp(),
  NULL,NULL,NULL,NULL,NULL)
 RETURNING * INTO admission;
 RETURN jsonb_build_object('contractVersion','titus_radio_verified_artifact_admission_v1',
  'admissionId',admission.admission_id,'alreadyExists',false,'publication_approved',false);
END
$radio_written_callback$;
REVOKE ALL ON FUNCTION transcript_core_callback_v1.private_admit_radio_written_pdf_v1(
 uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1;
GRANT EXECUTE ON FUNCTION transcript_core_callback_v1.private_admit_radio_written_pdf_v1(
 uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb)
 TO transcript_core_private_callback_executor_v1;

  OR coalesce(claims->>'exp','') !~ '^[0-9]{1,12} (
 package_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 operation_request_id uuid NOT NULL,
 workspace_id uuid NOT NULL REFERENCES transcript_core.workspaces(id) ON DELETE RESTRICT,
 production_id uuid NOT NULL REFERENCES transcript_core.productions(id) ON DELETE RESTRICT,
 manuscript_revision_id uuid NOT NULL REFERENCES transcript_core.manuscript_revisions(id) ON DELETE RESTRICT,
 source_revision_sha256 text NOT NULL CHECK(source_revision_sha256~'^[0-9a-f]{64}$'),
 unit_snapshot_sha256 text NOT NULL CHECK(unit_snapshot_sha256~'^[0-9a-f]{64}$'),
 asset_id uuid NOT NULL REFERENCES transcript_core.assets(id) ON DELETE RESTRICT,
 artifact_sha256 text NOT NULL CHECK(artifact_sha256~'^[0-9a-f]{64}$'),
 byte_size bigint NOT NULL CHECK(byte_size BETWEEN 1 AND 536870912),
 object_id uuid NOT NULL,
 object_version text NOT NULL CHECK(length(object_version) BETWEEN 1 AND 200),
 export_receipt jsonb NOT NULL CHECK(jsonb_typeof(export_receipt)='object'),
 export_receipt_sha256 text NOT NULL CHECK(export_receipt_sha256~'^[0-9a-f]{64}$'),
 readback_sha256 text NOT NULL CHECK(readback_sha256~'^[0-9a-f]{64}$'),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 CHECK(artifact_sha256=readback_sha256),
 UNIQUE(production_id,manuscript_revision_id,artifact_sha256),
 UNIQUE(production_id,manuscript_revision_id,operation_request_id)
);
CREATE TABLE transcript_core.written_delivery_package_artifacts_v1 (
 package_id uuid NOT NULL REFERENCES transcript_core.written_delivery_packages_v1(package_id) ON DELETE RESTRICT,
 asset_id uuid NOT NULL REFERENCES transcript_core.assets(id) ON DELETE RESTRICT,
 artifact_role text NOT NULL CHECK(artifact_role='written_pdf'),
 artifact_sha256 text NOT NULL CHECK(artifact_sha256~'^[0-9a-f]{64}$'),
 byte_size bigint NOT NULL CHECK(byte_size BETWEEN 1 AND 536870912),
 export_receipt_sha256 text NOT NULL CHECK(export_receipt_sha256~'^[0-9a-f]{64}$'),
 readback_sha256 text NOT NULL CHECK(readback_sha256~'^[0-9a-f]{64}$'),
 PRIMARY KEY(package_id,artifact_role),
 UNIQUE(asset_id),
 CHECK(artifact_sha256=readback_sha256)
);
ALTER TABLE transcript_core.written_delivery_packages_v1 ENABLE ROW LEVEL SECURITY;
ALTER TABLE transcript_core.written_delivery_package_artifacts_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON transcript_core.written_delivery_packages_v1,
 transcript_core.written_delivery_package_artifacts_v1 FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION transcript_core.reject_written_delivery_mutation_v1()
RETURNS trigger LANGUAGE plpgsql SET search_path TO pg_catalog AS $written_immutable$
BEGIN
 RAISE EXCEPTION 'native written export receipts are immutable' USING ERRCODE='55000';
END
$written_immutable$;
CREATE TRIGGER written_delivery_package_immutable_v1
 BEFORE UPDATE OR DELETE ON transcript_core.written_delivery_packages_v1
 FOR EACH ROW EXECUTE FUNCTION transcript_core.reject_written_delivery_mutation_v1();
CREATE TRIGGER written_delivery_artifact_immutable_v1
 BEFORE UPDATE OR DELETE ON transcript_core.written_delivery_package_artifacts_v1
 FOR EACH ROW EXECUTE FUNCTION transcript_core.reject_written_delivery_mutation_v1();
REVOKE ALL ON FUNCTION transcript_core.reject_written_delivery_mutation_v1()
 FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION transcript_core.complete_verified_written_export_v1(
 p_production uuid,p_revision uuid,p_object uuid,p_object_version text,
 p_source_revision_sha256 text,p_unit_snapshot_sha256 text,
 p_pdf_sha256 text,p_pdf_byte_size bigint,p_readback_sha256 text,
 p_export_receipt jsonb,p_request_id uuid
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER
SET search_path TO pg_catalog AS $written_complete$
DECLARE uid uuid; claims jsonb; sid uuid; exp_epoch bigint; workspace uuid;
 source_asset transcript_core.assets%ROWTYPE; revision transcript_core.manuscript_revisions%ROWTYPE;
 obj storage.objects%ROWTYPE; asset_id uuid; units_sha text; receipt_sha text; v_package_id uuid;
 prior transcript_core.written_delivery_packages_v1%ROWTYPE; package_id uuid;
BEGIN
 IF p_production IS NULL OR p_revision IS NULL OR p_object IS NULL
  OR p_request_id IS NULL OR p_source_revision_sha256 !~ '^[0-9a-f]{64}$'
  OR p_unit_snapshot_sha256 !~ '^[0-9a-f]{64}$'
  OR p_pdf_sha256 !~ '^[0-9a-f]{64}$' OR p_readback_sha256 IS DISTINCT FROM p_pdf_sha256
  OR p_pdf_byte_size IS NULL OR p_pdf_byte_size NOT BETWEEN 1 AND 536870912
  OR jsonb_typeof(p_export_receipt) IS DISTINCT FROM 'object'
  OR p_export_receipt->'publication_approved' IS DISTINCT FROM 'false'::jsonb
 THEN RAISE EXCEPTION 'exact private written export evidence required' USING ERRCODE='22023'; END IF;

 uid:=auth.uid(); claims:=auth.jwt();
 IF uid IS NULL OR claims->>'role' IS DISTINCT FROM 'authenticated'
  OR coalesce(claims->>'is_anonymous','true')<>'false'
  OR coalesce(claims->>'session_id','') !~ '^[a-f0-9-]{36}$'
  OR coalesce(claims->>'exp','') !~ '^[0-9]{1,12}$'
 THEN RAISE EXCEPTION 'current signed manuscript session required' USING ERRCODE='42501'; END IF;
 sid:=(claims->>'session_id')::uuid; exp_epoch:=(claims->>'exp')::bigint;
 IF exp_epoch<=extract(epoch FROM clock_timestamp()) THEN
  RAISE EXCEPTION 'current signed manuscript session required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM auth.users u JOIN auth.sessions s ON s.user_id=u.id
 WHERE u.id=uid AND s.id=sid AND u.deleted_at IS NULL
  AND u.email_confirmed_at IS NOT NULL
  AND (u.banned_until IS NULL OR u.banned_until<=clock_timestamp())
  AND (s.not_after IS NULL OR s.not_after>clock_timestamp()) FOR SHARE OF u,s;
 IF NOT FOUND THEN RAISE EXCEPTION 'current signed manuscript session required' USING ERRCODE='42501'; END IF;

 SELECT p.workspace_id INTO workspace FROM transcript_core.productions p
 WHERE p.id=p_production AND p.status<>'archived' FOR UPDATE;
 IF workspace IS NULL THEN RAISE EXCEPTION 'current manuscript production required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM transcript_core.workspace_memberships m
 WHERE m.workspace_id=workspace AND m.user_id=uid AND m.role IN ('owner','editor') FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'current manuscript editor required' USING ERRCODE='42501'; END IF;
 SELECT mr.* INTO revision FROM transcript_core.manuscript_revisions mr
 JOIN transcript_core.production_sources ps ON ps.production_id=p_production
  AND ps.manuscript_revision_id=mr.id AND ps.script_revision_id IS NULL
 JOIN transcript_core.manuscript_documents md ON md.id=mr.manuscript_document_id
 WHERE mr.id=p_revision AND md.workspace_id=workspace
  AND mr.content_hash=p_source_revision_sha256 FOR SHARE OF mr,ps,md;
 IF revision.id IS NULL THEN RAISE EXCEPTION 'selected native manuscript revision changed' USING ERRCODE='23514'; END IF;
 SELECT a.* INTO source_asset FROM transcript_core.assets a
 WHERE a.id=revision.source_asset_id AND a.workspace_id=workspace
  AND a.provenance_class='manuscript_source'
  AND a.storage_bucket='transcript-core-script-sources' FOR SHARE;
 IF source_asset.id IS NULL THEN RAISE EXCEPTION 'native manuscript source asset unavailable' USING ERRCODE='23514'; END IF;

 SELECT encode(sha256(convert_to(coalesce(jsonb_agg(jsonb_build_object(
   'sequence',n.sequence,'kind',n.unit_kind,'chapterKey',n.chapter_key,
   'chapterTitle',n.chapter_title,'povKey',n.pov_key,'povDisplayName',n.pov_display_name,
   'text',n.text,'sourceAnchor',n.source_anchor) ORDER BY n.sequence)::text,'[]'),'UTF8')),'hex')
 INTO units_sha FROM transcript_core.narration_units n
 WHERE n.manuscript_revision_id=p_revision;
 IF units_sha IS DISTINCT FROM p_unit_snapshot_sha256 THEN
  RAISE EXCEPTION 'native written export does not match ordered manuscript units' USING ERRCODE='23514'; END IF;
 obj:=transcript_core.require_verified_written_object_v1(workspace,p_object,p_object_version,p_pdf_byte_size);
 receipt_sha:=encode(sha256(convert_to(p_export_receipt::text,'UTF8')),'hex');
 IF p_export_receipt->>'productionId' IS DISTINCT FROM p_production::text
  OR p_export_receipt->>'manuscriptRevisionId' IS DISTINCT FROM p_revision::text
  OR p_export_receipt->>'sourceRevisionSha256' IS DISTINCT FROM p_source_revision_sha256
  OR p_export_receipt->>'unitSnapshotSha256' IS DISTINCT FROM units_sha
  OR p_export_receipt->>'pdfSha256' IS DISTINCT FROM p_pdf_sha256
  OR p_export_receipt->>'byteSize' IS DISTINCT FROM p_pdf_byte_size::text
  OR p_export_receipt->>'objectId' IS DISTINCT FROM p_object::text
  OR p_export_receipt->>'objectVersion' IS DISTINCT FROM p_object_version
 THEN RAISE EXCEPTION 'written export receipt identity mismatch' USING ERRCODE='23514'; END IF;
 SELECT * INTO prior FROM transcript_core.written_delivery_packages_v1
 WHERE production_id=p_production AND manuscript_revision_id=p_revision
  AND operation_request_id=p_request_id;
 IF prior.package_id IS NOT NULL THEN
  IF prior.artifact_sha256 IS DISTINCT FROM p_pdf_sha256
   OR prior.source_revision_sha256 IS DISTINCT FROM p_source_revision_sha256
   OR prior.unit_snapshot_sha256 IS DISTINCT FROM units_sha
   OR prior.asset_id IS DISTINCT FROM (
    SELECT a.id FROM transcript_core.assets a
    WHERE a.workspace_id=workspace AND a.storage_bucket=obj.bucket_id AND a.storage_path=obj.name)
   OR prior.export_receipt_sha256 IS DISTINCT FROM receipt_sha
   OR prior.object_id IS DISTINCT FROM p_object OR prior.object_version IS DISTINCT FROM p_object_version
  THEN RAISE EXCEPTION 'conflicting written export replay' USING ERRCODE='23505'; END IF;
  RETURN jsonb_build_object('contractVersion','transcript_core_written_delivery_v1',
   'packageId',prior.package_id,'assetId',prior.asset_id,'alreadyExists',true);
 END IF;

 INSERT INTO transcript_core.assets(workspace_id,provenance_class,storage_bucket,storage_path,
  content_hash,mime_type,byte_size)
 VALUES(workspace,'written_export',obj.bucket_id,obj.name,p_pdf_sha256,'application/pdf',p_pdf_byte_size)
 ON CONFLICT(workspace_id,storage_bucket,storage_path) DO NOTHING;
 SELECT a.id INTO asset_id FROM transcript_core.assets a
 WHERE a.workspace_id=workspace AND a.storage_bucket=obj.bucket_id AND a.storage_path=obj.name
  AND a.provenance_class='written_export' AND a.content_hash=p_pdf_sha256
  AND a.mime_type='application/pdf' AND a.byte_size=p_pdf_byte_size FOR SHARE;
 IF asset_id IS NULL THEN RAISE EXCEPTION 'existing Storage asset conflicts with written PDF' USING ERRCODE='23505'; END IF;
 INSERT INTO transcript_core.written_delivery_packages_v1(
  operation_request_id,workspace_id,production_id,manuscript_revision_id,source_revision_sha256,
  unit_snapshot_sha256,asset_id,artifact_sha256,byte_size,object_id,object_version,
  export_receipt,export_receipt_sha256,readback_sha256)
 VALUES(p_request_id,workspace,p_production,p_revision,p_source_revision_sha256,units_sha,
  asset_id,p_pdf_sha256,p_pdf_byte_size,p_object,p_object_version,p_export_receipt,
  receipt_sha,p_readback_sha256)
 RETURNING package_id INTO v_package_id;
 INSERT INTO transcript_core.written_delivery_package_artifacts_v1(
  package_id,asset_id,artifact_role,artifact_sha256,byte_size,export_receipt_sha256,readback_sha256)
 VALUES(v_package_id,asset_id,'written_pdf',p_pdf_sha256,p_pdf_byte_size,receipt_sha,p_readback_sha256);
 RETURN jsonb_build_object('contractVersion','transcript_core_written_delivery_v1',
  'packageId',v_package_id,'assetId',asset_id,'exportReceiptSha256',receipt_sha,'alreadyExists',false);
END
$written_complete$;

CREATE FUNCTION transcript_core_callback_v1.private_complete_verified_written_export_v1(
 p_production uuid,p_revision uuid,p_object uuid,p_object_version text,
 p_source_revision_sha256 text,p_unit_snapshot_sha256 text,
 p_pdf_sha256 text,p_pdf_byte_size bigint,p_readback_sha256 text,
 p_export_receipt jsonb,p_request_id uuid
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path TO pg_catalog AS $private_written$
BEGIN
 IF session_user<>'transcript_core_private_callback_runtime_v1' THEN
  RAISE EXCEPTION 'dedicated private callback runtime required' USING ERRCODE='42501'; END IF;
 RETURN transcript_core.complete_verified_written_export_v1(
  p_production,p_revision,p_object,p_object_version,p_source_revision_sha256,
  p_unit_snapshot_sha256,p_pdf_sha256,p_pdf_byte_size,p_readback_sha256,
  p_export_receipt,p_request_id);
END
$private_written$;
REVOKE ALL ON FUNCTION transcript_core_callback_v1.private_complete_verified_written_export_v1(
 uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb,uuid)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1;
GRANT EXECUTE ON FUNCTION transcript_core_callback_v1.private_complete_verified_written_export_v1(
 uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb,uuid)
 TO transcript_core_private_callback_executor_v1;

-- One shared package-source view keeps downstream Radio consumers independent
-- of the audio package table for written PDF realizations.
CREATE VIEW titus.radio_verified_artifact_packages_v1 AS
 SELECT b.delivery_package_id AS package_id,b.asset_id,b.artifact_role,
  b.artifact_sha256,b.byte_size,b.source_master_sha256,b.export_receipt_sha256
 FROM transcript_core.delivery_package_artifacts b
 UNION ALL
 SELECT b.package_id,b.asset_id,b.artifact_role,b.artifact_sha256,b.byte_size,
  NULL::text AS source_master_sha256,b.export_receipt_sha256
 FROM transcript_core.written_delivery_package_artifacts_v1 b;
REVOKE ALL ON titus.radio_verified_artifact_packages_v1 FROM PUBLIC,anon,authenticated,service_role;

ALTER TABLE titus.radio_verified_artifact_admissions_v1
 ALTER COLUMN source_master_sha256 DROP NOT NULL,
 ADD COLUMN source_revision_sha256 text,
 ADD CONSTRAINT radio_written_revision_hash_shape_v1 CHECK (
  (artifact_role='listening_mp3' AND source_master_sha256 IS NOT NULL AND source_revision_sha256 IS NULL)
  OR (artifact_role='written_pdf' AND source_master_sha256 IS NULL
      AND source_revision_sha256~'^[0-9a-f]{64}$')
 ),
 ADD CONSTRAINT radio_written_package_fk_v1 FOREIGN KEY(written_delivery_package_id)
  REFERENCES transcript_core.written_delivery_packages_v1(package_id) ON DELETE RESTRICT;


-- Radio consumes the native PDF package only after the trusted callback
-- confirms its independent institutional Work/Expression/Manifestation map.
CREATE FUNCTION transcript_core_callback_v1.private_admit_radio_written_pdf_v1(
 p_ledger uuid,p_production uuid,p_revision uuid,
 p_work uuid,p_expression uuid,p_manifestation uuid,p_request_id uuid,
 p_object uuid,p_object_version text,p_source_revision_sha256 text,
 p_unit_snapshot_sha256 text,p_pdf_sha256 text,p_pdf_byte_size bigint,
 p_readback_sha256 text,p_export_receipt jsonb
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path TO pg_catalog AS $radio_written_callback$
DECLARE binding titus.radio_transcript_source_bindings_v1%ROWTYPE;
 native_receipt jsonb; package_id uuid; asset_id uuid; receipt_sha text;
 package transcript_core.written_delivery_packages_v1%ROWTYPE;
 admission titus.radio_verified_artifact_admissions_v1%ROWTYPE; verify_receipt jsonb;
BEGIN
 IF session_user<>'transcript_core_private_callback_runtime_v1' THEN
  RAISE EXCEPTION 'dedicated private callback runtime required' USING ERRCODE='42501'; END IF;
 IF p_ledger IS NULL OR p_production IS NULL OR p_revision IS NULL
  OR p_work IS NULL OR p_expression IS NULL OR p_manifestation IS NULL
  OR p_request_id IS NULL OR p_object IS NULL
  OR p_source_revision_sha256 !~ '^[0-9a-f]{64}$'
  OR p_unit_snapshot_sha256 !~ '^[0-9a-f]{64}$'
  OR p_pdf_sha256 !~ '^[0-9a-f]{64}$'
  OR p_readback_sha256 IS DISTINCT FROM p_pdf_sha256
 THEN RAISE EXCEPTION 'exact written Edition export admission required' USING ERRCODE='22023'; END IF;

 SELECT * INTO binding FROM titus.radio_transcript_source_bindings_v1 b
 WHERE b.ledger_id=p_ledger AND b.production_id=p_production
  AND b.manuscript_revision_id=p_revision AND b.work_id=p_work
  AND b.expression_id=p_expression AND b.manifestation_id=p_manifestation
 FOR SHARE;
 IF binding.binding_id IS NULL THEN
  RAISE EXCEPTION 'current institutional WEM source binding required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM wnph.historical_works w
 JOIN wnph.expressions e ON e.id=p_expression AND e.work_id=w.id
 JOIN wnph.expression_manifestations em ON em.expression_id=e.id AND em.manifestation_id=p_manifestation
 JOIN wnph.manifestations m ON m.id=p_manifestation AND m.status='established'
 WHERE w.id=p_work FOR SHARE OF w,e,em,m;
 IF NOT FOUND THEN RAISE EXCEPTION 'exact canonical WEM correspondence required' USING ERRCODE='42501'; END IF;

 native_receipt:=transcript_core_callback_v1.private_complete_verified_written_export_v1(
  p_production,p_revision,p_object,p_object_version,p_source_revision_sha256,
  p_unit_snapshot_sha256,p_pdf_sha256,p_pdf_byte_size,p_readback_sha256,
  p_export_receipt,p_request_id);
 package_id:=(native_receipt->>'packageId')::uuid;
 asset_id:=(native_receipt->>'assetId')::uuid;
 IF package_id IS NULL OR asset_id IS NULL THEN
  RAISE EXCEPTION 'native Transcript Core written package missing' USING ERRCODE='23514'; END IF;
 SELECT * INTO STRICT package FROM transcript_core.written_delivery_packages_v1 p
 WHERE p.package_id=package_id AND p.production_id=p_production
  AND p.manuscript_revision_id=p_revision AND p.asset_id=asset_id
  AND p.source_revision_sha256=p_source_revision_sha256
  AND p.unit_snapshot_sha256=p_unit_snapshot_sha256
  AND p.artifact_sha256=p_pdf_sha256 AND p.readback_sha256=p_pdf_sha256
  AND p.export_receipt_sha256=native_receipt->>'exportReceiptSha256'
 FOR SHARE;
 PERFORM 1 FROM transcript_core.written_delivery_package_artifacts_v1 a
 JOIN transcript_core.assets x ON x.id=a.asset_id
 WHERE a.package_id=package_id AND a.asset_id=asset_id
  AND a.artifact_role='written_pdf' AND a.artifact_sha256=p_pdf_sha256
  AND a.readback_sha256=p_pdf_sha256 AND a.byte_size=p_pdf_byte_size
  AND x.workspace_id=package.workspace_id AND x.provenance_class='written_export'
  AND x.storage_bucket='transcript-core-generated-renders'
  AND x.content_hash=p_pdf_sha256 AND x.mime_type='application/pdf'
  AND x.byte_size=p_pdf_byte_size
 FOR SHARE OF a,x;
 IF NOT FOUND THEN RAISE EXCEPTION 'native written PDF asset correspondence required' USING ERRCODE='23514'; END IF;

 receipt_sha:=encode(sha256(convert_to(native_receipt::text,'UTF8')),'hex');
 verify_receipt:=jsonb_build_object('contractVersion','titus_radio_written_artifact_verified_v1',
  'sourceBindingId',binding.binding_id,'writtenPackageId',package_id,'assetId',asset_id,
  'workId',p_work,'expressionId',p_expression,'manifestationId',p_manifestation,
  'sourceRevisionSha256',p_source_revision_sha256,'unitSnapshotSha256',p_unit_snapshot_sha256,
  'artifactSha256',p_pdf_sha256,'byteSize',p_pdf_byte_size,'readbackSha256',p_readback_sha256,
  'exportReceiptSha256',package.export_receipt_sha256,'nativeReceiptSha256',receipt_sha,
  'publication_approved',false);
 SELECT * INTO admission FROM titus.radio_verified_artifact_admissions_v1 a
 WHERE a.admission_key='radio-written-request:'||p_request_id::text;
 IF admission.admission_id IS NOT NULL THEN
  IF admission.work_id IS DISTINCT FROM p_work
   OR admission.expression_id IS DISTINCT FROM p_expression
   OR admission.manifestation_id IS DISTINCT FROM p_manifestation
   OR admission.written_delivery_package_id IS DISTINCT FROM package_id
   OR admission.asset_id IS DISTINCT FROM asset_id
   OR admission.artifact_sha256 IS DISTINCT FROM p_pdf_sha256
   OR admission.source_revision_sha256 IS DISTINCT FROM p_source_revision_sha256
   OR admission.export_receipt_sha256 IS DISTINCT FROM package.export_receipt_sha256
   OR admission.readback_sha256 IS DISTINCT FROM p_readback_sha256
   OR admission.verification_receipt_sha256 IS DISTINCT FROM encode(sha256(convert_to(verify_receipt::text,'UTF8')),'hex')
  THEN RAISE EXCEPTION 'conflicting written artifact replay' USING ERRCODE='23505'; END IF;
  RETURN jsonb_build_object('contractVersion','titus_radio_verified_artifact_admission_v1',
   'admissionId',admission.admission_id,'alreadyExists',true,'publication_approved',false);
 END IF;
 INSERT INTO titus.radio_verified_artifact_admissions_v1(
  admission_key,work_id,expression_id,manifestation_id,delivery_package_id,
  written_delivery_package_id,asset_id,artifact_role,artifact_sha256,byte_size,
  source_master_sha256,source_revision_sha256,export_receipt_sha256,readback_sha256,
  verification_receipt_sha256,verified_at,source_job_id,source_job_attempt,
  source_worker_id,source_assignment_revision,completion_receipt_sha256)
 VALUES('radio-written-request:'||p_request_id::text,p_work,p_expression,p_manifestation,
  NULL,package_id,asset_id,'written_pdf',p_pdf_sha256,p_pdf_byte_size,NULL,
  p_source_revision_sha256,package.export_receipt_sha256,p_readback_sha256,
  encode(sha256(convert_to(verify_receipt::text,'UTF8')),'hex'),clock_timestamp(),
  NULL,NULL,NULL,NULL,NULL)
 RETURNING * INTO admission;
 RETURN jsonb_build_object('contractVersion','titus_radio_verified_artifact_admission_v1',
  'admissionId',admission.admission_id,'alreadyExists',false,'publication_approved',false);
END
$radio_written_callback$;
REVOKE ALL ON FUNCTION transcript_core_callback_v1.private_admit_radio_written_pdf_v1(
 uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1;
GRANT EXECUTE ON FUNCTION transcript_core_callback_v1.private_admit_radio_written_pdf_v1(
 uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb)
 TO transcript_core_private_callback_executor_v1;

  OR (claims->>'exp')::bigint<=extract(epoch FROM statement_timestamp()) THEN RETURN false; END IF;
 sid:=(claims->>'session_id')::uuid;
 w:=split_part(p_name,'/',1)::uuid; p:=split_part(p_name,'/',2)::uuid;
 RETURN EXISTS(
  SELECT 1 FROM auth.users u JOIN auth.sessions s ON s.user_id=u.id
  JOIN transcript_core.workspace_memberships wm ON wm.user_id=u.id
  JOIN transcript_core.productions pr ON pr.id=p AND pr.workspace_id=wm.workspace_id
  JOIN transcript_core.production_sources ps ON ps.production_id=pr.id
  JOIN transcript_core.manuscript_revisions mr ON mr.id=ps.manuscript_revision_id
  JOIN transcript_core.manuscript_documents md ON md.id=mr.manuscript_document_id
  JOIN transcript_core.assets source ON source.id=mr.source_asset_id
  JOIN storage.buckets b ON b.id=p_bucket AND b.public IS FALSE
  WHERE u.id=uid AND u.deleted_at IS NULL AND u.email_confirmed_at IS NOT NULL
   AND (u.banned_until IS NULL OR u.banned_until<=statement_timestamp())
   AND s.id=sid AND (s.not_after IS NULL OR s.not_after>statement_timestamp())
   AND wm.workspace_id=w AND wm.role IN ('owner','editor') AND pr.status<>'archived'
   AND ps.script_revision_id IS NULL AND md.workspace_id=w
   AND source.workspace_id=w AND source.provenance_class='manuscript_source'
   AND source.storage_bucket='transcript-core-script-sources'
 );
END
$written_upload$;
REVOKE ALL ON FUNCTION transcript_core.written_render_storage_authorized_self_v1(text,text)
 FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION transcript_core.written_render_storage_authorized_self_v1(text,text)
 TO authenticated;

CREATE POLICY transcript_core_written_render_insert_v1 ON storage.objects
 FOR INSERT TO authenticated WITH CHECK (
  transcript_core.written_render_storage_authorized_self_v1(bucket_id,name));
CREATE POLICY transcript_core_written_render_read_guard_v1 ON storage.objects
 AS RESTRICTIVE FOR SELECT TO authenticated USING (
  bucket_id IS DISTINCT FROM 'transcript-core-generated-renders'
  OR split_part(name,'/',3) IS DISTINCT FROM 'written'
  OR transcript_core.written_render_storage_authorized_self_v1(bucket_id,name));
CREATE POLICY transcript_core_written_render_update_guard_v1 ON storage.objects
 AS RESTRICTIVE FOR UPDATE TO authenticated USING (
  bucket_id IS DISTINCT FROM 'transcript-core-generated-renders'
  OR split_part(name,'/',3) IS DISTINCT FROM 'written')
 WITH CHECK (
  bucket_id IS DISTINCT FROM 'transcript-core-generated-renders'
  OR split_part(name,'/',3) IS DISTINCT FROM 'written');
CREATE POLICY transcript_core_written_render_delete_guard_v1 ON storage.objects
 AS RESTRICTIVE FOR DELETE TO authenticated USING (
  bucket_id IS DISTINCT FROM 'transcript-core-generated-renders'
  OR split_part(name,'/',3) IS DISTINCT FROM 'written');

CREATE TABLE transcript_core.written_delivery_packages_v1 (
 package_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 operation_request_id uuid NOT NULL,
 workspace_id uuid NOT NULL REFERENCES transcript_core.workspaces(id) ON DELETE RESTRICT,
 production_id uuid NOT NULL REFERENCES transcript_core.productions(id) ON DELETE RESTRICT,
 manuscript_revision_id uuid NOT NULL REFERENCES transcript_core.manuscript_revisions(id) ON DELETE RESTRICT,
 source_revision_sha256 text NOT NULL CHECK(source_revision_sha256~'^[0-9a-f]{64}$'),
 unit_snapshot_sha256 text NOT NULL CHECK(unit_snapshot_sha256~'^[0-9a-f]{64}$'),
 asset_id uuid NOT NULL REFERENCES transcript_core.assets(id) ON DELETE RESTRICT,
 artifact_sha256 text NOT NULL CHECK(artifact_sha256~'^[0-9a-f]{64}$'),
 byte_size bigint NOT NULL CHECK(byte_size BETWEEN 1 AND 536870912),
 object_id uuid NOT NULL,
 object_version text NOT NULL CHECK(length(object_version) BETWEEN 1 AND 200),
 export_receipt jsonb NOT NULL CHECK(jsonb_typeof(export_receipt)='object'),
 export_receipt_sha256 text NOT NULL CHECK(export_receipt_sha256~'^[0-9a-f]{64}$'),
 readback_sha256 text NOT NULL CHECK(readback_sha256~'^[0-9a-f]{64}$'),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 CHECK(artifact_sha256=readback_sha256),
 UNIQUE(production_id,manuscript_revision_id,artifact_sha256),
 UNIQUE(production_id,manuscript_revision_id,operation_request_id)
);
CREATE TABLE transcript_core.written_delivery_package_artifacts_v1 (
 package_id uuid NOT NULL REFERENCES transcript_core.written_delivery_packages_v1(package_id) ON DELETE RESTRICT,
 asset_id uuid NOT NULL REFERENCES transcript_core.assets(id) ON DELETE RESTRICT,
 artifact_role text NOT NULL CHECK(artifact_role='written_pdf'),
 artifact_sha256 text NOT NULL CHECK(artifact_sha256~'^[0-9a-f]{64}$'),
 byte_size bigint NOT NULL CHECK(byte_size BETWEEN 1 AND 536870912),
 export_receipt_sha256 text NOT NULL CHECK(export_receipt_sha256~'^[0-9a-f]{64}$'),
 readback_sha256 text NOT NULL CHECK(readback_sha256~'^[0-9a-f]{64}$'),
 PRIMARY KEY(package_id,artifact_role),
 UNIQUE(asset_id),
 CHECK(artifact_sha256=readback_sha256)
);
ALTER TABLE transcript_core.written_delivery_packages_v1 ENABLE ROW LEVEL SECURITY;
ALTER TABLE transcript_core.written_delivery_package_artifacts_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON transcript_core.written_delivery_packages_v1,
 transcript_core.written_delivery_package_artifacts_v1 FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION transcript_core.reject_written_delivery_mutation_v1()
RETURNS trigger LANGUAGE plpgsql SET search_path TO pg_catalog AS $written_immutable$
BEGIN
 RAISE EXCEPTION 'native written export receipts are immutable' USING ERRCODE='55000';
END
$written_immutable$;
CREATE TRIGGER written_delivery_package_immutable_v1
 BEFORE UPDATE OR DELETE ON transcript_core.written_delivery_packages_v1
 FOR EACH ROW EXECUTE FUNCTION transcript_core.reject_written_delivery_mutation_v1();
CREATE TRIGGER written_delivery_artifact_immutable_v1
 BEFORE UPDATE OR DELETE ON transcript_core.written_delivery_package_artifacts_v1
 FOR EACH ROW EXECUTE FUNCTION transcript_core.reject_written_delivery_mutation_v1();
REVOKE ALL ON FUNCTION transcript_core.reject_written_delivery_mutation_v1()
 FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION transcript_core.complete_verified_written_export_v1(
 p_production uuid,p_revision uuid,p_object uuid,p_object_version text,
 p_source_revision_sha256 text,p_unit_snapshot_sha256 text,
 p_pdf_sha256 text,p_pdf_byte_size bigint,p_readback_sha256 text,
 p_export_receipt jsonb,p_request_id uuid
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER
SET search_path TO pg_catalog AS $written_complete$
DECLARE uid uuid; claims jsonb; sid uuid; exp_epoch bigint; workspace uuid;
 source_asset transcript_core.assets%ROWTYPE; revision transcript_core.manuscript_revisions%ROWTYPE;
 obj storage.objects%ROWTYPE; asset_id uuid; units_sha text; receipt_sha text; v_package_id uuid;
 prior transcript_core.written_delivery_packages_v1%ROWTYPE; package_id uuid;
BEGIN
 IF p_production IS NULL OR p_revision IS NULL OR p_object IS NULL
  OR p_request_id IS NULL OR p_source_revision_sha256 !~ '^[0-9a-f]{64}$'
  OR p_unit_snapshot_sha256 !~ '^[0-9a-f]{64}$'
  OR p_pdf_sha256 !~ '^[0-9a-f]{64}$' OR p_readback_sha256 IS DISTINCT FROM p_pdf_sha256
  OR p_pdf_byte_size IS NULL OR p_pdf_byte_size NOT BETWEEN 1 AND 536870912
  OR jsonb_typeof(p_export_receipt) IS DISTINCT FROM 'object'
  OR p_export_receipt->'publication_approved' IS DISTINCT FROM 'false'::jsonb
 THEN RAISE EXCEPTION 'exact private written export evidence required' USING ERRCODE='22023'; END IF;

 uid:=auth.uid(); claims:=auth.jwt();
 IF uid IS NULL OR claims->>'role' IS DISTINCT FROM 'authenticated'
  OR coalesce(claims->>'is_anonymous','true')<>'false'
  OR coalesce(claims->>'session_id','') !~ '^[a-f0-9-]{36}$'
  OR coalesce(claims->>'exp','') !~ '^[0-9]{1,12}$'
 THEN RAISE EXCEPTION 'current signed manuscript session required' USING ERRCODE='42501'; END IF;
 sid:=(claims->>'session_id')::uuid; exp_epoch:=(claims->>'exp')::bigint;
 IF exp_epoch<=extract(epoch FROM clock_timestamp()) THEN
  RAISE EXCEPTION 'current signed manuscript session required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM auth.users u JOIN auth.sessions s ON s.user_id=u.id
 WHERE u.id=uid AND s.id=sid AND u.deleted_at IS NULL
  AND u.email_confirmed_at IS NOT NULL
  AND (u.banned_until IS NULL OR u.banned_until<=clock_timestamp())
  AND (s.not_after IS NULL OR s.not_after>clock_timestamp()) FOR SHARE OF u,s;
 IF NOT FOUND THEN RAISE EXCEPTION 'current signed manuscript session required' USING ERRCODE='42501'; END IF;

 SELECT p.workspace_id INTO workspace FROM transcript_core.productions p
 WHERE p.id=p_production AND p.status<>'archived' FOR UPDATE;
 IF workspace IS NULL THEN RAISE EXCEPTION 'current manuscript production required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM transcript_core.workspace_memberships m
 WHERE m.workspace_id=workspace AND m.user_id=uid AND m.role IN ('owner','editor') FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'current manuscript editor required' USING ERRCODE='42501'; END IF;
 SELECT mr.* INTO revision FROM transcript_core.manuscript_revisions mr
 JOIN transcript_core.production_sources ps ON ps.production_id=p_production
  AND ps.manuscript_revision_id=mr.id AND ps.script_revision_id IS NULL
 JOIN transcript_core.manuscript_documents md ON md.id=mr.manuscript_document_id
 WHERE mr.id=p_revision AND md.workspace_id=workspace
  AND mr.content_hash=p_source_revision_sha256 FOR SHARE OF mr,ps,md;
 IF revision.id IS NULL THEN RAISE EXCEPTION 'selected native manuscript revision changed' USING ERRCODE='23514'; END IF;
 SELECT a.* INTO source_asset FROM transcript_core.assets a
 WHERE a.id=revision.source_asset_id AND a.workspace_id=workspace
  AND a.provenance_class='manuscript_source'
  AND a.storage_bucket='transcript-core-script-sources' FOR SHARE;
 IF source_asset.id IS NULL THEN RAISE EXCEPTION 'native manuscript source asset unavailable' USING ERRCODE='23514'; END IF;

 SELECT encode(sha256(convert_to(coalesce(jsonb_agg(jsonb_build_object(
   'sequence',n.sequence,'kind',n.unit_kind,'chapterKey',n.chapter_key,
   'chapterTitle',n.chapter_title,'povKey',n.pov_key,'povDisplayName',n.pov_display_name,
   'text',n.text,'sourceAnchor',n.source_anchor) ORDER BY n.sequence)::text,'[]'),'UTF8')),'hex')
 INTO units_sha FROM transcript_core.narration_units n
 WHERE n.manuscript_revision_id=p_revision;
 IF units_sha IS DISTINCT FROM p_unit_snapshot_sha256 THEN
  RAISE EXCEPTION 'native written export does not match ordered manuscript units' USING ERRCODE='23514'; END IF;
 obj:=transcript_core.require_verified_written_object_v1(workspace,p_object,p_object_version,p_pdf_byte_size);
 receipt_sha:=encode(sha256(convert_to(p_export_receipt::text,'UTF8')),'hex');
 IF p_export_receipt->>'productionId' IS DISTINCT FROM p_production::text
  OR p_export_receipt->>'manuscriptRevisionId' IS DISTINCT FROM p_revision::text
  OR p_export_receipt->>'sourceRevisionSha256' IS DISTINCT FROM p_source_revision_sha256
  OR p_export_receipt->>'unitSnapshotSha256' IS DISTINCT FROM units_sha
  OR p_export_receipt->>'pdfSha256' IS DISTINCT FROM p_pdf_sha256
  OR p_export_receipt->>'byteSize' IS DISTINCT FROM p_pdf_byte_size::text
  OR p_export_receipt->>'objectId' IS DISTINCT FROM p_object::text
  OR p_export_receipt->>'objectVersion' IS DISTINCT FROM p_object_version
 THEN RAISE EXCEPTION 'written export receipt identity mismatch' USING ERRCODE='23514'; END IF;
 SELECT * INTO prior FROM transcript_core.written_delivery_packages_v1
 WHERE production_id=p_production AND manuscript_revision_id=p_revision
  AND operation_request_id=p_request_id;
 IF prior.package_id IS NOT NULL THEN
  IF prior.artifact_sha256 IS DISTINCT FROM p_pdf_sha256
   OR prior.source_revision_sha256 IS DISTINCT FROM p_source_revision_sha256
   OR prior.unit_snapshot_sha256 IS DISTINCT FROM units_sha
   OR prior.asset_id IS DISTINCT FROM (
    SELECT a.id FROM transcript_core.assets a
    WHERE a.workspace_id=workspace AND a.storage_bucket=obj.bucket_id AND a.storage_path=obj.name)
   OR prior.export_receipt_sha256 IS DISTINCT FROM receipt_sha
   OR prior.object_id IS DISTINCT FROM p_object OR prior.object_version IS DISTINCT FROM p_object_version
  THEN RAISE EXCEPTION 'conflicting written export replay' USING ERRCODE='23505'; END IF;
  RETURN jsonb_build_object('contractVersion','transcript_core_written_delivery_v1',
   'packageId',prior.package_id,'assetId',prior.asset_id,'alreadyExists',true);
 END IF;

 INSERT INTO transcript_core.assets(workspace_id,provenance_class,storage_bucket,storage_path,
  content_hash,mime_type,byte_size)
 VALUES(workspace,'written_export',obj.bucket_id,obj.name,p_pdf_sha256,'application/pdf',p_pdf_byte_size)
 ON CONFLICT(workspace_id,storage_bucket,storage_path) DO NOTHING;
 SELECT a.id INTO asset_id FROM transcript_core.assets a
 WHERE a.workspace_id=workspace AND a.storage_bucket=obj.bucket_id AND a.storage_path=obj.name
  AND a.provenance_class='written_export' AND a.content_hash=p_pdf_sha256
  AND a.mime_type='application/pdf' AND a.byte_size=p_pdf_byte_size FOR SHARE;
 IF asset_id IS NULL THEN RAISE EXCEPTION 'existing Storage asset conflicts with written PDF' USING ERRCODE='23505'; END IF;
 INSERT INTO transcript_core.written_delivery_packages_v1(
  operation_request_id,workspace_id,production_id,manuscript_revision_id,source_revision_sha256,
  unit_snapshot_sha256,asset_id,artifact_sha256,byte_size,object_id,object_version,
  export_receipt,export_receipt_sha256,readback_sha256)
 VALUES(p_request_id,workspace,p_production,p_revision,p_source_revision_sha256,units_sha,
  asset_id,p_pdf_sha256,p_pdf_byte_size,p_object,p_object_version,p_export_receipt,
  receipt_sha,p_readback_sha256)
 RETURNING package_id INTO v_package_id;
 INSERT INTO transcript_core.written_delivery_package_artifacts_v1(
  package_id,asset_id,artifact_role,artifact_sha256,byte_size,export_receipt_sha256,readback_sha256)
 VALUES(v_package_id,asset_id,'written_pdf',p_pdf_sha256,p_pdf_byte_size,receipt_sha,p_readback_sha256);
 RETURN jsonb_build_object('contractVersion','transcript_core_written_delivery_v1',
  'packageId',v_package_id,'assetId',asset_id,'exportReceiptSha256',receipt_sha,'alreadyExists',false);
END
$written_complete$;

CREATE FUNCTION transcript_core_callback_v1.private_complete_verified_written_export_v1(
 p_production uuid,p_revision uuid,p_object uuid,p_object_version text,
 p_source_revision_sha256 text,p_unit_snapshot_sha256 text,
 p_pdf_sha256 text,p_pdf_byte_size bigint,p_readback_sha256 text,
 p_export_receipt jsonb,p_request_id uuid
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path TO pg_catalog AS $private_written$
BEGIN
 IF session_user<>'transcript_core_private_callback_runtime_v1' THEN
  RAISE EXCEPTION 'dedicated private callback runtime required' USING ERRCODE='42501'; END IF;
 RETURN transcript_core.complete_verified_written_export_v1(
  p_production,p_revision,p_object,p_object_version,p_source_revision_sha256,
  p_unit_snapshot_sha256,p_pdf_sha256,p_pdf_byte_size,p_readback_sha256,
  p_export_receipt,p_request_id);
END
$private_written$;
REVOKE ALL ON FUNCTION transcript_core_callback_v1.private_complete_verified_written_export_v1(
 uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb,uuid)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1;
GRANT EXECUTE ON FUNCTION transcript_core_callback_v1.private_complete_verified_written_export_v1(
 uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb,uuid)
 TO transcript_core_private_callback_executor_v1;

-- One shared package-source view keeps downstream Radio consumers independent
-- of the audio package table for written PDF realizations.
CREATE VIEW titus.radio_verified_artifact_packages_v1 AS
 SELECT b.delivery_package_id AS package_id,b.asset_id,b.artifact_role,
  b.artifact_sha256,b.byte_size,b.source_master_sha256,b.export_receipt_sha256
 FROM transcript_core.delivery_package_artifacts b
 UNION ALL
 SELECT b.package_id,b.asset_id,b.artifact_role,b.artifact_sha256,b.byte_size,
  NULL::text AS source_master_sha256,b.export_receipt_sha256
 FROM transcript_core.written_delivery_package_artifacts_v1 b;
REVOKE ALL ON titus.radio_verified_artifact_packages_v1 FROM PUBLIC,anon,authenticated,service_role;

ALTER TABLE titus.radio_verified_artifact_admissions_v1
 ALTER COLUMN source_master_sha256 DROP NOT NULL,
 ADD COLUMN source_revision_sha256 text,
 ADD CONSTRAINT radio_written_revision_hash_shape_v1 CHECK (
  (artifact_role='listening_mp3' AND source_master_sha256 IS NOT NULL AND source_revision_sha256 IS NULL)
  OR (artifact_role='written_pdf' AND source_master_sha256 IS NULL
      AND source_revision_sha256~'^[0-9a-f]{64}$')
 ),
 ADD CONSTRAINT radio_written_package_fk_v1 FOREIGN KEY(written_delivery_package_id)
  REFERENCES transcript_core.written_delivery_packages_v1(package_id) ON DELETE RESTRICT;


-- Radio consumes the native PDF package only after the trusted callback
-- confirms its independent institutional Work/Expression/Manifestation map.
CREATE FUNCTION transcript_core_callback_v1.private_admit_radio_written_pdf_v1(
 p_ledger uuid,p_production uuid,p_revision uuid,
 p_work uuid,p_expression uuid,p_manifestation uuid,p_request_id uuid,
 p_object uuid,p_object_version text,p_source_revision_sha256 text,
 p_unit_snapshot_sha256 text,p_pdf_sha256 text,p_pdf_byte_size bigint,
 p_readback_sha256 text,p_export_receipt jsonb
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path TO pg_catalog AS $radio_written_callback$
DECLARE binding titus.radio_transcript_source_bindings_v1%ROWTYPE;
 native_receipt jsonb; package_id uuid; asset_id uuid; receipt_sha text;
 package transcript_core.written_delivery_packages_v1%ROWTYPE;
 admission titus.radio_verified_artifact_admissions_v1%ROWTYPE; verify_receipt jsonb;
BEGIN
 IF session_user<>'transcript_core_private_callback_runtime_v1' THEN
  RAISE EXCEPTION 'dedicated private callback runtime required' USING ERRCODE='42501'; END IF;
 IF p_ledger IS NULL OR p_production IS NULL OR p_revision IS NULL
  OR p_work IS NULL OR p_expression IS NULL OR p_manifestation IS NULL
  OR p_request_id IS NULL OR p_object IS NULL
  OR p_source_revision_sha256 !~ '^[0-9a-f]{64}$'
  OR p_unit_snapshot_sha256 !~ '^[0-9a-f]{64}$'
  OR p_pdf_sha256 !~ '^[0-9a-f]{64}$'
  OR p_readback_sha256 IS DISTINCT FROM p_pdf_sha256
 THEN RAISE EXCEPTION 'exact written Edition export admission required' USING ERRCODE='22023'; END IF;

 SELECT * INTO binding FROM titus.radio_transcript_source_bindings_v1 b
 WHERE b.ledger_id=p_ledger AND b.production_id=p_production
  AND b.manuscript_revision_id=p_revision AND b.work_id=p_work
  AND b.expression_id=p_expression AND b.manifestation_id=p_manifestation
 FOR SHARE;
 IF binding.binding_id IS NULL THEN
  RAISE EXCEPTION 'current institutional WEM source binding required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM wnph.historical_works w
 JOIN wnph.expressions e ON e.id=p_expression AND e.work_id=w.id
 JOIN wnph.expression_manifestations em ON em.expression_id=e.id AND em.manifestation_id=p_manifestation
 JOIN wnph.manifestations m ON m.id=p_manifestation AND m.status='established'
 WHERE w.id=p_work FOR SHARE OF w,e,em,m;
 IF NOT FOUND THEN RAISE EXCEPTION 'exact canonical WEM correspondence required' USING ERRCODE='42501'; END IF;

 native_receipt:=transcript_core_callback_v1.private_complete_verified_written_export_v1(
  p_production,p_revision,p_object,p_object_version,p_source_revision_sha256,
  p_unit_snapshot_sha256,p_pdf_sha256,p_pdf_byte_size,p_readback_sha256,
  p_export_receipt,p_request_id);
 package_id:=(native_receipt->>'packageId')::uuid;
 asset_id:=(native_receipt->>'assetId')::uuid;
 IF package_id IS NULL OR asset_id IS NULL THEN
  RAISE EXCEPTION 'native Transcript Core written package missing' USING ERRCODE='23514'; END IF;
 SELECT * INTO STRICT package FROM transcript_core.written_delivery_packages_v1 p
 WHERE p.package_id=package_id AND p.production_id=p_production
  AND p.manuscript_revision_id=p_revision AND p.asset_id=asset_id
  AND p.source_revision_sha256=p_source_revision_sha256
  AND p.unit_snapshot_sha256=p_unit_snapshot_sha256
  AND p.artifact_sha256=p_pdf_sha256 AND p.readback_sha256=p_pdf_sha256
  AND p.export_receipt_sha256=native_receipt->>'exportReceiptSha256'
 FOR SHARE;
 PERFORM 1 FROM transcript_core.written_delivery_package_artifacts_v1 a
 JOIN transcript_core.assets x ON x.id=a.asset_id
 WHERE a.package_id=package_id AND a.asset_id=asset_id
  AND a.artifact_role='written_pdf' AND a.artifact_sha256=p_pdf_sha256
  AND a.readback_sha256=p_pdf_sha256 AND a.byte_size=p_pdf_byte_size
  AND x.workspace_id=package.workspace_id AND x.provenance_class='written_export'
  AND x.storage_bucket='transcript-core-generated-renders'
  AND x.content_hash=p_pdf_sha256 AND x.mime_type='application/pdf'
  AND x.byte_size=p_pdf_byte_size
 FOR SHARE OF a,x;
 IF NOT FOUND THEN RAISE EXCEPTION 'native written PDF asset correspondence required' USING ERRCODE='23514'; END IF;

 receipt_sha:=encode(sha256(convert_to(native_receipt::text,'UTF8')),'hex');
 verify_receipt:=jsonb_build_object('contractVersion','titus_radio_written_artifact_verified_v1',
  'sourceBindingId',binding.binding_id,'writtenPackageId',package_id,'assetId',asset_id,
  'workId',p_work,'expressionId',p_expression,'manifestationId',p_manifestation,
  'sourceRevisionSha256',p_source_revision_sha256,'unitSnapshotSha256',p_unit_snapshot_sha256,
  'artifactSha256',p_pdf_sha256,'byteSize',p_pdf_byte_size,'readbackSha256',p_readback_sha256,
  'exportReceiptSha256',package.export_receipt_sha256,'nativeReceiptSha256',receipt_sha,
  'publication_approved',false);
 SELECT * INTO admission FROM titus.radio_verified_artifact_admissions_v1 a
 WHERE a.admission_key='radio-written-request:'||p_request_id::text;
 IF admission.admission_id IS NOT NULL THEN
  IF admission.work_id IS DISTINCT FROM p_work
   OR admission.expression_id IS DISTINCT FROM p_expression
   OR admission.manifestation_id IS DISTINCT FROM p_manifestation
   OR admission.written_delivery_package_id IS DISTINCT FROM package_id
   OR admission.asset_id IS DISTINCT FROM asset_id
   OR admission.artifact_sha256 IS DISTINCT FROM p_pdf_sha256
   OR admission.source_revision_sha256 IS DISTINCT FROM p_source_revision_sha256
   OR admission.export_receipt_sha256 IS DISTINCT FROM package.export_receipt_sha256
   OR admission.readback_sha256 IS DISTINCT FROM p_readback_sha256
   OR admission.verification_receipt_sha256 IS DISTINCT FROM encode(sha256(convert_to(verify_receipt::text,'UTF8')),'hex')
  THEN RAISE EXCEPTION 'conflicting written artifact replay' USING ERRCODE='23505'; END IF;
  RETURN jsonb_build_object('contractVersion','titus_radio_verified_artifact_admission_v1',
   'admissionId',admission.admission_id,'alreadyExists',true,'publication_approved',false);
 END IF;
 INSERT INTO titus.radio_verified_artifact_admissions_v1(
  admission_key,work_id,expression_id,manifestation_id,delivery_package_id,
  written_delivery_package_id,asset_id,artifact_role,artifact_sha256,byte_size,
  source_master_sha256,source_revision_sha256,export_receipt_sha256,readback_sha256,
  verification_receipt_sha256,verified_at,source_job_id,source_job_attempt,
  source_worker_id,source_assignment_revision,completion_receipt_sha256)
 VALUES('radio-written-request:'||p_request_id::text,p_work,p_expression,p_manifestation,
  NULL,package_id,asset_id,'written_pdf',p_pdf_sha256,p_pdf_byte_size,NULL,
  p_source_revision_sha256,package.export_receipt_sha256,p_readback_sha256,
  encode(sha256(convert_to(verify_receipt::text,'UTF8')),'hex'),clock_timestamp(),
  NULL,NULL,NULL,NULL,NULL)
 RETURNING * INTO admission;
 RETURN jsonb_build_object('contractVersion','titus_radio_verified_artifact_admission_v1',
  'admissionId',admission.admission_id,'alreadyExists',false,'publication_approved',false);
END
$radio_written_callback$;
REVOKE ALL ON FUNCTION transcript_core_callback_v1.private_admit_radio_written_pdf_v1(
 uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1;
GRANT EXECUTE ON FUNCTION transcript_core_callback_v1.private_admit_radio_written_pdf_v1(
 uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb)
 TO transcript_core_private_callback_executor_v1;

  OR coalesce(claims->>'exp','') !~ '^[0-9]{1,12} in the
-- exact selected production's private written namespace. Staging is not custody.
CREATE FUNCTION transcript_core.written_render_storage_authorized_self_v1(
 p_bucket text,p_name text
) RETURNS boolean LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path TO pg_catalog AS $written_upload$
DECLARE uid uuid; claims jsonb; sid uuid; w uuid; p uuid;
BEGIN
 IF p_bucket IS DISTINCT FROM 'transcript-core-generated-renders' OR p_name IS NULL OR
  p_name !~ '^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}/[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}/written/[0-9a-f]{64}\.pdf (
 package_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 operation_request_id uuid NOT NULL,
 workspace_id uuid NOT NULL REFERENCES transcript_core.workspaces(id) ON DELETE RESTRICT,
 production_id uuid NOT NULL REFERENCES transcript_core.productions(id) ON DELETE RESTRICT,
 manuscript_revision_id uuid NOT NULL REFERENCES transcript_core.manuscript_revisions(id) ON DELETE RESTRICT,
 source_revision_sha256 text NOT NULL CHECK(source_revision_sha256~'^[0-9a-f]{64}$'),
 unit_snapshot_sha256 text NOT NULL CHECK(unit_snapshot_sha256~'^[0-9a-f]{64}$'),
 asset_id uuid NOT NULL REFERENCES transcript_core.assets(id) ON DELETE RESTRICT,
 artifact_sha256 text NOT NULL CHECK(artifact_sha256~'^[0-9a-f]{64}$'),
 byte_size bigint NOT NULL CHECK(byte_size BETWEEN 1 AND 536870912),
 object_id uuid NOT NULL,
 object_version text NOT NULL CHECK(length(object_version) BETWEEN 1 AND 200),
 export_receipt jsonb NOT NULL CHECK(jsonb_typeof(export_receipt)='object'),
 export_receipt_sha256 text NOT NULL CHECK(export_receipt_sha256~'^[0-9a-f]{64}$'),
 readback_sha256 text NOT NULL CHECK(readback_sha256~'^[0-9a-f]{64}$'),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 CHECK(artifact_sha256=readback_sha256),
 UNIQUE(production_id,manuscript_revision_id,artifact_sha256),
 UNIQUE(production_id,manuscript_revision_id,operation_request_id)
);
CREATE TABLE transcript_core.written_delivery_package_artifacts_v1 (
 package_id uuid NOT NULL REFERENCES transcript_core.written_delivery_packages_v1(package_id) ON DELETE RESTRICT,
 asset_id uuid NOT NULL REFERENCES transcript_core.assets(id) ON DELETE RESTRICT,
 artifact_role text NOT NULL CHECK(artifact_role='written_pdf'),
 artifact_sha256 text NOT NULL CHECK(artifact_sha256~'^[0-9a-f]{64}$'),
 byte_size bigint NOT NULL CHECK(byte_size BETWEEN 1 AND 536870912),
 export_receipt_sha256 text NOT NULL CHECK(export_receipt_sha256~'^[0-9a-f]{64}$'),
 readback_sha256 text NOT NULL CHECK(readback_sha256~'^[0-9a-f]{64}$'),
 PRIMARY KEY(package_id,artifact_role),
 UNIQUE(asset_id),
 CHECK(artifact_sha256=readback_sha256)
);
ALTER TABLE transcript_core.written_delivery_packages_v1 ENABLE ROW LEVEL SECURITY;
ALTER TABLE transcript_core.written_delivery_package_artifacts_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON transcript_core.written_delivery_packages_v1,
 transcript_core.written_delivery_package_artifacts_v1 FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION transcript_core.reject_written_delivery_mutation_v1()
RETURNS trigger LANGUAGE plpgsql SET search_path TO pg_catalog AS $written_immutable$
BEGIN
 RAISE EXCEPTION 'native written export receipts are immutable' USING ERRCODE='55000';
END
$written_immutable$;
CREATE TRIGGER written_delivery_package_immutable_v1
 BEFORE UPDATE OR DELETE ON transcript_core.written_delivery_packages_v1
 FOR EACH ROW EXECUTE FUNCTION transcript_core.reject_written_delivery_mutation_v1();
CREATE TRIGGER written_delivery_artifact_immutable_v1
 BEFORE UPDATE OR DELETE ON transcript_core.written_delivery_package_artifacts_v1
 FOR EACH ROW EXECUTE FUNCTION transcript_core.reject_written_delivery_mutation_v1();
REVOKE ALL ON FUNCTION transcript_core.reject_written_delivery_mutation_v1()
 FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION transcript_core.complete_verified_written_export_v1(
 p_production uuid,p_revision uuid,p_object uuid,p_object_version text,
 p_source_revision_sha256 text,p_unit_snapshot_sha256 text,
 p_pdf_sha256 text,p_pdf_byte_size bigint,p_readback_sha256 text,
 p_export_receipt jsonb,p_request_id uuid
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER
SET search_path TO pg_catalog AS $written_complete$
DECLARE uid uuid; claims jsonb; sid uuid; exp_epoch bigint; workspace uuid;
 source_asset transcript_core.assets%ROWTYPE; revision transcript_core.manuscript_revisions%ROWTYPE;
 obj storage.objects%ROWTYPE; asset_id uuid; units_sha text; receipt_sha text; v_package_id uuid;
 prior transcript_core.written_delivery_packages_v1%ROWTYPE; package_id uuid;
BEGIN
 IF p_production IS NULL OR p_revision IS NULL OR p_object IS NULL
  OR p_request_id IS NULL OR p_source_revision_sha256 !~ '^[0-9a-f]{64}$'
  OR p_unit_snapshot_sha256 !~ '^[0-9a-f]{64}$'
  OR p_pdf_sha256 !~ '^[0-9a-f]{64}$' OR p_readback_sha256 IS DISTINCT FROM p_pdf_sha256
  OR p_pdf_byte_size IS NULL OR p_pdf_byte_size NOT BETWEEN 1 AND 536870912
  OR jsonb_typeof(p_export_receipt) IS DISTINCT FROM 'object'
  OR p_export_receipt->'publication_approved' IS DISTINCT FROM 'false'::jsonb
 THEN RAISE EXCEPTION 'exact private written export evidence required' USING ERRCODE='22023'; END IF;

 uid:=auth.uid(); claims:=auth.jwt();
 IF uid IS NULL OR claims->>'role' IS DISTINCT FROM 'authenticated'
  OR coalesce(claims->>'is_anonymous','true')<>'false'
  OR coalesce(claims->>'session_id','') !~ '^[a-f0-9-]{36}$'
  OR coalesce(claims->>'exp','') !~ '^[0-9]{1,12}$'
 THEN RAISE EXCEPTION 'current signed manuscript session required' USING ERRCODE='42501'; END IF;
 sid:=(claims->>'session_id')::uuid; exp_epoch:=(claims->>'exp')::bigint;
 IF exp_epoch<=extract(epoch FROM clock_timestamp()) THEN
  RAISE EXCEPTION 'current signed manuscript session required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM auth.users u JOIN auth.sessions s ON s.user_id=u.id
 WHERE u.id=uid AND s.id=sid AND u.deleted_at IS NULL
  AND u.email_confirmed_at IS NOT NULL
  AND (u.banned_until IS NULL OR u.banned_until<=clock_timestamp())
  AND (s.not_after IS NULL OR s.not_after>clock_timestamp()) FOR SHARE OF u,s;
 IF NOT FOUND THEN RAISE EXCEPTION 'current signed manuscript session required' USING ERRCODE='42501'; END IF;

 SELECT p.workspace_id INTO workspace FROM transcript_core.productions p
 WHERE p.id=p_production AND p.status<>'archived' FOR UPDATE;
 IF workspace IS NULL THEN RAISE EXCEPTION 'current manuscript production required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM transcript_core.workspace_memberships m
 WHERE m.workspace_id=workspace AND m.user_id=uid AND m.role IN ('owner','editor') FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'current manuscript editor required' USING ERRCODE='42501'; END IF;
 SELECT mr.* INTO revision FROM transcript_core.manuscript_revisions mr
 JOIN transcript_core.production_sources ps ON ps.production_id=p_production
  AND ps.manuscript_revision_id=mr.id AND ps.script_revision_id IS NULL
 JOIN transcript_core.manuscript_documents md ON md.id=mr.manuscript_document_id
 WHERE mr.id=p_revision AND md.workspace_id=workspace
  AND mr.content_hash=p_source_revision_sha256 FOR SHARE OF mr,ps,md;
 IF revision.id IS NULL THEN RAISE EXCEPTION 'selected native manuscript revision changed' USING ERRCODE='23514'; END IF;
 SELECT a.* INTO source_asset FROM transcript_core.assets a
 WHERE a.id=revision.source_asset_id AND a.workspace_id=workspace
  AND a.provenance_class='manuscript_source'
  AND a.storage_bucket='transcript-core-script-sources' FOR SHARE;
 IF source_asset.id IS NULL THEN RAISE EXCEPTION 'native manuscript source asset unavailable' USING ERRCODE='23514'; END IF;

 SELECT encode(sha256(convert_to(coalesce(jsonb_agg(jsonb_build_object(
   'sequence',n.sequence,'kind',n.unit_kind,'chapterKey',n.chapter_key,
   'chapterTitle',n.chapter_title,'povKey',n.pov_key,'povDisplayName',n.pov_display_name,
   'text',n.text,'sourceAnchor',n.source_anchor) ORDER BY n.sequence)::text,'[]'),'UTF8')),'hex')
 INTO units_sha FROM transcript_core.narration_units n
 WHERE n.manuscript_revision_id=p_revision;
 IF units_sha IS DISTINCT FROM p_unit_snapshot_sha256 THEN
  RAISE EXCEPTION 'native written export does not match ordered manuscript units' USING ERRCODE='23514'; END IF;
 obj:=transcript_core.require_verified_written_object_v1(workspace,p_object,p_object_version,p_pdf_byte_size);
 receipt_sha:=encode(sha256(convert_to(p_export_receipt::text,'UTF8')),'hex');
 IF p_export_receipt->>'productionId' IS DISTINCT FROM p_production::text
  OR p_export_receipt->>'manuscriptRevisionId' IS DISTINCT FROM p_revision::text
  OR p_export_receipt->>'sourceRevisionSha256' IS DISTINCT FROM p_source_revision_sha256
  OR p_export_receipt->>'unitSnapshotSha256' IS DISTINCT FROM units_sha
  OR p_export_receipt->>'pdfSha256' IS DISTINCT FROM p_pdf_sha256
  OR p_export_receipt->>'byteSize' IS DISTINCT FROM p_pdf_byte_size::text
  OR p_export_receipt->>'objectId' IS DISTINCT FROM p_object::text
  OR p_export_receipt->>'objectVersion' IS DISTINCT FROM p_object_version
 THEN RAISE EXCEPTION 'written export receipt identity mismatch' USING ERRCODE='23514'; END IF;
 SELECT * INTO prior FROM transcript_core.written_delivery_packages_v1
 WHERE production_id=p_production AND manuscript_revision_id=p_revision
  AND operation_request_id=p_request_id;
 IF prior.package_id IS NOT NULL THEN
  IF prior.artifact_sha256 IS DISTINCT FROM p_pdf_sha256
   OR prior.source_revision_sha256 IS DISTINCT FROM p_source_revision_sha256
   OR prior.unit_snapshot_sha256 IS DISTINCT FROM units_sha
   OR prior.asset_id IS DISTINCT FROM (
    SELECT a.id FROM transcript_core.assets a
    WHERE a.workspace_id=workspace AND a.storage_bucket=obj.bucket_id AND a.storage_path=obj.name)
   OR prior.export_receipt_sha256 IS DISTINCT FROM receipt_sha
   OR prior.object_id IS DISTINCT FROM p_object OR prior.object_version IS DISTINCT FROM p_object_version
  THEN RAISE EXCEPTION 'conflicting written export replay' USING ERRCODE='23505'; END IF;
  RETURN jsonb_build_object('contractVersion','transcript_core_written_delivery_v1',
   'packageId',prior.package_id,'assetId',prior.asset_id,'alreadyExists',true);
 END IF;

 INSERT INTO transcript_core.assets(workspace_id,provenance_class,storage_bucket,storage_path,
  content_hash,mime_type,byte_size)
 VALUES(workspace,'written_export',obj.bucket_id,obj.name,p_pdf_sha256,'application/pdf',p_pdf_byte_size)
 ON CONFLICT(workspace_id,storage_bucket,storage_path) DO NOTHING;
 SELECT a.id INTO asset_id FROM transcript_core.assets a
 WHERE a.workspace_id=workspace AND a.storage_bucket=obj.bucket_id AND a.storage_path=obj.name
  AND a.provenance_class='written_export' AND a.content_hash=p_pdf_sha256
  AND a.mime_type='application/pdf' AND a.byte_size=p_pdf_byte_size FOR SHARE;
 IF asset_id IS NULL THEN RAISE EXCEPTION 'existing Storage asset conflicts with written PDF' USING ERRCODE='23505'; END IF;
 INSERT INTO transcript_core.written_delivery_packages_v1(
  operation_request_id,workspace_id,production_id,manuscript_revision_id,source_revision_sha256,
  unit_snapshot_sha256,asset_id,artifact_sha256,byte_size,object_id,object_version,
  export_receipt,export_receipt_sha256,readback_sha256)
 VALUES(p_request_id,workspace,p_production,p_revision,p_source_revision_sha256,units_sha,
  asset_id,p_pdf_sha256,p_pdf_byte_size,p_object,p_object_version,p_export_receipt,
  receipt_sha,p_readback_sha256)
 RETURNING package_id INTO v_package_id;
 INSERT INTO transcript_core.written_delivery_package_artifacts_v1(
  package_id,asset_id,artifact_role,artifact_sha256,byte_size,export_receipt_sha256,readback_sha256)
 VALUES(v_package_id,asset_id,'written_pdf',p_pdf_sha256,p_pdf_byte_size,receipt_sha,p_readback_sha256);
 RETURN jsonb_build_object('contractVersion','transcript_core_written_delivery_v1',
  'packageId',v_package_id,'assetId',asset_id,'exportReceiptSha256',receipt_sha,'alreadyExists',false);
END
$written_complete$;

CREATE FUNCTION transcript_core_callback_v1.private_complete_verified_written_export_v1(
 p_production uuid,p_revision uuid,p_object uuid,p_object_version text,
 p_source_revision_sha256 text,p_unit_snapshot_sha256 text,
 p_pdf_sha256 text,p_pdf_byte_size bigint,p_readback_sha256 text,
 p_export_receipt jsonb,p_request_id uuid
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path TO pg_catalog AS $private_written$
BEGIN
 IF session_user<>'transcript_core_private_callback_runtime_v1' THEN
  RAISE EXCEPTION 'dedicated private callback runtime required' USING ERRCODE='42501'; END IF;
 RETURN transcript_core.complete_verified_written_export_v1(
  p_production,p_revision,p_object,p_object_version,p_source_revision_sha256,
  p_unit_snapshot_sha256,p_pdf_sha256,p_pdf_byte_size,p_readback_sha256,
  p_export_receipt,p_request_id);
END
$private_written$;
REVOKE ALL ON FUNCTION transcript_core_callback_v1.private_complete_verified_written_export_v1(
 uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb,uuid)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1;
GRANT EXECUTE ON FUNCTION transcript_core_callback_v1.private_complete_verified_written_export_v1(
 uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb,uuid)
 TO transcript_core_private_callback_executor_v1;

-- One shared package-source view keeps downstream Radio consumers independent
-- of the audio package table for written PDF realizations.
CREATE VIEW titus.radio_verified_artifact_packages_v1 AS
 SELECT b.delivery_package_id AS package_id,b.asset_id,b.artifact_role,
  b.artifact_sha256,b.byte_size,b.source_master_sha256,b.export_receipt_sha256
 FROM transcript_core.delivery_package_artifacts b
 UNION ALL
 SELECT b.package_id,b.asset_id,b.artifact_role,b.artifact_sha256,b.byte_size,
  NULL::text AS source_master_sha256,b.export_receipt_sha256
 FROM transcript_core.written_delivery_package_artifacts_v1 b;
REVOKE ALL ON titus.radio_verified_artifact_packages_v1 FROM PUBLIC,anon,authenticated,service_role;

ALTER TABLE titus.radio_verified_artifact_admissions_v1
 ALTER COLUMN source_master_sha256 DROP NOT NULL,
 ADD COLUMN source_revision_sha256 text,
 ADD CONSTRAINT radio_written_revision_hash_shape_v1 CHECK (
  (artifact_role='listening_mp3' AND source_master_sha256 IS NOT NULL AND source_revision_sha256 IS NULL)
  OR (artifact_role='written_pdf' AND source_master_sha256 IS NULL
      AND source_revision_sha256~'^[0-9a-f]{64}$')
 ),
 ADD CONSTRAINT radio_written_package_fk_v1 FOREIGN KEY(written_delivery_package_id)
  REFERENCES transcript_core.written_delivery_packages_v1(package_id) ON DELETE RESTRICT;


-- Radio consumes the native PDF package only after the trusted callback
-- confirms its independent institutional Work/Expression/Manifestation map.
CREATE FUNCTION transcript_core_callback_v1.private_admit_radio_written_pdf_v1(
 p_ledger uuid,p_production uuid,p_revision uuid,
 p_work uuid,p_expression uuid,p_manifestation uuid,p_request_id uuid,
 p_object uuid,p_object_version text,p_source_revision_sha256 text,
 p_unit_snapshot_sha256 text,p_pdf_sha256 text,p_pdf_byte_size bigint,
 p_readback_sha256 text,p_export_receipt jsonb
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path TO pg_catalog AS $radio_written_callback$
DECLARE binding titus.radio_transcript_source_bindings_v1%ROWTYPE;
 native_receipt jsonb; package_id uuid; asset_id uuid; receipt_sha text;
 package transcript_core.written_delivery_packages_v1%ROWTYPE;
 admission titus.radio_verified_artifact_admissions_v1%ROWTYPE; verify_receipt jsonb;
BEGIN
 IF session_user<>'transcript_core_private_callback_runtime_v1' THEN
  RAISE EXCEPTION 'dedicated private callback runtime required' USING ERRCODE='42501'; END IF;
 IF p_ledger IS NULL OR p_production IS NULL OR p_revision IS NULL
  OR p_work IS NULL OR p_expression IS NULL OR p_manifestation IS NULL
  OR p_request_id IS NULL OR p_object IS NULL
  OR p_source_revision_sha256 !~ '^[0-9a-f]{64}$'
  OR p_unit_snapshot_sha256 !~ '^[0-9a-f]{64}$'
  OR p_pdf_sha256 !~ '^[0-9a-f]{64}$'
  OR p_readback_sha256 IS DISTINCT FROM p_pdf_sha256
 THEN RAISE EXCEPTION 'exact written Edition export admission required' USING ERRCODE='22023'; END IF;

 SELECT * INTO binding FROM titus.radio_transcript_source_bindings_v1 b
 WHERE b.ledger_id=p_ledger AND b.production_id=p_production
  AND b.manuscript_revision_id=p_revision AND b.work_id=p_work
  AND b.expression_id=p_expression AND b.manifestation_id=p_manifestation
 FOR SHARE;
 IF binding.binding_id IS NULL THEN
  RAISE EXCEPTION 'current institutional WEM source binding required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM wnph.historical_works w
 JOIN wnph.expressions e ON e.id=p_expression AND e.work_id=w.id
 JOIN wnph.expression_manifestations em ON em.expression_id=e.id AND em.manifestation_id=p_manifestation
 JOIN wnph.manifestations m ON m.id=p_manifestation AND m.status='established'
 WHERE w.id=p_work FOR SHARE OF w,e,em,m;
 IF NOT FOUND THEN RAISE EXCEPTION 'exact canonical WEM correspondence required' USING ERRCODE='42501'; END IF;

 native_receipt:=transcript_core_callback_v1.private_complete_verified_written_export_v1(
  p_production,p_revision,p_object,p_object_version,p_source_revision_sha256,
  p_unit_snapshot_sha256,p_pdf_sha256,p_pdf_byte_size,p_readback_sha256,
  p_export_receipt,p_request_id);
 package_id:=(native_receipt->>'packageId')::uuid;
 asset_id:=(native_receipt->>'assetId')::uuid;
 IF package_id IS NULL OR asset_id IS NULL THEN
  RAISE EXCEPTION 'native Transcript Core written package missing' USING ERRCODE='23514'; END IF;
 SELECT * INTO STRICT package FROM transcript_core.written_delivery_packages_v1 p
 WHERE p.package_id=package_id AND p.production_id=p_production
  AND p.manuscript_revision_id=p_revision AND p.asset_id=asset_id
  AND p.source_revision_sha256=p_source_revision_sha256
  AND p.unit_snapshot_sha256=p_unit_snapshot_sha256
  AND p.artifact_sha256=p_pdf_sha256 AND p.readback_sha256=p_pdf_sha256
  AND p.export_receipt_sha256=native_receipt->>'exportReceiptSha256'
 FOR SHARE;
 PERFORM 1 FROM transcript_core.written_delivery_package_artifacts_v1 a
 JOIN transcript_core.assets x ON x.id=a.asset_id
 WHERE a.package_id=package_id AND a.asset_id=asset_id
  AND a.artifact_role='written_pdf' AND a.artifact_sha256=p_pdf_sha256
  AND a.readback_sha256=p_pdf_sha256 AND a.byte_size=p_pdf_byte_size
  AND x.workspace_id=package.workspace_id AND x.provenance_class='written_export'
  AND x.storage_bucket='transcript-core-generated-renders'
  AND x.content_hash=p_pdf_sha256 AND x.mime_type='application/pdf'
  AND x.byte_size=p_pdf_byte_size
 FOR SHARE OF a,x;
 IF NOT FOUND THEN RAISE EXCEPTION 'native written PDF asset correspondence required' USING ERRCODE='23514'; END IF;

 receipt_sha:=encode(sha256(convert_to(native_receipt::text,'UTF8')),'hex');
 verify_receipt:=jsonb_build_object('contractVersion','titus_radio_written_artifact_verified_v1',
  'sourceBindingId',binding.binding_id,'writtenPackageId',package_id,'assetId',asset_id,
  'workId',p_work,'expressionId',p_expression,'manifestationId',p_manifestation,
  'sourceRevisionSha256',p_source_revision_sha256,'unitSnapshotSha256',p_unit_snapshot_sha256,
  'artifactSha256',p_pdf_sha256,'byteSize',p_pdf_byte_size,'readbackSha256',p_readback_sha256,
  'exportReceiptSha256',package.export_receipt_sha256,'nativeReceiptSha256',receipt_sha,
  'publication_approved',false);
 SELECT * INTO admission FROM titus.radio_verified_artifact_admissions_v1 a
 WHERE a.admission_key='radio-written-request:'||p_request_id::text;
 IF admission.admission_id IS NOT NULL THEN
  IF admission.work_id IS DISTINCT FROM p_work
   OR admission.expression_id IS DISTINCT FROM p_expression
   OR admission.manifestation_id IS DISTINCT FROM p_manifestation
   OR admission.written_delivery_package_id IS DISTINCT FROM package_id
   OR admission.asset_id IS DISTINCT FROM asset_id
   OR admission.artifact_sha256 IS DISTINCT FROM p_pdf_sha256
   OR admission.source_revision_sha256 IS DISTINCT FROM p_source_revision_sha256
   OR admission.export_receipt_sha256 IS DISTINCT FROM package.export_receipt_sha256
   OR admission.readback_sha256 IS DISTINCT FROM p_readback_sha256
   OR admission.verification_receipt_sha256 IS DISTINCT FROM encode(sha256(convert_to(verify_receipt::text,'UTF8')),'hex')
  THEN RAISE EXCEPTION 'conflicting written artifact replay' USING ERRCODE='23505'; END IF;
  RETURN jsonb_build_object('contractVersion','titus_radio_verified_artifact_admission_v1',
   'admissionId',admission.admission_id,'alreadyExists',true,'publication_approved',false);
 END IF;
 INSERT INTO titus.radio_verified_artifact_admissions_v1(
  admission_key,work_id,expression_id,manifestation_id,delivery_package_id,
  written_delivery_package_id,asset_id,artifact_role,artifact_sha256,byte_size,
  source_master_sha256,source_revision_sha256,export_receipt_sha256,readback_sha256,
  verification_receipt_sha256,verified_at,source_job_id,source_job_attempt,
  source_worker_id,source_assignment_revision,completion_receipt_sha256)
 VALUES('radio-written-request:'||p_request_id::text,p_work,p_expression,p_manifestation,
  NULL,package_id,asset_id,'written_pdf',p_pdf_sha256,p_pdf_byte_size,NULL,
  p_source_revision_sha256,package.export_receipt_sha256,p_readback_sha256,
  encode(sha256(convert_to(verify_receipt::text,'UTF8')),'hex'),clock_timestamp(),
  NULL,NULL,NULL,NULL,NULL)
 RETURNING * INTO admission;
 RETURN jsonb_build_object('contractVersion','titus_radio_verified_artifact_admission_v1',
  'admissionId',admission.admission_id,'alreadyExists',false,'publication_approved',false);
END
$radio_written_callback$;
REVOKE ALL ON FUNCTION transcript_core_callback_v1.private_admit_radio_written_pdf_v1(
 uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1;
GRANT EXECUTE ON FUNCTION transcript_core_callback_v1.private_admit_radio_written_pdf_v1(
 uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb)
 TO transcript_core_private_callback_executor_v1;

 THEN RETURN false; END IF;
 uid:=auth.uid(); claims:=auth.jwt();
 IF uid IS NULL OR claims->>'role' IS DISTINCT FROM 'authenticated'
  OR coalesce(claims->>'is_anonymous','true')<>'false'
  OR coalesce(claims->>'session_id','') !~ '^[a-f0-9-]{36} (
 package_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 operation_request_id uuid NOT NULL,
 workspace_id uuid NOT NULL REFERENCES transcript_core.workspaces(id) ON DELETE RESTRICT,
 production_id uuid NOT NULL REFERENCES transcript_core.productions(id) ON DELETE RESTRICT,
 manuscript_revision_id uuid NOT NULL REFERENCES transcript_core.manuscript_revisions(id) ON DELETE RESTRICT,
 source_revision_sha256 text NOT NULL CHECK(source_revision_sha256~'^[0-9a-f]{64}$'),
 unit_snapshot_sha256 text NOT NULL CHECK(unit_snapshot_sha256~'^[0-9a-f]{64}$'),
 asset_id uuid NOT NULL REFERENCES transcript_core.assets(id) ON DELETE RESTRICT,
 artifact_sha256 text NOT NULL CHECK(artifact_sha256~'^[0-9a-f]{64}$'),
 byte_size bigint NOT NULL CHECK(byte_size BETWEEN 1 AND 536870912),
 object_id uuid NOT NULL,
 object_version text NOT NULL CHECK(length(object_version) BETWEEN 1 AND 200),
 export_receipt jsonb NOT NULL CHECK(jsonb_typeof(export_receipt)='object'),
 export_receipt_sha256 text NOT NULL CHECK(export_receipt_sha256~'^[0-9a-f]{64}$'),
 readback_sha256 text NOT NULL CHECK(readback_sha256~'^[0-9a-f]{64}$'),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 CHECK(artifact_sha256=readback_sha256),
 UNIQUE(production_id,manuscript_revision_id,artifact_sha256),
 UNIQUE(production_id,manuscript_revision_id,operation_request_id)
);
CREATE TABLE transcript_core.written_delivery_package_artifacts_v1 (
 package_id uuid NOT NULL REFERENCES transcript_core.written_delivery_packages_v1(package_id) ON DELETE RESTRICT,
 asset_id uuid NOT NULL REFERENCES transcript_core.assets(id) ON DELETE RESTRICT,
 artifact_role text NOT NULL CHECK(artifact_role='written_pdf'),
 artifact_sha256 text NOT NULL CHECK(artifact_sha256~'^[0-9a-f]{64}$'),
 byte_size bigint NOT NULL CHECK(byte_size BETWEEN 1 AND 536870912),
 export_receipt_sha256 text NOT NULL CHECK(export_receipt_sha256~'^[0-9a-f]{64}$'),
 readback_sha256 text NOT NULL CHECK(readback_sha256~'^[0-9a-f]{64}$'),
 PRIMARY KEY(package_id,artifact_role),
 UNIQUE(asset_id),
 CHECK(artifact_sha256=readback_sha256)
);
ALTER TABLE transcript_core.written_delivery_packages_v1 ENABLE ROW LEVEL SECURITY;
ALTER TABLE transcript_core.written_delivery_package_artifacts_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON transcript_core.written_delivery_packages_v1,
 transcript_core.written_delivery_package_artifacts_v1 FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION transcript_core.reject_written_delivery_mutation_v1()
RETURNS trigger LANGUAGE plpgsql SET search_path TO pg_catalog AS $written_immutable$
BEGIN
 RAISE EXCEPTION 'native written export receipts are immutable' USING ERRCODE='55000';
END
$written_immutable$;
CREATE TRIGGER written_delivery_package_immutable_v1
 BEFORE UPDATE OR DELETE ON transcript_core.written_delivery_packages_v1
 FOR EACH ROW EXECUTE FUNCTION transcript_core.reject_written_delivery_mutation_v1();
CREATE TRIGGER written_delivery_artifact_immutable_v1
 BEFORE UPDATE OR DELETE ON transcript_core.written_delivery_package_artifacts_v1
 FOR EACH ROW EXECUTE FUNCTION transcript_core.reject_written_delivery_mutation_v1();
REVOKE ALL ON FUNCTION transcript_core.reject_written_delivery_mutation_v1()
 FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION transcript_core.complete_verified_written_export_v1(
 p_production uuid,p_revision uuid,p_object uuid,p_object_version text,
 p_source_revision_sha256 text,p_unit_snapshot_sha256 text,
 p_pdf_sha256 text,p_pdf_byte_size bigint,p_readback_sha256 text,
 p_export_receipt jsonb,p_request_id uuid
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER
SET search_path TO pg_catalog AS $written_complete$
DECLARE uid uuid; claims jsonb; sid uuid; exp_epoch bigint; workspace uuid;
 source_asset transcript_core.assets%ROWTYPE; revision transcript_core.manuscript_revisions%ROWTYPE;
 obj storage.objects%ROWTYPE; asset_id uuid; units_sha text; receipt_sha text; v_package_id uuid;
 prior transcript_core.written_delivery_packages_v1%ROWTYPE; package_id uuid;
BEGIN
 IF p_production IS NULL OR p_revision IS NULL OR p_object IS NULL
  OR p_request_id IS NULL OR p_source_revision_sha256 !~ '^[0-9a-f]{64}$'
  OR p_unit_snapshot_sha256 !~ '^[0-9a-f]{64}$'
  OR p_pdf_sha256 !~ '^[0-9a-f]{64}$' OR p_readback_sha256 IS DISTINCT FROM p_pdf_sha256
  OR p_pdf_byte_size IS NULL OR p_pdf_byte_size NOT BETWEEN 1 AND 536870912
  OR jsonb_typeof(p_export_receipt) IS DISTINCT FROM 'object'
  OR p_export_receipt->'publication_approved' IS DISTINCT FROM 'false'::jsonb
 THEN RAISE EXCEPTION 'exact private written export evidence required' USING ERRCODE='22023'; END IF;

 uid:=auth.uid(); claims:=auth.jwt();
 IF uid IS NULL OR claims->>'role' IS DISTINCT FROM 'authenticated'
  OR coalesce(claims->>'is_anonymous','true')<>'false'
  OR coalesce(claims->>'session_id','') !~ '^[a-f0-9-]{36}$'
  OR coalesce(claims->>'exp','') !~ '^[0-9]{1,12}$'
 THEN RAISE EXCEPTION 'current signed manuscript session required' USING ERRCODE='42501'; END IF;
 sid:=(claims->>'session_id')::uuid; exp_epoch:=(claims->>'exp')::bigint;
 IF exp_epoch<=extract(epoch FROM clock_timestamp()) THEN
  RAISE EXCEPTION 'current signed manuscript session required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM auth.users u JOIN auth.sessions s ON s.user_id=u.id
 WHERE u.id=uid AND s.id=sid AND u.deleted_at IS NULL
  AND u.email_confirmed_at IS NOT NULL
  AND (u.banned_until IS NULL OR u.banned_until<=clock_timestamp())
  AND (s.not_after IS NULL OR s.not_after>clock_timestamp()) FOR SHARE OF u,s;
 IF NOT FOUND THEN RAISE EXCEPTION 'current signed manuscript session required' USING ERRCODE='42501'; END IF;

 SELECT p.workspace_id INTO workspace FROM transcript_core.productions p
 WHERE p.id=p_production AND p.status<>'archived' FOR UPDATE;
 IF workspace IS NULL THEN RAISE EXCEPTION 'current manuscript production required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM transcript_core.workspace_memberships m
 WHERE m.workspace_id=workspace AND m.user_id=uid AND m.role IN ('owner','editor') FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'current manuscript editor required' USING ERRCODE='42501'; END IF;
 SELECT mr.* INTO revision FROM transcript_core.manuscript_revisions mr
 JOIN transcript_core.production_sources ps ON ps.production_id=p_production
  AND ps.manuscript_revision_id=mr.id AND ps.script_revision_id IS NULL
 JOIN transcript_core.manuscript_documents md ON md.id=mr.manuscript_document_id
 WHERE mr.id=p_revision AND md.workspace_id=workspace
  AND mr.content_hash=p_source_revision_sha256 FOR SHARE OF mr,ps,md;
 IF revision.id IS NULL THEN RAISE EXCEPTION 'selected native manuscript revision changed' USING ERRCODE='23514'; END IF;
 SELECT a.* INTO source_asset FROM transcript_core.assets a
 WHERE a.id=revision.source_asset_id AND a.workspace_id=workspace
  AND a.provenance_class='manuscript_source'
  AND a.storage_bucket='transcript-core-script-sources' FOR SHARE;
 IF source_asset.id IS NULL THEN RAISE EXCEPTION 'native manuscript source asset unavailable' USING ERRCODE='23514'; END IF;

 SELECT encode(sha256(convert_to(coalesce(jsonb_agg(jsonb_build_object(
   'sequence',n.sequence,'kind',n.unit_kind,'chapterKey',n.chapter_key,
   'chapterTitle',n.chapter_title,'povKey',n.pov_key,'povDisplayName',n.pov_display_name,
   'text',n.text,'sourceAnchor',n.source_anchor) ORDER BY n.sequence)::text,'[]'),'UTF8')),'hex')
 INTO units_sha FROM transcript_core.narration_units n
 WHERE n.manuscript_revision_id=p_revision;
 IF units_sha IS DISTINCT FROM p_unit_snapshot_sha256 THEN
  RAISE EXCEPTION 'native written export does not match ordered manuscript units' USING ERRCODE='23514'; END IF;
 obj:=transcript_core.require_verified_written_object_v1(workspace,p_object,p_object_version,p_pdf_byte_size);
 receipt_sha:=encode(sha256(convert_to(p_export_receipt::text,'UTF8')),'hex');
 IF p_export_receipt->>'productionId' IS DISTINCT FROM p_production::text
  OR p_export_receipt->>'manuscriptRevisionId' IS DISTINCT FROM p_revision::text
  OR p_export_receipt->>'sourceRevisionSha256' IS DISTINCT FROM p_source_revision_sha256
  OR p_export_receipt->>'unitSnapshotSha256' IS DISTINCT FROM units_sha
  OR p_export_receipt->>'pdfSha256' IS DISTINCT FROM p_pdf_sha256
  OR p_export_receipt->>'byteSize' IS DISTINCT FROM p_pdf_byte_size::text
  OR p_export_receipt->>'objectId' IS DISTINCT FROM p_object::text
  OR p_export_receipt->>'objectVersion' IS DISTINCT FROM p_object_version
 THEN RAISE EXCEPTION 'written export receipt identity mismatch' USING ERRCODE='23514'; END IF;
 SELECT * INTO prior FROM transcript_core.written_delivery_packages_v1
 WHERE production_id=p_production AND manuscript_revision_id=p_revision
  AND operation_request_id=p_request_id;
 IF prior.package_id IS NOT NULL THEN
  IF prior.artifact_sha256 IS DISTINCT FROM p_pdf_sha256
   OR prior.source_revision_sha256 IS DISTINCT FROM p_source_revision_sha256
   OR prior.unit_snapshot_sha256 IS DISTINCT FROM units_sha
   OR prior.asset_id IS DISTINCT FROM (
    SELECT a.id FROM transcript_core.assets a
    WHERE a.workspace_id=workspace AND a.storage_bucket=obj.bucket_id AND a.storage_path=obj.name)
   OR prior.export_receipt_sha256 IS DISTINCT FROM receipt_sha
   OR prior.object_id IS DISTINCT FROM p_object OR prior.object_version IS DISTINCT FROM p_object_version
  THEN RAISE EXCEPTION 'conflicting written export replay' USING ERRCODE='23505'; END IF;
  RETURN jsonb_build_object('contractVersion','transcript_core_written_delivery_v1',
   'packageId',prior.package_id,'assetId',prior.asset_id,'alreadyExists',true);
 END IF;

 INSERT INTO transcript_core.assets(workspace_id,provenance_class,storage_bucket,storage_path,
  content_hash,mime_type,byte_size)
 VALUES(workspace,'written_export',obj.bucket_id,obj.name,p_pdf_sha256,'application/pdf',p_pdf_byte_size)
 ON CONFLICT(workspace_id,storage_bucket,storage_path) DO NOTHING;
 SELECT a.id INTO asset_id FROM transcript_core.assets a
 WHERE a.workspace_id=workspace AND a.storage_bucket=obj.bucket_id AND a.storage_path=obj.name
  AND a.provenance_class='written_export' AND a.content_hash=p_pdf_sha256
  AND a.mime_type='application/pdf' AND a.byte_size=p_pdf_byte_size FOR SHARE;
 IF asset_id IS NULL THEN RAISE EXCEPTION 'existing Storage asset conflicts with written PDF' USING ERRCODE='23505'; END IF;
 INSERT INTO transcript_core.written_delivery_packages_v1(
  operation_request_id,workspace_id,production_id,manuscript_revision_id,source_revision_sha256,
  unit_snapshot_sha256,asset_id,artifact_sha256,byte_size,object_id,object_version,
  export_receipt,export_receipt_sha256,readback_sha256)
 VALUES(p_request_id,workspace,p_production,p_revision,p_source_revision_sha256,units_sha,
  asset_id,p_pdf_sha256,p_pdf_byte_size,p_object,p_object_version,p_export_receipt,
  receipt_sha,p_readback_sha256)
 RETURNING package_id INTO v_package_id;
 INSERT INTO transcript_core.written_delivery_package_artifacts_v1(
  package_id,asset_id,artifact_role,artifact_sha256,byte_size,export_receipt_sha256,readback_sha256)
 VALUES(v_package_id,asset_id,'written_pdf',p_pdf_sha256,p_pdf_byte_size,receipt_sha,p_readback_sha256);
 RETURN jsonb_build_object('contractVersion','transcript_core_written_delivery_v1',
  'packageId',v_package_id,'assetId',asset_id,'exportReceiptSha256',receipt_sha,'alreadyExists',false);
END
$written_complete$;

CREATE FUNCTION transcript_core_callback_v1.private_complete_verified_written_export_v1(
 p_production uuid,p_revision uuid,p_object uuid,p_object_version text,
 p_source_revision_sha256 text,p_unit_snapshot_sha256 text,
 p_pdf_sha256 text,p_pdf_byte_size bigint,p_readback_sha256 text,
 p_export_receipt jsonb,p_request_id uuid
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path TO pg_catalog AS $private_written$
BEGIN
 IF session_user<>'transcript_core_private_callback_runtime_v1' THEN
  RAISE EXCEPTION 'dedicated private callback runtime required' USING ERRCODE='42501'; END IF;
 RETURN transcript_core.complete_verified_written_export_v1(
  p_production,p_revision,p_object,p_object_version,p_source_revision_sha256,
  p_unit_snapshot_sha256,p_pdf_sha256,p_pdf_byte_size,p_readback_sha256,
  p_export_receipt,p_request_id);
END
$private_written$;
REVOKE ALL ON FUNCTION transcript_core_callback_v1.private_complete_verified_written_export_v1(
 uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb,uuid)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1;
GRANT EXECUTE ON FUNCTION transcript_core_callback_v1.private_complete_verified_written_export_v1(
 uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb,uuid)
 TO transcript_core_private_callback_executor_v1;

-- One shared package-source view keeps downstream Radio consumers independent
-- of the audio package table for written PDF realizations.
CREATE VIEW titus.radio_verified_artifact_packages_v1 AS
 SELECT b.delivery_package_id AS package_id,b.asset_id,b.artifact_role,
  b.artifact_sha256,b.byte_size,b.source_master_sha256,b.export_receipt_sha256
 FROM transcript_core.delivery_package_artifacts b
 UNION ALL
 SELECT b.package_id,b.asset_id,b.artifact_role,b.artifact_sha256,b.byte_size,
  NULL::text AS source_master_sha256,b.export_receipt_sha256
 FROM transcript_core.written_delivery_package_artifacts_v1 b;
REVOKE ALL ON titus.radio_verified_artifact_packages_v1 FROM PUBLIC,anon,authenticated,service_role;

ALTER TABLE titus.radio_verified_artifact_admissions_v1
 ALTER COLUMN source_master_sha256 DROP NOT NULL,
 ADD COLUMN source_revision_sha256 text,
 ADD CONSTRAINT radio_written_revision_hash_shape_v1 CHECK (
  (artifact_role='listening_mp3' AND source_master_sha256 IS NOT NULL AND source_revision_sha256 IS NULL)
  OR (artifact_role='written_pdf' AND source_master_sha256 IS NULL
      AND source_revision_sha256~'^[0-9a-f]{64}$')
 ),
 ADD CONSTRAINT radio_written_package_fk_v1 FOREIGN KEY(written_delivery_package_id)
  REFERENCES transcript_core.written_delivery_packages_v1(package_id) ON DELETE RESTRICT;


-- Radio consumes the native PDF package only after the trusted callback
-- confirms its independent institutional Work/Expression/Manifestation map.
CREATE FUNCTION transcript_core_callback_v1.private_admit_radio_written_pdf_v1(
 p_ledger uuid,p_production uuid,p_revision uuid,
 p_work uuid,p_expression uuid,p_manifestation uuid,p_request_id uuid,
 p_object uuid,p_object_version text,p_source_revision_sha256 text,
 p_unit_snapshot_sha256 text,p_pdf_sha256 text,p_pdf_byte_size bigint,
 p_readback_sha256 text,p_export_receipt jsonb
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path TO pg_catalog AS $radio_written_callback$
DECLARE binding titus.radio_transcript_source_bindings_v1%ROWTYPE;
 native_receipt jsonb; package_id uuid; asset_id uuid; receipt_sha text;
 package transcript_core.written_delivery_packages_v1%ROWTYPE;
 admission titus.radio_verified_artifact_admissions_v1%ROWTYPE; verify_receipt jsonb;
BEGIN
 IF session_user<>'transcript_core_private_callback_runtime_v1' THEN
  RAISE EXCEPTION 'dedicated private callback runtime required' USING ERRCODE='42501'; END IF;
 IF p_ledger IS NULL OR p_production IS NULL OR p_revision IS NULL
  OR p_work IS NULL OR p_expression IS NULL OR p_manifestation IS NULL
  OR p_request_id IS NULL OR p_object IS NULL
  OR p_source_revision_sha256 !~ '^[0-9a-f]{64}$'
  OR p_unit_snapshot_sha256 !~ '^[0-9a-f]{64}$'
  OR p_pdf_sha256 !~ '^[0-9a-f]{64}$'
  OR p_readback_sha256 IS DISTINCT FROM p_pdf_sha256
 THEN RAISE EXCEPTION 'exact written Edition export admission required' USING ERRCODE='22023'; END IF;

 SELECT * INTO binding FROM titus.radio_transcript_source_bindings_v1 b
 WHERE b.ledger_id=p_ledger AND b.production_id=p_production
  AND b.manuscript_revision_id=p_revision AND b.work_id=p_work
  AND b.expression_id=p_expression AND b.manifestation_id=p_manifestation
 FOR SHARE;
 IF binding.binding_id IS NULL THEN
  RAISE EXCEPTION 'current institutional WEM source binding required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM wnph.historical_works w
 JOIN wnph.expressions e ON e.id=p_expression AND e.work_id=w.id
 JOIN wnph.expression_manifestations em ON em.expression_id=e.id AND em.manifestation_id=p_manifestation
 JOIN wnph.manifestations m ON m.id=p_manifestation AND m.status='established'
 WHERE w.id=p_work FOR SHARE OF w,e,em,m;
 IF NOT FOUND THEN RAISE EXCEPTION 'exact canonical WEM correspondence required' USING ERRCODE='42501'; END IF;

 native_receipt:=transcript_core_callback_v1.private_complete_verified_written_export_v1(
  p_production,p_revision,p_object,p_object_version,p_source_revision_sha256,
  p_unit_snapshot_sha256,p_pdf_sha256,p_pdf_byte_size,p_readback_sha256,
  p_export_receipt,p_request_id);
 package_id:=(native_receipt->>'packageId')::uuid;
 asset_id:=(native_receipt->>'assetId')::uuid;
 IF package_id IS NULL OR asset_id IS NULL THEN
  RAISE EXCEPTION 'native Transcript Core written package missing' USING ERRCODE='23514'; END IF;
 SELECT * INTO STRICT package FROM transcript_core.written_delivery_packages_v1 p
 WHERE p.package_id=package_id AND p.production_id=p_production
  AND p.manuscript_revision_id=p_revision AND p.asset_id=asset_id
  AND p.source_revision_sha256=p_source_revision_sha256
  AND p.unit_snapshot_sha256=p_unit_snapshot_sha256
  AND p.artifact_sha256=p_pdf_sha256 AND p.readback_sha256=p_pdf_sha256
  AND p.export_receipt_sha256=native_receipt->>'exportReceiptSha256'
 FOR SHARE;
 PERFORM 1 FROM transcript_core.written_delivery_package_artifacts_v1 a
 JOIN transcript_core.assets x ON x.id=a.asset_id
 WHERE a.package_id=package_id AND a.asset_id=asset_id
  AND a.artifact_role='written_pdf' AND a.artifact_sha256=p_pdf_sha256
  AND a.readback_sha256=p_pdf_sha256 AND a.byte_size=p_pdf_byte_size
  AND x.workspace_id=package.workspace_id AND x.provenance_class='written_export'
  AND x.storage_bucket='transcript-core-generated-renders'
  AND x.content_hash=p_pdf_sha256 AND x.mime_type='application/pdf'
  AND x.byte_size=p_pdf_byte_size
 FOR SHARE OF a,x;
 IF NOT FOUND THEN RAISE EXCEPTION 'native written PDF asset correspondence required' USING ERRCODE='23514'; END IF;

 receipt_sha:=encode(sha256(convert_to(native_receipt::text,'UTF8')),'hex');
 verify_receipt:=jsonb_build_object('contractVersion','titus_radio_written_artifact_verified_v1',
  'sourceBindingId',binding.binding_id,'writtenPackageId',package_id,'assetId',asset_id,
  'workId',p_work,'expressionId',p_expression,'manifestationId',p_manifestation,
  'sourceRevisionSha256',p_source_revision_sha256,'unitSnapshotSha256',p_unit_snapshot_sha256,
  'artifactSha256',p_pdf_sha256,'byteSize',p_pdf_byte_size,'readbackSha256',p_readback_sha256,
  'exportReceiptSha256',package.export_receipt_sha256,'nativeReceiptSha256',receipt_sha,
  'publication_approved',false);
 SELECT * INTO admission FROM titus.radio_verified_artifact_admissions_v1 a
 WHERE a.admission_key='radio-written-request:'||p_request_id::text;
 IF admission.admission_id IS NOT NULL THEN
  IF admission.work_id IS DISTINCT FROM p_work
   OR admission.expression_id IS DISTINCT FROM p_expression
   OR admission.manifestation_id IS DISTINCT FROM p_manifestation
   OR admission.written_delivery_package_id IS DISTINCT FROM package_id
   OR admission.asset_id IS DISTINCT FROM asset_id
   OR admission.artifact_sha256 IS DISTINCT FROM p_pdf_sha256
   OR admission.source_revision_sha256 IS DISTINCT FROM p_source_revision_sha256
   OR admission.export_receipt_sha256 IS DISTINCT FROM package.export_receipt_sha256
   OR admission.readback_sha256 IS DISTINCT FROM p_readback_sha256
   OR admission.verification_receipt_sha256 IS DISTINCT FROM encode(sha256(convert_to(verify_receipt::text,'UTF8')),'hex')
  THEN RAISE EXCEPTION 'conflicting written artifact replay' USING ERRCODE='23505'; END IF;
  RETURN jsonb_build_object('contractVersion','titus_radio_verified_artifact_admission_v1',
   'admissionId',admission.admission_id,'alreadyExists',true,'publication_approved',false);
 END IF;
 INSERT INTO titus.radio_verified_artifact_admissions_v1(
  admission_key,work_id,expression_id,manifestation_id,delivery_package_id,
  written_delivery_package_id,asset_id,artifact_role,artifact_sha256,byte_size,
  source_master_sha256,source_revision_sha256,export_receipt_sha256,readback_sha256,
  verification_receipt_sha256,verified_at,source_job_id,source_job_attempt,
  source_worker_id,source_assignment_revision,completion_receipt_sha256)
 VALUES('radio-written-request:'||p_request_id::text,p_work,p_expression,p_manifestation,
  NULL,package_id,asset_id,'written_pdf',p_pdf_sha256,p_pdf_byte_size,NULL,
  p_source_revision_sha256,package.export_receipt_sha256,p_readback_sha256,
  encode(sha256(convert_to(verify_receipt::text,'UTF8')),'hex'),clock_timestamp(),
  NULL,NULL,NULL,NULL,NULL)
 RETURNING * INTO admission;
 RETURN jsonb_build_object('contractVersion','titus_radio_verified_artifact_admission_v1',
  'admissionId',admission.admission_id,'alreadyExists',false,'publication_approved',false);
END
$radio_written_callback$;
REVOKE ALL ON FUNCTION transcript_core_callback_v1.private_admit_radio_written_pdf_v1(
 uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1;
GRANT EXECUTE ON FUNCTION transcript_core_callback_v1.private_admit_radio_written_pdf_v1(
 uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb)
 TO transcript_core_private_callback_executor_v1;

  OR coalesce(claims->>'exp','') !~ '^[0-9]{1,12} (
 package_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 operation_request_id uuid NOT NULL,
 workspace_id uuid NOT NULL REFERENCES transcript_core.workspaces(id) ON DELETE RESTRICT,
 production_id uuid NOT NULL REFERENCES transcript_core.productions(id) ON DELETE RESTRICT,
 manuscript_revision_id uuid NOT NULL REFERENCES transcript_core.manuscript_revisions(id) ON DELETE RESTRICT,
 source_revision_sha256 text NOT NULL CHECK(source_revision_sha256~'^[0-9a-f]{64}$'),
 unit_snapshot_sha256 text NOT NULL CHECK(unit_snapshot_sha256~'^[0-9a-f]{64}$'),
 asset_id uuid NOT NULL REFERENCES transcript_core.assets(id) ON DELETE RESTRICT,
 artifact_sha256 text NOT NULL CHECK(artifact_sha256~'^[0-9a-f]{64}$'),
 byte_size bigint NOT NULL CHECK(byte_size BETWEEN 1 AND 536870912),
 object_id uuid NOT NULL,
 object_version text NOT NULL CHECK(length(object_version) BETWEEN 1 AND 200),
 export_receipt jsonb NOT NULL CHECK(jsonb_typeof(export_receipt)='object'),
 export_receipt_sha256 text NOT NULL CHECK(export_receipt_sha256~'^[0-9a-f]{64}$'),
 readback_sha256 text NOT NULL CHECK(readback_sha256~'^[0-9a-f]{64}$'),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 CHECK(artifact_sha256=readback_sha256),
 UNIQUE(production_id,manuscript_revision_id,artifact_sha256),
 UNIQUE(production_id,manuscript_revision_id,operation_request_id)
);
CREATE TABLE transcript_core.written_delivery_package_artifacts_v1 (
 package_id uuid NOT NULL REFERENCES transcript_core.written_delivery_packages_v1(package_id) ON DELETE RESTRICT,
 asset_id uuid NOT NULL REFERENCES transcript_core.assets(id) ON DELETE RESTRICT,
 artifact_role text NOT NULL CHECK(artifact_role='written_pdf'),
 artifact_sha256 text NOT NULL CHECK(artifact_sha256~'^[0-9a-f]{64}$'),
 byte_size bigint NOT NULL CHECK(byte_size BETWEEN 1 AND 536870912),
 export_receipt_sha256 text NOT NULL CHECK(export_receipt_sha256~'^[0-9a-f]{64}$'),
 readback_sha256 text NOT NULL CHECK(readback_sha256~'^[0-9a-f]{64}$'),
 PRIMARY KEY(package_id,artifact_role),
 UNIQUE(asset_id),
 CHECK(artifact_sha256=readback_sha256)
);
ALTER TABLE transcript_core.written_delivery_packages_v1 ENABLE ROW LEVEL SECURITY;
ALTER TABLE transcript_core.written_delivery_package_artifacts_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON transcript_core.written_delivery_packages_v1,
 transcript_core.written_delivery_package_artifacts_v1 FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION transcript_core.reject_written_delivery_mutation_v1()
RETURNS trigger LANGUAGE plpgsql SET search_path TO pg_catalog AS $written_immutable$
BEGIN
 RAISE EXCEPTION 'native written export receipts are immutable' USING ERRCODE='55000';
END
$written_immutable$;
CREATE TRIGGER written_delivery_package_immutable_v1
 BEFORE UPDATE OR DELETE ON transcript_core.written_delivery_packages_v1
 FOR EACH ROW EXECUTE FUNCTION transcript_core.reject_written_delivery_mutation_v1();
CREATE TRIGGER written_delivery_artifact_immutable_v1
 BEFORE UPDATE OR DELETE ON transcript_core.written_delivery_package_artifacts_v1
 FOR EACH ROW EXECUTE FUNCTION transcript_core.reject_written_delivery_mutation_v1();
REVOKE ALL ON FUNCTION transcript_core.reject_written_delivery_mutation_v1()
 FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION transcript_core.complete_verified_written_export_v1(
 p_production uuid,p_revision uuid,p_object uuid,p_object_version text,
 p_source_revision_sha256 text,p_unit_snapshot_sha256 text,
 p_pdf_sha256 text,p_pdf_byte_size bigint,p_readback_sha256 text,
 p_export_receipt jsonb,p_request_id uuid
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER
SET search_path TO pg_catalog AS $written_complete$
DECLARE uid uuid; claims jsonb; sid uuid; exp_epoch bigint; workspace uuid;
 source_asset transcript_core.assets%ROWTYPE; revision transcript_core.manuscript_revisions%ROWTYPE;
 obj storage.objects%ROWTYPE; asset_id uuid; units_sha text; receipt_sha text; v_package_id uuid;
 prior transcript_core.written_delivery_packages_v1%ROWTYPE; package_id uuid;
BEGIN
 IF p_production IS NULL OR p_revision IS NULL OR p_object IS NULL
  OR p_request_id IS NULL OR p_source_revision_sha256 !~ '^[0-9a-f]{64}$'
  OR p_unit_snapshot_sha256 !~ '^[0-9a-f]{64}$'
  OR p_pdf_sha256 !~ '^[0-9a-f]{64}$' OR p_readback_sha256 IS DISTINCT FROM p_pdf_sha256
  OR p_pdf_byte_size IS NULL OR p_pdf_byte_size NOT BETWEEN 1 AND 536870912
  OR jsonb_typeof(p_export_receipt) IS DISTINCT FROM 'object'
  OR p_export_receipt->'publication_approved' IS DISTINCT FROM 'false'::jsonb
 THEN RAISE EXCEPTION 'exact private written export evidence required' USING ERRCODE='22023'; END IF;

 uid:=auth.uid(); claims:=auth.jwt();
 IF uid IS NULL OR claims->>'role' IS DISTINCT FROM 'authenticated'
  OR coalesce(claims->>'is_anonymous','true')<>'false'
  OR coalesce(claims->>'session_id','') !~ '^[a-f0-9-]{36}$'
  OR coalesce(claims->>'exp','') !~ '^[0-9]{1,12}$'
 THEN RAISE EXCEPTION 'current signed manuscript session required' USING ERRCODE='42501'; END IF;
 sid:=(claims->>'session_id')::uuid; exp_epoch:=(claims->>'exp')::bigint;
 IF exp_epoch<=extract(epoch FROM clock_timestamp()) THEN
  RAISE EXCEPTION 'current signed manuscript session required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM auth.users u JOIN auth.sessions s ON s.user_id=u.id
 WHERE u.id=uid AND s.id=sid AND u.deleted_at IS NULL
  AND u.email_confirmed_at IS NOT NULL
  AND (u.banned_until IS NULL OR u.banned_until<=clock_timestamp())
  AND (s.not_after IS NULL OR s.not_after>clock_timestamp()) FOR SHARE OF u,s;
 IF NOT FOUND THEN RAISE EXCEPTION 'current signed manuscript session required' USING ERRCODE='42501'; END IF;

 SELECT p.workspace_id INTO workspace FROM transcript_core.productions p
 WHERE p.id=p_production AND p.status<>'archived' FOR UPDATE;
 IF workspace IS NULL THEN RAISE EXCEPTION 'current manuscript production required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM transcript_core.workspace_memberships m
 WHERE m.workspace_id=workspace AND m.user_id=uid AND m.role IN ('owner','editor') FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'current manuscript editor required' USING ERRCODE='42501'; END IF;
 SELECT mr.* INTO revision FROM transcript_core.manuscript_revisions mr
 JOIN transcript_core.production_sources ps ON ps.production_id=p_production
  AND ps.manuscript_revision_id=mr.id AND ps.script_revision_id IS NULL
 JOIN transcript_core.manuscript_documents md ON md.id=mr.manuscript_document_id
 WHERE mr.id=p_revision AND md.workspace_id=workspace
  AND mr.content_hash=p_source_revision_sha256 FOR SHARE OF mr,ps,md;
 IF revision.id IS NULL THEN RAISE EXCEPTION 'selected native manuscript revision changed' USING ERRCODE='23514'; END IF;
 SELECT a.* INTO source_asset FROM transcript_core.assets a
 WHERE a.id=revision.source_asset_id AND a.workspace_id=workspace
  AND a.provenance_class='manuscript_source'
  AND a.storage_bucket='transcript-core-script-sources' FOR SHARE;
 IF source_asset.id IS NULL THEN RAISE EXCEPTION 'native manuscript source asset unavailable' USING ERRCODE='23514'; END IF;

 SELECT encode(sha256(convert_to(coalesce(jsonb_agg(jsonb_build_object(
   'sequence',n.sequence,'kind',n.unit_kind,'chapterKey',n.chapter_key,
   'chapterTitle',n.chapter_title,'povKey',n.pov_key,'povDisplayName',n.pov_display_name,
   'text',n.text,'sourceAnchor',n.source_anchor) ORDER BY n.sequence)::text,'[]'),'UTF8')),'hex')
 INTO units_sha FROM transcript_core.narration_units n
 WHERE n.manuscript_revision_id=p_revision;
 IF units_sha IS DISTINCT FROM p_unit_snapshot_sha256 THEN
  RAISE EXCEPTION 'native written export does not match ordered manuscript units' USING ERRCODE='23514'; END IF;
 obj:=transcript_core.require_verified_written_object_v1(workspace,p_object,p_object_version,p_pdf_byte_size);
 receipt_sha:=encode(sha256(convert_to(p_export_receipt::text,'UTF8')),'hex');
 IF p_export_receipt->>'productionId' IS DISTINCT FROM p_production::text
  OR p_export_receipt->>'manuscriptRevisionId' IS DISTINCT FROM p_revision::text
  OR p_export_receipt->>'sourceRevisionSha256' IS DISTINCT FROM p_source_revision_sha256
  OR p_export_receipt->>'unitSnapshotSha256' IS DISTINCT FROM units_sha
  OR p_export_receipt->>'pdfSha256' IS DISTINCT FROM p_pdf_sha256
  OR p_export_receipt->>'byteSize' IS DISTINCT FROM p_pdf_byte_size::text
  OR p_export_receipt->>'objectId' IS DISTINCT FROM p_object::text
  OR p_export_receipt->>'objectVersion' IS DISTINCT FROM p_object_version
 THEN RAISE EXCEPTION 'written export receipt identity mismatch' USING ERRCODE='23514'; END IF;
 SELECT * INTO prior FROM transcript_core.written_delivery_packages_v1
 WHERE production_id=p_production AND manuscript_revision_id=p_revision
  AND operation_request_id=p_request_id;
 IF prior.package_id IS NOT NULL THEN
  IF prior.artifact_sha256 IS DISTINCT FROM p_pdf_sha256
   OR prior.source_revision_sha256 IS DISTINCT FROM p_source_revision_sha256
   OR prior.unit_snapshot_sha256 IS DISTINCT FROM units_sha
   OR prior.asset_id IS DISTINCT FROM (
    SELECT a.id FROM transcript_core.assets a
    WHERE a.workspace_id=workspace AND a.storage_bucket=obj.bucket_id AND a.storage_path=obj.name)
   OR prior.export_receipt_sha256 IS DISTINCT FROM receipt_sha
   OR prior.object_id IS DISTINCT FROM p_object OR prior.object_version IS DISTINCT FROM p_object_version
  THEN RAISE EXCEPTION 'conflicting written export replay' USING ERRCODE='23505'; END IF;
  RETURN jsonb_build_object('contractVersion','transcript_core_written_delivery_v1',
   'packageId',prior.package_id,'assetId',prior.asset_id,'alreadyExists',true);
 END IF;

 INSERT INTO transcript_core.assets(workspace_id,provenance_class,storage_bucket,storage_path,
  content_hash,mime_type,byte_size)
 VALUES(workspace,'written_export',obj.bucket_id,obj.name,p_pdf_sha256,'application/pdf',p_pdf_byte_size)
 ON CONFLICT(workspace_id,storage_bucket,storage_path) DO NOTHING;
 SELECT a.id INTO asset_id FROM transcript_core.assets a
 WHERE a.workspace_id=workspace AND a.storage_bucket=obj.bucket_id AND a.storage_path=obj.name
  AND a.provenance_class='written_export' AND a.content_hash=p_pdf_sha256
  AND a.mime_type='application/pdf' AND a.byte_size=p_pdf_byte_size FOR SHARE;
 IF asset_id IS NULL THEN RAISE EXCEPTION 'existing Storage asset conflicts with written PDF' USING ERRCODE='23505'; END IF;
 INSERT INTO transcript_core.written_delivery_packages_v1(
  operation_request_id,workspace_id,production_id,manuscript_revision_id,source_revision_sha256,
  unit_snapshot_sha256,asset_id,artifact_sha256,byte_size,object_id,object_version,
  export_receipt,export_receipt_sha256,readback_sha256)
 VALUES(p_request_id,workspace,p_production,p_revision,p_source_revision_sha256,units_sha,
  asset_id,p_pdf_sha256,p_pdf_byte_size,p_object,p_object_version,p_export_receipt,
  receipt_sha,p_readback_sha256)
 RETURNING package_id INTO v_package_id;
 INSERT INTO transcript_core.written_delivery_package_artifacts_v1(
  package_id,asset_id,artifact_role,artifact_sha256,byte_size,export_receipt_sha256,readback_sha256)
 VALUES(v_package_id,asset_id,'written_pdf',p_pdf_sha256,p_pdf_byte_size,receipt_sha,p_readback_sha256);
 RETURN jsonb_build_object('contractVersion','transcript_core_written_delivery_v1',
  'packageId',v_package_id,'assetId',asset_id,'exportReceiptSha256',receipt_sha,'alreadyExists',false);
END
$written_complete$;

CREATE FUNCTION transcript_core_callback_v1.private_complete_verified_written_export_v1(
 p_production uuid,p_revision uuid,p_object uuid,p_object_version text,
 p_source_revision_sha256 text,p_unit_snapshot_sha256 text,
 p_pdf_sha256 text,p_pdf_byte_size bigint,p_readback_sha256 text,
 p_export_receipt jsonb,p_request_id uuid
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path TO pg_catalog AS $private_written$
BEGIN
 IF session_user<>'transcript_core_private_callback_runtime_v1' THEN
  RAISE EXCEPTION 'dedicated private callback runtime required' USING ERRCODE='42501'; END IF;
 RETURN transcript_core.complete_verified_written_export_v1(
  p_production,p_revision,p_object,p_object_version,p_source_revision_sha256,
  p_unit_snapshot_sha256,p_pdf_sha256,p_pdf_byte_size,p_readback_sha256,
  p_export_receipt,p_request_id);
END
$private_written$;
REVOKE ALL ON FUNCTION transcript_core_callback_v1.private_complete_verified_written_export_v1(
 uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb,uuid)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1;
GRANT EXECUTE ON FUNCTION transcript_core_callback_v1.private_complete_verified_written_export_v1(
 uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb,uuid)
 TO transcript_core_private_callback_executor_v1;

-- One shared package-source view keeps downstream Radio consumers independent
-- of the audio package table for written PDF realizations.
CREATE VIEW titus.radio_verified_artifact_packages_v1 AS
 SELECT b.delivery_package_id AS package_id,b.asset_id,b.artifact_role,
  b.artifact_sha256,b.byte_size,b.source_master_sha256,b.export_receipt_sha256
 FROM transcript_core.delivery_package_artifacts b
 UNION ALL
 SELECT b.package_id,b.asset_id,b.artifact_role,b.artifact_sha256,b.byte_size,
  NULL::text AS source_master_sha256,b.export_receipt_sha256
 FROM transcript_core.written_delivery_package_artifacts_v1 b;
REVOKE ALL ON titus.radio_verified_artifact_packages_v1 FROM PUBLIC,anon,authenticated,service_role;

ALTER TABLE titus.radio_verified_artifact_admissions_v1
 ALTER COLUMN source_master_sha256 DROP NOT NULL,
 ADD COLUMN source_revision_sha256 text,
 ADD CONSTRAINT radio_written_revision_hash_shape_v1 CHECK (
  (artifact_role='listening_mp3' AND source_master_sha256 IS NOT NULL AND source_revision_sha256 IS NULL)
  OR (artifact_role='written_pdf' AND source_master_sha256 IS NULL
      AND source_revision_sha256~'^[0-9a-f]{64}$')
 ),
 ADD CONSTRAINT radio_written_package_fk_v1 FOREIGN KEY(written_delivery_package_id)
  REFERENCES transcript_core.written_delivery_packages_v1(package_id) ON DELETE RESTRICT;


-- Radio consumes the native PDF package only after the trusted callback
-- confirms its independent institutional Work/Expression/Manifestation map.
CREATE FUNCTION transcript_core_callback_v1.private_admit_radio_written_pdf_v1(
 p_ledger uuid,p_production uuid,p_revision uuid,
 p_work uuid,p_expression uuid,p_manifestation uuid,p_request_id uuid,
 p_object uuid,p_object_version text,p_source_revision_sha256 text,
 p_unit_snapshot_sha256 text,p_pdf_sha256 text,p_pdf_byte_size bigint,
 p_readback_sha256 text,p_export_receipt jsonb
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path TO pg_catalog AS $radio_written_callback$
DECLARE binding titus.radio_transcript_source_bindings_v1%ROWTYPE;
 native_receipt jsonb; package_id uuid; asset_id uuid; receipt_sha text;
 package transcript_core.written_delivery_packages_v1%ROWTYPE;
 admission titus.radio_verified_artifact_admissions_v1%ROWTYPE; verify_receipt jsonb;
BEGIN
 IF session_user<>'transcript_core_private_callback_runtime_v1' THEN
  RAISE EXCEPTION 'dedicated private callback runtime required' USING ERRCODE='42501'; END IF;
 IF p_ledger IS NULL OR p_production IS NULL OR p_revision IS NULL
  OR p_work IS NULL OR p_expression IS NULL OR p_manifestation IS NULL
  OR p_request_id IS NULL OR p_object IS NULL
  OR p_source_revision_sha256 !~ '^[0-9a-f]{64}$'
  OR p_unit_snapshot_sha256 !~ '^[0-9a-f]{64}$'
  OR p_pdf_sha256 !~ '^[0-9a-f]{64}$'
  OR p_readback_sha256 IS DISTINCT FROM p_pdf_sha256
 THEN RAISE EXCEPTION 'exact written Edition export admission required' USING ERRCODE='22023'; END IF;

 SELECT * INTO binding FROM titus.radio_transcript_source_bindings_v1 b
 WHERE b.ledger_id=p_ledger AND b.production_id=p_production
  AND b.manuscript_revision_id=p_revision AND b.work_id=p_work
  AND b.expression_id=p_expression AND b.manifestation_id=p_manifestation
 FOR SHARE;
 IF binding.binding_id IS NULL THEN
  RAISE EXCEPTION 'current institutional WEM source binding required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM wnph.historical_works w
 JOIN wnph.expressions e ON e.id=p_expression AND e.work_id=w.id
 JOIN wnph.expression_manifestations em ON em.expression_id=e.id AND em.manifestation_id=p_manifestation
 JOIN wnph.manifestations m ON m.id=p_manifestation AND m.status='established'
 WHERE w.id=p_work FOR SHARE OF w,e,em,m;
 IF NOT FOUND THEN RAISE EXCEPTION 'exact canonical WEM correspondence required' USING ERRCODE='42501'; END IF;

 native_receipt:=transcript_core_callback_v1.private_complete_verified_written_export_v1(
  p_production,p_revision,p_object,p_object_version,p_source_revision_sha256,
  p_unit_snapshot_sha256,p_pdf_sha256,p_pdf_byte_size,p_readback_sha256,
  p_export_receipt,p_request_id);
 package_id:=(native_receipt->>'packageId')::uuid;
 asset_id:=(native_receipt->>'assetId')::uuid;
 IF package_id IS NULL OR asset_id IS NULL THEN
  RAISE EXCEPTION 'native Transcript Core written package missing' USING ERRCODE='23514'; END IF;
 SELECT * INTO STRICT package FROM transcript_core.written_delivery_packages_v1 p
 WHERE p.package_id=package_id AND p.production_id=p_production
  AND p.manuscript_revision_id=p_revision AND p.asset_id=asset_id
  AND p.source_revision_sha256=p_source_revision_sha256
  AND p.unit_snapshot_sha256=p_unit_snapshot_sha256
  AND p.artifact_sha256=p_pdf_sha256 AND p.readback_sha256=p_pdf_sha256
  AND p.export_receipt_sha256=native_receipt->>'exportReceiptSha256'
 FOR SHARE;
 PERFORM 1 FROM transcript_core.written_delivery_package_artifacts_v1 a
 JOIN transcript_core.assets x ON x.id=a.asset_id
 WHERE a.package_id=package_id AND a.asset_id=asset_id
  AND a.artifact_role='written_pdf' AND a.artifact_sha256=p_pdf_sha256
  AND a.readback_sha256=p_pdf_sha256 AND a.byte_size=p_pdf_byte_size
  AND x.workspace_id=package.workspace_id AND x.provenance_class='written_export'
  AND x.storage_bucket='transcript-core-generated-renders'
  AND x.content_hash=p_pdf_sha256 AND x.mime_type='application/pdf'
  AND x.byte_size=p_pdf_byte_size
 FOR SHARE OF a,x;
 IF NOT FOUND THEN RAISE EXCEPTION 'native written PDF asset correspondence required' USING ERRCODE='23514'; END IF;

 receipt_sha:=encode(sha256(convert_to(native_receipt::text,'UTF8')),'hex');
 verify_receipt:=jsonb_build_object('contractVersion','titus_radio_written_artifact_verified_v1',
  'sourceBindingId',binding.binding_id,'writtenPackageId',package_id,'assetId',asset_id,
  'workId',p_work,'expressionId',p_expression,'manifestationId',p_manifestation,
  'sourceRevisionSha256',p_source_revision_sha256,'unitSnapshotSha256',p_unit_snapshot_sha256,
  'artifactSha256',p_pdf_sha256,'byteSize',p_pdf_byte_size,'readbackSha256',p_readback_sha256,
  'exportReceiptSha256',package.export_receipt_sha256,'nativeReceiptSha256',receipt_sha,
  'publication_approved',false);
 SELECT * INTO admission FROM titus.radio_verified_artifact_admissions_v1 a
 WHERE a.admission_key='radio-written-request:'||p_request_id::text;
 IF admission.admission_id IS NOT NULL THEN
  IF admission.work_id IS DISTINCT FROM p_work
   OR admission.expression_id IS DISTINCT FROM p_expression
   OR admission.manifestation_id IS DISTINCT FROM p_manifestation
   OR admission.written_delivery_package_id IS DISTINCT FROM package_id
   OR admission.asset_id IS DISTINCT FROM asset_id
   OR admission.artifact_sha256 IS DISTINCT FROM p_pdf_sha256
   OR admission.source_revision_sha256 IS DISTINCT FROM p_source_revision_sha256
   OR admission.export_receipt_sha256 IS DISTINCT FROM package.export_receipt_sha256
   OR admission.readback_sha256 IS DISTINCT FROM p_readback_sha256
   OR admission.verification_receipt_sha256 IS DISTINCT FROM encode(sha256(convert_to(verify_receipt::text,'UTF8')),'hex')
  THEN RAISE EXCEPTION 'conflicting written artifact replay' USING ERRCODE='23505'; END IF;
  RETURN jsonb_build_object('contractVersion','titus_radio_verified_artifact_admission_v1',
   'admissionId',admission.admission_id,'alreadyExists',true,'publication_approved',false);
 END IF;
 INSERT INTO titus.radio_verified_artifact_admissions_v1(
  admission_key,work_id,expression_id,manifestation_id,delivery_package_id,
  written_delivery_package_id,asset_id,artifact_role,artifact_sha256,byte_size,
  source_master_sha256,source_revision_sha256,export_receipt_sha256,readback_sha256,
  verification_receipt_sha256,verified_at,source_job_id,source_job_attempt,
  source_worker_id,source_assignment_revision,completion_receipt_sha256)
 VALUES('radio-written-request:'||p_request_id::text,p_work,p_expression,p_manifestation,
  NULL,package_id,asset_id,'written_pdf',p_pdf_sha256,p_pdf_byte_size,NULL,
  p_source_revision_sha256,package.export_receipt_sha256,p_readback_sha256,
  encode(sha256(convert_to(verify_receipt::text,'UTF8')),'hex'),clock_timestamp(),
  NULL,NULL,NULL,NULL,NULL)
 RETURNING * INTO admission;
 RETURN jsonb_build_object('contractVersion','titus_radio_verified_artifact_admission_v1',
  'admissionId',admission.admission_id,'alreadyExists',false,'publication_approved',false);
END
$radio_written_callback$;
REVOKE ALL ON FUNCTION transcript_core_callback_v1.private_admit_radio_written_pdf_v1(
 uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1;
GRANT EXECUTE ON FUNCTION transcript_core_callback_v1.private_admit_radio_written_pdf_v1(
 uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb)
 TO transcript_core_private_callback_executor_v1;

  OR (claims->>'exp')::bigint<=extract(epoch FROM statement_timestamp()) THEN RETURN false; END IF;
 sid:=(claims->>'session_id')::uuid;
 w:=split_part(p_name,'/',1)::uuid; p:=split_part(p_name,'/',2)::uuid;
 RETURN EXISTS(
  SELECT 1 FROM auth.users u JOIN auth.sessions s ON s.user_id=u.id
  JOIN transcript_core.workspace_memberships wm ON wm.user_id=u.id
  JOIN transcript_core.productions pr ON pr.id=p AND pr.workspace_id=wm.workspace_id
  JOIN transcript_core.production_sources ps ON ps.production_id=pr.id
  JOIN transcript_core.manuscript_revisions mr ON mr.id=ps.manuscript_revision_id
  JOIN transcript_core.manuscript_documents md ON md.id=mr.manuscript_document_id
  JOIN transcript_core.assets source ON source.id=mr.source_asset_id
  JOIN storage.buckets b ON b.id=p_bucket AND b.public IS FALSE
  WHERE u.id=uid AND u.deleted_at IS NULL AND u.email_confirmed_at IS NOT NULL
   AND (u.banned_until IS NULL OR u.banned_until<=statement_timestamp())
   AND s.id=sid AND (s.not_after IS NULL OR s.not_after>statement_timestamp())
   AND wm.workspace_id=w AND wm.role IN ('owner','editor') AND pr.status<>'archived'
   AND ps.script_revision_id IS NULL AND md.workspace_id=w
   AND source.workspace_id=w AND source.provenance_class='manuscript_source'
   AND source.storage_bucket='transcript-core-script-sources'
 );
END
$written_upload$;
REVOKE ALL ON FUNCTION transcript_core.written_render_storage_authorized_self_v1(text,text)
 FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION transcript_core.written_render_storage_authorized_self_v1(text,text)
 TO authenticated;

CREATE POLICY transcript_core_written_render_insert_v1 ON storage.objects
 FOR INSERT TO authenticated WITH CHECK (
  transcript_core.written_render_storage_authorized_self_v1(bucket_id,name));
CREATE POLICY transcript_core_written_render_read_guard_v1 ON storage.objects
 AS RESTRICTIVE FOR SELECT TO authenticated USING (
  bucket_id IS DISTINCT FROM 'transcript-core-generated-renders'
  OR split_part(name,'/',3) IS DISTINCT FROM 'written'
  OR transcript_core.written_render_storage_authorized_self_v1(bucket_id,name));
CREATE POLICY transcript_core_written_render_update_guard_v1 ON storage.objects
 AS RESTRICTIVE FOR UPDATE TO authenticated USING (
  bucket_id IS DISTINCT FROM 'transcript-core-generated-renders'
  OR split_part(name,'/',3) IS DISTINCT FROM 'written')
 WITH CHECK (
  bucket_id IS DISTINCT FROM 'transcript-core-generated-renders'
  OR split_part(name,'/',3) IS DISTINCT FROM 'written');
CREATE POLICY transcript_core_written_render_delete_guard_v1 ON storage.objects
 AS RESTRICTIVE FOR DELETE TO authenticated USING (
  bucket_id IS DISTINCT FROM 'transcript-core-generated-renders'
  OR split_part(name,'/',3) IS DISTINCT FROM 'written');

CREATE TABLE transcript_core.written_delivery_packages_v1 (
 package_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 operation_request_id uuid NOT NULL,
 workspace_id uuid NOT NULL REFERENCES transcript_core.workspaces(id) ON DELETE RESTRICT,
 production_id uuid NOT NULL REFERENCES transcript_core.productions(id) ON DELETE RESTRICT,
 manuscript_revision_id uuid NOT NULL REFERENCES transcript_core.manuscript_revisions(id) ON DELETE RESTRICT,
 source_revision_sha256 text NOT NULL CHECK(source_revision_sha256~'^[0-9a-f]{64}$'),
 unit_snapshot_sha256 text NOT NULL CHECK(unit_snapshot_sha256~'^[0-9a-f]{64}$'),
 asset_id uuid NOT NULL REFERENCES transcript_core.assets(id) ON DELETE RESTRICT,
 artifact_sha256 text NOT NULL CHECK(artifact_sha256~'^[0-9a-f]{64}$'),
 byte_size bigint NOT NULL CHECK(byte_size BETWEEN 1 AND 536870912),
 object_id uuid NOT NULL,
 object_version text NOT NULL CHECK(length(object_version) BETWEEN 1 AND 200),
 export_receipt jsonb NOT NULL CHECK(jsonb_typeof(export_receipt)='object'),
 export_receipt_sha256 text NOT NULL CHECK(export_receipt_sha256~'^[0-9a-f]{64}$'),
 readback_sha256 text NOT NULL CHECK(readback_sha256~'^[0-9a-f]{64}$'),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 CHECK(artifact_sha256=readback_sha256),
 UNIQUE(production_id,manuscript_revision_id,artifact_sha256),
 UNIQUE(production_id,manuscript_revision_id,operation_request_id)
);
CREATE TABLE transcript_core.written_delivery_package_artifacts_v1 (
 package_id uuid NOT NULL REFERENCES transcript_core.written_delivery_packages_v1(package_id) ON DELETE RESTRICT,
 asset_id uuid NOT NULL REFERENCES transcript_core.assets(id) ON DELETE RESTRICT,
 artifact_role text NOT NULL CHECK(artifact_role='written_pdf'),
 artifact_sha256 text NOT NULL CHECK(artifact_sha256~'^[0-9a-f]{64}$'),
 byte_size bigint NOT NULL CHECK(byte_size BETWEEN 1 AND 536870912),
 export_receipt_sha256 text NOT NULL CHECK(export_receipt_sha256~'^[0-9a-f]{64}$'),
 readback_sha256 text NOT NULL CHECK(readback_sha256~'^[0-9a-f]{64}$'),
 PRIMARY KEY(package_id,artifact_role),
 UNIQUE(asset_id),
 CHECK(artifact_sha256=readback_sha256)
);
ALTER TABLE transcript_core.written_delivery_packages_v1 ENABLE ROW LEVEL SECURITY;
ALTER TABLE transcript_core.written_delivery_package_artifacts_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON transcript_core.written_delivery_packages_v1,
 transcript_core.written_delivery_package_artifacts_v1 FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION transcript_core.reject_written_delivery_mutation_v1()
RETURNS trigger LANGUAGE plpgsql SET search_path TO pg_catalog AS $written_immutable$
BEGIN
 RAISE EXCEPTION 'native written export receipts are immutable' USING ERRCODE='55000';
END
$written_immutable$;
CREATE TRIGGER written_delivery_package_immutable_v1
 BEFORE UPDATE OR DELETE ON transcript_core.written_delivery_packages_v1
 FOR EACH ROW EXECUTE FUNCTION transcript_core.reject_written_delivery_mutation_v1();
CREATE TRIGGER written_delivery_artifact_immutable_v1
 BEFORE UPDATE OR DELETE ON transcript_core.written_delivery_package_artifacts_v1
 FOR EACH ROW EXECUTE FUNCTION transcript_core.reject_written_delivery_mutation_v1();
REVOKE ALL ON FUNCTION transcript_core.reject_written_delivery_mutation_v1()
 FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION transcript_core.complete_verified_written_export_v1(
 p_production uuid,p_revision uuid,p_object uuid,p_object_version text,
 p_source_revision_sha256 text,p_unit_snapshot_sha256 text,
 p_pdf_sha256 text,p_pdf_byte_size bigint,p_readback_sha256 text,
 p_export_receipt jsonb,p_request_id uuid
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER
SET search_path TO pg_catalog AS $written_complete$
DECLARE uid uuid; claims jsonb; sid uuid; exp_epoch bigint; workspace uuid;
 source_asset transcript_core.assets%ROWTYPE; revision transcript_core.manuscript_revisions%ROWTYPE;
 obj storage.objects%ROWTYPE; asset_id uuid; units_sha text; receipt_sha text; v_package_id uuid;
 prior transcript_core.written_delivery_packages_v1%ROWTYPE; package_id uuid;
BEGIN
 IF p_production IS NULL OR p_revision IS NULL OR p_object IS NULL
  OR p_request_id IS NULL OR p_source_revision_sha256 !~ '^[0-9a-f]{64}$'
  OR p_unit_snapshot_sha256 !~ '^[0-9a-f]{64}$'
  OR p_pdf_sha256 !~ '^[0-9a-f]{64}$' OR p_readback_sha256 IS DISTINCT FROM p_pdf_sha256
  OR p_pdf_byte_size IS NULL OR p_pdf_byte_size NOT BETWEEN 1 AND 536870912
  OR jsonb_typeof(p_export_receipt) IS DISTINCT FROM 'object'
  OR p_export_receipt->'publication_approved' IS DISTINCT FROM 'false'::jsonb
 THEN RAISE EXCEPTION 'exact private written export evidence required' USING ERRCODE='22023'; END IF;

 uid:=auth.uid(); claims:=auth.jwt();
 IF uid IS NULL OR claims->>'role' IS DISTINCT FROM 'authenticated'
  OR coalesce(claims->>'is_anonymous','true')<>'false'
  OR coalesce(claims->>'session_id','') !~ '^[a-f0-9-]{36}$'
  OR coalesce(claims->>'exp','') !~ '^[0-9]{1,12}$'
 THEN RAISE EXCEPTION 'current signed manuscript session required' USING ERRCODE='42501'; END IF;
 sid:=(claims->>'session_id')::uuid; exp_epoch:=(claims->>'exp')::bigint;
 IF exp_epoch<=extract(epoch FROM clock_timestamp()) THEN
  RAISE EXCEPTION 'current signed manuscript session required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM auth.users u JOIN auth.sessions s ON s.user_id=u.id
 WHERE u.id=uid AND s.id=sid AND u.deleted_at IS NULL
  AND u.email_confirmed_at IS NOT NULL
  AND (u.banned_until IS NULL OR u.banned_until<=clock_timestamp())
  AND (s.not_after IS NULL OR s.not_after>clock_timestamp()) FOR SHARE OF u,s;
 IF NOT FOUND THEN RAISE EXCEPTION 'current signed manuscript session required' USING ERRCODE='42501'; END IF;

 SELECT p.workspace_id INTO workspace FROM transcript_core.productions p
 WHERE p.id=p_production AND p.status<>'archived' FOR UPDATE;
 IF workspace IS NULL THEN RAISE EXCEPTION 'current manuscript production required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM transcript_core.workspace_memberships m
 WHERE m.workspace_id=workspace AND m.user_id=uid AND m.role IN ('owner','editor') FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'current manuscript editor required' USING ERRCODE='42501'; END IF;
 SELECT mr.* INTO revision FROM transcript_core.manuscript_revisions mr
 JOIN transcript_core.production_sources ps ON ps.production_id=p_production
  AND ps.manuscript_revision_id=mr.id AND ps.script_revision_id IS NULL
 JOIN transcript_core.manuscript_documents md ON md.id=mr.manuscript_document_id
 WHERE mr.id=p_revision AND md.workspace_id=workspace
  AND mr.content_hash=p_source_revision_sha256 FOR SHARE OF mr,ps,md;
 IF revision.id IS NULL THEN RAISE EXCEPTION 'selected native manuscript revision changed' USING ERRCODE='23514'; END IF;
 SELECT a.* INTO source_asset FROM transcript_core.assets a
 WHERE a.id=revision.source_asset_id AND a.workspace_id=workspace
  AND a.provenance_class='manuscript_source'
  AND a.storage_bucket='transcript-core-script-sources' FOR SHARE;
 IF source_asset.id IS NULL THEN RAISE EXCEPTION 'native manuscript source asset unavailable' USING ERRCODE='23514'; END IF;

 SELECT encode(sha256(convert_to(coalesce(jsonb_agg(jsonb_build_object(
   'sequence',n.sequence,'kind',n.unit_kind,'chapterKey',n.chapter_key,
   'chapterTitle',n.chapter_title,'povKey',n.pov_key,'povDisplayName',n.pov_display_name,
   'text',n.text,'sourceAnchor',n.source_anchor) ORDER BY n.sequence)::text,'[]'),'UTF8')),'hex')
 INTO units_sha FROM transcript_core.narration_units n
 WHERE n.manuscript_revision_id=p_revision;
 IF units_sha IS DISTINCT FROM p_unit_snapshot_sha256 THEN
  RAISE EXCEPTION 'native written export does not match ordered manuscript units' USING ERRCODE='23514'; END IF;
 obj:=transcript_core.require_verified_written_object_v1(workspace,p_object,p_object_version,p_pdf_byte_size);
 receipt_sha:=encode(sha256(convert_to(p_export_receipt::text,'UTF8')),'hex');
 IF p_export_receipt->>'productionId' IS DISTINCT FROM p_production::text
  OR p_export_receipt->>'manuscriptRevisionId' IS DISTINCT FROM p_revision::text
  OR p_export_receipt->>'sourceRevisionSha256' IS DISTINCT FROM p_source_revision_sha256
  OR p_export_receipt->>'unitSnapshotSha256' IS DISTINCT FROM units_sha
  OR p_export_receipt->>'pdfSha256' IS DISTINCT FROM p_pdf_sha256
  OR p_export_receipt->>'byteSize' IS DISTINCT FROM p_pdf_byte_size::text
  OR p_export_receipt->>'objectId' IS DISTINCT FROM p_object::text
  OR p_export_receipt->>'objectVersion' IS DISTINCT FROM p_object_version
 THEN RAISE EXCEPTION 'written export receipt identity mismatch' USING ERRCODE='23514'; END IF;
 SELECT * INTO prior FROM transcript_core.written_delivery_packages_v1
 WHERE production_id=p_production AND manuscript_revision_id=p_revision
  AND operation_request_id=p_request_id;
 IF prior.package_id IS NOT NULL THEN
  IF prior.artifact_sha256 IS DISTINCT FROM p_pdf_sha256
   OR prior.source_revision_sha256 IS DISTINCT FROM p_source_revision_sha256
   OR prior.unit_snapshot_sha256 IS DISTINCT FROM units_sha
   OR prior.asset_id IS DISTINCT FROM (
    SELECT a.id FROM transcript_core.assets a
    WHERE a.workspace_id=workspace AND a.storage_bucket=obj.bucket_id AND a.storage_path=obj.name)
   OR prior.export_receipt_sha256 IS DISTINCT FROM receipt_sha
   OR prior.object_id IS DISTINCT FROM p_object OR prior.object_version IS DISTINCT FROM p_object_version
  THEN RAISE EXCEPTION 'conflicting written export replay' USING ERRCODE='23505'; END IF;
  RETURN jsonb_build_object('contractVersion','transcript_core_written_delivery_v1',
   'packageId',prior.package_id,'assetId',prior.asset_id,'alreadyExists',true);
 END IF;

 INSERT INTO transcript_core.assets(workspace_id,provenance_class,storage_bucket,storage_path,
  content_hash,mime_type,byte_size)
 VALUES(workspace,'written_export',obj.bucket_id,obj.name,p_pdf_sha256,'application/pdf',p_pdf_byte_size)
 ON CONFLICT(workspace_id,storage_bucket,storage_path) DO NOTHING;
 SELECT a.id INTO asset_id FROM transcript_core.assets a
 WHERE a.workspace_id=workspace AND a.storage_bucket=obj.bucket_id AND a.storage_path=obj.name
  AND a.provenance_class='written_export' AND a.content_hash=p_pdf_sha256
  AND a.mime_type='application/pdf' AND a.byte_size=p_pdf_byte_size FOR SHARE;
 IF asset_id IS NULL THEN RAISE EXCEPTION 'existing Storage asset conflicts with written PDF' USING ERRCODE='23505'; END IF;
 INSERT INTO transcript_core.written_delivery_packages_v1(
  operation_request_id,workspace_id,production_id,manuscript_revision_id,source_revision_sha256,
  unit_snapshot_sha256,asset_id,artifact_sha256,byte_size,object_id,object_version,
  export_receipt,export_receipt_sha256,readback_sha256)
 VALUES(p_request_id,workspace,p_production,p_revision,p_source_revision_sha256,units_sha,
  asset_id,p_pdf_sha256,p_pdf_byte_size,p_object,p_object_version,p_export_receipt,
  receipt_sha,p_readback_sha256)
 RETURNING package_id INTO v_package_id;
 INSERT INTO transcript_core.written_delivery_package_artifacts_v1(
  package_id,asset_id,artifact_role,artifact_sha256,byte_size,export_receipt_sha256,readback_sha256)
 VALUES(v_package_id,asset_id,'written_pdf',p_pdf_sha256,p_pdf_byte_size,receipt_sha,p_readback_sha256);
 RETURN jsonb_build_object('contractVersion','transcript_core_written_delivery_v1',
  'packageId',v_package_id,'assetId',asset_id,'exportReceiptSha256',receipt_sha,'alreadyExists',false);
END
$written_complete$;

CREATE FUNCTION transcript_core_callback_v1.private_complete_verified_written_export_v1(
 p_production uuid,p_revision uuid,p_object uuid,p_object_version text,
 p_source_revision_sha256 text,p_unit_snapshot_sha256 text,
 p_pdf_sha256 text,p_pdf_byte_size bigint,p_readback_sha256 text,
 p_export_receipt jsonb,p_request_id uuid
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path TO pg_catalog AS $private_written$
BEGIN
 IF session_user<>'transcript_core_private_callback_runtime_v1' THEN
  RAISE EXCEPTION 'dedicated private callback runtime required' USING ERRCODE='42501'; END IF;
 RETURN transcript_core.complete_verified_written_export_v1(
  p_production,p_revision,p_object,p_object_version,p_source_revision_sha256,
  p_unit_snapshot_sha256,p_pdf_sha256,p_pdf_byte_size,p_readback_sha256,
  p_export_receipt,p_request_id);
END
$private_written$;
REVOKE ALL ON FUNCTION transcript_core_callback_v1.private_complete_verified_written_export_v1(
 uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb,uuid)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1;
GRANT EXECUTE ON FUNCTION transcript_core_callback_v1.private_complete_verified_written_export_v1(
 uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb,uuid)
 TO transcript_core_private_callback_executor_v1;

-- One shared package-source view keeps downstream Radio consumers independent
-- of the audio package table for written PDF realizations.
CREATE VIEW titus.radio_verified_artifact_packages_v1 AS
 SELECT b.delivery_package_id AS package_id,b.asset_id,b.artifact_role,
  b.artifact_sha256,b.byte_size,b.source_master_sha256,b.export_receipt_sha256
 FROM transcript_core.delivery_package_artifacts b
 UNION ALL
 SELECT b.package_id,b.asset_id,b.artifact_role,b.artifact_sha256,b.byte_size,
  NULL::text AS source_master_sha256,b.export_receipt_sha256
 FROM transcript_core.written_delivery_package_artifacts_v1 b;
REVOKE ALL ON titus.radio_verified_artifact_packages_v1 FROM PUBLIC,anon,authenticated,service_role;

ALTER TABLE titus.radio_verified_artifact_admissions_v1
 ALTER COLUMN source_master_sha256 DROP NOT NULL,
 ADD COLUMN source_revision_sha256 text,
 ADD CONSTRAINT radio_written_revision_hash_shape_v1 CHECK (
  (artifact_role='listening_mp3' AND source_master_sha256 IS NOT NULL AND source_revision_sha256 IS NULL)
  OR (artifact_role='written_pdf' AND source_master_sha256 IS NULL
      AND source_revision_sha256~'^[0-9a-f]{64}$')
 ),
 ADD CONSTRAINT radio_written_package_fk_v1 FOREIGN KEY(written_delivery_package_id)
  REFERENCES transcript_core.written_delivery_packages_v1(package_id) ON DELETE RESTRICT;


-- Radio consumes the native PDF package only after the trusted callback
-- confirms its independent institutional Work/Expression/Manifestation map.
CREATE FUNCTION transcript_core_callback_v1.private_admit_radio_written_pdf_v1(
 p_ledger uuid,p_production uuid,p_revision uuid,
 p_work uuid,p_expression uuid,p_manifestation uuid,p_request_id uuid,
 p_object uuid,p_object_version text,p_source_revision_sha256 text,
 p_unit_snapshot_sha256 text,p_pdf_sha256 text,p_pdf_byte_size bigint,
 p_readback_sha256 text,p_export_receipt jsonb
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path TO pg_catalog AS $radio_written_callback$
DECLARE binding titus.radio_transcript_source_bindings_v1%ROWTYPE;
 native_receipt jsonb; package_id uuid; asset_id uuid; receipt_sha text;
 package transcript_core.written_delivery_packages_v1%ROWTYPE;
 admission titus.radio_verified_artifact_admissions_v1%ROWTYPE; verify_receipt jsonb;
BEGIN
 IF session_user<>'transcript_core_private_callback_runtime_v1' THEN
  RAISE EXCEPTION 'dedicated private callback runtime required' USING ERRCODE='42501'; END IF;
 IF p_ledger IS NULL OR p_production IS NULL OR p_revision IS NULL
  OR p_work IS NULL OR p_expression IS NULL OR p_manifestation IS NULL
  OR p_request_id IS NULL OR p_object IS NULL
  OR p_source_revision_sha256 !~ '^[0-9a-f]{64}$'
  OR p_unit_snapshot_sha256 !~ '^[0-9a-f]{64}$'
  OR p_pdf_sha256 !~ '^[0-9a-f]{64}$'
  OR p_readback_sha256 IS DISTINCT FROM p_pdf_sha256
 THEN RAISE EXCEPTION 'exact written Edition export admission required' USING ERRCODE='22023'; END IF;

 SELECT * INTO binding FROM titus.radio_transcript_source_bindings_v1 b
 WHERE b.ledger_id=p_ledger AND b.production_id=p_production
  AND b.manuscript_revision_id=p_revision AND b.work_id=p_work
  AND b.expression_id=p_expression AND b.manifestation_id=p_manifestation
 FOR SHARE;
 IF binding.binding_id IS NULL THEN
  RAISE EXCEPTION 'current institutional WEM source binding required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM wnph.historical_works w
 JOIN wnph.expressions e ON e.id=p_expression AND e.work_id=w.id
 JOIN wnph.expression_manifestations em ON em.expression_id=e.id AND em.manifestation_id=p_manifestation
 JOIN wnph.manifestations m ON m.id=p_manifestation AND m.status='established'
 WHERE w.id=p_work FOR SHARE OF w,e,em,m;
 IF NOT FOUND THEN RAISE EXCEPTION 'exact canonical WEM correspondence required' USING ERRCODE='42501'; END IF;

 native_receipt:=transcript_core_callback_v1.private_complete_verified_written_export_v1(
  p_production,p_revision,p_object,p_object_version,p_source_revision_sha256,
  p_unit_snapshot_sha256,p_pdf_sha256,p_pdf_byte_size,p_readback_sha256,
  p_export_receipt,p_request_id);
 package_id:=(native_receipt->>'packageId')::uuid;
 asset_id:=(native_receipt->>'assetId')::uuid;
 IF package_id IS NULL OR asset_id IS NULL THEN
  RAISE EXCEPTION 'native Transcript Core written package missing' USING ERRCODE='23514'; END IF;
 SELECT * INTO STRICT package FROM transcript_core.written_delivery_packages_v1 p
 WHERE p.package_id=package_id AND p.production_id=p_production
  AND p.manuscript_revision_id=p_revision AND p.asset_id=asset_id
  AND p.source_revision_sha256=p_source_revision_sha256
  AND p.unit_snapshot_sha256=p_unit_snapshot_sha256
  AND p.artifact_sha256=p_pdf_sha256 AND p.readback_sha256=p_pdf_sha256
  AND p.export_receipt_sha256=native_receipt->>'exportReceiptSha256'
 FOR SHARE;
 PERFORM 1 FROM transcript_core.written_delivery_package_artifacts_v1 a
 JOIN transcript_core.assets x ON x.id=a.asset_id
 WHERE a.package_id=package_id AND a.asset_id=asset_id
  AND a.artifact_role='written_pdf' AND a.artifact_sha256=p_pdf_sha256
  AND a.readback_sha256=p_pdf_sha256 AND a.byte_size=p_pdf_byte_size
  AND x.workspace_id=package.workspace_id AND x.provenance_class='written_export'
  AND x.storage_bucket='transcript-core-generated-renders'
  AND x.content_hash=p_pdf_sha256 AND x.mime_type='application/pdf'
  AND x.byte_size=p_pdf_byte_size
 FOR SHARE OF a,x;
 IF NOT FOUND THEN RAISE EXCEPTION 'native written PDF asset correspondence required' USING ERRCODE='23514'; END IF;

 receipt_sha:=encode(sha256(convert_to(native_receipt::text,'UTF8')),'hex');
 verify_receipt:=jsonb_build_object('contractVersion','titus_radio_written_artifact_verified_v1',
  'sourceBindingId',binding.binding_id,'writtenPackageId',package_id,'assetId',asset_id,
  'workId',p_work,'expressionId',p_expression,'manifestationId',p_manifestation,
  'sourceRevisionSha256',p_source_revision_sha256,'unitSnapshotSha256',p_unit_snapshot_sha256,
  'artifactSha256',p_pdf_sha256,'byteSize',p_pdf_byte_size,'readbackSha256',p_readback_sha256,
  'exportReceiptSha256',package.export_receipt_sha256,'nativeReceiptSha256',receipt_sha,
  'publication_approved',false);
 SELECT * INTO admission FROM titus.radio_verified_artifact_admissions_v1 a
 WHERE a.admission_key='radio-written-request:'||p_request_id::text;
 IF admission.admission_id IS NOT NULL THEN
  IF admission.work_id IS DISTINCT FROM p_work
   OR admission.expression_id IS DISTINCT FROM p_expression
   OR admission.manifestation_id IS DISTINCT FROM p_manifestation
   OR admission.written_delivery_package_id IS DISTINCT FROM package_id
   OR admission.asset_id IS DISTINCT FROM asset_id
   OR admission.artifact_sha256 IS DISTINCT FROM p_pdf_sha256
   OR admission.source_revision_sha256 IS DISTINCT FROM p_source_revision_sha256
   OR admission.export_receipt_sha256 IS DISTINCT FROM package.export_receipt_sha256
   OR admission.readback_sha256 IS DISTINCT FROM p_readback_sha256
   OR admission.verification_receipt_sha256 IS DISTINCT FROM encode(sha256(convert_to(verify_receipt::text,'UTF8')),'hex')
  THEN RAISE EXCEPTION 'conflicting written artifact replay' USING ERRCODE='23505'; END IF;
  RETURN jsonb_build_object('contractVersion','titus_radio_verified_artifact_admission_v1',
   'admissionId',admission.admission_id,'alreadyExists',true,'publication_approved',false);
 END IF;
 INSERT INTO titus.radio_verified_artifact_admissions_v1(
  admission_key,work_id,expression_id,manifestation_id,delivery_package_id,
  written_delivery_package_id,asset_id,artifact_role,artifact_sha256,byte_size,
  source_master_sha256,source_revision_sha256,export_receipt_sha256,readback_sha256,
  verification_receipt_sha256,verified_at,source_job_id,source_job_attempt,
  source_worker_id,source_assignment_revision,completion_receipt_sha256)
 VALUES('radio-written-request:'||p_request_id::text,p_work,p_expression,p_manifestation,
  NULL,package_id,asset_id,'written_pdf',p_pdf_sha256,p_pdf_byte_size,NULL,
  p_source_revision_sha256,package.export_receipt_sha256,p_readback_sha256,
  encode(sha256(convert_to(verify_receipt::text,'UTF8')),'hex'),clock_timestamp(),
  NULL,NULL,NULL,NULL,NULL)
 RETURNING * INTO admission;
 RETURN jsonb_build_object('contractVersion','titus_radio_verified_artifact_admission_v1',
  'admissionId',admission.admission_id,'alreadyExists',false,'publication_approved',false);
END
$radio_written_callback$;
REVOKE ALL ON FUNCTION transcript_core_callback_v1.private_admit_radio_written_pdf_v1(
 uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1;
GRANT EXECUTE ON FUNCTION transcript_core_callback_v1.private_admit_radio_written_pdf_v1(
 uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb)
 TO transcript_core_private_callback_executor_v1;

  OR (claims->>'exp')::bigint<=extract(epoch FROM statement_timestamp()) THEN
  RAISE EXCEPTION 'current signed manuscript session required' USING ERRCODE='42501'; END IF;
 sid:=(claims->>'session_id')::uuid;
 SELECT p.workspace_id,mr.content_hash,md.title INTO workspace,revision_hash,title
 FROM transcript_core.productions p
 JOIN transcript_core.production_sources ps ON ps.production_id=p.id
  AND ps.manuscript_revision_id=p_revision AND ps.script_revision_id IS NULL
 JOIN transcript_core.manuscript_revisions mr ON mr.id=ps.manuscript_revision_id
 JOIN transcript_core.manuscript_documents md ON md.id=mr.manuscript_document_id
 WHERE p.id=p_production AND p.status<>'archived' AND md.workspace_id=p.workspace_id;
 IF workspace IS NULL THEN RAISE EXCEPTION 'selected native written source unavailable' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM auth.users u JOIN auth.sessions s ON s.user_id=u.id
 JOIN transcript_core.workspace_memberships wm ON wm.user_id=u.id
 WHERE u.id=uid AND s.id=sid AND wm.workspace_id=workspace AND wm.role IN ('owner','editor')
  AND u.deleted_at IS NULL AND u.email_confirmed_at IS NOT NULL
  AND (u.banned_until IS NULL OR u.banned_until<=statement_timestamp())
  AND (s.not_after IS NULL OR s.not_after>statement_timestamp()) FOR SHARE OF u,s,wm;
 IF NOT FOUND THEN RAISE EXCEPTION 'current signed manuscript editor required' USING ERRCODE='42501'; END IF;
 SELECT jsonb_agg(jsonb_build_object(
   'id',n.id,'sequence',n.sequence,'kind',n.unit_kind,
   'chapterKey',n.chapter_key,'chapterTitle',n.chapter_title,
   'povKey',n.pov_key,'povDisplayName',n.pov_display_name,
   'text',n.text,'sourceAnchor',n.source_anchor) ORDER BY n.sequence)
 INTO units FROM transcript_core.narration_units n WHERE n.manuscript_revision_id=p_revision;
 IF units IS NULL OR jsonb_array_length(units)=0 THEN
  RAISE EXCEPTION 'nonempty native manuscript required' USING ERRCODE='23514'; END IF;
 SELECT encode(sha256(convert_to(jsonb_agg(jsonb_build_object(
   'sequence',n.sequence,'kind',n.unit_kind,'chapterKey',n.chapter_key,
   'chapterTitle',n.chapter_title,'povKey',n.pov_key,'povDisplayName',n.pov_display_name,
   'text',n.text,'sourceAnchor',n.source_anchor) ORDER BY n.sequence)::text,'UTF8')),'hex')
 INTO units_sha FROM transcript_core.narration_units n WHERE n.manuscript_revision_id=p_revision;
 RETURN jsonb_build_object('contractVersion','transcript_core_written_export_snapshot_v1',
  'productionId',p_production,'workspaceId',workspace,'manuscriptRevisionId',p_revision,
  'sourceRevisionSha256',revision_hash,'unitSnapshotSha256',units_sha,
  'title',title,'units',units,'publication_approved',false);
END
$written_snapshot$;
REVOKE ALL ON FUNCTION public.transcript_core_written_export_snapshot_self_api_v1(uuid,uuid)
 FROM PUBLIC,anon,service_role;
GRANT EXECUTE ON FUNCTION public.transcript_core_written_export_snapshot_self_api_v1(uuid,uuid)
 TO authenticated;

-- A written PDF may be staged only by a current signed owner/editor in the
-- exact selected production's private written namespace. Staging is not custody.
CREATE FUNCTION transcript_core.written_render_storage_authorized_self_v1(
 p_bucket text,p_name text
) RETURNS boolean LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path TO pg_catalog AS $written_upload$
DECLARE uid uuid; claims jsonb; sid uuid; w uuid; p uuid;
BEGIN
 IF p_bucket IS DISTINCT FROM 'transcript-core-generated-renders' OR p_name IS NULL OR
  p_name !~ '^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}/[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}/written/[0-9a-f]{64}\.pdf (
 package_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 operation_request_id uuid NOT NULL,
 workspace_id uuid NOT NULL REFERENCES transcript_core.workspaces(id) ON DELETE RESTRICT,
 production_id uuid NOT NULL REFERENCES transcript_core.productions(id) ON DELETE RESTRICT,
 manuscript_revision_id uuid NOT NULL REFERENCES transcript_core.manuscript_revisions(id) ON DELETE RESTRICT,
 source_revision_sha256 text NOT NULL CHECK(source_revision_sha256~'^[0-9a-f]{64}$'),
 unit_snapshot_sha256 text NOT NULL CHECK(unit_snapshot_sha256~'^[0-9a-f]{64}$'),
 asset_id uuid NOT NULL REFERENCES transcript_core.assets(id) ON DELETE RESTRICT,
 artifact_sha256 text NOT NULL CHECK(artifact_sha256~'^[0-9a-f]{64}$'),
 byte_size bigint NOT NULL CHECK(byte_size BETWEEN 1 AND 536870912),
 object_id uuid NOT NULL,
 object_version text NOT NULL CHECK(length(object_version) BETWEEN 1 AND 200),
 export_receipt jsonb NOT NULL CHECK(jsonb_typeof(export_receipt)='object'),
 export_receipt_sha256 text NOT NULL CHECK(export_receipt_sha256~'^[0-9a-f]{64}$'),
 readback_sha256 text NOT NULL CHECK(readback_sha256~'^[0-9a-f]{64}$'),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 CHECK(artifact_sha256=readback_sha256),
 UNIQUE(production_id,manuscript_revision_id,artifact_sha256),
 UNIQUE(production_id,manuscript_revision_id,operation_request_id)
);
CREATE TABLE transcript_core.written_delivery_package_artifacts_v1 (
 package_id uuid NOT NULL REFERENCES transcript_core.written_delivery_packages_v1(package_id) ON DELETE RESTRICT,
 asset_id uuid NOT NULL REFERENCES transcript_core.assets(id) ON DELETE RESTRICT,
 artifact_role text NOT NULL CHECK(artifact_role='written_pdf'),
 artifact_sha256 text NOT NULL CHECK(artifact_sha256~'^[0-9a-f]{64}$'),
 byte_size bigint NOT NULL CHECK(byte_size BETWEEN 1 AND 536870912),
 export_receipt_sha256 text NOT NULL CHECK(export_receipt_sha256~'^[0-9a-f]{64}$'),
 readback_sha256 text NOT NULL CHECK(readback_sha256~'^[0-9a-f]{64}$'),
 PRIMARY KEY(package_id,artifact_role),
 UNIQUE(asset_id),
 CHECK(artifact_sha256=readback_sha256)
);
ALTER TABLE transcript_core.written_delivery_packages_v1 ENABLE ROW LEVEL SECURITY;
ALTER TABLE transcript_core.written_delivery_package_artifacts_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON transcript_core.written_delivery_packages_v1,
 transcript_core.written_delivery_package_artifacts_v1 FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION transcript_core.reject_written_delivery_mutation_v1()
RETURNS trigger LANGUAGE plpgsql SET search_path TO pg_catalog AS $written_immutable$
BEGIN
 RAISE EXCEPTION 'native written export receipts are immutable' USING ERRCODE='55000';
END
$written_immutable$;
CREATE TRIGGER written_delivery_package_immutable_v1
 BEFORE UPDATE OR DELETE ON transcript_core.written_delivery_packages_v1
 FOR EACH ROW EXECUTE FUNCTION transcript_core.reject_written_delivery_mutation_v1();
CREATE TRIGGER written_delivery_artifact_immutable_v1
 BEFORE UPDATE OR DELETE ON transcript_core.written_delivery_package_artifacts_v1
 FOR EACH ROW EXECUTE FUNCTION transcript_core.reject_written_delivery_mutation_v1();
REVOKE ALL ON FUNCTION transcript_core.reject_written_delivery_mutation_v1()
 FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION transcript_core.complete_verified_written_export_v1(
 p_production uuid,p_revision uuid,p_object uuid,p_object_version text,
 p_source_revision_sha256 text,p_unit_snapshot_sha256 text,
 p_pdf_sha256 text,p_pdf_byte_size bigint,p_readback_sha256 text,
 p_export_receipt jsonb,p_request_id uuid
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER
SET search_path TO pg_catalog AS $written_complete$
DECLARE uid uuid; claims jsonb; sid uuid; exp_epoch bigint; workspace uuid;
 source_asset transcript_core.assets%ROWTYPE; revision transcript_core.manuscript_revisions%ROWTYPE;
 obj storage.objects%ROWTYPE; asset_id uuid; units_sha text; receipt_sha text; v_package_id uuid;
 prior transcript_core.written_delivery_packages_v1%ROWTYPE; package_id uuid;
BEGIN
 IF p_production IS NULL OR p_revision IS NULL OR p_object IS NULL
  OR p_request_id IS NULL OR p_source_revision_sha256 !~ '^[0-9a-f]{64}$'
  OR p_unit_snapshot_sha256 !~ '^[0-9a-f]{64}$'
  OR p_pdf_sha256 !~ '^[0-9a-f]{64}$' OR p_readback_sha256 IS DISTINCT FROM p_pdf_sha256
  OR p_pdf_byte_size IS NULL OR p_pdf_byte_size NOT BETWEEN 1 AND 536870912
  OR jsonb_typeof(p_export_receipt) IS DISTINCT FROM 'object'
  OR p_export_receipt->'publication_approved' IS DISTINCT FROM 'false'::jsonb
 THEN RAISE EXCEPTION 'exact private written export evidence required' USING ERRCODE='22023'; END IF;

 uid:=auth.uid(); claims:=auth.jwt();
 IF uid IS NULL OR claims->>'role' IS DISTINCT FROM 'authenticated'
  OR coalesce(claims->>'is_anonymous','true')<>'false'
  OR coalesce(claims->>'session_id','') !~ '^[a-f0-9-]{36}$'
  OR coalesce(claims->>'exp','') !~ '^[0-9]{1,12}$'
 THEN RAISE EXCEPTION 'current signed manuscript session required' USING ERRCODE='42501'; END IF;
 sid:=(claims->>'session_id')::uuid; exp_epoch:=(claims->>'exp')::bigint;
 IF exp_epoch<=extract(epoch FROM clock_timestamp()) THEN
  RAISE EXCEPTION 'current signed manuscript session required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM auth.users u JOIN auth.sessions s ON s.user_id=u.id
 WHERE u.id=uid AND s.id=sid AND u.deleted_at IS NULL
  AND u.email_confirmed_at IS NOT NULL
  AND (u.banned_until IS NULL OR u.banned_until<=clock_timestamp())
  AND (s.not_after IS NULL OR s.not_after>clock_timestamp()) FOR SHARE OF u,s;
 IF NOT FOUND THEN RAISE EXCEPTION 'current signed manuscript session required' USING ERRCODE='42501'; END IF;

 SELECT p.workspace_id INTO workspace FROM transcript_core.productions p
 WHERE p.id=p_production AND p.status<>'archived' FOR UPDATE;
 IF workspace IS NULL THEN RAISE EXCEPTION 'current manuscript production required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM transcript_core.workspace_memberships m
 WHERE m.workspace_id=workspace AND m.user_id=uid AND m.role IN ('owner','editor') FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'current manuscript editor required' USING ERRCODE='42501'; END IF;
 SELECT mr.* INTO revision FROM transcript_core.manuscript_revisions mr
 JOIN transcript_core.production_sources ps ON ps.production_id=p_production
  AND ps.manuscript_revision_id=mr.id AND ps.script_revision_id IS NULL
 JOIN transcript_core.manuscript_documents md ON md.id=mr.manuscript_document_id
 WHERE mr.id=p_revision AND md.workspace_id=workspace
  AND mr.content_hash=p_source_revision_sha256 FOR SHARE OF mr,ps,md;
 IF revision.id IS NULL THEN RAISE EXCEPTION 'selected native manuscript revision changed' USING ERRCODE='23514'; END IF;
 SELECT a.* INTO source_asset FROM transcript_core.assets a
 WHERE a.id=revision.source_asset_id AND a.workspace_id=workspace
  AND a.provenance_class='manuscript_source'
  AND a.storage_bucket='transcript-core-script-sources' FOR SHARE;
 IF source_asset.id IS NULL THEN RAISE EXCEPTION 'native manuscript source asset unavailable' USING ERRCODE='23514'; END IF;

 SELECT encode(sha256(convert_to(coalesce(jsonb_agg(jsonb_build_object(
   'sequence',n.sequence,'kind',n.unit_kind,'chapterKey',n.chapter_key,
   'chapterTitle',n.chapter_title,'povKey',n.pov_key,'povDisplayName',n.pov_display_name,
   'text',n.text,'sourceAnchor',n.source_anchor) ORDER BY n.sequence)::text,'[]'),'UTF8')),'hex')
 INTO units_sha FROM transcript_core.narration_units n
 WHERE n.manuscript_revision_id=p_revision;
 IF units_sha IS DISTINCT FROM p_unit_snapshot_sha256 THEN
  RAISE EXCEPTION 'native written export does not match ordered manuscript units' USING ERRCODE='23514'; END IF;
 obj:=transcript_core.require_verified_written_object_v1(workspace,p_object,p_object_version,p_pdf_byte_size);
 receipt_sha:=encode(sha256(convert_to(p_export_receipt::text,'UTF8')),'hex');
 IF p_export_receipt->>'productionId' IS DISTINCT FROM p_production::text
  OR p_export_receipt->>'manuscriptRevisionId' IS DISTINCT FROM p_revision::text
  OR p_export_receipt->>'sourceRevisionSha256' IS DISTINCT FROM p_source_revision_sha256
  OR p_export_receipt->>'unitSnapshotSha256' IS DISTINCT FROM units_sha
  OR p_export_receipt->>'pdfSha256' IS DISTINCT FROM p_pdf_sha256
  OR p_export_receipt->>'byteSize' IS DISTINCT FROM p_pdf_byte_size::text
  OR p_export_receipt->>'objectId' IS DISTINCT FROM p_object::text
  OR p_export_receipt->>'objectVersion' IS DISTINCT FROM p_object_version
 THEN RAISE EXCEPTION 'written export receipt identity mismatch' USING ERRCODE='23514'; END IF;
 SELECT * INTO prior FROM transcript_core.written_delivery_packages_v1
 WHERE production_id=p_production AND manuscript_revision_id=p_revision
  AND operation_request_id=p_request_id;
 IF prior.package_id IS NOT NULL THEN
  IF prior.artifact_sha256 IS DISTINCT FROM p_pdf_sha256
   OR prior.source_revision_sha256 IS DISTINCT FROM p_source_revision_sha256
   OR prior.unit_snapshot_sha256 IS DISTINCT FROM units_sha
   OR prior.asset_id IS DISTINCT FROM (
    SELECT a.id FROM transcript_core.assets a
    WHERE a.workspace_id=workspace AND a.storage_bucket=obj.bucket_id AND a.storage_path=obj.name)
   OR prior.export_receipt_sha256 IS DISTINCT FROM receipt_sha
   OR prior.object_id IS DISTINCT FROM p_object OR prior.object_version IS DISTINCT FROM p_object_version
  THEN RAISE EXCEPTION 'conflicting written export replay' USING ERRCODE='23505'; END IF;
  RETURN jsonb_build_object('contractVersion','transcript_core_written_delivery_v1',
   'packageId',prior.package_id,'assetId',prior.asset_id,'alreadyExists',true);
 END IF;

 INSERT INTO transcript_core.assets(workspace_id,provenance_class,storage_bucket,storage_path,
  content_hash,mime_type,byte_size)
 VALUES(workspace,'written_export',obj.bucket_id,obj.name,p_pdf_sha256,'application/pdf',p_pdf_byte_size)
 ON CONFLICT(workspace_id,storage_bucket,storage_path) DO NOTHING;
 SELECT a.id INTO asset_id FROM transcript_core.assets a
 WHERE a.workspace_id=workspace AND a.storage_bucket=obj.bucket_id AND a.storage_path=obj.name
  AND a.provenance_class='written_export' AND a.content_hash=p_pdf_sha256
  AND a.mime_type='application/pdf' AND a.byte_size=p_pdf_byte_size FOR SHARE;
 IF asset_id IS NULL THEN RAISE EXCEPTION 'existing Storage asset conflicts with written PDF' USING ERRCODE='23505'; END IF;
 INSERT INTO transcript_core.written_delivery_packages_v1(
  operation_request_id,workspace_id,production_id,manuscript_revision_id,source_revision_sha256,
  unit_snapshot_sha256,asset_id,artifact_sha256,byte_size,object_id,object_version,
  export_receipt,export_receipt_sha256,readback_sha256)
 VALUES(p_request_id,workspace,p_production,p_revision,p_source_revision_sha256,units_sha,
  asset_id,p_pdf_sha256,p_pdf_byte_size,p_object,p_object_version,p_export_receipt,
  receipt_sha,p_readback_sha256)
 RETURNING package_id INTO v_package_id;
 INSERT INTO transcript_core.written_delivery_package_artifacts_v1(
  package_id,asset_id,artifact_role,artifact_sha256,byte_size,export_receipt_sha256,readback_sha256)
 VALUES(v_package_id,asset_id,'written_pdf',p_pdf_sha256,p_pdf_byte_size,receipt_sha,p_readback_sha256);
 RETURN jsonb_build_object('contractVersion','transcript_core_written_delivery_v1',
  'packageId',v_package_id,'assetId',asset_id,'exportReceiptSha256',receipt_sha,'alreadyExists',false);
END
$written_complete$;

CREATE FUNCTION transcript_core_callback_v1.private_complete_verified_written_export_v1(
 p_production uuid,p_revision uuid,p_object uuid,p_object_version text,
 p_source_revision_sha256 text,p_unit_snapshot_sha256 text,
 p_pdf_sha256 text,p_pdf_byte_size bigint,p_readback_sha256 text,
 p_export_receipt jsonb,p_request_id uuid
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path TO pg_catalog AS $private_written$
BEGIN
 IF session_user<>'transcript_core_private_callback_runtime_v1' THEN
  RAISE EXCEPTION 'dedicated private callback runtime required' USING ERRCODE='42501'; END IF;
 RETURN transcript_core.complete_verified_written_export_v1(
  p_production,p_revision,p_object,p_object_version,p_source_revision_sha256,
  p_unit_snapshot_sha256,p_pdf_sha256,p_pdf_byte_size,p_readback_sha256,
  p_export_receipt,p_request_id);
END
$private_written$;
REVOKE ALL ON FUNCTION transcript_core_callback_v1.private_complete_verified_written_export_v1(
 uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb,uuid)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1;
GRANT EXECUTE ON FUNCTION transcript_core_callback_v1.private_complete_verified_written_export_v1(
 uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb,uuid)
 TO transcript_core_private_callback_executor_v1;

-- One shared package-source view keeps downstream Radio consumers independent
-- of the audio package table for written PDF realizations.
CREATE VIEW titus.radio_verified_artifact_packages_v1 AS
 SELECT b.delivery_package_id AS package_id,b.asset_id,b.artifact_role,
  b.artifact_sha256,b.byte_size,b.source_master_sha256,b.export_receipt_sha256
 FROM transcript_core.delivery_package_artifacts b
 UNION ALL
 SELECT b.package_id,b.asset_id,b.artifact_role,b.artifact_sha256,b.byte_size,
  NULL::text AS source_master_sha256,b.export_receipt_sha256
 FROM transcript_core.written_delivery_package_artifacts_v1 b;
REVOKE ALL ON titus.radio_verified_artifact_packages_v1 FROM PUBLIC,anon,authenticated,service_role;

ALTER TABLE titus.radio_verified_artifact_admissions_v1
 ALTER COLUMN source_master_sha256 DROP NOT NULL,
 ADD COLUMN source_revision_sha256 text,
 ADD CONSTRAINT radio_written_revision_hash_shape_v1 CHECK (
  (artifact_role='listening_mp3' AND source_master_sha256 IS NOT NULL AND source_revision_sha256 IS NULL)
  OR (artifact_role='written_pdf' AND source_master_sha256 IS NULL
      AND source_revision_sha256~'^[0-9a-f]{64}$')
 ),
 ADD CONSTRAINT radio_written_package_fk_v1 FOREIGN KEY(written_delivery_package_id)
  REFERENCES transcript_core.written_delivery_packages_v1(package_id) ON DELETE RESTRICT;


-- Radio consumes the native PDF package only after the trusted callback
-- confirms its independent institutional Work/Expression/Manifestation map.
CREATE FUNCTION transcript_core_callback_v1.private_admit_radio_written_pdf_v1(
 p_ledger uuid,p_production uuid,p_revision uuid,
 p_work uuid,p_expression uuid,p_manifestation uuid,p_request_id uuid,
 p_object uuid,p_object_version text,p_source_revision_sha256 text,
 p_unit_snapshot_sha256 text,p_pdf_sha256 text,p_pdf_byte_size bigint,
 p_readback_sha256 text,p_export_receipt jsonb
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path TO pg_catalog AS $radio_written_callback$
DECLARE binding titus.radio_transcript_source_bindings_v1%ROWTYPE;
 native_receipt jsonb; package_id uuid; asset_id uuid; receipt_sha text;
 package transcript_core.written_delivery_packages_v1%ROWTYPE;
 admission titus.radio_verified_artifact_admissions_v1%ROWTYPE; verify_receipt jsonb;
BEGIN
 IF session_user<>'transcript_core_private_callback_runtime_v1' THEN
  RAISE EXCEPTION 'dedicated private callback runtime required' USING ERRCODE='42501'; END IF;
 IF p_ledger IS NULL OR p_production IS NULL OR p_revision IS NULL
  OR p_work IS NULL OR p_expression IS NULL OR p_manifestation IS NULL
  OR p_request_id IS NULL OR p_object IS NULL
  OR p_source_revision_sha256 !~ '^[0-9a-f]{64}$'
  OR p_unit_snapshot_sha256 !~ '^[0-9a-f]{64}$'
  OR p_pdf_sha256 !~ '^[0-9a-f]{64}$'
  OR p_readback_sha256 IS DISTINCT FROM p_pdf_sha256
 THEN RAISE EXCEPTION 'exact written Edition export admission required' USING ERRCODE='22023'; END IF;

 SELECT * INTO binding FROM titus.radio_transcript_source_bindings_v1 b
 WHERE b.ledger_id=p_ledger AND b.production_id=p_production
  AND b.manuscript_revision_id=p_revision AND b.work_id=p_work
  AND b.expression_id=p_expression AND b.manifestation_id=p_manifestation
 FOR SHARE;
 IF binding.binding_id IS NULL THEN
  RAISE EXCEPTION 'current institutional WEM source binding required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM wnph.historical_works w
 JOIN wnph.expressions e ON e.id=p_expression AND e.work_id=w.id
 JOIN wnph.expression_manifestations em ON em.expression_id=e.id AND em.manifestation_id=p_manifestation
 JOIN wnph.manifestations m ON m.id=p_manifestation AND m.status='established'
 WHERE w.id=p_work FOR SHARE OF w,e,em,m;
 IF NOT FOUND THEN RAISE EXCEPTION 'exact canonical WEM correspondence required' USING ERRCODE='42501'; END IF;

 native_receipt:=transcript_core_callback_v1.private_complete_verified_written_export_v1(
  p_production,p_revision,p_object,p_object_version,p_source_revision_sha256,
  p_unit_snapshot_sha256,p_pdf_sha256,p_pdf_byte_size,p_readback_sha256,
  p_export_receipt,p_request_id);
 package_id:=(native_receipt->>'packageId')::uuid;
 asset_id:=(native_receipt->>'assetId')::uuid;
 IF package_id IS NULL OR asset_id IS NULL THEN
  RAISE EXCEPTION 'native Transcript Core written package missing' USING ERRCODE='23514'; END IF;
 SELECT * INTO STRICT package FROM transcript_core.written_delivery_packages_v1 p
 WHERE p.package_id=package_id AND p.production_id=p_production
  AND p.manuscript_revision_id=p_revision AND p.asset_id=asset_id
  AND p.source_revision_sha256=p_source_revision_sha256
  AND p.unit_snapshot_sha256=p_unit_snapshot_sha256
  AND p.artifact_sha256=p_pdf_sha256 AND p.readback_sha256=p_pdf_sha256
  AND p.export_receipt_sha256=native_receipt->>'exportReceiptSha256'
 FOR SHARE;
 PERFORM 1 FROM transcript_core.written_delivery_package_artifacts_v1 a
 JOIN transcript_core.assets x ON x.id=a.asset_id
 WHERE a.package_id=package_id AND a.asset_id=asset_id
  AND a.artifact_role='written_pdf' AND a.artifact_sha256=p_pdf_sha256
  AND a.readback_sha256=p_pdf_sha256 AND a.byte_size=p_pdf_byte_size
  AND x.workspace_id=package.workspace_id AND x.provenance_class='written_export'
  AND x.storage_bucket='transcript-core-generated-renders'
  AND x.content_hash=p_pdf_sha256 AND x.mime_type='application/pdf'
  AND x.byte_size=p_pdf_byte_size
 FOR SHARE OF a,x;
 IF NOT FOUND THEN RAISE EXCEPTION 'native written PDF asset correspondence required' USING ERRCODE='23514'; END IF;

 receipt_sha:=encode(sha256(convert_to(native_receipt::text,'UTF8')),'hex');
 verify_receipt:=jsonb_build_object('contractVersion','titus_radio_written_artifact_verified_v1',
  'sourceBindingId',binding.binding_id,'writtenPackageId',package_id,'assetId',asset_id,
  'workId',p_work,'expressionId',p_expression,'manifestationId',p_manifestation,
  'sourceRevisionSha256',p_source_revision_sha256,'unitSnapshotSha256',p_unit_snapshot_sha256,
  'artifactSha256',p_pdf_sha256,'byteSize',p_pdf_byte_size,'readbackSha256',p_readback_sha256,
  'exportReceiptSha256',package.export_receipt_sha256,'nativeReceiptSha256',receipt_sha,
  'publication_approved',false);
 SELECT * INTO admission FROM titus.radio_verified_artifact_admissions_v1 a
 WHERE a.admission_key='radio-written-request:'||p_request_id::text;
 IF admission.admission_id IS NOT NULL THEN
  IF admission.work_id IS DISTINCT FROM p_work
   OR admission.expression_id IS DISTINCT FROM p_expression
   OR admission.manifestation_id IS DISTINCT FROM p_manifestation
   OR admission.written_delivery_package_id IS DISTINCT FROM package_id
   OR admission.asset_id IS DISTINCT FROM asset_id
   OR admission.artifact_sha256 IS DISTINCT FROM p_pdf_sha256
   OR admission.source_revision_sha256 IS DISTINCT FROM p_source_revision_sha256
   OR admission.export_receipt_sha256 IS DISTINCT FROM package.export_receipt_sha256
   OR admission.readback_sha256 IS DISTINCT FROM p_readback_sha256
   OR admission.verification_receipt_sha256 IS DISTINCT FROM encode(sha256(convert_to(verify_receipt::text,'UTF8')),'hex')
  THEN RAISE EXCEPTION 'conflicting written artifact replay' USING ERRCODE='23505'; END IF;
  RETURN jsonb_build_object('contractVersion','titus_radio_verified_artifact_admission_v1',
   'admissionId',admission.admission_id,'alreadyExists',true,'publication_approved',false);
 END IF;
 INSERT INTO titus.radio_verified_artifact_admissions_v1(
  admission_key,work_id,expression_id,manifestation_id,delivery_package_id,
  written_delivery_package_id,asset_id,artifact_role,artifact_sha256,byte_size,
  source_master_sha256,source_revision_sha256,export_receipt_sha256,readback_sha256,
  verification_receipt_sha256,verified_at,source_job_id,source_job_attempt,
  source_worker_id,source_assignment_revision,completion_receipt_sha256)
 VALUES('radio-written-request:'||p_request_id::text,p_work,p_expression,p_manifestation,
  NULL,package_id,asset_id,'written_pdf',p_pdf_sha256,p_pdf_byte_size,NULL,
  p_source_revision_sha256,package.export_receipt_sha256,p_readback_sha256,
  encode(sha256(convert_to(verify_receipt::text,'UTF8')),'hex'),clock_timestamp(),
  NULL,NULL,NULL,NULL,NULL)
 RETURNING * INTO admission;
 RETURN jsonb_build_object('contractVersion','titus_radio_verified_artifact_admission_v1',
  'admissionId',admission.admission_id,'alreadyExists',false,'publication_approved',false);
END
$radio_written_callback$;
REVOKE ALL ON FUNCTION transcript_core_callback_v1.private_admit_radio_written_pdf_v1(
 uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1;
GRANT EXECUTE ON FUNCTION transcript_core_callback_v1.private_admit_radio_written_pdf_v1(
 uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb)
 TO transcript_core_private_callback_executor_v1;

 THEN RETURN false; END IF;
 uid:=auth.uid(); claims:=auth.jwt();
 IF uid IS NULL OR claims->>'role' IS DISTINCT FROM 'authenticated'
  OR coalesce(claims->>'is_anonymous','true')<>'false'
  OR coalesce(claims->>'session_id','') !~ '^[a-f0-9-]{36} (
 package_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 operation_request_id uuid NOT NULL,
 workspace_id uuid NOT NULL REFERENCES transcript_core.workspaces(id) ON DELETE RESTRICT,
 production_id uuid NOT NULL REFERENCES transcript_core.productions(id) ON DELETE RESTRICT,
 manuscript_revision_id uuid NOT NULL REFERENCES transcript_core.manuscript_revisions(id) ON DELETE RESTRICT,
 source_revision_sha256 text NOT NULL CHECK(source_revision_sha256~'^[0-9a-f]{64}$'),
 unit_snapshot_sha256 text NOT NULL CHECK(unit_snapshot_sha256~'^[0-9a-f]{64}$'),
 asset_id uuid NOT NULL REFERENCES transcript_core.assets(id) ON DELETE RESTRICT,
 artifact_sha256 text NOT NULL CHECK(artifact_sha256~'^[0-9a-f]{64}$'),
 byte_size bigint NOT NULL CHECK(byte_size BETWEEN 1 AND 536870912),
 object_id uuid NOT NULL,
 object_version text NOT NULL CHECK(length(object_version) BETWEEN 1 AND 200),
 export_receipt jsonb NOT NULL CHECK(jsonb_typeof(export_receipt)='object'),
 export_receipt_sha256 text NOT NULL CHECK(export_receipt_sha256~'^[0-9a-f]{64}$'),
 readback_sha256 text NOT NULL CHECK(readback_sha256~'^[0-9a-f]{64}$'),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 CHECK(artifact_sha256=readback_sha256),
 UNIQUE(production_id,manuscript_revision_id,artifact_sha256),
 UNIQUE(production_id,manuscript_revision_id,operation_request_id)
);
CREATE TABLE transcript_core.written_delivery_package_artifacts_v1 (
 package_id uuid NOT NULL REFERENCES transcript_core.written_delivery_packages_v1(package_id) ON DELETE RESTRICT,
 asset_id uuid NOT NULL REFERENCES transcript_core.assets(id) ON DELETE RESTRICT,
 artifact_role text NOT NULL CHECK(artifact_role='written_pdf'),
 artifact_sha256 text NOT NULL CHECK(artifact_sha256~'^[0-9a-f]{64}$'),
 byte_size bigint NOT NULL CHECK(byte_size BETWEEN 1 AND 536870912),
 export_receipt_sha256 text NOT NULL CHECK(export_receipt_sha256~'^[0-9a-f]{64}$'),
 readback_sha256 text NOT NULL CHECK(readback_sha256~'^[0-9a-f]{64}$'),
 PRIMARY KEY(package_id,artifact_role),
 UNIQUE(asset_id),
 CHECK(artifact_sha256=readback_sha256)
);
ALTER TABLE transcript_core.written_delivery_packages_v1 ENABLE ROW LEVEL SECURITY;
ALTER TABLE transcript_core.written_delivery_package_artifacts_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON transcript_core.written_delivery_packages_v1,
 transcript_core.written_delivery_package_artifacts_v1 FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION transcript_core.reject_written_delivery_mutation_v1()
RETURNS trigger LANGUAGE plpgsql SET search_path TO pg_catalog AS $written_immutable$
BEGIN
 RAISE EXCEPTION 'native written export receipts are immutable' USING ERRCODE='55000';
END
$written_immutable$;
CREATE TRIGGER written_delivery_package_immutable_v1
 BEFORE UPDATE OR DELETE ON transcript_core.written_delivery_packages_v1
 FOR EACH ROW EXECUTE FUNCTION transcript_core.reject_written_delivery_mutation_v1();
CREATE TRIGGER written_delivery_artifact_immutable_v1
 BEFORE UPDATE OR DELETE ON transcript_core.written_delivery_package_artifacts_v1
 FOR EACH ROW EXECUTE FUNCTION transcript_core.reject_written_delivery_mutation_v1();
REVOKE ALL ON FUNCTION transcript_core.reject_written_delivery_mutation_v1()
 FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION transcript_core.complete_verified_written_export_v1(
 p_production uuid,p_revision uuid,p_object uuid,p_object_version text,
 p_source_revision_sha256 text,p_unit_snapshot_sha256 text,
 p_pdf_sha256 text,p_pdf_byte_size bigint,p_readback_sha256 text,
 p_export_receipt jsonb,p_request_id uuid
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER
SET search_path TO pg_catalog AS $written_complete$
DECLARE uid uuid; claims jsonb; sid uuid; exp_epoch bigint; workspace uuid;
 source_asset transcript_core.assets%ROWTYPE; revision transcript_core.manuscript_revisions%ROWTYPE;
 obj storage.objects%ROWTYPE; asset_id uuid; units_sha text; receipt_sha text; v_package_id uuid;
 prior transcript_core.written_delivery_packages_v1%ROWTYPE; package_id uuid;
BEGIN
 IF p_production IS NULL OR p_revision IS NULL OR p_object IS NULL
  OR p_request_id IS NULL OR p_source_revision_sha256 !~ '^[0-9a-f]{64}$'
  OR p_unit_snapshot_sha256 !~ '^[0-9a-f]{64}$'
  OR p_pdf_sha256 !~ '^[0-9a-f]{64}$' OR p_readback_sha256 IS DISTINCT FROM p_pdf_sha256
  OR p_pdf_byte_size IS NULL OR p_pdf_byte_size NOT BETWEEN 1 AND 536870912
  OR jsonb_typeof(p_export_receipt) IS DISTINCT FROM 'object'
  OR p_export_receipt->'publication_approved' IS DISTINCT FROM 'false'::jsonb
 THEN RAISE EXCEPTION 'exact private written export evidence required' USING ERRCODE='22023'; END IF;

 uid:=auth.uid(); claims:=auth.jwt();
 IF uid IS NULL OR claims->>'role' IS DISTINCT FROM 'authenticated'
  OR coalesce(claims->>'is_anonymous','true')<>'false'
  OR coalesce(claims->>'session_id','') !~ '^[a-f0-9-]{36}$'
  OR coalesce(claims->>'exp','') !~ '^[0-9]{1,12}$'
 THEN RAISE EXCEPTION 'current signed manuscript session required' USING ERRCODE='42501'; END IF;
 sid:=(claims->>'session_id')::uuid; exp_epoch:=(claims->>'exp')::bigint;
 IF exp_epoch<=extract(epoch FROM clock_timestamp()) THEN
  RAISE EXCEPTION 'current signed manuscript session required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM auth.users u JOIN auth.sessions s ON s.user_id=u.id
 WHERE u.id=uid AND s.id=sid AND u.deleted_at IS NULL
  AND u.email_confirmed_at IS NOT NULL
  AND (u.banned_until IS NULL OR u.banned_until<=clock_timestamp())
  AND (s.not_after IS NULL OR s.not_after>clock_timestamp()) FOR SHARE OF u,s;
 IF NOT FOUND THEN RAISE EXCEPTION 'current signed manuscript session required' USING ERRCODE='42501'; END IF;

 SELECT p.workspace_id INTO workspace FROM transcript_core.productions p
 WHERE p.id=p_production AND p.status<>'archived' FOR UPDATE;
 IF workspace IS NULL THEN RAISE EXCEPTION 'current manuscript production required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM transcript_core.workspace_memberships m
 WHERE m.workspace_id=workspace AND m.user_id=uid AND m.role IN ('owner','editor') FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'current manuscript editor required' USING ERRCODE='42501'; END IF;
 SELECT mr.* INTO revision FROM transcript_core.manuscript_revisions mr
 JOIN transcript_core.production_sources ps ON ps.production_id=p_production
  AND ps.manuscript_revision_id=mr.id AND ps.script_revision_id IS NULL
 JOIN transcript_core.manuscript_documents md ON md.id=mr.manuscript_document_id
 WHERE mr.id=p_revision AND md.workspace_id=workspace
  AND mr.content_hash=p_source_revision_sha256 FOR SHARE OF mr,ps,md;
 IF revision.id IS NULL THEN RAISE EXCEPTION 'selected native manuscript revision changed' USING ERRCODE='23514'; END IF;
 SELECT a.* INTO source_asset FROM transcript_core.assets a
 WHERE a.id=revision.source_asset_id AND a.workspace_id=workspace
  AND a.provenance_class='manuscript_source'
  AND a.storage_bucket='transcript-core-script-sources' FOR SHARE;
 IF source_asset.id IS NULL THEN RAISE EXCEPTION 'native manuscript source asset unavailable' USING ERRCODE='23514'; END IF;

 SELECT encode(sha256(convert_to(coalesce(jsonb_agg(jsonb_build_object(
   'sequence',n.sequence,'kind',n.unit_kind,'chapterKey',n.chapter_key,
   'chapterTitle',n.chapter_title,'povKey',n.pov_key,'povDisplayName',n.pov_display_name,
   'text',n.text,'sourceAnchor',n.source_anchor) ORDER BY n.sequence)::text,'[]'),'UTF8')),'hex')
 INTO units_sha FROM transcript_core.narration_units n
 WHERE n.manuscript_revision_id=p_revision;
 IF units_sha IS DISTINCT FROM p_unit_snapshot_sha256 THEN
  RAISE EXCEPTION 'native written export does not match ordered manuscript units' USING ERRCODE='23514'; END IF;
 obj:=transcript_core.require_verified_written_object_v1(workspace,p_object,p_object_version,p_pdf_byte_size);
 receipt_sha:=encode(sha256(convert_to(p_export_receipt::text,'UTF8')),'hex');
 IF p_export_receipt->>'productionId' IS DISTINCT FROM p_production::text
  OR p_export_receipt->>'manuscriptRevisionId' IS DISTINCT FROM p_revision::text
  OR p_export_receipt->>'sourceRevisionSha256' IS DISTINCT FROM p_source_revision_sha256
  OR p_export_receipt->>'unitSnapshotSha256' IS DISTINCT FROM units_sha
  OR p_export_receipt->>'pdfSha256' IS DISTINCT FROM p_pdf_sha256
  OR p_export_receipt->>'byteSize' IS DISTINCT FROM p_pdf_byte_size::text
  OR p_export_receipt->>'objectId' IS DISTINCT FROM p_object::text
  OR p_export_receipt->>'objectVersion' IS DISTINCT FROM p_object_version
 THEN RAISE EXCEPTION 'written export receipt identity mismatch' USING ERRCODE='23514'; END IF;
 SELECT * INTO prior FROM transcript_core.written_delivery_packages_v1
 WHERE production_id=p_production AND manuscript_revision_id=p_revision
  AND operation_request_id=p_request_id;
 IF prior.package_id IS NOT NULL THEN
  IF prior.artifact_sha256 IS DISTINCT FROM p_pdf_sha256
   OR prior.source_revision_sha256 IS DISTINCT FROM p_source_revision_sha256
   OR prior.unit_snapshot_sha256 IS DISTINCT FROM units_sha
   OR prior.asset_id IS DISTINCT FROM (
    SELECT a.id FROM transcript_core.assets a
    WHERE a.workspace_id=workspace AND a.storage_bucket=obj.bucket_id AND a.storage_path=obj.name)
   OR prior.export_receipt_sha256 IS DISTINCT FROM receipt_sha
   OR prior.object_id IS DISTINCT FROM p_object OR prior.object_version IS DISTINCT FROM p_object_version
  THEN RAISE EXCEPTION 'conflicting written export replay' USING ERRCODE='23505'; END IF;
  RETURN jsonb_build_object('contractVersion','transcript_core_written_delivery_v1',
   'packageId',prior.package_id,'assetId',prior.asset_id,'alreadyExists',true);
 END IF;

 INSERT INTO transcript_core.assets(workspace_id,provenance_class,storage_bucket,storage_path,
  content_hash,mime_type,byte_size)
 VALUES(workspace,'written_export',obj.bucket_id,obj.name,p_pdf_sha256,'application/pdf',p_pdf_byte_size)
 ON CONFLICT(workspace_id,storage_bucket,storage_path) DO NOTHING;
 SELECT a.id INTO asset_id FROM transcript_core.assets a
 WHERE a.workspace_id=workspace AND a.storage_bucket=obj.bucket_id AND a.storage_path=obj.name
  AND a.provenance_class='written_export' AND a.content_hash=p_pdf_sha256
  AND a.mime_type='application/pdf' AND a.byte_size=p_pdf_byte_size FOR SHARE;
 IF asset_id IS NULL THEN RAISE EXCEPTION 'existing Storage asset conflicts with written PDF' USING ERRCODE='23505'; END IF;
 INSERT INTO transcript_core.written_delivery_packages_v1(
  operation_request_id,workspace_id,production_id,manuscript_revision_id,source_revision_sha256,
  unit_snapshot_sha256,asset_id,artifact_sha256,byte_size,object_id,object_version,
  export_receipt,export_receipt_sha256,readback_sha256)
 VALUES(p_request_id,workspace,p_production,p_revision,p_source_revision_sha256,units_sha,
  asset_id,p_pdf_sha256,p_pdf_byte_size,p_object,p_object_version,p_export_receipt,
  receipt_sha,p_readback_sha256)
 RETURNING package_id INTO v_package_id;
 INSERT INTO transcript_core.written_delivery_package_artifacts_v1(
  package_id,asset_id,artifact_role,artifact_sha256,byte_size,export_receipt_sha256,readback_sha256)
 VALUES(v_package_id,asset_id,'written_pdf',p_pdf_sha256,p_pdf_byte_size,receipt_sha,p_readback_sha256);
 RETURN jsonb_build_object('contractVersion','transcript_core_written_delivery_v1',
  'packageId',v_package_id,'assetId',asset_id,'exportReceiptSha256',receipt_sha,'alreadyExists',false);
END
$written_complete$;

CREATE FUNCTION transcript_core_callback_v1.private_complete_verified_written_export_v1(
 p_production uuid,p_revision uuid,p_object uuid,p_object_version text,
 p_source_revision_sha256 text,p_unit_snapshot_sha256 text,
 p_pdf_sha256 text,p_pdf_byte_size bigint,p_readback_sha256 text,
 p_export_receipt jsonb,p_request_id uuid
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path TO pg_catalog AS $private_written$
BEGIN
 IF session_user<>'transcript_core_private_callback_runtime_v1' THEN
  RAISE EXCEPTION 'dedicated private callback runtime required' USING ERRCODE='42501'; END IF;
 RETURN transcript_core.complete_verified_written_export_v1(
  p_production,p_revision,p_object,p_object_version,p_source_revision_sha256,
  p_unit_snapshot_sha256,p_pdf_sha256,p_pdf_byte_size,p_readback_sha256,
  p_export_receipt,p_request_id);
END
$private_written$;
REVOKE ALL ON FUNCTION transcript_core_callback_v1.private_complete_verified_written_export_v1(
 uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb,uuid)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1;
GRANT EXECUTE ON FUNCTION transcript_core_callback_v1.private_complete_verified_written_export_v1(
 uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb,uuid)
 TO transcript_core_private_callback_executor_v1;

-- One shared package-source view keeps downstream Radio consumers independent
-- of the audio package table for written PDF realizations.
CREATE VIEW titus.radio_verified_artifact_packages_v1 AS
 SELECT b.delivery_package_id AS package_id,b.asset_id,b.artifact_role,
  b.artifact_sha256,b.byte_size,b.source_master_sha256,b.export_receipt_sha256
 FROM transcript_core.delivery_package_artifacts b
 UNION ALL
 SELECT b.package_id,b.asset_id,b.artifact_role,b.artifact_sha256,b.byte_size,
  NULL::text AS source_master_sha256,b.export_receipt_sha256
 FROM transcript_core.written_delivery_package_artifacts_v1 b;
REVOKE ALL ON titus.radio_verified_artifact_packages_v1 FROM PUBLIC,anon,authenticated,service_role;

ALTER TABLE titus.radio_verified_artifact_admissions_v1
 ALTER COLUMN source_master_sha256 DROP NOT NULL,
 ADD COLUMN source_revision_sha256 text,
 ADD CONSTRAINT radio_written_revision_hash_shape_v1 CHECK (
  (artifact_role='listening_mp3' AND source_master_sha256 IS NOT NULL AND source_revision_sha256 IS NULL)
  OR (artifact_role='written_pdf' AND source_master_sha256 IS NULL
      AND source_revision_sha256~'^[0-9a-f]{64}$')
 ),
 ADD CONSTRAINT radio_written_package_fk_v1 FOREIGN KEY(written_delivery_package_id)
  REFERENCES transcript_core.written_delivery_packages_v1(package_id) ON DELETE RESTRICT;


-- Radio consumes the native PDF package only after the trusted callback
-- confirms its independent institutional Work/Expression/Manifestation map.
CREATE FUNCTION transcript_core_callback_v1.private_admit_radio_written_pdf_v1(
 p_ledger uuid,p_production uuid,p_revision uuid,
 p_work uuid,p_expression uuid,p_manifestation uuid,p_request_id uuid,
 p_object uuid,p_object_version text,p_source_revision_sha256 text,
 p_unit_snapshot_sha256 text,p_pdf_sha256 text,p_pdf_byte_size bigint,
 p_readback_sha256 text,p_export_receipt jsonb
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path TO pg_catalog AS $radio_written_callback$
DECLARE binding titus.radio_transcript_source_bindings_v1%ROWTYPE;
 native_receipt jsonb; package_id uuid; asset_id uuid; receipt_sha text;
 package transcript_core.written_delivery_packages_v1%ROWTYPE;
 admission titus.radio_verified_artifact_admissions_v1%ROWTYPE; verify_receipt jsonb;
BEGIN
 IF session_user<>'transcript_core_private_callback_runtime_v1' THEN
  RAISE EXCEPTION 'dedicated private callback runtime required' USING ERRCODE='42501'; END IF;
 IF p_ledger IS NULL OR p_production IS NULL OR p_revision IS NULL
  OR p_work IS NULL OR p_expression IS NULL OR p_manifestation IS NULL
  OR p_request_id IS NULL OR p_object IS NULL
  OR p_source_revision_sha256 !~ '^[0-9a-f]{64}$'
  OR p_unit_snapshot_sha256 !~ '^[0-9a-f]{64}$'
  OR p_pdf_sha256 !~ '^[0-9a-f]{64}$'
  OR p_readback_sha256 IS DISTINCT FROM p_pdf_sha256
 THEN RAISE EXCEPTION 'exact written Edition export admission required' USING ERRCODE='22023'; END IF;

 SELECT * INTO binding FROM titus.radio_transcript_source_bindings_v1 b
 WHERE b.ledger_id=p_ledger AND b.production_id=p_production
  AND b.manuscript_revision_id=p_revision AND b.work_id=p_work
  AND b.expression_id=p_expression AND b.manifestation_id=p_manifestation
 FOR SHARE;
 IF binding.binding_id IS NULL THEN
  RAISE EXCEPTION 'current institutional WEM source binding required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM wnph.historical_works w
 JOIN wnph.expressions e ON e.id=p_expression AND e.work_id=w.id
 JOIN wnph.expression_manifestations em ON em.expression_id=e.id AND em.manifestation_id=p_manifestation
 JOIN wnph.manifestations m ON m.id=p_manifestation AND m.status='established'
 WHERE w.id=p_work FOR SHARE OF w,e,em,m;
 IF NOT FOUND THEN RAISE EXCEPTION 'exact canonical WEM correspondence required' USING ERRCODE='42501'; END IF;

 native_receipt:=transcript_core_callback_v1.private_complete_verified_written_export_v1(
  p_production,p_revision,p_object,p_object_version,p_source_revision_sha256,
  p_unit_snapshot_sha256,p_pdf_sha256,p_pdf_byte_size,p_readback_sha256,
  p_export_receipt,p_request_id);
 package_id:=(native_receipt->>'packageId')::uuid;
 asset_id:=(native_receipt->>'assetId')::uuid;
 IF package_id IS NULL OR asset_id IS NULL THEN
  RAISE EXCEPTION 'native Transcript Core written package missing' USING ERRCODE='23514'; END IF;
 SELECT * INTO STRICT package FROM transcript_core.written_delivery_packages_v1 p
 WHERE p.package_id=package_id AND p.production_id=p_production
  AND p.manuscript_revision_id=p_revision AND p.asset_id=asset_id
  AND p.source_revision_sha256=p_source_revision_sha256
  AND p.unit_snapshot_sha256=p_unit_snapshot_sha256
  AND p.artifact_sha256=p_pdf_sha256 AND p.readback_sha256=p_pdf_sha256
  AND p.export_receipt_sha256=native_receipt->>'exportReceiptSha256'
 FOR SHARE;
 PERFORM 1 FROM transcript_core.written_delivery_package_artifacts_v1 a
 JOIN transcript_core.assets x ON x.id=a.asset_id
 WHERE a.package_id=package_id AND a.asset_id=asset_id
  AND a.artifact_role='written_pdf' AND a.artifact_sha256=p_pdf_sha256
  AND a.readback_sha256=p_pdf_sha256 AND a.byte_size=p_pdf_byte_size
  AND x.workspace_id=package.workspace_id AND x.provenance_class='written_export'
  AND x.storage_bucket='transcript-core-generated-renders'
  AND x.content_hash=p_pdf_sha256 AND x.mime_type='application/pdf'
  AND x.byte_size=p_pdf_byte_size
 FOR SHARE OF a,x;
 IF NOT FOUND THEN RAISE EXCEPTION 'native written PDF asset correspondence required' USING ERRCODE='23514'; END IF;

 receipt_sha:=encode(sha256(convert_to(native_receipt::text,'UTF8')),'hex');
 verify_receipt:=jsonb_build_object('contractVersion','titus_radio_written_artifact_verified_v1',
  'sourceBindingId',binding.binding_id,'writtenPackageId',package_id,'assetId',asset_id,
  'workId',p_work,'expressionId',p_expression,'manifestationId',p_manifestation,
  'sourceRevisionSha256',p_source_revision_sha256,'unitSnapshotSha256',p_unit_snapshot_sha256,
  'artifactSha256',p_pdf_sha256,'byteSize',p_pdf_byte_size,'readbackSha256',p_readback_sha256,
  'exportReceiptSha256',package.export_receipt_sha256,'nativeReceiptSha256',receipt_sha,
  'publication_approved',false);
 SELECT * INTO admission FROM titus.radio_verified_artifact_admissions_v1 a
 WHERE a.admission_key='radio-written-request:'||p_request_id::text;
 IF admission.admission_id IS NOT NULL THEN
  IF admission.work_id IS DISTINCT FROM p_work
   OR admission.expression_id IS DISTINCT FROM p_expression
   OR admission.manifestation_id IS DISTINCT FROM p_manifestation
   OR admission.written_delivery_package_id IS DISTINCT FROM package_id
   OR admission.asset_id IS DISTINCT FROM asset_id
   OR admission.artifact_sha256 IS DISTINCT FROM p_pdf_sha256
   OR admission.source_revision_sha256 IS DISTINCT FROM p_source_revision_sha256
   OR admission.export_receipt_sha256 IS DISTINCT FROM package.export_receipt_sha256
   OR admission.readback_sha256 IS DISTINCT FROM p_readback_sha256
   OR admission.verification_receipt_sha256 IS DISTINCT FROM encode(sha256(convert_to(verify_receipt::text,'UTF8')),'hex')
  THEN RAISE EXCEPTION 'conflicting written artifact replay' USING ERRCODE='23505'; END IF;
  RETURN jsonb_build_object('contractVersion','titus_radio_verified_artifact_admission_v1',
   'admissionId',admission.admission_id,'alreadyExists',true,'publication_approved',false);
 END IF;
 INSERT INTO titus.radio_verified_artifact_admissions_v1(
  admission_key,work_id,expression_id,manifestation_id,delivery_package_id,
  written_delivery_package_id,asset_id,artifact_role,artifact_sha256,byte_size,
  source_master_sha256,source_revision_sha256,export_receipt_sha256,readback_sha256,
  verification_receipt_sha256,verified_at,source_job_id,source_job_attempt,
  source_worker_id,source_assignment_revision,completion_receipt_sha256)
 VALUES('radio-written-request:'||p_request_id::text,p_work,p_expression,p_manifestation,
  NULL,package_id,asset_id,'written_pdf',p_pdf_sha256,p_pdf_byte_size,NULL,
  p_source_revision_sha256,package.export_receipt_sha256,p_readback_sha256,
  encode(sha256(convert_to(verify_receipt::text,'UTF8')),'hex'),clock_timestamp(),
  NULL,NULL,NULL,NULL,NULL)
 RETURNING * INTO admission;
 RETURN jsonb_build_object('contractVersion','titus_radio_verified_artifact_admission_v1',
  'admissionId',admission.admission_id,'alreadyExists',false,'publication_approved',false);
END
$radio_written_callback$;
REVOKE ALL ON FUNCTION transcript_core_callback_v1.private_admit_radio_written_pdf_v1(
 uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1;
GRANT EXECUTE ON FUNCTION transcript_core_callback_v1.private_admit_radio_written_pdf_v1(
 uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb)
 TO transcript_core_private_callback_executor_v1;

  OR coalesce(claims->>'exp','') !~ '^[0-9]{1,12} (
 package_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 operation_request_id uuid NOT NULL,
 workspace_id uuid NOT NULL REFERENCES transcript_core.workspaces(id) ON DELETE RESTRICT,
 production_id uuid NOT NULL REFERENCES transcript_core.productions(id) ON DELETE RESTRICT,
 manuscript_revision_id uuid NOT NULL REFERENCES transcript_core.manuscript_revisions(id) ON DELETE RESTRICT,
 source_revision_sha256 text NOT NULL CHECK(source_revision_sha256~'^[0-9a-f]{64}$'),
 unit_snapshot_sha256 text NOT NULL CHECK(unit_snapshot_sha256~'^[0-9a-f]{64}$'),
 asset_id uuid NOT NULL REFERENCES transcript_core.assets(id) ON DELETE RESTRICT,
 artifact_sha256 text NOT NULL CHECK(artifact_sha256~'^[0-9a-f]{64}$'),
 byte_size bigint NOT NULL CHECK(byte_size BETWEEN 1 AND 536870912),
 object_id uuid NOT NULL,
 object_version text NOT NULL CHECK(length(object_version) BETWEEN 1 AND 200),
 export_receipt jsonb NOT NULL CHECK(jsonb_typeof(export_receipt)='object'),
 export_receipt_sha256 text NOT NULL CHECK(export_receipt_sha256~'^[0-9a-f]{64}$'),
 readback_sha256 text NOT NULL CHECK(readback_sha256~'^[0-9a-f]{64}$'),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 CHECK(artifact_sha256=readback_sha256),
 UNIQUE(production_id,manuscript_revision_id,artifact_sha256),
 UNIQUE(production_id,manuscript_revision_id,operation_request_id)
);
CREATE TABLE transcript_core.written_delivery_package_artifacts_v1 (
 package_id uuid NOT NULL REFERENCES transcript_core.written_delivery_packages_v1(package_id) ON DELETE RESTRICT,
 asset_id uuid NOT NULL REFERENCES transcript_core.assets(id) ON DELETE RESTRICT,
 artifact_role text NOT NULL CHECK(artifact_role='written_pdf'),
 artifact_sha256 text NOT NULL CHECK(artifact_sha256~'^[0-9a-f]{64}$'),
 byte_size bigint NOT NULL CHECK(byte_size BETWEEN 1 AND 536870912),
 export_receipt_sha256 text NOT NULL CHECK(export_receipt_sha256~'^[0-9a-f]{64}$'),
 readback_sha256 text NOT NULL CHECK(readback_sha256~'^[0-9a-f]{64}$'),
 PRIMARY KEY(package_id,artifact_role),
 UNIQUE(asset_id),
 CHECK(artifact_sha256=readback_sha256)
);
ALTER TABLE transcript_core.written_delivery_packages_v1 ENABLE ROW LEVEL SECURITY;
ALTER TABLE transcript_core.written_delivery_package_artifacts_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON transcript_core.written_delivery_packages_v1,
 transcript_core.written_delivery_package_artifacts_v1 FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION transcript_core.reject_written_delivery_mutation_v1()
RETURNS trigger LANGUAGE plpgsql SET search_path TO pg_catalog AS $written_immutable$
BEGIN
 RAISE EXCEPTION 'native written export receipts are immutable' USING ERRCODE='55000';
END
$written_immutable$;
CREATE TRIGGER written_delivery_package_immutable_v1
 BEFORE UPDATE OR DELETE ON transcript_core.written_delivery_packages_v1
 FOR EACH ROW EXECUTE FUNCTION transcript_core.reject_written_delivery_mutation_v1();
CREATE TRIGGER written_delivery_artifact_immutable_v1
 BEFORE UPDATE OR DELETE ON transcript_core.written_delivery_package_artifacts_v1
 FOR EACH ROW EXECUTE FUNCTION transcript_core.reject_written_delivery_mutation_v1();
REVOKE ALL ON FUNCTION transcript_core.reject_written_delivery_mutation_v1()
 FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION transcript_core.complete_verified_written_export_v1(
 p_production uuid,p_revision uuid,p_object uuid,p_object_version text,
 p_source_revision_sha256 text,p_unit_snapshot_sha256 text,
 p_pdf_sha256 text,p_pdf_byte_size bigint,p_readback_sha256 text,
 p_export_receipt jsonb,p_request_id uuid
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER
SET search_path TO pg_catalog AS $written_complete$
DECLARE uid uuid; claims jsonb; sid uuid; exp_epoch bigint; workspace uuid;
 source_asset transcript_core.assets%ROWTYPE; revision transcript_core.manuscript_revisions%ROWTYPE;
 obj storage.objects%ROWTYPE; asset_id uuid; units_sha text; receipt_sha text; v_package_id uuid;
 prior transcript_core.written_delivery_packages_v1%ROWTYPE; package_id uuid;
BEGIN
 IF p_production IS NULL OR p_revision IS NULL OR p_object IS NULL
  OR p_request_id IS NULL OR p_source_revision_sha256 !~ '^[0-9a-f]{64}$'
  OR p_unit_snapshot_sha256 !~ '^[0-9a-f]{64}$'
  OR p_pdf_sha256 !~ '^[0-9a-f]{64}$' OR p_readback_sha256 IS DISTINCT FROM p_pdf_sha256
  OR p_pdf_byte_size IS NULL OR p_pdf_byte_size NOT BETWEEN 1 AND 536870912
  OR jsonb_typeof(p_export_receipt) IS DISTINCT FROM 'object'
  OR p_export_receipt->'publication_approved' IS DISTINCT FROM 'false'::jsonb
 THEN RAISE EXCEPTION 'exact private written export evidence required' USING ERRCODE='22023'; END IF;

 uid:=auth.uid(); claims:=auth.jwt();
 IF uid IS NULL OR claims->>'role' IS DISTINCT FROM 'authenticated'
  OR coalesce(claims->>'is_anonymous','true')<>'false'
  OR coalesce(claims->>'session_id','') !~ '^[a-f0-9-]{36}$'
  OR coalesce(claims->>'exp','') !~ '^[0-9]{1,12}$'
 THEN RAISE EXCEPTION 'current signed manuscript session required' USING ERRCODE='42501'; END IF;
 sid:=(claims->>'session_id')::uuid; exp_epoch:=(claims->>'exp')::bigint;
 IF exp_epoch<=extract(epoch FROM clock_timestamp()) THEN
  RAISE EXCEPTION 'current signed manuscript session required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM auth.users u JOIN auth.sessions s ON s.user_id=u.id
 WHERE u.id=uid AND s.id=sid AND u.deleted_at IS NULL
  AND u.email_confirmed_at IS NOT NULL
  AND (u.banned_until IS NULL OR u.banned_until<=clock_timestamp())
  AND (s.not_after IS NULL OR s.not_after>clock_timestamp()) FOR SHARE OF u,s;
 IF NOT FOUND THEN RAISE EXCEPTION 'current signed manuscript session required' USING ERRCODE='42501'; END IF;

 SELECT p.workspace_id INTO workspace FROM transcript_core.productions p
 WHERE p.id=p_production AND p.status<>'archived' FOR UPDATE;
 IF workspace IS NULL THEN RAISE EXCEPTION 'current manuscript production required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM transcript_core.workspace_memberships m
 WHERE m.workspace_id=workspace AND m.user_id=uid AND m.role IN ('owner','editor') FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'current manuscript editor required' USING ERRCODE='42501'; END IF;
 SELECT mr.* INTO revision FROM transcript_core.manuscript_revisions mr
 JOIN transcript_core.production_sources ps ON ps.production_id=p_production
  AND ps.manuscript_revision_id=mr.id AND ps.script_revision_id IS NULL
 JOIN transcript_core.manuscript_documents md ON md.id=mr.manuscript_document_id
 WHERE mr.id=p_revision AND md.workspace_id=workspace
  AND mr.content_hash=p_source_revision_sha256 FOR SHARE OF mr,ps,md;
 IF revision.id IS NULL THEN RAISE EXCEPTION 'selected native manuscript revision changed' USING ERRCODE='23514'; END IF;
 SELECT a.* INTO source_asset FROM transcript_core.assets a
 WHERE a.id=revision.source_asset_id AND a.workspace_id=workspace
  AND a.provenance_class='manuscript_source'
  AND a.storage_bucket='transcript-core-script-sources' FOR SHARE;
 IF source_asset.id IS NULL THEN RAISE EXCEPTION 'native manuscript source asset unavailable' USING ERRCODE='23514'; END IF;

 SELECT encode(sha256(convert_to(coalesce(jsonb_agg(jsonb_build_object(
   'sequence',n.sequence,'kind',n.unit_kind,'chapterKey',n.chapter_key,
   'chapterTitle',n.chapter_title,'povKey',n.pov_key,'povDisplayName',n.pov_display_name,
   'text',n.text,'sourceAnchor',n.source_anchor) ORDER BY n.sequence)::text,'[]'),'UTF8')),'hex')
 INTO units_sha FROM transcript_core.narration_units n
 WHERE n.manuscript_revision_id=p_revision;
 IF units_sha IS DISTINCT FROM p_unit_snapshot_sha256 THEN
  RAISE EXCEPTION 'native written export does not match ordered manuscript units' USING ERRCODE='23514'; END IF;
 obj:=transcript_core.require_verified_written_object_v1(workspace,p_object,p_object_version,p_pdf_byte_size);
 receipt_sha:=encode(sha256(convert_to(p_export_receipt::text,'UTF8')),'hex');
 IF p_export_receipt->>'productionId' IS DISTINCT FROM p_production::text
  OR p_export_receipt->>'manuscriptRevisionId' IS DISTINCT FROM p_revision::text
  OR p_export_receipt->>'sourceRevisionSha256' IS DISTINCT FROM p_source_revision_sha256
  OR p_export_receipt->>'unitSnapshotSha256' IS DISTINCT FROM units_sha
  OR p_export_receipt->>'pdfSha256' IS DISTINCT FROM p_pdf_sha256
  OR p_export_receipt->>'byteSize' IS DISTINCT FROM p_pdf_byte_size::text
  OR p_export_receipt->>'objectId' IS DISTINCT FROM p_object::text
  OR p_export_receipt->>'objectVersion' IS DISTINCT FROM p_object_version
 THEN RAISE EXCEPTION 'written export receipt identity mismatch' USING ERRCODE='23514'; END IF;
 SELECT * INTO prior FROM transcript_core.written_delivery_packages_v1
 WHERE production_id=p_production AND manuscript_revision_id=p_revision
  AND operation_request_id=p_request_id;
 IF prior.package_id IS NOT NULL THEN
  IF prior.artifact_sha256 IS DISTINCT FROM p_pdf_sha256
   OR prior.source_revision_sha256 IS DISTINCT FROM p_source_revision_sha256
   OR prior.unit_snapshot_sha256 IS DISTINCT FROM units_sha
   OR prior.asset_id IS DISTINCT FROM (
    SELECT a.id FROM transcript_core.assets a
    WHERE a.workspace_id=workspace AND a.storage_bucket=obj.bucket_id AND a.storage_path=obj.name)
   OR prior.export_receipt_sha256 IS DISTINCT FROM receipt_sha
   OR prior.object_id IS DISTINCT FROM p_object OR prior.object_version IS DISTINCT FROM p_object_version
  THEN RAISE EXCEPTION 'conflicting written export replay' USING ERRCODE='23505'; END IF;
  RETURN jsonb_build_object('contractVersion','transcript_core_written_delivery_v1',
   'packageId',prior.package_id,'assetId',prior.asset_id,'alreadyExists',true);
 END IF;

 INSERT INTO transcript_core.assets(workspace_id,provenance_class,storage_bucket,storage_path,
  content_hash,mime_type,byte_size)
 VALUES(workspace,'written_export',obj.bucket_id,obj.name,p_pdf_sha256,'application/pdf',p_pdf_byte_size)
 ON CONFLICT(workspace_id,storage_bucket,storage_path) DO NOTHING;
 SELECT a.id INTO asset_id FROM transcript_core.assets a
 WHERE a.workspace_id=workspace AND a.storage_bucket=obj.bucket_id AND a.storage_path=obj.name
  AND a.provenance_class='written_export' AND a.content_hash=p_pdf_sha256
  AND a.mime_type='application/pdf' AND a.byte_size=p_pdf_byte_size FOR SHARE;
 IF asset_id IS NULL THEN RAISE EXCEPTION 'existing Storage asset conflicts with written PDF' USING ERRCODE='23505'; END IF;
 INSERT INTO transcript_core.written_delivery_packages_v1(
  operation_request_id,workspace_id,production_id,manuscript_revision_id,source_revision_sha256,
  unit_snapshot_sha256,asset_id,artifact_sha256,byte_size,object_id,object_version,
  export_receipt,export_receipt_sha256,readback_sha256)
 VALUES(p_request_id,workspace,p_production,p_revision,p_source_revision_sha256,units_sha,
  asset_id,p_pdf_sha256,p_pdf_byte_size,p_object,p_object_version,p_export_receipt,
  receipt_sha,p_readback_sha256)
 RETURNING package_id INTO v_package_id;
 INSERT INTO transcript_core.written_delivery_package_artifacts_v1(
  package_id,asset_id,artifact_role,artifact_sha256,byte_size,export_receipt_sha256,readback_sha256)
 VALUES(v_package_id,asset_id,'written_pdf',p_pdf_sha256,p_pdf_byte_size,receipt_sha,p_readback_sha256);
 RETURN jsonb_build_object('contractVersion','transcript_core_written_delivery_v1',
  'packageId',v_package_id,'assetId',asset_id,'exportReceiptSha256',receipt_sha,'alreadyExists',false);
END
$written_complete$;

CREATE FUNCTION transcript_core_callback_v1.private_complete_verified_written_export_v1(
 p_production uuid,p_revision uuid,p_object uuid,p_object_version text,
 p_source_revision_sha256 text,p_unit_snapshot_sha256 text,
 p_pdf_sha256 text,p_pdf_byte_size bigint,p_readback_sha256 text,
 p_export_receipt jsonb,p_request_id uuid
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path TO pg_catalog AS $private_written$
BEGIN
 IF session_user<>'transcript_core_private_callback_runtime_v1' THEN
  RAISE EXCEPTION 'dedicated private callback runtime required' USING ERRCODE='42501'; END IF;
 RETURN transcript_core.complete_verified_written_export_v1(
  p_production,p_revision,p_object,p_object_version,p_source_revision_sha256,
  p_unit_snapshot_sha256,p_pdf_sha256,p_pdf_byte_size,p_readback_sha256,
  p_export_receipt,p_request_id);
END
$private_written$;
REVOKE ALL ON FUNCTION transcript_core_callback_v1.private_complete_verified_written_export_v1(
 uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb,uuid)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1;
GRANT EXECUTE ON FUNCTION transcript_core_callback_v1.private_complete_verified_written_export_v1(
 uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb,uuid)
 TO transcript_core_private_callback_executor_v1;

-- One shared package-source view keeps downstream Radio consumers independent
-- of the audio package table for written PDF realizations.
CREATE VIEW titus.radio_verified_artifact_packages_v1 AS
 SELECT b.delivery_package_id AS package_id,b.asset_id,b.artifact_role,
  b.artifact_sha256,b.byte_size,b.source_master_sha256,b.export_receipt_sha256
 FROM transcript_core.delivery_package_artifacts b
 UNION ALL
 SELECT b.package_id,b.asset_id,b.artifact_role,b.artifact_sha256,b.byte_size,
  NULL::text AS source_master_sha256,b.export_receipt_sha256
 FROM transcript_core.written_delivery_package_artifacts_v1 b;
REVOKE ALL ON titus.radio_verified_artifact_packages_v1 FROM PUBLIC,anon,authenticated,service_role;

ALTER TABLE titus.radio_verified_artifact_admissions_v1
 ALTER COLUMN source_master_sha256 DROP NOT NULL,
 ADD COLUMN source_revision_sha256 text,
 ADD CONSTRAINT radio_written_revision_hash_shape_v1 CHECK (
  (artifact_role='listening_mp3' AND source_master_sha256 IS NOT NULL AND source_revision_sha256 IS NULL)
  OR (artifact_role='written_pdf' AND source_master_sha256 IS NULL
      AND source_revision_sha256~'^[0-9a-f]{64}$')
 ),
 ADD CONSTRAINT radio_written_package_fk_v1 FOREIGN KEY(written_delivery_package_id)
  REFERENCES transcript_core.written_delivery_packages_v1(package_id) ON DELETE RESTRICT;


-- Radio consumes the native PDF package only after the trusted callback
-- confirms its independent institutional Work/Expression/Manifestation map.
CREATE FUNCTION transcript_core_callback_v1.private_admit_radio_written_pdf_v1(
 p_ledger uuid,p_production uuid,p_revision uuid,
 p_work uuid,p_expression uuid,p_manifestation uuid,p_request_id uuid,
 p_object uuid,p_object_version text,p_source_revision_sha256 text,
 p_unit_snapshot_sha256 text,p_pdf_sha256 text,p_pdf_byte_size bigint,
 p_readback_sha256 text,p_export_receipt jsonb
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path TO pg_catalog AS $radio_written_callback$
DECLARE binding titus.radio_transcript_source_bindings_v1%ROWTYPE;
 native_receipt jsonb; package_id uuid; asset_id uuid; receipt_sha text;
 package transcript_core.written_delivery_packages_v1%ROWTYPE;
 admission titus.radio_verified_artifact_admissions_v1%ROWTYPE; verify_receipt jsonb;
BEGIN
 IF session_user<>'transcript_core_private_callback_runtime_v1' THEN
  RAISE EXCEPTION 'dedicated private callback runtime required' USING ERRCODE='42501'; END IF;
 IF p_ledger IS NULL OR p_production IS NULL OR p_revision IS NULL
  OR p_work IS NULL OR p_expression IS NULL OR p_manifestation IS NULL
  OR p_request_id IS NULL OR p_object IS NULL
  OR p_source_revision_sha256 !~ '^[0-9a-f]{64}$'
  OR p_unit_snapshot_sha256 !~ '^[0-9a-f]{64}$'
  OR p_pdf_sha256 !~ '^[0-9a-f]{64}$'
  OR p_readback_sha256 IS DISTINCT FROM p_pdf_sha256
 THEN RAISE EXCEPTION 'exact written Edition export admission required' USING ERRCODE='22023'; END IF;

 SELECT * INTO binding FROM titus.radio_transcript_source_bindings_v1 b
 WHERE b.ledger_id=p_ledger AND b.production_id=p_production
  AND b.manuscript_revision_id=p_revision AND b.work_id=p_work
  AND b.expression_id=p_expression AND b.manifestation_id=p_manifestation
 FOR SHARE;
 IF binding.binding_id IS NULL THEN
  RAISE EXCEPTION 'current institutional WEM source binding required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM wnph.historical_works w
 JOIN wnph.expressions e ON e.id=p_expression AND e.work_id=w.id
 JOIN wnph.expression_manifestations em ON em.expression_id=e.id AND em.manifestation_id=p_manifestation
 JOIN wnph.manifestations m ON m.id=p_manifestation AND m.status='established'
 WHERE w.id=p_work FOR SHARE OF w,e,em,m;
 IF NOT FOUND THEN RAISE EXCEPTION 'exact canonical WEM correspondence required' USING ERRCODE='42501'; END IF;

 native_receipt:=transcript_core_callback_v1.private_complete_verified_written_export_v1(
  p_production,p_revision,p_object,p_object_version,p_source_revision_sha256,
  p_unit_snapshot_sha256,p_pdf_sha256,p_pdf_byte_size,p_readback_sha256,
  p_export_receipt,p_request_id);
 package_id:=(native_receipt->>'packageId')::uuid;
 asset_id:=(native_receipt->>'assetId')::uuid;
 IF package_id IS NULL OR asset_id IS NULL THEN
  RAISE EXCEPTION 'native Transcript Core written package missing' USING ERRCODE='23514'; END IF;
 SELECT * INTO STRICT package FROM transcript_core.written_delivery_packages_v1 p
 WHERE p.package_id=package_id AND p.production_id=p_production
  AND p.manuscript_revision_id=p_revision AND p.asset_id=asset_id
  AND p.source_revision_sha256=p_source_revision_sha256
  AND p.unit_snapshot_sha256=p_unit_snapshot_sha256
  AND p.artifact_sha256=p_pdf_sha256 AND p.readback_sha256=p_pdf_sha256
  AND p.export_receipt_sha256=native_receipt->>'exportReceiptSha256'
 FOR SHARE;
 PERFORM 1 FROM transcript_core.written_delivery_package_artifacts_v1 a
 JOIN transcript_core.assets x ON x.id=a.asset_id
 WHERE a.package_id=package_id AND a.asset_id=asset_id
  AND a.artifact_role='written_pdf' AND a.artifact_sha256=p_pdf_sha256
  AND a.readback_sha256=p_pdf_sha256 AND a.byte_size=p_pdf_byte_size
  AND x.workspace_id=package.workspace_id AND x.provenance_class='written_export'
  AND x.storage_bucket='transcript-core-generated-renders'
  AND x.content_hash=p_pdf_sha256 AND x.mime_type='application/pdf'
  AND x.byte_size=p_pdf_byte_size
 FOR SHARE OF a,x;
 IF NOT FOUND THEN RAISE EXCEPTION 'native written PDF asset correspondence required' USING ERRCODE='23514'; END IF;

 receipt_sha:=encode(sha256(convert_to(native_receipt::text,'UTF8')),'hex');
 verify_receipt:=jsonb_build_object('contractVersion','titus_radio_written_artifact_verified_v1',
  'sourceBindingId',binding.binding_id,'writtenPackageId',package_id,'assetId',asset_id,
  'workId',p_work,'expressionId',p_expression,'manifestationId',p_manifestation,
  'sourceRevisionSha256',p_source_revision_sha256,'unitSnapshotSha256',p_unit_snapshot_sha256,
  'artifactSha256',p_pdf_sha256,'byteSize',p_pdf_byte_size,'readbackSha256',p_readback_sha256,
  'exportReceiptSha256',package.export_receipt_sha256,'nativeReceiptSha256',receipt_sha,
  'publication_approved',false);
 SELECT * INTO admission FROM titus.radio_verified_artifact_admissions_v1 a
 WHERE a.admission_key='radio-written-request:'||p_request_id::text;
 IF admission.admission_id IS NOT NULL THEN
  IF admission.work_id IS DISTINCT FROM p_work
   OR admission.expression_id IS DISTINCT FROM p_expression
   OR admission.manifestation_id IS DISTINCT FROM p_manifestation
   OR admission.written_delivery_package_id IS DISTINCT FROM package_id
   OR admission.asset_id IS DISTINCT FROM asset_id
   OR admission.artifact_sha256 IS DISTINCT FROM p_pdf_sha256
   OR admission.source_revision_sha256 IS DISTINCT FROM p_source_revision_sha256
   OR admission.export_receipt_sha256 IS DISTINCT FROM package.export_receipt_sha256
   OR admission.readback_sha256 IS DISTINCT FROM p_readback_sha256
   OR admission.verification_receipt_sha256 IS DISTINCT FROM encode(sha256(convert_to(verify_receipt::text,'UTF8')),'hex')
  THEN RAISE EXCEPTION 'conflicting written artifact replay' USING ERRCODE='23505'; END IF;
  RETURN jsonb_build_object('contractVersion','titus_radio_verified_artifact_admission_v1',
   'admissionId',admission.admission_id,'alreadyExists',true,'publication_approved',false);
 END IF;
 INSERT INTO titus.radio_verified_artifact_admissions_v1(
  admission_key,work_id,expression_id,manifestation_id,delivery_package_id,
  written_delivery_package_id,asset_id,artifact_role,artifact_sha256,byte_size,
  source_master_sha256,source_revision_sha256,export_receipt_sha256,readback_sha256,
  verification_receipt_sha256,verified_at,source_job_id,source_job_attempt,
  source_worker_id,source_assignment_revision,completion_receipt_sha256)
 VALUES('radio-written-request:'||p_request_id::text,p_work,p_expression,p_manifestation,
  NULL,package_id,asset_id,'written_pdf',p_pdf_sha256,p_pdf_byte_size,NULL,
  p_source_revision_sha256,package.export_receipt_sha256,p_readback_sha256,
  encode(sha256(convert_to(verify_receipt::text,'UTF8')),'hex'),clock_timestamp(),
  NULL,NULL,NULL,NULL,NULL)
 RETURNING * INTO admission;
 RETURN jsonb_build_object('contractVersion','titus_radio_verified_artifact_admission_v1',
  'admissionId',admission.admission_id,'alreadyExists',false,'publication_approved',false);
END
$radio_written_callback$;
REVOKE ALL ON FUNCTION transcript_core_callback_v1.private_admit_radio_written_pdf_v1(
 uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1;
GRANT EXECUTE ON FUNCTION transcript_core_callback_v1.private_admit_radio_written_pdf_v1(
 uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb)
 TO transcript_core_private_callback_executor_v1;

  OR (claims->>'exp')::bigint<=extract(epoch FROM statement_timestamp()) THEN RETURN false; END IF;
 sid:=(claims->>'session_id')::uuid;
 w:=split_part(p_name,'/',1)::uuid; p:=split_part(p_name,'/',2)::uuid;
 RETURN EXISTS(
  SELECT 1 FROM auth.users u JOIN auth.sessions s ON s.user_id=u.id
  JOIN transcript_core.workspace_memberships wm ON wm.user_id=u.id
  JOIN transcript_core.productions pr ON pr.id=p AND pr.workspace_id=wm.workspace_id
  JOIN transcript_core.production_sources ps ON ps.production_id=pr.id
  JOIN transcript_core.manuscript_revisions mr ON mr.id=ps.manuscript_revision_id
  JOIN transcript_core.manuscript_documents md ON md.id=mr.manuscript_document_id
  JOIN transcript_core.assets source ON source.id=mr.source_asset_id
  JOIN storage.buckets b ON b.id=p_bucket AND b.public IS FALSE
  WHERE u.id=uid AND u.deleted_at IS NULL AND u.email_confirmed_at IS NOT NULL
   AND (u.banned_until IS NULL OR u.banned_until<=statement_timestamp())
   AND s.id=sid AND (s.not_after IS NULL OR s.not_after>statement_timestamp())
   AND wm.workspace_id=w AND wm.role IN ('owner','editor') AND pr.status<>'archived'
   AND ps.script_revision_id IS NULL AND md.workspace_id=w
   AND source.workspace_id=w AND source.provenance_class='manuscript_source'
   AND source.storage_bucket='transcript-core-script-sources'
 );
END
$written_upload$;
REVOKE ALL ON FUNCTION transcript_core.written_render_storage_authorized_self_v1(text,text)
 FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION transcript_core.written_render_storage_authorized_self_v1(text,text)
 TO authenticated;

CREATE POLICY transcript_core_written_render_insert_v1 ON storage.objects
 FOR INSERT TO authenticated WITH CHECK (
  transcript_core.written_render_storage_authorized_self_v1(bucket_id,name));
CREATE POLICY transcript_core_written_render_read_guard_v1 ON storage.objects
 AS RESTRICTIVE FOR SELECT TO authenticated USING (
  bucket_id IS DISTINCT FROM 'transcript-core-generated-renders'
  OR split_part(name,'/',3) IS DISTINCT FROM 'written'
  OR transcript_core.written_render_storage_authorized_self_v1(bucket_id,name));
CREATE POLICY transcript_core_written_render_update_guard_v1 ON storage.objects
 AS RESTRICTIVE FOR UPDATE TO authenticated USING (
  bucket_id IS DISTINCT FROM 'transcript-core-generated-renders'
  OR split_part(name,'/',3) IS DISTINCT FROM 'written')
 WITH CHECK (
  bucket_id IS DISTINCT FROM 'transcript-core-generated-renders'
  OR split_part(name,'/',3) IS DISTINCT FROM 'written');
CREATE POLICY transcript_core_written_render_delete_guard_v1 ON storage.objects
 AS RESTRICTIVE FOR DELETE TO authenticated USING (
  bucket_id IS DISTINCT FROM 'transcript-core-generated-renders'
  OR split_part(name,'/',3) IS DISTINCT FROM 'written');

CREATE TABLE transcript_core.written_delivery_packages_v1 (
 package_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 operation_request_id uuid NOT NULL,
 workspace_id uuid NOT NULL REFERENCES transcript_core.workspaces(id) ON DELETE RESTRICT,
 production_id uuid NOT NULL REFERENCES transcript_core.productions(id) ON DELETE RESTRICT,
 manuscript_revision_id uuid NOT NULL REFERENCES transcript_core.manuscript_revisions(id) ON DELETE RESTRICT,
 source_revision_sha256 text NOT NULL CHECK(source_revision_sha256~'^[0-9a-f]{64}$'),
 unit_snapshot_sha256 text NOT NULL CHECK(unit_snapshot_sha256~'^[0-9a-f]{64}$'),
 asset_id uuid NOT NULL REFERENCES transcript_core.assets(id) ON DELETE RESTRICT,
 artifact_sha256 text NOT NULL CHECK(artifact_sha256~'^[0-9a-f]{64}$'),
 byte_size bigint NOT NULL CHECK(byte_size BETWEEN 1 AND 536870912),
 object_id uuid NOT NULL,
 object_version text NOT NULL CHECK(length(object_version) BETWEEN 1 AND 200),
 export_receipt jsonb NOT NULL CHECK(jsonb_typeof(export_receipt)='object'),
 export_receipt_sha256 text NOT NULL CHECK(export_receipt_sha256~'^[0-9a-f]{64}$'),
 readback_sha256 text NOT NULL CHECK(readback_sha256~'^[0-9a-f]{64}$'),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 CHECK(artifact_sha256=readback_sha256),
 UNIQUE(production_id,manuscript_revision_id,artifact_sha256),
 UNIQUE(production_id,manuscript_revision_id,operation_request_id)
);
CREATE TABLE transcript_core.written_delivery_package_artifacts_v1 (
 package_id uuid NOT NULL REFERENCES transcript_core.written_delivery_packages_v1(package_id) ON DELETE RESTRICT,
 asset_id uuid NOT NULL REFERENCES transcript_core.assets(id) ON DELETE RESTRICT,
 artifact_role text NOT NULL CHECK(artifact_role='written_pdf'),
 artifact_sha256 text NOT NULL CHECK(artifact_sha256~'^[0-9a-f]{64}$'),
 byte_size bigint NOT NULL CHECK(byte_size BETWEEN 1 AND 536870912),
 export_receipt_sha256 text NOT NULL CHECK(export_receipt_sha256~'^[0-9a-f]{64}$'),
 readback_sha256 text NOT NULL CHECK(readback_sha256~'^[0-9a-f]{64}$'),
 PRIMARY KEY(package_id,artifact_role),
 UNIQUE(asset_id),
 CHECK(artifact_sha256=readback_sha256)
);
ALTER TABLE transcript_core.written_delivery_packages_v1 ENABLE ROW LEVEL SECURITY;
ALTER TABLE transcript_core.written_delivery_package_artifacts_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON transcript_core.written_delivery_packages_v1,
 transcript_core.written_delivery_package_artifacts_v1 FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION transcript_core.reject_written_delivery_mutation_v1()
RETURNS trigger LANGUAGE plpgsql SET search_path TO pg_catalog AS $written_immutable$
BEGIN
 RAISE EXCEPTION 'native written export receipts are immutable' USING ERRCODE='55000';
END
$written_immutable$;
CREATE TRIGGER written_delivery_package_immutable_v1
 BEFORE UPDATE OR DELETE ON transcript_core.written_delivery_packages_v1
 FOR EACH ROW EXECUTE FUNCTION transcript_core.reject_written_delivery_mutation_v1();
CREATE TRIGGER written_delivery_artifact_immutable_v1
 BEFORE UPDATE OR DELETE ON transcript_core.written_delivery_package_artifacts_v1
 FOR EACH ROW EXECUTE FUNCTION transcript_core.reject_written_delivery_mutation_v1();
REVOKE ALL ON FUNCTION transcript_core.reject_written_delivery_mutation_v1()
 FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION transcript_core.complete_verified_written_export_v1(
 p_production uuid,p_revision uuid,p_object uuid,p_object_version text,
 p_source_revision_sha256 text,p_unit_snapshot_sha256 text,
 p_pdf_sha256 text,p_pdf_byte_size bigint,p_readback_sha256 text,
 p_export_receipt jsonb,p_request_id uuid
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER
SET search_path TO pg_catalog AS $written_complete$
DECLARE uid uuid; claims jsonb; sid uuid; exp_epoch bigint; workspace uuid;
 source_asset transcript_core.assets%ROWTYPE; revision transcript_core.manuscript_revisions%ROWTYPE;
 obj storage.objects%ROWTYPE; asset_id uuid; units_sha text; receipt_sha text; v_package_id uuid;
 prior transcript_core.written_delivery_packages_v1%ROWTYPE; package_id uuid;
BEGIN
 IF p_production IS NULL OR p_revision IS NULL OR p_object IS NULL
  OR p_request_id IS NULL OR p_source_revision_sha256 !~ '^[0-9a-f]{64}$'
  OR p_unit_snapshot_sha256 !~ '^[0-9a-f]{64}$'
  OR p_pdf_sha256 !~ '^[0-9a-f]{64}$' OR p_readback_sha256 IS DISTINCT FROM p_pdf_sha256
  OR p_pdf_byte_size IS NULL OR p_pdf_byte_size NOT BETWEEN 1 AND 536870912
  OR jsonb_typeof(p_export_receipt) IS DISTINCT FROM 'object'
  OR p_export_receipt->'publication_approved' IS DISTINCT FROM 'false'::jsonb
 THEN RAISE EXCEPTION 'exact private written export evidence required' USING ERRCODE='22023'; END IF;

 uid:=auth.uid(); claims:=auth.jwt();
 IF uid IS NULL OR claims->>'role' IS DISTINCT FROM 'authenticated'
  OR coalesce(claims->>'is_anonymous','true')<>'false'
  OR coalesce(claims->>'session_id','') !~ '^[a-f0-9-]{36}$'
  OR coalesce(claims->>'exp','') !~ '^[0-9]{1,12}$'
 THEN RAISE EXCEPTION 'current signed manuscript session required' USING ERRCODE='42501'; END IF;
 sid:=(claims->>'session_id')::uuid; exp_epoch:=(claims->>'exp')::bigint;
 IF exp_epoch<=extract(epoch FROM clock_timestamp()) THEN
  RAISE EXCEPTION 'current signed manuscript session required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM auth.users u JOIN auth.sessions s ON s.user_id=u.id
 WHERE u.id=uid AND s.id=sid AND u.deleted_at IS NULL
  AND u.email_confirmed_at IS NOT NULL
  AND (u.banned_until IS NULL OR u.banned_until<=clock_timestamp())
  AND (s.not_after IS NULL OR s.not_after>clock_timestamp()) FOR SHARE OF u,s;
 IF NOT FOUND THEN RAISE EXCEPTION 'current signed manuscript session required' USING ERRCODE='42501'; END IF;

 SELECT p.workspace_id INTO workspace FROM transcript_core.productions p
 WHERE p.id=p_production AND p.status<>'archived' FOR UPDATE;
 IF workspace IS NULL THEN RAISE EXCEPTION 'current manuscript production required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM transcript_core.workspace_memberships m
 WHERE m.workspace_id=workspace AND m.user_id=uid AND m.role IN ('owner','editor') FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'current manuscript editor required' USING ERRCODE='42501'; END IF;
 SELECT mr.* INTO revision FROM transcript_core.manuscript_revisions mr
 JOIN transcript_core.production_sources ps ON ps.production_id=p_production
  AND ps.manuscript_revision_id=mr.id AND ps.script_revision_id IS NULL
 JOIN transcript_core.manuscript_documents md ON md.id=mr.manuscript_document_id
 WHERE mr.id=p_revision AND md.workspace_id=workspace
  AND mr.content_hash=p_source_revision_sha256 FOR SHARE OF mr,ps,md;
 IF revision.id IS NULL THEN RAISE EXCEPTION 'selected native manuscript revision changed' USING ERRCODE='23514'; END IF;
 SELECT a.* INTO source_asset FROM transcript_core.assets a
 WHERE a.id=revision.source_asset_id AND a.workspace_id=workspace
  AND a.provenance_class='manuscript_source'
  AND a.storage_bucket='transcript-core-script-sources' FOR SHARE;
 IF source_asset.id IS NULL THEN RAISE EXCEPTION 'native manuscript source asset unavailable' USING ERRCODE='23514'; END IF;

 SELECT encode(sha256(convert_to(coalesce(jsonb_agg(jsonb_build_object(
   'sequence',n.sequence,'kind',n.unit_kind,'chapterKey',n.chapter_key,
   'chapterTitle',n.chapter_title,'povKey',n.pov_key,'povDisplayName',n.pov_display_name,
   'text',n.text,'sourceAnchor',n.source_anchor) ORDER BY n.sequence)::text,'[]'),'UTF8')),'hex')
 INTO units_sha FROM transcript_core.narration_units n
 WHERE n.manuscript_revision_id=p_revision;
 IF units_sha IS DISTINCT FROM p_unit_snapshot_sha256 THEN
  RAISE EXCEPTION 'native written export does not match ordered manuscript units' USING ERRCODE='23514'; END IF;
 obj:=transcript_core.require_verified_written_object_v1(workspace,p_object,p_object_version,p_pdf_byte_size);
 receipt_sha:=encode(sha256(convert_to(p_export_receipt::text,'UTF8')),'hex');
 IF p_export_receipt->>'productionId' IS DISTINCT FROM p_production::text
  OR p_export_receipt->>'manuscriptRevisionId' IS DISTINCT FROM p_revision::text
  OR p_export_receipt->>'sourceRevisionSha256' IS DISTINCT FROM p_source_revision_sha256
  OR p_export_receipt->>'unitSnapshotSha256' IS DISTINCT FROM units_sha
  OR p_export_receipt->>'pdfSha256' IS DISTINCT FROM p_pdf_sha256
  OR p_export_receipt->>'byteSize' IS DISTINCT FROM p_pdf_byte_size::text
  OR p_export_receipt->>'objectId' IS DISTINCT FROM p_object::text
  OR p_export_receipt->>'objectVersion' IS DISTINCT FROM p_object_version
 THEN RAISE EXCEPTION 'written export receipt identity mismatch' USING ERRCODE='23514'; END IF;
 SELECT * INTO prior FROM transcript_core.written_delivery_packages_v1
 WHERE production_id=p_production AND manuscript_revision_id=p_revision
  AND operation_request_id=p_request_id;
 IF prior.package_id IS NOT NULL THEN
  IF prior.artifact_sha256 IS DISTINCT FROM p_pdf_sha256
   OR prior.source_revision_sha256 IS DISTINCT FROM p_source_revision_sha256
   OR prior.unit_snapshot_sha256 IS DISTINCT FROM units_sha
   OR prior.asset_id IS DISTINCT FROM (
    SELECT a.id FROM transcript_core.assets a
    WHERE a.workspace_id=workspace AND a.storage_bucket=obj.bucket_id AND a.storage_path=obj.name)
   OR prior.export_receipt_sha256 IS DISTINCT FROM receipt_sha
   OR prior.object_id IS DISTINCT FROM p_object OR prior.object_version IS DISTINCT FROM p_object_version
  THEN RAISE EXCEPTION 'conflicting written export replay' USING ERRCODE='23505'; END IF;
  RETURN jsonb_build_object('contractVersion','transcript_core_written_delivery_v1',
   'packageId',prior.package_id,'assetId',prior.asset_id,'alreadyExists',true);
 END IF;

 INSERT INTO transcript_core.assets(workspace_id,provenance_class,storage_bucket,storage_path,
  content_hash,mime_type,byte_size)
 VALUES(workspace,'written_export',obj.bucket_id,obj.name,p_pdf_sha256,'application/pdf',p_pdf_byte_size)
 ON CONFLICT(workspace_id,storage_bucket,storage_path) DO NOTHING;
 SELECT a.id INTO asset_id FROM transcript_core.assets a
 WHERE a.workspace_id=workspace AND a.storage_bucket=obj.bucket_id AND a.storage_path=obj.name
  AND a.provenance_class='written_export' AND a.content_hash=p_pdf_sha256
  AND a.mime_type='application/pdf' AND a.byte_size=p_pdf_byte_size FOR SHARE;
 IF asset_id IS NULL THEN RAISE EXCEPTION 'existing Storage asset conflicts with written PDF' USING ERRCODE='23505'; END IF;
 INSERT INTO transcript_core.written_delivery_packages_v1(
  operation_request_id,workspace_id,production_id,manuscript_revision_id,source_revision_sha256,
  unit_snapshot_sha256,asset_id,artifact_sha256,byte_size,object_id,object_version,
  export_receipt,export_receipt_sha256,readback_sha256)
 VALUES(p_request_id,workspace,p_production,p_revision,p_source_revision_sha256,units_sha,
  asset_id,p_pdf_sha256,p_pdf_byte_size,p_object,p_object_version,p_export_receipt,
  receipt_sha,p_readback_sha256)
 RETURNING package_id INTO v_package_id;
 INSERT INTO transcript_core.written_delivery_package_artifacts_v1(
  package_id,asset_id,artifact_role,artifact_sha256,byte_size,export_receipt_sha256,readback_sha256)
 VALUES(v_package_id,asset_id,'written_pdf',p_pdf_sha256,p_pdf_byte_size,receipt_sha,p_readback_sha256);
 RETURN jsonb_build_object('contractVersion','transcript_core_written_delivery_v1',
  'packageId',v_package_id,'assetId',asset_id,'exportReceiptSha256',receipt_sha,'alreadyExists',false);
END
$written_complete$;

CREATE FUNCTION transcript_core_callback_v1.private_complete_verified_written_export_v1(
 p_production uuid,p_revision uuid,p_object uuid,p_object_version text,
 p_source_revision_sha256 text,p_unit_snapshot_sha256 text,
 p_pdf_sha256 text,p_pdf_byte_size bigint,p_readback_sha256 text,
 p_export_receipt jsonb,p_request_id uuid
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path TO pg_catalog AS $private_written$
BEGIN
 IF session_user<>'transcript_core_private_callback_runtime_v1' THEN
  RAISE EXCEPTION 'dedicated private callback runtime required' USING ERRCODE='42501'; END IF;
 RETURN transcript_core.complete_verified_written_export_v1(
  p_production,p_revision,p_object,p_object_version,p_source_revision_sha256,
  p_unit_snapshot_sha256,p_pdf_sha256,p_pdf_byte_size,p_readback_sha256,
  p_export_receipt,p_request_id);
END
$private_written$;
REVOKE ALL ON FUNCTION transcript_core_callback_v1.private_complete_verified_written_export_v1(
 uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb,uuid)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1;
GRANT EXECUTE ON FUNCTION transcript_core_callback_v1.private_complete_verified_written_export_v1(
 uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb,uuid)
 TO transcript_core_private_callback_executor_v1;

-- One shared package-source view keeps downstream Radio consumers independent
-- of the audio package table for written PDF realizations.
CREATE VIEW titus.radio_verified_artifact_packages_v1 AS
 SELECT b.delivery_package_id AS package_id,b.asset_id,b.artifact_role,
  b.artifact_sha256,b.byte_size,b.source_master_sha256,b.export_receipt_sha256
 FROM transcript_core.delivery_package_artifacts b
 UNION ALL
 SELECT b.package_id,b.asset_id,b.artifact_role,b.artifact_sha256,b.byte_size,
  NULL::text AS source_master_sha256,b.export_receipt_sha256
 FROM transcript_core.written_delivery_package_artifacts_v1 b;
REVOKE ALL ON titus.radio_verified_artifact_packages_v1 FROM PUBLIC,anon,authenticated,service_role;

ALTER TABLE titus.radio_verified_artifact_admissions_v1
 ALTER COLUMN source_master_sha256 DROP NOT NULL,
 ADD COLUMN source_revision_sha256 text,
 ADD CONSTRAINT radio_written_revision_hash_shape_v1 CHECK (
  (artifact_role='listening_mp3' AND source_master_sha256 IS NOT NULL AND source_revision_sha256 IS NULL)
  OR (artifact_role='written_pdf' AND source_master_sha256 IS NULL
      AND source_revision_sha256~'^[0-9a-f]{64}$')
 ),
 ADD CONSTRAINT radio_written_package_fk_v1 FOREIGN KEY(written_delivery_package_id)
  REFERENCES transcript_core.written_delivery_packages_v1(package_id) ON DELETE RESTRICT;


-- Radio consumes the native PDF package only after the trusted callback
-- confirms its independent institutional Work/Expression/Manifestation map.
CREATE FUNCTION transcript_core_callback_v1.private_admit_radio_written_pdf_v1(
 p_ledger uuid,p_production uuid,p_revision uuid,
 p_work uuid,p_expression uuid,p_manifestation uuid,p_request_id uuid,
 p_object uuid,p_object_version text,p_source_revision_sha256 text,
 p_unit_snapshot_sha256 text,p_pdf_sha256 text,p_pdf_byte_size bigint,
 p_readback_sha256 text,p_export_receipt jsonb
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path TO pg_catalog AS $radio_written_callback$
DECLARE binding titus.radio_transcript_source_bindings_v1%ROWTYPE;
 native_receipt jsonb; package_id uuid; asset_id uuid; receipt_sha text;
 package transcript_core.written_delivery_packages_v1%ROWTYPE;
 admission titus.radio_verified_artifact_admissions_v1%ROWTYPE; verify_receipt jsonb;
BEGIN
 IF session_user<>'transcript_core_private_callback_runtime_v1' THEN
  RAISE EXCEPTION 'dedicated private callback runtime required' USING ERRCODE='42501'; END IF;
 IF p_ledger IS NULL OR p_production IS NULL OR p_revision IS NULL
  OR p_work IS NULL OR p_expression IS NULL OR p_manifestation IS NULL
  OR p_request_id IS NULL OR p_object IS NULL
  OR p_source_revision_sha256 !~ '^[0-9a-f]{64}$'
  OR p_unit_snapshot_sha256 !~ '^[0-9a-f]{64}$'
  OR p_pdf_sha256 !~ '^[0-9a-f]{64}$'
  OR p_readback_sha256 IS DISTINCT FROM p_pdf_sha256
 THEN RAISE EXCEPTION 'exact written Edition export admission required' USING ERRCODE='22023'; END IF;

 SELECT * INTO binding FROM titus.radio_transcript_source_bindings_v1 b
 WHERE b.ledger_id=p_ledger AND b.production_id=p_production
  AND b.manuscript_revision_id=p_revision AND b.work_id=p_work
  AND b.expression_id=p_expression AND b.manifestation_id=p_manifestation
 FOR SHARE;
 IF binding.binding_id IS NULL THEN
  RAISE EXCEPTION 'current institutional WEM source binding required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM wnph.historical_works w
 JOIN wnph.expressions e ON e.id=p_expression AND e.work_id=w.id
 JOIN wnph.expression_manifestations em ON em.expression_id=e.id AND em.manifestation_id=p_manifestation
 JOIN wnph.manifestations m ON m.id=p_manifestation AND m.status='established'
 WHERE w.id=p_work FOR SHARE OF w,e,em,m;
 IF NOT FOUND THEN RAISE EXCEPTION 'exact canonical WEM correspondence required' USING ERRCODE='42501'; END IF;

 native_receipt:=transcript_core_callback_v1.private_complete_verified_written_export_v1(
  p_production,p_revision,p_object,p_object_version,p_source_revision_sha256,
  p_unit_snapshot_sha256,p_pdf_sha256,p_pdf_byte_size,p_readback_sha256,
  p_export_receipt,p_request_id);
 package_id:=(native_receipt->>'packageId')::uuid;
 asset_id:=(native_receipt->>'assetId')::uuid;
 IF package_id IS NULL OR asset_id IS NULL THEN
  RAISE EXCEPTION 'native Transcript Core written package missing' USING ERRCODE='23514'; END IF;
 SELECT * INTO STRICT package FROM transcript_core.written_delivery_packages_v1 p
 WHERE p.package_id=package_id AND p.production_id=p_production
  AND p.manuscript_revision_id=p_revision AND p.asset_id=asset_id
  AND p.source_revision_sha256=p_source_revision_sha256
  AND p.unit_snapshot_sha256=p_unit_snapshot_sha256
  AND p.artifact_sha256=p_pdf_sha256 AND p.readback_sha256=p_pdf_sha256
  AND p.export_receipt_sha256=native_receipt->>'exportReceiptSha256'
 FOR SHARE;
 PERFORM 1 FROM transcript_core.written_delivery_package_artifacts_v1 a
 JOIN transcript_core.assets x ON x.id=a.asset_id
 WHERE a.package_id=package_id AND a.asset_id=asset_id
  AND a.artifact_role='written_pdf' AND a.artifact_sha256=p_pdf_sha256
  AND a.readback_sha256=p_pdf_sha256 AND a.byte_size=p_pdf_byte_size
  AND x.workspace_id=package.workspace_id AND x.provenance_class='written_export'
  AND x.storage_bucket='transcript-core-generated-renders'
  AND x.content_hash=p_pdf_sha256 AND x.mime_type='application/pdf'
  AND x.byte_size=p_pdf_byte_size
 FOR SHARE OF a,x;
 IF NOT FOUND THEN RAISE EXCEPTION 'native written PDF asset correspondence required' USING ERRCODE='23514'; END IF;

 receipt_sha:=encode(sha256(convert_to(native_receipt::text,'UTF8')),'hex');
 verify_receipt:=jsonb_build_object('contractVersion','titus_radio_written_artifact_verified_v1',
  'sourceBindingId',binding.binding_id,'writtenPackageId',package_id,'assetId',asset_id,
  'workId',p_work,'expressionId',p_expression,'manifestationId',p_manifestation,
  'sourceRevisionSha256',p_source_revision_sha256,'unitSnapshotSha256',p_unit_snapshot_sha256,
  'artifactSha256',p_pdf_sha256,'byteSize',p_pdf_byte_size,'readbackSha256',p_readback_sha256,
  'exportReceiptSha256',package.export_receipt_sha256,'nativeReceiptSha256',receipt_sha,
  'publication_approved',false);
 SELECT * INTO admission FROM titus.radio_verified_artifact_admissions_v1 a
 WHERE a.admission_key='radio-written-request:'||p_request_id::text;
 IF admission.admission_id IS NOT NULL THEN
  IF admission.work_id IS DISTINCT FROM p_work
   OR admission.expression_id IS DISTINCT FROM p_expression
   OR admission.manifestation_id IS DISTINCT FROM p_manifestation
   OR admission.written_delivery_package_id IS DISTINCT FROM package_id
   OR admission.asset_id IS DISTINCT FROM asset_id
   OR admission.artifact_sha256 IS DISTINCT FROM p_pdf_sha256
   OR admission.source_revision_sha256 IS DISTINCT FROM p_source_revision_sha256
   OR admission.export_receipt_sha256 IS DISTINCT FROM package.export_receipt_sha256
   OR admission.readback_sha256 IS DISTINCT FROM p_readback_sha256
   OR admission.verification_receipt_sha256 IS DISTINCT FROM encode(sha256(convert_to(verify_receipt::text,'UTF8')),'hex')
  THEN RAISE EXCEPTION 'conflicting written artifact replay' USING ERRCODE='23505'; END IF;
  RETURN jsonb_build_object('contractVersion','titus_radio_verified_artifact_admission_v1',
   'admissionId',admission.admission_id,'alreadyExists',true,'publication_approved',false);
 END IF;
 INSERT INTO titus.radio_verified_artifact_admissions_v1(
  admission_key,work_id,expression_id,manifestation_id,delivery_package_id,
  written_delivery_package_id,asset_id,artifact_role,artifact_sha256,byte_size,
  source_master_sha256,source_revision_sha256,export_receipt_sha256,readback_sha256,
  verification_receipt_sha256,verified_at,source_job_id,source_job_attempt,
  source_worker_id,source_assignment_revision,completion_receipt_sha256)
 VALUES('radio-written-request:'||p_request_id::text,p_work,p_expression,p_manifestation,
  NULL,package_id,asset_id,'written_pdf',p_pdf_sha256,p_pdf_byte_size,NULL,
  p_source_revision_sha256,package.export_receipt_sha256,p_readback_sha256,
  encode(sha256(convert_to(verify_receipt::text,'UTF8')),'hex'),clock_timestamp(),
  NULL,NULL,NULL,NULL,NULL)
 RETURNING * INTO admission;
 RETURN jsonb_build_object('contractVersion','titus_radio_verified_artifact_admission_v1',
  'admissionId',admission.admission_id,'alreadyExists',false,'publication_approved',false);
END
$radio_written_callback$;
REVOKE ALL ON FUNCTION transcript_core_callback_v1.private_admit_radio_written_pdf_v1(
 uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1;
GRANT EXECUTE ON FUNCTION transcript_core_callback_v1.private_admit_radio_written_pdf_v1(
 uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb)
 TO transcript_core_private_callback_executor_v1;

-- Fixed callback resolves the current Storage object identity internally. The
-- credentialed host cannot nominate an unrelated object or version.
CREATE FUNCTION transcript_core_callback_v1.private_admit_radio_written_pdf_by_path_v1(
 p_ledger uuid,p_production uuid,p_revision uuid,
 p_work uuid,p_expression uuid,p_manifestation uuid,p_request_id uuid,
 p_storage_path text,p_source_revision_sha256 text,p_unit_snapshot_sha256 text,
 p_pdf_sha256 text,p_pdf_byte_size bigint,p_readback_sha256 text,p_export_receipt jsonb
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER
SET search_path TO pg_catalog AS $radio_written_path$
DECLARE object_id uuid; object_version text; receipt jsonb; path_workspace uuid; path_production uuid;
BEGIN
 IF session_user<>'transcript_core_private_callback_runtime_v1' THEN
  RAISE EXCEPTION 'dedicated private callback runtime required' USING ERRCODE='42501'; END IF;
 IF p_storage_path IS NULL OR p_storage_path !~ (
  '^[a-f0-9-]{36}/[a-f0-9-]{36}/written/'||p_pdf_sha256||'\.pdf$') THEN
  RAISE EXCEPTION 'content-addressed written PDF path required' USING ERRCODE='22023'; END IF;
 path_workspace:=split_part(p_storage_path,'/',1)::uuid;
 path_production:=split_part(p_storage_path,'/',2)::uuid;
 IF path_production IS DISTINCT FROM p_production THEN
  RAISE EXCEPTION 'written PDF production path mismatch' USING ERRCODE='23514'; END IF;
 SELECT o.id,o.version INTO object_id,object_version
 FROM storage.objects o
 WHERE o.bucket_id='transcript-core-generated-renders' AND o.name=p_storage_path
  AND o.archived_at IS NULL AND coalesce(o.is_delete_marker,false)=false
  AND public.transcript_core_path_workspace(o.name)=path_workspace
  AND o.metadata->>'size'=p_pdf_byte_size::text
  AND o.metadata->>'mimetype'='application/pdf'
 FOR SHARE;
 IF object_id IS NULL OR (SELECT count(*) FROM storage.objects o
   WHERE o.bucket_id='transcript-core-generated-renders' AND o.name=p_storage_path
    AND o.archived_at IS NULL AND coalesce(o.is_delete_marker,false)=false)<>1 THEN
  RAISE EXCEPTION 'unique current private written PDF object required' USING ERRCODE='23514'; END IF;
 receipt:=p_export_receipt||jsonb_build_object('objectId',object_id,'objectVersion',object_version,
  'pdfSha256',p_pdf_sha256,'byteSize',p_pdf_byte_size::text,'publication_approved',false);
 RETURN transcript_core_callback_v1.private_admit_radio_written_pdf_v1(
  p_ledger,p_production,p_revision,p_work,p_expression,p_manifestation,p_request_id,
  object_id,object_version,p_source_revision_sha256,p_unit_snapshot_sha256,
  p_pdf_sha256,p_pdf_byte_size,p_readback_sha256,receipt);
END
$radio_written_path$;
REVOKE ALL ON FUNCTION transcript_core_callback_v1.private_admit_radio_written_pdf_by_path_v1(
 uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1;
GRANT EXECUTE ON FUNCTION transcript_core_callback_v1.private_admit_radio_written_pdf_by_path_v1(
 uuid,uuid,uuid,uuid,uuid,uuid,uuid,text,text,text,text,bigint,text,jsonb)
 TO transcript_core_private_callback_executor_v1;

