import test from "node:test";
import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import {createHash} from "node:crypto";
import {spawnSync} from "node:child_process";
import {fileURLToPath} from "node:url";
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

const read=name=>readFileSync(new URL("./"+name,import.meta.url),"utf8");
const blob=value=>createHash("sha1").update("blob "+Buffer.byteLength(value)+"\0").update(value).digest("hex");
const strip=value=>{
 assert.equal((value.match(/^BEGIN;$/gm)||[]).length,1);
 assert.equal((value.match(/^COMMIT;$/gm)||[]).length,1);
 assert.match(value,/COMMIT;\s*$/);
 return value.replace(/^BEGIN;\n/m,"").replace(/^COMMIT;\s*$/m,"").trimEnd();
};
test("release composition contains precisely the two reviewed source bodies in one transaction",()=>{
 const native=read("candidate.sql"),extension=read("extension_held.sql"),release=read("release_candidate.sql");
 const expected="-- HELD RELEASE COMPOSITION; not authorized for production until all gates pass.\n"+
   "-- Exact inputs: candidate.sql Git blob "+blob(native)+"; extension_held.sql Git blob "+blob(extension)+".\n"+
   "-- One outer transaction is mandatory for the release wrapper and ledger receipt.\nBEGIN;\n"+
   strip(native)+"\n\n"+strip(extension)+"\nCOMMIT;\n";
 assert.equal(release,expected);
 assert.equal((release.match(/^BEGIN;$/gm)||[]).length,1);
 assert.equal((release.match(/^COMMIT;$/gm)||[]).length,1);
 assert.doesNotMatch(release,/disposable-schema-only-v1|fictional-protected-extension-fixture/);
});
test("local SK101 reconciliation is separate, catalog-pinned, and refuses other source drift",()=>{
 const local=read("sk101_course_identity_local_only.sql");
 assert.match(local,/LOCAL ACCEPTANCE ONLY/);
 assert.match(local,/current_setting\('atlas.local_sk101_coexistence',true\)/);
 assert.match(local,/md5\(normalized\) IS DISTINCT FROM r.expected/);
 assert.match(local,/repaired\+unchanged<>15/);
 assert.match(local,/OR EXISTS\(SELECT 1 FROM auth.users\)/);
 assert.match(local,/to_jsonb\(p\)-'prosrc'/);
 assert.equal((local.match(/,'[0-9a-f]{32}'\)/g)||[]).length,15);
});

test("protected fixture passes the canonical harness data-only preflight",()=>{
 const source=read("release_fixture.sql");
 // Run the actual canonical Python guard extracted from the shell harness,
 // without invoking its snapshot or database machinery.
 const harness=readFileSync(new URL("../../scripts/validate-production-schema-clone.sh",import.meta.url),"utf8");
 const start=harness.indexOf('phase="validation fixture safety check"');
 const block=harness.slice(start);
 const match=block.match(/<<'PY'\n([\s\S]*?)\nPY\n/);
 assert.ok(start>=0 && match,"canonical fixture guard present");
 const fixture=new URL("./release_fixture.sql",import.meta.url);
 const result=spawnSync("python3",["-c",match[1],fileURLToPath(fixture)],{encoding:"utf8"});
 assert.equal(result.status,0,result.stdout+result.stderr);
 assert.match(result.stdout,/validation fixture safety check passed/);
 assert.match(source,/SELECT 1 \/ CASE WHEN current_database\(\)='postgres'/);
 assert.match(source,/THEN 1 ELSE 0 END AS disposable_empty_guard/);
});
