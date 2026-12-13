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
  ('atlas.personal_task_search_self_api_v1(text,text,boolean,integer,integer)',NULL::text)
 ) x(signature,expected_role) LOOP
  f:=to_regprocedure(r.signature);
  IF f IS NULL THEN RAISE EXCEPTION 'Missing fixed adapter %',r.signature; END IF;
  SELECT prosecdef,proconfig INTO p FROM pg_proc WHERE oid=f;
  IF p.prosecdef IS DISTINCT FROM (r.expected_role IS NOT NULL)
    OR p.proconfig IS DISTINCT FROM ARRAY[CASE WHEN r.expected_role IS NULL THEN
       CASE WHEN r.signature LIKE 'atlas.personal_task_search%' THEN 'search_path=pg_catalog, atlas, auth'
            WHEN r.signature LIKE 'atlas.bind_private%' THEN 'search_path=pg_catalog, atlas'
            ELSE 'search_path=pg_catalog' END
       ELSE 'search_path=pg_catalog' END]::text[] THEN
   RAISE EXCEPTION 'Unexpected fixed adapter execution context: %',r.signature;
  END IF;
  FOREACH role_name IN ARRAY ARRAY['anon','authenticated','service_role'] LOOP
   IF has_function_privilege(role_name,f,'EXECUTE') IS DISTINCT FROM (role_name=r.expected_role) THEN
    RAISE EXCEPTION 'Unexpected role grant on % to %',r.signature,role_name;
   END IF;
  END LOOP;
  IF EXISTS(SELECT 1 FROM pg_proc q CROSS JOIN LATERAL aclexplode(
      coalesce(q.proacl,acldefault('f',q.proowner))) x
    WHERE q.oid=f AND x.grantee=0 AND x.privilege_type='EXECUTE') THEN
   RAISE EXCEPTION 'PUBLIC execute on %',r.signature;
  END IF;
 END LOOP;
END
$operational_task_release$;
