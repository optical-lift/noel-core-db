import {makeHandler,validPayload} from "./dispatcher.ts";
const check=(v:unknown,m:string)=>{if(!v)throw Error(m);};
const id="a7890000-0000-4000-8000-000000000001",lease="a7890000-0000-4000-8000-000000000002",task="a7890000-0000-4000-8000-000000000003",secret="t".repeat(43),version="atlas_person_push_assignment_delivery_v1";
const payload={contractVersion:version,kind:"personal_assignment",taskId:task,display:null};
type Scenario={empty?:boolean;cancelled?:boolean;invalidEndpoint?:boolean;badPayload?:boolean;provider?:number;timeout?:boolean;finishFailure?:boolean;badLease?:boolean};
function fixture(s:Scenario={}){
 const calls:string[]=[];let sends=0,recorded:number|null|undefined;
 const fetcher:typeof fetch=async(input,init)=>{
  const r=new Request(input,init),method=new URL(r.url).pathname.split("/").at(-1)!;calls.push(method);
  check(new URL(r.url).origin==="https://fixture.example.invalid"&&r.headers.get("authorization")==="Bearer fictional-service","exact service carrier");
  const args=await r.json();
  if(method==="atlas_person_push_assignment_claim_next_service_v1"){check(Object.keys(args).length===0,"no caller choice");return Response.json(s.empty?null:{contractVersion:version,attemptId:id,leaseId:lease});}
  check(args.p_attempt_id===id&&args.p_lease_id===lease,"exact claim binding");
  if(method==="atlas_person_push_assignment_dispatch_service_v1")return Response.json(s.cancelled?null:{
   contractVersion:version,attemptId:id,leaseId:s.badLease?id:lease,endpoint:s.invalidEndpoint?"https://web.push.apple.com.evil.invalid/x":"https://web.push.apple.com/fictional",
   p256dh:"a".repeat(87),auth:"b".repeat(22),vapidSubject:"mailto:fixture@example.invalid",vapidPublicKey:"c".repeat(87),vapidPrivateKey:"d".repeat(43),
   payload:s.badPayload?{...payload,url:"https://evil.invalid"}:payload});
  if(method==="atlas_person_push_assignment_finish_service_v1"){recorded=args.p_provider_status;return Response.json(!s.finishFailure);}
  throw Error("Unexpected RPC");
 };
 const handler=makeHandler({fetch:fetcher,env:k=>({SUPABASE_URL:"https://fixture.example.invalid",SUPABASE_SERVICE_ROLE_KEY:"fictional-service",ATLAS_ASSIGNMENT_DISPATCH_TOKEN:secret} as Record<string,string>)[k],
  send:async(sub,p,o)=>{sends++;check(sub.endpoint==="https://web.push.apple.com/fictional"&&JSON.stringify(JSON.parse(p))===JSON.stringify(payload)&&o.TTL===120&&o.timeout===15000,"bounded exact Apple send");
   if(s.timeout)throw Error("private timeout");return {statusCode:s.provider??201};}});
 return {handler,calls,get sends(){return sends;},get recorded(){return recorded;}};
}
const request=(token=secret,body?:string)=>new Request("https://fixture.example.invalid/dispatch",{method:"POST",headers:{Authorization:"Bearer "+token},...(body===undefined?{}:{body})});
Deno.test("scheduled authentication and no caller-selected authority",async()=>{
 const f=fixture();check((await f.handler(request("z".repeat(43)))).status===401,"wrong token");check((await f.handler(request(secret,"{}"))).status===400,"body denied");check(!f.calls.length&&!f.sends,"no effects");
});
Deno.test("exact claim then one-use gate then bounded send and provider status",async()=>{
 const f=fixture();const r=await f.handler(request());const v=await r.json();
 check(r.status===200&&v.processed===1&&f.sends===1&&f.recorded===201&&f.calls.length===3,"one exact delivery");
 for(const scenario of [{empty:true},{cancelled:true}]){const a=fixture(scenario);check((await a.handler(request())).status===200&&!a.sends,"no claim/gate no send");}
});
Deno.test("malformed or uncertain carrier never discloses or repeats",async()=>{
 for(const scenario of [{badPayload:true},{invalidEndpoint:true}]){const f=fixture(scenario);check((await f.handler(request())).status===200&&!f.sends&&f.recorded===null,"malformed packet blocked");}
 const bad=fixture({badLease:true});check((await bad.handler(request())).status===503&&!bad.sends,"wrong lease");
 const t=fixture({timeout:true});check((await t.handler(request())).status===200&&t.sends===1&&t.recorded===null,"uncertain provider recorded");
 const f=fixture({finishFailure:true});check((await f.handler(request())).status===503&&f.sends===1,"unrecorded result not success");
});
Deno.test("exact bounded private payload",()=>{
 check(validPayload(payload)&&validPayload({...payload,display:{sender:"A",task:"B",dueDate:"2030-01-01"}}),"valid");
 for(const x of [{...payload,url:"/"},{...payload,display:{sender:"A",task:"B",dueDate:"2030-02-30"}},{...payload,display:{sender:"A",task:"B\nC",dueDate:null}},{...payload,taskId:"bad"}])check(!validPayload(x),"invalid");
});
