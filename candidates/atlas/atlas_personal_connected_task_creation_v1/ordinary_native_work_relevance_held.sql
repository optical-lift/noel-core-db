-- HELD source-only candidate, not a generated migration.
-- Existing Work author source: 20261119053014 / b3b0665e0bdbc535e523a48a0a7983bf8cb26bfe.
-- One existing owner-attestation writer; no new authority, table, RPC or consent.
-- Refuse source drift. Preserve all prior participant and existing Work history.
BEGIN;
DO $patch$
DECLARE
  target oid:=to_regprocedure('atlas.record_ledger_work_self_api_v2(uuid,text,date,text)');
  original_body text:=$original$
DECLARE receipt jsonb; decision jsonb; governor uuid;
BEGIN
 receipt:=atlas.submit_ledger_work_self_api_v1(p_ledger_id,p_title,p_attention_date_proposal,p_source_action_id);
 IF receipt->>'createdNow'='true' AND receipt->>'reviewState'='submitted' THEN
   BEGIN
     SELECT c.principal_id INTO governor FROM atlas.capability_root_authority_context_self_v1(p_ledger_id) c
       WHERE c.person_id=atlas.current_person_id_v1() AND c.principal_id=atlas.current_principal_id_v1();
   EXCEPTION WHEN insufficient_privilege THEN governor:=NULL;
   END;
   IF governor IS NOT NULL THEN
     decision:=atlas.decide_ledger_work_intake_root_self_api_v1((receipt->>'intakeId')::uuid,
        'accepted_for_ledger',0,'Work established by its current Ledger governor.');
     IF decision->>'reviewState' IS DISTINCT FROM 'accepted_for_ledger'
       OR decision->>'workItemId' IS DISTINCT FROM receipt->>'workItemId'
       OR decision->>'ledgerId' IS DISTINCT FROM p_ledger_id::text
     THEN RAISE EXCEPTION 'Exact governing decision not confirmed' USING errcode='23514';END IF;
     receipt:=receipt||jsonb_build_object('reviewState','accepted_for_ledger','notificationKind',null);
   END IF;
 END IF;
 RETURN receipt||jsonb_build_object('contractVersion','ledger_work_record_v2');
END;
$original$;
  next_body text:=$next$
DECLARE receipt jsonb; decision jsonb; governor uuid;
        original_intake atlas.ledger_work_intakes%ROWTYPE;
        attesting_owner uuid; relevance_receipt jsonb;
BEGIN
 receipt:=atlas.submit_ledger_work_self_api_v1(p_ledger_id,p_title,p_attention_date_proposal,p_source_action_id);
 IF receipt->>'createdNow'='true' AND receipt->>'reviewState'='submitted' THEN
   BEGIN
     SELECT c.principal_id INTO governor FROM atlas.capability_root_authority_context_self_v1(p_ledger_id) c
       WHERE c.person_id=atlas.current_person_id_v1() AND c.principal_id=atlas.current_principal_id_v1();
   EXCEPTION WHEN insufficient_privilege THEN governor:=NULL;
   END;
   IF governor IS NOT NULL THEN
     decision:=atlas.decide_ledger_work_intake_root_self_api_v1((receipt->>'intakeId')::uuid,
        'accepted_for_ledger',0,'Work established by its current Ledger governor.');
     IF decision->>'reviewState' IS DISTINCT FROM 'accepted_for_ledger'
       OR decision->>'workItemId' IS DISTINCT FROM receipt->>'workItemId'
       OR decision->>'ledgerId' IS DISTINCT FROM p_ledger_id::text
     THEN RAISE EXCEPTION 'Exact governing decision not confirmed' USING errcode='23514';END IF;
     -- This explicit signed recording action establishes Work in the exact
     -- Ledger; it is neither recipient consent nor a physical performance.
     -- Preserve participant evidence. Use the existing owner-attestation
     -- operation only when its independently stronger authority also holds.
     SELECT i.* INTO original_intake
       FROM atlas.ledger_work_intakes i JOIN atlas.work_items w
         ON w.id=i.work_item_id AND w.organization_id=i.organization_id
        AND w.source_object_type='ledger_work_intake'
        AND w.source_object_id=i.id
        AND w.work_state='open'
        AND w.result_contract_key='ordinary_company_work_worker_attestation_v1'
       WHERE i.id=(receipt->>'intakeId')::uuid
         AND i.work_item_id=(receipt->>'workItemId')::uuid
         AND i.ledger_id=p_ledger_id
         AND i.submitted_by_person_id=atlas.current_person_id_v1()
         AND i.review_state='accepted_for_ledger';
     IF NOT FOUND THEN
       RAISE EXCEPTION 'Exact newly recorded native intake unavailable' USING errcode='23514';
     END IF;
     BEGIN
       attesting_owner:=atlas.company_work_native_ledger_owner_self_v1(
         original_intake.organization_id,p_ledger_id);
     EXCEPTION WHEN insufficient_privilege THEN
       -- A current Ledger root is not automatically the institutional owner.
       -- Retain its existing creation semantics, without adding owner evidence.
       attesting_owner:=NULL;
     END;
     IF attesting_owner IS NOT NULL THEN
       IF attesting_owner IS DISTINCT FROM original_intake.submitted_by_person_id THEN
         RAISE EXCEPTION 'Owner attestation actor differs from original author' USING errcode='42501';
       END IF;
       relevance_receipt:=atlas.establish_company_work_native_ledger_relevance_self_api_v1(
         original_intake.work_item_id,p_ledger_id,
         jsonb_build_object('evidenceClass','owner_attestation',
           'sourceRef','atlas.ledger_work_intakes:'||original_intake.id::text,
           'reason','Signed current institutional and Ledger governor explicitly recorded this new original Work.'));
       IF relevance_receipt->>'workItemId' IS DISTINCT FROM original_intake.work_item_id::text
         OR relevance_receipt->>'ledgerId' IS DISTINCT FROM p_ledger_id::text
         OR relevance_receipt->>'evidenceKind' IS DISTINCT FROM 'owner_attested'
         OR relevance_receipt->>'isSourceVerified' IS DISTINCT FROM 'false'
         OR nullif(relevance_receipt->>'attributionId','') IS NULL
       THEN RAISE EXCEPTION 'Exact owner relevance evidence not confirmed' USING errcode='23514'; END IF;
     END IF;
     receipt:=receipt||jsonb_build_object('reviewState','accepted_for_ledger','notificationKind',null);
   END IF;
 END IF;
 RETURN receipt||jsonb_build_object('contractVersion','ledger_work_record_v2');
END;
$next$;
  definition text;
  before_acl aclitem[];
BEGIN
  IF target IS NULL OR (SELECT prosrc FROM pg_proc WHERE oid=target) IS DISTINCT FROM original_body THEN
    RAISE EXCEPTION 'Native Work record source drift; review current source before changing it';
  END IF;
  IF NOT EXISTS(SELECT 1 FROM pg_proc WHERE oid=target AND prosecdef
    AND prorettype='jsonb'::regtype AND proconfig=ARRAY['search_path=""']::text[]) THEN
    RAISE EXCEPTION 'Native Work record security contract drift';
  END IF;
  IF to_regprocedure('atlas.company_work_native_ledger_owner_self_v1(uuid,uuid)') IS NULL
    OR to_regprocedure('atlas.establish_company_work_native_ledger_relevance_self_api_v1(uuid,uuid,jsonb)') IS NULL
  THEN RAISE EXCEPTION 'Existing owner evidence authority unavailable'; END IF;
  SELECT proacl INTO before_acl FROM pg_proc WHERE oid=target;
  definition:=pg_get_functiondef(target);
  IF length(definition)-length(replace(definition,original_body,''))<>length(original_body) THEN
    RAISE EXCEPTION 'Exact native Work record body anchor drift';
  END IF;
  EXECUTE replace(definition,original_body,next_body);
  IF (SELECT prosrc FROM pg_proc WHERE oid=target) IS DISTINCT FROM next_body
    OR (SELECT proacl FROM pg_proc WHERE oid=target) IS DISTINCT FROM before_acl
  THEN RAISE EXCEPTION 'Native Work source or ACL readback mismatch'; END IF;
END
$patch$;
COMMIT;
