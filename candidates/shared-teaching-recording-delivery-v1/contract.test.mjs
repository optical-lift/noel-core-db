import test from "node:test";
import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
const sql=readFileSync(new URL("./candidate.sql",import.meta.url),"utf8");

test("recording binds an exact scheduled sealed Class to private Transcript Core custody",()=>{
  assert.match(sql,/schedule_binding_id uuid NOT NULL UNIQUE/);
  assert.match(sql,/REFERENCES atlas\.teaching_offering_class_occurrence_bindings/);
  assert.match(sql,/REFERENCES transcript_core\.assets/);
  assert.match(sql,/storage_object_id uuid NOT NULL/);
  assert.match(sql,/storage_object_version text NOT NULL/);
  assert.match(sql,/storage\.buckets b ON b\.id=o\.bucket_id AND b\.public IS FALSE/);
  assert.match(sql,/o\.version=NEW\.storage_object_version/);
  assert.match(sql,/a\.content_hash=NEW\.artifact_sha256/);
  assert.match(sql,/Teaching recording bindings are append-only/);
  assert.match(sql,/current_titus_offering_teacher_v1/);
  assert.match(sql,/Exact existing private Transcript Core recording required/);
  assert.match(sql,/CREATE FUNCTION public\.shared_teaching_class_recording_bind_self_api_v1/);
});

test("stream receipt is short-lived, learner-bound, and never a public URL",()=>{
  assert.match(sql,/expires_at<=issued_at\+interval '5 minutes'/);
  assert.match(sql,/maxChunkBytes',8388608/);
  assert.match(sql,/permanentUrl',NULL/);
  assert.match(sql,/require_titus_offering_admitted_participation_v1/);
  assert.match(sql,/Exact current issued sealed Class revision required/);
  assert.match(sql,/Current issued Class entitlement required/);
  assert.match(sql,/Current active scheduled occurrence required/);
  assert.match(sql,/REVOKE ALL ON FUNCTION public\.shared_teaching_class_recording_stream_source_server_v1/);
  assert.match(sql,/GRANT EXECUTE ON FUNCTION public\.shared_teaching_class_recording_stream_source_server_v1\(uuid,uuid\)\s+TO service_role/);
  assert.doesNotMatch(sql,/GRANT EXECUTE[^;]*stream_source_server_v1[^;]*TO authenticated/i);
});

test("byte source revalidates exact private object version and bounds each server read",()=>{
  assert.match(sql,/o\.archived_at IS NULL/);
  assert.match(sql,/coalesce\(o\.is_delete_marker,false\)=false/);
  assert.match(sql,/o\.metadata->>'size'=binding\.byte_size::text/);
  assert.match(sql,/o\.metadata->>'mimetype'=binding\.mime_type/);
  assert.match(sql,/storagePath',a\.storage_path/);
});
