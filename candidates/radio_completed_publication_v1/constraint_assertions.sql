INSERT INTO titus.radio_verified_artifact_admissions_v1(artifact_role,completed_binding_id,completed_package_sha256)
 VALUES('completed_production','00000000-0000-4000-8000-000000000001',repeat('e',64));
DO $test$
DECLARE command text;
BEGIN
 IF (SELECT count(*) FROM titus.radio_verified_artifact_admissions_v1)<>3 THEN RAISE EXCEPTION 'native rows not preserved'; END IF;
 FOREACH command IN ARRAY ARRAY[
  $$INSERT INTO titus.radio_verified_artifact_admissions_v1(artifact_role) VALUES('completed_production')$$,
  $$INSERT INTO titus.radio_verified_artifact_admissions_v1(artifact_role,completed_package_sha256) VALUES('completed_production',repeat('e',64))$$,
  $$INSERT INTO titus.radio_verified_artifact_admissions_v1(artifact_role,completed_binding_id) VALUES('completed_production','00000000-0000-4000-8000-000000000001')$$,
  $$INSERT INTO titus.radio_verified_artifact_admissions_v1(artifact_role,completed_binding_id,completed_package_sha256,source_job_id) VALUES('completed_production','00000000-0000-4000-8000-000000000001',repeat('e',64),gen_random_uuid())$$,
  $$INSERT INTO titus.radio_verified_artifact_admissions_v1(artifact_role,completed_binding_id,completed_package_sha256,export_receipt_sha256) VALUES('completed_production','00000000-0000-4000-8000-000000000001',repeat('e',64),repeat('f',64))$$,
  $$INSERT INTO titus.radio_verified_artifact_admissions_v1(artifact_role,delivery_package_id,source_job_id,source_worker_id,source_assignment_revision,completion_receipt_sha256,export_receipt_sha256,source_master_sha256) VALUES('listening_mp3',gen_random_uuid(),gen_random_uuid(),gen_random_uuid(),gen_random_uuid(),repeat('a',64),repeat('b',64),repeat('c',64))$$,
  $$INSERT INTO titus.radio_verified_artifact_admissions_v1(artifact_role,written_delivery_package_id,source_revision_sha256) VALUES('written_pdf',gen_random_uuid(),repeat('d',64))$$,
  $$INSERT INTO titus.radio_verified_artifact_admissions_v1(artifact_role,written_delivery_package_id,export_receipt_sha256) VALUES('written_pdf',gen_random_uuid(),repeat('b',64))$$,
  $$INSERT INTO titus.radio_verified_artifact_admissions_v1(artifact_role) VALUES('unknown')$$
 ] LOOP
  BEGIN
   EXECUTE command;
   RAISE EXCEPTION 'invalid source shape admitted';
  EXCEPTION WHEN check_violation THEN NULL;
  END;
 END LOOP;
 BEGIN
  INSERT INTO titus.radio_verified_artifact_admissions_v1(artifact_role,completed_binding_id,completed_package_sha256)
   VALUES('completed_production','00000000-0000-4000-8000-000000000001',repeat('e',64));
  RAISE EXCEPTION 'duplicate completed binding admitted';
 EXCEPTION WHEN unique_violation THEN NULL;
 END;
END $test$;
ROLLBACK;
