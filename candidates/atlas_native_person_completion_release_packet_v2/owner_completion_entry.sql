-- Review only. One authority-specific entry to the existing Result writer
-- and common Work lifecycle. No direct terminal-state UPDATE.
CREATE FUNCTION atlas.record_native_original_work_done_owner_self_api_v1(
 p_organization_id uuid,p_ledger_id uuid,p_work_item_id uuid,
 p_expected_allocation_id uuid,p_source_action_id text,
 p_note text DEFAULT NULL,p_occurrence_id uuid DEFAULT NULL
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $owner_done$
DECLARE
 v_actor uuid:=atlas.current_person_id_v1();
 v_action text:=nullif(btrim(coalesce(p_source_action_id,'')),'');
 v_receipt jsonb;
BEGIN
 IF auth.uid() IS NULL OR v_actor IS NULL OR v_action IS NULL
   OR length(v_action)>128 OR length(coalesce(p_note,''))>1200
   OR p_organization_id IS NULL OR p_ledger_id IS NULL
   OR p_work_item_id IS NULL OR p_expected_allocation_id IS NULL
 THEN RAISE EXCEPTION 'Exact signed original Work and stable action required' USING ERRCODE='22023'; END IF;
 -- Rechecked inside the original writer under its existing Work lock.
 PERFORM atlas.owner_recorded_original_work_authority_v1(
   p_organization_id,p_ledger_id,p_work_item_id,p_expected_allocation_id,p_occurrence_id);
 v_receipt:=atlas.report_connected_person_company_work_internal_v1(
   p_work_item_id,'completed','owner-recorded-done:'||v_action,
   jsonb_build_object('expectedAllocationId',p_expected_allocation_id,
     'ownerNote',nullif(btrim(coalesce(p_note,'')),''),'occurrenceId',p_occurrence_id),
   'owner_recorded_completion',p_ledger_id,NULL);
 IF v_receipt->>'ok' IS DISTINCT FROM 'true'
   OR v_receipt->>'workItemId' IS DISTINCT FROM p_work_item_id::text
   OR v_receipt->>'workState' IS DISTINCT FROM 'completed'
   OR v_receipt->>'reportMode' IS DISTINCT FROM 'owner_recorded_completion'
   OR v_receipt->>'reporterPersonId' IS DISTINCT FROM v_actor::text
   OR v_receipt->>'acceptanceDecision' IS DISTINCT FROM 'accepted'
   OR v_receipt->'lifecycleReceipt'->>'personalPerformanceNotClaimed' IS DISTINCT FROM 'true'
   OR atlas.rhythm_safe_uuid_v1(v_receipt->'lifecycleReceipt'->>'acceptedEvidenceId') IS NULL
   OR atlas.rhythm_safe_uuid_v1(v_receipt->>'resultId') IS NULL
 THEN RAISE EXCEPTION 'Exact owner completion receipt not confirmed' USING ERRCODE='23514'; END IF;
 RETURN v_receipt||jsonb_build_object(
   'contractVersion','native_work_owner_recorded_completion_v1',
   'acceptanceId',v_receipt->'lifecycleReceipt'->>'acceptedEvidenceId',
   'responsibleAllocationId',p_expected_allocation_id,'recordedByPersonId',v_actor,
   'personalPerformanceNotClaimed',true,'workerAttested',false,'witnessEvidenceClaimed',false);
END;
$owner_done$;
CREATE FUNCTION public.record_native_original_work_done_owner_self_api_v1(
 p_organization_id uuid,p_ledger_id uuid,p_work_item_id uuid,
 p_expected_allocation_id uuid,p_source_action_id text,
 p_note text DEFAULT NULL,p_occurrence_id uuid DEFAULT NULL
) RETURNS jsonb LANGUAGE sql SECURITY INVOKER SET search_path TO ''
AS $public_owner_done$
 SELECT atlas.record_native_original_work_done_owner_self_api_v1($1,$2,$3,$4,$5,$6,$7);
$public_owner_done$;
REVOKE ALL ON FUNCTION atlas.record_native_original_work_done_owner_self_api_v1(uuid,uuid,uuid,uuid,text,text,uuid),
 public.record_native_original_work_done_owner_self_api_v1(uuid,uuid,uuid,uuid,text,text,uuid)
 FROM PUBLIC,anon,authenticated,service_role;
GRANT EXECUTE ON FUNCTION atlas.record_native_original_work_done_owner_self_api_v1(uuid,uuid,uuid,uuid,text,text,uuid),
 public.record_native_original_work_done_owner_self_api_v1(uuid,uuid,uuid,uuid,text,text,uuid)
 TO authenticated;
REVOKE ALL ON FUNCTION atlas.report_connected_person_company_work_internal_v1(uuid,text,text,jsonb,text,uuid,text)
 FROM PUBLIC,anon,authenticated,service_role;
