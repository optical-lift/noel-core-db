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
