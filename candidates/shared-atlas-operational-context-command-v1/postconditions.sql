-- Disposable-clone assertions only. Run after ledger_scope_held.sql.
DO $assert$
DECLARE f oid; r text; p record;
BEGIN
 f:=to_regprocedure('atlas.operational_discovery_ledger_scope_v1(uuid,uuid,uuid,text,uuid,integer)');
 IF f IS NULL THEN RAISE EXCEPTION 'missing private discovery projection'; END IF;
 SELECT prosecdef,provolatile,proconfig INTO p FROM pg_proc WHERE oid=f;
 IF p.prosecdef OR p.provolatile<>'s' OR p.proconfig IS DISTINCT FROM ARRAY['search_path=pg_catalog']::text[] THEN
   RAISE EXCEPTION 'unexpected discovery execution context';
 END IF;
 FOREACH r IN ARRAY ARRAY['anon','authenticated','service_role'] LOOP
   IF has_function_privilege(r,f,'EXECUTE') THEN RAISE EXCEPTION 'unexpected execute: %',r; END IF;
 END LOOP;
 IF EXISTS (SELECT 1 FROM pg_proc q CROSS JOIN LATERAL aclexplode(coalesce(q.proacl,acldefault('f',q.proowner))) x
             WHERE q.oid=f AND x.grantee=0 AND x.privilege_type='EXECUTE') THEN
   RAISE EXCEPTION 'public execute';
 END IF;
 IF EXISTS (SELECT 1 FROM atlas.agent_command_definitions WHERE command_key IN
    ('operational.ledger.discover','teaching.institution.course.discover')) THEN
   RAISE EXCEPTION 'candidate must not register commands';
 END IF;
 IF atlas.operational_discovery_ledger_scope_v1(NULL,NULL,NULL,'operational.ledger.discover',NULL,10) IS NOT NULL THEN
   RAISE EXCEPTION 'null authority disclosed';
 END IF;
END
$assert$;
-- Run only on approved disposable clone after both held sources.
-- Synthetic composite, no fixture row inserts and no impersonated identity.
DO $assert$
DECLARE a atlas.delegated_agent_authorizations%ROWTYPE;
        original atlas.delegated_agent_authorizations%ROWTYPE;
        command text; signature text; role_name text; f oid; p record;
BEGIN
 a.ledger_id:='00000000-0000-4000-8000-000000000001';
 a.created_by_user_id:='00000000-0000-4000-8000-000000000002';
 a.max_execution_class:='read';
 a.denied_command_keys:=ARRAY[]::text[];
 a.scope:=jsonb_build_object('targetKinds',jsonb_build_array('ledger'),'targetIds',jsonb_build_array(a.ledger_id::text));
 a.confirmation_policy:='{"forceAllCommits":false}';
 a.basis:=jsonb_build_object('establishedBy','principal_self_api','userId',a.created_by_user_id::text);
 FOREACH command IN ARRAY ARRAY['operational.ledger.discover','teaching.institution.course.discover'] LOOP
   a.allowed_command_keys:=ARRAY[command];
   a.purpose:='Owner-approved private ChatGPT operational discovery '||command;
   IF atlas.operational_discovery_peer_shape_v1(a) IS DISTINCT FROM true THEN
     RAISE EXCEPTION 'exact disjoint peer shape denied';
   END IF;
   original:=a;
   a.max_execution_class:='commit';
   IF atlas.operational_discovery_peer_shape_v1(a) THEN RAISE EXCEPTION 'commit peer accepted'; END IF;
   a:=original; a.allowed_command_keys:=ARRAY[command,'teaching.course.management.write'];
   IF atlas.operational_discovery_peer_shape_v1(a) THEN RAISE EXCEPTION 'mixed peer accepted'; END IF;
   a:=original; a.scope:='{}';
   IF atlas.operational_discovery_peer_shape_v1(a) THEN RAISE EXCEPTION 'unbounded peer accepted'; END IF;
   a:=original; a.scope:=jsonb_set(a.scope,'{targetIds}','["00000000-0000-4000-8000-000000000003"]');
   IF atlas.operational_discovery_peer_shape_v1(a) THEN RAISE EXCEPTION 'wrong Ledger peer accepted'; END IF;
   a:=original; a.delegating_seat_id:='00000000-0000-4000-8000-000000000003';
   IF atlas.operational_discovery_peer_shape_v1(a) THEN RAISE EXCEPTION 'seat peer accepted'; END IF;
   a:=original; a.basis:='{}';
   IF atlas.operational_discovery_peer_shape_v1(a) THEN RAISE EXCEPTION 'unsigned provenance accepted'; END IF;
   a:=original; a.purpose:='unrelated';
   IF atlas.operational_discovery_peer_shape_v1(a) THEN RAISE EXCEPTION 'unrelated purpose accepted'; END IF;
   a:=original; a.denied_command_keys:=ARRAY[command];
   IF atlas.operational_discovery_peer_shape_v1(a) THEN RAISE EXCEPTION 'contradictory peer accepted'; END IF;
   a:=original; a.ledger_id:=NULL;
   IF atlas.operational_discovery_peer_shape_v1(a) THEN RAISE EXCEPTION 'personal peer accepted'; END IF;
   a:=original;
 END LOOP;
 IF atlas.operational_discovery_peer_v1(NULL) THEN RAISE EXCEPTION 'null peer accepted'; END IF;
 FOREACH signature IN ARRAY ARRAY[
   'atlas.operational_discovery_peer_shape_v1(atlas.delegated_agent_authorizations)',
   'atlas.operational_discovery_peer_v1(uuid)'
 ] LOOP
   f:=to_regprocedure(signature);
   IF f IS NULL THEN RAISE EXCEPTION 'missing helper'; END IF;
   SELECT prosecdef,proconfig INTO p FROM pg_proc WHERE oid=f;
   IF p.prosecdef OR p.proconfig IS DISTINCT FROM ARRAY['search_path=pg_catalog']::text[] THEN
     RAISE EXCEPTION 'unexpected helper execution context';
   END IF;
   FOREACH role_name IN ARRAY ARRAY['anon','authenticated','service_role'] LOOP
     IF has_function_privilege(role_name,f,'EXECUTE') THEN RAISE EXCEPTION 'unexpected execute: %',role_name; END IF;
   END LOOP;
   IF EXISTS (SELECT 1 FROM pg_proc q CROSS JOIN LATERAL aclexplode(coalesce(q.proacl,acldefault('f',q.proowner))) x
      WHERE q.oid=f AND x.grantee=0 AND x.privilege_type='EXECUTE') THEN RAISE EXCEPTION 'PUBLIC execute'; END IF;
 END LOOP;
 IF (SELECT md5(prosrc) FROM pg_proc WHERE oid=to_regprocedure('atlas.sk101_compatible_management_peer_v1(uuid,uuid)'))
     IS DISTINCT FROM '455d9ee30d79e4b5bbbed2b6a730f2f9'
 OR (SELECT md5(prosrc) FROM pg_proc WHERE oid=to_regprocedure('atlas.sk101_lock_standing_management_v1(text,uuid,text,boolean)'))
     IS DISTINCT FROM '94d8eca260223d09b89fe1e7d5189b11'
 OR (SELECT md5(prosrc) FROM pg_proc WHERE oid=to_regprocedure('atlas.sk101_standing_carrier_anchor_current_v1(uuid)'))
     IS DISTINCT FROM 'ae8b84b5b4f564d126be7f5641a83a29' THEN
   RAISE EXCEPTION 'positive SK101 grant or anchor path changed';
 END IF;
 IF EXISTS (SELECT 1 FROM atlas.agent_command_definitions WHERE command_key IN
 ('operational.ledger.discover','teaching.institution.course.discover')) THEN
   RAISE EXCEPTION 'held coexistence must not register new commands';
 END IF;
END
$assert$;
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


-- The anchor-only context command is registered as a personal read. Its row
-- does not create an authorization or credential and the route has no request
-- fields for caller-selected scope.
DO $context_command$
DECLARE r atlas.agent_command_definitions%ROWTYPE;
BEGIN
 SELECT * INTO r FROM atlas.agent_command_definitions
  WHERE command_key='operational.context.discover' AND command_version=1;
 IF NOT FOUND OR r.status<>'active' OR r.scope_kind<>'personal'
    OR r.execution_class<>'read' OR r.confirmation_requirement<>'none'
    OR r.handler_key<>'operational.context.discover.v1'
    OR r.capability_key IS NOT NULL OR r.operation_class_key IS NOT NULL
    OR r.input_contract IS DISTINCT FROM jsonb_build_object('contractVersion','atlas_delegated_command_transport_v1','action','read','additionalProperties',false)
    OR r.target_contract IS DISTINCT FROM jsonb_build_object('kind','operational_connection_context','required',jsonb_build_array())
    OR r.metadata IS DISTINCT FROM jsonb_build_object('serviceFunction','shared_atlas_operational_connection_context_service_v1','authority','independent_operational_connection_anchor_v1','receipt','atlas_operational_connection_context_v1') THEN
   RAISE EXCEPTION 'operational context command registration mismatch';
 END IF;
 IF (SELECT count(*) FROM atlas.agent_command_definitions WHERE command_key='operational.context.discover')<>1 THEN
   RAISE EXCEPTION 'unexpected operational context command versions';
 END IF;
END
$context_command$;
