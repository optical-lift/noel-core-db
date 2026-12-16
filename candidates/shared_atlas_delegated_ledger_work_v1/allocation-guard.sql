-- HELD development source. Exact actor proof at the native allocation trigger.
-- The signed branch is retained; a service request carries only its already
-- admitted operational anchor and exact Work coordinates in transaction state.
BEGIN;
CREATE FUNCTION atlas.operational_ledger_work_trigger_authority_v1(
 p_organization_id uuid,p_ledger_id uuid,p_work_item_id uuid,
 p_sender_person_id uuid,p_recipient_person_id uuid,p_source_action text)
RETURNS boolean LANGUAGE plpgsql VOLATILE SECURITY INVOKER SET search_path='pg_catalog'
AS $body$
DECLARE raw text;context jsonb;v_token_hash text;grant_id uuid;g atlas.delegated_agent_authorizations%ROWTYPE;
 anchor_id uuid;credential atlas.delegated_agent_credentials%ROWTYPE;actor record;
BEGIN
 IF auth.uid() IS NOT NULL THEN RETURN false; END IF;
 raw:=current_setting('atlas.delegated_ledger_work_context',true);
 IF raw IS NULL OR length(raw)>1000 THEN RETURN false; END IF;
 BEGIN context:=raw::jsonb; EXCEPTION WHEN OTHERS THEN RETURN false; END;
 IF jsonb_typeof(context)<>'object' OR
  (SELECT array_agg(key ORDER BY key) FROM jsonb_object_keys(context) key)
   IS DISTINCT FROM ARRAY['authorizationId','command','recipientPersonId',
    'requestId','tokenHash','workItemId']::text[]
 OR context->>'authorizationId' !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
 OR context->>'workItemId' IS DISTINCT FROM p_work_item_id::text
 OR context->>'recipientPersonId' IS DISTINCT FROM p_recipient_person_id::text
 OR context->>'requestId' !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
 OR context->>'command' NOT IN ('ledger.work.create','ledger.work.reassign')
 OR context->>'tokenHash' !~ '^[0-9a-f]{64}$'
 THEN RETURN false; END IF;
 IF p_source_action IS DISTINCT FROM (CASE WHEN context->>'command'='ledger.work.create'
  AND p_source_action LIKE 'composer:%'
  THEN 'composer:'||(context->>'requestId') ELSE context->>'requestId' END)
 THEN RETURN false; END IF;
 v_token_hash:=context->>'tokenHash';grant_id:=(context->>'authorizationId')::uuid;
 SELECT * INTO g FROM atlas.delegated_agent_authorizations WHERE id=grant_id;
 IF g.id IS NULL OR g.ledger_id IS DISTINCT FROM p_ledger_id
 OR g.scope->>'operationalAnchorId' !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
 THEN RETURN false; END IF;
 anchor_id:=(g.scope->>'operationalAnchorId')::uuid;
 SELECT * INTO credential FROM atlas.delegated_agent_credentials c
 WHERE c.token_hash=v_token_hash AND c.authorization_id=anchor_id
 AND c.credential_state='active' AND c.begins_at<=clock_timestamp()
 AND c.expires_at IS NULL
 AND c.metadata->>'operationalConnectionCredentialV1'='true';
 IF credential.id IS NULL OR NOT atlas.operational_ledger_work_grant_current_v1(g.id,anchor_id)
 THEN RETURN false; END IF;
 SELECT * INTO STRICT actor FROM atlas.operational_ledger_work_context_v1(
  g.created_by_user_id,g.principal_id,p_ledger_id);
 IF actor.organization_id IS DISTINCT FROM p_organization_id
 OR actor.person_id IS DISTINCT FROM p_sender_person_id
 OR NOT atlas.person_has_native_ledger_connection_v1(
  p_organization_id,p_ledger_id,p_recipient_person_id)
 THEN RETURN false; END IF;
 RETURN true;
EXCEPTION WHEN OTHERS THEN RETURN false;
END
$body$;
REVOKE ALL ON FUNCTION atlas.operational_ledger_work_trigger_authority_v1(uuid,uuid,uuid,uuid,uuid,text)
 FROM PUBLIC,anon,authenticated,service_role;

DO $patch$
DECLARE oid_value regprocedure:='atlas.guard_work_allocation_responsibility_establishment_v2()'::regprocedure;
 source text;body text;before_meta jsonb;after_meta jsonb;
 intake_old text;intake_new text;direct_root_old text;direct_root_new text;
 direct_sender_old text;direct_sender_new text;
BEGIN
 IF (SELECT md5(prosrc) FROM pg_proc WHERE oid=oid_value)
  IS DISTINCT FROM '411b87c710cee0e49ddbae84bf95e3f2'
 THEN RAISE EXCEPTION 'Effective allocation trigger source drift'; END IF;
 SELECT pg_get_functiondef(oid_value),prosrc,to_jsonb(p)-'prosrc'
 INTO source,body,before_meta FROM pg_proc p WHERE p.oid=oid_value;
 intake_old:='if atlas.current_person_id_v1() is distinct from (v_basis->>''senderPersonId'')::uuid
       or atlas.native_intake_responsibility_owner_context_v1(
          new.organization_id,(v_basis->>''nativeLedgerId'')::uuid,new.work_item_id)
          is distinct from (v_basis->>''senderPersonId'')::uuid';
 intake_new:='if NOT ((auth.uid() IS NOT NULL
       AND atlas.current_person_id_v1() is not distinct from (v_basis->>''senderPersonId'')::uuid
       AND atlas.native_intake_responsibility_owner_context_v1(
          new.organization_id,(v_basis->>''nativeLedgerId'')::uuid,new.work_item_id)
          is not distinct from (v_basis->>''senderPersonId'')::uuid)
      OR (auth.uid() IS NULL AND atlas.operational_ledger_work_trigger_authority_v1(
          new.organization_id,(v_basis->>''nativeLedgerId'')::uuid,new.work_item_id,
          (v_basis->>''senderPersonId'')::uuid,new.assignee_canonical_person_id,
          v_basis->>''sourceActionId'')))';
 direct_root_old:='IF NOT EXISTS (SELECT 1 FROM atlas.capability_root_authority_context_self_v1((v_basis->>''nativeLedgerId'')::uuid))';
 direct_root_new:='IF auth.uid() IS NOT NULL AND NOT EXISTS (SELECT 1 FROM atlas.capability_root_authority_context_self_v1((v_basis->>''nativeLedgerId'')::uuid))';
 direct_sender_old:='if atlas.current_person_id_v1() is distinct from (v_basis->>''senderPersonId'')::uuid
      or not atlas.person_has_native_ledger_connection_v1(';
 direct_sender_new:='if ((auth.uid() IS NOT NULL AND atlas.current_person_id_v1() is distinct from (v_basis->>''senderPersonId'')::uuid)
      OR (auth.uid() IS NULL AND NOT atlas.operational_ledger_work_trigger_authority_v1(
        new.organization_id,(v_basis->>''nativeLedgerId'')::uuid,new.work_item_id,
        (v_basis->>''senderPersonId'')::uuid,new.assignee_canonical_person_id,
        (SELECT w.metadata->>''sourceActionId'' FROM atlas.work_items w WHERE w.id=new.work_item_id))))
      or not atlas.person_has_native_ledger_connection_v1(';
 IF (length(body)-length(replace(body,intake_old,'')))/length(intake_old)<>1
 OR (length(body)-length(replace(body,direct_root_old,'')))/length(direct_root_old)<>1
 OR (length(body)-length(replace(body,direct_sender_old,'')))/length(direct_sender_old)<>1
 THEN RAISE EXCEPTION 'Allocation guard insertion points changed'; END IF;
 source:=replace(replace(replace(source,intake_old,intake_new),
  direct_root_old,direct_root_new),direct_sender_old,direct_sender_new);
 body:=replace(replace(replace(body,intake_old,intake_new),
  direct_root_old,direct_root_new),direct_sender_old,direct_sender_new);
 EXECUTE source;
 SELECT to_jsonb(p)-'prosrc' INTO after_meta FROM pg_proc p WHERE p.oid=oid_value;
 IF after_meta IS DISTINCT FROM before_meta OR
  (SELECT prosrc FROM pg_proc WHERE oid=oid_value) IS DISTINCT FROM body
 THEN RAISE EXCEPTION 'Allocation trigger wrapper metadata or source changed'; END IF;
END
$patch$;
COMMIT;
