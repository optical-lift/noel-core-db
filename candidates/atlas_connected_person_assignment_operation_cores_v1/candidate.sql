-- HELD SOURCE ONLY. Not a release migration or service admission.
-- Current native operation bodies are pinned; signed wrappers retain their authority boundary.
BEGIN;
DO $pin$
DECLARE r record; f oid;
BEGIN
 FOR r IN SELECT * FROM (VALUES
  ('atlas.personal_connected_task_choices_self_api_v1()','7239526c13b6d038704dadb8ddb32b84'),
  ('atlas.change_personal_task_assignment_self_api_v1(uuid,bigint,uuid,uuid[],uuid)','d3dfd40c152bc0ca1701ce2330eaa71f'),
  ('atlas.read_personal_task_assignment_self_api_v1(uuid)','49e592bf3dac1ad56b752d07c6845007'),
  ('atlas.create_connected_personal_task_initial_details_self_api_v1(text,date,uuid,uuid,text)','8b69900f20176ab80dcd0052c4bbdefb'),
  ('atlas.personal_task_ready_person_v1(uuid)','758b1be6d3e4fdd2eca42dc282baf4b8'),
  ('atlas.personal_task_connection_peers_v1(uuid)','75fc6fb4cfd943c428c823161f3e926d'),
  ('atlas.require_active_task_principal_v1()','7956e4775c8ea16c9b88a8cf200f339c'),
  ('atlas.create_atlas_task_initial_details_internal_v1(text,date,text,text)','771bf7c5ea5c73bc51eaaacfc05c2c5c'),
  ('atlas.create_atlas_task_initial_details_operation_core_v1(uuid,uuid,text,date,text,text)','ba38bce4b6c358fd2516337b2c3b51da')
 ) AS v(signature,expected_md5) LOOP
  f:=to_regprocedure(r.signature);
  IF f IS NULL OR (SELECT md5(prosrc) FROM pg_proc WHERE oid=f) IS DISTINCT FROM r.expected_md5 THEN
   RAISE EXCEPTION 'Native assignment source drift: %',r.signature; END IF;
 END LOOP;
END
$pin$;

CREATE FUNCTION atlas.personal_connected_task_choices_operation_core_v1(p_actor_user_id uuid, p_principal_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY INVOKER
 SET search_path TO ''
AS $core$
DECLARE v_principal uuid:=p_principal_id;
 v_actor uuid:=atlas.personal_task_ready_person_v1(p_actor_user_id);
 v_items jsonb;
BEGIN
 IF p_actor_user_id IS NULL OR p_principal_id IS NULL OR NOT EXISTS(
  SELECT 1 FROM atlas.principals p WHERE p.id=p_principal_id AND p.user_id=p_actor_user_id AND p.status='active'
 ) OR (SELECT count(*) FROM atlas.principals p WHERE p.user_id=p_actor_user_id AND p.status='active')<>1
 OR atlas.personal_task_ready_person_v1(p_actor_user_id) IS NULL THEN
  RAISE EXCEPTION 'Current verified Person and Principal required' USING ERRCODE='42501'; END IF;
 IF v_principal IS NULL OR v_actor IS NULL THEN
  RAISE EXCEPTION 'Signed Person required' USING ERRCODE='42501'; END IF;
 SELECT coalesce(jsonb_agg(jsonb_build_object('personId',q.peer_person_id,'name',q.peer_name)
  ORDER BY q.peer_name,q.peer_person_id),'[]'::jsonb) INTO v_items
 FROM (SELECT DISTINCT ON(peer_person_id) peer_person_id,peer_name
   FROM atlas.personal_task_connection_peers_v1(p_actor_user_id)
   ORDER BY peer_person_id,connection_id) q;
 RETURN jsonb_build_object('ok',true,'contractVersion','personal_connected_task_choices_v1',
  'actorPersonId',v_actor,'items',v_items);
END
$core$;
REVOKE ALL ON FUNCTION atlas.personal_connected_task_choices_operation_core_v1(uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION atlas.change_personal_task_assignment_operation_core_v1(p_actor_user_id uuid, p_principal_id uuid, p_task_id uuid, p_expected_revision bigint, p_primary_person_id uuid, p_participant_person_ids uuid[], p_source_action_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY INVOKER
 SET search_path TO ''
AS $core$
DECLARE
 v_principal uuid:=p_principal_id;
 v_actor uuid:=atlas.personal_task_ready_person_v1(p_actor_user_id);
 v_task atlas.task_entries%ROWTYPE;
 v_latest atlas.personal_task_assignment_revisions_v1%ROWTYPE;
 v_prior atlas.personal_task_assignment_revisions_v1%ROWTYPE;
 v_participants uuid[];v_person uuid;v_link uuid;v_connections jsonb:='{}'::jsonb;
 v_revision bigint;v_event uuid;v_idempotent boolean:=false;
BEGIN
 IF p_actor_user_id IS NULL OR p_principal_id IS NULL OR NOT EXISTS(
  SELECT 1 FROM atlas.principals p WHERE p.id=p_principal_id AND p.user_id=p_actor_user_id AND p.status='active'
 ) OR (SELECT count(*) FROM atlas.principals p WHERE p.user_id=p_actor_user_id AND p.status='active')<>1
 OR atlas.personal_task_ready_person_v1(p_actor_user_id) IS NULL THEN
  RAISE EXCEPTION 'Current verified Person and Principal required' USING ERRCODE='42501'; END IF;
 IF v_actor IS NULL OR p_task_id IS NULL OR p_source_action_id IS NULL
  OR p_expected_revision IS NULL OR p_expected_revision<0
  OR p_primary_person_id IS NULL OR p_participant_person_ids IS NULL
  OR cardinality(p_participant_person_ids)>100
  OR array_position(p_participant_person_ids,NULL) IS NOT NULL
  OR p_primary_person_id=ANY(p_participant_person_ids)
  OR (SELECT count(DISTINCT x) FROM unnest(p_participant_person_ids) x)<>cardinality(p_participant_person_ids)
 THEN RAISE EXCEPTION 'Exact original, expected revision, action and distinct roster required' USING ERRCODE='22023'; END IF;
 SELECT coalesce(array_agg(x ORDER BY x),'{}'::uuid[]) INTO v_participants
 FROM unnest(p_participant_person_ids) x;
 SELECT * INTO v_task FROM atlas.task_entries t WHERE t.id=p_task_id
   AND t.owner_user_id=p_actor_user_id AND t.principal_id=v_principal FOR UPDATE;
 IF v_task.id IS NULL THEN RAISE EXCEPTION 'Owned original unavailable' USING ERRCODE='42501'; END IF;
 IF v_task.status<>'open' OR v_task.archived_at IS NOT NULL
 OR EXISTS(SELECT 1 FROM atlas.work_items w WHERE w.source_object_type='personal_dated_task'
  AND w.source_object_id=v_task.id)
 THEN RAISE EXCEPTION 'Open untransferred original required' USING ERRCODE='23514'; END IF;
 SELECT * INTO v_latest FROM atlas.personal_task_assignment_revisions_v1
 WHERE task_id=v_task.id ORDER BY revision DESC LIMIT 1;
 v_revision:=coalesce(v_latest.revision,0);
 -- Lock each selected, accepted identity-link row, in deterministic order,
 -- and recheck after lock; disconnect uses a conflicting row update.
 FOR v_person IN SELECT DISTINCT x FROM unnest(array_prepend(p_primary_person_id,v_participants)) x
 WHERE x<>v_actor ORDER BY x
 LOOP
  SELECT q.connection_id INTO v_link FROM atlas.personal_task_connection_peers_v1(p_actor_user_id) q
   WHERE q.peer_person_id=v_person ORDER BY q.connection_id LIMIT 1;
  IF v_link IS NULL THEN RAISE EXCEPTION 'Current connection required' USING ERRCODE='42501'; END IF;
  PERFORM 1 FROM atlas.household_member_identity_links l
   WHERE l.id=v_link AND l.link_state='active' AND l.revoked_at IS NULL FOR SHARE;
  IF NOT FOUND OR NOT EXISTS(SELECT 1 FROM atlas.personal_task_connection_peers_v1(p_actor_user_id) q
    WHERE q.peer_person_id=v_person AND q.connection_id=v_link)
  THEN RAISE EXCEPTION 'Current connection required' USING ERRCODE='42501'; END IF;
  v_connections:=v_connections||jsonb_build_object(v_person::text,v_link::text);
 END LOOP;
 SELECT * INTO v_prior FROM atlas.personal_task_assignment_revisions_v1
 WHERE actor_user_id=p_actor_user_id AND action_id=p_source_action_id;
 IF v_prior.id IS NOT NULL THEN
  IF v_prior.task_id<>v_task.id OR v_prior.actor_person_id<>v_actor
   OR v_prior.actor_principal_id<>v_principal OR v_prior.revision<>p_expected_revision+1
   OR v_prior.revision<>v_revision OR v_prior.primary_person_id<>p_primary_person_id
   OR v_prior.participant_person_ids<>v_participants OR v_prior.connection_evidence<>v_connections
  THEN RAISE EXCEPTION 'Stale or conflicting assignment action' USING ERRCODE='PT409'; END IF;
  v_event:=v_prior.id;v_idempotent:=true;
 ELSE
  IF v_revision<>p_expected_revision THEN RAISE EXCEPTION 'Assignment changed; reopen original' USING ERRCODE='PT409'; END IF;
  IF coalesce(v_latest.primary_person_id,v_actor)=p_primary_person_id
   AND coalesce(v_latest.participant_person_ids,'{}'::uuid[])=v_participants
   AND coalesce(v_latest.connection_evidence,'{}'::jsonb)=v_connections
  THEN RAISE EXCEPTION 'No assignment change requested' USING ERRCODE='22023'; END IF;
  INSERT INTO atlas.personal_task_assignment_revisions_v1(
   task_id,revision,actor_user_id,actor_person_id,actor_principal_id,action_id,
   primary_person_id,participant_person_ids,connection_evidence)
  VALUES(v_task.id,v_revision+1,p_actor_user_id,v_actor,v_principal,p_source_action_id,
   p_primary_person_id,v_participants,v_connections)
  RETURNING id INTO v_event;
  v_revision:=v_revision+1;
 END IF;
 RETURN jsonb_build_object('ok',true,'contractVersion','personal_task_assignment_change_v1',
 'taskId',v_task.id,'assignmentEventId',v_event,'revision',v_revision,
 'primaryPersonId',p_primary_person_id,'participantPersonIds',to_jsonb(v_participants),
 'idempotent',v_idempotent,'oneOriginalTaskId',true,'newTaskCreated',false,
 'acceptanceRequired',false,'recipientAttested',false,'institutionalWorkChanged',false);
END
$core$;
REVOKE ALL ON FUNCTION atlas.change_personal_task_assignment_operation_core_v1(uuid,uuid,uuid,bigint,uuid,uuid[],uuid) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION atlas.read_personal_task_assignment_operation_core_v1(p_actor_user_id uuid, p_principal_id uuid, p_task_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY INVOKER
 SET search_path TO ''
AS $core$
DECLARE
 v_principal uuid:=p_principal_id;
 v_actor uuid:=atlas.personal_task_ready_person_v1(p_actor_user_id);
 v_task atlas.task_entries%ROWTYPE;
 v_assignment atlas.personal_task_assignment_revisions_v1%ROWTYPE;
 v_owner uuid;v_is_owner boolean;v_choices jsonb;v_items jsonb;v_primary uuid;
BEGIN
 IF p_actor_user_id IS NULL OR p_principal_id IS NULL OR NOT EXISTS(
  SELECT 1 FROM atlas.principals p WHERE p.id=p_principal_id AND p.user_id=p_actor_user_id AND p.status='active'
 ) OR (SELECT count(*) FROM atlas.principals p WHERE p.user_id=p_actor_user_id AND p.status='active')<>1
 OR atlas.personal_task_ready_person_v1(p_actor_user_id) IS NULL THEN
  RAISE EXCEPTION 'Current verified Person and Principal required' USING ERRCODE='42501'; END IF;
 IF v_actor IS NULL OR p_task_id IS NULL THEN
  RAISE EXCEPTION 'Exact signed Person and original required' USING ERRCODE='42501';
 END IF;
 SELECT * INTO v_task FROM atlas.task_entries t WHERE t.id=p_task_id
 AND ((t.owner_user_id=p_actor_user_id AND t.principal_id=v_principal)
   OR atlas.personal_task_assignment_recipient_current_v1(t.id,p_actor_user_id));
 IF v_task.id IS NULL OR EXISTS(SELECT 1 FROM atlas.work_items w
   WHERE w.source_object_type='personal_dated_task' AND w.source_object_id=v_task.id)
 THEN RAISE EXCEPTION 'Personal original unavailable' USING ERRCODE='42501'; END IF;
 v_is_owner:=v_task.owner_user_id=p_actor_user_id AND v_task.principal_id=v_principal;
 v_owner:=atlas.personal_task_ready_person_v1(v_task.owner_user_id);
 IF v_owner IS NULL THEN RAISE EXCEPTION 'Original owner identity unavailable' USING ERRCODE='42501'; END IF;
 SELECT * INTO v_assignment FROM atlas.personal_task_assignment_revisions_v1
 WHERE task_id=v_task.id ORDER BY revision DESC LIMIT 1;
 v_primary:=coalesce(v_assignment.primary_person_id,v_owner);
 -- Only names previously admitted on this exact original, or current
 -- owner-side choices; never expand a recipient into the owner's contacts.
 SELECT coalesce(jsonb_agg(jsonb_build_object('personId',e.id,'name',e.display_name,
   'role',CASE WHEN e.id=v_primary THEN 'responsible' ELSE 'participant' END)
   ORDER BY CASE WHEN e.id=v_primary THEN 0 ELSE 1 END,e.id),'[]'::jsonb)
 INTO v_items FROM reality.entities e
 WHERE e.entity_kind='person' AND e.identity_state='canonical'
 AND (e.id=v_primary OR e.id=ANY(coalesce(v_assignment.participant_person_ids,'{}'::uuid[])));
 IF v_is_owner THEN
  SELECT coalesce(jsonb_agg(jsonb_build_object('personId',peer_person_id,'name',peer_name)
   ORDER BY peer_name,peer_person_id),'[]'::jsonb) INTO v_choices
  FROM (SELECT DISTINCT ON(peer_person_id) peer_person_id,peer_name
    FROM atlas.personal_task_connection_peers_v1(p_actor_user_id)
    ORDER BY peer_person_id,connection_id) q;
 ELSE v_choices:='[]'::jsonb; END IF;
 RETURN jsonb_build_object('ok',true,'contractVersion','personal_task_assignment_read_v1',
 'taskId',v_task.id,'actorPersonId',v_actor,'ownerPersonId',v_owner,
 'revision',coalesce(v_assignment.revision,0),'primaryPersonId',v_primary,
 'items',v_items,'choices',v_choices,'isOriginalOwner',v_is_owner,
 'canAssign',v_is_owner AND v_task.status='open' AND v_task.archived_at IS NULL,
 'oneOriginalTaskId',true,'acceptanceRequired',false,
 'task',jsonb_build_object('id',v_task.id,'sentence',v_task.sentence,
 'dueDate',v_task.due_date,'status',v_task.status,'details',v_task.details),
 'assignedToSelf',(v_actor=v_primary OR v_actor=ANY(coalesce(v_assignment.participant_person_ids,'{}'::uuid[])))
  AND (v_is_owner OR atlas.personal_task_assignment_recipient_current_v1(v_task.id,p_actor_user_id)),
 'canWriteNotes',v_task.status='open' AND v_task.archived_at IS NULL,
 'canComplete',v_task.status='open' AND v_task.archived_at IS NULL
   AND (v_actor=v_primary OR v_actor=ANY(coalesce(v_assignment.participant_person_ids,'{}'::uuid[]))),
 'canReopen',v_task.status='done' AND v_task.archived_at IS NULL
   AND (v_actor=v_primary OR v_actor=ANY(coalesce(v_assignment.participant_person_ids,'{}'::uuid[])))
   AND (v_is_owner OR EXISTS(SELECT 1 FROM
      (SELECT e.* FROM atlas.personal_task_shared_completion_events_v1 e WHERE e.task_id=v_task.id
        ORDER BY e.recorded_at DESC,e.id DESC LIMIT 1) last_event
      WHERE last_event.after_status='done' AND last_event.actor_person_id=v_actor)),
 'canRetirePrivate',v_is_owner AND v_assignment.id IS NULL,
 'ownerName',(SELECT e.display_name FROM reality.entities e WHERE e.id=v_owner),
 'archived',v_task.archived_at IS NOT NULL);
END
$core$;
REVOKE ALL ON FUNCTION atlas.read_personal_task_assignment_operation_core_v1(uuid,uuid,uuid) FROM PUBLIC,anon,authenticated,service_role;

CREATE FUNCTION atlas.create_connected_personal_task_initial_details_operation_core_v1(p_actor_user_id uuid, p_principal_id uuid, p_sentence text, p_due_date date, p_recipient_person_id uuid, p_source_action_id uuid, p_details text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY INVOKER
 SET search_path TO ''
AS $core$
DECLARE v_principal uuid:=p_principal_id;
 v_actor uuid:=atlas.personal_task_ready_person_v1(p_actor_user_id);
 v_created jsonb;v_assignment jsonb;v_id uuid;
BEGIN
 IF p_actor_user_id IS NULL OR p_principal_id IS NULL OR NOT EXISTS(
  SELECT 1 FROM atlas.principals p WHERE p.id=p_principal_id AND p.user_id=p_actor_user_id AND p.status='active'
 ) OR (SELECT count(*) FROM atlas.principals p WHERE p.user_id=p_actor_user_id AND p.status='active')<>1
 OR atlas.personal_task_ready_person_v1(p_actor_user_id) IS NULL THEN
  RAISE EXCEPTION 'Current verified Person and Principal required' USING ERRCODE='42501'; END IF;
 IF v_principal IS NULL OR v_actor IS NULL OR p_recipient_person_id IS NULL
  OR p_recipient_person_id=v_actor OR p_source_action_id IS NULL THEN
  RAISE EXCEPTION 'Exact connected Person and action required' USING ERRCODE='22023'; END IF;
 -- Both existing writers participate in this single SQL transaction. A failed
 -- connection/assignment rolls back creation; exact retries retain both identities.
 v_created:=atlas.create_atlas_task_initial_details_operation_core_v1(p_actor_user_id,p_principal_id,p_sentence,p_due_date,
  'daily:connected:'||p_source_action_id::text,p_details);
 v_id:=(v_created->'task'->>'id')::uuid;
 IF v_created->>'ok' IS DISTINCT FROM 'true' OR v_id IS NULL THEN
  RAISE EXCEPTION 'Original creation unconfirmed' USING ERRCODE='PT409'; END IF;
 v_assignment:=atlas.change_personal_task_assignment_operation_core_v1(p_actor_user_id,p_principal_id,v_id,0,
  p_recipient_person_id,'{}'::uuid[],p_source_action_id);
 IF v_assignment->>'ok' IS DISTINCT FROM 'true' OR
  v_assignment->>'taskId' IS DISTINCT FROM v_id::text OR
  v_assignment->>'primaryPersonId' IS DISTINCT FROM p_recipient_person_id::text OR
  v_assignment->>'revision' IS DISTINCT FROM '1' THEN
  RAISE EXCEPTION 'Original assignment unconfirmed' USING ERRCODE='PT409'; END IF;
 RETURN jsonb_build_object('ok',true,'contractVersion','connected_personal_task_creation_v1',
  'task',v_created->'task','assignment',v_assignment,'oneOriginalTaskId',true,
  'acceptanceRequired',false,'institutionalWorkChanged',false);
END
$core$;
REVOKE ALL ON FUNCTION atlas.create_connected_personal_task_initial_details_operation_core_v1(uuid,uuid,text,date,uuid,uuid,text) FROM PUBLIC,anon,authenticated,service_role;

-- Signed wrappers retain original signatures, volatility, security and search path.
CREATE OR REPLACE FUNCTION atlas.personal_connected_task_choices_self_api_v1()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
 RETURN atlas.personal_connected_task_choices_operation_core_v1(auth.uid(),atlas.require_active_task_principal_v1());
END
$function$;

CREATE OR REPLACE FUNCTION atlas.change_personal_task_assignment_self_api_v1(p_task_id uuid, p_expected_revision bigint, p_primary_person_id uuid, p_participant_person_ids uuid[], p_source_action_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
 RETURN atlas.change_personal_task_assignment_operation_core_v1(auth.uid(),atlas.require_active_task_principal_v1(),p_task_id,p_expected_revision,p_primary_person_id,p_participant_person_ids,p_source_action_id);
END
$function$;

CREATE OR REPLACE FUNCTION atlas.read_personal_task_assignment_self_api_v1(p_task_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
 RETURN atlas.read_personal_task_assignment_operation_core_v1(auth.uid(),atlas.require_active_task_principal_v1(),p_task_id);
END
$function$;

CREATE OR REPLACE FUNCTION atlas.create_connected_personal_task_initial_details_self_api_v1(p_sentence text, p_due_date date, p_recipient_person_id uuid, p_source_action_id uuid, p_details text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
 RETURN atlas.create_connected_personal_task_initial_details_operation_core_v1(auth.uid(),atlas.require_active_task_principal_v1(),p_sentence,p_due_date,p_recipient_person_id,p_source_action_id,p_details);
END
$function$;
COMMIT;
