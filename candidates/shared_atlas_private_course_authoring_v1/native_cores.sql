-- Held source only. No production DDL or authorization changes.
-- Native signed wrapper remains the human authority membrane. All shared
-- cores accept an already authorized Course and, for writes, verified actor
-- coordinates supplied by a private admission boundary, never by an API caller.
BEGIN;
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
COMMIT;
