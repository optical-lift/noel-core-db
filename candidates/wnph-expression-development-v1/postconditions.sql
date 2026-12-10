BEGIN;

DO $acceptance$
DECLARE
  v_workspace jsonb;
  v_empty_workspace jsonb;
  v_result jsonb;
  v_packet jsonb;
  v_page jsonb;
  v_replay jsonb;
  v_profile jsonb;
  v_profile_id uuid;
  v_profile_v2 jsonb;
  v_profile_v2_id uuid;
  v_methodology_v1_application_id uuid;
  v_methodology_v2_decision_id uuid := gen_random_uuid();
  v_work_id uuid;
  v_other_work_id uuid;
  v_expr_id uuid;
  v_other_expr_id uuid;
  v_existing_public_expression_id uuid;
  v_existing_public_asset_id uuid;
  v_wish_title_before jsonb;
  v_wish_chapter_before jsonb;
  v_wish_library_before jsonb;
  v_media_placement_id uuid := gen_random_uuid();
  v_media_placement_key text := 'synthetic-unreleased-media-'||gen_random_uuid()::text;
  v_block_id uuid := gen_random_uuid();
  v_second_block_id uuid;
  v_old_decision_id uuid := gen_random_uuid();
  v_new_decision_id uuid := gen_random_uuid();
  v_visual_decision_id uuid := gen_random_uuid();
  v_expected_failure boolean;
  v_check_role text;
  v_check_view text;
  v_revision integer;
  v_hash text := repeat('a',64);
  v_profile_key text := 'synthetic:methodology-profile';
  v_workspace_key text := 'synthetic:expression-development-acceptance';
  v_work_key text := 'synthetic:expression-development-acceptance';
  v_expr_key text := 'synthetic:expression-development-acceptance:e1';
  v_other_work_key text := 'synthetic:expression-development-other';
  v_other_expr_key text := 'synthetic:expression-development-other:e1';
  v_profile_data jsonb := jsonb_build_object(
    'audience',jsonb_build_array('synthetic'),'purpose','acceptance only','language','en','voice','synthetic',
    'fidelity_requirements',jsonb_build_array('preserve'),'naming_conventions',jsonb_build_object(),
    'interpretive_constraints',jsonb_build_array('do not promote'),'illustration_direction',jsonb_build_object(),
    'uncertainty_policy','retain unresolved states','permitted_operations',jsonb_build_array('draft'));
  v_asset_identity jsonb := jsonb_build_object('asset_key','synthetic:cover','version','1','sha256',repeat('b',64),'private_storage_uri','private://synthetic/cover-v1');
  v_release_one_id uuid := gen_random_uuid();
  v_release_two_id uuid := gen_random_uuid();
  v_release_three_id uuid := gen_random_uuid();
  v_ambiguous_release_one_id uuid := gen_random_uuid();
  v_ambiguous_release_two_id uuid := gen_random_uuid();
  v_corrupt_release_id uuid := gen_random_uuid();
  v_mismatched_identity_release_id uuid := gen_random_uuid();
  v_frozen_one jsonb := jsonb_build_object(
    'bibliographic',jsonb_build_object('title','Synthetic authorized title v1','work_type','children'),
    'rights',jsonb_build_array(jsonb_build_object('status','synthetic approved')),
    'chapters',jsonb_build_array(jsonb_build_object('chapter_number',1,'chapter_label','CHAPTER I',
      'chapter_title','Synthetic first chapter','chapter_block_key','synthetic:chapter-1')),
    'ordered_blocks',jsonb_build_array(
      jsonb_build_object('block_key','synthetic:chapter-1','render_path','chapter-1','block_type','chapter'),
      jsonb_build_object('block_key','synthetic:chapter-1:p-1','render_path','chapter-1.1','block_type','paragraph','text_content','APPROVED_PUBLIC_TEXT')),
    'media_placements',jsonb_build_array(jsonb_build_object('media_role','cover','sequence_ordinal',1,
      'anchor_data',jsonb_build_object('chapter_number',1),'image',jsonb_build_object('asset_key','approved-public-cover'))),
    'public_provenance',jsonb_build_object('status','synthetic authorized release'));
  v_frozen_two jsonb := jsonb_build_object(
    'bibliographic',jsonb_build_object('title','Synthetic authorized title v2','work_type','children'),
    'rights',jsonb_build_array(jsonb_build_object('status','synthetic approved')),
    'chapters',jsonb_build_array(jsonb_build_object('chapter_number',1,'chapter_label','CHAPTER I',
      'chapter_title','Synthetic revised chapter','chapter_block_key','synthetic:chapter-1')),
    'ordered_blocks',jsonb_build_array(
      jsonb_build_object('block_key','synthetic:chapter-1','render_path','chapter-1','block_type','chapter'),
      jsonb_build_object('block_key','synthetic:chapter-1:p-1','render_path','chapter-1.1','block_type','paragraph','text_content','APPROVED_PUBLIC_TEXT_V2')),
    'media_placements',jsonb_build_array(jsonb_build_object('media_role','cover','sequence_ordinal',1,
      'anchor_data',jsonb_build_object('chapter_number',1),'image',jsonb_build_object('asset_key','approved-public-cover-v2'))),
    'public_provenance',jsonb_build_object('status','synthetic separately authorized successor'));
  v_public jsonb;
  v_chapter jsonb;
  v_library jsonb;
  v_review_block_id uuid := gen_random_uuid();
BEGIN
  IF has_schema_privilege('anon','wnph','USAGE') OR has_schema_privilege('authenticated','wnph','USAGE') THEN
    RAISE EXCEPTION 'acceptance: client roles unexpectedly have wnph schema usage';
  END IF;
  IF position('FOR UPDATE' IN upper(pg_get_functiondef('public.wnph_record_expression_development_operation_v1(text,integer,text,jsonb)'::regprocedure)))=0
     OR position('SELECT * INTO V_OPERATION' IN upper(pg_get_functiondef('public.wnph_record_expression_development_operation_v1(text,integer,text,jsonb)'::regprocedure)))
        <= position('FOR UPDATE' IN upper(pg_get_functiondef('public.wnph_record_expression_development_operation_v1(text,integer,text,jsonb)'::regprocedure)))
     OR position('IS DISTINCT FROM v_workspace.current_revision' IN pg_get_functiondef('public.wnph_record_expression_development_operation_v1(text,integer,text,jsonb)'::regprocedure))=0 THEN
    RAISE EXCEPTION 'acceptance: workspace lock must precede replay/revision checks and stale revision guard must exist';
  END IF;
  IF has_function_privilege('anon','public.wnph_create_expression_development_workspace_v1(text,text,text,text,text,text,text,text,text)','EXECUTE')
     OR has_function_privilege('authenticated','public.wnph_create_expression_development_workspace_v1(text,text,text,text,text,text,text,text,text)','EXECUTE')
     OR has_function_privilege('anon','public.wnph_record_expression_development_profile_v1(text,integer,text,text,text,text,jsonb,uuid)','EXECUTE')
     OR has_function_privilege('authenticated','public.wnph_record_expression_development_profile_v1(text,integer,text,text,text,text,jsonb,uuid)','EXECUTE')
     OR has_function_privilege('anon','public.wnph_set_expression_development_methodology_v1(text,uuid,text,uuid,uuid)','EXECUTE')
     OR has_function_privilege('authenticated','public.wnph_set_expression_development_methodology_v1(text,uuid,text,uuid,uuid)','EXECUTE')
     OR has_function_privilege('anon','public.wnph_record_expression_development_operation_v1(text,integer,text,jsonb)','EXECUTE')
     OR has_function_privilege('authenticated','public.wnph_record_expression_development_operation_v1(text,integer,text,jsonb)','EXECUTE')
     OR has_function_privilege('anon','public.wnph_expression_development_packet_v2(text,text[],integer,text,integer,integer,integer,integer,uuid,integer,integer)','EXECUTE')
     OR has_function_privilege('authenticated','public.wnph_expression_development_packet_v2(text,text[],integer,text,integer,integer,integer,integer,uuid,integer,integer)','EXECUTE') THEN
    RAISE EXCEPTION 'acceptance: client roles can execute private Expression Development operations';
  END IF;
  IF has_table_privilege('anon','public.v_wnph_expression_media_input_v1','SELECT')
     OR has_table_privilege('authenticated','public.v_wnph_expression_media_input_v1','SELECT')
     OR has_table_privilege('anon','public.v_wnph_expression_media_input_v1','INSERT')
     OR has_table_privilege('authenticated','public.v_wnph_expression_media_input_v1','UPDATE')
     OR has_table_privilege('anon','public.v_wnph_expression_media_receipts_v1','SELECT')
     OR has_table_privilege('authenticated','public.v_wnph_expression_media_receipts_v1','SELECT')
     OR has_table_privilege('anon','public.v_wnph_expression_publication_raster_input_v1','SELECT')
     OR has_table_privilege('authenticated','public.v_wnph_expression_publication_raster_input_v1','SELECT')
     OR has_table_privilege('anon','public.v_wnph_expression_render_input_v1','SELECT')
     OR has_table_privilege('authenticated','public.v_wnph_expression_render_input_v1','SELECT')
     OR has_table_privilege('anon','public.v_wnph_publication_expression_master_v1','SELECT')
     OR has_table_privilege('authenticated','public.v_wnph_publication_expression_master_v1','SELECT')
     OR has_function_privilege('anon','public.wnph_publication_expression_snapshot_v4(text)','EXECUTE')
     OR has_function_privilege('authenticated','public.wnph_publication_expression_snapshot_v4(text)','EXECUTE') THEN
    RAISE EXCEPTION 'acceptance: client roles can read mutable publication inputs';
  END IF;
  FOREACH v_check_role IN ARRAY ARRAY['anon','authenticated'] LOOP
    FOREACH v_check_view IN ARRAY ARRAY['v_wnph_expression_media_input_v1','v_wnph_expression_media_receipts_v1',
      'v_wnph_expression_publication_raster_input_v1','v_wnph_expression_render_input_v1','v_wnph_publication_expression_master_v1'] LOOP
      IF has_table_privilege(v_check_role,'public.'||v_check_view,'INSERT')
         OR has_table_privilege(v_check_role,'public.'||v_check_view,'UPDATE')
         OR has_table_privilege(v_check_role,'public.'||v_check_view,'DELETE') THEN
        RAISE EXCEPTION 'acceptance: client role retains DML privilege on mutable publication view';
      END IF;
    END LOOP;
  END LOOP;
  IF EXISTS (SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
    WHERE n.nspname='wnph' AND c.relname=ANY(ARRAY['expression_development_workspaces','expression_development_operations',
      'expression_development_events','expression_development_profiles','expression_development_workspace_profiles'])
      AND (NOT c.relrowsecurity OR has_table_privilege('anon',c.oid,'SELECT') OR has_table_privilege('authenticated',c.oid,'SELECT')
        OR has_table_privilege('service_role',c.oid,'SELECT'))) THEN
    RAISE EXCEPTION 'acceptance: private development storage lost its RLS or direct-table boundary';
  END IF;
  IF has_function_privilege('anon','public.wnph_publication_release_v1(text)','EXECUTE')
     OR has_function_privilege('authenticated','public.wnph_publication_release_v1(text)','EXECUTE')
     OR NOT has_function_privilege('service_role','public.wnph_publication_release_v1(text)','EXECUTE')
     OR NOT has_function_privilege('anon','public.wnph_public_title_v1(text)','EXECUTE')
     OR NOT has_function_privilege('authenticated','public.wnph_public_title_v1(text)','EXECUTE')
     OR NOT has_function_privilege('anon','public.wnph_public_read_chapter_v1(text,integer)','EXECUTE')
     OR NOT has_function_privilege('authenticated','public.wnph_public_read_chapter_v1(text,integer)','EXECUTE')
     OR NOT has_function_privilege('anon','public.wnph_public_library_v1()','EXECUTE')
     OR NOT has_function_privilege('authenticated','public.wnph_public_library_v1()','EXECUTE')
     OR NOT has_function_privilege('service_role','public.wnph_publication_render_packet_v3(text)','EXECUTE')
     OR NOT has_function_privilege('service_role','public.wnph_publication_expression_snapshot_v4(text)','EXECUTE')
     OR NOT has_function_privilege('service_role','public.wnph_create_publication_release_v2(text,text,text,text,jsonb)','EXECUTE')
     OR NOT has_function_privilege('service_role','public.wnph_withdraw_publication_release_v1(text,text,text)','EXECUTE') THEN
    RAISE EXCEPTION 'acceptance: chapter-scoped public readers or governed service rendering/release privileges were not preserved';
  END IF;

  INSERT INTO wnph.historical_works(canonical_key,canonical_label,work_type,language_code,status)
  VALUES (v_work_key,'Synthetic acceptance Work','literary','en','private_developing') RETURNING id INTO v_work_id;
  INSERT INTO wnph.historical_works(canonical_key,canonical_label,work_type,language_code,status)
  VALUES (v_other_work_key,'Synthetic other Work','literary','ga','private_developing') RETURNING id INTO v_other_work_id;
  INSERT INTO wnph.expressions(canonical_key,work_id,expression_type,language_code,status)
  VALUES (v_other_expr_key,v_other_work_id,'translation','en','private_developing') RETURNING id INTO v_other_expr_id;
  v_workspace := public.wnph_create_expression_development_workspace_v1(
    v_workspace_key,v_work_key,v_expr_key,'functional_translation','functional_translation');
  v_expr_id := (v_workspace->>'expression_id')::uuid;
  v_replay := public.wnph_create_expression_development_workspace_v1(
    v_workspace_key,v_work_key,v_expr_key,'functional_translation','functional_translation');
  IF coalesce((v_replay->>'idempotent_replay')::boolean,false) IS NOT TRUE THEN
    RAISE EXCEPTION 'acceptance: exact workspace-create replay was not recognized';
  END IF;
  v_expected_failure := false;
  BEGIN
    PERFORM public.wnph_create_expression_development_workspace_v1(
      v_workspace_key,v_work_key,v_expr_key,'functional_translation','functional_translation','synthetic:missing-recovery-case');
  EXCEPTION WHEN SQLSTATE '23505' THEN v_expected_failure := true; END;
  IF NOT v_expected_failure THEN RAISE EXCEPTION 'acceptance: workspace-create replay with a different recovery-case identity was accepted'; END IF;
  v_expected_failure := false;
  BEGIN
    PERFORM public.wnph_create_expression_development_workspace_v1(
      v_workspace_key,v_work_key,v_expr_key,'functional_translation','functional_translation',NULL,NULL,NULL,'fr');
  EXCEPTION WHEN SQLSTATE '23505' THEN v_expected_failure := true; END;
  IF NOT v_expected_failure THEN RAISE EXCEPTION 'acceptance: workspace-create replay with a different Expression language was accepted'; END IF;
  IF (SELECT status FROM wnph.expressions WHERE id=v_expr_id)<>'private_developing' THEN
    RAISE EXCEPTION 'acceptance: developing Expression is not private';
  END IF;

  v_result := public.wnph_record_expression_development_operation_v1(v_workspace_key,0,'synthetic:op-1',jsonb_build_array(
    jsonb_build_object('event_id',v_block_id,'event_kind','manuscript_block','record_key','chapter-1:p-1',
      'payload',jsonb_build_object('block_type','paragraph','ordinal',1,'text_content','Synthetic private paragraph.',
        'content_origin','owner_provided','source_refs',jsonb_build_array(),'evidence_status','private_working')),
    jsonb_build_object('event_id',gen_random_uuid(),'event_kind','missing_material','record_key','chapter-2:missing',
      'payload',jsonb_build_object('location','Chapter 2, paragraph range unknown','why_missing','synthetic fixture','recovery_status','not_located')),
    jsonb_build_object('event_id',gen_random_uuid(),'event_kind','continuity_entity','record_key','ring-a',
      'payload',jsonb_build_object('entity_type','object','label','Synthetic ring','identity_status','candidate')),
    jsonb_build_object('event_id',gen_random_uuid(),'event_kind','continuity_state','record_key','ring-a:state-1',
      'payload',jsonb_build_object('entity_key','ring-a','state_or_condition','held by participant A','operation','synthetic custody change'))));
  IF (v_result->>'revision')::integer<>1 THEN RAISE EXCEPTION 'acceptance: first operation did not advance revision'; END IF;
  v_replay := public.wnph_record_expression_development_operation_v1(v_workspace_key,0,'synthetic:op-1',jsonb_build_array(
    jsonb_build_object('event_id',v_block_id,'event_kind','manuscript_block','record_key','chapter-1:p-1',
      'payload',jsonb_build_object('block_type','paragraph','ordinal',1,'text_content','Synthetic private paragraph.',
        'content_origin','owner_provided','source_refs',jsonb_build_array(),'evidence_status','private_working')),
    jsonb_build_object('event_id',(v_result->'events'->1->>'event_id')::uuid,'event_kind','missing_material','record_key','chapter-2:missing',
      'payload',jsonb_build_object('location','Chapter 2, paragraph range unknown','why_missing','synthetic fixture','recovery_status','not_located')),
    jsonb_build_object('event_id',(v_result->'events'->2->>'event_id')::uuid,'event_kind','continuity_entity','record_key','ring-a',
      'payload',jsonb_build_object('entity_type','object','label','Synthetic ring','identity_status','candidate')),
    jsonb_build_object('event_id',(v_result->'events'->3->>'event_id')::uuid,'event_kind','continuity_state','record_key','ring-a:state-1',
      'payload',jsonb_build_object('entity_key','ring-a','state_or_condition','held by participant A','operation','synthetic custody change'))));
  IF coalesce((v_replay->>'idempotent_replay')::boolean,false) IS NOT TRUE THEN RAISE EXCEPTION 'acceptance: exact replay did not return stored operation'; END IF;
  v_expected_failure := false;
  BEGIN
    PERFORM public.wnph_record_expression_development_operation_v1(v_workspace_key,0,'synthetic:op-1',jsonb_build_array(
      jsonb_build_object('event_id',gen_random_uuid(),'event_kind','next_step','record_key','different',
        'payload',jsonb_build_object('operation','continue','continuation_point','different'))));
  EXCEPTION WHEN SQLSTATE '23505' THEN v_expected_failure := true; END;
  IF NOT v_expected_failure THEN RAISE EXCEPTION 'acceptance: conflicting idempotency replay was accepted'; END IF;

  v_expected_failure := false;
  BEGIN
    PERFORM public.wnph_record_expression_development_operation_v1(v_workspace_key,NULL,'synthetic:null-revision',jsonb_build_array(
      jsonb_build_object('event_id',gen_random_uuid(),'event_kind','next_step','record_key','null-revision',
        'payload',jsonb_build_object('operation','continue','continuation_point','synthetic'))));
  EXCEPTION WHEN SQLSTATE '22023' THEN v_expected_failure := true; END;
  IF NOT v_expected_failure THEN RAISE EXCEPTION 'acceptance: NULL expected revision was accepted'; END IF;
  v_expected_failure := false;
  BEGIN
    PERFORM public.wnph_record_expression_development_operation_v1(v_workspace_key,0,'synthetic:stale',jsonb_build_array(
      jsonb_build_object('event_id',gen_random_uuid(),'event_kind','next_step','record_key','stale',
        'payload',jsonb_build_object('operation','continue','continuation_point','synthetic'))));
  EXCEPTION WHEN SQLSTATE '40001' THEN v_expected_failure := true; END;
  IF NOT v_expected_failure THEN RAISE EXCEPTION 'acceptance: stale expected revision was accepted'; END IF;

  v_expected_failure := false;
  BEGIN
    PERFORM public.wnph_record_expression_development_operation_v1(v_workspace_key,1,'synthetic:atomic-rollback',jsonb_build_array(
      jsonb_build_object('event_id',gen_random_uuid(),'event_kind','next_step','record_key','valid-before-failure',
        'payload',jsonb_build_object('operation','continue','continuation_point','synthetic')),
      jsonb_build_object('event_id',gen_random_uuid(),'event_kind','next_step','record_key','invalid-second',
        'payload',jsonb_build_object('operation','continue'))));
  EXCEPTION WHEN SQLSTATE '22023' THEN v_expected_failure := true; END;
  IF NOT v_expected_failure OR EXISTS (SELECT 1 FROM wnph.expression_development_operations WHERE workspace_id=(v_workspace->>'workspace_id')::uuid AND operation_key='synthetic:atomic-rollback')
     OR (SELECT current_revision FROM wnph.expression_development_workspaces WHERE id=(v_workspace->>'workspace_id')::uuid)<>1
     OR EXISTS (SELECT 1 FROM wnph.expression_development_events WHERE workspace_id=(v_workspace->>'workspace_id')::uuid AND record_key='valid-before-failure') THEN
    RAISE EXCEPTION 'acceptance: failed operation did not roll back all events and revision';
  END IF;

  v_expected_failure := false;
  BEGIN
    PERFORM public.wnph_record_expression_development_operation_v1(v_workspace_key,1,'synthetic:malformed-block',jsonb_build_array(
      jsonb_build_object('event_id',gen_random_uuid(),'event_kind','manuscript_block','record_key','malformed',
        'payload',jsonb_build_object('block_type','paragraph','ordinal',4,'text_content','synthetic',
          'source_refs',jsonb_build_array(jsonb_build_object()),'evidence_status','private_working'))));
  EXCEPTION WHEN SQLSTATE '22023' THEN v_expected_failure := true; END;
  IF NOT v_expected_failure THEN RAISE EXCEPTION 'acceptance: malformed empty source reference was accepted'; END IF;
  v_expected_failure := false;
  BEGIN
    PERFORM public.wnph_record_expression_development_operation_v1(v_workspace_key,1,'synthetic:duplicate-decision-dependency',jsonb_build_array(
      jsonb_build_object('event_id',gen_random_uuid(),'event_kind','editorial_decision','record_key','duplicate-dependency',
        'payload',jsonb_build_object('issue','Synthetic duplicate dependency','selected','one','alternatives',jsonb_build_array(),
          'rationale','Synthetic invalid order','authority','owner','evidence_status','owner_editorial_preference','scope','context',
          'dependencies',jsonb_build_array(
            jsonb_build_object('event_id',v_block_id,'event_kind','manuscript_block','record_key','chapter-1:p-1'),
            jsonb_build_object('event_id',v_block_id,'event_kind','manuscript_block','record_key','chapter-1:p-1'))))));
  EXCEPTION WHEN SQLSTATE '22023' THEN v_expected_failure := true; END;
  IF NOT v_expected_failure THEN RAISE EXCEPTION 'acceptance: duplicate decision dependency created ambiguous reconsideration work'; END IF;
  IF (SELECT current_revision FROM wnph.expression_development_workspaces WHERE canonical_key=v_workspace_key)<>1 THEN
    RAISE EXCEPTION 'acceptance: malformed event changed workspace revision';
  END IF;

  v_packet := public.wnph_expression_development_packet_v2(v_workspace_key, NULL, -1, '', 50, 0, -1, 10, NULL, 0, 100);
  IF v_packet#>>'{manuscript_context,selection_state}'<>'block_page_started'
     OR (v_packet#>>'{manuscript_context,total_active_block_count}')::integer<>1
     OR jsonb_array_length(v_packet#>'{manuscript_context,blocks}')<>1 THEN
    RAISE EXCEPTION 'acceptance: continuation packet did not distinguish an existing manuscript from its returned context';
  END IF;
  v_packet := public.wnph_expression_development_packet_v2(v_workspace_key, ARRAY[]::text[], -1, '', 50, 0, -1, 10, NULL, 0, 100);
  IF v_packet#>>'{manuscript_context,selection_state}'<>'empty_selected_context'
     OR (v_packet#>>'{manuscript_context,total_active_block_count}')::integer<>1 THEN
    RAISE EXCEPTION 'acceptance: empty selected context was confused with missing manuscript';
  END IF;
  v_packet := public.wnph_expression_development_packet_v2(v_workspace_key, ARRAY['chapter-1:p-1'], -1, '', 50, 0, -1, 10, NULL, 0, 100);
  IF jsonb_array_length(v_packet#>'{manuscript_context,blocks}')<>1 THEN RAISE EXCEPTION 'acceptance: selected block context was not scoped'; END IF;
  v_empty_workspace := public.wnph_create_expression_development_workspace_v1(
    'synthetic:empty-workspace','synthetic:empty-work','synthetic:empty-expression','translation','translation',
    NULL,'Synthetic empty Work','literary','en');
  v_packet := public.wnph_expression_development_packet_v2('synthetic:empty-workspace',NULL,-1,'',50,0,-1,10,NULL,0,10);
  IF v_packet#>>'{manuscript_context,selection_state}'<>'missing_manuscript'
     OR (v_packet#>>'{manuscript_context,total_active_block_count}')::integer<>0 THEN
    RAISE EXCEPTION 'acceptance: empty workspace was not marked as missing manuscript';
  END IF;
  v_packet := public.wnph_expression_development_packet_v2('synthetic:empty-workspace',ARRAY[]::text[],-1,'',50,0,-1,10,NULL,0,10);
  IF v_packet#>>'{manuscript_context,selection_state}'<>'empty_selected_context' THEN
    RAISE EXCEPTION 'acceptance: deliberately empty context was confused with missing manuscript';
  END IF;

  v_expected_failure := false;
  BEGIN
    PERFORM public.wnph_record_expression_development_operation_v1(v_workspace_key,1,'synthetic:cross-work-without-member',jsonb_build_array(
      jsonb_build_object('event_id',gen_random_uuid(),'event_kind','manuscript_block','record_key','invalid-cross-work',
        'payload',jsonb_build_object('block_type','paragraph','ordinal',9,'text_content','Synthetic invalid cross-work reference.',
          'content_origin','owner_provided','source_refs',jsonb_build_array(jsonb_build_object('expression_key',v_other_expr_key)),
          'evidence_status','private_working'))));
  EXCEPTION WHEN SQLSTATE '55000' THEN v_expected_failure := true; END;
  IF NOT v_expected_failure THEN RAISE EXCEPTION 'acceptance: cross-Work composition reference without membership was accepted'; END IF;

  v_result := public.wnph_record_expression_development_operation_v1(v_workspace_key,1,'synthetic:composition',jsonb_build_array(
    jsonb_build_object('event_id',gen_random_uuid(),'event_kind','composition_member','record_key','member-1',
      'payload',jsonb_build_object('member_expression_key',v_other_expr_key,'membership_status','included','sequence_ordinal',1))));
  v_expected_failure := false;
  BEGIN
    PERFORM public.wnph_record_expression_development_operation_v1(v_workspace_key,2,'synthetic:duplicate-composition-member',jsonb_build_array(
      jsonb_build_object('event_id',gen_random_uuid(),'event_kind','composition_member','record_key','member-duplicate',
        'payload',jsonb_build_object('member_expression_key',v_other_expr_key,'membership_status','included','sequence_ordinal',1))));
  EXCEPTION WHEN SQLSTATE '23505' THEN v_expected_failure := true; END;
  IF NOT v_expected_failure THEN RAISE EXCEPTION 'acceptance: duplicate active composition identity/order was accepted'; END IF;
  v_result := public.wnph_record_expression_development_operation_v1(v_workspace_key,2,'synthetic:cross-work-reference',jsonb_build_array(
    jsonb_build_object('event_id',gen_random_uuid(),'event_kind','manuscript_block','record_key','chapter-1:p-2',
      'payload',jsonb_build_object('block_type','paragraph','ordinal',2,'text_content','Synthetic composition paragraph.',
        'content_origin','owner_provided','source_refs',jsonb_build_array(jsonb_build_object('expression_key',v_other_expr_key)),
        'evidence_status','private_working'))));
  SELECT e.id INTO v_second_block_id FROM wnph.expression_development_events e
    WHERE e.workspace_id=(v_workspace->>'workspace_id')::uuid AND e.event_kind='manuscript_block' AND e.record_key='chapter-1:p-2'
      AND NOT EXISTS (SELECT 1 FROM wnph.expression_development_events c WHERE c.supersedes_event_id=e.id);
  v_packet := public.wnph_expression_development_packet_v2(v_workspace_key, NULL, -1, '', 1, 0, -1, 10, NULL, 0, 100);
  IF coalesce((v_packet#>>'{manuscript_context,block_page,has_more}')::boolean,false) IS NOT TRUE
     OR coalesce((v_packet#>>'{manuscript_context,complete_for_selected_keys}')::boolean,true) IS NOT FALSE
     OR jsonb_array_length(v_packet#>'{manuscript_context,blocks}')<>1 THEN
    RAISE EXCEPTION 'acceptance: manuscript blocks were not paginated for long-book recovery';
  END IF;
  v_packet := public.wnph_expression_development_packet_v2(v_workspace_key, NULL, (v_packet#>>'{manuscript_context,block_page,next_after_ordinal}')::integer, v_packet#>>'{manuscript_context,block_page,next_after_record_key}', 1, 0, -1, 10, NULL, 0, 100);
  IF jsonb_array_length(v_packet#>'{manuscript_context,blocks}')<>1
     OR v_packet#>>'{manuscript_context,blocks,0,record_key}'='chapter-1:p-1'
     OR coalesce((v_packet#>>'{manuscript_context,complete_for_selected_keys}')::boolean,true) IS NOT FALSE
     OR coalesce((v_packet#>>'{manuscript_context,block_page,final_page_for_selected_context}')::boolean,false) IS NOT TRUE THEN
    RAISE EXCEPTION 'acceptance: manuscript block cursor did not advance in stable order';
  END IF;

  -- More than one packet page of support history must return a stable cursor.
  SELECT jsonb_agg(jsonb_build_object('event_id',gen_random_uuid(),'event_kind','next_step','record_key','support-'||g,
    'payload',jsonb_build_object('operation','continue','continuation_point','synthetic-'||g)) ORDER BY g)
  INTO v_page FROM generate_series(1,55) g;
  v_result := public.wnph_record_expression_development_operation_v1(v_workspace_key,3,'synthetic:long-support-history',v_page);
  v_packet := public.wnph_expression_development_packet_v2(v_workspace_key, NULL, -1, '', 50, 0, -1, 10, NULL, 0, 100);
  IF coalesce((v_packet#>>'{support_page,has_more}')::boolean,false) IS NOT TRUE
     OR jsonb_array_length(v_packet->'support_records')<>10
     OR v_packet->'governing_profiles' IS NULL THEN
    RAISE EXCEPTION 'acceptance: support history was not paginated or governing profiles omitted';
  END IF;
  v_packet := public.wnph_expression_development_packet_v2(v_workspace_key, NULL, -1, '', 50, (v_packet#>>'{support_page,next_after_revision}')::integer, (v_packet#>>'{support_page,next_after_event_ordinal}')::integer, 10, NULL, 0, 100);
  IF jsonb_array_length(v_packet->'support_records')<>10 THEN RAISE EXCEPTION 'acceptance: support cursor did not advance'; END IF;

  v_profile := public.wnph_record_expression_development_profile_v1(v_profile_key,1,'methodology','synthetic-method',NULL,'synthetic:owner',v_profile_data);
  v_profile_id := (v_profile->>'profile_id')::uuid;
  v_result := public.wnph_record_expression_development_operation_v1(v_workspace_key,4,'synthetic:method-adoption',jsonb_build_array(
    jsonb_build_object('event_id',v_visual_decision_id,'event_kind','editorial_decision','record_key','methodology-adoption',
      'payload',jsonb_build_object('issue','Adopt synthetic methodology','selected','adopted','alternatives',jsonb_build_array(),
        'rationale','Synthetic acceptance record','authority','owner','evidence_status','owner_editorial_preference',
        'profile_key',v_profile_key,'profile_version',1,'scope','global','dependencies',jsonb_build_array()))));
  v_result := public.wnph_set_expression_development_methodology_v1(v_workspace_key,v_profile_id,'adopted',v_visual_decision_id,NULL);
  v_methodology_v1_application_id := (v_result->>'application_id')::uuid;
  v_packet := public.wnph_expression_development_packet_v2(v_workspace_key, NULL, -1, '', 50, 4, -1, 10, NULL, 0, 100);
  IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements(v_packet->'governing_profiles') p
       WHERE p->>'profile_id'=v_profile_id::text AND p->>'profile_version'='1'
         AND p#>>'{profile_data,voice}'='synthetic')
     OR jsonb_array_length(v_packet->'global_editorial_constraints')<>1 THEN
    RAISE EXCEPTION 'acceptance: exact adopted methodology v1 or global editorial constraint was omitted';
  END IF;

  -- Register v2 after adoption. The explicit v1 adoption remains governing and
  -- v2 must not become inherited merely because it is now the current profile.
  v_profile_v2 := public.wnph_record_expression_development_profile_v1(v_profile_key,2,'methodology','synthetic-method',NULL,
    'synthetic:owner:v2',jsonb_set(v_profile_data,'{voice}','"synthetic-version-2"'::jsonb),v_profile_id);
  v_profile_v2_id := (v_profile_v2->>'profile_id')::uuid;
  v_packet := public.wnph_expression_development_packet_v2(v_workspace_key,NULL,-1,'',50,4,-1,10,NULL,0,100);
  IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements(v_packet->'governing_profiles') p
       WHERE p->>'profile_id'=v_profile_id::text AND p->>'profile_version'='1'
         AND p#>>'{profile_data,voice}'='synthetic')
     OR EXISTS (SELECT 1 FROM jsonb_array_elements(v_packet->'governing_profiles') p
       WHERE p->>'profile_id'=v_profile_v2_id::text) THEN
    RAISE EXCEPTION 'acceptance: registering methodology v2 silently replaced the explicitly adopted v1';
  END IF;

  -- A deliberate owner decision and superseding adoption link move the
  -- Expression to v2; only then does the continuation packet change versions.
  v_result := public.wnph_record_expression_development_operation_v1(v_workspace_key,5,'synthetic:methodology-v2-adoption',jsonb_build_array(
    jsonb_build_object('event_id',v_methodology_v2_decision_id,'event_kind','editorial_decision','record_key','methodology-adoption-v2',
      'payload',jsonb_build_object('issue','Adopt synthetic methodology version 2','selected','adopted','alternatives',jsonb_build_array(),
        'rationale','Synthetic explicit version change','authority','owner','evidence_status','owner_editorial_preference',
        'profile_key',v_profile_key,'profile_version',2,'scope','global','dependencies',jsonb_build_array()))));
  v_result := public.wnph_set_expression_development_methodology_v1(v_workspace_key,v_profile_v2_id,'adopted',
    v_methodology_v2_decision_id,v_methodology_v1_application_id);
  v_packet := public.wnph_expression_development_packet_v2(v_workspace_key,NULL,-1,'',50,5,-1,10,NULL,0,100);
  IF EXISTS (SELECT 1 FROM jsonb_array_elements(v_packet->'governing_profiles') p WHERE p->>'profile_id'=v_profile_id::text)
     OR NOT EXISTS (SELECT 1 FROM jsonb_array_elements(v_packet->'governing_profiles') p
       WHERE p->>'profile_id'=v_profile_v2_id::text AND p->>'profile_version'='2'
         AND p#>>'{profile_data,voice}'='synthetic-version-2') THEN
    RAISE EXCEPTION 'acceptance: explicit methodology adoption did not change the governing version to v2';
  END IF;

  -- Syntactically plausible research identifiers are preserved as explicitly unverified locators.
  v_result := public.wnph_record_expression_development_operation_v1(v_workspace_key,6,'synthetic:research-locator',jsonb_build_array(
    jsonb_build_object('event_id',gen_random_uuid(),'event_kind','research_packet_reference','record_key','noel:packet-unresolved',
      'payload',jsonb_build_object('source_system','noel','packet_key','packet-does-not-exist','packet_version','v999',
        'sha256',repeat('c',64),'verification_status','unverified_locator','verified',false))));
  v_packet := public.wnph_expression_development_packet_v2(v_workspace_key, NULL, -1, '', 50, 6, -1, 10, NULL, 0, 100);
  IF NOT EXISTS (SELECT 1 FROM jsonb_array_elements(v_packet->'support_records') r
    WHERE r->>'event_kind'='research_packet_reference' AND r#>>'{payload,verified}'='false'
      AND r#>>'{payload,verification_status}'='unverified_locator') THEN
    RAISE EXCEPTION 'acceptance: unverified cross-domain locator was represented as verified';
  END IF;

  -- An unrelated owner decision cannot authorize artwork; only exact asset identity can.
  v_expected_failure := false;
  BEGIN
    PERFORM public.wnph_record_expression_development_operation_v1(v_workspace_key,7,'synthetic:wrong-visual-approval',jsonb_build_array(
      jsonb_build_object('event_id',gen_random_uuid(),'event_kind','visual_reference','record_key','cover-art',
        'payload',jsonb_build_object('status','owner_approved_reference','sha256',repeat('d',64),
          'private_storage_uri','private://synthetic/cover-v1','asset_identity',v_asset_identity,
          'approval_decision_event_id',v_visual_decision_id))));
  EXCEPTION WHEN SQLSTATE '55000' THEN v_expected_failure := true; END;
  IF NOT v_expected_failure THEN RAISE EXCEPTION 'acceptance: unrelated owner decision authorized arbitrary artwork'; END IF;
  v_result := public.wnph_record_expression_development_operation_v1(v_workspace_key,7,'synthetic:visual-approval',jsonb_build_array(
    jsonb_build_object('event_id',v_old_decision_id,'event_kind','editorial_decision','record_key','approve-cover',
      'payload',jsonb_build_object('issue','Approve exact synthetic cover','selected',jsonb_build_object('asset_identity',v_asset_identity),
        'alternatives',jsonb_build_array(),'rationale','Synthetic exact asset approval','authority','owner',
        'evidence_status','owner_editorial_preference','scope','context','dependencies',jsonb_build_array())),
    jsonb_build_object('event_id',gen_random_uuid(),'event_kind','visual_reference','record_key','cover-art',
      'payload',jsonb_build_object('status','owner_approved_reference','sha256',repeat('b',64),
        'private_storage_uri','private://synthetic/cover-v1','asset_identity',v_asset_identity,
        'approval_decision_event_id',v_old_decision_id))));

  -- Dependency completion is durable; changing the target creates a new outstanding item.
  v_result := public.wnph_record_expression_development_operation_v1(v_workspace_key,8,'synthetic:dependent-decision',jsonb_build_array(
    jsonb_build_object('event_id',v_new_decision_id,'event_kind','editorial_decision','record_key','ring-identity',
      'payload',jsonb_build_object('issue','Synthetic identity','selected','candidate A','alternatives',jsonb_build_array('candidate B'),
        'rationale','Synthetic uncertainty','authority','owner','evidence_status','owner_editorial_preference','scope','context',
        'dependencies',jsonb_build_array(
          jsonb_build_object('event_id',v_block_id,'event_kind','manuscript_block','record_key','chapter-1:p-1'),
          jsonb_build_object('event_id',v_second_block_id,'event_kind','manuscript_block','record_key','chapter-1:p-2'))))));
  v_result := public.wnph_record_expression_development_operation_v1(v_workspace_key,9,'synthetic:decision-supersession',jsonb_build_array(
    jsonb_build_object('event_id',gen_random_uuid(),'event_kind','editorial_decision','record_key','ring-identity',
      'supersedes_event_id',v_new_decision_id,
      'payload',jsonb_build_object('issue','Synthetic identity','selected','candidate B','alternatives',jsonb_build_array('candidate A'),
        'rationale','Synthetic supersession','authority','owner','evidence_status','owner_editorial_preference','scope','context','dependencies',jsonb_build_array()))));
  v_packet := public.wnph_expression_development_packet_v2(v_workspace_key, NULL, -1, '', 50, 0, -1, 100, NULL, 0, 1);
  IF jsonb_array_length(v_packet->'reconsideration_queue')<>1
     OR coalesce((v_packet#>>'{reconsideration_page,has_more}')::boolean,false) IS NOT TRUE THEN
    RAISE EXCEPTION 'acceptance: reconsideration queue was not paginated';
  END IF;
  v_packet := public.wnph_expression_development_packet_v2(v_workspace_key, NULL, -1, '', 50, 0, -1, 100,
    (v_packet#>>'{reconsideration_page,next_after_decision_id}')::uuid,
    (v_packet#>>'{reconsideration_page,next_after_dependency_ordinal}')::integer,1);
  IF jsonb_array_length(v_packet->'reconsideration_queue')<>1
     OR coalesce((v_packet#>>'{reconsideration_page,has_more}')::boolean,false) IS NOT FALSE THEN
    RAISE EXCEPTION 'acceptance: reconsideration cursor did not advance';
  END IF;
  v_packet := public.wnph_expression_development_packet_v2(v_workspace_key, NULL, -1, '', 50, 0, -1, 100, NULL, 0, 100);
  IF jsonb_array_length(v_packet->'reconsideration_queue')<>2 THEN RAISE EXCEPTION 'acceptance: all affected records were not queued'; END IF;
  v_revision := (SELECT current_revision FROM wnph.expression_development_workspaces WHERE canonical_key=v_workspace_key);
  v_result := public.wnph_record_expression_development_operation_v1(v_workspace_key,v_revision,'synthetic:reconsideration-complete',jsonb_build_array(
    jsonb_build_object('event_id',gen_random_uuid(),'event_kind','dependency_reconsideration','record_key','ring-identity:'||v_block_id,
      'payload',jsonb_build_object('decision_event_id',v_new_decision_id,'superseding_decision_event_id',
        (SELECT id FROM wnph.expression_development_events WHERE workspace_id=(v_workspace->>'workspace_id')::uuid AND event_kind='editorial_decision' AND record_key='ring-identity' AND supersedes_event_id=v_new_decision_id),
        'dependent_event_id',v_block_id,'disposition','reconsidered','reason','Synthetic reconsideration completed'))));
  v_packet := public.wnph_expression_development_packet_v2(v_workspace_key, NULL, -1, '', 50, 0, -1, 100, NULL, 0, 100);
  IF jsonb_array_length(v_packet->'reconsideration_queue')<>1 THEN RAISE EXCEPTION 'acceptance: completion of one record hid another outstanding dependency'; END IF;
  v_revision := (SELECT current_revision FROM wnph.expression_development_workspaces WHERE canonical_key=v_workspace_key);
  v_result := public.wnph_record_expression_development_operation_v1(v_workspace_key,v_revision,'synthetic:reconsideration-second-complete',jsonb_build_array(
    jsonb_build_object('event_id',gen_random_uuid(),'event_kind','dependency_reconsideration','record_key','ring-identity:'||v_second_block_id,
      'payload',jsonb_build_object('decision_event_id',v_new_decision_id,'superseding_decision_event_id',
        (SELECT e.id FROM wnph.expression_development_events e WHERE e.workspace_id=(v_workspace->>'workspace_id')::uuid AND e.event_kind='editorial_decision' AND e.record_key='ring-identity' AND e.supersedes_event_id=v_new_decision_id),
        'dependent_event_id',v_second_block_id,'disposition','not_applicable','reason','Synthetic secondary dependency resolved'))));
  v_packet := public.wnph_expression_development_packet_v2(v_workspace_key, NULL, -1, '', 50, 0, -1, 100, NULL, 0, 100);
  IF jsonb_array_length(v_packet->'reconsideration_queue')<>0 THEN RAISE EXCEPTION 'acceptance: completed reconsiderations remained outstanding'; END IF;
  v_revision := (SELECT current_revision FROM wnph.expression_development_workspaces WHERE canonical_key=v_workspace_key);
  v_result := public.wnph_record_expression_development_operation_v1(v_workspace_key,v_revision,'synthetic:block-revised',jsonb_build_array(
    jsonb_build_object('event_id',gen_random_uuid(),'event_kind','manuscript_block','record_key','chapter-1:p-1',
      'supersedes_event_id',v_block_id,'payload',jsonb_build_object('block_type','paragraph','ordinal',1,
        'text_content','Synthetic reconsidered paragraph.','content_origin','owner_provided','source_refs',jsonb_build_array(),
        'evidence_status','private_working'))));
  v_packet := public.wnph_expression_development_packet_v2(v_workspace_key, NULL, -1, '', 50, 0, -1, 100, NULL, 0, 100);
  IF jsonb_array_length(v_packet->'reconsideration_queue')<>1
     OR v_packet#>>'{reconsideration_queue,0,dependency_event_id}'<>v_block_id::text
     OR v_packet#>>'{reconsideration_queue,0,dependent_event_id}'=v_block_id::text THEN
    RAISE EXCEPTION 'acceptance: reconsideration did not preserve the historical dependency and bind to its current target';
  END IF;
  SELECT current_event.id INTO v_review_block_id FROM wnph.expression_development_events current_event
    WHERE current_event.workspace_id=(v_workspace->>'workspace_id')::uuid AND current_event.event_kind='manuscript_block'
      AND current_event.record_key='chapter-1:p-1' AND NOT EXISTS (
        SELECT 1 FROM wnph.expression_development_events child WHERE child.supersedes_event_id=current_event.id);
  v_revision := (SELECT current_revision FROM wnph.expression_development_workspaces WHERE canonical_key=v_workspace_key);
  v_result := public.wnph_record_expression_development_operation_v1(v_workspace_key,v_revision,'synthetic:reconsider-current-block',jsonb_build_array(
    jsonb_build_object('event_id',gen_random_uuid(),'event_kind','dependency_reconsideration','record_key','ring-identity:'||v_review_block_id,
      'payload',jsonb_build_object('decision_event_id',v_new_decision_id,'superseding_decision_event_id',
        (SELECT e.id FROM wnph.expression_development_events e WHERE e.workspace_id=(v_workspace->>'workspace_id')::uuid AND e.event_kind='editorial_decision' AND e.record_key='ring-identity' AND e.supersedes_event_id=v_new_decision_id),
        'dependent_event_id',v_review_block_id,'disposition','reconsidered','reason','Synthetic current version reviewed'))));
  v_packet := public.wnph_expression_development_packet_v2(v_workspace_key,NULL,-1,'',50,0,-1,100,NULL,0,100);
  IF jsonb_array_length(v_packet->'reconsideration_queue')<>0
     OR NOT EXISTS (SELECT 1 FROM jsonb_array_elements(v_packet->'support_records') r
       WHERE r->>'event_kind'='dependency_reconsideration'
         AND r#>>'{payload,dependent_event_id}'=v_review_block_id::text
         AND r#>>'{payload,disposition}'='reconsidered') THEN
    RAISE EXCEPTION 'acceptance: completed current-version reconsideration must leave no outstanding queue item and remain in history';
  END IF;

  -- Freeze a chapter-shaped payload, then exercise the actual public title,
  -- chapter and catalogue readers against later private material. Also preserve
  -- the real Wish Fairy response as a baseline for a rollback-only media test.
  v_wish_title_before:=public.wnph_public_title_v1('the-wish-fairy-and-dewy-dear');
  v_wish_chapter_before:=public.wnph_public_read_chapter_v1('the-wish-fairy-and-dewy-dear',1);
  v_wish_library_before:=public.wnph_public_library_v1();
  SELECT r.expression_id,a.id INTO v_existing_public_expression_id,v_existing_public_asset_id
  FROM wnph.publication_releases r
  JOIN wnph.expressions published_expression ON published_expression.id=r.expression_id
  JOIN wnph.publication_source_packages sp ON sp.package_status<>'retired'
    AND NOT EXISTS(SELECT 1 FROM wnph.publication_source_packages newer WHERE newer.supersedes_package_id=sp.id)
  JOIN wnph.expressions asset_expression ON asset_expression.id=sp.expression_id
    AND asset_expression.work_id=published_expression.work_id
  JOIN wnph.publication_source_assets a ON a.source_package_id=sp.id
    AND NOT EXISTS(SELECT 1 FROM wnph.publication_source_assets newer WHERE newer.supersedes_asset_id=a.id)
  WHERE r.public_slug='the-wish-fairy-and-dewy-dear' AND r.release_state='released'
    AND NOT EXISTS(SELECT 1 FROM wnph.publication_releases superseding WHERE superseding.supersedes_release_id=r.id)
  ORDER BY r.release_sequence DESC LIMIT 1;
  IF v_existing_public_expression_id IS NULL OR v_existing_public_asset_id IS NULL THEN
    RAISE EXCEPTION 'acceptance: Wish Fairy current release or governed active source asset fixture is missing';
  END IF;
  INSERT INTO wnph.publication_expression_media_placements(id,expression_id,placement_key,source_asset_id,media_role,
    sequence_ordinal,anchor_kind,anchor_data,placement_policy,accessibility,evidence)
  VALUES (v_media_placement_id,v_existing_public_expression_id,v_media_placement_key,v_existing_public_asset_id,
    'illustration',2147483647,'front_matter','{}'::jsonb,jsonb_build_object('release_state','unreleased'),
    jsonb_build_object('alt_text','synthetic unreleased media placement'),jsonb_build_object('synthetic',true));
  IF public.wnph_public_title_v1('the-wish-fairy-and-dewy-dear') IS DISTINCT FROM v_wish_title_before
     OR public.wnph_public_read_chapter_v1('the-wish-fairy-and-dewy-dear',1) IS DISTINCT FROM v_wish_chapter_before
     OR public.wnph_public_library_v1() IS DISTINCT FROM v_wish_library_before
     OR position(v_media_placement_key in v_wish_title_before::text||v_wish_chapter_before::text||v_wish_library_before::text)>0
     OR position('source_package' in v_wish_title_before::text||v_wish_chapter_before::text||v_wish_library_before::text)>0
     OR position('source_asset' in v_wish_title_before::text||v_wish_chapter_before::text||v_wish_library_before::text)>0 THEN
    RAISE EXCEPTION 'acceptance: Wish Fairy public readers changed or exposed private placement/source custody';
  END IF;
  INSERT INTO wnph.publication_releases(id,release_key,public_slug,work_id,expression_id,release_sequence,release_state,
    render_master_sha256,public_payload,payload_sha256,decision_basis)
  VALUES (v_release_one_id,'synthetic:release:v1','synthetic-public-slug',v_work_id,v_expr_id,1,'released',v_hash,
    v_frozen_one,encode(extensions.digest(convert_to(v_frozen_one::text,'UTF8'),'sha256'),'hex'),jsonb_build_object('synthetic',true));
  v_public:=public.wnph_public_title_v1('synthetic-public-slug');
  v_chapter:=public.wnph_public_read_chapter_v1('synthetic-public-slug',1);
  v_library:=public.wnph_public_library_v1();
  IF v_public#>>'{bibliographic,title}'<>'Synthetic authorized title v1'
     OR v_public#>>'{release,release_sequence}'<>'1'
     OR v_chapter#>>'{blocks,1,text_content}'<>'APPROVED_PUBLIC_TEXT'
     OR v_chapter#>>'{chapter,chapter_title}'<>'Synthetic first chapter'
     OR position('synthetic-public-slug' in v_library::text)=0 THEN
    RAISE EXCEPTION 'acceptance: public title, chapter or library failed to read the frozen release';
  END IF;

  -- Later private prose, an unadmitted publication block and a private visual
  -- reference representing an unreleased media placement cannot change readers.
  v_revision:=(SELECT current_revision FROM wnph.expression_development_workspaces WHERE canonical_key=v_workspace_key);
  PERFORM public.wnph_record_expression_development_operation_v1(v_workspace_key,v_revision,'synthetic:post-release-private-edit',jsonb_build_array(
    jsonb_build_object('event_id',gen_random_uuid(),'event_kind','manuscript_block','record_key','chapter-1:p-private-later',
      'payload',jsonb_build_object('block_type','paragraph','ordinal',3,'text_content','SYNTHETIC_PRIVATE_LATER_TEXT',
        'content_origin','newly_reconstructed','source_refs',jsonb_build_array(),'evidence_status','private_working')),
    jsonb_build_object('event_id',gen_random_uuid(),'event_kind','visual_reference','record_key','synthetic-unreleased-placement',
      'payload',jsonb_build_object('status','exploratory','sha256',repeat('e',64),
        'private_storage_uri','private://synthetic/unreleased-placement-v1',
        'asset_identity',jsonb_build_object('asset_key','synthetic:unreleased-placement','version','1',
          'sha256',repeat('e',64),'private_storage_uri','private://synthetic/unreleased-placement-v1'))))));
  INSERT INTO wnph.publication_expression_blocks(id,expression_id,decision_key,block_key,ordinal,block_type,text_content,
    publication_state,decision_basis,derivation_method,text_sha256,evidence)
  VALUES (v_review_block_id,v_expr_id,'synthetic:review-block','synthetic:unadmitted-block',1000,'paragraph',
    'SYNTHETIC_NONADMITTED_TEXT','review','editorial_reconstruction_high_confidence','synthetic fixture',
    encode(extensions.digest(convert_to('SYNTHETIC_NONADMITTED_TEXT','UTF8'),'sha256'),'hex'),jsonb_build_object('synthetic',true));
  v_public:=public.wnph_public_title_v1('synthetic-public-slug');
  v_chapter:=public.wnph_public_read_chapter_v1('synthetic-public-slug',1);
  v_library:=public.wnph_public_library_v1();
  IF v_public#>>'{bibliographic,title}'<>'Synthetic authorized title v1'
     OR v_chapter#>>'{blocks,1,text_content}'<>'APPROVED_PUBLIC_TEXT'
     OR position('SYNTHETIC_PRIVATE_LATER_TEXT' in v_public::text||v_chapter::text||v_library::text)>0
     OR position('SYNTHETIC_NONADMITTED_TEXT' in v_public::text||v_chapter::text||v_library::text)>0
     OR position('synthetic-unreleased-placement' in v_public::text||v_chapter::text||v_library::text)>0 THEN
    RAISE EXCEPTION 'acceptance: public readers exposed private, non-admitted or unreleased media material';
  END IF;

  -- An unreleased Expression has no reader or catalogue entry.
  IF NOT EXISTS (SELECT 1 FROM wnph.expressions WHERE id=v_other_expr_id AND status='private_developing') THEN
    RAISE EXCEPTION 'acceptance: unreleased Expression fixture was not private';
  END IF;
  v_expected_failure:=false;
  BEGIN PERFORM public.wnph_public_title_v1('synthetic-unreleased-slug');
  EXCEPTION WHEN SQLSTATE 'P0002' THEN v_expected_failure:=true; END;
  IF NOT v_expected_failure THEN RAISE EXCEPTION 'acceptance: title reader exposed an unreleased Expression'; END IF;
  v_expected_failure:=false;
  BEGIN PERFORM public.wnph_public_read_chapter_v1('synthetic-unreleased-slug',1);
  EXCEPTION WHEN SQLSTATE 'P0002' THEN v_expected_failure:=true; END;
  IF NOT v_expected_failure OR position('synthetic-unreleased-slug' in public.wnph_public_library_v1()::text)>0 THEN
    RAISE EXCEPTION 'acceptance: chapter or library reader exposed an unreleased Expression';
  END IF;

  -- A separately authorized successor supersedes v1; all three readers resolve it.
  INSERT INTO wnph.publication_releases(id,release_key,public_slug,work_id,expression_id,release_sequence,release_state,
    render_master_sha256,public_payload,payload_sha256,supersedes_release_id,decision_basis)
  VALUES (v_release_two_id,'synthetic:release:v2','synthetic-public-slug',v_work_id,v_expr_id,2,'released',v_hash,
    v_frozen_two,encode(extensions.digest(convert_to(v_frozen_two::text,'UTF8'),'sha256'),'hex'),v_release_one_id,jsonb_build_object('synthetic',true));
  v_public:=public.wnph_public_title_v1('synthetic-public-slug');
  v_chapter:=public.wnph_public_read_chapter_v1('synthetic-public-slug',1);
  v_library:=public.wnph_public_library_v1();
  IF v_public#>>'{bibliographic,title}'<>'Synthetic authorized title v2'
     OR v_chapter#>>'{blocks,1,text_content}'<>'APPROVED_PUBLIC_TEXT_V2'
     OR v_library#>>'{books,0,release_sequence}'<>'2' THEN
    RAISE EXCEPTION 'acceptance: readers did not resolve the separately authorized current release';
  END IF;

  -- A current withdrawal removes the item from title, chapter and catalogue paths.
  INSERT INTO wnph.publication_releases(id,release_key,public_slug,work_id,expression_id,release_sequence,release_state,
    render_master_sha256,public_payload,payload_sha256,supersedes_release_id,decision_basis)
  VALUES (v_release_three_id,'synthetic:release:withdrawn','synthetic-public-slug',v_work_id,v_expr_id,3,'withdrawn',v_hash,
    NULL,NULL,v_release_two_id,jsonb_build_object('synthetic',true));
  v_expected_failure:=false;
  BEGIN PERFORM public.wnph_public_title_v1('synthetic-public-slug'); EXCEPTION WHEN SQLSTATE 'P0002' THEN v_expected_failure:=true; END;
  IF NOT v_expected_failure THEN RAISE EXCEPTION 'acceptance: title reader exposed a withdrawn release'; END IF;
  v_expected_failure:=false;
  BEGIN PERFORM public.wnph_public_read_chapter_v1('synthetic-public-slug',1); EXCEPTION WHEN SQLSTATE 'P0002' THEN v_expected_failure:=true; END;
  IF NOT v_expected_failure OR position('synthetic-public-slug' in public.wnph_public_library_v1()::text)>0 THEN
    RAISE EXCEPTION 'acceptance: chapter or library reader exposed a withdrawn release';
  END IF;

  -- Two current rows for one slug are ambiguous and none is chosen by sequence.
  INSERT INTO wnph.publication_releases(id,release_key,public_slug,work_id,expression_id,release_sequence,release_state,
    render_master_sha256,public_payload,payload_sha256,decision_basis)
  VALUES
    (v_ambiguous_release_one_id,'synthetic:ambiguous:one','synthetic-ambiguous-slug',v_work_id,v_expr_id,4,'released',v_hash,
      v_frozen_one,encode(extensions.digest(convert_to(v_frozen_one::text,'UTF8'),'sha256'),'hex'),jsonb_build_object('synthetic',true)),
    (v_ambiguous_release_two_id,'synthetic:ambiguous:two','synthetic-ambiguous-slug',v_work_id,v_expr_id,5,'released',v_hash,
      v_frozen_two,encode(extensions.digest(convert_to(v_frozen_two::text,'UTF8'),'sha256'),'hex'),jsonb_build_object('synthetic',true));
  v_expected_failure:=false;
  BEGIN PERFORM public.wnph_public_title_v1('synthetic-ambiguous-slug'); EXCEPTION WHEN SQLSTATE 'P0002' THEN v_expected_failure:=true; END;
  IF NOT v_expected_failure THEN RAISE EXCEPTION 'acceptance: title reader selected an ambiguous release'; END IF;
  v_expected_failure:=false;
  BEGIN PERFORM public.wnph_public_read_chapter_v1('synthetic-ambiguous-slug',1); EXCEPTION WHEN SQLSTATE 'P0002' THEN v_expected_failure:=true; END;
  IF NOT v_expected_failure OR position('synthetic-ambiguous-slug' in public.wnph_public_library_v1()::text)>0 THEN
    RAISE EXCEPTION 'acceptance: chapter or library reader exposed an ambiguous release';
  END IF;

  -- A released payload with a mismatched stored digest is rejected on every
  -- public path and omitted from the catalogue.
  INSERT INTO wnph.publication_releases(id,release_key,public_slug,work_id,expression_id,release_sequence,release_state,
    render_master_sha256,public_payload,payload_sha256,decision_basis)
  VALUES (v_corrupt_release_id,'synthetic:release:corrupt-digest','synthetic-corrupt-digest-slug',v_work_id,v_expr_id,6,'released',v_hash,
    v_frozen_one,repeat('f',64),jsonb_build_object('synthetic',true));
  v_expected_failure:=false;
  BEGIN PERFORM public.wnph_public_title_v1('synthetic-corrupt-digest-slug'); EXCEPTION WHEN SQLSTATE 'P0002' THEN v_expected_failure:=true; END;
  IF NOT v_expected_failure THEN RAISE EXCEPTION 'acceptance: title reader exposed a payload with a mismatched digest'; END IF;
  v_expected_failure:=false;
  BEGIN PERFORM public.wnph_public_read_chapter_v1('synthetic-corrupt-digest-slug',1); EXCEPTION WHEN SQLSTATE 'P0002' THEN v_expected_failure:=true; END;
  IF NOT v_expected_failure OR position('synthetic-corrupt-digest-slug' in public.wnph_public_library_v1()::text)>0 THEN
    RAISE EXCEPTION 'acceptance: chapter or library reader exposed a payload with a mismatched digest';
  END IF;

  -- A structurally valid but mismatched Work/Expression binding cannot publish.
  INSERT INTO wnph.publication_releases(id,release_key,public_slug,work_id,expression_id,release_sequence,release_state,
    render_master_sha256,public_payload,payload_sha256,decision_basis)
  VALUES (v_mismatched_identity_release_id,'synthetic:release:mismatched-identity','synthetic-mismatched-identity-slug',
    v_other_work_id,v_expr_id,1,'released',v_hash,v_frozen_one,
    encode(extensions.digest(convert_to(v_frozen_one::text,'UTF8'),'sha256'),'hex'),jsonb_build_object('synthetic',true));
  v_expected_failure:=false;
  BEGIN PERFORM public.wnph_public_title_v1('synthetic-mismatched-identity-slug'); EXCEPTION WHEN SQLSTATE 'P0002' THEN v_expected_failure:=true; END;
  IF NOT v_expected_failure THEN RAISE EXCEPTION 'acceptance: title reader accepted a release with a mismatched Work/Expression identity'; END IF;
  v_expected_failure:=false;
  BEGIN PERFORM public.wnph_public_read_chapter_v1('synthetic-mismatched-identity-slug',1); EXCEPTION WHEN SQLSTATE 'P0002' THEN v_expected_failure:=true; END;
  IF NOT v_expected_failure OR position('synthetic-mismatched-identity-slug' in public.wnph_public_library_v1()::text)>0 THEN
    RAISE EXCEPTION 'acceptance: chapter or library reader accepted a mismatched Work/Expression identity';
  END IF;

END;
$acceptance$;

ROLLBACK;
