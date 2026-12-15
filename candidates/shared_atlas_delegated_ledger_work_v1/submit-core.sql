CREATE OR REPLACE FUNCTION atlas.submit_ledger_work_operation_core_v1(p_actor_user_id uuid,p_actor_principal_id uuid,p_ledger_id uuid, p_title text, p_attention_date_proposal date, p_source_action_id text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE who uuid;principal uuid;organization uuid;n integer;
 t text:=nullif(btrim(coalesce(p_title,'')),'');
 action text:=nullif(btrim(coalesce(p_source_action_id,'')),'');
 intake atlas.ledger_work_intakes%rowtype;work atlas.work_items%rowtype;
 new_now boolean:=false;stable text;
BEGIN
 SELECT c.person_id,c.organization_id INTO STRICT who,organization
 FROM atlas.operational_ledger_work_context_v1(p_actor_user_id,p_actor_principal_id,p_ledger_id) c;
 principal:=p_actor_principal_id;
 IF p_ledger_id IS NULL OR t IS NULL OR length(t)>500
    OR action IS NULL OR length(action)>128
 THEN RAISE EXCEPTION 'Exact Ledger, task text and source action required' USING errcode='22023';END IF;
 IF NOT atlas.principal_has_ledger_authority_v1(principal,p_ledger_id)
 THEN PERFORM atlas.current_active_ledger_seat_v1(p_ledger_id);END IF;
 SELECT count(*),(array_agg(lop.organization_id))[1] INTO n,organization
 FROM atlas.ledger_organization_participations lop
 JOIN atlas.ledgers l ON l.id=lop.ledger_id AND l.status='active'
 JOIN ledger.ledgers nl ON nl.id=lop.ledger_id AND nl.ledger_state='active' AND nl.retired_at IS NULL
 WHERE lop.ledger_id=p_ledger_id AND lop.status='active' AND lop.ended_at IS NULL
   AND lop.participation_kind IN ('governing','operating');
 IF n<>1 OR NOT(
    atlas.person_has_native_ledger_connection_v1(organization,p_ledger_id,who)
    OR atlas.principal_has_ledger_authority_v1(principal,p_ledger_id))
 THEN RAISE EXCEPTION 'Not admitted to exact Ledger' USING errcode='42501';END IF;
 IF NOT EXISTS(SELECT 1 FROM atlas.principal_ledger_authorities a
   JOIN atlas.principals p ON p.id=a.principal_id AND p.status='active'
   WHERE a.ledger_id=p_ledger_id AND a.authority_kind='root_governing' AND a.status='active')
 THEN RAISE EXCEPTION 'Ledger has no active root review' USING errcode='23514';END IF;
 IF NOT EXISTS(SELECT 1 FROM atlas.work_result_contract_policies policy
   WHERE policy.contract_key='ordinary_company_work_worker_attestation_v1'
   AND policy.active AND policy.source_domain='organization'
   AND policy.acceptance_mode='worker_attestation')
 THEN RAISE EXCEPTION 'Original Work contract unavailable' USING errcode='23514';END IF;
 PERFORM pg_advisory_xact_lock(hashtextextended('atlas.ledger.intake:'||who||':'||action,0));
 SELECT * INTO intake FROM atlas.ledger_work_intakes
   WHERE submitted_by_person_id=who AND source_action_id=action FOR UPDATE;
 IF intake.id IS NULL THEN
   new_now:=true;
   stable:='ledger-intake:'||md5(who::text||':'||action);
   intake.id:=gen_random_uuid();
   INSERT INTO atlas.work_items(organization_id,title,work_state,source_object_type,
     source_object_id,created_by_user_id,stable_key,metadata,result_contract_key)
   VALUES(organization,t,'open','ledger_work_intake',intake.id,p_actor_user_id,stable,
     jsonb_build_object('sourceContract','ledger_work_intake_v1','custody','institutional',
       'unassignedAtIntake',true,'attentionDateIsProposalOnly',true),
     'ordinary_company_work_worker_attestation_v1') RETURNING * INTO work;
   INSERT INTO atlas.company_work_native_ledger_relevance(
     organization_id,work_item_id,ledger_id,evidence_kind,attestation_source_ref,
     attestation_reason,established_by_person_id)
   VALUES(organization,work.id,p_ledger_id,'participant_attested',
     'atlas.work_items:'||work.id::text,
     'A canonical Person submitted unassigned Work under an exact signed Ledger delegation.',who);
   INSERT INTO atlas.company_work_result_contract_bindings_v1(
     organization_id,ledger_id,work_item_id,actor_person_id,actor_membership_id,
     contract_key,reason)
   VALUES(organization,p_ledger_id,work.id,who,NULL,
     'ordinary_company_work_worker_attestation_v1',
     'Original unassigned Ledger Work submitted for root review.');
   INSERT INTO atlas.ledger_work_intakes(id,organization_id,ledger_id,work_item_id,
     submitted_by_person_id,source_action_id,attention_date_proposal)
   VALUES(intake.id,organization,p_ledger_id,work.id,who,action,p_attention_date_proposal)
   RETURNING * INTO intake;
 ELSE
   SELECT * INTO work FROM atlas.work_items WHERE id=intake.work_item_id;
   IF intake.organization_id IS DISTINCT FROM organization
       OR intake.ledger_id IS DISTINCT FROM p_ledger_id
       OR intake.attention_date_proposal IS DISTINCT FROM p_attention_date_proposal
       OR work.title IS DISTINCT FROM t OR work.work_state IS DISTINCT FROM 'open'
   THEN RAISE EXCEPTION 'Source action belongs to different original Work' USING errcode='23505';END IF;
 END IF;
 RETURN jsonb_build_object('ok',true,'contractVersion','ledger_work_intake_v1',
   'intakeId',intake.id,'workItemId',work.id,'ledgerId',p_ledger_id,
   'attentionDateProposal',intake.attention_date_proposal,
   'reviewState',intake.review_state,'createdNow',new_now,
   'newPersonCreated',false,'assignedToPerson',false,
   'personDayPlacementEstablished',false,
   'notificationKind','private_ledger_root_inbox');
END;
$function$;
REVOKE ALL ON FUNCTION atlas.submit_ledger_work_operation_core_v1(uuid,uuid,uuid,text,date,text) FROM PUBLIC,anon,authenticated,service_role;
