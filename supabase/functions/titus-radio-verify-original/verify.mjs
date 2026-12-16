import {createHash} from "node:crypto";
const UUID=/^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$/;
const HASH=/^[a-f0-9]{64}$/;
const bucket="transcript-core-completed-productions";
const mime=new Set(["audio/mp4","audio/mpeg","image/png","image/jpeg","image/webp","application/pdf","application/json","text/markdown"]);
const uuid=x=>typeof x==="string"&&UUID.test(x);
const exact=(v,keys)=>v&&typeof v==="object"&&!Array.isArray(v)&&Object.keys(v).length===keys.length&&keys.every(k=>Object.hasOwn(v,k));
const fail=()=>{throw Error("Original verification unavailable")};
export function parseRequest(v){return exact(v,["intakeId","slotId"])&&uuid(v.intakeId)&&uuid(v.slotId)?v:null;}
export function parseSnapshot(v,c){
 if(!exact(v,["contractVersion","intakeId","slotId","personId","workspaceId","bucket","path","objectId","objectVersion","sha256","byteSize","mimeType","publicationApproved"])||
 v.contractVersion!=="titus_completed_intake_verification_snapshot_v1"||v.intakeId!==c.intakeId||v.slotId!==c.slotId||
 !uuid(v.personId)||!uuid(v.workspaceId)||!uuid(v.objectId)||typeof v.objectVersion!=="string"||v.objectVersion.length<1||v.objectVersion.length>200||
 /[\x00-\x1f\x7f]/.test(v.objectVersion)||v.bucket!==bucket||v.path!==v.workspaceId+"/completed-intake/"+c.intakeId+"/"+c.slotId||
 typeof v.sha256!=="string"||!HASH.test(v.sha256)||!Number.isSafeInteger(v.byteSize)||v.byteSize<1||v.byteSize>536870912||!mime.has(v.mimeType)||v.publicationApproved!==false)return null;
 return v;
}
export async function verifySlot(command,{claims,snapshot,open,commit}){
 const c=parseRequest(command);if(!c)fail();
 const actor=await claims();if(!actor||!uuid(actor.sub)||!uuid(actor.session_id))fail();
 const before=parseSnapshot(await snapshot(c),c);if(!before)fail();
 const response=await open(before);
 if(response.status!==200||!response.body||response.headers.get("content-length")!==String(before.byteSize)||
 (response.headers.get("content-encoding")??"identity")!=="identity"||
 response.headers.get("content-type")?.split(";")[0]?.trim().toLowerCase()!==before.mimeType){
  await response.body?.cancel().catch(()=>{});fail();
 }
 const digest=createHash("sha256");let count=0;
 const reader=response.body.getReader();
 try{while(true){const r=await reader.read();if(r.done)break;count+=r.value.byteLength;if(count>before.byteSize)fail();digest.update(r.value);}}
 catch(e){await reader.cancel().catch(()=>{});throw e;}
 finally{reader.releaseLock();}
 const sha256=digest.digest("hex");
 if(count!==before.byteSize||sha256!==before.sha256)fail();
 const after=parseSnapshot(await snapshot(c),c);
 if(!after||Object.keys(before).some(k=>before[k]!==after[k]))fail();
 const current=await claims();if(current?.sub!==actor.sub||current?.session_id!==actor.session_id)fail();
 const result=await commit(current,after,sha256,count);
 if(!exact(result,["contractVersion","intakeId","slotId","assetId","sha256","byteSize","publicationApproved"])||
 result.contractVersion!=="titus_completed_intake_asset_receipt_v1"||result.intakeId!==c.intakeId||result.slotId!==c.slotId||
 !uuid(result.assetId)||result.sha256!==sha256||result.byteSize!==count||result.publicationApproved!==false)fail();
 return result;
}
