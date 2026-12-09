import test from "node:test";
import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
const sql=readFileSync(new URL("./candidate.sql",import.meta.url),"utf8");

test("Atlas meeting carrier binds to the exact scheduled Q&A under institutional responsibility",()=>{
  assert.match(sql,/REFERENCES atlas\.teaching_offering_class_occurrence_bindings/);
  assert.match(sql,/schedule\.delivery_kind<>'live_qa'/);
  assert.match(sql,/responsibility_key='institutional_meeting_operations'/);
  assert.match(sql,/permitted_operations @> ARRAY\['meeting\.bind'\]/);
  assert.match(sql,/carrier_reference_sha256/);
  assert.doesNotMatch(sql,/meeting_url|join_url|provider_secret/i);
});

test("learner join authority is bound to admitted participant, exact issuance, active occurrence, and expiry",()=>{
  assert.match(sql,/require_titus_offering_admitted_participation_v1/);
  assert.match(sql,/Exact current issued sealed Class revision required/);
  assert.match(sql,/Current active scheduled occurrence required/);
  assert.match(sql,/expires_at<=issued_at\+interval '5 minutes'/);
  assert.match(sql,/permanentJoinUrl',NULL/);
  assert.match(sql,/Current meeting participant entitlement required/);
  assert.match(sql,/carrier_state='ready'/);
  assert.match(sql,/meeting_carrier_revocation_events_v1/);
  assert.match(sql,/Current institutional meeting revocation responsibility required/);
});

test("server transport and outcome paths are private and preserve durable result history",()=>{
  assert.match(sql,/GRANT EXECUTE ON FUNCTION public\.shared_teaching_meeting_join_source_server_v1\(uuid,uuid\)\s+TO service_role/);
  assert.match(sql,/GRANT EXECUTE ON FUNCTION public\.shared_teaching_meeting_join_outcome_record_server_v1\(uuid,uuid,text,text,uuid\)\s+TO service_role/);
  assert.doesNotMatch(sql,/GRANT EXECUTE[^;]*meeting_join_source_server_v1[^;]*TO authenticated/i);
  assert.match(sql,/Meeting delivery history is append-only/);
  assert.match(sql,/Meeting outcome replay changed/);
  assert.match(sql,/outcome text NOT NULL CHECK \(outcome IN \('joined','denied','unavailable','revoked'\)\)/);
});
