-- HELD SOURCE. Disposable clone only, after ledger_scope_held.sql.
-- A compatibility classification is NOT current authority or admission.
-- No grant, command registration, credential, new public RPC or data writes.
BEGIN;
DO $preflight$
DECLARE x record;
BEGIN
 FOR x IN SELECT * FROM (VALUES
 ('atlas.private_atlas_carrier_grant_current_v1(uuid)','d1f3538b902c31a0d9edcefc30b1865a'),
 ('atlas.private_atlas_carrier_standing_grant_current_v1(uuid)','9a28c3fac44abcee492a51736d2f48dd'),
 ('atlas.private_atlas_carrier_working_grant_current_v1(uuid)','7ea9e619e341fcd94f33273301d921c5'),
 ('atlas.sk101_management_admissible_v1(uuid,text)','84d1f572f7318bd0a86196af04b4a040'),
 ('public.shared_private_atlas_carrier_enroll_self_api_v1(uuid,timestamp with time zone)','8c1261207d027342d93abae0ac460c26'),
 ('public.shared_private_atlas_carrier_enroll_standing_self_api_v1(uuid)','7383881a6c0babad7733b55ab02df62b'),
 ('public.shared_private_atlas_carrier_enroll_working_self_api_v1(uuid,timestamp with time zone)','744a898953383737fd72bdbd3d17bd03'),
 ('atlas.sk101_compatible_management_peer_v1(uuid,uuid)','455d9ee30d79e4b5bbbed2b6a730f2f9'),
 ('atlas.sk101_lock_standing_management_v1(text,uuid,text,boolean)','94d8eca260223d09b89fe1e7d5189b11'),
 ('atlas.sk101_standing_carrier_anchor_current_v1(uuid)','ae8b84b5b4f564d126be7f5641a83a29')
 ) AS v(signature,expected) LOOP
  IF (SELECT md5(prosrc) FROM pg_catalog.pg_proc WHERE oid=pg_catalog.to_regprocedure(x.signature))
     IS DISTINCT FROM x.expected THEN
    RAISE EXCEPTION 'Carrier coexistence source drift: %',x.signature;
  END IF;
 END LOOP;
 IF pg_catalog.to_regprocedure('atlas.operational_discovery_peer_shape_v1(atlas.delegated_agent_authorizations)') IS NOT NULL
 OR pg_catalog.to_regprocedure('atlas.operational_discovery_peer_v1(uuid)') IS NOT NULL
 OR pg_catalog.to_regprocedure('atlas.operational_connection_anchor_shape_v1(atlas.delegated_agent_authorizations)') IS NOT NULL THEN
   RAISE EXCEPTION 'Coexistence helper already present';
 END IF;
END
$preflight$;

-- Only the exact two new read-only command shapes are disjoint. An expired,
-- revoked, or root-lapsed discovery grant cannot exercise discovery; it must
-- not, solely by loss of that independent scope, disable legacy Course work.
CREATE FUNCTION atlas.operational_discovery_peer_shape_v1(p atlas.delegated_agent_authorizations)
RETURNS boolean LANGUAGE sql IMMUTABLE SECURITY INVOKER SET search_path TO 'pg_catalog'
AS $shape$
 SELECT coalesce(
   (p).ledger_id IS NOT NULL AND (p).delegating_seat_id IS NULL
   AND (p).max_execution_class='read'
   AND cardinality((p).allowed_command_keys)=1
   AND ((p).allowed_command_keys)[1] IN ('operational.ledger.discover','teaching.institution.course.discover')
   AND (p).denied_command_keys=ARRAY[]::text[]
   AND (p).scope=jsonb_build_object('targetKinds',jsonb_build_array('ledger'),
                         'targetIds',jsonb_build_array((p).ledger_id::text))
   AND (p).confirmation_policy='{"forceAllCommits":false}'::jsonb
   AND (p).purpose='Owner-approved private ChatGPT operational discovery '||((p).allowed_command_keys)[1]
   AND (p).created_by_user_id IS NOT NULL
   AND (p).basis->>'establishedBy'='principal_self_api'
   AND (p).basis->>'userId'=(p).created_by_user_id::text,
 false);
$shape$;
REVOKE ALL ON FUNCTION atlas.operational_discovery_peer_shape_v1(atlas.delegated_agent_authorizations)
 FROM PUBLIC, anon, authenticated, service_role;

-- An independently signed connection anchor is another disjoint read-only
-- peer, not a Course authorization or a resource permission.
CREATE FUNCTION atlas.operational_connection_anchor_shape_v1(p atlas.delegated_agent_authorizations)
RETURNS boolean LANGUAGE sql IMMUTABLE SECURITY INVOKER SET search_path TO 'pg_catalog'
AS $anchor_shape$
 SELECT coalesce(
   (p).ledger_id IS NULL AND (p).delegating_seat_id IS NULL
   AND (p).principal_id IS NOT NULL
   AND (p).max_execution_class='read'
   AND (p).allowed_command_keys=ARRAY['operational.context.discover']
   AND (p).denied_command_keys=ARRAY[]::text[]
   AND (p).scope=jsonb_build_object('targetKinds',jsonb_build_array('principal'),
                         'targetIds',jsonb_build_array((p).principal_id::text))
   AND (p).confirmation_policy='{"forceAllCommits":false}'::jsonb
   AND (p).purpose='Owner-approved private ChatGPT operational connection'
   AND (p).ends_at IS NULL
   AND (p).created_by_user_id IS NOT NULL
   AND (p).basis->>'establishedBy'='principal_self_api'
   AND (p).basis->>'userId'=(p).created_by_user_id::text,
 false);
$anchor_shape$;
REVOKE ALL ON FUNCTION atlas.operational_connection_anchor_shape_v1(atlas.delegated_agent_authorizations)
 FROM PUBLIC, anon, authenticated, service_role;

CREATE FUNCTION atlas.operational_discovery_peer_v1(p_authorization uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY INVOKER SET search_path TO 'pg_catalog'
AS $peer$
 SELECT EXISTS(
   SELECT 1 FROM atlas.delegated_agent_authorizations a
   JOIN atlas.principals pr ON pr.id=a.principal_id
   JOIN atlas.delegated_agent_carriers c ON c.id=a.carrier_id
   WHERE a.id=p_authorization
     AND a.created_by_user_id=pr.user_id
     AND c.stable_key='chatgpt_atlas_private'
     AND c.provider_key='openai' AND c.carrier_kind='ai_agent'
     AND c.metadata->>'ownerPrincipalId'=pr.id::text
     AND c.metadata->>'pluginId'='plugin_asdk_app_sites_4c5c75d7fb808191a0f80e42ba2ce6e1'
     AND (atlas.operational_discovery_peer_shape_v1(a) OR atlas.operational_connection_anchor_shape_v1(a))
 );
$peer$;
REVOKE ALL ON FUNCTION atlas.operational_discovery_peer_v1(uuid)
 FROM PUBLIC, anon, authenticated, service_role;

-- Change only *negative peer filters*; never substitute the new classifier
-- for a positive SK101 management grant or credential test. Exact source
-- preimage, one-match cardinality, exact postimage and metadata/ACL parity.
DO $patch$
DECLARE x record; oid_value oid; old_def text; old_body text; expected_body text;
        before_meta jsonb; after_meta jsonb; count_matches integer;
BEGIN
 FOR x IN SELECT * FROM (VALUES
 ('atlas.private_atlas_carrier_grant_current_v1(uuid)',
  'AND x.principal_id=a.principal_id AND x.authorization_state=''active'' AND (x.ends_at IS NULL OR x.ends_at>clock_timestamp()))',
  'AND x.principal_id=a.principal_id AND x.authorization_state=''active'' AND (x.ends_at IS NULL OR x.ends_at>clock_timestamp()) AND NOT atlas.operational_discovery_peer_v1(x.id))'),
 ('atlas.private_atlas_carrier_standing_grant_current_v1(uuid)',
  'AND NOT atlas.sk101_compatible_management_peer_v1(x.id,tc.id))',
  'AND NOT atlas.sk101_compatible_management_peer_v1(x.id,tc.id) AND NOT atlas.operational_discovery_peer_v1(x.id))'),
 ('atlas.private_atlas_carrier_working_grant_current_v1(uuid)',
  'AND NOT atlas.sk101_compatible_management_peer_v1(x.id,tc.id))',
  'AND NOT atlas.sk101_compatible_management_peer_v1(x.id,tc.id) AND NOT atlas.operational_discovery_peer_v1(x.id))'),
 ('atlas.sk101_management_admissible_v1(uuid,text)',
  'AND NOT atlas.sk101_compatible_management_peer_v1(x.id,''2763f907-fdce-47d2-8308-3cd42c2d2e35'')',
  'AND NOT atlas.sk101_compatible_management_peer_v1(x.id,''2763f907-fdce-47d2-8308-3cd42c2d2e35'') AND NOT atlas.operational_discovery_peer_v1(x.id)'),
 ('public.shared_private_atlas_carrier_enroll_self_api_v1(uuid,timestamp with time zone)',
  'AND authorization_state=''active'' AND (ends_at IS NULL OR ends_at>clock_timestamp());',
  'AND authorization_state=''active'' AND (ends_at IS NULL OR ends_at>clock_timestamp()) AND NOT atlas.operational_discovery_peer_v1(id);'),
 ('public.shared_private_atlas_carrier_enroll_standing_self_api_v1(uuid)',
  'AND NOT atlas.sk101_compatible_management_peer_v1(id,p_course_id);',
  'AND NOT atlas.sk101_compatible_management_peer_v1(id,p_course_id) AND NOT atlas.operational_discovery_peer_v1(id);'),
 ('public.shared_private_atlas_carrier_enroll_working_self_api_v1(uuid,timestamp with time zone)',
  'AND NOT atlas.sk101_compatible_management_peer_v1(id,p_course_id);',
  'AND NOT atlas.sk101_compatible_management_peer_v1(id,p_course_id) AND NOT atlas.operational_discovery_peer_v1(id);')
 ) AS v(signature,old_fragment,new_fragment) LOOP
  oid_value:=pg_catalog.to_regprocedure(x.signature);
  SELECT p.prosrc,pg_catalog.pg_get_functiondef(p.oid),
    to_jsonb(p)-'prosrc' INTO old_body,old_def,before_meta
    FROM pg_catalog.pg_proc p WHERE p.oid=oid_value;
  count_matches:=(length(old_body)-length(replace(old_body,x.old_fragment,'')))/length(x.old_fragment);
  IF count_matches IS DISTINCT FROM 1 THEN RAISE EXCEPTION 'Nonunique patch: %',x.signature; END IF;
  expected_body:=replace(old_body,x.old_fragment,x.new_fragment);
  EXECUTE replace(old_def,x.old_fragment,x.new_fragment);
  SELECT to_jsonb(p)-'prosrc' INTO after_meta FROM pg_catalog.pg_proc p WHERE p.oid=oid_value;
  IF before_meta IS DISTINCT FROM after_meta OR
     (SELECT prosrc FROM pg_catalog.pg_proc WHERE oid=oid_value) IS DISTINCT FROM expected_body THEN
    RAISE EXCEPTION 'Unexpected source or ACL/metadata change: %',x.signature;
  END IF;
 END LOOP;
END
$patch$;
COMMIT;
