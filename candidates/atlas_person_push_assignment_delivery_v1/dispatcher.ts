// Held assignment carrier: scheduled wake-up only. Database owns opening,
// selection, current authority and the one-use send gate.
import {createClient} from "npm:@supabase/supabase-js@2.57.4";
const version="atlas_person_push_assignment_delivery_v1";
const uuid=(x:unknown):x is string=>typeof x==="string"&&/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(x);
const object=(x:unknown):x is Record<string,unknown>=>!!x&&typeof x==="object"&&!Array.isArray(x);
const exact=(x:Record<string,unknown>,keys:string)=>Object.keys(x).sort().join("|")===keys;
const key=(x:unknown,len:number):x is string=>typeof x==="string"&&x.length===len&&/^[A-Za-z0-9_-]+$/.test(x);
const endpoint=(x:unknown):x is string=>typeof x==="string"&&x.length<=4096&&/^https:\/\/[a-z0-9-]+\.push\.apple\.com\/[A-Za-z0-9_./~%=-]+$/.test(x);
const date=(x:unknown)=>x===null||typeof x==="string"&&/^\d{4}-\d{2}-\d{2}$/.test(x)&&Number.isFinite(Date.parse(x+"T12:00:00Z"))&&new Date(x+"T12:00:00Z").toISOString().slice(0,10)===x;
const clean=(x:unknown,max:number)=>typeof x==="string"&&x.trim().length>0&&[...x].length<=max&&!/[\x00-\x1f\x7f-\x9f]/.test(x);
export function validPayload(x:unknown):boolean{
 if(!object(x)||!exact(x,"contractVersion|display|kind|taskId")||x.contractVersion!==version||x.kind!=="personal_assignment"||!uuid(x.taskId))return false;
 return x.display===null||object(x.display)&&exact(x.display,"dueDate|sender|task")&&clean(x.display.sender,80)&&clean(x.display.task,160)&&date(x.display.dueDate);
}
function status(x:unknown):number|null{
 const n=object(x)?x.statusCode:null;
 return typeof n==="number"&&Number.isInteger(n)&&n>=100&&n<=599?n:null;
}
const reply=(ok:boolean,http=200,processed=0)=>Response.json(ok?{ok:true,processed}:{ok:false},{status:http,headers:{"Cache-Control":"private, no-store"}});
async function authorized(provided:string|null,secret:string|undefined){
 if(!secret||!key(secret,43)||!provided||!/^Bearer [A-Za-z0-9_-]{43}$/.test(provided))return false;
 const enc=new TextEncoder(),a=new Uint8Array(await crypto.subtle.digest("SHA-256",enc.encode(provided.slice(7)))),b=new Uint8Array(await crypto.subtle.digest("SHA-256",enc.encode(secret)));
 let diff=0;for(let i=0;i<a.length;i++)diff|=a[i]^b[i];return diff===0;
}
type Send=(subscription:{endpoint:string;keys:{p256dh:string;auth:string}},payload:string,options:{vapidDetails:{subject:string;publicKey:string;privateKey:string};TTL:number;urgency:"normal";timeout:number})=>Promise<unknown>;
export function makeHandler(deps:{send:Send;fetch:typeof fetch;env:(key:string)=>string|undefined}){
 return async(request:Request):Promise<Response>=>{
  try{
   if(request.method!=="POST")return reply(false,405);
   if(!await authorized(request.headers.get("Authorization"),deps.env("ATLAS_ASSIGNMENT_DISPATCH_TOKEN")))return reply(false,401);
   // No request body or caller-selected event, recipient, time, or limit.
   if(request.body){const rd=request.body.getReader();const part=await rd.read();if(!part.done){await rd.cancel();return reply(false,400);}}
   const url=deps.env("SUPABASE_URL"),service=deps.env("SUPABASE_SERVICE_ROLE_KEY");
   if(!url||!service)return reply(false,503);
   const carrier=createClient(url,service,{global:{fetch:deps.fetch},auth:{persistSession:false,autoRefreshToken:false}});
   // One bounded dispatch per invocation. Further work belongs to the next
   // existing scheduled wake-up; no carrier-local scheduling or retry loop.
   const {data:c,error:ce}=await carrier.rpc("atlas_person_push_assignment_claim_next_service_v1",{});
   if(ce)return reply(false,503);
   if(c===null)return reply(true);
   if(!object(c)||!exact(c,"attemptId|contractVersion|leaseId")||c.contractVersion!==version||!uuid(c.attemptId)||!uuid(c.leaseId))return reply(false,503);
   const args={p_attempt_id:c.attemptId,p_lease_id:c.leaseId};
   const {data:d,error:de}=await carrier.rpc("atlas_person_push_assignment_dispatch_service_v1",args);
   if(de)return reply(false,503);
   if(d===null)return reply(true);
   if(!object(d)||d.contractVersion!==version||d.attemptId!==c.attemptId||d.leaseId!==c.leaseId)return reply(false,503);
   let provider:number|null=null;
   try{
    if(!exact(d,"attemptId|auth|contractVersion|endpoint|leaseId|p256dh|payload|vapidPrivateKey|vapidPublicKey|vapidSubject")||
       !endpoint(d.endpoint)||!key(d.p256dh,87)||!key(d.auth,22)||!key(d.vapidPublicKey,87)||!key(d.vapidPrivateKey,43)||
       typeof d.vapidSubject!=="string"||d.vapidSubject.length>512||!/^mailto:|^https:\/\//.test(d.vapidSubject)||!validPayload(d.payload))throw Error("Invalid dispatch packet");
    provider=status(await deps.send({endpoint:d.endpoint,keys:{p256dh:d.p256dh,auth:d.auth}},JSON.stringify(d.payload),{
     vapidDetails:{subject:d.vapidSubject,publicKey:d.vapidPublicKey,privateKey:d.vapidPrivateKey},TTL:120,urgency:"normal",timeout:15000}));
   }catch(e){provider=status(e);}
   const {data:finished,error:fe}=await carrier.rpc("atlas_person_push_assignment_finish_service_v1",{...args,p_provider_status:provider});
   return fe||finished!==true?reply(false,503):reply(true,200,1);
  }catch{return reply(false,503);}
 };
}
