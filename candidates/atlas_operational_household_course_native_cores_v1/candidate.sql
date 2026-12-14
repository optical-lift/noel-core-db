-- HELD SOURCE ONLY: no production installation or new delegation authority.
BEGIN;
DO $preflight$
DECLARE r record;
BEGIN
 FOR r IN SELECT * FROM (VALUES
 ('atlas.principal_current_household_id_v1()','026d9d6e71c660cc09ffb4cc150a5e4c'),
 ('atlas.personal_household_members_self_api_v1()','d5ba209d87f504e6e97590fef77d1026'),
 ('atlas.personal_household_upsert_member_self_api_v1(jsonb)','e69116e8d17e4eddba8cfc20a22f833f'),
 ('public.shared_teaching_course_catalog_self_api_v1()','6ac3844a4494dad39f52b3c924e8a5c0'),
 ('public.shared_teaching_course_create_self_api_v1(uuid,text)','09decc245c68026b93b148829980849e'),
 ('atlas.current_person_for_private_course_v1()','2193c178e3628c5fad3f8c617b23a8a5'),
 ('titus.require_authoring_access_v1()','4d785a4cfeafe5c8109ad68c29eb9fd1'),
 ('titus.authoring_grant_current_active_v1(uuid)','19ce9db5fa234c3d249209049428932e')
 ) AS v(signature,expected) LOOP
  IF (SELECT md5(prosrc) FROM pg_proc WHERE oid=to_regprocedure(r.signature)) IS DISTINCT FROM r.expected THEN
   RAISE EXCEPTION 'Native operation source drift: %',r.signature;
  END IF;
 END LOOP;
END;
$preflight$;
CREATE TEMP TABLE operation_core_original_metadata ON COMMIT DROP AS
 SELECT oid,to_jsonb(p)-'prosrc' AS metadata FROM pg_proc p WHERE oid IN (to_regprocedure('atlas.principal_current_household_id_v1()'),to_regprocedure('atlas.personal_household_members_self_api_v1()'),to_regprocedure('atlas.personal_household_upsert_member_self_api_v1(jsonb)'),to_regprocedure('public.shared_teaching_course_catalog_self_api_v1()'),to_regprocedure('public.shared_teaching_course_create_self_api_v1(uuid,text)'));
CREATE FUNCTION atlas.current_household_for_actor_operation_core_v1(p_actor_user_id uuid) RETURNS uuid
LANGUAGE sql STABLE SECURITY INVOKER SET search_path='pg_catalog'
AS $core$
  select h.id
  from atlas.households h
  join atlas.principals p on p.id = h.principal_id
  where p.user_id = p_actor_user_id
    and p.status = 'active'
    and h.status = 'active'
  order by
    case when p.active_household_id = h.id then 0 else 1 end,
    h.created_at,
    h.id
  limit 1;
$core$;
REVOKE ALL ON FUNCTION atlas.current_household_for_actor_operation_core_v1(uuid) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION atlas.personal_household_members_operation_core_v1(p_actor_user_id uuid) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path='pg_catalog'
AS $core$
declare
  v_user_id uuid;
  v_household_id uuid;
  v_household atlas.households%rowtype;
  v_members jsonb := '[]'::jsonb;
begin
  v_user_id := p_actor_user_id;
  if v_user_id is null then
    raise exception 'Sign in required.' using errcode='42501';
  end if;

  v_household_id := atlas.current_household_for_actor_operation_core_v1(p_actor_user_id);
  if v_household_id is null then
    return jsonb_build_object('ok',true,'hasPrincipal',false,'household',null,'members','[]'::jsonb);
  end if;

  select * into v_household from atlas.households where id=v_household_id;

  select coalesce(jsonb_agg(jsonb_build_object(
    'id',m.id,
    'displayName',m.display_name,
    'relationship',m.relationship,
    'self',coalesce((m.user_id=v_user_id or m.household_role='principal'),false),
    'active',m.active
  ) order by case when (m.user_id=v_user_id or m.household_role='principal') then 0 else 1 end,m.created_at,m.id),'[]'::jsonb)
    into v_members
    from atlas.household_members m
    where m.household_id=v_household_id and m.active=true;

  return jsonb_build_object(
    'ok',true,
    'hasPrincipal',true,
    'household',jsonb_build_object('id',v_household.id,'name',v_household.name,'timezone',v_household.timezone),
    'members',v_members
  );
end;
$core$;
REVOKE ALL ON FUNCTION atlas.personal_household_members_operation_core_v1(uuid) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION atlas.personal_household_upsert_member_operation_core_v1(p_actor_user_id uuid, p_input jsonb, p_expected_household uuid DEFAULT NULL) RETURNS jsonb
LANGUAGE plpgsql SECURITY INVOKER SET search_path='pg_catalog'
AS $core$
declare
  v_user_id uuid;
  v_household_id uuid;
  v_member_id uuid;
  v_request_key text;
  v_name text;
  v_relationship text;
  v_active boolean := true;
  v_member atlas.household_members%rowtype;
begin
  v_user_id := p_actor_user_id;
  if v_user_id is null then
    raise exception 'Sign in required.' using errcode='42501';
  end if;

  v_household_id := atlas.current_household_for_actor_operation_core_v1(p_actor_user_id);
  if v_household_id is null then
    raise exception 'Active Principal household required.' using errcode='42501';
  end if;

  if p_expected_household is not null and v_household_id is distinct from p_expected_household then
    raise exception 'Household selection changed' using errcode='40001';
  end if;

  v_name := nullif(trim(p_input->>'displayName'),'');
  v_relationship := nullif(trim(p_input->>'relationship'),'');
  v_request_key := nullif(trim(p_input->>'requestKey'),'');
  if nullif(trim(p_input->>'memberId'),'') is not null then
    v_member_id := (p_input->>'memberId')::uuid;
  end if;
  if p_input ? 'active' then
    v_active := (p_input->>'active')::boolean;
  end if;

  if v_name is null then
    raise exception 'Name required.' using errcode='22023';
  end if;

  if v_member_id is not null then
    select * into v_member
      from atlas.household_members
      where id=v_member_id and household_id=v_household_id
      for update;

    if v_member.id is null then
      raise exception 'Household member not found.' using errcode='22023';
    end if;
    if v_member.user_id is not null or v_member.household_role='principal' then
      raise exception 'The Principal household member is not editable here.' using errcode='42501';
    end if;

    update atlas.household_members
      set display_name=v_name,
          relationship=case when p_input ? 'relationship' then v_relationship else relationship end,
          active=v_active,
          metadata=metadata || jsonb_build_object('source','personal_atlas_household'),
          updated_at=now()
      where id=v_member.id
      returning * into v_member;
  else
    if v_request_key is null then
      raise exception 'requestKey required for a new household member.' using errcode='22023';
    end if;

    select * into v_member
      from atlas.household_members
      where household_id=v_household_id
        and metadata->>'source'='personal_atlas_household'
        and metadata->>'personalAtlasRequestKey'=v_request_key
      limit 1
      for update;

    if v_member.id is null then
      insert into atlas.household_members(
        household_id,user_id,display_name,relationship,household_role,active,metadata
      ) values(
        v_household_id,null,v_name,v_relationship,'member',v_active,
        jsonb_build_object(
          'source','personal_atlas_household',
          'personalAtlasRequestKey',v_request_key
        )
      )
      returning * into v_member;
    else
      update atlas.household_members
        set display_name=v_name,
            relationship=case when p_input ? 'relationship' then v_relationship else relationship end,
            active=v_active,
            updated_at=now()
        where id=v_member.id
        returning * into v_member;
    end if;
  end if;

  return jsonb_build_object('ok',true,'member',jsonb_build_object(
    'id',v_member.id,
    'displayName',v_member.display_name,
    'relationship',v_member.relationship,
    'self',false,
    'active',v_member.active
  ));
end;
$core$;
REVOKE ALL ON FUNCTION atlas.personal_household_upsert_member_operation_core_v1(uuid,jsonb,uuid) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION atlas.private_course_catalog_operation_core_v1(p_actor_person_id uuid) RETURNS jsonb
LANGUAGE plpgsql SECURITY INVOKER SET search_path='pg_catalog'
AS $core$
DECLARE v_person uuid;v_courses jsonb;
BEGIN
 v_person:=p_actor_person_id;
 IF v_person IS NULL THEN RAISE EXCEPTION 'Verified Person required' USING ERRCODE='42501'; END IF;
 SELECT coalesce(jsonb_agg(jsonb_build_object(
  'courseId',c.id,'title',c.name,
  'state',CASE WHEN c.status='active' THEN 'draft' ELSE 'retired' END,
  'createdAt',c.created_at)
  ORDER BY c.created_at,c.id),'[]'::jsonb) INTO v_courses
 FROM atlas.teaching_courses c WHERE c.created_by_person_entity_id=v_person;
 RETURN jsonb_build_object(
  'contractVersion','shared_teaching_course_catalog_v1','courses',v_courses);
END
$core$;
REVOKE ALL ON FUNCTION atlas.private_course_catalog_operation_core_v1(uuid) FROM PUBLIC,anon,authenticated,service_role;
CREATE FUNCTION atlas.private_course_create_operation_core_v1(p_actor_user_id uuid, p_actor_person_id uuid, p_request_id uuid, p_title text) RETURNS jsonb
LANGUAGE plpgsql SECURITY INVOKER SET search_path='pg_catalog'
AS $core$
DECLARE
 v_person uuid;v_auth uuid;v_title text;v_found atlas.teaching_courses%ROWTYPE;v_id uuid;
BEGIN
 v_person:=p_actor_person_id;
 v_auth:=p_actor_user_id;
 IF v_auth IS NULL OR v_person IS NULL OR NOT titus.authoring_grant_current_active_v1(v_person) THEN
  RAISE EXCEPTION 'current Titus authoring access required' USING ERRCODE='42501';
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
CREATE OR REPLACE FUNCTION atlas.principal_current_household_id_v1()
 RETURNS uuid
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'atlas', 'auth'
AS $function$
 SELECT atlas.current_household_for_actor_operation_core_v1(auth.uid());
$function$;

CREATE OR REPLACE FUNCTION atlas.personal_household_members_self_api_v1()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'atlas', 'auth'
AS $function$
BEGIN
 RETURN atlas.personal_household_members_operation_core_v1(auth.uid());
END;
$function$;

CREATE OR REPLACE FUNCTION atlas.personal_household_upsert_member_self_api_v1(p_input jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'atlas', 'auth'
AS $function$
BEGIN
 RETURN atlas.personal_household_upsert_member_operation_core_v1(auth.uid(),p_input);
END;
$function$;

CREATE OR REPLACE FUNCTION public.shared_teaching_course_catalog_self_api_v1()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
BEGIN
 RETURN atlas.private_course_catalog_operation_core_v1(atlas.current_person_for_private_course_v1());
END;
$function$;

CREATE OR REPLACE FUNCTION public.shared_teaching_course_create_self_api_v1(p_request_id uuid, p_title text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
BEGIN
 RETURN atlas.private_course_create_operation_core_v1(auth.uid(),titus.require_authoring_access_v1(),p_request_id,p_title);
END;
$function$;

DO $postflight$
BEGIN
 IF EXISTS(SELECT 1 FROM operation_core_original_metadata old LEFT JOIN pg_proc p ON p.oid=old.oid WHERE old.metadata IS DISTINCT FROM to_jsonb(p)-'prosrc') THEN
  RAISE EXCEPTION 'Native wrapper metadata or ACL drift';
 END IF;
END;
$postflight$;
COMMIT;
