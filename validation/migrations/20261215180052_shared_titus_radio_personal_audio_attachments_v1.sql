DO $check$
DECLARE audio jsonb; meta jsonb; cover jsonb; pdf jsonb; good jsonb; bad jsonb; valid jsonb;
BEGIN
 audio:=jsonb_build_object('role','continuous_audio','ordinal',1,'name','original.mp3','mimeType','audio/mpeg','byteSize',1024,'sha256',repeat('a',64));
 meta:=jsonb_build_object('role','publication_metadata','ordinal',1,'name','metadata.json','mimeType','application/json','byteSize',100,'sha256',repeat('b',64));
 cover:=jsonb_build_object('role','cover_art','ordinal',1,'name','cover.png','mimeType','image/png','byteSize',120,'sha256',repeat('c',64));
 pdf:=jsonb_build_object('role','companion_pdf','ordinal',1,'name','companion.pdf','mimeType','application/pdf','byteSize',200,'sha256',repeat('d',64));
 good:=jsonb_build_array(audio,meta);
 FOR valid IN SELECT value FROM jsonb_array_elements(jsonb_build_array(good,good||jsonb_build_array(cover),good||jsonb_build_array(pdf),good||jsonb_build_array(cover,pdf))) LOOP
  PERFORM titus.validate_radio_ordinary_personal_manifest_v1(valid);
  IF NOT titus.radio_ordinary_personal_manifest_supported_v1(valid) THEN RAISE EXCEPTION 'valid personal package misclassified'; END IF;
  BEGIN PERFORM titus.validate_radio_completed_intake_manifest_v1(valid); RAISE EXCEPTION 'institutional evidence requirement changed'; EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 END LOOP;
 FOR bad IN SELECT value FROM jsonb_array_elements(jsonb_build_array('null'::jsonb,'[]'::jsonb,good||jsonb_build_array(audio),good||jsonb_build_array(cover,cover),good||jsonb_build_array(jsonb_set(cover,'{mimeType}','"text/html"')),good||jsonb_build_array(jsonb_set(cover,'{byteSize}','26214401')),good||jsonb_build_array(jsonb_set(pdf,'{byteSize}','104857601')),good||jsonb_build_array(jsonb_set(cover,'{ordinal}','2')),good||jsonb_build_array(jsonb_set(audio,'{role}','"class_audio"')),jsonb_build_array(audio,cover),jsonb_set(good,'{0,sha256}','"bad"'),jsonb_set(good,'{0,name}','"../bad.mp3"'),good||jsonb_build_array(jsonb_set(meta,'{role}','"release_receipt"')))) LOOP
  IF titus.radio_ordinary_personal_manifest_supported_v1(bad) THEN RAISE EXCEPTION 'invalid personal package accepted'; END IF;
 END LOOP;
 IF has_function_privilege('anon','titus.radio_ordinary_personal_manifest_supported_v1(jsonb)','EXECUTE')
 OR has_function_privilege('authenticated','titus.radio_ordinary_personal_manifest_supported_v1(jsonb)','EXECUTE')
 OR has_function_privilege('service_role','titus.radio_ordinary_personal_manifest_supported_v1(jsonb)','EXECUTE')
 OR has_function_privilege('anon','public.titus_radio_prepare_completed_intake_self_api_v1(uuid,uuid,text,jsonb)','EXECUTE')
 OR NOT has_function_privilege('authenticated','public.titus_radio_prepare_completed_intake_self_api_v1(uuid,uuid,text,jsonb)','EXECUTE')
 THEN RAISE EXCEPTION 'personal package authority drift'; END IF;
END $check$;

DO $workspace_acl$
BEGIN
 IF has_function_privilege('anon','public.titus_radio_personal_program_workspace_self_api_v1(uuid)','EXECUTE')
 OR has_function_privilege('service_role','public.titus_radio_personal_program_workspace_self_api_v1(uuid)','EXECUTE')
 OR NOT has_function_privilege('authenticated','public.titus_radio_personal_program_workspace_self_api_v1(uuid)','EXECUTE')
 THEN RAISE EXCEPTION 'personal workspace authority drift'; END IF;
END $workspace_acl$;

DO $listening_acl$
BEGIN
 IF has_function_privilege('anon','public.titus_radio_program_listening_library_self_api_v1(uuid)','EXECUTE')
 OR has_function_privilege('service_role','public.titus_radio_program_listening_library_self_api_v1(uuid)','EXECUTE')
 OR NOT has_function_privilege('authenticated','public.titus_radio_program_listening_library_self_api_v1(uuid)','EXECUTE')
 THEN RAISE EXCEPTION 'listening library authority drift'; END IF;
END $listening_acl$;

DO $presentation_acl$
BEGIN
 IF has_table_privilege('anon','titus.radio_personal_presentation_revisions_v1','SELECT')
 OR has_table_privilege('authenticated','titus.radio_personal_presentation_revisions_v1','INSERT')
 OR has_table_privilege('service_role','titus.radio_personal_presentation_revisions_v1','UPDATE')
 OR has_function_privilege('anon','public.titus_radio_change_personal_presentation_self_api_v1(uuid,uuid,integer,uuid,text,text,text)','EXECUTE')
 OR has_function_privilege('service_role','public.titus_radio_change_personal_presentation_self_api_v1(uuid,uuid,integer,uuid,text,text,text)','EXECUTE')
 OR NOT has_function_privilege('authenticated','public.titus_radio_change_personal_presentation_self_api_v1(uuid,uuid,integer,uuid,text,text,text)','EXECUTE')
 THEN RAISE EXCEPTION 'presentation authority drift'; END IF;
END $presentation_acl$;

DO $revision_acl$
BEGIN
 IF has_table_privilege('authenticated','titus.radio_personal_media_revision_intents_v1','INSERT')
 OR has_table_privilege('anon','titus.radio_personal_media_revision_intents_v1','SELECT')
 OR has_function_privilege('anon','public.titus_radio_prepare_personal_media_revision_self_api_v1(uuid,uuid,jsonb)','EXECUTE')
 OR has_function_privilege('service_role','public.titus_radio_prepare_personal_media_revision_self_api_v1(uuid,uuid,jsonb)','EXECUTE')
 OR NOT has_function_privilege('authenticated','public.titus_radio_prepare_personal_media_revision_self_api_v1(uuid,uuid,jsonb)','EXECUTE')
 THEN RAISE EXCEPTION 'media revision authority drift'; END IF;
END $revision_acl$;

DO $revision_original_acl$
BEGIN
 IF has_function_privilege('anon','public.titus_radio_declare_personal_original_self_api_v1(uuid,uuid,boolean)','EXECUTE')
 OR has_function_privilege('service_role','public.titus_radio_declare_personal_original_self_api_v1(uuid,uuid,boolean)','EXECUTE')
 OR NOT has_function_privilege('authenticated','public.titus_radio_declare_personal_original_self_api_v1(uuid,uuid,boolean)','EXECUTE')
 OR has_function_privilege('authenticated','titus.radio_personal_presentation_v1(uuid,uuid)','EXECUTE')
 OR has_function_privilege('authenticated','titus.validate_radio_ordinary_personal_manifest_v1(jsonb)','EXECUTE')
 THEN RAISE EXCEPTION 'original declaration or internal presentation authority drift'; END IF;
END $revision_original_acl$;
