-- Disposable current-schema behavioral and ACL witness, not production SQL.
-- Uses fixture grants only. The genuine GoTrue lifecycle is a separate test.
BEGIN;
DO $witness$
DECLARE r record; role_name text; f oid; a atlas.delegated_agent_authorizations%ROWTYPE;
 anchor constant uuid:='e5210000-0000-4000-8000-000000000301';
 principal constant uuid:='e5210000-0000-4000-8000-000000000111';
 owner_user constant uuid:='e5210000-0000-4000-8000-000000000001';
 owner_person constant uuid:='e5210000-0000-4000-8000-000000000101';
 hgrant constant uuid:='e5210000-0000-4000-8000-000000000302';
 cgrant constant uuid:='e5210000-0000-4000-8000-000000000303';
 foreign_member constant uuid:='e5210000-0000-4000-8000-000000000613';
 foreign_course constant uuid:='e5210000-0000-4000-8000-000000000701';
 digest constant text:=repeat('a',64); member_request uuid:=gen_random_uuid();
 course_request uuid:=gen_random_uuid(); mid uuid; cid uuid; observed jsonb; created jsonb;
 denied boolean;
BEGIN
 IF (SELECT count(*) FROM auth.users)<>2
 OR (SELECT count(*) FROM atlas.delegated_agent_authorizations)<>1
 OR (SELECT count(*) FROM atlas.delegated_agent_credentials)<>1
 THEN RAISE EXCEPTION 'Expected disposable fixture only'; END IF;
 SELECT * INTO STRICT a FROM atlas.delegated_agent_authorizations WHERE id=anchor AND principal_id=principal;
 IF NOT atlas.operational_connection_anchor_current_v1(anchor) THEN
 RAISE EXCEPTION 'Installed original anchor is not current'; END IF;
 FOR r IN SELECT * FROM (VALUES
 ('public.shared_atlas_household_members_read_service_v1(text)','service_role'),
 ('public.shared_atlas_household_member_upsert_service_v1(text,uuid,uuid,text,text)','service_role'),
 ('public.shared_atlas_private_course_catalog_service_v1(text)','service_role'),
 ('public.shared_atlas_private_course_create_service_v1(text,uuid,text)','service_role'),
 ('public.shared_atlas_operational_extension_enroll_self_v1(text)','authenticated'),
 ('public.shared_atlas_operational_extension_revoke_self_v1(uuid)','authenticated'),
 ('public.shared_atlas_operational_extensions_status_self_v1()','authenticated'),
 ('atlas.current_household_for_actor_operation_core_v1(uuid)',NULL),
 ('atlas.personal_household_members_operation_core_v1(uuid)',NULL),
 ('atlas.personal_household_upsert_member_operation_core_v1(uuid,jsonb,uuid)',NULL),
 ('atlas.private_course_catalog_operation_core_v1(uuid)',NULL),
 ('atlas.private_course_create_operation_core_v1(uuid,uuid,uuid,text)',NULL),
 ('atlas.operational_extension_commands_v1(text)',NULL),
 ('atlas.operational_extension_shape_v1(atlas.delegated_agent_authorizations,uuid,text)',NULL),
 ('atlas.operational_extension_peer_v1(uuid)',NULL),
 ('atlas.operational_extension_current_v1(uuid,uuid,text)',NULL),
 ('atlas.operational_extension_actor_service_v1(text,text,text)',NULL)
 ) AS v(signature,allowed_role) LOOP
  f:=to_regprocedure(r.signature);
  IF f IS NULL THEN RAISE EXCEPTION 'Missing function %',r.signature; END IF;
  IF (SELECT p.prosecdef FROM pg_proc p WHERE p.oid=f) IS DISTINCT FROM (r.allowed_role IS NOT NULL)
  THEN RAISE EXCEPTION 'Unexpected security mode %',r.signature; END IF;
  IF EXISTS(SELECT 1 FROM pg_proc p CROSS JOIN LATERAL aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) x
   WHERE p.oid=f AND x.grantee=0 AND x.privilege_type='EXECUTE')
  THEN RAISE EXCEPTION 'PUBLIC execution leak %',r.signature; END IF;
  FOREACH role_name IN ARRAY ARRAY['anon','authenticated','service_role'] LOOP
   IF has_function_privilege(role_name,f,'EXECUTE') IS DISTINCT FROM coalesce(role_name=r.allowed_role,false)
   THEN RAISE EXCEPTION 'Unexpected execution authority: % %',role_name,r.signature; END IF;
  END LOOP;
 END LOOP;
 FOR r IN SELECT * FROM (VALUES
 ('personal.household.members.read','read','read','shared_atlas_household_members_read_service_v1'),
 ('personal.household.member.upsert','commit','upsert','shared_atlas_household_member_upsert_service_v1'),
 ('teaching.private.course.catalog','read','read','shared_atlas_private_course_catalog_service_v1'),
 ('teaching.private.course.create','commit','create','shared_atlas_private_course_create_service_v1')
 ) AS v(command_key,execution_class,action,rpc) LOOP
  IF (SELECT count(*) FROM atlas.agent_command_definitions d WHERE d.command_key=r.command_key)<>1
  OR NOT EXISTS(SELECT 1 FROM atlas.agent_command_definitions d WHERE d.command_key=r.command_key
   AND d.command_version=1 AND d.status='active' AND d.scope_kind='personal'
   AND d.execution_class=r.execution_class AND d.handler_key=r.command_key||'.v1'
   AND d.confirmation_requirement='none' AND d.capability_key IS NULL AND d.operation_class_key IS NULL
   AND d.input_contract=jsonb_build_object('contractVersion','atlas_delegated_command_transport_v1','action',r.action,'additionalProperties',false)
   AND d.target_contract=jsonb_build_object('kind','principal','required',jsonb_build_array())
   AND d.metadata->>'serviceFunction'=r.rpc)
  THEN RAISE EXCEPTION 'Unexpected extension registry definition %',r.command_key; END IF;
 END LOOP;
 denied:=false;
 BEGIN PERFORM public.shared_atlas_household_members_read_service_v1(digest);
 EXCEPTION WHEN SQLSTATE '42501' THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'Household access before extension grant'; END IF;
 denied:=false;
 BEGIN PERFORM public.shared_atlas_private_course_catalog_service_v1(digest);
 EXCEPTION WHEN SQLSTATE '42501' THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'Course access before extension grant'; END IF;
 -- These are synthetic source grants, not native signed-enrollment evidence.
 INSERT INTO atlas.delegated_agent_authorizations(id,carrier_id,principal_id,authorization_state,max_execution_class,
  allowed_command_keys,denied_command_keys,scope,confirmation_policy,purpose,basis,created_by_user_id,ends_at)
 SELECT v.id,a.carrier_id,principal,'active','commit',atlas.operational_extension_commands_v1(v.group_key),
  ARRAY[]::text[],jsonb_build_object('targetKinds',jsonb_build_array('principal'),
   'targetIds',jsonb_build_array(principal::text),'operationalAnchorId',anchor::text),
  '{"forceAllCommits":false}'::jsonb,'Owner-approved private ChatGPT extension: '||v.group_key,
  jsonb_build_object('establishedBy','principal_self_api','userId',owner_user::text),owner_user,NULL
 FROM (VALUES(hgrant,'household_members'),(cgrant,'private_courses')) v(id,group_key);
 IF NOT atlas.operational_extension_current_v1(hgrant,anchor,'household_members')
 OR NOT atlas.operational_extension_current_v1(cgrant,anchor,'private_courses')
 THEN RAISE EXCEPTION 'Fixture extension authority not current'; END IF;
 observed:=public.shared_atlas_household_members_read_service_v1(digest);
 IF observed->>'contractVersion' IS DISTINCT FROM 'atlas_household_members_read_v1'
 OR jsonb_array_length(observed->'members')<>2
 OR EXISTS(SELECT 1 FROM jsonb_array_elements(observed->'members') m WHERE m->>'id'=foreign_member::text)
 THEN RAISE EXCEPTION 'Household scope/readback differs'; END IF;
 created:=public.shared_atlas_household_member_upsert_service_v1(digest,NULL,member_request,'Fictional New Member','relative');
 mid:=(created->'member'->>'id')::uuid;
 observed:=public.shared_atlas_household_member_upsert_service_v1(digest,NULL,member_request,'Fictional New Member','relative');
 IF mid IS NULL OR observed IS DISTINCT FROM created
 OR (SELECT count(*) FROM atlas.household_members WHERE metadata->>'personalAtlasRequestKey'='connector:'||member_request::text)<>1
 THEN RAISE EXCEPTION 'Household exact retry or canonical identity differs'; END IF;
 observed:=public.shared_atlas_household_members_read_service_v1(digest);
 IF NOT EXISTS(SELECT 1 FROM jsonb_array_elements(observed->'members') m WHERE m->>'id'=mid::text AND m->'self'='false'::jsonb)
 THEN RAISE EXCEPTION 'Unlinked member self value or identity differs'; END IF;
 denied:=false;
 BEGIN PERFORM public.shared_atlas_household_member_upsert_service_v1(digest,NULL,member_request,'Changed retry','relative');
 EXCEPTION WHEN SQLSTATE '23505' THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'Changed member retry accepted'; END IF;
 PERFORM public.shared_atlas_household_member_upsert_service_v1(digest,mid,NULL,'Fictional Edited Member','housemate');
 IF NOT EXISTS(SELECT 1 FROM atlas.household_members WHERE id=mid AND display_name='Fictional Edited Member' AND relationship='housemate')
 THEN RAISE EXCEPTION 'Household canonical edit readback differs'; END IF;
 FOR r IN SELECT id FROM atlas.household_members WHERE id IN
 ('e5210000-0000-4000-8000-000000000611','e5210000-0000-4000-8000-000000000612',foreign_member) LOOP
  denied:=false;
  BEGIN PERFORM public.shared_atlas_household_member_upsert_service_v1(digest,r.id,NULL,'Denied edit',NULL);
  EXCEPTION WHEN SQLSTATE '42501' THEN denied:=true; END;
  IF NOT denied THEN RAISE EXCEPTION 'Protected or foreign member edit accepted'; END IF;
 END LOOP;
 observed:=public.shared_atlas_private_course_catalog_service_v1(digest);
 IF jsonb_array_length(observed->'courses')<>0 THEN RAISE EXCEPTION 'Foreign Course exposed'; END IF;
 created:=public.shared_atlas_private_course_create_service_v1(digest,course_request,'Fictional New Course');
 cid:=(created->>'courseId')::uuid;
 observed:=public.shared_atlas_private_course_create_service_v1(digest,course_request,'Fictional New Course');
 IF cid IS NULL OR observed->>'courseId' IS DISTINCT FROM cid::text OR observed->'alreadyExists' IS DISTINCT FROM 'true'::jsonb
 OR (SELECT count(*) FROM atlas.teaching_courses WHERE created_by_person_entity_id=owner_person AND create_request_id=course_request)<>1
 THEN RAISE EXCEPTION 'Course replay or identity differs'; END IF;
 denied:=false;
 BEGIN PERFORM public.shared_atlas_private_course_create_service_v1(digest,course_request,'Changed founding title');
 EXCEPTION WHEN SQLSTATE '23505' THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'Conflicting Course retry accepted'; END IF;
 observed:=public.shared_atlas_private_course_catalog_service_v1(digest);
 IF NOT EXISTS(SELECT 1 FROM jsonb_array_elements(observed->'courses') c WHERE c->>'courseId'=cid::text)
 OR EXISTS(SELECT 1 FROM jsonb_array_elements(observed->'courses') c WHERE c->>'courseId'=foreign_course::text)
 THEN RAISE EXCEPTION 'Course catalog identity or isolation differs'; END IF;
 INSERT INTO titus.course_authoring_access_status_events(person_entity_id,request_id,next_state,source_evidence_receipt,recorded_by_auth_user_id)
 VALUES(owner_person,gen_random_uuid(),'revoked','fictional-protected-extension-revoke',owner_user);
 denied:=false;
 BEGIN PERFORM public.shared_atlas_private_course_create_service_v1(digest,gen_random_uuid(),'Denied after native revocation');
 EXCEPTION WHEN SQLSTATE '42501' THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'Native Titus revocation ignored'; END IF;
 UPDATE atlas.delegated_agent_authorizations SET authorization_state='revoked',revoked_at=clock_timestamp() WHERE id=hgrant;
 denied:=false;
 BEGIN PERFORM public.shared_atlas_household_members_read_service_v1(digest);
 EXCEPTION WHEN SQLSTATE '42501' THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'Independent Household revocation ignored'; END IF;
 PERFORM public.shared_atlas_private_course_catalog_service_v1(digest);
 IF public.shared_atlas_operational_connection_context_service_v1(digest)->>'state' IS DISTINCT FROM 'ready'
 OR (SELECT count(*) FROM atlas.delegated_agent_credentials)<>1
 THEN RAISE EXCEPTION 'Original operational credential not preserved'; END IF;
 PERFORM public.shared_atlas_personal_task_search_service_v1(digest,NULL,NULL,false,10,0);
 UPDATE atlas.delegated_agent_authorizations SET authorization_state='revoked',revoked_at=clock_timestamp() WHERE id=anchor;
 denied:=false;
 BEGIN PERFORM public.shared_atlas_private_course_catalog_service_v1(digest);
 EXCEPTION WHEN SQLSTATE '42501' THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'Anchor revocation failed to disable Course extension'; END IF;
 IF public.shared_atlas_operational_connection_context_service_v1(digest) IS NOT NULL THEN
 RAISE EXCEPTION 'Revoked operational anchor remained available'; END IF;
 RAISE NOTICE 'PASS protected clone Household/Course registry, ACL, source lifecycle and revocation witnesses';
END
$witness$;
ROLLBACK;
