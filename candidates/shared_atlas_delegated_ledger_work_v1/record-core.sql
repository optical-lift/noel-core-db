CREATE OR REPLACE FUNCTION atlas.record_ledger_work_operation_core_v1(p_actor_user_id uuid,p_actor_principal_id uuid,p_ledger_id uuid, p_title text, p_attention_date_proposal date, p_source_action_id text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE receipt jsonb; decision jsonb; governor uuid;
BEGIN
 receipt:=atlas.submit_ledger_work_operation_core_v1(p_actor_user_id,p_actor_principal_id,p_ledger_id,p_title,p_attention_date_proposal,p_source_action_id);
 IF receipt->>'createdNow'='true' AND receipt->>'reviewState'='submitted' THEN
   governor:=p_actor_principal_id;
   IF governor IS NOT NULL THEN
     decision:=atlas.decide_ledger_work_intake_root_operation_core_v1(p_actor_user_id,p_actor_principal_id,(receipt->>'intakeId')::uuid,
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
$function$;
REVOKE ALL ON FUNCTION atlas.record_ledger_work_operation_core_v1(uuid,uuid,uuid,text,date,text) FROM PUBLIC,anon,authenticated,service_role;
