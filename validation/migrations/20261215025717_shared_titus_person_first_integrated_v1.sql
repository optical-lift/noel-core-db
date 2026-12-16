-- radio_person_first_establishment_v1
DO $$ BEGIN
 IF to_regclass('titus.personal_accounts_v1') IS NULL OR to_regclass('titus.personal_places_v1') IS NULL OR
 NOT has_function_privilege('authenticated','public.titus_establish_university_self_api_v1(text,uuid)','EXECUTE') OR
 has_function_privilege('anon','public.titus_personal_places_self_api_v1()','EXECUTE') OR
 NOT has_function_privilege('authenticated','public.titus_radio_establish_personal_program_self_api_v1(uuid,text,uuid)','EXECUTE') OR
 has_function_privilege('anon','public.titus_radio_establish_personal_program_self_api_v1(uuid,text,uuid)','EXECUTE') OR
 has_function_privilege('service_role','public.titus_radio_personal_workspace_self_api_v1()','EXECUTE') OR
 has_table_privilege('authenticated','titus.personal_accounts_v1','SELECT') OR
 NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='titus.radio_stations_v1'::regclass AND conname='radio_station_owner_exactly_one_v1')
 THEN RAISE EXCEPTION 'Person-first establishment postcondition failed'; END IF;
END $$;

-- titus_personal_human_authoring_v1
DO $check$
DECLARE name text;
BEGIN
 IF position('require_human_authoring_access_v1' IN pg_get_functiondef('public.shared_teaching_course_create_self_api_v1(uuid,text)'::regprocedure))=0 OR
 position('authoring_grant_current_active_v1' IN pg_get_functiondef('public.shared_atlas_private_course_create_service_v1(text,uuid,text)'::regprocedure))=0 OR
 position('authoring_grant_current_active_v1' IN pg_get_functiondef('titus.require_authoring_access_v1()'::regprocedure))=0 OR
 has_function_privilege('authenticated','atlas.private_course_create_operation_core_v1(uuid,uuid,uuid,text)','EXECUTE') OR
 has_function_privilege('service_role','atlas.private_course_create_operation_core_v1(uuid,uuid,uuid,text)','EXECUTE') OR
 has_function_privilege('anon','public.shared_teaching_course_create_self_api_v1(uuid,text)','EXECUTE') THEN RAISE EXCEPTION 'human/delegated authority separation differs'; END IF;
 FOREACH name IN ARRAY ARRAY['public.shared_private_atlas_carrier_enroll_self_api_v1(uuid,timestamp with time zone)','public.shared_private_atlas_carrier_enroll_working_self_api_v1(uuid,timestamp with time zone)','public.shared_private_atlas_carrier_enroll_standing_self_api_v1(uuid)','public.shared_private_atlas_carrier_enroll_management_self_api_v1(uuid,text,timestamp with time zone)'] LOOP
 IF position('PERFORM titus.require_authoring_access_v1();' IN pg_get_functiondef(to_regprocedure(name)))=0 THEN RAISE EXCEPTION 'pilot enrollment prerequisite missing: %',name; END IF;
 END LOOP;
END $check$;

-- radio_personal_production_intake_v1
DO $check$
BEGIN
 IF NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='titus.radio_completed_production_intakes_v1'::regclass AND conname='radio_completed_intake_scope_v1')
 OR has_function_privilege('anon','public.titus_radio_prepare_completed_intake_self_api_v1(uuid,uuid,text,jsonb)','EXECUTE')
 OR has_function_privilege('authenticated','titus.require_radio_completed_intake_self_v1(uuid)','EXECUTE')
 OR has_function_privilege('authenticated','transcript_core_callback_v1.private_verify_completed_intake_asset_v1(uuid,uuid,uuid,text,text,bigint)','EXECUTE')
 THEN RAISE EXCEPTION 'personal intake scope or ACL drift'; END IF;
END $check$;

-- radio_personal_original_correspondence_v1
DO $$ BEGIN
 IF has_function_privilege('anon','public.titus_radio_declare_personal_original_self_api_v1(uuid,uuid,boolean)','EXECUTE')
 OR NOT has_function_privilege('authenticated','public.titus_radio_declare_personal_original_self_api_v1(uuid,uuid,boolean)','EXECUTE')
 OR has_table_privilege('authenticated','titus.radio_personal_original_declarations_v1','INSERT')
 OR position('personal original declaration required' IN pg_get_functiondef('public.titus_radio_bind_completed_production_self_api_v1(uuid,uuid,uuid,uuid,uuid)'::regprocedure))=0
 THEN RAISE EXCEPTION 'original declaration boundary mismatch'; END IF;
END $$;

-- radio_personal_publication_v1
DO $$ BEGIN
 IF has_function_privilege('anon','public.titus_radio_personal_right_self_api_v1(uuid,text,uuid,text)','EXECUTE')
 OR has_function_privilege('authenticated','titus.radio_right_evidence_current_v1(uuid,uuid,uuid)','EXECUTE')
 OR has_table_privilege('authenticated','titus.radio_distribution_rights_v1','INSERT')
 OR NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='titus.radio_distribution_rights_v1'::regclass AND conname='radio_right_exact_scope_v1')
 OR position('radio_right_evidence_current_v1' IN pg_get_functiondef('public.titus_radio_stage_edition_self_api_v1(uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid)'::regprocedure))=0
 OR position('radio_right_evidence_current_v1' IN pg_get_functiondef('public.titus_radio_publish_edition_self_api_v1(uuid,uuid,uuid,uuid,uuid,uuid,uuid,uuid)'::regprocedure))=0
 THEN RAISE EXCEPTION 'personal publisher scope drift'; END IF;
END $$;

-- radio_personal_subscription_listener_v1
DO $$ BEGIN
 IF has_function_privilege('authenticated','titus.radio_personal_offer_origin_current_v1(uuid)','EXECUTE')
 OR has_function_privilege('anon','public.titus_radio_accept_subscription_self_api_v1(uuid,uuid)','EXECUTE')
 OR has_table_privilege('authenticated','titus.radio_subscriptions_v1','INSERT')
 OR NOT EXISTS(SELECT 1 FROM pg_constraint WHERE conrelid='titus.radio_subscriptions_v1'::regclass AND conname='radio_personal_subscription_scope_v1')
 THEN RAISE EXCEPTION 'personal subscription ACL or scope drift'; END IF;
END $$;

DO $collection$
BEGIN
 IF to_regprocedure('public.titus_place_collection_self_api_v1()') IS NULL OR
 NOT has_function_privilege('authenticated','public.titus_place_collection_self_api_v1()','EXECUTE') OR
 has_function_privilege('anon','public.titus_place_collection_self_api_v1()','EXECUTE') OR
 has_function_privilege('service_role','public.titus_place_collection_self_api_v1()','EXECUTE')
 THEN RAISE EXCEPTION 'signed collection authority mismatch'; END IF;
END $collection$;
