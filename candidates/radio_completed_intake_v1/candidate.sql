BEGIN;
-- BEGIN EXACT HELD COMPONENT radio_completed_production_intake_candidate.sql bb4e085a2d08f3c501f0aeb7c6e5379ff58d1cd2
-- HELD incremental external completed-production intake, separate from the
-- already-demonstrated Radio assembly. Do not install in production from this
-- file. This records private upload intent and received objects, NOT verified
-- asset custody, WEM correspondence, rights, admission or publication.
-- Execute only as one transaction in an approved disposable canonical runtime.
DO $intake_prerequisites$
BEGIN
 IF to_regprocedure('titus.require_radio_operator_self_v1(uuid,text)') IS NULL
 OR to_regprocedure('titus.require_current_account_context_self_v1(text,uuid)') IS NULL
 OR to_regprocedure('public.transcript_core_create_workspace(text)') IS NULL
 OR to_regprocedure('titus.reject_radio_publication_mutation_v1()') IS NULL
 OR to_regclass('storage.objects') IS NULL OR to_regclass('storage.buckets') IS NULL
 THEN RAISE EXCEPTION 'completed production intake requires canonical Radio and Transcript Core' USING ERRCODE='42501'; END IF;
END $intake_prerequisites$;

-- The original file manifest is private, immutable intake evidence. It is
-- not a second Work/Edition or publication registry. Native asset registration
-- requires a subsequent independently verified Storage-byte/version receipt.
CREATE TABLE titus.radio_completed_production_intakes_v1 (
 intake_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 ledger_id uuid NOT NULL REFERENCES ledger.ledgers(id) ON DELETE RESTRICT,
 institution_id uuid NOT NULL REFERENCES reality.entities(id) ON DELETE RESTRICT,
 actor_id uuid NOT NULL REFERENCES reality.entities(id) ON DELETE RESTRICT,
 auth_user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT,
 responsibility_id uuid NOT NULL REFERENCES reality.responsibility_relations(id) ON DELETE RESTRICT,
 workspace_id uuid NOT NULL UNIQUE REFERENCES transcript_core.workspaces(id) ON DELETE RESTRICT,
 request_id uuid NOT NULL,
 title text NOT NULL CHECK(length(title) BETWEEN 1 AND 240 AND title=btrim(title) AND title!~'[[:cntrl:]]'),
 original_manifest jsonb NOT NULL,
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 UNIQUE(actor_id,request_id)
);
CREATE TABLE titus.radio_completed_production_intake_slots_v1 (
 slot_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 intake_id uuid NOT NULL REFERENCES titus.radio_completed_production_intakes_v1(intake_id) ON DELETE RESTRICT,
 asset_role text NOT NULL CHECK(asset_role IN ('continuous_audio','class_audio','cover_art',
  'companion_pdf','publication_metadata','mastering_manifest','release_receipt','approval_status')),
 ordinal integer NOT NULL CHECK(ordinal BETWEEN 1 AND 100),
 original_filename text NOT NULL CHECK(length(original_filename) BETWEEN 1 AND 255),
 mime_type text NOT NULL,
 byte_size bigint NOT NULL CHECK(byte_size BETWEEN 1 AND 536870912),
 expected_sha256 text NOT NULL CHECK(expected_sha256~'^[0-9a-f]{64}$'),
 storage_path text NOT NULL UNIQUE,
 UNIQUE(intake_id,asset_role,ordinal)
);
ALTER TABLE titus.radio_completed_production_intakes_v1 ENABLE ROW LEVEL SECURITY;
ALTER TABLE titus.radio_completed_production_intake_slots_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON titus.radio_completed_production_intakes_v1,
 titus.radio_completed_production_intake_slots_v1 FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER completed_intake_immutable_v1 BEFORE UPDATE OR DELETE ON titus.radio_completed_production_intakes_v1
 FOR EACH ROW EXECUTE FUNCTION titus.reject_radio_publication_mutation_v1();
CREATE TRIGGER completed_intake_slot_immutable_v1 BEFORE UPDATE OR DELETE ON titus.radio_completed_production_intake_slots_v1
 FOR EACH ROW EXECUTE FUNCTION titus.reject_radio_publication_mutation_v1();

-- Candidate limits, NOT a claim about the hosted project's configured quota.
-- Each file stays intact; no transcription or narration is enqueued.
CREATE FUNCTION titus.validate_radio_completed_intake_manifest_v1(p_manifest jsonb)
RETURNS void LANGUAGE plpgsql IMMUTABLE SET search_path TO pg_catalog AS $manifest$
DECLARE v_file jsonb; v_role text; v_mime text; v_name text; v_size bigint;
 v_ordinal integer; v_total bigint:=0; v_limit bigint; v_classes integer;
BEGIN
 IF jsonb_typeof(p_manifest) IS DISTINCT FROM 'array'
 THEN RAISE EXCEPTION 'completed production manifest array required' USING ERRCODE='22023'; END IF;
 IF jsonb_array_length(p_manifest) NOT BETWEEN 3 AND 107
 OR octet_length(p_manifest::text)>131072
 THEN RAISE EXCEPTION 'completed production manifest exceeds bound' USING ERRCODE='22023'; END IF;
 FOR v_file IN SELECT value FROM jsonb_array_elements(p_manifest) LOOP
  IF jsonb_typeof(v_file) IS DISTINCT FROM 'object' OR
   NOT (v_file ?& ARRAY['role','ordinal','name','mimeType','byteSize','sha256'])
  THEN RAISE EXCEPTION 'exact intake file descriptor required' USING ERRCODE='22023'; END IF;
  IF (SELECT count(*) FROM jsonb_object_keys(v_file))<>6 OR
   jsonb_typeof(v_file->'role') IS DISTINCT FROM 'string' OR
   jsonb_typeof(v_file->'name') IS DISTINCT FROM 'string' OR
   jsonb_typeof(v_file->'mimeType') IS DISTINCT FROM 'string' OR
   jsonb_typeof(v_file->'sha256') IS DISTINCT FROM 'string' OR
   jsonb_typeof(v_file->'ordinal') IS DISTINCT FROM 'number' OR
   jsonb_typeof(v_file->'byteSize') IS DISTINCT FROM 'number' OR
   coalesce(v_file->>'ordinal','')!~'^[1-9][0-9]{0,2}$' OR
   coalesce(v_file->>'byteSize','')!~'^[1-9][0-9]{0,9}$' OR
   coalesce(v_file->>'sha256','')!~'^[0-9a-f]{64}$'
  THEN RAISE EXCEPTION 'invalid intake file descriptor' USING ERRCODE='22023'; END IF;
  v_role:=v_file->>'role'; v_mime:=v_file->>'mimeType'; v_name:=v_file->>'name';
  v_size:=(v_file->>'byteSize')::bigint; v_ordinal:=(v_file->>'ordinal')::integer;
  IF length(v_name) NOT BETWEEN 1 AND 255 OR v_name IN ('.','..')
   OR v_name~'[[:cntrl:]]' OR strpos(v_name,'/')>0 OR strpos(v_name,chr(92))>0
   OR v_ordinal NOT BETWEEN 1 AND 100 OR (v_role<>'class_audio' AND v_ordinal<>1)
  THEN RAISE EXCEPTION 'invalid intake file name or ordinal' USING ERRCODE='22023'; END IF;
  v_limit:=CASE
   WHEN v_role='continuous_audio' AND v_mime IN ('audio/mp4','audio/mpeg') THEN 536870912
   WHEN v_role='class_audio' AND v_mime='audio/mpeg' THEN 536870912
   WHEN v_role='cover_art' AND v_mime IN ('image/png','image/jpeg','image/webp') THEN 26214400
   WHEN v_role='companion_pdf' AND v_mime='application/pdf' THEN 104857600
   WHEN v_role IN ('publication_metadata','mastering_manifest','release_receipt') AND v_mime='application/json' THEN 5242880
   WHEN v_role='approval_status' AND v_mime='text/markdown' THEN 1048576
   ELSE 0 END;
  IF v_size>v_limit THEN RAISE EXCEPTION 'unsupported intake role, type or size' USING ERRCODE='22023'; END IF;
  v_total:=v_total+v_size;
 END LOOP;
 IF v_total>2147483648 OR EXISTS(
  SELECT 1 FROM jsonb_array_elements(p_manifest) AS f(v)
  GROUP BY v->>'role',v->>'ordinal' HAVING count(*)<>1
 ) OR NOT EXISTS(SELECT 1 FROM jsonb_array_elements(p_manifest) AS f(v)
  WHERE v->>'role' IN ('continuous_audio','class_audio'))
 OR NOT EXISTS(SELECT 1 FROM jsonb_array_elements(p_manifest) AS f(v)
  WHERE v->>'role'='publication_metadata')
 OR NOT EXISTS(SELECT 1 FROM jsonb_array_elements(p_manifest) AS f(v)
  WHERE v->>'role'='release_receipt')
 THEN RAISE EXCEPTION 'complete unique intake manifest and release evidence required' USING ERRCODE='22023'; END IF;
 SELECT count(*) INTO v_classes FROM jsonb_array_elements(p_manifest) AS f(v)
 WHERE v->>'role'='class_audio';
 IF EXISTS(SELECT 1 FROM jsonb_array_elements(p_manifest) AS f(v)
  WHERE v->>'role'='class_audio' AND (v->>'ordinal')::integer>v_classes)
 THEN RAISE EXCEPTION 'class audio ordinals must be contiguous' USING ERRCODE='22023'; END IF;
END $manifest$;

-- Reuse the existing institutional standing; neither staging authority nor a
-- Transcript Core workspace alone is enough. Require the exact current
-- source-binding responsibility too, without issuing any new grants.
CREATE FUNCTION titus.require_radio_completed_intake_self_v1(p_ledger_id uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SET search_path TO pg_catalog AS $standing$
DECLARE v_standing jsonb; v_relation uuid; v_actor uuid; v_institution uuid; v_resolved uuid;
BEGIN
 IF auth.uid() IS NULL THEN RAISE EXCEPTION 'signed producer required' USING ERRCODE='42501'; END IF;
 v_standing:=titus.require_radio_operator_self_v1(p_ledger_id,'stage_edition');
 v_relation:=(v_standing->>'responsibilityId')::uuid;
 v_actor:=(v_standing->>'personId')::uuid;
 v_institution:=(v_standing->>'institutionId')::uuid;
 PERFORM 1 FROM reality.responsibility_relations r WHERE r.id=v_relation
 AND r.carrier_person_entity_id=v_actor AND r.jurisdiction_entity_id=v_institution
 AND r.relation_state='active' AND r.ended_at IS NULL
 AND 'bind_production_source'=ANY(r.permitted_operations) FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'current production source responsibility required' USING ERRCODE='42501'; END IF;
 v_resolved:=reality.resolve_responsibility_relation_v1(v_actor,'institution_publication_management',
  'bind_production_source','entity',v_institution,NULL,jsonb_build_object('ledgerId',p_ledger_id::text));
 IF v_resolved IS DISTINCT FROM v_relation
 THEN RAISE EXCEPTION 'exact production source responsibility required' USING ERRCODE='42501'; END IF;
 RETURN v_standing;
END $standing$;

-- Read-only current standing for a Storage check. Revalidate both existing
-- operations and the exact original relation, account, Person and workspace.
-- No caller-selected actor, bucket or arbitrary path can grant access.
CREATE FUNCTION titus.radio_completed_intake_current_self_v1(p_intake_id uuid)
RETURNS titus.radio_completed_production_intakes_v1
LANGUAGE plpgsql VOLATILE SET search_path TO pg_catalog AS $current$
DECLARE v_intake titus.radio_completed_production_intakes_v1%ROWTYPE; v_context jsonb;
BEGIN
 SELECT * INTO v_intake FROM titus.radio_completed_production_intakes_v1 i
 WHERE i.intake_id=p_intake_id AND i.auth_user_id=auth.uid();
 IF v_intake.intake_id IS NULL THEN RAISE EXCEPTION 'private intake unavailable' USING ERRCODE='42501'; END IF;
 v_context:=titus.require_current_account_context_self_v1('institution',v_intake.ledger_id);
 IF (v_context->>'personId')::uuid IS DISTINCT FROM v_intake.actor_id
 OR (v_context->>'institutionId')::uuid IS DISTINCT FROM v_intake.institution_id
 OR NOT EXISTS(SELECT 1 FROM transcript_core.workspace_memberships m
   WHERE m.workspace_id=v_intake.workspace_id AND m.user_id=auth.uid() AND m.role IN ('owner','editor'))
 OR NOT EXISTS(SELECT 1 FROM reality.responsibility_relations r
   WHERE r.id=v_intake.responsibility_id AND r.carrier_person_entity_id=v_intake.actor_id
    AND r.responsibility_key='institution_publication_management' AND r.jurisdiction_kind='entity'
    AND r.jurisdiction_entity_id=v_intake.institution_id AND r.jurisdiction_domain IS NULL
    AND r.scope=jsonb_build_object('ledgerId',v_intake.ledger_id::text)
    AND r.relation_state='active' AND r.ended_at IS NULL AND r.began_at<=clock_timestamp()
    AND r.permitted_operations @> ARRAY['stage_edition','bind_production_source']::text[])
 OR reality.resolve_responsibility_relation_v1(v_intake.actor_id,'institution_publication_management',
   'stage_edition','entity',v_intake.institution_id,NULL,jsonb_build_object('ledgerId',v_intake.ledger_id::text))
   IS DISTINCT FROM v_intake.responsibility_id
 OR reality.resolve_responsibility_relation_v1(v_intake.actor_id,'institution_publication_management',
   'bind_production_source','entity',v_intake.institution_id,NULL,jsonb_build_object('ledgerId',v_intake.ledger_id::text))
   IS DISTINCT FROM v_intake.responsibility_id
 THEN RAISE EXCEPTION 'current private intake authority required' USING ERRCODE='42501'; END IF;
 RETURN v_intake;
END $current$;

CREATE FUNCTION titus.radio_completed_intake_receipt_v1(p_intake_id uuid)
RETURNS jsonb LANGUAGE sql VOLATILE SET search_path TO pg_catalog AS $receipt$
 SELECT jsonb_build_object('contractVersion','titus_completed_production_intake_v1',
  'intakeId',i.intake_id,'ledgerId',i.ledger_id,'personId',i.actor_id,'producerId',i.institution_id,
  'workspaceId',i.workspace_id,'title',i.title,'requestId',i.request_id,
  'publicationApproved',false,'slots',coalesce((
   SELECT jsonb_agg(jsonb_build_object('slotId',s.slot_id,'role',s.asset_role,'ordinal',s.ordinal,
     'name',s.original_filename,'mimeType',s.mime_type,'byteSize',s.byte_size,
     'sha256',s.expected_sha256,'stored',EXISTS(SELECT 1 FROM storage.objects o
       WHERE o.bucket_id='transcript-core-completed-productions' AND o.name=s.storage_path))
    ORDER BY s.asset_role,s.ordinal)
   FROM titus.radio_completed_production_intake_slots_v1 s WHERE s.intake_id=i.intake_id),'[]'::jsonb))
 FROM titus.radio_completed_production_intakes_v1 i WHERE i.intake_id=p_intake_id
$receipt$;

CREATE FUNCTION public.titus_radio_prepare_completed_intake_self_api_v1(
 p_ledger_id uuid,p_request_id uuid,p_title text,p_manifest jsonb
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $prepare$
DECLARE v_standing jsonb; v_intake titus.radio_completed_production_intakes_v1%ROWTYPE;
 v_intake_id uuid; v_workspace_id uuid; v_slot uuid; v_file jsonb;
 v_actor uuid; v_relation uuid;
BEGIN
 IF p_request_id IS NULL OR p_title IS NULL OR p_title<>btrim(p_title)
 OR length(p_title) NOT BETWEEN 1 AND 240 OR p_title~'[[:cntrl:]]'
 THEN RAISE EXCEPTION 'exact completed production intake intent required' USING ERRCODE='22023'; END IF;
 PERFORM titus.validate_radio_completed_intake_manifest_v1(p_manifest);
 v_standing:=titus.require_radio_completed_intake_self_v1(p_ledger_id);
 v_actor:=(v_standing->>'personId')::uuid; v_relation:=(v_standing->>'responsibilityId')::uuid;
 SELECT * INTO v_intake FROM titus.radio_completed_production_intakes_v1 i
 WHERE i.actor_id=v_actor AND i.request_id=p_request_id;
 IF v_intake.intake_id IS NOT NULL THEN
  IF (v_intake.ledger_id,v_intake.auth_user_id,v_intake.responsibility_id,v_intake.title,v_intake.original_manifest)
   IS DISTINCT FROM (p_ledger_id,auth.uid(),v_relation,p_title,p_manifest)
  THEN RAISE EXCEPTION 'conflicting completed intake request' USING ERRCODE='23505'; END IF;
  PERFORM titus.radio_completed_intake_current_self_v1(v_intake.intake_id);
  RETURN titus.radio_completed_intake_receipt_v1(v_intake.intake_id);
 END IF;
 v_workspace_id:=public.transcript_core_create_workspace(p_title);
 INSERT INTO titus.radio_completed_production_intakes_v1(
  ledger_id,institution_id,actor_id,auth_user_id,responsibility_id,workspace_id,request_id,title,original_manifest)
 VALUES(p_ledger_id,(v_standing->>'institutionId')::uuid,v_actor,auth.uid(),v_relation,
  v_workspace_id,p_request_id,p_title,p_manifest) RETURNING intake_id INTO v_intake_id;
 FOR v_file IN SELECT value FROM jsonb_array_elements(p_manifest) LOOP
  v_slot:=gen_random_uuid();
  INSERT INTO titus.radio_completed_production_intake_slots_v1(
   slot_id,intake_id,asset_role,ordinal,original_filename,mime_type,byte_size,expected_sha256,storage_path)
  VALUES(v_slot,v_intake_id,v_file->>'role',(v_file->>'ordinal')::integer,v_file->>'name',
   v_file->>'mimeType',(v_file->>'byteSize')::bigint,v_file->>'sha256',
   v_workspace_id::text||'/completed-intake/'||v_intake_id::text||'/'||v_slot::text);
 END LOOP;
 RETURN titus.radio_completed_intake_receipt_v1(v_intake_id);
END $prepare$;

CREATE FUNCTION public.titus_radio_read_completed_intake_self_api_v1(p_intake_id uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $read$
BEGIN
 PERFORM titus.radio_completed_intake_current_self_v1(p_intake_id);
 RETURN titus.radio_completed_intake_receipt_v1(p_intake_id);
END $read$;

CREATE FUNCTION public.titus_radio_completed_intake_slot_self_api_v1(p_intake_id uuid,p_slot_id uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $slot$
DECLARE v_intake titus.radio_completed_production_intakes_v1%ROWTYPE;
 v_slot titus.radio_completed_production_intake_slots_v1%ROWTYPE; v_standing jsonb;
BEGIN
 v_intake:=titus.radio_completed_intake_current_self_v1(p_intake_id);
 v_standing:=titus.require_radio_completed_intake_self_v1(v_intake.ledger_id);
 IF (v_standing->>'responsibilityId')::uuid IS DISTINCT FROM v_intake.responsibility_id
 THEN RAISE EXCEPTION 'current source responsibility changed' USING ERRCODE='42501'; END IF;
 SELECT * INTO v_slot FROM titus.radio_completed_production_intake_slots_v1 s
 WHERE s.slot_id=p_slot_id AND s.intake_id=p_intake_id;
 IF v_slot.slot_id IS NULL THEN RAISE EXCEPTION 'private intake slot unavailable' USING ERRCODE='42501'; END IF;
 RETURN jsonb_build_object('contractVersion','titus_completed_production_intake_slot_v1',
  'intakeId',p_intake_id,'slotId',p_slot_id,'sha256',v_slot.expected_sha256,
  'byteSize',v_slot.byte_size,'mimeType',v_slot.mime_type,
  'bucket','transcript-core-completed-productions','path',v_slot.storage_path,
  'stored',EXISTS(SELECT 1 FROM storage.objects o
   WHERE o.bucket_id='transcript-core-completed-productions' AND o.name=v_slot.storage_path));
END $slot$;

-- Private intake Storage namespace. A path-scoped signed upload token is a
-- bounded transfer capability; it is never authority to verify or publish.
-- Final admission must independently reread immutable bytes and recheck
-- producer standing. No client-side assertion of digest or stored row is
-- accepted as verified custody.
INSERT INTO storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
VALUES('transcript-core-completed-productions','transcript-core-completed-productions',false,536870912,
 ARRAY['audio/mp4','audio/mpeg','image/png','image/jpeg','image/webp','application/pdf','application/json','text/markdown'])
ON CONFLICT(id) DO NOTHING;
DO $bucket$
BEGIN
 IF NOT EXISTS(SELECT 1 FROM storage.buckets b WHERE b.id='transcript-core-completed-productions'
  AND b.name=b.id AND b.public=false AND b.file_size_limit=536870912
  AND b.allowed_mime_types=ARRAY['audio/mp4','audio/mpeg','image/png','image/jpeg','image/webp','application/pdf','application/json','text/markdown'])
 THEN RAISE EXCEPTION 'private completed production intake bucket does not match held contract'; END IF;
END $bucket$;

CREATE FUNCTION public.titus_radio_completed_intake_storage_allowed_self_v1(p_bucket text,p_path text)
RETURNS boolean LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $storage$
DECLARE v_intake_id uuid;
BEGIN
 IF p_bucket IS DISTINCT FROM 'transcript-core-completed-productions' OR auth.uid() IS NULL
 THEN RETURN false; END IF;
 SELECT s.intake_id INTO v_intake_id FROM titus.radio_completed_production_intake_slots_v1 s
 JOIN titus.radio_completed_production_intakes_v1 i ON i.intake_id=s.intake_id
 WHERE s.storage_path=p_path AND i.auth_user_id=auth.uid();
 IF v_intake_id IS NULL THEN RETURN false; END IF;
 PERFORM titus.radio_completed_intake_current_self_v1(v_intake_id);
 RETURN true;
EXCEPTION WHEN insufficient_privilege THEN RETURN false;
END $storage$;
CREATE POLICY radio_completed_intake_insert_v1 ON storage.objects FOR INSERT TO authenticated
 WITH CHECK (bucket_id='transcript-core-completed-productions'
  AND public.titus_radio_completed_intake_storage_allowed_self_v1(bucket_id,name));
CREATE POLICY radio_completed_intake_insert_guard_v1 ON storage.objects AS RESTRICTIVE FOR INSERT TO authenticated
 WITH CHECK (bucket_id IS DISTINCT FROM 'transcript-core-completed-productions'
  OR public.titus_radio_completed_intake_storage_allowed_self_v1(bucket_id,name));
CREATE POLICY radio_completed_intake_read_v1 ON storage.objects FOR SELECT TO authenticated
 USING (bucket_id='transcript-core-completed-productions'
  AND public.titus_radio_completed_intake_storage_allowed_self_v1(bucket_id,name));
CREATE POLICY radio_completed_intake_read_guard_v1 ON storage.objects AS RESTRICTIVE FOR SELECT TO authenticated
 USING (bucket_id IS DISTINCT FROM 'transcript-core-completed-productions'
  OR public.titus_radio_completed_intake_storage_allowed_self_v1(bucket_id,name));
CREATE POLICY radio_completed_intake_update_guard_v1 ON storage.objects AS RESTRICTIVE FOR UPDATE TO authenticated
 USING (bucket_id IS DISTINCT FROM 'transcript-core-completed-productions')
 WITH CHECK (bucket_id IS DISTINCT FROM 'transcript-core-completed-productions');
CREATE POLICY radio_completed_intake_delete_guard_v1 ON storage.objects AS RESTRICTIVE FOR DELETE TO authenticated
 USING (bucket_id IS DISTINCT FROM 'transcript-core-completed-productions');
CREATE POLICY radio_completed_intake_anon_guard_v1 ON storage.objects AS RESTRICTIVE FOR ALL TO anon
 USING (bucket_id IS DISTINCT FROM 'transcript-core-completed-productions')
 WITH CHECK (bucket_id IS DISTINCT FROM 'transcript-core-completed-productions');

REVOKE ALL ON FUNCTION titus.validate_radio_completed_intake_manifest_v1(jsonb),
 titus.require_radio_completed_intake_self_v1(uuid),titus.radio_completed_intake_current_self_v1(uuid),
 titus.radio_completed_intake_receipt_v1(uuid) FROM PUBLIC,anon,authenticated,service_role;
REVOKE ALL ON FUNCTION public.titus_radio_prepare_completed_intake_self_api_v1(uuid,uuid,text,jsonb),
 public.titus_radio_read_completed_intake_self_api_v1(uuid),
 public.titus_radio_completed_intake_slot_self_api_v1(uuid,uuid),
 public.titus_radio_completed_intake_storage_allowed_self_v1(text,text)
 FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.titus_radio_prepare_completed_intake_self_api_v1(uuid,uuid,text,jsonb),
 public.titus_radio_read_completed_intake_self_api_v1(uuid),
 public.titus_radio_completed_intake_slot_self_api_v1(uuid,uuid),
 public.titus_radio_completed_intake_storage_allowed_self_v1(text,text) TO authenticated;
-- END EXACT HELD COMPONENT radio_completed_production_intake_candidate.sql

-- BEGIN EXACT HELD COMPONENT radio_completed_production_custody_candidate.sql 588a3e60a5fe5ac6d4afc89b21ee6ea9d4d10ee6
-- HELD completed external-production custody increment. Install after the
-- private completed intake component, only in a disposable canonical runtime
-- until signed behavioral verification and release admission are complete.
-- The trusted callback attests independently streamed bytes; SQL confirms
-- current signed authority, exact object version and immutable asset binding.
-- Neither this source nor a verified file grants publication or circulation.

DO $preflight$
BEGIN
 IF to_regclass('titus.radio_completed_production_intakes_v1') IS NULL
 OR to_regclass('titus.radio_completed_production_intake_slots_v1') IS NULL
 OR to_regclass('transcript_core.assets') IS NULL
 OR to_regnamespace('transcript_core_callback_v1') IS NULL
 OR to_regrole('transcript_core_private_callback_runtime_v1') IS NULL
 OR to_regrole('transcript_core_private_callback_executor_v1') IS NULL
 THEN RAISE EXCEPTION 'completed production custody prerequisites missing' USING ERRCODE='42501'; END IF;
END $preflight$;

CREATE TABLE titus.radio_completed_intake_asset_receipts_v1 (
 slot_id uuid PRIMARY KEY REFERENCES titus.radio_completed_production_intake_slots_v1(slot_id) ON DELETE RESTRICT,
 asset_id uuid NOT NULL UNIQUE REFERENCES transcript_core.assets(id) ON DELETE RESTRICT,
 object_id uuid NOT NULL,
 object_version text NOT NULL CHECK(length(object_version) BETWEEN 1 AND 200),
 sha256 text NOT NULL CHECK(sha256~'^[a-f0-9]{64}$'),
 byte_size bigint NOT NULL CHECK(byte_size BETWEEN 1 AND 536870912),
 verified_by_person_id uuid NOT NULL REFERENCES reality.entities(id) ON DELETE RESTRICT,
 verified_session_id uuid NOT NULL,
 authority_relation_id uuid NOT NULL REFERENCES reality.responsibility_relations(id) ON DELETE RESTRICT,
 verified_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
ALTER TABLE titus.radio_completed_intake_asset_receipts_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON titus.radio_completed_intake_asset_receipts_v1 FROM PUBLIC,anon,authenticated,service_role,
 transcript_core_private_callback_runtime_v1,transcript_core_private_callback_executor_v1;
CREATE TRIGGER completed_intake_asset_receipt_immutable_v1 BEFORE UPDATE OR DELETE
 ON titus.radio_completed_intake_asset_receipts_v1 FOR EACH ROW
 EXECUTE FUNCTION titus.reject_radio_publication_mutation_v1();

-- Canonical signed session check, also used for the held intake RPCs. A
-- trusted host verifies the actual bearer with GoTrue before setting claims.
CREATE FUNCTION titus.require_completed_intake_session_v1()
RETURNS uuid LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path TO pg_catalog AS $session$
DECLARE v_uid uuid; v_sid uuid; v_claims jsonb;
BEGIN
 v_uid:=auth.uid(); v_claims:=auth.jwt();
 IF v_uid IS NULL OR v_claims->>'role' IS DISTINCT FROM 'authenticated'
 OR coalesce(v_claims->>'is_anonymous','true')<>'false'
 OR coalesce(v_claims->>'session_id','')!~'^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$'
 OR coalesce(v_claims->>'exp','')!~'^[0-9]{1,12}$'
 THEN RAISE EXCEPTION 'current completed-production session required' USING ERRCODE='42501'; END IF;
 v_sid:=(v_claims->>'session_id')::uuid;
 IF (v_claims->>'exp')::bigint<=extract(epoch FROM clock_timestamp())
 THEN RAISE EXCEPTION 'current completed-production session required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM auth.users u JOIN auth.sessions s ON s.user_id=u.id
 WHERE u.id=v_uid AND s.id=v_sid AND u.deleted_at IS NULL
  AND u.email_confirmed_at IS NOT NULL
  AND (u.banned_until IS NULL OR u.banned_until<=clock_timestamp())
  AND (s.not_after IS NULL OR s.not_after>clock_timestamp()) FOR SHARE OF u,s;
 IF NOT FOUND THEN RAISE EXCEPTION 'current completed-production session required' USING ERRCODE='42501'; END IF;
 RETURN v_sid;
END $session$;

CREATE FUNCTION titus.require_completed_intake_object_v1(p_intake_id uuid,p_slot_id uuid)
RETURNS storage.objects LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path TO pg_catalog AS $object$
DECLARE v_slot titus.radio_completed_production_intake_slots_v1%ROWTYPE;
 v_obj storage.objects%ROWTYPE;
BEGIN
 SELECT * INTO v_slot FROM titus.radio_completed_production_intake_slots_v1 s
 WHERE s.intake_id=p_intake_id AND s.slot_id=p_slot_id FOR SHARE;
 IF v_slot.slot_id IS NULL THEN RAISE EXCEPTION 'exact private intake slot unavailable' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM storage.buckets b WHERE b.id='transcript-core-completed-productions' AND b.public IS FALSE FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'private intake bucket unavailable' USING ERRCODE='42501'; END IF;
 SELECT * INTO v_obj FROM storage.objects o WHERE o.bucket_id='transcript-core-completed-productions'
  AND o.name=v_slot.storage_path AND o.archived_at IS NULL AND coalesce(o.is_delete_marker,false)=false
  AND o.metadata->>'size'=v_slot.byte_size::text AND o.metadata->>'mimetype'=v_slot.mime_type
  AND length(o.version) BETWEEN 1 AND 200 AND o.version!~'[[:cntrl:]]' FOR SHARE;
 IF NOT FOUND OR (SELECT count(*) FROM storage.objects o
   WHERE o.bucket_id='transcript-core-completed-productions' AND o.name=v_slot.storage_path
    AND o.archived_at IS NULL AND coalesce(o.is_delete_marker,false)=false)<>1
 THEN RAISE EXCEPTION 'current completed intake object is missing, ambiguous or does not match the manifest' USING ERRCODE='23514'; END IF;
 RETURN v_obj;
END $object$;

CREATE FUNCTION public.titus_radio_completed_intake_verification_snapshot_self_api_v1(
 p_intake_id uuid,p_slot_id uuid
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $snapshot$
DECLARE v_intake titus.radio_completed_production_intakes_v1%ROWTYPE;
 v_slot titus.radio_completed_production_intake_slots_v1%ROWTYPE; v_obj storage.objects%ROWTYPE;
BEGIN
 PERFORM titus.require_completed_intake_session_v1();
 v_intake:=titus.radio_completed_intake_current_self_v1(p_intake_id);
 SELECT * INTO v_slot FROM titus.radio_completed_production_intake_slots_v1 s
 WHERE s.intake_id=p_intake_id AND s.slot_id=p_slot_id FOR SHARE;
 IF v_slot.slot_id IS NULL THEN RAISE EXCEPTION 'private intake slot unavailable' USING ERRCODE='42501'; END IF;
 v_obj:=titus.require_completed_intake_object_v1(p_intake_id,p_slot_id);
 RETURN jsonb_build_object('contractVersion','titus_completed_intake_verification_snapshot_v1',
  'intakeId',p_intake_id,'slotId',p_slot_id,'personId',v_intake.actor_id,
  'workspaceId',v_intake.workspace_id,'bucket',v_obj.bucket_id,'path',v_obj.name,
  'objectId',v_obj.id,'objectVersion',v_obj.version,'sha256',v_slot.expected_sha256,
  'byteSize',v_slot.byte_size,'mimeType',v_slot.mime_type,'publicationApproved',false);
END $snapshot$;

CREATE FUNCTION transcript_core_callback_v1.private_verify_completed_intake_asset_v1(
 p_intake_id uuid,p_slot_id uuid,p_object_id uuid,p_object_version text,p_readback_sha256 text,p_byte_size bigint
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $verify$
DECLARE v_sid uuid; v_intake titus.radio_completed_production_intakes_v1%ROWTYPE;
 v_slot titus.radio_completed_production_intake_slots_v1%ROWTYPE; v_obj storage.objects%ROWTYPE;
 v_standing jsonb; v_asset transcript_core.assets%ROWTYPE;
 v_receipt titus.radio_completed_intake_asset_receipts_v1%ROWTYPE;
BEGIN
 IF session_user<>'transcript_core_private_callback_runtime_v1'
 THEN RAISE EXCEPTION 'dedicated private callback runtime required' USING ERRCODE='42501'; END IF;
 IF p_intake_id IS NULL OR p_slot_id IS NULL OR p_object_id IS NULL OR p_object_version IS NULL
 OR length(p_object_version) NOT BETWEEN 1 AND 200 OR p_object_version~'[[:cntrl:]]'
 OR p_readback_sha256 IS NULL OR p_readback_sha256!~'^[0-9a-f]{64}$'
 OR p_byte_size IS NULL OR p_byte_size NOT BETWEEN 1 AND 536870912
 THEN RAISE EXCEPTION 'exact independent completed asset readback required' USING ERRCODE='22023'; END IF;
 v_sid:=titus.require_completed_intake_session_v1();
 v_intake:=titus.radio_completed_intake_current_self_v1(p_intake_id);
 v_standing:=titus.require_radio_completed_intake_self_v1(v_intake.ledger_id);
 IF (v_standing->>'responsibilityId')::uuid IS DISTINCT FROM v_intake.responsibility_id
 THEN RAISE EXCEPTION 'current intake authority changed' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM transcript_core.workspace_memberships m WHERE m.workspace_id=v_intake.workspace_id
  AND m.user_id=auth.uid() AND m.role IN ('owner','editor') FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'current source workspace editor required' USING ERRCODE='42501'; END IF;
 SELECT * INTO v_slot FROM titus.radio_completed_production_intake_slots_v1 s
 WHERE s.intake_id=p_intake_id AND s.slot_id=p_slot_id FOR UPDATE;
 IF v_slot.slot_id IS NULL THEN RAISE EXCEPTION 'private intake slot unavailable' USING ERRCODE='42501'; END IF;
 IF v_slot.expected_sha256 IS DISTINCT FROM p_readback_sha256 OR v_slot.byte_size IS DISTINCT FROM p_byte_size
 THEN RAISE EXCEPTION 'independent readback does not match original manifest' USING ERRCODE='23514'; END IF;
 v_obj:=titus.require_completed_intake_object_v1(p_intake_id,p_slot_id);
 IF v_obj.id IS DISTINCT FROM p_object_id OR v_obj.version IS DISTINCT FROM p_object_version
 THEN RAISE EXCEPTION 'private object version changed during verification' USING ERRCODE='23514'; END IF;

 -- Existing native asset registry. observed_original records the exact file
 -- received from the external producer, not truth of the creative work.
 INSERT INTO transcript_core.assets(workspace_id,provenance_class,storage_bucket,storage_path,content_hash,mime_type,byte_size)
 VALUES(v_intake.workspace_id,'observed_original',v_obj.bucket_id,v_obj.name,p_readback_sha256,v_slot.mime_type,p_byte_size)
 ON CONFLICT(workspace_id,storage_bucket,storage_path) DO NOTHING;
 SELECT * INTO STRICT v_asset FROM transcript_core.assets a WHERE a.workspace_id=v_intake.workspace_id
 AND a.storage_bucket=v_obj.bucket_id AND a.storage_path=v_obj.name FOR SHARE;
 IF v_asset.provenance_class::text IS DISTINCT FROM 'observed_original' OR v_asset.content_hash IS DISTINCT FROM p_readback_sha256
 OR v_asset.mime_type IS DISTINCT FROM v_slot.mime_type OR v_asset.byte_size IS DISTINCT FROM p_byte_size
 THEN RAISE EXCEPTION 'existing native asset conflicts with independently received original' USING ERRCODE='23505'; END IF;
 SELECT * INTO v_receipt FROM titus.radio_completed_intake_asset_receipts_v1 r WHERE r.slot_id=p_slot_id;
 IF v_receipt.slot_id IS NULL THEN
  INSERT INTO titus.radio_completed_intake_asset_receipts_v1(slot_id,asset_id,object_id,object_version,
   sha256,byte_size,verified_by_person_id,verified_session_id,authority_relation_id)
  VALUES(p_slot_id,v_asset.id,p_object_id,p_object_version,p_readback_sha256,p_byte_size,
   v_intake.actor_id,v_sid,v_intake.responsibility_id) RETURNING * INTO v_receipt;
 ELSIF (v_receipt.asset_id,v_receipt.object_id,v_receipt.object_version,v_receipt.sha256,v_receipt.byte_size,
        v_receipt.verified_by_person_id,v_receipt.authority_relation_id)
   IS DISTINCT FROM (v_asset.id,p_object_id,p_object_version,p_readback_sha256,p_byte_size,
        v_intake.actor_id,v_intake.responsibility_id)
 THEN RAISE EXCEPTION 'conflicting completed original verification replay' USING ERRCODE='23505'; END IF;
 RETURN jsonb_build_object('contractVersion','titus_completed_intake_asset_receipt_v1',
  'intakeId',p_intake_id,'slotId',p_slot_id,'assetId',v_receipt.asset_id,
  'sha256',v_receipt.sha256,'byteSize',v_receipt.byte_size,'publicationApproved',false);
END $verify$;

-- Only return current verified asset bindings. An earlier receipt cannot
-- conceal a missing/replaced carrier or conflicting native asset identity.
CREATE FUNCTION public.titus_radio_completed_intake_verified_self_api_v1(p_intake_id uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $status$
DECLARE v_intake titus.radio_completed_production_intakes_v1%ROWTYPE; v_slots jsonb; v_count integer; v_total integer;
BEGIN
 PERFORM titus.require_completed_intake_session_v1();
 v_intake:=titus.radio_completed_intake_current_self_v1(p_intake_id);
 SELECT count(*) INTO v_total FROM titus.radio_completed_production_intake_slots_v1 s WHERE s.intake_id=p_intake_id;
 SELECT count(*),coalesce(jsonb_agg(jsonb_build_object('slotId',s.slot_id,'assetId',a.id,
  'sha256',r.sha256,'byteSize',r.byte_size) ORDER BY s.asset_role,s.ordinal),'[]'::jsonb)
 INTO v_count,v_slots
 FROM titus.radio_completed_production_intake_slots_v1 s
 JOIN titus.radio_completed_intake_asset_receipts_v1 r ON r.slot_id=s.slot_id
 JOIN transcript_core.assets a ON a.id=r.asset_id AND a.workspace_id=v_intake.workspace_id
  AND a.provenance_class='observed_original' AND a.storage_bucket='transcript-core-completed-productions'
  AND a.storage_path=s.storage_path AND a.content_hash=s.expected_sha256
  AND a.byte_size=s.byte_size AND a.mime_type=s.mime_type
 JOIN storage.objects o ON o.id=r.object_id AND o.version=r.object_version
  AND o.bucket_id=a.storage_bucket AND o.name=a.storage_path AND o.archived_at IS NULL
  AND coalesce(o.is_delete_marker,false)=false AND o.metadata->>'size'=s.byte_size::text
  AND o.metadata->>'mimetype'=s.mime_type
 JOIN storage.buckets b ON b.id=o.bucket_id AND b.public IS FALSE
 WHERE s.intake_id=p_intake_id AND r.sha256=s.expected_sha256 AND r.byte_size=s.byte_size
 AND (SELECT count(*) FROM storage.objects x WHERE x.bucket_id=o.bucket_id AND x.name=o.name
   AND x.archived_at IS NULL AND coalesce(x.is_delete_marker,false)=false)=1;
 RETURN jsonb_build_object('contractVersion','titus_completed_intake_verification_status_v1',
  'intakeId',p_intake_id,'personId',v_intake.actor_id,'verifiedSlots',v_slots,
  'allFilesVerified',v_total>0 AND v_count=v_total,'publicationApproved',false);
END $status$;

REVOKE ALL ON FUNCTION titus.require_completed_intake_session_v1(),
 titus.require_completed_intake_object_v1(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role,
 transcript_core_private_callback_runtime_v1,transcript_core_private_callback_executor_v1;
REVOKE ALL ON FUNCTION public.titus_radio_completed_intake_verification_snapshot_self_api_v1(uuid,uuid),
 public.titus_radio_completed_intake_verified_self_api_v1(uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.titus_radio_completed_intake_verification_snapshot_self_api_v1(uuid,uuid),
 public.titus_radio_completed_intake_verified_self_api_v1(uuid) TO authenticated;
REVOKE ALL ON FUNCTION transcript_core_callback_v1.private_verify_completed_intake_asset_v1(uuid,uuid,uuid,text,text,bigint)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1,transcript_core_moonwell_job_runtime_v1,
 transcript_core_private_callback_executor_v1;
GRANT EXECUTE ON FUNCTION transcript_core_callback_v1.private_verify_completed_intake_asset_v1(uuid,uuid,uuid,text,text,bigint)
 TO transcript_core_private_callback_executor_v1;
-- END EXACT HELD COMPONENT radio_completed_production_custody_candidate.sql

-- BEGIN EXACT HELD COMPONENT radio_completed_production_binding_candidate.sql f18471dd6ab8709995da7c094645bffacc874200
-- Held verified external-production correspondence. Does not create a new
-- Work registry, fabricate a manuscript or admit distribution rights.
-- Install after completed intake and custody. Binding is an explicit
-- institution-authored assertion to an already established native WEM.
CREATE TABLE titus.radio_completed_production_bindings_v1 (
 binding_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 intake_id uuid NOT NULL UNIQUE REFERENCES titus.radio_completed_production_intakes_v1(intake_id) ON DELETE RESTRICT,
 ledger_id uuid NOT NULL REFERENCES ledger.ledgers(id) ON DELETE RESTRICT,
 producer_id uuid NOT NULL REFERENCES reality.entities(id) ON DELETE RESTRICT,
 work_id uuid NOT NULL REFERENCES wnph.historical_works(id) ON DELETE RESTRICT,
 expression_id uuid NOT NULL REFERENCES wnph.expressions(id) ON DELETE RESTRICT,
 manifestation_id uuid NOT NULL REFERENCES wnph.manifestations(id) ON DELETE RESTRICT,
 metadata_asset_id uuid NOT NULL REFERENCES transcript_core.assets(id) ON DELETE RESTRICT,
 primary_asset_id uuid NOT NULL REFERENCES transcript_core.assets(id) ON DELETE RESTRICT,
 package_sha256 text NOT NULL CHECK(package_sha256~'^[0-9a-f]{64}$'),
 bound_by_person_id uuid NOT NULL REFERENCES reality.entities(id) ON DELETE RESTRICT,
 responsibility_id uuid NOT NULL REFERENCES reality.responsibility_relations(id) ON DELETE RESTRICT,
 request_id uuid NOT NULL,
 bound_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 UNIQUE(bound_by_person_id,request_id),
 UNIQUE(ledger_id,package_sha256),
 UNIQUE(manifestation_id)
);
ALTER TABLE titus.radio_completed_production_bindings_v1 ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON titus.radio_completed_production_bindings_v1 FROM PUBLIC,anon,authenticated,service_role;
CREATE TRIGGER completed_production_binding_immutable_v1 BEFORE UPDATE OR DELETE
 ON titus.radio_completed_production_bindings_v1 FOR EACH ROW
 EXECUTE FUNCTION titus.reject_radio_publication_mutation_v1();

-- Private relational package projection, shared by future admission and
-- preview. Every member retains its original native asset and exact
-- object ID/version receipt. No access grant is derived from this view.
CREATE VIEW titus.radio_completed_current_assets_v1 AS
 SELECT s.intake_id,s.slot_id,s.asset_role,s.ordinal,s.original_filename,s.mime_type,
        s.byte_size,s.expected_sha256,r.asset_id,r.object_id,r.object_version,
        a.storage_bucket,a.storage_path
 FROM titus.radio_completed_production_intake_slots_v1 s
 JOIN titus.radio_completed_intake_asset_receipts_v1 r ON r.slot_id=s.slot_id
 JOIN titus.radio_completed_production_intakes_v1 i ON i.intake_id=s.intake_id
 JOIN transcript_core.assets a ON a.id=r.asset_id AND a.workspace_id=i.workspace_id
  AND a.provenance_class='observed_original'
  AND a.storage_bucket='transcript-core-completed-productions' AND a.storage_path=s.storage_path
  AND a.content_hash=s.expected_sha256 AND a.byte_size=s.byte_size AND a.mime_type=s.mime_type
 JOIN storage.objects o ON o.id=r.object_id AND o.version=r.object_version
  AND o.bucket_id=a.storage_bucket AND o.name=a.storage_path AND o.archived_at IS NULL
  AND coalesce(o.is_delete_marker,false)=false AND o.metadata->>'size'=s.byte_size::text
  AND o.metadata->>'mimetype'=s.mime_type
 JOIN storage.buckets b ON b.id=o.bucket_id AND b.public IS FALSE
 WHERE r.sha256=s.expected_sha256 AND r.byte_size=s.byte_size
  AND (SELECT count(*) FROM storage.objects x WHERE x.bucket_id=o.bucket_id AND x.name=o.name
   AND x.archived_at IS NULL AND coalesce(x.is_delete_marker,false)=false)=1;
REVOKE ALL ON titus.radio_completed_current_assets_v1 FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION titus.radio_completed_package_digest_v1(p_intake_id uuid)
RETURNS text LANGUAGE sql VOLATILE SET search_path TO pg_catalog AS $digest$
 SELECT CASE WHEN count(*)>0 AND count(*)=(SELECT count(*) FROM titus.radio_completed_production_intake_slots_v1 s
    WHERE s.intake_id=p_intake_id)
  THEN encode(sha256(convert_to(jsonb_agg(jsonb_build_object(
   'role',a.asset_role,'ordinal',a.ordinal,'name',a.original_filename,'mimeType',a.mime_type,
   'sha256',a.expected_sha256,'byteSize',a.byte_size) ORDER BY a.asset_role,a.ordinal)::text,'UTF8')),'hex')
  ELSE NULL END
 FROM titus.radio_completed_current_assets_v1 a WHERE a.intake_id=p_intake_id
$digest$;
REVOKE ALL ON FUNCTION titus.radio_completed_package_digest_v1(uuid) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION public.titus_radio_bind_completed_production_self_api_v1(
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
   IS DISTINCT FROM (v_intake.ledger_id,v_intake.institution_id,p_work_id,p_expression_id,p_manifestation_id,
      v_meta,v_primary,v_digest,v_intake.actor_id,v_intake.responsibility_id)
  THEN RAISE EXCEPTION 'conflicting completed production correspondence' USING ERRCODE='23505'; END IF;
 ELSE
  INSERT INTO titus.radio_completed_production_bindings_v1(intake_id,ledger_id,producer_id,work_id,expression_id,
   manifestation_id,metadata_asset_id,primary_asset_id,package_sha256,bound_by_person_id,responsibility_id,request_id)
  VALUES(p_intake_id,v_intake.ledger_id,v_intake.institution_id,p_work_id,p_expression_id,p_manifestation_id,
   v_meta,v_primary,v_digest,v_intake.actor_id,v_intake.responsibility_id,p_request_id)
  RETURNING * INTO v_prior;
 END IF;
 RETURN jsonb_build_object('contractVersion','titus_completed_production_binding_v1','bindingId',v_prior.binding_id,
  'intakeId',p_intake_id,'producerId',v_intake.institution_id,'workId',p_work_id,'expressionId',p_expression_id,
  'editionId',p_manifestation_id,'packageSha256',v_digest,'publicationApproved',false);
END $bind$;
REVOKE ALL ON FUNCTION public.titus_radio_bind_completed_production_self_api_v1(uuid,uuid,uuid,uuid,uuid)
 FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.titus_radio_bind_completed_production_self_api_v1(uuid,uuid,uuid,uuid,uuid) TO authenticated;

-- A verified-original preview permit exposes no private local filenames,
-- raw evidence contents or unrestricted object chooser. Only the producer
-- may preview, and only the current, verified display/audio/document roles.
CREATE FUNCTION public.titus_radio_completed_preview_asset_self_api_v1(p_intake_id uuid,p_slot_id uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $preview$
DECLARE v_intake titus.radio_completed_production_intakes_v1%ROWTYPE; v_asset record;
BEGIN
 PERFORM titus.require_completed_intake_session_v1();
 v_intake:=titus.radio_completed_intake_current_self_v1(p_intake_id);
 IF titus.radio_completed_package_digest_v1(p_intake_id) IS NULL
 THEN RAISE EXCEPTION 'complete verified originals required for preview' USING ERRCODE='42501'; END IF;
 SELECT * INTO v_asset FROM titus.radio_completed_current_assets_v1 a
 WHERE a.intake_id=p_intake_id AND a.slot_id=p_slot_id
 AND a.asset_role IN ('continuous_audio','class_audio','cover_art','companion_pdf','publication_metadata');
 IF NOT FOUND THEN RAISE EXCEPTION 'verified preview asset unavailable' USING ERRCODE='42501'; END IF;
 RETURN jsonb_build_object('contractVersion','titus_completed_preview_asset_v1',
  'intakeId',p_intake_id,'slotId',p_slot_id,'personId',v_intake.actor_id,'workspaceId',v_intake.workspace_id,
  'assetId',v_asset.asset_id,'role',v_asset.asset_role,'mimeType',v_asset.mime_type,
  'byteSize',v_asset.byte_size,'sha256',v_asset.expected_sha256,'bucket',v_asset.storage_bucket,'path',v_asset.storage_path,
  'publicationApproved',false);
END $preview$;
REVOKE ALL ON FUNCTION public.titus_radio_completed_preview_asset_self_api_v1(uuid,uuid)
 FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.titus_radio_completed_preview_asset_self_api_v1(uuid,uuid) TO authenticated;
-- END EXACT HELD COMPONENT radio_completed_production_binding_candidate.sql

-- BEGIN EXACT HELD COMPONENT radio_completed_media_verification_candidate.sql 972435ca503de3b273161defe337bee54a1ca01d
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
-- END EXACT HELD COMPONENT radio_completed_media_verification_candidate.sql

COMMIT;
