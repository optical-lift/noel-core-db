BEGIN;
-- Personal scope is the actual Person, never a fabricated institution.
ALTER TABLE titus.radio_completed_production_intakes_v1
 ALTER COLUMN ledger_id DROP NOT NULL,
 ALTER COLUMN institution_id DROP NOT NULL,
 ALTER COLUMN responsibility_id DROP NOT NULL,
 ADD CONSTRAINT radio_completed_intake_scope_v1 CHECK (
 (ledger_id IS NULL AND institution_id IS NULL AND responsibility_id IS NULL) OR
 (ledger_id IS NOT NULL AND institution_id IS NOT NULL AND responsibility_id IS NOT NULL));
-- The independent callback already records the exact Person and signed
-- session; a personal act has no institutional responsibility relation.
ALTER TABLE titus.radio_completed_intake_asset_receipts_v1
 ALTER COLUMN authority_relation_id DROP NOT NULL;

CREATE OR REPLACE FUNCTION titus.require_radio_completed_intake_self_v1(p_ledger_id uuid)
RETURNS jsonb LANGUAGE plpgsql VOLATILE SET search_path TO pg_catalog AS $standing$
DECLARE v_standing jsonb; v_relation uuid; v_actor uuid; v_institution uuid; v_resolved uuid;
BEGIN
 IF auth.uid() IS NULL THEN RAISE EXCEPTION 'signed producer required' USING ERRCODE='42501'; END IF;
 IF p_ledger_id IS NULL THEN
  PERFORM titus.require_completed_intake_session_v1();
  v_actor:=atlas.current_person_for_private_course_v1();
  IF NOT EXISTS(SELECT 1 FROM titus.personal_accounts_v1 a JOIN reality.entities e ON e.id=a.person_id
    WHERE a.person_id=v_actor AND e.entity_kind='person' AND e.identity_state='canonical')
  THEN RAISE EXCEPTION 'current personal Titus account required' USING ERRCODE='42501'; END IF;
  RETURN jsonb_build_object('personId',v_actor,'institutionId',NULL,'responsibilityId',NULL);
 END IF;
 v_standing:=titus.require_radio_operator_self_v1(p_ledger_id,'stage_edition');
 v_relation:=(v_standing->>'responsibilityId')::uuid;
 v_actor:=(v_standing->>'personId')::uuid;
 v_institution:=(v_standing->>'institutionId')::uuid;
 PERFORM 1 FROM reality.responsibility_relations r WHERE r.id=v_relation
 AND r.carrier_person_entity_id=v_actor AND r.jurisdiction_entity_id=v_institution
 AND r.relation_state='active' AND r.ended_at IS NULL
 AND 'bind_production_source'=ANY(r.permitted_operations) FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'current production source responsibility required' USING ERRCODE='42501'; END IF;
 v_resolved:=reality.resolve_responsibility_relation_v1(v_actor,'institution_publication_management',
  'bind_production_source','entity',v_institution,NULL,jsonb_build_object('ledgerId',p_ledger_id::text));
 IF v_resolved IS DISTINCT FROM v_relation
 THEN RAISE EXCEPTION 'exact production source responsibility required' USING ERRCODE='42501'; END IF;
 RETURN v_standing;
END $standing$;

CREATE OR REPLACE FUNCTION titus.radio_completed_intake_current_self_v1(p_intake_id uuid)
RETURNS titus.radio_completed_production_intakes_v1
LANGUAGE plpgsql VOLATILE SET search_path TO pg_catalog AS $current$
DECLARE v_intake titus.radio_completed_production_intakes_v1%ROWTYPE; v_context jsonb;
BEGIN
 SELECT * INTO v_intake FROM titus.radio_completed_production_intakes_v1 i
 WHERE i.intake_id=p_intake_id AND i.auth_user_id=auth.uid();
 IF v_intake.intake_id IS NULL THEN RAISE EXCEPTION 'private intake unavailable' USING ERRCODE='42501'; END IF;
 IF v_intake.ledger_id IS NULL THEN
  v_context:=titus.require_radio_completed_intake_self_v1(NULL);
  IF (v_context->>'personId')::uuid IS DISTINCT FROM v_intake.actor_id
   OR v_intake.institution_id IS NOT NULL OR v_intake.responsibility_id IS NOT NULL
   OR NOT EXISTS(SELECT 1 FROM transcript_core.workspace_memberships m
    WHERE m.workspace_id=v_intake.workspace_id AND m.user_id=auth.uid() AND m.role IN ('owner','editor'))
  THEN RAISE EXCEPTION 'current personal intake authority required' USING ERRCODE='42501'; END IF;
  RETURN v_intake;
 END IF;
 v_context:=titus.require_current_account_context_self_v1('institution',v_intake.ledger_id);
 IF (v_context->>'personId')::uuid IS DISTINCT FROM v_intake.actor_id
 OR (v_context->>'institutionId')::uuid IS DISTINCT FROM v_intake.institution_id
 OR NOT EXISTS(SELECT 1 FROM transcript_core.workspace_memberships m
   WHERE m.workspace_id=v_intake.workspace_id AND m.user_id=auth.uid() AND m.role IN ('owner','editor'))
 OR NOT EXISTS(SELECT 1 FROM reality.responsibility_relations r
   WHERE r.id=v_intake.responsibility_id AND r.carrier_person_entity_id=v_intake.actor_id
    AND r.responsibility_key='institution_publication_management' AND r.jurisdiction_kind='entity'
    AND r.jurisdiction_entity_id=v_intake.institution_id AND r.jurisdiction_domain IS NULL
    AND r.scope=jsonb_build_object('ledgerId',v_intake.ledger_id::text)
    AND r.relation_state='active' AND r.ended_at IS NULL AND r.began_at<=clock_timestamp()
    AND r.permitted_operations @> ARRAY['stage_edition','bind_production_source']::text[])
 OR reality.resolve_responsibility_relation_v1(v_intake.actor_id,'institution_publication_management',
   'stage_edition','entity',v_intake.institution_id,NULL,jsonb_build_object('ledgerId',v_intake.ledger_id::text))
   IS DISTINCT FROM v_intake.responsibility_id
 OR reality.resolve_responsibility_relation_v1(v_intake.actor_id,'institution_publication_management',
   'bind_production_source','entity',v_intake.institution_id,NULL,jsonb_build_object('ledgerId',v_intake.ledger_id::text))
   IS DISTINCT FROM v_intake.responsibility_id
 THEN RAISE EXCEPTION 'current private intake authority required' USING ERRCODE='42501'; END IF;
 RETURN v_intake;
END $current$;

CREATE OR REPLACE FUNCTION titus.radio_completed_intake_receipt_v1(p_intake_id uuid)
RETURNS jsonb LANGUAGE sql VOLATILE SET search_path TO pg_catalog AS $receipt$
 SELECT jsonb_build_object('contractVersion','titus_completed_production_intake_v1',
  'intakeId',i.intake_id,'ledgerId',i.ledger_id,'personId',i.actor_id,'producerId',coalesce(i.institution_id,i.actor_id),
  'workspaceId',i.workspace_id,'title',i.title,'requestId',i.request_id,
  'publicationApproved',false,'slots',coalesce((
   SELECT jsonb_agg(jsonb_build_object('slotId',s.slot_id,'role',s.asset_role,'ordinal',s.ordinal,
     'name',s.original_filename,'mimeType',s.mime_type,'byteSize',s.byte_size,
     'sha256',s.expected_sha256,'stored',EXISTS(SELECT 1 FROM storage.objects o
       WHERE o.bucket_id='transcript-core-completed-productions' AND o.name=s.storage_path))
    ORDER BY s.asset_role,s.ordinal)
   FROM titus.radio_completed_production_intake_slots_v1 s WHERE s.intake_id=i.intake_id),'[]'::jsonb))
 FROM titus.radio_completed_production_intakes_v1 i WHERE i.intake_id=p_intake_id
$receipt$;

CREATE OR REPLACE FUNCTION public.titus_radio_prepare_completed_intake_self_api_v1(
 p_ledger_id uuid,p_request_id uuid,p_title text,p_manifest jsonb
) RETURNS jsonb LANGUAGE plpgsql VOLATILE SECURITY DEFINER SET search_path TO pg_catalog AS $prepare$
DECLARE v_standing jsonb; v_intake titus.radio_completed_production_intakes_v1%ROWTYPE;
 v_intake_id uuid; v_workspace_id uuid; v_slot uuid; v_file jsonb;
 v_actor uuid; v_relation uuid;
BEGIN
 IF p_request_id IS NULL OR p_title IS NULL OR p_title<>btrim(p_title)
 OR length(p_title) NOT BETWEEN 1 AND 240 OR p_title~'[[:cntrl:]]'
 THEN RAISE EXCEPTION 'exact completed production intake intent required' USING ERRCODE='22023'; END IF;
 PERFORM titus.validate_radio_completed_intake_manifest_v1(p_manifest);
 v_standing:=titus.require_radio_completed_intake_self_v1(p_ledger_id);
 v_actor:=(v_standing->>'personId')::uuid; v_relation:=(v_standing->>'responsibilityId')::uuid;
 -- Serialize retry creation by signed Person, without changing original identity.
 PERFORM 1 FROM reality.entities e WHERE e.id=v_actor FOR UPDATE;
 SELECT * INTO v_intake FROM titus.radio_completed_production_intakes_v1 i
 WHERE i.actor_id=v_actor AND i.request_id=p_request_id;
 IF v_intake.intake_id IS NOT NULL THEN
  IF (v_intake.ledger_id,v_intake.auth_user_id,v_intake.responsibility_id,v_intake.title,v_intake.original_manifest)
   IS DISTINCT FROM (p_ledger_id,auth.uid(),v_relation,p_title,p_manifest)
  THEN RAISE EXCEPTION 'conflicting completed intake request' USING ERRCODE='23505'; END IF;
  PERFORM titus.radio_completed_intake_current_self_v1(v_intake.intake_id);
  RETURN titus.radio_completed_intake_receipt_v1(v_intake.intake_id);
 END IF;
 v_workspace_id:=public.transcript_core_create_workspace(p_title);
 INSERT INTO titus.radio_completed_production_intakes_v1(
  ledger_id,institution_id,actor_id,auth_user_id,responsibility_id,workspace_id,request_id,title,original_manifest)
 VALUES(p_ledger_id,(v_standing->>'institutionId')::uuid,v_actor,auth.uid(),v_relation,
  v_workspace_id,p_request_id,p_title,p_manifest) RETURNING intake_id INTO v_intake_id;
 FOR v_file IN SELECT value FROM jsonb_array_elements(p_manifest) LOOP
  v_slot:=gen_random_uuid();
  INSERT INTO titus.radio_completed_production_intake_slots_v1(
   slot_id,intake_id,asset_role,ordinal,original_filename,mime_type,byte_size,expected_sha256,storage_path)
  VALUES(v_slot,v_intake_id,v_file->>'role',(v_file->>'ordinal')::integer,v_file->>'name',
   v_file->>'mimeType',(v_file->>'byteSize')::bigint,v_file->>'sha256',
   v_workspace_id::text||'/completed-intake/'||v_intake_id::text||'/'||v_slot::text);
 END LOOP;
 RETURN titus.radio_completed_intake_receipt_v1(v_intake_id);
END $prepare$;

-- Existing verification callback, signed snapshot, exact native asset
-- registry, private Storage policy and preview use the same current guard.
-- No new Storage bucket, object route, callback credential or write grant.
-- Binding/publication is intentionally not enabled by this intake increment.
COMMIT;
