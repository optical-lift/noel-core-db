import test from "node:test";
import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
const sql=readFileSync(new URL("./candidate.sql",import.meta.url),"utf8");
test("private cores share native operations without introducing service or credential authority",()=>{
 const cores=["current_household_for_actor_operation_core_v1","personal_household_members_operation_core_v1","personal_household_upsert_member_operation_core_v1","private_course_catalog_operation_core_v1","private_course_create_operation_core_v1"];
 for(const core of cores){assert(sql.includes("CREATE FUNCTION atlas."+core+"("));assert(new RegExp("REVOKE ALL ON FUNCTION atlas\\."+core+"\\([^)]*\\) FROM PUBLIC,anon,authenticated,service_role").test(sql));}
 assert(!/GRANT EXECUTE|set_config\s*\(|request\.jwt\.claims|INSERT INTO atlas\.delegated_agent/i.test(sql));
 assert(sql.includes("Native wrapper metadata or ACL drift"));
 assert(sql.includes("titus.require_authoring_access_v1()"));
 assert(sql.includes("titus.authoring_grant_current_active_v1(v_person)"));
 assert(sql.includes("Course retry changed founding title"));
 assert(sql.includes("The Principal household member is not editable here."));
});
