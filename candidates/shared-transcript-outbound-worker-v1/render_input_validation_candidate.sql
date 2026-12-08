-- HELD B4c-3a: validate a separate pre-render descriptor against locked
-- canonical source. No job insertion, new runtime grant, or voice authorization.
BEGIN;

-- The supported descriptor has only ASCII keys/strings, booleans and bounded
-- positive integers. Sorted keys with C collation and compact JSON match the
-- existing Python canonical() for this deliberately restricted value domain.
CREATE FUNCTION transcript_core.canonical_outbound_input_ascii_v1(p jsonb)
 RETURNS text LANGUAGE plpgsql IMMUTABLE STRICT SECURITY INVOKER SET search_path=pg_catalog AS $encode$
DECLARE v text;
BEGIN
 CASE jsonb_typeof(p)
 WHEN 'object' THEN
  IF EXISTS(SELECT 1 FROM jsonb_object_keys(p) AS x(k) WHERE k !~ '^[A-Za-z_][A-Za-z0-9_]*$') THEN
   RAISE EXCEPTION USING ERRCODE='22023',MESSAGE='OUTBOUND_INPUT_ENCODING_UNSUPPORTED';
  END IF;
  SELECT '{'||coalesce(string_agg(to_jsonb(k)::text||':'||
   transcript_core.canonical_outbound_input_ascii_v1(value),',' ORDER BY k COLLATE "C"),'')||'}'
   INTO v FROM jsonb_each(p) AS e(k,value);
  RETURN v;
 WHEN 'string' THEN
  v:=p#>>'{}';
  IF v COLLATE "C" !~ '^[A-Za-z0-9 ./_-]+ THEN
   RAISE EXCEPTION USING ERRCODE='22023',MESSAGE='OUTBOUND_INPUT_ENCODING_UNSUPPORTED';
  END IF;
  RETURN p::text;
 WHEN 'number' THEN
  IF p::text !~ '^(0|[1-9][0-9]{0,9})$' THEN
   RAISE EXCEPTION USING ERRCODE='22023',MESSAGE='OUTBOUND_INPUT_ENCODING_UNSUPPORTED';
  END IF;
  RETURN p::text;
 WHEN 'boolean' THEN RETURN p::text;
 ELSE RAISE EXCEPTION USING ERRCODE='22023',MESSAGE='OUTBOUND_INPUT_ENCODING_UNSUPPORTED';
 END CASE;
END $encode$;
REVOKE ALL ON FUNCTION transcript_core.canonical_outbound_input_ascii_v1(jsonb)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1,
 transcript_core_private_callback_executor_v1,transcript_core_moonwell_job_runtime_v1,
 transcript_core_outbound_job_writer_v1;

CREATE FUNCTION transcript_core.check_outbound_render_input_v1(
 p_workspace uuid,p_production uuid,p_revision uuid,p_asset uuid,p_profile uuid,p_descriptor jsonb
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $check$
DECLARE
 src jsonb; inp jsonb; loc jsonb; k text; v_text text; v_title text;
 v_format text; v_mime text; n integer:=0; unit record; v_sha text;
 top_keys constant text[]:=ARRAY['schema','workspaceId','productionId','documentId','manuscriptRevisionId',
  'sourceAssetId','profileId','profileRuleVersion','input','publication_approved'];
 inp_keys constant text[]:=ARRAY['schema','title','local','delivery','publication_approved'];
 loc_keys constant text[]:=ARRAY['sourceId','sourceRevision','originalFormat','originalSha256','originalByteSize',
  'extractedSha256','extractedByteSize','intakeReceiptSha256','planSha256','groupingSha256',
  'preparationMode','narratorId','narratorRevision','narratorProfileSha256','modelSnapshot'];
BEGIN
 IF p_descriptor IS NULL OR pg_column_size(p_descriptor)>8192
 OR jsonb_typeof(p_descriptor) IS DISTINCT FROM 'object'
 OR NOT(p_descriptor ?& top_keys) OR p_descriptor-top_keys<>'{}'::jsonb THEN
  RAISE EXCEPTION USING ERRCODE='22023',MESSAGE='EXACT_OUTBOUND_INPUT_REQUIRED';
 END IF;
 inp:=p_descriptor->'input'; loc:=inp->'local';
 IF jsonb_typeof(inp) IS DISTINCT FROM 'object' OR NOT(inp ?& inp_keys) OR inp-inp_keys<>'{}'::jsonb
 OR jsonb_typeof(loc) IS DISTINCT FROM 'object' OR NOT(loc ?& loc_keys) OR loc-loc_keys<>'{}'::jsonb
 OR p_descriptor->>'schema' IS DISTINCT FROM 'transcript_core_outbound_render_input_v1'
 OR inp->>'schema' IS DISTINCT FROM 'local_outbound_render_input_v1'
 OR p_descriptor->'publication_approved' IS DISTINCT FROM 'false'::jsonb
 OR inp->'publication_approved' IS DISTINCT FROM 'false'::jsonb THEN
  RAISE EXCEPTION USING ERRCODE='22023',MESSAGE='EXACT_OUTBOUND_INPUT_REQUIRED';
 END IF;
 v_title:=inp->>'title';
 IF jsonb_typeof(inp->'title') IS DISTINCT FROM 'string' OR v_title !~ '^[A-Za-z0-9][A-Za-z0-9 ._-]{0,119}$'
 OR right(v_title,1) IN ('.',' ') THEN
  RAISE EXCEPTION USING ERRCODE='22023',MESSAGE='OUTBOUND_INPUT_TITLE_INVALID';
 END IF;
 FOREACH k IN ARRAY ARRAY['sourceId','narratorId'] LOOP
  IF jsonb_typeof(loc->k) IS DISTINCT FROM 'string'
  OR (loc->>k) !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' THEN
   RAISE EXCEPTION USING ERRCODE='22023',MESSAGE='OUTBOUND_INPUT_LINEAGE_INVALID';
  END IF;
 END LOOP;
 FOREACH k IN ARRAY ARRAY['originalSha256','extractedSha256','intakeReceiptSha256','planSha256','groupingSha256','narratorProfileSha256'] LOOP
  IF jsonb_typeof(loc->k) IS DISTINCT FROM 'string' OR (loc->>k) !~ '^[0-9a-f]{64}$' THEN
   RAISE EXCEPTION USING ERRCODE='22023',MESSAGE='OUTBOUND_INPUT_LINEAGE_INVALID';
  END IF;
 END LOOP;
 IF loc->>'sourceRevision' IS DISTINCT FROM 'intake-v1'
 OR loc->>'preparationMode' IS DISTINCT FROM 'research-listening-v1'
 OR jsonb_typeof(loc->'originalFormat') IS DISTINCT FROM 'string'
 OR loc->>'originalFormat' NOT IN ('txt','docx')
 OR loc->'narratorRevision' IS DISTINCT FROM '1'::jsonb
 OR jsonb_typeof(loc->'modelSnapshot') IS DISTINCT FROM 'string'
 OR (loc->>'modelSnapshot') !~ '^[0-9a-f]{40}$' THEN
  RAISE EXCEPTION USING ERRCODE='22023',MESSAGE='OUTBOUND_INPUT_LINEAGE_INVALID';
 END IF;
 FOREACH k IN ARRAY ARRAY['originalByteSize','extractedByteSize'] LOOP
  IF jsonb_typeof(loc->k) IS DISTINCT FROM 'number' OR (loc->>k) !~ '^[1-9][0-9]{0,6}$' THEN
   RAISE EXCEPTION USING ERRCODE='22023',MESSAGE='OUTBOUND_INPUT_SIZE_INVALID';
  END IF;
  IF (loc->>k)::integer>8388608 THEN
   RAISE EXCEPTION USING ERRCODE='22023',MESSAGE='OUTBOUND_INPUT_SIZE_INVALID';
  END IF;
 END LOOP;
 IF (loc->>'extractedByteSize')::integer>49152 THEN
  RAISE EXCEPTION USING ERRCODE='22023',MESSAGE='OUTBOUND_INPUT_SIZE_INVALID';
 END IF;

 -- Existing authenticated source check holds production, source and producer
 -- locks. It validates source ownership, profile, canonical original and no master.
 src:=transcript_core.check_outbound_audiobook_source_v1(p_workspace,p_production,p_revision,p_asset,p_profile);
 FOREACH k IN ARRAY ARRAY['workspaceId','productionId','documentId','manuscriptRevisionId','sourceAssetId','profileId','profileRuleVersion'] LOOP
  IF p_descriptor->k IS DISTINCT FROM src->k THEN
   RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='OUTBOUND_INPUT_CANONICAL_MISMATCH';
  END IF;
 END LOOP;
 IF inp->'delivery' IS DISTINCT FROM src->'profileConfiguration'
 OR loc->'originalSha256' IS DISTINCT FROM src->'originalSha256'
 OR loc->'originalByteSize' IS DISTINCT FROM src->'originalByteSize'
 OR loc->'extractedSha256' IS DISTINCT FROM src->'extractedSha256' THEN
  RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='OUTBOUND_INPUT_CANONICAL_MISMATCH';
 END IF;
 SELECT mr.source_format,a.mime_type INTO v_format,v_mime
 FROM transcript_core.manuscript_revisions mr JOIN transcript_core.assets a ON a.id=mr.source_asset_id
 JOIN transcript_core.manuscript_documents md ON md.id=mr.manuscript_document_id
 JOIN transcript_core.productions p ON p.id=p_production
 WHERE mr.id=p_revision AND a.id=p_asset AND md.title=v_title AND p.title=v_title
 FOR SHARE OF mr,a,md;
 IF NOT FOUND OR v_format IS DISTINCT FROM loc->>'originalFormat'
 OR v_mime IS DISTINCT FROM (CASE WHEN v_format='txt' THEN 'text/plain'
  ELSE 'application/vnd.openxmlformats-officedocument.wordprocessingml.document' END) THEN
  RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='OUTBOUND_INPUT_TITLE_OR_FORMAT_MISMATCH';
 END IF;
 -- Same one paragraph_group contract as existing pre-render formation.
 -- The held fixture adds only a faithful minimal narration_units projection.
 FOR unit IN SELECT sequence,unit_kind,text FROM transcript_core.narration_units
 WHERE manuscript_revision_id=p_revision ORDER BY sequence FOR SHARE LOOP
  n:=n+1;
  IF n<>1 OR unit.sequence<>1 OR unit.unit_kind<>'paragraph_group' THEN
   RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='OUTBOUND_INPUT_UNITS_MISMATCH';
  END IF;
  v_text:=unit.text;
 END LOOP;
 IF n<>1 OR octet_length(convert_to(v_text,'UTF8')) IS DISTINCT FROM (loc->>'extractedByteSize')::integer
 OR encode(sha256(convert_to(v_text,'UTF8')),'hex') IS DISTINCT FROM loc->>'extractedSha256' THEN
  RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='OUTBOUND_INPUT_UNITS_MISMATCH';
 END IF;
 v_sha:=encode(sha256(convert_to(transcript_core.canonical_outbound_input_ascii_v1(p_descriptor),'UTF8')),'hex');
 -- Current authorization checked again after all source locks/encoding.
 IF (auth.jwt()->>'exp')::bigint<=extract(epoch from clock_timestamp())
 OR NOT EXISTS(SELECT 1 FROM auth.sessions s WHERE s.id=(src->>'producerSessionId')::uuid
  AND s.user_id=(src->>'producerId')::uuid AND (s.not_after IS NULL OR s.not_after>clock_timestamp())) THEN
  RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='OUTBOUND_PRODUCER_EXPIRED';
 END IF;
 RETURN jsonb_build_object('contractVersion','transcript_core_outbound_input_check_v1',
  'inputSha256',v_sha,'descriptor',p_descriptor,'publication_approved',false);
END $check$;
REVOKE ALL ON FUNCTION transcript_core.check_outbound_render_input_v1(uuid,uuid,uuid,uuid,uuid,jsonb)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1,
 transcript_core_private_callback_executor_v1,transcript_core_moonwell_job_runtime_v1,
 transcript_core_outbound_job_writer_v1;
COMMIT;
 THEN
   RAISE EXCEPTION USING ERRCODE='22023',MESSAGE='OUTBOUND_INPUT_ENCODING_UNSUPPORTED';
  END IF;
  RETURN p::text;
 WHEN 'number' THEN
  IF p::text !~ '^(0|[1-9][0-9]{0,9})$' THEN
   RAISE EXCEPTION USING ERRCODE='22023',MESSAGE='OUTBOUND_INPUT_ENCODING_UNSUPPORTED';
  END IF;
  RETURN p::text;
 WHEN 'boolean' THEN RETURN p::text;
 ELSE RAISE EXCEPTION USING ERRCODE='22023',MESSAGE='OUTBOUND_INPUT_ENCODING_UNSUPPORTED';
 END CASE;
END $encode$;
REVOKE ALL ON FUNCTION transcript_core.canonical_outbound_input_ascii_v1(jsonb)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1,
 transcript_core_private_callback_executor_v1,transcript_core_moonwell_job_runtime_v1,
 transcript_core_outbound_job_writer_v1;

CREATE FUNCTION transcript_core.check_outbound_render_input_v1(
 p_workspace uuid,p_production uuid,p_revision uuid,p_asset uuid,p_profile uuid,p_descriptor jsonb
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path=pg_catalog AS $check$
DECLARE
 src jsonb; inp jsonb; loc jsonb; k text; v_text text; v_title text;
 v_format text; v_mime text; n integer:=0; unit record; v_sha text;
 top_keys constant text[]:=ARRAY['schema','workspaceId','productionId','documentId','manuscriptRevisionId',
  'sourceAssetId','profileId','profileRuleVersion','input','publication_approved'];
 inp_keys constant text[]:=ARRAY['schema','title','local','delivery','publication_approved'];
 loc_keys constant text[]:=ARRAY['sourceId','sourceRevision','originalFormat','originalSha256','originalByteSize',
  'extractedSha256','extractedByteSize','intakeReceiptSha256','planSha256','groupingSha256',
  'preparationMode','narratorId','narratorRevision','narratorProfileSha256','modelSnapshot'];
BEGIN
 IF p_descriptor IS NULL OR pg_column_size(p_descriptor)>8192
 OR jsonb_typeof(p_descriptor) IS DISTINCT FROM 'object'
 OR NOT(p_descriptor ?& top_keys) OR p_descriptor-top_keys<>'{}'::jsonb THEN
  RAISE EXCEPTION USING ERRCODE='22023',MESSAGE='EXACT_OUTBOUND_INPUT_REQUIRED';
 END IF;
 inp:=p_descriptor->'input'; loc:=inp->'local';
 IF jsonb_typeof(inp) IS DISTINCT FROM 'object' OR NOT(inp ?& inp_keys) OR inp-inp_keys<>'{}'::jsonb
 OR jsonb_typeof(loc) IS DISTINCT FROM 'object' OR NOT(loc ?& loc_keys) OR loc-loc_keys<>'{}'::jsonb
 OR p_descriptor->>'schema' IS DISTINCT FROM 'transcript_core_outbound_render_input_v1'
 OR inp->>'schema' IS DISTINCT FROM 'local_outbound_render_input_v1'
 OR p_descriptor->'publication_approved' IS DISTINCT FROM 'false'::jsonb
 OR inp->'publication_approved' IS DISTINCT FROM 'false'::jsonb THEN
  RAISE EXCEPTION USING ERRCODE='22023',MESSAGE='EXACT_OUTBOUND_INPUT_REQUIRED';
 END IF;
 v_title:=inp->>'title';
 IF jsonb_typeof(inp->'title') IS DISTINCT FROM 'string' OR v_title !~ '^[A-Za-z0-9][A-Za-z0-9 ._-]{0,119}$'
 OR right(v_title,1) IN ('.',' ') THEN
  RAISE EXCEPTION USING ERRCODE='22023',MESSAGE='OUTBOUND_INPUT_TITLE_INVALID';
 END IF;
 FOREACH k IN ARRAY ARRAY['sourceId','narratorId'] LOOP
  IF jsonb_typeof(loc->k) IS DISTINCT FROM 'string'
  OR (loc->>k) !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' THEN
   RAISE EXCEPTION USING ERRCODE='22023',MESSAGE='OUTBOUND_INPUT_LINEAGE_INVALID';
  END IF;
 END LOOP;
 FOREACH k IN ARRAY ARRAY['originalSha256','extractedSha256','intakeReceiptSha256','planSha256','groupingSha256','narratorProfileSha256'] LOOP
  IF jsonb_typeof(loc->k) IS DISTINCT FROM 'string' OR (loc->>k) !~ '^[0-9a-f]{64}$' THEN
   RAISE EXCEPTION USING ERRCODE='22023',MESSAGE='OUTBOUND_INPUT_LINEAGE_INVALID';
  END IF;
 END LOOP;
 IF loc->>'sourceRevision' IS DISTINCT FROM 'intake-v1'
 OR loc->>'preparationMode' IS DISTINCT FROM 'research-listening-v1'
 OR jsonb_typeof(loc->'originalFormat') IS DISTINCT FROM 'string'
 OR loc->>'originalFormat' NOT IN ('txt','docx')
 OR loc->'narratorRevision' IS DISTINCT FROM '1'::jsonb
 OR jsonb_typeof(loc->'modelSnapshot') IS DISTINCT FROM 'string'
 OR (loc->>'modelSnapshot') !~ '^[0-9a-f]{40}$' THEN
  RAISE EXCEPTION USING ERRCODE='22023',MESSAGE='OUTBOUND_INPUT_LINEAGE_INVALID';
 END IF;
 FOREACH k IN ARRAY ARRAY['originalByteSize','extractedByteSize'] LOOP
  IF jsonb_typeof(loc->k) IS DISTINCT FROM 'number' OR (loc->>k) !~ '^[1-9][0-9]{0,6}$' THEN
   RAISE EXCEPTION USING ERRCODE='22023',MESSAGE='OUTBOUND_INPUT_SIZE_INVALID';
  END IF;
  IF (loc->>k)::integer>8388608 THEN
   RAISE EXCEPTION USING ERRCODE='22023',MESSAGE='OUTBOUND_INPUT_SIZE_INVALID';
  END IF;
 END LOOP;
 IF (loc->>'extractedByteSize')::integer>49152 THEN
  RAISE EXCEPTION USING ERRCODE='22023',MESSAGE='OUTBOUND_INPUT_SIZE_INVALID';
 END IF;

 -- Existing authenticated source check holds production, source and producer
 -- locks. It validates source ownership, profile, canonical original and no master.
 src:=transcript_core.check_outbound_audiobook_source_v1(p_workspace,p_production,p_revision,p_asset,p_profile);
 FOREACH k IN ARRAY ARRAY['workspaceId','productionId','documentId','manuscriptRevisionId','sourceAssetId','profileId','profileRuleVersion'] LOOP
  IF p_descriptor->k IS DISTINCT FROM src->k THEN
   RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='OUTBOUND_INPUT_CANONICAL_MISMATCH';
  END IF;
 END LOOP;
 IF inp->'delivery' IS DISTINCT FROM src->'profileConfiguration'
 OR loc->'originalSha256' IS DISTINCT FROM src->'originalSha256'
 OR loc->'originalByteSize' IS DISTINCT FROM src->'originalByteSize'
 OR loc->'extractedSha256' IS DISTINCT FROM src->'extractedSha256' THEN
  RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='OUTBOUND_INPUT_CANONICAL_MISMATCH';
 END IF;
 SELECT mr.source_format,a.mime_type INTO v_format,v_mime
 FROM transcript_core.manuscript_revisions mr JOIN transcript_core.assets a ON a.id=mr.source_asset_id
 JOIN transcript_core.manuscript_documents md ON md.id=mr.manuscript_document_id
 JOIN transcript_core.productions p ON p.id=p_production
 WHERE mr.id=p_revision AND a.id=p_asset AND md.title=v_title AND p.title=v_title
 FOR SHARE OF mr,a,md;
 IF NOT FOUND OR v_format IS DISTINCT FROM loc->>'originalFormat'
 OR v_mime IS DISTINCT FROM CASE WHEN v_format='txt' THEN 'text/plain'
  ELSE 'application/vnd.openxmlformats-officedocument.wordprocessingml.document' END THEN
  RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='OUTBOUND_INPUT_TITLE_OR_FORMAT_MISMATCH';
 END IF;
 -- Same one paragraph_group contract as existing pre-render formation.
 -- The held fixture adds only a faithful minimal narration_units projection.
 FOR unit IN SELECT sequence,unit_kind,text FROM transcript_core.narration_units
 WHERE manuscript_revision_id=p_revision ORDER BY sequence FOR SHARE LOOP
  n:=n+1;
  IF n<>1 OR unit.sequence<>1 OR unit.unit_kind<>'paragraph_group' THEN
   RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='OUTBOUND_INPUT_UNITS_MISMATCH';
  END IF;
  v_text:=unit.text;
 END LOOP;
 IF n<>1 OR octet_length(convert_to(v_text,'UTF8')) IS DISTINCT FROM (loc->>'extractedByteSize')::integer
 OR encode(sha256(convert_to(v_text,'UTF8')),'hex') IS DISTINCT FROM loc->>'extractedSha256' THEN
  RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='OUTBOUND_INPUT_UNITS_MISMATCH';
 END IF;
 v_sha:=encode(sha256(convert_to(transcript_core.canonical_outbound_input_ascii_v1(p_descriptor),'UTF8')),'hex');
 -- Current authorization checked again after all source locks/encoding.
 IF (auth.jwt()->>'exp')::bigint<=extract(epoch from clock_timestamp())
 OR NOT EXISTS(SELECT 1 FROM auth.sessions s WHERE s.id=(src->>'producerSessionId')::uuid
  AND s.user_id=(src->>'producerId')::uuid AND (s.not_after IS NULL OR s.not_after>clock_timestamp())) THEN
  RAISE EXCEPTION USING ERRCODE='42501',MESSAGE='OUTBOUND_PRODUCER_EXPIRED';
 END IF;
 RETURN jsonb_build_object('contractVersion','transcript_core_outbound_input_check_v1',
  'inputSha256',v_sha,'descriptor',p_descriptor,'publication_approved',false);
END $check$;
REVOKE ALL ON FUNCTION transcript_core.check_outbound_render_input_v1(uuid,uuid,uuid,uuid,uuid,jsonb)
 FROM PUBLIC,anon,authenticated,service_role,transcript_core_private_callback_runtime_v1,
 transcript_core_private_callback_executor_v1,transcript_core_moonwell_job_runtime_v1,
 transcript_core_outbound_job_writer_v1;
COMMIT;
