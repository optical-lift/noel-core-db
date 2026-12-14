import test from "node:test";
import assert from "node:assert/strict";
import {readFileSync} from "node:fs";
import {createHash} from "node:crypto";
const read = name => readFileSync(new URL("./"+name,import.meta.url),"utf8");
const sql=read("candidate.sql");
const witnesses=JSON.parse(read("native-source-witness.json"));
const gate=/BEGIN\n IF p_actor_user_id IS NULL[\s\S]*?RAISE EXCEPTION 'Current verified Person and Principal required' USING ERRCODE='42501'; END IF;/;
const accessGate=/\n IF \(atlas\.personal_atlas_access_status_operation_core_v1\(p_actor_user_id,p_principal_id\)->>'eligible'\) IS DISTINCT FROM 'true' THEN\n  RAISE EXCEPTION 'Current Personal Atlas access required' USING ERRCODE='42501'; END IF;/;
const pairs=[
 ["personal_connected_task_choices_self_api_v1","personal_connected_task_choices_operation_core_v1"],
 ["change_personal_task_assignment_self_api_v1","change_personal_task_assignment_operation_core_v1"],
 ["read_personal_task_assignment_self_api_v1","read_personal_task_assignment_operation_core_v1"],
 ["create_connected_personal_task_initial_details_self_api_v1","create_connected_personal_task_initial_details_operation_core_v1"],
 ["personal_sent_original_tasks_self_api_v1","personal_sent_original_tasks_operation_core_v1"]
];
test("exact source pins and shared cores preserve native operation bodies",()=>{
 for(const [native,core] of pairs){
  const {definition,source_md5}=witnesses[native];
  const body=definition.split("AS $function$")[1].split("$function$")[0];
  assert.equal(createHash("md5").update(body).digest("hex"),source_md5);
  assert.ok(sql.includes(source_md5));
  const tail=sql.split("CREATE FUNCTION atlas."+core+"(")[1];
  assert.ok(tail);
  const [header,actual]=tail.split("AS $core$");
  assert.match(header,/SECURITY INVOKER/);
  assert.match(actual,gate);
  assert.match(actual,accessGate);
  let expected=body.replaceAll("atlas.require_active_task_principal_v1()","p_principal_id").replaceAll("auth.uid()","p_actor_user_id");
  if(native.startsWith("create_connected")){
   expected=expected.replace("atlas.create_atlas_task_initial_details_internal_v1(p_sentence,p_due_date,","atlas.create_atlas_task_initial_details_operation_core_v1(p_actor_user_id,p_principal_id,p_sentence,p_due_date,")
     .replace("atlas.change_personal_task_assignment_self_api_v1(v_id,0,","atlas.change_personal_task_assignment_operation_core_v1(p_actor_user_id,p_principal_id,v_id,0,");
  }
  assert.equal(actual.split("$core$")[0].replace(gate,"BEGIN").replace(accessGate,""),expected);
  assert.match(sql,new RegExp("REVOKE ALL ON FUNCTION atlas\\."+core+"\\([^)]*\\) FROM PUBLIC,anon,authenticated,service_role;"));
  const nativeHeader=definition.split("AS $function$")[0];
  assert.ok(sql.includes(nativeHeader+"AS $function$"));
  assert.ok(sql.includes("RETURN atlas."+core+"(auth.uid(),atlas.require_active_task_principal_v1()"));
 }
 assert.equal((sql.match(/^BEGIN;$/gm)||[]).length,1);
 assert.equal((sql.match(/^COMMIT;$/gm)||[]).length,1);
 assert.doesNotMatch(sql,/set_config\s*\(|request\.jwt\.claims|GRANT EXECUTE|CREATE FUNCTION public\./i);
});
test("the original identity, connection locks, revision and rollback seams remain intact",()=>{
 assert.match(sql,/t.owner_user_id=p_actor_user_id AND t.principal_id=v_principal FOR UPDATE/);
 assert.match(sql,/l.link_state='active' AND l.revoked_at IS NULL FOR SHARE/);
 assert.match(sql,/v_prior.revision<>p_expected_revision\+1/);
 assert.match(sql,/v_revision<>p_expected_revision/);
 assert.match(sql,/daily:connected:/);
 assert.match(sql,/'oneOriginalTaskId',true/);
 assert.match(sql,/'institutionalWorkChanged',false/);
 assert.match(sql,/atlas.personal_task_assignment_recipient_current_v1\(t.id,p_actor_user_id\)/);
});

test("access eligibility is shared with the signed native path",()=>{
 const {definition,source_md5}=witnesses.personal_atlas_access_status_self_api_v1;
 const body=definition.split("AS $function$")[1].split("$function$")[0];
 assert.equal(createHash("md5").update(body).digest("hex"),source_md5);
 assert.ok(sql.includes(source_md5));
 const actual=sql.split("CREATE FUNCTION atlas.personal_atlas_access_status_operation_core_v1(")[1].split("AS $core$")[1].split("$core$")[0];
 assert.equal(actual,body.replace("v_user_id := auth.uid();","v_user_id := p_actor_user_id;").replace("v_principal_id := atlas.current_principal_id_v1();","v_principal_id := p_principal_id;"));
 assert.match(sql,/REVOKE ALL ON FUNCTION atlas\.personal_atlas_access_status_operation_core_v1\(uuid,uuid\) FROM PUBLIC,anon,authenticated,service_role/);
 assert.ok(sql.includes("RETURN atlas.personal_atlas_access_status_operation_core_v1(auth.uid(),atlas.current_principal_id_v1());"));
});
test("assignment extension uses only verified actor and retains v1 settings contract",()=>{
 const ext=read("extension_held.sql");
 const entries=[
 ["people","people.read","read"],["create","create","commit"],["read","read","read"],["change","change","commit"],["sent","sent.read","read"]
 ];
 for(const [name,key,cls] of entries){
  assert.ok(ext.includes("atlas.operational_extension_actor_service_v1(p_token_hash,'personal_assignments','personal.assignment."+key+"')"));
  assert.match(ext,new RegExp("GRANT EXECUTE ON FUNCTION public\\.shared_atlas_personal_assignment_"+name+"_service_v1\\([^)]*\\) TO service_role;"));
 }
 assert.equal((ext.match(/SELECT \* INTO STRICT actor FROM atlas\.operational_extension_actor_service_v1/g)||[]).length,5);
 assert.match(ext,/CREATE FUNCTION public\.shared_atlas_operational_extensions_status_self_v2\(\)/);
 assert.doesNotMatch(ext,/CREATE OR REPLACE FUNCTION public\.shared_atlas_operational_extensions_status_self_v1\(/);
 assert.doesNotMatch(ext,/set_config\s*\(|request\.jwt\.claims/);
 assert.match(ext,/WHEN 'household_members' THEN ARRAY\['personal.household.members.read','personal.household.member.upsert'\]/);
 assert.match(ext,/WHEN 'private_courses' THEN ARRAY\['teaching.private.course.catalog','teaching.private.course.create'\]/);
 const strip=v=>v.replace(/^BEGIN;\n/m,"").replace(/^COMMIT;\s*$/m,"").trimEnd();
 const combined=read("release_candidate_held.sql");
 assert.equal(combined,"-- HELD atomic composition; not a released migration.\nBEGIN;\n"+strip(sql)+"\n\n"+strip(ext)+"\nCOMMIT;\n");
 assert.equal((combined.match(/^BEGIN;$/gm)||[]).length,1);
 assert.equal((combined.match(/^COMMIT;$/gm)||[]).length,1);
});
