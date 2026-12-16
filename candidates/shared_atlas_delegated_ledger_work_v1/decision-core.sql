CREATE OR REPLACE FUNCTION atlas.decide_ledger_work_intake_root_operation_core_v1(p_actor_user_id uuid,p_actor_principal_id uuid,p_intake_id uuid, p_decision text, p_expected_revision integer, p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE intake atlas.ledger_work_intakes%rowtype;root_principal uuid;
 reason text:=nullif(btrim(coalesce(p_reason,'')),'');
BEGIN
 IF p_decision NOT IN ('accepted_for_ledger','needs_details')
   OR p_expected_revision IS NULL OR reason IS NULL OR length(reason)>1000
 THEN RAISE EXCEPTION 'Unsupported decision, revision or reason' USING errcode='22023';END IF;
 SELECT * INTO intake FROM atlas.ledger_work_intakes WHERE id=p_intake_id FOR UPDATE;
 IF intake.id IS NULL THEN RAISE EXCEPTION 'Intake unavailable' USING errcode='42501';END IF;
 PERFORM 1 FROM atlas.operational_ledger_work_context_v1(p_actor_user_id,p_actor_principal_id,intake.ledger_id) c
 WHERE c.organization_id=intake.organization_id;
 IF NOT FOUND THEN RAISE EXCEPTION 'Exact root required' USING errcode='42501';END IF;
 root_principal:=p_actor_principal_id;
 IF intake.revision<>p_expected_revision OR intake.review_state NOT IN ('submitted','needs_details')
 THEN RAISE EXCEPTION 'Stale Work review' USING errcode='40001';END IF;
 IF NOT EXISTS(SELECT 1 FROM atlas.work_items w WHERE w.id=intake.work_item_id AND w.work_state='open')
 THEN RAISE EXCEPTION 'Original Work not open' USING errcode='23514';END IF;
 UPDATE atlas.ledger_work_intakes SET review_state=p_decision,
   revision=revision+1,reviewed_by_principal_id=root_principal,
   reviewed_at=now(),updated_at=now() WHERE id=intake.id RETURNING * INTO intake;
 INSERT INTO atlas.ledger_work_intake_decisions(intake_id,reviewer_principal_id,
   decision,reason,revision)
 VALUES(intake.id,root_principal,p_decision,reason,intake.revision);
 RETURN jsonb_build_object('ok',true,'contractVersion','ledger_work_intake_decision_v1',
   'intakeId',intake.id,'workItemId',intake.work_item_id,'ledgerId',intake.ledger_id,
   'reviewState',intake.review_state,'revision',intake.revision,
   'personWorkAssignmentCreated',false,'personalTodayChanged',false);
END;
$function$;
REVOKE ALL ON FUNCTION atlas.decide_ledger_work_intake_root_operation_core_v1(uuid,uuid,uuid,text,integer,text) FROM PUBLIC,anon,authenticated,service_role;
