DO $check$
DECLARE f jsonb; good jsonb; bad jsonb;
BEGIN
 good:=jsonb_build_array(jsonb_build_object('role','continuous_audio','ordinal',1,'name','original.mp3','mimeType','audio/mpeg','byteSize',1024,'sha256',repeat('a',64)),jsonb_build_object('role','publication_metadata','ordinal',1,'name','metadata.json','mimeType','application/json','byteSize',100,'sha256',repeat('b',64)));
 PERFORM titus.validate_radio_ordinary_personal_manifest_v1(good);
 PERFORM titus.validate_radio_ordinary_personal_manifest_v1(jsonb_set(good,'{0,mimeType}','"audio/mp4"'));
 BEGIN PERFORM titus.validate_radio_completed_intake_manifest_v1(good); RAISE EXCEPTION 'legacy package accepted incomplete manifest'; EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 FOR bad IN SELECT value FROM jsonb_array_elements(jsonb_build_array(
  'null'::jsonb, '[]'::jsonb, good||jsonb_build_array(good->0),
  jsonb_set(good,'{0,role}','"class_audio"'), jsonb_set(good,'{0,sha256}','"bad"'),
  jsonb_set(good,'{0,byteSize}','536870913'),jsonb_set(good,'{0,name}','"../bad.mp3"'),
  jsonb_set(good,'{1,ordinal}','2'),jsonb_set(good,'{1,role}','"release_receipt"'),
  jsonb_set(good,'{0,mimeType}','"text/html"'))) LOOP
  BEGIN PERFORM titus.validate_radio_ordinary_personal_manifest_v1(bad); RAISE EXCEPTION 'invalid ordinary manifest accepted'; EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 END LOOP;
 IF has_function_privilege('anon','titus.validate_radio_ordinary_personal_manifest_v1(jsonb)','EXECUTE')
 OR has_function_privilege('authenticated','titus.validate_radio_ordinary_personal_manifest_v1(jsonb)','EXECUTE')
 OR has_function_privilege('service_role','titus.validate_radio_ordinary_personal_manifest_v1(jsonb)','EXECUTE')
 OR has_function_privilege('anon','public.titus_radio_prepare_completed_intake_self_api_v1(uuid,uuid,text,jsonb)','EXECUTE')
 OR NOT has_function_privilege('authenticated','public.titus_radio_prepare_completed_intake_self_api_v1(uuid,uuid,text,jsonb)','EXECUTE')
 OR has_function_privilege('anon','public.titus_radio_catalog_self_api_v1(uuid)','EXECUTE')
 OR NOT has_function_privilege('authenticated','public.titus_radio_catalog_self_api_v1(uuid)','EXECUTE')
 THEN RAISE EXCEPTION 'ordinary intake authority drift'; END IF;
END $check$;
