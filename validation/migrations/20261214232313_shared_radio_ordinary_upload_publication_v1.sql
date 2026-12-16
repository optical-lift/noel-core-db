DO $check$
DECLARE definition text;
BEGIN
 SELECT pg_get_viewdef('titus.radio_completed_publication_packages_v1'::regclass,true) INTO definition;
 IF position('titus_completed_original_integrity_v1' IN definition)=0
 OR position('titus_completed_media_structure_v1' IN definition)=0
 OR position('independent_original_byte_readback' IN definition)=0
 OR position('verification_receipt_sha256' IN definition)=0
 OR has_table_privilege('authenticated','titus.radio_completed_publication_packages_v1','SELECT')
 OR has_table_privilege('anon','titus.radio_completed_publication_packages_v1','SELECT')
 OR has_table_privilege('service_role','titus.radio_completed_publication_packages_v1','SELECT')
 THEN RAISE EXCEPTION 'ordinary publication integrity boundary differs'; END IF;
END $check$;
