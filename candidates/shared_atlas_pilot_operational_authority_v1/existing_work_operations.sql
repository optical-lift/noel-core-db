BEGIN;
-- Pin original installed function bodies; fail closed on drift.
DO $original_bodies$
BEGIN
 IF (SELECT md5(p.prosrc) FROM pg_proc p WHERE p.oid=to_regprocedure('atlas.assign_native_ledger_company_work_under_scope_owner_self_api_v1(uuid,uuid,text)')) IS DISTINCT FROM '034267f7e7a35b8ea48abe8347d3c18f' THEN RAISE EXCEPTION 'Operational original drift: assign_native_ledger_company_work_under_scope_owner_self_api_v1' USING ERRCODE='23514'; END IF;
 IF (SELECT md5(p.prosrc) FROM pg_proc p WHERE p.oid=to_regprocedure('atlas.company_work_native_ledger_scope_self_api_v1(uuid,uuid,integer,uuid)')) IS DISTINCT FROM '4ecf83ede4cc8b93336ea7aa1d6d2119' THEN RAISE EXCEPTION 'Operational original drift: company_work_native_ledger_scope_self_api_v1' USING ERRCODE='23514'; END IF;
 IF (SELECT md5(p.prosrc) FROM pg_proc p WHERE p.oid=to_regprocedure('atlas.native_ledger_standing_scopes_self_api_v1()')) IS DISTINCT FROM '949099e12fa072be395751fcf0f80910' THEN RAISE EXCEPTION 'Operational original drift: native_ledger_standing_scopes_self_api_v1' USING ERRCODE='23514'; END IF;
 IF (SELECT md5(p.prosrc) FROM pg_proc p WHERE p.oid=to_regprocedure('atlas.native_original_work_comment_actor_v1(uuid,uuid,uuid,boolean)')) IS DISTINCT FROM '4e0b9ef0c78fcd9683980247798046f5' THEN RAISE EXCEPTION 'Operational original drift: native_original_work_comment_actor_v1' USING ERRCODE='23514'; END IF;
 IF (SELECT md5(p.prosrc) FROM pg_proc p WHERE p.oid=to_regprocedure('atlas.owner_create_native_ledger_today_work_self_api_v1(uuid,uuid,uuid,text,date,date,text,boolean)')) IS DISTINCT FROM '5d3110f2065fe093eb34ada440ef5765' THEN RAISE EXCEPTION 'Operational original drift: owner_create_native_ledger_today_work_self_api_v1' USING ERRCODE='23514'; END IF;
 IF (SELECT md5(p.prosrc) FROM pg_proc p WHERE p.oid=to_regprocedure('atlas.propose_native_ledger_standing_scope_owner_self_api_v1(uuid,uuid,uuid,uuid,text,text,text,timestamp with time zone)')) IS DISTINCT FROM 'df9703771c7b3189197c40c741ec8210' THEN RAISE EXCEPTION 'Operational original drift: propose_native_ledger_standing_scope_owner_self_api_v1' USING ERRCODE='23514'; END IF;
 IF (SELECT md5(p.prosrc) FROM pg_proc p WHERE p.oid=to_regprocedure('atlas.report_connected_person_company_work_internal_v1(uuid,text,text,jsonb,text,uuid,text)')) IS DISTINCT FROM '5bc082c8404a17dd8251244203c5b97c' THEN RAISE EXCEPTION 'Operational original drift: report_connected_person_company_work_internal_v1' USING ERRCODE='23514'; END IF;
 IF (SELECT md5(p.prosrc) FROM pg_proc p WHERE p.oid=to_regprocedure('atlas.respond_native_ledger_standing_scope_self_api_v1(uuid,text)')) IS DISTINCT FROM '101b86bfb74b01b4d37a8221e1854040' THEN RAISE EXCEPTION 'Operational original drift: respond_native_ledger_standing_scope_self_api_v1' USING ERRCODE='23514'; END IF;
END;
$original_bodies$;

CREATE OR REPLACE FUNCTION atlas.assign_native_ledger_company_work_under_scope_owner_self_api_v1(p_work_item_id uuid, p_scope_id uuid, p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
 v_work atlas.work_items%ROWTYPE;
 v_scope atlas.company_work_standing_assignment_scopes%ROWTYPE;
 v_owner uuid;
 v_owner_membership uuid;
 v_new atlas.work_allocations%ROWTYPE;
 v_reason text:=nullif(btrim(coalesce(p_reason,'')),'');
BEGIN
 IF auth.uid() IS NULL OR p_work_item_id IS NULL OR p_scope_id IS NULL OR
    v_reason IS NULL OR length(v_reason)>1200 THEN
    RAISE EXCEPTION 'Exact Work, established scope, actor and reason required'
      USING ERRCODE='22023';
 END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended(
   'atlas.company_work.responsibility:'||p_work_item_id::text,0));
 SELECT * INTO v_work FROM atlas.work_items WHERE id=p_work_item_id FOR UPDATE;
 SELECT * INTO v_scope FROM atlas.company_work_standing_assignment_scopes
   WHERE id=p_scope_id FOR UPDATE;
 IF v_work.id IS NULL OR v_work.work_state<>'open' OR v_scope.id IS NULL OR
   v_scope.scope_state<>'active' OR v_scope.accepted_at IS NULL OR
   v_scope.accepted_by_person_id IS DISTINCT FROM v_scope.worker_person_id OR
   v_scope.worker_membership_id IS NOT NULL OR
   (v_scope.valid_until IS NOT NULL AND v_scope.valid_until<=now()) OR
   v_work.organization_id<>v_scope.organization_id OR
   (v_scope.coverage_mode='operation_class' AND
      (v_work.organization_unit_id IS DISTINCT FROM v_scope.organization_unit_id OR
       v_work.operation_class IS DISTINCT FROM v_scope.covered_operation_class)) OR
   (v_scope.coverage_mode='exact_work' AND
      (v_scope.covered_work_item_id IS NULL OR
       v_scope.covered_work_item_id IS DISTINCT FROM v_work.id)) OR
   v_scope.coverage_mode NOT IN ('operation_class','ledger_all_work','exact_work') THEN
   RAISE EXCEPTION 'Open Work and currently accepted Person/Ledger standing scope required'
     USING ERRCODE='23514';
 END IF;
 v_owner:=atlas.pilot_or_legacy_work_operation_actor_internal_v1(
   v_work.organization_id,v_scope.ledger_id,'work.assign',true);
 -- Signed root Ledger governance was checked by the exact native owner
 -- function. An outdated organization member role is not additional proof.
 v_owner_membership:=NULL;
 IF atlas.is_institutional_pilot_routing_internal_v1(v_work.organization_id,v_scope.ledger_id) AND
 (v_work.metadata->>'sourceContract' IS DISTINCT FROM 'today_native_ledger_work_v1'
 OR v_work.metadata->>'taskClassification' IS DISTINCT FROM 'ordinary'
 OR EXISTS(SELECT 1 FROM atlas.work_item_context_links l WHERE l.work_item_id=v_work.id))
 THEN RAISE EXCEPTION 'Only ordinary pilot original Work is admitted' USING ERRCODE='42501'; END IF;
 IF v_scope.proposed_by_person_id IS DISTINCT FROM v_owner OR
   NOT atlas.person_has_native_ledger_connection_v1(
     v_work.organization_id,v_scope.ledger_id,v_scope.worker_person_id) THEN
   RAISE EXCEPTION 'Issuing authority or receiver Ledger connection changed'
     USING ERRCODE='23514';
 END IF;
 IF v_scope.coverage_mode='exact_work' AND EXISTS (
   SELECT 1 FROM atlas.work_item_context_links l
   WHERE l.organization_id=v_work.organization_id AND l.work_item_id=v_work.id
     AND l.subject_domain='spatial' AND l.subject_kind='growing_object'
 ) THEN RAISE EXCEPTION 'Protected spatial Work requires original Subject disclosure'
   USING ERRCODE='42501'; END IF;
 IF EXISTS(SELECT 1 FROM atlas.company_work_initial_responsibility_offers o
   WHERE o.work_item_id=v_work.id AND o.offer_state='offered') THEN
   RAISE EXCEPTION 'Resolve or withdraw pending individual offers first' USING ERRCODE='23514';
 END IF;
 IF NOT EXISTS(SELECT 1 FROM atlas.company_work_native_ledger_relevance rel
   WHERE rel.organization_id=v_work.organization_id AND rel.work_item_id=v_work.id
     AND rel.ledger_id=v_scope.ledger_id AND rel.attribution_state='active'
     AND (rel.evidence_kind='owner_attested' OR
       (rel.evidence_kind='source_verified' AND EXISTS(
         SELECT 1 FROM atlas.company_work_native_ledger_exact_source_v1(
           v_work.id,v_scope.ledger_id) proof
         WHERE proof.source_schema=rel.source_schema AND
           proof.source_table=rel.source_table AND proof.source_id=rel.source_id)))) THEN
   RAISE EXCEPTION 'Work does not have proven exact native Ledger relevance'
     USING ERRCODE='23514';
 END IF;
 IF EXISTS(SELECT 1 FROM atlas.work_allocations a WHERE a.work_item_id=v_work.id
     AND a.state='active' AND a.allocation_role='responsible') THEN
   RAISE EXCEPTION 'An active responsible Person already owns this Work' USING ERRCODE='23514';
 END IF;
 -- Same ordinary worker-attestation reporting contract as accepted Person
 -- offers. Never override an existing source-specific result contract.
 IF v_work.result_contract_key IS NULL AND
   v_work.source_object_type IN ('personal_dated_task','legacy_task') THEN
   IF NOT EXISTS(SELECT 1 FROM atlas.work_result_contract_policies policy
     WHERE policy.contract_key='ordinary_company_work_worker_attestation_v1'
       AND policy.active AND policy.source_domain='organization'
       AND policy.acceptance_mode='worker_attestation') THEN
     RAISE EXCEPTION 'Ordinary worker-attestation result policy is unavailable'
       USING ERRCODE='23514';
   END IF;
   INSERT INTO atlas.company_work_result_contract_bindings_v1(
     organization_id,ledger_id,work_item_id,actor_person_id,
     actor_membership_id,contract_key,reason
   ) VALUES (
     v_work.organization_id,v_scope.ledger_id,v_work.id,v_owner,
     v_owner_membership,'ordinary_company_work_worker_attestation_v1',
     'Direct Person assignment under accepted standing responsibility'
   );
   UPDATE atlas.work_items SET
     result_contract_key='ordinary_company_work_worker_attestation_v1',
     updated_at=now()
   WHERE id=v_work.id AND result_contract_key IS NULL;
 END IF;
 INSERT INTO atlas.work_allocations (
   organization_id,work_item_id,assignee_membership_id,
   assignee_canonical_person_id,assigned_by_membership_id,
   allocation_role,state,allocated_at,establishment_basis_kind,
   establishment_basis,metadata
 ) VALUES (
   v_work.organization_id,v_work.id,NULL,v_scope.worker_person_id,
   v_owner_membership,'responsible','active',now(),
   'delegated_under_standing_scope',
   jsonb_build_object(
      'contractVersion','exact_work_responsibility_establishment_v2',
      'basisKind','delegated_under_standing_scope',
      'organizationId',v_work.organization_id,'workItemId',v_work.id,
      'nativeLedgerId',v_scope.ledger_id,'scopeId',v_scope.id,
      'assigneePersonId',v_scope.worker_person_id,
      'scopeAcceptedAt',v_scope.accepted_at,
      'establishedAt',now()),
   jsonb_build_object(
     'source','assign_native_ledger_company_work_under_scope_owner_self_api_v1',
     'managerPersonId',v_owner,'reason',v_reason,'employeeSeatRequired',false,
     'workerDayReceiptProven',false,'workerReadProven',false)
 ) RETURNING * INTO v_new;
 RETURN jsonb_build_object(
   'ok',true,'contractVersion','native_ledger_direct_assignment_v1',
   'state','assigned','workItemId',v_work.id,'allocationId',v_new.id,
   'ledgerId',v_scope.ledger_id,'scopeId',v_scope.id,
   'operationClass',v_scope.covered_operation_class,
   'coverageMode',v_scope.coverage_mode,
   'coveredWorkItemId',v_scope.covered_work_item_id,
   'responsiblePersonId',v_scope.worker_person_id,
   'workerAcceptancePerTaskRequired',false,'workerDayPlacementProven',false,
   'workerReadProven',false,'newWorkCreated',false);
END
$function$;

CREATE OR REPLACE FUNCTION atlas.company_work_native_ledger_scope_self_api_v1(p_organization_id uuid, p_ledger_id uuid, p_limit integer DEFAULT 200, p_after_work_item_id uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_person uuid;v_items jsonb;v_unknown bigint;
begin
  v_person:=atlas.pilot_or_legacy_work_operation_actor_internal_v1(
    p_organization_id,p_ledger_id,'work.read',false);
  if p_limit is null or p_limit<1 or p_limit>500 then
    raise exception 'Limit must be 1..500.' using errcode='22023';
  end if;
  select coalesce(jsonb_agg(to_jsonb(x) order by x.work_item_id),'[]'::jsonb)
  into v_items from (
    select w.id as work_item_id,w.organization_id,w.organization_unit_id,
      w.work_state,w.source_object_type,w.source_object_id,
      e.evidence_records as evidence,
      e.has_current_scope as has_current_scope
    from atlas.work_items w
    join lateral (
      select
        coalesce(jsonb_agg(jsonb_build_object(
          'attributionId',r.id,'evidenceKind',r.evidence_kind,
          'attestationSourceRef',r.attestation_source_ref,
          'attestationReason',r.attestation_reason,
          'sourceSchema',r.source_schema,'sourceTable',r.source_table,
          'sourceId',r.source_id,'verifiedAt',r.verified_at,
          'currentSourceProof',case when r.evidence_kind='source_verified'
              then s.is_current else null end,
          'establishedByPersonId',r.established_by_person_id,
          'establishedAt',r.established_at)
        order by r.established_at,r.id),'[]'::jsonb) as evidence_records,
        bool_or(r.evidence_kind in ('owner_attested','participant_attested')
          or (r.evidence_kind='source_verified' and s.is_current))
          as has_current_scope
      from atlas.company_work_native_ledger_relevance r
      cross join lateral (
        select exists (
          select 1 from atlas.company_work_native_ledger_exact_source_v1(
            r.work_item_id,r.ledger_id) p
          where p.source_schema=r.source_schema and p.source_table=r.source_table
            and p.source_id=r.source_id
        ) as is_current
      ) s
      where r.work_item_id=w.id and r.organization_id=w.organization_id
        and r.ledger_id=p_ledger_id and r.attribution_state='active'
    ) e on jsonb_array_length(e.evidence_records)>0
    where w.organization_id=p_organization_id
      and (p_after_work_item_id is null or w.id>p_after_work_item_id)
    order by w.id limit p_limit
  ) x;
  select count(*) into v_unknown
  from atlas.work_items w
  where w.organization_id=p_organization_id
    and not exists (
      select 1 from atlas.company_work_native_ledger_relevance r
      where r.work_item_id=w.id and r.attribution_state='active'
        and (r.evidence_kind in ('owner_attested','participant_attested')
          or (r.evidence_kind='source_verified' and exists (
            select 1 from atlas.company_work_native_ledger_exact_source_v1(
              r.work_item_id,r.ledger_id) p
            where p.source_schema=r.source_schema and p.source_table=r.source_table
              and p.source_id=r.source_id
          )))
    );
  return jsonb_build_object(
    'contractVersion','company_work_native_ledger_scope_v1',
    'organizationId',p_organization_id,'ledgerId',p_ledger_id,
    'scopeRule','explicit_attested_or_currently_source_verified',
    'items',v_items,'organizationWithoutCurrentLedgerEvidenceCount',v_unknown,
    'sourceProofRechecked',true,'unlinkedWorkIsUnknown',true,
    'otherLedgerEvidenceDoesNotProveExclusion',true);
end;
$function$;

CREATE OR REPLACE FUNCTION atlas.native_ledger_standing_scopes_self_api_v1()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
 v_self uuid:=atlas.current_person_id_v1();
 v_incoming jsonb;
 v_outgoing jsonb;
BEGIN
 IF auth.uid() IS NULL OR v_self IS NULL THEN
   RAISE EXCEPTION 'Signed-in canonical Person required' USING ERRCODE='42501';
 END IF;
 SELECT coalesce(jsonb_agg(jsonb_build_object(
   'scopeId',s.id,'organizationId',s.organization_id,
   'ledgerId',s.ledger_id,'workerPersonId',s.worker_person_id,
   'organizationUnitId',s.organization_unit_id,'operationClass',s.covered_operation_class,
   'coveredWorkItemId',s.covered_work_item_id,'coverageMode',s.coverage_mode,
   'proposalTerms',s.proposal_terms,
   'state',s.scope_state,'acceptedAt',s.accepted_at,'validUntil',s.valid_until)
   ORDER BY s.proposed_at,s.id),'[]'::jsonb) INTO v_incoming
 FROM atlas.company_work_standing_assignment_scopes s
 WHERE s.worker_person_id=v_self AND s.worker_membership_id IS NULL
   AND s.scope_state IN ('proposed','active')
   AND atlas.person_has_native_ledger_connection_v1(
     s.organization_id,s.ledger_id,v_self)
   AND (NOT atlas.is_institutional_pilot_routing_internal_v1(s.organization_id,s.ledger_id)
    OR (atlas.pilot_signed_session_current_internal_v1() AND (s.valid_until IS NULL OR s.valid_until>now()) AND atlas.pilot_operation_relation_internal_v1(s.organization_id,s.ledger_id,s.proposed_by_person_id,'work.standing.propose') IS NOT NULL));
 SELECT coalesce(jsonb_agg(jsonb_build_object(
   'scopeId',s.id,'organizationId',s.organization_id,
   'ledgerId',s.ledger_id,'workerPersonId',s.worker_person_id,
   'organizationUnitId',s.organization_unit_id,'operationClass',s.covered_operation_class,
   'coveredWorkItemId',s.covered_work_item_id,'coverageMode',s.coverage_mode,
   'proposalTerms',s.proposal_terms,
   'state',s.scope_state,'acceptedAt',s.accepted_at,'validUntil',s.valid_until)
   ORDER BY s.proposed_at,s.id),'[]'::jsonb) INTO v_outgoing
 FROM atlas.company_work_standing_assignment_scopes s
 WHERE s.proposed_by_person_id=v_self AND s.worker_membership_id IS NULL
   AND s.scope_state IN ('proposed','active')
   AND (NOT atlas.is_institutional_pilot_routing_internal_v1(s.organization_id,s.ledger_id)
     OR (atlas.pilot_signed_session_current_internal_v1() AND atlas.pilot_operation_relation_internal_v1(s.organization_id,s.ledger_id,v_self,'work.standing.propose') IS NOT NULL));
 RETURN jsonb_build_object(
  'ok',true,'contractVersion','native_ledger_standing_scope_v1',
  'incoming',v_incoming,'outgoing',v_outgoing,
  'standingAcceptanceIsNotWorkAcceptance',true);
END
$function$;

CREATE OR REPLACE FUNCTION atlas.native_original_work_comment_actor_v1(p_organization_id uuid, p_ledger_id uuid, p_work_item_id uuid, p_write boolean)
 RETURNS uuid
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_person uuid;
  v_access jsonb;
  v_work atlas.work_items%rowtype;
  v_root boolean := false;
  v_person_work boolean := false;
BEGIN
  IF auth.uid() IS NULL OR p_organization_id IS NULL
     OR p_ledger_id IS NULL OR p_work_item_id IS NULL THEN
    RAISE EXCEPTION 'Signed exact original Work required' USING ERRCODE='42501';
  END IF;
  v_access := atlas.reality_access_self_api_v1();
  IF v_access->>'state' IS DISTINCT FROM 'ready'
     OR v_access->>'authenticated' IS DISTINCT FROM 'true' THEN
    RAISE EXCEPTION 'Current signed Personal Atlas required' USING ERRCODE='42501';
  END IF;
  v_person := atlas.current_person_id_v1();
  IF v_person IS NULL THEN
    RAISE EXCEPTION 'Current canonical Person required' USING ERRCODE='42501';
  END IF;
  SELECT * INTO v_work FROM atlas.work_items w
  WHERE w.id=p_work_item_id AND w.organization_id=p_organization_id;
  IF v_work.id IS NULL OR v_work.household_id IS NOT NULL
     OR v_work.work_state NOT IN ('open','completed')
     OR (p_write AND v_work.work_state<>'open') THEN
    RAISE EXCEPTION 'Active source Work unavailable' USING ERRCODE='42501';
  END IF;
  -- Work may be displayed in several notebooks, but only one exact native
  -- Ledger source may admit THIS request; avoid a title/date-derived guess.
  IF NOT EXISTS (
    SELECT 1 FROM atlas.company_work_native_ledger_relevance r
    WHERE r.organization_id=p_organization_id
      AND r.ledger_id=p_ledger_id AND r.work_item_id=p_work_item_id
      AND r.attribution_state='active'
      AND (
        r.evidence_kind IN ('owner_attested','participant_attested')
        OR (r.evidence_kind='source_verified' AND EXISTS (
          SELECT 1 FROM atlas.company_work_native_ledger_exact_source_v1(
            r.work_item_id,r.ledger_id
          ) e
          WHERE e.source_schema=r.source_schema
            AND e.source_table=r.source_table AND e.source_id=r.source_id
        ))
      )
  ) THEN
    RAISE EXCEPTION 'Source-bound Ledger Work required' USING ERRCODE='42501';
  END IF;

  IF atlas.is_institutional_pilot_routing_internal_v1(p_organization_id,p_ledger_id) THEN
    PERFORM atlas.existing_person_claim_signed_actor_v1();
  END IF;
  BEGIN
    v_root := coalesce(atlas.pilot_or_legacy_work_operation_actor_internal_v1(
      p_organization_id,p_ledger_id,CASE WHEN p_write THEN 'work.comment.write' ELSE 'work.comment.read' END,p_write
    ) = v_person,false);
  EXCEPTION WHEN SQLSTATE '42501' THEN
    v_root := false;
  END;
  IF v_root IS TRUE AND atlas.is_institutional_pilot_routing_internal_v1(p_organization_id,p_ledger_id)
  AND (v_work.metadata->>'sourceContract' IS DISTINCT FROM 'today_native_ledger_work_v1'
  OR v_work.metadata->>'taskClassification' IS DISTINCT FROM 'ordinary'
  OR EXISTS(SELECT 1 FROM atlas.work_item_context_links l WHERE l.work_item_id=v_work.id))
  THEN RAISE EXCEPTION 'Only ordinary pilot original Work is admitted' USING ERRCODE='42501'; END IF;
  IF v_root IS NOT TRUE THEN
    IF atlas.person_has_native_ledger_connection_v1(
      p_organization_id,p_ledger_id,v_person
    ) IS NOT TRUE OR atlas.person_original_work_identity_disclosed_self_v1(
      p_organization_id,p_ledger_id,p_work_item_id,v_person
    ) IS NOT TRUE THEN
      RAISE EXCEPTION 'Work identity not disclosed to current Person'
        USING ERRCODE='42501';
    END IF;
    -- A Work-linked Event's identity must independently be disclosed.
    -- A Work assignment alone does not disclose an unrelated Event.
    IF EXISTS (
      SELECT 1 FROM atlas.work_item_context_links c
      WHERE c.organization_id=p_organization_id
        AND c.work_item_id=p_work_item_id
        AND c.subject_domain='temporal' AND c.subject_kind='occurrence'
        AND atlas.has_current_subject_disclosure_v1(
          p_ledger_id,v_person,'event','occurrence',c.subject_id,'identity'
        ) IS DISTINCT FROM TRUE
    ) THEN
      RAISE EXCEPTION 'Event identity not disclosed to current Person'
        USING ERRCODE='42501';
    END IF;
    -- Other subject-context families are not classified for comment-body
    -- disclosure in this v1. Deny instead of extrapolating from a Work title.
    IF EXISTS (
      SELECT 1 FROM atlas.work_item_context_links c
      WHERE c.organization_id=p_organization_id
        AND c.work_item_id=p_work_item_id
        AND NOT (
          (c.subject_domain='spatial' AND c.subject_kind='growing_object')
          OR (c.subject_domain='temporal' AND c.subject_kind='occurrence')
        )
    ) THEN
      RAISE EXCEPTION 'Additional subject disclosure still held'
        USING ERRCODE='42501';
    END IF;
    SELECT EXISTS (
      SELECT 1 FROM atlas.work_allocations a
      WHERE a.organization_id=p_organization_id
        AND a.work_item_id=p_work_item_id
        AND a.allocation_role='responsible'
        AND a.assignee_canonical_person_id=v_person
        AND a.assignee_membership_id IS NULL
        AND a.establishment_basis->>'nativeLedgerId'=p_ledger_id::text
        AND a.establishment_basis_kind IN (
          'person_connection_receiver_uptake',
          'delegated_under_standing_scope',
          'ledger_connection_direct_assignment',
          'original_subject_direct_assignment_v1'
        )
        AND (a.state='active'
          OR (NOT p_write AND a.state='completed'
              AND v_work.work_state='completed'))
    ) INTO v_person_work;
    -- Current canonical allocated participation, never an employee requirement.
    IF NOT v_person_work THEN
      SELECT EXISTS(
        SELECT 1 FROM atlas.work_allocations a
        JOIN atlas.work_allocations primary_carrier ON primary_carrier.id::text=a.establishment_basis->>'primaryAllocationId'
          AND primary_carrier.organization_id=a.organization_id AND primary_carrier.work_item_id=a.work_item_id
          AND primary_carrier.state='active' AND primary_carrier.allocation_role='responsible'
          AND primary_carrier.assignee_membership_id IS NULL
          AND primary_carrier.establishment_basis->>'nativeLedgerId'=p_ledger_id::text
        WHERE a.organization_id=p_organization_id AND a.work_item_id=p_work_item_id
          AND a.state='active' AND a.allocation_role='participant'
          AND a.assignee_canonical_person_id=v_person AND a.assignee_membership_id IS NULL
          AND a.establishment_basis_kind IN ('native_person_self_participation_v1','native_person_direct_participation_v1')
          AND a.establishment_basis->>'nativeLedgerId'=p_ledger_id::text
          AND primary_carrier.assignee_canonical_person_id<>v_person
          AND atlas.person_has_native_ledger_connection_v1(p_organization_id,p_ledger_id,primary_carrier.assignee_canonical_person_id)
      ) INTO v_person_work;
    END IF;
    -- Historical membership or receiver-acceptance rows confer no new comment access.
    IF NOT v_person_work THEN
      RAISE EXCEPTION 'Exact Work responsibility or accepted participation required'
        USING ERRCODE='42501';
    END IF;
  END IF;
  RETURN v_person;
END
$function$;

CREATE OR REPLACE FUNCTION atlas.owner_create_native_ledger_today_work_self_api_v1(p_organization_id uuid, p_ledger_id uuid, p_scope_id uuid, p_sentence text, p_execution_date date, p_due_date date, p_source_action_id text, p_atlas_verification boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_owner uuid;
  v_owner_membership uuid;
  v_scope atlas.company_work_standing_assignment_scopes%rowtype;
  v_work atlas.work_items%rowtype;
  v_plan atlas.work_execution_plans%rowtype;
  v_allocation jsonb;
  v_key text;
  v_title text:=nullif(btrim(coalesce(p_sentence,'')),'');
  v_action text:=nullif(btrim(coalesce(p_source_action_id,'')),'');
  v_class text:=case when p_atlas_verification then 'atlas_verification'
                     else 'ordinary' end;
  v_new boolean:=false;
begin
  if auth.uid() is null or p_organization_id is null or p_ledger_id is null
    or p_scope_id is null or v_title is null or length(v_title)>500
    or p_execution_date is null or v_action is null
    or length(v_action)>128 or p_atlas_verification is null
    or (p_due_date is not null and p_execution_date>p_due_date) then
    raise exception 'Exact task sentence, Ledger, accepted recipient scope and valid dates required.'
      using errcode='22023';
  end if;
  v_owner:=atlas.pilot_or_legacy_work_operation_actor_internal_v1(
    p_organization_id,p_ledger_id,'work.create',true);
  IF atlas.is_institutional_pilot_routing_internal_v1(p_organization_id,p_ledger_id) THEN
    PERFORM atlas.pilot_or_legacy_work_operation_actor_internal_v1(p_organization_id,p_ledger_id,'work.assign',true);
    v_owner_membership:=NULL;
    IF p_atlas_verification THEN RAISE EXCEPTION 'Pilot verification Work not admitted' USING ERRCODE='42501'; END IF;
  ELSE
  v_owner_membership:=atlas.current_effective_organization_membership_v1(
    p_organization_id);
  if not exists (
    select 1 from atlas.organization_memberships m
    where m.id=v_owner_membership and m.organization_id=p_organization_id
      and m.person_id=v_owner and m.role='owner' and m.active
  ) then
    raise exception 'Current authenticated owner authority required.' using errcode='42501';
  end if;
  END IF;
  select * into v_scope from atlas.company_work_standing_assignment_scopes
    where id=p_scope_id for share;
  if v_scope.id is null or v_scope.organization_id<>p_organization_id
    or v_scope.ledger_id<>p_ledger_id
    or v_scope.proposed_by_person_id is distinct from v_owner
    or v_scope.worker_membership_id is not null
    or v_scope.scope_state<>'active' or v_scope.accepted_at is null
    or v_scope.accepted_by_person_id is distinct from v_scope.worker_person_id
    or (v_scope.valid_until is not null and v_scope.valid_until<=now())
    or v_scope.coverage_mode not in ('ledger_all_work','operation_class')
    or not atlas.person_has_native_ledger_connection_v1(
      p_organization_id,p_ledger_id,v_scope.worker_person_id) then
    raise exception 'Existing accepted exact Person/Ledger standing responsibility required.'
      using errcode='23514';
  end if;
  if not exists (
    select 1 from atlas.work_result_contract_policies policy
      where policy.contract_key='ordinary_company_work_worker_attestation_v1'
        and policy.active and policy.source_domain='organization'
        and policy.acceptance_mode='worker_attestation'
  ) then
    raise exception 'Ordinary Person result contract unavailable.' using errcode='23514';
  end if;
  v_key:='today-person-work:'||auth.uid()::text||':'||md5(v_action);
  perform pg_advisory_xact_lock(hashtextextended(
      'atlas.today.person.work:'||p_organization_id::text||':'||v_key,0));
  select * into v_work from atlas.work_items
    where organization_id=p_organization_id and stable_key=v_key for update;
  if v_work.id is not null then
    if v_work.title is distinct from v_title
      or v_work.work_state<>'open'
      or v_work.metadata->>'sourceActionId' is distinct from v_action
      or v_work.metadata->>'sourceScopeId' is distinct from p_scope_id::text
      or v_work.metadata->>'taskClassification' is distinct from v_class
      or not exists (
        select 1 from atlas.work_execution_plans p
          where p.work_item_id=v_work.id and p.plan_state='active'
          and p.planned_service_date=p_execution_date)
      or coalesce((select t.due_on_date from atlas.work_time_contracts t
          where t.work_item_id=v_work.id and t.contract_state='active'
          order by t.created_at desc limit 1),'0001-01-01'::date)
          is distinct from coalesce(p_due_date,'0001-01-01'::date) then
      raise exception 'Source action already belongs to a different Work request.'
        using errcode='23505';
    end if;
  else
    insert into atlas.work_items(
      organization_id,organization_unit_id,operation_class,
      title,work_state,source_object_type,source_object_id,
      created_by_user_id,stable_key,metadata)
    values (
      p_organization_id,
      case when v_scope.coverage_mode='operation_class'
        then v_scope.organization_unit_id else null end,
      case when v_scope.coverage_mode='operation_class'
        then v_scope.covered_operation_class else null end,
      v_title,'open',null,null,auth.uid(),v_key,
      jsonb_build_object(
        'sourceContract','today_native_ledger_work_v1',
        'sourceSurface','personal_notebook_daily_log',
        'sourceActionId',v_action,
        'sourceScopeId',p_scope_id,'taskClassification',v_class,
        'createdByPersonId',v_owner,'custody','institutional'))
    returning * into v_work;
    v_new:=true;

    insert into atlas.company_work_native_ledger_relevance(
      organization_id,work_item_id,ledger_id,evidence_kind,
      attestation_source_ref,attestation_reason,established_by_person_id)
    values (p_organization_id,v_work.id,p_ledger_id,'owner_attested',
      'atlas.work_items:'||v_work.id::text,
      'Owner-authored task on Today in the specified native Ledger.',v_owner);

    insert into atlas.company_work_result_contract_bindings_v1(
      organization_id,ledger_id,work_item_id,actor_person_id,
      actor_membership_id,contract_key,reason)
    values (p_organization_id,p_ledger_id,v_work.id,v_owner,v_owner_membership,
      'ordinary_company_work_worker_attestation_v1',
      'Owner issued ordinary notebook Work under an accepted Person responsibility.');
    update atlas.work_items set
      result_contract_key='ordinary_company_work_worker_attestation_v1'
    where id=v_work.id;

    v_allocation:=atlas.assign_native_ledger_company_work_under_scope_owner_self_api_v1(
      v_work.id,p_scope_id,
      'Owner gave exact Ledger Work through Today under a previously accepted standing responsibility.');
    if v_allocation->>'state'<>'assigned'
      or v_allocation->>'workItemId' is distinct from v_work.id::text then
      raise exception 'Canonical direct assignment was not confirmed.' using errcode='23514';
    end if;

    if p_due_date is not null then
      insert into atlas.work_time_contracts(
        organization_id,work_item_id,due_on_date,source_kind,metadata)
      values (p_organization_id,v_work.id,p_due_date,
        'owner_authored_date_only_deadline',
        jsonb_build_object('source','today_native_ledger_work_v1',
          'separateFromExecutionDate',true));
    end if;

    v_plan:=atlas.native_company_work_plan_transition_internal_v1(v_work.id,(v_allocation->>'allocationId')::uuid,NULL,p_execution_date,v_owner,v_owner_membership,
      'Owner explicitly placed assigned connected Person Work on this date.',
      'Explicit Person Day placement from Today.',
      jsonb_build_object('source','today_native_ledger_work_v1','personDayNotEmployeeWorkerDay',true),
      '{}'::jsonb,jsonb_build_object('source','today_native_ledger_work_v1'));

  end if;
  if v_plan.id is null then
    select * into v_plan from atlas.work_execution_plans
      where work_item_id=v_work.id and plan_state='active';
  end if;
  return jsonb_build_object(
    'ok',true,'contractVersion','today_native_ledger_work_v1',
    'workItemId',v_work.id,'ledgerId',p_ledger_id,
    'organizationId',p_organization_id,'responsiblePersonId',v_scope.worker_person_id,
    'scopeId',p_scope_id,'planId',v_plan.id,
    'executionDate',v_plan.planned_service_date,'dueDate',p_due_date,
    'taskClassification',v_class,'createdNow',v_new,
    'individualAcceptanceRequired',false,
    'personDayPlacementEstablished',true,'employeeWorkerDayCredentialCreated',false,
    'workerReadProven',false,'completionProven',false);
end
$function$;

CREATE OR REPLACE FUNCTION atlas.propose_native_ledger_standing_scope_owner_self_api_v1(p_organization_id uuid, p_ledger_id uuid, p_worker_person_id uuid, p_organization_unit_id uuid, p_coverage_mode text, p_operation_class text, p_terms text, p_valid_until timestamp with time zone DEFAULT NULL::timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
 v_owner uuid;
 v_owner_membership uuid;
 v_scope atlas.company_work_standing_assignment_scopes%ROWTYPE;
 v_terms text:=nullif(btrim(coalesce(p_terms,'')),'');
 v_class text:=nullif(btrim(coalesce(p_operation_class,'')),'');
 v_mode text:=lower(btrim(coalesce(p_coverage_mode,'')));
BEGIN
 IF auth.uid() IS NULL OR p_worker_person_id IS NULL OR
    (v_mode IS NULL OR v_mode NOT IN ('operation_class','ledger_all_work')) OR
    (v_mode='operation_class' AND (p_organization_unit_id IS NULL OR
       v_class IS NULL OR length(v_class) NOT BETWEEN 2 AND 120)) OR
    (v_mode='ledger_all_work' AND (p_organization_unit_id IS NOT NULL OR v_class IS NOT NULL)) OR
    v_terms IS NULL OR
    length(v_terms) NOT BETWEEN 30 AND 3000 OR
    (p_valid_until IS NOT NULL AND p_valid_until<=now()) THEN
   RAISE EXCEPTION 'A canonical Person, operating unit, bounded terms and valid expiry are required'
      USING ERRCODE='22023';
 END IF;
 v_owner:=atlas.pilot_or_legacy_work_operation_actor_internal_v1(p_organization_id,p_ledger_id,'work.standing.propose',true);
 IF v_owner=p_worker_person_id THEN
   RAISE EXCEPTION 'Owner self-work uses a separate authorized path' USING ERRCODE='23514';
 END IF;
 -- company_work_native_ledger_owner_self_v1 already enforces actual
 -- signed Principal and root-governing authority over the exact Ledger.
 -- No Organization Membership or employment category can add authority.
 v_owner_membership:=NULL;
 IF NOT atlas.person_has_native_ledger_connection_v1(
     p_organization_id,p_ledger_id,p_worker_person_id) THEN
   RAISE EXCEPTION 'Active exact native Ledger Person connection required' USING ERRCODE='23514';
 END IF;
 IF v_mode='operation_class' AND NOT EXISTS(SELECT 1 FROM atlas.organization_units u
     WHERE u.id=p_organization_unit_id AND u.organization_id=p_organization_id
       AND u.status='active') THEN
   RAISE EXCEPTION 'Active exact organization unit required' USING ERRCODE='23514';
 END IF;
 -- One recorded operation class, not unrelated Work in the same unit.
 IF v_mode='operation_class' AND NOT EXISTS(SELECT 1 FROM atlas.work_items work
   WHERE work.organization_id=p_organization_id
     AND work.organization_unit_id=p_organization_unit_id
     AND work.operation_class=v_class) THEN
   RAISE EXCEPTION 'Standing responsibility class must exist in this operating unit'
     USING ERRCODE='23514';
 END IF;
 IF EXISTS(SELECT 1 FROM atlas.company_work_standing_assignment_scopes s
     WHERE s.organization_id=p_organization_id AND s.ledger_id=p_ledger_id
       AND s.worker_person_id=p_worker_person_id
       AND s.organization_unit_id IS NOT DISTINCT FROM p_organization_unit_id
       AND s.covered_operation_class IS NOT DISTINCT FROM v_class
       AND s.coverage_mode=v_mode
       AND s.scope_state IN ('proposed','active')
       AND (s.valid_until IS NULL OR s.valid_until>now())) THEN
   RAISE EXCEPTION 'A standing scope already exists for this exact Person and unit'
       USING ERRCODE='23505';
 END IF;
 INSERT INTO atlas.company_work_standing_assignment_scopes(
   organization_id,ledger_id,worker_membership_id,worker_person_id,
   position_id,position_appointment_id,organization_unit_id,
   covered_operation_class,coverage_mode,proposed_by_person_id,proposed_by_membership_id,proposal_terms,valid_until
 ) VALUES (
   p_organization_id,p_ledger_id,NULL,p_worker_person_id,
   NULL,NULL,p_organization_unit_id,
   v_class,v_mode,v_owner,v_owner_membership,v_terms,p_valid_until
 ) RETURNING * INTO v_scope;
 RETURN jsonb_build_object(
   'ok',true,'contractVersion','native_ledger_standing_scope_v1',
   'scopeId',v_scope.id,'state','proposed','organizationId',p_organization_id,
   'ledgerId',p_ledger_id,'workerPersonId',p_worker_person_id,
   'organizationUnitId',p_organization_unit_id,'operationClass',v_class,
   'coverageMode',v_mode,
   'workerConsentRecorded',false,'workAssigned',false,'employeeSeatRequired',false);
END
$function$;

CREATE OR REPLACE FUNCTION atlas.report_connected_person_company_work_internal_v1(p_work_item_id uuid, p_result_kind text, p_idempotency_key text, p_payload jsonb, p_mode text, p_owner_ledger_id uuid, p_witness_evidence text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_uid uuid:=auth.uid();
  v_actor uuid:=atlas.current_person_id_v1();
  v_kind text:=lower(btrim(coalesce(p_result_kind,'')));
  v_mode text:=lower(btrim(coalesce(p_mode,'')));
  v_key text:=nullif(btrim(coalesce(p_idempotency_key,'')),'');
  v_evidence text:=nullif(btrim(coalesce(p_witness_evidence,'')),'');
  v_work atlas.work_items%rowtype;
  v_allocation atlas.work_allocations%rowtype;
  v_existing atlas.work_execution_results%rowtype;
  v_result atlas.work_execution_results%rowtype;
  v_acceptance atlas.work_result_acceptances%rowtype;
  v_reporter_ipr uuid;
  v_performed date; v_timezone text;
begin
  if v_uid is null or v_actor is null then
    raise exception 'Signed-in canonical reporting Person required' using errcode='42501';
  end if;
  if p_work_item_id is null or v_kind not in ('completed','partial','blocked','unable')
    or v_mode not in ('own_work','owner_witness')
    or v_key is null or length(v_key)>160
    or p_payload is null or jsonb_typeof(p_payload)<>'object' then
    raise exception 'Exact Work, result, mode, idempotency and object payload required'
      using errcode='22023';
  end if;
  -- Only a completed own-work Result can explicitly attest its performed day.
  if p_payload ? 'performedOnCivilDate' or p_payload ? 'performedOnTimezone' then
    v_timezone:=p_payload->>'performedOnTimezone';
    if v_mode<>'own_work' or v_kind<>'completed'
       or coalesce(p_payload->>'performedOnCivilDate','') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
       or v_timezone is null
       or not exists(select 1 from pg_catalog.pg_timezone_names tz where tz.name=v_timezone)
    then raise exception 'Explicit own completion day and timezone required' using errcode='22023';end if;
    begin
      v_performed:=(p_payload->>'performedOnCivilDate')::date;
    exception when datetime_field_overflow or invalid_datetime_format then
      raise exception 'Invalid performed-on day' using errcode='22023';
    end;
    if v_performed>(now() at time zone v_timezone)::date
    then raise exception 'Actual completion cannot be a future day' using errcode='22023';end if;
  end if;
  perform pg_advisory_xact_lock(hashtextextended(
    'atlas.company_work.responsibility:'||p_work_item_id,0));
  select * into v_work from atlas.work_items
    where id=p_work_item_id for update;
  if v_work.id is null then raise exception 'Company Work not found' using errcode='P0002'; end if;
  select * into v_allocation from atlas.work_allocations a
    where a.work_item_id=v_work.id and a.organization_id=v_work.organization_id
      and a.allocation_role='responsible'
      and a.establishment_basis_kind in ('person_connection_receiver_uptake','delegated_under_standing_scope','ledger_connection_direct_assignment','original_subject_direct_assignment_v1')
      and a.state in ('active','completed')
    order by a.allocated_at desc limit 1;
  if v_allocation.id is null then
    raise exception 'Exact Person-native responsible allocation not found' using errcode='23514';
  end if;
  if atlas.is_institutional_pilot_routing_internal_v1(v_work.organization_id,(v_allocation.establishment_basis->>'nativeLedgerId')::uuid) then
    perform atlas.existing_person_claim_signed_actor_v1();
    if v_mode<>'own_work' then raise exception 'Pilot owner witness not admitted' using errcode='42501'; end if;
  end if;
  if v_mode='own_work' then
    if v_allocation.assignee_canonical_person_id<>v_actor then
      raise exception 'Only actual responsible Person can make own-work report' using errcode='42501';
    end if;

    if not atlas.person_original_work_identity_disclosed_self_v1(v_work.organization_id,(v_allocation.establishment_basis->>'nativeLedgerId')::uuid,v_work.id,v_actor)
    then raise exception 'Undisclosed original Work Subject unavailable' using errcode='42501';end if;
  else
    if v_evidence is null or length(v_evidence) not between 16 and 2000
      or (v_allocation.establishment_basis->>'nativeLedgerId') is distinct from
        p_owner_ledger_id::text
      or atlas.company_work_native_ledger_owner_self_v1(
        v_work.organization_id,p_owner_ledger_id)<>v_actor then
      raise exception 'Owner report requires exact Ledger and detailed external evidence'
        using errcode='42501';
    end if;
  end if;
  select * into v_existing from atlas.work_execution_results r
    where r.organization_id=v_work.organization_id and r.idempotency_key=v_key;
  if v_existing.id is not null then
    if v_existing.work_item_id<>v_work.id or v_existing.result_kind<>v_kind
      or v_existing.responsible_allocation_id<>v_allocation.id
      or v_existing.metadata->>'reportMode' is distinct from v_mode
      or v_existing.metadata->>'authenticatedReporterPersonId'
           is distinct from v_actor::text
      or (v_mode='owner_witness' and
          v_existing.payload->>'ownerWitnessEvidence' is distinct from v_evidence)
      or (v_mode='own_work' and
          (v_existing.payload-'claimedPerformerPersonId'-'ownerWitnessEvidence')
            is distinct from p_payload) then
      raise exception 'Result idempotency collision' using errcode='23505';
    end if;
    return jsonb_build_object('ok',true,'idempotent',true,
      'resultId',v_existing.id,'workItemId',v_work.id,
      'workState',v_work.work_state);
  end if;
  if v_work.work_state<>'open' or v_allocation.state<>'active' then
    raise exception 'Terminal Work cannot receive another result' using errcode='23514';
  end if;
  if v_work.result_contract_key<>'ordinary_company_work_worker_attestation_v1'
    or not exists(select 1 from atlas.work_result_contract_policies p
      where p.contract_key=v_work.result_contract_key and p.active
        and p.acceptance_mode='worker_attestation'
        and p.source_domain='organization') then
    raise exception 'Source-specific Work requires its authorized result channel'
      using errcode='23514';
  end if;
  select ipr.id into v_reporter_ipr
    from atlas.institutional_person_records ipr
    where ipr.organization_id=v_work.organization_id
      and ipr.person_id=v_actor and ipr.status='active'
    order by ipr.created_at limit 1;
  insert into atlas.work_execution_results(
    organization_id,work_item_id,responsible_allocation_id,
    reported_by_user_id,reported_by_organization_membership_id,
    reported_by_institutional_person_record_id,
    result_kind,result_contract_key,idempotency_key,payload,metadata
  ) values(
    v_work.organization_id,v_work.id,v_allocation.id,
    v_uid,null,v_reporter_ipr,
    v_kind,v_work.result_contract_key,v_key,
    p_payload||jsonb_strip_nulls(jsonb_build_object(
      'claimedPerformerPersonId',v_allocation.assignee_canonical_person_id,
      'ownerWitnessEvidence',case when v_mode='owner_witness'
        then v_evidence else null end)),
    jsonb_build_object('source','report_connected_person_company_work_internal_v1',
      'reportMode',v_mode,'authenticatedReporterPersonId',v_actor,
      'canonicalResponsiblePersonId',v_allocation.assignee_canonical_person_id,
      'performanceIsWitnessedClaim',v_mode='owner_witness',
      'employeeSeatRequired',false)
    ||case when v_performed is not null then jsonb_build_object(
       'performedOnCivilDate',v_performed,'performedOnTimezone',v_timezone,
       'performedOnBasis','signed_responsible_person_attestation') else '{}'::jsonb end
  ) returning * into v_result;
  if v_kind='completed' then
    insert into atlas.work_result_acceptances(
      organization_id,work_item_id,execution_result_id,
      decision,acceptance_kind,accepted_by_domain,evidence,metadata
    ) values (
      v_work.organization_id,v_work.id,v_result.id,'accepted',
      case when v_mode='own_work' then 'self_responsible_person_attestation'
        else 'owner_witnessed_person_result' end,
      'organization',
      jsonb_strip_nulls(jsonb_build_object(
        'responsibleAllocationId',v_allocation.id,
        'canonicalResponsiblePersonId',v_allocation.assignee_canonical_person_id,
        'authenticatedReporterPersonId',v_actor,
        'ownerWitnessEvidence',case when v_mode='owner_witness'
          then v_evidence else null end)),
      jsonb_build_object('source','report_connected_person_company_work_internal_v1',
        'reportMode',v_mode,'notAnEmployeeWorkerDayReport',true)
    ) returning * into v_acceptance;
    update atlas.work_items
      set work_state='completed',completed_at=coalesce(completed_at,now()),
        updated_at=now()
      where id=v_work.id and work_state='open';
    update atlas.work_allocations
      set state='completed',completed_at=coalesce(completed_at,now()),
        updated_at=now()
      where id=v_allocation.id and state='active';
  end if;
  return jsonb_build_object('ok',true,'idempotent',false,
    'contractVersion','connected_person_company_work_result_v1',
    'workItemId',v_work.id,'resultId',v_result.id,
    'resultKind',v_kind,'workState',
      case when v_kind='completed' then 'completed' else 'open' end,
    'acceptanceDecision',v_acceptance.decision,
    'reportMode',v_mode,'responsiblePersonId',
      v_allocation.assignee_canonical_person_id,
    'reporterPersonId',v_actor,'sourceHistoryPreserved',true);
end
$function$;

CREATE OR REPLACE FUNCTION atlas.respond_native_ledger_standing_scope_self_api_v1(p_scope_id uuid, p_decision text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
 v_self uuid:=atlas.current_person_id_v1();
 v_scope atlas.company_work_standing_assignment_scopes%ROWTYPE;
 v_decision text:=lower(btrim(coalesce(p_decision,'')));
BEGIN
 IF auth.uid() IS NULL OR v_self IS NULL OR p_scope_id IS NULL OR
    v_decision NOT IN ('accept','decline') THEN
   RAISE EXCEPTION 'Signed-in Person and exact decision required' USING ERRCODE='42501';
 END IF;
 SELECT * INTO v_scope FROM atlas.company_work_standing_assignment_scopes
    WHERE id=p_scope_id FOR UPDATE;
 IF v_scope.id IS NOT NULL AND atlas.is_institutional_pilot_routing_internal_v1(v_scope.organization_id,v_scope.ledger_id) THEN
  PERFORM atlas.existing_person_claim_signed_actor_v1();
  IF v_scope.worker_person_id IS DISTINCT FROM v_self OR v_scope.worker_membership_id IS NOT NULL
  OR NOT atlas.person_has_native_ledger_connection_v1(v_scope.organization_id,v_scope.ledger_id,v_self)
  OR (v_scope.valid_until IS NOT NULL AND v_scope.valid_until<=now())
  OR NOT atlas.pilot_standing_issuer_current_internal_v1(v_scope.organization_id,v_scope.ledger_id,v_scope.proposed_by_person_id,true)
  THEN RAISE EXCEPTION 'Pilot standing proposal unavailable' USING ERRCODE='42501'; END IF;
  IF (v_scope.scope_state='active' AND v_decision='accept' AND v_scope.accepted_by_person_id=v_self)
  OR (v_scope.scope_state='declined' AND v_decision='decline') THEN
   RETURN jsonb_build_object('ok',true,'contractVersion','native_ledger_standing_scope_v1','scopeId',v_scope.id,'state',v_scope.scope_state,'idempotent',true,'assignmentCreated',false);
  END IF;
 END IF;
 IF v_scope.id IS NULL OR v_scope.worker_person_id IS DISTINCT FROM v_self OR
    v_scope.scope_state<>'proposed' OR v_scope.worker_membership_id IS NOT NULL THEN
   RAISE EXCEPTION 'No available native Person standing proposal' USING ERRCODE='42501';
 END IF;
 IF v_decision='decline' THEN
   UPDATE atlas.company_work_standing_assignment_scopes
     SET scope_state='declined',declined_at=now()
     WHERE id=v_scope.id;
   RETURN jsonb_build_object('ok',true,'contractVersion','native_ledger_standing_scope_v1',
     'scopeId',v_scope.id,'state','declined','assignmentCreated',false);
 END IF;
 IF (v_scope.valid_until IS NOT NULL AND v_scope.valid_until<=now()) OR
    NOT atlas.person_has_native_ledger_connection_v1(
      v_scope.organization_id,v_scope.ledger_id,v_self) THEN
   RAISE EXCEPTION 'Original Ledger connection or proposal is no longer effective'
     USING ERRCODE='23514';
 END IF;
 UPDATE atlas.company_work_standing_assignment_scopes SET
   scope_state='active',accepted_at=now(),accepted_by_person_id=v_self
   WHERE id=v_scope.id;
 RETURN jsonb_build_object('ok',true,'contractVersion','native_ledger_standing_scope_v1',
   'scopeId',v_scope.id,'state','active','personConsentRecorded',true,
   'assignmentCreated',false,'employeeSeatRequired',false);
END
$function$;

DO $original_disclosure$
BEGIN
 IF (SELECT md5(p.prosrc) FROM pg_proc p WHERE p.oid=to_regprocedure('atlas.person_original_work_identity_disclosed_self_v1(uuid,uuid,uuid,uuid)')) IS DISTINCT FROM 'b53a4c39d5af2c2c55661588bb7af682'
 THEN RAISE EXCEPTION 'Original Work disclosure source drift' USING ERRCODE='23514'; END IF;
END;
$original_disclosure$;
CREATE OR REPLACE FUNCTION atlas.person_original_work_identity_disclosed_self_v1(p_organization_id uuid, p_ledger_id uuid, p_work_item_id uuid, p_person_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 SELECT coalesce(auth.uid() IS NOT NULL
  AND atlas.current_person_id_v1()=p_person_id
  AND (NOT atlas.is_institutional_pilot_routing_internal_v1(p_organization_id,p_ledger_id) OR atlas.pilot_signed_session_current_internal_v1())
  AND atlas.person_has_native_ledger_connection_v1(p_organization_id,p_ledger_id,p_person_id)
  AND NOT EXISTS(
    SELECT 1 FROM atlas.work_item_context_links l
    WHERE l.organization_id=p_organization_id AND l.work_item_id=p_work_item_id
      AND l.subject_domain='spatial' AND l.subject_kind='growing_object'
      AND (
       NOT atlas.has_current_subject_disclosure_v1(
         p_ledger_id,p_person_id,l.subject_domain,l.subject_kind,l.subject_id,'identity')
       OR NOT atlas.has_current_subject_disclosure_v1(
         p_ledger_id,p_person_id,l.subject_domain,l.subject_kind,l.subject_id,'condition')
      )
  ),false);
$function$;
COMMIT;
