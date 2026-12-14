import test from "node:test";
import assert from "node:assert/strict";
import {createHash} from "node:crypto";
import {parseRequest,verifySlot} from "../supabase/functions/titus-radio-verify-original/verify.mjs";
const id=n=>"00000000-0000-4000-8000-"+String(n).padStart(12,"0");
const c={intakeId:id(1),slotId:id(2)},bytes=Buffer.from("fictional original");
const sha256=createHash("sha256").update(bytes).digest("hex");
const s={contractVersion:"titus_completed_intake_verification_snapshot_v1",...c,personId:id(3),workspaceId:id(4),bucket:"transcript-core-completed-productions",path:id(4)+"/completed-intake/"+c.intakeId+"/"+c.slotId,objectId:id(5),objectVersion:"1",sha256,byteSize:bytes.length,mimeType:"audio/mp4",publicationApproved:false};
function harness(){
 let calls=0;
 const expected={contractVersion:"titus_completed_intake_asset_receipt_v1",...c,assetId:id(8),sha256,byteSize:bytes.length,publicationApproved:false};
 const api={claims:async()=>({sub:id(6),session_id:id(7)}),snapshot:async()=>s,open:async()=>new Response(bytes,{headers:{"Content-Type":"audio/mp4","Content-Length":String(bytes.length)}}),commit:async(_c,after,sha,n)=>{calls++;assert.equal(after.objectVersion,"1");assert.equal(sha,sha256);assert.equal(n,bytes.length);return expected;}};
 return {api,expected,calls:()=>calls};
}
test("actual readback commits only exact original bytes and current signed object version",async()=>{
 const h=harness();assert.deepEqual(await verifySlot(c,h.api),h.expected);assert.equal(h.calls(),1);
 assert.equal(parseRequest({...c,sha256}),null);
});
test("different bytes, path, object version, or signed session do not reach callback",async()=>{
 for(const mode of ["bytes","path","version","actor"]){
  const h=harness();let n=0;
  if(mode==="bytes")h.api.open=async()=>new Response(Buffer.alloc(bytes.length),{headers:{"Content-Type":"audio/mp4","Content-Length":String(bytes.length)}});
  if(mode==="path")h.api.snapshot=async()=>({...s,path:"foreign"});
  if(mode==="version")h.api.snapshot=async()=>({...s,objectVersion:String(++n)});
  if(mode==="actor")h.api.claims=async()=>({sub:id(6+ n++),session_id:id(7)});
  await assert.rejects(verifySlot(c,h.api));assert.equal(h.calls(),0);
 }
});
