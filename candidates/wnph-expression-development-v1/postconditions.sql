BEGIN;

DO $acceptance$
DECLARE
  v_work_id uuid;
  v_other_work_id uuid;
  v_expr_id uuid;
  v_other_expr_id uuid;
  v_workspace jsonb;
  v_result jsonb;
  v_replay jsonb;
  v_packet jsonb;
  v_profile jsonb;
  v_profile_id uuid;
  v_decision_event_id uuid;
  v_block_event_id uuid;
  v_old_decision_id uuid;
  v_new_decision_id uuid;
  v_expected_failure boolean := false;
  v_revision integer;
  v_work_key text := 'synthetic:expression-development-acceptance';
  v_other_work_key text := 'synthetic:expression-development-member';
  v_expr_key text := 'synthetic:expression-development-acceptance:e1';
  v_other_expr_key text := 'synthetic:expression-development-member:e1';
  v_workspace_key text := 'synthetic:expression-development-acceptance';
  v_profile_key text := 'synthetic:methodology-profile';
  v_profile_data jsonb := jsonb_build_object(
    'audience', jsonb_build_array('synthetic'),
    'purpose', 'acceptance only',
    'language', 'en',
    'voice', 'synthetic',
    'fidelity_requirements', jsonb_build_array('preserve'),
    'naming_conventions', jsonb_build_object(),
    'interpretive_constraints', jsonb_build_array('do not promote'),
    'illustration_direction', jsonb_build_object(),
    'uncertainty_policy', 'retain unresolved states',
    'permitted_operations', jsonb_build_array('draft')
  );
BEGIN
  IF has_schema_privilege('anon','wnph','USAGE') OR has_schema_privilege('authenticated','wnph','USAGE') THEN
    RAISE EXCEPTION 'acceptance: client roles unexpectedly have wnph schema usage';
  END IF;
  IF has_function_privilege('anon','public.wnph_record_expression_development_operation_v1(text,integer,text,jsonb)','EXECUTE')
     OR has_function_privilege('authenticated','public.wnph_record_expression_development_operation_v1(text,integer,text,jsonb)','EXECUTE') THEN
    RAISE EXCEPTION 'acceptance: public/authenticated can execute private write RPC';
  END IF;

  INSERT INTO wnph.historical_works(canonical_key,canonical_label,work_type,language_code,status)
  VALUES (v_work_key,'Synthetic acceptance Work','literary','en','private_developing') RETURNING id INTO v_work_id;
  INSERT INTO wnph.historical_works(canonical_key,canonical_label,work_type,language_code,status)
  VALUES (v_other_work_key,'Synthetic member Work','literary','ga','private_developing') RETURNING id INTO v_other_work_id;
  INSERT INTO wnph.expressions(canonical_key,work_id,expression_type,language_code,status)
  VALUES (v_other_expr_key,v_other_work_id,'translation','en','private_developing') RETURNING id INTO v_other_expr_id;

  v_workspace := public.wnph_create_expression_development_workspace_v1(
    v_workspace_key,v_work_key,v_expr_key,'functional_translation','functional_translation'
  );
  v_expr_id := (v_workspace->>'expression_id')::uuid;
  IF (SELECT status FROM wnph.expressions WHERE id=v_expr_id) <> 'private_developing' THEN
    RAISE EXCEPTION 'acceptance: new Expression is not private_developing';
  END IF;
  v_replay := public.wnph_create_expression_development_workspace_v1(
    v_workspace_key,v_work_key,v_expr_key,'functional_translation','functional_translation'
  );
  IF coalesce((v_replay->>'idempotent_replay')::boolean,false) IS NOT TRUE THEN
    RAISE EXCEPTION 'acceptance: workspace creation replay was not idempotent';
  END IF;

  v_block_event_id := gen_random_uuid();
  v_result := public.wnph_record_expression_development_operation_v1(
    v_workspace_key,0,'synthetic:op-1',jsonb_build_array(
      jsonb_build_object(
        'event_id',v_block_event_id,'event_kind','manuscript_block','record_key','chapter-1:p-1',
        'payload',jsonb_build_object('block_type','paragraph','ordinal',1,'text_content','Synthetic private paragraph.',
          'source_refs',jsonb_build_array(),'evidence_status','private_working')
      ),
      jsonb_build_object(
        'event_id',gen_random_uuid(),'event_kind','missing_material','record_key','chapter-2:missing',
        'payload',jsonb_build_object('location','Chapter 2, paragraph range unknown','why_missing','synthetic test fixture',
          'recovery_status','not_located')
      ),
      jsonb_build_object(
        'event_id',gen_random_uuid(),'event_kind','continuity_entity','record_key','ring-a',
        'payload',jsonb_build_object('entity_type','object','label','Synthetic ring','identity_status','candidate')
      ),
      jsonb_build_object(
        'event_id',gen_random_uuid(),'event_kind','continuity_state','record_key','ring-a:state-1',
        'payload',jsonb_build_object('entity_key','ring-a','state_or_condition','held by participant A',
          'operation','custody transfer recorded as synthetic')
      )
    )
  );
  IF (v_result->>'revision')::integer <> 1 OR jsonb_array_length(v_result->'events') <> 4 THEN
    RAISE EXCEPTION 'acceptance: operation did not return stable event identities and revision';
  END IF;
  v_replay := public.wnph_record_expression_development_operation_v1(
    v_workspace_key,0,'synthetic:op-1',jsonb_build_array(
      jsonb_build_object('event_id',v_block_event_id,'event_kind','manuscript_block','record_key','chapter-1:p-1',
        'payload',jsonb_build_object('block_type','paragraph','ordinal',1,'text_content','Synthetic private paragraph.',
          'source_refs',jsonb_build_array(),'evidence_status','private_working')),
      jsonb_build_object('event_id',(v_result->'events'->1->>'event_id')::uuid,'event_kind','missing_material','record_key','chapter-2:missing',
        'payload',jsonb_build_object('location','Chapter 2, paragraph range unknown','why_missing','synthetic test fixture','recovery_status','not_located')),
      jsonb_build_object('event_id',(v_result->'events'->2->>'event_id')::uuid,'event_kind','continuity_entity','record_key','ring-a',
        'payload',jsonb_build_object('entity_type','object','label','Synthetic ring','identity_status','candidate')),
      jsonb_build_object('event_id',(v_result->'events'->3->>'event_id')::uuid,'event_kind','continuity_state','record_key','ring-a:state-1',
        'payload',jsonb_build_object('entity_key','ring-a','state_or_condition','held by participant A','operation','custody transfer recorded as synthetic'))
    )
  );
  IF coalesce((v_replay->>'idempotent_replay')::boolean,false) IS NOT TRUE THEN
    RAISE EXCEPTION 'acceptance: exact operation replay was not idempotent';
  END IF;

  v_packet := public.wnph_expression_development_packet_v1(v_workspace_key,NULL);
  IF v_packet#>>'{authority_boundary,source_verified}' <> 'false'
     OR v_packet#>>'{authority_boundary,publication_admitted}' <> 'false'
     OR v_packet#>>'{authority_boundary,publication_released}' <> 'false'
     OR jsonb_array_length(v_packet#>'{authoritative_records,manuscript_blocks}') <> 1
     OR jsonb_array_length(v_packet#>'{authoritative_records,missing_material_records}') <> 1
     OR jsonb_array_length(v_packet#>'{authoritative_records,continuity_entities}') <> 1
     OR jsonb_array_length(v_packet#>'{authoritative_records,continuity_states}') <> 1 THEN
    RAISE EXCEPTION 'acceptance: packet lost private state, missing material, or continuity records';
  END IF;

  v_expected_failure := false;
  BEGIN
    PERFORM public.wnph_record_expression_development_operation_v1(
      v_workspace_key,0,'synthetic:stale',jsonb_build_array(
        jsonb_build_object('event_id',gen_random_uuid(),'event_kind','next_step','record_key','next',
          'payload',jsonb_build_object('operation','continue','continuation_point','synthetic'))
      )
    );
  EXCEPTION WHEN SQLSTATE '40001' THEN v_expected_failure := true;
  END;
  IF NOT v_expected_failure THEN RAISE EXCEPTION 'acceptance: stale revision was not rejected'; END IF;

  v_result := public.wnph_record_expression_development_operation_v1(
    v_workspace_key,1,'synthetic:composition',jsonb_build_array(
      jsonb_build_object('event_id',gen_random_uuid(),'event_kind','composition_member','record_key','member-1',
        'payload',jsonb_build_object('member_expression_key',v_other_expr_key,'membership_status','included','sequence_ordinal',1))
    )
  );
  v_result := public.wnph_record_expression_development_operation_v1(
    v_workspace_key,2,'synthetic:cross-work-reference',jsonb_build_array(
      jsonb_build_object('event_id',gen_random_uuid(),'event_kind','manuscript_block','record_key','chapter-1:p-2',
        'payload',jsonb_build_object('block_type','paragraph','ordinal',2,'text_content','Synthetic composition paragraph.',
          'source_refs',jsonb_build_array(jsonb_build_object('expression_key',v_other_expr_key)),'evidence_status','private_working'))
    )
  );

  v_profile := public.wnph_record_expression_development_profile_v1(
    v_profile_key,1,'methodology','synthetic-method',NULL,'synthetic:owner',v_profile_data
  );
  v_profile_id := (v_profile->>'profile_id')::uuid;
  v_decision_event_id := gen_random_uuid();
  v_old_decision_id := gen_random_uuid();
  v_result := public.wnph_record_expression_development_operation_v1(
    v_workspace_key,3,'synthetic:profile-adoption-decision',jsonb_build_array(
      jsonb_build_object('event_id',v_decision_event_id,'event_kind','editorial_decision','record_key','methodology-adoption',
        'payload',jsonb_build_object('issue','Adopt synthetic methodology','selected','adopted','alternatives',jsonb_build_array(),
          'rationale','Synthetic acceptance record','authority','owner','evidence_status','owner_editorial_preference',
          'profile_key',v_profile_key,'profile_version',1,'dependencies',jsonb_build_array()))
    )
  );
  PERFORM public.wnph_set_expression_development_methodology_v1(
    v_workspace_key,v_profile_id,'adopted',v_decision_event_id,NULL
  );

  v_profile := public.wnph_record_expression_development_profile_v1(
    v_profile_key,2,'methodology','synthetic-method',NULL,'synthetic:owner',v_profile_data,v_profile_id
  );
  v_packet := public.wnph_expression_development_packet_v1(v_workspace_key,NULL);
  IF NOT EXISTS (
    SELECT 1 FROM jsonb_array_elements(v_packet#>'{authoritative_records,editorial_profiles}') p
    WHERE p->>'profile_id'=v_profile_id::text AND coalesce((p->>'explicit_method_adoption')::boolean,false)
  ) OR EXISTS (
    SELECT 1 FROM jsonb_array_elements(v_packet#>'{authoritative_records,editorial_profiles}') p
    WHERE p->>'profile_id'=v_profile->>'profile_id'
  ) THEN
    RAISE EXCEPTION 'acceptance: profile version was not bound to exact adoption';
  END IF;

  v_block_event_id := gen_random_uuid();
  v_result := public.wnph_record_expression_development_operation_v1(
    v_workspace_key,4,'synthetic:decision-with-dependencies',jsonb_build_array(
      jsonb_build_object('event_id',v_old_decision_id,'event_kind','editorial_decision','record_key','ring-identity',
        'payload',jsonb_build_object('issue','Synthetic identity','selected','candidate A','alternatives',jsonb_build_array('candidate B'),
          'rationale','Synthetic uncertainty','authority','owner','evidence_status','owner_editorial_preference',
          'dependencies',jsonb_build_array(jsonb_build_object('event_kind','manuscript_block','record_key','chapter-1:p-1'))))
    )
  );
  v_new_decision_id := gen_random_uuid();
  v_result := public.wnph_record_expression_development_operation_v1(
    v_workspace_key,5,'synthetic:decision-supersession',jsonb_build_array(
      jsonb_build_object('event_id',v_new_decision_id,'event_kind','editorial_decision','record_key','ring-identity',
        'supersedes_event_id',v_old_decision_id,
        'payload',jsonb_build_object('issue','Synthetic identity','selected','candidate B','alternatives',jsonb_build_array('candidate A'),
          'rationale','Synthetic supersession','authority','owner','evidence_status','owner_editorial_preference','dependencies',jsonb_build_array()))
    )
  );
  v_packet := public.wnph_expression_development_packet_v1(v_workspace_key,NULL);
  IF jsonb_array_length(v_packet#>'{authoritative_records,reconsideration_queue}') <> 1
     OR EXISTS (SELECT 1 FROM jsonb_array_elements(v_packet#>'{authoritative_records,editorial_decisions}') d WHERE d->>'event_id'=v_old_decision_id::text) THEN
    RAISE EXCEPTION 'acceptance: superseded decision is still active or dependency review was not queued';
  END IF;
END;
$acceptance$;

ROLLBACK;
