-- Protected schema-only fixture witness. Genuine signed proof already executed on Moonwell.
BEGIN;
DO $witness$
DECLARE r record; role_name text; f oid; a atlas.delegated_agent_authorizations%ROWTYPE;
 anchor constant uuid:='e5210000-0000-4000-8000-000000000301';
 principal constant uuid:='e5210000-0000-4000-8000-000000000111';
 owner_user constant uuid:='e5210000-0000-4000-8000-000000000001';
 owner_person constant uuid:='e5210000-0000-4000-8000-000000000101';
 peer_person constant uuid:='e5210000-0000-4000-8000-000000000102';
 peer_user constant uuid:='e5210000-0000-4000-8000-000000000002';
 agrant constant uuid:='e5210000-0000-4000-8000-000000000304';
 home constant uuid:='e5210000-0000-4000-8000-000000000601';
 member constant uuid:='e5210000-0000-4000-8000-000000000614';
 digest constant text:=repeat('a',64); request_id uuid:=gen_random_uuid(); invite uuid:=gen_random_uuid();
 link uuid:=gen_random_uuid(); tid uuid; v jsonb; first_receipt jsonb; denied boolean;
BEGIN
 IF (SELECT count(*) FROM auth.users)<>2 OR (SELECT count(*) FROM atlas.delegated_agent_authorizations)<>1
 OR (SELECT count(*) FROM atlas.delegated_agent_credentials)<>1 OR EXISTS(SELECT 1 FROM atlas.task_entries)
 THEN RAISE EXCEPTION 'Expected disposable fixture only'; END IF;
 SELECT * INTO STRICT a FROM atlas.delegated_agent_authorizations WHERE id=anchor AND principal_id=principal;
 IF NOT atlas.operational_connection_anchor_current_v1(anchor) THEN RAISE EXCEPTION 'Original anchor not current'; END IF;
 FOR r IN SELECT * FROM (VALUES
 ('public.shared_atlas_personal_assignment_people_service_v1(text)','service_role'),
 ('public.shared_atlas_personal_assignment_create_service_v1(text,text,date,uuid,uuid,text)','service_role'),
 ('public.shared_atlas_personal_assignment_read_service_v1(text,uuid)','service_role'),
 ('public.shared_atlas_personal_assignment_change_service_v1(text,uuid,bigint,uuid,uuid[],uuid)','service_role'),
 ('public.shared_atlas_personal_assignment_sent_service_v1(text,integer,uuid)','service_role'),
 ('public.shared_atlas_operational_extensions_status_self_v2()','authenticated'),
 ('atlas.personal_connected_task_choices_operation_core_v1(uuid,uuid)',NULL),
 ('atlas.change_personal_task_assignment_operation_core_v1(uuid,uuid,uuid,bigint,uuid,uuid[],uuid)',NULL),
 ('atlas.read_personal_task_assignment_operation_core_v1(uuid,uuid,uuid)',NULL),
 ('atlas.create_connected_personal_task_initial_details_operation_core_v1(uuid,uuid,text,date,uuid,uuid,text)',NULL),
 ('atlas.personal_sent_original_tasks_operation_core_v1(uuid,uuid,integer,uuid)',NULL),
 ('atlas.personal_atlas_access_status_operation_core_v1(uuid,uuid)',NULL)
 ) v(signature,allowed_role) LOOP
 f:=to_regprocedure(r.signature);
 IF f IS NULL OR (SELECT prosecdef FROM pg_proc WHERE oid=f) IS DISTINCT FROM (r.allowed_role IS NOT NULL)
 THEN RAISE EXCEPTION 'Function/security mode differs %',r.signature; END IF;
 IF EXISTS(SELECT 1 FROM pg_proc p CROSS JOIN LATERAL aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) x
 WHERE p.oid=f AND x.grantee=0 AND x.privilege_type='EXECUTE') THEN RAISE EXCEPTION 'PUBLIC execution leak %',r.signature; END IF;
 FOREACH role_name IN ARRAY ARRAY['anon','authenticated','service_role'] LOOP
 IF has_function_privilege(role_name,f,'EXECUTE') IS DISTINCT FROM coalesce(role_name=r.allowed_role,false)
 THEN RAISE EXCEPTION 'Unexpected execution authority % %',role_name,r.signature; END IF;
 END LOOP;
 END LOOP;
 IF (SELECT count(*) FROM atlas.agent_command_definitions WHERE command_key LIKE 'personal.assignment.%')<>5
 THEN RAISE EXCEPTION 'Assignment registry count differs'; END IF;
 denied:=false; BEGIN PERFORM public.shared_atlas_personal_assignment_people_service_v1(digest);
 EXCEPTION WHEN SQLSTATE '42501' THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'Access before grant'; END IF;
 INSERT INTO atlas.delegated_agent_authorizations(id,carrier_id,principal_id,authorization_state,max_execution_class,
 allowed_command_keys,denied_command_keys,scope,confirmation_policy,purpose,basis,created_by_user_id,ends_at)
 SELECT v.id,a.carrier_id,principal,'active','commit',atlas.operational_extension_commands_v1(v.group_key),
 ARRAY[]::text[],jsonb_build_object('targetKinds',jsonb_build_array('principal'),'targetIds',jsonb_build_array(principal::text),'operationalAnchorId',anchor::text),
 '{"forceAllCommits":false}'::jsonb,'Owner-approved private ChatGPT extension: '||v.group_key,
 jsonb_build_object('establishedBy','principal_self_api','userId',owner_user::text),owner_user,NULL
 FROM (VALUES(agrant,'personal_assignments'),('e5210000-0000-4000-8000-000000000302'::uuid,'household_members'),('e5210000-0000-4000-8000-000000000303'::uuid,'private_courses')) v(id,group_key);
 IF NOT atlas.operational_extension_current_v1(agrant,anchor,'personal_assignments') THEN RAISE EXCEPTION 'Fixture grant not current'; END IF;
 v:=public.shared_atlas_personal_assignment_people_service_v1(digest);
 IF v->>'actorPersonId' IS DISTINCT FROM owner_person::text OR v->'items' IS DISTINCT FROM '[]'::jsonb THEN RAISE EXCEPTION 'Unconnected choices differ'; END IF;
 denied:=false;
 BEGIN PERFORM public.shared_atlas_personal_assignment_create_service_v1(digest,'Fictional denied',DATE '2030-11-04',peer_person,request_id,NULL);
 EXCEPTION WHEN SQLSTATE '42501' THEN denied:=true; END;
 IF NOT denied OR EXISTS(SELECT 1 FROM atlas.task_entries) THEN RAISE EXCEPTION 'Unconnected target rollback failed'; END IF;
 -- Fictional accepted relationship source rows only; no fabricated signed claims.
 INSERT INTO atlas.household_identity_link_invitations(id,household_id,household_member_id,invited_by_user_id,secret_sha256,invitation_state,expires_at,accepted_by_user_id,accepted_at)
 VALUES(invite,home,member,owner_user,repeat('b',64),'accepted',now()+interval '1 day',peer_user,now());
 INSERT INTO atlas.household_member_identity_links(id,household_id,household_member_id,target_person_id,target_auth_user_id,accepted_invitation_id,link_state)
 VALUES(link,home,member,peer_person,peer_user,invite,'active');
 v:=public.shared_atlas_personal_assignment_people_service_v1(digest);
 IF jsonb_array_length(v->'items')<>1 OR v->'items'->0->>'personId' IS DISTINCT FROM peer_person::text THEN RAISE EXCEPTION 'Connected choice differs'; END IF;
 first_receipt:=public.shared_atlas_personal_assignment_create_service_v1(digest,'Fictional assigned Task',DATE '2030-11-04',peer_person,request_id,'Fictional instructions');
 tid:=(first_receipt->'task'->>'id')::uuid;
 v:=public.shared_atlas_personal_assignment_create_service_v1(digest,'Fictional assigned Task',DATE '2030-11-04',peer_person,request_id,'Fictional instructions');
 IF tid IS NULL OR v->'task'->>'id' IS DISTINCT FROM tid::text OR v->'assignment'->>'assignmentEventId' IS DISTINCT FROM first_receipt->'assignment'->>'assignmentEventId'
 OR (SELECT count(*) FROM atlas.task_entries)<>1 THEN RAISE EXCEPTION 'Original/retry differs'; END IF;
 v:=public.shared_atlas_personal_assignment_read_service_v1(digest,tid);
 IF v->>'primaryPersonId' IS DISTINCT FROM peer_person::text OR v->>'revision' IS DISTINCT FROM '1' THEN RAISE EXCEPTION 'Assignment read differs'; END IF;
 v:=public.shared_atlas_personal_assignment_sent_service_v1(digest,10,NULL);
 IF jsonb_array_length(v->'items')<>1 OR v->'items'->0->>'id' IS DISTINCT FROM tid::text THEN RAISE EXCEPTION 'Sent original differs'; END IF;
 v:=public.shared_atlas_personal_assignment_change_service_v1(digest,tid,1,owner_person,'{}'::uuid[],gen_random_uuid());
 IF v->>'taskId' IS DISTINCT FROM tid::text OR v->>'revision' IS DISTINCT FROM '2' THEN RAISE EXCEPTION 'Reassignment differs'; END IF;
 IF EXISTS(SELECT 1 FROM atlas.work_items WHERE source_object_type='personal_dated_task' AND source_object_id=tid) THEN RAISE EXCEPTION 'Institutional copy'; END IF;
 IF public.revoke_personal_atlas_access_v1(principal,'{"cloneOnly":true}')<>1 THEN RAISE EXCEPTION 'Access revoke failed'; END IF;
 denied:=false; BEGIN PERFORM public.shared_atlas_personal_assignment_people_service_v1(digest);
 EXCEPTION WHEN SQLSTATE '42501' THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'Revoked access accepted'; END IF;
 PERFORM public.grant_personal_atlas_access_v1(principal,'disposable_test','{"cloneOnly":true}');
 UPDATE atlas.delegated_agent_authorizations SET authorization_state='revoked',revoked_at=clock_timestamp() WHERE id=agrant;
 denied:=false; BEGIN PERFORM public.shared_atlas_personal_assignment_people_service_v1(digest);
 EXCEPTION WHEN SQLSTATE '42501' THEN denied:=true; END;
 IF NOT denied THEN RAISE EXCEPTION 'Revoked assignment grant accepted'; END IF;
 PERFORM public.shared_atlas_household_members_read_service_v1(digest);
 PERFORM public.shared_atlas_private_course_catalog_service_v1(digest);
 IF public.shared_atlas_operational_connection_context_service_v1(digest)->>'state' IS DISTINCT FROM 'ready'
 OR (SELECT count(*) FROM atlas.delegated_agent_credentials)<>1 THEN RAISE EXCEPTION 'Original credential not preserved'; END IF;
 RAISE NOTICE 'PASS protected assignment source, ACL, lifecycle, original identity and independent revocation';
END
$witness$;
ROLLBACK;
