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
