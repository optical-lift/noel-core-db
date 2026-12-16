-- One standing domain authorization for the complete ordinary authoring lifecycle.
-- The authorized Person's current native Course authority is evaluated per call.
-- No per-Course grants, new bearer, arbitrary RPC dispatch, or live enrollment.
BEGIN;
CREATE TEMP TABLE authoring_extension_metadata(oid oid PRIMARY KEY,metadata jsonb) ON COMMIT DROP;
DO $preflight$
DECLARE r record; f oid;
BEGIN
 FOR r IN SELECT * FROM (VALUES
 ('atlas.operational_extension_commands_v1(text)','067ce1fa1f8e59478e242c1dbea46e1b'),
 ('atlas.operational_extension_current_v1(uuid,uuid,text)','46a7e9c055595aa8a0960578ad4d934a'),
 ('atlas.operational_extension_peer_v1(uuid)','77b034a8399f7585bad2aeeb563d1897')
 ) v(signature,expected) LOOP
 f:=to_regprocedure(r.signature);
 IF f IS NULL OR (SELECT md5(prosrc) FROM pg_proc WHERE oid=f) IS DISTINCT FROM r.expected
 THEN RAISE EXCEPTION 'Authoring extension source drift: %',r.signature; END IF;
 INSERT INTO authoring_extension_metadata SELECT p.oid,to_jsonb(p)-'prosrc' FROM pg_proc p WHERE p.oid=f;
 END LOOP;
 IF (SELECT md5(prosrc) FROM pg_proc WHERE oid=to_regprocedure('atlas.operational_extension_actor_service_v1(text,text,text)')) IS DISTINCT FROM '1a87104a65264f36f59ad528efc2be32'
 OR (SELECT md5(prosrc) FROM pg_proc WHERE oid=to_regprocedure('public.shared_atlas_operational_extensions_status_self_v2()')) IS DISTINCT FROM 'e68ef45d3626e92288a625093d625cfb'
 THEN RAISE EXCEPTION 'Authoring admission or status source drift'; END IF;
END
$preflight$;

CREATE OR REPLACE FUNCTION atlas.operational_extension_commands_v1(p_group text)
 RETURNS text[]
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'pg_catalog'
AS $function$
 SELECT CASE p_group
 WHEN 'household_members' THEN ARRAY['personal.household.members.read','personal.household.member.upsert']
 WHEN 'private_courses' THEN ARRAY['teaching.private.course.catalog','teaching.private.course.create']
 WHEN 'personal_assignments' THEN ARRAY['personal.assignment.people.read','personal.assignment.create','personal.assignment.read','personal.assignment.change','personal.assignment.sent.read']
 WHEN 'private_course_authoring' THEN ARRAY['teaching.private.course.authoring.read','teaching.private.course.authoring.write']
 ELSE NULL::text[] END;
$function$;

CREATE OR REPLACE FUNCTION atlas.operational_extension_current_v1(p_extension uuid, p_anchor uuid, p_group text)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO 'pg_catalog'
AS $function$
 SELECT EXISTS(SELECT 1 FROM atlas.delegated_agent_authorizations e
 JOIN atlas.delegated_agent_authorizations a ON a.id=p_anchor AND a.carrier_id=e.carrier_id AND a.principal_id=e.principal_id
 AND a.created_by_user_id=e.created_by_user_id
 WHERE e.id=p_extension AND atlas.operational_connection_anchor_current_v1(a.id)
 AND atlas.operational_extension_shape_v1(e,a.id,p_group)
 AND e.authorization_state='active' AND e.begins_at<=now()
 AND NOT EXISTS(SELECT 1 FROM atlas.delegated_agent_authorizations x
 WHERE x.id<>e.id AND x.carrier_id=e.carrier_id AND x.principal_id=e.principal_id
 AND x.authorization_state='active' AND (x.ends_at IS NULL OR x.ends_at>now())
 AND x.allowed_command_keys&&atlas.operational_extension_commands_v1(p_group))
 AND NOT EXISTS(SELECT 1 FROM unnest(atlas.operational_extension_commands_v1(p_group)) k(command)
 LEFT JOIN atlas.agent_command_definitions d ON d.command_key=k.command AND d.command_version=1
 WHERE d.command_key IS NULL OR d.status IS DISTINCT FROM 'active' OR d.scope_kind IS DISTINCT FROM 'personal'
 OR d.execution_class IS DISTINCT FROM CASE WHEN k.command IN ('personal.household.members.read','teaching.private.course.catalog','personal.assignment.people.read','personal.assignment.read','personal.assignment.sent.read','teaching.private.course.authoring.read') THEN 'read' ELSE 'commit' END
 OR d.confirmation_requirement IS DISTINCT FROM 'none' OR d.target_contract->>'kind' IS DISTINCT FROM 'principal'
 OR (atlas.evaluate_delegated_agent_command_target_authority_v1(e.id,k.command,1,jsonb_build_object('kind','principal','id',e.principal_id::text))->>'allowed') IS DISTINCT FROM 'true'
 OR (atlas.evaluate_delegated_agent_command_target_authority_v1(e.id,k.command,1,jsonb_build_object('kind','principal','id',e.principal_id::text))->>'confirmationRequired') IS DISTINCT FROM 'false'));
$function$;

CREATE OR REPLACE FUNCTION atlas.operational_extension_peer_v1(p_authorization uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO 'pg_catalog'
AS $function$
 SELECT EXISTS(
 SELECT 1 FROM atlas.delegated_agent_authorizations e
 JOIN atlas.delegated_agent_authorizations a ON a.id::text=e.scope->>'operationalAnchorId'
  AND a.carrier_id=e.carrier_id AND a.principal_id=e.principal_id
  AND a.created_by_user_id=e.created_by_user_id
 JOIN atlas.principals p ON p.id=e.principal_id AND p.user_id=e.created_by_user_id
 JOIN atlas.delegated_agent_carriers c ON c.id=e.carrier_id
 WHERE e.id=p_authorization AND atlas.operational_connection_anchor_shape_v1(a)
 AND c.stable_key='chatgpt_atlas_private' AND c.provider_key='openai' AND c.carrier_kind='ai_agent'
 AND c.metadata->>'ownerPrincipalId'=p.id::text
 AND c.metadata->>'pluginId'='plugin_asdk_app_sites_4c5c75d7fb808191a0f80e42ba2ce6e1'
 AND (atlas.operational_extension_shape_v1(e,a.id,'household_members')
 OR atlas.operational_extension_shape_v1(e,a.id,'private_courses')
 OR atlas.operational_extension_shape_v1(e,a.id,'personal_assignments')
 OR atlas.operational_extension_shape_v1(e,a.id,'private_course_authoring')));
$function$;

INSERT INTO atlas.agent_command_definitions(command_key,command_version,label,scope_kind,execution_class,confirmation_requirement,operation_class_key,capability_key,capability_version,handler_key,status,input_contract,target_contract,metadata)
VALUES
('teaching.private.course.authoring.read',1,'Read all my authorized private Courses','personal','read','none',NULL,NULL,NULL,'teaching.private.course.authoring.read.v1','active',
 '{"contractVersion":"atlas_delegated_command_transport_v1","action":"read","additionalProperties":false}',
 '{"kind":"principal","required":[]}', '{"serviceFunction":"shared_atlas_private_course_authoring_read_service_v1","authority":"standing_private_course_authoring_v1"}'),
('teaching.private.course.authoring.write',1,'Develop all my authorized private Course drafts','personal','commit','none',NULL,NULL,NULL,'teaching.private.course.authoring.write.v1','active',
 '{"contractVersion":"atlas_delegated_command_transport_v1","action":"write","additionalProperties":false}',
 '{"kind":"principal","required":[]}', '{"serviceFunction":"shared_atlas_private_course_authoring_write_service_v1","authority":"standing_private_course_authoring_v1"}');

-- Signed enrollment and revocation use the existing fixed-group native
-- endpoints. This versioned status preserves the deployed v2 reader.
CREATE FUNCTION public.shared_atlas_operational_extensions_status_self_v3()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
DECLARE u uuid:=atlas.require_private_carrier_signed_user_v1();
 p atlas.principals%ROWTYPE;c atlas.delegated_agent_carriers%ROWTYPE;
 aid uuid;anchors uuid[];ids uuid[];e atlas.delegated_agent_authorizations%ROWTYPE;
 group_key text;groups jsonb:='[]'::jsonb;state text;eid uuid;
BEGIN
 SELECT * INTO STRICT p FROM atlas.principals WHERE user_id=u AND status='active';
 SELECT * INTO STRICT c FROM atlas.delegated_agent_carriers WHERE stable_key='chatgpt_atlas_private'
 AND provider_key='openai' AND carrier_kind='ai_agent' AND status='active'
 AND metadata->>'ownerPrincipalId'=p.id::text
 AND metadata->>'pluginId'='plugin_asdk_app_sites_4c5c75d7fb808191a0f80e42ba2ce6e1';
 SELECT array_agg(a.id) INTO anchors FROM atlas.delegated_agent_authorizations a
 WHERE a.principal_id=p.id AND a.carrier_id=c.id AND atlas.operational_connection_anchor_current_v1(a.id);
 IF cardinality(anchors)=1 THEN aid:=anchors[1]; END IF;
 FOREACH group_key IN ARRAY ARRAY['household_members','private_courses','personal_assignments','private_course_authoring'] LOOP
  eid:=NULL;
  SELECT array_agg(x.id) INTO ids FROM atlas.delegated_agent_authorizations x
  WHERE x.principal_id=p.id AND x.carrier_id=c.id AND x.authorization_state='active'
   AND (x.ends_at IS NULL OR x.ends_at>now()) AND x.allowed_command_keys&&atlas.operational_extension_commands_v1(group_key);
  IF coalesce(cardinality(ids),0)=0 THEN state:='not_authorized';
  ELSIF cardinality(ids)<>1 THEN state:='unavailable';
  ELSE
   SELECT * INTO e FROM atlas.delegated_agent_authorizations x WHERE x.id=ids[1];
   IF atlas.operational_extension_peer_v1(e.id) AND e.created_by_user_id=u THEN
    eid:=e.id;
    state:=CASE WHEN aid IS NOT NULL AND atlas.operational_extension_current_v1(e.id,aid,group_key) THEN 'authorized' ELSE 'unavailable' END;
   ELSE state:='unavailable'; END IF;
  END IF;
  groups:=groups||jsonb_build_array(jsonb_build_object('group',group_key,'state',state,'authorizationId',eid));
 END LOOP;
 RETURN jsonb_build_object('contractVersion','atlas_operational_extensions_status_v3','anchorId',aid,'groups',groups);
EXCEPTION WHEN no_data_found OR too_many_rows THEN
 RAISE EXCEPTION 'Unique active owner connection required' USING ERRCODE='42501';
END
$function$;
REVOKE ALL ON FUNCTION public.shared_atlas_operational_extensions_status_self_v3() FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.shared_atlas_operational_extensions_status_self_v3() TO authenticated;

CREATE FUNCTION atlas.require_delegated_private_course_v1(p_course uuid,p_person uuid,p_write boolean)
RETURNS uuid LANGUAGE plpgsql SECURITY INVOKER SET search_path='pg_catalog'
AS $body$
DECLARE c uuid;
BEGIN
 IF p_course IS NULL OR p_person IS NULL OR p_write IS NULL THEN
 RAISE EXCEPTION 'Authorized Course required' USING ERRCODE='42501'; END IF;
 IF p_write THEN
  IF NOT titus.authoring_grant_current_active_v1(p_person) THEN
   RAISE EXCEPTION 'Current Titus authoring access required' USING ERRCODE='42501'; END IF;
  SELECT id INTO c FROM atlas.teaching_courses WHERE id=p_course AND ledger_id IS NULL
   AND created_by_person_entity_id=p_person AND status='active' FOR UPDATE;
 ELSE
  SELECT id INTO c FROM atlas.teaching_courses WHERE id=p_course AND ledger_id IS NULL AND created_by_person_entity_id=p_person;
 END IF;
 IF c IS NULL THEN RAISE EXCEPTION 'Authorized Course required' USING ERRCODE='42501'; END IF;
 RETURN c;
END
$body$;
REVOKE ALL ON FUNCTION atlas.require_delegated_private_course_v1(uuid,uuid,boolean) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION public.shared_atlas_private_course_authoring_read_service_v1(p_token_hash text,p_operation text,p_course uuid,p_unit uuid,p_revision uuid,p_reference text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='pg_catalog'
AS $body$
DECLARE actor record;c uuid;
BEGIN
 SELECT * INTO STRICT actor FROM atlas.operational_extension_actor_service_v1(p_token_hash,'private_course_authoring','teaching.private.course.authoring.read');
 IF p_operation='catalog' THEN
  IF p_course IS NOT NULL OR p_unit IS NOT NULL OR p_revision IS NOT NULL OR p_reference IS NOT NULL THEN
   RAISE EXCEPTION 'Unexpected catalog fields' USING ERRCODE='22023'; END IF;
  RETURN atlas.private_course_catalog_operation_core_v1(actor.person_id);
 END IF;
 IF p_operation IS NULL OR p_operation NOT IN ('course_title_read','unit_title_read','unit_outline_read','course_material_read','unit_material_read','composition_read','pending_proposals_read','revision_history_read','revision_compare')
 OR (p_operation IN ('unit_title_read','unit_material_read') AND p_unit IS NULL)
 OR (p_operation IN ('course_title_read','unit_outline_read','course_material_read','composition_read','pending_proposals_read') AND p_unit IS NOT NULL)
 OR (p_operation='revision_compare' AND (p_revision IS NULL OR p_reference IS NULL))
 OR (p_operation<>'revision_compare' AND (p_revision IS NOT NULL OR p_reference IS NOT NULL))
 THEN RAISE EXCEPTION 'Exact Course read required' USING ERRCODE='22023'; END IF;
 c:=atlas.require_delegated_private_course_v1(p_course,actor.person_id,false);
 IF p_unit IS NOT NULL AND NOT EXISTS(SELECT 1 FROM atlas.teaching_course_units WHERE unit_id=p_unit AND course_id=c)
 THEN RAISE EXCEPTION 'Authorized Unit required' USING ERRCODE='42501'; END IF;
 IF p_operation='unit_material_read' THEN
  RETURN atlas.private_course_unit_read_operation_core_v1(c,p_unit);
 END IF;
 RETURN atlas.private_course_management_read_core_v1(c,p_operation,p_unit,p_revision,p_reference);
END
$body$;
REVOKE ALL ON FUNCTION public.shared_atlas_private_course_authoring_read_service_v1(text,text,uuid,uuid,uuid,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.shared_atlas_private_course_authoring_read_service_v1(text,text,uuid,uuid,uuid,text) TO service_role;

-- All ordinary writes, through fixed native operations. Request identity and
-- exact payload fingerprint travel with the existing invocation history.
CREATE FUNCTION public.shared_atlas_private_course_authoring_write_service_v1(p_token_hash text,p_operation text,p_course uuid,p_unit uuid,p_request uuid,p_expected_revision integer,p_payload jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='pg_catalog'
AS $body$
DECLARE actor record;c uuid;u uuid;required_keys text[];receipt jsonb;result jsonb;
 exact_input jsonb;target jsonb;decision jsonb;aid uuid;cred uuid;carrier uuid;inv uuid;
 previous atlas.agent_command_invocations%ROWTYPE;unit_row atlas.teaching_course_units%ROWTYPE;
 revision_row atlas.teaching_course_unit_revisions%ROWTYPE;
BEGIN
 SELECT * INTO STRICT actor FROM atlas.operational_extension_actor_service_v1(p_token_hash,'private_course_authoring','teaching.private.course.authoring.write');
 IF NOT titus.authoring_grant_current_active_v1(actor.person_id) THEN
  RAISE EXCEPTION 'Current Titus authoring access required' USING ERRCODE='42501'; END IF;
 IF p_request IS NULL OR p_operation IS NULL OR jsonb_typeof(p_payload) IS DISTINCT FROM 'object' THEN
  RAISE EXCEPTION 'Exact authoring request required' USING ERRCODE='22023'; END IF;
 required_keys:=CASE p_operation
  WHEN 'course_create' THEN ARRAY['title']
  WHEN 'unit_create' THEN ARRAY['kind','title']
  WHEN 'course_title_save' THEN ARRAY['title','expectedTitle']
  WHEN 'unit_title_save' THEN ARRAY['title','expectedTitle']
  WHEN 'course_material_save' THEN ARRAY['text']
  WHEN 'unit_material_save' THEN ARRAY['text']
  WHEN 'unit_move' THEN ARRAY['position']
  WHEN 'composition_save' THEN ARRAY['members']
  WHEN 'unit_subsection_save' THEN ARRAY['baseText','selectionStart','selectionEnd','replacement']
  WHEN 'revision_recover' THEN ARRAY['revisionId']
  ELSE NULL::text[] END;
 IF required_keys IS NULL OR NOT(p_payload ?& required_keys) OR p_payload-required_keys<>'{}'::jsonb
 THEN RAISE EXCEPTION 'Unknown operation or unexpected payload fields' USING ERRCODE='22023'; END IF;
 IF p_operation IN ('course_create','unit_create') THEN
  IF p_expected_revision IS NOT NULL OR p_unit IS NOT NULL OR (p_operation='course_create' AND p_course IS NOT NULL)
  THEN RAISE EXCEPTION 'Invalid create target' USING ERRCODE='22023'; END IF;
 ELSE
  IF p_expected_revision IS NULL OR p_expected_revision NOT BETWEEN 0 AND 9999
  OR ((p_operation IN ('unit_title_save','unit_material_save','unit_move','unit_subsection_save','revision_recover')) IS DISTINCT FROM (p_unit IS NOT NULL))
  THEN RAISE EXCEPTION 'Exact target and expected revision required' USING ERRCODE='22023'; END IF;
 END IF;
 IF p_operation<>'course_create' THEN
  c:=atlas.require_delegated_private_course_v1(p_course,actor.person_id,true);
 END IF;
 IF p_unit IS NOT NULL AND NOT EXISTS(SELECT 1 FROM atlas.teaching_course_units WHERE unit_id=p_unit AND course_id=c)
 THEN RAISE EXCEPTION 'Authorized Unit required' USING ERRCODE='42501'; END IF;
 IF p_payload ? 'title' AND (jsonb_typeof(p_payload->'title') IS DISTINCT FROM 'string'
  OR p_payload->>'title'<>btrim(p_payload->>'title') OR char_length(p_payload->>'title') NOT BETWEEN 1 AND 150 OR p_payload->>'title' ~ '[[:cntrl:]]')
 THEN RAISE EXCEPTION 'Invalid title' USING ERRCODE='22023'; END IF;
 IF p_operation IN ('course_title_save','unit_title_save') AND jsonb_typeof(p_payload->'expectedTitle') IS DISTINCT FROM 'string'
 THEN RAISE EXCEPTION 'Exact previous title required' USING ERRCODE='22023'; END IF;
 IF p_payload ? 'text' AND jsonb_typeof(p_payload->'text') IS DISTINCT FROM 'string' THEN
  RAISE EXCEPTION 'Text required' USING ERRCODE='22023'; END IF;
 IF p_operation='unit_create' AND (jsonb_typeof(p_payload->'kind') IS DISTINCT FROM 'string' OR p_payload->>'kind' NOT IN ('lesson','assignment')) THEN
  RAISE EXCEPTION 'Invalid Unit kind' USING ERRCODE='22023'; END IF;
 IF p_operation='composition_save' AND jsonb_typeof(p_payload->'members') IS DISTINCT FROM 'array' THEN
  RAISE EXCEPTION 'Composition array required' USING ERRCODE='22023'; END IF;
 IF p_operation='unit_move' AND (jsonb_typeof(p_payload->'position') IS DISTINCT FROM 'number' OR p_payload->>'position' !~ '^[1-9][0-9]{0,9}$')
 THEN RAISE EXCEPTION 'Integer position required' USING ERRCODE='22023'; END IF;
 IF p_operation='unit_subsection_save' AND (jsonb_typeof(p_payload->'baseText') IS DISTINCT FROM 'string'
  OR jsonb_typeof(p_payload->'replacement') IS DISTINCT FROM 'string'
  OR jsonb_typeof(p_payload->'selectionStart') IS DISTINCT FROM 'number' OR p_payload->>'selectionStart' !~ '^[0-9]{1,5}$'
  OR jsonb_typeof(p_payload->'selectionEnd') IS DISTINCT FROM 'number' OR p_payload->>'selectionEnd' !~ '^[0-9]{1,5}$')
 THEN RAISE EXCEPTION 'Exact subsection witness required' USING ERRCODE='22023'; END IF;
 IF p_operation='revision_recover' AND jsonb_typeof(p_payload->'revisionId') IS DISTINCT FROM 'string' THEN
  RAISE EXCEPTION 'Historical revision required' USING ERRCODE='22023'; END IF;

 -- Existing extension admission already holds anchor, credential and grant
 -- locks. Preserve the exact separately signed extension and actual bearer.
 SELECT e.carrier_id,(e.scope->>'operationalAnchorId')::uuid INTO STRICT carrier,aid
 FROM atlas.delegated_agent_authorizations e WHERE e.id=actor.extension_id;
 SELECT id INTO STRICT cred FROM atlas.delegated_agent_credentials WHERE token_hash=p_token_hash AND authorization_id=aid;
 target:=jsonb_build_object('kind','principal','id',actor.principal_id::text);
 exact_input:=jsonb_build_object('operation',p_operation,'courseId',p_course,'unitId',p_unit,'expectedRevision',p_expected_revision,
  'payloadSha256',encode(sha256(convert_to(p_payload::text,'UTF8')),'hex'));
 SELECT * INTO previous FROM atlas.agent_command_invocations
 WHERE authorization_id=actor.extension_id AND idempotency_key=p_request::text FOR UPDATE;
 IF FOUND THEN
  IF previous.command_key IS DISTINCT FROM 'teaching.private.course.authoring.write' OR previous.command_version<>1
   OR previous.target IS DISTINCT FROM target OR previous.input IS DISTINCT FROM exact_input
   OR previous.invocation_state IS DISTINCT FROM 'succeeded' THEN
   RAISE EXCEPTION 'Authoring request changed or unavailable' USING ERRCODE='23505'; END IF;
  IF p_operation='course_create' THEN
   PERFORM atlas.require_delegated_private_course_v1((previous.result->>'courseId')::uuid,actor.person_id,false);
  END IF;
  RETURN previous.result;
 END IF;
 decision:=atlas.evaluate_delegated_agent_command_target_authority_v1(actor.extension_id,'teaching.private.course.authoring.write',1,target);
 IF decision->>'allowed' IS DISTINCT FROM 'true' OR decision->>'confirmationRequired' IS DISTINCT FROM 'false' THEN
  RAISE EXCEPTION 'Authoring authority unavailable' USING ERRCODE='42501'; END IF;
 INSERT INTO atlas.agent_command_invocations(authorization_id,credential_id,carrier_id,principal_id,command_key,command_version,idempotency_key,target,input,authority_snapshot,invocation_state,confirmation_required,authorized_at,execution_started_at)
 VALUES(actor.extension_id,cred,carrier,actor.principal_id,'teaching.private.course.authoring.write',1,p_request::text,target,exact_input,
  decision||jsonb_build_object('operationalAnchorId',aid,'personId',actor.person_id),'executing',false,now(),now()) RETURNING id INTO inv;
 INSERT INTO atlas.agent_command_invocation_events(invocation_id,event_kind,to_state,actor_kind,evidence)
 VALUES(inv,'command_requested','authorized','agent',decision),(inv,'execution_started','executing','service',jsonb_build_object('operation',p_operation));

 IF p_operation='course_create' THEN
  receipt:=atlas.private_course_create_operation_core_v1(actor.user_id,actor.person_id,p_request,p_payload->>'title');
  c:=(receipt->>'courseId')::uuid;
  PERFORM atlas.require_delegated_private_course_v1(c,actor.person_id,false);
 ELSIF p_operation='unit_create' THEN
  PERFORM atlas.private_course_unit_create_operation_core_v1(c,actor.user_id,actor.person_id,c,p_request,p_payload->>'kind',p_payload->>'title');
  SELECT * INTO STRICT unit_row FROM atlas.teaching_course_units WHERE course_id=c AND create_request_id=p_request;
  u:=unit_row.unit_id;
  receipt:=jsonb_build_object('contractVersion','atlas_private_course_unit_create_v1','unitId',u,'kind',unit_row.kind,'title',unit_row.title,'position',unit_row.display_position);
 ELSIF p_operation='unit_material_save' THEN
  PERFORM atlas.private_course_unit_save_operation_core_v1(c,actor.user_id,actor.person_id,p_unit,p_request,p_expected_revision,p_payload->>'text');
  SELECT * INTO STRICT revision_row FROM atlas.teaching_course_unit_revisions WHERE unit_id=p_unit AND edit_request_id=p_request;
  u:=p_unit;
  receipt:=jsonb_build_object('contractVersion','atlas_private_course_unit_save_v1','unitId',u,'revisionId',revision_row.revision_id,
   'revisionNumber',revision_row.revision_number,'textLength',char_length(revision_row.body_text));
 ELSE
  u:=p_unit;
  receipt:=atlas.private_course_management_write_core_v1(c,actor.user_id,actor.person_id,p_operation,p_unit,p_request,p_expected_revision,p_payload);
 END IF;
 IF c IS NULL OR receipt IS NULL OR jsonb_typeof(receipt)<>'object' THEN
  RAISE EXCEPTION 'Source receipt unavailable' USING ERRCODE='PT409'; END IF;
 result:=jsonb_build_object('contractVersion','atlas_private_course_authoring_write_v1','operation',p_operation,'courseId',c,'unitId',u,'requestId',p_request,'receipt',receipt);
 PERFORM atlas.complete_delegated_agent_command_service_v1(inv,true,result,NULL);
 RETURN result;
END
$body$;
REVOKE ALL ON FUNCTION public.shared_atlas_private_course_authoring_write_service_v1(text,text,uuid,uuid,uuid,integer,jsonb) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.shared_atlas_private_course_authoring_write_service_v1(text,text,uuid,uuid,uuid,integer,jsonb) TO service_role;

-- Same exact signed composition-removal mechanism for any native private
-- Course, not only SK101. No original Unit or released edition is deleted.
CREATE FUNCTION public.shared_teaching_confirm_composition_removal_self_v1(p_course uuid,p_request uuid,p_base_revision integer,p_members jsonb)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path='pg_catalog'
AS $body$
DECLARE signed_user uuid:=atlas.require_private_carrier_signed_user_v1();current_revision integer;
BEGIN
 IF p_request IS NULL OR p_base_revision IS NULL OR p_base_revision<=0 THEN
  RAISE EXCEPTION 'Exact composition request required' USING ERRCODE='22023'; END IF;
 PERFORM atlas.require_private_course_author_self_v1(p_course,true);
 SELECT coalesce(max(revision_number),0) INTO current_revision FROM atlas.teaching_course_composition_revisions WHERE course_id=p_course;
 IF current_revision<>p_base_revision THEN RAISE EXCEPTION 'Stale composition revision' USING ERRCODE='40001'; END IF;
 PERFORM atlas.validate_course_composition_v1(p_course,p_members);
 IF NOT atlas.sk101_composition_removes_members_v1(p_course,current_revision,p_members) THEN
  RAISE EXCEPTION 'Composition removal required' USING ERRCODE='22023'; END IF;
 INSERT INTO atlas.sk101_composition_removal_confirmations(course_id,request_id,base_revision,members,owner_user_id)
 VALUES(p_course,p_request,p_base_revision,p_members,signed_user) ON CONFLICT DO NOTHING;
 IF NOT EXISTS(SELECT 1 FROM atlas.sk101_composition_removal_confirmations c WHERE c.course_id=p_course AND c.request_id=p_request
  AND c.base_revision=p_base_revision AND c.members=p_members AND c.owner_user_id=signed_user)
 THEN RAISE EXCEPTION 'Replayed confirmation differs' USING ERRCODE='23505'; END IF;
END
$body$;
REVOKE ALL ON FUNCTION public.shared_teaching_confirm_composition_removal_self_v1(uuid,uuid,integer,jsonb) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.shared_teaching_confirm_composition_removal_self_v1(uuid,uuid,integer,jsonb) TO authenticated;

DO $postflight$
BEGIN
 IF EXISTS(SELECT 1 FROM authoring_extension_metadata x LEFT JOIN pg_proc p ON p.oid=x.oid WHERE x.metadata IS DISTINCT FROM to_jsonb(p)-'prosrc')
 THEN RAISE EXCEPTION 'Existing extension metadata or ACL drift'; END IF;
END
$postflight$;
COMMIT;
