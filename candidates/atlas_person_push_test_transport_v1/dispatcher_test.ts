import { makeHandler } from "./dispatcher.ts";

const user="a7890000-0000-4000-8000-000000000001";
const device="a7890000-0000-4000-8000-000000000101";
const id="a7890000-0000-4000-8000-000000000201";
const lease="a7890000-0000-4000-8000-000000000301";
const version="atlas_person_push_test_v1";
const bearer="Bearer fictional.session.token";
const receipt=(state:string)=>({contractVersion:version,requestId:id,state});
const check=(ok:unknown,msg:string)=>{if(!ok)throw new Error(msg);};

type Scenario={authDenied?:boolean; queueDenied?:boolean; replay?:boolean; invalidEndpoint?:boolean; provider?:number; finishDenied?:boolean; unknownState?:boolean; networkFailure?:boolean; timeout?:boolean};
function fixture(s:Scenario={}){
  const calls:string[]=[];
  let sends=0;
  let recorded:number|null=null;
  let state="queued";
  const fakeFetch:typeof fetch=async(input,init)=>{
    const req=new Request(input,init);
    const path=new URL(req.url).pathname;
    const headers=req.headers;
    check(new URL(req.url).origin==="https://fixture.example.invalid","network origin");
    const reply=(data:unknown,status=200)=>new Response(JSON.stringify(data),{status,headers:{"content-type":"application/json"}});
    if(s.networkFailure)throw new Error("private fake network error");
    if(path==="/auth/v1/user"){
      calls.push("auth");
      check(headers.get("authorization")===bearer,"signed auth context");
      return s.authDenied?reply({message:"invalid",code:"bad_jwt"},401):reply({id:user,aud:"authenticated",role:"authenticated",app_metadata:{},user_metadata:{},created_at:"2026-01-01T00:00:00Z"});
    }
    const method=path.split("/").at(-1);
    const args=await req.json();
    calls.push(method!);
    if(method==="atlas_person_push_test_self_v1"){
      check(headers.get("authorization")===bearer&&args.p_device_id===device&&args.p_request_id===id,"queue bound to caller");
      return s.queueDenied?reply({code:"42501",message:"denied"},403):reply(receipt("queued"));
    }
    if(method==="atlas_person_push_test_claim_service_v1"){
      check(headers.get("authorization")==="Bearer synthetic-service"&&args.p_verified_user_id===user&&args.p_request_id===id,"exact verified claim");
      if(s.replay){state="accepted";return reply(null);}
      return reply({requestId:id,leaseId:lease,endpoint:s.invalidEndpoint?"https://web.push.apple.com.evil.invalid/x":"https://web.push.apple.com/fictional",p256dh:"synthetic-p256dh",auth:"synthetic-auth",vapidSubject:"mailto:fixture@example.invalid",vapidPublicKey:"synthetic-public",vapidPrivateKey:"synthetic-private"});
    }
    if(method==="atlas_person_push_test_finish_service_v1"){
      check(headers.get("authorization")==="Bearer synthetic-service"&&args.p_request_id===id&&args.p_lease_id===lease,"exact lease finish");
      recorded=args.p_provider_status;
      state=recorded===201?"accepted":recorded===410?"stale":"uncertain";
      return reply(!s.finishDenied);
    }
    if(method==="atlas_person_push_test_status_self_v1"){
      check(headers.get("authorization")===bearer&&args.p_request_id===id,"self receipt");
      return reply(receipt(s.unknownState?"invented":state));
    }
    throw new Error("Unexpected RPC");
  };
  const handler=makeHandler({
    env:key=>({SUPABASE_URL:"https://fixture.example.invalid",SUPABASE_ANON_KEY:"synthetic-anon",SUPABASE_SERVICE_ROLE_KEY:"synthetic-service"} as Record<string,string>)[key],
    fetch:fakeFetch,
    send:async(subscription,payload,options)=>{
      sends++;
      check(subscription.endpoint==="https://web.push.apple.com/fictional","only Apple endpoint");
      check(JSON.stringify(JSON.parse(String(payload)))===JSON.stringify({contractVersion:version,kind:"device_test",requestId:id}),"fixed minimal diagnostic payload");
      check(options?.TTL===120&&options?.timeout===15000,"bounded provider request");
      if(s.timeout)throw new Error("private fake timeout");
      if(s.provider&&s.provider!==201)throw {statusCode:s.provider,body:"private fake response"};
      return {statusCode:201,body:"",headers:{}};
    }
  });
  return {handler,calls,get sends(){return sends;},get recorded(){return recorded;}};
}
function req(body:unknown={deviceId:device,requestId:id},auth:string|null=bearer){
  return new Request("https://fixture.example.invalid/send",{method:"POST",headers:auth?{Authorization:auth}:{},body:JSON.stringify(body)});
}
Deno.test("reject malformed or caller-selected authority before any Auth/RPC/send",async()=>{
  const f=fixture();
  check((await f.handler(req(undefined,null))).status===401,"missing bearer");
  check((await f.handler(req(undefined,"Bearer synthetic-service"))).status===401,"not a user JWT");
  check((await f.handler(req({deviceId:device,requestId:id,personId:user}))).status===400,"extra authority");
  check((await f.handler(req({deviceId:"bad",requestId:id}))).status===400,"bad identity");
  check((await f.handler(req({oversized:"x".repeat(1024)}))).status===413,"body size");
  check(f.calls.length===0&&f.sends===0,"unexpected effects");
});
Deno.test("invalid Auth or denied recipient never claims/sends",async()=>{
  const a=fixture({authDenied:true});check((await a.handler(req())).status===401&&a.calls.length===1&&a.sends===0,"auth denial");
  const b=fixture({queueDenied:true});check((await b.handler(req())).status===403&&b.calls.length===2&&b.sends===0,"recipient denial");
});
Deno.test("provider success and replay retain only exact private status",async()=>{
  const f=fixture();const r=await f.handler(req());const v=await r.json();
  check(r.status===200&&v.ok===true&&v.state==="accepted"&&Object.keys(v).sort().join("|")==="ok|requestId|state","receipt");
  check(f.sends===1&&f.recorded===201&&f.calls.length===5,"one send and actual provider code");
  const b=fixture({replay:true});check((await b.handler(req())).status===200&&b.sends===0,"replay must not send");
});
Deno.test("stale, timeout, invalid endpoint and uncertain record failure",async()=>{
  const a=fixture({provider:410});check((await (await a.handler(req())).json()).state==="stale"&&a.recorded===410,"stale code");
  const b=fixture({timeout:true});check((await (await b.handler(req())).json()).state==="uncertain"&&b.recorded===null,"timeout");
  const c=fixture({invalidEndpoint:true});check((await c.handler(req())).status===200&&c.sends===0&&c.recorded===null,"endpoint rejected before send");
  const d=fixture({finishDenied:true});const r=await d.handler(req());check(r.status===503&&d.sends===1,"unrecorded send not success");
  const e=fixture({unknownState:true});check((await e.handler(req())).status===503,"unknown status");
  const f=fixture({networkFailure:true});const q=await f.handler(req());check(q.status===401||q.status===503,"network failure safe");check(!(await q.text()).includes("private fake"),"private error");
});
