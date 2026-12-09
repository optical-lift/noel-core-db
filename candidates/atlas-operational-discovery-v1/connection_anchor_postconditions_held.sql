-- Held disposable clone assertions; not signed acceptance.
DO $assert$
DECLARE a atlas.delegated_agent_authorizations%ROWTYPE;
 original atlas.delegated_agent_authorizations%ROWTYPE;
 x record; f oid; role_name text;
BEGIN
 a.principal_id:='00000000-0000-4000-8000-000000000011';
 a.created_by_user_id:='00000000-0000-4000-8000-000000000012';
 a.max_execution_class:='read';
 a.allowed_command_keys:=ARRAY['operational.context.discover'];
 a.denied_command_keys:=ARRAY[]::text[];
 a.scope:=jsonb_build_object('targetKinds',jsonb_build_array('principal'),'targetIds',jsonb_build_array(a.principal_id::text));
 a.confirmation_policy:='{"forceAllCommits":false}';
 a.purpose:='Owner-approved private ChatGPT operational connection';
 a.basis:=jsonb_build_object('establishedBy','principal_self_api','userId',a.created_by_user_id::text);
 IF atlas.operational_connection_anchor_shape_v1(a) IS DISTINCT FROM true THEN RAISE EXCEPTION 'valid anchor shape rejected'; END IF;
 IF atlas.operational_discovery_peer_shape_v1(a) THEN RAISE EXCEPTION 'anchor confused with Ledger grant'; END IF;
 original:=a; a.allowed_command_keys:=ARRAY['operational.context.discover','teaching.course.management.write'];
 IF atlas.operational_connection_anchor_shape_v1(a) THEN RAISE EXCEPTION 'mixed anchor'; END IF;
 a:=original; a.scope:='{}';
 IF atlas.operational_connection_anchor_shape_v1(a) THEN RAISE EXCEPTION 'unbounded anchor'; END IF;
 a:=original; a.max_execution_class:='commit';
 IF atlas.operational_connection_anchor_shape_v1(a) THEN RAISE EXCEPTION 'write anchor'; END IF;
 a:=original; a.ledger_id:='00000000-0000-4000-8000-000000000013';
 IF atlas.operational_connection_anchor_shape_v1(a) THEN RAISE EXCEPTION 'Ledger anchor'; END IF;
 a:=original; a.ends_at:=now()+interval '1 day';
 IF atlas.operational_connection_anchor_shape_v1(a) THEN RAISE EXCEPTION 'timed anchor'; END IF;
 IF atlas.operational_connection_anchor_current_v1(NULL) THEN RAISE EXCEPTION 'null anchor'; END IF;
 IF public.shared_atlas_operational_connection_context_service_v1(NULL) IS NOT NULL THEN RAISE EXCEPTION 'null credential disclosed'; END IF;
 FOR x IN SELECT * FROM (VALUES
 ('atlas.operational_connection_anchor_shape_v1(atlas.delegated_agent_authorizations)',NULL::text,false),
 ('atlas.operational_connection_anchor_current_v1(uuid)',NULL::text,false),
 ('public.shared_atlas_operational_connection_enroll_self_v1()','authenticated',true),
 ('public.shared_atlas_operational_connection_revoke_self_v1(uuid)','authenticated',true),
 ('public.shared_atlas_operational_connection_issue_service_v1(uuid,text)','service_role',true),
 ('public.shared_atlas_operational_connection_context_service_v1(text)','service_role',true)
 ) v(signature,allowed_role,definer) LOOP
 f:=to_regprocedure(x.signature);
 IF f IS NULL OR (SELECT prosecdef FROM pg_proc WHERE oid=f) IS DISTINCT FROM x.definer
 OR (SELECT proconfig FROM pg_proc WHERE oid=f) IS DISTINCT FROM ARRAY['search_path=pg_catalog']::text[] THEN
 RAISE EXCEPTION 'unexpected anchor execution context: %',x.signature; END IF;
 FOREACH role_name IN ARRAY ARRAY['anon','authenticated','service_role'] LOOP
 IF has_function_privilege(role_name,f,'EXECUTE') IS DISTINCT FROM coalesce(role_name=x.allowed_role,false) THEN
 RAISE EXCEPTION 'unexpected anchor role % %',role_name,x.signature; END IF;
 END LOOP;
 IF EXISTS(SELECT 1 FROM pg_proc p CROSS JOIN LATERAL aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) z
 WHERE p.oid=f AND z.grantee=0 AND z.privilege_type='EXECUTE') THEN RAISE EXCEPTION 'PUBLIC execute'; END IF;
 END LOOP;
 IF EXISTS(SELECT 1 FROM atlas.agent_command_definitions WHERE command_key='operational.context.discover') THEN
 RAISE EXCEPTION 'held anchor installed an active command'; END IF;
END
$assert$;
