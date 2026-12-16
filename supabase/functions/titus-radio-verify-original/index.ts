import postgres from "npm:postgres@3.4.7";
import {parseRequest,verifySlot} from "./verify.mjs";
const PROJECT="zirqkouammpwxlqfbsvf";
const ORIGIN="https://"+PROJECT+".supabase.co";
const UUID=/^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$/;
const reply=(status:number,body:unknown)=>new Response(JSON.stringify(body),{status,headers:{"Content-Type":"application/json","Cache-Control":"private, no-store","X-Content-Type-Options":"nosniff"}});
const required=(k:string)=>{const value=Deno.env.get(k);if(!value)throw Error("Missing server configuration");return value;};
Deno.serve(async(req:Request)=>{
 if(req.method!=="POST")return reply(405,{error:"method_not_allowed"});
 const auth=req.headers.get("Authorization")??"";
 if(!/^Bearer [A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/.test(auth)||auth.length>16384)return reply(401,{error:"not_authenticated"});
 let command;
 try{
  const reader=req.body?.getReader();if(!reader)return reply(400,{error:"invalid_request"});
  const chunks:Uint8Array[]=[];let bytes=0;
  try{while(true){const r=await reader.read();if(r.done)break;bytes+=r.value.byteLength;if(bytes>1024){await reader.cancel();return reply(400,{error:"invalid_request"});}chunks.push(r.value);}}finally{reader.releaseLock();}
  const data=new Uint8Array(bytes);let off=0;for(const chunk of chunks){data.set(chunk,off);off+=chunk.length;}
  command=parseRequest(JSON.parse(new TextDecoder("utf-8",{fatal:true}).decode(data)));
 }catch{return reply(400,{error:"invalid_request"});}
 if(!command)return reply(400,{error:"invalid_request"});
 try{
  const key=required("SUPABASE_ANON_KEY");
  const headers={apikey:key,Authorization:auth,"Content-Type":"application/json","Accept-Encoding":"identity"};
  const json=async(path:string,body?:unknown)=>{
   const response=await fetch(ORIGIN+path,{method:body===undefined?"GET":"POST",headers,body:body===undefined?undefined:JSON.stringify(body),redirect:"error",signal:AbortSignal.timeout(15000)});
   if(!response.ok)throw Error("Signed source denied");
   return response.json();
  };
  const claims=async()=>{
   const user=await json("/auth/v1/user");
   const segment=auth.slice(7).split(".")[1];
   const decoded=Uint8Array.from(atob(segment.replace(/-/g,"+").replace(/_/g,"/")+"=".repeat((4-segment.length%4)%4)),c=>c.charCodeAt(0));
   const c=JSON.parse(new TextDecoder().decode(decoded));
   if(!UUID.test(c.sub??"")||c.sub!==user?.id||!UUID.test(c.session_id??"")||c.role!=="authenticated"||c.is_anonymous!==false||!Number.isInteger(c.exp)||c.exp<=Date.now()/1000)throw Error("Signed producer unavailable");
   return c;
  };
  const result=await verifySlot(command,{
   claims,
   snapshot:(c:{intakeId:string;slotId:string})=>json("/rest/v1/rpc/titus_radio_completed_intake_verification_snapshot_self_api_v1",{p_intake_id:c.intakeId,p_slot_id:c.slotId}),
   open:(s:{bucket:string;path:string;mimeType:string})=>fetch(ORIGIN+"/storage/v1/object/authenticated/"+s.bucket+"/"+s.path.split("/").map(encodeURIComponent).join("/"),{headers:{...headers,Accept:s.mimeType},redirect:"error",signal:AbortSignal.timeout(120000)}),
   commit:async(c:Record<string,unknown>,s:{intakeId:string;slotId:string;objectId:string;objectVersion:string},sha:string,count:number)=>{
    // Fixed narrow login, no general-purpose service-role access or caller DSN.
    const sql=postgres({host:"db."+PROJECT+".supabase.co",port:5432,database:"postgres",username:"transcript_core_private_callback_runtime_v1",password:required("TITUS_RADIO_CALLBACK_PASSWORD"),ssl:{rejectUnauthorized:true,ca:required("TITUS_RADIO_DATABASE_CA_PEM")},max:1,connect_timeout:10,prepare:false});
    try{
     return await sql.begin(async tx=>{
      await tx`select set_config('request.jwt.claims',${JSON.stringify(c)},true),set_config('request.jwt.claim.sub',${String(c.sub)},true),set_config('request.jwt.claim.role','authenticated',true)`;
      await tx`set local role transcript_core_private_callback_executor_v1`;
      const rows=await tx`select transcript_core_callback_v1.private_verify_completed_intake_asset_v1(${s.intakeId}::uuid,${s.slotId}::uuid,${s.objectId}::uuid,${s.objectVersion},${sha},${count}::bigint) as receipt`;
      return rows[0]?.receipt;
     });
    }finally{await sql.end({timeout:2});}
   }
  });
  return reply(200,result);
 }catch{return reply(503,{error:"original_verification_unavailable"});}
});
