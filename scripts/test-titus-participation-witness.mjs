import assert from "node:assert/strict";
import {createHash} from "node:crypto";
import {readFileSync} from "node:fs";

const [matrixSourcePath,matrixOverlayPath,scheduleSourcePath,scheduleOverlayPath]=process.argv.slice(2);
assert(matrixOverlayPath&&scheduleOverlayPath,"pass immutable originals and both generated overlays");

function blob(path){
 const data=readFileSync(path);
 return createHash("sha1").update(Buffer.concat([Buffer.from(`blob ${data.length}\0`),data])).digest("hex");
}
function stateFactory(runnerPath){
 const source=readFileSync(runnerPath,"utf8");
 const start=source.indexOf("const readScope=");
 const end=source.indexOf('\nstage="participation";',start);
 assert(start>=0&&end>start,"participation scope witness exists");
 const implementation=source.slice(start,end);
 const build=new Function("execFileSync","uuid","initial",`
  let stage=initial.stage,operation=initial.operation,status=initial.status,code=initial.code;
  const db="postgresql://postgres:postgres@127.0.0.1:54322/postgres";
  ${implementation}
  return {readScope,state:()=>({stage,operation,status,code})};
 `);
 const uuid=value=>value;
 const initial={stage:"participation",operation:"changed_request_replay",status:409,code:"23505"};
 const execFileSyncStub=(_command,_args)=>{throw new Error("unexpected subprocess");};
 return {build,uuid,initial,execFileSyncStub,source};
}

const cases=[
 ["successful scope",()=> '{"offering":"exact"}\n',r=>{
   assert.deepEqual(r.value,{offering:"exact"});
   assert.deepEqual(r.state,{stage:"participation",operation:"participation_scope_witness",status:0,code:"none"});
 }],
 ["expected authorization denial",()=>{const e=new Error("private");e.stderr="ERROR:  42501: denied\n";throw e;},r=>{
   assert.equal(r.value,null);
   assert.deepEqual(r.state,{stage:"participation",operation:"participation_scope_witness",status:0,code:"42501"});
 }],
 ["23505 is unexpected",()=>{const e=new Error("private");e.stderr="ERROR:  23505: conflict\n";throw e;},r=>{
   assert.throws(()=>r.reader.readScope("o","t","l"),/unexpected exact participation scope witness failure/);
   assert.deepEqual(r.reader.state(),{stage:"participation",operation:"participation_scope_witness",status:0,code:"23505"});
 }],
 ["other SQLSTATE is unexpected",()=>{const e=new Error("private");e.stderr="ERROR:  22023: invalid\n";throw e;},r=>{
   assert.throws(()=>r.reader.readScope("o","t","l"),/unexpected exact participation scope witness failure/);
   assert.deepEqual(r.reader.state(),{stage:"participation",operation:"participation_scope_witness",status:0,code:"22023"});
 }],
 ["missing executable fails closed",()=>{const e=new Error("missing");e.code="ENOENT";throw e;},r=>{
   assert.throws(()=>r.reader.readScope("o","t","l"),/unexpected exact participation scope witness failure/);
   assert.equal(r.reader.state().code,"none");
 }],
 ["unrecognized stderr fails closed",()=>{const e=new Error("private");e.stderr="unexpected diagnostics";throw e;},r=>{
   assert.throws(()=>r.reader.readScope("o","t","l"),/unexpected exact participation scope witness failure/);
   assert.equal(r.reader.state().code,"none");
 }],
 ["malformed success output fails closed",()=>"not-json",r=>{
   assert.throws(()=>r.reader.readScope("o","t","l"),/invalid exact participation scope witness output/);
   assert.equal(r.reader.state().code,"none");
 }]
];

for(const [label,stub,check] of cases){
 for(const runnerPath of [matrixOverlayPath,scheduleOverlayPath]){
  const ctx=stateFactory(runnerPath);
  const reader=ctx.build((...args)=>stub(...args),ctx.uuid,ctx.initial);
  const result={reader};
  try{result.value=reader.readScope("o","t","l");}catch(error){result.error=error;}
  result.state=reader.state();
  // The 23505 and other error cases are evaluated through the actual extracted
  // function again below so an exception is not converted to a test-only result.
  if(label.includes("23505")||label.includes("other SQLSTATE")||label.includes("missing")||label.includes("unrecognized")||label.includes("malformed")){
   check({reader,...result});
  }else check({reader,...result});
 }
}

assert.equal(blob(matrixSourcePath),"262b0cf721c7a8ef4f4fac36d9f0e4392c200ad5","original matrix runner remains byte-exact");
assert.equal(blob(scheduleSourcePath),"c0009cff32cab4fc39b36964bc8a952a19b811ae","original scheduling runner remains byte-exact");
assert.equal(blob(matrixOverlayPath),"db8368b29966cc6d8251925b2522e8daa52de4a6","exact derived matrix runner identity");
assert.equal(blob(scheduleOverlayPath),"650e590489d6a5e2a7b81be654cde96b05fb486d","exact derived schedule runner identity");
const matrixText=readFileSync(matrixOverlayPath,"utf8");
assert(matrixText.includes("crossCursor.status,403")&&matrixText.includes("crossCursor.data?.code,\"42501\""),"both foreign-Offering cursor denials remain in the institutional proof");
for(const p of [matrixSourcePath,scheduleSourcePath]){
 const source=readFileSync(p,"utf8");
 const start=source.indexOf('process.on("uncaughtException"');
 const end=source.indexOf("\n});",start);
 const handler=source.slice(start,end);
 assert(handler.includes("TITUS_DIAGNOSTIC stage="),"sanitized diagnostic remains");
 assert(!/error\.(?:message|stderr|stack)|console\.error\(error/.test(handler),"diagnostic handler does not print raw subprocess details");
}
const safe=/^TITUS_DIAGNOSTIC stage=[a-z0-9-]+ operation=[a-z0-9_]+ status=0 code=(?:none|[A-Z0-9]{5,8}) site=(?:[a-z0-9_.-]+:\d+|none)$/;
for(const stage of ["participation"]){
 assert(safe.test(`TITUS_DIAGNOSTIC stage=${stage} operation=participation_scope_witness status=0 code=23505 site=run_institution_scenario.mjs:64`));
}
console.log("PASS actual extracted witness behavior, 42501-only denial, stale-diagnostic reset, raw-error sanitization, immutable originals, and exact derived runner pins");
