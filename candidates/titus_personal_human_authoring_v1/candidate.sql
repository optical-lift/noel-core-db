BEGIN;
-- Depends on common personal account and Place foundation. Do not replace
-- pilot authority with account existence for any delegated or recovery path.
CREATE FUNCTION titus.human_authoring_access_current_v1(p_person uuid)
RETURNS boolean LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog
AS $human$
 SELECT EXISTS(SELECT 1 FROM reality.entities e WHERE e.id=p_person
 AND e.entity_kind='person' AND e.identity_state='canonical')
 AND (EXISTS(SELECT 1 FROM titus.personal_accounts_v1 a WHERE a.person_id=p_person)
 OR titus.authoring_grant_current_active_v1(p_person));
$human$;
REVOKE ALL ON FUNCTION titus.human_authoring_access_current_v1(uuid) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION titus.require_human_authoring_access_v1()
RETURNS uuid LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $human$
DECLARE actor uuid;
BEGIN
 actor:=atlas.current_person_for_private_course_v1();
 IF NOT titus.human_authoring_access_current_v1(actor) THEN
 RAISE EXCEPTION 'establish your personal Titus account first' USING ERRCODE='42501'; END IF;
 RETURN actor;
END $human$;
REVOKE ALL ON FUNCTION titus.require_human_authoring_access_v1() FROM PUBLIC,anon,authenticated,service_role;

-- Preserve old grant check at each agent enrollment boundary BEFORE changing
-- the common signed-owner guard. Rewrite only the exact current call sites,
-- fail transactionally on any changed or duplicate anchor.
DO $enrollment$
DECLARE name text; target regprocedure; old_definition text; needle text; replacement text;
BEGIN
 FOREACH name IN ARRAY ARRAY[
 'public.shared_private_atlas_carrier_enroll_self_api_v1(uuid,timestamp with time zone)',
 'public.shared_private_atlas_carrier_enroll_working_self_api_v1(uuid,timestamp with time zone)',
 'public.shared_private_atlas_carrier_enroll_standing_self_api_v1(uuid)',
 'public.shared_private_atlas_carrier_enroll_management_self_api_v1(uuid,text,timestamp with time zone)']
 LOOP
  target:=to_regprocedure(name);
  IF target IS NULL THEN RAISE EXCEPTION 'existing enrollment boundary missing: %',name; END IF;
  old_definition:=pg_get_functiondef(target);
  needle:=CASE WHEN name LIKE '%management%' THEN 'PERFORM atlas.require_private_course_author_self_v1(p_course,true);'
    ELSE 'PERFORM atlas.require_private_course_author_self_v1(p_course_id,true);' END;
  IF (length(old_definition)-length(replace(old_definition,needle,'')))/length(needle)<>1
  THEN RAISE EXCEPTION 'enrollment boundary changed: %',name; END IF;
  replacement:='PERFORM titus.require_authoring_access_v1();'||chr(10)||' '||needle;
  EXECUTE replace(old_definition,needle,replacement);
 END LOOP;
END $enrollment$;

-- Only two installed callers of this revoked shared core: the signed native
-- wrapper and the credential-verified delegated service wrapper. The core
-- still checks the exact Auth/Person binding and owns all creation semantics.
CREATE OR REPLACE FUNCTION atlas.private_course_create_operation_core_v1(p_actor_user_id uuid, p_actor_person_id uuid, p_request_id uuid, p_title text) RETURNS jsonb
LANGUAGE plpgsql SECURITY INVOKER SET search_path='pg_catalog'
AS $core$
DECLARE
 v_person uuid;v_auth uuid;v_title text;v_found atlas.teaching_courses%ROWTYPE;v_id uuid;
BEGIN
 v_person:=p_actor_person_id;
 v_auth:=p_actor_user_id;
 IF v_auth IS NULL OR v_person IS NULL THEN
  RAISE EXCEPTION 'exact actor binding required' USING ERRCODE='42501';
 END IF;
 IF (SELECT count(*) FROM reality.auth_person_bindings b WHERE b.auth_user_id=v_auth AND b.binding_state='active' AND b.retired_at IS NULL)<>1 OR NOT EXISTS(SELECT 1 FROM reality.auth_person_bindings b JOIN reality.entities e ON e.id=b.person_entity_id AND e.entity_kind='person' AND e.identity_state='canonical' WHERE b.auth_user_id=v_auth AND b.person_entity_id=v_person AND b.binding_state='active' AND b.retired_at IS NULL) THEN
  RAISE EXCEPTION 'unique current canonical Person required' USING ERRCODE='42501';
 END IF;
 IF p_request_id IS NULL THEN
  RAISE EXCEPTION 'idempotent request ID required' USING ERRCODE='22023';
 END IF;
 v_title:=btrim(coalesce(p_title,''));
 IF length(v_title) NOT BETWEEN 1 AND 150 THEN
  RAISE EXCEPTION 'valid Course title required' USING ERRCODE='22023';
 END IF;
 -- Serialize source acts by this canonical Person without a Course/Ledger
 -- lock; source permission is not derived from the private Titus workspace.
 PERFORM 1 FROM reality.entities e WHERE e.id=v_person FOR UPDATE;
 IF NOT FOUND THEN
  RAISE EXCEPTION 'current Person unavailable' USING ERRCODE='42501';
 END IF;
 SELECT * INTO v_found FROM atlas.teaching_courses
 WHERE created_by_person_entity_id=v_person AND create_request_id=p_request_id FOR UPDATE;
 IF v_found.id IS NOT NULL THEN
  IF coalesce((SELECT r.previous_title FROM atlas.teaching_object_title_revisions r
    WHERE r.course_id=v_found.id AND r.object_kind='course'
      AND r.object_id=v_found.id AND r.revision_number=1),v_found.name)
    IS DISTINCT FROM v_title THEN
   RAISE EXCEPTION 'Course retry changed founding title' USING ERRCODE='23505';
  END IF;
  RETURN jsonb_build_object('contractVersion','shared_course_create_self_v1',
   'courseId',v_found.id,'alreadyExists',true);
 END IF;
 v_id:=gen_random_uuid();
 INSERT INTO atlas.teaching_courses(
  id,course_key,name,status,created_by_person_entity_id,
  created_by_auth_user_id,create_request_id)
 VALUES (v_id,v_id::text,v_title,'active',v_person,v_auth,p_request_id);
 RETURN jsonb_build_object('contractVersion','shared_course_create_self_v1',
  'courseId',v_id,'alreadyExists',false);
END
$core$;
REVOKE ALL ON FUNCTION atlas.private_course_create_operation_core_v1(uuid,uuid,uuid,text) FROM PUBLIC,anon,authenticated,service_role;

CREATE OR REPLACE FUNCTION public.shared_atlas_private_course_create_service_v1(p_token_hash text,p_request_id uuid,p_title text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='pg_catalog'
AS $body$
DECLARE actor record;
BEGIN
 SELECT * INTO STRICT actor FROM atlas.operational_extension_actor_service_v1(p_token_hash,'private_courses','teaching.private.course.create');
 IF NOT titus.authoring_grant_current_active_v1(actor.person_id) THEN
  RAISE EXCEPTION 'current Titus authoring access required' USING ERRCODE='42501';
 END IF;
 RETURN atlas.private_course_create_operation_core_v1(actor.user_id,actor.person_id,p_request_id,p_title);
END
$body$;

CREATE OR REPLACE FUNCTION public.shared_teaching_course_create_self_api_v1(p_request_id uuid,p_title text)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $create$
BEGIN
 RETURN atlas.private_course_create_operation_core_v1(auth.uid(),titus.require_human_authoring_access_v1(),p_request_id,p_title);
END $create$;

CREATE OR REPLACE FUNCTION atlas.require_private_course_author_self_v1(p_course_id uuid,p_write boolean)
RETURNS uuid LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $course$
DECLARE v_person uuid; v_course uuid;
BEGIN
 v_person:=atlas.current_person_for_private_course_v1();
 IF p_course_id IS NULL THEN RAISE EXCEPTION 'authorized Course required' USING ERRCODE='42501'; END IF;
 IF p_write THEN
  PERFORM titus.require_human_authoring_access_v1();
  SELECT c.id INTO v_course FROM atlas.teaching_courses c
   WHERE c.id=p_course_id AND c.created_by_person_entity_id=v_person AND c.status='active' FOR UPDATE;
 ELSE
  SELECT c.id INTO v_course FROM atlas.teaching_courses c WHERE c.id=p_course_id AND c.created_by_person_entity_id=v_person;
 END IF;
 IF v_course IS NULL THEN RAISE EXCEPTION 'authorized Course required' USING ERRCODE='42501'; END IF;
 RETURN v_course;
END $course$;

-- Existing website transport now describes ordinary human authoring access.
-- Existing pilot grants keep continuity for original owners who have not
-- yet explicitly established their personal account.
CREATE OR REPLACE FUNCTION public.titus_authoring_access_self_api_v1()
RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $access$
DECLARE actor uuid;
BEGIN
 actor:=atlas.current_person_for_private_course_v1();
 RETURN jsonb_build_object('contractVersion','titus_authoring_access_v1',
 'canUseTitus',titus.human_authoring_access_current_v1(actor));
END $access$;
COMMIT;
