// Held source candidate only. Do not deploy or connect to legacy cron.
import webpush from "npm:web-push@3.6.7";
import { createClient } from "npm:@supabase/supabase-js@2.57.4";

const version = "atlas_person_push_test_v1";
const uuid = (x: unknown): x is string => typeof x === "string" && /^[a-f0-9]{8}-[a-f0-9]{4}-[1-8][a-f0-9]{3}-[89ab][a-f0-9]{3}-[a-f0-9]{12}$/i.test(x);
const appleEndpoint = (x: unknown): x is string => typeof x === "string" && x.length <= 4096 && /^https:\/\/[a-z0-9-]+\.push\.apple\.com\/[A-Za-z0-9_./~%=-]+$/.test(x);
const json = (body: Record<string, unknown>, status = 200) => new Response(JSON.stringify(body), {status, headers: {"Content-Type":"application/json","Cache-Control":"private, no-store"}});
const failure = (status: number) => json({ok:false, error:"Test notification unavailable."},status);
function providerStatus(error: unknown): number | null {
  if (!error || typeof error !== "object") return null;
  const n = (error as {statusCode?: unknown}).statusCode;
  return typeof n === "number" && Number.isInteger(n) && n >= 100 && n <= 599 ? n : null;
}
export function makeHandler(deps: {send: typeof webpush.sendNotification; fetch: typeof fetch; env: (key: string) => string | undefined}) {
return async (request: Request): Promise<Response> => {
 try {
  if (request.method !== "POST") return failure(405);
  const auth = request.headers.get("Authorization");
  const url = deps.env("SUPABASE_URL");
  const anon = deps.env("SUPABASE_ANON_KEY");
  const service = deps.env("SUPABASE_SERVICE_ROLE_KEY");
  if (!url || !anon || !service) return failure(503);
  if (!auth || !/^Bearer [A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/.test(auth)) return failure(401);
  // Bound the diagnostic body even when a Content-Length is omitted.
  const reader = request.body?.getReader();
  if (!reader) return failure(400);
  const chunks: Uint8Array[] = [];
  let length = 0;
  while (true) {
    const {done,value} = await reader.read();
    if (done) break;
    length += value.byteLength;
    if (length > 1024) { await reader.cancel(); return failure(413); }
    chunks.push(value);
  }
  const bytes = new Uint8Array(length);
  let offset=0;
  for (const chunk of chunks) {bytes.set(chunk,offset);offset+=chunk.byteLength;}
  let body;
  try {body=JSON.parse(new TextDecoder("utf-8",{fatal:true}).decode(bytes));} catch {return failure(400);}
  if (!body || typeof body !== "object" || Array.isArray(body) ||
      Object.keys(body).sort().join("|") !== "deviceId|requestId" ||
      !uuid(body.deviceId) || !uuid(body.requestId)) return failure(400);
  const signed = createClient(url, anon, {global:{headers:{Authorization:auth},fetch:deps.fetch},auth:{persistSession:false,autoRefreshToken:false}});
  const carrier = createClient(url, service, {global:{fetch:deps.fetch},auth:{persistSession:false,autoRefreshToken:false}});
  const {data: identity, error: identityError} = await signed.auth.getUser(auth.slice(7));
  if (identityError || !uuid(identity.user?.id)) return failure(401);
  const {data: queued, error: queueError} = await signed.rpc("atlas_person_push_test_self_v1",{
    p_device_id:body.deviceId,p_request_id:body.requestId
  });
  if (queueError || queued?.contractVersion !== version || queued.requestId !== body.requestId)
    return failure(queueError?.code === "54000" ? 429 : 403);
  // Only the exact signed user's request may be claimed; never a batch or legacy queue.
  const {data: claimed, error: claimError} = await carrier.rpc("atlas_person_push_test_claim_service_v1",{
    p_request_id:body.requestId,p_verified_user_id:identity.user.id
  });
  if (claimError) return failure(503);
  if (claimed) {
    if (claimed.requestId !== body.requestId || !uuid(claimed.leaseId)) return failure(503);
    let status: number | null = null;
    try {
      if (!appleEndpoint(claimed.endpoint)) throw new Error("Invalid endpoint");
      // Fixed diagnostic text; no Task title, sender, actor ID or custom URL.
      const response = await deps.send(
        {endpoint:claimed.endpoint,keys:{p256dh:claimed.p256dh,auth:claimed.auth}},
        JSON.stringify({contractVersion:version,kind:"device_test",requestId:body.requestId}),
        {vapidDetails:{subject:claimed.vapidSubject,publicKey:claimed.vapidPublicKey,privateKey:claimed.vapidPrivateKey},
          TTL:120,urgency:"normal",timeout:15000});
      status = providerStatus(response);
    } catch (error) { status = providerStatus(error); }
    const {data: recorded,error: recordError} = await carrier.rpc("atlas_person_push_test_finish_service_v1",{
      p_request_id:body.requestId,p_lease_id:claimed.leaseId,p_provider_status:status
    });
    if (recordError || recorded !== true) return failure(503);
  }
  const {data: receipt,error: receiptError} = await signed.rpc("atlas_person_push_test_status_self_v1",{p_request_id:body.requestId});
  if (receiptError || receipt?.contractVersion !== version || receipt.requestId !== body.requestId || !["queued","claimed","accepted","rejected","stale","uncertain","cancelled"].includes(receipt.state)) return failure(503);
  return json({ok:true,requestId:body.requestId,state:receipt.state});
 } catch { return failure(503); }
};
}

if (import.meta.main) Deno.serve(makeHandler({send:webpush.sendNotification.bind(webpush),fetch:globalThis.fetch.bind(globalThis),env:(key)=>Deno.env.get(key)}));
