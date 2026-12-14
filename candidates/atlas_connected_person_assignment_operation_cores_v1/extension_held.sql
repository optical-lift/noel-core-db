-- HELD: only compose after candidate.sql. Not authorized for release.
-- Exact existing Household/Course grants remain valid. Existing v1 status packet is unchanged.
BEGIN;
DO $pins$
DECLARE r record;f oid;
BEGIN
 FOR r IN SELECT * FROM (VALUES
 ('atlas.operational_extension_commands_v1(text)','5d640cb37b6f6f8b0b6871325b2e2eb4'),
 ('atlas.operational_extension_peer_v1(uuid)','51cdbfb27b83d8b95967308ef7219df2'),
 ('atlas.operational_extension_current_v1(uuid,uuid,text)','105fe1037523c19ea43622126a652ee2'),
 ('public.shared_atlas_operational_extensions_status_self_v1()','f6e24c11740aaec51b439e8ed637e1cb'),
 ('atlas.operational_extension_shape_v1(atlas.delegated_agent_authorizations,uuid,text)','111558a8e3246d756e6be27367f198f2'),
 ('atlas.operational_extension_actor_service_v1(text,text,text)','1a87104a65264f36f59ad528efc2be32')
 ) v(signature,expected_md5) LOOP
  f:=to_regprocedure(r.signature);
  IF f IS NULL OR (SELECT md5(prosrc) FROM pg_proc WHERE oid=f) IS DISTINCT FROM r.expected_md5 THEN
   RAISE EXCEPTION 'Assignment extension source drift: %',r.signature; END IF;
 END LOOP;
END
$pins$;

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
 ELSE NULL::text[] END;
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
 OR atlas.operational_extension_shape_v1(e,a.id,'personal_assignments')));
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
 OR d.execution_class IS DISTINCT FROM CASE WHEN k.command IN ('personal.household.members.read','teaching.private.course.catalog','personal.assignment.people.read','personal.assignment.read','personal.assignment.sent.read') THEN 'read' ELSE 'commit' END
 OR d.confirmation_requirement IS DISTINCT FROM 'none' OR d.target_contract->>'kind' IS DISTINCT FROM 'principal'
 OR (atlas.evaluate_delegated_agent_command_target_authority_v1(e.id,k.command,1,jsonb_build_object('kind','principal','id',e.principal_id::text))->>'allowed') IS DISTINCT FROM 'true'
 OR (atlas.evaluate_delegated_agent_command_target_authority_v1(e.id,k.command,1,jsonb_build_object('kind','principal','id',e.principal_id::text))->>'confirmationRequired') IS DISTINCT FROM 'false'));
$function$;

CREATE FUNCTION public.shared_atlas_operational_extensions_status_self_v2()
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
 FOREACH group_key IN ARRAY ARRAY['household_members','private_courses','personal_assignments'] LOOP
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
 RETURN jsonb_build_object('contractVersion','atlas_operational_extensions_status_v2','anchorId',aid,'groups',groups);
EXCEPTION WHEN no_data_found OR too_many_rows THEN
 RAISE EXCEPTION 'Unique active owner connection required' USING ERRCODE='42501';
END
$function$;

REVOKE ALL ON FUNCTION public.shared_atlas_operational_extensions_status_self_v2() FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.shared_atlas_operational_extensions_status_self_v2() TO authenticated;

INSERT INTO atlas.agent_command_definitions(command_key,command_version,label,scope_kind,execution_class,confirmation_requirement,operation_class_key,capability_key,capability_version,handler_key,status,input_contract,target_contract,metadata)
SELECT v.command,1,v.label,'personal',v.class,'none',NULL,NULL,NULL,v.command||'.v1','active',
 jsonb_build_object('contractVersion','atlas_delegated_command_transport_v1','action',v.action,'additionalProperties',false),
 jsonb_build_object('kind','principal','required',jsonb_build_array()),
 jsonb_build_object('serviceFunction',v.rpc,'authority','standing_private_owner_extension_v1','receipt',v.receipt)
FROM (VALUES
 ('personal.assignment.people.read','Discover connected Persons for personal assignment','read','read','shared_atlas_personal_assignment_people_service_v1','personal_connected_task_choices_v1'),
 ('personal.assignment.create','Create and assign an original personal Task','commit','create','shared_atlas_personal_assignment_create_service_v1','connected_personal_task_creation_v1'),
 ('personal.assignment.read','Read current personal Task assignment','read','read','shared_atlas_personal_assignment_read_service_v1','personal_task_assignment_read_v1'),
 ('personal.assignment.change','Change responsibility on original personal Task','commit','update','shared_atlas_personal_assignment_change_service_v1','personal_task_assignment_change_v1'),
 ('personal.assignment.sent.read','Read sent personal original Task history','read','read','shared_atlas_personal_assignment_sent_service_v1','personal_sent_original_tasks_v1')
) v(command,label,class,action,rpc,receipt);

CREATE FUNCTION public.shared_atlas_personal_assignment_people_service_v1(p_token_hash text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='pg_catalog'
AS $body$
DECLARE actor record;
BEGIN
 SELECT * INTO STRICT actor FROM atlas.operational_extension_actor_service_v1(p_token_hash,'personal_assignments','personal.assignment.people.read');
 RETURN atlas.personal_connected_task_choices_operation_core_v1(actor.user_id,actor.principal_id);
END
$body$;
REVOKE ALL ON FUNCTION public.shared_atlas_personal_assignment_people_service_v1(text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.shared_atlas_personal_assignment_people_service_v1(text) TO service_role;

CREATE FUNCTION public.shared_atlas_personal_assignment_create_service_v1(p_token_hash text,p_sentence text,p_due_date date,p_recipient_person_id uuid,p_source_action_id uuid,p_details text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='pg_catalog'
AS $body$
DECLARE actor record;
BEGIN
 SELECT * INTO STRICT actor FROM atlas.operational_extension_actor_service_v1(p_token_hash,'personal_assignments','personal.assignment.create');
 RETURN atlas.create_connected_personal_task_initial_details_operation_core_v1(actor.user_id,actor.principal_id,p_sentence,p_due_date,p_recipient_person_id,p_source_action_id,p_details);
END
$body$;
REVOKE ALL ON FUNCTION public.shared_atlas_personal_assignment_create_service_v1(text,text,date,uuid,uuid,text) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.shared_atlas_personal_assignment_create_service_v1(text,text,date,uuid,uuid,text) TO service_role;

CREATE FUNCTION public.shared_atlas_personal_assignment_read_service_v1(p_token_hash text,p_task_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='pg_catalog'
AS $body$
DECLARE actor record;
BEGIN
 SELECT * INTO STRICT actor FROM atlas.operational_extension_actor_service_v1(p_token_hash,'personal_assignments','personal.assignment.read');
 RETURN atlas.read_personal_task_assignment_operation_core_v1(actor.user_id,actor.principal_id,p_task_id);
END
$body$;
REVOKE ALL ON FUNCTION public.shared_atlas_personal_assignment_read_service_v1(text,uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.shared_atlas_personal_assignment_read_service_v1(text,uuid) TO service_role;

CREATE FUNCTION public.shared_atlas_personal_assignment_change_service_v1(p_token_hash text,p_task_id uuid,p_expected_revision bigint,p_primary_person_id uuid,p_participant_person_ids uuid[],p_source_action_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='pg_catalog'
AS $body$
DECLARE actor record;
BEGIN
 SELECT * INTO STRICT actor FROM atlas.operational_extension_actor_service_v1(p_token_hash,'personal_assignments','personal.assignment.change');
 RETURN atlas.change_personal_task_assignment_operation_core_v1(actor.user_id,actor.principal_id,p_task_id,p_expected_revision,p_primary_person_id,p_participant_person_ids,p_source_action_id);
END
$body$;
REVOKE ALL ON FUNCTION public.shared_atlas_personal_assignment_change_service_v1(text,uuid,bigint,uuid,uuid[],uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.shared_atlas_personal_assignment_change_service_v1(text,uuid,bigint,uuid,uuid[],uuid) TO service_role;

CREATE FUNCTION public.shared_atlas_personal_assignment_sent_service_v1(p_token_hash text,p_limit integer,p_before_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='pg_catalog'
AS $body$
DECLARE actor record;
BEGIN
 SELECT * INTO STRICT actor FROM atlas.operational_extension_actor_service_v1(p_token_hash,'personal_assignments','personal.assignment.sent.read');
 RETURN atlas.personal_sent_original_tasks_operation_core_v1(actor.user_id,actor.principal_id,p_limit,p_before_id);
END
$body$;
REVOKE ALL ON FUNCTION public.shared_atlas_personal_assignment_sent_service_v1(text,integer,uuid) FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION public.shared_atlas_personal_assignment_sent_service_v1(text,integer,uuid) TO service_role;

COMMIT;
