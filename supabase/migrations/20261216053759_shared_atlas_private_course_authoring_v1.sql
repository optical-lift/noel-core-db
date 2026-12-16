BEGIN;
-- Held source only. No production DDL or authorization changes.
-- Native signed wrapper remains the human authority membrane. All shared
-- cores accept an already authorized Course and, for writes, verified actor
-- coordinates supplied by a private admission boundary, never by an API caller.
CREATE TEMP TABLE private_course_native_preimage(oid oid PRIMARY KEY,metadata jsonb) ON COMMIT DROP;
DO $preflight$
DECLARE r record; f oid;
BEGIN
 FOR r IN SELECT * FROM (VALUES
 ('public.shared_teaching_course_outline_read_self_api_v1(uuid)','77699523ba3ad8fcbf8fba1d00107d4e'),
 ('public.shared_teaching_course_material_read_self_api_v1(uuid)','187c5c4ac813c352181feebc0fd4702b'),
 ('public.shared_teaching_course_unit_read_self_api_v1(uuid)','1978930b87995fd0f9fc5c8858a8b151'),
 ('public.shared_teaching_course_unit_create_self_api_v1(uuid,uuid,text,text)','7a71e348f91209986b4e059ff28e59ab'),
 ('public.shared_teaching_course_material_save_self_api_v1(uuid,uuid,integer,text)','4a1919e8fed8d9f8eefdf02458b9d59b'),
 ('public.shared_teaching_course_unit_save_self_api_v1(uuid,uuid,integer,text)','485738e2e3e4409231b961619dacf7ad')
 ) v(signature,expected) LOOP
 f:=to_regprocedure(r.signature);
 IF f IS NULL OR (SELECT md5(prosrc) FROM pg_proc WHERE oid=f) IS DISTINCT FROM r.expected THEN
 RAISE EXCEPTION 'Private Course native source drift: %',r.signature; END IF;
 INSERT INTO private_course_native_preimage SELECT p.oid,to_jsonb(p)-'prosrc' FROM pg_proc p WHERE p.oid=f;
 END LOOP;
END
$preflight$;

CREATE FUNCTION atlas.private_course_outline_read_operation_core_v1(p_authorized_course_id uuid,p_course_id uuid) RETURNS jsonb
LANGUAGE plpgsql SECURITY INVOKER SET search_path='pg_catalog'
AS $core$
DECLARE v_course uuid;v_units jsonb;
BEGIN
 v_course:=p_authorized_course_id;
 IF v_course IS NULL OR v_course IS DISTINCT FROM p_course_id THEN
  RAISE EXCEPTION 'authorized Course required' USING ERRCODE='42501';
 END IF;
 SELECT coalesce(jsonb_agg(jsonb_build_object(
  'unitId',u.unit_id,'kind',u.kind,'title',u.title,
  'position',u.display_position,'createdAt',u.created_at)
   ORDER BY u.display_position,u.unit_id),'[]'::jsonb)
 INTO v_units FROM atlas.teaching_course_units u
 WHERE u.course_id=v_course;
 RETURN jsonb_build_object(
  'contractVersion','shared_teaching_course_outline_v1',
  'courseId',v_course,'units',v_units);
END
$core$;
REVOKE ALL ON FUNCTION atlas.private_course_outline_read_operation_core_v1(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION atlas.private_course_material_read_operation_core_v1(p_authorized_course_id uuid,p_course_id uuid) RETURNS jsonb
LANGUAGE plpgsql SECURITY INVOKER SET search_path='pg_catalog'
AS $core$
DECLARE v_course uuid; v_revision atlas.teaching_course_manuscript_revisions%ROWTYPE;
BEGIN
 v_course:=p_authorized_course_id;
 IF v_course IS NULL OR v_course IS DISTINCT FROM p_course_id THEN
  RAISE EXCEPTION 'authorized Course required' USING ERRCODE='42501';
 END IF;
 SELECT * INTO v_revision
 FROM atlas.teaching_course_manuscript_revisions r
 WHERE r.course_id=v_course
 ORDER BY r.revision_number DESC LIMIT 1;
 RETURN jsonb_build_object(
  'contractVersion','shared_teaching_course_material_v1',
  'courseId',v_course,
  'material',CASE WHEN v_revision.revision_id IS NULL THEN NULL ELSE
   jsonb_build_object(
    'revisionId',v_revision.revision_id,
    'revisionNumber',v_revision.revision_number,
    'text',v_revision.body_text,
    'savedAt',v_revision.recorded_at) END);
END
$core$;
REVOKE ALL ON FUNCTION atlas.private_course_material_read_operation_core_v1(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION atlas.private_course_unit_read_operation_core_v1(p_authorized_course_id uuid,p_unit_id uuid) RETURNS jsonb
LANGUAGE plpgsql SECURITY INVOKER SET search_path='pg_catalog'
AS $core$
DECLARE
 v_unit atlas.teaching_course_units%ROWTYPE;
 v_revision atlas.teaching_course_unit_revisions%ROWTYPE;
 v_course uuid;
BEGIN
 IF p_unit_id IS NULL THEN
  RAISE EXCEPTION 'authorized Unit required' USING ERRCODE='42501';
 END IF;
 SELECT * INTO v_unit FROM atlas.teaching_course_units WHERE unit_id=p_unit_id;
 IF v_unit.unit_id IS NULL THEN
  RAISE EXCEPTION 'authorized Unit required' USING ERRCODE='42501';
 END IF;
 v_course:=p_authorized_course_id;
 IF v_course IS NULL OR v_course IS DISTINCT FROM v_unit.course_id THEN
  RAISE EXCEPTION 'authorized Course required' USING ERRCODE='42501';
 END IF;
 SELECT * INTO v_revision FROM atlas.teaching_course_unit_revisions
 WHERE unit_id=v_unit.unit_id ORDER BY revision_number DESC LIMIT 1;
 RETURN jsonb_build_object(
  'contractVersion','shared_teaching_course_unit_material_v1',
  'courseId',v_course,
  'unit',jsonb_build_object(
   'unitId',v_unit.unit_id,'kind',v_unit.kind,'title',v_unit.title,
   'position',v_unit.display_position,'createdAt',v_unit.created_at),
  'material',CASE WHEN v_revision.revision_id IS NULL THEN NULL ELSE
  jsonb_build_object(
   'revisionId',v_revision.revision_id,
   'revisionNumber',v_revision.revision_number,
   'text',v_revision.body_text,'savedAt',v_revision.recorded_at) END);
END
$core$;
REVOKE ALL ON FUNCTION atlas.private_course_unit_read_operation_core_v1(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION atlas.private_course_unit_create_operation_core_v1(p_authorized_course_id uuid,p_actor_user_id uuid,p_actor_person_id uuid,p_course_id uuid,p_request_id uuid,p_kind text,p_title text) RETURNS jsonb
LANGUAGE plpgsql SECURITY INVOKER SET search_path='pg_catalog'
AS $core$
DECLARE
 v_course uuid;v_person uuid;v_title text:=btrim(coalesce(p_title,''));
 v_previous atlas.teaching_course_units%ROWTYPE;
 v_position integer;v_count integer;
BEGIN
 IF p_request_id IS NULL OR p_kind IS NULL
  OR p_kind NOT IN ('lesson','assignment')
  OR length(v_title) NOT BETWEEN 1 AND 150 THEN
  RAISE EXCEPTION 'invalid Unit create request' USING ERRCODE='22023';
 END IF;
 v_course:=p_authorized_course_id;
 IF v_course IS NULL OR v_course IS DISTINCT FROM p_course_id THEN
  RAISE EXCEPTION 'authorized Course required' USING ERRCODE='42501';
 END IF;
 v_person:=p_actor_person_id;
 IF p_actor_user_id IS NULL OR v_person IS NULL THEN RAISE EXCEPTION 'Verified author required' USING ERRCODE='42501'; END IF;
 SELECT * INTO v_previous FROM atlas.teaching_course_units
 WHERE course_id=v_course AND create_request_id=p_request_id;
 IF v_previous.unit_id IS NOT NULL THEN
  IF v_previous.kind IS DISTINCT FROM p_kind
     OR coalesce((SELECT r.previous_title FROM atlas.teaching_object_title_revisions r
     WHERE r.course_id=v_course AND r.object_kind='unit'
       AND r.object_id=v_previous.unit_id AND r.revision_number=1),v_previous.title)
       IS DISTINCT FROM v_title THEN
   RAISE EXCEPTION 'Unit create request changed' USING ERRCODE='23505';
  END IF;
  RETURN atlas.private_course_outline_read_operation_core_v1(v_course,v_course);
 END IF;
 SELECT count(*),coalesce(max(display_position),0)+1024
 INTO v_count,v_position
 FROM atlas.teaching_course_units WHERE course_id=v_course;
 IF v_count>=100 THEN
  RAISE EXCEPTION 'Course Unit limit reached' USING ERRCODE='22023';
 END IF;
 INSERT INTO atlas.teaching_course_units(
  course_id,create_request_id,kind,title,display_position,
  created_by_person_entity_id,created_by_auth_user_id)
 VALUES(v_course,p_request_id,p_kind,v_title,v_position,v_person,p_actor_user_id);
 RETURN atlas.private_course_outline_read_operation_core_v1(v_course,v_course);
END
$core$;
REVOKE ALL ON FUNCTION atlas.private_course_unit_create_operation_core_v1(uuid,uuid,uuid,uuid,uuid,text,text) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION atlas.private_course_material_save_operation_core_v1(p_authorized_course_id uuid,p_actor_user_id uuid,p_actor_person_id uuid,p_course_id uuid,p_request_id uuid,p_expected_revision integer,p_text text) RETURNS jsonb
LANGUAGE plpgsql SECURITY INVOKER SET search_path='pg_catalog'
AS $core$
DECLARE
 v_course uuid;v_person uuid;v_previous atlas.teaching_course_manuscript_revisions%ROWTYPE;
 v_latest integer;
BEGIN
 IF p_request_id IS NULL OR p_expected_revision IS NULL
  OR p_expected_revision<0 OR p_expected_revision>=10000
  OR p_text IS NULL OR char_length(p_text)>40000 THEN
  RAISE EXCEPTION 'invalid manuscript request' USING ERRCODE='22023';
 END IF;
 v_course:=p_authorized_course_id;
 IF v_course IS NULL OR v_course IS DISTINCT FROM p_course_id THEN
  RAISE EXCEPTION 'authorized Course required' USING ERRCODE='42501';
 END IF;
 v_person:=p_actor_person_id;
 IF p_actor_user_id IS NULL OR v_person IS NULL THEN RAISE EXCEPTION 'Verified author required' USING ERRCODE='42501'; END IF;
 SELECT * INTO v_previous FROM atlas.teaching_course_manuscript_revisions r
 WHERE r.course_id=v_course AND r.edit_request_id=p_request_id;
 IF v_previous.revision_id IS NOT NULL THEN
  IF v_previous.based_on_revision IS DISTINCT FROM p_expected_revision
    OR v_previous.body_text IS DISTINCT FROM p_text THEN
   RAISE EXCEPTION 'replayed manuscript request differs' USING ERRCODE='23505';
  END IF;
  RETURN atlas.private_course_material_read_operation_core_v1(v_course,v_course);
 END IF;
 SELECT coalesce(max(revision_number),0) INTO v_latest
 FROM atlas.teaching_course_manuscript_revisions WHERE course_id=v_course;
 IF v_latest<>p_expected_revision THEN
  RAISE EXCEPTION 'stale manuscript revision' USING ERRCODE='40001';
 END IF;
 INSERT INTO atlas.teaching_course_manuscript_revisions(
  course_id,edit_request_id,based_on_revision,revision_number,body_text,
  recorded_by_person_entity_id,recorded_by_auth_user_id)
 VALUES(v_course,p_request_id,v_latest,v_latest+1,p_text,
  v_person,p_actor_user_id);
 RETURN atlas.private_course_material_read_operation_core_v1(v_course,v_course);
END
$core$;
REVOKE ALL ON FUNCTION atlas.private_course_material_save_operation_core_v1(uuid,uuid,uuid,uuid,uuid,integer,text) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION atlas.private_course_unit_save_operation_core_v1(p_authorized_course_id uuid,p_actor_user_id uuid,p_actor_person_id uuid,p_unit_id uuid,p_request_id uuid,p_expected_revision integer,p_text text) RETURNS jsonb
LANGUAGE plpgsql SECURITY INVOKER SET search_path='pg_catalog'
AS $core$
DECLARE
 v_unit atlas.teaching_course_units%ROWTYPE;
 v_prev atlas.teaching_course_unit_revisions%ROWTYPE;
 v_person uuid;v_course uuid;v_latest integer;
BEGIN
 IF p_unit_id IS NULL OR p_request_id IS NULL
 OR p_expected_revision IS NULL OR p_expected_revision<0
 OR p_expected_revision>=10000 OR p_text IS NULL
 OR char_length(p_text)>20000 THEN
  RAISE EXCEPTION 'invalid Unit revision write' USING ERRCODE='22023';
 END IF;
 SELECT * INTO v_unit FROM atlas.teaching_course_units WHERE unit_id=p_unit_id;
 IF v_unit.unit_id IS NULL THEN
  RAISE EXCEPTION 'authorized Unit required' USING ERRCODE='42501';
 END IF;
 v_course:=p_authorized_course_id;
 IF v_course IS NULL OR v_course IS DISTINCT FROM v_unit.course_id THEN
  RAISE EXCEPTION 'authorized Course required' USING ERRCODE='42501';
 END IF;
 v_person:=p_actor_person_id;
 IF p_actor_user_id IS NULL OR v_person IS NULL THEN RAISE EXCEPTION 'Verified author required' USING ERRCODE='42501'; END IF;
 SELECT * INTO v_prev FROM atlas.teaching_course_unit_revisions
 WHERE unit_id=p_unit_id AND edit_request_id=p_request_id;
 IF v_prev.revision_id IS NOT NULL THEN
  IF v_prev.based_on_revision IS DISTINCT FROM p_expected_revision
  OR v_prev.body_text IS DISTINCT FROM p_text THEN
   RAISE EXCEPTION 'Unit request changed' USING ERRCODE='23505';
  END IF;
  RETURN atlas.private_course_unit_read_operation_core_v1(v_course,p_unit_id);
 END IF;
 SELECT coalesce(max(revision_number),0) INTO v_latest
 FROM atlas.teaching_course_unit_revisions WHERE unit_id=p_unit_id;
 IF v_latest<>p_expected_revision THEN
  RAISE EXCEPTION 'stale Unit revision' USING ERRCODE='40001';
 END IF;
 INSERT INTO atlas.teaching_course_unit_revisions(
  unit_id,edit_request_id,based_on_revision,revision_number,body_text,
  recorded_by_person_entity_id,recorded_by_auth_user_id)
 VALUES(p_unit_id,p_request_id,v_latest,v_latest+1,p_text,v_person,p_actor_user_id);
 RETURN atlas.private_course_unit_read_operation_core_v1(v_course,p_unit_id);
END
$core$;
REVOKE ALL ON FUNCTION atlas.private_course_unit_save_operation_core_v1(uuid,uuid,uuid,uuid,uuid,integer,text) FROM PUBLIC,anon,authenticated,service_role;

CREATE OR REPLACE FUNCTION public.shared_teaching_course_outline_read_self_api_v1(p_course_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
DECLARE v_course uuid;v_units jsonb;
BEGIN
 v_course:=atlas.require_private_course_author_self_v1(p_course_id,false);
 RETURN atlas.private_course_outline_read_operation_core_v1(v_course,p_course_id);
END
$function$;

CREATE OR REPLACE FUNCTION public.shared_teaching_course_material_read_self_api_v1(p_course_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
DECLARE v_course uuid; v_revision atlas.teaching_course_manuscript_revisions%ROWTYPE;
BEGIN
 v_course:=atlas.require_private_course_author_self_v1(p_course_id,false);
 RETURN atlas.private_course_material_read_operation_core_v1(v_course,p_course_id);
END
$function$;

CREATE OR REPLACE FUNCTION public.shared_teaching_course_unit_read_self_api_v1(p_unit_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
DECLARE
 v_unit atlas.teaching_course_units%ROWTYPE;
 v_revision atlas.teaching_course_unit_revisions%ROWTYPE;
 v_course uuid;
BEGIN
 IF p_unit_id IS NULL THEN
  RAISE EXCEPTION 'authorized Unit required' USING ERRCODE='42501';
 END IF;
 SELECT * INTO v_unit FROM atlas.teaching_course_units WHERE unit_id=p_unit_id;
 IF v_unit.unit_id IS NULL THEN
  RAISE EXCEPTION 'authorized Unit required' USING ERRCODE='42501';
 END IF;
 v_course:=atlas.require_private_course_author_self_v1(v_unit.course_id,false);
 RETURN atlas.private_course_unit_read_operation_core_v1(v_course,p_unit_id);
END
$function$;

CREATE OR REPLACE FUNCTION public.shared_teaching_course_unit_create_self_api_v1(p_course_id uuid, p_request_id uuid, p_kind text, p_title text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
DECLARE
 v_course uuid;v_person uuid;v_title text:=btrim(coalesce(p_title,''));
 v_previous atlas.teaching_course_units%ROWTYPE;
 v_position integer;v_count integer;
BEGIN
 IF p_request_id IS NULL OR p_kind IS NULL
  OR p_kind NOT IN ('lesson','assignment')
  OR length(v_title) NOT BETWEEN 1 AND 150 THEN
  RAISE EXCEPTION 'invalid Unit create request' USING ERRCODE='22023';
 END IF;
 v_course:=atlas.require_private_course_author_self_v1(p_course_id,true);
 RETURN atlas.private_course_unit_create_operation_core_v1(v_course,auth.uid(),atlas.current_person_for_private_course_v1(),p_course_id,p_request_id,p_kind,p_title);
END
$function$;

CREATE OR REPLACE FUNCTION public.shared_teaching_course_material_save_self_api_v1(p_course_id uuid, p_request_id uuid, p_expected_revision integer, p_text text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
DECLARE
 v_course uuid;v_person uuid;v_previous atlas.teaching_course_manuscript_revisions%ROWTYPE;
 v_latest integer;
BEGIN
 IF p_request_id IS NULL OR p_expected_revision IS NULL
  OR p_expected_revision<0 OR p_expected_revision>=10000
  OR p_text IS NULL OR char_length(p_text)>40000 THEN
  RAISE EXCEPTION 'invalid manuscript request' USING ERRCODE='22023';
 END IF;
 v_course:=atlas.require_private_course_author_self_v1(p_course_id,true);
 RETURN atlas.private_course_material_save_operation_core_v1(v_course,auth.uid(),atlas.current_person_for_private_course_v1(),p_course_id,p_request_id,p_expected_revision,p_text);
END
$function$;

CREATE OR REPLACE FUNCTION public.shared_teaching_course_unit_save_self_api_v1(p_unit_id uuid, p_request_id uuid, p_expected_revision integer, p_text text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
DECLARE
 v_unit atlas.teaching_course_units%ROWTYPE;
 v_prev atlas.teaching_course_unit_revisions%ROWTYPE;
 v_person uuid;v_course uuid;v_latest integer;
BEGIN
 IF p_unit_id IS NULL OR p_request_id IS NULL
 OR p_expected_revision IS NULL OR p_expected_revision<0
 OR p_expected_revision>=10000 OR p_text IS NULL
 OR char_length(p_text)>20000 THEN
  RAISE EXCEPTION 'invalid Unit revision write' USING ERRCODE='22023';
 END IF;
 SELECT * INTO v_unit FROM atlas.teaching_course_units WHERE unit_id=p_unit_id;
 IF v_unit.unit_id IS NULL THEN
  RAISE EXCEPTION 'authorized Unit required' USING ERRCODE='42501';
 END IF;
 v_course:=atlas.require_private_course_author_self_v1(v_unit.course_id,true);
 RETURN atlas.private_course_unit_save_operation_core_v1(v_course,auth.uid(),atlas.current_person_for_private_course_v1(),p_unit_id,p_request_id,p_expected_revision,p_text);
END
$function$;

DO $postflight$
BEGIN
 IF EXISTS(SELECT 1 FROM private_course_native_preimage x LEFT JOIN pg_proc p ON p.oid=x.oid WHERE x.metadata IS DISTINCT FROM to_jsonb(p)-'prosrc') THEN
 RAISE EXCEPTION 'Native Course function metadata or ACL drift'; END IF;
END
$postflight$;

-- Held source; no changes to installed grants, legacy admission or native authority.
-- Extract the already implemented management operations once, for both old
-- and new carrier paths. The old SK101-only transport remains compatible while
-- the general owner-authorized path supersedes its product restriction.
CREATE TEMP TABLE management_original_metadata(oid oid PRIMARY KEY, metadata jsonb) ON COMMIT DROP;
DO $preflight$
DECLARE r record;f oid;
BEGIN
 FOR r IN SELECT * FROM (VALUES
 ('public.shared_delegated_course_management_read_service_v1(text,uuid,text,uuid,uuid,text)','a8e8a914fb0eb2a24f80539cfa88867f'),
 ('public.shared_delegated_course_management_write_service_v1(text,uuid,text,uuid,uuid,integer,jsonb)','dc1e0495480733be39a765846b28e32b')
 ) v(signature,expected) LOOP
 f:=to_regprocedure(r.signature);
 IF f IS NULL OR (SELECT md5(prosrc) FROM pg_proc WHERE oid=f) IS DISTINCT FROM r.expected
 THEN RAISE EXCEPTION 'Management source drift: %',r.signature; END IF;
 INSERT INTO management_original_metadata SELECT p.oid,to_jsonb(p)-'prosrc' FROM pg_proc p WHERE p.oid=f;
 END LOOP;
END
$preflight$;

CREATE FUNCTION atlas.private_course_management_read_core_v1(p_course uuid,p_operation text,p_unit uuid,p_revision uuid,p_reference text)
RETURNS jsonb LANGUAGE plpgsql SECURITY INVOKER SET search_path='pg_catalog'
AS $core$
DECLARE v_course uuid; v_title text; v_last jsonb; v_units jsonb; v_base jsonb; v_compare jsonb; v_reference uuid;
BEGIN
 v_course:=p_course;
 IF p_operation IN ('course_title_read','unit_title_read') THEN
  IF p_operation='course_title_read' THEN
   SELECT name INTO v_title FROM atlas.teaching_courses WHERE id=v_course;
  ELSE
   SELECT title INTO v_title FROM atlas.teaching_course_units WHERE course_id=v_course AND unit_id=p_unit;
   IF v_title IS NULL THEN RAISE EXCEPTION 'authorized Unit required' USING ERRCODE='42501'; END IF;
  END IF;
  SELECT jsonb_build_object('revisionNumber',revision_number,'revisionId',revision_id,
    'requestId',request_id,'title',title) INTO v_last
  FROM atlas.teaching_object_title_revisions
  WHERE course_id=v_course AND object_kind=CASE WHEN p_operation='course_title_read' THEN 'course' ELSE 'unit' END
    AND object_id=CASE WHEN p_operation='course_title_read' THEN v_course ELSE p_unit END
  ORDER BY revision_number DESC LIMIT 1;
  RETURN jsonb_build_object('contractVersion','atlas_course_management_title_read_v1',
   'courseId',v_course,'unitId',p_unit,'title',v_title,
   'revisionNumber',coalesce((v_last->>'revisionNumber')::int,0),
   'revision',v_last);
 END IF;
 IF p_operation='unit_outline_read' THEN
  SELECT coalesce(jsonb_agg(jsonb_build_object('unitId',unit_id,'kind',kind,
   'title',title,'position',display_position,'createdAt',created_at)
   ORDER BY display_position,unit_id),'[]'::jsonb) INTO v_units
  FROM atlas.teaching_course_units WHERE course_id=v_course;
  SELECT jsonb_build_object('revisionId',revision_id,'revisionNumber',revision_number,'requestId',edit_request_id,'ordering',ordering) INTO v_last
   FROM atlas.teaching_course_unit_order_revisions WHERE course_id=v_course ORDER BY revision_number DESC LIMIT 1;
  RETURN jsonb_build_object('contractVersion','atlas_course_management_outline_v1','courseId',v_course,'revisionId',v_last->'revisionId','revisionNumber',coalesce((v_last->>'revisionNumber')::int,0),'requestId',v_last->'requestId','units',v_units);
 END IF;
 IF p_operation='course_material_read' THEN
  SELECT jsonb_build_object('revisionId',revision_id,'revisionNumber',revision_number,
    'text',body_text,'savedAt',recorded_at) INTO v_last
  FROM atlas.teaching_course_manuscript_revisions WHERE course_id=v_course
  ORDER BY revision_number DESC LIMIT 1;
  RETURN jsonb_build_object('contractVersion','atlas_course_management_material_read_v1',
   'courseId',v_course,'material',v_last);
 END IF;
 IF p_operation='composition_read' THEN
  SELECT jsonb_build_object('contractVersion','shared_teaching_course_composition_v1','courseId',v_course,
    'revisionNumber',coalesce(max(revision_number),0),'members',coalesce((array_agg(members ORDER BY revision_number DESC))[1],'[]'::jsonb))
    INTO v_last FROM atlas.teaching_course_composition_revisions WHERE course_id=v_course;
  RETURN v_last;
 END IF;
 IF p_operation='pending_proposals_read' THEN
  SELECT coalesce(jsonb_agg(jsonb_build_object('invocationId',id,'createdAt',created_at,
    'state',invocation_state,'proposal',input) ORDER BY created_at),'[]'::jsonb) INTO v_units
  FROM atlas.agent_command_invocations
  WHERE command_key='teaching.course.authoring.apply_proposal'
    AND target=jsonb_build_object('kind','teaching_course','id',v_course::text)
    AND invocation_state IN ('needs_confirmation','authorized');
  RETURN jsonb_build_object('contractVersion','atlas_course_management_pending_proposals_v1',
   'courseId',v_course,'proposals',v_units);
 END IF;
 IF p_operation='revision_history_read' THEN
  IF p_unit IS NULL THEN
   SELECT coalesce(jsonb_agg(jsonb_build_object('revisionId',revision_id,'revisionNumber',revision_number,'basedOnRevision',based_on_revision,'text',body_text,'recordedAt',recorded_at) ORDER BY revision_number),'[]'::jsonb) INTO v_units FROM atlas.teaching_course_manuscript_revisions WHERE course_id=v_course;
  ELSE
   IF NOT EXISTS (SELECT 1 FROM atlas.teaching_course_units WHERE unit_id=p_unit AND course_id=v_course) THEN RAISE EXCEPTION 'authorized Unit required' USING ERRCODE='42501'; END IF;
   SELECT coalesce(jsonb_agg(jsonb_build_object('revisionId',revision_id,'revisionNumber',revision_number,'basedOnRevision',based_on_revision,'text',body_text,'recordedAt',recorded_at) ORDER BY revision_number),'[]'::jsonb) INTO v_units FROM atlas.teaching_course_unit_revisions WHERE unit_id=p_unit;
  END IF;
  RETURN jsonb_build_object('contractVersion','atlas_course_management_revision_read_v1','courseId',v_course,'operation',p_operation,'unitId',p_unit,'revisionId',p_revision,'revisions',v_units);
 END IF;
 IF p_operation='revision_compare' THEN
  IF p_revision IS NULL OR p_reference IS NULL OR p_reference !~ '^[0-9a-fA-F-]{36}$' THEN RAISE EXCEPTION 'two historical revisions required' USING ERRCODE='22023'; END IF;
  v_reference:=p_reference::uuid;
  IF p_unit IS NULL THEN
   SELECT jsonb_build_object('revisionId',revision_id,'revisionNumber',revision_number,'basedOnRevision',based_on_revision,'text',body_text,'recordedAt',recorded_at) INTO v_base FROM atlas.teaching_course_manuscript_revisions WHERE course_id=v_course AND revision_id=p_revision;
   SELECT jsonb_build_object('revisionId',revision_id,'revisionNumber',revision_number,'basedOnRevision',based_on_revision,'text',body_text,'recordedAt',recorded_at) INTO v_compare FROM atlas.teaching_course_manuscript_revisions WHERE course_id=v_course AND revision_id=v_reference;
  ELSE
   IF NOT EXISTS (SELECT 1 FROM atlas.teaching_course_units WHERE unit_id=p_unit AND course_id=v_course) THEN RAISE EXCEPTION 'authorized Unit required' USING ERRCODE='42501'; END IF;
   SELECT jsonb_build_object('revisionId',revision_id,'revisionNumber',revision_number,'basedOnRevision',based_on_revision,'text',body_text,'recordedAt',recorded_at) INTO v_base FROM atlas.teaching_course_unit_revisions WHERE unit_id=p_unit AND revision_id=p_revision;
   SELECT jsonb_build_object('revisionId',revision_id,'revisionNumber',revision_number,'basedOnRevision',based_on_revision,'text',body_text,'recordedAt',recorded_at) INTO v_compare FROM atlas.teaching_course_unit_revisions WHERE unit_id=p_unit AND revision_id=v_reference;
  END IF;
  IF v_base IS NULL OR v_compare IS NULL THEN RAISE EXCEPTION 'historical revision not found' USING ERRCODE='42501'; END IF;
  RETURN jsonb_build_object('contractVersion','atlas_course_management_revision_compare_v1','courseId',v_course,'unitId',p_unit,'baseRevision',v_base,'compareRevision',v_compare,'same',(v_base->>'text')=(v_compare->>'text'));
 END IF;
 RAISE EXCEPTION 'management read operation not admitted' USING ERRCODE='22023';
END $core$;
REVOKE ALL ON FUNCTION atlas.private_course_management_read_core_v1(uuid,text,uuid,uuid,text) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION atlas.private_course_management_write_core_v1(p_course uuid,p_actor_user_id uuid,p_actor_person_id uuid,p_operation text,p_unit uuid,p_request uuid,p_expected_revision integer,p_payload jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY INVOKER SET search_path='pg_catalog'
AS $core$
DECLARE v_course uuid; v_auth uuid; v_person uuid; v_user uuid; v_title text; v_old text;
 v_latest integer; v_rev atlas.teaching_object_title_revisions%ROWTYPE; v_prior_manuscript atlas.teaching_course_manuscript_revisions%ROWTYPE;
 v_text text; v_members jsonb; v_expected_title text; v_prior_unit atlas.teaching_course_unit_revisions%ROWTYPE; v_current integer; v_unit atlas.teaching_course_units%ROWTYPE;
 v_temporary_base bigint; v_ordered_units uuid[];
 v_prior_order atlas.teaching_course_unit_order_revisions%ROWTYPE; v_ordering jsonb; v_position integer;
 v_source_unit_revision atlas.teaching_course_unit_revisions%ROWTYPE; v_source_revision uuid;
 v_prior_composition atlas.teaching_course_composition_revisions%ROWTYPE;
 v_current_text text; v_base_text text; v_replacement text; v_start integer; v_end integer;
BEGIN
 v_course:=p_course;
 IF p_request IS NULL OR p_operation NOT IN
  ('course_title_save','unit_title_save','course_material_save','unit_move',
   'composition_save','unit_subsection_save','revision_recover')
 THEN RAISE EXCEPTION 'fixed management write required' USING ERRCODE='22023'; END IF;
 IF p_expected_revision IS NULL OR p_expected_revision<0 OR p_expected_revision>=100000
 THEN RAISE EXCEPTION 'expected revision required' USING ERRCODE='22023'; END IF;
 v_person:=p_actor_person_id;v_user:=p_actor_user_id;
 IF v_person IS NULL OR v_user IS NULL THEN RAISE EXCEPTION 'verified author required' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM atlas.teaching_courses WHERE id=v_course FOR UPDATE;
 IF p_operation IN ('unit_title_save','unit_move','unit_subsection_save','revision_recover') THEN
  SELECT * INTO v_unit FROM atlas.teaching_course_units WHERE course_id=v_course AND unit_id=p_unit FOR UPDATE;
  IF v_unit.unit_id IS NULL THEN RAISE EXCEPTION 'authorized Unit required' USING ERRCODE='42501'; END IF;
 END IF;
 IF p_operation IN ('course_title_save','unit_title_save') THEN
  v_title:=p_payload->>'title'; v_expected_title:=p_payload->>'expectedTitle';
  IF v_title IS NULL OR v_title<>btrim(v_title) OR char_length(v_title) NOT BETWEEN 1 AND 150
  THEN RAISE EXCEPTION 'invalid title request' USING ERRCODE='22023'; END IF;
  IF p_operation='course_title_save' THEN
   SELECT name INTO v_old FROM atlas.teaching_courses WHERE id=v_course FOR UPDATE;
  ELSE
   SELECT title INTO v_old FROM atlas.teaching_course_units WHERE course_id=v_course AND unit_id=p_unit FOR UPDATE;
   IF v_old IS NULL THEN RAISE EXCEPTION 'authorized Unit required' USING ERRCODE='42501'; END IF;
  END IF;
  SELECT * INTO v_rev FROM atlas.teaching_object_title_revisions WHERE course_id=v_course AND request_id=p_request;
  IF v_rev.revision_id IS NOT NULL THEN
   IF v_rev.title IS DISTINCT FROM v_title OR v_rev.previous_title IS DISTINCT FROM v_expected_title
    OR v_rev.revision_number IS DISTINCT FROM p_expected_revision+1
    OR v_rev.object_id IS DISTINCT FROM (CASE WHEN p_operation='course_title_save' THEN v_course ELSE p_unit END)
   THEN RAISE EXCEPTION 'replayed title request differs' USING ERRCODE='23505'; END IF;
   RETURN jsonb_build_object('contractVersion','atlas_course_management_write_receipt_v1','operation',p_operation,'courseId',v_course,'unitId',p_unit,'requestId',p_request,'revisionId',v_rev.revision_id,'revisionNumber',v_rev.revision_number,'title',v_rev.title);
  END IF;
  SELECT coalesce(max(revision_number),0) INTO v_latest FROM atlas.teaching_object_title_revisions
   WHERE course_id=v_course AND object_kind=CASE WHEN p_operation='course_title_save' THEN 'course' ELSE 'unit' END
   AND object_id=CASE WHEN p_operation='course_title_save' THEN v_course ELSE p_unit END;
  IF v_latest<>p_expected_revision THEN RAISE EXCEPTION 'stale title revision' USING ERRCODE='40001'; END IF;
  IF v_old=v_title THEN RAISE EXCEPTION 'title must change' USING ERRCODE='22023'; END IF;
  IF v_expected_title IS NULL OR v_old IS DISTINCT FROM v_expected_title THEN RAISE EXCEPTION 'stale title revision' USING ERRCODE='40001'; END IF;
  IF v_rev.revision_id IS NOT NULL THEN
   IF v_rev.title IS DISTINCT FROM v_title OR v_rev.previous_title IS DISTINCT FROM v_old OR v_rev.object_id IS DISTINCT FROM (CASE WHEN p_operation='course_title_save' THEN v_course ELSE p_unit END)
   THEN RAISE EXCEPTION 'replayed title request differs' USING ERRCODE='23505'; END IF;
   RETURN jsonb_build_object('contractVersion','atlas_course_management_write_receipt_v1','operation',p_operation,'courseId',v_course,'unitId',p_unit,'requestId',p_request,'revisionId',v_rev.revision_id,'revisionNumber',v_rev.revision_number,'title',v_rev.title);
  END IF;
  INSERT INTO atlas.teaching_object_title_revisions(course_id,object_kind,object_id,unit_id,request_id,
   revision_number,previous_title,title,recorded_by_person_entity_id,recorded_by_auth_user_id)
  VALUES(v_course,CASE WHEN p_operation='course_title_save' THEN 'course' ELSE 'unit' END,
   CASE WHEN p_operation='course_title_save' THEN v_course ELSE p_unit END,
   CASE WHEN p_operation='course_title_save' THEN NULL ELSE p_unit END,p_request,p_expected_revision+1,
   v_old,v_title,v_person,v_user) RETURNING * INTO v_rev;
  IF p_operation='course_title_save' THEN UPDATE atlas.teaching_courses SET name=v_title WHERE id=v_course;
  ELSE UPDATE atlas.teaching_course_units SET title=v_title WHERE course_id=v_course AND unit_id=p_unit;
  END IF;
  RETURN jsonb_build_object('contractVersion','atlas_course_management_write_receipt_v1',
   'operation',p_operation,'courseId',v_course,'unitId',p_unit,'requestId',p_request,
   'revisionId',v_rev.revision_id,'revisionNumber',v_rev.revision_number,'title',v_title);
 END IF;
 IF p_operation='unit_subsection_save' THEN
  IF p_payload ? 'text' OR NOT (p_payload ?& ARRAY['baseText','selectionStart','selectionEnd','replacement'])
  THEN RAISE EXCEPTION 'selection witness required' USING ERRCODE='22023'; END IF;
  v_base_text:=p_payload->>'baseText'; v_replacement:=p_payload->>'replacement';
  v_start:=(p_payload->>'selectionStart')::integer; v_end:=(p_payload->>'selectionEnd')::integer;
  IF v_base_text IS NULL OR v_replacement IS NULL OR char_length(v_base_text)>20000 OR char_length(v_replacement)>20000
  THEN RAISE EXCEPTION 'invalid Unit subsection request' USING ERRCODE='22023'; END IF;
  IF v_start<0 OR v_end<v_start OR v_end>char_length(v_base_text)
  THEN RAISE EXCEPTION 'invalid Unit subsection selection' USING ERRCODE='22023'; END IF;
  v_text:=left(v_base_text,v_start)||v_replacement||substr(v_base_text,v_end+1);
  IF char_length(v_text)>20000 THEN RAISE EXCEPTION 'invalid Unit revision' USING ERRCODE='22023'; END IF;
  SELECT * INTO v_prior_unit FROM atlas.teaching_course_unit_revisions WHERE unit_id=p_unit AND edit_request_id=p_request;
  IF v_prior_unit.revision_id IS NOT NULL THEN
   IF v_prior_unit.body_text IS DISTINCT FROM v_text OR v_prior_unit.based_on_revision IS DISTINCT FROM p_expected_revision
      OR v_prior_unit.recorded_by_person_entity_id IS DISTINCT FROM v_person OR v_prior_unit.recorded_by_auth_user_id IS DISTINCT FROM v_user
      OR v_prior_unit.recovered_from_revision_id IS NOT NULL
   THEN RAISE EXCEPTION 'replayed Unit request differs' USING ERRCODE='23505'; END IF;
   RETURN jsonb_build_object('contractVersion','atlas_course_management_write_receipt_v1','operation',p_operation,'courseId',v_course,'unitId',p_unit,'requestId',p_request,'revisionId',v_prior_unit.revision_id,'revisionNumber',v_prior_unit.revision_number,'textLength',char_length(v_prior_unit.body_text));
  END IF;
  SELECT coalesce(max(revision_number),0) INTO v_latest FROM atlas.teaching_course_unit_revisions WHERE unit_id=p_unit;
  SELECT body_text INTO v_current_text FROM atlas.teaching_course_unit_revisions WHERE unit_id=p_unit ORDER BY revision_number DESC LIMIT 1;
  v_current_text:=coalesce(v_current_text,'');
  IF v_latest<>p_expected_revision THEN RAISE EXCEPTION 'stale Unit revision' USING ERRCODE='40001'; END IF;
  IF v_base_text IS DISTINCT FROM v_current_text
  THEN RAISE EXCEPTION 'stale Unit subsection source' USING ERRCODE='40001'; END IF;
  INSERT INTO atlas.teaching_course_unit_revisions(unit_id,edit_request_id,based_on_revision,revision_number,body_text,recorded_by_person_entity_id,recorded_by_auth_user_id)
   VALUES(p_unit,p_request,v_latest,v_latest+1,v_text,v_person,v_user) RETURNING * INTO v_prior_unit;
  RETURN jsonb_build_object('contractVersion','atlas_course_management_write_receipt_v1','operation',p_operation,'courseId',v_course,'unitId',p_unit,'requestId',p_request,'revisionId',v_prior_unit.revision_id,'revisionNumber',v_prior_unit.revision_number,'textLength',char_length(v_text));
 END IF; IF p_operation='revision_recover' THEN
  IF p_payload ? 'text' OR NOT (p_payload ? 'revisionId')
  THEN RAISE EXCEPTION 'historical source revision required' USING ERRCODE='22023'; END IF;
  v_source_revision:=(p_payload->>'revisionId')::uuid;
  SELECT r.* INTO v_source_unit_revision FROM atlas.teaching_course_unit_revisions r
   JOIN atlas.teaching_course_units u ON u.unit_id=r.unit_id AND u.course_id=v_course
   WHERE r.unit_id=p_unit AND r.revision_id=v_source_revision;
  IF v_source_unit_revision.revision_id IS NULL THEN RAISE EXCEPTION 'historical source revision not found' USING ERRCODE='42501'; END IF;
  v_text:=v_source_unit_revision.body_text;
  SELECT * INTO v_prior_unit FROM atlas.teaching_course_unit_revisions WHERE unit_id=p_unit AND edit_request_id=p_request;
  IF v_prior_unit.revision_id IS NOT NULL THEN
   IF v_prior_unit.body_text IS DISTINCT FROM v_text OR v_prior_unit.based_on_revision IS DISTINCT FROM p_expected_revision
      OR v_prior_unit.recorded_by_person_entity_id IS DISTINCT FROM v_person OR v_prior_unit.recorded_by_auth_user_id IS DISTINCT FROM v_user
      OR v_prior_unit.recovered_from_revision_id IS DISTINCT FROM v_source_revision
   THEN RAISE EXCEPTION 'replayed recovery request differs' USING ERRCODE='23505'; END IF;
   RETURN jsonb_build_object('contractVersion','atlas_course_management_write_receipt_v1','operation',p_operation,'courseId',v_course,'unitId',p_unit,'requestId',p_request,'revisionId',v_prior_unit.revision_id,'revisionNumber',v_prior_unit.revision_number,'sourceRevisionId',v_source_revision,'textLength',char_length(v_prior_unit.body_text));
  END IF;
  SELECT coalesce(max(revision_number),0) INTO v_latest FROM atlas.teaching_course_unit_revisions WHERE unit_id=p_unit;
  IF v_latest<>p_expected_revision THEN RAISE EXCEPTION 'stale Unit revision' USING ERRCODE='40001'; END IF;
  INSERT INTO atlas.teaching_course_unit_revisions(unit_id,edit_request_id,based_on_revision,revision_number,body_text,recovered_from_revision_id,recorded_by_person_entity_id,recorded_by_auth_user_id)
   VALUES(p_unit,p_request,v_latest,v_latest+1,v_text,v_source_revision,v_person,v_user) RETURNING * INTO v_prior_unit;
  RETURN jsonb_build_object('contractVersion','atlas_course_management_write_receipt_v1','operation',p_operation,'courseId',v_course,'unitId',p_unit,'requestId',p_request,'revisionId',v_prior_unit.revision_id,'revisionNumber',v_prior_unit.revision_number,'sourceRevisionId',v_source_revision,'textLength',char_length(v_text));
 END IF; IF p_operation='course_material_save' THEN
  v_text:=p_payload->>'text';
  IF v_text IS NULL OR char_length(v_text)>40000 THEN RAISE EXCEPTION 'invalid manuscript request' USING ERRCODE='22023'; END IF;
  SELECT * INTO v_prior_manuscript FROM atlas.teaching_course_manuscript_revisions WHERE course_id=v_course AND edit_request_id=p_request;
  IF v_prior_manuscript.revision_id IS NOT NULL THEN
   IF v_prior_manuscript.body_text IS DISTINCT FROM v_text
      OR v_prior_manuscript.based_on_revision IS DISTINCT FROM p_expected_revision
      OR v_prior_manuscript.recorded_by_person_entity_id IS DISTINCT FROM v_person
      OR v_prior_manuscript.recorded_by_auth_user_id IS DISTINCT FROM v_user
   THEN RAISE EXCEPTION 'replayed manuscript request differs' USING ERRCODE='23505'; END IF;
   RETURN jsonb_build_object('contractVersion','atlas_course_management_write_receipt_v1','operation',p_operation,'courseId',v_course,'requestId',p_request,'revisionNumber',v_prior_manuscript.revision_number,'textLength',char_length(v_prior_manuscript.body_text));
  END IF;
  SELECT coalesce(max(revision_number),0) INTO v_latest FROM atlas.teaching_course_manuscript_revisions WHERE course_id=v_course;
  IF v_latest<>p_expected_revision THEN RAISE EXCEPTION 'stale manuscript revision' USING ERRCODE='40001'; END IF;
  INSERT INTO atlas.teaching_course_manuscript_revisions(course_id,edit_request_id,based_on_revision,revision_number,body_text,recorded_by_person_entity_id,recorded_by_auth_user_id)
   VALUES(v_course,p_request,v_latest,v_latest+1,v_text,v_person,v_user);
  RETURN jsonb_build_object('contractVersion','atlas_course_management_write_receipt_v1','operation',p_operation,
   'courseId',v_course,'requestId',p_request,'revisionNumber',v_latest+1,'textLength',char_length(v_text));
 END IF;
 IF p_operation='composition_save' THEN
  v_members:=p_payload->'members';
  SELECT * INTO v_prior_composition FROM atlas.teaching_course_composition_revisions WHERE course_id=v_course AND edit_request_id=p_request;
  IF v_prior_composition.revision_id IS NOT NULL THEN
   IF v_prior_composition.members IS DISTINCT FROM v_members OR v_prior_composition.based_on_revision IS DISTINCT FROM p_expected_revision
      OR v_prior_composition.recorded_by_person_entity_id IS DISTINCT FROM v_person OR v_prior_composition.recorded_by_auth_user_id IS DISTINCT FROM v_user
   THEN RAISE EXCEPTION 'replayed composition request differs' USING ERRCODE='23505'; END IF;
   RETURN jsonb_build_object('contractVersion','shared_teaching_course_composition_v1','operation',p_operation,'courseId',v_course,'requestId',p_request,'revisionNumber',v_prior_composition.revision_number,'members',v_prior_composition.members);
  END IF;
  PERFORM atlas.validate_course_composition_v1(v_course,v_members);
  SELECT coalesce(max(revision_number),0) INTO v_current FROM atlas.teaching_course_composition_revisions WHERE course_id=v_course;
  IF v_current<>p_expected_revision THEN RAISE EXCEPTION 'stale composition revision' USING ERRCODE='40001'; END IF;
  IF atlas.sk101_composition_removes_members_v1(v_course,v_current,v_members)
   AND NOT EXISTS (SELECT 1 FROM atlas.sk101_composition_removal_confirmations c
    WHERE c.course_id=v_course AND c.request_id=p_request AND c.base_revision=v_current
    AND c.members=v_members AND c.owner_user_id=v_user)
  THEN RAISE EXCEPTION 'signed confirmation required for exact composition removal' USING ERRCODE='42501'; END IF;
  INSERT INTO atlas.teaching_course_composition_revisions(course_id,edit_request_id,based_on_revision,revision_number,members,recorded_by_person_entity_id,recorded_by_auth_user_id)
   VALUES(v_course,p_request,v_current,v_current+1,v_members,v_person,v_user) RETURNING * INTO v_prior_composition;
  RETURN jsonb_build_object('contractVersion','shared_teaching_course_composition_v1','operation',p_operation,'courseId',v_course,'requestId',p_request,'revisionNumber',v_prior_composition.revision_number,'members',v_members);
 END IF;
 IF p_operation='unit_move' THEN
  v_position:=(p_payload->>'position')::integer;
  SELECT * INTO v_prior_order FROM atlas.teaching_course_unit_order_revisions WHERE course_id=v_course AND edit_request_id=p_request;
  IF v_prior_order.revision_id IS NOT NULL THEN
   IF v_prior_order.moved_unit_id IS DISTINCT FROM p_unit OR v_prior_order.position IS DISTINCT FROM v_position
      OR v_prior_order.based_on_revision IS DISTINCT FROM p_expected_revision
      OR v_prior_order.recorded_by_person_entity_id IS DISTINCT FROM v_person OR v_prior_order.recorded_by_auth_user_id IS DISTINCT FROM v_user
   THEN RAISE EXCEPTION 'replayed ordering request differs' USING ERRCODE='23505'; END IF;
   RETURN jsonb_build_object('contractVersion','atlas_course_management_order_receipt_v1','operation',p_operation,'courseId',v_course,'unitId',p_unit,'requestId',p_request,'revisionId',v_prior_order.revision_id,'revisionNumber',v_prior_order.revision_number,'position',v_prior_order.position,'ordering',v_prior_order.ordering);
  END IF;
  IF v_position IS NULL OR v_position<1 THEN RAISE EXCEPTION 'valid Unit position required' USING ERRCODE='22023'; END IF;
  SELECT coalesce(max(revision_number),0) INTO v_current FROM atlas.teaching_course_unit_order_revisions WHERE course_id=v_course;
  IF v_current<>p_expected_revision THEN RAISE EXCEPTION 'stale ordering revision' USING ERRCODE='40001'; END IF;
  IF v_position>(SELECT count(*) FROM atlas.teaching_course_units WHERE course_id=v_course) THEN RAISE EXCEPTION 'valid Unit position required' USING ERRCODE='22023'; END IF;
  SELECT old_rank INTO v_latest FROM (
   SELECT unit_id,row_number() OVER (ORDER BY display_position,unit_id)::integer AS old_rank
   FROM atlas.teaching_course_units WHERE course_id=v_course
  ) ranked WHERE unit_id=p_unit;
  WITH ranked AS (
   SELECT unit_id,row_number() OVER (ORDER BY display_position,unit_id)::integer AS old_rank
   FROM atlas.teaching_course_units WHERE course_id=v_course
  ), desired AS (
   SELECT unit_id,CASE
    WHEN unit_id=p_unit THEN v_position
    WHEN old_rank<v_latest AND old_rank>=v_position THEN old_rank+1
    WHEN old_rank>v_latest AND old_rank<=v_position THEN old_rank-1
    ELSE old_rank END AS new_position
   FROM ranked
  )
  SELECT array_agg(d.unit_id ORDER BY d.new_position) INTO v_ordered_units FROM desired d;
  -- Move every Unit above both position ranges before assigning final ranks.
  -- The Course row lock serializes both passes with other Course mutations.
  SELECT greatest(max(display_position),cardinality(v_ordered_units))
  INTO v_temporary_base FROM atlas.teaching_course_units WHERE course_id=v_course;
  IF v_temporary_base+cardinality(v_ordered_units)>2147483647
  THEN RAISE EXCEPTION 'Unit ordering position range exhausted' USING ERRCODE='22003'; END IF;
  UPDATE atlas.teaching_course_units u SET display_position=(v_temporary_base+d.rank)::integer
  FROM unnest(v_ordered_units) WITH ORDINALITY AS d(unit_id,rank)
  WHERE u.course_id=v_course AND u.unit_id=d.unit_id;
  UPDATE atlas.teaching_course_units u SET display_position=d.rank::integer
  FROM unnest(v_ordered_units) WITH ORDINALITY AS d(unit_id,rank)
  WHERE u.course_id=v_course AND u.unit_id=d.unit_id;
  SELECT coalesce(jsonb_agg(jsonb_build_object('unitId',unit_id,'position',display_position) ORDER BY display_position,unit_id),'[]'::jsonb) INTO v_ordering FROM atlas.teaching_course_units WHERE course_id=v_course;
  INSERT INTO atlas.teaching_course_unit_order_revisions(course_id,edit_request_id,based_on_revision,revision_number,moved_unit_id,position,ordering,recorded_by_person_entity_id,recorded_by_auth_user_id)
   VALUES(v_course,p_request,v_current,v_current+1,p_unit,v_position,v_ordering,v_person,v_user) RETURNING * INTO v_prior_order;
  RETURN jsonb_build_object('contractVersion','atlas_course_management_order_receipt_v1','operation',p_operation,'courseId',v_course,'unitId',p_unit,'requestId',p_request,'revisionId',v_prior_order.revision_id,'revisionNumber',v_prior_order.revision_number,'position',v_position,'ordering',v_ordering);
 END IF;
 RAISE EXCEPTION 'management write operation not admitted' USING ERRCODE='22023';
END $core$;
REVOKE ALL ON FUNCTION atlas.private_course_management_write_core_v1(uuid,uuid,uuid,text,uuid,uuid,integer,jsonb) FROM PUBLIC,anon,authenticated,service_role;

CREATE OR REPLACE FUNCTION public.shared_delegated_course_management_read_service_v1(p_token_hash text, p_course uuid, p_operation text, p_unit uuid DEFAULT NULL::uuid, p_revision uuid DEFAULT NULL::uuid, p_reference text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
DECLARE v_course uuid;
BEGIN
 v_course:=atlas.require_private_course_management_v1(p_token_hash,p_course,
  'teaching.course.management.read',false);
 RETURN atlas.private_course_management_read_core_v1(v_course,p_operation,p_unit,p_revision,p_reference);
END $function$;

CREATE OR REPLACE FUNCTION public.shared_delegated_course_management_write_service_v1(p_token_hash text, p_course uuid, p_operation text, p_unit uuid, p_request uuid, p_expected_revision integer, p_payload jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
DECLARE v_course uuid;v_auth uuid;v_person uuid;v_user uuid;
BEGIN
 v_course:=atlas.require_private_course_management_v1(p_token_hash,p_course,
   'teaching.course.management.write',true);
 SELECT c.authorization_id,pr.user_id,b.person_entity_id INTO v_auth,v_user,v_person
 FROM atlas.delegated_agent_credentials c
 JOIN atlas.delegated_agent_authorizations a ON a.id=c.authorization_id
 JOIN atlas.principals pr ON pr.id=a.principal_id
 JOIN reality.auth_person_bindings b ON b.auth_user_id=pr.user_id AND b.binding_state='active' AND b.retired_at IS NULL
 WHERE c.token_hash=lower(p_token_hash) AND c.authorization_id IS NOT NULL LIMIT 1;
 IF v_person IS NULL THEN RAISE EXCEPTION 'canonical Person required' USING ERRCODE='42501'; END IF;
 RETURN atlas.private_course_management_write_core_v1(v_course,v_user,v_person,p_operation,p_unit,p_request,p_expected_revision,p_payload);
END $function$;

DO $postflight$
BEGIN
 IF EXISTS(SELECT 1 FROM management_original_metadata x LEFT JOIN pg_proc p ON p.oid=x.oid WHERE x.metadata IS DISTINCT FROM to_jsonb(p)-'prosrc')
 THEN RAISE EXCEPTION 'Legacy management metadata or ACL changed'; END IF;
END
$postflight$;

-- One standing domain authorization for the complete ordinary authoring lifecycle.
-- The authorized Person's current native Course authority is evaluated per call.
-- No per-Course grants, new bearer, arbitrary RPC dispatch, or live enrollment.
CREATE TEMP TABLE authoring_extension_metadata(oid oid PRIMARY KEY,metadata jsonb) ON COMMIT DROP;
DO $preflight$
DECLARE r record; f oid;
BEGIN
 FOR r IN SELECT * FROM (VALUES
 ('atlas.operational_extension_commands_v1(text)','067ce1fa1f8e59478e242c1dbea46e1b'),
 ('atlas.operational_extension_current_v1(uuid,uuid,text)','46a7e9c055595aa8a0960578ad4d934a'),
 ('atlas.operational_extension_peer_v1(uuid)','77b034a8399f7585bad2aeeb563d1897')
 ) v(signature,expected) LOOP
 f:=to_regprocedure(r.signature);
 IF f IS NULL OR (SELECT md5(prosrc) FROM pg_proc WHERE oid=f) IS DISTINCT FROM r.expected
 THEN RAISE EXCEPTION 'Authoring extension source drift: %',r.signature; END IF;
 INSERT INTO authoring_extension_metadata SELECT p.oid,to_jsonb(p)-'prosrc' FROM pg_proc p WHERE p.oid=f;
 END LOOP;
 IF (SELECT md5(prosrc) FROM pg_proc WHERE oid=to_regprocedure('atlas.operational_extension_actor_service_v1(text,text,text)')) IS DISTINCT FROM '1a87104a65264f36f59ad528efc2be32'
 OR (SELECT md5(prosrc) FROM pg_proc WHERE oid=to_regprocedure('public.shared_atlas_operational_extensions_status_self_v2()')) IS DISTINCT FROM 'e68ef45d3626e92288a625093d625cfb'
 THEN RAISE EXCEPTION 'Authoring admission or status source drift'; END IF;
END
$preflight$;

CREATE OR REPLACE FUNCTION atlas.operational_extension_commands_v1(p_group text)
 RETURNS text[]
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'pg_catalog'
AS $function$
 SELECT CASE p_group
 WHEN 'household_members' THEN ARRAY['personal.household.members.read','personal.household.member.upsert']
 WHEN 'private_courses' THEN ARRAY['teaching.private.course.catalog','teaching.private.course.create']
 WHEN 'personal_assignments' THEN ARRAY['personal.assignment.people.read','personal.assignment.create','personal.assignment.read','personal.assignment.change','personal.assignment.sent.read']
 WHEN 'private_course_authoring' THEN ARRAY['teaching.private.course.authoring.read','teaching.private.course.authoring.write']
 ELSE NULL::text[] END;
$function$;

CREATE OR REPLACE FUNCTION atlas.operational_extension_current_v1(p_extension uuid, p_anchor uuid, p_group text)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO 'pg_catalog'
AS $function$
 SELECT EXISTS(SELECT 1 FROM atlas.delegated_agent_authorizations e
 JOIN atlas.delegated_agent_authorizations a ON a.id=p_anchor AND a.carrier_id=e.carrier_id AND a.principal_id=e.principal_id
 AND a.created_by_user_id=e.created_by_user_id
 WHERE e.id=p_extension AND atlas.operational_connection_anchor_current_v1(a.id)
 AND atlas.operational_extension_shape_v1(e,a.id,p_group)
 AND e.authorization_state='active' AND e.begins_at<=now()
 AND NOT EXISTS(SELECT 1 FROM atlas.delegated_agent_authorizations x
 WHERE x.id<>e.id AND x.carrier_id=e.carrier_id AND x.principal_id=e.principal_id
 AND x.authorization_state='active' AND (x.ends_at IS NULL OR x.ends_at>now())
 AND x.allowed_command_keys&&atlas.operational_extension_commands_v1(p_group))
 AND NOT EXISTS(SELECT 1 FROM unnest(atlas.operational_extension_commands_v1(p_group)) k(command)
 LEFT JOIN atlas.agent_command_definitions d ON d.command_key=k.command AND d.command_version=1
 WHERE d.command_key IS NULL OR d.status IS DISTINCT FROM 'active' OR d.scope_kind IS DISTINCT FROM 'personal'
 OR d.execution_class IS DISTINCT FROM CASE WHEN k.command IN ('personal.household.members.read','teaching.private.course.catalog','personal.assignment.people.read','personal.assignment.read','personal.assignment.sent.read','teaching.private.course.authoring.read') THEN 'read' ELSE 'commit' END
 OR d.confirmation_requirement IS DISTINCT FROM 'none' OR d.target_contract->>'kind' IS DISTINCT FROM 'principal'
 OR (atlas.evaluate_delegated_agent_command_target_authority_v1(e.id,k.command,1,jsonb_build_object('kind','principal','id',e.principal_id::text))->>'allowed') IS DISTINCT FROM 'true'
 OR (atlas.evaluate_delegated_agent_command_target_authority_v1(e.id,k.command,1,jsonb_build_object('kind','principal','id',e.principal_id::text))->>'confirmationRequired') IS DISTINCT FROM 'false'));
$function$;

CREATE OR REPLACE FUNCTION atlas.operational_extension_peer_v1(p_authorization uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO 'pg_catalog'
AS $function$
 SELECT EXISTS(
 SELECT 1 FROM atlas.delegated_agent_authorizations e
 JOIN atlas.delegated_agent_authorizations a ON a.id::text=e.scope->>'operationalAnchorId'
  AND a.carrier_id=e.carrier_id AND a.principal_id=e.principal_id
  AND a.created_by_user_id=e.created_by_user_id
 JOIN atlas.principals p ON p.id=e.principal_id AND p.user_id=e.created_by_user_id
 JOIN atlas.delegated_agent_carriers c ON c.id=e.carrier_id
 WHERE e.id=p_authorization AND atlas.operational_connection_anchor_shape_v1(a)
 AND c.stable_key='chatgpt_atlas_private' AND c.provider_key='openai' AND c.carrier_kind='ai_agent'
 AND c.metadata->>'ownerPrincipalId'=p.id::text
 AND c.metadata->>'pluginId'='plugin_asdk_app_sites_4c5c75d7fb808191a0f80e42ba2ce6e1'
 AND (atlas.operational_extension_shape_v1(e,a.id,'household_members')
 OR atlas.operational_extension_shape_v1(e,a.id,'private_courses')
 OR atlas.operational_extension_shape_v1(e,a.id,'personal_assignments')
 OR atlas.operational_extension_shape_v1(e,a.id,'private_course_authoring')));
$function$;

INSERT INTO atlas.agent_command_definitions(command_key,command_version,label,scope_kind,execution_class,confirmation_requirement,operation_class_key,capability_key,capability_version,handler_key,status,input_contract,target_contract,metadata)
VALUES
('teaching.private.course.authoring.read',1,'Read all my authorized private Courses','personal','read','none',NULL,NULL,NULL,'teaching.private.course.authoring.read.v1','active',
 '{"contractVersion":"atlas_delegated_command_transport_v1","action":"read","additionalProperties":false}',
 '{"kind":"principal","required":[]}', '{"serviceFunction":"shared_atlas_private_course_authoring_read_service_v1","authority":"standing_private_course_authoring_v1"}'),
('teaching.private.course.authoring.write',1,'Develop all my authorized private Course drafts','personal','commit','none',NULL,NULL,NULL,'teaching.private.course.authoring.write.v1','active',
 '{"contractVersion":"atlas_delegated_command_transport_v1","action":"write","additionalProperties":false}',
 '{"kind":"principal","required":[]}', '{"serviceFunction":"shared_atlas_private_course_authoring_write_service_v1","authority":"standing_private_course_authoring_v1"}');

-- Signed enrollment and revocation use the existing fixed-group native
-- endpoints. This versioned status preserves the deployed v2 reader.
CREATE FUNCTION public.shared_atlas_operational_extensions_status_self_v3()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
DECLARE u uuid:=atlas.require_private_carrier_signed_user_v1();
 p atlas.principals%ROWTYPE;c atlas.delegated_agent_carriers%ROWTYPE;
 aid uuid;anchors uuid[];ids uuid[];e atlas.delegated_agent_authorizations%ROWTYPE;
 group_key text;groups jsonb:='[]'::jsonb;state text;eid uuid;
BEGIN
 SELECT * INTO STRICT p FROM atlas.principals WHERE user_id=u AND status='active';
 SELECT * INTO STRICT c FROM atlas.delegated_agent_carriers WHERE stable_key='chatgpt_atlas_private'
 AND provider_key='openai' AND carrier_kind='ai_agent' AND status='active'
 AND metadata->>'ownerPrincipalId'=p.id::text
 AND metadata->>'pluginId'='plugin_asdk_app_sites_4c5c75d7fb808191a0f80e42ba2ce6e1';
 SELECT array_agg(a.id) INTO anchors FROM atlas.delegated_agent_authorizations a
 WHERE a.principal_id=p.id AND a.carrier_id=c.id AND atlas.operational_connection_anchor_current_v1(a.id);
 IF cardinality(anchors)=1 THEN aid:=anchors[1]; END IF;
 FOREACH group_key IN ARRAY ARRAY['household_members','private_courses','personal_assignments','private_course_authoring'] LOOP
  eid:=NULL;
  SELECT array_agg(x.id) INTO ids FROM atlas.delegated_agent_authorizations x
  WHERE x.principal_id=p.id AND x.carrier_id=c.id AND x.authorization_state='active'
   AND (x.ends_at IS NULL OR x.ends_at>now()) AND x.allowed_command_keys&&atlas.operational_extension_commands_v1(group_key);
  IF coalesce(cardinality(ids),0)=0 THEN state:='not_authorized';
  ELSIF cardinality(ids)<>1 THEN state:='unavailable';
  ELSE
   SELECT * INTO e FROM atlas.delegated_agent_authorizations x WHERE x.id=ids[1];
   IF atlas.operational_extension_peer_v1(e.id) AND e.created_by_user_id=u THEN
    eid:=e.id;
    state:=CASE WHEN aid IS NOT NULL AND atlas.operational_extension_current_v1(e.id,aid,group_key) THEN 'authorized' ELSE 'unavailable' END;
   ELSE state:='unavailable'; END IF;
  END IF;
  groups:=groups||jsonb_build_array(jsonb_build_object('group',group_key,'state',state,'authorizationId',eid));
 END LOOP;
 RETURN jsonb_build_object('contractVersion','atlas_operational_extensions_status_v3','anchorId',aid,'groups',groups);
EXCEPTION WHEN no_data_found OR too_many_rows THEN
 RAISE EXCEPTION 'Unique active owner connection required' USING ERRCODE='42501';
END
$function$;
REVOKE ALL ON FUNCTION public.shared_atlas_operational_extensions_status_self_v3() FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.shared_atlas_operational_extensions_status_self_v3() TO authenticated;

CREATE FUNCTION atlas.require_delegated_private_course_v1(p_course uuid,p_person uuid,p_write boolean)
RETURNS uuid LANGUAGE plpgsql SECURITY INVOKER SET search_path='pg_catalog'
AS $body$
DECLARE c uuid;
BEGIN
 IF p_course IS NULL OR p_person IS NULL OR p_write IS NULL THEN
 RAISE EXCEPTION 'Authorized Course required' USING ERRCODE='42501'; END IF;
 IF p_write THEN
  IF NOT titus.authoring_grant_current_active_v1(p_person) THEN
   RAISE EXCEPTION 'Current Titus authoring access required' USING ERRCODE='42501'; END IF;
  SELECT id INTO c FROM atlas.teaching_courses WHERE id=p_course AND ledger_id IS NULL
   AND created_by_person_entity_id=p_person AND status='active' FOR UPDATE;
 ELSE
  SELECT id INTO c FROM atlas.teaching_courses WHERE id=p_course AND ledger_id IS NULL AND created_by_person_entity_id=p_person;
 END IF;
 IF c IS NULL THEN RAISE EXCEPTION 'Authorized Course required' USING ERRCODE='42501'; END IF;
 RETURN c;
END
$body$;
REVOKE ALL ON FUNCTION atlas.require_delegated_private_course_v1(uuid,uuid,boolean) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION public.shared_atlas_private_course_authoring_read_service_v1(p_token_hash text,p_operation text,p_course uuid,p_unit uuid,p_revision uuid,p_reference text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='pg_catalog'
AS $body$
DECLARE actor record;c uuid;
BEGIN
 SELECT * INTO STRICT actor FROM atlas.operational_extension_actor_service_v1(p_token_hash,'private_course_authoring','teaching.private.course.authoring.read');
 IF p_operation='catalog' THEN
  IF p_course IS NOT NULL OR p_unit IS NOT NULL OR p_revision IS NOT NULL OR p_reference IS NOT NULL THEN
   RAISE EXCEPTION 'Unexpected catalog fields' USING ERRCODE='22023'; END IF;
  RETURN atlas.private_course_catalog_operation_core_v1(actor.person_id);
 END IF;
 IF p_operation IS NULL OR p_operation NOT IN ('course_title_read','unit_title_read','unit_outline_read','course_material_read','unit_material_read','composition_read','pending_proposals_read','revision_history_read','revision_compare')
 OR (p_operation IN ('unit_title_read','unit_material_read') AND p_unit IS NULL)
 OR (p_operation IN ('course_title_read','unit_outline_read','course_material_read','composition_read','pending_proposals_read') AND p_unit IS NOT NULL)
 OR (p_operation='revision_compare' AND (p_revision IS NULL OR p_reference IS NULL))
 OR (p_operation<>'revision_compare' AND (p_revision IS NOT NULL OR p_reference IS NOT NULL))
 THEN RAISE EXCEPTION 'Exact Course read required' USING ERRCODE='22023'; END IF;
 c:=atlas.require_delegated_private_course_v1(p_course,actor.person_id,false);
 IF p_unit IS NOT NULL AND NOT EXISTS(SELECT 1 FROM atlas.teaching_course_units WHERE unit_id=p_unit AND course_id=c)
 THEN RAISE EXCEPTION 'Authorized Unit required' USING ERRCODE='42501'; END IF;
 IF p_operation='unit_material_read' THEN
  RETURN atlas.private_course_unit_read_operation_core_v1(c,p_unit);
 END IF;
 RETURN atlas.private_course_management_read_core_v1(c,p_operation,p_unit,p_revision,p_reference);
END
$body$;
REVOKE ALL ON FUNCTION public.shared_atlas_private_course_authoring_read_service_v1(text,text,uuid,uuid,uuid,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.shared_atlas_private_course_authoring_read_service_v1(text,text,uuid,uuid,uuid,text) TO service_role;

-- All ordinary writes, through fixed native operations. Request identity and
-- exact payload fingerprint travel with the existing invocation history.
CREATE FUNCTION public.shared_atlas_private_course_authoring_write_service_v1(p_token_hash text,p_operation text,p_course uuid,p_unit uuid,p_request uuid,p_expected_revision integer,p_payload jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='pg_catalog'
AS $body$
DECLARE actor record;c uuid;u uuid;required_keys text[];receipt jsonb;result jsonb;
 exact_input jsonb;target jsonb;decision jsonb;aid uuid;cred uuid;carrier uuid;inv uuid;
 previous atlas.agent_command_invocations%ROWTYPE;unit_row atlas.teaching_course_units%ROWTYPE;
 revision_row atlas.teaching_course_unit_revisions%ROWTYPE;
BEGIN
 SELECT * INTO STRICT actor FROM atlas.operational_extension_actor_service_v1(p_token_hash,'private_course_authoring','teaching.private.course.authoring.write');
 IF NOT titus.authoring_grant_current_active_v1(actor.person_id) THEN
  RAISE EXCEPTION 'Current Titus authoring access required' USING ERRCODE='42501'; END IF;
 IF p_request IS NULL OR p_operation IS NULL OR jsonb_typeof(p_payload) IS DISTINCT FROM 'object' THEN
  RAISE EXCEPTION 'Exact authoring request required' USING ERRCODE='22023'; END IF;
 required_keys:=CASE p_operation
  WHEN 'course_create' THEN ARRAY['title']
  WHEN 'unit_create' THEN ARRAY['kind','title']
  WHEN 'course_title_save' THEN ARRAY['title','expectedTitle']
  WHEN 'unit_title_save' THEN ARRAY['title','expectedTitle']
  WHEN 'course_material_save' THEN ARRAY['text']
  WHEN 'unit_material_save' THEN ARRAY['text']
  WHEN 'unit_move' THEN ARRAY['position']
  WHEN 'composition_save' THEN ARRAY['members']
  WHEN 'unit_subsection_save' THEN ARRAY['baseText','selectionStart','selectionEnd','replacement']
  WHEN 'revision_recover' THEN ARRAY['revisionId']
  ELSE NULL::text[] END;
 IF required_keys IS NULL OR NOT(p_payload ?& required_keys) OR p_payload-required_keys<>'{}'::jsonb
 THEN RAISE EXCEPTION 'Unknown operation or unexpected payload fields' USING ERRCODE='22023'; END IF;
 IF p_operation IN ('course_create','unit_create') THEN
  IF p_expected_revision IS NOT NULL OR p_unit IS NOT NULL OR (p_operation='course_create' AND p_course IS NOT NULL)
  THEN RAISE EXCEPTION 'Invalid create target' USING ERRCODE='22023'; END IF;
 ELSE
  IF p_expected_revision IS NULL OR p_expected_revision NOT BETWEEN 0 AND 9999
  OR ((p_operation IN ('unit_title_save','unit_material_save','unit_move','unit_subsection_save','revision_recover')) IS DISTINCT FROM (p_unit IS NOT NULL))
  THEN RAISE EXCEPTION 'Exact target and expected revision required' USING ERRCODE='22023'; END IF;
 END IF;
 IF p_operation<>'course_create' THEN
  c:=atlas.require_delegated_private_course_v1(p_course,actor.person_id,true);
 END IF;
 IF p_unit IS NOT NULL AND NOT EXISTS(SELECT 1 FROM atlas.teaching_course_units WHERE unit_id=p_unit AND course_id=c)
 THEN RAISE EXCEPTION 'Authorized Unit required' USING ERRCODE='42501'; END IF;
 IF p_payload ? 'title' AND (jsonb_typeof(p_payload->'title') IS DISTINCT FROM 'string'
  OR p_payload->>'title'<>btrim(p_payload->>'title') OR char_length(p_payload->>'title') NOT BETWEEN 1 AND 150 OR p_payload->>'title' ~ '[[:cntrl:]]')
 THEN RAISE EXCEPTION 'Invalid title' USING ERRCODE='22023'; END IF;
 IF p_operation IN ('course_title_save','unit_title_save') AND jsonb_typeof(p_payload->'expectedTitle') IS DISTINCT FROM 'string'
 THEN RAISE EXCEPTION 'Exact previous title required' USING ERRCODE='22023'; END IF;
 IF p_payload ? 'text' AND jsonb_typeof(p_payload->'text') IS DISTINCT FROM 'string' THEN
  RAISE EXCEPTION 'Text required' USING ERRCODE='22023'; END IF;
 IF p_operation='unit_create' AND (jsonb_typeof(p_payload->'kind') IS DISTINCT FROM 'string' OR p_payload->>'kind' NOT IN ('lesson','assignment')) THEN
  RAISE EXCEPTION 'Invalid Unit kind' USING ERRCODE='22023'; END IF;
 IF p_operation='composition_save' AND jsonb_typeof(p_payload->'members') IS DISTINCT FROM 'array' THEN
  RAISE EXCEPTION 'Composition array required' USING ERRCODE='22023'; END IF;
 IF p_operation='unit_move' AND (jsonb_typeof(p_payload->'position') IS DISTINCT FROM 'number' OR p_payload->>'position' !~ '^[1-9][0-9]{0,9}$')
 THEN RAISE EXCEPTION 'Integer position required' USING ERRCODE='22023'; END IF;
 IF p_operation='unit_subsection_save' AND (jsonb_typeof(p_payload->'baseText') IS DISTINCT FROM 'string'
  OR jsonb_typeof(p_payload->'replacement') IS DISTINCT FROM 'string'
  OR jsonb_typeof(p_payload->'selectionStart') IS DISTINCT FROM 'number' OR p_payload->>'selectionStart' !~ '^[0-9]{1,5}$'
  OR jsonb_typeof(p_payload->'selectionEnd') IS DISTINCT FROM 'number' OR p_payload->>'selectionEnd' !~ '^[0-9]{1,5}$')
 THEN RAISE EXCEPTION 'Exact subsection witness required' USING ERRCODE='22023'; END IF;
 IF p_operation='revision_recover' AND jsonb_typeof(p_payload->'revisionId') IS DISTINCT FROM 'string' THEN
  RAISE EXCEPTION 'Historical revision required' USING ERRCODE='22023'; END IF;

 -- Existing extension admission already holds anchor, credential and grant
 -- locks. Preserve the exact separately signed extension and actual bearer.
 SELECT e.carrier_id,(e.scope->>'operationalAnchorId')::uuid INTO STRICT carrier,aid
 FROM atlas.delegated_agent_authorizations e WHERE e.id=actor.extension_id;
 SELECT id INTO STRICT cred FROM atlas.delegated_agent_credentials WHERE token_hash=p_token_hash AND authorization_id=aid;
 target:=jsonb_build_object('kind','principal','id',actor.principal_id::text);
 exact_input:=jsonb_build_object('operation',p_operation,'courseId',p_course,'unitId',p_unit,'expectedRevision',p_expected_revision,
  'payloadSha256',encode(sha256(convert_to(p_payload::text,'UTF8')),'hex'));
 SELECT * INTO previous FROM atlas.agent_command_invocations
 WHERE authorization_id=actor.extension_id AND idempotency_key=p_request::text FOR UPDATE;
 IF FOUND THEN
  IF previous.command_key IS DISTINCT FROM 'teaching.private.course.authoring.write' OR previous.command_version<>1
   OR previous.target IS DISTINCT FROM target OR previous.input IS DISTINCT FROM exact_input
   OR previous.invocation_state IS DISTINCT FROM 'succeeded' THEN
   RAISE EXCEPTION 'Authoring request changed or unavailable' USING ERRCODE='23505'; END IF;
  IF p_operation='course_create' THEN
   PERFORM atlas.require_delegated_private_course_v1((previous.result->>'courseId')::uuid,actor.person_id,false);
  END IF;
  RETURN previous.result;
 END IF;
 decision:=atlas.evaluate_delegated_agent_command_target_authority_v1(actor.extension_id,'teaching.private.course.authoring.write',1,target);
 IF decision->>'allowed' IS DISTINCT FROM 'true' OR decision->>'confirmationRequired' IS DISTINCT FROM 'false' THEN
  RAISE EXCEPTION 'Authoring authority unavailable' USING ERRCODE='42501'; END IF;
 INSERT INTO atlas.agent_command_invocations(authorization_id,credential_id,carrier_id,principal_id,command_key,command_version,idempotency_key,target,input,authority_snapshot,invocation_state,confirmation_required,authorized_at,execution_started_at)
 VALUES(actor.extension_id,cred,carrier,actor.principal_id,'teaching.private.course.authoring.write',1,p_request::text,target,exact_input,
  decision||jsonb_build_object('operationalAnchorId',aid,'personId',actor.person_id),'executing',false,now(),now()) RETURNING id INTO inv;
 INSERT INTO atlas.agent_command_invocation_events(invocation_id,event_kind,to_state,actor_kind,evidence)
 VALUES(inv,'command_requested','authorized','agent',decision),(inv,'execution_started','executing','service',jsonb_build_object('operation',p_operation));

 IF p_operation='course_create' THEN
  receipt:=atlas.private_course_create_operation_core_v1(actor.user_id,actor.person_id,p_request,p_payload->>'title');
  c:=(receipt->>'courseId')::uuid;
  PERFORM atlas.require_delegated_private_course_v1(c,actor.person_id,false);
 ELSIF p_operation='unit_create' THEN
  PERFORM atlas.private_course_unit_create_operation_core_v1(c,actor.user_id,actor.person_id,c,p_request,p_payload->>'kind',p_payload->>'title');
  SELECT * INTO STRICT unit_row FROM atlas.teaching_course_units WHERE course_id=c AND create_request_id=p_request;
  u:=unit_row.unit_id;
  receipt:=jsonb_build_object('contractVersion','atlas_private_course_unit_create_v1','unitId',u,'kind',unit_row.kind,'title',unit_row.title,'position',unit_row.display_position);
 ELSIF p_operation='unit_material_save' THEN
  PERFORM atlas.private_course_unit_save_operation_core_v1(c,actor.user_id,actor.person_id,p_unit,p_request,p_expected_revision,p_payload->>'text');
  SELECT * INTO STRICT revision_row FROM atlas.teaching_course_unit_revisions WHERE unit_id=p_unit AND edit_request_id=p_request;
  u:=p_unit;
  receipt:=jsonb_build_object('contractVersion','atlas_private_course_unit_save_v1','unitId',u,'revisionId',revision_row.revision_id,
   'revisionNumber',revision_row.revision_number,'textLength',char_length(revision_row.body_text));
 ELSE
  u:=p_unit;
  receipt:=atlas.private_course_management_write_core_v1(c,actor.user_id,actor.person_id,p_operation,p_unit,p_request,p_expected_revision,p_payload);
 END IF;
 IF c IS NULL OR receipt IS NULL OR jsonb_typeof(receipt)<>'object' THEN
  RAISE EXCEPTION 'Source receipt unavailable' USING ERRCODE='PT409'; END IF;
 result:=jsonb_build_object('contractVersion','atlas_private_course_authoring_write_v1','operation',p_operation,'courseId',c,'unitId',u,'requestId',p_request,'receipt',receipt);
 PERFORM atlas.complete_delegated_agent_command_service_v1(inv,true,result,NULL);
 RETURN result;
END
$body$;
REVOKE ALL ON FUNCTION public.shared_atlas_private_course_authoring_write_service_v1(text,text,uuid,uuid,uuid,integer,jsonb) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.shared_atlas_private_course_authoring_write_service_v1(text,text,uuid,uuid,uuid,integer,jsonb) TO service_role;

-- Same exact signed composition-removal mechanism for any native private
-- Course, not only SK101. No original Unit or released edition is deleted.
CREATE FUNCTION public.shared_teaching_confirm_composition_removal_self_v1(p_course uuid,p_request uuid,p_base_revision integer,p_members jsonb)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path='pg_catalog'
AS $body$
DECLARE signed_user uuid:=atlas.require_private_carrier_signed_user_v1();current_revision integer;
BEGIN
 IF p_request IS NULL OR p_base_revision IS NULL OR p_base_revision<=0 THEN
  RAISE EXCEPTION 'Exact composition request required' USING ERRCODE='22023'; END IF;
 PERFORM atlas.require_private_course_author_self_v1(p_course,true);
 SELECT coalesce(max(revision_number),0) INTO current_revision FROM atlas.teaching_course_composition_revisions WHERE course_id=p_course;
 IF current_revision<>p_base_revision THEN RAISE EXCEPTION 'Stale composition revision' USING ERRCODE='40001'; END IF;
 PERFORM atlas.validate_course_composition_v1(p_course,p_members);
 IF NOT atlas.sk101_composition_removes_members_v1(p_course,current_revision,p_members) THEN
  RAISE EXCEPTION 'Composition removal required' USING ERRCODE='22023'; END IF;
 INSERT INTO atlas.sk101_composition_removal_confirmations(course_id,request_id,base_revision,members,owner_user_id)
 VALUES(p_course,p_request,p_base_revision,p_members,signed_user) ON CONFLICT DO NOTHING;
 IF NOT EXISTS(SELECT 1 FROM atlas.sk101_composition_removal_confirmations c WHERE c.course_id=p_course AND c.request_id=p_request
  AND c.base_revision=p_base_revision AND c.members=p_members AND c.owner_user_id=signed_user)
 THEN RAISE EXCEPTION 'Replayed confirmation differs' USING ERRCODE='23505'; END IF;
END
$body$;
REVOKE ALL ON FUNCTION public.shared_teaching_confirm_composition_removal_self_v1(uuid,uuid,integer,jsonb) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.shared_teaching_confirm_composition_removal_self_v1(uuid,uuid,integer,jsonb) TO authenticated;

DO $postflight$
BEGIN
 IF EXISTS(SELECT 1 FROM authoring_extension_metadata x LEFT JOIN pg_proc p ON p.oid=x.oid WHERE x.metadata IS DISTINCT FROM to_jsonb(p)-'prosrc')
 THEN RAISE EXCEPTION 'Existing extension metadata or ACL drift'; END IF;
END
$postflight$;
COMMIT;
