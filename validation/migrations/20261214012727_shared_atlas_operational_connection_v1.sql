-- Exact postconditions for the combined operational context and personal Task candidate.
DO $operational_task_release$
DECLARE n integer; r record; f oid; p record; role_name text;
        a atlas.delegated_agent_authorizations%ROWTYPE;
        signature text; expected_service text; command text;
BEGIN
 SELECT count(*) INTO n FROM atlas.agent_command_definitions
 WHERE command_key=ANY(ARRAY[
   'operational.context.discover','personal.task.search','personal.task.read',
   'personal.task.create','personal.task.update','personal.task.set_completion','personal.task.remove'])
   AND command_version=1 AND status='active' AND scope_kind='personal'
   AND confirmation_requirement='none' AND target_contract=
     jsonb_build_object('kind','principal','required',jsonb_build_array());
 IF n<>7 THEN RAISE EXCEPTION 'Expected all seven exact owner-private commands'; END IF;
 IF EXISTS(
   SELECT 1 FROM atlas.agent_command_definitions d
   WHERE d.command_key=ANY(ARRAY[
    'operational.context.discover','personal.task.search','personal.task.read',
    'personal.task.create','personal.task.update','personal.task.set_completion','personal.task.remove'])
   AND (d.command_version<>1 OR d.execution_class<>CASE WHEN d.command_key IN
     ('operational.context.discover','personal.task.search','personal.task.read') THEN 'read' ELSE 'commit' END
     OR d.handler_key<>d.command_key||'.v1'
     OR d.capability_key IS NOT NULL OR d.operation_class_key IS NOT NULL)
 ) THEN RAISE EXCEPTION 'Unexpected command definition fields'; END IF;
 IF (SELECT count(*) FROM atlas.agent_command_definitions WHERE command_key=ANY(ARRAY[
   'operational.context.discover','personal.task.search','personal.task.read',
   'personal.task.create','personal.task.update','personal.task.set_completion','personal.task.remove']))<>7
 THEN RAISE EXCEPTION 'Unexpected command versions'; END IF;
 a.principal_id:='00000000-0000-4000-8000-000000000011';
 a.created_by_user_id:='00000000-0000-4000-8000-000000000012';
 a.max_execution_class:='commit';
 a.allowed_command_keys:=ARRAY[
   'operational.context.discover','personal.task.search','personal.task.read',
   'personal.task.create','personal.task.update','personal.task.set_completion','personal.task.remove'];
 a.denied_command_keys:=ARRAY[]::text[];
 a.scope:=jsonb_build_object('targetKinds',jsonb_build_array('principal'),
   'targetIds',jsonb_build_array(a.principal_id::text));
 a.confirmation_policy:='{"forceAllCommits":false}';
 a.purpose:='Owner-approved private ChatGPT operational connection';
 a.basis:=jsonb_build_object('establishedBy','principal_self_api','userId',a.created_by_user_id::text);
 IF atlas.operational_connection_anchor_shape_v1(a) IS DISTINCT FROM true THEN
   RAISE EXCEPTION 'Exact owner-private standing anchor rejected';
 END IF;
 a.allowed_command_keys:=array_append(a.allowed_command_keys,'teaching.course.management.write');
 IF atlas.operational_connection_anchor_shape_v1(a) THEN RAISE EXCEPTION 'Mixed authority accepted'; END IF;
 a.allowed_command_keys:=ARRAY['operational.context.discover','personal.task.search','personal.task.read',
   'personal.task.create','personal.task.update','personal.task.set_completion','personal.task.remove'];
 a.scope:=jsonb_set(a.scope,'{targetIds}','["00000000-0000-4000-8000-000000000099"]');
 IF atlas.operational_connection_anchor_shape_v1(a) THEN RAISE EXCEPTION 'Wrong Principal scope accepted'; END IF;
 FOR r IN SELECT * FROM (VALUES
  ('public.shared_atlas_operational_connection_context_service_v1(text)','service_role'),
  ('public.shared_atlas_personal_task_search_service_v1(text,text,text,boolean,integer,integer)','service_role'),
  ('public.shared_atlas_personal_task_read_service_v1(text,uuid)','service_role'),
  ('public.shared_atlas_personal_task_create_service_v1(text,text,date,text)','service_role'),
  ('public.shared_atlas_personal_task_update_service_v1(text,uuid,bigint,boolean,text,boolean,date)','service_role'),
  ('public.shared_atlas_personal_task_completion_service_v1(text,uuid,boolean)','service_role'),
  ('public.shared_atlas_personal_task_remove_service_v1(text,uuid)','service_role'),
  ('atlas.operational_connection_actor_service_v1(text,text)',NULL::text),
  ('atlas.bind_private_owner_task_service_v1(text,text)',NULL::text),
  ('atlas.personal_task_search_self_api_v1(text,text,boolean,integer,integer)',NULL::text),
  ('atlas.personal_task_search_operation_core_v1(uuid,uuid,text,text,boolean,integer,integer)',NULL::text),
  ('atlas.read_personal_task_text_date_operation_core_v1(uuid,uuid,uuid)',NULL::text),
  ('atlas.create_atlas_task_initial_details_operation_core_v1(uuid,uuid,text,date,text,text)',NULL::text),
  ('atlas.amend_personal_task_text_date_operation_core_v1(uuid,uuid,uuid,bigint,text,date)',NULL::text),
  ('atlas.set_atlas_task_done_operation_core_v1(uuid,uuid,uuid,boolean)',NULL::text),
  ('atlas.delete_unlinked_personal_task_operation_core_v1(uuid,uuid,uuid)',NULL::text)
 ) x(signature,expected_role) LOOP
  f:=to_regprocedure(r.signature);
  IF f IS NULL THEN RAISE EXCEPTION 'Missing fixed adapter %',r.signature; END IF;
  SELECT prosecdef,proconfig INTO p FROM pg_proc WHERE oid=f;
  IF p.prosecdef IS DISTINCT FROM (r.expected_role IS NOT NULL)
    OR p.proconfig IS DISTINCT FROM ARRAY[CASE WHEN r.expected_role IS NULL THEN
       CASE WHEN r.signature LIKE 'atlas.personal_task_search_self_api_v1%' THEN 'search_path=pg_catalog, atlas, auth'
            WHEN r.signature LIKE 'atlas.bind_private%' THEN 'search_path=pg_catalog, atlas'
            ELSE 'search_path=pg_catalog' END
       ELSE 'search_path=pg_catalog' END]::text[] THEN
   RAISE EXCEPTION 'Unexpected fixed adapter execution context: %',r.signature;
  END IF;
  FOREACH role_name IN ARRAY ARRAY['anon','authenticated','service_role'] LOOP
   IF has_function_privilege(role_name,f,'EXECUTE') IS DISTINCT FROM coalesce(role_name=r.expected_role,false) THEN
    RAISE EXCEPTION 'Unexpected role grant on % to %',r.signature,role_name;
   END IF;
  END LOOP;
  IF EXISTS(SELECT 1 FROM pg_proc q CROSS JOIN LATERAL aclexplode(
      coalesce(q.proacl,acldefault('f',q.proowner))) x
    WHERE q.oid=f AND x.grantee=0 AND x.privilege_type='EXECUTE') THEN
   RAISE EXCEPTION 'PUBLIC execute on %',r.signature;
  END IF;
 END LOOP;
 IF position('request.jwt.claim' in pg_get_functiondef(
      'atlas.bind_private_owner_task_service_v1(text,text)'::regprocedure))>0 THEN
   RAISE EXCEPTION 'Delegated adapter must not synthesize Auth claims';
 END IF;
END
$operational_task_release$;

-- Disposable behavioral witness: exercise the same operation cores called by
-- authenticated Atlas entrypoints and delegated service entrypoints. All data
-- changes run against the disposable clone and are rolled back.
BEGIN;
DO $task_core_behavior$
DECLARE
 actor record;
 other_actor record;
 created jsonb;
 other_task_created jsonb;
 other_task_id uuid;
 observed jsonb;
 searched jsonb;
 changed jsonb;
 task_id uuid;
 source_key text:='validation:'||gen_random_uuid()::text;
 task_text text:='Atlas operational core probe '||gen_random_uuid()::text;
 linked_task uuid;
 completed_task uuid;
 linked_task_created jsonb;
 linked_task_id uuid;
 fixture_organization_id uuid;
 test_household_id uuid:=gen_random_uuid();
 denied boolean:=false;
BEGIN
 SELECT p.user_id,p.id AS principal_id INTO actor
 FROM atlas.principals p
 JOIN reality.auth_person_bindings b
   ON b.auth_user_id=p.user_id AND b.person_entity_id=p.person_id
 WHERE p.stable_key='atlas-operational-task-validation-owner'
   AND p.status='active' AND b.binding_state='active' AND b.retired_at IS NULL
 LIMIT 1;
 IF actor.user_id IS NULL OR actor.principal_id IS NULL THEN
   RAISE EXCEPTION 'Owner Principal source for disposable Task behavior test missing';
 END IF;
 SELECT p.user_id,p.id AS principal_id INTO other_actor
 FROM atlas.principals p
 JOIN reality.auth_person_bindings b
   ON b.auth_user_id=p.user_id AND b.person_entity_id=p.person_id
 WHERE p.stable_key='atlas-operational-task-validation-other'
   AND p.status='active' AND p.user_id<>actor.user_id
   AND b.binding_state='active' AND b.retired_at IS NULL
   AND atlas.personal_task_ready_person_v1(p.user_id) IS NOT NULL
 LIMIT 1;
 IF other_actor.user_id IS NULL OR other_actor.principal_id IS NULL THEN
   RAISE EXCEPTION 'Independent active Person source for cross-Person test missing';
 END IF;
 observed:=public.shared_atlas_operational_connection_context_service_v1(repeat('a',64));
 IF observed->>'state' IS DISTINCT FROM 'ready'
   OR observed->>'principalId' IS DISTINCT FROM actor.principal_id::text THEN
   RAISE EXCEPTION 'Authorized operational context did not resolve the bound Principal';
 END IF;

 created:=public.shared_atlas_personal_task_create_service_v1(
   repeat('a',64),task_text,current_date+5,source_key);
 task_id:=(created->'task'->>'id')::uuid;
 IF task_id IS NULL OR created->'task'->>'sentence' IS DISTINCT FROM task_text THEN
   RAISE EXCEPTION 'Canonical Task creation core returned the wrong record';
 END IF;
 searched:=public.shared_atlas_personal_task_search_service_v1(
   repeat('a',64),task_text,'open',false,10,0);
 IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements(searched->'items') item
   WHERE item->>'taskId'=task_id::text AND item->>'sentence'=task_text) THEN
   RAISE EXCEPTION 'Delegated Task search omitted the created canonical row'; END IF;
 IF searched->'items' IS DISTINCT FROM
   (atlas.personal_task_search_operation_core_v1(
    actor.user_id,actor.principal_id,task_text,'open',false,10,0))->'items' THEN
   RAISE EXCEPTION 'Native core and delegated Task search diverged'; END IF;
 observed:=public.shared_atlas_personal_task_read_service_v1(
   repeat('a',64),task_id);
 IF observed IS DISTINCT FROM atlas.read_personal_task_text_date_operation_core_v1(
   actor.user_id,actor.principal_id,task_id) THEN
   RAISE EXCEPTION 'Native core and delegated Task read diverged'; END IF;
 IF observed->>'sentence' IS DISTINCT FROM task_text
   OR coalesce((observed->>'canEdit')::boolean,false) IS NOT TRUE THEN
   RAISE EXCEPTION 'Canonical Task readback failed after creation';
 END IF;

 changed:=public.shared_atlas_personal_task_update_service_v1(
   repeat('a',64),task_id,0,true,task_text||' edited',true,current_date+6);
 observed:=public.shared_atlas_personal_task_read_service_v1(
   repeat('a',64),task_id);
 IF changed->>'sentence' IS DISTINCT FROM task_text||' edited'
   OR (observed->>'amendmentRevision')::bigint<>1
   OR (observed->>'dueDate')::date<>current_date+6 THEN
   RAISE EXCEPTION 'Canonical Task edit/reschedule or revision readback failed';
 END IF;

 PERFORM public.shared_atlas_personal_task_completion_service_v1(
   repeat('a',64),task_id,true);
 observed:=public.shared_atlas_personal_task_read_service_v1(
   repeat('a',64),task_id);
 IF observed->>'status'<>'done' THEN RAISE EXCEPTION 'Task completion readback failed'; END IF;
 denied:=false;
 BEGIN
   PERFORM public.shared_atlas_personal_task_update_service_v1(
     repeat('a',64),task_id,1,true,'Completed Task edit must fail',true,current_date+7);
 EXCEPTION WHEN SQLSTATE '23514' OR SQLSTATE 'PT409' OR SQLSTATE '42501' THEN denied:=true;
 END;
 IF NOT denied THEN RAISE EXCEPTION 'Native completed-Task edit restriction was bypassed'; END IF;
 PERFORM public.shared_atlas_personal_task_completion_service_v1(
   repeat('a',64),task_id,false);
 observed:=public.shared_atlas_personal_task_read_service_v1(
   repeat('a',64),task_id);
 IF observed->>'status'<>'open' THEN RAISE EXCEPTION 'Task reopen readback failed'; END IF;

 denied:=false;
 BEGIN
   PERFORM atlas.read_personal_task_text_date_operation_core_v1(
     other_actor.user_id,other_actor.principal_id,task_id);
 EXCEPTION WHEN SQLSTATE '42501' THEN denied:=true;
 END;
 IF NOT denied THEN RAISE EXCEPTION 'Cross-Person Task read was accepted'; END IF;
 denied:=false;
 BEGIN
   PERFORM atlas.amend_personal_task_text_date_operation_core_v1(
     other_actor.user_id,other_actor.principal_id,task_id,0,'Cross-Person edit',current_date);
 EXCEPTION WHEN SQLSTATE '42501' THEN denied:=true;
 END;
 IF NOT denied THEN RAISE EXCEPTION 'Cross-Person Task edit was accepted'; END IF;
 denied:=false;
 BEGIN
   PERFORM atlas.set_atlas_task_done_operation_core_v1(
     other_actor.user_id,other_actor.principal_id,task_id,true);
 EXCEPTION WHEN SQLSTATE '42501' THEN denied:=true;
 END;
 IF NOT denied THEN RAISE EXCEPTION 'Cross-Person Task completion was accepted'; END IF;

 other_task_created:=atlas.create_atlas_task_initial_details_operation_core_v1(
   other_actor.user_id,other_actor.principal_id,task_text||' other Person',current_date+5,source_key||':other',NULL);
 other_task_id:=(other_task_created->'task'->>'id')::uuid;
 IF other_task_id IS NULL THEN RAISE EXCEPTION 'Other Person Task fixture creation failed'; END IF;
 searched:=public.shared_atlas_personal_task_search_service_v1(
   repeat('a',64),task_text,NULL,false,10,0);
 IF EXISTS (SELECT 1 FROM jsonb_array_elements(searched->'items') item
   WHERE item->>'taskId'=other_task_id::text) THEN
   RAISE EXCEPTION 'Delegated Task search crossed Person ownership'; END IF;
 denied:=false;
 BEGIN
   observed:=public.shared_atlas_personal_task_read_service_v1(repeat('a',64),other_task_id);
   denied:=observed IS NULL;
 EXCEPTION WHEN SQLSTATE '42501' THEN denied:=true;
 END;
 IF NOT denied THEN RAISE EXCEPTION 'Delegated read crossed Person ownership'; END IF;

 PERFORM public.shared_atlas_personal_task_remove_service_v1(repeat('a',64),task_id);
 IF EXISTS(SELECT 1 FROM atlas.task_entries WHERE id=task_id) THEN
   RAISE EXCEPTION 'Task removal readback found the removed canonical row';
 END IF;

 linked_task_created:=atlas.create_atlas_task_initial_details_operation_core_v1(
   actor.user_id,actor.principal_id,task_text||' linked',current_date+5,source_key||':linked',NULL);
 linked_task_id:=(linked_task_created->'task'->>'id')::uuid;
 IF linked_task_id IS NULL THEN RAISE EXCEPTION 'Linked Task fixture creation failed'; END IF;
 -- Canonical Work requires exactly one Organization or Household custody.
 -- Use an existing clone Organization so this witness does not invent a
 -- signed Household Person merely to exercise the Task source-link guard.
 SELECT o.id INTO fixture_organization_id
 FROM atlas.organizations o WHERE o.status='active' ORDER BY o.id LIMIT 1;
 IF fixture_organization_id IS NULL THEN
   RAISE EXCEPTION 'Active Organization source for Work custody witness missing';
 END IF;
 INSERT INTO atlas.work_items(id,organization_id,title,source_object_type,source_object_id)
 VALUES(gen_random_uuid(),fixture_organization_id,'Task lifecycle restriction witness',
        'personal_dated_task',linked_task_id);
 denied:=false;
 BEGIN
   PERFORM public.shared_atlas_personal_task_remove_service_v1(repeat('a',64),linked_task_id);
 EXCEPTION WHEN SQLSTATE '23514' THEN denied:=true;
 END;
 IF NOT denied OR NOT EXISTS(SELECT 1 FROM atlas.task_entries WHERE id=linked_task_id) THEN
   RAISE EXCEPTION 'Removal of Work-linked Task was accepted or not read back';
 END IF;

 SELECT t.id INTO completed_task FROM atlas.task_entries t
 WHERE t.owner_user_id=actor.user_id AND t.principal_id=actor.principal_id
   AND t.status='done' AND t.archived_at IS NULL LIMIT 1;
 IF completed_task IS NOT NULL THEN
   denied:=false;
   BEGIN
     PERFORM atlas.amend_personal_task_text_date_operation_core_v1(
       actor.user_id,actor.principal_id,completed_task,0,'Invalid completed edit',current_date);
   EXCEPTION WHEN SQLSTATE '23514' OR SQLSTATE 'PT409' OR SQLSTATE '42501' THEN denied:=true;
   END;
   IF NOT denied THEN RAISE EXCEPTION 'Native completed-Task edit restriction was bypassed'; END IF;
 END IF;

 denied:=false;
 BEGIN
   PERFORM public.shared_atlas_personal_task_search_service_v1(
     repeat('0',64),NULL,NULL,false,10,0);
 EXCEPTION WHEN SQLSTATE '42501' THEN denied:=true;
 END;
 IF NOT denied THEN RAISE EXCEPTION 'Invalid delegated credential was accepted'; END IF;
 UPDATE atlas.delegated_agent_authorizations SET authorization_state='revoked',revoked_at=clock_timestamp()
 WHERE id='e5210000-0000-4000-8000-000000000301';
 denied:=false;
 BEGIN
   PERFORM public.shared_atlas_personal_task_search_service_v1(repeat('a',64),NULL,NULL,false,10,0);
 EXCEPTION WHEN SQLSTATE '42501' THEN denied:=true;
 END;
 IF NOT denied THEN RAISE EXCEPTION 'Revoked operational authority was accepted'; END IF;
 observed:=public.shared_atlas_operational_connection_context_service_v1(repeat('a',64));
 IF observed IS NOT NULL THEN RAISE EXCEPTION 'Revoked context remained available'; END IF;
 IF position('operational_connection_anchor_current_v1' in
     pg_get_functiondef('atlas.operational_connection_actor_service_v1(text,text)'::regprocedure))=0 THEN
   RAISE EXCEPTION 'Credential admission does not recheck revocable anchor authority';
 END IF;
END
$task_core_behavior$;
-- Test-only Auth context on the disposable database. No application adapter sets claims.
SET LOCAL ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','e5210000-0000-4000-8000-000000000001',true);
SELECT set_config('request.jwt.claim.role','authenticated',true);
DO $native_task_lifecycle$
DECLARE created jsonb; observed jsonb; changed jsonb; task_id uuid;
  sentence text:='Native Task local probe '||gen_random_uuid()::text;
BEGIN
 IF auth.uid() IS DISTINCT FROM 'e5210000-0000-4000-8000-000000000001'::uuid THEN
   RAISE EXCEPTION 'Native test Auth identity missing'; END IF;
 created:=public.create_personal_task_initial_details_self_api_v1(
   sentence,current_date+8,'native-validation:'||gen_random_uuid()::text,NULL);
 task_id:=(created->'task'->>'id')::uuid;
 IF task_id IS NULL THEN RAISE EXCEPTION 'Native Task creation failed'; END IF;
 observed:=public.read_personal_task_text_date_self_api_v1(task_id);
 IF observed->>'sentence' IS DISTINCT FROM sentence THEN
   RAISE EXCEPTION 'Native Task readback failed'; END IF;
 changed:=public.amend_personal_task_text_date_self_api_v1(
   task_id,0,sentence||' edited',current_date+9);
 IF changed->>'sentence' IS DISTINCT FROM sentence||' edited' THEN
   RAISE EXCEPTION 'Native Task edit failed'; END IF;
 PERFORM public.set_atlas_task_done_self_api_v1(task_id,true);
 observed:=public.read_personal_task_text_date_self_api_v1(task_id);
 IF observed->>'status' IS DISTINCT FROM 'done' THEN
   RAISE EXCEPTION 'Native Task completion failed'; END IF;
 PERFORM public.set_atlas_task_done_self_api_v1(task_id,false);
 observed:=public.read_personal_task_text_date_self_api_v1(task_id);
 IF observed->>'status' IS DISTINCT FROM 'open' THEN
   RAISE EXCEPTION 'Native Task reopen failed'; END IF;
 PERFORM public.delete_unlinked_personal_task_self_api_v1(task_id);
END
$native_task_lifecycle$;
RESET ROLE;
ROLLBACK;
